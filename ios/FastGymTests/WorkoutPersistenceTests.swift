import XCTest
import UIKit
@testable import FastGym

@MainActor
final class WorkoutPersistenceTests: XCTestCase {
    private var directory: URL!
    private var stores: [GymStore] = []
    private var breakDefaults: UserDefaults!
    private var breakSuite: String!
    private let exerciseJSON = #"[{"id":"bench","name":"Bench press","exerciseType":"barbell","categories":[],"activations":[],"isArchived":false}]"#

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        breakSuite = "FastGymRestTests.\(UUID().uuidString)"
        breakDefaults = UserDefaults(suiteName: breakSuite)!
    }
    override func tearDown() async throws {
        stores.forEach { $0.deactivate() }
        stores = []
        OfflineURLProtocol.handler = nil
        try? FileManager.default.removeItem(at: directory)
        breakDefaults.removePersistentDomain(forName: breakSuite)
    }
    private func jwt(_ user: String) -> String {
        let body = Data("{\"sub\":\"\(user)\",\"exp\":4102444800}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "header.\(body).signature"
    }
    private func store(user: String = "athlete") -> GymStore {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OfflineURLProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://offline-tests.invalid")!, configuration: config)
        api.token = jwt(user)
        let store = GymStore(client: api, journalDirectory: directory, startsServices: false, breakDefaults: breakDefaults)
        stores.append(store)
        return store
    }
    private func seed(_ store: GymStore, sessionJSON: String? = nil) throws {
        let catalog = try JSONDecoder().decode([CatalogExercise].self, from: Data(exerciseJSON.utf8))
        let session = try sessionJSON.map { try JSONDecoder().decode(WorkoutSession.self, from: Data($0.utf8)) }
        try WorkoutJournal(directory: directory).save(.init(session: session, catalog: catalog), account: try XCTUnwrap(store.workoutJournalAccountKey))
        try store.restoreWorkoutJournal()
        store.networkChanged(available: false)
    }

    func testGymCheckInButtonFollowsTheSettingAndActiveWorkout() throws {
        let defaults = UserDefaults.standard
        let previousVisibility = defaults.object(forKey: GymCheckIn.visibleKey)
        let previousLink = defaults.object(forKey: GymCheckIn.linkKey)
        defer {
            defaults.set(previousVisibility, forKey: GymCheckIn.visibleKey)
            defaults.set(previousLink, forKey: GymCheckIn.linkKey)
        }
        defaults.set(false, forKey: GymCheckIn.visibleKey)
        defaults.set("https://gym.example/pass", forKey: GymCheckIn.linkKey)
        let store = store()
        try seed(store, sessionJSON: #"{"_id":"gym-check-in-test","startedAt":1000,"exercises":[]}"#)
        let controller = SessionViewController(store: store)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.prepareForLaunchReveal()
        let table = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UITableView }.first)
        let header = try XCTUnwrap(table.tableHeaderView)
        let button = try XCTUnwrap(header.subviews.first { $0.accessibilityIdentifier == "workout.gymCheckIn" })
        XCTAssertTrue(button.isHidden)
        let hiddenHeight = header.bounds.height

        defaults.set(true, forKey: GymCheckIn.visibleKey)
        controller.prepareForLaunchReveal()
        XCTAssertFalse(button.isHidden)
        XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
        XCTAssertGreaterThan(header.bounds.height, hiddenHeight)

        defaults.set(false, forKey: GymCheckIn.visibleKey)
        controller.prepareForLaunchReveal()
        XCTAssertTrue(button.isHidden)
        XCTAssertEqual(header.bounds.height, hiddenHeight)

        defaults.set(true, forKey: GymCheckIn.visibleKey)
        try seed(store)
        controller.prepareForLaunchReveal()
        XCTAssertTrue(button.isHidden)
        XCTAssertNil(store.session)
    }

    func testGymCheckInButtonHidesWhileTheWorkoutHasExercises() throws {
        let defaults = UserDefaults.standard
        let previousVisibility = defaults.object(forKey: GymCheckIn.visibleKey)
        let previousLink = defaults.object(forKey: GymCheckIn.linkKey)
        let previousDismissal = defaults.object(forKey: GymCheckIn.checkedInSessionKey)
        defer {
            defaults.set(previousVisibility, forKey: GymCheckIn.visibleKey)
            defaults.set(previousLink, forKey: GymCheckIn.linkKey)
            defaults.set(previousDismissal, forKey: GymCheckIn.checkedInSessionKey)
        }
        defaults.set(true, forKey: GymCheckIn.visibleKey)
        defaults.set("https://gym.example/pass", forKey: GymCheckIn.linkKey)
        defaults.removeObject(forKey: GymCheckIn.checkedInSessionKey)
        let store = store()
        let empty = #"{"_id":"gym-check-in-exercise-test","startedAt":1000,"exercises":[]}"#
        let withExercise = #"{"_id":"gym-check-in-exercise-test","startedAt":1000,"exercises":[{"_id":"entry","exerciseId":"bench","exerciseName":"Bench press","exerciseType":"barbell","order":0,"sets":[]}]}"#
        try seed(store, sessionJSON: empty)
        let controller = SessionViewController(store: store)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.prepareForLaunchReveal()
        let table = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UITableView }.first)
        let header = try XCTUnwrap(table.tableHeaderView)
        let button = try XCTUnwrap(header.subviews.first { $0.accessibilityIdentifier == "workout.gymCheckIn" })
        XCTAssertFalse(button.isHidden)
        let emptyHeight = header.bounds.height

        try seed(store, sessionJSON: withExercise)
        controller.prepareForLaunchReveal()
        XCTAssertTrue(button.isHidden)
        XCTAssertLessThan(header.bounds.height, emptyHeight)

        try seed(store, sessionJSON: empty)
        controller.prepareForLaunchReveal()
        XCTAssertFalse(button.isHidden)
        XCTAssertEqual(button.alpha, 1)
        XCTAssertEqual(header.bounds.height, emptyHeight)
    }

    func testGymCheckInDismissalHidesTheButtonForThatSession() throws {
        let defaults = UserDefaults.standard
        let previousVisibility = defaults.object(forKey: GymCheckIn.visibleKey)
        let previousLink = defaults.object(forKey: GymCheckIn.linkKey)
        let previousDismissal = defaults.object(forKey: GymCheckIn.checkedInSessionKey)
        defer {
            defaults.set(previousVisibility, forKey: GymCheckIn.visibleKey)
            defaults.set(previousLink, forKey: GymCheckIn.linkKey)
            defaults.set(previousDismissal, forKey: GymCheckIn.checkedInSessionKey)
        }
        defaults.set(true, forKey: GymCheckIn.visibleKey)
        defaults.set("https://gym.example/pass", forKey: GymCheckIn.linkKey)
        defaults.removeObject(forKey: GymCheckIn.checkedInSessionKey)
        let store = store()
        try seed(store, sessionJSON: #"{"_id":"gym-check-in-dismiss-test","startedAt":1000,"exercises":[]}"#)
        let controller = SessionViewController(store: store)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.prepareForLaunchReveal()
        let table = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UITableView }.first)
        let header = try XCTUnwrap(table.tableHeaderView)
        let button = try XCTUnwrap(header.subviews.first { $0.accessibilityIdentifier == "workout.gymCheckIn" })
        XCTAssertFalse(button.isHidden)
        XCTAssertTrue(button.gestureRecognizers?.contains { $0 is UILongPressGestureRecognizer } == true)
        let shownHeight = header.bounds.height

        GymCheckIn.dismiss(forSession: "gym-check-in-dismiss-test", startedAt: 1000)
        controller.prepareForLaunchReveal()
        XCTAssertTrue(button.isHidden)
        XCTAssertLessThan(header.bounds.height, shownHeight)

        // A different session still shows the button.
        defaults.removeObject(forKey: GymCheckIn.checkedInSessionKey)
        GymCheckIn.dismiss(forSession: "other-session", startedAt: 2000)
        controller.prepareForLaunchReveal()
        XCTAssertFalse(button.isHidden)
    }

    func testClearedJournalOverridesAnOlderActiveWorkoutSnapshot() throws {
        let store = store()
        try seed(store, sessionJSON: #"{"_id":"stale-session","startedAt":1000,"status":"active","exercises":[]}"#)
        XCTAssertNotNil(store.session)
        try WorkoutJournal(directory: directory).save(.init(session: nil), account: XCTUnwrap(store.workoutJournalAccountKey))

        try store.restoreWorkoutJournal()

        XCTAssertNil(store.session)
    }

    func testPlanImportCheckpointsAllRowsAndTargetsTogether() async throws {
        let original = store(user: UUID().uuidString)
        let sessionID = UUID().uuidString
        let catalog = try JSONDecoder().decode([CatalogExercise].self, from: Data(
            (exerciseJSON.dropLast() + #",{"id":"row","name":"Cable row","exerciseType":"cable","categories":[],"activations":[],"isArchived":false}]"#).utf8
        ))
        let workout = try JSONDecoder().decode(WorkoutSession.self, from: Data(#"{"_id":"\#(sessionID)","startedAt":1000,"exercises":[]}"#.utf8))
        try WorkoutJournal(directory: directory).save(.init(session: workout, catalog: catalog), account: XCTUnwrap(original.workoutJournalAccountKey))
        try original.restoreWorkoutJournal()
        original.networkChanged(available: false)
        let plan = WorkoutPlan(id: "plan", title: "Upper body", comments: nil, exercises: [
            .init(exerciseName: "Bench press", sets: [.init(reps: 8, weightLb: 135)]),
            .init(exerciseName: "Cable row", sets: [.init(reps: 10, weightLb: 90)]),
        ])

        let missing = try await original.importPlan(plan, into: sessionID)
        XCTAssertTrue(missing.isEmpty)
        let saved = try XCTUnwrap(WorkoutJournal(directory: directory).load(account: XCTUnwrap(original.workoutJournalAccountKey)))
        XCTAssertEqual(saved.session?.exercises.map(\.exerciseId), ["bench", "row"])
        XCTAssertEqual(saved.plannedSuggestions?["bench"]?.first?.reps, 8)
        XCTAssertEqual(saved.plannedSuggestions?["row"]?.first?.reps, 10)
        XCTAssertEqual(saved.writes.map(\.path), Array(repeating: "sessions:addExerciseToSession", count: 2))
        XCTAssertTrue(original.hasAppliedPlan)

        try original.undoSuggestedPlan(plan.id, addedIDs: try XCTUnwrap(saved.session).exercises.map(\.id),
                                       previousTargets: [:], importedTargets: original.plannedSuggestions)
        XCTAssertFalse(original.hasAppliedPlan)
        XCTAssertEqual(original.session?.exercises.count, 0)
        XCTAssertTrue(original.plannedSuggestions.isEmpty)
    }

    func testPlanArchiveReplaysAfterReconnectAndAcceptsNullAcknowledgement() async throws {
        let original = store()
        try seed(original, sessionJSON: #"{"_id":"remote-session","startedAt":1000,"status":"active","exercises":[]}"#)
        try original.archiveUsedPlan("plan")
        try original.archiveUsedPlan("plan")
        original.deactivate()
        let account = try XCTUnwrap(original.workoutJournalAccountKey)
        let journal = WorkoutJournal(directory: directory)
        XCTAssertEqual(try journal.load(account: account)?.writes.map(\.path), ["plannedWorkouts:archiveMine"])

        let server = ReplayServer()
        OfflineURLProtocol.handler = { request in try server.respond(request) }
        let reopened = store()
        try reopened.restoreWorkoutJournal()
        reopened.networkChanged(available: true)
        await reopened.syncPendingWorkout()
        XCTAssertEqual(server.archivedPlans, ["plan"])
        XCTAssertEqual(try journal.load(account: account)?.writes.count, 0)
    }

    func testWorkoutCardStaysHiddenWhenAnotherPlanIsSuggested() async throws {
        let original = store()
        let sessionID = UUID().uuidString
        try seed(original, sessionJSON: #"{"_id":"\#(sessionID)","startedAt":1000,"status":"active","exercises":[]}"#)
        let aiEnabled = AISettings.enabled
        let hiddenToday = AIPlanVisibility.isHiddenToday
        AISettings.enabled = true
        AIPlanVisibility.isHiddenToday = false
        defer {
            AISettings.enabled = aiEnabled
            AIPlanVisibility.isHiddenToday = hiddenToday
        }

        let server = ReplayServer()
        server.suggestedPlanID = "first-plan"
        OfflineURLProtocol.handler = { request in try server.respond(request) }
        let controller = SessionViewController(store: original)
        let navigation = UINavigationController(rootViewController: controller)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        let table = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UITableView }.first)
        let card = try XCTUnwrap(table.tableHeaderView?.subviews.compactMap { $0 as? PlannedWorkoutSuggestionView }.first)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertFalse(card.isHidden)
        card.sendActions(for: .touchUpInside)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertTrue(card.isHidden)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 1)

        server.suggestedPlanID = "next-plan"
        controller.viewWillAppear(false)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertTrue(card.isHidden)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 1)
    }

    func testNewWorkoutDoesNotInheritLegacyOverdueRest() async throws {
        let key = "FastGym.breakEndDate"
        breakDefaults.set(Date().addingTimeInterval(-1315 * 60), forKey: key)
        let fresh = store()
        try seed(fresh)
        try await fresh.startSession()
        XCTAssertNil(fresh.breakEnd, "A fresh workout must not show yesterday's overdue rest timer")
    }

    func testRestSurvivesRelaunchOnlyForItsWorkoutAndAccount() async throws {
        let first = store(user: "athlete|login-1")
        try seed(first)
        try await first.startSession()
        first.startBreak()
        let deadline = try XCTUnwrap(first.breakEnd)
        first.deactivate()

        let restored = store(user: "athlete|login-2")
        XCTAssertNil(restored.breakEnd, "Do not display a timer before its workout has loaded")
        try restored.restoreWorkoutJournal()
        XCTAssertEqual(restored.breakEnd, deadline, "Reauthentication and relaunch preserve the same workout's timer")
        restored.toggleBreak()
        XCTAssertNil(restored.breakEnd)
        restored.toggleBreak()
        let restartedDeadline = try XCTUnwrap(restored.breakEnd)

        let other = store(user: "someone-else")
        try WorkoutJournal(directory: directory).save(.init(session: restored.session), account: XCTUnwrap(other.workoutJournalAccountKey))
        try other.restoreWorkoutJournal()
        XCTAssertNil(other.breakEnd, "Another account must not inherit this timer")

        let differentWorkout = store(user: "athlete|login-3")
        try seed(differentWorkout, sessionJSON: #"{"_id":"another-session","startedAt":1000,"status":"active","exercises":[]}"#)
        XCTAssertNil(differentWorkout.breakEnd, "Another workout must not inherit this timer")
        XCTAssertEqual(restored.breakEnd, restartedDeadline)
    }

    func testStartingAnotherWorkoutDropsAnOwnedOverdueTimer() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let overdue = Date().addingTimeInterval(-1315 * 60)
        first.setBreakEnd(overdue)
        first.deactivate()

        let resumed = store()
        try resumed.restoreWorkoutJournal()
        XCTAssertEqual(resumed.breakEnd, overdue, "Overtime is still valid for the same workout")
        resumed.deactivate()

        let next = store()
        try seed(next)
        try await next.startSession()
        XCTAssertNil(next.breakEnd)
    }

    func testFreshWorkoutAndCompletionClearRest() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let exerciseID = try first.addExercise("bench")
        try await first.log(sessionExerciseId: exerciseID, kind: "strength", reps: 8, load: 135)
        first.startBreak()
        XCTAssertNotNil(first.breakEnd)
        try await first.endSession()
        XCTAssertNil(first.breakEnd)
        first.deactivate()

        let next = store()
        try seed(next)
        try await next.startSession()
        XCTAssertNil(next.breakEnd)
        let reopened = store()
        try reopened.restoreWorkoutJournal()
        XCTAssertNil(reopened.breakEnd)
    }

    func testRestSurvivesLocalToServerWorkoutIDAssignment() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        XCTAssertTrue(first.session?.id.hasPrefix("local-") == true)
        first.startBreak()
        let deadline = try XCTUnwrap(first.breakEnd)
        let server = ReplayServer()
        OfflineURLProtocol.handler = { request in try server.respond(request) }
        first.networkChanged(available: true)
        await first.syncPendingWorkout()
        XCTAssertEqual(first.session?.id, "remote-session")
        XCTAssertEqual(first.breakEnd, deadline, "Assigning a server ID must not reset rest")
        first.deactivate()

        let restored = store()
        try restored.restoreWorkoutJournal()
        XCTAssertEqual(restored.breakEnd, deadline)
    }

    func testSetReorderSurvivesRestartAndResolvesOfflineSetIDs() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let exercise = try first.addExercise("bench")
        for weight in [135.0, 225, 315] {
            try await first.log(sessionExerciseId: exercise, kind: "strength", reps: 5, load: weight)
        }
        let original = try XCTUnwrap(first.session?.exercise(exercise)?.sets)
        try await first.updateNotes(original[0].id, sessionExerciseId: exercise, notes: "Warm-up")
        let desired = [original[2].id, original[0].id, original[1].id]
        try first.reorderSets(sessionExerciseId: exercise, orderedIDs: desired)
        XCTAssertThrowsError(try first.reorderSets(sessionExerciseId: exercise, orderedIDs: [desired[0], desired[0]]))
        first.deactivate()

        let restored = store()
        try restored.restoreWorkoutJournal()
        let ordered = try XCTUnwrap(restored.session?.exercise(exercise)?.sets)
        XCTAssertEqual(ordered.map(\.id), desired)
        XCTAssertEqual(ordered.map(\.order), [1, 2, 3])
        XCTAssertEqual(ordered.map { $0.metrics.weightLb }, [315, 135, 225])
        XCTAssertEqual(ordered[1].notes, "Warm-up")
        let account = try XCTUnwrap(restored.workoutJournalAccountKey)
        let saved = try XCTUnwrap(WorkoutJournal(directory: directory).load(account: account))
        let write = try XCTUnwrap(saved.writes.last)
        XCTAssertEqual(write.path, "sessions:reorderSets")
        var links = Dictionary(uniqueKeysWithValues: zip(original.map(\.id), ["server-a", "server-b", "server-c"]))
        links[exercise] = "server-exercise"
        let resolved = try write.resolved(using: links)
        XCTAssertEqual((resolved["sets"] as? [[String: String]])?.compactMap { $0["setId"] }, ["server-c", "server-a", "server-b"])
        XCTAssertEqual(resolved["sessionExerciseId"] as? String, "server-exercise")
    }

    func testOfflineEditsSurviveRestartIncludingLocalIDsNotesCopiesAndRemovals() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let exerciseID = try first.addExercise("bench")
        try await first.log(sessionExerciseId: exerciseID, kind: "strength", reps: 8, load: 135)
        let setID = try XCTUnwrap(first.session?.exercise(exerciseID)?.sets.first?.id)
        try await first.updateSet(setID, sessionExerciseId: exerciseID, kind: "strength", reps: 10, load: 140)
        try await first.updateNotes(setID, sessionExerciseId: exerciseID, notes: "Paused reps")
        try await first.duplicateSet(setID)
        XCTAssertEqual(first.session?.exercise(exerciseID)?.sets.count, 2)
        let copyID = try XCTUnwrap(first.session?.exercise(exerciseID)?.sets.last?.id)
        try await first.removeSet(copyID)
        XCTAssertTrue(first.canSwitchAccount, "A durable offline draft must not prevent signing in again if authentication expires")
        first.deactivate()

        let restored = store()
        restored.networkChanged(available: false)
        try restored.restoreWorkoutJournal()
        let restoredSet = try XCTUnwrap(restored.session?.exercise(exerciseID)?.sets.first)
        XCTAssertEqual(restoredSet.id, setID)
        XCTAssertEqual(restoredSet.metrics.reps, 10)
        XCTAssertEqual(restoredSet.metrics.weightLb, 140)
        XCTAssertEqual(restoredSet.notes, "Paused reps")
        XCTAssertEqual(restored.session?.exercise(exerciseID)?.sets.count, 1)
        XCTAssertEqual(restored.catalog.first?.id, "bench")
        XCTAssertEqual(restored.pendingWorkoutWriteCount, first.pendingWorkoutWriteCount)
        XCTAssertGreaterThan(restored.pendingWorkoutWriteCount, 0)
    }

    func testCompletionIsDurableAndPreventsStartingAnotherWorkoutBeforeSync() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let exercise = try first.addExercise("bench")
        try await first.log(sessionExerciseId: exercise, kind: "strength", reps: 8, load: 135)
        try await first.endSession()
        XCTAssertNil(first.session)
        first.deactivate()
        let restored = store()
        restored.networkChanged(available: false)
        try restored.restoreWorkoutJournal()
        XCTAssertNil(restored.session)
        let saved = try XCTUnwrap(WorkoutJournal(directory: directory).load(account: "user:athlete"))
        let completion = try XCTUnwrap(saved.writes.last)
        let args = try JSONSerialization.jsonObject(with: completion.arguments) as? [String: Any]
        XCTAssertEqual(completion.path, "sessions:commitWorkoutSnapshot")
        XCTAssertEqual(args?["complete"] as? Bool, true)
        XCTAssertNotNil(args?["endedAt"] as? Double)
        do { try await restored.startSession(); XCTFail("Do not merge a second offline workout into the pending session") }
        catch { XCTAssertTrue(error.localizedDescription.contains("last workout")) }
    }

    func testJournalCannotLeakOrReplayAcrossAccounts() async throws {
        let athlete = store()
        try seed(athlete)
        try await athlete.startSession()
        let other = store(user: "someone-else")
        other.networkChanged(available: false)
        try other.restoreWorkoutJournal()
        XCTAssertNil(other.session)
        XCTAssertEqual(other.pendingWorkoutWriteCount, 0)
        XCTAssertTrue(other.canSwitchAccount)
    }

    func testFailedDiskSaveNeverAcknowledgesOrChangesTheDraft() async throws {
        let blocked = directory.appendingPathComponent("not-a-directory")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("blocked".utf8).write(to: blocked)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OfflineURLProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://offline-tests.invalid")!, configuration: config)
        api.token = jwt("athlete")
        let broken = GymStore(client: api, journalDirectory: blocked)
        stores.append(broken)
        broken.networkChanged(available: false)
        do { try await broken.startSession(); XCTFail("Disk errors must not look like a saved draft") } catch {}
        XCTAssertNil(broken.session)
        XCTAssertEqual(broken.pendingWorkoutWriteCount, 0)
    }

    func testReplayUsesStableSetIdentityAndSurvivesALostResponse() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let exerciseID = try first.addExercise("bench")
        try await first.log(sessionExerciseId: exerciseID, kind: "strength", reps: 8, load: 135)
        let localSet = try XCTUnwrap(first.session?.exercises.first?.sets.first?.id)
        let server = ReplayServer()
        server.dropFirstInsertResponse = true
        OfflineURLProtocol.handler = { request in try server.respond(request) }
        first.networkChanged(available: true)
        await first.syncPendingWorkout()
        XCTAssertGreaterThan(first.pendingWorkoutWriteCount, 0, "The timed-out write must remain durable")
        XCTAssertEqual(server.insertions, 1)
        first.deactivate()

        let restored = store()
        try restored.restoreWorkoutJournal()
        await restored.syncPendingWorkout()
        XCTAssertEqual(restored.pendingWorkoutWriteCount, 0)
        XCTAssertNil(restored.workoutSyncError)
        XCTAssertEqual(server.insertions, 1, "Retry the same clientSetId instead of inserting another set")
        XCTAssertEqual(server.clientIDs, [localSet])
        XCTAssertEqual(server.metrics?["weightLb"] as? Double, 135)
        XCTAssertEqual(restored.session?.exercises.first?.sets.first?.id, localSet, "Keep the ids held by visible editors")
        XCTAssertTrue(restored.canSwitchAccount)
    }

    /// A reply the app can't use (a 5xx during a deploy, an empty body) is neither
    /// "offline" nor an explicit rejection, so the write must stay queued.
    private let unusableReply: [String: Any] = ["status": "success"]

    func testRejectedWriteIsDroppedWithItsDependentsInsteadOfBlockingSync() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        OfflineURLProtocol.handler = { _ in ["status": "error", "errorMessage": "Session not found"] }
        first.networkChanged(available: true)
        await first.syncPendingWorkout()
        XCTAssertEqual(first.pendingWorkoutWriteCount, 0)
        XCTAssertNil(first.workoutSyncError)
        XCTAssertNil(first.session)
    }

    func testUnusableServerReplyKeepsTheDraftAndCanBeRetried() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let reply = unusableReply
        OfflineURLProtocol.handler = { _ in reply }
        first.networkChanged(available: true)
        await first.syncPendingWorkout()
        XCTAssertNotNil(first.workoutSyncError)
        XCTAssertEqual(first.pendingWorkoutWriteCount, 1)
        XCTAssertNotNil(first.session)
        let restored = store()
        try restored.restoreWorkoutJournal()
        OfflineURLProtocol.handler = { request in try ReplayServer().respond(request) }
        await restored.syncPendingWorkout()
        XCTAssertEqual(restored.pendingWorkoutWriteCount, 0)
    }

    func testStartExplainsAnUnsyncedWorkoutAndRetryClearsIt() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let exercise = try first.addExercise("bench")
        try await first.log(sessionExerciseId: exercise, kind: "strength", reps: 8, load: 135)
        try await first.endSession()
        XCTAssertNil(first.session)
        // Offline: the person is told to reconnect, and can't discard yet.
        guard case .unsyncedWork(let offline) = first.startDecision else { return XCTFail("Start must explain the unsynced workout") }
        XCTAssertTrue(offline.isOffline)
        XCTAssertFalse(offline.canDiscard)
        XCTAssertEqual(offline.blockedTitle, "the start of a workout")

        let reply = unusableReply
        OfflineURLProtocol.handler = { _ in reply }
        first.networkChanged(available: true)
        await first.syncPendingWorkout()
        guard case .unsyncedWork(let stuck) = first.startDecision else { return XCTFail("A stuck sync must still be explained") }
        XCTAssertFalse(stuck.isOffline)
        XCTAssertTrue(stuck.canDiscard)
        XCTAssertNotNil(stuck.error)

        let server = ReplayServer()
        OfflineURLProtocol.handler = { request in try server.respond(request) }
        await first.retrySync()
        XCTAssertEqual(first.pendingWorkoutWriteCount, 0)
        XCTAssertNil(first.workoutSyncError)
    }

    func testSyncRecoversByItselfAfterATransientServerError() async throws {
        final class Failing: @unchecked Sendable { var value = true }
        let failing = Failing()
        let first = store()
        try seed(first)
        try await first.startSession()
        let server = ReplayServer()
        let reply = unusableReply
        OfflineURLProtocol.handler = { request in
            if failing.value { return reply }
            return try server.respond(request)
        }
        first.networkChanged(available: true)
        await first.syncPendingWorkout()
        XCTAssertNotNil(first.workoutSyncError, "The failure is reported while it lasts")
        failing.value = false
        for _ in 0..<80 where first.pendingWorkoutWriteCount > 0 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(first.pendingWorkoutWriteCount, 0, "Sync must retry on its own instead of staying halted")
        XCTAssertNil(first.workoutSyncError)
    }

    func testDiscardingTheBlockedWriteIsExplicitAndFreesStart() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let exercise = try first.addExercise("bench")
        try await first.log(sessionExerciseId: exercise, kind: "strength", reps: 8, load: 135)
        try await first.endSession()
        let reply = unusableReply
        OfflineURLProtocol.handler = { _ in reply }
        first.networkChanged(available: true)
        await first.syncPendingWorkout()
        XCTAssertGreaterThan(first.pendingWorkoutWriteCount, 0)
        // Nothing is discarded until asked.
        XCTAssertNotNil(first.workoutSyncError)

        let blocked = try XCTUnwrap(first.unsyncedWork)
        try first.discardBlockedWorkoutWrite(expectedID: blocked.blockedID)
        XCTAssertEqual(first.pendingWorkoutWriteCount, 0)
        XCTAssertNil(first.workoutSyncError)
        XCTAssertEqual(first.startDecision, .start)
        let saved = try XCTUnwrap(WorkoutJournal(directory: directory).load(account: XCTUnwrap(first.workoutJournalAccountKey)))
        XCTAssertTrue(saved.writes.isEmpty)
    }

    func testStaleDiscardConfirmationCannotRemoveTheNextWrite() async throws {
        let first = store()
        try seed(first)
        let old = try WorkoutJournal.Write("plannedWorkouts:archiveMine", ["plannedWorkoutId": "one"])
        let next = try WorkoutJournal.Write("plannedWorkouts:archiveMine", ["plannedWorkoutId": "two"])
        let account = try XCTUnwrap(first.workoutJournalAccountKey)
        let catalog = try JSONDecoder().decode([CatalogExercise].self, from: Data(exerciseJSON.utf8))
        try WorkoutJournal(directory: directory).save(.init(session: nil, writes: [old, next], catalog: catalog), account: account)
        try first.restoreWorkoutJournal()
        let reply = unusableReply
        OfflineURLProtocol.handler = { _ in reply }
        first.networkChanged(available: true)
        await first.syncPendingWorkout()

        let confirmation = try XCTUnwrap(first.unsyncedWork)
        XCTAssertEqual(confirmation.blockedID, old.id)
        try first.discardBlockedWorkoutWrite(expectedID: confirmation.blockedID)
        XCTAssertThrowsError(try first.discardBlockedWorkoutWrite(expectedID: confirmation.blockedID))
        let saved = try XCTUnwrap(WorkoutJournal(directory: directory).load(account: account))
        XCTAssertEqual(saved.writes.map(\.id), [next.id])
    }

    func testDiscardCannotRaceAnInFlightWrite() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let confirmation = try XCTUnwrap(first.unsyncedWork)
        let started = expectation(description: "The write reached the server")
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        final class Gate: @unchecked Sendable {
            let lock = NSLock()
            var waiting = true
            func take() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                let result = waiting
                waiting = false
                return result
            }
        }
        let gate = Gate()
        let server = ReplayServer()
        OfflineURLProtocol.handler = { request in
            if gate.take() {
                started.fulfill()
                _ = release.wait(timeout: .now() + 10)
            }
            return try server.respond(request)
        }
        first.networkChanged(available: true)
        await fulfillment(of: [started], timeout: 5)
        XCTAssertFalse(try XCTUnwrap(first.unsyncedWork).canDiscard)
        XCTAssertThrowsError(try first.discardBlockedWorkoutWrite(expectedID: confirmation.blockedID))
        XCTAssertEqual(first.pendingWorkoutWriteCount, 1)
        release.signal()
        await first.syncPendingWorkout()
        XCTAssertEqual(first.pendingWorkoutWriteCount, 0)
    }

    func testQueriesWaitForTheServerIDInsteadOfSendingALocalOne() async throws {
        let first = store()
        try seed(first)
        try await first.startSession()
        let localID = try XCTUnwrap(first.session?.id)
        XCTAssertTrue(localID.hasPrefix("local-"))
        let server = ReplayServer()
        server.failCreate = true
        OfflineURLProtocol.handler = { request in try server.respond(request) }
        first.networkChanged(available: true)
        await first.syncPendingWorkout()
        XCTAssertEqual(first.session?.id, localID, "The workout has no server id while its creation is queued")

        let link = await first.checkPartnerLink()
        XCTAssertNil(link)
        do {
            let _: [String] = try await first.featureQuery("sessionInvites:state", args: ["sessionId": localID])
            XCTFail("A local id must not reach the server")
        } catch {
            XCTAssertTrue((error as? ConvexError)?.isPendingSync == true)
        }
        XCTAssertFalse(server.calls.contains { $0.path == "sessionInvites:state" })

        server.failCreate = false
        await first.retrySync()
        let _: [String] = try await first.featureQuery("sessionInvites:state", args: ["sessionId": localID])
        XCTAssertEqual(server.calls.last?.path, "sessionInvites:state")
        XCTAssertEqual(server.calls.last?.args["sessionId"] as? String, "remote-session")
    }

    func testReauthenticationRestoresTheSameUsersPendingWorkout() async throws {
        let first = store(user: "athlete|old-auth-session")
        try seed(first)
        try await first.startSession()
        let restored = store(user: "athlete|new-auth-session")
        restored.networkChanged(available: false)
        try restored.restoreWorkoutJournal()
        XCTAssertNotNil(restored.session)
        XCTAssertEqual(restored.pendingWorkoutWriteCount, 1)
        XCTAssertEqual(first.workoutJournalAccountKey, restored.workoutJournalAccountKey)
    }

    func testUnreadableJournalIsKeptAndCannotBeOverwritten() async throws {
        let first = store()
        try seed(first)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let file = try XCTUnwrap(files.first)
        let corrupted = Data("damaged journal".utf8)
        try corrupted.write(to: file)
        let restored = store()
        XCTAssertThrowsError(try restored.restoreWorkoutJournal())
        do { try await restored.startSession(); XCTFail("Must not overwrite unreadable pending edits") } catch {}
        XCTAssertEqual(try Data(contentsOf: file), corrupted)
    }

    func testIDResolutionPreservesClientKeysAndDoesNotRewriteNoteText() throws {
        let write = try WorkoutJournal.Write("sessions:updateSet", ["setId": "local-set", "clientSetId": "local-set", "notes": "local-set"])
        let resolved = try write.resolved(using: ["local-set": "server-set"])
        XCTAssertEqual(resolved["setId"] as? String, "server-set")
        XCTAssertEqual(resolved["clientSetId"] as? String, "local-set")
        XCTAssertEqual(resolved["notes"] as? String, "local-set")
        XCTAssertThrowsError(try write.resolved(using: [:]))
    }
}

