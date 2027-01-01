import AvesdEnvironment
import Foundation
import Testing
@testable import AvesdOverlay

private struct Reply {
    let code: Int
    let data: Data

    var fields: [String: String] { (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:] }
}

private func request(_ base: URL, _ path: String, method: String = "GET", token: String? = nil, authorization: String? = nil,
                     body: Data? = nil) async throws -> Reply {
    var request = URLRequest(url: URL(string: path, relativeTo: base)!, cachePolicy: .reloadIgnoringLocalCacheData,
                             timeoutInterval: 3)
    request.httpMethod = method
    request.httpBody = body
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
    if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
    let (data, response) = try await URLSession.shared.data(for: request)
    return Reply(code: try #require(response as? HTTPURLResponse).statusCode, data: data)
}

@MainActor
private func start(_ server: LocalMurmurServer) async throws -> URL {
    server.start()
    let deadline = ContinuousClock.now + .seconds(5)
    while server.state == .starting && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    guard case .running(let port) = server.state else {
        throw NSError(domain: "LocalServerTests", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Listener state: \(server.state)"])
    }
    return URL(string: "http://127.0.0.1:\(port)")!
}

@MainActor
@Test func scriptExpiryRejectsCalendarRolloverBeforeEnqueueOrPlayback() async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let events = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        var deadlines: [TimeInterval?] = []
        let agents = AgentAccess(defaults: defaults, directory: directory.appending(path: "agents"))
        let server = LocalMurmurServer(port: 0, events: events, agents: agents, credential: { _ in "key" },
                                       allowsTrigger: { true }, trigger: { _, _, deadline in
            deadlines.append(deadline)
            return .unavailable
        }, onReady: {})
        defer { server.stop() }
        let base = try await start(server)
        func body(_ date: String) -> Data {
            Data(#"{"id":"expiry","kind":"note","occurred_at":"2026-01-01T12:00:00Z","expires_at":"\#(date)","data":{"summary":"Deadline"}}"#.utf8)
        }
        let valid = body("2096-02-29T00:15:00.125+01:00")
        let put = "/v1/events/expiry"
        #expect(try await request(base, put, method: "PUT", token: "key", body: valid).code == 201)
        for stamp in ["2095-02-29T12:00:00Z", "2096-04-31T12:00:00Z", "2096-03-01T25:00:00Z",
                      "2096-03-01T12:00:00Zextra", "2096-03-01T12:00:00+12:60", "2001-01-01T00:00:00Z"] {
            #expect(try await request(base, put, method: "PUT", token: "key", body: body(stamp)).code == 422)
            #expect(try await request(base, "/v1/trigger", method: "POST", token: "key", body: body(stamp)).code == 422)
        }
        #expect(deadlines.isEmpty)
        #expect(try await events.candidate(excluding: []) == valid)
        #expect(try await request(base, "/v1/trigger", method: "POST", token: "key", body: valid).code == 503)
        let expected = try Date("2096-02-28T23:15:00Z", strategy: .iso8601).timeIntervalSince1970
        #expect(deadlines == [expected + 0.125])
    }
}

@MainActor
@Test func localServerPreparesPollsAndTriggersThroughLoopback() async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = directory.appending(path: "events.sqlite")
        let events = LocalEventStore(url: database)
        let prefs = DaemonPreferences(defaults: defaults)
        var handleTrigger: (String, Data, TimeInterval?) -> EventPolling.TriggerResult = { _, _, _ in .unavailable }
        var playbackDate = Date.now
        var reduced = true
        let overlay = OverlaySession(now: { playbackDate })
        var key = "first"
        var presentations: [OverlaySession.Presentation] = []
        @MainActor func show(_ data: Data, expires: TimeInterval?) -> PreparedPlayback? {
            overlay.prepare(.event(data), reduced: reduced, duration: 3, expires: expires)?.observing { presentations.append($0) }
        }
        let agents = AgentAccess(defaults: defaults, directory: directory.appending(path: "agents"))
        let server = LocalMurmurServer(port: 0, events: events, agents: agents, credential: { reset in
            if reset { key = "second" }
            return key
        }, allowsTrigger: { prefs.allowsTriggers },
           trigger: { handleTrigger($0, $1, $2) }, onReady: prefs.addLocalSourceIfNeeded)
        defer { server.stop() }
        #expect(!prefs.localServerEnabled && !prefs.allowsTriggers)
        let base = try await start(server)
        let polling = EventPolling(defaults: defaults, localServerURL: base, localEvents: events)
        handleTrigger = { polling.trigger(id: $0, data: $1, expires: $2, prepare: show) }
        #expect(prefs.sources.map(\.mode) == [.regional, .local])
        let feed = "/v1/regions/862e6140fffffff/event"
        func noteBody(id: String, summary: String) -> Data {
            Data(#"{"id":"\#(id)","kind":"note","occurred_at":"2026-01-01T12:00:00Z","data":{"summary":"\#(summary)","detail":"42 checks passed."}}"#.utf8)
        }
        let id = "build/+caf\u{E9}"
        let initialNote = noteBody(id: id, summary: "Building")
        let note = noteBody(id: id, summary: "Build ready")
        let encodedID = "build%2F%2Bcaf%C3%A9"
        let put = "/v1/events/\(encodedID)"
        let trigger = "/v1/trigger"
        #expect(try await request(base, feed).code == 204)
        #expect(try await request(base, put, method: "PUT", body: note).code == 401)
        #expect(try await request(base, trigger, method: "POST", token: key, body: note).code == 403)
        #expect(try await request(base, put, method: "PUT", token: key, body: initialNote).code == 201)
        #expect(try await request(base, put, method: "PUT", token: key, body: note).code == 200)
        let alternate = noteBody(id: "build/+cafe\u{301}", summary: "Wrong candidate")
        #expect(try await request(base, put, method: "PUT", token: key, body: alternate).code == 422)
        #expect(try await request(base, feed).data == note)
        #expect(try await request(base, feed + "?played=other&played=\(encodedID)").code == 204)
        #expect(try await request(base, "/v1/regions/invalid/event").code == 400)
        #expect(try await request(base, "/v1/events/different", method: "PUT", token: key, body: note).code == 422)
        let malformed = Data(#"{"id":"x","kind":"note","occurred_at":"2026-01-01T12:00:00Z","data":{"summary":" "}}"#.utf8)
        #expect(try await request(base, "/v1/events/x", method: "PUT", token: key, body: malformed).code == 422)
        #expect(presentations.isEmpty)

        let source = try #require(prefs.sources.first { $0.mode == .local })
        let played = await polling.poll(sources: { [source] }, cell: { nil }, prepare: show)
        #expect(played && presentations == [.shown])
        _ = await polling.poll(sources: { [source] }, cell: { nil }, prepare: show)
        #expect(polling.status(for: source, cell: nil) == .empty)
        #expect(overlay.content?.headline == "Build ready")
        let rows = try #require(overlay.content?.rows)
        #expect(rows.count == 1)
        #expect(rows.first?.label == OverlayText.noteDetail.string)
        #expect(rows.first?.value == "42 checks passed.")
        #expect(!overlay.frame.icon.isEmpty && overlay.frame.fieldOpacity(1) == 1)

        prefs.moveSource(MurmurSource.local.id, to: 0)
        prefs.sources[0].enabled = false
        prefs.allowsTriggers = true
        #expect(try await request(base, trigger, method: "POST", token: key, body: note).fields["status"] == "already_played")
        try server.resetToken()
        let urgent = Data(#"{"id":"finish","kind":"note","occurred_at":"2026-01-01T12:01:00Z","data":{"summary":"Finished"}}"#.utf8)
        #expect(try await request(base, trigger, method: "POST", token: "first", body: urgent).code == 401)
        #expect(try await request(base, trigger, method: "POST", token: key, body: urgent).fields["status"] == "started")
        #expect(overlay.content?.headline == "Finished")
        #expect(try await request(base, feed + "?played=\(encodedID)").code == 204)

        reduced = false
        let deadline = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.up) + 60)
        playbackDate = deadline.addingTimeInterval(-0.05)
        let expiring = Data(#"{"id":"expiring","kind":"note","occurred_at":"2026-01-01T12:01:00Z","expires_at":"\#(deadline.ISO8601Format())","data":{"summary":"Time limited"}}"#.utf8)
        #expect(try await request(base, trigger, method: "POST", token: key, body: expiring).fields["status"] == "started")
        #expect(overlay.content?.headline == "Finished")
        playbackDate = deadline
        #expect(!overlay.advance(to: .now + .milliseconds(200), pointer: .zero))
        #expect(!PlaybackHistory(defaults: defaults).allPlayedIDs.contains(Data("expiring".utf8)))

        server.stop()
        let replay = EventPolling(defaults: defaults, localServerURL: base, localEvents: events)
            .trigger(id: "finish", data: urgent, expires: nil, prepare: show)
        #expect(replay == .alreadyPlayed && presentations == [.shown, .shown, .expired])
        let reopened = DaemonPreferences(defaults: defaults)
        #expect(reopened.sources.map(\.mode) == [.local, .regional])
        #expect(!reopened.sources[0].enabled && reopened.allowsTriggers)
        let restarted = try await start(server)
        #expect(prefs.sources.count == 2 && !prefs.sources[0].enabled)
        #expect(try await request(restarted, feed).data == note)
        let later = try await LocalEventStore(url: database).candidate(excluding: [], now: Date.now.addingTimeInterval(4 * 60 * 60))
        #expect(later == nil)
    }
}

private final class MCPTestBundle: NSObject {}

@MainActor
private final class AgentNoteRelay {
    var received: [Data] = []
    var replacement: Data?
    var afterLosingReceipt: (() -> Void)?

    func forward(_ incoming: LocalHTTPRequest, to base: URL) async -> LocalHTTPResponse {
        received.append(incoming.body)
        guard let upstream = try? await request(base, "/v1/agent/notes", method: "POST", authorization: incoming.authorization,
                                                body: replacement ?? incoming.body) else { return LocalHTTPResponse(status: 502) }
        if upstream.code == 200, let afterLosingReceipt {
            self.afterLosingReceipt = nil
            afterLosingReceipt()
            return LocalHTTPResponse(status: 200)
        }
        return LocalHTTPResponse(status: upstream.code, body: upstream.data)
    }
}

@MainActor
@Test func pairingWhilePausedPreservesSwitchesAndRegistrationNames() async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let agents = AgentAccess(defaults: defaults, directory: directory)
        let prefs = DaemonPreferences(defaults: defaults)
        let first = try agents.connect(client: .codex, name: "Work", port: 1234, preferences: prefs)
        #expect(agents.enabled && prefs.localServerEnabled && prefs.allowsTriggers)
        agents.enabled = false
        prefs.localServerEnabled = false
        prefs.allowsTriggers = false
        let second = try agents.connect(client: .codex, name: "Work", port: 1234, preferences: prefs)
        #expect(!agents.enabled && !prefs.localServerEnabled && !prefs.allowsTriggers)
        #expect(first.registrationName != second.registrationName)
        #expect(try agents.configuration(for: first).contains("'\(first.registrationName)'"))
        var setup = AgentSetupFeedback()
        setup.copy(second, access: agents) { _ in false }
        #expect(setup.message(for: second) == SettingsText.agentCopyFailed.string)
        #expect(setup.message(for: first) == nil)
        var retried = ""
        setup.copy(second, access: agents) { retried = $0; return true }
        #expect(retried.contains("'\(second.registrationName)'"))
        #expect(setup.message(for: second) == SettingsText.agentCopiedCommand("Codex").string)
        let restored = AgentAccess(defaults: defaults, directory: directory)
        #expect(restored.connections.map(\.registrationName) == [first.registrationName, second.registrationName])
        #expect(!restored.enabled)
        try restored.revoke(first)
        try restored.revoke(second)
        let third = try restored.connect(client: .claudeDesktop, name: "工作", port: 1234, preferences: prefs)
        let json = try JSONSerialization.jsonObject(with: Data(restored.configuration(for: third).utf8)) as? [String: Any]
        #expect((json?["mcpServers"] as? [String: Any])?[third.registrationName] != nil)
        #expect(!restored.enabled && !prefs.localServerEnabled && !prefs.allowsTriggers)
    }
}

