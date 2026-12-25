import UIKit

/// Tells Convex which build this install runs, so the owner can see who is on which version.
/// Sends only for a new build, OS or account, or once a day; failures retry on the next ping.
@MainActor
enum AppVersionReport {
    struct Info: Equatable {
        var appVersion: String
        var buildNumber: String
        var osVersion: String
    }

    /// Matches the server: an unchanged build is re-reported once a day.
    static let interval: TimeInterval = 24 * 60 * 60
    /// Replaceable in tests.
    static var defaults: UserDefaults = .standard
    private static let signatureKey = "FastGym.appVersionReport.signature"
    private static let sentAtKey = "FastGym.appVersionReport.sentAt"
    /// Pause after an attempt, so a failing server isn't retried every few seconds. Reset in tests.
    static var nextAttempt = Date.distantPast

    static var current: Info {
        Info(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            buildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
            osVersion: "iOS \(UIDevice.current.systemVersion)"
        )
    }

    nonisolated static func signature(account: String, info: Info) -> String {
        [account, info.appVersion, info.buildNumber, info.osVersion].joined(separator: "|")
    }

    nonisolated static func isDue(storedSignature: String?, storedAt: Date?, signature: String, now: Date) -> Bool {
        guard storedSignature == signature, let storedAt else { return true }
        return now < storedAt || now.timeIntervalSince(storedAt) >= interval
    }

    nonisolated static func arguments(for info: Info) -> [String: Any] {
        ["platform": "ios", "app": "fastgym", "appVersion": info.appVersion, "buildNumber": info.buildNumber, "osVersion": info.osVersion]
    }

    /// Cheap to call often. `send` performs the mutation and throws if it didn't go through.
    static func reportIfDue(
        account: String?,
        info: Info? = nil,
        now: Date = Date(),
        send: ([String: Any]) async throws -> Void
    ) async {
        guard let account, now >= nextAttempt else { return }
        let info = info ?? current
        guard !info.appVersion.isEmpty else { return }
        let key = Self.signature(account: account, info: info)
        let storedAt = defaults.object(forKey: sentAtKey) as? Date
        guard isDue(storedSignature: defaults.string(forKey: signatureKey), storedAt: storedAt, signature: key, now: now) else { return }
        nextAttempt = now.addingTimeInterval(120)
        do {
            try await send(arguments(for: info))
            defaults.set(key, forKey: signatureKey)
            defaults.set(now, forKey: sentAtKey)
        } catch {}
    }
}
