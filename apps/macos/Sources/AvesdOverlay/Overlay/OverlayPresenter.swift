import SwiftUI

@MainActor
final class OverlayPresenter {
    let logoCache: AirlineLogoCache?
    private let preferences: DaemonPreferences
    private let analytics: UsageAnalytics
    private let state = OverlaySession()
    private var panel: OverlayPanel?
    private var displayNumber: NSNumber?
    private lazy var detailLink = OverlayDetailLinkPresenter { [state] link in
        guard state.frame.panel.open_fraction == 1 else { return }
        state.openDetailLink(link)
    }
    private var playback: Task<Void, Never>?
    private var logoLookup: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var didWarmCache = false

    init(preferences: DaemonPreferences, analytics: UsageAnalytics, logoCache: AirlineLogoCache?) {
        self.preferences = preferences
        self.analytics = analytics
        self.logoCache = logoCache
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlacement),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification] {
            workspace.addObserver(self, selector: #selector(refreshPlacement), name: name, object: nil)
        }
        workspace.addObserver(self, selector: #selector(retireLink), name: NSWorkspace.willSleepNotification, object: nil)
    }

    func prepare(_ input: OverlaySession.Input, duration: Int? = nil, seed: UInt64 = .random(in: .min ... .max),
                 expires: TimeInterval? = nil) -> PreparedPlayback? {
        guard !NSScreen.screens.isEmpty,
              let playback = state.prepare(input, reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                                           duration: TimeInterval(duration ?? preferences.displaySeconds), seed: seed,
                                           expires: expires) else { return nil }
        return PreparedPlayback(request: playback.request) { [self] resolve in
            retireLink()
            playback.start { [weak self] result in
                guard result == .shown else { resolve(result); return }
                // A replacement can wait behind the previous event's fade.
                guard let self, let screen = self.screenForPlayback() else {
                    self?.displayNumber = nil
                    self?.panel?.orderOut(nil)
                    resolve(.superseded)
                    return
                }
                self.presentOverlay(input, on: screen)
                resolve(.shown)
            }
            startFrameUpdates()
        }
    }

    func stop() {
        playback?.cancel()
        logoLookup?.cancel()
        prefetchTask?.cancel()
        displayNumber = nil
        retireLink()
        panel?.orderOut(nil)
    }

    func setLogoPrefetch(_ enabled: Bool) {
        prefetchTask?.cancel()
        didWarmCache = false
        if enabled { warmLogos() }
    }

    func clearLogoCache() async throws {
        prefetchTask?.cancel()
        logoLookup?.cancel()
        didWarmCache = false
        try await logoCache?.clear()
    }

    private func screenForPlayback(keeping number: NSNumber? = nil) -> NSScreen? {
        let screens = NSScreen.screens
        if let number, let current = screens.first(where: { $0.overlayDisplayNumber == number }) { return current }
        let pointer = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? screens.first
    }

    @objc private func retireLink() {
        if let panel { detailLink.place(nil, above: panel) }
    }

    @objc private func refreshPlacement() {
        guard let panel, state.frame.panel.alive, panel.isVisible || displayNumber != nil else { return }
        retireLink()
        guard let screen = screenForPlayback(keeping: displayNumber) else {
            panel.orderOut(nil)
            return
        }
        position(panel, on: screen)
        if !panel.isVisible { panel.orderFrontRegardless() }
        if state.frame.panel.open_fraction == 1, let link = state.availableDetailLink {
            detailLink.place(.init(link: link, bounds: state.detailLinkBounds), above: panel)
        }
    }

    private func position(_ panel: OverlayPanel, on screen: NSScreen) {
        displayNumber = screen.overlayDisplayNumber
        let frame = screen.visibleFrame
        let top = frame.maxY - 32
        state.maximumCardHeight = max(OverlayLayout.headerHeight, top - frame.minY - OverlayLayout.origin.y)
        panel.setFrameTopLeftPoint(NSPoint(x: frame.maxX - panel.frame.width, y: top))
    }

    private func presentOverlay(_ input: OverlaySession.Input, on screen: NSScreen) {
        let panel = panelForPresentation()
        logoLookup?.cancel()
        position(panel, on: screen)
        panel.orderFrontRegardless()
        state.onFirstExpansion = analytics.overlayShown(input)

        if let slug = state.content?.airlineMark, let mark = AirlineMark(slug: slug), let logoCache {
            logoLookup = Task { [state] in
                if let data = await logoCache.logo(for: mark), !Task.isCancelled {
                    state.offerLogo(data)
                }
            }
            warmLogos()
        }
    }

    private func panelForPresentation() -> OverlayPanel {
        if let panel { return panel }

        let panel = OverlayPanel(size: OverlayLayout.panelSize)
        let host = NSHostingView(rootView: OverlayView(state: state) { [weak self, weak panel] geometry in
            guard let self, let panel else { return }
            panel.fit(cardHeight: geometry.height)
            detailLink.place(geometry.link, above: panel)
        })
        host.sizingOptions = []
        panel.contentView = host
        panel.ignoresMouseEvents = true
        self.panel = panel
        return panel
    }

    private func startFrameUpdates() {
        playback?.cancel()
        guard let panel else { return }
        playback = Task { [state, detailLink] in
            while !Task.isCancelled {
                let location = panel.mouseLocationOutsideOfEventStream
                let mouse = panel.isVisible ? CGPoint(x: location.x, y: panel.frame.height - location.y) : .zero
                guard state.advance(pointer: mouse) else {
                    detailLink.place(nil, above: panel)
                    panel.orderOut(nil)
                    return
                }
                do { try await Task.sleep(for: .milliseconds(state.animating ? 16 : 60)) }
                catch { return }
            }
        }
    }

    private func warmLogos() {
        guard let logoCache, !didWarmCache, preferences.preloadLogos else { return }
        didWarmCache = true
        prefetchTask = Task(priority: .utility) {
            for mark in AirlineMark.common {
                guard !Task.isCancelled else { return }
                _ = await logoCache.logo(for: mark)
            }
        }
    }
}

private extension NSScreen {
    var overlayDisplayNumber: NSNumber? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    }
}
