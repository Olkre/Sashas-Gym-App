import Foundation

/// When to renew the session ahead of expiry, and which renewal failures end it.
/// Pure, so the sign-out decision can be tested without a server.
enum SessionRenewal {
    /// Renew this long before the access token expires, so no request meets an expired token.
    static let renewAheadWindow: TimeInterval = 10 * 60

    static func expiry(ofJWT jwt: String) -> Date? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload.append("=") }
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let exp = (claims["exp"] as? Double) ?? (claims["exp"] as? Int).map(Double.init)
        return exp.map { Date(timeIntervalSince1970: $0) }
    }

    /// An unreadable token counts as due: the next request would renew it anyway.
    static func isDueForRenewal(jwt: String, now: Date = Date()) -> Bool {
        guard let expiry = expiry(ofJWT: jwt) else { return true }
        return expiry.timeIntervalSince(now) < renewAheadWindow
    }

    /// Text the server uses when it refuses the refresh token itself.
    static func isRefusalMessage(_ message: String) -> Bool {
        let normalized = message.lowercased()
        return ["invalid refresh token", "expired refresh token", "can't parse refresh token"]
            .contains { normalized.contains($0) }
    }

    /// What a failed refresh request means. Only a refused refresh token ends the session; a server
    /// error, an overload, a gateway page or an unreadable answer says nothing about the token,
    /// which stays valid and is tried again.
    static func refreshFailure(_ error: Error) -> Error {
        if let expired = error as? AuthExpired {
            return isRefusalMessage(expired.message) ? error : transient
        }
        if let convex = error as? ConvexError, !convex.isNetwork {
            return convex.isRejected && isRefusalMessage(convex.message) ? error : transient
        }
        return error
    }

    private static var transient: ConvexError {
        ConvexError(message: "SGym couldn't renew your session. Trying again shortly.", isNetwork: true)
    }
}

/// Spaces out proactive renewals after a failure. Failures against the server are retried with a
/// growing pause; the first try after a success is immediate.
struct SessionRenewalBackoff: Equatable {
    static let baseDelay: TimeInterval = 5
    static let maxDelay: TimeInterval = 120

    private(set) var failures = 0
    private(set) var retryAt: Date?

    static func delay(afterFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        return min(maxDelay, baseDelay * pow(2, Double(min(failures - 1, 10))))
    }

    mutating func recordFailure(now: Date = Date()) {
        failures += 1
        retryAt = now.addingTimeInterval(Self.delay(afterFailures: failures))
    }

    mutating func reset() {
        failures = 0
        retryAt = nil
    }

    func remaining(now: Date = Date()) -> TimeInterval {
        guard let retryAt else { return 0 }
        return max(0, retryAt.timeIntervalSince(now))
    }
}
