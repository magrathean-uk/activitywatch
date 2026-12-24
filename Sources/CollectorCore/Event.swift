import Foundation

/// A point in time with millisecond precision.
///
/// The server orders and merges events by timestamp, and state changes are
/// placed exactly one millisecond apart. Integers keep that gap exact.
public struct Stamp: Comparable, Hashable, Sendable {
    public var ms: Int64

    public init(ms: Int64) { self.ms = ms }
    public init(_ date: Date) { ms = Int64((date.timeIntervalSince1970 * 1000).rounded()) }

    public static func < (a: Stamp, b: Stamp) -> Bool { a.ms < b.ms }
    public static func - (a: Stamp, b: Stamp) -> Double { Double(a.ms - b.ms) / 1000 }
    public func adding(ms delta: Int64) -> Stamp { Stamp(ms: ms + delta) }
    public func adding(seconds: Double) -> Stamp { Stamp(ms: ms + Int64((seconds * 1000).rounded())) }

    /// UTC in ISO 8601, for example `2026-12-24T20:15:00.123Z`.
    public var iso8601: String {
        let seconds = Int64((Double(ms) / 1000).rounded(.down))
        let fraction = ms - seconds * 1000
        let whole = Date(timeIntervalSince1970: Double(seconds))
            .formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
        return whole + String(format: ".%03lldZ", fraction)
    }
}

/// One heartbeat for one bucket. The server extends the newest event of the
/// bucket when the data is equal and the gap is at most `pulsetime` seconds.
public struct Heartbeat: Equatable, Sendable {
    public var bucket: BucketKind
    public var timestamp: Stamp
    public var duration: Double
    public var data: [String: String]
    public var pulsetime: Double

    public init(bucket: BucketKind, timestamp: Stamp, duration: Double = 0, data: [String: String], pulsetime: Double) {
        self.bucket = bucket
        self.timestamp = timestamp
        self.duration = duration
        self.data = data
        self.pulsetime = pulsetime
    }

    public func body() throws -> Data {
        let object: [String: Any] = ["timestamp": timestamp.iso8601, "duration": duration, "data": data]
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}

/// The two buckets this collector writes. Names and types match ActivityWatch's
/// own watchers, so existing history continues in the same buckets.
public enum BucketKind: String, Sendable, CaseIterable {
    case window = "aw-watcher-window"
    case idle = "aw-watcher-afk"

    public var eventType: String { self == .window ? "currentwindow" : "afkstatus" }
    public func id(hostname: String) -> String { "\(rawValue)_\(hostname)" }
}
