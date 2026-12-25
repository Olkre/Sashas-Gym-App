import XCTest
@testable import FastGym

/// The build report sent to Convex: what it contains and when it is skipped.
@MainActor
final class AppVersionReportTests: XCTestCase {
    private let info = AppVersionReport.Info(appVersion: "3.0.1", buildNumber: "46", osVersion: "iOS 19.1")

    override func setUp() async throws { AppVersionReport.nextAttempt = .distantPast }

    private func isolatedDefaults() throws -> (UserDefaults, () -> Void) {
        let suite = "FastGym.appVersionReport.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let previous = AppVersionReport.defaults
        AppVersionReport.defaults = defaults
        return (defaults, {
            AppVersionReport.defaults = previous
            defaults.removePersistentDomain(forName: suite)
        })
    }

    func testArgumentsNameTheClientAndBuild() {
        let args = AppVersionReport.arguments(for: info)
        XCTAssertEqual(args["platform"] as? String, "ios")
        XCTAssertEqual(args["app"] as? String, "fastgym")
        XCTAssertEqual(args["appVersion"] as? String, "3.0.1")
        XCTAssertEqual(args["buildNumber"] as? String, "46")
        XCTAssertEqual(args["osVersion"] as? String, "iOS 19.1")
    }

    func testDueForNewBuildOrAccountAndOtherwiseOncePerDay() {
        let signature = AppVersionReport.signature(account: "user:a", info: info)
        let sent = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(AppVersionReport.isDue(storedSignature: nil, storedAt: nil, signature: signature, now: sent))
        XCTAssertFalse(AppVersionReport.isDue(storedSignature: signature, storedAt: sent, signature: signature, now: sent.addingTimeInterval(3_600)))
        XCTAssertTrue(AppVersionReport.isDue(storedSignature: signature, storedAt: sent, signature: signature, now: sent.addingTimeInterval(AppVersionReport.interval)))
        XCTAssertTrue(AppVersionReport.isDue(storedSignature: signature, storedAt: sent, signature: AppVersionReport.signature(account: "user:b", info: info), now: sent.addingTimeInterval(60)))
        var newer = info
        newer.buildNumber = "47"
        XCTAssertTrue(AppVersionReport.isDue(storedSignature: signature, storedAt: sent, signature: AppVersionReport.signature(account: "user:a", info: newer), now: sent.addingTimeInterval(60)))
        XCTAssertTrue(AppVersionReport.isDue(storedSignature: signature, storedAt: sent, signature: signature, now: sent.addingTimeInterval(-60)))
    }

    func testSignedOutOrVersionlessClientsSendNothing() async throws {
        let (_, cleanup) = try isolatedDefaults()
        defer { cleanup() }
        var calls = 0
        await AppVersionReport.reportIfDue(account: nil, info: info, now: Date(timeIntervalSince1970: 10_000_000)) { _ in calls += 1 }
        var blank = info
        blank.appVersion = ""
        await AppVersionReport.reportIfDue(account: "user:a", info: blank, now: Date(timeIntervalSince1970: 10_000_000)) { _ in calls += 1 }
        XCTAssertEqual(calls, 0)
    }

    func testRemembersASuccessfulReportAndRetriesAFailedOne() async throws {
        let (_, cleanup) = try isolatedDefaults()
        defer { cleanup() }
        struct Offline: Error {}
        var calls = 0
        let start = Date(timeIntervalSince1970: 20_000_000)

        await AppVersionReport.reportIfDue(account: "user:retry", info: info, now: start) { _ in calls += 1; throw Offline() }
        XCTAssertEqual(calls, 1)
        // A failure is not remembered; the next ping after the short pause tries again.
        await AppVersionReport.reportIfDue(account: "user:retry", info: info, now: start.addingTimeInterval(30)) { _ in calls += 1 }
        XCTAssertEqual(calls, 1, "the pause after a failed attempt avoids hammering the server")
        await AppVersionReport.reportIfDue(account: "user:retry", info: info, now: start.addingTimeInterval(200)) { _ in calls += 1 }
        XCTAssertEqual(calls, 2)
        await AppVersionReport.reportIfDue(account: "user:retry", info: info, now: start.addingTimeInterval(600)) { _ in calls += 1 }
        XCTAssertEqual(calls, 2, "an unchanged build is not re-sent inside a day")
        await AppVersionReport.reportIfDue(account: "user:retry", info: info, now: start.addingTimeInterval(AppVersionReport.interval + 600)) { _ in calls += 1 }
        XCTAssertEqual(calls, 3)
    }
}
