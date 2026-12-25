import Foundation
import Combine

private struct EnsureLinkedExerciseArgs: Encodable {
    let sessionId: String
    let exerciseId: String
}

private struct RefreshSessionInviteStateArgs: Encodable {
    let sessionId: String?
}

final class WorkoutSessionStore: ObservableObject {
    let exerciseRemoval = SessionExerciseRemovalUndo()
    @Published var inviteState: SessionInviteState?
    @Published var inviteRefreshError: String?
    @Published var externallyAddedCards: [AppCardItem] = []
    @Published private(set) var isEnsuringPartnerExercise = false
    @Published private(set) var partnerExerciseError: String?
    @Published private var rowsByExerciseID: [AppCardItem.ID: WorkoutRowsStorage]
    private var partnerEditors: [String: PartnerSetEditor] = [:]
    private var partnerAuthToken: (() async -> String?)?
    private var progressByExerciseID: [String: ExerciseProgressResponse] = [:]

    private let exerciseHistory: ExerciseHistoryCache<ExerciseProgressResponse>?
    private let inviteClient = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    init(cards: [AppCardItem] = [], exerciseHistory: ExerciseHistoryCache<ExerciseProgressResponse>? = nil) {
        self.exerciseHistory = exerciseHistory
        rowsByExerciseID = Dictionary(
            uniqueKeysWithValues: cards.map { card in
                (card.id, WorkoutRowsStorage(card: card))
            }
        )
    }

    func updatePartnerEditors(state: SessionInviteState?, authToken: @escaping () async -> String?) {
        partnerAuthToken = authToken
        if let state, let sessionID = state.sessionId, state.friend != nil {
            for row in state.friendExercises {
                let key = "SashasGym.partnerSets.\(sessionID).\(row.id)"
                guard UserDefaults.standard.data(forKey: key) != nil else { continue }
                let card = AppCardItem(exerciseID: row.exerciseId, icon: row.icon ?? "figure.strengthtraining.traditional",
                    title: row.exerciseName, exerciseType: row.exerciseType, sets: [], previousEntries: [], image: .pic)
                _ = partnerEditor(for: card, state: state, exercise: row)
            }
        }
        for editor in partnerEditors.values {
            editor.refreshAuthToken = authToken
            let row = state?.friendExercises.first { $0.id == editor.sessionExerciseID }
            editor.synchronize(exercise: row, canEdit: state?.sessionId == editor.sessionID && state?.friend != nil && state?.friendSessionStatus == "active")
            editor.resumePendingSave()
        }
    }

    func partnerEditor(for card: AppCardItem, state: SessionInviteState, exercise: SavedSessionExercise) -> PartnerSetEditor? {
        guard let sessionID = state.sessionId else { return nil }
        let key = "\(sessionID):\(exercise.id)"
        if let editor = partnerEditors[key] { return editor }
        let editor = PartnerSetEditor(card: card, sessionID: sessionID, exercise: exercise)
        editor.refreshAuthToken = partnerAuthToken
        editor.synchronize(exercise: exercise, canEdit: state.friendSessionStatus == "active")
        partnerEditors[key] = editor
        return editor
    }

    func flushPartnerSets() async throws {
        for editor in partnerEditors.values { try await editor.flush() }
    }

    func ensurePartnerExercise(for card: AppCardItem) async {
        guard let state = inviteState, state.friend != nil, let sessionID = state.sessionId,
              let exerciseID = card.exerciseID,
              !state.friendExercises.contains(where: { $0.exerciseId == exerciseID }) else { return }
        guard !isEnsuringPartnerExercise else { return }
        isEnsuringPartnerExercise = true
        partnerExerciseError = nil
        defer { isEnsuringPartnerExercise = false }
        do {
            guard let token = await partnerAuthToken?() else { throw ConvexClientError.query("Authentication required") }
            _ = try await inviteClient.mutation(path: "sessionInvites:ensureLinkedExercise",
                args: EnsureLinkedExerciseArgs(sessionId: sessionID, exerciseId: exerciseID),
                authToken: token, as: ConvexOKResponse.self)
            inviteState = try await inviteClient.query(path: "sessionInvites:state",
                args: RefreshSessionInviteStateArgs(sessionId: sessionID), authToken: token, as: SessionInviteState.self)
            partnerExerciseError = nil
        } catch {
            partnerExerciseError = "Couldn’t add this exercise to your friend’s session. Try again."
        }
    }

    func storage(for card: AppCardItem) -> WorkoutRowsStorage {
        rowsByExerciseID[card.id] ?? WorkoutRowsStorage(card: card)
    }

