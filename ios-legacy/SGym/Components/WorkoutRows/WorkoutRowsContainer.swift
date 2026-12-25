import SwiftUI

@MainActor
private final class WorkoutRowsSaver {
    private var lastSavedStorage: WorkoutRowsStorage
    private var pendingTask: Task<Void, Never>?

    init(initialStorage: WorkoutRowsStorage) {
        lastSavedStorage = initialStorage
    }

    func schedule(
        _ snapshot: WorkoutRowsStorage,
        after delay: Duration = .milliseconds(150),
        save: @escaping (WorkoutRowsStorage) -> Void
    ) {
        pendingTask?.cancel()
        pendingTask = nil
        // Reverting to the persisted value must still cancel an older draft.
        guard snapshot != lastSavedStorage else { return }

        pendingTask = Task { @MainActor in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }

            guard !Task.isCancelled, snapshot != lastSavedStorage else { return }
            lastSavedStorage = snapshot
            save(snapshot)
        }
    }

    func flush(
        _ snapshot: WorkoutRowsStorage,
        save: @escaping (WorkoutRowsStorage) -> Void
    ) {
        pendingTask?.cancel()
        pendingTask = nil
        guard snapshot != lastSavedStorage else { return }
        lastSavedStorage = snapshot
        // Disappearance/focus callbacks can run during SwiftUI view updates.
        DispatchQueue.main.async { save(snapshot) }
    }

    func reset(to storage: WorkoutRowsStorage) {
        pendingTask?.cancel()
        pendingTask = nil
        lastSavedStorage = storage
    }
}

