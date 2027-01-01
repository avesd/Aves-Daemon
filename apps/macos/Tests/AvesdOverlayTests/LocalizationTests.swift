import AvesdEnvironment
import CAvesdCore
import Foundation
import Testing
@testable import AvesdOverlay

private func eventPresentation(_ json: String) throws -> OverlayPresentation {
    let options = AvesdOverlayOptions(seed: 1, hold_ms: 5000, width: 368, anchor_x: 65, reduced: true)
    return try Data(json.utf8).withUnsafeBytes { bytes in
        let data = bytes.bindMemory(to: UInt8.self)
        #expect(avesd_event_is_playable(data.baseAddress, data.count))
        let session = try #require(avesd_overlay_create(data.baseAddress, data.count, options))
        defer { avesd_overlay_destroy(session) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(OverlayPresentation.self, from: Data(String(cString: avesd_overlay_content(session)).utf8))
    }
}

@Test func localizedCatalogsRenderNativeEventPresentations() throws {
    func sunrise(minutes: Int) throws -> OverlayPresentation {
        try eventPresentation(#"{"id":"sun","kind":"sunrise","occurred_at":"2026-11-22T09:01:00Z","data":{"place":"Lisbon","time_zone":"Europe/Lisbon","minutes_later_than_yesterday":\#(minutes)}}"#)
    }
    func measuredRain(_ fields: String) throws -> OverlayContent {
        let presentation = try eventPresentation(#"{"id":"rain","kind":"rain","occurred_at":"2026-11-22T09:00:00Z","data":{"place":"Lisbon","time_zone":"Europe/Lisbon",\#(fields)}}"#)
        return presentation.localized(in: CatalogText.bundle(for: ["en"]), locale: Locale(identifier: "en"))
    }

    let chinese = CatalogText.bundle(for: ["zh-Hans"])
    let locale = Locale(identifier: "zh-Hans")
    for (sample, labels) in [
        ("flyover", ["气压高度", "地速"]), ("sunrise", ["白昼时长"]),
        ("bridge_lift", ["通行船舶", "航行方向"]), ("last_train", ["下次首班", "两班间隔"]),
        ("turning_tide", ["预计下次低潮", "预计潮差"]), ("turning_tide_rising", ["预计下次高潮", "预计潮差"])
    ] {
        let data = try eventFixture(sample)
        let panel = try eventPresentation(String(decoding: data, as: UTF8.self)).localized(in: chinese, locale: locale)
        if sample == "bridge_lift" {
            #expect(panel.accessibility.contains("桥面开启"))
        }
        for label in labels {
            let row = try #require(panel.rows.first { $0.label == label })
            #expect(!row.value.isEmpty && panel.accessibility.contains(row.value))
        }
    }

    let acrossClockChange = try eventPresentation(#"{"id":"train","kind":"last_train","occurred_at":"2026-10-24T22:30:00Z","data":{"place":"Berlin","time_zone":"Europe/Berlin","station":"Berlin","line":"IC","destination":"Koblenz","next_first_in_seconds":1209660}}"#)
    let service = acrossClockChange.localized(in: chinese, locale: Locale(identifier: "zh_Hans_CN"))
    let next = try #require(service.rows.first { $0.label == "下次首班" })
    #expect(next.value.contains("11月7日") && next.value.contains("23:31"))
    #expect(service.rows.first { $0.label == "两班间隔" }?.value == "14天1分钟")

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
    #expect(comparedRain.accessibility.contains("Light rain") && comparedRain.accessibility.contains("Heavy rain"))

    let partial = try eventPresentation(#"{"id":"flight","kind":"flyover","occurred_at":"2026-11-22T09:00:00Z","data":{"aircraft_id":"unknown","destination":"SYD","callsign":"UAL839","flight_number":"UA 839"}}"#)
        .localized(in: CatalogText.bundle(for: ["en"]), locale: Locale(identifier: "en"))
    #expect(partial.headline == "→ SYD" && partial.secondary == "UAL839" && partial.routeDestination == nil)
    #expect(partial.accessibility.contains("SYD") && partial.accessibility.contains("UA 839"))
    #expect(partial.detailLink == nil)

    let flight = try eventPresentation(String(decoding: eventFixture("flyover"), as: UTF8.self))
    let shower = try eventPresentation(String(decoding: eventFixture("rain"), as: UTF8.self))
    let train = try eventPresentation(String(decoding: eventFixture("last_train_unmarked"), as: UTF8.self)).localized()
    #expect(train.headline == "Central Station" && !train.trailing.isEmpty)
    #expect(train.rows.contains { $0.value.contains("Local") && $0.value.contains("West End") })
    for (language, menu, rain, spokenRain, one, two, withinMinute) in [
        ("en", "Settings…", "Raining", "Rain in", "1 minute later", "2 minutes earlier", "within a minute"),
        ("zh-Hans", "设置…", "正在下雨", "正在下雨", "晚 1 分钟", "早 2 分钟", "相差不到 1 分钟"),
        ("es-419", "Configuración…", "Está lloviendo", "Está lloviendo", "1 minuto después", "2 minutos antes", "menos de un minuto"),
        ("ja", "設定…", "雨が降っています", "雨が降っています", "1分遅め", "2分早め", "差は1分未満")
    ] {
        let bundle = CatalogText.bundle(for: [language])
        let locale = Locale(identifier: language)
        #expect(String(localized: SettingsText.menuSettings.resource(in: bundle, locale: locale)) == menu)
        let cacheCount = String(localized: SettingsText.cacheCount(2, "8 KB").resource(in: bundle, locale: locale))
        #expect(cacheCount.contains("2") && cacheCount.contains("8 KB"))
        #expect(flight.localized(in: bundle, locale: locale).caption == "UA 839")
        let renderedRain = shower.localized(in: bundle, locale: locale)
        #expect(renderedRain.secondary == rain && renderedRain.accessibility.contains(spokenRain))
        let within = try sunrise(minutes: 0).localized(in: bundle, locale: locale)
        #expect(within.rows.last?.value.contains(withinMinute) == true)
        #expect(within.accessibility.contains(withinMinute))
        let later = try sunrise(minutes: 1).localized(in: bundle, locale: locale)
        let earlier = try sunrise(minutes: -2).localized(in: bundle, locale: locale)
        #expect(later.rows.last?.value.contains(one) == true)
        #expect(earlier.rows.last?.value.contains(two) == true)
        #expect(later.accessibility.contains(one) && earlier.accessibility.contains(two))
    }
}

@Test func compactPlaceNamesUseTheAppLanguageAndPreserveCustomAliases() throws {
    let train = try eventPresentation(String(decoding: eventFixture("last_train"), as: UTF8.self))
    for (language, name) in [("en", "Ueno Station"), ("zh-Hans", "东京"), ("es-419", "Estación de Ueno"), ("ja", "上野駅")] {
        let panel = train.localized(in: CatalogText.bundle(for: [language]), locale: Locale(identifier: language))
        #expect(panel.headline == name)
    }
    let wind = try eventPresentation(String(decoding: eventFixture("rising_wind"), as: UTF8.self))
    let spanish = wind.localized(in: CatalogText.bundle(for: ["es-419"]), locale: Locale(identifier: "es-419"))
    #expect(spanish.headline == "Singapur")
    let custom = try eventPresentation(#"{"id":"rain","kind":"rain","occurred_at":"2026-11-22T09:00:00Z","data":{"place":"Kyoto, Japan","local_name":"My garden","time_zone":"Asia/Tokyo"}}"#)
    #expect(custom.localized(in: CatalogText.bundle(for: ["ja"]), locale: Locale(identifier: "ja")).headline == "My garden")
}

@Test func bridgeLiftDictionariesDescribeReportedPassage() throws {
    func bridge(_ fields: String) throws -> OverlayPresentation {
        try eventPresentation(#"{"id":"lift","kind":"bridge_lift","occurred_at":"2026-11-22T15:40:00Z","data":{"place":"London","time_zone":"Europe/London","bridge":"Tower Bridge",\#(fields)}}"#)
    }
    let traffic = try bridge(#""reason":"river traffic","vessel":" Vessel ","direction":"downriver""#)
    let unnamed = try bridge(#""reason":"Vessel","vessel":"  ","direction":"unknown""#)
    let named = try eventPresentation(String(decoding: eventFixture("bridge_lift"), as: UTF8.self))
    let custom = try bridge(#""reason":"Harbour inspection","vessel":"Étoile""#)
    for (language, passage, downriver, upriver) in [
        ("en", "Bridge opening for river traffic", "Downriver", "Upriver"),
        ("zh-Hans", "为船只通行开桥", "向下游", "向上游"),
        ("es-419", "El puente se abre para dejar pasar embarcaciones", "Río abajo", "Río arriba"),
        ("ja", "船舶の通航のため開橋", "下流へ", "上流へ")
    ] {
        let bundle = CatalogText.bundle(for: [language])
        let locale = Locale(identifier: language)
        let generic = traffic.localized(in: bundle, locale: locale)
        #expect(generic.title == "Tower Bridge · London")
        #expect(generic.accessibility.contains("Tower Bridge"))
        #expect(generic.rows.dropFirst().map(\.value) == [passage, downriver])
        #expect(generic.accessibility.contains(passage) && generic.accessibility.contains(downriver))
        let placeholder = unnamed.localized(in: bundle, locale: locale)
        #expect(placeholder.rows.dropFirst().map(\.value) == [passage])
        let ship = named.localized(in: bundle, locale: locale)
        #expect(ship.title == "Tower Bridge, London")
        #expect(ship.rows.dropFirst().map(\.value) == ["Dixie Queen", upriver])
        #expect(ship.accessibility.components(separatedBy: "Dixie Queen").count == 2 && ship.accessibility.contains(upriver))
        let report = custom.localized(in: bundle, locale: locale)
        #expect(report.rows.dropFirst().first?.value.contains("Harbour inspection") == true && report.rows.last?.value == "Étoile")
        #expect(report.accessibility.contains("Harbour inspection") && report.accessibility.contains("Étoile"))
    }
}

@Test func detailLinksUseTheOccurrenceAndTolerateMissingReferences() throws {
    let chinese = CatalogText.bundle(for: ["zh-Hans"])
    func link(_ sample: String, edit: (inout [String: Any]) -> Void = { _ in }) throws -> OverlayDetailLink? {
        let record = try JSONSerialization.jsonObject(with: eventFixture(sample))
        var event = try #require(record as? [String: Any])
        edit(&event)
        let json = try JSONSerialization.data(withJSONObject: event)
        return try eventPresentation(String(decoding: json, as: UTF8.self))
            .localized(in: chinese, locale: Locale(identifier: "zh-Hans")).detailLink
    }

    let weather = try #require(try link("rain"))
    #expect(weather.title == "查看京都天气")
    #expect(weather.url.absoluteString == "weather://weather.apple.com/?lat=35.0116&long=135.7681")
    #expect(weather.fallbackURL?.absoluteString == "https://www.windy.com/35.0116/135.7681")
    #expect(try link("flyover")?.url.absoluteString == "https://adsb.lol/?icao=a1b2c3")
    #expect(try link("bridge_lift")?.url.absoluteString == "https://www.towerbridge.org.uk/bridge-lifts")
    let seaway = try link("bridge_lift") { $0["detail_ref"] = ["kind": "seaway_region", "region": "montreal_south_shore"] }
    #expect(seaway?.url.absoluteString == "https://seaway-greatlakes.com/bridgestatus/detailsmai?key=BridgeM")
    let tide = try link("turning_tide") { $0["detail_ref"] = ["kind": "noaa_station", "station_id": "9414290"] }
    #expect(tide?.url.absoluteString == "https://tidesandcurrents.noaa.gov/waterlevels.html?id=9414290")
    let sun = try link("sunrise") {
        $0["occurred_at"] = "2026-11-21T21:23:18Z"
        $0["data"] = ["place": "Tokyo", "time_zone": "Asia/Tokyo", "minutes_later_than_yesterday": 1]
        $0["detail_ref"] = ["kind": "coordinates", "latitude": 35.65, "longitude": 139.74]
    }
    #expect(sun?.url.fragment == "/35.65,139.74,12/2026.11.22/06:23/1/0")
    let station = try #require(try link("last_train") {
        $0["data"] = ["place": "Berlin", "time_zone": "Europe/Berlin", "station": "A+B & C", "line": "RE", "destination": "D"]
        $0["detail_ref"] = ["kind": "coordinates", "latitude": 52.5, "longitude": 13.4]
    })
    let components = try #require(URLComponents(url: station.url, resolvingAgainstBaseURL: false))
    #expect(components.percentEncodedQuery?.contains("q=A%2BB") == true)
    #expect(components.queryItems == [URLQueryItem(name: "q", value: "A+B & C"), URLQueryItem(name: "ll", value: "52.5,13.4")])
    #expect(try link("last_train")?.url.host == "maps.apple.com")
    for reference: Any? in [nil, ["kind": "future"], ["kind": "tower_bridge"],
                            ["kind": "coordinates", "latitude": "bad"], ["kind": "coordinates", "latitude": 91, "longitude": 0]] {
        let result = try link("rain") { $0["detail_ref"] = reference }
        #expect(result == nil)
    }
    #expect(try link("note") == nil)
}

@MainActor
@Test func fixedSourceUsesLocalizedNameUntilRenamed() async throws {
    try await withDefaults { defaults in
        let address = "https://example.test/notes"
        let preferences = DaemonPreferences(defaults: defaults)
        preferences.sources = [MurmurSource(name: nil, address: address, mode: .fixed)]
        let source = try #require(preferences.sources.first)
        #expect(source.mode == .fixed && source.address == address && source.enabled)
        preferences.sources[0].address = "https://example.test/changed"
        let reloaded = DaemonPreferences(defaults: defaults)
        let saved = try #require(reloaded.sources.first)
        let zh = CatalogText.bundle(for: ["zh-CN"])
        let es = CatalogText.bundle(for: ["es-MX"])
        #expect(saved.id == source.id && saved.name == nil)
        #expect(saved.displayName(in: zh) == "自定义 Murmur")
        #expect(saved.displayName(in: es) == "Murmur personalizado")

        reloaded.sources[0].name = "Custom Murmur"
        let named = try #require(DaemonPreferences(defaults: defaults).sources.first)
        #expect(named.displayName(in: zh) == "Custom Murmur")
    }
}
