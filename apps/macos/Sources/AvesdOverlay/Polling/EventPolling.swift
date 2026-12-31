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
    private var lastPlayedSource: UUID?
    private var triggerGeneration: UInt = 0
    private var pendingPoll: (id: Data, request: PlaybackRequest)?
    @Published private var feedback: [PollDestination: PollStatus] = [:]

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
        let outcomes = await readSources(sources(), cell: cell(), cellAfterRefresh: cellAfterRefresh, now: now)
        // A trigger-only local source can be the last shown row without being a poll destination.
        let configured = sources()
        let current = destinations(playbackOrder(configured), cell: cell())
        // A cancelled request may still carry a retry deadline for its original area.
        for (source, outcome) in outcomes {
            if case .retry(let date) = outcome, configured.contains(where: { $0.id == source.id }) {
                feedback[source] = .retry(max(feedback[source]?.retryAfter ?? .distantPast, date))
            }
        }
        guard !Task.isCancelled else {
            history.saveIfNeeded()
            return false
        }

        let (candidates, suppliers) = collectCandidates(from: current, outcomes: outcomes, now: now)
        history.saveIfNeeded()

        func roundIsCurrent() -> Bool { !Task.isCancelled && generation == triggerGeneration }
        for (source, event) in candidates {
            guard roundIsCurrent() else { return false }
            guard event.isCurrent(at: now()), let scopes = suppliers[event.id] else { continue }
            guard let playback = preparePlayback(event, from: scopes, using: prepare) else {
                feedback[source] = .unavailable
                continue
            }
            let roundPlayback = playback.observing { result in
                guard result == .shown else { return }
                self.lastPlayedSource = source.id
                if self.feedback[source] == .received { self.feedback[source] = .played }
            }
            pendingPoll = (event.id, roundPlayback.request)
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

    // Collect all suppliers before any presentation starts, preserving source order
    // even when two sources offer different payloads for the same occurrence.
    private func collectCandidates(from current: [PollDestination], outcomes: [PollDestination: PollOutcome],
                                   now: () -> Date) -> ([(PollDestination, EventCandidate)], [Data: Set<String>]) {
        var suppliers: [Data: Set<String>] = [:]
        var candidates: [(PollDestination, EventCandidate)] = []
        for source in current {
            guard let outcome = outcomes[source] else { continue }
            switch outcome {
            case .retry: break
            case .empty: feedback[source] = .empty
            case .failed(let reason): feedback[source] = .failed(reason)
            case .event(let event):
                feedback[source] = .received
                guard event.isCurrent(at: now()) else { continue }
                let scope = source.historyScope
                if history.registerSupplier(scope, for: event.id) == .unplayed {
                    suppliers[event.id, default: []].insert(scope)
                    candidates.append((source, event))
                }
            }
        }
        return (candidates, suppliers)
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
            let event = EventCandidate(id: key, data: data, expires: expires)
            guard let playback = preparePlayback(event, from: [scope], using: prepare) else { return .unavailable }
            playback.start { result in
                if result == .shown { self.lastPlayedSource = MurmurSource.local.id }
            }
        }
        triggerGeneration &+= 1
        return .started
    }

    func status(for source: MurmurSource, cell: String?) -> PollStatus? {
        guard let destination = source.destination(cell: cell, localServerURL: localServerURL) else { return nil }
        return feedback[destination]
    }

    func clearStatus(for ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        feedback = feedback.filter { !ids.contains($0.key.id) }
    }

    func nextPollDelay(sources: [MurmurSource], region: RegionSelection, interval: TimeInterval, now: Date) -> TimeInterval {
        if case .device = region, sources.contains(where: { $0.enabled && $0.mode == .regional && $0.configuredURL != nil }) {
            return interval
        }
        let earliest = destinations(sources, cell: region.cell).map { feedback[$0]?.retryAfter?.timeIntervalSince(now) ?? 0 }.min() ?? 0
        return max(interval, earliest)
    }

    private func destinations(_ sources: [MurmurSource], cell: String?) -> [PollDestination] {
        sources.compactMap { $0.destination(cell: cell, localServerURL: localServerURL) }
    }

    private func readSources(_ sources: [MurmurSource], cell: String?, cellAfterRefresh: (() async -> String?)?,
                             now: () -> Date) async -> [PollDestination: PollOutcome] {
        let start = now()
        let configured = destinations(sources, cell: cell)
        // Keep the current result and outstanding deadlines, never a trail of past locations.
        feedback = feedback.filter { source, status in
            if let date = status.retryAfter { return date > start }
            return configured.contains(source)
        }
        return await withTaskGroup(of: (PollDestination, PollOutcome).self) { group in
            for source in configured where feedback[source]?.retryAfter == nil {
                enqueue(source, at: start, in: &group)
            }
            if cell == nil, sources.contains(where: { $0.enabled && $0.mode == .regional }),
               let refreshed = await cellAfterRefresh?(), !Task.isCancelled {
                let updated = destinations(sources, cell: refreshed)
                for source in updated where !configured.contains(source) && (feedback[source]?.retryAfter ?? .distantPast) <= now() {
                    enqueue(source, at: start, in: &group)
                }
            }
            var outcomes: [PollDestination: PollOutcome] = [:]
            for await (source, outcome) in group { outcomes[source] = outcome }
            return outcomes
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

    private func playbackOrder(_ sources: [MurmurSource]) -> [MurmurSource] {
        guard let last = sources.firstIndex(where: { $0.id == lastPlayedSource }) else { return sources }
        return Array(sources.suffix(from: last + 1) + sources.prefix(through: last))
    }

    private func preparePlayback(_ event: EventCandidate, from scopes: Set<String>, using prepare: Prepare) -> PreparedPlayback? {
        guard let playback = prepare(event.data, event.expires) else { return nil }
        let key = event.id
        return PreparedPlayback(request: playback.request) { [history] resolve in
            history.begin(key, from: scopes)
            playback.start { result in
                history.finish(key, shown: result == .shown)
                resolve(result)
            }
        }
    }
}
