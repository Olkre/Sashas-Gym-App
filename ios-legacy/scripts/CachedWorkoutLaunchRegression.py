"""Run the production launch cache/restoration/reconciliation against deterministic transport fixtures.
No account credentials, production defaults, server mutations or simulator data are used.
"""
from pathlib import Path
import subprocess
import tempfile
import uuid

root = Path(__file__).resolve().parents[2]
source = (root / 'ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift').read_text()

def section(start, end):
    return source[source.index(start):source.index(end, source.index(start))]

cache = section('private struct WorkoutDraftCache {', '\nstruct LinkedSessionExerciseUpdate')
suite = 'SGym.CachedWorkoutLaunchRegression.' + str(uuid.uuid4())
cache = cache.replace('group.com.oleksandrkre.sashasgymconvex', suite)
workout = (root / 'ios-legacy/SGym/Other/Workout/WorkoutModels.swift').read_text()
workout = workout[:workout.index('extension Array where Element == WorkoutExercise')] + workout[workout.index('struct WorkoutSet:'):workout.index('    var liftScore:')] + '}\n'
exercise = (root / 'ios-legacy/SGym/Other/Workout/ExerciseModels.swift').read_text().split('struct ExerciseOverviewResponse:')[0]
exercise += 'extension Exercise { var usesTimedMetrics: Bool { ["holds", "cardio", "activity"].contains(exerciseType) } }\n'
policy = (root / 'ios-legacy/SGym/Other/Workout/WorkoutLaunchPolicy.swift').read_text()
methods = section('    private var isCurrentWorkoutAccount:', '    private func clearLocalWorkoutSession(')
methods = methods.replace('    private ', '    ')
restore = section('    private func restoreWorkoutDraftIfNeeded()', '    private func saveWorkoutDraft()').replace('    private ', '    ')
check = section('    func checkAndRestoreActiveSession(', '    func resolveRestoredExercises()')
fresh = section('    var hasFreshActiveSession:', '    /// An in-progress workout')
fixtures = r'''
import Foundation
import CryptoKit
struct User { let id: String }
struct AuthStore {
    static var owner: String? = "owner"
    var cachedLaunchUser: User? { Self.owner.map { User(id: $0) } }
    init() {}
}
enum ConvexConfiguration { static var deploymentURL = URL(string: "https://test.convex.cloud")! }
struct ConvexEmptyArgs {}
struct ConvexSessionIdArgs { let sessionId: String }
struct UnfinishedSession { var id: String; var startedAt: Double; var status = "active" }
struct UnfinishedSessionResponse { var hasUnfinished: Bool; var session: UnfinishedSession? }
struct SavedGymSession { var id: String; var startedAt: Double; var status = "active"; var exercises: [SavedSessionExercise]? }
struct SavedSessionExercise { var id: String; var exerciseId = "exercise"; var exerciseName = "Squat"; var exerciseType: String? = "barbell"; var icon: String?; var sets: [SavedExerciseSet] = [] }
struct SavedExerciseSet {
    var id: String; var order = 0; var reps = "10"
    func workoutSet(for type: String?) -> WorkoutSet { WorkoutSet(reps: reps, remoteSetID: id) }
}
@MainActor final class Transport {
    var active: UnfinishedSessionResponse
    var detail: SavedGymSession
    var beforeReturn: ((String) async -> Void)?
    var offline = false
    var calls = 0
    init() {
        let now = Date().addingTimeInterval(-60).timeIntervalSince1970 * 1000
        active = .init(hasUnfinished: true, session: .init(id: "A", startedAt: now))
        detail = .init(id: "A", startedAt: now, exercises: [.init(id: "row", sets: [.init(id: "set")])])
    }
    func query<T, A>(path: String, args: A, authToken: String, as: T.Type) async throws -> T {
        calls += 1
        if offline { throw URLError(.notConnectedToInternet) }
        await beforeReturn?(path)
        return (path == "home:unfinishedSession" ? active as Any : detail as Any) as! T
    }
}
@MainActor final class Harness {
    let client = Transport()
    let cacheUserID = "owner"
    let cacheDeploymentURL = ConvexConfiguration.deploymentURL.absoluteString
    fileprivate let workoutDraftCache = WorkoutDraftCache(userID: "owner", deployment: ConvexConfiguration.deploymentURL.absoluteString)
    var workoutExercises: [WorkoutExercise] = []
    var exercises: [Exercise] = []
    var sessionStartDate: Date?
    var sessionEndDate: Date?
    var breakEndDate: Date?
    var breakDurationSeconds: TimeInterval = 180
    var lastSessionActivity: Date?
    var remoteSessionID: String?
    var remoteSessionCreationTask: Task<Void, Never>?
    var remoteExerciseTasks: [UUID: Task<Void, Never>] = [:]
    var setUpdateTasks: [UUID: Task<Void, Never>] = [:]
    var dirtySetIDs = Set<UUID>()
    var removedWorkoutExerciseIDs = Set<UUID>()
    var removedLinkedSessionExerciseIDs = Set<String>()
    var removedSetIDs = Set<UUID>()
    var removedRemoteSetIDs = Set<String>()
    var isEndingSession = false
    var isEditingCompletedSession = false
    var sessionReconciliationGeneration = UUID()
    var sessionRestorationGeneration = UUID()
    var sessionReplacementGeneration = UUID()
    var currentAuthToken: String?
    var didCheckActiveSession = false
    var scheduled: [UUID] = []
    func normalizedActiveWorkoutExercises(_ rows: [WorkoutExercise]) -> [WorkoutExercise] { rows }
    func saveWeeklyBodyMapWidgetState() {}
    func syncLiveActivity() {}
    func saveWorkoutDraft() {
        lastSessionActivity = Date()
        workoutDraftCache.save(workoutExercises: workoutExercises, sessionStartDate: sessionStartDate,
            breakEndDate: breakEndDate, breakDurationSeconds: breakDurationSeconds, remoteSessionID: remoteSessionID,
            pendingSetIDs: dirtySetIDs, removedRemoteSetIDs: removedRemoteSetIDs,
            removedRemoteExerciseIDs: removedLinkedSessionExerciseIDs)
    }
    func clearLocalWorkoutSession() {
        sessionReconciliationGeneration = UUID()
        workoutExercises = []; sessionStartDate = nil; remoteSessionID = nil
        workoutDraftCache.clear()
    }
    func scheduleSetUpdate(workoutExerciseID: UUID, setID: UUID) { scheduled.append(setID) }
    func syncWorkoutExercise(_ id: UUID) {}
    func rememberSetBaselineIfMissing(_ set: SavedExerciseSet) {}
    func removeRemoteSet(_ id: String) async {}
    func removeRemoteExercise(_ id: String) async {}
'''
store_source = (root / 'ios-legacy/SGym/Models/WorkoutSessionStore.swift').read_text()
store_method = store_source[store_source.index('    func applyRestoredWorkout('):store_source.index('    func setPlannedSuggestions(')]
row_fixture = r'''
struct AppCardItem { var id: UUID }
extension WorkoutExercise { var exerciseCardItem: AppCardItem { AppCardItem(id: id) } }
struct WorkoutRowsStorage {
    var sets: [WorkoutSet] = []
    var plannedSuggestions: [WorkoutSet] = []
    var areSuggestionsEnabled = false
    var historyMarker = "keep history"
    mutating func suppressContextualSuggestionsForPlan() { if !plannedSuggestions.isEmpty { areSuggestionsEnabled = false } }
}
@MainActor final class RowProjection {
    var rowsByExerciseID: [UUID: WorkoutRowsStorage] = [:]
    func storage(for card: AppCardItem) -> WorkoutRowsStorage { rowsByExerciseID[card.id] ?? WorkoutRowsStorage() }
    func save(_ storage: WorkoutRowsStorage, for card: AppCardItem) { rowsByExerciseID[card.id] = storage }
''' + store_method + "}\n"
tests = r'''
func expect(_ value: @autoclosure () -> Bool, _ message: String) {
    guard value() else { fatalError(message) }
}
@main struct Tests {
    @MainActor static func main() async throws {
        defer { UserDefaults().removePersistentDomain(forName: SUITE) }
        let now = Date()
        expect(WorkoutLaunchPolicy.canResume(startedAt: now.addingTimeInterval(-60), savedAt: now, now: now), "fresh")
        expect(WorkoutLaunchPolicy.canResume(startedAt: now.addingTimeInterval(-10*3600), savedAt: now, now: now), "long workout recently active")
        expect(!WorkoutLaunchPolicy.canResume(startedAt: now.addingTimeInterval(-10*3600), savedAt: now.addingTimeInterval(-6*3600), now: now), "stale")
        expect(!WorkoutLaunchPolicy.canResume(startedAt: now.addingTimeInterval(100), savedAt: now, now: now), "future start")
        expect(!WorkoutLaunchPolicy.canResume(startedAt: now, savedAt: now.addingTimeInterval(100), now: now), "future cache")
        let cache = WorkoutDraftCache(userID: "owner", deployment: ConvexConfiguration.deploymentURL.absoluteString)
        let initial = Harness()
        _ = await initial.checkAndRestoreActiveSession(authToken: "token")
        expect(initial.remoteSessionID == "A", "remote restore")
        let id = initial.workoutExercises[0].id
        let setID = initial.workoutExercises[0].sets[0].id
        initial.workoutExercises[0].sets[0].comment = "keep note"
        initial.dirtySetIDs.insert(setID)
        initial.saveWorkoutDraft()
        expect(cache.load()?.workoutExercises[0].sets[0].comment == "keep note", "native notes roundtrip")
        expect(WorkoutDraftCache(userID: "other", deployment: ConvexConfiguration.deploymentURL.absoluteString).load() == nil, "account isolation")
        expect(WorkoutDraftCache(userID: "owner", deployment: "https://prod.convex.cloud").load() == nil, "backend isolation")
        WorkoutDraftCache(userID: "other", deployment: ConvexConfiguration.deploymentURL.absoluteString).clear()
        expect(cache.load() != nil, "clear only own scope")
        let cached = Harness()
        cached.restoreWorkoutDraftIfNeeded()
        expect(cached.remoteSessionID == "A" && cached.workoutExercises[0].id == id, "synchronous cached restore")
        expect(cached.hasFreshActiveSession, "route eligible before network")
        cached.client.offline = true
        let offlineRestored = await cached.checkAndRestoreActiveSession(authToken: "token")
        expect(offlineRestored && cached.client.calls == 1, "offline cache survives; cache still checked remotely")
        cached.client.offline = false
        cached.client.detail.startedAt = initial.client.detail.startedAt
        _ = await cached.checkAndRestoreActiveSession(authToken: "token")
        expect(cached.workoutExercises[0].id == id && cached.workoutExercises[0].sets[0].id == setID, "stable native IDs")
        expect(cached.workoutExercises[0].sets[0].comment == "keep note" && cached.scheduled.contains(setID), "unsynced note retained and queued")

        cached.dirtySetIDs = []
        cached.client.beforeReturn = { path in
            if path == "sessions:getMineByIdWithSets" { cached.workoutExercises[0].sets[0].reps = "99" }
        }
        _ = await cached.checkAndRestoreActiveSession(authToken: "token")
        expect(cached.workoutExercises[0].sets[0].reps == "99", "late query cannot overwrite edits")
        cached.client.beforeReturn = { _ in AuthStore.owner = nil }
        cached.client.active = .init(hasUnfinished: false, session: nil)
        _ = await cached.checkAndRestoreActiveSession(authToken: "token")
        expect(cached.remoteSessionID == "A", "signed-out response ignored")
        AuthStore.owner = "owner"
        cached.client.beforeReturn = { _ in cached.sessionReconciliationGeneration = UUID() }
        _ = await cached.checkAndRestoreActiveSession(authToken: "token")
        expect(cached.remoteSessionID == "A", "superseded request ignored")
        cached.client.beforeReturn = { _ in cached.isEndingSession = true }
        _ = await cached.checkAndRestoreActiveSession(authToken: "token")
        expect(cached.remoteSessionID == "A", "finish in flight protected")
        cached.isEndingSession = false
        cached.client.beforeReturn = nil
        _ = await cached.checkAndRestoreActiveSession(authToken: "token")
        expect(cached.remoteSessionID == nil && cache.load() == nil, "remote end clears scoped cache")

        let replacement = Harness()
        _ = await replacement.checkAndRestoreActiveSession(authToken: "token")
        let generation = replacement.sessionReplacementGeneration
        replacement.client.active.session?.id = "B"
        replacement.client.detail.id = "B"
        _ = await replacement.checkAndRestoreActiveSession(authToken: "token")
        expect(replacement.remoteSessionID == "B" && replacement.sessionReplacementGeneration != generation, "replacement adopts new identity")
        replacement.client.active.session?.startedAt = Date().addingTimeInterval(-6*3600).timeIntervalSince1970*1000
        replacement.client.active.session?.id = "old"
        _ = await replacement.checkAndRestoreActiveSession(authToken: "token")
        expect(replacement.remoteSessionID == nil, "stale remote is not reopened or mutated")

        let rows = RowProjection()
        let nativeWorkout = initial.workoutExercises[0]
        var storage = WorkoutRowsStorage()
        let ghost = WorkoutSet(isGhostDraft: true)
        storage.sets = [ghost]
        rows.rowsByExerciseID[nativeWorkout.id] = storage
        rows.rowsByExerciseID[UUID()] = storage
        rows.applyRestoredWorkout([nativeWorkout])
        expect(rows.rowsByExerciseID.count == 1, "removed exercise row cache pruned")
        expect(rows.rowsByExerciseID[nativeWorkout.id]?.sets.first?.id == nativeWorkout.sets[0].id, "row projection refreshed from authoritative native sets")
        expect(rows.rowsByExerciseID[nativeWorkout.id]?.sets.last?.id == ghost.id, "ghost editor identity retained")
        expect(rows.rowsByExerciseID[nativeWorkout.id]?.historyMarker == "keep history" && rows.rowsByExerciseID[nativeWorkout.id]?.areSuggestionsEnabled == false, "history and suggestion preference retained")

        let stable = Harness()
        _ = await stable.checkAndRestoreActiveSession(authToken: "token")
        stable.workoutExercises[0].remoteSessionExerciseID = nil
        let unlinkedID = stable.workoutExercises[0].id
        _ = await stable.checkAndRestoreActiveSession(authToken: "token")
        expect(stable.workoutExercises.count == 1 && stable.workoutExercises[0].id == unlinkedID, "server exercise creation acknowledged after cached launch without duplicate")
        let stableGeneration = stable.sessionRestorationGeneration
        _ = await stable.checkAndRestoreActiveSession(authToken: "token")
        expect(stable.sessionRestorationGeneration == stableGeneration, "identical response preserves UI identity")
        stable.removedRemoteSetIDs.insert("set")
        stable.workoutExercises[0].sets = [WorkoutSet()]
        stable.saveWorkoutDraft()
        let deleted = Harness()
        deleted.restoreWorkoutDraftIfNeeded()
        _ = await deleted.checkAndRestoreActiveSession(authToken: "token")
        expect(!deleted.workoutExercises[0].sets.contains { $0.remoteSetID == "set" }, "pending deletion never resurrected")
        deleted.client.beforeReturn = { _ in AuthStore.owner = "other" }
        deleted.client.active = .init(hasUnfinished: false, session: nil)
        _ = await deleted.checkAndRestoreActiveSession(authToken: "token")
        expect(deleted.remoteSessionID == "A", "account switch response ignored")
        AuthStore.owner = "owner"
        deleted.client.beforeReturn = { _ in ConvexConfiguration.deploymentURL = URL(string: "https://other.convex.cloud")! }
        _ = await deleted.checkAndRestoreActiveSession(authToken: "token")
        expect(deleted.remoteSessionID == "A", "backend switch response ignored")
        ConvexConfiguration.deploymentURL = URL(string: "https://test.convex.cloud")!
        cache.clear()

        let endedDuringFetch = Harness()
        _ = await endedDuringFetch.checkAndRestoreActiveSession(authToken: "token")
        endedDuringFetch.client.detail.status = "completed"
        _ = await endedDuringFetch.checkAndRestoreActiveSession(authToken: "token")
        expect(endedDuringFetch.remoteSessionID == nil, "end between queries clears snapshot")
        let cancelled = Harness()
        cancelled.client.beforeReturn = { _ in withUnsafeCurrentTask { $0?.cancel() } }
        let task = Task { try await cancelled.restoreUnfinishedSessionIfNeeded(authToken: "token") }
        try await task.value
        expect(cancelled.remoteSessionID == nil, "cancelled request cannot restore session")
        cache.clear()
        let defaults = UserDefaults(suiteName: SUITE)!
        defaults.set(Data("unowned".utf8), forKey: "unfinished_workout_draft_v2")
        expect(cache.load() == nil, "unowned legacy never adopted")
        initial.saveWorkoutDraft()
        let key = defaults.dictionaryRepresentation().keys.first { $0.hasPrefix("unfinished_workout_draft_v3_") }!
        let stale = WorkoutDraftCache.Draft(workoutExercises: initial.workoutExercises,
            sessionStartDate: now.addingTimeInterval(-8*3600), breakEndDate: nil,
            breakDurationSeconds: 180, remoteSessionID: "A", savedAt: now.addingTimeInterval(-6*3600))
        defaults.set(try JSONEncoder().encode(stale), forKey: key)
        expect(cache.load() == nil, "stale stored snapshot ignored")
        defaults.set(Data("corrupt".utf8), forKey: key)
        expect(cache.load() == nil, "corrupt stored snapshot ignored")
        print("Cached workout launch regression passed: scope, freshness, immediate restore, offline, ended/replaced, edits, lifecycle, auth and cancellation")
    }
}
'''.replace('SUITE', '"' + suite + '"')
with tempfile.TemporaryDirectory(prefix='sgym-cached-launch-') as directory:
    path = Path(directory)
    swift = path / 'Regression.swift'
    swift.write_text(exercise + workout + policy + cache + fixtures + fresh + restore + check + methods + '\n}\n' + row_fixture + tests)
    sdk = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip()
    subprocess.run(['swiftc', '-sdk', sdk, '-parse-as-library', str(swift), '-o', str(path / 'regression')], check=True)
    subprocess.run([str(path / 'regression')], check=True, cwd=root)
