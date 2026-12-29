import CAvesdCore
import SwiftUI
import os

enum OverlayLayout {
    static let panelSize = CGSize(width: 368, height: 320)
    static let origin = CGPoint(x: 43, y: 10)
    static let width: CGFloat = 285
    static let headerHeight: CGFloat = 42
    static let inset: CGFloat = 12
    static let summarySpacing: CGFloat = 9
    static let markSize: CGFloat = 20
    static var markCenter: CGPoint { CGPoint(x: origin.x + inset + markSize / 2, y: origin.y + headerHeight / 2) }
}

struct OverlayFrame {
    var panel = AvesdPanel()
    var summaryTextMask: CGRect?
    var icon: [AvesdCommand] = []
    var scenery: [AvesdCommand] = []

    func fieldOpacity(_ index: Int) -> Double {
        switch index {
        case 0: panel.fields.0
        case 1: panel.fields.1
        case 2: panel.fields.2
        default: panel.fields.3
        }
    }
}

private extension AvesdPanel {
    func hasSamePresentation(as other: Self) -> Bool {
        alive == other.alive && opacity == other.opacity && expansion == other.expansion
            && open_fraction == other.open_fraction && surface_opacity == other.surface_opacity
            && traced_fraction == other.traced_fraction && trace_opacity == other.trace_opacity
            && reveal_edge == other.reveal_edge && fields == other.fields
    }
}

private final class PlaybackHandle {
    private let pointer: OpaquePointer
    private(set) var frame = OverlayFrame()
    let textLayoutID: UUID?
    private(set) var content: OverlayContent

    init?(_ input: OverlaySession.Input, reduced: Bool, duration: TimeInterval, seed: UInt64) {
        let options = AvesdOverlayOptions(seed: seed, hold_ms: duration * 1000, width: OverlayLayout.panelSize.width,
                                          anchor_x: OverlayLayout.markCenter.x, reduced: reduced)
        let pointer: OpaquePointer?
        switch input {
        #if AVESD_LOCAL_PREVIEWS
        case .preview(let entry): pointer = avesd_local_preview_play(entry.id, options)
        #endif
        case .event(let data, _):
            pointer = data.withUnsafeBytes {
                avesd_overlay_create($0.bindMemory(to: UInt8.self).baseAddress, $0.count, options)
            }
        }
        guard let pointer else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let bytes = Data(String(cString: avesd_overlay_content(pointer)).utf8)
        guard let presentation = try? decoder.decode(OverlayPresentation.self, from: bytes) else {
            avesd_overlay_destroy(pointer)
            return nil
        }
        textLayoutID = avesd_overlay_uses_text_line(pointer) ? UUID() : nil
        self.pointer = pointer
        self.content = presentation.localized()
        #if AVESD_LOCAL_PREVIEWS
        if case .preview = input { self.content.labelAsLocalPreview() }
        #endif
        _ = copyFrame(changes: AvesdFrameChanges(panel: true, icon: true, scenery: true))
    }

    deinit { avesd_overlay_destroy(pointer) }

    func applyTextLine(_ positions: [SummaryTextAnchor: CGFloat]) -> OverlayFrame? {
        guard let end = positions[.end] else { return nil }
        return copyFrame(changes: avesd_overlay_layout_changes(pointer, positions[.joint] ?? end,
                                                               positions[.time] ?? end, end))
    }

    func beginReplacement(elapsed: TimeInterval) {
        avesd_overlay_begin_replacement(pointer, elapsed * 1000)
    }

    var hoverFraction: Double { avesd_overlay_hover_fraction(pointer) }

    func advance(elapsed: TimeInterval, inside: Bool) -> OverlayFrame? {
        copyFrame(changes: avesd_overlay_advance_changes(pointer, elapsed * 1000, inside))
    }

    private func copyFrame(changes: AvesdFrameChanges) -> OverlayFrame? {
        guard changes.panel || changes.icon || changes.scenery else { return nil }
        let source = avesd_overlay_frame(pointer)
        var redraw = changes.icon || changes.scenery || !frame.panel.hasSamePresentation(as: source.panel)
        frame.panel = source.panel
        if changes.panel, textLayoutID != nil {
            let mask = avesd_overlay_text_mask(pointer)
            let bounds: CGRect? = mask.active
                ? CGRect(x: mask.left, y: mask.top, width: mask.right - mask.left, height: mask.bottom - mask.top)
                : nil
            redraw = redraw || bounds != frame.summaryTextMask
            frame.summaryTextMask = bounds
        }
        if changes.icon {
            frame.icon = Array(UnsafeBufferPointer(start: source.icon, count: source.icon_count))
        }
        if changes.scenery {
            frame.scenery = Array(UnsafeBufferPointer(start: source.scenery, count: source.scenery_count))
        }
        return redraw ? frame : nil
    }
}

final class PlaybackRequest: Sendable {
    private enum State { case active, triggered, cancelled }
    private let state = OSAllocatedUnfairLock(initialState: State.active)

    var isCancelled: Bool { state.withLock { $0 == .cancelled } }

    func cancelPoll() {
        state.withLock { if $0 == .active { $0 = .cancelled } }
    }

    func claimForTrigger() {
        state.withLock { $0 = .triggered }
    }
}

@MainActor
struct PreparedPlayback {
    typealias Resolution = (OverlaySession.Presentation) -> Void
    let request: PlaybackRequest
    let start: (@escaping Resolution) -> Void

    init(request: PlaybackRequest = PlaybackRequest(), start: @escaping (@escaping Resolution) -> Void) {
        self.request = request
        self.start = start
    }

