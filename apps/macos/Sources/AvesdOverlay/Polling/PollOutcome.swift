import AvesdEnvironment
import Foundation

struct EventCandidate: Sendable {
    let id: String
    let data: Data
    let expires: TimeInterval?

    func isCurrent(at date: Date) -> Bool {
        expires.map { $0 > date.timeIntervalSince1970 } ?? true
    }
}

enum PollOutcome: Sendable {
    case event(EventCandidate), empty, retry(Date), failed(String)

    var summary: String {
        switch self {
        case .event: SettingsText.pollReceived.string
        case .empty: SettingsText.pollEmpty.string
        case .retry(let date): SettingsText.pollRetry(date.formatted()).string
        case .failed(let reason): reason
        }
    }
}