struct WorkoutRowsContainer: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var previewWidth: CGFloat
    var usesRulerSets = false
    var resetSignal: Int
    var externalSuggestion: WorkoutSet?
    var externalHistoricalSets: [HistoricalSet]
    var externalPersonalRecordBenchmark: PersonalRecordBenchmark?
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

    @State private var beamClock = SuggestedBeamClock()
    @State var rulerRecordStates: [WorkoutSet.ID: RulerPersonalRecordState] = [:]
    @State var rulerRecordToasts: [WorkoutSet.ID: Toast] = [:]
    @State var expandedRulerSetID: WorkoutSet.ID?
    @State var storage: WorkoutRowsStorage
    @State var focusedWorkoutField: WorkoutField?
    @State var dissolveBurst: DissolveBurst?
    @State var duplicateBurst: DuplicateBurst?
    @State var movingRowIDs: Set<WorkoutSet.ID> = []
    @State var suggestionBurst: SuggestionBurst?
    @State var suggestionShowBurst: SuggestionShowBurst?
    @State var isSuggestionAcceptCollapsing = false
    @State var celebratedPRSignatures: Set<LiftPerformance> = []
    @State var acceptedRowIDs: Set<WorkoutSet.ID> = []
    @State var pendingPRRowIDs: Set<WorkoutSet.ID> = []
    @State var personalRecordBenchmark: PersonalRecordBenchmark?
    @State var suggestionDigitScale: CGFloat = 1
    @State var suggestionDigitOpacity: Double = 1
    @State private var saver: WorkoutRowsSaver
    @State var activeSuggestionSetIndex: Int?
    @State var dismissedSuggestionSetIndex: Int?
    @State var lastRowMutationAt = Date.distantPast
    @State var breakTimerTask: Task<Void, Never>?
    @State var acceptSuggestionTask: Task<Void, Never>?

    private var rowItems: [WorkoutRowsRowItem] {
        var items: [WorkoutRowsRowItem] = []
        var previousWeight: Double?

        for set in storage.sets {
            items.append(
                WorkoutRowsRowItem(
                    setID: set.id,
                    isSuggested: false,
                    set: set,
                    previousWeight: previousWeight
                )
            )

            if let weight = Double(set.weight.trimmingCharacters(in: .whitespacesAndNewlines)), weight > 0 {
                previousWeight = weight
            }
        }

        let ghostIndex = storage.sets.firstIndex(where: \.isGhostDraft) ?? storage.sets.endIndex
        if storage.isSuggestionVisible && isSessionActive {
            items.insert(
                WorkoutRowsRowItem(
                    setID: storage.suggestedSet.id,
                    isSuggested: true,
                    set: storage.suggestedSet,
                    previousWeight: previousWeight
                ),
                at: ghostIndex
            )
        }
        if isSessionActive {
            let plannedStart = ghostIndex + (storage.isSuggestionVisible ? 1 : 0)
            for (offset, suggestion) in storage.plannedSuggestions.enumerated() {
                items.insert(
                    WorkoutRowsRowItem(
                        setID: suggestion.id,
                        isSuggested: true,
                        set: suggestion,
                        previousWeight: previousWeight
                    ),
                    at: plannedStart + offset
                )
            }
        }
        return items
    }



    init(
        previewWidth: CGFloat,
        usesRulerSets: Bool = false,
        resetSignal: Int,
        externalSuggestion: WorkoutSet? = nil,
        externalHistoricalSets: [HistoricalSet] = [],
        externalPersonalRecordBenchmark: PersonalRecordBenchmark? = nil,
        externalPlannedSuggestions: [WorkoutSet] = [],
        load: @escaping () -> WorkoutRowsStorage,
        save: @escaping (WorkoutRowsStorage) -> Void,
        showPersonalRecordToast: @escaping (Toast) -> Void = { _ in },
        updatePersonalRecordToast: @escaping (Toast) -> Void = { _ in },
        requestDeleteGhostExercise: @escaping () -> Void = {},
        startBreakTimer: @escaping () -> Void = {},
        isSessionActive: Bool = true,
        requestRecommendedExercises: @escaping () -> Void = {},
        showEditModeRequiredToast: @escaping () -> Void = {}
    ) {
        self.previewWidth = previewWidth
        self.usesRulerSets = usesRulerSets
        self.resetSignal = resetSignal
        self.externalSuggestion = externalSuggestion
        self.externalHistoricalSets = externalHistoricalSets
        self.externalPersonalRecordBenchmark = externalPersonalRecordBenchmark
        self.externalPlannedSuggestions = externalPlannedSuggestions
        self.load = load
        self.save = save
        self.showPersonalRecordToast = showPersonalRecordToast
        self.updatePersonalRecordToast = updatePersonalRecordToast
        self.requestDeleteGhostExercise = requestDeleteGhostExercise
        self.startBreakTimer = startBreakTimer
        self.isSessionActive = isSessionActive
        self.requestRecommendedExercises = requestRecommendedExercises
        self.showEditModeRequiredToast = showEditModeRequiredToast
        var initialStorage = load()
        initialStorage.suppressContextualSuggestionsForPlan()
        _storage = State(initialValue: initialStorage)
        _saver = State(initialValue: WorkoutRowsSaver(initialStorage: initialStorage))
        _personalRecordBenchmark = State(
            initialValue: externalPersonalRecordBenchmark ?? initialStorage.personalRecordBenchmark
        )
        _acceptedRowIDs = State(
            initialValue: Set(initialStorage.sets.filter { !$0.isGhostDraft }.map(\.id))
        )
    }

    var body: some View {
        let trophySetID = personalRecordSetID()
        let items = rowItems
        let rulerHistory = usesRulerSets ? RulerRowHistory(storage: storage, bestWeight: historicalBestWeight) : nil

        ZStack {
            VStack(spacing: 8) {
                if let rulerHistory {
                    // Keep the glass button mounted separately, and retain the
                    // upstream row cache so unchanged editors do not rebuild.
                    let rulerItems = items.filter { !$0.set.isGhostDraft || $0.isSuggested }
                    ForEach(Array(rulerItems.enumerated()), id: \.element.rulerID) { index, item in
                        EquatableRulerRow(key: rulerRowKey(for: item, history: rulerHistory)) {
                            rulerRow(for: item, history: rulerHistory)
                        }
                        .equatable()
                        // New sets slide out from under the set above (or
                        // from under Add set) and tuck back on removal, so
                        // each row sits over the ones after it.
                        .transition(SetRulerPicker.arrivalTransition(fromUnderRowAbove: index > 0, reduceMotion: reduceMotion))
                        .zIndex(1 + Double(rulerItems.count - index) / 1000)
                    }
                    RulerAddSetButton(
                        reflectsInlineValues: reflectsInlineValues,
                        reflectsSuggestion: reflectsSuggestion,
                        beamClock: beamClock,
                        action: addRulerSet
                    )
                    .disabled(!isSessionActive)
                    .zIndex(2)
                } else {
                    ForEach(items) { item in
                        decoratedRow(for: item, trophySetID: trophySetID)
                    }
                }
                if usesRulerSets && !storage.historicalSets.isEmpty {
                    RulerHistoryLegend()
                }
            }
            .opacity(isSessionActive ? 1 : 0.78)

            if !isSessionActive {
                Button(action: showEditModeRequiredToast) {
                    Color.clear
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Session needs to be in edit mode")
            }
        }
        .overlay(alignment: .topTrailing) {
            if !storage.areSuggestionsEnabled && storage.plannedSuggestions.isEmpty && !storage.historicalSets.isEmpty {
                enableSuggestionsButton
                    .offset(x: 9, y: -19)
                    .opacity(isSessionActive ? 1 : 0.78)
                    .allowsHitTesting(isSessionActive)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: focusedWorkoutField)
        .onChange(of: items.map(\.setID)) { _, ids in
            if let focusedWorkoutField, !ids.contains(focusedWorkoutField.rowID) {
                self.focusedWorkoutField = nil
            }
            if let expandedRulerSetID, !ids.contains(expandedRulerSetID) {
                self.expandedRulerSetID = nil
            }
        }
        .onChange(of: focusedWorkoutField) { oldValue, newValue in
            if let newID = newValue?.rowID, newID != oldValue?.rowID {
                acceptedRowIDs.remove(newID)
            }
        }
        .onChange(of: usesRulerSets) { _, _ in
            flushPendingSave()
            expandedRulerSetID = nil
        }
        .onChange(of: expandedRulerSetID) { oldID, _ in
            if let oldID { finalizeRowIfNeeded(oldID) }
            // Expansion is presentation state. Let the saver coalesce edits;
            // flushing here republishes the whole session during first layout.
        }
        .onChange(of: resetSignal) { _, _ in
            expandedRulerSetID = nil
            resetTransientState()
            var loadedStorage = load()
            loadedStorage.suppressContextualSuggestionsForPlan()
            saver.reset(to: loadedStorage)
            storage = loadedStorage
            acceptedRowIDs = Set(storage.sets.filter { !$0.isGhostDraft }.map(\.id))
            personalRecordBenchmark = loadedStorage.personalRecordBenchmark
            refreshPositionalSuggestion()
        }
        .onChange(of: externalSuggestion) { _, newSuggestion in
            applyExternalSuggestion(newSuggestion)
        }
        .onChange(of: externalHistoricalSets) { _, newHistory in
            guard storage.historicalSets != newHistory else { return }
            refreshPositionalSuggestion(historicalSets: newHistory)
            if usesRulerSets { celebratePendingPersonalRecordIfNeeded() }
        }
        .onChange(of: externalPersonalRecordBenchmark) { _, newBenchmark in
            guard personalRecordBenchmark != newBenchmark else { return }
            personalRecordBenchmark = newBenchmark
            celebratePendingPersonalRecordIfNeeded()
        }
        .onChange(of: externalPlannedSuggestions) { _, newSuggestions in
            guard storage.plannedSuggestions != newSuggestions else { return }
            var updatedStorage = storage
            updatedStorage.plannedSuggestions = newSuggestions
            updatedStorage.suppressContextualSuggestionsForPlan()
            commitStorage(updatedStorage, animation: .spring(response: 0.32, dampingFraction: 0.86))
        }
        .onAppear {
            activeSuggestionSetIndex = storage.isSuggestionVisible ? nextSuggestionSetIndex : nil
            refreshPositionalSuggestion()
        }
        .onDisappear {
            breakTimerTask?.cancel()
            breakTimerTask = nil
            acceptSuggestionTask?.cancel()
            acceptSuggestionTask = nil
            flushPendingSave()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .inactive || phase == .background else { return }
            flushPendingSave()
        }
    }

    private var enableSuggestionsButton: some View {
        Button(action: enableSuggestions) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
                .glassEffect(
                    .regular.tint(Color.accentColor.opacity(0.08)).interactive(),
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Enable set suggestions")
        .accessibilityHint("Shows suggestions again for this exercise")
    }

    private func flushPendingSave() {
        saver.flush(storage, save: save)
    }

    func commitStorage(
        _ updatedStorage: WorkoutRowsStorage,
        animation: Animation? = nil,
        saveDelay: Duration = .milliseconds(150)
    ) {
        guard updatedStorage != storage else { return }
        if let animation {
            withAnimation(animation) {
                storage = updatedStorage
            }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                storage = updatedStorage
            }
        }
        saver.schedule(updatedStorage, after: saveDelay, save: save)
    }

    var isRapidRowMutation: Bool {
        Date().timeIntervalSince(lastRowMutationAt) < 0.22
    }

    /// The parent save and break timer republish the whole session (store,
    /// home view model, every mounted exercise page). Hold both until the row
    /// spring has settled so that work never lands mid-animation, and let
    /// them arrive in the same run-loop turn as one view update.
    static let rowMutationSettleDelay: Duration = .milliseconds(450)

    func commitRowMutation(_ updatedStorage: WorkoutRowsStorage, animated: Bool) {
        let rapid = isRapidRowMutation
        lastRowMutationAt = Date()
        let delay: Duration = animated ? Self.rowMutationSettleDelay : .milliseconds(150)
        commitStorage(
            applyingPositionalSuggestion(to: updatedStorage),
            animation: rowMutationAnimation(animated: animated, rapid: rapid),
            saveDelay: delay
        )
        scheduleBreakTimer(after: delay)
    }

    func rowMutationAnimation(animated: Bool, rapid: Bool) -> Animation? {
        guard animated, !reduceMotion else { return nil }
        if usesRulerSets {
            // Retarget rapid input instead of snapping the remaining rows.
            return rapid ? .spring(duration: 0.18, bounce: 0) : SetRulerPicker.arrivalAnimation
        }
        return rapid ? nil : .spring(response: 0.28, dampingFraction: 0.86)
    }

    func scheduleBreakTimer(after delay: Duration) {
        breakTimerTask?.cancel()
        breakTimerTask = Task { @MainActor in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            startBreakTimer()
        }
    }

    /// Fire-and-forget cleanup so overlapping duplicate/delete effects don't
    /// cancel each other and leave `movingRowIDs` stuck.
    func clearEffects(after nanoseconds: UInt64, update: @escaping () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: nanoseconds)
            update()
        }
    }

    private func applyExternalSuggestion(_ newSuggestion: WorkoutSet?) {
        guard storage.areSuggestionsEnabled else { return }
        guard storage.plannedSuggestions.isEmpty else { return }
        guard !storage.historicalSets.isEmpty else { return }
        guard let newSuggestion else { return }
        let hasMeaningfulSuggestion = !newSuggestion.weight.isEmpty || !newSuggestion.reps.isEmpty
        guard hasMeaningfulSuggestion else { return }
        guard storage.suggestedSet.weight.isEmpty && storage.suggestedSet.reps.isEmpty else { return }

        let needsVisibility = !storage.isSuggestionVisible && !storage.sets.contains(where: {
            !$0.isGhostDraft && ($0.weight.isEmpty == false || $0.reps.isEmpty == false)
        })

        suggestionDigitScale = 0.5
        suggestionDigitOpacity = 0

        var updatedStorage = storage
        updatedStorage.suggestedSet = updatedStorage.uniqueSuggestedSet(
            weight: newSuggestion.weight,
            reps: newSuggestion.reps
        )
        updatedStorage.isSuggestionVisible = needsVisibility || storage.isSuggestionVisible

        if needsVisibility {
            let suggestionID = updatedStorage.suggestedSet.id
            movingRowIDs.insert(suggestionID)
            commitStorage(updatedStorage, animation: .spring(response: 0.38, dampingFraction: 0.78))
            let showBurst = SuggestionShowBurst()
            suggestionShowBurst = showBurst

            clearEffects(after: 400_000_000) {
                movingRowIDs.remove(suggestionID)
            }
            clearEffects(after: 680_000_000) {
                if suggestionShowBurst?.id == showBurst.id {
                    suggestionShowBurst = nil
                }
            }
        } else {
            commitStorage(updatedStorage)
        }

        withAnimation(.spring(response: 0.48, dampingFraction: 0.62).delay(needsVisibility ? 0.12 : 0)) {
            suggestionDigitScale = 1.0
            suggestionDigitOpacity = 1.0
        }
    }

    private func decoratedRow(
        for item: WorkoutRowsRowItem,
        trophySetID: WorkoutSet.ID?
    ) -> some View {
        let set = item.set
        let isHistoricalSuggestionRow = item.isSuggested && storage.suggestedSet.id == item.setID
        let isSuggestedDissolving = isHistoricalSuggestionRow && suggestionBurst?.isReject == true

        return rowView(for: item, set: set, trophySetID: trophySetID)
            .scaleEffect(isHistoricalSuggestionRow ? suggestionDigitScale : 1, anchor: .center)
            .opacity(isHistoricalSuggestionRow ? suggestionDigitOpacity : 1)
            .opacity((dissolveBurst?.rowID == item.setID || isSuggestedDissolving) ? 0 : 1)
            .overlay(alignment: .top) {
                if let dissolveBurst, dissolveBurst.rowID == item.setID {
                    DissolveParticles()
                        .id(dissolveBurst.id)
                        .frame(width: previewWidth, height: 48)
                        .allowsHitTesting(false)
                }
                if isSuggestedDissolving, let suggestionBurst {
                    DissolveParticles()
                        .id(suggestionBurst.id)
                        .frame(width: previewWidth, height: 48)
                        .allowsHitTesting(false)
                }
                if isHistoricalSuggestionRow, let suggestionShowBurst {
                    DuplicateParticles()
                        .id(suggestionShowBurst.id)
                        .frame(width: previewWidth, height: 48)
                        .allowsHitTesting(false)
                }
            }
            .transition(
                transition(
                    for: item.setID,
                    isSuggested: item.isSuggested,
                    reduceMotion: reduceMotion
                )
            )
            .animation(.spring(response: 0.42, dampingFraction: 0.88), value: set.isGhostDraft)
    }

    /// Everything a ruler row renders from, other than live `@State` its
    /// closures and bindings read at call time.
    private func rulerRowKey(for item: WorkoutRowsRowItem, history: RulerRowHistory) -> RulerRowKey {
        let isGhostRow = item.set.isGhostDraft && !item.isSuggested
        return RulerRowKey(
            set: item.set,
            isSuggested: item.isSuggested,
            setNumber: isGhostRow ? 0 : displaySetNumber(for: item),
            isExpanded: expandedRulerSetID == item.setID,
            isDisabled: !isSessionActive
                || (item.isSuggested && storage.suggestedSet.id == item.setID && isSuggestionAcceptCollapsing),
            reflectsInlineValues: isGhostRow && reflectsInlineValues,
            reflectsSuggestion: isGhostRow && reflectsSuggestion,
            history: history
        )
    }

    @ViewBuilder
    private func rulerRow(for item: WorkoutRowsRowItem, history: RulerRowHistory) -> some View {
        if !item.set.isGhostDraft || item.isSuggested {
            let setBinding = rulerSetBinding(for: item)
            VStack(spacing: 4) {
                WorkoutRulerDraftEditor(set: setBinding, setID: item.setID, flushSave: flushPendingSave) { weight, reps, interactionChanged, flushDraft in
                    NativeSetRulerPicker(
                        weight: weight,
                        reps: reps,
                        isExpanded: Binding(
                            get: { expandedRulerSetID == item.setID },
                            set: { expanded in
                                finishRulerKeyboardEditing()
                                flushDraft()
                                withAnimation(SetRulerPicker.expansionAnimation(reduceMotion: reduceMotion)) {
                                    expandedRulerSetID = expanded ? item.setID : nil
                                }
                            }
                        ),
                        setNumber: displaySetNumber(for: item),
                        isSuggested: item.isSuggested,
                        repHistory: history.repHistory,
                        recentWeights: history.recentWeights,
                        bestEverWeights: history.bestEverWeights,
                        onCopy: {
                            finishRulerKeyboardEditing()
                            flushDraft()
                            if plannedSuggestion(id: item.setID) != nil {
                                acceptPlannedSuggestion(setBinding.wrappedValue)
                            } else if item.isSuggested {
                                // Flushing an edited suggestion may already have accepted it.
                                if storage.isSuggestionVisible, storage.suggestedSet.id == item.setID {
                                    acceptSuggestion(setBinding.wrappedValue)
                                }
                            } else { duplicate(item.setID) }
                        },
                        onRemove: {
                            finishRulerKeyboardEditing()
                            flushDraft()
                            if storage.sets.contains(where: { $0.id == item.setID }) { delete(item.setID) }
                            else if plannedSuggestion(id: item.setID) != nil { rejectPlannedSuggestion(item.setID) }
                            else if storage.isSuggestionVisible, storage.suggestedSet.id == item.setID { rejectSuggestion() }
                        },
                        onInteractionChanged: interactionChanged,
                        onReplayPersonalRecord: { unit in
                            replayRulerPersonalRecord(rowID: item.setID, weight: weight.wrappedValue,
                                                     reps: reps.wrappedValue, unit: unit)
                        },
                        backgroundColor: AppTheme.surface
                    )
                    .overlay(alignment: .top) {
                        if item.isSuggested {
                            SuggestedSetBeam(shape: UnevenRoundedRectangle(
                                topLeadingRadius: 24, bottomLeadingRadius: expandedRulerSetID == item.setID ? 12 : 24,
                                bottomTrailingRadius: expandedRulerSetID == item.setID ? 12 : 24, topTrailingRadius: 24),
                                options: SuggestedBeamOptions(), clock: beamClock)
                                .frame(height: 64)
                        }
                    }
                }
                if item.set.isCommentVisible || !item.set.comment.isEmpty {
                    TextField("Set note", text: Binding(
                        get: { setBinding.wrappedValue.comment },
                        set: { value in
                            var set = setBinding.wrappedValue
                            set.comment = value
                            setBinding.wrappedValue = set
                        }
                    ), axis: .vertical)
                    .font(.subheadline)
                    .padding(12)
                    .background(AppTheme.dashboardBackground, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .disabled(!isSessionActive || (item.isSuggested && storage.suggestedSet.id == item.setID && isSuggestionAcceptCollapsing))
        }
    }

    private func rulerSetBinding(for item: WorkoutRowsRowItem) -> Binding<WorkoutSet> {
        Binding(
            get: {
                if let existing = storage.sets.first(where: { $0.id == item.setID }) { return existing }
                if item.isSuggested, storage.suggestedSet.id == item.setID { return storage.suggestedSet }
                if let planned = plannedSuggestion(id: item.setID) { return planned }
                return item.set
            },
            set: { updatedSet in
                guard isSessionActive else { return }
                commitRulerEditedSet(updatedSet, for: item)
            }
        )
    }

    private func addRulerSet() {
        guard isSessionActive else { return }
        finishRulerKeyboardEditing()
        // Read the current draft on every tap, rather than a row snapshot from
        // the last render. Rapid taps must each target a different set UUID.
        guard let draftIndex = storage.sets.firstIndex(where: \.isGhostDraft) else { return }
        let previous = storage.sets.last { !$0.isGhostDraft }
        let historical = storage.historicalSets.first
        var set = storage.sets[draftIndex]
        set.isGhostDraft = false
        set.weight = previous.flatMap { $0.weight.isEmpty ? nil : $0.weight }
            ?? WeightRulerPicker.numberString(historical?.weight ?? 0)
        set.reps = previous.flatMap { $0.reps.isEmpty ? nil : $0.reps }
            ?? String(max(1, historical?.reps ?? 1))
        var updatedStorage = storage
        updatedStorage.sets[draftIndex] = set
        updatedStorage.isSuggestionVisible = false
        updatedStorage.sets.append(WorkoutSet(weight: "", reps: "", isGhostDraft: true))

        WorkoutHaptics.lightImpact()
        // The new set slides out from under the one above with a soft bounce,
        // its editor opening as it lands; Add set and the history ride along.
        // Rapid taps and Reduce Motion mount it at its final size instead.
        // Persistence and the break timer remain scheduled off the input path.
        if !isRapidRowMutation, let animation = rowMutationAnimation(animated: true, rapid: false) {
            withAnimation(animation) {
                commitRowMutation(updatedStorage, animated: true)
                expandedRulerSetID = set.id
            }
            return
        }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            commitRowMutation(updatedStorage, animated: false)
            expandedRulerSetID = set.id
        }
    }

    private func finishRulerKeyboardEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func rowView(
        for item: WorkoutRowsRowItem,
        set: WorkoutSet,
        trophySetID: WorkoutSet.ID?
    ) -> some View {
        let canDeleteGhostRow = !item.isSuggested && isOnlyGhostDraft(setID: item.setID)

        return WorkoutRowsEditableRow(
            sourceSet: set,
            historicalSets: storage.historicalSets,
            currentSessionPreviousWeight: item.previousWeight,
            focusedWorkoutField: $focusedWorkoutField,
            style: item.isSuggested ? .suggested : .normal,
            commit: { updatedSet in
                commitEditedSet(updatedSet, for: item)
            },
            finishEditing: { updatedSet in
                commitEditedSet(updatedSet, for: item)
                if !item.isSuggested {
                    finalizeRowIfNeeded(item.setID)
                }
                flushPendingSave()
            },
            materializeGhost: { updatedSet in
                materializeGhost(updatedSet, for: item)
            },
            duplicate: item.isSuggested ? {} : { duplicate(item.setID) },
            delete: item.isSuggested ? {} : { delete(item.setID) },
            accept: { editedSet in
                if plannedSuggestion(id: item.setID) != nil {
                    acceptPlannedSuggestion(editedSet)
                } else if item.isSuggested {
                    acceptSuggestion(editedSet)
                } else {
                    acceptFocusedSuggestion(item.setID)
                }
            },
            dismiss: {
                if plannedSuggestion(id: item.setID) != nil {
                    rejectPlannedSuggestion(item.setID)
                } else if item.isSuggested {
                    rejectSuggestion()
                }
            },
            showsTrophy: showsTrophy(
                for: set,
                isSuggested: item.isSuggested,
                trophySetID: trophySetID
            ),
            isCollapsingBeforeAccept: item.isSuggested && storage.suggestedSet.id == item.setID && isSuggestionAcceptCollapsing,
            canDeleteGhostRow: canDeleteGhostRow,
            particles: { rowParticles(for: item) }
        )
        .frame(width: previewWidth)
    }

    private func displaySetNumber(for item: WorkoutRowsRowItem) -> Int {
        if let plannedIndex = storage.plannedSuggestions.firstIndex(where: { $0.id == item.setID }) {
            let realCount = storage.sets.filter { !$0.isGhostDraft }.count
            let historicalOffset = storage.isSuggestionVisible && isSessionActive ? 1 : 0
            return realCount + historicalOffset + plannedIndex + 1
        }
        if item.isSuggested {
            return storage.sets.filter { !$0.isGhostDraft }.count + 1
        }
        return (storage.sets.filter { !$0.isGhostDraft }.firstIndex { $0.id == item.setID } ?? 0) + 1
    }

    private func suggestionSetIndex(in sets: [WorkoutSet]) -> Int? {
        let realSetCount = sets.filter { !$0.isGhostDraft }.count
        return (0...2).contains(realSetCount) ? realSetCount : nil
    }

    /// Suggestions are offered for the first three working sets only. This
    /// keeps a fourth row free for deliberate accessories, back-off sets, or
    /// any other adjustment the lifter wants to make.
    private var nextSuggestionSetIndex: Int? {
        suggestionSetIndex(in: storage.sets)
    }

    func applyingPositionalSuggestion(
        to storage: WorkoutRowsStorage,
        historicalSets: [HistoricalSet]? = nil
    ) -> WorkoutRowsStorage {
        var updatedStorage = storage
        if let historicalSets {
            updatedStorage.historicalSets = historicalSets
        }

        updatedStorage.suppressContextualSuggestionsForPlan()
        guard updatedStorage.areSuggestionsEnabled else {
            updatedStorage.isSuggestionVisible = false
            activeSuggestionSetIndex = nil
            return updatedStorage
        }

        // If there is no previous history (other than today), do not show suggestions
        guard !updatedStorage.historicalSets.isEmpty else {
            updatedStorage.isSuggestionVisible = false
            activeSuggestionSetIndex = nil
            return updatedStorage
        }

        guard let setIndex = suggestionSetIndex(in: updatedStorage.sets) else {
            updatedStorage.isSuggestionVisible = false
            activeSuggestionSetIndex = nil
            return updatedStorage
        }

        guard dismissedSuggestionSetIndex != setIndex else {
            return updatedStorage
        }
        guard activeSuggestionSetIndex != setIndex || !updatedStorage.isSuggestionVisible else {
            return updatedStorage
        }

        guard let suggestion = HistoricalSet.suggestedSet(
            at: setIndex,
            history: updatedStorage.historicalSets
        ) else {
            updatedStorage.isSuggestionVisible = false
            activeSuggestionSetIndex = nil
            return updatedStorage
        }

        updatedStorage.suggestedSet = updatedStorage.uniqueSuggestedSet(
            weight: suggestion.weight,
            reps: suggestion.reps
        )
        activeSuggestionSetIndex = setIndex
        updatedStorage.isSuggestionVisible = true
        return updatedStorage
    }

    func refreshPositionalSuggestion(historicalSets: [HistoricalSet]? = nil) {
        commitStorage(applyingPositionalSuggestion(to: storage, historicalSets: historicalSets))
    }

    func enableSuggestions() {
        WorkoutHaptics.selection()
        requestRecommendedExercises()
        dismissedSuggestionSetIndex = nil
        activeSuggestionSetIndex = nil

        var updatedStorage = storage
        updatedStorage.areSuggestionsEnabled = true
        commitStorage(
            applyingPositionalSuggestion(to: updatedStorage),
            animation: .spring(response: 0.32, dampingFraction: 0.84)
        )
    }

    @ViewBuilder
    private func rowParticles(for item: WorkoutRowsRowItem) -> some View {
        if item.isSuggested, storage.suggestedSet.id == item.setID, let suggestionBurst {
            if !suggestionBurst.isReject {
                DuplicateParticles()
                    .id(suggestionBurst.id)
                    .frame(width: previewWidth, height: 48)
                    .allowsHitTesting(false)
            }
        }

        if let duplicateBurst, duplicateBurst.rowID == item.setID {
            DuplicateParticles()
                .id(duplicateBurst.id)
                .frame(width: previewWidth, height: 48)
                .allowsHitTesting(false)
        }

    }

    private func personalRecordSetID() -> WorkoutSet.ID? {
        personalRecordBenchmark?.bestPersonalRecordSetID(
            in: storage.sets,
            candidateIDs: acceptedRowIDs
        )
    }

    private func showsTrophy(
        for set: WorkoutSet,
        isSuggested: Bool,
        trophySetID: WorkoutSet.ID?
    ) -> Bool {
        guard !isSuggested else { return false }
        guard !set.isGhostDraft else { return false }
        guard acceptedRowIDs.contains(set.id) else { return false }
        guard focusedWorkoutField?.rowID != set.id else { return false }
        return set.id == trophySetID
    }

    func finalizeRowIfNeeded(_ rowID: WorkoutSet.ID) {
        guard let set = storage.sets.first(where: { $0.id == rowID }), !set.isGhostDraft else { return }

        acceptedRowIDs.insert(rowID)
        celebratePersonalRecordIfNeeded(rowID: rowID, weight: set.weight, reps: set.reps)
    }

    func celebratePersonalRecordIfNeeded(rowID: WorkoutSet.ID, weight: String, reps: String) {
        if usesRulerSets {
            celebrateRulerPersonalRecordIfNeeded(rowID: rowID, weight: weight, reps: reps)
            return
        }
        guard let benchmark = personalRecordBenchmark else {
            pendingPRRowIDs.insert(rowID)
            return
        }
        guard let signature = LiftPerformance(weight: weight, reps: reps),
              benchmark.isPersonalRecord(signature) else { return }
        guard rowID == personalRecordSetID() else { return }
        guard !celebratedPRSignatures.contains(signature) else { return }

        celebratedPRSignatures.insert(signature)
        WorkoutHaptics.success()
        showPersonalRecordToast(benchmark.toast(weight: weight, reps: reps))
    }

    private func celebratePendingPersonalRecordIfNeeded() {
        guard personalRecordBenchmark != nil || (usesRulerSets && !storage.historicalSets.isEmpty) else { return }
        let pendingIDs = pendingPRRowIDs
        pendingPRRowIDs.removeAll()

        if usesRulerSets {
            for set in storage.sets where pendingIDs.contains(set.id) && !set.isGhostDraft {
                celebrateRulerPersonalRecordIfNeeded(rowID: set.id, weight: set.weight, reps: set.reps)
            }
            return
        }
        guard let rowID = personalRecordSetID(),
              pendingIDs.contains(rowID),
              let set = storage.sets.first(where: { $0.id == rowID }) else {
            return
        }
        celebratePersonalRecordIfNeeded(rowID: rowID, weight: set.weight, reps: set.reps)
    }

    private func duplicate(_ id: WorkoutSet.ID) {
        guard let index = storage.sets.firstIndex(where: { $0.id == id }) else { return }
        let set = storage.sets[index]
        guard !set.isGhostDraft else { return }

        WorkoutHaptics.mediumImpact()
        let rapid = isRapidRowMutation
        let insertedIndex = storage.sets.firstIndex(where: \.isGhostDraft) ?? storage.sets.endIndex
        let newSet = WorkoutSet(
            weight: set.weight,
            reps: set.reps,
            comment: set.comment,
            isCommentVisible: set.isCommentVisible
        )

        var updatedStorage = storage
        updatedStorage.sets.insert(newSet, at: insertedIndex)

        // Structural edits stay instant while spamming; effects are cosmetic-only.
        if rapid {
            movingRowIDs.removeAll()
            duplicateBurst = nil
            dissolveBurst = nil
            commitRowMutation(updatedStorage, animated: false)
            return
        }

        movingRowIDs.insert(newSet.id)
        duplicateBurst = DuplicateBurst(rowID: newSet.id)
        commitRowMutation(updatedStorage, animated: true)

        let insertedID = newSet.id
        let burstID = duplicateBurst?.id
        // Let the 0.24 s Canvas burst and 0.28 s row spring finish before
        // removing their state; that removal otherwise schedules another view
        // update in the middle of the insertion.
        clearEffects(after: 320_000_000) {
            movingRowIDs.remove(insertedID)
            if duplicateBurst?.id == burstID {
                duplicateBurst = nil
            }
        }
    }

}

/// Ruler inputs shared by every row, derived once per container render.
struct RulerRowHistory: Equatable {
    let historicalSets: [HistoricalSet]
    let bestWeight: Double?
    let repHistory: [(weight: Double, reps: Int)]
    let recentWeights: [Int]
    let bestEverWeights: [Int]

    init(storage: WorkoutRowsStorage, bestWeight: Double?) {
        historicalSets = storage.historicalSets
        self.bestWeight = bestWeight
        repHistory = historicalSets.map { (weight: $0.weight, reps: $0.reps) }
        recentWeights = Array(Set(historicalSets.prefix(3).map { Int($0.weight.rounded()) })).sorted()
        bestEverWeights = bestWeight.map { [Int($0.rounded())] } ?? []
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.bestWeight == rhs.bestWeight && lhs.historicalSets == rhs.historicalSets
    }
}

struct RulerRowKey: Equatable {
    var set: WorkoutSet
    var isSuggested: Bool
    var setNumber: Int
    var isExpanded: Bool
    var isDisabled: Bool
    var reflectsInlineValues: Bool
    var reflectsSuggestion: Bool
    var history: RulerRowHistory
}

/// Skips a ruler row's body when its key is unchanged. The row's closures and
/// bindings read the container's `@State` when called, so a skipped row's
/// captured closures still act on current data.
private struct EquatableRulerRow<Content: View>: View, Equatable {
    let key: RulerRowKey
    @ViewBuilder let content: () -> Content

    var body: some View { content() }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.key == rhs.key }
}

