import SwiftUI

/// Owns the rapidly-changing text state for one workout row. Keeping this state
/// below `WorkoutRowsContainer` prevents a keystroke from invalidating every row
/// and publishing the entire workout through the session store.
struct WorkoutRowsEditableRow<Particles: View>: View {
    let sourceSet: WorkoutSet
    let historicalSets: [HistoricalSet]
    let currentSessionPreviousWeight: Double?
    @Binding var focusedWorkoutField: WorkoutField?
    let style: WorkoutInputRow.Style
    let commit: (WorkoutSet) -> Void
    let finishEditing: (WorkoutSet) -> Void
    let materializeGhost: (WorkoutSet) -> Void
    let duplicate: () -> Void
    let delete: () -> Void
    let accept: (WorkoutSet) -> Void
    let dismiss: () -> Void
    let showsTrophy: Bool
    let isCollapsingBeforeAccept: Bool
    let canDeleteGhostRow: Bool
    @ViewBuilder let particles: () -> Particles

    @State private var draftSet: WorkoutSet
    @FocusState private var isCommentFocused: Bool

    init(
        sourceSet: WorkoutSet,
        historicalSets: [HistoricalSet],
        currentSessionPreviousWeight: Double? = nil,
        focusedWorkoutField: Binding<WorkoutField?>,
        style: WorkoutInputRow.Style,
        commit: @escaping (WorkoutSet) -> Void,
        finishEditing: @escaping (WorkoutSet) -> Void,
        materializeGhost: @escaping (WorkoutSet) -> Void,
        duplicate: @escaping () -> Void,
        delete: @escaping () -> Void,
        accept: @escaping (WorkoutSet) -> Void,
        dismiss: @escaping () -> Void,
        showsTrophy: Bool,
        isCollapsingBeforeAccept: Bool,
        canDeleteGhostRow: Bool,
        @ViewBuilder particles: @escaping () -> Particles
    ) {
        self.sourceSet = sourceSet
        self.historicalSets = historicalSets
        self.currentSessionPreviousWeight = currentSessionPreviousWeight
        self._focusedWorkoutField = focusedWorkoutField
        self.style = style
        self.commit = commit
        self.finishEditing = finishEditing
        self.materializeGhost = materializeGhost
        self.duplicate = duplicate
        self.delete = delete
        self.accept = accept
        self.dismiss = dismiss
        self.showsTrophy = showsTrophy
        self.isCollapsingBeforeAccept = isCollapsingBeforeAccept
        self.canDeleteGhostRow = canDeleteGhostRow
        self.particles = particles
        _draftSet = State(initialValue: sourceSet)
    }

    private var isInputFocused: Bool {
        focusedWorkoutField?.rowID == draftSet.id
    }

    private var setBinding: Binding<WorkoutSet> {
        Binding(
            get: { draftSet },
            set: { newValue in
                var updatedSet = newValue
                let shouldMaterialize = draftSet.isGhostDraft && updatedSet.hasDraftContent

                if shouldMaterialize {
                    updatedSet.isGhostDraft = false
                }

                draftSet = updatedSet

                // This is the one edit-time parent update we need: it turns the
                // active ghost into a real row and adds its adjacent ghost row.
                if shouldMaterialize {
                    materializeGhost(updatedSet)
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                WorkoutInputRow(
                    set: setBinding,
                    focusedWorkoutField: $focusedWorkoutField,
                    style: style,
                    duplicate: {
                        commit(draftSet)
                        duplicate()
                    },
                    delete: delete,
                    accept: {
                        commit(draftSet)
                        accept(draftSet)
                    },
                    dismiss: dismiss,
                    prRepsSuggestion: repsSuggestion,
                    recentWeightSuggestion: recentWeightSuggestion,
                    showsTrophy: showsTrophy,
                    isCollapsingBeforeAccept: isCollapsingBeforeAccept,
                    canDeleteGhostRow: canDeleteGhostRow
                )
                particles()
            }
            .frame(height: 48)

            if style == .normal && draftSet.isCommentVisible {
                TextField("Comment", text: $draftSet.comment)
                    .focused($isCommentFocused)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12))
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onChange(of: isInputFocused) { wasFocused, isFocused in
            if wasFocused && !isFocused {
                finishEditing(draftSet)
            }
        }
        .onChange(of: isCommentFocused) { wasFocused, isFocused in
            if wasFocused && !isFocused {
                finishEditing(draftSet)
            }
        }
        .onChange(of: sourceSet) { _, newValue in
            guard !isInputFocused, !isCommentFocused else { return }
            draftSet = newValue
        }
        .onDisappear {
            // Only flush in-progress edits. Deleted/unfocused rows must not write
            // back during rapid duplicate/remove, or the parent re-renders cascade.
            guard isInputFocused || isCommentFocused else { return }
            finishEditing(draftSet)
        }
    }

    private var repsSuggestion: Int? {
        guard let weight = Double(draftSet.weight.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        return HistoricalSet.suggestedReps(for: weight, history: historicalSets)
    }

    private var recentWeightSuggestion: Double? {
        let enteredWeight = Double(draftSet.weight.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let anchorWeight = enteredWeight.flatMap({ $0 > 0 ? $0 : nil }) else {
            return nil
        }
        return HistoricalSet.suggestedNextWeight(after: anchorWeight, history: historicalSets)
    }
}

private extension WorkoutSet {
    var hasDraftContent: Bool {
        [weight, reps, comment].contains {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}
