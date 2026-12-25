import XCTest
@testable import FastGym

private final class RecordingAnalyticsSink: AnalyticsSink {
    var identifiedUserIds: [String] = []
    var resetCount = 0
    var events: [(name: String, properties: [String: Any]?)] = []

    func identify(userId: String) {
        identifiedUserIds.append(userId)
    }

    func reset() {
        resetCount += 1
    }

    func capture(event: String, properties: [String: Any]?) {
        events.append((event, properties))
    }
}

final class PostHogAnalyticsTests: XCTestCase {
    func testConfigResolutionIgnoresMissingPlaceholdersAndUnexpandedVars() {
        XCTAssertNil(PostHogConfiguration.resolveConfig(environment: [:], infoDictionary: [:]))
        XCTAssertNil(PostHogConfiguration.resolveConfig(
            environment: ["POSTHOG_PROJECT_TOKEN": "", "POSTHOG_HOST": "https://us.i.posthog.com"],
            infoDictionary: [:]
        ))
        XCTAssertNil(PostHogConfiguration.resolveConfig(
            environment: ["POSTHOG_PROJECT_TOKEN": "phc_your_project_token", "POSTHOG_HOST": "https://us.i.posthog.com"],
            infoDictionary: [:]
        ))
        XCTAssertNil(PostHogConfiguration.resolveConfig(
            environment: [:],
            infoDictionary: ["POSTHOG_PROJECT_TOKEN": "$(POSTHOG_PROJECT_TOKEN)", "POSTHOG_HOST": "$(POSTHOG_HOST)"]
        ))
        XCTAssertFalse(PostHogConfiguration.start(environment: [:], infoDictionary: [:]))
        XCTAssertFalse(PostHogConfiguration.start(
            environment: ["POSTHOG_PROJECT_TOKEN": "phc_your_project_token", "POSTHOG_HOST": "https://us.i.posthog.com"],
            infoDictionary: [:]
        ))

        let resolved = PostHogConfiguration.resolveConfig(
            environment: ["POSTHOG_PROJECT_TOKEN": "phc_test_123", "POSTHOG_HOST": "https://us.i.posthog.com"],
            infoDictionary: [:]
        )
        XCTAssertEqual(resolved, PostHogConfiguration.ConfigValues(
            projectToken: "phc_test_123",
            host: "https://us.i.posthog.com"
        ))
    }

    func testUnconfiguredPostHogSinkNoOpsCleanly() {
        let sink = PostHogAnalyticsSink()
        XCTAssertFalse(sink.isConfigured)
        let previous = Analytics.sink
        Analytics.sink = sink
        Analytics.resetStateForTesting()
        defer {
            Analytics.sink = previous
            Analytics.resetStateForTesting()
        }

        Analytics.identify(userId: "user_123")
        Analytics.track(.workoutStarted, properties: ["source": "manual"])
        Analytics.reset()
        XCTAssertFalse(sink.isConfigured)
    }

    func testIdentifyUsesConvexUserIdOnlyAndDeduplicates() {
        let sink = RecordingAnalyticsSink()
        let previous = Analytics.sink
        Analytics.sink = sink
        Analytics.resetStateForTesting()
        defer {
            Analytics.sink = previous
            Analytics.resetStateForTesting()
        }

        Analytics.identify(userId: "   ")
        Analytics.identify(userId: "user_123")
        Analytics.identify(userId: "user_123")
        Analytics.reset()
        Analytics.identify(userId: "user_123")

        XCTAssertEqual(sink.identifiedUserIds, ["user_123", "user_123"])
        XCTAssertEqual(sink.resetCount, 1)
    }

    func testEventNamesUseConsistentSnakeCase() {
        let sink = RecordingAnalyticsSink()
        let previous = Analytics.sink
        Analytics.sink = sink
        Analytics.resetStateForTesting()
        defer {
            Analytics.sink = previous
            Analytics.resetStateForTesting()
        }

        Analytics.track(.userSignedIn, properties: ["method": "email"])
        Analytics.track(.workoutStarted, properties: ["source": "manual"])
        Analytics.track(.workoutFinished, properties: ["exercise_count": 3, "set_count": 10])
        Analytics.track(.sharedSessionJoined, properties: ["role": "initiator"])
        Analytics.track(.setLogged, properties: ["kind": "strength"])
        Analytics.track(.formReviewRun, properties: ["model": "test-model"])
        Analytics.track(.setSuggestionAccepted, properties: ["source": "history", "kind": "strength", "edited": false])
        Analytics.track(.restTimerStarted, properties: ["duration_seconds": 180, "expires_at_ms": 1_700_000_000_000])
        Analytics.track(.restTimerExpired, properties: ["duration_seconds": 180])

        XCTAssertEqual(sink.events.map(\.name), [
            "user_signed_in",
            "workout_started",
            "workout_finished",
            "shared_session_joined",
            "set_logged",
            "form_review_run",
            "set_suggestion_accepted",
            "rest_timer_started",
            "rest_timer_expired",
        ])
    }
}
