import Foundation

enum PlayedQuery {
    static let maximumIDBytes = 256
    private static let maximumCount = 64

    static func ids(in address: URLComponents) -> [String]? {
        var query = address
        query.percentEncodedQuery = query.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        let ids = (query.queryItems ?? []).filter { $0.name == "played" }.map { $0.value ?? "" }
        guard ids.count <= maximumCount, ids.allSatisfy({ $0.utf8.count <= maximumIDBytes }) else { return nil }
        return ids
    }

    static func adding(_ played: [String], to url: URL) -> URL {
        guard var address = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }

        var remaining = maximumCount
        let encodedItems = address.percentEncodedQueryItems ?? []
        let retained = zip(encodedItems, address.queryItems ?? []).compactMap { encoded, item -> URLQueryItem? in
            guard item.name == "played" else { return encoded }
            if encoded.value != nil && item.value == nil { return nil }
            guard remaining > 0, (item.value ?? "").utf8.count <= maximumIDBytes else { return nil }
            remaining -= 1
            return encoded
        }
        if retained.count != encodedItems.count {
            address.percentEncodedQueryItems = retained.isEmpty ? nil : retained
        }

        let history = played.lazy.filter { $0.utf8.count <= maximumIDBytes }.prefix(remaining)
        if !history.isEmpty {
            var query = URLComponents()
            query.queryItems = history.map { URLQueryItem(name: "played", value: $0) }
            // Murmur decodes '+' as a space in a query. Encode literal plus signs in new IDs.
            let encodedHistory = query.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            address.percentEncodedQuery = [address.percentEncodedQuery, encodedHistory].compactMap { $0 }
                .filter { !$0.isEmpty }.joined(separator: "&")
        }
        return address.url ?? url
    }
}
