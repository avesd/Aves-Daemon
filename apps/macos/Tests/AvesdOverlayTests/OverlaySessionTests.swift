import AppKit
import CAvesdCore
import Foundation
import Testing
@testable import AvesdOverlay

#if AVESD_LOCAL_PREVIEWS
@MainActor
@Test func exportIncludesTheBoatAndLighthouseShadowWithSpaceBelow() throws {
    for (key, ms) in [("turning_tide_rising/original", 480), ("turning_tide/original", 5160), ("sunrise/original", 2240)] {
        let entry = try #require(LocalPreview.all.first { $0.key == key })
        let session = OverlaySession()
        let start = ContinuousClock.now
        try #require(session.play(.preview(entry), reduced: false, duration: 3, seed: 194831, at: start))
        try #require(session.advance(to: start + .milliseconds(ms), pointer: .zero))
        let image = try PreviewGIF.render(session)
        let pixels = NSBitmapImageRep(cgImage: image)
        let background = pixels.colorAt(x: 0, y: image.height - 1)
        // The old crop ended at 134 pixels, cutting off both the boat and the shadow.
        try #require(image.height > 134)
        let below = (134..<image.height).contains { y in
            (0..<image.width).contains { x in pixels.colorAt(x: x, y: y) != background }
        }
        #expect(below, "Missing lower artwork for \(key)")
        #expect((0..<image.width).allSatisfy { pixels.colorAt(x: $0, y: image.height - 1) == background })
    }
}

