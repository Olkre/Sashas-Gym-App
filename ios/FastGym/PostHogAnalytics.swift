import Foundation
import PostHog

enum AnalyticsEvent: String, CaseIterable {
    case userSignedIn = "user_signed_in"
    case workoutStarted = "workout_started"
    case workoutFinished = "workout_finished"
    case sharedSessionJoined = "shared_session_joined"
    case setLogged = "set_logged"
    case formReviewRun = "form_review_run"
    case setSuggestionAccepted = "set_suggestion_accepted"
    case restTimerStarted = "rest_timer_started"
    case restTimerExpired = "rest_timer_expired"
}

protocol AnalyticsSink: AnyObject {
    func identify(userId: String)
    func reset()
    func capture(event: String, properties: [String: Any]?)
}

final class PostHogAnalyticsSink: AnalyticsSink {
    var isConfigured = false

    func identify(userId: String) {
        guard isConfigured else { return }
        PostHogSDK.shared.identify(userId)
    }

    func reset() {
        guard isConfigured else { return }
        PostHogSDK.shared.reset()
    }

    func capture(event: String, properties: [String: Any]?) {
        guard isConfigured else { return }
        PostHogSDK.shared.capture(event, properties: properties)
    }
}

enum PostHogConfiguration {
    private static let placeholderToken = "phc_your_project_token"

    struct ConfigValues: Equatable {
        let projectToken: String
        let host: String
    }

    @discardableResult
    static func start(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary
    ) -> Bool {
        guard let values = resolveConfig(environment: environment, infoDictionary: infoDictionary) else {
            return false
        }

        let config = PostHogConfig(projectToken: values.projectToken, host: values.host)
        // Identify only by Convex user ID with no email, name, or automatic error/UI capture.
        config.personProfiles = .identifiedOnly
        config.errorTrackingConfig.autoCapture = false
        config.captureScreenViews = false
        config.captureElementInteractions = false
        config.sessionReplay = false
        config.logs.serviceName = "sgym-ios"
        #if DEBUG
        config.logs.environment = "debug"
        #else
        config.logs.environment = "release"
        #endif
        PostHogSDK.shared.setup(config)
        (Analytics.sink as? PostHogAnalyticsSink)?.isConfigured = true
        return true
    }

    static func resolveConfig(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary
    ) -> ConfigValues? {
        guard let projectToken = value(for: "POSTHOG_PROJECT_TOKEN", environment: environment, infoDictionary: infoDictionary),
              projectToken != placeholderToken else {
            reportMissingConfiguration("POSTHOG_PROJECT_TOKEN")
            return nil
        }

        guard let host = value(for: "POSTHOG_HOST", environment: environment, infoDictionary: infoDictionary) else {
            reportMissingConfiguration("POSTHOG_HOST")
            return nil
        }

        return ConfigValues(projectToken: projectToken, host: host)
    }

    private static func value(
        for key: String,
        environment: [String: String],
        infoDictionary: [String: Any]?
    ) -> String? {
        if let envValue = cleanValue(environment[key]) {
            return envValue
        }
        return cleanValue(infoDictionary?[key] as? String)
    }

    private static func cleanValue(_ raw: String?) -> String? {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty, !trimmed.contains("$(") else {
            return nil
        }
        return trimmed
    }

    private static func reportMissingConfiguration(_ key: String) {
        #if DEBUG
        print("PostHog is not configured. Set \(key) in the scheme environment or build settings to enable analytics.")
        #endif
    }
}

enum Analytics {
    static var sink: AnalyticsSink = PostHogAnalyticsSink()
    private static var identifiedUserId: String?

    /// Identifies the member strictly by their Convex user ID (no email, name, or other PII).
    static func identify(userId: String?) {
        let cleanId = userId?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cleanId, !cleanId.isEmpty, identifiedUserId != cleanId else { return }
        identifiedUserId = cleanId
        sink.identify(userId: cleanId)
    }

    static func reset() {
        identifiedUserId = nil
        sink.reset()
    }

    static func track(_ event: AnalyticsEvent, properties: [String: Any] = [:]) {
        sink.capture(event: event.rawValue, properties: properties.isEmpty ? nil : properties)
    }

    static func resetStateForTesting() {
        identifiedUserId = nil
    }
}
