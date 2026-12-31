import AvesdEnvironment
import Foundation
import Testing
@testable import AvesdOverlay

@MainActor
func withDefaults(_ test: (UserDefaults) async throws -> Void) async rethrows {
    let suite = "AvesdTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    try await test(defaults)
}

private func note(_ id: String) -> Data {
    Data(#"{"id":"\#(id)","kind":"note","occurred_at":"2026-01-01T00:00:00Z","data":{"summary":"\#(id)"}}"#.utf8)
}

private final class RecordingHistoryDefaults: UserDefaults {
    var writes: [String] = []

    override func set(_ value: Any?, forKey key: String) {
        writes.append(key)
        super.set(value, forKey: key)
    }
}

@MainActor
@Test func pollingPersistsOnlyChangedHistory() async throws {
    let suite = "AvesdTests.\(UUID().uuidString)"
    let defaults = try #require(RecordingHistoryDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let recent = Date()
    let expired = recent.addingTimeInterval(-4 * 60 * 60)
    let encoder = PropertyListEncoder()
    let keep = Data("keep".utf8), old = Data("old".utf8)
    defaults.set(try encoder.encode([keep: recent, old: expired]), forKey: "recentlyPlayedEvents")
    defaults.set(try encoder.encode(["past": [old: expired], "active": [keep: recent]]), forKey: "playedEventsBySource")
    defaults.writes.removeAll()

    let source = MurmurSource(name: "Empty", address: "https://empty.test/event", mode: .fixed)
    let events = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events) { request in
        (Data(), HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!)
    }
    @MainActor func emptyPoll() async -> Bool {
        await polling.poll(sources: { [source] }, cell: { nil }) { _, _ in nil }
    }

    #expect(await emptyPoll() == false)
    #expect(Set(defaults.writes) == ["recentlyPlayedEvents", "playedEventsBySource"])
    let saved = PlaybackHistory(defaults: defaults)
    #expect(saved.allPlayedIDs == [Data("keep".utf8)])
    #expect(saved.playedIDs(from: "active") == ["keep"])
    #expect(saved.playedIDs(from: "past").isEmpty)
    defaults.writes.removeAll()
    #expect(await emptyPoll() == false)
    #expect(defaults.writes.isEmpty)

    for _ in 0..<2 {
        #expect(polling.trigger(id: "keep", data: Data(), expires: nil) { _, _ in nil } == .alreadyPlayed)
    }
    #expect(defaults.writes == ["playedEventsBySource"])
}

@MainActor
@Test func replacingAnEndpointStartsANewSupplierHistory() async throws {
    try await withDefaults { defaults in
        let preferences = DaemonPreferences(defaults: defaults)
        var source = MurmurSource(address: "https://feed.test/a", mode: .fixed)
        preferences.sources = [source]
        source.name = "Renamed"
        preferences.saveSource(source)
        #expect(preferences.sources[0].id == source.id)
        for path in ["/b", "/b?stream=2", "/caf\u{E9}", "/cafe\u{301}"] {
            let previous = source.id
            source.address = "https://feed.test" + path
            preferences.saveSource(source)
            source = try #require(DaemonPreferences(defaults: defaults).sources.first)
            #expect(source.id != previous)
        }
    }
}

@MainActor
@Test(arguments: [true, false], [true, false])
func onlyShownTriggersAdvanceSourceRotation(shown: Bool, pollingLocal: Bool) async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let events = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        let local = Data(#"{"id":"queued"}"#.utf8)
        _ = try await events.put(id: "queued", event: local, expires: nil)
        var localSource = MurmurSource.local
        localSource.enabled = pollingLocal
        let first = MurmurSource(address: "https://first.test/event", mode: .fixed)
        let last = MurmurSource(address: "https://last.test/event", mode: .fixed)
        let sources = pollingLocal ? [localSource, last] : [first, localSource, last]
        let before = note("before")
        let after = note("after")
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events) { request in
            let event = request.url?.host == "first.test" ? before : after
            return (event, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        _ = polling.trigger(id: "trigger", data: Data(), expires: nil) { _, _ in
            PreparedPlayback { $0(shown ? .shown : .superseded) }
        }
        var played: [Data] = []
        _ = await polling.poll(sources: { sources }, cell: { nil }) { data, _ in
            played.append(data)
            return PreparedPlayback { $0(.shown) }
        }
        let initial = pollingLocal ? local : before
        #expect(played == [shown ? after : initial])
        #expect((polling.status(for: localSource, cell: nil) != nil) == pollingLocal)
    }
}

