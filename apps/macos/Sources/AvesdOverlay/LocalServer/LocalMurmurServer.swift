import AvesdEnvironment
import Combine
import Foundation

private extension LocalHTTPResponse {
    static func agentError(_ error: AgentDeliveryError) -> Self {
        .json(error.httpStatus, encoding: AgentErrorResponse(error: error))
    }
}

@MainActor
final class LocalMurmurServer: ObservableObject {
    enum State: Equatable {
        case stopped, starting, running(UInt16), failed(String)
        var isRunning: Bool { if case .running = self { true } else { false } }
    }

    @Published private(set) var state = State.stopped
    private(set) var token: String?
    let agents: AgentAccess
    private let events: LocalEventStore
    let port: UInt16
    private let credential: (_ reset: Bool) throws -> String
    private let allowsTrigger: () -> Bool
    private let trigger: (String, Data, TimeInterval?) -> EventPolling.TriggerResult
    private let onReady: () -> Void
    private var listener: LoopbackHTTPListener?

    init(port: UInt16, events: LocalEventStore, agents: AgentAccess, credential: @escaping (Bool) throws -> String,
         allowsTrigger: @escaping () -> Bool, trigger: @escaping (String, Data, TimeInterval?) -> EventPolling.TriggerResult,
         onReady: @escaping () -> Void) {
        self.port = port
        self.events = events
        self.agents = agents
        self.credential = credential
        self.allowsTrigger = allowsTrigger
        self.trigger = trigger
        self.onReady = onReady
    }

    func start() {
        guard !state.isRunning else { return }
        state = .starting
        // NWListener releases its port asynchronously. An immediate restart waits for cancellation.
        guard listener == nil else { return }
        do {
            token = try credential(false)
            let transport = try LoopbackHTTPListener(port: port) { [weak self] request in
                guard let self, state.isRunning else { return .error(503, "server_stopped") }
                return await handle(request)
            }
            listener = transport
            transport.start { [weak self] port in
                self?.state = .running(port)
                self?.onReady()
            } failed: { [weak self] error in
                self?.stop()
                self?.state = .failed(error.localizedDescription)
            } cancelled: { [weak self] in
                guard let self else { return }
                self.listener = nil
                if self.state == .starting { self.start() }
            }
        } catch {
            token = nil
            state = .failed(error.localizedDescription)
        }
    }

    func stop() {
        listener?.stop()
        token = nil
        state = .stopped
    }

    func resetToken() throws { token = try credential(true) }

    private func handle(_ request: LocalHTTPRequest) async -> LocalHTTPResponse {
        guard let endpoint = LocalEndpoint(path: request.url.percentEncodedPath) else { return .error(404, "unknown_endpoint") }
        guard request.method == endpoint.method else { return LocalHTTPResponse(status: 405, headers: ["Allow": endpoint.method]) }
        switch endpoint {
        case .regional(let cell): return await regionalEvent(cell: cell, url: request.url)
        case .script(let action): return await handleScript(action, request: request)
        case .agentNote: return receiveAgentNote(request)
        }
    }

    private func regionalEvent(cell rawCell: String, url: URLComponents) async -> LocalHTTPResponse {
        guard RegionSelection.isValidCell(rawCell) else { return .error(400, "invalid_region") }
        guard let played = PlayedQuery.ids(in: url) else { return .error(400, "invalid_playback_history") }
        do {
            if let data = try await events.candidate(excluding: played) { return LocalHTTPResponse(status: 200, body: data) }
            return LocalHTTPResponse(status: 204)
        } catch { return .error(503, "storage_unavailable") }
    }

    private func handleScript(_ action: LocalEndpoint.ScriptAction, request: LocalHTTPRequest) async -> LocalHTTPResponse {
        let auth = request.authorization?.split(separator: " ", maxSplits: 1)
        guard let token, let auth, auth.count == 2, auth[0].lowercased() == "bearer", auth[1] == token else {
            var response = LocalHTTPResponse.error(401, "invalid_token")
            response.headers["WWW-Authenticate"] = "Bearer"
            return response
        }
        if action == .trigger && !allowsTrigger() { return .error(403, "trigger_disabled") }
        let event: ScriptEvent
        do { event = try ScriptEvent(body: request.body) }
        catch { return .error(422, error.rawValue) }
        switch action {
        case .trigger:
            guard let receipt = play(id: event.id, body: request.body, expires: event.expires) else {
                return .error(503, "playback_unavailable")
            }
            return .json(200, encoding: receipt)
        case .prepare(let encodedID):
            guard let pathID = encodedID.removingPercentEncoding, pathID.utf8.elementsEqual(event.id.utf8) else {
                return .error(422, "id_mismatch")
            }
            do {
                let created = try await events.put(id: event.id, event: request.body, expires: event.expires)
                return .json(created ? 201 : 200, ["id": event.id])
            } catch { return .error(503, "storage_unavailable") }
        }
    }

