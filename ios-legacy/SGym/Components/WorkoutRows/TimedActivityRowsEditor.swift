import SwiftUI

/// A compact set editor for exercise-detail screens. Unlike strength rows, a
/// timed activity begins with time and intensity controls rather than empty
/// weight/reps fields.
struct TimedActivityRowsEditor: View {
    @Binding var sets: [WorkoutSet]
    let mode: TimedActivitySetRow.Mode
    var isReadOnly = false

    var body: some View {
        VStack(spacing: 22) {
            ForEach(displayedSets) { set in
                if isReadOnly && set.isGhostDraft {
                    EmptyView()
                } else if let index = sets.firstIndex(where: { $0.id == set.id }) {
                    TimedActivitySetRow(
                        setNumber: displayNumber(for: index),
                        set: setBinding(at: index),
                        mode: mode,
                        isReadOnly: isReadOnly,
                        canRemove: sets.count > 1 || !set.isGhostDraft,
                        duplicate: { duplicateSet(at: index) },
                        add: { addSet(after: index) },
                        remove: { removeSet(at: index) }
                    )
                }
            }
        }
        .onAppear(perform: ensureAtLeastOneSet)
    }

    private func displayNumber(for index: Int) -> Int {
        sets.prefix(index + 1).filter { !$0.isGhostDraft }.count + (sets[index].isGhostDraft ? 1 : 0)
    }

    private func setBinding(at index: Int) -> Binding<WorkoutSet> {
        Binding(
            get: { sets[index] },
            set: { updated in
                guard sets.indices.contains(index) else { return }
                var updated = updated
                if updated.isGhostDraft, updated.hasMeaningfulTimedMetrics {
                    updated.isGhostDraft = false
                }
                sets[index] = updated
            }
        )
    }

    private func ensureAtLeastOneSet() {
        guard !isReadOnly else { return }

        if mode == .activity {
            let nonGhostSets = sets.filter { !$0.isGhostDraft }
            if nonGhostSets.isEmpty {
                sets = [defaultDraftSet]
            } else if nonGhostSets.count != sets.count {
                sets = nonGhostSets
            }
            return
        }

        if sets.isEmpty {
            sets = [defaultDraftSet]
        }
    }

    private func addSet(after index: Int) {
        guard !isReadOnly, sets.indices.contains(index) else { return }
        sets.insert(defaultDraftSet, at: index + 1)
    }

    private func duplicateSet(at index: Int) {
        guard sets.indices.contains(index) else { return }
        let source = sets[index]
        sets.insert(
            WorkoutSet(reps: source.reps, weight: source.weight, comment: source.comment),
            at: index + 1
        )
    }

    private func removeSet(at index: Int) {
        guard sets.indices.contains(index) else { return }
        if sets.count == 1 {
            sets[0] = defaultDraftSet
            return
        }
        sets.remove(at: index)
        ensureAtLeastOneSet()
    }

    private var defaultDraftSet: WorkoutSet {
        mode == .activity ? WorkoutSet.activityDraft() : WorkoutSet(isGhostDraft: true)
    }

    private var displayedSets: [WorkoutSet] {
        guard mode == .activity else { return sets }
        return sets.filter { !$0.isGhostDraft }
    }
}
