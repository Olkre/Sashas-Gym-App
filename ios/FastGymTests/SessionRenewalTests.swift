import XCTest
@testable import FastGym

/// Which renewal failures sign the user out, and when the session renews ahead of expiry.
/// Nothing here signs in or touches the saved session.
final class SessionRenewalTests: XCTestCase {
    private func jwt(expiresIn seconds: TimeInterval, now: Date = Date()) -> String {
        let payload = try! JSONSerialization.data(withJSONObject: ["exp": Int(now.addingTimeInterval(seconds).timeIntervalSince1970)])
        let encoded = payload.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "header.\(encoded).signature"
    }

    func testRenewalIsDueOnlyInsideTheWindow() {
        let now = Date()
        XCTAssertFalse(SessionRenewal.isDueForRenewal(jwt: jwt(expiresIn: 3000, now: now), now: now))
        XCTAssertTrue(SessionRenewal.isDueForRenewal(jwt: jwt(expiresIn: 9 * 60, now: now), now: now))
        XCTAssertTrue(SessionRenewal.isDueForRenewal(jwt: jwt(expiresIn: -30, now: now), now: now))
        XCTAssertTrue(SessionRenewal.isDueForRenewal(jwt: "not-a-token", now: now), "An unreadable token is renewed rather than trusted")
    }

    func testOnlyAnExplicitRefreshTokenRefusalSignsOut() {
        let refused = ConvexError(message: "Invalid refresh token", isRejected: true)
        XCTAssertTrue((SessionRenewal.refreshFailure(refused) as? ConvexError)?.isRejected == true)
        XCTAssertTrue(SessionRenewal.refreshFailure(AuthExpired(message: "Expired refresh token")) is AuthExpired)

        for transient: Error in [
            ConvexError(message: "[Request ID: 1] Server Error", isRejected: true),
            ConvexError(message: "Could not load refresh token", isRejected: true),
            AuthExpired(message: "Unauthorized"),
            ConvexError(message: "The server returned an unreadable response (HTTP 502)."),
            ConvexError(message: "This version of SGym couldn’t read the server’s response.", isUnsupported: true),
        ] {
            let result = SessionRenewal.refreshFailure(transient) as? ConvexError
            XCTAssertEqual(result?.isNetwork, true, "\(transient) says nothing about the refresh token")
            XCTAssertEqual(result?.isRejected, false)
        }
    }

    func testNetworkAndCancellationPassThrough() {
        let offline = ConvexError(message: "The network request failed.", isNetwork: true)
        XCTAssertEqual((SessionRenewal.refreshFailure(offline) as? ConvexError)?.message, offline.message)
        XCTAssertTrue(SessionRenewal.refreshFailure(CancellationError()) is CancellationError)
    }

    func testBackoffGrowsAndResets() {
        var backoff = SessionRenewalBackoff()
        let now = Date()
        XCTAssertEqual(backoff.remaining(now: now), 0)
        backoff.recordFailure(now: now)
        XCTAssertEqual(backoff.remaining(now: now), 5, accuracy: 0.001)
        backoff.recordFailure(now: now)
        XCTAssertEqual(backoff.remaining(now: now), 10, accuracy: 0.001)
        for _ in 0..<20 { backoff.recordFailure(now: now) }
        XCTAssertEqual(backoff.remaining(now: now), SessionRenewalBackoff.maxDelay, accuracy: 0.001)
        XCTAssertEqual(backoff.remaining(now: now.addingTimeInterval(500)), 0)
        backoff.reset()
        XCTAssertEqual(backoff.failures, 0)
        XCTAssertEqual(backoff.remaining(now: now), 0)
    }

    func testRefreshRequestFailuresAreClassifiedByTheClient() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RenewalURLProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://fastgym-renewal.invalid")!, configuration: config)

        RenewalURLProtocol.answer = (560, #"{"status":"error","errorMessage":"[Request ID: 9] Server Error"}"#)
        do {
            let _: SignInResponse = try await api.action("auth:signIn", args: ["refreshToken": "r"])
            XCTFail("A server error is not a session")
        } catch let error as ConvexError {
            XCTAssertTrue(error.isNetwork, "A server error during renewal must keep the session")
        } catch {
            XCTFail("Unexpected \(error)")
        }

        RenewalURLProtocol.answer = (560, #"{"status":"error","errorMessage":"Invalid refresh token"}"#)
        do {
            let _: SignInResponse = try await api.action("auth:signIn", args: ["refreshToken": "r"])
            XCTFail("A refused token is not a session")
        } catch let error as ConvexError {
            XCTAssertTrue(error.isRejected)
            XCTAssertFalse(error.isNetwork)
        } catch {
            XCTFail("Unexpected \(error)")
        }

        RenewalURLProtocol.answer = (560, #"{"status":"error","errorMessage":"Something broke"}"#)
        do {
            let _: SignInResponse = try await api.action("sessions:other", args: ["refreshToken": "r"])
            XCTFail("Not a renewal")
        } catch let error as ConvexError {
            XCTAssertTrue(error.isRejected, "Only the sign-in action is reclassified")
        } catch {
            XCTFail("Unexpected \(error)")
        }
    }
}

private final class RenewalURLProtocol: URLProtocol {
    nonisolated(unsafe) static var answer: (Int, String) = (200, "{}")
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fastgym-renewal.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: Self.answer.0, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.answer.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
