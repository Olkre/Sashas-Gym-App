import XCTest
import HealthKit
import UIKit
@testable import FastGym

@MainActor
final class CarryoverFeaturesTests: XCTestCase {
    private var directory: URL!
    private var stores: [GymStore] = []
    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }
    override func tearDown() async throws {
        stores.forEach { $0.deactivate() }
        stores = []
        try? FileManager.default.removeItem(at: directory)
    }
    private func jwt(_ subject: String) -> String {
        let payload = Data("{\"sub\":\"\(subject)\",\"exp\":4102444800}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "header.\(payload).signature"
    }
    private func store(_ environment: Account.Environment, user: String = "owner|session") -> GymStore {
        let client = ConvexClient(deployment: environment.deployment)
        client.token = jwt(user)
        let store = GymStore(client: client, journalDirectory: directory, startsServices: false)
        stores.append(store)
        return store
    }
    private func workout(status: String = "active") throws -> WorkoutSession {
        try JSONDecoder().decode(WorkoutSession.self, from: Data("""
        {"_id":"workout","status":"\(status)","startedAt":1000,"endedAt":61000,"exercises":[
          {"_id":"bench-row","exerciseId":"bench","exerciseName":"Bench","exerciseType":"barbell","order":0,"sets":[
            {"_id":"set","order":0,"metrics":{"kind":"strength","reps":8,"weightLb":135},"notes":"Slow"}]},
          {"_id":"hold-row","exerciseId":"plank","exerciseName":"Plank","exerciseType":"holds","order":1,"sets":[
              {"_id":"hold","order":0,"metrics":{"kind":"holds","durationSeconds":45,"quality":80,"weightLb":25}}]},
          {"_id":"run-row","exerciseId":"run","exerciseName":"Run","exerciseType":"cardio","order":2,"sets":[
            {"_id":"run-set","order":0,"metrics":{"kind":"cardio","durationMinutes":2.5,"distanceMiles":0.5,"effort":70}}]}
        ]}
        """.utf8))
    }

    func testTestDeploymentCannotRestoreOrReplayProductionJournal() throws {
        let production = store(.production)
        let test = store(.test)
        let key = try XCTUnwrap(production.workoutJournalAccountKey)
        XCTAssertNotEqual(key, test.workoutJournalAccountKey)
        XCTAssertNotEqual(production.accountCacheKey, test.accountCacheKey)
        let write = try WorkoutJournal.Write("sessions:updateSet", ["setId":"set", "metrics":["kind":"strength", "reps":10]])
        try WorkoutJournal(directory: directory).save(.init(session: workout(), writes: [write]), account: key)
        try test.restoreWorkoutJournal()
        XCTAssertNil(test.session)
        XCTAssertEqual(test.pendingWorkoutWriteCount, 0)
        try production.restoreWorkoutJournal()
        XCTAssertEqual(production.session?.id, "workout")
        XCTAssertEqual(production.pendingWorkoutWriteCount, 1)
    }

    func testProductionUpgradeKeepsExistingJournalKey() {
        XCTAssertEqual(store(.production).workoutJournalAccountKey, "user:owner")
        XCTAssertEqual(store(.test).workoutJournalAccountKey, "test:user:owner")
    }

    func testLinkingDifferentAccountCannotReplaceWorkoutIdentity() throws {
        let original = store(.production)
        let key = try XCTUnwrap(original.workoutJournalAccountKey)
        try WorkoutJournal(directory: directory).save(.init(session: workout()), account: key)
        try original.restoreWorkoutJournal()
        XCTAssertThrowsError(try original.installLinkedSession(AuthTokens(token: jwt("other|session"), refreshToken: "unusable")))
        XCTAssertEqual(original.workoutJournalAccountKey, key)
        XCTAssertEqual(original.session?.id, "workout")
    }

    func testPlannedTargetsSurviveCacheLossRelaunchAndNewLogin() async throws {
        let original = store(.production)
        let key = try XCTUnwrap(original.workoutJournalAccountKey)
        let targets = ["bench":[SuggestedSet(role: .working, kind: "strength", reps: 8, weight: 135), SuggestedSet(role: .working, kind: "strength", reps: 6, weight: 155)]]
        try WorkoutJournal(directory: directory).save(.init(session: workout(), plannedSuggestions: targets), account: key)
        try original.restoreWorkoutJournal()
        original.networkChanged(available: false)
        original.consumePlannedSuggestion("bench")
        // Another local edit must checkpoint the remaining target too.
        try await original.updateNotes("set", sessionExerciseId: "bench-row", notes: "Updated")
        let restored = store(.production, user: "owner|new-login")
        try restored.restoreWorkoutJournal()
        XCTAssertEqual(restored.plannedSuggestions["bench"]?.count, 1)
        XCTAssertEqual(restored.plannedSuggestions["bench"]?.first?.weight, 155)
        restored.consumePlannedSuggestion("bench")
        let empty = store(.production)
        try empty.restoreWorkoutJournal()
        XCTAssertEqual(empty.plannedSuggestions["bench"], [], "An empty resolved plan must remain distinct from no imported plan")
    }

    /// The set and its used-up target land in one store change, so the
    /// exercise page never shows the target it just logged as the next one
    /// while the save is on its way.
    func testLoggingUsesUpPlannedTargetInTheSameChange() async throws {
        let original = store(.production)
        let key = try XCTUnwrap(original.workoutJournalAccountKey)
        let targets = ["bench":[SuggestedSet(role: .working, kind: "strength", reps: 8, weight: 135), SuggestedSet(role: .working, kind: "strength", reps: 6, weight: 155)]]
        try WorkoutJournal(directory: directory).save(.init(session: workout(), plannedSuggestions: targets), account: key)
        try original.restoreWorkoutJournal()
        original.networkChanged(available: false)
        var seen: [(logged: Int, next: Double?)] = []
        _ = original.observe {
            seen.append((original.session?.exercise("bench-row")?.loggedSets.count ?? 0, original.plannedSuggestions["bench"]?.first?.weight))
        }
        try await original.log(sessionExerciseId: "bench-row", kind: "strength", reps: 8, load: 135, consumingPlannedSuggestionOf: "bench")
        XCTAssertTrue(seen.contains { $0.logged == 2 && $0.next == 155 })
        XCTAssertFalse(seen.contains { $0.logged == 2 && $0.next == 135 }, "The logged target must not stay next once its set is on screen")
        XCTAssertEqual(original.plannedSuggestions["bench"]?.first?.weight, 155)
        let restored = store(.production)
        try restored.restoreWorkoutJournal()
        XCTAssertEqual(restored.plannedSuggestions["bench"]?.count, 1)
    }

    func testUnreadableJournalNeverConsumesPlannedTargets() throws {
        let original = store(.production)
        let key = try XCTUnwrap(original.workoutJournalAccountKey)
        let targets = ["bench":[SuggestedSet(role: .working, kind: "strength", reps: 8, weight: 135)]]
        try WorkoutJournal(directory: directory).save(.init(session: workout(), plannedSuggestions: targets), account: key)
        try original.restoreWorkoutJournal()
        try FileManager.default.removeItem(at: directory)
        try Data("blocked".utf8).write(to: directory)
        original.consumePlannedSuggestion("bench")
        XCTAssertEqual(original.plannedSuggestions["bench"]?.count, 1)
        XCTAssertTrue(original.featureNotice?.contains("Couldn’t save") == true)
    }

    func testHealthConversionKeepsTimedUnitsNotesAndStableScopedIdentity() throws {
        let session = try workout(status: "completed")
        let first = try XCTUnwrap(FastHealthExport.makeWorkout(session, namespace: "production:owner", version: 1))
        let second = try XCTUnwrap(FastHealthExport.makeWorkout(session, namespace: "production:owner", version: 2))
        XCTAssertEqual(first.metadata?[HKMetadataKeySyncIdentifier] as? String, second.metadata?[HKMetadataKeySyncIdentifier] as? String)
        XCTAssertEqual(second.metadata?[HKMetadataKeySyncVersion] as? Int, 2)
        XCTAssertNotEqual(first.metadata?[HKMetadataKeySyncIdentifier] as? String, try FastHealthExport.makeWorkout(session, namespace: "test:owner")?.metadata?[HKMetadataKeySyncIdentifier] as? String)
        XCTAssertEqual(first.duration, 60)
        let json = try XCTUnwrap(first.metadata?["com.sashasgym.healthkit.setDetailsJSON"] as? String)
        let details = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        let strength = try XCTUnwrap((details[0]["sets"] as? [[String: Any]])?.first)
        XCTAssertEqual(strength["weightLb"] as? Double, 135)
        XCTAssertEqual(strength["notes"] as? String, "Slow")
        let hold = try XCTUnwrap((details[1]["sets"] as? [[String: Any]])?.first)
        XCTAssertEqual(hold["durationSeconds"] as? Double, 45)
        XCTAssertEqual(hold["weightLb"] as? Double, 25)
        let run = try XCTUnwrap((details[2]["sets"] as? [[String: Any]])?.first)
        XCTAssertEqual(run["durationMinutes"] as? Double, 2.5)
        XCTAssertEqual(run["distanceMiles"] as? Double, 0.5)
        XCTAssertNil(try FastHealthExport.makeWorkout(workout(), namespace: "owner"), "Active workouts cannot be exported")
        var invalid = session; invalid.endedAt = invalid.startedAt
        XCTAssertNil(try FastHealthExport.makeWorkout(invalid, namespace: "owner"))
    }

    func testWidgetSnapshotsContainNoCredentialsAndClearAccountData() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup))
        let keys = [WeeklyBodyMapStorage.snapshotKey, WeeklyBodyMapStorage.trainingInsightsKey]
        let previous = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, previous) { defaults.set(value, forKey: key) } }
        let original = store(.production)
        TrainingWidgetBridge.save(store: original, usage: [MuscleUsage(name: "Quads", sets: 4)], targets: [], streak: 3, title: "Legs")
        let data = try XCTUnwrap(defaults.data(forKey: WeeklyBodyMapStorage.snapshotKey))
        let snapshot = try JSONDecoder().decode(WeeklyBodyMapSnapshot.self, from: data)
        XCTAssertEqual(snapshot.muscles.first?.sets, 4)
        XCTAssertTrue(snapshot.ownerID.contains("user:owner"))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("signature"), "Widget snapshots must never contain credentials")
        // Use the same cleanup path without changing the real keychain fixture.
        TrainingWidgetBridge.clear()
        XCTAssertNil(defaults.data(forKey: WeeklyBodyMapStorage.snapshotKey))
        XCTAssertNil(defaults.data(forKey: WeeklyBodyMapStorage.trainingInsightsKey))
    }

    func testAnatomyChangesRedrawExistingCanvases() {
        let previous = BodyMapPreference.current
        defer { BodyMapPreference.current = previous }
        BodyMapPreference.current = .male
        let canvas = BodyMapCanvasView()
        BodyMapPreference.current = .female
        XCTAssertEqual(canvas.gender, .female)
        XCTAssertFalse(FemaleMuscleMapSVGRegistry.musclePaths[1]?.isEmpty ?? true)
    }
    func testCoachLibrarySurvivesNewLoginAndMigratesOnlyOwnedLegacySessionsOnce() {
        let owner = "migration-" + UUID().uuidString
        let key = "FastGym.coach.user:" + owner
        let defaults = UserDefaults.standard
        defer {
            defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(key) }.forEach { defaults.removeObject(forKey: $0) }
        }
        let one = CoachThread(id: "one", title: "One", messages: [CoachChatMessage(role: .user, content: "My first plan")], updatedAt: Date())
        CoachThreadStore(key: key + "|old-login").save([one])
        CoachThreadStore(key: key + "-someone-else|old-login").save([CoachThread(id: "private", title: "Other athlete", messages: one.messages, updatedAt: Date())])
        let library = CoachThreadStore(key: key)
        XCTAssertEqual(library.loadMigratingLegacySessions().map(\.id), ["one"])
        library.save([])
        XCTAssertEqual(library.loadMigratingLegacySessions(), [], "Deleted conversations must not be reimported from a legacy login")
        XCTAssertEqual(store(.production).accountCacheKey, store(.production, user: "owner|new-login").accountCacheKey)
    }

    func testDeactivatedAccountCannotRepublishWidgetTrainingData() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup))
        let previous = defaults.object(forKey: WeeklyBodyMapStorage.snapshotKey)
        defer { defaults.set(previous, forKey: WeeklyBodyMapStorage.snapshotKey) }
        defaults.removeObject(forKey: WeeklyBodyMapStorage.snapshotKey)
        let original = store(.production)
        original.deactivate()
        TrainingWidgetBridge.save(store: original, usage: [MuscleUsage(name: "Chest", sets: 10)], targets: [], streak: 5, title: nil)
        XCTAssertNil(defaults.object(forKey: WeeklyBodyMapStorage.snapshotKey))
    }

}