@MainActor
private func start(_ listener: LoopbackHTTPListener, cancelled: @escaping @MainActor () -> Void = {}) async throws -> UInt16 {
    var result: Result<UInt16, Error>?
    listener.start { result = .success($0) } failed: { result = .failure($0) } cancelled: { cancelled() }
    let deadline = ContinuousClock.now + .seconds(5)
    while result == nil && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    return try #require(result).get()
}

@MainActor
@Test func immediateRestartWaitsForTheSameLocalPort() async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let events = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        let agents = AgentAccess(defaults: defaults, directory: directory)
        let reservation = try LoopbackHTTPListener(port: 0) { _ in .init(status: 204) }
        var released = false
        let port = try await start(reservation) { released = true }
        let server = LocalMurmurServer(port: port, events: events, agents: agents, credential: { _ in "key" },
                                       allowsTrigger: { false }, trigger: { _, _, _ in .unavailable }, onReady: {})
        defer { server.stop() }
        server.start()
        let deadline = ContinuousClock.now + .seconds(5)
        while server.state == .starting && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        guard case .failed = server.state else { Issue.record("Busy port was not reported"); return }
        reservation.stop()
        while !released && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try #require(released)
        _ = try await start(server)
        server.stop()
        #expect(try await start(server).port == Int(port))
    }
}

