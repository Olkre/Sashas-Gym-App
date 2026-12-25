import AuthenticationServices
import Foundation
import UIKit

struct ConvexClient {
    let deploymentURL: URL

    func query<Value: Decodable>(path: String, as type: Value.Type) async throws -> Value {
        try await query(path: path, args: ConvexEmptyArgs(), authToken: nil, as: type)
    }

    /// Queries are safe to repeat: they never change a workout or account.
    /// Mutations and actions intentionally make only one attempt because their
    /// first attempt may have succeeded even when its response was lost.
    /// A successful Convex `null` is an empty result, not a failed request.
    func queryOptional<Args: Encodable, Value: Decodable>(
        path: String,
        args: Args,
        authToken: String? = nil,
        as type: Value.Type
    ) async throws -> Value? {
        for attempt in 0..<ConvexRequestErrorPolicy.queryAttemptCount {
            do {
                return try await callOptional(
                    endpointPath: "api/query",
                    path: path,
                    args: args,
                    authToken: authToken,
                    as: type
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard ConvexRequestErrorPolicy.shouldRetryQuery(
                    attempt: attempt,
                    statusCode: error.convexHTTPStatusCode,
                    message: error.convexDiagnosticMessage
                ) else {
                    throw error
                }

                try await Task.sleep(nanoseconds: ConvexRequestErrorPolicy.retryDelayNanoseconds(after: attempt))
            }
        }

        throw ConvexClientError.query("We couldn’t complete that request. Please try again.")
    }

    func query<Args: Encodable, Value: Decodable>(
        path: String,
        args: Args,
        authToken: String? = nil,
        as type: Value.Type,
        decode: ((Data) async throws -> ConvexFunctionResponse<Value>)? = nil
    ) async throws -> Value {
        for attempt in 0..<ConvexRequestErrorPolicy.queryAttemptCount {
            do {
                return try await call(
                    endpointPath: "api/query",
                    path: path,
                    args: args,
                    authToken: authToken,
                    as: type,
                    decode: decode
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard ConvexRequestErrorPolicy.shouldRetryQuery(
                    attempt: attempt,
                    statusCode: error.convexHTTPStatusCode,
                    message: error.convexDiagnosticMessage
                ) else {
                    throw error
                }

                try await Task.sleep(nanoseconds: ConvexRequestErrorPolicy.retryDelayNanoseconds(after: attempt))
            }
        }

        throw ConvexClientError.query("We couldn’t complete that request. Please try again.")
    }

    func action<Args: Encodable, Value: Decodable>(
        path: String,
        args: Args,
        authToken: String? = nil,
        as type: Value.Type
    ) async throws -> Value {
        try await call(endpointPath: "api/action", path: path, args: args, authToken: authToken, as: type)
    }

    func mutation<Args: Encodable, Value: Decodable>(
        path: String,
        args: Args,
        authToken: String? = nil,
        as type: Value.Type
    ) async throws -> Value {
        try await call(endpointPath: "api/mutation", path: path, args: args, authToken: authToken, as: type)
    }

    func mutationValue<Args: Encodable, Value: Decodable>(
        path: String,
        args: Args,
        authToken: String? = nil,
        as type: Value.Type
    ) async throws -> Value? {
        try await callOptional(endpointPath: "api/mutation", path: path, args: args, authToken: authToken, as: type)
    }

    func mutation<Args: Encodable>(
        path: String,
        args: Args,
        authToken: String? = nil
    ) async throws {
        try await callVoid(endpointPath: "api/mutation", path: path, args: args, authToken: authToken)
    }

    private func call<Args: Encodable, Value: Decodable>(
        endpointPath: String,
        path: String,
        args: Args,
        authToken: String?,
        as type: Value.Type,
        decode: ((Data) async throws -> ConvexFunctionResponse<Value>)? = nil
    ) async throws -> Value {
        let endpoint = deploymentURL.appending(path: endpointPath)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("swift-sashasgym", forHTTPHeaderField: "Convex-Client")
        if let authToken {
            request.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(
            ConvexFunctionRequest(path: path, format: "convex_encoded_json", args: [args])
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        let httpResponse = response as? HTTPURLResponse
        if path == "coach:chat" {
            print("[CoachNetwork] HTTP \(httpResponse?.statusCode ?? -1), content-type: \(httpResponse?.value(forHTTPHeaderField: "Content-Type") ?? "missing"), bytes: \(data.count)")
        }
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) || httpResponse.statusCode == 560 else {
            throw ConvexClientError.transport(
                statusCode: (response as? HTTPURLResponse)?.statusCode,
                body: String(data: data, encoding: .utf8)
            )
        }

        let functionResponse: ConvexFunctionResponse<Value>
        do {
            if let decode {
                functionResponse = try await decode(data)
            } else {
                functionResponse = try JSONDecoder().decode(ConvexFunctionResponse<Value>.self, from: data)
            }
        } catch {
            if path == "coach:chat" {
                print("[CoachNetwork] Decode failed: \(Self.decodingDiagnostic(error))")
                print("[CoachNetwork] Response JSON shape: \(Self.jsonShape(data))")
            }
            throw error
        }
        guard functionResponse.status == "success", let value = functionResponse.value else {
            throw ConvexClientError.query(functionResponse.errorMessage ?? "Convex function failed")
        }

        return value
    }

    private static func decodingDiagnostic(_ error: Error) -> String {
        switch error {
        case DecodingError.typeMismatch(let type, let context):
            return "type mismatch for \(type) at \(codingPath(context.codingPath)): \(context.debugDescription)"
        case DecodingError.valueNotFound(let type, let context):
            return "missing value \(type) at \(codingPath(context.codingPath)): \(context.debugDescription)"
        case DecodingError.keyNotFound(let key, let context):
            return "missing key \(key.stringValue) at \(codingPath(context.codingPath)): \(context.debugDescription)"
        case DecodingError.dataCorrupted(let context):
            return "corrupt data at \(codingPath(context.codingPath)): \(context.debugDescription)"
        default:
            return String(describing: error)
        }
    }

    private static func codingPath(_ path: [CodingKey]) -> String {
        let value = path.map(\.stringValue).joined(separator: ".")
        return value.isEmpty ? "<root>" : value
    }

    /// Logs response structure without exposing chat text, fitness data, or other field values.
    private static func jsonShape(_ data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return "<non-JSON response>" }

        func shape(_ value: Any, depth: Int = 0) -> String {
            guard depth < 5 else { return "<nested>" }
            if let dictionary = value as? [String: Any] {
                let fields = dictionary.keys.sorted().prefix(20).map { key in
                    "\(key): \(dictionary[key].map { shape($0, depth: depth + 1) } ?? "missing")"
                }
                return "{\(fields.joined(separator: ", "))}"
            }
            if let array = value as? [Any] {
                let first = array.first.map { shape($0, depth: depth + 1) } ?? ""
                let firstDescription = first.isEmpty ? "" : ", first: \(first)"
                return "[count: \(array.count)\(firstDescription)]"
            }
            if value is NSNull { return "null" }
            if value is String { return "string" }
            if value is NSNumber { return "number" }
            return String(describing: type(of: value))
        }

        return shape(object)
    }

    private func callVoid<Args: Encodable>(
        endpointPath: String,
        path: String,
        args: Args,
        authToken: String?
    ) async throws {
        let endpoint = deploymentURL.appending(path: endpointPath)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("swift-sashasgym", forHTTPHeaderField: "Convex-Client")
        if let authToken {
            request.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(
            ConvexFunctionRequest(path: path, format: "convex_encoded_json", args: [args])
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) || httpResponse.statusCode == 560 else {
            throw ConvexClientError.transport(
                statusCode: (response as? HTTPURLResponse)?.statusCode,
                body: String(data: data, encoding: .utf8)
            )
        }

        let functionResponse = try JSONDecoder().decode(ConvexFunctionStatusResponse.self, from: data)
        guard functionResponse.status == "success" else {
            throw ConvexClientError.query(functionResponse.errorMessage ?? "Convex function failed")
        }
    }

    private func callOptional<Args: Encodable, Value: Decodable>(
        endpointPath: String,
        path: String,
        args: Args,
        authToken: String?,
        as type: Value.Type
    ) async throws -> Value? {
        let endpoint = deploymentURL.appending(path: endpointPath)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("swift-sashasgym", forHTTPHeaderField: "Convex-Client")
        if let authToken {
            request.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(
            ConvexFunctionRequest(path: path, format: "convex_encoded_json", args: [args])
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) || httpResponse.statusCode == 560 else {
            throw ConvexClientError.transport(
                statusCode: (response as? HTTPURLResponse)?.statusCode,
                body: String(data: data, encoding: .utf8)
            )
        }

        let functionResponse = try JSONDecoder().decode(ConvexFunctionResponse<Value>.self, from: data)
        guard functionResponse.status == "success" else {
            throw ConvexClientError.query(functionResponse.errorMessage ?? "Convex function failed")
        }

        return functionResponse.value
    }
}

struct ConvexFunctionRequest<Args: Encodable>: Encodable {
    let path: String
    let format: String
    let args: [Args]
}

nonisolated struct ConvexEmptyArgs: Encodable {}

nonisolated struct ConvexLimitArgs: Encodable {
    let limit: Int
}

nonisolated struct ConvexActivityFeedArgs: Encodable {
    let limit: Int
    let timeZone: String
}

nonisolated struct ConvexCalendarSummaryArgs: Encodable {
    let days: Int
    let timeZone: String
}

nonisolated struct ConvexMuscleUsageSummaryArgs: Encodable {
    let weekAnchor: Double?
    let timeZone: String?

    init(weekAnchor: Date? = nil, timeZone: String? = TimeZone.current.identifier) {
        self.weekAnchor = weekAnchor.map { $0.timeIntervalSince1970 * 1_000 }
        self.timeZone = timeZone
    }

    private enum CodingKeys: String, CodingKey {
        case weekAnchor
        case timeZone
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // Convex optional validators reject explicit nulls — omit unset fields.
        if let weekAnchor {
            try container.encode(weekAnchor, forKey: .weekAnchor)
        }
        if let timeZone {
            try container.encode(timeZone, forKey: .timeZone)
        }
    }
}

struct ConvexEmailArgs: Encodable {
    let email: String
}

struct ConvexSignInArgs: Encodable {
    let provider: String?
    let params: [String: String]?
    let verifier: String?
}

struct ConvexRefreshTokenArgs: Encodable {
    let refreshToken: String
}

nonisolated struct ConvexFunctionResponse<Value: Decodable>: Decodable {
    let status: String
    let value: Value?
    let errorMessage: String?
}

extension ConvexFunctionResponse: Sendable where Value: Sendable {}

struct ConvexFunctionStatusResponse: Decodable {
    let status: String
    let errorMessage: String?
}

enum ConvexClientError: LocalizedError {
    case transport(statusCode: Int?, body: String?)
    case query(String)

    var errorDescription: String? {
        switch self {
        case .transport(let statusCode, let body):
            ConvexRequestErrorPolicy.userMessage(statusCode: statusCode, message: body)
        case .query(let message):
            ConvexRequestErrorPolicy.userMessage(statusCode: nil, message: message)
        }
    }

    var statusCode: Int? {
        if case let .transport(statusCode, _) = self {
            return statusCode
        }
        return nil
    }

    var diagnosticMessage: String? {
        switch self {
        case .transport(_, let body): body
        case .query(let message): message
        }
    }

    static func isTransient(_ error: Error) -> Bool {
        if let convexError = error as? ConvexClientError {
            return ConvexRequestErrorPolicy.isTransient(
                statusCode: convexError.statusCode,
                message: convexError.diagnosticMessage
            )
        }

        if let urlError = error as? URLError {
            return ConvexRequestErrorPolicy.isTransient(statusCode: nil, message: urlError.localizedDescription)
        }

        return ConvexRequestErrorPolicy.isTransient(statusCode: nil, message: error.localizedDescription)
    }
}

private extension Error {
    var convexHTTPStatusCode: Int? {
        (self as? ConvexClientError)?.statusCode
    }

    var convexDiagnosticMessage: String? {
        if let convexError = self as? ConvexClientError {
            return convexError.diagnosticMessage
        }

        if let urlError = self as? URLError {
            return urlError.localizedDescription
        }

        return localizedDescription
    }
}

@MainActor
final class ConvexAuthOAuthClient: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var fallbackWindow: ASPresentationAnchor?

    func authenticate(redirectURL: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            self.session?.cancel()

            var didResume = false
            let finish: (Result<URL, Error>) -> Void = { [weak self] result in
                guard !didResume else {
                    return
                }

                didResume = true
                self?.session = nil

                switch result {
                case .success(let url):
                    continuation.resume(returning: url)
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            let session = ASWebAuthenticationSession(
                url: redirectURL,
                callbackURLScheme: callbackScheme
            ) { callbackURL, error in
                if let callbackURL {
                    finish(.success(callbackURL))
                } else {
                    finish(.failure(error ?? AuthError.message("The sign-in browser closed before completing.")))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session

            if !session.start() {
                finish(.failure(AuthError.message("Could not start the sign-in browser.")))
            }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            if let keyWindow = windowScenes.flatMap(\.windows).first(where: { $0.isKeyWindow }) {
                return keyWindow
            }
            if let windowScene = windowScenes.first {
                return ASPresentationAnchor(windowScene: windowScene)
            }
            guard let windowScene = windowScenes.first else {
                preconditionFailure("A window scene is required to present sign-in.")
            }
            return ASPresentationAnchor(windowScene: windowScene)
        }
    }
}
