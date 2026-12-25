import UIKit

/// When the server sends something this build can't read, a newer build usually can.
/// Offers the App Store update, once per launch, and only if one is really available.
@MainActor
enum AppUpdate {
    struct Release: Equatable {
        var version: String
        var url: URL
    }

    static var installedVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    /// Replaceable in tests.
    static var latestRelease: () async -> Release? = fetchLatestRelease
    private static var nextCheck = Date.distantPast

    /// Call wherever unreadable server content is found. Cheap to call repeatedly.
    nonisolated static func unsupportedContentSeen() {
        Task { @MainActor in await offerIfBehind() }
    }

    /// Compares dotted versions number by number, so 3.0.10 is newer than 3.0.9 and 3.1 equals 3.1.0.
    nonisolated static func isBehind(installed: String, release: String) -> Bool {
        func numbers(_ version: String) -> [Int] { version.split(separator: ".").map { Int($0) ?? 0 } }
        let mine = numbers(installed), theirs = numbers(release)
        for index in 0..<max(mine.count, theirs.count) {
            let a = index < mine.count ? mine[index] : 0
            let b = index < theirs.count ? theirs[index] : 0
            if a != b { return a < b }
        }
        return false
    }

    private static func offerIfBehind() async {
        guard Date() >= nextCheck else { return }
        nextCheck = Date().addingTimeInterval(600)
        guard let release = await latestRelease(),
              isBehind(installed: installedVersion, release: release.version) else { return }
        guard var top = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        // Don't stack on another alert; the next unreadable response asks again.
        guard !(top is UIAlertController), !top.isBeingDismissed else {
            nextCheck = Date().addingTimeInterval(15)
            return
        }
        nextCheck = .distantFuture
        let alert = UIAlertController(
            title: AppLanguage.text("Update SGym"),
            message: AppLanguage.text("This version can’t show everything here. Update to the latest version to see it."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: AppLanguage.text("Not now"), style: .cancel))
        let update = UIAlertAction(title: AppLanguage.text("Update"), style: .default) { _ in
            UIApplication.shared.open(release.url)
        }
        alert.addAction(update)
        alert.preferredAction = update
        top.present(alert, animated: true)
    }

    /// The version on sale in this region's App Store.
    private static func fetchLatestRelease() async -> Release? {
        // Unit tests feed the app unreadable responses on purpose.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              let bundle = Bundle.main.bundleIdentifier,
              var components = URLComponents(string: "https://itunes.apple.com/lookup") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "bundleId", value: bundle),
            URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US"),
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = (json["results"] as? [[String: Any]])?.first,
              let version = result["version"] as? String,
              let link = (result["trackViewUrl"] as? String).flatMap(URL.init(string:)) else { return nil }
        return Release(version: version, url: link)
    }
}
