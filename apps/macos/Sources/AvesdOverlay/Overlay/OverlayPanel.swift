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
final class OverlayDetailLinkPanel: OverlayPanel {
    private let targetView = LinkTargetView()

    init(activate: @escaping (OverlayDetailLink) -> Void) {
        super.init(size: .zero)
        // A completely clear window also passes mouse events through its content.
        backgroundColor = NSColor(white: 0, alpha: 0.01)
        targetView.activate = activate
        targetView.setAccessibilityElement(false)
        contentView = targetView
        setAccessibilityElement(false)
    }

    func place(_ region: OverlayDetailLinkRegion?, above overlay: NSWindow) {
        guard let region, overlay.isVisible else {
            targetView.link = nil
            if parent != nil { orderOut(nil) }
            return
        }
        let bounds = region.bounds
        let local = NSRect(x: bounds.minX, y: overlay.frame.height - bounds.maxY,
                           width: bounds.width, height: bounds.height)
        let visible = local.intersection(NSRect(origin: .zero, size: overlay.frame.size))
        guard !visible.isEmpty else { place(nil, above: overlay); return }
        targetView.link = region.link
        setFrame(overlay.convertToScreen(visible), display: true)
        if parent !== overlay { overlay.addChildWindow(self, ordered: .above) }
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
