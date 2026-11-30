import AvesdEnvironment
import Combine
import SwiftUI

@MainActor
final class OverlayApp: NSObject, NSApplicationDelegate {
    private let environment: AppEnvironment
    private let analytics: UsageAnalytics
    private let updates: SoftwareUpdates
    private let region: EventRegion
    private let preferences: DaemonPreferences
    private let eventPolling: EventPolling
    private let localEvents: LocalEventStore
    private let presenter: OverlayPresenter
    #if AVESD_LOCAL_PREVIEWS
    private lazy var navigation = SettingsNavigation(defaults: environment.preferences) { [presenter] selection, resolve in
        guard let entry = selection.entry else { return }
        presenter.play(.preview(entry), duration: selection.holdSeconds, seed: selection.seed, resolve: resolve)
    }
    #else
    private let navigation = SettingsNavigation()
    #endif
    private lazy var localServer = LocalMurmurServer(
        port: environment.channel.localPort,
        events: localEvents,
        agents: AgentAccess(defaults: environment.preferences, directory: environment.supportDirectory.appending(path: "agent-connections")),
        credential: LocalServerToken(service: environment.localTokenService).value(reset:),
        allowsTrigger: { [preferences] in preferences.allowsTriggers },
        trigger: { [eventPolling, presenter] id, event, expires in
            eventPolling.trigger(id: id, data: event, expires: expires) { data, deadline, resolve in
                presenter.play(.event(data, source: .localTrigger), expires: deadline, resolve: resolve)
            }
        },
        onReady: { [preferences] in preferences.addLocalSourceIfNeeded() }
    )
    private var serverSubscription: AnyCancellable?
    private var scheduleSubscription: AnyCancellable?
    private var statusItem: NSStatusItem?
    private var polling: Task<Void, Never>?
    private var settingsController: NSWindowController?

    init(environment: AppEnvironment) {
        self.environment = environment
        let defaults = environment.preferences
        region = EventRegion(defaults: defaults)
        preferences = DaemonPreferences(defaults: defaults)
        localEvents = LocalEventStore(url: environment.supportDirectory.appending(path: "local-server/events.sqlite"))
        eventPolling = EventPolling(defaults: defaults, localServerURL: environment.channel.localServerURL, localEvents: localEvents)
        analytics = UsageAnalytics(isAvailable: environment.channel.allowsUsageStatistics, defaults: defaults)
        updates = SoftwareUpdates(environment: environment)
        let logoCache = environment.cachesDirectory.map { AirlineLogoCache(directory: $0.appending(path: "airline-logos")) }
        presenter = OverlayPresenter(preferences: preferences, analytics: analytics, logoCache: logoCache)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let locationItem = installMenuBarItem()
        analytics.appStarted()
        if preferences.usesRegion { region.refreshIfNeeded() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
            name: NSWorkspace.didWakeNotification, object: nil)
        observeEventSources(locationItem: locationItem)
    }

    private func installMenuBarItem() -> NSMenuItem {
        let channel = environment.channel
        let status = NSStatusBar.system.statusItem(withLength: channel.badge.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength)
        status.button?.image = MenuBarBrand.image(showsUpdate: false)
        if !channel.badge.isEmpty {
            status.button?.imagePosition = .imageLeading
            status.button?.font = .systemFont(ofSize: 10, weight: .semibold)
            status.button?.title = channel.badge
        }
        status.button?.toolTip = environment.statusLabel
        status.button?.setAccessibilityLabel(environment.statusLabel)
        let menu = NSMenu()
        let locationItem = menu.addItem(withTitle: SettingsText.menuLocation.string,
                                        action: #selector(useMyLocation), keyEquivalent: "")
        locationItem.target = self
        menu.addItem(withTitle: SettingsText.menuSettings.string, action: #selector(showSettings), keyEquivalent: ",").target = self
        updates.attach(to: menu, button: status.button)
        menu.addItem(.separator())
        menu.addItem(withTitle: SettingsText.menuQuit(channel.appName).string, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        statusItem = status
        return locationItem
    }

    private func observeEventSources(locationItem: NSMenuItem) {
        serverSubscription = preferences.$localServerEnabled.removeDuplicates().sink { [weak self] enabled in
            guard let self else { return }
            if enabled { localServer.start() } else { localServer.stop() }
        }
        var previousSources = preferences.sources
        scheduleSubscription = preferences.$sources.removeDuplicates()
            .combineLatest(preferences.$polling.removeDuplicates(), region.$selection.map(\.pollingSelection).removeDuplicates(),
                           localServer.$state.map(\.isRunning).removeDuplicates())
            .sink { [weak self] sources, _, _, _ in
                guard let self else { return }
                locationItem.isHidden = !sources.contains { $0.enabled && $0.mode == .regional }
                let changed = previousSources.filter { old in
                    !sources.contains { $0.id == old.id && $0.address == old.address && $0.mode == old.mode }
                }
                eventPolling.clearStatus(for: Set(changed.map(\.id)))
                previousSources = sources
                restartPolling()
            }
    }

    private func restartPolling() {
        polling?.cancel()
        polling = Task { [preferences, region, localServer, eventPolling, presenter] in
            await eventPolling.run(preferences: preferences, region: region, sources: {
                preferences.sources.filter { $0.mode != .local || localServer.state.isRunning }
            }) { data, expires, resolve in
                presenter.play(.event(data), expires: expires, resolve: resolve)
            }
        }
    }

    @objc private func didWake() {
        if preferences.usesRegion { region.refreshIfNeeded(afterWake: true) }
    }

    @objc private func useMyLocation() {
        navigation.page = .sources
        showSettings()
        region.useMyLocation()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        serverSubscription?.cancel()
        scheduleSubscription?.cancel()
        localServer.stop()
        polling?.cancel()
        presenter.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    @objc func showSettings() {
        if settingsController == nil {
            let settings = SettingsView(
                environment: environment, region: region, preferences: preferences, polling: eventPolling,
                localServer: localServer, updates: updates, analytics: analytics, cache: presenter.logoCache,
                changePrefetch: presenter.setLogoPrefetch, clearCache: presenter.clearLogoCache, navigation: navigation
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: settings))
            window.title = SettingsText.windowSettings(environment.channel.appName).string
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 780, height: 530))
            window.isReleasedWhenClosed = false
            window.standardWindowButton(.closeButton)?.keyEquivalent = "w"
            window.standardWindowButton(.closeButton)?.keyEquivalentModifierMask = .command
            window.center()
            settingsController = NSWindowController(window: window)
        } else if let window = settingsController?.window, !window.isVisible,
                  let host = window.contentViewController as? NSHostingController<SettingsView> {
            host.rootView.brandPresentation += 1
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsController?.showWindow(nil)
        settingsController?.window?.makeKeyAndOrderFront(nil)
    }
}