    func save(_ storage: WorkoutRowsStorage, for card: AppCardItem) {
        guard rowsByExerciseID[card.id] != storage else { return }
        rowsByExerciseID[card.id] = storage
    }

    /// Refresh the row projection after launch reconciliation while retaining
    /// the exercise pager, history cache and session-scoped suggestion settings.
    func applyRestoredWorkout(_ exercises: [WorkoutExercise]) {
        let ids = Set(exercises.map(\.id))
        rowsByExerciseID = rowsByExerciseID.filter { ids.contains($0.key) }
        for workout in exercises {
            let card = workout.exerciseCardItem
            var rows = storage(for: card)
            let ghosts = rows.sets.filter(\.isGhostDraft)
            rows.sets = workout.sets + ghosts
            rows.plannedSuggestions = workout.plannedSuggestions
            rows.suppressContextualSuggestionsForPlan()
            save(rows, for: card)
        }
    }

    func setPlannedSuggestions(_ suggestions: [WorkoutSet], for card: AppCardItem) {
        var storage = storage(for: card)
        storage.plannedSuggestions = suggestions
        storage.suppressContextualSuggestionsForPlan()
        save(storage, for: card)
    }

    func removeStorage(for card: AppCardItem) {
        rowsByExerciseID.removeValue(forKey: card.id)
    }

    func currentSets(for card: AppCardItem) -> [ExerciseSetSummary] {
        storage(for: card).summarySets
    }

    func currentPlannedSuggestions(for card: AppCardItem) -> [WorkoutSet] {
        storage(for: card).plannedSuggestions
    }

    func currentProgressSets(for card: AppCardItem) -> [ExerciseProgressSet] {
        storage(for: card).sets.compactMap(\.progressChartSet)
    }

    func currentWorkoutSets(for card: AppCardItem) -> [WorkoutSet] {
        storage(for: card).sets.filter { !$0.isGhostDraft }
    }

    func cachedProgress(forExerciseID exerciseID: String) -> ExerciseProgressResponse? {
        if let exerciseHistory { return exerciseHistory.cached(exerciseID) }
        return progressByExerciseID[exerciseID]
    }

    func restoreProgressCache() async {
        await exerciseHistory?.restore()
    }

