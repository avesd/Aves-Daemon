import AvesdEnvironment
import SwiftUI

struct SourceSettings: View {
    let localServerURL: URL
    @ObservedObject var preferences: DaemonPreferences
    @ObservedObject var polling: EventPolling
    @ObservedObject var region: EventRegion
    @ObservedObject var localServer: LocalMurmurServer
    @State private var editing: MurmurSource?
    @State private var dragging: UUID?
    @State private var target: UUID?
    @FocusState private var focusedOptions: UUID?

    var body: some View {
        if let source = editing {
            SourceEditor(source: source, preferences: preferences) { editing = nil }
        } else {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    SettingsHeading(title: SettingsPage.sources.title)
                    Spacer()
                    Button { editing = MurmurSource(name: "", address: "", mode: .regional) } label: {
                        Label(SettingsText.sourceAdd.string, systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(SettingsText.sourceGroup.string).font(.headline)
                        Spacer()
                        Text(SettingsText.sourceInclude.string).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(SettingsText.sourceOrderHelp.string)
                        .font(.callout).foregroundStyle(.secondary)
                    ForEach($preferences.sources) { $source in
                        let index = preferences.sources.firstIndex { $0.id == source.id } ?? 0
                        HStack(spacing: 12) {
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 32)
                                .contentShape(Rectangle())
                                .onDrag {
                                    dragging = source.id
                                    return NSItemProvider(object: source.id.uuidString as NSString)
                                } preview: { Text(source.displayName).padding(6) }
                                .help(SettingsText.sourceDrag(source.displayName).string)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.displayName).font(.headline)
                                status(of: source)
                                    .font(.caption).foregroundStyle(.secondary)
                                let address = source.resolvedAddress(localServerURL: localServerURL)
                                Text(address).font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                    .help(address)
                            }
                            Spacer(minLength: 4)
                            Menu {
                                if source.mode != .local { Button(SettingsText.sourceEditAction.string) { editing = source } }
                                Button(SettingsText.sourceUp.string) { move(source.id, to: index - 1) }
                                    .disabled(index == 0)
                                Button(SettingsText.sourceDown.string) { move(source.id, to: index + 1) }
                                    .disabled(index + 1 >= preferences.sources.count)
                            } label: { Image(systemName: "ellipsis.circle") }
                            .menuStyle(.borderlessButton).fixedSize()
                            .focused($focusedOptions, equals: source.id)
                            .accessibilityLabel(SettingsText.sourceOptions(source.displayName).string)
                            Toggle(SettingsText.sourcePoll(source.displayName).string, isOn: $source.enabled)
                                .labelsHidden().toggleStyle(.switch)
                                .help(SettingsText.sourceInclude.string)
                        }
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                        .overlay {
                            if target == source.id, let from = preferences.sources.firstIndex(where: { $0.id == dragging }), from != index {
                                Rectangle().fill(.tint).frame(height: 2)
                                    .frame(maxHeight: .infinity, alignment: from < index ? .bottom : .top)
                                    .allowsHitTesting(false)
                            }
                        }
                        .dropDestination(for: String.self) { items, _ in
                            defer { target = nil; dragging = nil }
                            guard let value = items.first, let id = UUID(uuidString: value), id == dragging else { return false }
                            move(id, to: index)
                            return true
                        } isTargeted: { active in
                            if active { target = source.id }
                            else if target == source.id { target = nil }
                        }
                        Divider()
                    }
                    if preferences.sources.isEmpty {
                        Text(SettingsText.sourceNone.string).foregroundStyle(.secondary)
                    }
                }
                if preferences.usesRegion { RegionSettings(region: region) }
                LocalServerSettings(preferences: preferences, server: localServer)
            }
        }
    }

    private func move(_ id: UUID, to index: Int) {
        guard preferences.sources.indices.contains(index), preferences.sources[index].id != id,
              let source = preferences.sources.first(where: { $0.id == id }) else { return }
        preferences.moveSource(id, to: index)
        focusedOptions = id
        if let window = NSApp.keyWindow {
            let message = SettingsText.sourceMoved(source.displayName, index + 1, preferences.sources.count).string
            NSAccessibility.post(element: window, notification: .announcementRequested,
                                 userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }

    @ViewBuilder
    private func status(of source: MurmurSource) -> some View {
        if source.mode == .local && !localServer.state.isRunning {
            Text(SettingsText.sourceStopped.string)
        } else if !source.enabled {
            Text(SettingsText.sourcePollingOff.string)
        } else if let result = polling.status(for: source, cell: region.availableCell) {
            if let deadline = result.retryAfter, deadline > .now {
                TimelineView(.explicit([.now, deadline])) { context in
                    Text(result.summary(at: context.date))
                }
            } else {
                Text(result.summary(at: .now))
            }
        } else {
            Text(SettingsText.sourceWaiting.string)
        }
    }
}

private struct SourceEditor: View {
    @ObservedObject var preferences: DaemonPreferences
    @State private var draft: MurmurSource
    @FocusState private var editingName: Bool
    @State private var confirmingRemoval = false
    @State private var nameEdited = false
    @State private var addressEdited = false
    let finish: () -> Void

    init(source: MurmurSource, preferences: DaemonPreferences, finish: @escaping () -> Void) {
        _draft = State(initialValue: source)
        self.preferences = preferences
        self.finish = finish
    }

    private var cleaned: MurmurSource {
        var value = draft
        value.name = value.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        value.address = value.address.trimmingCharacters(in: .whitespacesAndNewlines)
        return value
    }

    private var sourceIndex: Int? {
        preferences.sources.firstIndex { $0.id == draft.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsHeading(title: sourceIndex == nil ? SettingsText.sourceAdd.string : SettingsText.sourceEdit.string)
            VStack(alignment: .leading, spacing: 5) {
                Text(SettingsText.sourceName.string)
                TextField(SettingsText.sourceName.string, text: Binding(
                    get: { draft.displayName },
                    set: { if $0 != draft.displayName { draft.name = $0 } }
                )).labelsHidden().focused($editingName)
                .onChange(of: draft.name) { _ in nameEdited = true }
                if nameEdited && cleaned.displayName.isEmpty {
                    Text(SettingsText.sourceNameRequired.string).foregroundStyle(.red)
                }
            }
            Picker(SettingsText.sourceEndpoint.string, selection: $draft.mode) {
                Text(SettingsText.sourceRegional.string).tag(MurmurSource.Mode.regional)
                Text(SettingsText.sourceFixed.string).tag(MurmurSource.Mode.fixed)
            }
            VStack(alignment: .leading, spacing: 5) {
                let label = draft.mode == .regional ? SettingsText.sourceBaseURL.string : SettingsText.sourceEventURL.string
                Text(label)
                TextField(label, text: $draft.address).labelsHidden()
                    .onChange(of: draft.address) { _ in addressEdited = true }
                if (addressEdited || !cleaned.address.isEmpty), case .failure(let error) = cleaned.validatedAddress {
                    Text(error.message.string).foregroundStyle(.red)
                } else if draft.mode == .regional {
                    Text(SettingsText.sourceUrlHelp.string).font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack {
                if let index = sourceIndex {
                    let source = preferences.sources[index]
                    Button(SettingsText.sourceRemove.string, role: .destructive) { confirmingRemoval = true }
                        .alert(SettingsText.sourceConfirmRemove(source.displayName).string, isPresented: $confirmingRemoval) {
                            Button(SettingsText.actionCancel.string, role: .cancel) {}
                            Button(SettingsText.sourceRemove.string, role: .destructive) {
                                preferences.sources.removeAll { $0.id == source.id }
                                finish()
                            }
                        } message: {
                            if source.enabled && !preferences.sources.contains(where: { $0.id != source.id && $0.enabled }) {
                                Text(SettingsText.sourceLastEnabled.string)
                            }
                        }
                }
                Spacer()
                Button(SettingsText.actionCancel.string, action: finish).keyboardShortcut(.cancelAction)
                Button(SettingsText.actionSave.string) {
                    preferences.saveSource(cleaned)
                    finish()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(cleaned.displayName.isEmpty || cleaned.configuredURL == nil)
            }
        }
        .onAppear { editingName = true }
    }
}
