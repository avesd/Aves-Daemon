import AvesdEnvironment
import Foundation

@MainActor
final class MCPServer {
    private typealias Object = [String: Any]
    private static let protocolVersion = "2026-07-28"
    private static let tool: Object = [
        "name": "show_note",
        "description": "Show a brief note at the edge of the user's Mac screen. Use when the user wants a reminder or task result.",
        "inputSchema": ["type": "object", "required": ["summary"], "additionalProperties": false,
                        "properties": ["summary": ["type": "string", "minLength": 1, "description": "A short, visible summary."],
                                       "detail": ["type": "string", "description": "Optional text shown on hover."]]]
    ]
    private let client: DaemonClient
    private let info: [String: String]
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
        guard let meta = params["_meta"] as? Object,
              let revision = meta["io.modelcontextprotocol/protocolVersion"] as? String else {
            failure(id, -32602, "Missing protocol version"); return
        }
        guard revision == Self.protocolVersion else {
            failure(id, -32022, "Unsupported protocol version",
                    data: ["requested": revision, "supported": [Self.protocolVersion]])
            return
        }
        guard meta["io.modelcontextprotocol/clientCapabilities"] is Object else {
            failure(id, -32602, "Missing client capabilities"); return
        }
        switch method {
        case "server/discover":
            success(id, ["supportedVersions": [Self.protocolVersion], "capabilities": ["tools": Object()],
                         "ttlMs": 300_000, "cacheScope": "public"])
        case "ping": success(id, [:])
        case "tools/list":
            success(id, ["tools": [Self.tool], "ttlMs": 300_000, "cacheScope": "public"])
        case "tools/call":
            call(id, params: params)
        default: failure(id, -32601, "Method not found")
        }
    }

    func stop() {
        for task in pending.values { task.cancel() }
    }

    func oversizedMessage() { failure(NSNull(), -32600, "Message is too large") }

    private func call(_ id: AnyHashable, params: Object) {
        guard params["name"] as? String == "show_note" else { failure(id, -32602, "Unknown tool"); return }
        guard let args = params["arguments"] as? Object, args.keys.allSatisfy({ $0 == "summary" || $0 == "detail" }),
              let summary = args["summary"] as? String, args["detail"] == nil || args["detail"] is String else {
            toolResult(id, "Expected a summary string and optional detail string.", error: true); return
        }
        let note = AgentNote(summary: summary, detail: args["detail"] as? String)
        guard note.isValid else {
            toolResult(id, AgentDeliveryError.invalidNote.localizedDescription, error: true)
            return
        }
        guard pending[id] == nil else { failure(id, -32600, "Duplicate request ID"); return }
        guard pending.count < 32 else { toolResult(id, "Too many pending notes.", error: true); return }
        pending[id] = Task {
            defer { pending.removeValue(forKey: id) }
            guard !Task.isCancelled else { return }
            do {
                let message = try await client.show(note)
                if !Task.isCancelled { toolResult(id, message, error: false) }
            } catch {
                if !Task.isCancelled { toolResult(id, error.localizedDescription, error: true) }
            }
        }
    }

    private func toolResult(_ id: AnyHashable, _ text: String, error: Bool) {
        success(id, ["content": [["type": "text", "text": text]], "isError": error])
    }

    private func success(_ id: AnyHashable, _ fields: Object) {
        var result = fields
        result["resultType"] = "complete"
        result["_meta"] = ["io.modelcontextprotocol/serverInfo": info]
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
