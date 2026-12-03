import SwiftUI

@MainActor
final class OverlayPresenter {
    let logoCache: AirlineLogoCache?
    private let preferences: DaemonPreferences
    private let analytics: UsageAnalytics
    private let state = OverlaySession()
    private var panel: OverlayPanel?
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
    }

    func prepare(_ input: OverlaySession.Input, duration: Int? = nil, seed: UInt64 = .random(in: .min ... .max),
                 expires: TimeInterval? = nil) -> PreparedPlayback? {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main,
              let playback = state.prepare(input, reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                                           duration: TimeInterval(duration ?? preferences.displaySeconds), seed: seed,
                                           expires: expires) else { return nil }
        return PreparedPlayback(request: playback.request) { [self] resolve in
            playback.start { [weak self] result in
                if result == .shown { self?.presentOverlay(input, on: screen) }
                resolve(result)
            }
            startFrameUpdates()
        }
    }

    func stop() {
        playback?.cancel()
        logoLookup?.cancel()
        prefetchTask?.cancel()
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

    private func presentOverlay(_ input: OverlaySession.Input, on screen: NSScreen) {
        let panel = panelForPresentation()
        logoLookup?.cancel()
        detailLink.place(nil, above: panel)
        let frame = screen.visibleFrame
        let top = frame.maxY - 32
        state.maximumCardHeight = max(OverlayLayout.headerHeight, top - frame.minY - OverlayLayout.origin.y)
        panel.setFrameTopLeftPoint(NSPoint(x: frame.maxX - panel.frame.width, y: top))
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
                let mouse = CGPoint(x: location.x, y: panel.frame.height - location.y)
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
