/// Decides between "afk" and "not-afk" from input idle time and screen lock.
///
/// The transitions follow aw-watcher-afk (MPL-2.0), so new events line up with
/// the history that watcher recorded.
public struct IdleTracker: Sendable {
    public let timeout: Double
    public let pollInterval: Double

    private var away = false
    private var awaySince: Stamp?
    private var presentSince: Stamp?

    public init(timeout: Double = 180, pollInterval: Double = 5) {
        self.timeout = timeout
        self.pollInterval = pollInterval
    }

    public mutating func observe(idleSeconds: Double, locked: Bool, at now: Stamp) -> [Heartbeat] {
        var lastInput = now.adding(seconds: -idleSeconds)
        // An event must not start before the present period it belongs to.
        if let presentSince { lastInput = max(lastInput, presentSince.adding(ms: 1)) }

        if away, !locked, idleSeconds < timeout {
            // Unlocking without typing leaves the last input before the lock.
            let end = awaySince.map { lastInput <= $0 ? now : lastInput } ?? lastInput
            away = false
            awaySince = nil
            presentSince = end
            return [ping(afk: true, at: end), ping(afk: false, at: end.adding(ms: 1))]
        }

        if !away, locked || idleSeconds >= timeout {
            let causedByLock = locked && idleSeconds < timeout
            let start = causedByLock ? now : lastInput
            away = true
            awaySince = start
            presentSince = nil
            return [ping(afk: false, at: start), awayPing(since: start, until: now)]
        }

        if away {
            return [awayPing(since: awaySince ?? lastInput, until: now)]
        }
        return [ping(afk: false, at: lastInput)]
    }

    private func awayPing(since start: Stamp, until now: Stamp) -> Heartbeat {
        let first = start.adding(ms: 1)
        return ping(afk: true, at: first, duration: max(0, now - first))
    }

    private func ping(afk: Bool, at time: Stamp, duration: Double = 0) -> Heartbeat {
        Heartbeat(bucket: .idle, timestamp: time, duration: duration,
                  data: ["status": afk ? "afk" : "not-afk"], pulsetime: timeout + pollInterval)
    }
}