    func observing(_ observer: @escaping Resolution) -> Self {
        Self(request: request) { resolve in
            start { result in
                observer(result)
                resolve(result)
            }
        }
    }

    func startAndWait(if shouldStart: () -> Bool) async -> OverlaySession.Presentation? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { reply in
                guard shouldStart() else {
                    reply.resume(returning: nil)
                    return
                }
                start { reply.resume(returning: $0) }
            }
        } onCancel: { [request] in request.cancelPoll() }
    }
}

@MainActor
final class OverlaySession: ObservableObject {
    enum Input {
        enum Source: String { case poll, localTrigger = "local_trigger" }
        #if AVESD_LOCAL_PREVIEWS
        case preview(LocalPreview)
        #endif
        case event(Data, source: Source = .poll)
    }
    enum Presentation { case shown, superseded, expired }

    private let now: () -> Date
    private let openLink: (OverlayDetailLink) -> Void
    private var handle: PlaybackHandle?
    private var pending: (handle: PlaybackHandle, request: PlaybackRequest, expires: TimeInterval?, resolve: (Presentation) -> Void)?
    private var started = ContinuousClock.now
    var onFirstExpansion: (() -> Void)?
    @Published private(set) var frame = OverlayFrame()
    @Published private(set) var logo: NSImage?
    @Published private(set) var detailLinkHovered = false
    @Published var maximumCardHeight: CGFloat = .infinity
    var detailLinkBounds = CGRect.null
    var content: OverlayContent? { handle?.content }
    var availableDetailLink: OverlayDetailLink? {
        guard pending == nil, frame.panel.alive else { return nil }
        return content?.detailLink
    }
    var cardHeight = OverlayLayout.headerHeight
    var animating: Bool { handle?.frame.panel.animating == true }
    var textLayoutID: UUID? { handle?.textLayoutID }

    func setSummaryTextLine(_ positions: [SummaryTextAnchor: CGFloat], for id: UUID) {
        guard let handle, handle.textLayoutID == id, let next = handle.applyTextLine(positions) else { return }
        frame = next
    }

    init(now: @escaping () -> Date = Date.init,
         openLink: @escaping (OverlayDetailLink) -> Void = { link in Task { await link.open() } }) {
        self.now = now
        self.openLink = openLink
    }

    func openDetailLink(_ link: OverlayDetailLink) {
        guard availableDetailLink == link else { return }
        openLink(link)
    }

    /// Each accepted request resolves once when it appears, expires, or a newer request supersedes it.
    @discardableResult
    func play(_ input: Input, reduced: Bool, duration: TimeInterval, seed: UInt64 = .random(in: .min ... .max),
              at time: ContinuousClock.Instant = .now, expires: TimeInterval? = nil,
              resolve: @escaping (Presentation) -> Void = { _ in }) -> Bool {
        guard let playback = prepare(input, reduced: reduced, duration: duration, seed: seed, at: time, expires: expires) else {
            return false
        }
        playback.start(resolve)
        return true
    }

    func prepare(_ input: Input, reduced: Bool, duration: TimeInterval, seed: UInt64 = .random(in: .min ... .max),
                 at time: ContinuousClock.Instant = .now, expires: TimeInterval?) -> PreparedPlayback? {
        guard let next = PlaybackHandle(input, reduced: reduced, duration: duration, seed: seed) else { return nil }
        let request = PlaybackRequest()
        return PreparedPlayback(request: request) { [self] resolve in
            let displaced = pending
            pending = (next, request, expires, resolve)
            displaced?.resolve(.superseded)
            if let handle, handle.frame.panel.alive, handle.frame.panel.progress > 0, !reduced {
                handle.beginReplacement(elapsed: started.duration(to: time).timeInterval)
            } else {
                startPending(at: time)
            }
        }
    }

    @discardableResult
    private func startPending(at time: ContinuousClock.Instant) -> Bool {
        guard let pending else { return false }
        self.pending = nil
        if pending.request.isCancelled {
            pending.resolve(.superseded)
            return false
        }
        if let expires = pending.expires, expires <= now().timeIntervalSince1970 {
            pending.resolve(.expired)
            return false
        }
        handle = pending.handle
        started = time
        onFirstExpansion = nil
        logo = nil
        frame = pending.handle.frame
        pending.resolve(.shown)
        return true
    }

    func offerLogo(_ data: Data) {
        guard content?.airlineCode != nil, frame.panel.reveal_edge < OverlayLayout.origin.x + OverlayLayout.inset else { return }
        logo = NSImage(data: data)
    }

    func advance(to time: ContinuousClock.Instant = .now, pointer: CGPoint) -> Bool {
        guard let handle else { return false }
        let hovering = detailLinkBounds.contains(pointer)
        if hovering != detailLinkHovered { detailLinkHovered = hovering }
        let header = OverlayLayout.headerHeight
        let height = header + (min(cardHeight, maximumCardHeight) - header) * handle.hoverFraction
        let bounds = CGRect(origin: OverlayLayout.origin, size: CGSize(width: OverlayLayout.width, height: height))
        if let next = handle.advance(elapsed: started.duration(to: time).timeInterval, inside: bounds.contains(pointer)) {
            if !next.panel.alive, startPending(at: time) { return true }
            frame = next
            if pending == nil, next.panel.open_fraction > 0, let onFirstExpansion {
                self.onFirstExpansion = nil
                onFirstExpansion()
            }
        }
        return frame.panel.alive
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
