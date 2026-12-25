import Foundation

struct ConvexError: Error, LocalizedError {
    var message: String
    /// The request never reached the server (offline, timeout).
    var isNetwork = false
    /// An explicit function rejection: the mutation did not commit.
    var isRejected = false
    /// The server answered with something this build can't read.
    var isUnsupported = false
    /// Only signing in again can fix this.
    var needsSignIn = false
    /// The request names a workout row that is still only on this device; it can run once that syncs.
    var isPendingSync = false
    var errorDescription: String? { message }
}

final class ConvexClient {
    let deployment: URL
    var token: String?
    let configuration: URLSessionConfiguration
    private let session: URLSession
    /// For the few actions that wait on a slow model (image review): same settings, longer timeout.
    private lazy var slowSession: URLSession = {
        let slow = configuration.copy() as! URLSessionConfiguration
        slow.timeoutIntervalForRequest = 90
        return URLSession(configuration: slow)
    }()
    private let decoder = JSONDecoder()

    init(deployment: URL = Account.deployment, configuration: URLSessionConfiguration = .ephemeral) {
        self.deployment = deployment
        self.configuration = configuration
        configuration.timeoutIntervalForRequest = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    func query<T: Decodable>(_ path: String, args: [String: Any] = [:]) async throws -> T {
        try await call("api/query", path: path, args: args)
    }

    func mutation<T: Decodable>(_ path: String, args: [String: Any] = [:]) async throws -> T {
        try await call("api/mutation", path: path, args: args)
    }

    /// `slow` allows up to 90 s for an answer, for actions that wait on a model reading images.
    func action<T: Decodable>(_ path: String, args: [String: Any] = [:], slow: Bool = false) async throws -> T {
        do {
            return try await call("api/action", path: path, args: args, slow: slow)
        } catch {
            // A failed renewal ends the session only when the refresh token itself was refused.
            guard path == "auth:signIn", args["refreshToken"] != nil else { throw error }
            throw SessionRenewal.refreshFailure(error)
        }
    }

    private func call<T: Decodable>(
        _ endpoint: String,
        path: String,
        args: [String: Any],
        slow: Bool = false
    ) async throws -> T {
        let url = deployment.appending(path: endpoint)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("fastgym-1", forHTTPHeaderField: "Convex-Client")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "path": path,
            "format": "json",
            "args": args,
        ])

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await (slow ? slowSession : session).data(for: request)
        } catch {
            throw ConvexError(message: "The network request failed.", isNetwork: true)
        }

        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
        // Authentication can fail before Convex runs the function, without a
        // status envelope (or even JSON). Let GymStore renew and retry once.
        if statusCode == 401 {
            throw AuthExpired(message: "Your session expired. Please sign in again.")
        }
        // One decode pass: the envelope reads `value` straight into T.
        let envelope: Envelope<T>
        do {
            envelope = try decoder.decode(Envelope<T>.self, from: data)
        } catch DecodingError.valueNotFound {
            throw ConvexError(message: "The server returned an empty result.")
        } catch {
            if (200..<300).contains(statusCode), (try? decoder.decode(Envelope<Discarded>.self, from: data))?.status == "success" {
                AppUpdate.unsupportedContentSeen()
                throw ConvexError(message: "This version of SGym couldn’t read the server’s response.", isUnsupported: true)
            }
            if let failure = try? decoder.decode(Envelope<Discarded>.self, from: data) {
                return try fail(failure, statusCode: statusCode)
            }
            throw ConvexError(message: "The server returned an unreadable response (HTTP \(statusCode)).")
        }
        guard (200..<300).contains(statusCode) || statusCode == 560, envelope.status == "success" else {
            return try fail(envelope, statusCode: statusCode)
        }
        guard let value = envelope.value else {
            throw ConvexError(message: "The server returned an empty result.")
        }
        return value
    }

    private func fail<T, V>(_ envelope: Envelope<V>, statusCode: Int) throws -> T {
        if envelope.code?.lowercased() == "unauthenticated" {
            throw AuthExpired(message: "Your session expired. Please sign in again.")
        }
        guard (200..<300).contains(statusCode) || statusCode == 560 else {
            // Convex rejects some requests with HTTP 4xx and a `code`/`message` body, not a status envelope.
            let code = envelope.code ?? "HTTP \(statusCode)"
            let message = envelope.message ?? "The request failed."
            throw ConvexError(message: cleaned("\(code): \(message)"))
        }
        let message = envelope.errorData ?? envelope.errorMessage ?? "The request failed."
        if isAuthFailure(message) {
            throw AuthExpired(message: message)
        }
        throw ConvexError(message: cleaned(message), isRejected: envelope.status == "error" && ((200..<300).contains(statusCode) || statusCode == 560))
    }

    private func isAuthFailure(_ message: String) -> Bool {
        let lowered = message.lowercased()
        return lowered.contains("unauthorized") || lowered.contains("not authenticated") || lowered.contains("unauthenticated")
    }

    private func cleaned(_ message: String) -> String {
        if message.count > 180 { return String(message.prefix(180)) }
        return message
    }
}

/// Convex's HTTP reply. `value` is only decoded when the call succeeded.
private struct Envelope<T: Decodable>: Decodable {
    var status: String?
    var value: T?
    var errorMessage: String?
    var errorData: String?
    var code: String?
    var message: String?

    enum CodingKeys: String, CodingKey { case status, value, errorMessage, errorData, code, message }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        errorMessage = try? container.decodeIfPresent(String.self, forKey: .errorMessage)
        errorData = try? container.decodeIfPresent(String.self, forKey: .errorData)
        code = try? container.decodeIfPresent(String.self, forKey: .code)
        message = try? container.decodeIfPresent(String.self, forKey: .message)
        if status == "success", container.contains(.value) {
            value = try container.decode(T.self, forKey: .value)
        }
    }
}

/// Reads an envelope without its value.
private struct Discarded: Decodable {}

struct AuthExpired: Error, LocalizedError {
    var message: String
    var errorDescription: String? { "Your session expired. Please sign in again." }
}
