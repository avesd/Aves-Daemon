import AvesdEnvironment
import Combine
import Darwin
import Foundation

enum AgentClient: String, Codable, CaseIterable {
    case codex, claudeCode, claudeDesktop, json

    var label: String {
        switch self {
        case .codex: "Codex"
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .json: SettingsText.agentOther.string
        }
    }

    var registrationCommand: String? {
        switch self {
        case .codex: "codex mcp add"
        case .claudeCode: "claude mcp add --scope user --transport stdio"
        case .claudeDesktop, .json: nil
        }
    }
}

struct AgentConnection: Identifiable, Codable {
    let id: UUID
    let name: String
    let client: AgentClient

    var registrationName: String {
        let label = name.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(8)
        let identifier = id.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        return label.isEmpty ? "avesd-\(identifier)" : "avesd-\(label)-\(identifier)"
    }
}

@MainActor
final class AgentAccess: ObservableObject {
    @Published var enabled: Bool {
        didSet { defaults.set(enabled, forKey: "agentNotesEnabled") }
    }
    @Published private(set) var connections: [AgentConnection]
    private let defaults: UserDefaults
    private let directory: URL

    init(defaults: UserDefaults, directory: URL) {
        self.defaults = defaults
        self.directory = directory
        enabled = defaults.bool(forKey: "agentNotesEnabled")
        connections = defaults.data(forKey: "agentConnections").flatMap {
            try? JSONDecoder().decode([AgentConnection].self, from: $0)
        } ?? []
    }

    var enablesPlaybackOnFirstConnection: Bool {
        defaults.object(forKey: "agentConnections") == nil && (enabled || defaults.object(forKey: "agentNotesEnabled") == nil)
    }

    func connect(client: AgentClient, name: String, port: UInt16, preferences: DaemonPreferences) throws -> AgentConnection {
        let enablePlayback = enablesPlaybackOnFirstConnection
        let credential = AgentCredential(port: port)
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let connection = AgentConnection(id: credential.id, name: label.isEmpty ? client.label : label, client: client)
        let data = try JSONEncoder().encode(credential)
        let records = connections + [connection]
        let metadata = try JSONEncoder().encode(records)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let file = credentialFile(for: connection)
        let fd = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        defaults.set(metadata, forKey: "agentConnections")
        connections = records
        if enablePlayback {
            preferences.localServerEnabled = true
            preferences.allowsTriggers = true
            enabled = true
        }
        return connection
    }

    func revoke(_ connection: AgentConnection) throws {
        let records = connections.filter { $0.id != connection.id }
        defaults.set(try JSONEncoder().encode(records), forKey: "agentConnections")
        connections = records
        do { try FileManager.default.removeItem(at: credentialFile(for: connection)) }
        catch let error as CocoaError where error.code == .fileNoSuchFile {}
    }

    func credential(for id: UUID) throws -> AgentCredential? {
        guard let connection = connections.first(where: { $0.id == id }) else { return nil }
        let credential = try JSONDecoder().decode(AgentCredential.self, from: Data(contentsOf: credentialFile(for: connection)))
        return credential.id == id ? credential : nil
    }

    func configuration(for connection: AgentConnection, bundle: Bundle = .main) throws -> String {
        let command = bundle.bundleURL.appending(path: "Contents/Helpers/avesd-mcp").path
        let args = ["--connection", credentialFile(for: connection).path]
        let name = connection.registrationName
        if let registration = connection.client.registrationCommand {
            let quoted = ([name, "--", command] + args).map {
                "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'"
            }
            return registration + " " + quoted.joined(separator: " ")
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "mcpServers": [name: ["command": command, "args": args] as [String: Any]]
        ], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    func credentialFile(for connection: AgentConnection) -> URL {
        directory.appending(path: connection.id.uuidString + ".json")
    }
}