@MainActor
@Test func cancelledRoundKeepsRetryForUnchangedDestination() async throws {
    await withDefaults { defaults in
        let fixed = MurmurSource(address: "https://fixed.test/feed", mode: .fixed)
        let events = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let (ready, signal) = AsyncStream<Void>.makeStream()
        let (release, finish) = AsyncStream<Void>.makeStream()
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events) { request in
            signal.yield(())
            for await _ in release { break }
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil,
                                            headerFields: ["Retry-After": "7200"])!)
        }
        let round = Task { await polling.poll(sources: { [fixed] }, cell: { nil }) { _, _ in nil } }
        for await _ in ready { break }
        round.cancel()
        finish.finish()
        #expect(await round.value == false)
        let now = Date()
        #expect(polling.nextPollDelay(sources: [fixed], region: .kyoto, interval: 300, now: now) > 3600)
        #expect(polling.nextPollDelay(sources: [fixed], region: .kyoto, interval: 300, now: now.addingTimeInterval(7300)) == 300)
        var changed = fixed
        changed.address += "/other"
        #expect(polling.nextPollDelay(sources: [changed], region: .kyoto, interval: 300, now: now) == 300)
    }
}

@MainActor
@Test func lateRegionalResponseCannotReplaceTheNewCellResult() async throws {
    await withDefaults { defaults in
        let source = MurmurSource(address: "https://regional.test", mode: .regional)
        let old = RegionSelection.kyoto.cell, new = "862830827ffffff"
        let events = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let (ready, signal) = AsyncStream<Void>.makeStream()
        let (release, finish) = AsyncStream<Void>.makeStream()
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events) { request in
            let url = request.url!
            if url.path.contains(old) {
                signal.yield(())
                for await _ in release { break }
                return (Data(), HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil,
                                                headerFields: ["Retry-After": "7200"])!)
            }
            return (Data(), HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)!)
        }
        var cell = old
        let first = Task { await polling.poll(sources: { [source] }, cell: { cell }) { _, _ in nil } }
        for await _ in ready { break }
        cell = new
        first.cancel()
        _ = await polling.poll(sources: { [source] }, cell: { cell }) { _, _ in nil }
        finish.finish()
        #expect(await first.value == false)
        #expect(polling.status(for: source, cell: new) == .empty)
        #expect(polling.status(for: source, cell: old)?.retryAfter != nil)
        #expect(polling.nextPollDelay(sources: [source], region: .kyoto, interval: 300, now: Date()) > 3600)
        polling.clearStatus(for: [source.id])
        #expect(polling.status(for: source, cell: old) == nil)
        #expect(polling.status(for: source, cell: new) == nil)
    }
}

@MainActor
@Test func sourceFeedbackSeparatesDecodingSelectionAndPresentation() async throws {
    await withDefaults { defaults in
        let sources = ["unavailable", "shown", "waiting", "invalid"].map { host in
            MurmurSource(address: "https://\(host).test", mode: .fixed)
        }
        let events = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events) { request in
            let host = request.url!.host!
            let data = host == "invalid.test" ? Data(#"{"id":"bad"}"#.utf8) : note(host)
            return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let played = await polling.poll(sources: { sources }, cell: { nil }) { data, _ in
            if data == note("unavailable.test") { return nil }
            #expect(data == note("shown.test"))
            return PreparedPlayback { $0(.shown) }
        }
        #expect(played)
        #expect(sources.map { polling.status(for: $0, cell: nil) } ==
                [.unavailable, .played, .received, .failed(SettingsText.pollInvalidEvent.string)])
        #expect(PlaybackHistory(defaults: defaults).allPlayedIDs == [Data("shown.test".utf8)])
    }
}

