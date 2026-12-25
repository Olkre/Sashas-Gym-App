import CryptoKit
import Combine
import Foundation
import WidgetKit

private enum WeeklyBodyMapWidgetStore {
    static func prepare(for ownerID: String) {
        guard let defaults = UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup),
              let data = defaults.data(forKey: WeeklyBodyMapStorage.snapshotKey),
              let snapshot = try? JSONDecoder().decode(WeeklyBodyMapSnapshot.self, from: data),
              snapshot.ownerID != ownerID else {
            return
        }

        defaults.removeObject(forKey: WeeklyBodyMapStorage.snapshotKey)
        defaults.removeObject(forKey: WeeklyBodyMapStorage.legacyMuscleKey)
        defaults.removeObject(forKey: WeeklyBodyMapStorage.legacyRecommendationsKey)
        reloadWidgets()
    }

    static func save(
        ownerID: String,
        muscles muscleItems: [MuscleUsageSummaryItem]?,
        recommendations recommendationItems: [WeeklyTargetItem],
        activeWorkoutExercises: [WorkoutExercise],
        streak: Int,
        recentWorkoutTitle: String?
    ) {
        guard let defaults = UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup) else { return }
        let selectedActivityColor = UserDefaults.standard.string(forKey: ActivityColorSettings.higherKey)
            ?? ActivityColorSettings.defaultHigherHex
        let activityColorChanged = WeeklyBodyMapStorage.saveActivityColor(selectedActivityColor, in: defaults)

        let activeSetCounts = WeeklyTargetSessionProgress.sessionSetCounts(in: activeWorkoutExercises)
        var muscles = (muscleItems ?? []).map {
            WeeklyBodyMapSnapshot.Muscle(name: $0.name, sets: $0.sets)
        }
        var muscleIndexByName: [String: Int] = [:]
        for index in muscles.indices {
            muscleIndexByName[normalized(muscles[index].name)] = index
        }

        for activeMuscle in activeSetCounts.sorted(by: { $0.key < $1.key }) {
            if let index = muscleIndexByName[activeMuscle.key] {
                let existing = muscles[index]
                muscles[index] = WeeklyBodyMapSnapshot.Muscle(
                    name: existing.name,
                    sets: existing.sets + activeMuscle.value.sets
                )
            } else {
                muscleIndexByName[activeMuscle.key] = muscles.count
                muscles.append(WeeklyBodyMapSnapshot.Muscle(
                    name: activeMuscle.value.name,
                    sets: activeMuscle.value.sets
                ))
            }
        }

        let recommendations = recommendationItems
            .filter { $0.id != "all" }
            .map {
                let activeSets = activeSetCounts[normalized($0.name)]?.sets ?? 0
                return WeeklyBodyMapSnapshot.Recommendation(
                    name: $0.name,
                    currentSets: $0.currentSets + activeSets,
                    targetSets: $0.targetSets,
                    lastTrainedAt: $0.lastTrainedAt
                )
            }

        let now = Date()
        let snapshot = WeeklyBodyMapSnapshot(
            ownerID: ownerID,
            generatedAt: now,
            weekStart: WeeklyBodyMapSnapshot.weekStart(for: now),
            muscles: muscles,
            recommendations: recommendations
        )
        let existingSnapshot = defaults.data(forKey: WeeklyBodyMapStorage.snapshotKey)
            .flatMap { try? JSONDecoder().decode(WeeklyBodyMapSnapshot.self, from: $0) }
        let insights = TrainingWidgetInsights(
            streak: streak,
            lastWorkoutTitle: recentWorkoutTitle,
            leastTrainedMuscles: recommendations
                .sorted {
                    if $0.currentSets != $1.currentSets { return $0.currentSets < $1.currentSets }
                    return ($0.lastTrainedAt ?? 0) < ($1.lastTrainedAt ?? 0)
                }
                .prefix(3)
                .map(\.name)
        )
        let existingInsights = defaults.data(forKey: WeeklyBodyMapStorage.trainingInsightsKey)
            .flatMap { try? JSONDecoder().decode(TrainingWidgetInsights.self, from: $0) }

        guard activityColorChanged
                || existingSnapshot?.ownerID != snapshot.ownerID
                || existingSnapshot?.weekStart != snapshot.weekStart
                || existingSnapshot?.muscles != snapshot.muscles
                || existingSnapshot?.recommendations != snapshot.recommendations
                || existingInsights != insights,
              let snapshotData = try? JSONEncoder().encode(snapshot) else {
            return
        }

        // One payload prevents the widget from combining muscles from one
        // refresh with recommendations from another.
        defaults.set(snapshotData, forKey: WeeklyBodyMapStorage.snapshotKey)
        defaults.removeObject(forKey: WeeklyBodyMapStorage.legacyMuscleKey)
        defaults.removeObject(forKey: WeeklyBodyMapStorage.legacyRecommendationsKey)
        if let insightData = try? JSONEncoder().encode(insights) {
            defaults.set(insightData, forKey: WeeklyBodyMapStorage.trainingInsightsKey)
        }
        reloadWidgets()
    }

    static func reloadWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyBodyMapWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyTrainingLockScreenWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "TrainingStreakLockScreenWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "LeastTrainedLockScreenWidget")
    }

    private static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

// MARK: - Home Cache

private struct HomeStateCache {
    private static let legacyKey = "cached_home_state_v1"
    private static let keyPrefix = "cached_home_state_v2"

    struct Snapshot: Codable {
        let exercises: [Exercise]
        let recentSessions: [RecentSession]
        let calendarSummary: CalendarSummary?
        let muscleUsageSummary: [MuscleUsageSummaryItem]?
        let communityActivity: [CommunityActivity]?
        let weeklyTargets: [WeeklyTargetItem]?
        let cachedAt: Date
    }

    static func load(userID: String) -> Snapshot? {
        let defaults = UserDefaults.standard
        let scopedKey = key(for: userID)

        if let data = defaults.data(forKey: scopedKey),
           let snapshot = decode(data) {
            return snapshot
        }

        // The legacy cache belonged to the last signed-in user. Claim it once
        // for that user, then keep all future snapshots account-scoped.
        guard let legacyData = defaults.data(forKey: legacyKey),
              let snapshot = decode(legacyData) else {
            return nil
        }
        defaults.set(legacyData, forKey: scopedKey)
        defaults.removeObject(forKey: legacyKey)
        return snapshot
    }

    private static func decode(_ data: Data) -> Snapshot? {
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              !snapshot.exercises.isEmpty else {
            return nil
        }
        return snapshot
    }

    static func loadExercises(userID: String) -> [Exercise]? {
        load(userID: userID)?.exercises
    }

    static func save(
        userID: String,
        exercises: [Exercise],
        recentSessions: [RecentSession],
        calendarSummary: CalendarSummary?,
        muscleUsageSummary: [MuscleUsageSummaryItem]?,
        communityActivity: [CommunityActivity] = [],
        weeklyTargets: [WeeklyTargetItem] = []
    ) {
        let snapshot = Snapshot(
            exercises: exercises,
            recentSessions: recentSessions,
            calendarSummary: calendarSummary,
            muscleUsageSummary: muscleUsageSummary,
            communityActivity: communityActivity,
            weeklyTargets: weeklyTargets,
            cachedAt: Date()
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: key(for: userID))
    }

    static func saveExercises(_ exercises: [Exercise], userID: String) {
        guard !exercises.isEmpty else { return }

        let current = load(userID: userID)
        save(
            userID: userID,
            exercises: exercises,
            recentSessions: current?.recentSessions ?? [],
            calendarSummary: current?.calendarSummary,
            muscleUsageSummary: current?.muscleUsageSummary,
            communityActivity: current?.communityActivity ?? [],
            weeklyTargets: current?.weeklyTargets ?? []
        )
    }

    private static func key(for userID: String) -> String {
        "\(keyPrefix).\(userID)"
    }
}

// MARK: - Workout Draft Cache

private struct WorkoutDraftCache {
    private let defaults: UserDefaults?
    private let key: String

    init(userID: String, deployment: String) {
        defaults = UserDefaults(suiteName: "group.com.oleksandrkre.sashasgymconvex")
        let scope = deployment + "|" + userID
        let hash = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        key = "unfinished_workout_draft_v3_" + hash
    }

    struct Draft: Codable {
        let workoutExercises: [WorkoutExercise]
        let sessionStartDate: Date?
        let breakEndDate: Date?
        let breakDurationSeconds: TimeInterval
        let remoteSessionID: String?
        let savedAt: Date
        var pendingSetIDs: Set<UUID>? = nil
        var removedRemoteSetIDs: Set<String>? = nil
        var removedRemoteExerciseIDs: Set<String>? = nil
    }

    func load() -> Draft? {
        // v1/v2 snapshots had no owner. Never adopt another account's draft.
        guard let data = defaults?.data(forKey: key),
              let draft = try? JSONDecoder().decode(Draft.self, from: data),
              WorkoutLaunchPolicy.canResume(startedAt: draft.sessionStartDate, savedAt: draft.savedAt) else {
            return nil
        }
        return draft
    }

    func save(
        workoutExercises: [WorkoutExercise],
        sessionStartDate: Date?,
        breakEndDate: Date?,
        breakDurationSeconds: TimeInterval,
        remoteSessionID: String?,
        pendingSetIDs: Set<UUID> = [],
        removedRemoteSetIDs: Set<String> = [],
        removedRemoteExerciseIDs: Set<String> = []
    ) {
        guard sessionStartDate != nil else { clear(); return }
        let draft = Draft(
            workoutExercises: workoutExercises,
            sessionStartDate: sessionStartDate,
            breakEndDate: breakEndDate,
            breakDurationSeconds: breakDurationSeconds,
            remoteSessionID: remoteSessionID,
            savedAt: Date(),
            pendingSetIDs: pendingSetIDs,
            removedRemoteSetIDs: removedRemoteSetIDs,
            removedRemoteExerciseIDs: removedRemoteExerciseIDs
        )
        guard let data = try? JSONEncoder().encode(draft) else { return }
        defaults?.set(data, forKey: key)
    }

    func clear() { defaults?.removeObject(forKey: key) }
}

struct LinkedSessionExerciseUpdate {
    var added: [WorkoutExercise] = []
    var removed: [WorkoutExercise] = []
}

struct SyncedSetBaseline {
    var metrics: ConvexSetMetrics
    var notes: String
}

struct PlannedWorkoutApplication {
    var added: [WorkoutExercise] = []
    var updatedSuggestions: [WorkoutExercise.ID: [WorkoutSet]] = [:]
    var matchedExerciseCount = 0

    var didApply: Bool {
        matchedExerciseCount > 0
    }
}

