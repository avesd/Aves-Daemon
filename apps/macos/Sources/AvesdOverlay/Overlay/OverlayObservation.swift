import AvesdEnvironment
import Foundation

private struct ObservationDetails {
    let summary: String
    var label = OverlayText.rowEvent
    var detail: String
    var spokenDetail: String?
    var additionalRows: [OverlayContent.Row] = []
    var icon = "artwork"
}

extension OverlayFormatting {
    // Only known source pairs have translated short names. Keep custom aliases intact.
    private func headline(for place: OverlayPresentation.Place) -> String {
        switch (place.place, place.localName) {
        case ("Kyoto, Japan", "京都"): text(OverlayText.placeKyoto)
        case ("Lisbon, Portugal", "里斯本"): text(OverlayText.placeLisbon)
        case ("London, United Kingdom", "伦敦"): text(OverlayText.placeLondon)
        case ("Port of Saint-Malo", "圣马洛"): text(OverlayText.placeSaintMalo)
        case ("Singapore", "新加坡"): text(OverlayText.placeSingapore)
        case ("Tower Bridge, London", "伦敦塔桥"): text(OverlayText.placeTowerBridge)
        case ("Ueno Station, Tokyo", "东京"): text(OverlayText.placeUeno)
        default: place.localName ?? place.place
        }
    }

    func observation(place: OverlayPresentation.Place, clock: OverlayPresentation.Clock?,
                     change: OverlayPresentation.Change) -> OverlayContent {
        let zone = TimeZone(identifier: place.timeZone) ?? TimeZone(secondsFromGMT: clock?.offsetSeconds ?? 0) ?? .gmt
        let timeStyle = Date.FormatStyle(locale: locale, timeZone: zone).hour().minute()
        let datedStyle = timeStyle.month(.abbreviated).day().timeZone(.specificName(.short))
        let details = details(for: change, clock: clock, datedStyle: datedStyle)

        var content = OverlayContent()
        content.isObservation = true
        content.headline = headline(for: place)
        if case .bridgeLift(let identifier?, _, _, _) = change {
            content.title = "\(identifier) · \(place.place)"
        } else {
            content.title = place.place
        }
        content.icon = details.icon
        content.secondary = details.summary
        if let clock {
            let date = Date(timeIntervalSince1970: clock.timestamp)
            content.trailing = date.formatted(timeStyle)
            let time = date.formatted(timeStyle.timeZone(.specificName(.short)))
            let timeLabel = place.timeZone == "UTC" ? OverlayText.timeUtc : OverlayText.timeLocal
            content.rows.append((text(timeLabel), time))
            content.accessibility = text(OverlayText.observationSpoken(content.title, details.spokenDetail ?? details.detail, time))
        } else {
            content.accessibility = text(OverlayText.rainSpoken(place.place))
        }
        content.rows.append((text(details.label), details.detail))
        appendDetails(details.additionalRows, to: &content)
        return content
    }

    private func details(for change: OverlayPresentation.Change, clock: OverlayPresentation.Clock?,
                         datedStyle: Date.FormatStyle) -> ObservationDetails {
        switch change {
        case .weather(let transition):
            let summary = text(transition.title)
            return ObservationDetails(summary: summary, detail: summary)
        case .raining:
            return ObservationDetails(summary: text(OverlayText.rainCurrent), detail: text(OverlayText.rainEvent), icon: "rain")
        case .rain(let trend, let previous, let current):
            return rain(trend: trend, previous: previous, current: current)
        case .rainReading(let value, let previous):
            let reading = intensity(value)
            return ObservationDetails(summary: previous ? text(OverlayText.rainEvent) : reading,
                                      label: OverlayText.rowPrecipitation,
                                      detail: previous ? text(OverlayText.rainPrevious(reading)) : reading, icon: "rain")
        case .sunriseSame(let daylight):
            return sunrise(OverlayText.sunriseSame, daylight: daylight)
        case .sunriseEarlier(let minutes, let daylight):
            return sunrise(OverlayText.sunriseEarlier(minutes), daylight: daylight)
        case .sunriseLater(let minutes, let daylight):
            return sunrise(OverlayText.sunriseLater(minutes), daylight: daylight)
        case .bridgeLift(_, let reason, let vessel, let direction):
            return bridge(reason: reason, vessel: vessel, direction: direction)
        case .highToFalling(let next):
            return tide(summary: OverlayText.tideHighSummary, detail: OverlayText.tideHighDetail,
                        nextLabel: OverlayText.tideNextLow, next: next, style: datedStyle)
        case .lowToRising(let next):
            return tide(summary: OverlayText.tideLowSummary, detail: OverlayText.tideLowDetail,
                        nextLabel: OverlayText.tideNextHigh, next: next, style: datedStyle)
        case .lastTrain(let line, let destination, let gap):
            return train(line: line, destination: destination, gap: gap, clock: clock, style: datedStyle)
        }
    }