private actor Feeds {
    struct Call {
        let host: String
        let path: String
        let encodedQuery: String?
        let played: [String]
    }
    private(set) var calls: [Call] = []
    private(set) var peakConcurrency = 0
    private var active = 0

    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        let host = try #require(url.host)
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let ids = (components?.queryItems ?? []).filter { $0.name == "played" }.compactMap(\.value)
        calls.append(Call(host: host, path: url.path, encodedQuery: components?.percentEncodedQuery, played: ids))
        active += 1
        peakConcurrency = max(active, peakConcurrency)
        defer { active -= 1 }
        try await Task.sleep(for: .milliseconds(40))
        let limited = host == "cooldown.test"
        let http = try #require(HTTPURLResponse(url: url, statusCode: limited ? 503 : 200, httpVersion: nil,
                                              headerFields: limited ? ["Retry-After": "7200"] : [:]))
        return (note("\(host)-\(ids.count)"), http)
    }
}

@MainActor
@Test func concurrentSourcesRotateAndRespectIndividualCooldowns() async throws {
    await withDefaults { defaults in
        let sources = ["cooldown.test", "first.test", "second.test"].map { (host: String) in
            MurmurSource(name: host, address: "https://\(host)/event", mode: .fixed)
        }
        let feeds = Feeds()
        let events = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events,
                                   fetch: { try await feeds.fetch($0) })
        var played: [Data] = []
        for _ in 0..<2 {
            let didPlay = await polling.poll(sources: { sources }, cell: { nil }) { data, _ in
                played.append(data)
                return PreparedPlayback { $0(.shown) }
            }
            #expect(didPlay)
        }
        #expect(played == [note("first.test-0"), note("second.test-0")])
        let calls = await feeds.calls
        #expect(await feeds.peakConcurrency == 3)
        #expect(calls.filter { $0.host == "cooldown.test" }.count == 1)
        #expect(calls.last { $0.host == "first.test" }?.played == ["first.test-0"])
        #expect(calls.last { $0.host == "second.test" }?.played == [])
    }
}

@MainActor
@Test func sharedOccurrenceIsRememberedOnlyByTheSourcesThatOfferedIt() async throws {
    await withDefaults { defaults in
        let sources = ["first.test", "second.test", "other.test"].map { (host: String) in
            MurmurSource(name: host, address: "https://\(host)/event", mode: .fixed)
        }
        let feeds = Feeds()
        let events = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let poller = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events) { request in
            let (_, response) = try await feeds.fetch(request)
            let id = request.url?.host == "other.test" ? "other" : "shared"
            return (note(id), response)
        }
        var shown: [Data] = []
        for _ in 0..<2 {
            let didPlay = await poller.poll(sources: { sources }, cell: { nil }) { data, _ in
                shown.append(data)
                return PreparedPlayback { $0(.shown) }
            }
            #expect(didPlay)
        }

        #expect(shown == [note("shared"), note("other")])
        let calls = await feeds.calls
        #expect(calls.last { $0.host == "first.test" }?.played == ["shared"])
        #expect(calls.last { $0.host == "second.test" }?.played == ["shared"])
        #expect(calls.last { $0.host == "other.test" }?.played == [])
    }
}

