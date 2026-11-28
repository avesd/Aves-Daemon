import AvesdEnvironment
import CAvesdCore
import Foundation
import Testing
@testable import AvesdOverlay

@Test func localizedCatalogsRenderNativeEventPresentations() throws {
    let options = AvesdOverlayOptions(seed: 1, hold_ms: 5000, width: 368, anchor_x: 65, reduced: true)
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    func presentation(_ pointer: OpaquePointer?) throws -> OverlayPresentation {
        let session = try #require(pointer)
        defer { avesd_overlay_destroy(session) }
        return try decoder.decode(OverlayPresentation.self, from: Data(String(cString: avesd_overlay_content(session)).utf8))
    }
    let previews = try OverlayPreview.allCases.map { sample in
        try presentation(avesd_overlay_preview(UInt32(sample.descriptor.id), options))
    }
    func eventPresentation(_ json: String) throws -> OverlayPresentation {
        try Data(json.utf8).withUnsafeBytes { bytes in
            let data = bytes.bindMemory(to: UInt8.self)
            #expect(avesd_event_is_playable(data.baseAddress, data.count))
            return try presentation(avesd_overlay_create(data.baseAddress, data.count, options))
        }
    }
    func sunrise(minutes: Int) throws -> OverlayPresentation {
        try eventPresentation(#"{"id":"sun","kind":"sunrise","occurred_at":"2026-11-22T09:01:00Z","data":{"place":"Lisbon","time_zone":"Europe/Lisbon","minutes_later_than_yesterday":\#(minutes)}}"#)
    }
    func measuredRain(_ fields: String) throws -> OverlayContent {
        let presentation = try eventPresentation(#"{"id":"rain","kind":"rain","occurred_at":"2026-11-22T09:00:00Z","data":{"place":"Lisbon","time_zone":"Europe/Lisbon",\#(fields)}}"#)
        return presentation.localized(in: CatalogText.bundle(for: ["en"]), locale: Locale(identifier: "en"))
    }

    let earlierRain = try measuredRain(#""previous_intensity":"light""#)
    #expect(earlierRain.icon == "rain")
    #expect(earlierRain.secondary == "Rain")
    #expect(earlierRain.rows.last?.value == "Previous intensity: Light rain")
    #expect(earlierRain.accessibility.contains("Previous intensity: Light rain"))
    let currentRain = try measuredRain(#""current_intensity":"none""#)
    #expect(currentRain.icon == "rain")
    #expect(currentRain.secondary == "No rain")
    #expect(currentRain.rows.last?.value == "No rain")
    #expect(currentRain.accessibility.contains("No rain"))
    let comparedRain = try measuredRain(#""previous_intensity":"light","current_intensity":"heavy""#)
    #expect(comparedRain.secondary == "Rain intensifying")
    #expect(comparedRain.accessibility.contains("Rain intensifying"))

    for (language, menu, rain, spokenRain, sample, one, two, withinMinute) in [
        ("en", "Settings…", "Raining", "Rain in", "Sample event.", "1 minute later", "2 minutes earlier", "within a minute"),
        ("zh-Hans", "设置…", "正在下雨", "正在下雨", "这是示例事件。", "晚 1 分钟", "早 2 分钟", "相差不到 1 分钟"),
        ("es-419", "Configuración…", "Está lloviendo", "Está lloviendo", "Evento de ejemplo.", "1 minuto después", "2 minutos antes", "menos de un minuto")
    ] {
        let bundle = CatalogText.bundle(for: [language])
        let locale = Locale(identifier: language)
        #expect(String(localized: SettingsText.menuSettings.resource(in: bundle, locale: locale)) == menu)
        let cacheCount = String(localized: SettingsText.cacheCount(2, "8 KB").resource(in: bundle, locale: locale))
        #expect(cacheCount.contains("2") && cacheCount.contains("8 KB"))
        for key in Set(OverlayPreview.allCases.flatMap(\.variants)) {
            #expect(OverlayPreview.variantTitle(key, in: bundle) != "illustration." + key)
        }
        let rendered = previews.map { $0.localized(in: bundle, locale: locale) }
        #expect(rendered.allSatisfy { !$0.headline.isEmpty && $0.accessibility.hasSuffix(sample) })
        #expect(rendered[0].caption == "UA 839")
        #expect(rendered[1].secondary == rain)
        #expect(rendered[1].accessibility.contains(spokenRain))
        let within = try sunrise(minutes: 0).localized(in: bundle, locale: locale)
        #expect(within.rows.last?.value.contains(withinMinute) == true)
        #expect(within.accessibility.contains(withinMinute))
        let later = try sunrise(minutes: 1).localized(in: bundle, locale: locale)
        let earlier = try sunrise(minutes: -2).localized(in: bundle, locale: locale)
        #expect(!later.accessibility.contains(sample) && !earlier.accessibility.contains(sample))
        #expect(later.rows.last?.value.contains(one) == true)
        #expect(earlier.rows.last?.value.contains(two) == true)
        #expect(later.accessibility.contains(one) && earlier.accessibility.contains(two))
    }
}

@MainActor
@Test func migratedSourceUsesLocalizedNameUntilRenamed() async throws {
    try await withDefaults { defaults in
        let address = "https://example.test/legacy"
        defaults.set(address, forKey: "eventPollingURL")
        let preferences = DaemonPreferences(defaults: defaults)
        let source = try #require(preferences.sources.first)
        #expect(source.mode == .fixed && source.address == address && source.enabled)
        preferences.sources[0].address = "https://example.test/changed"
        let reloaded = DaemonPreferences(defaults: defaults)
        let migrated = try #require(reloaded.sources.first)
        let zh = CatalogText.bundle(for: ["zh-CN"])
        let es = CatalogText.bundle(for: ["es-MX"])
        #expect(migrated.id == source.id && migrated.name == nil)
        #expect(migrated.displayName(in: zh) == "自定义 Murmur")
        #expect(migrated.displayName(in: es) == "Murmur personalizado")

        reloaded.sources[0].name = "Custom Murmur"
        let named = try #require(DaemonPreferences(defaults: defaults).sources.first)
        #expect(named.displayName(in: zh) == "Custom Murmur")
    }
}
