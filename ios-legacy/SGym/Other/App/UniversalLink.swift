import Foundation

/// A destination for an HTTPS link on sgym.fyi.
/// Unmapped paths open the app home; other hosts and schemes are ignored.
enum UniversalLinkDestination: Equatable {
    case home
    case dashboard
    case exercises
    case session(id: String)
    case plannedWorkout(id: String)
}

enum UniversalLink {
    static let host = "sgym.fyi"

    static func destination(for url: URL) -> UniversalLinkDestination? {
        guard url.scheme?.lowercased() == "https" else { return nil }
        guard url.host?.lowercased() == host else { return nil }

        var components = url.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)

        if components.first == "app" {
            components.removeFirst()
        }

        if components.isEmpty {
            return .home
        }

        if components == ["dashboard"] {
            return .dashboard
        }

        if components.first == "exercises" {
            return .exercises
        }

        if components.count == 2, components[0] == "sessions", let id = linkID(components[1]) {
            return .session(id: id)
        }

        if components.count == 2, components[0] == "planned-workouts", let id = linkID(components[1]) {
            return .plannedWorkout(id: id)
        }

        return .home
    }

    /// One path segment. Percent-decoding happens again because `URL.path`
    /// already decodes most sequences, and a leftover `%` should not throw.
    private static func linkID(_ raw: String) -> String? {
        let decoded = raw.removingPercentEncoding ?? raw
        let id = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id != ".", id != "..", !id.contains("/") else { return nil }
        return id
    }
}