@MainActor
@Test func supersededPollCanBeTriggeredAgainAndOnlyShownEventsSurviveRestart() async throws {
    try await withDefaults { defaults in
        let base = URL(string: "http://127.0.0.1:28375")!
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let events = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        let b = note("B")
        _ = try await events.put(id: "B", event: b, expires: nil)
        let polling = EventPolling(defaults: defaults, localServerURL: base, localEvents: events)
        let overlay = OverlaySession()
        var now = ContinuousClock.now
        var shown: [String] = []
        var requests = 0
        @MainActor func display(_ data: Data, expires: TimeInterval?) -> PreparedPlayback? {
            requests += 1
            return overlay.prepare(.event(data), reduced: false, duration: 5, at: now, expires: expires)?.observing { result in
                if result == .shown, let content = overlay.content { shown.append(content.headline) }
            }
        }
        @MainActor func trigger(_ id: String) -> EventPolling.TriggerResult {
            polling.trigger(id: id, data: note(id), expires: nil, prepare: display)
        }

        try #require(trigger("A") == .started)
        now += .seconds(1)
        try #require(overlay.advance(to: now, pointer: .zero))
        let (queued, signal) = AsyncStream<Void>.makeStream()
        let round = Task {
            defer { signal.finish() }
            return await polling.poll(sources: { [.local] }, cell: { nil }) { data, expires in
                let accepted = display(data, expires: expires)
                signal.yield(())
                return accepted
            }
        }
        var queue = queued.makeAsyncIterator()
        try #require(await queue.next() != nil)
        #expect(trigger("B") == .started && requests == 2)
        now += .milliseconds(40)
        try #require(trigger("C") == .started)
        now += .milliseconds(160)
        try #require(overlay.advance(to: now, pointer: .zero))
        #expect(await round.value == false)
        #expect(shown == ["A", "C"])
        #expect(polling.status(for: .local, cell: nil) == .received)

        let restarted = EventPolling(defaults: defaults, localServerURL: base, localEvents: events)
        #expect(restarted.trigger(id: "C", data: note("C"), expires: nil, prepare: display) == .alreadyPlayed)
        #expect(restarted.trigger(id: "B", data: b, expires: nil) { _, _ in nil } == .unavailable)
        // Replace C before its headline fades in. Both panels have been presented.
        #expect(overlay.frame.fieldOpacity(1) == 0)
        #expect(trigger("B") == .started)
        #expect(shown == ["A", "C", "B"])
        #expect(trigger("C") == .alreadyPlayed)
        #expect(trigger("B") == .alreadyPlayed)

        _ = try await events.put(id: "D", event: note("D"), expires: nil)
        let interrupted = await polling.poll(sources: { [.local] }, cell: { nil }) { _, _ in
            #expect(trigger("E") == .started)
            return PreparedPlayback { resolve in
                Issue.record("A prepared poll started after a trigger interrupted its round")
                resolve(.shown)
            }
        }
        #expect(!interrupted)
    }
}

@MainActor
@Test func localQueueUsesCompletePlaybackHistory() async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let events = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events)
        let notes = (1...66).map { Data(#"{"id":"note-\#($0)"}"#.utf8) }
        for (index, note) in notes.enumerated() {
            _ = try await events.put(id: "note-\(index + 1)", event: note, expires: nil)
        }

        var played: [Data] = []
        for _ in 0..<notes.count {
            let displayed = await polling.poll(sources: { [.local] }, cell: { nil }) { data, _ in
                played.append(data)
                return PreparedPlayback { $0(.shown) }
            }
            #expect(displayed)
        }
        #expect(played == Array(notes.reversed()))
        #expect(try await events.candidate(excluding: []) == notes.last)
        let repeated = await polling.poll(sources: { [.local] }, cell: { nil }) { _, _ in
            Issue.record("A played note re-entered the queue")
            return nil
        }
        #expect(!repeated)
    }
}

@MainActor
private final class PollClock {
    var date: Date
    init(_ date: Date) { self.date = date }
}

