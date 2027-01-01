import AvesdEnvironment
import SwiftUI

enum SettingsPage: CaseIterable, Identifiable {
    case display, sources, polling, maintenance
    #if AVESD_LOCAL_PREVIEWS
    case previews
    #endif

    var id: Self { self }
    var title: String {
        switch self {
        case .display: SettingsText.pageDisplay.string
        case .sources: SettingsText.pageSources.string
        case .polling: SettingsText.pageRhythm.string
        case .maintenance: SettingsText.pageMaintenance.string
        #if AVESD_LOCAL_PREVIEWS
        case .previews: SettingsText.pagePreviews.string
        #endif
        }
    }
    var icon: String {
        switch self {
        case .display: "display"
        case .sources: "antenna.radiowaves.left.and.right"
        case .polling: "clock"
        case .maintenance: "wrench.and.screwdriver"
        #if AVESD_LOCAL_PREVIEWS
        case .previews: "play.rectangle"
        #endif
        }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var page: SettingsPage = .display
    var positions: [SettingsPage: CGRect] = [:]
    #if AVESD_LOCAL_PREVIEWS
    @Published private(set) var lastPreview: PreviewSelection?
    @Published var exporting: PreviewSelection?
    @Published var exportError: (selection: PreviewSelection, message: String)?
    var insertingReplay = false
    private let present: (PreviewSelection, @escaping (OverlaySession.Presentation) -> Void) -> Void
    private let defaults: UserDefaults

    init(defaults: UserDefaults, present: @escaping (PreviewSelection, @escaping (OverlaySession.Presentation) -> Void) -> Void) {
        self.defaults = defaults
        self.present = present
        if let data = defaults.data(forKey: "lastLocalPreview"),
           let saved = try? JSONDecoder().decode(PreviewSelection.self, from: data),
           DaemonPreferences.durations.contains(saved.holdSeconds), saved.entry != nil {
            lastPreview = saved
        }
    }

    func playPreview(_ selection: PreviewSelection) {
        present(selection) { [weak self] result in
            guard let self, result == .shown, selection != lastPreview else { return }
            insertingReplay = page == .previews && lastPreview == nil
            lastPreview = selection
            defaults.set(try? JSONEncoder().encode(selection), forKey: "lastLocalPreview")
        }
    }
    #endif
}

struct SettingsHeading: View {
    let title: String

    var body: some View {
        Text(title).font(.system(size: 27, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

struct SettingsView: View {
    let environment: AppEnvironment
    @ObservedObject var region: EventRegion
    @ObservedObject var preferences: DaemonPreferences
    @ObservedObject var polling: EventPolling
    let localServer: LocalMurmurServer
    let updates: SoftwareUpdates
    @ObservedObject var analytics: UsageAnalytics
    let cache: AirlineLogoCache?
    let changePrefetch: (Bool) -> Void
    let clearCache: () async throws -> Void

    var brandPresentation = 0
    @ObservedObject var navigation: SettingsNavigation
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focusedPage: SettingsPage?
    @FocusState private var focusedBrand: Bool
    @State private var statistics: LogoCacheStatistics?
    @State private var revision = 0
    @State private var showingAbout = false
    @State private var clearing = false
    @State private var readError: String?
    @State private var clearError: String?

    private var accent: Color {
        scheme == .dark ? Color(red: 0.64, green: 0.77, blue: 0.88) : Color(red: 0.20, green: 0.36, blue: 0.51)
    }

    var body: some View {
        let page = navigation.page
        let saved = navigation.positions[page]
        HStack(spacing: 0) {
            sidebar
            GeometryReader { viewport in
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            if navigation.page != .sources {
                                SettingsHeading(title: navigation.page.title)
                            }
                            switch navigation.page {
                            case .display: displaySettings
                            case .sources: SourceSettings(localServerURL: environment.channel.localServerURL,
                                                          preferences: preferences, polling: polling, region: region, localServer: localServer)
                            case .polling: PollingSettings(preferences: preferences)
                            case .maintenance: maintenanceSettings
                            #if AVESD_LOCAL_PREVIEWS
                            case .previews: LocalPreviews(navigation: navigation, holdSeconds: preferences.displaySeconds)
                            #endif
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 30)
                        .padding(.vertical, 26)
                        .id(page)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("settings-scroll")) } action: { frame in
                            guard page == navigation.page else { return }
                            #if AVESD_LOCAL_PREVIEWS
                            if page == .previews, navigation.insertingReplay, let old = navigation.positions[page],
                               frame.height > old.height {
                                navigation.insertingReplay = false
                                let offset = frame.height - old.height - old.minY
                                restore(scroll, page: page, offset: offset, range: frame.height - viewport.size.height)
                            }
                            #endif
                            navigation.positions[page] = frame
                        }
                    }
                    .coordinateSpace(name: "settings-scroll")
                    .onAppear {
                        if let saved {
                            restore(scroll, page: page, offset: -saved.minY, range: saved.height - viewport.size.height)
                        }
                    }
                }
            }
            .id(navigation.page)
            .background(scheme == .dark ? Color(white: 0.13) : Color(white: 0.99))
        }
        .tint(accent)
        .frame(minWidth: 640, minHeight: 420)
        .sheet(isPresented: $showingAbout, onDismiss: { focusedBrand = true }) { AboutView(environment: environment) }
    }

