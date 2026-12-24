import Foundation
import Testing
@testable import CollectorCore

private let t0 = Stamp(ms: 1_766_606_400_000)
private func at(_ seconds: Double) -> Stamp { t0.adding(seconds: seconds) }
private let editor = ["app": "Editor", "title": "a"]
private let chrome = ["app": "Google Chrome", "title": "b", "url": "https://example.com/"]

/// Applies heartbeats with the server's merge rule (aw-transform/heartbeat.rs).
private struct Bucket {
    struct Event: Equatable { var start: Stamp; var end: Stamp; var data: [String: String] }
    var events: [Event] = []
    mutating func apply(_ beats: [Heartbeat]) {
        for beat in beats {
            let end = beat.timestamp.adding(seconds: beat.duration)
            if let last = events.last, last.data == beat.data, last.start <= beat.timestamp,
               beat.timestamp <= last.end.adding(seconds: beat.pulsetime) {
                events[events.count - 1].end = max(last.end, end)
            } else {
                events.append(Event(start: beat.timestamp, end: end, data: beat.data))
            }
        }
    }
}

@Suite struct StampTests {
    @Test func formatsMilliseconds() {
        #expect(Stamp(ms: 1_766_606_400_007).iso8601 == "2025-12-24T20:00:00.007Z")
        #expect(Stamp(ms: 1_766_606_400_007).adding(ms: -8).iso8601 == "2025-12-24T19:59:59.999Z")
    }
}

@Suite struct WindowTrackerTests {
    @Test func sameWindowBecomesOneEvent() {
        var tracker = WindowTracker(), bucket = Bucket(), count = 0
        for second in 0...95 {
            let beats = tracker.observe(editor, at: at(Double(second)))
            count += beats.count
            bucket.apply(beats)
        }
        #expect(bucket.events == [.init(start: at(0), end: at(90), data: editor)])
        #expect(count == 10)
    }

    @Test func switchingLeavesNoGapAndNoOverlap() {
        var tracker = WindowTracker(), bucket = Bucket()
        bucket.apply(tracker.observe(editor, at: at(0)))
        bucket.apply(tracker.observe(editor, at: at(3)))
        bucket.apply(tracker.observe(chrome, at: at(4)))
        bucket.apply(tracker.observe(editor, at: at(6)))
        #expect(bucket.events == [
            .init(start: at(0), end: at(4).adding(ms: -1), data: editor),
            .init(start: at(4), end: at(6).adding(ms: -1), data: chrome),
            .init(start: at(6), end: at(6), data: editor),
        ])
    }

    @Test(arguments: [editor, chrome]) func sleepIsNotCredited(after: [String: String]) {
        var tracker = WindowTracker(), bucket = Bucket()
        for second in 0...5 { bucket.apply(tracker.observe(editor, at: at(Double(second)))) }
        bucket.apply(tracker.observe(after, at: at(3600)))
        #expect(bucket.events == [
            .init(start: at(0), end: at(5), data: editor),
            .init(start: at(3600), end: at(3600), data: after),
        ])
    }

    @Test func clockMovedBackStartsAgain() {
        var tracker = WindowTracker()
        _ = tracker.observe(editor, at: at(100))
        #expect(tracker.observe(editor, at: at(50)).map(\.pulsetime) == [0])
    }
}

@Suite struct IdleTrackerTests {
    private func expectNoOverlap(_ bucket: Bucket) {
        for (earlier, later) in zip(bucket.events, bucket.events.dropFirst()) {
            #expect(earlier.end < later.start)
        }
    }

    @Test(arguments: [(100.0, "not-afk"), (600.0, "afk")])
    func firstObservationIsNotBackdated(idle: Double, status: String) {
        var tracker = IdleTracker(), bucket = Bucket()
        let first = tracker.observe(idleSeconds: idle, locked: false, at: at(1000))
        #expect(first.map(\.timestamp) == [at(1000)])
        #expect(first.map(\.duration) == [0])
        bucket.apply(first)
        // Present: new input just before the poll. Away: still no input.
        let next = status == "afk" ? idle + 5 : 0
        bucket.apply(tracker.observe(idleSeconds: next, locked: false, at: at(1005)))
        #expect(bucket.events == [.init(start: at(1000), end: at(1005), data: ["status": status])])
    }