@MainActor
@Test(arguments: [true, false])
func localCandidateExpiringDuringTheRoundLeavesAnotherSourceEligible(explicitExpiry: Bool) async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let events = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        let prepared = Date()
        let deadline = prepared.addingTimeInterval(explicitExpiry ? 10 : 3 * 60 * 60)
        let start = deadline.addingTimeInterval(-1)
        let local = Data(#"{"id":"local"}"#.utf8)
        _ = try await events.put(id: "local", event: local, expires: explicitExpiry ? deadline : nil, now: prepared)
        _ = try await events.put(id: "local", event: local, expires: nil, now: start)
        #expect(try await events.nextCandidate(excluding: [], now: start)?.expires == deadline.timeIntervalSince1970)

        let other = note("other")
        let fixed = MurmurSource(name: "Fixed", address: "https://fixed.test/event", mode: .fixed)
        let clock = PollClock(start)
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events) { request in
            await MainActor.run { clock.date = deadline }
            return (other, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        var played: [Data] = []
        let displayed = await polling.poll(sources: { [.local, fixed] }, cell: { nil }, now: { clock.date }) { data, _ in
            played.append(data)
            return PreparedPlayback { $0(.shown) }
        }
        #expect(displayed && played == [other])
        #expect(!PlaybackHistory(defaults: defaults).allPlayedIDs.contains(Data("local".utf8)))
    }
}

@MainActor
@Test
func savedRegionRequiresCanonicalResolutionSixCell() async throws {
    try await withDefaults { defaults in
        for cell in ["invalid", "0", "862830827FFFFFF", "8928308280fffff", "862830827ffffff"] {
            let place = RegionSelection.place(name: "Place", cell: cell)
            defaults.set(try JSONEncoder().encode(place), forKey: "eventRegion")
            let expected = cell == "862830827ffffff" ? cell : RegionSelection.kyoto.cell
            #expect(EventRegion(defaults: defaults).availableCell == expected)
        }
    }
}

enum RefreshResult: CaseIterable {
    case sameCell, changedCell, failed, cancelled
}

@MainActor
@Test(arguments: RefreshResult.allCases)
func dueRegionalPollWaitsForRefresh(result: RefreshResult) async throws {
    try await withDefaults { defaults in
        let events = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let fixed = MurmurSource(name: "Fixed", address: "https://fixed.test/event", mode: .fixed)
        let regional = MurmurSource(name: "Regional", address: "https://regional.test", mode: .regional)
        let feeds = Feeds()
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events,
                                   fetch: { try await feeds.fetch($0) })
        let old = RegionSelection.device(cell: RegionSelection.kyoto.cell, updated: Date().addingTimeInterval(-24 * 60 * 60))
        defaults.set(try JSONEncoder().encode(old), forKey: "eventRegion")
        let region = EventRegion(defaults: defaults)
        var cell = region.availableCell
        #expect(cell == nil)
        let fresh = RegionSelection.device(cell: result == .changedCell ? "862830827ffffff" : old.cell, updated: Date())
        #expect(fresh.pollingSelection == old.pollingSelection)
        #expect(fresh.pollingSelection != RegionSelection.kyoto.pollingSelection)
        let expectsRegional = result == .sameCell || result == .changedCell
        let round = Task {
            await polling.poll(sources: { [regional, fixed] }, cell: { cell }, cellAfterRefresh: {
                if result == .cancelled { withUnsafeCurrentTask { $0?.cancel() } }
                cell = result == .failed ? nil : fresh.cell
                return cell
            }) { data, _ in
                #expect(String(decoding: data, as: UTF8.self).contains(expectsRegional ? "regional.test" : "fixed.test"))
                return PreparedPlayback { $0(.shown) }
            }
        }
        #expect(await round.value == (result != .cancelled))
        let calls = await feeds.calls
        #expect(calls.filter { $0.host == "regional.test" }.map(\.path) ==
                (expectsRegional ? ["/v1/regions/\(fresh.cell)/event"] : []))
        if result != .cancelled { #expect(calls.filter { $0.host == "fixed.test" }.count == 1) }
    }
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func localCandidateExpiringDuringReplacementLetsAnotherSourcePlay() async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let events = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        let clock = PollClock(Date())
        let deadline = clock.date.addingTimeInterval(1)
        let local = note("Local")
        _ = try await events.put(id: "Local", event: local, expires: deadline, now: clock.date)

        let other = note("Other")
        let fixed = MurmurSource(name: "Fixed", address: "https://fixed.test/event", mode: .fixed)
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events) { request in
            (other, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let overlay = OverlaySession(now: { clock.date })
        var time = ContinuousClock.now
        try #require(overlay.play(.event(note("Current")), reduced: false, duration: 5, at: time))
        time += .seconds(1)
        try #require(overlay.advance(to: time, pointer: .zero))

        let (queued, signal) = AsyncStream<Void>.makeStream()
        var shown: [String] = []
        let round = Task {
            defer { signal.finish() }
            return await polling.poll(sources: { [.local, fixed] }, cell: { nil }, now: { clock.date }) { data, expires in
                let accepted = overlay.prepare(.event(data), reduced: false, duration: 5, at: time, expires: expires)?.observing { result in
                    if result == .shown, let content = overlay.content { shown.append(content.headline) }
                }
                if data == local { signal.yield(()) }
                return accepted
            }
        }
        var pending = queued.makeAsyncIterator()
        try #require(await pending.next() != nil)
        #expect(overlay.content?.headline == "Current")
        clock.date = deadline
        time += .seconds(1)
        _ = overlay.advance(to: time, pointer: .zero)
        #expect(await round.value)
        #expect(shown == ["Other"])
        #expect(!PlaybackHistory(defaults: defaults).allPlayedIDs.contains(Data("Local".utf8)))
    }
}

