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
    var icon = "artwork"
    var headline = "", secondary = "", trailing = "", title = "", caption = "", accessibility = ""
    var routeDestination: String?, airlineCode: String?, airlineMark: String?
    var rows: [(label: String, value: String)] = []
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

    private struct Place: Decodable {
        let place, timeZone: String
        let localName: String?
    }

    private struct Clock: Decodable {
        let timestamp: TimeInterval
        let offsetSeconds: Int
    }

    private struct TidePrediction: Decodable {
        let timestamp: TimeInterval
        let rangeM: Double?
    }

    private enum Intensity: String, Decodable { case none, light, moderate, heavy }
    private enum Trend: String, Decodable { case intensifying, easing, steady }
    private enum BridgeLiftReason: Decodable {
        case riverTraffic, reported(text: String)
    }
    private enum Change: Decodable {
        case raining
        case weather(transition: WeatherTransition)
        case rain(trend: Trend, previous: Intensity, current: Intensity)
        case rainReading(intensity: Intensity, previous: Bool)
        case sunriseSame(daylightMinutes: Int?)
        case sunriseEarlier(minutes: Int, daylightMinutes: Int?), sunriseLater(minutes: Int, daylightMinutes: Int?)
        case bridgeLift(reason: BridgeLiftReason?, vessel: String?, direction: String?)
        case highToFalling(nextTide: TidePrediction?), lowToRising(nextTide: TidePrediction?)
        case lastTrain(line: String, destination: String, nextFirstInSeconds: Int?)
    }

    func localized(in bundle: Bundle = CatalogText.bundle, locale: Locale = .current) -> OverlayContent {
        func text(_ message: CatalogText) -> String {
            String(localized: message.resource(in: bundle, locale: locale))
        }
        func intensity(_ value: Intensity) -> String {
            switch value {
            case .none: text(OverlayText.rainIntensityNone)
            case .light: text(OverlayText.rainIntensityLight)
            case .moderate: text(OverlayText.rainIntensityModerate)
            case .heavy: text(OverlayText.rainIntensityHeavy)
            }
        }

        func measurement<UnitType: Dimension>(_ value: Double, _ unit: UnitType, digits: Int = 0) -> String {
            Measurement(value: value, unit: unit).formatted(.measurement(
                width: .abbreviated, usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(0...digits))
            ).locale(locale))
        }

        var content = OverlayContent()
        var extraRows: [(label: String, value: String)] = []
        switch presentation {
        case .flyover(let flight):
            content.icon = "airline"
            content.headline = flight.origin ?? flight.callsign ?? flight.aircraftId
            content.routeDestination = flight.destination
            if let callsign = flight.callsign, callsign != content.headline { content.secondary = callsign }
            content.trailing = flight.aircraftType ?? ""
            content.airlineCode = flight.airlineCode ?? "✈"
            content.airlineMark = flight.airlineMark
            content.title = flight.airlineName ?? flight.aircraftId
            content.caption = flight.flightNumber ?? ""
            if let from = flight.originName { content.rows.append((text(OverlayText.flightFrom), from)) }
            if let to = flight.destinationName { content.rows.append((text(OverlayText.flightTo), to)) }
            if let model = flight.model { content.rows.append((text(OverlayText.flightAircraft), model)) }
            if let altitude = flight.barometricAltitudeFt {
                extraRows.append((text(OverlayText.flightAltitude), measurement(altitude, UnitLength.feet)))
            }
            if let speed = flight.groundSpeedKt, speed >= 0 {
                extraRows.append((text(OverlayText.flightGroundSpeed), measurement(speed, UnitSpeed.knots)))
            }
            var route: String?
            if let from = flight.originName, let to = flight.destinationName {
                route = text(OverlayText.flightSpokenRoute(from, to))
            }
            content.accessibility = [content.title, flight.callsign, route, flight.model]
                .compactMap { $0 }.formatted(.list(type: .and).locale(locale))
        case .note(let summary, let detail):
            content.headline = summary
            content.title = summary
            content.accessibility = summary
            if let detail {
                content.rows = [(text(OverlayText.noteDetail), detail)]
                content.accessibility = text(OverlayText.noteSpoken(summary, detail))
            }
        case .observation(let place, let clock, let change):
            content.isObservation = true
            content.headline = place.localName ?? place.place
            content.title = place.place
            let zone = TimeZone(identifier: place.timeZone) ?? TimeZone(secondsFromGMT: clock?.offsetSeconds ?? 0) ?? .gmt
            let timeStyle = Date.FormatStyle(locale: locale, timeZone: zone).hour().minute()
            let datedTimeStyle = timeStyle.month(.abbreviated).day().timeZone(.specificName(.short))
            var label = text(OverlayText.rowEvent)
            let detail: String
            var spokenDetail: String?
            switch change {
            case .weather(let transition):
                content.secondary = text(transition.title)
                detail = content.secondary
            case .raining:
                content.icon = "rain"
                content.secondary = text(OverlayText.rainCurrent)
                detail = text(OverlayText.rainEvent)
            case .rain(let trend, let previous, let current):
                content.icon = "rain"
                if current == .none {
                    content.secondary = intensity(current)
                } else {
                    switch trend {
                    case .intensifying: content.secondary = text(OverlayText.rainIntensifying)
                    case .easing: content.secondary = text(OverlayText.rainEasing)
                    case .steady: content.secondary = text(OverlayText.rainSteady)
                    }
                }
                label = text(OverlayText.rowPrecipitation)
                detail = text(OverlayText.rainTransition(intensity(previous), intensity(current)))
            case .rainReading(let value, let previous):
                let reading = intensity(value)
                content.icon = "rain"
                content.secondary = previous ? text(OverlayText.rainEvent) : reading
                label = text(OverlayText.rowPrecipitation)
                detail = previous ? text(OverlayText.rainPrevious(reading)) : reading
            case .sunriseSame(let daylight), .sunriseEarlier(_, let daylight), .sunriseLater(_, let daylight):
                if let daylight {
                    let length = Duration.seconds(daylight * 60).formatted(
                        .units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
                    extraRows.append((text(OverlayText.sunriseDaylight), length))
                }
                content.secondary = text(OverlayText.sunriseSummary)
                switch change {
                case .sunriseEarlier(let minutes, _):
                    detail = text(OverlayText.sunriseEarlier(minutes))
                case .sunriseLater(let minutes, _):
                    detail = text(OverlayText.sunriseLater(minutes))
                default:
                    detail = text(OverlayText.sunriseSame)
                }
            case .bridgeLift(let reason, let vessel, let direction):
                content.secondary = text(OverlayText.bridgeSummary)
                switch (reason, vessel) {
                case (.reported(let reported), let vessel):
                    detail = text(OverlayText.bridgeReason(reported))
                    if let vessel { extraRows.append((text(OverlayText.bridgeVessel), vessel)) }
                case (_, let vessel?):
                    label = text(OverlayText.bridgeVessel)
                    detail = vessel
                    spokenDetail = text(OverlayText.bridgeVesselPassage(vessel))
                case (.riverTraffic, nil):
                    detail = text(BridgeLiftReasonText.riverTraffic)
                case (nil, nil):
                    detail = content.secondary
                }
                switch direction?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                case "upriver": extraRows.append((text(OverlayText.bridgeDirection), text(RiverDirectionText.upriver)))
                case "downriver": extraRows.append((text(OverlayText.bridgeDirection), text(RiverDirectionText.downriver)))
                default: break
                }
            case .highToFalling(let next), .lowToRising(let next):
                let nextLabel: CatalogText
                if case .highToFalling = change {
                    content.secondary = text(OverlayText.tideHighSummary)
                    detail = text(OverlayText.tideHighDetail)
                    nextLabel = OverlayText.tideNextLow
                } else {
                    content.secondary = text(OverlayText.tideLowSummary)
                    detail = text(OverlayText.tideLowDetail)
                    nextLabel = OverlayText.tideNextHigh
                }
                if let next {
                    let at = Date(timeIntervalSince1970: next.timestamp)
                    let when = at.formatted(datedTimeStyle)
                    extraRows.append((text(nextLabel), when))
                    if let range = next.rangeM {
                        extraRows.append((text(OverlayText.tideRange), measurement(range, UnitLength.meters, digits: 2)))
                    }
                }
            case .lastTrain(let line, let destination, let gap):
                content.secondary = text(OverlayText.trainSummary)
                detail = text(OverlayText.trainDestination(line, destination))
                if let clock, let gap {
                    let departure = Date(timeIntervalSince1970: clock.timestamp)
                    let next = departure.addingTimeInterval(TimeInterval(gap))
                    var calendar = locale.calendar
                    calendar.timeZone = zone
                    var nextStyle = datedTimeStyle
                    if !calendar.isDate(departure, equalTo: next, toGranularity: .year) { nextStyle = nextStyle.year() }
                    if calendar.component(.second, from: next) != 0 {
                        nextStyle = nextStyle.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits).second(.twoDigits)
                    }
                    let interval = Duration.seconds(gap).formatted(
                        .units(allowed: [.days, .hours, .minutes, .seconds], width: .wide).locale(locale))
                    extraRows.append((text(OverlayText.trainNextFirst), next.formatted(nextStyle)))
                    extraRows.append((text(OverlayText.trainInterval), interval))
                }
            }
            if let clock {
                let date = Date(timeIntervalSince1970: clock.timestamp)
                content.trailing = date.formatted(timeStyle)
                let time = date.formatted(timeStyle.timeZone(.specificName(.short)))
                let timeLabel = place.timeZone == "UTC" ? text(OverlayText.timeUtc) : text(OverlayText.timeLocal)
                content.rows.append((timeLabel, time))
                let description: String
                if case .rain = change { description = content.secondary }
                else { description = spokenDetail ?? detail }
                content.accessibility = text(OverlayText.observationSpoken(place.place, description, time))
            } else {
                content.accessibility = text(OverlayText.rainSpoken(place.place))
            }
            content.rows.append((label, detail))
        }
        content.rows.append(contentsOf: extraRows)
        for row in extraRows {
            content.accessibility += " " + text(OverlayText.detailSpoken(row.label, row.value))
        }
        if let detailTarget {
            var weatherPlace: String?
            if case .observation(let place, _, _) = presentation {
                weatherPlace = locale.language.languageCode == .chinese ? place.localName ?? place.place : place.place
            }
            content.detailLink = detailTarget.link(weatherPlace: weatherPlace, text: text)
        }
        return content
    }
}
