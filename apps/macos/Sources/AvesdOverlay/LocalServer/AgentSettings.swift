import AvesdEnvironment
import SwiftUI

@MainActor
struct AgentSetupFeedback {
    private var pending = Set<UUID>()
    private var copied: UUID?

    mutating func copy(_ connection: AgentConnection, access: AgentAccess, write: (String) -> Bool) {
        copied = nil
        guard let value = try? access.configuration(for: connection), write(value) else {
            pending.insert(connection.id)
            return
        }
        pending.remove(connection.id)
        copied = connection.id
    }

    func message(for connection: AgentConnection) -> String? {
        if pending.contains(connection.id) { return SettingsText.agentCopyFailed.string }
        guard copied == connection.id else { return nil }
        return connection.client.registrationCommand == nil ? SettingsText.agentCopiedConfig.string
            : SettingsText.agentCopiedCommand(connection.client.label).string
    }

    mutating func remove(_ id: UUID) {
        pending.remove(id)
        if copied == id { copied = nil }
    }
}

struct AgentSettings: View {
    @ObservedObject var access: AgentAccess
    @ObservedObject var preferences: DaemonPreferences
    let port: UInt16
    let listener: LocalMurmurServer.State
    @State private var adding = false
    @State private var client = AgentClient.codex
    @State private var name = ""
    @State private var setup = AgentSetupFeedback()
    @State private var creationError: String?
    @State private var revocationError: String?
    @State private var newConnection: UUID?
    @FocusState private var focusedCopy: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SettingsText.agentTitle.string).font(.headline)
            Toggle(SettingsText.agentEnable.string, isOn: $access.enabled)
            if access.enabled {
                if case .failed = listener {
                    Text(SettingsText.agentRetryServer.string).font(.callout).foregroundStyle(.secondary)
                } else if !preferences.localServerEnabled || !preferences.allowsTriggers {
                    Text(SettingsText.agentPrerequisites.string).font(.callout).foregroundStyle(.secondary)
                }
            }
            Button(SettingsText.agentConnect.string) {
                name = ""
                creationError = nil
                adding = true
            }
            if let revocationError { Text(revocationError).font(.callout).textSelection(.enabled) }
            ForEach(access.connections) { connection in
                connectionRow(connection)
            }
        }
        .sheet(isPresented: $adding, onDismiss: {
            if let newConnection {
                focusedCopy = newConnection
                self.newConnection = nil
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                Text(SettingsText.agentConnect.string).font(.headline)
                Text(SettingsText.agentConsent.string)
                if access.enablesPlaybackOnFirstConnection && (!preferences.localServerEnabled || !preferences.allowsTriggers) {
                    Text(SettingsText.agentEnablePlayback.string).font(.callout)
                } else if case .failed = listener {
                    Text(SettingsText.agentRetryServer.string).font(.callout)
                } else if !access.enablesPlaybackOnFirstConnection && (!access.enabled || !listener.isRunning || !preferences.allowsTriggers) {
                    Text(SettingsText.agentPairWhilePaused.string).font(.callout)
                }
                Picker(SettingsText.agentClient.string, selection: $client) {
                    ForEach(AgentClient.allCases, id: \.self) { value in Text(verbatim: value.label).tag(value) }
                }
                TextField(SettingsText.agentName.string, text: $name, prompt: Text(verbatim: client.label))
                if let creationError { Text(creationError).font(.callout).foregroundStyle(.red) }
                HStack {
                    Spacer()
                    Button(SettingsText.actionCancel.string) { adding = false }.keyboardShortcut(.cancelAction)
                    Button(SettingsText.agentAuthorize.string) {
                        do {
                            let connection = try access.connect(client: client, name: name, port: port, preferences: preferences)
                            copy(connection)
                            newConnection = connection.id
                            adding = false
                        } catch {
                            creationError = error.localizedDescription
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }.padding(20).frame(width: 400)
        }
    }

    private func connectionRow(_ connection: AgentConnection) -> some View {
        let identity = "\(connection.name), \(connection.client.label), \(connection.registrationName.suffix(8))"
        let message = setup.message(for: connection)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: connection.name)
                    Text(verbatim: connection.registrationName)
                        .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).help(connection.registrationName)
                }
                Spacer()
                Button(SettingsText.agentCopySetup.string) { copy(connection) }
                    .focused($focusedCopy, equals: connection.id)
                    .accessibilityLabel(SettingsText.agentCopySetupNamed(identity).string)
                    .accessibilityHint(message ?? "")
                Button(SettingsText.agentRevoke.string, role: .destructive) { revoke(connection) }
                    .accessibilityLabel(SettingsText.agentRevokeNamed(identity).string)
            }
            if let message { Text(message).font(.callout).textSelection(.enabled) }
        }
    }

    private func copy(_ connection: AgentConnection) {
        setup.copy(connection, access: access) { value in
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            return pasteboard.setString(value, forType: .string)
        }
    }

    private func revoke(_ connection: AgentConnection) {
        revocationError = nil
        do {
            try access.revoke(connection)
        } catch {
            if access.connections.contains(where: { $0.id == connection.id }) {
                revocationError = error.localizedDescription
                return
            }
            revocationError = SettingsText.agentCleanupFailed(connection.registrationName).string
        }
        setup.remove(connection.id)
    }
}