/// Keep high-frequency ruler selections within this row. The workout container
/// receives one combined metric edit after settling, rather than every tick.
private struct WorkoutRulerDraftEditor<Content: View>: View {
    @Binding var set: WorkoutSet
    let setID: WorkoutSet.ID
    var flushSave: () -> Void
    var content: (Binding<Double>, Binding<Int>, @escaping (Bool) -> Void, @escaping () -> Void) -> Content
    @Environment(\.scenePhase) private var scenePhase
    @State private var weight: Double
    @State private var reps: Int
    @State private var weightChanged = false
    @State private var repsChanged = false
    @State private var interacting = false
    @State private var pendingTask: Task<Void, Never>?
    @State private var isVisible = true

    init(
        set: Binding<WorkoutSet>,
        setID: WorkoutSet.ID,
        flushSave: @escaping () -> Void,
        content: @escaping (Binding<Double>, Binding<Int>, @escaping (Bool) -> Void, @escaping () -> Void) -> Content
    ) {
        _set = set
        self.setID = setID
        self.flushSave = flushSave
        self.content = content
        _weight = State(initialValue: Double(set.wrappedValue.weight.replacingOccurrences(of: ",", with: ".")) ?? 0)
        _reps = State(initialValue: Int(set.wrappedValue.reps) ?? 1)
    }

