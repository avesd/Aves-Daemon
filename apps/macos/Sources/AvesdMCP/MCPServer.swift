import AvesdEnvironment
import Foundation

@MainActor
final class MCPServer {
    private typealias Object = [String: Any]
    private static let modernVersion = "2026-07-28"
    private static let legacyVersions = ["2025-11-25", "2025-06-18", "2024-11-05"]
    private static let tool: Object = [
        "name": "show_note",
        "description": "Show a brief note at the edge of the user's Mac screen. Use when the user wants a reminder or task result.",
        "inputSchema": ["type": "object", "required": ["summary"], "additionalProperties": false,
                        "properties": ["summary": ["type": "string", "minLength": 1, "description": "A short, visible summary."],
                                       "detail": ["type": "string", "description": "Optional text shown on hover."]]]
    ]
    private let client: DaemonClient
    private let info: [String: String]
    private var initialized = false
    private var pending: [AnyHashable: Task<Void, Never>] = [:]

    init(client: DaemonClient, version: String) {
        self.client = client
        info = ["name": "avesd", "version": version]
    }

    func receive(_ data: Data) {
        let value: Any
        do { value = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) }
        catch { failure(NSNull(), -32700, "Parse error"); return }
        guard let request = value as? Object, request["jsonrpc"] as? String == "2.0",
              let method = request["method"] as? String else { failure(NSNull(), -32600, "Invalid request"); return }
        let params = request["params"] as? Object ?? [:]
        guard let rawID = request["id"] else {
            if method == "notifications/cancelled", let id = Self.requestID(params["requestId"]) {
                pending[id]?.cancel()
            }
            return
        }
        guard let id = Self.requestID(rawID) else { failure(NSNull(), -32600, "Invalid request ID"); return }
        guard request["params"] == nil || request["params"] is Object else { failure(id, -32602, "Expected object parameters"); return }
        let meta = params["_meta"] as? Object
        let revision = meta?["io.modelcontextprotocol/protocolVersion"] as? String
        let modern = revision != nil
        if !modern && (method == "server/discover" || meta?["io.modelcontextprotocol/clientCapabilities"] != nil) {
            failure(id, -32602, "Missing protocol version"); return
        }
        if let revision, revision != Self.modernVersion {
            failure(id, -32022, "Unsupported protocol version",
                    data: ["requested": revision, "supported": [Self.modernVersion] + Self.legacyVersions])
            return
        }
        if modern && !(meta?["io.modelcontextprotocol/clientCapabilities"] is Object) {
            failure(id, -32602, "Missing client capabilities"); return
        }
        let capabilities: Object = ["tools": Object()]
        switch method {
        case "server/discover" where modern:
            success(id, ["supportedVersions": [Self.modernVersion] + Self.legacyVersions,
                         "capabilities": capabilities, "ttlMs": 300_000, "cacheScope": "public"], modern: true)
        case "initialize" where !modern:
            guard let requested = params["protocolVersion"] as? String, params["capabilities"] is Object,
                  params["clientInfo"] is Object else { failure(id, -32602, "Invalid initialization parameters"); return }
            initialized = true
            let revision = Self.legacyVersions.contains(requested) ? requested : Self.legacyVersions[0]
            success(id, ["protocolVersion": revision, "capabilities": capabilities, "serverInfo": info], modern: false)
        case "ping": success(id, [:], modern: modern)
        case "tools/list", "tools/call":
            guard modern || initialized else { failure(id, -32600, "Initialize the MCP connection first"); return }
            if method == "tools/list" {
                var result: Object = ["tools": [Self.tool]]
                if modern {
                    result["ttlMs"] = 300_000
                    result["cacheScope"] = "public"
                }
                success(id, result, modern: modern)
                return
            }
            call(id, params: params, modern: modern)
        default: failure(id, -32601, "Method not found")
        }
    }

    func stop() {
        for task in pending.values { task.cancel() }
    }

    func oversizedMessage() { failure(NSNull(), -32600, "Message is too large") }

    private func call(_ id: AnyHashable, params: Object, modern: Bool) {
        guard params["name"] as? String == "show_note" else { failure(id, -32602, "Unknown tool"); return }
        guard let args = params["arguments"] as? Object, args.keys.allSatisfy({ $0 == "summary" || $0 == "detail" }),
              let summary = args["summary"] as? String, args["detail"] == nil || args["detail"] is String else {
            toolResult(id, "Expected a summary string and optional detail string.", error: true, modern: modern); return
        }
        let note = AgentNote(summary: summary, detail: args["detail"] as? String)
        guard note.isValid else {
            toolResult(id, AgentDeliveryError.invalidNote.localizedDescription, error: true, modern: modern)
            return
        }
        guard pending[id] == nil else { failure(id, -32600, "Duplicate request ID"); return }
        guard pending.count < 32 else { toolResult(id, "Too many pending notes.", error: true, modern: modern); return }
        pending[id] = Task {
            defer { pending.removeValue(forKey: id) }
            guard !Task.isCancelled else { return }
            do {
                let message = try await client.show(note)
                if !Task.isCancelled { toolResult(id, message, error: false, modern: modern) }
            } catch {
                if !Task.isCancelled { toolResult(id, error.localizedDescription, error: true, modern: modern) }
            }
        }
    }

    private func toolResult(_ id: AnyHashable, _ text: String, error: Bool, modern: Bool) {
        success(id, ["content": [["type": "text", "text": text]], "isError": error], modern: modern)
    }

    private func success(_ id: AnyHashable, _ fields: Object, modern: Bool) {
        var result = fields
        if modern {
            result["resultType"] = "complete"
            result["_meta"] = ["io.modelcontextprotocol/serverInfo": info]
        }
        write(["jsonrpc": "2.0", "id": id.base, "result": result])
    }

    private func failure(_ id: Any, _ code: Int, _ message: String, data: Object? = nil) {
        var error: Object = ["code": code, "message": message]
        error["data"] = data
        write(["jsonrpc": "2.0", "id": id, "error": error])
    }

    private static func requestID(_ value: Any?) -> AnyHashable? {
        if let string = value as? String { return string }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let integer = Int(exactly: number) else { return nil }
        return integer
    }

    private func write(_ response: Object) {
        do {
            var data = try JSONSerialization.data(withJSONObject: response)
            data.append(0x0a)
            try FileHandle.standardOutput.write(contentsOf: data)
        } catch { exit(EXIT_FAILURE) }
    }
}
