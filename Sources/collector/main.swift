import AppKit
import ApplicationServices
import CollectorCore

func log(_ message: String) {
    let time = Date().formatted(.iso8601)
    FileHandle.standardError.write(Data("\(time) \(message)\n".utf8))
}

func option(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

@MainActor
final class Collector {
    private let uploader: Uploader
    private let frontmost = Frontmost()
    private var windows = WindowTracker()
    private var idle = IdleTracker()
    private var trusted = false
    private var timers: [Timer] = []

    init(server: URL, hostname: String) {
        uploader = Uploader(transport: HTTPTransport(server: server, hostname: hostname)) { log($0) }
    }

    func start() {
        // Shows the system's question once. App names are recorded meanwhile.
        let prompt = "AXTrustedCheckOptionPrompt" as CFString
        trusted = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        log("started, accessibility \(trusted ? "granted" : "missing: window titles stay empty until it is granted")")

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.checkWindow() } }

        every(1) { $0.checkWindow() }
        every(idle.pollInterval) { $0.checkIdle() }
        every(30) { $0.checkPermission() }
        checkWindow()
        checkIdle()
    }

    private func every(_ seconds: Double, _ action: @escaping @MainActor (Collector) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        timer.tolerance = seconds / 10
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    private func checkWindow() {
        // Take the time first: asking a browser can take a moment.
        let now = Stamp(Date())
        guard let data = frontmost.read() else { return }
        deliver(windows.observe(data, at: now))
    }

    private func checkIdle() {
        let anyInput = CGEventType(rawValue: ~0)!
        let seconds = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let locked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false
        deliver(idle.observe(idleSeconds: seconds, locked: locked, at: Stamp(Date())))
    }

    private func checkPermission() {
        let now = AXIsProcessTrusted()
        if now != trusted {
            trusted = now
            log("accessibility \(now ? "granted" : "was taken away: window titles stay empty")")
        }
    }

    private var lastDelivery: Task<Void, Never>?

    /// Chained, so that batches reach the queue in the order they were made.
    private func deliver(_ heartbeats: [Heartbeat]) {
        guard !heartbeats.isEmpty else { return }
        let previous = lastDelivery
        lastDelivery = Task { [uploader] in
            await previous?.value
            await uploader.enqueue(heartbeats)
        }
    }
}

guard let server = URL(string: option("--server") ?? "http://127.0.0.1:5600"),
      let hostname = option("--hostname"), !hostname.isEmpty else {
    log("usage: collector --hostname <name> [--server http://127.0.0.1:5600]")
    exit(64)
}

// App Nap would delay the timers of a process without windows.
let activity = ProcessInfo.processInfo.beginActivity(
    options: .userInitiatedAllowingIdleSystemSleep, reason: "Records the active window")
NSApplication.shared.setActivationPolicy(.prohibited)
let collector = Collector(server: server, hostname: hostname)
collector.start()
NSApplication.shared.run()
