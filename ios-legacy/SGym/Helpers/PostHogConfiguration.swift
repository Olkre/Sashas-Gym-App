import Foundation
import PostHog

enum PostHogConfiguration {
    static func start() {
        guard let projectToken = value(for: "POSTHOG_PROJECT_TOKEN") else {
            reportMissingConfiguration("POSTHOG_PROJECT_TOKEN")
            return
        }

        guard let host = value(for: "POSTHOG_HOST") else {
            reportMissingConfiguration("POSTHOG_HOST")
            return
        }

        let config = PostHogConfig(projectToken: projectToken, host: host)
        // Keep analytics limited to the explicit events captured by the app.
        // Automatic error capture can include diagnostic context users did not
        // choose to send through those events.
        config.errorTrackingConfig.autoCapture = false
        config.logs.serviceName = "sgym-ios"
        #if DEBUG
        config.logs.environment = "debug"
        #else
        config.logs.environment = "release"
        #endif
        PostHogSDK.shared.setup(config)
    }

    private static func value(for key: String) -> String? {
        let value = ProcessInfo.processInfo.environment[key]
            ?? Bundle.main.object(forInfoDictionaryKey: key) as? String

        guard let value, !value.isEmpty, !value.contains("$(") else {
            return nil
        }

        return value
    }

    private static func reportMissingConfiguration(_ key: String) {
        #if DEBUG
        print("PostHog is not configured. Set the \(key) build setting to enable analytics.")
        #endif
    }
}

enum PostHogExportLogger {
    static func info(_ message: String, attributes: [String: Any] = [:]) {
        PostHogSDK.shared.logger?.info(message, attributes: attributes)
    }
}