@MainActor
@Test func fixedSourcesShareThePlaybackBudgetWithPresetQueryIDs() async throws {
    try await withDefaults { defaults in
        let now = Date()
        let boundary = String(repeating: "é", count: 128)
        let tooLong = boundary + "é"
        let encodedTooLong = String(repeating: "%C3%A9", count: 129)
        let configuredQuery = "mode=a%2fb+q&token=x=y&&flag&pl%61yed=preset%2BID&played=%FF&played=\(encodedTooLong)"
        let source = MurmurSource(name: "Fixture", address: "https://history.test/event?\(configuredQuery)", mode: .fixed)
        let presetIDs = (1...65).map { "preset-\($0)" }
        let saturatedQuery = presetIDs.map { "played=\($0)" }.joined(separator: "&")
        let saturated = MurmurSource(name: "Saturated", address: "https://saturated.test/event?\(saturatedQuery)&mode=keep", mode: .fixed)
        let historyIDs = (1...64).map { "past-\($0)" }
        var known = Dictionary(uniqueKeysWithValues: historyIDs.enumerated().map {
            ($0.element, now.addingTimeInterval(TimeInterval(-$0.offset - 3)))
        })
        known["recent+ID"] = now.addingTimeInterval(-1)
        known[boundary] = now.addingTimeInterval(-2)
        known[tooLong] = now
        let encoder = PropertyListEncoder()
        let history = Dictionary(uniqueKeysWithValues: known.map { (Data($0.key.utf8), $0.value) })
        defaults.set(try encoder.encode(["\(source.id)/https/history.test/-1": history]), forKey: "playedEventsBySource")
        let omitted = try #require(historyIDs.last)
        defaults.set(try encoder.encode([Data(omitted.utf8): now]), forKey: "recentlyPlayedEvents")

        let feeds = Feeds()
        let events = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let poller = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events) { request in
            let (_, response) = try await feeds.fetch(request)
            return (note(omitted), response)
        }
        let played = await poller.poll(sources: { [source, saturated] }, cell: { nil }) { _, _ in
            Issue.record("An ID omitted from the request was replayed")
            return nil
        }
        #expect(!played)

        let calls = await feeds.calls
        let call = try #require(calls.first { $0.host == "history.test" })
        #expect(call.played == ["preset+ID", "recent+ID", boundary] + Array(historyIDs.prefix(61)))
        #expect(call.encodedQuery?.hasPrefix("mode=a%2fb+q&token=x=y&&flag&pl%61yed=preset%2BID&") == true)
        #expect(call.encodedQuery?.contains("played=recent%2BID") == true)
        #expect(call.encodedQuery?.contains("%FF") == false)
        let saturatedCall = try #require(calls.first { $0.host == "saturated.test" })
        #expect(saturatedCall.played == Array(presetIDs.prefix(64)))
        #expect(saturatedCall.encodedQuery?.hasSuffix("&mode=keep") == true)
    }
}

