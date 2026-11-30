import AvesdEnvironment
import Combine
import Foundation

@MainActor
final class EventPolling: ObservableObject {
    typealias Play = (_ data: Data, _ expires: TimeInterval?, _ resolve: @escaping (OverlaySession.Presentation) -> Void) -> Bool
    enum TriggerResult: String { case started, alreadyPlayed = "already_played", unavailable }

    private let localServerURL: URL
    private let localEvents: LocalEventStore
    private let http: MurmurHTTPClient
    private let history: PlaybackHistory
    private var cooldowns: [PollDestination: Date] = [:]
    private var lastPlayedSource: UUID?
    private var triggerGeneration: UInt = 0
    @Published private(set) var status: [UUID: String] = [:]

    init(defaults: UserDefaults, localServerURL: URL, localEvents: LocalEventStore,
         fetch: @escaping MurmurHTTPClient.Fetch = { try await URLSession.shared.data(for: $0) }) {
        self.localServerURL = localServerURL
        self.localEvents = localEvents
        http = MurmurHTTPClient(fetch: fetch)
        history = PlaybackHistory(defaults: defaults)
    }

    func run(preferences: DaemonPreferences, region: EventRegion, sources: () -> [MurmurSource], play: Play) async {
        let policy = preferences.polling
        var minutes = policy.base
        while !Task.isCancelled {
            let available = destinations(sources(), cell: region.availableCell)
            let earliest = available.map { cooldowns[$0]?.timeIntervalSinceNow ?? 0 }.min() ?? 0
            do { try await Task.sleep(for: .seconds(max(Double(minutes * 60), earliest))) }
            catch { return }
            if preferences.usesRegion { region.refreshIfNeeded() }
            let played = await poll(sources: sources, cell: { region.availableCell },
                                    cellAfterRefresh: { await region.cellAfterRefresh() }, play: play)
            minutes = policy.nextInterval(after: minutes, played: played)
        }
    }

    func poll(sources: () -> [MurmurSource], cell: () -> String?, cellAfterRefresh: (() async -> String?)? = nil,
              now: () -> Date = Date.init, play: Play) async -> Bool {
        let generation = triggerGeneration
        history.prune()
        let round = await readSources(sources(), cell: cell(), cellAfterRefresh: cellAfterRefresh, now: now)
        guard !Task.isCancelled else {
            history.saveIfNeeded()
            return false
        }

        let current = Set(destinations(sources(), cell: cell()))
        var suppliers: [String: Set<String>] = [:]
        var candidates: [(PollDestination, EventCandidate)] = []
        for source in playbackOrder(round.sources) where current.contains(source) {
            guard let outcome = round.outcomes[source] else { continue }
            status[source.id] = outcome.summary
            switch outcome {
            case .retry(let date):
                cooldowns[source] = date
            case .event(let event) where event.isCurrent(at: now()):
                let scope = source.historyScope
                if history.registerSupplier(scope, for: event.id) == .unplayed {
                    suppliers[event.id, default: []].insert(scope)
                    candidates.append((source, event))
                }
            default: break
            }
        }
        history.saveIfNeeded()

        for (source, event) in candidates {
            guard !Task.isCancelled, generation == triggerGeneration else { return false }
            guard event.isCurrent(at: now()), let scopes = suppliers[event.id] else { continue }
            let result: OverlaySession.Presentation? = await withCheckedContinuation { reply in
                let accepted = requestPlayback(event, from: scopes, play: play) { result in
                    if result == .shown {
                        self.lastPlayedSource = source.id
                        if self.status[source.id] != nil { self.status[source.id] = SettingsText.pollPlayed.string }
                    }
                    reply.resume(returning: result)
                }
                if !accepted { reply.resume(returning: nil) }
            }
            if result == .shown { return true }
            if result == .superseded { return false }
        }
        return false
    }

    func trigger(id: String, data: Data, expires: TimeInterval?, play: Play) -> TriggerResult {
        history.prune()
        defer { history.saveIfNeeded() }
        let scope = PollDestination(id: MurmurSource.local.id, url: localServerURL, isLocal: true).historyScope
        switch history.registerSupplier(scope, for: id) {
        case .played: return .alreadyPlayed
        case .pending: break
        case .unplayed:
            let event = EventCandidate(id: id, data: data, expires: expires)
            guard requestPlayback(event, from: [scope], play: play) else { return .unavailable }
        }
        triggerGeneration &+= 1
        return .started
    }

    func clearStatus(for ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        status = status.filter { !ids.contains($0.key) }
        cooldowns = cooldowns.filter { !ids.contains($0.key.id) }
    }

    private func destinations(_ sources: [MurmurSource], cell: String?) -> [PollDestination] {
        sources.compactMap { $0.destination(cell: cell, localServerURL: localServerURL) }
    }

    private func readSources(_ sources: [MurmurSource], cell: String?, cellAfterRefresh: (() async -> String?)?,
                             now: () -> Date) async -> (sources: [PollDestination], outcomes: [PollDestination: PollOutcome]) {
        let start = now()
        cooldowns = cooldowns.filter { $0.value > start }
        return await withTaskGroup(of: (PollDestination, PollOutcome).self) { group in
            var configured = destinations(sources, cell: cell)
            for source in configured where cooldowns[source] == nil {
                enqueue(source, at: start, in: &group)
            }
            if cell == nil, sources.contains(where: { $0.enabled && $0.mode == .regional }),
               let refreshed = await cellAfterRefresh?(), !Task.isCancelled {
                let updated = destinations(sources, cell: refreshed)
                for source in updated where !configured.contains(source) && (cooldowns[source] ?? .distantPast) <= now() {
                    enqueue(source, at: start, in: &group)
                }
                configured = updated
            }
            var outcomes: [PollDestination: PollOutcome] = [:]
            for await (source, outcome) in group { outcomes[source] = outcome }
            return (configured, outcomes)
        }
    }

    private func enqueue(_ source: PollDestination, at date: Date, in group: inout TaskGroup<(PollDestination, PollOutcome)>) {
        if source.isLocal {
            let played = history.allPlayedIDs
            group.addTask { [localEvents] in
                do {
                    guard let event = try await localEvents.nextCandidate(excluding: played, now: date) else {
                        return (source, .empty)
                    }
                    return (source, .event(event))
                } catch {
                    return (source, .failed("HTTP 503"))
                }
            }
        } else {
            let played = history.playedIDs(from: source.historyScope)
            group.addTask { [http] in (source, await http.poll(source.url, played: played)) }
        }
    }

    private func playbackOrder(_ sources: [PollDestination]) -> [PollDestination] {
        guard let last = sources.firstIndex(where: { $0.id == lastPlayedSource }) else { return sources }
        return Array(sources.suffix(from: last + 1) + sources.prefix(through: last))
    }

    private func requestPlayback(_ event: EventCandidate, from scopes: Set<String>, play: Play,
                                 resolve: @escaping (OverlaySession.Presentation) -> Void = { _ in }) -> Bool {
        history.begin(event.id, from: scopes)
        let accepted = play(event.data, event.expires) { [history] result in
            history.finish(event.id, shown: result == .shown)
            resolve(result)
        }
        if !accepted { history.finish(event.id, shown: false) }
        return accepted
    }
}
