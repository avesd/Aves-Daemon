import AvesdEnvironment
import CAvesdCore
import Foundation

struct EventCandidate: Sendable {
    // Preserve byte-distinct IDs even when Swift considers their strings equivalent.
    let id: Data
    let data: Data
    let expires: TimeInterval?

    static func isPlayable(_ data: Data) -> Bool {
        data.withUnsafeBytes { avesd_event_is_playable($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
    }

    func isCurrent(at date: Date) -> Bool {
        expires.map { $0 > date.timeIntervalSince1970 } ?? true
    }
}

enum PollOutcome: Sendable {
    case event(EventCandidate), empty, retry(Date), failed(String)
}

enum PollStatus: Equatable {
    case received, played, unavailable, empty, retry(Date), failed(String)

    var retryAfter: Date? {
        if case .retry(let date) = self { return date }
        return nil
    }

    func summary(at now: Date) -> String {
        switch self {
        case .received: SettingsText.pollReceived.string
        case .played: SettingsText.pollPlayed.string
        case .unavailable: SettingsText.pollUnavailable.string
        case .empty: SettingsText.pollEmpty.string
        case .retry(let date): date > now ? SettingsText.pollRetry(date.formatted()).string : SettingsText.sourceWaiting.string
        case .failed(let reason): reason
        }
    }
}
