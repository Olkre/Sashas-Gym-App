import Foundation

@main
struct UniversalLinkRegression {
    static func main() {
        var failures = 0

        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard !condition() else { return }
            failures += 1
            print("FAIL: \(message)")
        }

        func destination(_ string: String) -> UniversalLinkDestination? {
            guard let url = URL(string: string) else {
                failures += 1
                print("FAIL: could not parse \(string)")
                return nil
            }
            return UniversalLink.destination(for: url)
        }

        expect(destination("https://sgym.fyi/") == .home, "the site root opens the app normally")
        expect(destination("https://sgym.fyi") == .home, "a host-only link opens the app normally")
        expect(destination("https://sgym.fyi/dashboard") == .dashboard, "dashboard links open the native dashboard")
        expect(destination("https://sgym.fyi/app/dashboard") == .dashboard, "web-app dashboard links open the native dashboard")
        expect(destination("https://sgym.fyi/exercises") == .exercises, "exercise-library links open the native library")
        expect(destination("https://sgym.fyi/app/exercises/abc") == .exercises, "web exercise links open the native library")
        expect(destination("https://SGYM.fyi/unknown") == .home, "unknown website paths fall back to app home")
        expect(destination("https://sgym.fyi/exercises/bench") == .exercises, "exercise links with a detail path open the native library")
        expect(destination("https://sgym.fyi/sessions") == .home, "a session path without an id opens the app normally")
        expect(destination("https://sgym.fyi/sessions/") == .home, "a trailing slash without an id opens the app normally")
        expect(destination("https://sgym.fyi/sessions/abc/extra") == .home, "extra path segments are not a session id")
        expect(
            destination("https://sgym.fyi/sessions/jd7abc?from=web") == .session(id: "jd7abc"),
            "session links match the website /sessions/:id route and ignore the query"
        )
        expect(
            destination("https://sgym.fyi/sessions/jd7abc/") == .session(id: "jd7abc"),
            "a trailing slash still identifies the session"
        )
        expect(
            destination("https://sgym.fyi/planned-workouts/plan123") == .plannedWorkout(id: "plan123"),
            "planned workout links use /planned-workouts/:id"
        )
        expect(destination("https://sgym.fyi/planned-workouts/") == .home, "a plan path without an id opens the app normally")
        expect(destination("https://sgym.fyi/sessions/%20") == .home, "a blank session id opens the app normally")
        expect(destination("https://sgym.fyi/sessions/..") == .home, "parent-directory segments are not ids")
        expect(destination("sgymapp://auth") == nil, "the OAuth callback is not a universal link")
        expect(destination("https://example.com/sessions/jd7abc") == nil, "other hosts are ignored")
        expect(destination("http://sgym.fyi/sessions/jd7abc") == nil, "universal links are https only")

        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let associationURL = root.appendingPathComponent("web/public/.well-known/apple-app-site-association")
        guard let associationData = try? Data(contentsOf: associationURL),
              let association = try? JSONSerialization.jsonObject(with: associationData) as? [String: Any],
              let applinks = association["applinks"] as? [String: Any],
              let details = applinks["details"] as? [[String: Any]],
              let components = details.first?["components"] as? [[String: Any]] else {
            print("FAIL: could not read the association file")
            exit(1)
        }
        let paths = Set(components.compactMap { $0["/"] as? String })
        expect(!paths.contains("/"), "the marketing site root remains browser-first")
        expect(paths.contains("/dashboard"), "the association file claims the dashboard route")
        expect(paths.contains("/app/dashboard"), "the association file claims the web dashboard route")
        expect(paths.contains("/exercises"), "the association file claims the exercise library route")
        expect(paths.contains("/app/exercises"), "the association file claims the web exercise library route")
        expect(paths.contains("/sessions/*"), "the association file claims session links")
        expect(paths.contains("/planned-workouts/*"), "the association file claims planned workout links")

        let headersURL = root.appendingPathComponent("web/public/_headers")
        let headers = (try? String(contentsOf: headersURL, encoding: .utf8)) ?? ""
        expect(headers.contains("/.well-known/apple-app-site-association"), "the association path has a header rule")
        expect(headers.contains("Content-Type: application/json"), "the association file is served as JSON")

        let entitlementsURL = root.appendingPathComponent("ios-legacy/SGym/SGym.entitlements")
        let entitlements = (try? String(contentsOf: entitlementsURL, encoding: .utf8)) ?? ""
        expect(entitlements.contains("applinks:sgym.fyi"), "the app claims the sgym.fyi associated domain")

        let appURL = root.appendingPathComponent("ios-legacy/SGym/SGymApp.swift")
        let app = (try? String(contentsOf: appURL, encoding: .utf8)) ?? ""
        expect(app.contains("onOpenURL"), "the app receives universal links with onOpenURL")
        expect(app.contains("NSUserActivityTypeBrowsingWeb"), "the app receives browsing-web user activities")

        guard failures == 0 else { exit(1) }
        print("Universal link regression passed.")
    }
}
