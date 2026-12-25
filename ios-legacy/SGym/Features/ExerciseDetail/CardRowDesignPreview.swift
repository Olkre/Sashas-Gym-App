import SwiftUI

struct CardRowDesignPreview: View {
    var card: AppCardItem
    @ObservedObject var sessionStore: WorkoutSessionStore
    var timedMode: TimedActivitySetRow.Mode?
    var requestDeleteGhostExercise: () -> Void = {}
    var persistStorage: ((AppCardItem, WorkoutRowsStorage) -> Void)?
    var startBreakTimer: () -> Void = {}
    var isSessionActive = true
    var requestRecommendedExercises: () -> Void = {}
    @State private var rowWidth: CGFloat = 180
    @State private var timedSets: [WorkoutSet]
    @Binding var showPRToast: Bool
    @Binding var prToast: Toast

    init(
        card: AppCardItem,
        sessionStore: WorkoutSessionStore,
        timedMode: TimedActivitySetRow.Mode? = nil,
        requestDeleteGhostExercise: @escaping () -> Void = {},
        persistStorage: ((AppCardItem, WorkoutRowsStorage) -> Void)? = nil,
        startBreakTimer: @escaping () -> Void = {},
        isSessionActive: Bool = true,
        showPRToast: Binding<Bool>,
        prToast: Binding<Toast>,
        requestRecommendedExercises: @escaping () -> Void = {}
    ) {
        self.card = card
        self._sessionStore = ObservedObject(wrappedValue: sessionStore)
        self.timedMode = timedMode
        self.requestDeleteGhostExercise = requestDeleteGhostExercise
        self.persistStorage = persistStorage
        self.startBreakTimer = startBreakTimer
        self.isSessionActive = isSessionActive
        self.requestRecommendedExercises = requestRecommendedExercises
        _timedSets = State(initialValue: sessionStore.storage(for: card).sets)
        self._showPRToast = showPRToast
        self._prToast = prToast
    }

    var body: some View {
        Group {
            if let timedMode {
                TimedActivityRowsEditor(
                    sets: $timedSets,
                    mode: timedMode,
                    isReadOnly: !isSessionActive
                )
                .onChange(of: timedSets) { _, newSets in
                    saveTimedSets(newSets)
                }
            } else {
                WorkoutRowsEditor(
                    previewWidth: rowWidth,
                    externalHistoricalSets: sessionStore.storage(for: card).historicalSets,
                    externalPersonalRecordBenchmark: sessionStore.storage(for: card).personalRecordBenchmark,
                    externalPlannedSuggestions: sessionStore.storage(for: card).plannedSuggestions,
                    load: { sessionStore.storage(for: card) },
                    save: { storage in
                        sessionStore.save(storage, for: card)
                        persistStorage?(card, storage)
                    },
                    showPersonalRecordToast: showPersonalRecordToast,
            updatePersonalRecordToast: updatePersonalRecordToast,
                    requestDeleteGhostExercise: requestDeleteGhostExercise,
                    startBreakTimer: startBreakTimer,
                    isSessionActive: isSessionActive,
                    requestRecommendedExercises: requestRecommendedExercises,
                    showEditModeRequiredToast: showEditModeRequiredToast
                )
            }
        }
        .frame(width: rowWidth)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, timedMode == nil ? 12 : 4)
        .onGeometryChange(for: CGFloat.self) { proxy in
            max(proxy.size.width, 180)
        } action: { newValue in
            guard abs(newValue - rowWidth) >= 0.5 else { return }
            rowWidth = newValue
        }
    }

    private func showPersonalRecordToast(_ toast: Toast) {
        prToast = toast
        showPRToast = true
    }

    private func updatePersonalRecordToast(_ toast: Toast) {
        guard showPRToast, prToast.id == toast.id else { return }
        prToast = toast
    }

    private func showEditModeRequiredToast() {
        prToast = .editModeRequired
        showPRToast = true
    }

    private func saveTimedSets(_ sets: [WorkoutSet]) {
        var storage = sessionStore.storage(for: card)
        storage.sets = sets
        storage.isSuggestionVisible = false
        sessionStore.save(storage, for: card)
        persistStorage?(card, storage)
    }
}

