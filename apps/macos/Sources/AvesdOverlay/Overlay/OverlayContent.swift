import AvesdEnvironment
import Foundation

enum WeatherTransition: String, Decodable {
    case snowfall
    case clearingAfterRain = "clearing_after_rain"
    case risingWind = "rising_wind"

    var title: CatalogText {
        switch self {
        case .snowfall: OverlayText.weatherSnowfall
        case .clearingAfterRain: OverlayText.weatherClearingAfterRain
        case .risingWind: OverlayText.weatherRisingWind
        }
    }
}

struct OverlayContent {
    var isObservation = false
    var isNote = false
    var icon = "artwork"
    var headline = "", secondary = "", trailing = "", title = "", caption = "", accessibility = ""
    var routeDestination: String?, airlineCode: String?, airlineMark: String?
    typealias Row = (label: String, value: String)
    var rows: [Row] = []
    var detailLink: OverlayDetailLink?
}

struct OverlayPresentation: Decodable {
    private let presentation: Event
    private let detailTarget: OverlayDetailTarget?

    private enum Event: Decodable {
        case flyover(flight: Flight)
        case note(summary: String, detail: String?)
        case observation(place: Place, clock: Clock?, change: Change)
    }

    private struct Flight: Decodable {
        let barometricAltitudeFt, groundSpeedKt: Double?
        let aircraftId: String
        let origin, destination, originName, destinationName, callsign, aircraftType, model: String?
        let airlineCode, airlineMark, airlineName, flightNumber: String?
    }

    struct Place: Decodable {
        let place, timeZone: String
        let localName: String?
    }

    struct Clock: Decodable {
        let timestamp: TimeInterval
        let offsetSeconds: Int
    }

    struct TidePrediction: Decodable {
        let timestamp: TimeInterval
        let rangeM: Double?
    }

    enum Intensity: String, Decodable { case none, light, moderate, heavy }
    enum Trend: String, Decodable { case intensifying, easing, steady }
    enum BridgeLiftReason: Decodable {
        case riverTraffic, reported(text: String)
    }
    enum Change: Decodable {
        case raining
        case weather(transition: WeatherTransition)
        case rain(trend: Trend, previous: Intensity, current: Intensity)
        case rainReading(intensity: Intensity, previous: Bool)
        case sunriseSame(daylightMinutes: Int?)
        case sunriseEarlier(minutes: Int, daylightMinutes: Int?), sunriseLater(minutes: Int, daylightMinutes: Int?)
        case bridgeLift(identifier: String?, reason: BridgeLiftReason?, vessel: String?, direction: String?)
        case highToFalling(nextTide: TidePrediction?), lowToRising(nextTide: TidePrediction?)
        case lastTrain(line: String, destination: String, nextFirstInSeconds: Int?)
    }

    func localized(in bundle: Bundle = CatalogText.bundle, locale: Locale = .current) -> OverlayContent {
        let format = OverlayFormatting(bundle: bundle, locale: locale)
        var content: OverlayContent
        var weatherPlace: String?
        switch presentation {
        case .flyover(let flight):
            content = Self.flyover(flight, format: format)
        case .note(let summary, let detail):
            content = Self.note(summary: summary, detail: detail, format: format)
        case .observation(let place, let clock, let change):
            content = format.observation(place: place, clock: clock, change: change)
            weatherPlace = content.headline
        }
        content.detailLink = detailTarget?.link(weatherPlace: weatherPlace, text: format.text)
        return content
    }

    private static func flyover(_ flight: Flight, format: OverlayFormatting) -> OverlayContent {
        var content = OverlayContent()
        var additionalRows: [OverlayContent.Row] = []
        content.icon = "airline"
        if let destination = flight.destination, flight.origin == nil {
            content.headline = "→ " + destination
        } else {
            content.headline = flight.origin ?? flight.callsign ?? flight.aircraftId
            content.routeDestination = flight.destination
        }
        if let callsign = flight.callsign, callsign != content.headline { content.secondary = callsign }
        content.trailing = flight.aircraftType ?? ""
        content.airlineCode = flight.airlineCode ?? "✈"
        content.airlineMark = flight.airlineMark
        content.title = flight.airlineName ?? flight.aircraftId
        content.caption = flight.flightNumber ?? ""
        if let from = flight.originName { content.rows.append((format.text(OverlayText.flightFrom), from)) }
        if let to = flight.destinationName { content.rows.append((format.text(OverlayText.flightTo), to)) }
        if let model = flight.model { content.rows.append((format.text(OverlayText.flightAircraft), model)) }
        if let altitude = flight.barometricAltitudeFt {
            additionalRows.append((format.text(OverlayText.flightAltitude), format.measurement(altitude, UnitLength.feet)))
        }
        if let speed = flight.groundSpeedKt, speed >= 0 {
            additionalRows.append((format.text(OverlayText.flightGroundSpeed), format.measurement(speed, UnitSpeed.knots)))
        }
        let route: String? = switch (flight.originName ?? flight.origin, flight.destinationName ?? flight.destination) {
        case (let from?, let to?): format.text(OverlayText.flightSpokenRoute(from, to))
        case (let from?, nil): format.text(OverlayText.detailSpoken(format.text(OverlayText.flightFrom), from))
        case (nil, let to?): format.text(OverlayText.detailSpoken(format.text(OverlayText.flightTo), to))
        case (nil, nil): nil
        }
        let number = flight.flightNumber == flight.callsign ? nil : flight.flightNumber
        content.accessibility = [content.title, flight.callsign, number, route, flight.model ?? flight.aircraftType]
            .compactMap { $0 }.formatted(.list(type: .and).locale(format.locale))
        format.appendDetails(additionalRows, to: &content)
        return content
    }

    private static func note(summary: String, detail: String?, format: OverlayFormatting) -> OverlayContent {
        var content = OverlayContent()
        content.isNote = true
        content.headline = summary
        content.title = summary
        content.accessibility = summary
        if let detail {
            content.rows = [(format.text(OverlayText.noteDetail), detail)]
            content.accessibility = format.text(OverlayText.noteSpoken(summary, detail))
        }
        return content
    }
}

struct OverlayFormatting {
    let bundle: Bundle
    let locale: Locale

    func text(_ message: CatalogText) -> String {
        String(localized: message.resource(in: bundle, locale: locale))
    }

    func measurement<UnitType: Dimension>(_ value: Double, _ unit: UnitType, digits: Int = 0) -> String {
        Measurement(value: value, unit: unit).formatted(.measurement(
            width: .abbreviated, usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0...digits))
        ).locale(locale))
    }

    func appendDetails(_ rows: [OverlayContent.Row], to content: inout OverlayContent) {
        content.rows.append(contentsOf: rows)
        for row in rows {
            content.accessibility += " " + text(OverlayText.detailSpoken(row.label, row.value))
        }
    }
}
