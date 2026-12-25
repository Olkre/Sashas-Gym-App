import Foundation

/// Keeps Convex queries subscribed over Convex's WebSocket sync protocol,
/// so the server pushes new results as soon as data changes.
/// Only the parts Fast Gym needs: subscribe, unsubscribe and receive updates.
@MainActor
final class ConvexLiveSync {
    typealias QueryId = Int

    /// A query result: the value as JSON data, or the server's error message.
    enum Update {
        case value(Data)
        case failed(String)
    }

    private struct Subscription {
        var path: String
        var args: [String: Any]
        var onUpdate: (Update) -> Void
    }

    /// Called when the server rejects the token; reconnects after `token` is replaced.
    var onAuthError: (() -> Void)?
    var token: String? {
        didSet {
            guard token != oldValue else { return }
            waitingForToken = false
            if wanted { reconnect(immediately: true) }
        }
    }
    private(set) var isConnected = false

    private let url: URL
    private let urlSession: URLSession
    private var socket: URLSessionWebSocketTask?
    private var subscriptions: [QueryId: Subscription] = [:]
    private var nextQueryId = 0
    private var querySetVersion = 0
    private var connectionCount = 0
    private var lastCloseReason: String?
    private var failures = 0
    private var reconnectTask: Task<Void, Never>?
    private var wanted = false
    private var waitingForToken = false
    private var inactivityTask: Task<Void, Never>?
    // Convex sends protocol Pings every 15 s when idle. Match its JS client's
    // 60 s inactivity window, including the initial connection attempt.
    private let inactivityTimeout: UInt64 = 60_000_000_000
    private let sessionId = UUID().uuidString.lowercased()

    init(deployment: URL) {
        var parts = URLComponents(url: deployment, resolvingAgainstBaseURL: false)!
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        parts.path = "/api/1.48.0/sync"
        url = parts.url!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        urlSession = URLSession(configuration: configuration)
    }

    func start() {
        guard !wanted else { return }
        wanted = true
        connect()
    }

    /// Closes the socket, for example while the app is in the background.
    func stop() {
        wanted = false
        reconnectTask?.cancel()
        reconnectTask = nil
        inactivityTask?.cancel()
        inactivityTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        isConnected = false
    }

    @discardableResult
    func subscribe(_ path: String, args: [String: Any] = [:], onUpdate: @escaping (Update) -> Void) -> QueryId {
        let id = nextQueryId
        nextQueryId += 1
        subscriptions[id] = Subscription(path: path, args: args, onUpdate: onUpdate)
        if socket != nil { send(modify: [add(id)]) }
        return id
    }

    func unsubscribe(_ id: QueryId) {
        guard subscriptions.removeValue(forKey: id) != nil else { return }
        if socket != nil { send(modify: [["type": "Remove", "queryId": id]]) }
    }

    // MARK: - Connection

    private func connect() {
        guard wanted, !waitingForToken, socket == nil else { return }
        let task = urlSession.webSocketTask(with: url)
        socket = task
        task.resume()
        querySetVersion = 0
        send([
            "type": "Connect",
            "sessionId": sessionId,
            "connectionCount": connectionCount,
            "lastCloseReason": lastCloseReason ?? NSNull(),
            "clientTs": Int(Date().timeIntervalSince1970 * 1000),
        ])
        connectionCount += 1
        if let token {
            send(["type": "Authenticate", "baseVersion": 0, "tokenType": "User", "value": token])
        }
        if !subscriptions.isEmpty {
            send(modify: subscriptions.keys.sorted().map(add))
        }
        resetInactivityTimeout(on: task)
        receive(on: task)
    }

    private func reconnect(immediately: Bool = false, reason: String? = nil) {
        lastCloseReason = reason
        inactivityTask?.cancel()
        inactivityTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        isConnected = false
        guard wanted, !waitingForToken else { return }
        // Back off 0.5 s, 1 s, 2 s … up to 15 s after repeated failures.
        let delay = immediately ? 0 : min(15, 0.5 * pow(2, Double(min(failures, 5))))
        reconnectTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard let self, !Task.isCancelled else { return }
            self.connect()
        }
    }

    private func resetInactivityTimeout(on task: URLSessionWebSocketTask) {
        inactivityTask?.cancel()
        inactivityTask = Task { [weak self] in
            guard let timeout = self?.inactivityTimeout else { return }
            do { try await Task.sleep(nanoseconds: timeout) }
            catch { return }
            guard let self, !Task.isCancelled, self.socket === task else { return }
            self.failures += 1
            self.reconnect(reason: "server inactivity timeout")
        }
    }

    private func receive(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.socket === task else { return }
                switch result {
                case .failure(let error):
                    self.failures += 1
                    self.reconnect(reason: error.localizedDescription)
                case .success(let message):
                    switch message {
                    case .string(let text): self.handle(Data(text.utf8))
                    case .data(let data): self.handle(data)
                    @unknown default: break
                    }
                    if self.socket === task { self.receive(on: task) }
                }
            }
        }
    }

    private func handle(_ data: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = message["type"] as? String else { return }
        if let socket { resetInactivityTimeout(on: socket) }
        if type != "AuthError", type != "FatalError" { isConnected = true }
        switch type {
        case "Transition":
            failures = 0
            for case let modification as [String: Any] in message["modifications"] as? [Any] ?? [] {
                guard let queryId = modification["queryId"] as? Int,
                      let subscription = subscriptions[queryId] else { continue }
                switch modification["type"] as? String {
                case "QueryUpdated":
                    let value = modification["value"] ?? NSNull()
                    if let encoded = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed) {
                        subscription.onUpdate(.value(encoded))
                    }
                case "QueryFailed":
                    subscription.onUpdate(.failed(modification["errorMessage"] as? String ?? "The query failed."))
                default:
                    break
                }
            }
        case "AuthError":
            // Stop using this token until the store supplies a replacement.
            // Polling remains available if renewal is delayed or fails.
            waitingForToken = true
            reconnect(reason: "AuthError")
            onAuthError?()
        case "FatalError":
            failures += 1
            reconnect(reason: message["error"] as? String ?? "FatalError")
        default:
            // Ping, MutationResponse and other messages need no reply.
            break
        }
    }

    // MARK: - Messages

    private func add(_ id: QueryId) -> [String: Any] {
        let subscription = subscriptions[id]!
        return ["type": "Add", "queryId": id, "udfPath": subscription.path, "args": [subscription.args]]
    }

    private func send(modify modifications: [[String: Any]]) {
        let base = querySetVersion
        querySetVersion += 1
        send([
            "type": "ModifyQuerySet",
            "baseVersion": base,
            "newVersion": querySetVersion,
            "modifications": modifications,
        ])
    }

    private func send(_ message: [String: Any]) {
        guard let socket, let data = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: data, encoding: .utf8) else { return }
        socket.send(.string(text)) { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in
                guard let self, self.socket === socket else { return }
                self.failures += 1
                self.reconnect(reason: "send failed")
            }
        }
    }
}