@MainActor
@Test func failedLocationRefreshRetriesIndependentlyOfFixedCooldown() async throws {
    await withDefaults { defaults in
        let fixed = MurmurSource(name: "Fixed", address: "https://cooldown.test/event", mode: .fixed)
        let regional = MurmurSource(name: "Regional", address: "https://regional.test", mode: .regional)
        let sources = [fixed, regional]
        let feeds = Feeds()
        let events = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: events,
                                   fetch: { try await feeds.fetch($0) })

        let first = await polling.poll(sources: { sources }, cell: { nil }, cellAfterRefresh: { nil }) { _, _ in nil }
        #expect(!first)
        let now = Date()
        let interval: TimeInterval = 5 * 60
        let device = RegionSelection.device(cell: RegionSelection.kyoto.cell, updated: now.addingTimeInterval(-86400))
        let delay = polling.nextPollDelay(sources: sources, region: device, interval: interval, now: now)
        #expect(delay == interval)
        #expect(polling.nextPollDelay(sources: [fixed], region: device, interval: interval, now: now) > 60 * 60)

        var cell: String?
        let second = await polling.poll(sources: { sources }, cell: { cell }, cellAfterRefresh: {
            cell = RegionSelection.kyoto.cell
            return cell
        }, now: { now.addingTimeInterval(delay) }) { _, _ in PreparedPlayback { $0(.shown) } }
        #expect(second)
        #expect(await feeds.calls.map(\.host) == ["cooldown.test", "regional.test"])
    }
}

