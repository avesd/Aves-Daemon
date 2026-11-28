import AvesdEnvironment
import CAvesdCore
import Foundation

enum OverlayPreview: CaseIterable {
    case flyover, rain, snowfall, clearingAfterRain, risingWind
    case sunrise, bridgeLift, turningTide, lastTrain

    var descriptor: (id: Int, title: CatalogText, kind: String) {
        switch self {
        case .flyover: (AVESD_PREVIEW_FLYOVER, SettingsText.displayFlyover, "flyover")
        case .rain: (AVESD_PREVIEW_RAIN, OverlayText.rainCurrent, "rain")
        case .snowfall: (AVESD_PREVIEW_SNOWFALL, WeatherTransition.snowfall.title, "weather")
        case .clearingAfterRain: (AVESD_PREVIEW_CLEARING_AFTER_RAIN, WeatherTransition.clearingAfterRain.title, "weather")
        case .risingWind: (AVESD_PREVIEW_RISING_WIND, WeatherTransition.risingWind.title, "weather")
        case .sunrise: (AVESD_PREVIEW_SUNRISE, OverlayText.sunriseSummary, "sunrise")
        case .bridgeLift: (AVESD_PREVIEW_BRIDGE_LIFT, OverlayText.bridgeSummary, "bridge_lift")
        case .turningTide: (AVESD_PREVIEW_TURNING_TIDE, OverlayText.tideHighSummary, "turning_tide")
        case .lastTrain: (AVESD_PREVIEW_LAST_TRAIN, OverlayText.trainSummary, "last_train")
        }
    }

    var variants: [String] { Self.variantsByEvent[self] ?? [] }

    private static let variantsByEvent: [Self: [String]] = Dictionary(uniqueKeysWithValues: allCases.map { event in
        var keys: [String] = []
        while true {
            let view = avesd_overlay_preview_variant_key(UInt32(event.descriptor.id), keys.count)
            guard let bytes = view.data else { break }
            keys.append(String(decoding: UnsafeBufferPointer(start: bytes, count: view.len), as: UTF8.self))
        }
        return (event, keys)
    })

    static func variantTitle(_ key: String, in bundle: Bundle = CatalogText.bundle) -> String {
        bundle.localizedString(forKey: "illustration." + key, value: nil, table: "Settings")
    }

    func makeSession(variant: String?, options: AvesdOverlayOptions) -> OpaquePointer? {
        let id = UInt32(descriptor.id)
        if let variant { return variant.withCString { avesd_overlay_preview_named(id, $0, options) } }
        return avesd_overlay_preview(id, options)
    }
}
