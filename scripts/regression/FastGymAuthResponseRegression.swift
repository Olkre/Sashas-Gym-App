import Foundation

// Run from the repository root:
// swiftc ios/FastGym/Account.swift ios/FastGym/ConvexClient.swift scripts/regression/FastGymAuthResponseRegression.swift -o /tmp/FastGymAuthResponseRegression && /tmp/FastGymAuthResponseRegression
private final class AuthResponseProtocol: URLProtocol {
    static var status = 401
    static var body = ""
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
struct FastGymAuthResponseRegression {
    static func main() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AuthResponseProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://auth-regression.invalid")!, configuration: configuration)
        client.token = "rejected-token"
        var failures = 0
        let fixtures: [(Int, String, Bool)] = [
            (401, #"{"code":"Unauthenticated","message":"Could not verify OIDC token claim. Check that the token signature is valid and the token hasn't expired."}"#, true),
            (400, #"{"code":"Unauthenticated","message":"Could not verify OIDC token claim"}"#, true),
            (400, #"{"code":"BadRequest","message":"Invalid arguments"}"#, false),
            (403, #"{"code":"Forbidden","message":"You do not own this workout"}"#, false),
            (560, #"{"status":"error","errorMessage":"Not authenticated"}"#, true),
            (200, #"{"status":"error","errorMessage":"Unauthorized"}"#, true),
            (560, #"{"status":"error","errorMessage":"Unauthenticated: Could not verify OIDC token claim"}"#, true),
            (500, #"{"code":"InternalServerError","message":"Service unavailable"}"#, false),
            (401, "Unauthorized", true),
        ]
        for (status, body, shouldRefresh) in fixtures {
            AuthResponseProtocol.status = status
            AuthResponseProtocol.body = body
            do {
                let _: String = try await client.query("home:calendarSummary", args: ["days": 365])
                print("FAIL: HTTP \(status) unexpectedly succeeded")
                failures += 1
            } catch {
                if (error is AuthExpired) != shouldRefresh {
                    print("FAIL: HTTP \(status): expected refresh=\(shouldRefresh), got \(type(of: error)): \(error.localizedDescription)")
                    failures += 1
                }
            }
        }
        // A normal response must still decode after a rejected request.
        AuthResponseProtocol.status = 200
        AuthResponseProtocol.body = #"{"status":"success","value":"training loaded"}"#
        let value: String = try await client.query("home:calendarSummary")
        guard value == "training loaded", failures == 0 else { exit(1) }
        print("FastGym auth response regression passed (9 failure formats + success).")
    }
}
