/// Turns a stream of "this is in front now" observations into heartbeats.
public struct WindowTracker: Sendable {
    /// Unchanged windows are reported this often, to limit database writes.
    public var refreshInterval: Double = 10
    /// A longer silence means the Mac slept or the collector stalled. That time
    /// is left out instead of being credited to the last window.
    public var maximumGap: Double = 60

    private var data: [String: String]?
    private var lastSeen = Stamp(ms: 0)
    private var lastSent = Stamp(ms: 0)

    public init() {}

    public mutating func observe(_ new: [String: String], at now: Stamp) -> [Heartbeat] {
        guard let old = data, now >= lastSeen else { return start(new, at: now) }

        if now - lastSeen > maximumGap {
            return close(old, at: lastSeen) + start(new, at: now)
        }
        if new != old {
            return close(old, at: max(lastSent, now.adding(ms: -1))) + start(new, at: now)
        }
        lastSeen = now
        guard now - lastSent >= refreshInterval else { return [] }
        let beat = beat(old, at: now, pulsetime: now - lastSent + 1)
        lastSent = now
        return [beat]
    }

    private mutating func start(_ new: [String: String], at now: Stamp) -> [Heartbeat] {
        data = new
        lastSeen = now
        lastSent = now
        return [beat(new, at: now, pulsetime: 0)]
    }

    private func close(_ old: [String: String], at end: Stamp) -> [Heartbeat] {
        end > lastSent ? [beat(old, at: end, pulsetime: end - lastSent + 1)] : []
    }

    private func beat(_ data: [String: String], at time: Stamp, pulsetime: Double) -> Heartbeat {
        Heartbeat(bucket: .window, timestamp: time, data: data, pulsetime: pulsetime)
    }
}
