import Foundation

/// Destinations reachable via universal link (https://sgym.fyi/...) or
/// custom schemes (fastgym:// or sgymapp://).
public enum FastGymLinkDestination: Equatable, Sendable {
    case home
    case dashboard
    case workout
    case coach
    case exercises
    case exercise(nameOrId: String)
    case session(id: String)
    case plannedWorkout(id: String)
    case user(id: String)
    case policies
    /// Opens the saved gym check-in link (Live Activity, Home Screen quick action).
    case gymCheckIn
}

/// Parses universal links and custom scheme URLs into FastGym navigation destinations.
public enum FastGymLink {
    public static let universalHost = "sgym.fyi"
    public static let supportedSchemes: Set<String> = ["fastgym", "sgymapp"]

    public static func parse(_ url: URL) -> FastGymLinkDestination? {
        if let scheme = url.scheme?.lowercased(), scheme == "https" {
            return parseUniversalLink(url)
        }
        if let scheme = url.scheme?.lowercased(), supportedSchemes.contains(scheme) {
            return parseCustomScheme(url)
        }
        return nil
    }

    private static func parseUniversalLink(_ url: URL) -> FastGymLinkDestination? {
        guard let host = url.host?.lowercased(),
              host == universalHost || host == "www.\(universalHost)" else {
            return nil
        }

        var components = url.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)

        if components.first == "app" {
            components.removeFirst()
        }

        guard let first = components.first else {
            return .home
        }

        switch first {
        case "dashboard":
            return .dashboard
        case "workout", "session-active":
            return .workout
        case "coach", "chat":
            return .coach
        case "policies", "privacy", "terms":
            return .policies
        case "exercises":
            if components.count >= 2, let id = cleanID(components[1]) {
                return .exercise(nameOrId: id)
            }
            return .exercises
        case "sessions":
            if components.count >= 2, let id = cleanID(components[1]) {
                return .session(id: id)
            }
            return .home
        case "planned-workouts", "plans":
            if components.count >= 2, let id = cleanID(components[1]) {
                return .plannedWorkout(id: id)
            }
            return .coach
        case "user", "users", "athletes":
            if components.count >= 2, let id = cleanID(components[1]) {
                return .user(id: id)
            }
            return .home
        default:
            return .home
        }
    }

    private static func parseCustomScheme(_ url: URL) -> FastGymLinkDestination? {
        var parts: [String] = []
        if let host = url.host, !host.isEmpty {
            parts.append(host)
        }
        parts.append(contentsOf: url.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init))

        guard let first = parts.first else {
            return .home
        }

        switch first {
        case "home", "dashboard":
            return .home
        case "workout":
            return .workout
        case "checkin", "check-in":
            return .gymCheckIn
        case "coach", "chat":
            return .coach
        case "policies", "privacy", "terms":
            return .policies
        case "exercises":
            if parts.count >= 2, let id = cleanID(parts[1]) {
                return .exercise(nameOrId: id)
            }
            return .exercises
        case "session", "sessions":
            if parts.count >= 2, let id = cleanID(parts[1]) {
                return .session(id: id)
            }
            return .workout
        case "planned-workouts", "plans":
            if parts.count >= 2, let id = cleanID(parts[1]) {
                return .plannedWorkout(id: id)
            }
            return .coach
        case "user", "users":
            if parts.count >= 2, let id = cleanID(parts[1]) {
                return .user(id: id)
            }
            return .home
        default:
            return .home
        }
    }

    private static func cleanID(_ raw: String) -> String? {
        let decoded = raw.removingPercentEncoding ?? raw
        let id = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id != ".", id != "..", !id.contains("/") else { return nil }
        return id
    }
}

/// Coordinates universal and deep links across launch, reauthentication, and active presentation.
@MainActor
public final class FastGymLinkCenter {
    public static let shared = FastGymLinkCenter()

    public private(set) var pending: FastGymLinkDestination?

    private init() {}

    public func receive(_ url: URL) {
        guard let destination = FastGymLink.parse(url) else { return }
        pending = destination
    }

    public func clear(_ destination: FastGymLinkDestination) {
        guard pending == destination else { return }
        pending = nil
    }

    public func takePending() -> FastGymLinkDestination? {
        let destination = pending
        pending = nil
        return destination
    }
}
