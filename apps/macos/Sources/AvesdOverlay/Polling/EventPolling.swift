import AvesdEnvironment
import Combine
import Foundation

@MainActor
final class EventPolling: ObservableObject {
    typealias Prepare = (_ data: Data, _ expires: TimeInterval?) -> PreparedPlayback?
    enum TriggerResult: String { case started, alreadyPlayed = "already_played", unavailable }

    private let localServerURL: URL
    private let localEvents: LocalEventStore
    private let http: MurmurHTTPClient
    private let history: PlaybackHistory
    private var cooldowns: [PollDestination: Date] = [:]
    private var lastPlayedSource: UUID?
    private var triggerGeneration: UInt = 0
    private var pendingPoll: (id: Data, request: PlaybackRequest)?
    @Published private(set) var status: [UUID: String] = [:]

    init(defaults: UserDefaults, localServerURL: URL, localEvents: LocalEventStore,
         fetch: @escaping MurmurHTTPClient.Fetch = { try await URLSession.shared.data(for: $0) }) {
        self.localServerURL = localServerURL
        self.localEvents = localEvents
        http = MurmurHTTPClient(fetch: fetch)
        history = PlaybackHistory(defaults: defaults)
    }

    func run(preferences: DaemonPreferences, region: EventRegion, sources: () -> [MurmurSource], prepare: Prepare) async {
        let policy = preferences.polling
        var minutes = policy.base
        while !Task.isCancelled {
            let delay = nextPollDelay(sources: sources(), region: region.selection,
                                      interval: TimeInterval(minutes * 60), now: Date())
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            if preferences.usesRegion { region.refreshIfNeeded() }
            let played = await poll(sources: sources, cell: { region.availableCell },
                                    cellAfterRefresh: { await region.cellAfterRefresh() }, prepare: prepare)
            minutes = policy.nextInterval(after: minutes, played: played)
        }
    }

    func poll(sources: () -> [MurmurSource], cell: () -> String?, cellAfterRefresh: (() async -> String?)? = nil,
              now: () -> Date = Date.init, prepare: Prepare) async -> Bool {
        let generation = triggerGeneration
        history.prune()
        let round = await readSources(sources(), cell: cell(), cellAfterRefresh: cellAfterRefresh, now: now)
        let current = Set(destinations(sources(), cell: cell()))
        for (source, outcome) in round.outcomes where current.contains(source) {
            if case .retry(let date) = outcome {
                cooldowns[source] = max(cooldowns[source] ?? .distantPast, date)
            }
        }
        guard !Task.isCancelled else {
            history.saveIfNeeded()
            return false
        }

        var suppliers: [Data: Set<String>] = [:]
        var candidates: [(PollDestination, EventCandidate)] = []
        for source in playbackOrder(round.sources) where current.contains(source) {
            guard let outcome = round.outcomes[source] else { continue }
            status[source.id] = outcome.summary
            switch outcome {
            case .event(let event) where event.isCurrent(at: now()):
                let scope = source.historyScope
                let id = Data(event.id.utf8)
                if history.registerSupplier(scope, for: id) == .unplayed {
                    suppliers[id, default: []].insert(scope)
                    candidates.append((source, event))
                }
            default: break
            }
        }
        history.saveIfNeeded()

        func roundIsCurrent() -> Bool { !Task.isCancelled && generation == triggerGeneration }
        for (source, event) in candidates {
            guard roundIsCurrent() else { return false }
            guard event.isCurrent(at: now()), let scopes = suppliers[Data(event.id.utf8)] else { continue }
            guard let playback = preparePlayback(event, from: scopes, using: prepare) else { continue }
            let roundPlayback = playback.observing { result in
                guard result == .shown else { return }
                self.lastPlayedSource = source.id
                if self.status[source.id] != nil { self.status[source.id] = SettingsText.pollPlayed.string }
            }
            pendingPoll = (Data(event.id.utf8), roundPlayback.request)
            let result = await roundPlayback.startAndWait(if: roundIsCurrent)
            if pendingPoll?.request === roundPlayback.request { pendingPoll = nil }
            switch result {
            case .shown: return true
            case nil, .superseded: return false
            case .expired: continue
            }
        }
        return false
    }

    func trigger(id: String, data: Data, expires: TimeInterval?, prepare: Prepare) -> TriggerResult {
        history.prune()
        defer { history.saveIfNeeded() }
        let scope = PollDestination(id: MurmurSource.local.id, url: localServerURL, isLocal: true).historyScope
        let key = Data(id.utf8)
        switch history.registerSupplier(scope, for: key) {
        case .played: return .alreadyPlayed
        case .pending:
            if let pendingPoll, pendingPoll.id == key { pendingPoll.request.claimForTrigger() }
        case .unplayed:
            let event = EventCandidate(id: id, data: data, expires: expires)
            guard let playback = preparePlayback(event, from: [scope], using: prepare) else { return .unavailable }
            playback.start { result in
                if result == .shown { self.lastPlayedSource = MurmurSource.local.id }
            }
        }
        triggerGeneration &+= 1
        return .started
    }

    func clearStatus(for ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        status = status.filter { !ids.contains($0.key) }
        cooldowns = cooldowns.filter { !ids.contains($0.key.id) }
    }

    func nextPollDelay(sources: [MurmurSource], region: RegionSelection, interval: TimeInterval, now: Date) -> TimeInterval {
        if case .device = region, sources.contains(where: { $0.enabled && $0.mode == .regional && $0.configuredURL != nil }) {
            return interval
        }
        let earliest = destinations(sources, cell: region.cell).map { cooldowns[$0]?.timeIntervalSince(now) ?? 0 }.min() ?? 0
        return max(interval, earliest)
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

    private func preparePlayback(_ event: EventCandidate, from scopes: Set<String>, using prepare: Prepare) -> PreparedPlayback? {
        guard let playback = prepare(event.data, event.expires) else { return nil }
        let key = Data(event.id.utf8)
        return PreparedPlayback(request: playback.request) { [history] resolve in
            history.begin(key, from: scopes)
            playback.start { result in
                history.finish(key, shown: result == .shown)
                resolve(result)
            }
        }
    }
}