    private func restore(_ scroll: ScrollViewProxy, page: SettingsPage, offset: CGFloat, range: CGFloat) {
        guard range > 0, offset > 0 else { return }
        // The document and viewport align at the same fraction of the available scroll distance.
        scroll.scrollTo(page, anchor: UnitPoint(x: 0.5, y: min(1, offset / range)))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 24) {
            SidebarBrand(environment: environment, focused: $focusedBrand) { showingAbout = true }
                .id(brandPresentation)
                .padding(.horizontal, 8)
            VStack(spacing: 4) {
                ForEach(SettingsPage.allCases) { page in
                    let selected = page == navigation.page
                    Button {
                        navigation.page = page
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: page.icon).frame(width: 18)
                            Text(page.title).lineLimit(1)
                        }
                        .fontWeight(selected ? .semibold : .regular)
                        .foregroundStyle(selected ? accent : .primary)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading)
                        .background(selected ? accent.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused($focusedPage, equals: page)
                    .overlay {
                        if focusedPage == page {
                            RoundedRectangle(cornerRadius: 7).stroke(accent, lineWidth: 2).allowsHitTesting(false)
                        }
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .onMoveCommand { direction in
                let pages = SettingsPage.allCases
                guard let focusedPage, let index = pages.firstIndex(of: focusedPage),
                      direction == .down || direction == .up else { return }
                let next = pages[min(max(index + (direction == .down ? 1 : -1), 0), pages.count - 1)]
                self.focusedPage = next
                navigation.page = next
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 22)
        .frame(width: 190)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(scheme == .dark ? Color(red: 0.16, green: 0.18, blue: 0.21)
                                    : Color(red: 0.92, green: 0.94, blue: 0.96))
    }

    private var displaySettings: some View {
        SettingsRow(label: SettingsText.displayDuration.string) {
            Picker(SettingsText.displayDuration.string, selection: $preferences.displaySeconds) {
                ForEach(DaemonPreferences.durations, id: \.self) { seconds in
                    Text(SettingsText.displaySeconds(seconds).string).tag(seconds)
                }
            }
            .labelsHidden().pickerStyle(.segmented).fixedSize()
        }
    }

    private var maintenanceSettings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(SettingsText.cacheHeading.string).font(.headline)
            SettingsToggleRow(label: SettingsText.cachePreload.string, isOn: $preferences.preloadLogos)
                .onChange(of: preferences.preloadLogos, perform: changePrefetch)
            SettingsRow(label: SettingsText.cacheLocal.string) {
                Text(cacheDescription).foregroundStyle(.secondary)
                Button(SettingsText.cacheClear.string) {
                    clearing = true
                    clearError = nil
                    Task {
                        do { try await clearCache() }
                        catch { clearError = error.localizedDescription }
                        clearing = false
                        revision += 1
                    }
                }
                .disabled(cache == nil || clearing || (statistics?.isEmpty ?? true))
            }
            if let readError { Text(readError).foregroundStyle(.red) }
            if let clearError { Text(clearError).foregroundStyle(.red) }
            updates.settings
            if analytics.isAvailable {
                Text(SettingsText.analyticsHeading.string).font(.headline)
                Toggle(SettingsText.analyticsShare.string, isOn: Binding(
                    get: { analytics.isEnabled }, set: { analytics.setEnabled($0) }
                ))
                .toggleStyle(.switch)
                .disabled(analytics.isDisabledByDoNotTrack)
                Text(analytics.isDisabledByDoNotTrack
                     ? SettingsText.analyticsDisabled.string
                     : SettingsText.analyticsDescription.string)
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .task(id: revision) {
            do {
                let snapshot = try await cache?.statistics()
                if !Task.isCancelled { statistics = snapshot; readError = nil }
            } catch {
                if !Task.isCancelled { statistics = nil; readError = error.localizedDescription }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AirlineLogoCache.didChange).receive(on: RunLoop.main)) { _ in revision += 1 }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in revision += 1 }
    }

    private var cacheDescription: String {
        guard cache != nil else { return SettingsText.cacheUnavailable.string }
        guard let statistics else {
            return readError == nil ? SettingsText.cacheLoading.string : SettingsText.cacheUnavailable.string
        }
        let size = statistics.bytes == 0
            ? SettingsText.cacheZeroBytes.string
            : ByteCountFormatter.string(fromByteCount: Int64(statistics.bytes), countStyle: .file)
        let count = SettingsText.cacheCount(statistics.count, size).string
        return statistics.downloading ? count + " · " + SettingsText.cacheDownloading.string : count
    }
}
