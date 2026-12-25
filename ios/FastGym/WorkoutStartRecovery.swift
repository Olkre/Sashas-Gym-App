import Foundation

/// What Home's Start button does for the store's current state. Only `.start`
/// and `.openWorkout` act silently; every other case shows a message, and
/// those that can be fixed offer the fix.
enum StartDecision: Equatable {
    case openWorkout
    case start
    /// The account is still signing in; wait briefly, then decide again.
    case connecting
    case signInAgain(message: String)
    case reconnect(message: String)
    /// Nothing the person can do from here; show why.
    case unavailable(message: String)
    case unsyncedWork(UnsyncedWork)

    struct Context: Equatable {
        var hasWorkout: Bool
        var isLoading: Bool
        var failure: String?
        var failureNeedsSignIn: Bool
        var journalUnreadable: Bool
        var unsynced: UnsyncedWork?
    }

    static func make(_ context: Context) -> StartDecision {
        if context.hasWorkout { return .openWorkout }
        if context.journalUnreadable {
            return .unavailable(message: context.failure ?? "Your saved workout couldn’t be read. It has been kept on this device.")
        }
        if let failure = context.failure {
            return context.failureNeedsSignIn ? .signInAgain(message: failure) : .reconnect(message: failure)
        }
        if context.isLoading { return .connecting }
        if let unsynced = context.unsynced { return .unsyncedWork(unsynced) }
        return .start
    }
}

/// Workout changes saved on this device that the server hasn't acknowledged.
struct UnsyncedWork: Equatable {
    /// Identity of the change described in the confirmation dialog.
    var blockedID: UUID
    var writeCount: Int
    /// The oldest queued change, in plain words; it is the one holding the rest back.
    var blockedTitle: String
    /// Why syncing is failing, when it is.
    var error: String?
    var isOffline: Bool
    var isSyncing: Bool

    /// Discarding is offered once going online can no longer be the fix.
    var canDiscard: Bool { !isOffline && !isSyncing }
}

enum WorkoutWriteDescription {
    static func title(for path: String) -> String {
        switch path {
        case "home:createSession": "the start of a workout"
        case "sessions:commitWorkoutSnapshot": "finishing a workout"
        case "plannedWorkouts:archiveMine": "archiving a saved plan"
        case "sessions:addExerciseToSession", "sessions:removeExerciseFromSession", "sessions:reorderSets": "the exercises in a workout"
        case "sessions:insertEmptySet", "sessions:updateSet", "sessions:removeSet": "a logged set"
        case "sessions:updateActiveSessionStartTime": "a workout start time"
        default: path.hasPrefix("exercises:") ? "an exercise you created or edited" : "a workout change"
        }
    }
}

/// Server functions validate ids, so a `local-…` id the server has not
/// assigned yet must never be sent. Same id positions as `WorkoutJournal.Write`.
enum LocalIDGuard {
    struct Unresolved: Error, Equatable { var id: String }

    static func isLocal(_ id: String) -> Bool { id.hasPrefix("local-") }

    /// Swaps synced local ids for server ids; throws on one that hasn't synced.
    static func resolve(_ args: [String: Any], links: [String: String]) throws -> [String: Any] {
        func resolve(_ value: Any, key: String) throws -> Any {
            if let string = value as? String, key != "clientSetId", key.hasSuffix("Id"), isLocal(string) {
                guard let remote = links[string] else { throw Unresolved(id: string) }
                return remote
            }
            if let object = value as? [String: Any] {
                var resolved: [String: Any] = [:]
                for (name, nested) in object { resolved[name] = try resolve(nested, key: name) }
                return resolved
            }
            if let array = value as? [Any] { return try array.map { try resolve($0, key: key) } }
            return value
        }
        var resolved: [String: Any] = [:]
        for (name, value) in args { resolved[name] = try resolve(value, key: name) }
        return resolved
    }
}
