import Foundation
import UIKit

private struct AppVersionReportArgs: Encodable {
    let platform = "ios"
    let app = "ios-legacy"
    let appVersion: String
    let buildNumber: String
    let osVersion: String
}

/// Tells Convex which build this install runs, so the owner can see who is on which version.
/// Sends only for a new build, OS or account, or once a day. A failed report retries on the next call.
@MainActor
enum AppVersionReporter {
    /// Matches the server: an unchanged build is re-reported once a day.
    static let interval: TimeInterval = 24 * 60 * 60
    private static let signatureKey = "SGym.appVersionReport.signature"
    private static let sentAtKey = "SGym.appVersionReport.sentAt"
    private static var nextAttempt = Date.distantPast

    static func reportIfDue(userID: String, authToken: String?, client: ConvexClient = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)) async {
        guard let authToken, !authToken.isEmpty, Date() >= nextAttempt else { return }
        let args = AppVersionReportArgs(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            buildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
            osVersion: "iOS \(UIDevice.current.systemVersion)"
        )
        guard !args.appVersion.isEmpty else { return }
        let signature = [userID, args.appVersion, args.buildNumber, args.osVersion].joined(separator: "|")
        let defaults = UserDefaults.standard
        let sentAt = defaults.object(forKey: sentAtKey) as? Date
        let now = Date()
        if defaults.string(forKey: signatureKey) == signature, let sentAt,
           now >= sentAt, now.timeIntervalSince(sentAt) < interval { return }
        nextAttempt = now.addingTimeInterval(120)
        do {
            try await client.mutation(path: "appVersions:report", args: args, authToken: authToken)
            defaults.set(signature, forKey: signatureKey)
            defaults.set(now, forKey: sentAtKey)
        } catch {}
    }
}
