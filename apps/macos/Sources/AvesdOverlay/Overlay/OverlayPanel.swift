import AppKit

class OverlayPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func fit(cardHeight: CGFloat) {
        let height = max(OverlayLayout.panelSize.height, ceil(OverlayLayout.origin.y + cardHeight))
        guard height != frame.height else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: false)
    }
}

struct OverlayDetailLinkRegion: Equatable {
    let link: OverlayDetailLink
    let bounds: CGRect
}

// WindowServer passes clicks through the entire main panel. Only this child accepts a click.
@MainActor
final class OverlayDetailLinkPresenter {
    private let activate: (OverlayDetailLink) -> Void
    private var panel: OverlayPanel?
    private lazy var targetView = LinkTargetView()

    init(activate: @escaping (OverlayDetailLink) -> Void) {
        self.activate = activate
    }

    private func panelForPresentation() -> OverlayPanel {
        if let panel { return panel }
        let panel = OverlayPanel(size: .zero)
        // A completely clear window also passes mouse events through its content.
        panel.backgroundColor = NSColor(white: 0, alpha: 0.01)
        targetView.activate = activate
        targetView.setAccessibilityElement(false)
        panel.contentView = targetView
        panel.setAccessibilityElement(false)
        self.panel = panel
        return panel
    }

    private func hide() {
        guard let panel else { return }
        targetView.link = nil
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    func place(_ region: OverlayDetailLinkRegion?, above overlay: NSWindow) {
        guard let region, !region.bounds.isEmpty, overlay.isVisible, let screen = overlay.screen else {
            hide()
            return
        }
        let bounds = region.bounds
        let local = NSRect(x: bounds.minX, y: overlay.frame.height - bounds.maxY,
                           width: bounds.width, height: bounds.height)
        let visible = overlay.convertToScreen(local).intersection(overlay.frame).intersection(screen.visibleFrame)
        guard !visible.isEmpty else { hide(); return }
        let panel = panelForPresentation()
        if panel.frame != visible {
            targetView.link = nil
            panel.setFrame(visible, display: true)
        }
        targetView.link = region.link
        if panel.parent !== overlay { overlay.addChildWindow(panel, ordered: .above) }
    }
}

private final class LinkTargetView: NSView {
    var activate: ((OverlayDetailLink) -> Void)?
    var link: OverlayDetailLink? {
        didSet { if oldValue != link { pressed = nil } }
    }
    private var pressed: OverlayDetailLink?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) { pressed = link }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        guard let pressed, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        activate?(pressed)
    }
}
