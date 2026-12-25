import Foundation

/// Where the app was when it last left the foreground, so a cold launch can
/// return there instead of always starting on Home.
struct LastPlace: Codable, Equatable {
    /// One screen above a tab's first screen.
    enum Screen: Codable, Equatable {
        case workout
        /// The exercise open in the live workout. Its catalog id is kept too,
        /// because a row added offline gets a new id once it syncs.
        case workoutExercise(sessionExerciseId: String, exerciseId: String)
        case exercises
        case exercise(id: String)
        case pastWorkout(id: String)
    }

    /// Screens outside the live workout are only worth returning to for a while.
    static let browsingLifetime: TimeInterval = 30 * 60

    var account: String
    var tab: Int
    /// The tab's screens above its first one, bottom to top.
    var screens: [Screen]
    var savedAt: Date

    /// Whether launch should return here. The live workout always comes back
    /// while it is still live; any other place only shortly after leaving it.
    func shouldRestore(account current: String?, workoutIsLive: Bool, now: Date = Date()) -> Bool {
        guard account == current else { return false }
        if screens.first == .workout { return workoutIsLive }
        return (0...Self.browsingLifetime).contains(now.timeIntervalSince(savedAt))
    }

    // MARK: Storage

    private static let key = "FastGym.lastPlace"

    static func load(from defaults: UserDefaults = .standard) -> LastPlace? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(LastPlace.self, from: $0) }
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

/// A screen that launch can reopen.
@MainActor protocol LastPlaceScreen {
    /// Nil when this screen can't be reopened as it is now.
    var lastPlaceScreen: LastPlace.Screen? { get }
}
