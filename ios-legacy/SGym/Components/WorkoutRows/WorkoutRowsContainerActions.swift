import SwiftUI

extension WorkoutRowsContainer {
    func materializeGhost(_ updatedSet: WorkoutSet, for item: WorkoutRowsRowItem) {
        guard !item.isSuggested,
              let index = storage.sets.firstIndex(where: { $0.id == item.setID }) else { return }

        var updatedStorage = storage
        updatedStorage.sets[index] = updatedSet
        if updatedStorage.isSuggestionVisible && !updatedSet.isGhostDraft {
            updatedStorage.isSuggestionVisible = false
        }
        if !updatedStorage.sets.contains(where: \.isGhostDraft) {
            updatedStorage.sets.append(WorkoutSet(weight: "", reps: "", isGhostDraft: true))
        }

        commitRowMutation(updatedStorage, animated: true)
    }

    func commitEditedSet(_ updatedSet: WorkoutSet, for item: WorkoutRowsRowItem) {
        if let plannedIndex = storage.plannedSuggestions.firstIndex(where: { $0.id == item.setID }) {
            guard storage.plannedSuggestions[plannedIndex] != updatedSet else { return }
            var updatedStorage = storage
            var suggestion = updatedSet
            suggestion.id = storage.plannedSuggestions[plannedIndex].id
            updatedStorage.plannedSuggestions[plannedIndex] = suggestion
            commitStorage(updatedStorage)
            return
        }
        if item.isSuggested {
            guard storage.suggestedSet != updatedSet else { return }
            var updatedStorage = storage
            updatedStorage.suggestedSet = updatedSet
            commitStorage(updatedStorage)
            return
        }

        guard let index = storage.sets.firstIndex(where: { $0.id == item.setID }) else { return }

        var updatedStorage = storage
        updatedStorage.sets[index] = updatedSet
        let shouldDismissSuggestion = updatedStorage.isSuggestionVisible && !updatedSet.isGhostDraft
        if shouldDismissSuggestion {
            updatedStorage.isSuggestionVisible = false
        }

        commitStorage(
            updatedStorage,
            animation: shouldDismissSuggestion ? .spring(response: 0.28, dampingFraction: 0.86) : nil
        )
    }

    func commitRulerEditedSet(_ updatedSet: WorkoutSet, for item: WorkoutRowsRowItem) {
        guard updatedSet.id == item.setID else { return }
        // A callback captured before acceptance still targets the same real set.
        if storage.sets.contains(where: { $0.id == item.setID }) {
            var existingItem = item
            existingItem.isSuggested = false
            acceptedRowIDs.remove(item.setID)
            commitEditedSet(updatedSet, for: existingItem)
            finalizeRowIfNeeded(item.setID)
            return
        }
        if let planned = plannedSuggestion(id: item.setID) {
            guard updatedSet.weight != planned.weight || updatedSet.reps != planned.reps else {
                commitEditedSet(updatedSet, for: item)
                return
            }
            // Editing confirms the planned suggestion the same way the ruler
            // confirms the single historical suggestion.
            acceptPlannedSuggestion(updatedSet, animated: false)
            return
        }
        guard item.isSuggested, storage.isSuggestionVisible,
              storage.suggestedSet.id == item.setID else { return }
        let suggestion = storage.suggestedSet
        guard updatedSet.weight != suggestion.weight || updatedSet.reps != suggestion.reps else {
            commitEditedSet(updatedSet, for: item)
            return
        }
        // Editing confirms the suggestion without the explicit checkmark's
        // collapse delay or a transition that would recreate the ruler.
        commitSuggestionAccept(updatedSet, animated: false)
    }

    func resetTransientState() {
        focusedWorkoutField = nil
        dissolveBurst = nil
        duplicateBurst = nil
        suggestionBurst = nil
        suggestionShowBurst = nil
        celebratedPRSignatures.removeAll()
        rulerRecordStates.removeAll()
        rulerRecordToasts.removeAll()
        pendingPRRowIDs.removeAll()
        acceptedRowIDs.removeAll()
        activeSuggestionSetIndex = nil
        dismissedSuggestionSetIndex = nil
        isSuggestionAcceptCollapsing = false
        movingRowIDs.removeAll()
        suggestionDigitScale = 1
        suggestionDigitOpacity = 1
        breakTimerTask?.cancel()
        breakTimerTask = nil
        acceptSuggestionTask?.cancel()
        acceptSuggestionTask = nil
        lastRowMutationAt = Date.distantPast
    }

