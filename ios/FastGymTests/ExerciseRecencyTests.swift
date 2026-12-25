import XCTest
@testable import FastGym

@MainActor
final class ExerciseRecencyTests: XCTestCase {
    func testLoadsFortyDayWindowBeyondTwentyExercisesAndRefreshesDateOnlyChanges() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ExerciseRecencyProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://recency-tests.invalid")!, configuration: configuration)
        api.token = "test-only-token"
        let store = GymStore(client: api, startsServices: false)
        defer { store.deactivate(); ExerciseRecencyProtocol.handler = nil }
        let now = Date().timeIntervalSince1970 * 1000
        let day = 86_400_000.0
        var dateShift = 0.0
        var fail = false
        var recencyRequests = 0
        ExerciseRecencyProtocol.handler = { path, args in
            guard path == "home:recentExercises" else { return [] }
            recencyRequests += 1
            XCTAssertEqual(args["days"] as? Int, 40)
            XCTAssertNil(args["limit"], "Catalog badges must not use the 20-exercise dashboard cap")
            if fail { throw URLError(.notConnectedToInternet) }
            return (0..<45).map { index in
                ["id": "e-\(index)", "lastUsedAt": now - Double(min(index, 39)) * day + dateShift] as [String: Any]
            }
        }
        await store.reloadCatalog()
        XCTAssertEqual(store.lastUsed.count, 45)
        XCTAssertEqual(store.recent.count, 45)
        let oldDate = try XCTUnwrap(store.lastUsed["e-44"])
        XCTAssertEqual(Recency.label(sinceMilliseconds: oldDate, now: Date(timeIntervalSince1970: now / 1000)), "5wk")
        let version = store.catalogVersion
        dateShift = day
        await store.reloadCatalog()
        XCTAssertEqual(store.lastUsed["e-44"], oldDate + day)
        XCTAssertGreaterThan(store.catalogVersion, version, "A timestamp-only refresh must redraw the date badges")
        let cached = store.lastUsed
        fail = true
        await store.reloadCatalog()
        XCTAssertEqual(store.lastUsed, cached, "A failed refresh must keep existing recency info")
        XCTAssertEqual(recencyRequests, 3)
    }
}

private final class ExerciseRecencyProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((String, [String: Any]) throws -> Any)?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "recency-tests.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            var body = request.httpBody ?? Data()
            if body.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count <= 0 { break }
                    body.append(contentsOf: buffer.prefix(count))
                }
            }
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let value = try Self.handler?(json["path"] as? String ?? "", json["args"] as? [String: Any] ?? [:]) ?? []
            let data = try JSONSerialization.data(withJSONObject: ["status": "success", "value": value])
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