    func loadProgress(forExerciseID exerciseID: String, authToken: String) async throws -> ExerciseProgressResponse? {
        let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)
        let fetch: ExerciseHistoryCache<ExerciseProgressResponse>.Fetch = { id in
            try await client.exerciseProgress(exerciseID: id, authToken: authToken)
        }
        if let exerciseHistory { return try await exerciseHistory.load(exerciseID, fetch: fetch) }
        return try await fetch(exerciseID)
    }

    func updateSuggestion(for card: AppCardItem, previousEntries: [PreviousExerciseEntry]) {
        var currentStorage = storage(for: card)
        guard currentStorage.areSuggestionsEnabled, currentStorage.plannedSuggestions.isEmpty else { return }
        guard !currentStorage.historicalSets.isEmpty else {
            if currentStorage.isSuggestionVisible {
                currentStorage.isSuggestionVisible = false
                currentStorage.suggestedSet = WorkoutSet(id: currentStorage.suggestedSet.id, weight: "", reps: "")
                save(currentStorage, for: card)
            }
            return
        }
        guard currentStorage.suggestedSet.weight.isEmpty,
              currentStorage.suggestedSet.reps.isEmpty else { return }

        let suggestion = Self.suggestion(from: previousEntries)
        guard !suggestion.weight.isEmpty || !suggestion.reps.isEmpty else { return }
        guard currentStorage.suggestedSet.weight != suggestion.weight
                || currentStorage.suggestedSet.reps != suggestion.reps else { return }
        currentStorage.suggestedSet = WorkoutSet(
            id: currentStorage.suggestedSet.id,
            weight: suggestion.weight,
            reps: suggestion.reps
        )
        currentStorage.isSuggestionVisible = true
        save(currentStorage, for: card)
    }

    func updateProgress(for card: AppCardItem, progress: ExerciseProgressResponse) {
        if exerciseHistory == nil, let exerciseID = card.exerciseID {
            progressByExerciseID[exerciseID] = progress
        }

        var currentStorage = storage(for: card)
        let historicalSets = progress.repHistory.historicalSetsByRecency
        let benchmark = progress.personalRecordBenchmark
        var didChange = false

        if currentStorage.historicalSets != historicalSets {
            currentStorage.historicalSets = historicalSets
            didChange = true
        }

        if currentStorage.personalRecordBenchmark != benchmark {
            currentStorage.personalRecordBenchmark = benchmark
            didChange = true
        }

        if historicalSets.isEmpty {
            if currentStorage.isSuggestionVisible || !currentStorage.suggestedSet.weight.isEmpty || !currentStorage.suggestedSet.reps.isEmpty {
                currentStorage.isSuggestionVisible = false
                currentStorage.suggestedSet = WorkoutSet(id: currentStorage.suggestedSet.id, weight: "", reps: "")
                didChange = true
            }
        } else if currentStorage.areSuggestionsEnabled && currentStorage.plannedSuggestions.isEmpty
                    && currentStorage.suggestedSet.weight.isEmpty && currentStorage.suggestedSet.reps.isEmpty {
            let suggestion = Self.suggestion(from: progress.repHistory)
            if !suggestion.weight.isEmpty || !suggestion.reps.isEmpty {
                if currentStorage.suggestedSet.weight != suggestion.weight
                    || currentStorage.suggestedSet.reps != suggestion.reps {
                    currentStorage.suggestedSet = WorkoutSet(
                        id: currentStorage.suggestedSet.id,
                        weight: suggestion.weight,
                        reps: suggestion.reps
                    )
                    currentStorage.isSuggestionVisible = true
                    didChange = true
                }
            }
        }

        guard didChange else { return }
        save(currentStorage, for: card)
    }

    static func suggestion(from previousEntries: [PreviousExerciseEntry]) -> WorkoutSet {
        let validEntries = previousEntries.filter { entry in
            let lower = entry.daysAgo.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if lower == "today" || lower == "0d" { return false }
            if entry.date.lowercased() == "today" { return false }
            return true
        }
        let recentFirstSets = validEntries.prefix(3).compactMap { entry -> (weight: Double, reps: Int)? in
            guard let firstSet = entry.sets.first else { return nil }
            guard let weight = Double(firstSet.weight), let reps = Int(firstSet.reps) else { return nil }
            return (weight, reps)
        }

        guard !recentFirstSets.isEmpty else {
            return WorkoutSet(weight: "", reps: "")
        }

        let weights = recentFirstSets.map { $0.weight }
        let repsList = recentFirstSets.map { $0.reps }

        if let medWeight = median(of: weights), let medReps = median(of: repsList) {
            let formattedWeight = formatWeight(medWeight)
            return WorkoutSet(weight: formattedWeight, reps: String(medReps))
        }

        return WorkoutSet(weight: "", reps: "")
    }

    static func suggestion(from progressHistory: [ExerciseProgressSession]) -> WorkoutSet {
        let validSessions = progressHistory.filter { session in
            guard let date = session.dateValue else { return false }
            return !Calendar.current.isDateInToday(date)
        }
        let recentFirstSets = validSessions
            .sorted { first, second in
                (first.dateValue ?? .distantPast) > (second.dateValue ?? .distantPast)
            }
            .prefix(3)
            .compactMap { $0.sets.first }

        guard !recentFirstSets.isEmpty,
              let medWeight = median(of: recentFirstSets.map(\.weight)),
              let medReps = median(of: recentFirstSets.map(\.reps)) else {
            return WorkoutSet(weight: "", reps: "")
        }

        return WorkoutSet(weight: formatWeight(medWeight), reps: String(medReps))
    }

    private static func median(of values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let count = sorted.count
        if count % 2 == 1 {
            return sorted[count / 2]
        } else {
            return (sorted[count / 2 - 1] + sorted[count / 2]) / 2.0
        }
    }

    private static func median(of values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let count = sorted.count
        if count % 2 == 1 {
            return sorted[count / 2]
        } else {
            return (sorted[count / 2 - 1] + sorted[count / 2]) / 2
        }
    }

    private static func formatWeight(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

extension WorkoutRowsStorage {
    init(card: AppCardItem) {
        let workingSets = card.sets.map {
            WorkoutSet(weight: $0.weight, reps: $0.reps)
        }
        let trailingDraft: [WorkoutSet] = card.exerciseType == "activity"
            ? []
            : [WorkoutSet(weight: "", reps: "", isGhostDraft: true)]
        let historical = card.progressHistory.historicalSetsByRecency
        let suggestion = WorkoutSessionStore.suggestion(from: card.previousEntries)
        let isSuggestionPresent = !historical.isEmpty && (!suggestion.weight.isEmpty || !suggestion.reps.isEmpty)

        self.init(
            sets: workingSets + trailingDraft,
            suggestedSet: isSuggestionPresent ? suggestion : WorkoutSet(),
            isSuggestionVisible: isSuggestionPresent,
            historicalSets: historical
        )
    }

    var summarySets: [ExerciseSetSummary] {
        sets
            .filter { !$0.isGhostDraft }
            .map { ExerciseSetSummary(reps: $0.reps, weight: $0.weight) }
    }
}