    func acceptSuggestion(_ set: WorkoutSet) {
        guard storage.isSuggestionVisible else { return }
        guard !isSuggestionAcceptCollapsing else { return }

        let acceptedSet = WorkoutSet(
            id: storage.suggestedSet.id,
            weight: set.weight,
            reps: set.reps
        )

        WorkoutHaptics.success()

        if focusedWorkoutField?.rowID == storage.suggestedSet.id {
            focusedWorkoutField = nil
        }

        // Only the legacy text row has a collapse-before-accept effect. The
        // ruler summary stays mounted; delaying its insertion gives no feedback.
        if usesRulerSets || isRapidRowMutation {
            suggestionBurst = nil
            commitSuggestionAccept(acceptedSet)
            return
        }

        isSuggestionAcceptCollapsing = true
        suggestionBurst = SuggestionBurst(isReject: false)

        acceptSuggestionTask?.cancel()
        acceptSuggestionTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, isSuggestionAcceptCollapsing else { return }
            commitSuggestionAccept(acceptedSet)
        }
    }

    func commitSuggestionAccept(_ acceptedSet: WorkoutSet, animated: Bool = true) {
        guard storage.isSuggestionVisible, storage.suggestedSet.id == acceptedSet.id,
              !storage.sets.contains(where: { $0.id == acceptedSet.id }) else { return }
        var updatedStorage = storage
        let insertionIndex = updatedStorage.sets.firstIndex(where: \.isGhostDraft)
            ?? updatedStorage.sets.endIndex
        updatedStorage.sets.insert(acceptedSet, at: insertionIndex)
        updatedStorage.isSuggestionVisible = false
        updatedStorage.suggestedSet = WorkoutSet()
        activeSuggestionSetIndex = nil

        // The next suggestion is inserted in the same update as the accepted
        // row. Use the duplicate row's reveal while the draft row and any
        // following content make room together. Keep the accepted row's ID
        // stable so its ruler is not recreated during the handoff.
        let animatedStorage = applyingPositionalSuggestion(to: updatedStorage)
        if animated && animatedStorage.isSuggestionVisible {
            movingRowIDs.insert(animatedStorage.suggestedSet.id)
        }
        commitRowMutation(animatedStorage, animated: animated)

        acceptedRowIDs.insert(acceptedSet.id)
        celebratePersonalRecordIfNeeded(
            rowID: acceptedSet.id,
            weight: acceptedSet.weight,
            reps: acceptedSet.reps
        )

        isSuggestionAcceptCollapsing = false

        clearEffects(after: 380_000_000) {
            suggestionBurst = nil
            if animatedStorage.isSuggestionVisible {
                movingRowIDs.remove(animatedStorage.suggestedSet.id)
            }
        }
    }

    func plannedSuggestion(id: WorkoutSet.ID) -> WorkoutSet? {
        storage.plannedSuggestions.first { $0.id == id }
    }

    func acceptPlannedSuggestion(_ set: WorkoutSet, animated: Bool = true) {
        guard let planned = plannedSuggestion(id: set.id),
              !storage.sets.contains(where: { $0.id == planned.id }) else { return }

        let acceptedSet = WorkoutSet(
            id: planned.id,
            weight: set.weight,
            reps: set.reps,
            comment: planned.comment,
            isCommentVisible: planned.isCommentVisible
        )
        WorkoutHaptics.success()
        if focusedWorkoutField?.rowID == planned.id {
            focusedWorkoutField = nil
        }
        commitPlannedSuggestionAccept(acceptedSet, animated: animated && !isRapidRowMutation)
    }

    func commitPlannedSuggestionAccept(_ acceptedSet: WorkoutSet, animated: Bool) {
        guard let plannedIndex = storage.plannedSuggestions.firstIndex(where: { $0.id == acceptedSet.id }),
              !storage.sets.contains(where: { $0.id == acceptedSet.id }) else { return }

        var updatedStorage = storage
        updatedStorage.suppressContextualSuggestionsForPlan()
        let insertionIndex = updatedStorage.sets.firstIndex(where: \.isGhostDraft)
            ?? updatedStorage.sets.endIndex
        updatedStorage.sets.insert(acceptedSet, at: insertionIndex)
        updatedStorage.plannedSuggestions.remove(at: plannedIndex)
        commitRowMutation(updatedStorage, animated: animated)
        acceptedRowIDs.insert(acceptedSet.id)
        celebratePersonalRecordIfNeeded(
            rowID: acceptedSet.id,
            weight: acceptedSet.weight,
            reps: acceptedSet.reps
        )
    }

    func rejectPlannedSuggestion(_ id: WorkoutSet.ID) {
        guard plannedSuggestion(id: id) != nil else { return }
        WorkoutHaptics.warning()
        if focusedWorkoutField?.rowID == id {
            focusedWorkoutField = nil
        }
        var updatedStorage = storage
        updatedStorage.suppressContextualSuggestionsForPlan()
        updatedStorage.plannedSuggestions.removeAll { $0.id == id }
        commitStorage(
            updatedStorage,
            animation: isRapidRowMutation ? nil : .spring(response: 0.28, dampingFraction: 0.86)
        )
        lastRowMutationAt = Date()
    }

    func acceptFocusedSuggestion(_ id: WorkoutSet.ID) {
        guard storage.isSuggestionVisible, storage.suggestedSet.id == id else { return }
        acceptSuggestion(storage.suggestedSet)
    }

    func rejectSuggestion() {
        guard storage.isSuggestionVisible else { return }
        WorkoutHaptics.warning()
        dismissedSuggestionSetIndex = activeSuggestionSetIndex
        activeSuggestionSetIndex = nil

        var updatedStorage = storage
        updatedStorage.isSuggestionVisible = false
        updatedStorage.areSuggestionsEnabled = false
        commitStorage(updatedStorage, animation: isRapidRowMutation ? nil : .spring(response: 0.28, dampingFraction: 0.86))
        lastRowMutationAt = Date()
        suggestionBurst = nil
    }

    func delete(_ id: WorkoutSet.ID) {
        guard let index = storage.sets.firstIndex(where: { $0.id == id }) else { return }

        if storage.sets[index].isGhostDraft {
            guard isOnlyGhostDraft(setID: id) else { return }
            requestDeleteGhostExercise()
            return
        }

        WorkoutHaptics.warning()

        if focusedWorkoutField?.rowID == id {
            focusedWorkoutField = nil
        }
        acceptedRowIDs.remove(id)
        pendingPRRowIDs.remove(id)
        rulerRecordStates.removeValue(forKey: id)
        rulerRecordToasts.removeValue(forKey: id)

        var updatedStorage = storage
        updatedStorage.sets.removeAll { $0.id == id }
        if !updatedStorage.sets.contains(where: \.isGhostDraft) {
            updatedStorage.sets.append(
                WorkoutSet(weight: "", reps: "", isGhostDraft: true)
            )
        }

        if usesRulerSets {
            commitRowMutation(updatedStorage, animated: true)
            return
        }

        let rapid = isRapidRowMutation
        if rapid {
            movingRowIDs.removeAll()
            dissolveBurst = nil
            duplicateBurst = nil
            commitRowMutation(updatedStorage, animated: false)
            return
        }

        movingRowIDs.insert(id)
        commitRowMutation(updatedStorage, animated: true)
        clearEffects(after: 180_000_000) {
            movingRowIDs.remove(id)
        }
    }

    func isOnlyGhostDraft(setID: WorkoutSet.ID) -> Bool {
        storage.sets.count == 1 && storage.sets.first?.id == setID && storage.sets.first?.isGhostDraft == true
    }

    var movingRowTransition: AnyTransition {
        .asymmetric(
            insertion: .offset(x: -56)
                .combined(with: .opacity)
                .combined(with: .scale(scale: 0.96, anchor: .leading)),
            removal: .offset(x: 56)
                .combined(with: .opacity)
                .combined(with: .scale(scale: 0.96, anchor: .trailing))
        )
    }

    func suggestionRowTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion
            ? .opacity
            : movingRowTransition
    }

    func transition(
        for id: WorkoutSet.ID,
        isSuggested: Bool,
        reduceMotion: Bool
    ) -> AnyTransition {
        if movingRowIDs.contains(id) {
            return isSuggested
                ? suggestionRowTransition(reduceMotion: reduceMotion)
                : movingRowTransition
        }

        return .identity
    }
}
