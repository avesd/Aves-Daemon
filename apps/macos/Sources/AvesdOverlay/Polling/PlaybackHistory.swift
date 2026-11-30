import Foundation

@MainActor
final class PlaybackHistory {
    enum Availability { case unplayed, pending, played }

    private let defaults: UserDefaults
    private var playedChanged = false
    private var sourcesChanged = false
    private var played: [String: Date] {
        didSet { playedChanged = true }
    }
    private var playedBySource: [String: [String: Date]] {
        didSet { sourcesChanged = true }
    }
    private var pendingSources: [String: Set<String>] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        played = defaults.dictionary(forKey: "recentlyPlayedEvents") as? [String: Date] ?? [:]
        playedBySource = defaults.dictionary(forKey: "playedEventsBySource") as? [String: [String: Date]] ?? [:]
    }

    var allPlayedIDs: Set<String> { Set(played.keys) }

    func playedIDs(from scope: String) -> [String] {
        (playedBySource[scope] ?? [:])
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map(\.key)
    }

    func registerSupplier(_ scope: String, for id: String) -> Availability {
        if let date = played[id] {
            if playedBySource[scope]?[id] != date { playedBySource[scope, default: [:]][id] = date }
            return .played
        }
        if pendingSources[id] != nil {
            pendingSources[id]?.insert(scope)
            return .pending
        }
        return .unplayed
    }

    func begin(_ id: String, from scopes: Set<String>) {
        pendingSources[id] = scopes
    }

    func finish(_ id: String, shown: Bool) {
        let suppliers = pendingSources.removeValue(forKey: id) ?? []
        guard shown else { return }
        let date = Date()
        played[id] = date
        for scope in suppliers { playedBySource[scope, default: [:]][id] = date }
        saveIfNeeded()
    }

    func prune() {
        let cutoff = Date().addingTimeInterval(-3 * 60 * 60)
        if played.values.contains(where: { $0 <= cutoff }) {
            played = played.filter { $0.value > cutoff }
        }
        for (scope, entries) in playedBySource where entries.isEmpty || entries.values.contains(where: { $0 <= cutoff }) {
            let recent = entries.filter { $0.value > cutoff }
            playedBySource[scope] = recent.isEmpty ? nil : recent
        }
    }

    func saveIfNeeded() {
        if playedChanged {
            defaults.set(played, forKey: "recentlyPlayedEvents")
            playedChanged = false
        }
        if sourcesChanged {
            defaults.set(playedBySource, forKey: "playedEventsBySource")
            sourcesChanged = false
        }
    }
}