/// Minimal fake Convex server. Requests are restricted to a non-routable host.
private final class ReplayServer: @unchecked Sendable {
    var dropFirstInsertResponse = false
    var insertions = 0
    var clientIDs: Set<String> = []
    var metrics: [String: Any]?
    var archivedPlans: [String] = []
    var suggestedPlanID: String?
    /// Every function the app called, in order.
    var calls: [(path: String, args: [String: Any])] = []
    /// Makes `home:createSession` fail like a dropped connection.
    var failCreate = false
    func respond(_ request: URLRequest) throws -> [String: Any] {
        let body: Data
        if let data = request.httpBody { body = data }
        else if let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var data = Data(); var bytes = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let count = stream.read(&bytes, maxLength: bytes.count); if count <= 0 { break }; data.append(contentsOf: bytes.prefix(count)) }
            body = data
        } else { throw URLError(.badServerResponse) }
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let path = json["path"] as? String
        let args = json["args"] as? [String: Any] ?? [:]
        calls.append((path ?? "", args))
        if failCreate, path == "home:createSession" { throw URLError(.timedOut) }
        var value: Any = NSNull()
        switch path {
        case "plannedWorkouts:suggestedForSession":
            if let suggestedPlanID {
                value = ["id": suggestedPlanID, "title": "Upper body", "exercises": [
                    ["exerciseName": "Bench press", "sets": [["reps": 8, "weightLb": 135]]],
                ]]
            }
        case "plannedWorkouts:archiveMine":
            archivedPlans.append(try XCTUnwrap(args["plannedWorkoutId"] as? String))
        case "home:createSession": value = ["_id": "remote-session", "startedAt": args["startedAt"] ?? 1000]
        case "sessions:addExerciseToSession":
            XCTAssertEqual(args["sessionId"] as? String, "remote-session")
            value = ["sessionExerciseId": "remote-exercise", "inserted": true]
        case "sessions:insertEmptySet":
            XCTAssertEqual(args["sessionExerciseId"] as? String, "remote-exercise")
            let key = try XCTUnwrap(args["clientSetId"] as? String)
            if clientIDs.insert(key).inserted { insertions += 1 }
            if dropFirstInsertResponse { dropFirstInsertResponse = false; throw URLError(.timedOut) }
            value = ["setId": "remote-set", "order": 1]
        case "sessions:updateSet":
            XCTAssertEqual(args["setId"] as? String, "remote-set")
            metrics = args["metrics"] as? [String: Any]
            value = ["_id": "remote-set"]
        case "sessions:getMineByIdWithSets":
            var sets: [[String: Any]] = []
            if let metrics { sets = [["_id": "remote-set", "order": 1, "metrics": metrics]] }
            value = ["_id": "remote-session", "startedAt": 1000, "status": "active", "exercises": [["_id": "remote-exercise", "exerciseId": "bench", "exerciseName": "Bench press", "exerciseType": "barbell", "order": 1, "sets": sets]]]
        case "home:unfinishedSession": value = ["hasUnfinished": true, "session": ["id": "remote-session"]]
        default: value = []
        }
        return ["status": "success", "value": value]
    }
}

private final class OfflineURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> [String: Any])?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "offline-tests.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            guard let handler = Self.handler, let url = request.url else { throw URLError(.notConnectedToInternet) }
            let json = try handler(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: json))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
