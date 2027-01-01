import AvesdEnvironment
import Foundation

struct MurmurSource: Codable, Identifiable, Equatable, Sendable {
    enum Mode: String, Codable, CaseIterable { case regional, fixed, local }
    var id = UUID()
    var name: String?
    var address: String
    var mode: Mode
    var enabled = true

    static let official = MurmurSource(name: "Murmur", address: "https://murmur-api.avesd.ai", mode: .regional)

    static let local = MurmurSource(id: UUID(uuidString: "1FE1DA74-556B-4C3F-905B-B3C3C0542535")!,
                                    name: nil, address: "", mode: .local)

    var displayName: String { displayName(in: CatalogText.bundle) }

    func displayName(in bundle: Bundle) -> String {
        if mode == .local { return String(localized: SettingsText.serverTitle.resource(in: bundle)) }
        return name ?? String(localized: SettingsText.sourceCustom.resource(in: bundle))
    }

    func resolvedAddress(localServerURL: URL) -> String {
        mode == .local ? localServerURL.absoluteString : address
    }

    enum AddressError: Error {
        case invalid, fragment, regionalQuery
        var message: CatalogText {
            switch self {
            case .invalid: SettingsText.sourceInvalidURL
            case .fragment: SettingsText.sourceFragment
            case .regionalQuery: SettingsText.sourceQuery
            }
        }
    }

    var validatedAddress: Result<URL, AddressError> {
        guard let components = URLComponents(string: address),
              let scheme = components.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = components.host, !host.isEmpty, let url = components.url else { return .failure(.invalid) }
        guard components.fragment == nil else { return .failure(.fragment) }
        guard mode == .fixed || components.query == nil else { return .failure(.regionalQuery) }
        return .success(url)
    }

    var configuredURL: URL? { try? validatedAddress.get() }

    func destination(cell: String?, localServerURL: URL) -> PollDestination? {
        guard enabled else { return nil }
        if mode == .local { return PollDestination(id: id, url: localServerURL, isLocal: true) }
        guard let url = configuredURL else { return nil }
        if mode == .fixed { return PollDestination(id: id, url: url, isLocal: false) }
        guard let cell else { return nil }
        return PollDestination(id: id, url: url.appendingPathComponent("v1/regions/\(cell)/event"), isLocal: false)
    }
}

struct PollDestination: Hashable, Sendable {
    let id: UUID
    let url: URL
    let isLocal: Bool

    var historyScope: String {
        "\(id)/\(url.scheme ?? "")/\(url.host ?? "")/\(url.port ?? -1)"
    }
}
