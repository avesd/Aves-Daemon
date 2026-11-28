import CAvesdCore
import Foundation
import Testing
@testable import AvesdOverlay

@MainActor
@Test func flyoverClearsSceneryAndPreservesEarlierFrames() throws {
    let overlay = OverlaySession()
    let start = ContinuousClock.now
    try #require(overlay.play(.preview(.flyover), reduced: false, duration: 10, seed: 1, at: start))
    try #require(overlay.advance(to: start + .milliseconds(1), pointer: .zero))
    let plane = try #require(overlay.frame.scenery.first { $0.op == AVESD_OP_SYMBOL })
    #expect(OverlayLayout.markCenter.x + plane.x + plane.a / 2 <= 0)

    try #require(overlay.advance(to: start + .seconds(1), pointer: .zero))
    let inFlight = overlay.frame
    let positions = inFlight.scenery.map(\.x)
    try #require(!positions.isEmpty)

    try #require(overlay.advance(to: start + .seconds(1.5), pointer: .zero))
    #expect(overlay.frame.scenery.map(\.x) != positions)

    var lastTrailStart: Double?
    for ms in stride(from: 1516, through: 3500, by: 16) {
        try #require(overlay.advance(to: start + .milliseconds(ms), pointer: .zero))
        if overlay.frame.scenery.isEmpty { break }
        lastTrailStart = overlay.frame.scenery.filter { $0.op == AVESD_OP_GRADIENT }.map(\.x).min()
    }
    let trail = try #require(lastTrailStart)
    #expect(OverlayLayout.markCenter.x + trail >= OverlayLayout.panelSize.width)
    #expect(overlay.frame.scenery.isEmpty)
    #expect(inFlight.scenery.map(\.x) == positions)
}

