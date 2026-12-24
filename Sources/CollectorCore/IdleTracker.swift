/// Decides between "afk" and "not-afk" from input idle time and screen lock.
///
/// The transitions follow aw-watcher-afk (MPL-2.0), so new events line up with
/// the history that watcher recorded.
public struct IdleTracker: Sendable {
    public let timeout: Double
    public let pollInterval: Double

    /// Nil until the first observation.
    private var away: Bool?
    private var awaySince: Stamp?
    private var presentSince: Stamp?
    private var lockedSeen: Stamp?
    private var lastSeen: Stamp?

    public init(timeout: Double = 180, pollInterval: Double = 5) {
        self.timeout = timeout
        self.pollInterval = pollInterval
    }

    public mutating func observe(idleSeconds: Double, locked: Bool, at now: Stamp) -> [Heartbeat] {
        // The clock went back. Times from before would lie in the future, so start again.
        if let lastSeen, lastSeen - now > pollInterval {
            (away, awaySince, presentSince, lockedSeen) = (nil, nil, nil, nil)
        }
        lastSeen = now
        if locked { lockedSeen = now }
        let shouldBeAway = locked || idleSeconds >= timeout

        // Nothing is known about the time before the start, so nothing is backdated.
        guard let wasAway = away else {
            away = shouldBeAway
            if shouldBeAway { awaySince = now } else { presentSince = now }
            return [ping(afk: shouldBeAway, at: now)]
        }

        var lastInput = now.adding(seconds: -idleSeconds)
        // An event must not start before the present period it belongs to.
        if let presentSince { lastInput = max(lastInput, presentSince.adding(ms: 1)) }

        if wasAway, !shouldBeAway {
            let start = awaySince ?? now
            // Unlocking without typing leaves the last input before or on the lock screen.
            let end = lastInput > max(start, lockedSeen ?? start) ? lastInput : now
            away = false
            awaySince = nil
            presentSince = end
            // The duration keeps a long sleep inside the away event.
            return [awayPing(since: start, until: end), ping(afk: false, at: end.adding(ms: 1))]
        }

        if !wasAway, shouldBeAway {
            let causedByLock = locked && idleSeconds < timeout
            let start = causedByLock ? now : lastInput
            away = true
            awaySince = start
            presentSince = nil
            return [ping(afk: false, at: start), awayPing(since: start, until: now)]
        }

        if wasAway {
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
