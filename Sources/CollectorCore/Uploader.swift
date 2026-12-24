import Foundation

/// What the server's answer means for the heartbeat that was sent.
public enum SendResult: Equatable, Sendable {
    case accepted
    case bucketMissing
    /// The server will never accept this heartbeat.
    case rejected(String)
    /// The server is unreachable or failing; the same heartbeat may work later.
    case unavailable(String)
}

public protocol Transport: Sendable {
    func createBucket(_ kind: BucketKind) async -> SendResult
    func send(_ heartbeat: Heartbeat) async -> SendResult
}

/// Delivers heartbeats one at a time and in order. While the server is down
/// they wait in memory and keep their original timestamps.
public actor Uploader {
    private let transport: any Transport
    private let limit: Int
    private let firstDelay: Double
    private let maximumDelay: Double
    private let log: @Sendable (String) -> Void
    private var queue: [Heartbeat] = []
    private var running = false
    private var dropped = 0

    public init(transport: any Transport, limit: Int = 50_000, firstDelay: Double = 1, maximumDelay: Double = 30,
                log: @escaping @Sendable (String) -> Void) {
        self.transport = transport
        self.limit = limit
        self.firstDelay = firstDelay
        self.maximumDelay = maximumDelay
        self.log = log
    }

    public var pending: Int { queue.count }

    public func enqueue(_ heartbeats: [Heartbeat]) {
        queue.append(contentsOf: heartbeats)
        if queue.count > limit {
            dropped += queue.count - limit
            queue.removeFirst(queue.count - limit)
        }
        guard !running, !queue.isEmpty else { return }
        running = true
        Task { await drain() }
    }

    private func drain() async {
        var delay = firstDelay
        var failing = false
        while let next = queue.first {
            var result = await transport.send(next)
            if result == .bucketMissing {
                result = await transport.createBucket(next.bucket)
                if result == .accepted { result = await transport.send(next) }
            }
            switch result {
            case .accepted:
                remove(next)
                delay = firstDelay
                if failing {
                    failing = false
                    log("server is back, \(queue.count) heartbeats left to deliver, \(dropped) dropped")
                    dropped = 0
                }
            case let .rejected(reason):
                log("heartbeat refused and discarded: \(reason)")
                remove(next)
            case .bucketMissing, .unavailable:
                if !failing {
                    failing = true
                    log("server unavailable, keeping heartbeats: \(result)")
                }
                try? await Task.sleep(for: .seconds(delay))
                delay = min(delay * 2, maximumDelay)
            }
        }
        running = false
    }

    /// The queue may have been trimmed while the request was in flight.
    private func remove(_ sent: Heartbeat) {
        if queue.first == sent { queue.removeFirst() }
    }
}

public struct HTTPTransport: Transport {
    let server: URL
    let hostname: String
    let session: URLSession

    public init(server: URL, hostname: String) {
        self.server = server
        self.hostname = hostname
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.connectionProxyDictionary = [:]
        session = URLSession(configuration: configuration)
    }

    public func createBucket(_ kind: BucketKind) async -> SendResult {
        let body = ["client": kind.rawValue, "type": kind.eventType, "hostname": hostname]
        return await post(bucketURL(kind), try? JSONSerialization.data(withJSONObject: body))
    }

    public func send(_ heartbeat: Heartbeat) async -> SendResult {
        let url = bucketURL(heartbeat.bucket).appending(path: "heartbeat")
            .appending(queryItems: [URLQueryItem(name: "pulsetime", value: String(heartbeat.pulsetime))])
        return await post(url, try? heartbeat.body())
    }

    private func bucketURL(_ kind: BucketKind) -> URL {
        server.appending(path: "api/0/buckets").appending(path: kind.id(hostname: hostname))
    }

    private func post(_ url: URL, _ body: Data?) async -> SendResult {
        guard let body else { return .rejected("cannot encode the request") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            let (_, response) = try await session.upload(for: request, from: body)
            return Self.interpret(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            return .unavailable(error.localizedDescription)
        }
    }

    static func interpret(status: Int) -> SendResult {
        switch status {
        case 200...299, 304: return .accepted  // 304: the bucket already exists
        case 404: return .bucketMissing
        case 400, 413, 422: return .rejected("HTTP \(status)")
        default: return .unavailable("HTTP \(status)")
        }
    }
}