    private func intensity(_ value: OverlayPresentation.Intensity) -> String {
        switch value {
        case .none: text(OverlayText.rainIntensityNone)
        case .light: text(OverlayText.rainIntensityLight)
        case .moderate: text(OverlayText.rainIntensityModerate)
        case .heavy: text(OverlayText.rainIntensityHeavy)
        }
    }

    private func rain(trend: OverlayPresentation.Trend, previous: OverlayPresentation.Intensity,
                      current: OverlayPresentation.Intensity) -> ObservationDetails {
        let summary: String
        if current == .none {
            summary = intensity(current)
        } else {
            summary = switch trend {
            case .intensifying: text(OverlayText.rainIntensifying)
            case .easing: text(OverlayText.rainEasing)
            case .steady: text(OverlayText.rainSteady)
            }
        }
        let trendLabel = current == .none ? text(OverlayText.rowPrecipitation) : summary
        let spoken = text(OverlayText.rainSpokenTransition(trendLabel, intensity(previous), intensity(current)))
        return ObservationDetails(summary: summary, label: OverlayText.rowPrecipitation,
                                  detail: text(OverlayText.rainTransition(intensity(previous), intensity(current))),
                                  spokenDetail: spoken, icon: "rain")
    }

    private func sunrise(_ detail: CatalogText, daylight: Int?) -> ObservationDetails {
        var details = ObservationDetails(summary: text(OverlayText.sunriseSummary), detail: text(detail))
        if let daylight {
            let length = Duration.seconds(daylight * 60).formatted(
                .units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
            details.additionalRows.append((text(OverlayText.sunriseDaylight), length))
        }
        return details
    }

    private func bridge(reason: OverlayPresentation.BridgeLiftReason?, vessel: String?,
                        direction: String?) -> ObservationDetails {
        let summary = text(OverlayText.bridgeSummary)
        var details = ObservationDetails(summary: summary, detail: summary)
        switch (reason, vessel) {
        case (.reported(let reported), let vessel):
            details.detail = text(OverlayText.bridgeReason(reported))
            if let vessel { details.additionalRows.append((text(OverlayText.bridgeVessel), vessel)) }
        case (_, let vessel?):
            details.label = OverlayText.bridgeVessel
            details.detail = vessel
            details.spokenDetail = text(OverlayText.bridgeVesselPassage(vessel))
        case (.riverTraffic, nil):
            details.detail = text(BridgeLiftReasonText.riverTraffic)
        case (nil, nil):
            break
        }
        switch direction?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "upriver": details.additionalRows.append((text(OverlayText.bridgeDirection), text(RiverDirectionText.upriver)))
        case "downriver": details.additionalRows.append((text(OverlayText.bridgeDirection), text(RiverDirectionText.downriver)))
        default: break
        }
        return details
    }

    private func tide(summary: CatalogText, detail: CatalogText, nextLabel: CatalogText,
                      next: OverlayPresentation.TidePrediction?, style: Date.FormatStyle) -> ObservationDetails {
        var details = ObservationDetails(summary: text(summary), detail: text(detail))
        if let next {
            let at = Date(timeIntervalSince1970: next.timestamp)
            details.additionalRows.append((text(nextLabel), at.formatted(style)))
            if let range = next.rangeM {
                details.additionalRows.append((text(OverlayText.tideRange), measurement(range, UnitLength.meters, digits: 2)))
            }
        }
        return details
    }

    private func train(line: String, destination: String, gap: Int?, clock: OverlayPresentation.Clock?,
                       style: Date.FormatStyle) -> ObservationDetails {
        var details = ObservationDetails(summary: text(OverlayText.trainSummary),
                                         detail: text(OverlayText.trainDestination(line, destination)))
        guard let clock, let gap else { return details }
        let departure = Date(timeIntervalSince1970: clock.timestamp)
        let next = departure.addingTimeInterval(TimeInterval(gap))
        var calendar = locale.calendar
        calendar.timeZone = style.timeZone
        var nextStyle = style
        if !calendar.isDate(departure, equalTo: next, toGranularity: .year) { nextStyle = nextStyle.year() }
        if calendar.component(.second, from: next) != 0 {
            nextStyle = nextStyle.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits).second(.twoDigits)
        }
        let interval = Duration.seconds(gap).formatted(
            .units(allowed: [.days, .hours, .minutes, .seconds], width: .wide).locale(locale))
        details.additionalRows.append((text(OverlayText.trainNextFirst), next.formatted(nextStyle)))
        details.additionalRows.append((text(OverlayText.trainInterval), interval))
        return details
    }
}
