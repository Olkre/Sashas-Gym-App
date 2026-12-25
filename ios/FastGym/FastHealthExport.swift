import Foundation
import HealthKit

/// Exports only explicitly requested, owned completed workouts. Sync identifiers
/// make repeat exports update this app's entry rather than creating duplicates.
@MainActor
enum FastHealthExport {
    private static let healthStore = HKHealthStore()
    private static var preferenceKey: String {
        Account.environment == .production ? "FastGym.saveWorkoutsToHealth" : "FastGym.test.saveWorkoutsToHealth"
    }
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: preferenceKey) }
        set { UserDefaults.standard.set(newValue, forKey: preferenceKey) }
    }

    static func authorize() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw ConvexError(message: "Apple Health is unavailable on this device.") }
        let type = HKObjectType.workoutType()
        try await healthStore.requestAuthorization(toShare: [type], read: [type])
        guard healthStore.authorizationStatus(for: type) == .sharingAuthorized else {
            throw ConvexError(message: "Allow SGym to save workouts in Apple Health settings.")
        }
    }

    struct Summary { var saved = 0; var skipped = 0; var failed = 0 }

    static func exportHistory(store: GymStore) async throws -> Summary {
        try await authorize()
        let account = store.workoutJournalAccountKey
        var summary = Summary()
        var cursor: String?
        var count = 0
        repeat {
            let options: [String: Any] = ["numItems": min(20, 100 - count), "cursor": cursor as Any? ?? NSNull()]
            let page: LibraryPage<WorkoutHistoryItem> = try await store.featureQuery("sessions:listMineSummaries", args: ["paginationOpts": options])
            for item in page.page {
                guard account == store.workoutJournalAccountKey else { throw CancellationError() }
                do {
                    let workout: WorkoutSession = try await store.featureQuery("sessions:getMineByIdWithSets", args: ["sessionId": item.id])
                    if try await save(workout, namespace: store.healthSyncNamespace) { summary.saved += 1 }
                    else { summary.skipped += 1 }
                } catch is CancellationError { throw CancellationError() }
                catch { summary.failed += 1 }
                count += 1
            }
            if page.isDone || page.page.isEmpty { break }
            cursor = page.continueCursor
        } while count < 100
        return summary
    }

    static func save(_ session: WorkoutSession, namespace: String) async throws -> Bool {
        guard session.status == "completed", let end = session.endedAt, end > session.startedAt,
              session.exercises.contains(where: { !$0.loggedSets.isEmpty }) else { return false }
        let workoutType = HKObjectType.workoutType()
        guard healthStore.authorizationStatus(for: workoutType) == .sharingAuthorized else {
            throw ConvexError(message: "Allow SGym to save workouts in Apple Health settings.")
        }
        guard let workout = try makeWorkout(session, namespace: namespace) else { return false }
        try await healthStore.save(workout)
        return true
    }

    /// Production exports use the bare session id, like SGym 2.x did, so this
    /// app updates workouts the earlier SGym app already saved instead of adding
    /// duplicates. Other deployments keep the scoped id so test data never
    /// collides with production entries.
    nonisolated static func syncIdentifier(sessionID: String, namespace: String) -> String {
        if let host = Account.Environment.production.deployment.host, namespace.hasPrefix("\(host):") {
            return sessionID
        }
        return "\(namespace):\(sessionID)"
    }

    /// Pure conversion, also used by the regression tests without Health access.
    static func makeWorkout(_ session: WorkoutSession, namespace: String, version: Int = Int(Date().timeIntervalSince1970 * 1000)) throws -> HKWorkout? {
        guard session.status == "completed", let end = session.endedAt, end > session.startedAt,
              session.exercises.contains(where: { !$0.loggedSets.isEmpty }) else { return nil }
        let details = session.exercises.map { exercise in
            ["name": exercise.name, "type": exercise.exerciseType,
             "sets": exercise.loggedSets.map { set -> [String: Any] in
                var fields: [String: Any] = ["kind": set.metrics.kind]
                let m = set.metrics
                switch m.kind {
                case "holds": fields["durationSeconds"] = m.durationSeconds; fields["quality"] = m.quality; fields["weightLb"] = m.weightLb
                case "cardio", "activity": fields["durationMinutes"] = m.durationMinutes; fields["distanceMiles"] = m.distanceMiles; fields["effort"] = m.effort
                default: fields["reps"] = m.reps; fields["weightLb"] = m.weightLb
                }
                if let notes = set.notes { fields["notes"] = notes }
                return fields
             }] as [String: Any]
        }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: details, options: [.sortedKeys]), as: UTF8.self)
        let workout = HKWorkout(activityType: .traditionalStrengthTraining,
                                start: Date(timeIntervalSince1970: session.startedAt / 1000),
                                end: Date(timeIntervalSince1970: end / 1000),
                                workoutEvents: nil, totalEnergyBurned: nil, totalDistance: nil,
                                metadata: [HKMetadataKeySyncIdentifier: syncIdentifier(sessionID: session.id, namespace: namespace),
                                           // A higher version updates an earlier export of this workout.
                                           HKMetadataKeySyncVersion: version,
                                           HKMetadataKeyWorkoutBrandName: "SGym",
                                           "com.sashasgym.healthkit.setDetailsJSON": json,
                                           "com.sashasgym.healthkit.exerciseCount": session.exercises.count,
                                           "com.sashasgym.healthkit.setCount": session.exercises.reduce(0) { $0 + $1.loggedSets.count }])
        return workout
    }
}
