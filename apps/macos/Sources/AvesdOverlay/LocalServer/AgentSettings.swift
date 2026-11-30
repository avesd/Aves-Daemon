import AvesdEnvironment
import SwiftUI

struct AgentSettings: View {
    @ObservedObject var access: AgentAccess
    @ObservedObject var preferences: DaemonPreferences
    let port: UInt16
    @State private var adding = false
    @State private var client = AgentClient.codex
    @State private var name = ""
    @State private var feedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SettingsText.agentTitle.string).font(.headline)
            Toggle(SettingsText.agentEnable.string, isOn: $access.enabled)
            if access.enabled && (!preferences.localServerEnabled || !preferences.allowsTriggers) {
                Text(SettingsText.agentPrerequisites.string).font(.callout).foregroundStyle(.secondary)
            }
            Button(SettingsText.agentConnect.string) {
                name = ""
                adding = true
            }
            ForEach(access.connections) { connection in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: connection.name)
                        Text(verbatim: connection.registrationName)
                            .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).help(connection.registrationName)
                    }
                    Spacer()
                    Button(SettingsText.agentCopySetup.string) { copy(connection) }
                    Button(SettingsText.agentRevoke.string, role: .destructive) {
                        do { try access.revoke(connection); feedback = nil }
                        catch { feedback = error.localizedDescription }
                    }
                    .accessibilityLabel(SettingsText.agentRevokeNamed(connection.name).string)
                }
            }
            if let feedback { Text(feedback).font(.callout).textSelection(.enabled) }
        }
        .sheet(isPresented: $adding) {
            VStack(alignment: .leading, spacing: 14) {
                Text(SettingsText.agentConnect.string).font(.headline)
                Text(SettingsText.agentConsent.string)
                if access.enablesPlaybackOnFirstConnection && (!preferences.localServerEnabled || !preferences.allowsTriggers) {
                    Text(SettingsText.agentEnablePlayback.string).font(.callout)
                } else if !access.enablesPlaybackOnFirstConnection && (!access.enabled || !preferences.localServerEnabled || !preferences.allowsTriggers) {
                    Text(SettingsText.agentPairWhilePaused.string).font(.callout)
                }
                Picker(SettingsText.agentClient.string, selection: $client) {
                    ForEach(AgentClient.allCases, id: \.self) { value in Text(verbatim: value.label).tag(value) }
                }
                TextField(SettingsText.agentName.string, text: $name, prompt: Text(verbatim: client.label))
                HStack {
                    Spacer()
                    Button(SettingsText.actionCancel.string) { adding = false }.keyboardShortcut(.cancelAction)
                    Button(SettingsText.agentAuthorize.string) {
                        do {
                            let connection = try access.connect(client: client, name: name, port: port, preferences: preferences)
                            copy(connection)
                        }
                        catch { feedback = error.localizedDescription }
                        adding = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }.padding(20).frame(width: 400)
        }
    }

    private func copy(_ connection: AgentConnection) {
        do {
            let value = try access.configuration(for: connection)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            guard pasteboard.setString(value, forType: .string) else {
                feedback = SettingsText.serverCopyFailed.string
                return
            }
            feedback = connection.client.registrationCommand == nil ? SettingsText.agentCopiedConfig.string
                : SettingsText.agentCopiedCommand(connection.client.label).string
        } catch { feedback = error.localizedDescription }
    }
}
