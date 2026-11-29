import AppKit
import AvesdEnvironment

struct OverlayDetailLink: Equatable {
    let title: String
    let url: URL
    let fallbackURL: URL?

    @MainActor
    func open(using openURL: (URL) async throws -> Void = { url in
        _ = try await NSWorkspace.shared.open(url, configuration: .init())
    }) async {
        do {
            try await openURL(url)
        } catch {
            let failure = error as NSError
            guard let fallbackURL,
                  !(failure.domain == NSCocoaErrorDomain && failure.code == NSUserCancelledError),
                  !(failure.domain == NSOSStatusErrorDomain && failure.code == Int(userCanceledErr)) else { return }
            try? await openURL(fallbackURL)
        }
    }
}

enum OverlayDetailTarget: Decodable {
    enum MapLabel: String, Decodable { case bridge, station }
    enum WebLabel: String, Decodable {
        case aircraft, sunPath, bridgeSchedule, bridgeStatus, tideChart

        var title: CatalogText {
            switch self {
            case .aircraft: OverlayText.detailLinkAircraft
            case .sunPath: OverlayText.detailLinkSunPath
            case .bridgeSchedule: OverlayText.detailLinkBridgeSchedule
            case .bridgeStatus: OverlayText.detailLinkBridgeStatus
            case .tideChart: OverlayText.detailLinkTideChart
            }
        }
    }

    case weather(latitude: Double, longitude: Double)
    case map(label: MapLabel, name: String, latitude: Double, longitude: Double)
    case stationSearch(query: String)
    case web(label: WebLabel, url: URL)

    func link(weatherPlace: String?, text: (CatalogText) -> String) -> OverlayDetailLink? {
        let title: CatalogText
        let url: URL?
        var fallbackURL: URL?
        switch self {
        case .weather(let latitude, let longitude):
            if let place = weatherPlace?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                title = OverlayText.detailLinkWeather(place)
            } else {
                title = OverlayText.detailLinkLocalWeather
            }
            url = URL(string: "weather://weather.apple.com/?lat=\(latitude)&long=\(longitude)")
            fallbackURL = URL(string: "https://www.windy.com/\(latitude)/\(longitude)")
        case .map(let label, let name, let latitude, let longitude):
            title = label == .bridge ? OverlayText.detailLinkBridgeMap : OverlayText.detailLinkStation
            url = Self.mapsURL(query: name, coordinate: "\(latitude),\(longitude)")
        case .stationSearch(let query):
            title = OverlayText.detailLinkStation
            url = Self.mapsURL(query: query)
        case .web(let label, let page):
            title = label.title
            url = page
        }
        guard let url else { return nil }
        return OverlayDetailLink(title: text(title), url: url, fallbackURL: fallbackURL)
    }

    private static func mapsURL(query: String, coordinate: String? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = "/"
        var items = [URLQueryItem(name: "q", value: query)]
        if let coordinate { items.append(URLQueryItem(name: "ll", value: coordinate)) }
        components.queryItems = items
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}
