import AvesdEnvironment
import Foundation

struct MurmurHTTPClient: Sendable {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    let fetch: Fetch

    func poll(_ url: URL, played: [String]) async -> PollOutcome {
        let request = URLRequest(url: PlayedQuery.adding(played, to: url), cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 30)
        struct Header: Decodable { let id: String }
        do {
            let (data, response) = try await fetch(request)
            guard let http = response as? HTTPURLResponse else { return .failed(SettingsText.pollInvalidResponse.string) }
            switch http.statusCode {
            case 200:
                guard let event = try? JSONDecoder().decode(Header.self, from: data),
                      EventCandidate.isPlayable(data) else {
                    return .failed(SettingsText.pollInvalidEvent.string)
                }
                return .event(EventCandidate(id: Data(event.id.utf8), data: data, expires: nil))
            case 204: return .empty
            case 503, 429:
                if let header = http.value(forHTTPHeaderField: "Retry-After") {
                    let now = Date()
                    let delay = retryDelay(header, now: now)
                    if delay > 0 { return .retry(now.addingTimeInterval(delay)) }
                }
                fallthrough
            default: return .failed("HTTP \(http.statusCode)")
            }
        } catch { return .failed(error.localizedDescription) }
    }

    private func retryDelay(_ header: String, now: Date) -> TimeInterval {
        let value = header.trimmingCharacters(in: .whitespaces)
        // Keep even an oversized upstream delay representable by the sleep clock.
        let limit = TimeInterval(UInt32.max)
        if !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }) {
            return min(TimeInterval(value) ?? limit, limit)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["EEE, dd MMM yyyy HH:mm:ss 'GMT'", "EEEE, dd-MMM-yy HH:mm:ss 'GMT'", "EEE MMM d HH:mm:ss yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) {
                return min(max(0, date.timeIntervalSince(now)), limit)
            }
        }
        return 0
    }
}