@MainActor
@Test func earlyHoverRevealsTheTideSummaryAndKeepsItReadableAfterLeaving() throws {
    let tide = Data(#"{"id":"tide","kind":"turning_tide","occurred_at":"2026-11-22T15:08:00Z","data":{"place":"Saint-Malo","time_zone":"Europe/Paris","turn":"high_to_falling"}}"#.utf8)
    let overlay = OverlaySession()
    let start = ContinuousClock.now
    try #require(overlay.play(.event(tide), reduced: false, duration: 5, at: start))
    #expect(overlay.frame.fieldOpacity(0) == 0)
    let inside = OverlayLayout.markCenter
    try #require(overlay.advance(to: start + .milliseconds(100), pointer: inside))
    #expect(0 < overlay.frame.fieldOpacity(0) && overlay.frame.fieldOpacity(0) < 1)
    try #require(overlay.advance(to: start + .milliseconds(200), pointer: inside))
    #expect(overlay.frame.panel.expansion == 0 && overlay.frame.fieldOpacity(1) == 0)
    try #require(overlay.advance(to: start + .milliseconds(400), pointer: inside))
    #expect(0 < overlay.frame.fieldOpacity(1) && overlay.frame.fieldOpacity(1) < 1)
    #expect(overlay.frame.scenery.isEmpty)
    try #require(overlay.advance(to: start + .milliseconds(430), pointer: .zero))
    try #require(overlay.advance(to: start + .milliseconds(750), pointer: .zero))
    #expect(overlay.frame.panel.expansion == 0 && overlay.frame.fieldOpacity(1) == 1)
    #expect(overlay.frame.scenery.isEmpty)
    try #require(overlay.advance(to: start + .milliseconds(800), pointer: inside))
    try #require(overlay.advance(to: start + .milliseconds(1500), pointer: inside))
    #expect(overlay.frame.panel.open_fraction == 1 && overlay.frame.scenery.isEmpty)
}

@MainActor
@Test func hoverPicksUpTheDisplayedOpacityDuringDismissal() throws {
    let overlay = OverlaySession()
    let start = ContinuousClock.now
    try #require(overlay.play(.preview(.flyover), reduced: true, duration: 5, at: start))
    try #require(overlay.advance(to: start + .milliseconds(4900), pointer: .zero))
    let dim = overlay.frame.panel.opacity
    #expect(abs(dim - 0.2) < 0.001)
    let inside = OverlayLayout.markCenter
    try #require(overlay.advance(to: start + .milliseconds(4916), pointer: inside))
    #expect(overlay.frame.panel.opacity == dim)
    try #require(overlay.advance(to: start + .milliseconds(5000), pointer: inside))
    #expect(overlay.frame.panel.opacity > dim && overlay.frame.panel.opacity < 1)
    try #require(overlay.advance(to: start + .milliseconds(5150), pointer: .zero))
    #expect(overlay.frame.panel.opacity == 1)
    #expect(!overlay.advance(to: start + .seconds(7), pointer: .zero))
}

@MainActor
@Test func replacementsKeepOneFadeAndPresentOnlyTheNewestValidEvent() throws {
    let overlay = OverlaySession()
    let start = ContinuousClock.now
    var first: OverlaySession.Presentation?
    var displaced: [OverlaySession.Presentation] = []
    var last: OverlaySession.Presentation?
    try #require(overlay.play(.preview(.flyover), reduced: false, duration: 5, at: start) { first = $0 })
    let swap = start + .seconds(3)
    try #require(overlay.advance(to: swap, pointer: .zero))
    try #require(overlay.play(.preview(.flyover), reduced: false, duration: 5, at: swap) { displaced.append($0) })
    try #require(overlay.advance(to: swap + .milliseconds(80), pointer: .zero))
    let outgoing = overlay.frame.panel.opacity
    #expect(0 < outgoing && outgoing < 1)

    let note = Data(#"{"id":"note","kind":"note","occurred_at":"2026-01-01T12:00:00Z","data":{"summary":"Hello"}}"#.utf8)
    try #require(overlay.play(.event(note), reduced: false, duration: 5, at: swap + .milliseconds(81)) { last = $0 })
    #expect(!overlay.play(.event(Data()), reduced: false, duration: 5, at: swap + .milliseconds(85)))
    try #require(overlay.advance(to: swap + .milliseconds(110), pointer: OverlayLayout.markCenter))
    #expect(overlay.frame.panel.opacity < outgoing && overlay.content?.airlineCode != nil)
    #expect(first == .shown && displaced == [.superseded] && last == nil)
    try #require(overlay.advance(to: swap + .milliseconds(165), pointer: .zero))
    #expect(displaced == [.superseded] && last == .shown)
    #expect(overlay.content?.headline == "Hello" && overlay.frame.fieldOpacity(1) == 0)

    try #require(overlay.advance(to: swap + .milliseconds(500), pointer: .zero))
    try #require(overlay.play(.preview(.flyover), reduced: true, duration: 5, at: swap + .milliseconds(505)))
    #expect(overlay.content?.airlineCode != nil && overlay.frame.fieldOpacity(1) == 1)
    #expect(overlay.frame.scenery.isEmpty)
}

@MainActor
@Test func lastTrainSelectsItsRegionIndependentlyOfTheTimeZone() throws {
    let start = ContinuousClock.now
    func play(_ region: String?, reduced: Bool = false) throws -> OverlaySession {
        var data = ["place": "Ueno", "time_zone": "Asia/Tokyo", "station": "Ueno",
                    "line": "Local", "destination": "浅草 Asakusa"]
        data["rail_region"] = region
        let wire = try JSONSerialization.data(withJSONObject: ["id": "train", "kind": "last_train",
            "occurred_at": "2026-11-22T14:54:00Z", "data": data])
        let session = OverlaySession()
        try #require(session.play(.event(wire), reduced: reduced, duration: 5, seed: 1, at: start))
        return session
    }

    let boardMarkings = [("JP", "発浅草"), ("KR", "막차출발"), ("FR", "DÉPARTS"), ("DE", "ABC"), ("US-NY", "NY")]
    for (region, markings) in boardMarkings {
        let animated = try play(region)
        #expect(animated.frame.fieldOpacity(1) == 0)
        try #require(animated.advance(to: start + .seconds(1), pointer: .zero))
        #expect(!animated.frame.scenery.isEmpty)
        let commands = animated.frame.icon + animated.frame.scenery
        let glyphs = Set(commands.filter { $0.op == AVESD_OP_GLYPH }.map(\.tag))
        #expect(markings.unicodeScalars.allSatisfy { glyphs.contains($0.value) })
        #expect(glyphs.contains(Unicode.Scalar("発").value) == (region == "JP"))
        let reduced = try play(region, reduced: true)
        #expect(reduced.frame.fieldOpacity(1) == 1 && reduced.frame.scenery.isEmpty)
        #expect(!reduced.frame.icon.isEmpty)
    }
    for region in [nil, "unrecognized"] as [String?] {
        let legacy = try play(region)
        #expect(legacy.frame.panel.progress == 1 && !legacy.frame.panel.animating)
        #expect(legacy.frame.fieldOpacity(1) == 1 && legacy.frame.scenery.isEmpty)
        #expect(!legacy.frame.icon.isEmpty)
        let content = try #require(legacy.content)
        #expect(content.headline == "Ueno" && !content.trailing.isEmpty)
        #expect(content.rows.contains { $0.value.contains("Local") && $0.value.contains("浅草 Asakusa") })
    }
}

@MainActor
@Test func weatherPreviewPathsAreSeededAndReduceMotionShowsTheRestingMark() throws {
    let start = ContinuousClock.now
    var clearingPaths = Set<[Double]>()
    let clearing = OverlayPreview.clearingAfterRain
    let examples: [(OverlayPreview, String?)] = [(.snowfall, nil), (.risingWind, nil)]
        + clearing.variants.map { (clearing, $0) }
    for (sample, variant) in examples {
        func play(_ seed: UInt64, reduced: Bool = false) throws -> OverlaySession {
            let session = OverlaySession()
            try #require(session.play(.preview(sample, variant: variant), reduced: reduced, duration: 5, seed: seed, at: start))
            return session
        }

        let first = try play(17), repeatPlay = try play(17), another = try play(61)
        try #require(repeatPlay.advance(to: start + .milliseconds(620), pointer: .zero))
        for session in [first, repeatPlay, another] {
            try #require(session.advance(to: start + .milliseconds(1500), pointer: .zero))
        }
        let positions = first.frame.scenery.map(\.x)
        #expect(!positions.isEmpty)
        #expect(positions == repeatPlay.frame.scenery.map(\.x))
        #expect(positions != another.frame.scenery.map(\.x))

        if sample == clearing {
            let inserted = clearingPaths.insert(positions).inserted
            #expect(inserted)
        }
        for ms in [1550, 1720, 2250] {
            try #require(repeatPlay.advance(to: start + .milliseconds(ms), pointer: OverlayLayout.markCenter))
        }
        #expect(repeatPlay.frame.panel.open_fraction == 1 && repeatPlay.frame.scenery.isEmpty)

        let reduced = try play(17, reduced: true)
        try #require(first.advance(to: start + .seconds(4), pointer: .zero))
        #expect(first.frame.fieldOpacity(2) == 1 && first.frame.scenery.isEmpty)
        #expect(reduced.frame.fieldOpacity(2) == 1 && reduced.frame.scenery.isEmpty)
        #expect(!first.frame.icon.isEmpty && first.frame.icon.map(\.x) == reduced.frame.icon.map(\.x))
        #expect(repeatPlay.frame.icon.map(\.x) == reduced.frame.icon.map(\.x))
    }
}

@MainActor
@Test func automaticArtworkMatchesAnEligibleNamedPreviewForTheWholePlayback() throws {
    let start = ContinuousClock.now
    let sample = OverlayPreview.clearingAfterRain
    let keys = sample.variants
    #expect(Set(keys) == Set(["umbrella", "sparrow", "rainbow"]))
    let wire = Data(#"{"id":"clearing","kind":"weather","occurred_at":"2026-11-28T14:00:00Z","data":{"place":"London","time_zone":"Europe/London","transition":"clearing_after_rain"}}"#.utf8)

    func frames(_ input: OverlaySession.Input, _ seed: UInt64) throws -> [[Double]] {
        let session = OverlaySession()
        try #require(session.play(input, reduced: false, duration: 5, seed: seed, at: start))
        func signature(_ commands: [AvesdCommand]) -> [Double] {
            commands.flatMap { [Double($0.op), Double($0.tag), $0.x, $0.y, $0.a, $0.b] }
        }
        try #require(session.advance(to: start + .milliseconds(1500), pointer: .zero))
        let moving = signature(session.frame.scenery)
        try #require(session.advance(to: start + .seconds(4), pointer: .zero))
        return [moving, signature(session.frame.icon)]
    }

    var selected = Set<String>()
    for seed in UInt64(0)..<24 {
        let live = try frames(.event(wire, source: seed.isMultiple(of: 2) ? .poll : .localTrigger), seed)
        #expect(try frames(.preview(sample), seed) == live)
        let matches = try keys.filter { try frames(.preview(sample, variant: $0), seed) == live }
        #expect(matches.count == 1)
        selected.formUnion(matches)
    }
    #expect(selected == Set(keys))

    let singleton = OverlayPreview.snowfall
    let only = try #require(singleton.variants.first)
    #expect(try frames(.preview(singleton, variant: only), 19) == frames(.preview(singleton), 19))
    let invalid = OverlaySession()
    #expect(!invalid.play(.preview(singleton, variant: "rainbow"), reduced: false, duration: 5))
}