@MainActor
@Test func replayRestoresTheNamedIllustrationThatWasShown() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var resolve: ((OverlaySession.Presentation) -> Void)?
    let navigation = SettingsNavigation(defaults: defaults) { _, reply in resolve = reply }
    let random = try #require(LocalPreview.all.first { $0.key == "rising_wind/random" })
    let shown = random.selection(holdSeconds: 3, seed: .max)
    #expect(shown.key != random.key)
    navigation.playPreview(shown)
    resolve?(.shown)
    navigation.playPreview(random.selection(holdSeconds: 8, seed: 42))
    resolve?(.superseded)
    var replay: PreviewSelection?
    let reopened = SettingsNavigation(defaults: defaults) { selection, _ in replay = selection }
    reopened.playPreview(try #require(reopened.lastPreview))
    let saved = try #require(replay)
    #expect(saved == shown)

    func scene(_ entry: LocalPreview, seed: UInt64) throws -> Data {
        let session = OverlaySession()
        let start = ContinuousClock.now
        try #require(session.play(.preview(entry), reduced: false, duration: 3, seed: seed, at: start))
        try #require(session.advance(to: start + .milliseconds(1400), pointer: .zero))
        return session.frame.scenery.withUnsafeBytes { Data($0) }
    }
    let original = try scene(random, seed: .max)
    let restored = try scene(try #require(saved.entry), seed: saved.seed)
    #expect(!original.isEmpty)
    #expect(restored == original)
}
#endif

@MainActor
@Test func flyoverClearsSceneryAndPreservesEarlierFrames() throws {
    let overlay = OverlaySession()
    let start = ContinuousClock.now
    try #require(overlay.play(.event(try eventFixture("flyover")), reduced: false, duration: 10, seed: 1, at: start))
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
    #expect(!overlay.animating)
    try #require(overlay.advance(to: start + .milliseconds(1600), pointer: .zero))
    #expect(overlay.animating && overlay.frame.panel.open_fraction < 1)
}

@MainActor
@Test func deliberateHoverCanTravelAheadOfTheOpeningCard() throws {
    let overlay = OverlaySession()
    let start = ContinuousClock.now
    try #require(overlay.play(.event(try eventFixture("rain")), reduced: false, duration: 5, at: start))
    overlay.cardHeight = 180
    let details = CGPoint(x: 156, y: 75)
    func move(_ ms: Int, _ point: CGPoint) {
        _ = overlay.advance(to: start + .milliseconds(ms), pointer: point)
    }
    move(0, OverlayLayout.markCenter)
    move(120, details)
    #expect(overlay.frame.panel.expansion == 0)
    move(200, OverlayLayout.markCenter)
    move(400, OverlayLayout.markCenter)
    move(450, details)
    move(900, details)
    #expect(overlay.frame.panel.open_fraction == 1)
    move(1220, CGPoint(x: 156, y: 191))
    #expect(overlay.frame.panel.expansion > 0 && overlay.frame.panel.open_fraction < 0.01)
    move(1240, details)
    move(1320, details)
    #expect(overlay.frame.panel.expansion == 0)

    // Re-entering still-visible details should reverse a brief exit.
    move(1400, OverlayLayout.markCenter)
    move(2100, OverlayLayout.markCenter)
    move(2220, .zero)
    move(2260, details)
    move(2500, details)
    #expect(overlay.frame.panel.open_fraction == 1)
}

@MainActor
@Test func hoverPicksUpTheDisplayedOpacityDuringDismissal() throws {
    let overlay = OverlaySession()
    let start = ContinuousClock.now
    try #require(overlay.play(.event(try eventFixture("flyover")), reduced: true, duration: 5, at: start))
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
@Test func detailLinkOpensOnlyOnRequestForTheDisplayedEvent() throws {
    var opened: [OverlayDetailLink] = []
    let overlay = OverlaySession(openLink: { opened.append($0) })
    let start = ContinuousClock.now
    try #require(overlay.play(.event(try eventFixture("rain")), reduced: false, duration: 5, at: start))
    let rain = try #require(overlay.availableDetailLink)
    try #require(overlay.advance(to: start + .seconds(1), pointer: OverlayLayout.markCenter))
    try #require(overlay.advance(to: start + .seconds(2), pointer: OverlayLayout.markCenter))
    #expect(opened.isEmpty)
    overlay.openDetailLink(rain)
    #expect(opened == [rain])

    try #require(overlay.play(.event(try eventFixture("flyover")), reduced: false, duration: 5, at: start + .seconds(2)))
    #expect(overlay.availableDetailLink == nil)
    overlay.openDetailLink(rain)
    try #require(overlay.advance(to: start + .seconds(3), pointer: .zero))
    let flight = try #require(overlay.availableDetailLink)
    overlay.openDetailLink(rain)
    overlay.openDetailLink(flight)
    #expect(opened == [rain, flight])
    #expect(!overlay.advance(to: start + .seconds(20), pointer: .zero))
    overlay.openDetailLink(flight)
    #expect(opened == [rain, flight])
}

@MainActor
@Test func weatherFallsBackAfterAnOpenFailureAndRespectsCancellation() async throws {
    let overlay = OverlaySession()
    try #require(overlay.play(.event(try eventFixture("rain")), reduced: true, duration: 5))
    let link = try #require(overlay.availableDetailLink)
    let fallback = try #require(link.fallbackURL)
    var urls: [URL] = []
    await link.open { urls.append($0) }
    #expect(urls == [link.url])
    urls.removeAll()
    await link.open { url in
        urls.append(url)
        if url == link.url { throw CocoaError(.fileNoSuchFile) }
    }
    #expect(urls == [link.url, fallback])
    urls.removeAll()
    await link.open { url in
        urls.append(url)
        throw CocoaError(.userCancelled)
    }
    #expect(urls == [link.url])
}

@MainActor
@Test func replacementsKeepOneFadeAndPresentOnlyTheNewestValidEvent() throws {
    let overlay = OverlaySession()
    let start = ContinuousClock.now
    var first: OverlaySession.Presentation?
    var displaced: [OverlaySession.Presentation] = []
    var last: OverlaySession.Presentation?
    try #require(overlay.play(.event(try eventFixture("flyover")), reduced: false, duration: 5, at: start) { first = $0 })
    let swap = start + .seconds(3)
    try #require(overlay.advance(to: swap, pointer: .zero))
    try #require(overlay.play(.event(try eventFixture("flyover")), reduced: false, duration: 5, at: swap) { displaced.append($0) })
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
    try #require(overlay.play(.event(try eventFixture("flyover")), reduced: true, duration: 5, at: swap + .milliseconds(505)))
    #expect(overlay.content?.airlineCode != nil && overlay.frame.fieldOpacity(1) == 1)
    #expect(overlay.frame.scenery.isEmpty)
}
