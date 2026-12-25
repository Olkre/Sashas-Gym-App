import XCTest
@testable import FastGym

/// Unsupported-response handling and the remembered sign-in method.
/// Nothing here signs in, signs out or touches the saved session.
final class AppUpdateAndSignInTests: XCTestCase {
    func testVersionComparisonIsNumeric() {
        XCTAssertTrue(AppUpdate.isBehind(installed: "3.0.9", release: "3.0.10"))
        XCTAssertTrue(AppUpdate.isBehind(installed: "3.0.1", release: "3.1"))
        XCTAssertFalse(AppUpdate.isBehind(installed: "3.1", release: "3.1.0"))
        XCTAssertFalse(AppUpdate.isBehind(installed: "3.2.0", release: "3.1.9"))
        XCTAssertFalse(AppUpdate.isBehind(installed: "3.0.1", release: "3.0.1"))
    }

    func testUnreadableSuccessIsReportedAsUnsupported() async throws {
        UnsupportedURLProtocol.body = Data(#"{"status":"success","value":{"shape":"from a newer server"}}"#.utf8)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [UnsupportedURLProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://fastgym-unsupported.invalid")!, configuration: config)
        do {
            let _: CalendarSummary = try await api.query("home:calendarSummary")
            XCTFail("A response this build can't decode must not succeed")
        } catch let error as ConvexError {
            XCTAssertTrue(error.isUnsupported)
            XCTAssertFalse(error.isRejected, "An unreadable answer must not end the session")
        }
    }

    func testLastSignInRemembersMethodAndEmail() throws {
        let suite = "FastGym.lastSignIn.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let previous = LastSignIn.defaults
        LastSignIn.defaults = defaults
        defer {
            LastSignIn.defaults = previous
            defaults.removePersistentDomain(forName: suite)
        }
        XCTAssertNil(LastSignIn.method)
        LastSignIn.record(.email, email: "lifter@example.com")
        XCTAssertEqual(LastSignIn.method, .email)
        XCTAssertEqual(LastSignIn.email, "lifter@example.com")
        // A later Google sign-in becomes the suggestion but keeps the address for the email form.
        LastSignIn.record(.google)
        XCTAssertEqual(LastSignIn.method, .google)
        XCTAssertEqual(LastSignIn.email, "lifter@example.com")
    }
}

private final class UnsupportedURLProtocol: URLProtocol {
    nonisolated(unsafe) static var body = Data()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fastgym-unsupported.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
