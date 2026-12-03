import Foundation

@MainActor
final class PlaybackHistory {
    enum Availability { case unplayed, pending, played }

    private let defaults: UserDefaults
    private var playedChanged = false
    private var sourcesChanged = false
    private var played: [Data: Date] {
        didSet { playedChanged = true }
    }
    private var playedBySource: [String: [Data: Date]] {
        didSet { sourcesChanged = true }
    }
    private var pendingSources: [Data: Set<String>] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let decoder = PropertyListDecoder()
        let playedKey = "recentlyPlayedEvents"
        let sourceKey = "playedEventsBySource"
        played = (defaults.data(forKey: playedKey).flatMap { try? decoder.decode([Data: Date].self, from: $0) })
            ?? Self.byteKeys(defaults.dictionary(forKey: playedKey) as? [String: Date] ?? [:])
        playedBySource = (defaults.data(forKey: sourceKey).flatMap { try? decoder.decode([String: [Data: Date]].self, from: $0) })
            ?? (defaults.dictionary(forKey: sourceKey) as? [String: [String: Date]] ?? [:]).mapValues(Self.byteKeys)
    }

    private static func byteKeys(_ legacy: [String: Date]) -> [Data: Date] {
        Dictionary(uniqueKeysWithValues: legacy.map { (Data($0.key.utf8), $0.value) })
    }

    var allPlayedIDs: Set<Data> { Set(played.keys) }

    func playedIDs(from scope: String) -> [String] {
        (playedBySource[scope] ?? [:])
            .sorted { $0.value == $1.value ? $0.key.lexicographicallyPrecedes($1.key) : $0.value > $1.value }
            .map { String(decoding: $0.key, as: UTF8.self) }
    }

    func registerSupplier(_ scope: String, for id: Data) -> Availability {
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

    func begin(_ id: Data, from scopes: Set<String>) {
        pendingSources[id] = scopes
    }

    func finish(_ id: Data, shown: Bool) {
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
        if playedChanged, let data = try? PropertyListEncoder().encode(played) {
            defaults.set(data, forKey: "recentlyPlayedEvents")
            playedChanged = false
        }
        if sourcesChanged, let data = try? PropertyListEncoder().encode(playedBySource) {
            defaults.set(data, forKey: "playedEventsBySource")
            sourcesChanged = false
        }
    }
}