@MainActor
@Test func connectedAgentCanOnlyShowNotesAndHonorsLiveRevocation() async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let agents = AgentAccess(defaults: defaults, directory: directory.appending(path: "agents"))
        let prefs = DaemonPreferences(defaults: defaults)
        let events = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        let overlay = OverlaySession()
        var polling: EventPolling?
        var headlines: [String] = []
        let server = LocalMurmurServer(port: 0, events: events,
                                       agents: agents, credential: { _ in "script-key" }, allowsTrigger: { prefs.allowsTriggers },
                                       trigger: { id, body, expires in
            guard let polling else { return .unavailable }
            return polling.trigger(id: id, data: body, expires: expires) { data, deadline in
                overlay.prepare(.event(data), reduced: true, duration: 3, expires: deadline)?.observing { result in
                    if result == .shown, let headline = overlay.content?.headline { headlines.append(headline) }
                }
            }
        }, onReady: {})
        defer { server.stop() }
        let base = try await start(server)
        polling = EventPolling(defaults: defaults, localServerURL: base, localEvents: events)
        let route = "/v1/agent/notes"
        let relay = AgentNoteRelay()
        let listener = try LoopbackHTTPListener(port: 0) { await relay.forward($0, to: base) }
        defer { listener.stop() }
        let relayPort = try await start(listener)
        let port = UInt16(try #require(base.port))
        #expect(!agents.enabled)
        let grant = try agents.connect(client: .codex, name: "Work", port: relayPort, preferences: prefs)
        agents.enabled = false
        let other = try agents.connect(client: .claudeDesktop, name: "", port: port, preferences: prefs)
        let file = agents.credentialFile(for: grant)
        let credential = try JSONDecoder().decode(AgentCredential.self, from: Data(contentsOf: file))
        let authorization = "Avesd-Agent \(grant.id.uuidString)"
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        let config = try agents.configuration(for: grant)
        #expect(config.hasPrefix("codex mcp add ") && config.contains(file.path))
        #expect(try agents.configuration(for: other).contains("\"mcpServers\""))
        let restored = AgentAccess(defaults: defaults, directory: directory.appending(path: "agents"))
        #expect(try restored.credential(for: grant.id)?.id == grant.id && restored.connections.count == 2)
        let delivery = AgentDelivery(note: AgentNote(summary: "Private note", detail: nil))
        let plain = try JSONEncoder().encode(delivery)
        let body = try credential.seal(plain, as: .note)
        #expect(try await request(base, route, method: "POST", token: "script-key", body: body).code == 401)
        #expect(try await request(base, route, method: "POST", authorization: authorization, body: plain).code == 401)
        #expect(try await request(base, "/v1/trigger", method: "POST", authorization: authorization, body: body).code == 401)
        #expect(try await request(base, "/v1/events/x", method: "PUT", authorization: authorization, body: body).code == 401)

        let helper = Process()
        let products = Bundle(for: MCPTestBundle.self).bundleURL.deletingLastPathComponent()
        helper.executableURL = products.appending(path: "avesd-mcp")
        helper.arguments = ["--connection", file.path]
        let input = Pipe(), output = Pipe()
        helper.standardInput = input
        helper.standardOutput = output
        try helper.run()
        let timeout = Task.detached {
            try await Task.sleep(for: .seconds(10))
            if helper.isRunning { helper.terminate() }
        }
        defer {
            timeout.cancel()
            try? input.fileHandleForWriting.close()
            if helper.isRunning { helper.terminate() }
        }
        var replies = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
        func nextReply() async throws -> [String: Any] {
            guard let line = try await replies.next(),
                  let reply = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
                throw CocoaError(.coderReadCorrupt)
            }
            return reply
        }
        func exchange(_ message: String) async throws -> [String: Any] {
            try input.fileHandleForWriting.write(contentsOf: Data((message + "\n").utf8))
            return try await nextReply()
        }
        let missing = try await exchange(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)
        #expect((missing["error"] as? [String: Any])?["code"] as? Int == -32602)
        let unsupported = try await exchange(#"{"jsonrpc":"2.0","id":2,"method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"unsupported","io.modelcontextprotocol/clientCapabilities":{}}}}"#)
        #expect((unsupported["error"] as? [String: Any])?["code"] as? Int == -32022)
        let meta = #"{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{},"io.modelcontextprotocol/clientInfo":{"name":"test","version":"1"}}"#
        let reply = try await exchange(#"{"jsonrpc":"2.0","id":4,"method":"server/discover","params":{"_meta":\#(meta)}}"#)
        let discovery = try #require(reply["result"] as? [String: Any])
        #expect(discovery["supportedVersions"] as? [String] == ["2026-07-28"])
        #expect(discovery["resultType"] as? String == "complete" && discovery["ttlMs"] is Int && discovery["cacheScope"] as? String == "public")
        let listing = try await exchange(#"{"jsonrpc":"2.0","id":"list","method":"tools/list","params":{"_meta":\#(meta)}}"#)
        let tools = (listing["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        #expect(tools?.compactMap { $0["name"] as? String } == ["show_note"])
        let pings = Data((#"{"jsonrpc":"2.0","id":20,"method":"ping","params":{"_meta":\#(meta)}}"# + "\n" +
                          #"{"jsonrpc":"2.0","id":21,"method":"ping","params":{"_meta":\#(meta)}}"# + "\n").utf8)
        try input.fileHandleForWriting.write(contentsOf: pings.prefix(15))
        try input.fileHandleForWriting.write(contentsOf: pings.dropFirst(15))
        #expect(try await nextReply()["id"] as? Int == 20)
        #expect(try await nextReply()["id"] as? Int == 21)
        let call = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"_meta":\#(meta),"name":"show_note","arguments":{"summary":"Tests finished","detail":"All passed."}}}"#
        func callNote() async throws -> (failed: Bool, text: String) {
            let response = try await exchange(call)
            guard let result = response["result"] as? [String: Any], let failed = result["isError"] as? Bool,
                  let content = result["content"] as? [[String: String]], let text = content.first?["text"] else {
                throw CocoaError(.coderReadCorrupt)
            }
            return (failed, text)
        }
        let paused = try await callNote()
        #expect(paused.failed && paused.text == AgentDeliveryError.paused.localizedDescription && relay.received.count == 1)
        agents.enabled = true
        prefs.allowsTriggers = false
        let disabled = try await callNote()
        #expect(disabled.failed && disabled.text == AgentDeliveryError.triggerDisabled.localizedDescription)
        prefs.allowsTriggers = true
        for (note, sent, expected) in [
            (delivery.note, Date.now.addingTimeInterval(-65), AgentDeliveryError.expired),
            (delivery.note, Date.now.addingTimeInterval(65), .invalidTime),
            (AgentNote(summary: " ", detail: nil), Date.now, .invalidNote)
        ] {
            relay.replacement = try credential.seal(JSONEncoder().encode(AgentDelivery(note: note, sent: sent)), as: .note)
            let attempts = relay.received.count
            let rejection = try await callNote()
            #expect(rejection.failed && rejection.text == expected.localizedDescription && relay.received.count == attempts + 1)
        }
        relay.replacement = nil
        relay.afterLosingReceipt = {}
        relay.received.removeAll()
        let recovered = try await callNote()
        #expect(!recovered.failed && recovered.text.contains("already accepted"))
        #expect(relay.received.count == 2 && relay.received.first == relay.received.last)
        #expect(headlines == ["Tests finished"])
        relay.afterLosingReceipt = { agents.enabled = false }
        relay.received.removeAll()
        let uncertain = try await callNote()
        #expect(uncertain.failed && uncertain.text == AgentDeliveryError.deliveryUnknown.localizedDescription)
        #expect(relay.received.count == 2 && relay.received.first == relay.received.last)
        #expect(headlines == ["Tests finished", "Tests finished"])
        agents.enabled = true
        #expect(try await !callNote().failed)
        try agents.revoke(grant)
        #expect(try await callNote().failed)
        #expect(try await request(base, route, method: "POST", authorization: authorization, body: body).code == 401)
        #expect(headlines == Array(repeating: "Tests finished", count: 3) && overlay.content?.rows.first?.value == "All passed.")
        let stored = try agents.credential(for: other.id)
        let otherKey = try #require(stored)
        let otherAuth = "Avesd-Agent \(other.id.uuidString)"
        #expect(try await request(base, route, method: "POST", authorization: otherAuth, body: body).code == 401)
        let otherNote = try otherKey.seal(plain, as: .note)
        for _ in 0..<2 {
            #expect(try await request(base, route, method: "POST", authorization: otherAuth, body: otherNote).code == 200)
        }
        #expect(headlines == ["Tests finished", "Tests finished", "Tests finished", "Private note"])
        try input.fileHandleForWriting.close()
        let deadline = ContinuousClock.now + .seconds(3)
        while helper.isRunning && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!helper.isRunning)
        #expect(helper.terminationStatus == 0)
    }
}