@MainActor
@Test func coolingRegionalDestinationChecksForDeviceCellChanges() async throws {
    await withDefaults { defaults in
        let fixed = MurmurSource(address: "https://cooldown.test/fixed", mode: .fixed)
        let regional = MurmurSource(address: "https://cooldown.test", mode: .regional)
        let sources = [fixed, regional]
        let oldCell = RegionSelection.kyoto.cell, newCell = "862830827ffffff"
        let feeds = Feeds()
        let store = LocalEventStore(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: store) { request in
            let outcome = try await feeds.fetch(request)
            if let url = request.url, url.path.contains(newCell) {
                return (note("new-region"), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            return outcome
        }
        let now = Date(), interval: TimeInterval = 300
        let device = RegionSelection.device(cell: oldCell, updated: now.addingTimeInterval(-86400 + 60))
        let first = await polling.poll(sources: { sources }, cell: { oldCell }) { _, _ in nil }
        #expect(!first)
        #expect(polling.nextPollDelay(sources: sources, region: device, interval: interval, now: now) == interval)
        #expect(polling.nextPollDelay(sources: sources, region: .kyoto, interval: interval, now: now) > 3600)
        let retry = polling.status(for: regional, cell: oldCell)
        #expect(retry?.retryAfter != nil)
        #expect(polling.status(for: regional, cell: newCell) == nil)
        #expect(polling.status(for: regional, cell: nil) == nil)
        let fixedRetry = polling.status(for: fixed, cell: oldCell)
        #expect(fixedRetry?.retryAfter != nil)
        let next = now.addingTimeInterval(interval)
        let stillCooling = await polling.poll(sources: { sources }, cell: { oldCell }, now: { next }) { _, _ in nil }
        #expect(!stillCooling)
        let moved = await polling.poll(sources: { sources }, cell: { newCell }, now: { next }) { _, _ in PreparedPlayback { $0(.shown) } }
        #expect(moved)
        #expect(polling.status(for: regional, cell: newCell) == .played)
        #expect(polling.status(for: fixed, cell: newCell) == fixedRetry)
        #expect(polling.status(for: regional, cell: oldCell) == retry)
        #expect(retry?.summary(at: now.addingTimeInterval(7300)) == SettingsText.sourceWaiting.string)
        let paths = await feeds.calls.map(\.path)
        #expect(paths.count == 3 && paths.last == "/v1/regions/\(newCell)/event")
    }
}

@MainActor
@Test
func byteDistinctNotesSurvivePollingTriggersAndRestart() async throws {
    try await withDefaults { defaults in
        let composed = "\u{e9}", decomposed = "e\u{301}"
        let first = Data(composed.utf8), second = Data(decomposed.utf8)
        let url = URL(string: "http://127.0.0.1:28375")!
        let scope = PollDestination(id: MurmurSource.local.id, url: url, isLocal: true).historyScope
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        for id in [decomposed, composed] {
            let inserted = try await store.put(id: id, event: Data(id.utf8), expires: nil)
            #expect(inserted)
        }
        let polling = EventPolling(defaults: defaults, localServerURL: url, localEvents: store)
        var shown: [Data] = []
        for _ in 0..<3 {
            _ = await polling.poll(sources: { [.local] }, cell: { nil }) { payload, _ in
                shown.append(payload)
                return PreparedPlayback { $0(.shown) }
            }
        }
        #expect(shown == [first, second])
        let saved = PlaybackHistory(defaults: defaults)
        #expect(Set(saved.playedIDs(from: scope).map { Data($0.utf8) }) == [first, second])
        let restarted = EventPolling(defaults: defaults, localServerURL: url, localEvents: store)
        for id in [composed, decomposed] {
            #expect(restarted.trigger(id: id, data: Data(id.utf8), expires: nil) { _, _ in nil } == .alreadyPlayed)
        }
    }
}

@MainActor
@Test(arguments: [false, true])
func cancellingPendingPollPreservesExplicitTriggers(claimedByTrigger: Bool) async throws {
    try await withDefaults { defaults in
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalEventStore(url: directory.appending(path: "events.sqlite"))
        _ = try await store.put(id: "queued", event: note("queued"), expires: nil)
        let polling = EventPolling(defaults: defaults, localServerURL: URL(string: "http://localhost")!, localEvents: store)
        let overlay = OverlaySession()
        var now = ContinuousClock.now
        @MainActor func prepare(_ data: Data, _ expires: TimeInterval?) -> PreparedPlayback? {
            overlay.prepare(.event(data), reduced: false, duration: 5, at: now, expires: expires)
        }
        try #require(polling.trigger(id: "visible", data: note("visible"), expires: nil, prepare: prepare) == .started)
        now += .seconds(1)
        try #require(overlay.advance(to: now, pointer: .zero))
        let (admitted, signal) = AsyncStream<Void>.makeStream()
        let round = Task {
            defer { signal.finish() }
            return await polling.poll(sources: { [.local] }, cell: { nil }) { data, expires in
                guard let playback = prepare(data, expires) else { return nil }
                return PreparedPlayback(request: playback.request) { resolve in
                    playback.start(resolve)
                    signal.yield(())
                }
            }
        }
        var admissions = admitted.makeAsyncIterator()
        try #require(await admissions.next() != nil)
        round.cancel()
        if claimedByTrigger {
            #expect(polling.trigger(id: "queued", data: note("queued"), expires: nil, prepare: prepare) == .started)
        }
        now += .milliseconds(200)
        _ = overlay.advance(to: now, pointer: .zero)
        #expect(await round.value == claimedByTrigger)
        let played = PlaybackHistory(defaults: defaults).allPlayedIDs
        #expect(played.contains(Data("visible".utf8)))
        #expect(played.contains(Data("queued".utf8)) == claimedByTrigger)
        if !claimedByTrigger {
            #expect(await polling.poll(sources: { [.local] }, cell: { nil }, prepare: prepare))
        }
    }
}