    var body: some View {
        content(
            Binding(get: { weight }, set: editWeight),
            Binding(get: { reps }, set: editReps),
            interactionChanged,
            flush
        )
        .onChange(of: set.weight) { _, value in
            if !weightChanged { weight = Double(value.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        }
        .onChange(of: set.reps) { _, value in
            if !repsChanged { reps = Int(value) ?? 1 }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { flushAndSave() }
        }
        .onAppear { isVisible = true }
        .onDisappear {
            isVisible = false
            interacting = false
            flushAndSave()
        }
    }

    private func editWeight(_ value: Double) {
        guard value != weight else { return }
        weight = value
        weightChanged = true
        scheduleCommit()
    }

    private func editReps(_ value: Int) {
        guard value != reps else { return }
        reps = value
        repsChanged = true
        scheduleCommit()
    }

    private func interactionChanged(_ active: Bool) {
        interacting = active
        pendingTask?.cancel()
        pendingTask = nil
        if !active { flush() }
    }

    private func scheduleCommit() {
        pendingTask?.cancel()
        pendingTask = nil
        guard isVisible else { flushAndSave(); return }
        guard !interacting else { return }
        pendingTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(300)) }
            catch { return }
            guard !Task.isCancelled else { return }
            flush()
        }
    }

    private func flush() {
        pendingTask?.cancel()
        pendingTask = nil
        guard weightChanged || repsChanged else { return }
        guard set.id == setID else {
            // A replaced suggestion must not receive its predecessor's draft.
            weightChanged = false
            repsChanged = false
            return
        }
        // Read the latest set to retain remote identity, notes, and untouched metrics.
        var updated = set
        if weightChanged { updated.weight = WeightRulerPicker.numberString(weight) }
        if repsChanged { updated.reps = String(reps) }
        weightChanged = false
        repsChanged = false
        if updated != set { set = updated }
    }

    private func flushAndSave() {
        flush()
        // Flush the parent saver after merging the draft; otherwise its own
        // lifecycle callback could have queued only the pre-gesture snapshot.
        flushSave()
    }
}