private struct WorkoutRowsEditor: View {
    @AppStorage("SashasGym.useLegacySetControls") private var useLegacySetControls = false
    var previewWidth: CGFloat
    var externalHistoricalSets: [HistoricalSet] = []
    var externalPersonalRecordBenchmark: PersonalRecordBenchmark? = nil
    var externalPlannedSuggestions: [WorkoutSet] = []
    var load: () -> WorkoutRowsStorage
    var save: (WorkoutRowsStorage) -> Void
    var showPersonalRecordToast: (Toast) -> Void = { _ in }
    var updatePersonalRecordToast: (Toast) -> Void = { _ in }
    var requestDeleteGhostExercise: () -> Void = {}
    var startBreakTimer: () -> Void = {}
    var isSessionActive = true
    var requestRecommendedExercises: () -> Void = {}
    var showEditModeRequiredToast: () -> Void = {}

    var body: some View {
        WorkoutRowsContainer(
            previewWidth: previewWidth,
            usesRulerSets: !useLegacySetControls,
            resetSignal: 0,
            externalHistoricalSets: externalHistoricalSets,
            externalPersonalRecordBenchmark: externalPersonalRecordBenchmark,
            externalPlannedSuggestions: externalPlannedSuggestions,
            load: load,
            save: save,
            showPersonalRecordToast: showPersonalRecordToast,
            updatePersonalRecordToast: updatePersonalRecordToast,
            requestDeleteGhostExercise: requestDeleteGhostExercise,
            startBreakTimer: startBreakTimer,
            isSessionActive: isSessionActive,
            requestRecommendedExercises: requestRecommendedExercises,
            showEditModeRequiredToast: showEditModeRequiredToast
        )
    }
}

struct SessionCardRowDesignPreview: View {
    var workoutExercise: WorkoutExercise
    var authToken: String?
    var replaceSets: ([WorkoutSet]) -> Void
    @State private var rowWidth: CGFloat = 180
    @State private var historicalSets: [HistoricalSet] = []
    @State private var personalRecordBenchmark: PersonalRecordBenchmark?
    @Binding var showPRToast: Bool
    @Binding var prToast: Toast

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    var body: some View {
        WorkoutRowsEditor(
            previewWidth: rowWidth,
            externalHistoricalSets: historicalSets,
            externalPersonalRecordBenchmark: personalRecordBenchmark,
            load: {
                WorkoutRowsStorage(
                    workoutExercise: workoutExercise,
                    historicalSets: historicalSets
                )
            },
            save: { replaceSets($0.persistedWorkoutSets) },
            showPersonalRecordToast: showPersonalRecordToast,
            updatePersonalRecordToast: updatePersonalRecordToast,
            isSessionActive: false
        )
        .frame(width: rowWidth)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 12)
        .onGeometryChange(for: CGFloat.self) { proxy in
            max(proxy.size.width, 180)
        } action: { newValue in
            guard abs(newValue - rowWidth) >= 0.5 else { return }
            rowWidth = newValue
        }
        .task(id: "\(workoutExercise.exercise.id)-\(authToken ?? "guest")") {
            await loadHistoricalSets()
        }
    }

    private func showPersonalRecordToast(_ toast: Toast) {
        prToast = toast
        showPRToast = true
    }

    private func updatePersonalRecordToast(_ toast: Toast) {
        guard showPRToast, prToast.id == toast.id else { return }
        prToast = toast
    }

    @MainActor
    private func loadHistoricalSets() async {
        guard let authToken else {
            historicalSets = []
            personalRecordBenchmark = nil
            return
        }

        do {
            let progress = try await client.query(
                path: "sessions:getExerciseProgress",
                args: ExerciseProgressArgs(exerciseId: workoutExercise.exercise.id),
                authToken: authToken,
                as: ExerciseProgressResponse?.self
            )
            historicalSets = progress?.repHistory.historicalSetsByRecency ?? []
            personalRecordBenchmark = progress?.personalRecordBenchmark
        } catch {
            historicalSets = []
            personalRecordBenchmark = nil
        }
    }
}

extension WorkoutRowsStorage {
    init(workoutExercise: WorkoutExercise, historicalSets: [HistoricalSet] = []) {
        var editableSets = workoutExercise.sets

        if !editableSets.contains(where: \.isGhostDraft) {
            editableSets.append(WorkoutSet(weight: "", reps: "", isGhostDraft: true))
        }

        self.init(
            sets: editableSets,
            suggestedSet: WorkoutSet(weight: "", reps: ""),
            isSuggestionVisible: false,
            historicalSets: historicalSets
        )
    }

    var persistedWorkoutSets: [WorkoutSet] {
        var seenIDs = Set<WorkoutSet.ID>()
        let realSets = sets.filter { set in
            guard !set.isGhostDraft else { return false }
            return seenIDs.insert(set.id).inserted
        }
        if !realSets.isEmpty {
            return realSets
        }

        if let draft = sets.first {
            return [WorkoutSet(id: draft.id, weight: "", reps: "")]
        }

        return [WorkoutSet()]
    }
}
