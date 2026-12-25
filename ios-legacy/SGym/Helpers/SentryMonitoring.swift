import Foundation
import Sentry

enum SentryMonitoring {
    private(set) static var isEnabled = false

    static func start() {
        let dsn = ProcessInfo.processInfo.environment["SENTRY_DSN"]
            ?? Bundle.main.object(forInfoDictionaryKey: "SENTRY_DSN") as? String

        guard let dsn,
              dsn.hasPrefix("https://"),
              !dsn.contains("$(") else {
            #if DEBUG
            print("Sentry is not configured. Set the SENTRY_DSN build setting to enable reporting.")
            #endif
            return
        }

        SentrySDK.start { options in
            options.dsn = dsn
            options.environment = {
                #if DEBUG
                "development"
                #else
                "production"
                #endif
            }()
            options.tracesSampleRate = 0.1
            options.enableNetworkTracking = true
            options.sendDefaultPii = false
        }
        isEnabled = true
    }

    static func addSessionSaveBreadcrumb(_ phase: String, data: [String: Any] = [:]) {
        guard isEnabled else { return }
        let breadcrumb = Breadcrumb(level: .info, category: "session.save")
        breadcrumb.message = phase
        for (key, value) in data {
            breadcrumb.setData(value: value, key: key)
        }
        SentrySDK.addBreadcrumb(breadcrumb)
    }

    static func captureSessionSaveFailure(
        _ error: Error,
        phase: String,
        durationSeconds: TimeInterval,
        exerciseCount: Int,
        setCount: Int
    ) {
        guard isEnabled else { return }
        addSessionSaveBreadcrumb(
            "failed",
            data: [
                "phase": phase,
                "duration_seconds": durationSeconds,
                "exercise_count": exerciseCount,
                "set_count": setCount,
                "error_type": String(describing: type(of: error)),
            ]
        )
        SentrySDK.capture(error: error)
    }
}