@MainActor
final class ExerciseHomeViewModel: ObservableObject {
    @Published private(set) var exercises: [Exercise] = []
    @Published private(set) var recentSessions: [RecentSession] = [] {
        didSet { saveWeeklyBodyMapWidgetState() }
    }
    @Published private(set) var calendarSummary: CalendarSummary? {
        didSet { saveWeeklyBodyMapWidgetState() }
    }
    @Published private(set) var muscleUsageSummary: [MuscleUsageSummaryItem]? {
        didSet {
            saveWeeklyBodyMapWidgetState()
            syncBrowsedMuscleUsageWithCurrentWeekIfNeeded()
        }
    }
    /// Muscle map for the week currently selected in the home calendar.
    /// Falls back to `muscleUsageSummary` while browsing the current week.
    @Published private(set) var browsedMuscleUsageSummary: [MuscleUsageSummaryItem]?
    @Published private(set) var browsedWeekStart: Date = Calendar.current.startOfWeek(containing: Date())
    @Published private(set) var communityActivity: [CommunityActivity] = []
    @Published private(set) var communityRanks: [String: Int] = [:]
    @Published private(set) var weeklyTargets: [WeeklyTargetItem] = [] {
        didSet { scheduleLiveWeeklyTargetRefresh() }
    }
    /// Weekly targets shown on Home, including in-progress session sets when browsing the current week.
    @Published private(set) var displayedWeeklyTargets: [WeeklyTargetItem] = []
    @Published private(set) var workoutExercises: [WorkoutExercise] = [] {
        didSet { scheduleLiveWeeklyTargetRefresh() }
    }
    @Published private(set) var isLoading = false
    @Published private(set) var isSessionStatusLoaded = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var sessionStartDate: Date?
    /// When set, the current cover is editing a completed history session in place.
    @Published private(set) var sessionEndDate: Date?
    @Published private(set) var breakEndDate: Date?
    @Published var breakDurationSeconds: TimeInterval = 180 {
        didSet {
            saveWorkoutDraft()
            syncLiveActivity()
        }
    }

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)
    private var removedRemoteSetIDs = Set<String>()
    private let cacheDeploymentURL: String
    private let workoutDraftCache: WorkoutDraftCache
    @Published private(set) var sessionRestorationGeneration = UUID()
    @Published private(set) var sessionReplacementGeneration = UUID()
    private var sessionReconciliationGeneration = UUID()
    private var lastSessionActivity: Date?
    private let cacheUserID: String
    let exerciseHistory: ExerciseHistoryCache<ExerciseProgressResponse>
    private var allowsHistoryPreloading = true
    private let liveActivityController = WorkoutLiveActivityController()
    private var removedLinkedSessionExerciseIDs: Set<String> = []
    private var currentAuthToken: String?
    @Published private(set) var remoteSessionID: String?
    private var isRefreshingRemoteSessionExercises = false

    private func saveWeeklyBodyMapWidgetState() {
        WeeklyBodyMapWidgetStore.save(
            ownerID: cacheUserID,
            muscles: muscleUsageSummary,
            recommendations: weeklyTargets,
            activeWorkoutExercises: workoutExercises,
            streak: calendarSummary?.streak ?? 0,
            recentWorkoutTitle: recentSessions.first?.titleText
        )
    }

    private func shouldIncludeLiveSessionInWeeklyTargets() -> Bool {
        !isEditingCompletedSession && isBrowsingCurrentWeek && (sessionStartDate != nil || !workoutExercises.isEmpty)
    }

    /// Recompute Home weekly targets from the active session without blocking exercise edits.
    private func scheduleLiveWeeklyTargetRefresh() {
        liveWeeklyTargetRefreshTask?.cancel()

        guard shouldIncludeLiveSessionInWeeklyTargets(), !weeklyTargets.isEmpty else {
            displayedWeeklyTargets = weeklyTargets
            scheduleWeeklyBodyMapWidgetSave()
            return
        }

        liveWeeklyTargetRefreshTask = Task {
            // Coalesce rapid set/exercise changes so add/remove stays responsive.
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }

            let baseTargets = weeklyTargets
            let exercises = workoutExercises
            let sessionCounts = WeeklyTargetSessionProgress.sessionSetCounts(in: exercises).mapValues(\.sets)
            displayedWeeklyTargets = WeeklyTargetSessionProgress.mergedWeeklyTargetItems(
                base: baseTargets,
                sessionCountsByCategory: sessionCounts
            )
            scheduleWeeklyBodyMapWidgetSave()
        }
    }

    private var weeklyBodyMapWidgetSaveTask: Task<Void, Never>?

    private func scheduleWeeklyBodyMapWidgetSave() {
        weeklyBodyMapWidgetSaveTask?.cancel()
        weeklyBodyMapWidgetSaveTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            saveWeeklyBodyMapWidgetState()
        }
    }

    /// Re-requests the current widget timeline after an explicit user refresh.
    /// WidgetKit can still coalesce requests to protect battery life.
    func reloadWeeklyBodyMapWidget() {
        saveWeeklyBodyMapWidgetState()
        WeeklyBodyMapWidgetStore.reloadWidgets()
    }
    private var remoteSessionCreationTask: Task<String, Error>?
    private var remoteExerciseTasks: [WorkoutExercise.ID: Task<String, Error>] = [:]
    private var remoteSetCreationTasks: [WorkoutSet.ID: Task<String, Error>] = [:]
    private var setUpdateTasks: [WorkoutSet.ID: Task<Void, Never>] = [:]
    private var setUpdateGenerations: [WorkoutSet.ID: UUID] = [:]
    /// Sets edited locally since their last successful remote update.
    /// Finalization retries these sets, while avoiding a second write for
    /// unchanged sets that were already synchronized during the workout.
    private var dirtySetIDs = Set<WorkoutSet.ID>()
    /// Last metrics this phone believes the server had, keyed by remote set id.
    private var syncedSetBaselines: [String: SyncedSetBaseline] = [:]
    private var pendingWorkoutFlushTask: Task<Void, Never>?
    private var workoutDraftSaveTask: Task<Void, Never>?
    private var liveActivitySyncTask: Task<Void, Never>?
    private var isEndingSession = false
    private var removedWorkoutExerciseIDs = Set<WorkoutExercise.ID>()
    private var removedSetIDs = Set<WorkoutSet.ID>()
    private var homeRefreshFailures: [String] = []
    private var didEncounterUnauthenticatedRefreshFailure = false
    private var didCheckActiveSession = false
    private var browsedMuscleUsageTask: Task<Void, Never>?
    private var homeRefreshGeneration = UUID()
    private var liveWeeklyTargetRefreshTask: Task<Void, Never>?

    static func hasCachedLaunchSession(cacheUserID: String) -> Bool {
        WorkoutDraftCache(userID: cacheUserID, deployment: ConvexConfiguration.deploymentURL.absoluteString).load() != nil
    }

    init(cacheUserID: String) {
        self.cacheUserID = cacheUserID
        cacheDeploymentURL = ConvexConfiguration.deploymentURL.absoluteString
        workoutDraftCache = WorkoutDraftCache(userID: cacheUserID, deployment: ConvexConfiguration.deploymentURL.absoluteString)
        let scope = ConvexConfiguration.deploymentURL.absoluteString + "|" + cacheUserID
        let scopeHash = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ExerciseHistory", isDirectory: true)
            .appendingPathComponent(scopeHash, isDirectory: true)
        exerciseHistory = ExerciseHistoryCache(directory: directory)
        Task { [exerciseHistory] in await exerciseHistory.restore() }
        WeeklyBodyMapWidgetStore.prepare(for: cacheUserID)

        // Apply the last complete dashboard snapshot before the first screen
        // renders. Network requests later refresh these values in place.
        if let cachedHomeState = HomeStateCache.load(userID: cacheUserID) {
            applyCachedHomeState(cachedHomeState)
        }

        browsedMuscleUsageSummary = muscleUsageSummary

        // Restore unfinished workouts before the first screen is rendered,
        // including after a force quit.
        restoreWorkoutDraftIfNeeded()
    }

    var isBrowsingCurrentWeek: Bool {
        Calendar.current.isDate(
            browsedWeekStart,
            equalTo: Calendar.current.startOfWeek(containing: Date()),
            toGranularity: .day
        )
    }

    var displayedMuscleUsageSummary: [MuscleUsageSummaryItem]? {
        isBrowsingCurrentWeek ? muscleUsageSummary : browsedMuscleUsageSummary
    }

    var muscleMapPeriodLabel: String {
        guard !isBrowsingCurrentWeek else {
            return "This week"
        }

        return "Week of \(browsedWeekStart.formatted(.dateTime.month(.abbreviated).day()))"
    }

    func selectWeek(_ weekStart: Date, authToken: String?) {
        let normalizedWeekStart = Calendar.current.startOfWeek(containing: weekStart)
        let weekChanged = !Calendar.current.isDate(normalizedWeekStart, inSameDayAs: browsedWeekStart)
        browsedWeekStart = normalizedWeekStart

        if isBrowsingCurrentWeek {
            browsedMuscleUsageTask?.cancel()
            browsedMuscleUsageTask = nil
            browsedMuscleUsageSummary = muscleUsageSummary
            scheduleLiveWeeklyTargetRefresh()
            return
        }

        scheduleLiveWeeklyTargetRefresh()

        guard weekChanged || browsedMuscleUsageSummary == nil else {
            return
        }

        browsedMuscleUsageSummary = nil
        browsedMuscleUsageTask?.cancel()
        browsedMuscleUsageTask = Task {
            await loadBrowsedMuscleUsage(for: normalizedWeekStart, authToken: authToken)
        }
    }

    var totalSetCount: Int {
        workoutExercises.reduce(0) { $0 + $1.sets.count }
    }

    var hasFreshActiveSession: Bool {
        guard let sessionStartDate else {
            return false
        }

        return !isEditingCompletedSession && WorkoutLaunchPolicy.canResume(
            startedAt: sessionStartDate, savedAt: lastSessionActivity ?? sessionStartDate
        )
    }

    /// An in-progress workout the coach can add a plan to. Editing a finished
    /// session is a separate mode and does not count.
    var hasActiveUnfinishedWorkout: Bool {
        hasFreshActiveSession && !isEditingCompletedSession
    }

    /// True while adjusting a finished workout without reopening it as live.
    var isEditingCompletedSession: Bool {
        sessionEndDate != nil && remoteSessionID != nil
    }

    func clearErrorMessage() {
        errorMessage = nil
    }

    func loadExercises(
        authToken: String? = nil,
        refreshAuthToken: (() async -> String?)? = nil
    ) async {
        let refreshGeneration = UUID()
        homeRefreshGeneration = refreshGeneration
        currentAuthToken = authToken
        exerciseHistory.stopPreloading()
        isSessionStatusLoaded = false
        homeRefreshFailures.removeAll()
        didEncounterUnauthenticatedRefreshFailure = false

        let cachedHomeState = HomeStateCache.load(userID: cacheUserID)
        if exercises.isEmpty, let cached = cachedHomeState {
            applyCachedHomeState(cached)
        } else if exercises.isEmpty, let cachedExercises = HomeStateCache.loadExercises(userID: cacheUserID) {
            exercises = cachedExercises
        }
        restoreWorkoutDraftIfNeeded()

        isLoading = exercises.isEmpty

        do {
            guard let authToken else {
                let refreshedExercises: [Exercise]? = try? await client.query(
                    path: "exercises:listAllExercisesWithCategoriesAndActivations",
                    as: [Exercise].self
                )
                guard homeRefreshGeneration == refreshGeneration else { return }
                if let refreshedExercises {
                    exercises = refreshedExercises
                    HomeStateCache.saveExercises(refreshedExercises, userID: cacheUserID)
                }
                if let cachedHomeState {
                    recentSessions = cachedHomeState.recentSessions
                    calendarSummary = cachedHomeState.calendarSummary
                    muscleUsageSummary = cachedHomeState.muscleUsageSummary
                }
                errorMessage = nil
                isLoading = false
                isSessionStatusLoaded = true
                return
            }

            async let fetchedCategories = loadOptional("exercise library", generation: refreshGeneration) {
                try await client.query(
                    path: "sessions:getExercisesByCategory",
                    args: ConvexEmptyArgs(),
                    authToken: authToken,
                    as: [ExerciseCategoryResponse].self
                )
            }
            async let fetchedSessions = loadOptional("recent sessions", generation: refreshGeneration) {
                try await client.query(
                    path: "home:recentSessions",
                    args: ConvexLimitArgs(limit: 8),
                    authToken: authToken,
                    as: RecentSessionList.self
                )
            }
            async let fetchedCalendar = loadOptional("calendar summary", generation: refreshGeneration) {
                try await client.query(
                    path: "home:calendarSummary",
                    args: ConvexCalendarSummaryArgs(
                        days: 180,
                        timeZone: TimeZone.current.identifier
                    ),
                    authToken: authToken,
                    as: CalendarSummary.self
                )
            }
            async let fetchedMuscles = loadOptional("muscle usage", generation: refreshGeneration) {
                try await client.query(
                    path: "home:muscleUsageSummary",
                    args: ConvexMuscleUsageSummaryArgs(
                        weekAnchor: nil,
                        timeZone: TimeZone.current.identifier
                    ),
                    authToken: authToken,
                    as: [MuscleUsageSummaryItem].self
                )
            }
            async let fetchedActivity = loadOptional("community activity", generation: refreshGeneration) {
                try await client.query(
                    path: "home:activityFeed",
                    args: ConvexActivityFeedArgs(limit: 20, timeZone: TimeZone.current.identifier),
                    authToken: authToken,
                    as: [CommunityActivity].self
                )
            }
            async let fetchedLeaderboard = loadOptional("leaderboard", generation: refreshGeneration) {
                try await client.query(
                    path: "home:leaderboard",
                    args: ConvexEmptyArgs(),
                    authToken: authToken,
                    as: [LeaderboardEntry].self
                )
            }
            async let fetchedWeeklyTargets = loadOptional("weekly targets", generation: refreshGeneration) {
                try await client.query(
                    path: "home:recommendedToTrain",
                    args: ConvexEmptyArgs(),
                    authToken: authToken,
                    as: [WeeklyTargetItem].self
                )
            }

            let refreshedCategories = await fetchedCategories
            let refreshedSessions = await fetchedSessions
            let refreshedCalendar = await fetchedCalendar
            let refreshedMuscles = await fetchedMuscles
            let refreshedActivity = await fetchedActivity
            let refreshedLeaderboard = await fetchedLeaderboard
            let refreshedWeeklyTargets = await fetchedWeeklyTargets
            guard homeRefreshGeneration == refreshGeneration else { return }

            if didEncounterUnauthenticatedRefreshFailure,
               let refreshedAuthToken = await refreshAuthToken?(),
               refreshedAuthToken != authToken {
                guard homeRefreshGeneration == refreshGeneration else { return }
                await loadExercises(authToken: refreshedAuthToken, refreshAuthToken: nil)
                return
            }

            if let refreshedCategories {
                exercises = Self.exercisesSortedByLastUsed(from: refreshedCategories)
                HomeStateCache.saveExercises(exercises, userID: cacheUserID)
            }

            if let refreshedSessions {
                recentSessions = refreshedSessions.sessions
            }
            if let refreshedCalendar {
                calendarSummary = refreshedCalendar
            }
            if let refreshedMuscles {
                muscleUsageSummary = refreshedMuscles
            }
            if let refreshedActivity {
                communityActivity = refreshedActivity
            }
            if let refreshedLeaderboard {
                communityRanks = Dictionary(
                    uniqueKeysWithValues: refreshedLeaderboard.compactMap { entry in
                        guard let rank = entry.rank, (1...5).contains(rank) else { return nil }
                        return (entry.userId, rank)
                    }
                )
            }
            if let refreshedWeeklyTargets {
                weeklyTargets = refreshedWeeklyTargets
            }

            if !isBrowsingCurrentWeek {
                let weekStart = browsedWeekStart
                await loadBrowsedMuscleUsage(for: weekStart, authToken: authToken)
                guard homeRefreshGeneration == refreshGeneration else { return }
            }

            if refreshedCategories != nil || refreshedSessions != nil || refreshedCalendar != nil || refreshedMuscles != nil || refreshedActivity != nil || refreshedWeeklyTargets != nil {
                HomeStateCache.save(
                    userID: cacheUserID,
                    exercises: exercises,
                    recentSessions: recentSessions,
                    calendarSummary: calendarSummary,
                    muscleUsageSummary: muscleUsageSummary,
                    communityActivity: communityActivity,
                    weeklyTargets: weeklyTargets
                )
            }

            // Restore session after exercises are ready (needed for name lookup).
            if !didCheckActiveSession {
                do {
                    try await restoreUnfinishedSessionIfNeeded(authToken: authToken)
                } catch {
                    if Self.isUnauthenticatedError(error),
                        let refreshedAuthToken = await refreshAuthToken?(),
                       refreshedAuthToken != authToken {
                        guard homeRefreshGeneration == refreshGeneration else { return }
                        await loadExercises(authToken: refreshedAuthToken, refreshAuthToken: nil)
                        return
                    }
                    throw error
                }
            } else {
                resolveRestoredExercises()
            }
            // Individual dashboard requests are best-effort: cached data keeps the
            // home screen usable, and `errorMessage` also drives the session alert.
            // Do not turn a background refresh failure into a transient modal alert.
            if homeRefreshFailures.isEmpty || !exercises.isEmpty {
                errorMessage = nil
            } else {
                errorMessage = "Could not refresh \(homeRefreshFailures.joined(separator: ", "))."
            }
        } catch {
            guard homeRefreshGeneration == refreshGeneration else { return }
            errorMessage = error.localizedDescription
        }

        guard homeRefreshGeneration == refreshGeneration else { return }
        isLoading = false
        isSessionStatusLoaded = true
        preloadExerciseHistory()
    }

    func setHistoryPreloadingEnabled(_ enabled: Bool) {
        allowsHistoryPreloading = enabled
        if enabled { preloadExerciseHistory() } else { exerciseHistory.stopPreloading() }
    }

    func preloadExerciseHistory() {
        guard allowsHistoryPreloading, !isEndingSession, let authToken = currentAuthToken else { return }
        let ids = ExerciseHistoryPreloadPlanner.rankedIDs(
            candidates: exercises.filter { !$0.isArchived }.map {
                .init(id: $0.id, category: $0.primaryMuscleCategoryName ?? "Other",
                      recentSessionCount: $0.recentSessionCount ?? 0, lastUsed: $0.lastUsedDate)
            },
            currentExerciseIDs: workoutExercises.map { $0.exercise.id }
        )
        let client = self.client
        exerciseHistory.preload(ids) { [weak self] id in
            // Session creation always gets the connection first; startup never awaits this task.
            if let creation = self?.remoteSessionCreationTask { _ = try await creation.value }
            try Task.checkCancellation()
            return try await client.exerciseProgress(exerciseID: id, authToken: authToken)
        }
    }

    private func applyCachedHomeState(_ snapshot: HomeStateCache.Snapshot) {
        exercises = snapshot.exercises
        recentSessions = snapshot.recentSessions
        calendarSummary = snapshot.calendarSummary
        muscleUsageSummary = snapshot.muscleUsageSummary
        communityActivity = snapshot.communityActivity ?? []
        weeklyTargets = snapshot.weeklyTargets ?? []
        if isBrowsingCurrentWeek {
            browsedMuscleUsageSummary = snapshot.muscleUsageSummary
        }
    }

    private func syncBrowsedMuscleUsageWithCurrentWeekIfNeeded() {
        guard isBrowsingCurrentWeek else {
            return
        }

        browsedMuscleUsageSummary = muscleUsageSummary
    }

    private func loadBrowsedMuscleUsage(for weekStart: Date, authToken: String?) async {
        let token = authToken ?? currentAuthToken
        guard let token else {
            browsedMuscleUsageSummary = []
            return
        }

        do {
            let items = try await client.query(
                path: "home:muscleUsageSummary",
                args: ConvexMuscleUsageSummaryArgs(
                    weekAnchor: weekStart,
                    timeZone: TimeZone.current.identifier
                ),
                authToken: token,
                as: [MuscleUsageSummaryItem].self
            )

            guard !Task.isCancelled,
                  Calendar.current.isDate(weekStart, inSameDayAs: browsedWeekStart) else {
                return
            }

            browsedMuscleUsageSummary = items
        } catch {
            guard !Task.isCancelled,
                  Calendar.current.isDate(weekStart, inSameDayAs: browsedWeekStart) else {
                return
            }

            // Keep the map in a settled empty state so the UI does not spin forever.
            browsedMuscleUsageSummary = browsedMuscleUsageSummary ?? []
            print("Failed to load muscle usage for selected week: \(error.localizedDescription)")
        }
    }

    private func restoreWorkoutDraftIfNeeded() {
        guard workoutExercises.isEmpty, sessionStartDate == nil, let draft = workoutDraftCache.load() else {
            return
        }

        guard let draftSessionStartDate = draft.sessionStartDate,
              WorkoutLaunchPolicy.canResume(startedAt: draftSessionStartDate, savedAt: draft.savedAt) else {
            workoutDraftCache.clear()
            saveWeeklyBodyMapWidgetState()
            return
        }

        workoutExercises = normalizedActiveWorkoutExercises(draft.workoutExercises)
        dirtySetIDs = draft.pendingSetIDs ?? []
        removedRemoteSetIDs = draft.removedRemoteSetIDs ?? []
        removedLinkedSessionExerciseIDs = draft.removedRemoteExerciseIDs ?? []
        lastSessionActivity = draft.savedAt
        sessionStartDate = draft.sessionStartDate
        breakEndDate = draft.breakEndDate
        breakDurationSeconds = draft.breakDurationSeconds
        remoteSessionID = draft.remoteSessionID
        remoteSessionCreationTask = nil
        saveWeeklyBodyMapWidgetState()
        syncLiveActivity()
    }

    private func saveWorkoutDraft() {
        workoutDraftSaveTask?.cancel()
        workoutDraftSaveTask = nil
        persistWorkoutDraft()
    }

    private func scheduleWorkoutDraftSave() {
        workoutDraftSaveTask?.cancel()
        workoutDraftSaveTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                return
            }

            guard let self, !Task.isCancelled else { return }
            self.workoutDraftSaveTask = nil
            self.persistWorkoutDraft()
        }
    }

    private func scheduleLiveActivitySync() {
        liveActivitySyncTask?.cancel()
        liveActivitySyncTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(350))
            } catch {
                return
            }

            guard let self, !Task.isCancelled else { return }
            self.liveActivitySyncTask = nil
            self.syncLiveActivity()
        }
    }

    private func persistWorkoutDraft() {
        guard !isEditingCompletedSession else {
            workoutDraftCache.clear()
            saveWeeklyBodyMapWidgetState()
            return
        }

        lastSessionActivity = Date()
        workoutDraftCache.save(
            workoutExercises: workoutExercises,
            sessionStartDate: sessionStartDate,
            breakEndDate: breakEndDate,
            breakDurationSeconds: breakDurationSeconds,
            remoteSessionID: remoteSessionID,
            pendingSetIDs: dirtySetIDs,
            removedRemoteSetIDs: removedRemoteSetIDs,
            removedRemoteExerciseIDs: removedLinkedSessionExerciseIDs
        )
        // Draft saves follow every set edit and break start; the widget
        // snapshot decodes, re-encodes and reloads timelines, so coalesce it.
        scheduleWeeklyBodyMapWidgetSave()
    }

    private func loadOptional<Value>(
        _ label: String,
        generation: UUID,
        operation: () async throws -> Value
    ) async -> Value? {
        do {
            return try await operation()
        } catch is CancellationError {
            return nil
        } catch {
            guard homeRefreshGeneration == generation else { return nil }
            homeRefreshFailures.append(label)
            if Self.isUnauthenticatedError(error) {
                didEncounterUnauthenticatedRefreshFailure = true
            }
            #if DEBUG
            print("Home refresh failed for \(label): \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    private static func isUnauthenticatedError(_ error: Error) -> Bool {
        error.localizedDescription.localizedCaseInsensitiveContains("Unauthenticated") ||
        error.localizedDescription.localizedCaseInsensitiveContains("Could not verify OIDC token")
    }

    private static func exercisesSortedByLastUsed(from categories: [ExerciseCategoryResponse]) -> [Exercise] {
        categories
            .flatMap(\.exercises)
            .sorted { first, second in
                if first.neverDone != second.neverDone {
                    return !first.neverDone && second.neverDone
                }

                switch (first.lastUsedDate, second.lastUsedDate) {
                case let (firstDate?, secondDate?) where firstDate != secondDate:
                    return firstDate > secondDate
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
                }
            }
            .map(\.exercise)
    }

    func addExercise(_ exercise: Exercise) -> WorkoutExercise.ID {
        startWorkoutSessionIfNeeded()

        if let existingIndex = workoutExercises.firstIndex(where: { $0.exercise.id == exercise.id }) {
            removedWorkoutExerciseIDs.remove(workoutExercises[existingIndex].id)
            workoutExercises[existingIndex].sets.append(defaultSet(for: exercise))
            let workoutExerciseID = workoutExercises[existingIndex].id
            saveWorkoutDraft()
            syncLiveActivity()
            syncWorkoutExercise(workoutExerciseID)
            return workoutExerciseID
        } else {
            let workoutExercise = WorkoutExercise(exercise: exercise, sets: [defaultSet(for: exercise)])
            workoutExercises.append(workoutExercise)
            saveWorkoutDraft()
            syncLiveActivity()
            syncWorkoutExercise(workoutExercise.id)
            return workoutExercise.id
        }
    }

    func addPlannedSet(to exercise: Exercise, reps: String, weight: String) {
        startWorkoutSessionIfNeeded()
        let set = WorkoutSet(reps: reps, weight: weight)
        if let existingIndex = workoutExercises.firstIndex(where: { $0.exercise.id == exercise.id }) {
            removedWorkoutExerciseIDs.remove(workoutExercises[existingIndex].id)
            workoutExercises[existingIndex].sets.append(set)
            let id = workoutExercises[existingIndex].id
            saveWorkoutDraft()
            syncLiveActivity()
            syncWorkoutExercise(id)
        } else {
            let workoutExercise = WorkoutExercise(exercise: exercise, sets: [set])
            workoutExercises.append(workoutExercise)
            saveWorkoutDraft()
            syncLiveActivity()
            syncWorkoutExercise(workoutExercise.id)
        }
    }

    /// Queues every recognized exercise in a coach plan as suggested sets.
    /// Exercises already in the session keep their logged sets. Returns no
    /// changes when none of the plan's names exist in the exercise catalog.
    func importPlannedWorkout(_ plan: [PlannedWorkoutPlanExercise]) -> PlannedWorkoutApplication {
        let snapshots = workoutExercises.map { workout in
            PlannedSessionExerciseSnapshot(
                exerciseID: workout.exercise.id,
                loggedSets: workout.meaningfulSets.map {
                    PlannedSetMetrics(reps: $0.reps, weight: $0.weight)
                },
                suggestions: workout.plannedSuggestions.map {
                    PlannedSetMetrics(reps: $0.reps, weight: $0.weight)
                }
            )
        }
        let catalog = exercises.map { (id: $0.id, name: $0.name) }
        let merged = PlannedWorkoutSessionMerge.changes(
            plan: plan,
            catalog: catalog,
            session: snapshots
        )
        guard !merged.matchedExerciseIDs.isEmpty else {
            return PlannedWorkoutApplication()
        }

        if !isEditingCompletedSession {
            startWorkoutSessionIfNeeded()
        }

        var added: [WorkoutExercise] = []
        var updatedSuggestions: [WorkoutExercise.ID: [WorkoutSet]] = [:]

        for change in merged.changes {
            switch change {
            case .addExercise(let exerciseID, let suggestions):
                guard let exercise = exercises.first(where: { $0.id == exerciseID }) else { continue }
                let workoutExercise = WorkoutExercise(
                    exercise: exercise,
                    sets: [defaultSet(for: exercise)],
                    plannedSuggestions: suggestions.map { WorkoutSet(reps: $0.reps, weight: $0.weight) }
                )
                workoutExercises.append(workoutExercise)
                added.append(workoutExercise)
            case .updateSuggestions(let exerciseID, let suggestions):
                guard let index = workoutExercises.firstIndex(where: { $0.exercise.id == exerciseID }) else { continue }
                let reconciled = Self.reconciledSuggestions(
                    existing: workoutExercises[index].plannedSuggestions,
                    target: suggestions
                )
                workoutExercises[index].plannedSuggestions = reconciled
                if let addedIndex = added.firstIndex(where: { $0.exercise.id == exerciseID }) {
                    added[addedIndex].plannedSuggestions = reconciled
                } else {
                    updatedSuggestions[workoutExercises[index].id] = reconciled
                }
            }
        }

        saveWorkoutDraft()
        syncLiveActivity()
        for workoutExercise in added {
            syncWorkoutExercise(workoutExercise.id)
        }

        return PlannedWorkoutApplication(
            added: added,
            updatedSuggestions: updatedSuggestions,
            matchedExerciseCount: merged.matchedExerciseIDs.count
        )
    }

    func replacePlannedSuggestions(
        in workoutExerciseID: WorkoutExercise.ID,
        with suggestions: [WorkoutSet]
    ) {
        guard let exerciseIndex = workoutExercises.firstIndex(where: { $0.id == workoutExerciseID }),
              workoutExercises[exerciseIndex].plannedSuggestions != suggestions else {
            return
        }

        workoutExercises[exerciseIndex].plannedSuggestions = suggestions
        scheduleWorkoutDraftSave()
    }

    /// Keeps the identity of suggestions that are still queued so SwiftUI does
    /// not recreate their rows when the same plan is merged again.
    private static func reconciledSuggestions(
        existing: [WorkoutSet],
        target: [PlannedSetMetrics]
    ) -> [WorkoutSet] {
        var pool = existing
        return target.map { metrics in
            if let index = pool.firstIndex(where: {
                PlannedSetMetrics(reps: $0.reps, weight: $0.weight).matches(metrics)
            }) {
                return pool.remove(at: index)
            }
            return WorkoutSet(reps: metrics.reps, weight: metrics.weight)
        }
    }

    private func defaultSet(for exercise: Exercise) -> WorkoutSet {
        exercise.exerciseType == "activity" ? .activityDraft() : WorkoutSet()
    }

    /// Activities do not use a trailing ghost set. Drop ghosts and legacy
    /// empty rows after a recorded activity so they cannot reappear when an
    /// active session is restored from disk or the server.
    private func normalizedActiveWorkoutExercises(_ exercises: [WorkoutExercise]) -> [WorkoutExercise] {
        exercises.map { workoutExercise in
            guard workoutExercise.exercise.exerciseType == "activity" else {
                return workoutExercise
            }

            let nonGhostSets = workoutExercise.sets.filter { !$0.isGhostDraft }
            let normalizedSets: [WorkoutSet]

            if let lastMeaningfulIndex = nonGhostSets.lastIndex(where: \.hasMeaningfulTimedMetrics) {
                normalizedSets = Array(nonGhostSets[...lastMeaningfulIndex])
            } else {
                normalizedSets = [nonGhostSets.first ?? .activityDraft()]
            }

            return WorkoutExercise(
                id: workoutExercise.id,
                exercise: workoutExercise.exercise,
                sets: normalizedSets,
                remoteSessionExerciseID: workoutExercise.remoteSessionExerciseID,
                plannedSuggestions: workoutExercise.plannedSuggestions
            )
        }
    }

    func startSession() {
        exerciseHistory.stopPreloading()
        startWorkoutSessionIfNeeded()
    }

    func editCompletedSession(_ session: RecentSession, authToken: String? = nil) async throws {
        let effectiveAuthToken = authToken ?? currentAuthToken
        guard let effectiveAuthToken else {
            throw ConvexClientError.query("Sign in again to edit this session.")
        }

        if hasFreshActiveSession, remoteSessionID != session.id {
            throw ConvexClientError.query("End your current workout before editing a past session.")
        }

        currentAuthToken = effectiveAuthToken
        exerciseHistory.invalidate(session.exercises.map(\.exerciseId))
        replaceCurrentSession(
            exercises: session.editableWorkoutExercises,
            remoteSessionID: session.id,
            sessionStartDate: session.startedAtDate,
            sessionEndDate: session.endedAtDate ?? session.startedAtDate.addingTimeInterval(session.duration ?? 0)
        )
    }

    func restartCompletedSession(_ session: RecentSession) {
        replaceCurrentSession(
            exercises: session.restartedWorkoutExercises,
            remoteSessionID: nil,
            sessionStartDate: session.startedAtDate
        )
    }

    func restartSession(from completedExercises: [WorkoutExercise], startedAt: Date) {
        let restartedExercises = completedExercises.map { completedExercise in
            let blankSetCount = max(completedExercise.sets.count, 1)
            return WorkoutExercise(
                exercise: completedExercise.exercise,
                sets: (0..<blankSetCount).map { _ in WorkoutSet() }
            )
        }
        replaceCurrentSession(
            exercises: restartedExercises,
            remoteSessionID: nil,
            sessionStartDate: startedAt
        )
    }

    func updateEditingSessionStartDate(_ date: Date) {
        guard isEditingCompletedSession else { return }
        sessionStartDate = date
        if let sessionEndDate, sessionEndDate < date {
            self.sessionEndDate = date
        }
    }

    func updateActiveSessionStartTime(_ date: Date) {
        guard !isEditingCompletedSession, sessionStartDate != nil else { return }

        sessionStartDate = date
        saveWorkoutDraft()
        syncLiveActivity()

        guard let authToken = currentAuthToken else { return }
        Task {
            do {
                let sessionID = try await createRemoteSessionIfNeeded(authToken: authToken)
                try await client.mutation(
                    path: "sessions:updateActiveSessionStartTime",
                    args: ConvexUpdateSessionTimesArgs(
                        sessionId: sessionID,
                        startedAt: date.timeIntervalSince1970 * 1_000,
                        endedAt: nil
                    ),
                    authToken: authToken
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func updateEditingSessionDate(_ date: Date) {
        guard isEditingCompletedSession else { return }
        let calendar = Calendar.current
        let day = calendar.dateComponents([.year, .month, .day], from: date)

        func dateOnSelectedDay(_ source: Date) -> Date {
            let time = calendar.dateComponents([.hour, .minute, .second], from: source)
            return calendar.date(from: DateComponents(
                calendar: calendar,
                timeZone: calendar.timeZone,
                year: day.year,
                month: day.month,
                day: day.day,
                hour: time.hour,
                minute: time.minute,
                second: time.second
            )) ?? date
        }

        if let sessionStartDate {
            self.sessionStartDate = dateOnSelectedDay(sessionStartDate)
        }
        if let sessionEndDate {
            self.sessionEndDate = dateOnSelectedDay(sessionEndDate)
        }
    }

    func updateEditingSessionEndDate(_ date: Date) {
        guard isEditingCompletedSession else { return }
        if let sessionStartDate, date < sessionStartDate {
            sessionEndDate = sessionStartDate
        } else {
            sessionEndDate = date
        }
    }

    /// Saves in-place edits to a completed session without reopening or re-ending it.
    @discardableResult
    func saveEditedCompletedSession(authToken: String? = nil) async -> Bool {
        guard isEditingCompletedSession else {
            return await endSession(authToken: authToken)
        }
        guard !isEndingSession else { return false }
        sessionReconciliationGeneration = UUID()
        isEndingSession = true
        exerciseHistory.stopPreloading()
        defer { isEndingSession = false }

        await stopIncrementalSessionSync()

        let completedWorkoutExercises = workoutExercises
        let editedStartDate = sessionStartDate
        let editedEndDate = sessionEndDate
        let effectiveAuthToken = authToken ?? currentAuthToken
        if let effectiveAuthToken {
            currentAuthToken = effectiveAuthToken
        }

        do {
            guard let effectiveAuthToken, remoteSessionID != nil, let editedStartDate, let editedEndDate else {
                throw ConvexClientError.query("Sign in again to save this session.")
            }

            try await commitRemoteWorkout(
                workoutExercises: completedWorkoutExercises,
                authToken: effectiveAuthToken,
                complete: false,
                startedAt: editedStartDate,
                endedAt: editedEndDate,
                pruneMissingExercises: true
            )

            exerciseHistory.invalidate(completedWorkoutExercises.map { $0.exercise.id })
            clearLocalWorkoutSession(dismissLiveActivityImmediately: true)
            errorMessage = nil

            Task { [weak self] in
                await self?.loadExercises(authToken: effectiveAuthToken)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Leaves completed-session edit mode without deleting the historical workout.
    func discardCompletedSessionEdits() {
        guard isEditingCompletedSession else { return }
        clearLocalWorkoutSession(dismissLiveActivityImmediately: true)
        errorMessage = nil
    }

    func deleteCompletedSession(_ session: RecentSession, authToken: String) async throws {
        guard try await deleteRemoteSession(sessionID: session.id, authToken: authToken) else {
            throw NSError(
                domain: "ExerciseHomeViewModel",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Could not delete that session."]
            )
        }

        exerciseHistory.invalidate(session.exercises.map(\.exerciseId))
        recentSessions.removeAll { $0.id == session.id }
        if remoteSessionID == session.id {
            clearLocalWorkoutSession(dismissLiveActivityImmediately: true)
        }
        await loadExercises(authToken: authToken)
    }

    func updateRecentSessionImage(_ session: RecentSession) {
        guard let index = recentSessions.firstIndex(where: { $0.id == session.id }) else {
            return
        }
        recentSessions[index] = session
        HomeStateCache.save(
            userID: cacheUserID,
            exercises: exercises,
            recentSessions: recentSessions,
            calendarSummary: calendarSummary,
            muscleUsageSummary: muscleUsageSummary,
            communityActivity: communityActivity,
            weeklyTargets: weeklyTargets
        )
    }

    func addSet(to workoutExerciseID: WorkoutExercise.ID) {
        guard let exerciseIndex = workoutExercises.firstIndex(where: { $0.id == workoutExerciseID }) else {
            return
        }

        let exercise = workoutExercises[exerciseIndex].exercise
        workoutExercises[exerciseIndex].sets.append(defaultSet(for: exercise))
        saveWorkoutDraft()
        syncWorkoutExercise(workoutExerciseID)
        if !isEditingCompletedSession {
            startBreak()
        }
    }

    func removeExercise(_ workoutExerciseID: WorkoutExercise.ID) {
        guard let exercise = workoutExercises.first(where: { $0.id == workoutExerciseID }) else {
            return
        }

        removedWorkoutExerciseIDs.insert(workoutExerciseID)
        if let remoteID = exercise.remoteSessionExerciseID { removedLinkedSessionExerciseIDs.insert(remoteID) }
        for set in exercise.sets {
            removedSetIDs.insert(set.id)
            setUpdateTasks[set.id]?.cancel()
            setUpdateTasks[set.id] = nil
            setUpdateGenerations[set.id] = nil
            dirtySetIDs.remove(set.id)
        }
        workoutExercises.removeAll { $0.id == workoutExerciseID }
        saveWorkoutDraft()
        syncLiveActivity()
        if let remoteSessionExerciseID = exercise.remoteSessionExerciseID {
            Task {
                await removeRemoteExercise(remoteSessionExerciseID)
            }
        } else if let task = remoteExerciseTasks[workoutExerciseID] {
            remoteExerciseTasks[workoutExerciseID] = nil
            Task {
                if let remoteSessionExerciseID = try? await task.value {
                    removedLinkedSessionExerciseIDs.insert(remoteSessionExerciseID)
                    await removeRemoteExercise(remoteSessionExerciseID)
                }
            }
        }
    }

    func removeSet(from workoutExerciseID: WorkoutExercise.ID, setID: WorkoutSet.ID) {
        guard let exerciseIndex = workoutExercises.firstIndex(where: { $0.id == workoutExerciseID }),
              workoutExercises[exerciseIndex].sets.count > 1 else {
            return
        }

        let set = workoutExercises[exerciseIndex].sets.first { $0.id == setID }
        removedSetIDs.insert(setID)
        setUpdateTasks[setID]?.cancel()
        setUpdateTasks[setID] = nil
        setUpdateGenerations[setID] = nil
        dirtySetIDs.remove(setID)
        workoutExercises[exerciseIndex].sets.removeAll { $0.id == setID }
        saveWorkoutDraft()
        syncLiveActivity()
        if let remoteSetID = set?.remoteSetID {
            removedRemoteSetIDs.insert(remoteSetID)
            saveWorkoutDraft()
            Task {
                await removeRemoteSet(remoteSetID)
            }
        }
    }

    func duplicateSet(in workoutExerciseID: WorkoutExercise.ID, setID: WorkoutSet.ID) {
        guard let exerciseIndex = workoutExercises.firstIndex(where: { $0.id == workoutExerciseID }),
              let setIndex = workoutExercises[exerciseIndex].sets.firstIndex(where: { $0.id == setID }) else {
            return
        }

        let set = workoutExercises[exerciseIndex].sets[setIndex]
        let duplicate = WorkoutSet(reps: set.reps, weight: set.weight)
        workoutExercises[exerciseIndex].sets.insert(duplicate, at: setIndex + 1)
        saveWorkoutDraft()
        syncLiveActivity()
        syncWorkoutExercise(workoutExerciseID)
        scheduleSetUpdate(workoutExerciseID: workoutExerciseID, setID: duplicate.id)
    }

    func updateSet(
        in workoutExerciseID: WorkoutExercise.ID,
        setID: WorkoutSet.ID,
        reps: String,
        weight: String
    ) {
        guard let exerciseIndex = workoutExercises.firstIndex(where: { $0.id == workoutExerciseID }),
              let setIndex = workoutExercises[exerciseIndex].sets.firstIndex(where: { $0.id == setID }) else {
            return
        }

        workoutExercises[exerciseIndex].sets[setIndex].reps = reps
        workoutExercises[exerciseIndex].sets[setIndex].weight = weight
        scheduleWorkoutDraftSave()
        scheduleSetUpdate(workoutExerciseID: workoutExerciseID, setID: setID)
    }

    func replaceSets(in workoutExerciseID: WorkoutExercise.ID, with sets: [WorkoutSet]) {
        guard let exerciseIndex = workoutExercises.firstIndex(where: { $0.id == workoutExerciseID }) else {
            return
        }

        let exercise = workoutExercises[exerciseIndex].exercise
        let normalizedSets = sets.isEmpty ? [defaultSet(for: exercise)] : sets
        let existingSets = workoutExercises[exerciseIndex].sets
        let existingSetsByID = Dictionary(existingSets.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let reconciledSets = normalizedSets.map { set in
            var reconciled = set
            reconciled.remoteSetID = existingSetsByID[set.id]?.remoteSetID ?? set.remoteSetID
            return reconciled
        }
        guard existingSets != reconciledSets else { return }
        let normalizedSetIDs = Set(normalizedSets.map(\.id))

        for removedSet in existingSets where !normalizedSetIDs.contains(removedSet.id) {
            removedSetIDs.insert(removedSet.id)
            setUpdateTasks[removedSet.id]?.cancel()
            setUpdateTasks[removedSet.id] = nil
            setUpdateGenerations[removedSet.id] = nil
            dirtySetIDs.remove(removedSet.id)

            if let remoteSetID = removedSet.remoteSetID {
                removedRemoteSetIDs.insert(remoteSetID)
                Task {
                    await removeRemoteSet(remoteSetID)
                }
            }
        }

        let didChangeSetCount = existingSets.count != normalizedSets.count
        workoutExercises[exerciseIndex].sets = reconciledSets
        scheduleWorkoutDraftSave()
        if didChangeSetCount {
            scheduleLiveActivitySync()
        }

        for set in reconciledSets {
            guard existingSetsByID[set.id] != set else {
                continue
            }

            scheduleSetUpdate(workoutExerciseID: workoutExerciseID, setID: set.id)
        }
    }

    func startBreak() {
        startWorkoutSessionIfNeeded()
        breakEndDate = Date().addingTimeInterval(breakDurationSeconds)
        saveWorkoutDraft()
        syncLiveActivity()
    }

    func updateBreakEndDate(_ date: Date?) {
        if date != nil {
            startWorkoutSessionIfNeeded()
        }
        breakEndDate = date
        saveWorkoutDraft()
        syncLiveActivity()
    }

    @discardableResult
    func endSession(authToken: String? = nil) async -> Bool {
        guard !isEndingSession else { return false }
        sessionReconciliationGeneration = UUID()
        isEndingSession = true
        exerciseHistory.stopPreloading()
        defer { isEndingSession = false }

        let saveStartedAt = Date()
        var savePhase = "await_pending_edits"
        SentryMonitoring.addSessionSaveBreadcrumb(
            "started",
            data: [
                "exercise_count": workoutExercises.count,
                "set_count": workoutExercises.reduce(0) { $0 + $1.meaningfulSets.count },
                "has_auth": authToken != nil || currentAuthToken != nil,
            ]
        )

        // Debounced per-set writes are superseded by the snapshot below. Waiting
        // for them adds the debounce delay and then saves every set again.
        await stopIncrementalSessionSync()

        let completedWorkoutExercises = workoutExercises
        let completedSessionStartDate = sessionStartDate
        let completedBreakEndDate = breakEndDate
        let effectiveAuthToken = authToken ?? currentAuthToken
        if let effectiveAuthToken {
            currentAuthToken = effectiveAuthToken
        }

        do {
            savePhase = "prepare"
            let requiresRemoteSave = completedWorkoutExercises.contains { !$0.meaningfulSets.isEmpty } ||
                remoteSessionID != nil ||
                remoteSessionCreationTask != nil
            #if DEBUG
            print(
                "EndSession: starting",
                "exercises=\(completedWorkoutExercises.count)",
                "sets=\(completedWorkoutExercises.reduce(0) { $0 + $1.sets.count })",
                "meaningfulSets=\(completedWorkoutExercises.reduce(0) { $0 + $1.meaningfulSets.count })",
                "hasAuth=\(effectiveAuthToken != nil)",
                "remoteSessionID=\(remoteSessionID ?? "nil")",
                "requiresRemoteSave=\(requiresRemoteSave)"
            )
            #endif

            if effectiveAuthToken == nil, requiresRemoteSave {
                throw ConvexClientError.query("Sign in again to save this session.")
            }

            if let effectiveAuthToken, requiresRemoteSave {
                savePhase = "commit_workout"
                SentryMonitoring.addSessionSaveBreadcrumb(savePhase)
                #if DEBUG
                print("EndSession: committing workout snapshot")
                #endif
                try await commitRemoteWorkout(
                    workoutExercises: completedWorkoutExercises,
                    authToken: effectiveAuthToken,
                    complete: true,
                    startedAt: completedSessionStartDate,
                    endedAt: nil,
                    pruneMissingExercises: false
                )

                if UserDefaults.standard.bool(forKey: "SashasGym.saveWorkoutsToHealth"),
                   let sessionID = remoteSessionID,
                   let completedSessionStartDate {
                    do {
                        try await HealthKitWorkoutStore.saveStrengthWorkout(
                            sessionID: sessionID,
                            startedAt: completedSessionStartDate,
                            endedAt: Date(),
                            workoutExercises: completedWorkoutExercises
                        )
                    } catch {
                        #if DEBUG
                        print("EndSession: HealthKit save failed: \(error.localizedDescription)")
                        #endif
                    }
                }
            }

            liveActivityController.end(
                sessionStartDate: completedSessionStartDate,
                exerciseCount: completedWorkoutExercises.count,
                setCount: completedWorkoutExercises.reduce(0) { $0 + $1.sets.count },
                breakEndDate: completedBreakEndDate,
                breakDurationSeconds: breakDurationSeconds
            )

            exerciseHistory.invalidate(completedWorkoutExercises.map { $0.exercise.id })
            workoutExercises = []
            sessionStartDate = nil
            sessionEndDate = nil
            breakEndDate = nil
            remoteSessionID = nil
            remoteSessionCreationTask = nil
            remoteExerciseTasks.values.forEach { $0.cancel() }
            remoteExerciseTasks.removeAll()
            setUpdateTasks.values.forEach { $0.cancel() }
            setUpdateTasks.removeAll()
            setUpdateGenerations.removeAll()
            dirtySetIDs.removeAll()
            removedRemoteSetIDs.removeAll()
            removedWorkoutExerciseIDs.removeAll()
            removedLinkedSessionExerciseIDs.removeAll()
            removedSetIDs.removeAll()
            workoutDraftCache.clear()
            errorMessage = nil

            if let effectiveAuthToken {
                // The workout is already saved. These reads update the home
                // screen and must not keep the saving indicator open, or
                // re-enter the loader that can restore a finished draft.
                let refreshToken = effectiveAuthToken
                Task { [weak self] in
                    await self?.refreshCompletedSessionData(authToken: refreshToken)
                }
            }
            SentryMonitoring.addSessionSaveBreadcrumb(
                "completed",
                data: ["duration_seconds": Date().timeIntervalSince(saveStartedAt)]
            )
            #if DEBUG
            print("EndSession: finished")
            #endif
            return true
        } catch {
            errorMessage = error.localizedDescription
            SentryMonitoring.captureSessionSaveFailure(
                error,
                phase: savePhase,
                durationSeconds: Date().timeIntervalSince(saveStartedAt),
                exerciseCount: completedWorkoutExercises.count,
                setCount: completedWorkoutExercises.reduce(0) { $0 + $1.meaningfulSets.count }
            )
            #if DEBUG
            print("EndSession: failed \(error.localizedDescription)")
            #endif
            return false
        }
    }

    /// Refresh the data affected by completion without re-running active
    /// session restoration or replacing the exercise library.
    private func refreshCompletedSessionData(authToken: String) async {
        async let fetchedSessions: RecentSessionList? = try? await client.query(
            path: "home:recentSessions",
            args: ConvexLimitArgs(limit: 8),
            authToken: authToken,
            as: RecentSessionList.self
        )
        async let fetchedCalendar: CalendarSummary? = try? await client.query(
            path: "home:calendarSummary",
            args: ConvexCalendarSummaryArgs(
                days: 180,
                timeZone: TimeZone.current.identifier
            ),
            authToken: authToken,
            as: CalendarSummary.self
        )
        async let fetchedMuscles: [MuscleUsageSummaryItem]? = try? await client.query(
            path: "home:muscleUsageSummary",
            args: ConvexMuscleUsageSummaryArgs(
                weekAnchor: nil,
                timeZone: TimeZone.current.identifier
            ),
            authToken: authToken,
            as: [MuscleUsageSummaryItem].self
        )

        let (sessions, calendar, muscles) = await (fetchedSessions, fetchedCalendar, fetchedMuscles)
        if let sessions {
            recentSessions = sessions.sessions
        }
        if let calendar {
            calendarSummary = calendar
        }
        if let muscles {
            muscleUsageSummary = muscles
        }

        HomeStateCache.save(
            userID: cacheUserID,
            exercises: exercises,
            recentSessions: recentSessions,
            calendarSummary: calendarSummary,
            muscleUsageSummary: muscleUsageSummary,
            communityActivity: communityActivity,
            weeklyTargets: weeklyTargets
        )
    }

    @discardableResult
    func cancelSession(authToken: String? = nil) async -> Bool {
        guard !isEndingSession else { return false }
        sessionReconciliationGeneration = UUID()
        isEndingSession = true
        defer { isEndingSession = false }
        let effectiveAuthToken = authToken ?? currentAuthToken
        if let effectiveAuthToken {
            currentAuthToken = effectiveAuthToken
        }

        do {
            setUpdateTasks.values.forEach { $0.cancel() }
            setUpdateTasks.removeAll()
            setUpdateGenerations.removeAll()
            dirtySetIDs.removeAll()
            remoteExerciseTasks.values.forEach { $0.cancel() }
            remoteExerciseTasks.removeAll()

            let pendingSessionCreationTask = remoteSessionCreationTask
            var sessionIDToDelete = remoteSessionID
            if sessionIDToDelete == nil, let pendingSessionCreationTask {
                do {
                    sessionIDToDelete = try await pendingSessionCreationTask.value
                    remoteSessionID = sessionIDToDelete
                } catch is CancellationError {
                    sessionIDToDelete = nil
                }
            }
            remoteSessionCreationTask = nil

            if let sessionIDToDelete {
                guard let effectiveAuthToken else {
                    throw ConvexClientError.query("Sign in again to cancel this session.")
                }

                do {
                    guard try await deleteRemoteSession(sessionID: sessionIDToDelete, authToken: effectiveAuthToken) else {
                        throw ConvexClientError.query("Could not cancel this session.")
                    }
                } catch {
                    // Another installation can finish or remove this session
                    // while this device still has its draft cached. Confirm the
                    // server no longer considers this exact session active
                    // before discarding the stale local copy.
                    guard await remoteSessionIsNoLongerActive(
                        sessionID: sessionIDToDelete,
                        authToken: effectiveAuthToken
                    ) else {
                        throw error
                    }
                }
            }

            clearLocalWorkoutSession(dismissLiveActivityImmediately: true)
            errorMessage = nil

            if let effectiveAuthToken {
                await loadExercises(authToken: effectiveAuthToken)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Removes only this device's saved in-progress workout. It never changes
    /// completed workouts or account data on the server.
    func clearLocalSessionCache() {
        clearLocalWorkoutSession(dismissLiveActivityImmediately: true)
        errorMessage = nil
    }

    func flushPendingWorkoutChanges(authToken: String? = nil) async {
        guard !isEndingSession else { return }

        saveWorkoutDraft()

        if let pendingWorkoutFlushTask {
            await pendingWorkoutFlushTask.value
            return
        }

        guard let authToken = authToken ?? currentAuthToken else { return }
        guard sessionStartDate != nil || remoteSessionID != nil || remoteSessionCreationTask != nil || !workoutExercises.isEmpty else {
            return
        }

        let workoutExercises = workoutExercises
        let task = Task { [weak self] in
            guard let self else { return }

            do {
                try await self.flushWorkoutToRemote(
                    workoutExercises: workoutExercises,
                    authToken: authToken
                )
            } catch is CancellationError {
            } catch {
                self.recordBackgroundSyncError(error)
            }
        }
        pendingWorkoutFlushTask = task
        await task.value
        pendingWorkoutFlushTask = nil
    }

    func handleLaunchActiveSession(authToken: String? = nil) async -> Bool {
        guard sessionStartDate != nil || !workoutExercises.isEmpty || remoteSessionID != nil else {
            return false
        }

        guard hasFreshActiveSession else { return false }

        return true
    }

    func checkAndRestoreActiveSession(authToken: String?) async -> Bool {
        currentAuthToken = authToken
        didCheckActiveSession = true

        restoreWorkoutDraftIfNeeded()
        if let authToken {
            do {
                try await restoreUnfinishedSessionIfNeeded(authToken: authToken)
                if hasFreshActiveSession {
                    return true
                }
            } catch {
                #if DEBUG
                print("Failed to restore remote session during startup check: \(error.localizedDescription)")
                #endif
            }
        }

        return hasFreshActiveSession
    }

    func resolveRestoredExercises() {
        guard !exercises.isEmpty else { return }
        for i in 0..<workoutExercises.count {
            if let realExercise = exercises.first(where: { $0.id == workoutExercises[i].exercise.id }) {
                workoutExercises[i] = WorkoutExercise(
                    id: workoutExercises[i].id,
                    exercise: realExercise,
                    sets: workoutExercises[i].sets,
                    remoteSessionExerciseID: workoutExercises[i].remoteSessionExerciseID,
                    plannedSuggestions: workoutExercises[i].plannedSuggestions
                )
            }
        }
        saveWorkoutDraft()
    }

    func prepareSessionForInvite(authToken: String) async throws -> String {
        guard !isEndingSession, !isEditingCompletedSession else {
            throw ConvexClientError.query("Only active sessions can invite a friend.")
        }
        currentAuthToken = authToken
        let sessionID = try await createRemoteSessionIfNeeded(authToken: authToken)
        try await flushWorkoutToRemote(workoutExercises: workoutExercises, authToken: authToken)
        return sessionID
    }

    /// Merge the shared exercise list. Local rows stay intact, including planned suggestions.
    func mergeLinkedSessionExercises(_ state: SessionInviteState) -> LinkedSessionExerciseUpdate {
        guard state.friend != nil, !isEndingSession, !isEditingCompletedSession, remoteSessionCreationTask == nil,
              let sessionID = state.sessionId,
              remoteSessionID == nil || remoteSessionID == sessionID else { return LinkedSessionExerciseUpdate() }
        var adoptedSession = false
        if remoteSessionID == nil {
            remoteSessionID = sessionID
            adoptedSession = true
            if let startedAt = state.startedAt {
                let serverStart = Date(timeIntervalSince1970: startedAt / 1_000)
                if sessionStartDate == nil {
                    sessionStartDate = serverStart
                } else if let sessionStartDate,
                          abs(sessionStartDate.timeIntervalSince(serverStart)) > 1,
                          currentAuthToken != nil {
                    // The invite must not shrink a clock this phone already started.
                    updateActiveSessionStartTime(sessionStartDate)
                }
            }
        }
        let update = applyLinkedExerciseList(state.ownExercises)
        if adoptedSession && update.added.isEmpty && update.removed.isEmpty {
            saveWorkoutDraft()
        }
        return update
    }

    /// Pull the server exercise list for this session, including another device of the same person.
    func refreshExternallyAddedSessionExercises(authToken: String) async -> LinkedSessionExerciseUpdate {
        guard !isRefreshingRemoteSessionExercises,
              !isEndingSession,
              !isEditingCompletedSession,
              let sessionID = remoteSessionID else { return LinkedSessionExerciseUpdate() }
        isRefreshingRemoteSessionExercises = true
        defer { isRefreshingRemoteSessionExercises = false }

        do {
            let session = try await client.query(
                path: "sessions:getMineByIdWithSets",
                args: ConvexSessionIdArgs(sessionId: sessionID),
                authToken: authToken,
                as: SavedGymSession.self
            )
            guard !isEndingSession,
                  !isEditingCompletedSession,
                  remoteSessionID == sessionID,
                  session.id == sessionID,
                  session.status == "active" else { return LinkedSessionExerciseUpdate() }
            return applyLinkedExerciseList(session.exercises ?? [])
        } catch {
            #if DEBUG
            print("Failed to refresh exercises added elsewhere: \(error.localizedDescription)")
            #endif
            return LinkedSessionExerciseUpdate()
        }
    }

    private func applyLinkedExerciseList(_ remoteRows: [SavedSessionExercise]) -> LinkedSessionExerciseUpdate {
        let localByKey = Dictionary(uniqueKeysWithValues: workoutExercises.map { ($0.id.uuidString, $0) })
        let plan = LinkedExerciseListMerge.plan(
            local: workoutExercises.map { workout in
                LinkedExerciseListMerge.LocalExercise(
                    key: workout.id.uuidString,
                    remoteID: workout.remoteSessionExerciseID,
                    exerciseID: workout.exercise.id,
                    hasUnsyncedWork: workout.sets.contains { set in
                        let meaningful = workout.exercise.usesTimedMetrics
                            ? set.hasMeaningfulTimedMetrics
                            : set.hasMeaningfulStrengthMetrics
                        return meaningful && (set.remoteSetID == nil || dirtySetIDs.contains(set.id))
                    }
                )
            },
            remote: remoteRows.map {
                LinkedExerciseListMerge.RemoteExercise(remoteID: $0.id, exerciseID: $0.exerciseId)
            },
            removedRemoteIDs: removedLinkedSessionExerciseIDs
        )
        let remoteByID = Dictionary(uniqueKeysWithValues: remoteRows.map { ($0.id, $0) })
        var next: [WorkoutExercise] = []
        var added: [WorkoutExercise] = []
        for step in plan.steps {
            switch step {
            case let .keep(key, remoteID):
                guard var workout = localByKey[key] else { continue }
                if workout.remoteSessionExerciseID == nil {
                    workout.remoteSessionExerciseID = remoteID
                }
                next.append(workout)
            case let .adopt(remoteID):
                guard let row = remoteByID[remoteID] else { continue }
                let workout = workoutExercise(from: row)
                next.append(workout)
                added.append(workout)
            }
        }
        for row in remoteRows {
            for set in row.sets { rememberSetBaselineIfMissing(set) }
        }
        let removed = plan.removedKeys.compactMap { localByKey[$0] }
        let changed = workoutExercises.map(\.id) != next.map(\.id)
            || workoutExercises.map(\.remoteSessionExerciseID) != next.map(\.remoteSessionExerciseID)
            || !added.isEmpty
            || !removed.isEmpty
        workoutExercises = next
        if changed {
            saveWorkoutDraft()
            syncLiveActivity()
        }
        return LinkedSessionExerciseUpdate(added: added, removed: removed)
    }

    private func workoutExercise(from row: SavedSessionExercise) -> WorkoutExercise {
        let exercise = exercises.first { $0.id == row.exerciseId } ?? Exercise(
            id: row.exerciseId,
            name: row.exerciseName,
            exerciseType: row.exerciseType ?? "general",
            isArchived: false,
            categories: [],
            primaryMuscleCategoryName: nil,
            hasMuscleActivations: false,
            activationCount: 0,
            lastUsed: nil,
            icon: row.icon
        )
        let sets = row.sets.sorted { $0.order < $1.order }.map { $0.workoutSet(for: row.exerciseType) }
        return WorkoutExercise(
            exercise: exercise,
            sets: sets.isEmpty ? [defaultSet(for: exercise)] : sets,
            remoteSessionExerciseID: row.id
        )
    }

    private func createRemoteSessionIfNeeded(authToken: String) async throws -> String {
        if let remoteSessionID {
            logRemoteFlush("RemoteSession: using existing session id=\(remoteSessionID)")
            return remoteSessionID
        }

        if isEditingCompletedSession {
            throw ConvexClientError.query("Missing session while editing workout history.")
        }

        if let remoteSessionCreationTask {
            logRemoteFlush("RemoteSession: awaiting existing creation task")
            return try await remoteSessionCreationTask.value
        }

        logRemoteFlush("RemoteSession: creating")
        let task = Task<String, Error> {
            let session = try await client.mutation(
                path: "home:createSession",
                args: ConvexCreateSessionArgs(
                    startedAt: sessionStartDate.map { $0.timeIntervalSince1970 * 1_000 }
                ),
                authToken: authToken,
                as: SavedGymSession.self
            )
            return session.id
        }
        remoteSessionCreationTask = task

        do {
            let sessionID = try await task.value
            logRemoteFlush("RemoteSession: created id=\(sessionID)")
            remoteSessionID = sessionID
            remoteSessionCreationTask = nil
            saveWorkoutDraft()
            return sessionID
        } catch {
            remoteSessionCreationTask = nil
            logRemoteFlush("RemoteSession: failed \(error.localizedDescription)")
            throw error
        }
    }

    private func flushWorkoutToRemote(
        workoutExercises: [WorkoutExercise],
        authToken: String
    ) async throws {
        let pendingSetUpdateTasks = Array(setUpdateTasks.values)
        if !pendingSetUpdateTasks.isEmpty {
            logRemoteFlush("FlushWorkout: awaiting pending set updates count=\(pendingSetUpdateTasks.count)")
        }
        for task in pendingSetUpdateTasks {
            await task.value
        }

        if !remoteExerciseTasks.isEmpty {
            logRemoteFlush("FlushWorkout: awaiting pending remote exercise tasks count=\(remoteExerciseTasks.count)")
        }

        for workoutExercise in workoutExercises {
            try Task.checkCancellation()
            guard !isEndingSession else { return }
            guard self.workoutExercises.contains(where: { $0.id == workoutExercise.id }) else {
                logRemoteFlush("FlushWorkout: skipping removed exercise localID=\(workoutExercise.id)")
                continue
            }

            logRemoteFlush(
                "FlushWorkout: exercise localID=\(workoutExercise.id) exerciseID=\(workoutExercise.exercise.id) meaningfulSets=\(workoutExercise.meaningfulSets.count)"
            )
            _ = try await ensureRemoteSessionExerciseID(workoutExerciseID: workoutExercise.id, authToken: authToken)
            for set in workoutExercise.meaningfulSets where !removedSetIDs.contains(set.id) {
                guard set.remoteSetID == nil || dirtySetIDs.contains(set.id) else {
                    continue
                }
                logRemoteFlush("FlushWorkout: saving set localID=\(set.id)")
                try await saveSetNow(workoutExerciseID: workoutExercise.id, setID: set.id, authToken: authToken)
            }
        }

        logRemoteFlush("FlushWorkout: completed")
    }

    private var isCurrentWorkoutAccount: Bool {
        AuthStore().cachedLaunchUser?.id == cacheUserID
            && ConvexConfiguration.deploymentURL.absoluteString == cacheDeploymentURL
    }

    private var reconciliationState: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(WorkoutDraftCache.Draft(
            workoutExercises: workoutExercises, sessionStartDate: sessionStartDate,
            breakEndDate: breakEndDate, breakDurationSeconds: breakDurationSeconds,
            remoteSessionID: remoteSessionID, savedAt: sessionEndDate ?? .distantPast,
            pendingSetIDs: dirtySetIDs, removedRemoteSetIDs: removedRemoteSetIDs,
            removedRemoteExerciseIDs: removedLinkedSessionExerciseIDs
        ))) ?? Data()
    }

    private func restoreUnfinishedSessionIfNeeded(authToken: String) async throws {
        guard !isEndingSession, !isEditingCompletedSession else { return }
        let generation = UUID()
        sessionReconciliationGeneration = generation
        let cachedRemoteSessionID = remoteSessionID
        let localState = reconciliationState
        func canApply() -> Bool {
            !Task.isCancelled && sessionReconciliationGeneration == generation
                && isCurrentWorkoutAccount
                && !isEndingSession && !isEditingCompletedSession
                && reconciliationState == localState
        }
        let unfinished = try await client.query(
            path: "home:unfinishedSession", args: ConvexEmptyArgs(), authToken: authToken,
            as: UnfinishedSessionResponse.self
        )
        guard canApply() else { return }
        guard unfinished.hasUnfinished, let activeSession = unfinished.session,
              activeSession.status == "active" else {
            if cachedRemoteSessionID != nil {
                clearLocalWorkoutSession()
                sessionReplacementGeneration = UUID()
                sessionRestorationGeneration = UUID()
            }
            return
        }
        // A local-only workout may still be creating its remote session. Never
        // replace it with a query that began before that creation completed.
        if cachedRemoteSessionID == nil, sessionStartDate != nil { return }
        let startedAt = Date(timeIntervalSince1970: activeSession.startedAt / 1_000)
        guard WorkoutLaunchPolicy.canResume(
            startedAt: startedAt,
            savedAt: cachedRemoteSessionID == activeSession.id ? lastSessionActivity ?? startedAt : startedAt
        ) else {
            if cachedRemoteSessionID != nil {
                clearLocalWorkoutSession()
                sessionReplacementGeneration = UUID()
                sessionRestorationGeneration = UUID()
            }
            // Reading launch state must never end or delete a remote workout.
            return
        }
        let session = try await client.query(
            path: "sessions:getMineByIdWithSets",
            args: ConvexSessionIdArgs(sessionId: activeSession.id), authToken: authToken,
            as: SavedGymSession.self
        )
        guard canApply(), session.id == activeSession.id else { return }
        guard session.status == "active" else {
            if cachedRemoteSessionID != nil {
                clearLocalWorkoutSession()
                sessionReplacementGeneration = UUID()
                sessionRestorationGeneration = UUID()
            }
            return
        }
        // Preserve in-flight native writes. A subsequent foreground check can
        // reconcile once the existing write queue has drained.
        guard setUpdateTasks.isEmpty, remoteExerciseTasks.isEmpty,
              remoteSessionCreationTask == nil else { return }
        let localExercises = workoutExercises
        if cachedRemoteSessionID == session.id {
            // Confirmed absent rows no longer need a retry. The backend's
            // deletion endpoints intentionally reject already-missing IDs.
            removedLinkedSessionExerciseIDs.formIntersection(Set((session.exercises ?? []).map(\.id)))
            removedRemoteSetIDs.formIntersection(Set((session.exercises ?? []).flatMap { $0.sets.map(\.id) }))
        }
        remoteSessionID = session.id
        let restoredExercises = (session.exercises ?? []).filter {
            cachedRemoteSessionID != session.id || !removedLinkedSessionExerciseIDs.contains($0.id)
        }.map { sessionExercise in
            let exercise = exercises.first { $0.id == sessionExercise.exerciseId }
                ?? Exercise(
                    id: sessionExercise.exerciseId,
                    name: sessionExercise.exerciseName,
                    exerciseType: sessionExercise.exerciseType ?? "general",
                    isArchived: false,
                    categories: [],
                    primaryMuscleCategoryName: nil,
                    hasMuscleActivations: false,
                    activationCount: 0,
                    lastUsed: nil,
                    icon: sessionExercise.icon
                )
            let sortedSets = sessionExercise.sets.filter {
                cachedRemoteSessionID != session.id || !removedRemoteSetIDs.contains($0.id)
            }.sorted { $0.order < $1.order }
            let local = cachedRemoteSessionID == session.id ? localExercises.first {
                $0.remoteSessionExerciseID == sessionExercise.id
                    || ($0.remoteSessionExerciseID == nil && $0.exercise.id == sessionExercise.exerciseId)
            } : nil
            var workoutSets = sortedSets.map { remote -> WorkoutSet in
                var set = remote.workoutSet(for: sessionExercise.exerciseType)
                if let existing = local?.sets.first(where: { $0.remoteSetID == set.remoteSetID }) {
                    if dirtySetIDs.contains(existing.id) { return existing }
                    set.id = existing.id
                }
                return set
            }
            if let local {
                workoutSets += local.sets.filter { set in
                    dirtySetIDs.contains(set.id) && !workoutSets.contains { $0.id == set.id }
                }
            }
            return WorkoutExercise(
                id: local?.id ?? UUID(),
                exercise: exercise,
                sets: workoutSets.isEmpty ? [local?.sets.first(where: { $0.remoteSetID == nil }) ?? WorkoutSet()] : workoutSets,
                remoteSessionExerciseID: sessionExercise.id,
                plannedSuggestions: local?.plannedSuggestions ?? []
            )
        }

        var reconciledExercises = restoredExercises
        if cachedRemoteSessionID == session.id {
            reconciledExercises += localExercises.filter { local in
                (local.remoteSessionExerciseID == nil || local.sets.contains { dirtySetIDs.contains($0.id) })
                    && !restoredExercises.contains { $0.id == local.id }
            }
        } else {
            dirtySetIDs.removeAll()
            removedRemoteSetIDs.removeAll()
            removedWorkoutExerciseIDs.removeAll()
            removedLinkedSessionExerciseIDs.removeAll()
            removedSetIDs.removeAll()
        }
        let next = normalizedActiveWorkoutExercises(reconciledExercises)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let changed = (try? encoder.encode(next)) != (try? encoder.encode(workoutExercises))
        workoutExercises = next
        if cachedRemoteSessionID != nil, cachedRemoteSessionID != session.id { sessionReplacementGeneration = UUID() }
        if changed || cachedRemoteSessionID != session.id { sessionRestorationGeneration = UUID() }
        sessionStartDate = Date(timeIntervalSince1970: session.startedAt / 1_000)
        if cachedRemoteSessionID != session.id { breakEndDate = nil }
        saveWorkoutDraft()
        syncLiveActivity()
        // Resume the native write queue only after this session is confirmed active.
        for row in session.exercises ?? [] {
            for set in row.sets { rememberSetBaselineIfMissing(set) }
        }
        for id in removedRemoteSetIDs {
            guard !Task.isCancelled, isCurrentWorkoutAccount, !isEndingSession,
                  sessionReconciliationGeneration == generation, remoteSessionID == session.id else { return }
            await removeRemoteSet(id)
        }
        for id in removedLinkedSessionExerciseIDs {
            guard !Task.isCancelled, isCurrentWorkoutAccount, !isEndingSession,
                  sessionReconciliationGeneration == generation, remoteSessionID == session.id else { return }
            await removeRemoteExercise(id)
        }
        guard !Task.isCancelled, isCurrentWorkoutAccount, !isEndingSession,
              sessionReconciliationGeneration == generation, remoteSessionID == session.id else { return }
        for workout in workoutExercises {
            if workout.remoteSessionExerciseID == nil { syncWorkoutExercise(workout.id) }
            for set in workout.sets where dirtySetIDs.contains(set.id) {
                scheduleSetUpdate(workoutExerciseID: workout.id, setID: set.id)
            }
        }
    }

    private func clearLocalWorkoutSession(dismissLiveActivityImmediately: Bool = false) {
        sessionReconciliationGeneration = UUID()
        lastSessionActivity = nil
        workoutDraftSaveTask?.cancel()
        workoutDraftSaveTask = nil
        liveActivitySyncTask?.cancel()
        liveActivitySyncTask = nil
        let clearedSessionStartDate = sessionStartDate
        let clearedExerciseCount = workoutExercises.count
        let clearedSetCount = totalSetCount
        let clearedBreakEndDate = breakEndDate

        setUpdateTasks.values.forEach { $0.cancel() }
        setUpdateTasks.removeAll()
        setUpdateGenerations.removeAll()
        dirtySetIDs.removeAll()
        removedRemoteSetIDs.removeAll()
        remoteExerciseTasks.values.forEach { $0.cancel() }
        remoteExerciseTasks.removeAll()
        removedWorkoutExerciseIDs.removeAll()
        removedLinkedSessionExerciseIDs.removeAll()
        removedSetIDs.removeAll()

        workoutExercises = []
        sessionStartDate = nil
        sessionEndDate = nil
        breakEndDate = nil
        remoteSessionID = nil
        remoteSessionCreationTask = nil
        workoutDraftCache.clear()
        saveWeeklyBodyMapWidgetState()

        if dismissLiveActivityImmediately {
            liveActivityController.discard(
                sessionStartDate: clearedSessionStartDate,
                exerciseCount: clearedExerciseCount,
                setCount: clearedSetCount,
                breakEndDate: clearedBreakEndDate,
                breakDurationSeconds: breakDurationSeconds
            )
        } else {
            syncLiveActivity()
        }
    }

    private func syncWorkoutExercise(_ workoutExerciseID: WorkoutExercise.ID) {
        guard let authToken = currentAuthToken else {
            return
        }

        Task {
            do {
                _ = try await ensureRemoteSessionExerciseID(
                    workoutExerciseID: workoutExerciseID,
                    authToken: authToken
                )
                if let workoutExercise = workoutExercises.first(where: { $0.id == workoutExerciseID }) {
                    for set in workoutExercise.sets where set.hasMeaningfulStrengthMetrics {
                        scheduleSetUpdate(workoutExerciseID: workoutExerciseID, setID: set.id)
                    }
                }
            } catch is CancellationError {
            } catch {
                recordBackgroundSyncError(error)
            }
        }
    }

    /// Workout edits are saved locally first. A transient background-sync
    /// failure should not interrupt the user; the next save/finish attempt
    /// will reconcile the retained draft with Convex.
    private func recordBackgroundSyncError(_ error: Error) {
        guard !Task.isCancelled, !ConvexRequestErrorPolicy.isCancellation(error),
              !ConvexClientError.isTransient(error) else {
            return
        }

        errorMessage = error.localizedDescription
    }

    private func scheduleSetUpdate(workoutExerciseID: WorkoutExercise.ID, setID: WorkoutSet.ID) {
        dirtySetIDs.insert(setID)
        guard !isEndingSession, let authToken = currentAuthToken else {
            return
        }

        setUpdateTasks[setID]?.cancel()
        let generation = UUID()
        setUpdateGenerations[setID] = generation
        setUpdateTasks[setID] = Task { [weak self] in
            guard let self else { return }

            do {
                try await Task.sleep(for: .seconds(2))
                try Task.checkCancellation()
                try await self.saveSetNow(
                    workoutExerciseID: workoutExerciseID,
                    setID: setID,
                    authToken: authToken
                )
                if self.setUpdateGenerations[setID] == generation {
                    self.dirtySetIDs.remove(setID)
                }
            } catch is CancellationError {
            } catch {
                self.recordBackgroundSyncError(error)
            }

            // A cancelled debounce may finish after its replacement has been
            // installed. Only the newest task may clear the tracked handle.
            if self.setUpdateGenerations[setID] == generation {
                self.setUpdateTasks[setID] = nil
                self.setUpdateGenerations[setID] = nil
            }
        }
    }

    private func saveSetNow(
        workoutExerciseID: WorkoutExercise.ID,
        setID: WorkoutSet.ID,
        authToken: String
    ) async throws {
        try Task.checkCancellation()
        guard !isEndingSession else { return }
        guard let workoutExercise = workoutExercises.first(where: { $0.id == workoutExerciseID }),
              let set = workoutExercise.sets.first(where: { $0.id == setID }),
              !removedWorkoutExerciseIDs.contains(workoutExerciseID),
              !removedSetIDs.contains(setID),
              (workoutExercise.exercise.usesTimedMetrics ? set.hasMeaningfulTimedMetrics : set.hasMeaningfulStrengthMetrics) else {
            return
        }

        logRemoteFlush("SaveSet: ensuring remote set localID=\(setID)")
        let remoteSetID = try await ensureRemoteSetID(
            workoutExerciseID: workoutExerciseID,
            setID: setID,
            authToken: authToken
        )

        try Task.checkCancellation()
        guard !isEndingSession else { return }

        guard let currentSet = workoutExercises
            .first(where: { $0.id == workoutExerciseID })?
            .sets
            .first(where: { $0.id == setID }),
              (workoutExercise.exercise.usesTimedMetrics ? currentSet.hasMeaningfulTimedMetrics : currentSet.hasMeaningfulStrengthMetrics),
            !removedSetIDs.contains(setID) else {
            return
        }

        logRemoteFlush(
            "SaveSet: updating remoteSetID=\(remoteSetID) reps=\(currentSet.repsValue) weight=\(currentSet.weightValue)"
        )
        let baseline = syncedSetBaselines[remoteSetID]
        let saved = try await client.mutation(
            path: "sessions:updateSet",
            args: ConvexUpdateSetArgs(
                setId: remoteSetID,
                metrics: remoteMetrics(for: currentSet, exerciseType: workoutExercise.exercise.exerciseType),
                baseMetrics: baseline?.metrics,
                baseNotes: baseline?.notes
            ),
            authToken: authToken,
            as: SavedExerciseSet.self
        )
        rememberSetBaseline(saved)
    }

    private func rememberSetBaseline(_ set: SavedExerciseSet) {
        syncedSetBaselines[set.id] = SyncedSetBaseline(metrics: set.metrics.convexMetrics, notes: set.notes ?? "")
    }

    private func rememberSetBaselineIfMissing(_ set: SavedExerciseSet) {
        if syncedSetBaselines[set.id] == nil {
            rememberSetBaseline(set)
        }
    }

    private func remoteMetrics(for set: WorkoutSet, exerciseType: String) -> ConvexSetMetrics {
        switch exerciseType {
        case "activity":
            return .activity(
                durationMinutes: Double(set.repsValue) / 60,
                effort: min(max(set.weightValue, 0), 100)
            )
        case "cardio":
            return .cardio(
                durationMinutes: Double(set.repsValue) / 60,
                effort: min(max(set.weightValue, 0), 100)
            )
        case "holds":
            return .holds(
                durationSeconds: set.repsValue,
                quality: min(max(set.weightValue, 0), 100)
            )
        default:
            return .strength(reps: set.repsValue, weightLb: set.weightValue)
        }
    }

    private func ensureRemoteSessionExerciseID(
        workoutExerciseID: WorkoutExercise.ID,
        authToken: String
    ) async throws -> String {
        if let remoteID = workoutExercises.first(where: { $0.id == workoutExerciseID })?.remoteSessionExerciseID {
            logRemoteFlush("RemoteExercise: using existing id=\(remoteID) localID=\(workoutExerciseID)")
            return remoteID
        }

        if let task = remoteExerciseTasks[workoutExerciseID] {
            logRemoteFlush("RemoteExercise: awaiting existing task localID=\(workoutExerciseID)")
            return try await task.value
        }

        guard let workoutExercise = workoutExercises.first(where: { $0.id == workoutExerciseID }) else {
            throw CancellationError()
        }

        logRemoteFlush("RemoteExercise: adding exerciseID=\(workoutExercise.exercise.id) localID=\(workoutExerciseID)")
        let task = Task<String, Error> {
            let sessionID = try await createRemoteSessionIfNeeded(authToken: authToken)
            let response = try await client.mutation(
                path: "sessions:addExerciseToSession",
                args: ConvexAddExerciseToSessionArgs(
                    sessionId: sessionID,
                    exerciseId: workoutExercise.exercise.id
                ),
                authToken: authToken,
                as: AddExerciseToSessionResponse.self
            )
            let remoteID = response.sessionExerciseId
            guard !removedWorkoutExerciseIDs.contains(workoutExerciseID),
                  workoutExercises.contains(where: { $0.id == workoutExerciseID }) else {
                await removeRemoteExercise(remoteID)
                throw CancellationError()
            }
            try await refreshRemoteSetIDs(
                workoutExerciseID: workoutExerciseID,
                sessionExerciseID: remoteID,
                authToken: authToken,
                localSetIDs: workoutExercise.sets.map(\.id)
            )
            guard !removedWorkoutExerciseIDs.contains(workoutExerciseID),
                  let exerciseIndex = workoutExercises.firstIndex(where: { $0.id == workoutExerciseID }) else {
                await removeRemoteExercise(remoteID)
                throw CancellationError()
            }
            workoutExercises[exerciseIndex].remoteSessionExerciseID = remoteID
            saveWorkoutDraft()
            return remoteID
        }
        remoteExerciseTasks[workoutExerciseID] = task

        do {
            let remoteID = try await task.value
            remoteExerciseTasks[workoutExerciseID] = nil
            return remoteID
        } catch {
            remoteExerciseTasks[workoutExerciseID] = nil
            logRemoteFlush("RemoteExercise: failed localID=\(workoutExerciseID) \(error.localizedDescription)")
            throw error
        }
    }

    private func ensureRemoteSessionExerciseIDForSaving(
        workoutExerciseID: WorkoutExercise.ID,
        authToken: String
    ) async throws -> String {
        // `ensureRemoteSessionExerciseID` already returns an existing mapping,
        // awaits an in-flight add, or creates the exercise once. Calling the
        // add mutation again here caused retries and edits to target sessions
        // the server had already completed.
        try await ensureRemoteSessionExerciseID(
            workoutExerciseID: workoutExerciseID,
            authToken: authToken
        )
    }

    private func ensureRemoteSetID(
        workoutExerciseID: WorkoutExercise.ID,
        setID: WorkoutSet.ID,
        authToken: String
    ) async throws -> String {
        if let task = remoteSetCreationTasks[setID] { return try await task.value }
        // Creation is shared independently of a cancelled metric-save debounce.
        // Its result is reconciled by local identity, never by row position.
        let task = Task<String, Error> {
            let sessionExerciseID = try await ensureRemoteSessionExerciseIDForSaving(
                workoutExerciseID: workoutExerciseID, authToken: authToken
            )
            guard let set = workoutExercises.first(where: { $0.id == workoutExerciseID })?
                .sets.first(where: { $0.id == setID }), !removedSetIDs.contains(setID) else {
                throw CancellationError()
            }
            if let remoteID = set.remoteSetID { return remoteID }
            guard let inserted = try await insertEmptyRemoteSet(
                sessionExerciseID: sessionExerciseID, authToken: authToken, clientSetID: setID.uuidString
            ) else {
                throw ConvexClientError.query("The server did not return the created set ID. Please update the backend.")
            }
            guard !removedSetIDs.contains(setID), !removedWorkoutExerciseIDs.contains(workoutExerciseID),
                  let exerciseIndex = workoutExercises.firstIndex(where: { $0.id == workoutExerciseID }),
                  let setIndex = workoutExercises[exerciseIndex].sets.firstIndex(where: { $0.id == setID }) else {
                await removeRemoteSet(inserted.id)
                throw CancellationError()
            }
            workoutExercises[exerciseIndex].sets[setIndex].remoteSetID = inserted.id
            saveWorkoutDraft()
            return inserted.id
        }
        remoteSetCreationTasks[setID] = task
        defer { remoteSetCreationTasks[setID] = nil }
        return try await task.value
    }

    private func insertEmptyRemoteSet(
        sessionExerciseID: String,
        authToken: String,
        clientSetID: String
    ) async throws -> RemoteSetReference? {
        let response = try await client.mutationValue(
            path: "sessions:insertEmptySet",
            args: ConvexInsertEmptySetArgs(sessionExerciseId: sessionExerciseID, clientSetId: clientSetID),
            authToken: authToken,
            as: InsertEmptySetResponse.self
        )
        return response?.set
    }

    private func refreshRemoteSetIDs(
        workoutExerciseID: WorkoutExercise.ID,
        sessionExerciseID: String,
        authToken: String,
        localSetIDs: [WorkoutSet.ID]
    ) async throws {
        let remoteSets = try await remoteSetsForSessionExercise(
            sessionID: try await createRemoteSessionIfNeeded(authToken: authToken),
            sessionExerciseID: sessionExerciseID,
            authToken: authToken
        )
        assignRemoteSetIDs(workoutExerciseID: workoutExerciseID, remoteSets: remoteSets, localSetIDs: localSetIDs)
    }

    private func remoteSetsForSessionExercise(
        sessionID: String,
        sessionExerciseID: String,
        authToken: String
    ) async throws -> [SavedExerciseSet] {
        let session = try await client.query(
            path: "sessions:getMineByIdWithSets",
            args: ConvexSessionIdArgs(sessionId: sessionID),
            authToken: authToken,
            as: SavedGymSession.self
        )

        let sets = session.exercises?
            .first(where: { $0.id == sessionExerciseID })?
            .sets
            .sorted(by: { $0.order < $1.order }) ?? []
        logRemoteFlush(
            "RemoteSets: fetched count=\(sets.count) sessionID=\(sessionID) sessionExerciseID=\(sessionExerciseID)"
        )
        return sets
    }

    private func logRemoteFlush(_ message: String) {
        #if DEBUG
        print(message)
        #endif
    }

    private func assignRemoteSetIDs(
        workoutExerciseID: WorkoutExercise.ID,
        remoteSets: [SavedExerciseSet],
        localSetIDs: [WorkoutSet.ID]? = nil
    ) {
        guard let exerciseIndex = workoutExercises.firstIndex(where: { $0.id == workoutExerciseID }) else { return }
        // Only bootstrap rows from the snapshot captured before exercise creation.
        let originalIDs = localSetIDs ?? workoutExercises[exerciseIndex].sets.map(\.id)
        let sortedRemoteSets = remoteSets.sorted { $0.order < $1.order }
        for (localID, remote) in zip(originalIDs, sortedRemoteSets) {
            guard let index = workoutExercises[exerciseIndex].sets.firstIndex(where: { $0.id == localID }) else {
                Task { await removeRemoteSet(remote.id) }
                continue
            }
            rememberSetBaselineIfMissing(remote)
            guard workoutExercises[exerciseIndex].sets[index].remoteSetID == nil else { continue }
            workoutExercises[exerciseIndex].sets[index].remoteSetID = remote.id
        }
        saveWorkoutDraft()
    }

    private func removeRemoteSet(_ setID: String) async {
        guard let authToken = currentAuthToken else {
            return
        }

        do {
            _ = try await client.mutation(
                path: "sessions:removeSet",
                args: ConvexSetIdArgs(setId: setID),
                authToken: authToken,
                as: ConvexOKResponse.self
            )
        } catch {
            recordBackgroundSyncError(error)
        }
    }

    private func removeRemoteExercise(_ sessionExerciseID: String) async {
        guard let authToken = currentAuthToken else {
            return
        }

        do {
            _ = try await client.mutation(
                path: "sessions:removeExerciseFromSession",
                args: ConvexSessionExerciseIdArgs(sessionExerciseId: sessionExerciseID),
                authToken: authToken,
                as: ConvexOKResponse.self
            )
        } catch {
            recordBackgroundSyncError(error)
        }
    }

    /// Cancels debounced set writes so finishing a workout does not wait out
    /// their delay and then repeat the same saves. In-flight requests are
    /// allowed to settle before the snapshot commit.
    private func stopIncrementalSessionSync() async {
        workoutDraftSaveTask?.cancel()
        workoutDraftSaveTask = nil
        liveActivitySyncTask?.cancel()
        liveActivitySyncTask = nil

        let flushTask = pendingWorkoutFlushTask
        pendingWorkoutFlushTask = nil
        flushTask?.cancel()

        let setTasks = Array(setUpdateTasks.values)
        setUpdateTasks.values.forEach { $0.cancel() }
        setUpdateTasks.removeAll()
        setUpdateGenerations.removeAll()

        let exerciseTasks = Array(remoteExerciseTasks.values)
        remoteExerciseTasks.values.forEach { $0.cancel() }
        remoteExerciseTasks.removeAll()

        if let flushTask {
            await flushTask.value
        }
        for task in setTasks {
            await task.value
        }
        for task in exerciseTasks {
            _ = try? await task.value
        }
    }

    /// One round trip writes every exercise and set, then finishes the session
    /// when requested. Matching on client set ids makes a retry after a lost
    /// response update the same rows instead of failing or duplicating them.
    private func commitRemoteWorkout(
        workoutExercises: [WorkoutExercise],
        authToken: String,
        complete: Bool,
        startedAt: Date?,
        endedAt: Date?,
        pruneMissingExercises: Bool
    ) async throws {
        if remoteSessionID == nil, let remoteSessionCreationTask {
            remoteSessionID = try await remoteSessionCreationTask.value
            self.remoteSessionCreationTask = nil
        }

        let response = try await client.mutation(
            path: "sessions:commitWorkoutSnapshot",
            args: ConvexCommitWorkoutArgs(
                sessionId: remoteSessionID,
                startedAt: startedAt.map { $0.timeIntervalSince1970 * 1_000 },
                endedAt: endedAt.map { $0.timeIntervalSince1970 * 1_000 },
                complete: complete,
                pruneMissingExercises: pruneMissingExercises,
                removedSessionExerciseIds: Array(removedLinkedSessionExerciseIDs),
                exercises: workoutExercises.map { workoutExercise in
                    ConvexCommitWorkoutArgs.ExerciseValue(
                        exerciseId: workoutExercise.exercise.id,
                        sessionExerciseId: workoutExercise.remoteSessionExerciseID,
                        sets: workoutExercise.meaningfulSets.map { set in
                            ConvexCommitWorkoutArgs.SetValue(
                                clientSetId: set.id.uuidString,
                                setId: set.remoteSetID,
                                metrics: remoteMetrics(for: set, exerciseType: workoutExercise.exercise.exerciseType),
                                notes: set.comment
                            )
                        }
                    )
                }
            ),
            authToken: authToken,
            as: CommitWorkoutResponse.self
        )
        remoteSessionID = response.sessionId
    }

    func discardSession() {
        clearLocalWorkoutSession(dismissLiveActivityImmediately: true)
    }

    private func replaceCurrentSession(
        exercises: [WorkoutExercise],
        remoteSessionID: String?,
        sessionStartDate: Date,
        sessionEndDate: Date? = nil
    ) {
        sessionReconciliationGeneration = UUID()
        dirtySetIDs.removeAll()
        removedRemoteSetIDs.removeAll()
        lastSessionActivity = nil
        setUpdateTasks.values.forEach { $0.cancel() }
        setUpdateTasks.removeAll()
        setUpdateGenerations.removeAll()
        remoteExerciseTasks.values.forEach { $0.cancel() }
        remoteExerciseTasks.removeAll()
        removedWorkoutExerciseIDs.removeAll()
        removedLinkedSessionExerciseIDs.removeAll()
        removedSetIDs.removeAll()
        remoteSessionCreationTask = nil

        workoutExercises = normalizedActiveWorkoutExercises(exercises)
        self.remoteSessionID = remoteSessionID
        self.sessionStartDate = sessionStartDate
        self.sessionEndDate = sessionEndDate
        breakEndDate = nil
        errorMessage = nil
        if sessionEndDate == nil {
            saveWorkoutDraft()
            syncLiveActivity()
        } else {
            workoutDraftCache.clear()
            liveActivityController.end(
                sessionStartDate: nil,
                exerciseCount: 0,
                setCount: 0,
                breakEndDate: nil,
                breakDurationSeconds: breakDurationSeconds
            )
        }
    }

    private func deleteRemoteSession(sessionID: String, authToken: String) async throws -> Bool {
        try await client.mutation(
            path: "sessions:deleteSession",
            args: ConvexSessionIdArgs(sessionId: sessionID),
            authToken: authToken
        )
        return true
    }

    private func remoteSessionIsNoLongerActive(sessionID: String, authToken: String) async -> Bool {
        guard let unfinished = try? await client.query(
            path: "home:unfinishedSession",
            args: ConvexEmptyArgs(),
            authToken: authToken,
            as: UnfinishedSessionResponse.self
        ) else {
            // Do not drop the local draft for a connectivity or auth error.
            return false
        }

        return !unfinished.hasUnfinished || unfinished.session?.id != sessionID
    }

    private func startWorkoutSessionIfNeeded() {
        if sessionStartDate == nil {
            exerciseHistory.stopPreloading()
            sessionStartDate = Date()
            saveWorkoutDraft()
            if let currentAuthToken {
                Task {
                    _ = try? await createRemoteSessionIfNeeded(authToken: currentAuthToken)
                }
            }
        }
    }

    private func syncLiveActivity() {
        guard !isEditingCompletedSession else {
            liveActivityController.end(
                sessionStartDate: nil,
                exerciseCount: 0,
                setCount: 0,
                breakEndDate: nil,
                breakDurationSeconds: breakDurationSeconds
            )
            return
        }

        breakEndDate = activeBreakEndDate

        guard let sessionStartDate else {
            liveActivityController.end(
                sessionStartDate: nil,
                exerciseCount: workoutExercises.count,
                setCount: totalSetCount,
                breakEndDate: breakEndDate,
                breakDurationSeconds: breakDurationSeconds
            )
            breakEndDate = nil
            workoutDraftCache.clear()
            return
        }

        liveActivityController.startOrUpdate(
            sessionStartDate: sessionStartDate,
            exerciseCount: workoutExercises.count,
            setCount: totalSetCount,
            breakEndDate: breakEndDate,
            breakDurationSeconds: breakDurationSeconds
        )
    }

    private var activeBreakEndDate: Date? {
        return breakEndDate
    }
}