    private func play(id: String, body: Data, expires: Date?) -> PlaybackReceipt? {
        switch trigger(id, body, expires?.timeIntervalSince1970) {
        case .started: PlaybackReceipt(id: id, status: .started)
        case .alreadyPlayed: PlaybackReceipt(id: id, status: .alreadyPlayed)
        case .unavailable: nil
        }
    }

    private func receiveAgentNote(_ request: LocalHTTPRequest) -> LocalHTTPResponse {
        let authorization = request.authorization?.split(separator: " ", maxSplits: 1)
        guard let authorization, authorization.count == 2, authorization[0].lowercased() == "avesd-agent",
              let id = UUID(uuidString: String(authorization[1])),
              let credential = try? agents.credential(for: id),
              let plain = try? credential.open(request.body, as: .note) else {
            return .agentError(.invalidCredential)
        }
        guard agents.enabled else { return .agentError(.paused) }
        guard allowsTrigger() else { return .agentError(.triggerDisabled) }
        let now = Date.now
        guard let delivery = try? JSONDecoder().decode(AgentDelivery.self, from: plain), delivery.note.isValid else {
            return .agentError(.invalidNote)
        }
        guard delivery.sent <= now else { return .agentError(.invalidTime) }
        guard now < delivery.deadline else { return .agentError(.expired) }
        struct NoteEvent: Encodable {
            let id: String
            let kind = "note"
            let occurred_at: String
            let data: AgentNote
        }
        let event = NoteEvent(id: delivery.playbackID(connection: id), occurred_at: delivery.sent.ISO8601Format(), data: delivery.note)
        guard let body = try? JSONEncoder().encode(event),
              let receipt = play(id: event.id, body: body, expires: delivery.deadline) else {
            return .agentError(.playbackUnavailable)
        }
        do {
            let sealed = try credential.seal(JSONEncoder().encode(receipt), as: .receipt)
            return .json(200, encoding: AgentReceiptResponse(receipt: sealed))
        } catch { return .agentError(.deliveryUnknown) }
    }
}

private enum LocalEndpoint {
    enum ScriptAction: Equatable { case prepare(encodedID: String), trigger }

    case regional(cell: String), script(ScriptAction), agentNote

    init?(path: String) {
        let parts = path.components(separatedBy: "/")
        if parts.count == 5 && parts.prefix(3) == ["", "v1", "regions"] && parts[4] == "event" {
            self = .regional(cell: parts[3])
        } else if parts.count == 4 && parts.prefix(3) == ["", "v1", "events"] && !parts[3].isEmpty {
            self = .script(.prepare(encodedID: parts[3]))
        } else if parts == ["", "v1", "trigger"] {
            self = .script(.trigger)
        } else if parts == ["", "v1", "agent", "notes"] {
            self = .agentNote
        } else {
            return nil
        }
    }

    var method: String {
        switch self {
        case .regional: "GET"
        case .script(.prepare): "PUT"
        case .script(.trigger), .agentNote: "POST"
        }
    }
}

private struct ScriptEvent {
    enum Invalid: String, Error {
        case event = "invalid_event", expiry = "invalid_expiry", expired = "event_expired"
    }

    let id: String
    let expires: Date?

    private static func deadline(_ value: String) -> Date? {
        // Validate the local calendar before converting the supplied offset to UTC.
        let format = #/([0-9]{4})-([0-9]{2})-([0-9]{2})[Tt]([01][0-9]|2[0-3]):([0-5][0-9]):([0-5][0-9])(\.[0-9]+)?([Zz]|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])/#
        guard let match = value.wholeMatch(of: format) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = DateComponents(year: Int(match.1), month: Int(match.2), day: Int(match.3),
                                   hour: Int(match.4), minute: Int(match.5), second: Int(match.6))
        guard parts.isValidDate(in: calendar), let local = calendar.date(from: parts) else { return nil }
        let fraction = match.7.flatMap { Double($0) } ?? 0
        let zone = match.8
        if zone.count == 1 { return local.addingTimeInterval(fraction) }
        guard let hours = Int(zone.dropFirst().prefix(2)), let minutes = Int(zone.suffix(2)) else { return nil }
        let offset = (hours * 3600 + minutes * 60) * (zone.first == "-" ? -1 : 1)
        return local.addingTimeInterval(fraction - Double(offset))
    }

    init(body: Data) throws(Invalid) {
        struct Envelope: Decodable {
            let id: String
            let expires_at: String?
        }
        guard let event = try? JSONDecoder().decode(Envelope.self, from: body),
              !event.id.isEmpty, event.id.utf8.count <= PlayedQuery.maximumIDBytes,
              EventCandidate.isPlayable(body) else {
            throw .event
        }
        id = event.id
        if let timestamp = event.expires_at {
            guard let date = Self.deadline(timestamp) else { throw .expiry }
            guard date > .now else { throw .expired }
            expires = date
        } else {
            expires = nil
        }
    }
}