    @Test func longSleepWhileAwayStaysAway() {
        var tracker = IdleTracker(), bucket = Bucket()
        bucket.apply(tracker.observe(idleSeconds: 0, locked: false, at: at(0)))
        bucket.apply(tracker.observe(idleSeconds: 200, locked: false, at: at(200)))
        bucket.apply(tracker.observe(idleSeconds: 2, locked: false, at: at(10_800)))
        expectNoOverlap(bucket)
        #expect(bucket.events == [
            .init(start: at(0), end: at(0).adding(ms: 1), data: ["status": "not-afk"]),
            .init(start: at(0).adding(ms: 2), end: at(10_798), data: ["status": "afk"]),
            .init(start: at(10_798).adding(ms: 1), end: at(10_798).adding(ms: 1), data: ["status": "not-afk"]),
        ])
    }

    @Test func inputOnTheLockScreenIsNotPresence() {
        var tracker = IdleTracker(), bucket = Bucket()
        bucket.apply(tracker.observe(idleSeconds: 0, locked: false, at: at(0)))
        bucket.apply(tracker.observe(idleSeconds: 2, locked: true, at: at(5)))
        bucket.apply(tracker.observe(idleSeconds: 1, locked: true, at: at(100)))
        // The last input, at 99 s, was on the lock screen.
        bucket.apply(tracker.observe(idleSeconds: 6, locked: false, at: at(105)))
        expectNoOverlap(bucket)
        #expect(bucket.events == [
            .init(start: at(0), end: at(5), data: ["status": "not-afk"]),
            .init(start: at(5).adding(ms: 1), end: at(105), data: ["status": "afk"]),
            .init(start: at(105).adding(ms: 1), end: at(105).adding(ms: 1), data: ["status": "not-afk"]),
        ])
    }

    @Test func awayStartsAtTheLastInput() {
        var tracker = IdleTracker(), bucket = Bucket()
        for second in stride(from: 0.0, through: 60, by: 5) {
            bucket.apply(tracker.observe(idleSeconds: 0, locked: false, at: at(second)))
        }
        for second in stride(from: 65.0, through: 600, by: 5) {
            bucket.apply(tracker.observe(idleSeconds: second - 60, locked: false, at: at(second)))
        }
        bucket.apply(tracker.observe(idleSeconds: 1, locked: false, at: at(605)))
        #expect(bucket.events.map { $0.data["status"] } == ["not-afk", "afk", "not-afk"])
        #expect(bucket.events[0].end == at(60))
        #expect(bucket.events[1].start == at(60).adding(ms: 1))
        #expect(bucket.events[1].end == at(604))
        #expect(bucket.events[2].start == at(604).adding(ms: 1))
    }

    @Test func lockingCountsAsAwayAtOnce() {
        var tracker = IdleTracker(), bucket = Bucket()
        bucket.apply(tracker.observe(idleSeconds: 0, locked: false, at: at(0)))
        bucket.apply(tracker.observe(idleSeconds: 2, locked: true, at: at(5)))
        bucket.apply(tracker.observe(idleSeconds: 7, locked: true, at: at(10)))
        // Touch ID unlock: no new input, so presence starts now.
        bucket.apply(tracker.observe(idleSeconds: 12, locked: false, at: at(15)))
        #expect(bucket.events.map { $0.data["status"] } == ["not-afk", "afk", "not-afk"])
        #expect(bucket.events[1].start == at(5).adding(ms: 1))
        #expect(bucket.events[2].start == at(15).adding(ms: 1))
    }

    @Test func sleepCountsAsAway() {
        var tracker = IdleTracker(), bucket = Bucket()
        bucket.apply(tracker.observe(idleSeconds: 0, locked: false, at: at(0)))
        bucket.apply(tracker.observe(idleSeconds: 7200, locked: false, at: at(7200)))
        #expect(bucket.events.last?.data["status"] == "afk")
        #expect(bucket.events.last?.end == at(7200))
    }
}

@Suite struct WindowDataTests {
    @Test func privateWindowsLeaveNoTrace() {
        #expect(WindowData.browser("Google Chrome", tab: .privateWindow) == ["app": "", "title": ""])
        #expect(WindowData.browser("Google Chrome", tab: .unknown) == ["app": "Google Chrome", "title": ""])
    }
    @Test func pagesCarryTheirAddress() {
        #expect(WindowData.browser("Google Chrome", tab: .page(title: "b", url: "https://example.com/")) == chrome)
        #expect(WindowData.browser("Google Chrome", tab: .page(title: "", url: nil)) == ["app": "Google Chrome", "title": ""])
    }
}

private actor FakeServer: Transport {
    var answers: [SendResult]
    var stored: [Heartbeat] = []
    var buckets: Set<BucketKind> = []
    init(_ answers: [SendResult]) { self.answers = answers }
    func createBucket(_ kind: BucketKind) -> SendResult { buckets.insert(kind); return .accepted }
    func send(_ heartbeat: Heartbeat) -> SendResult {
        if !answers.isEmpty {
            let answer = answers.removeFirst()
            if answer != .accepted { return answer }
        }
        stored.append(heartbeat)
        return .accepted
    }
}

@Suite struct UploaderTests {
    private func beats(_ range: Range<Int>) -> [Heartbeat] {
        range.map { Heartbeat(bucket: .window, timestamp: at(Double($0)), data: editor, pulsetime: 1) }
    }
    private func settle(_ uploader: Uploader) async throws {
        for _ in 0..<500 where await uploader.pending > 0 { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func outageKeepsOrderAndLosesNothing() async throws {
        let server = FakeServer([.unavailable("down"), .unavailable("down"), .accepted, .unavailable("down")])
        let uploader = Uploader(transport: server, firstDelay: 0.001, maximumDelay: 0.002) { _ in }
        await uploader.enqueue(beats(0..<20))
        await uploader.enqueue(beats(20..<40))
        try await settle(uploader)
        #expect(await server.stored == beats(0..<40))
    }

    @Test func missingBucketIsCreated() async throws {
        let server = FakeServer([.bucketMissing])
        let uploader = Uploader(transport: server) { _ in }
        await uploader.enqueue(beats(0..<1))
        try await settle(uploader)
        #expect(await server.buckets == [.window])
        #expect(await server.stored.count == 1)
    }

    @Test func refusedHeartbeatDoesNotBlockTheRest() async throws {
        let server = FakeServer([.rejected("HTTP 400")])
        let uploader = Uploader(transport: server) { _ in }
        await uploader.enqueue(beats(0..<3))
        try await settle(uploader)
        #expect(await server.stored == beats(1..<3))
    }

    @Test func statusCodes() {
        #expect(HTTPTransport.interpret(status: 304) == .accepted)
        #expect(HTTPTransport.interpret(status: 404) == .bucketMissing)
        #expect(HTTPTransport.interpret(status: 500) == .unavailable("HTTP 500"))
        #expect(HTTPTransport.interpret(status: 400) == .rejected("HTTP 400"))
    }
}
