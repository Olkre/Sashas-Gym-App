import SwiftUI
import UIKit

/// A small strength-set editor with no storage observers or row animations.
/// State changes only come from user actions, then persist immediately.
struct WorkoutRowsMinimalContainer: View {
    var previewWidth: CGFloat
    let save: (WorkoutRowsStorage) -> Void
    let requestDeleteGhostExercise: () -> Void
    let startBreakTimer: () -> Void
    let isSessionActive: Bool
    let showEditModeRequiredToast: () -> Void

    @State private var storage: WorkoutRowsStorage

    init(
        previewWidth: CGFloat,
        load: () -> WorkoutRowsStorage,
        save: @escaping (WorkoutRowsStorage) -> Void,
        requestDeleteGhostExercise: @escaping () -> Void = {},
        startBreakTimer: @escaping () -> Void = {},
        isSessionActive: Bool = true,
        showEditModeRequiredToast: @escaping () -> Void = {}
    ) {
        self.previewWidth = previewWidth
        self.save = save
        self.requestDeleteGhostExercise = requestDeleteGhostExercise
        self.startBreakTimer = startBreakTimer
        self.isSessionActive = isSessionActive
        self.showEditModeRequiredToast = showEditModeRequiredToast

        var initialStorage = load()
        Self.ensureTrailingDraft(in: &initialStorage)
        _storage = State(initialValue: initialStorage)
    }

    var body: some View {
        ZStack {
            VStack(spacing: 2) {
                if storage.isSuggestionVisible {
                    WorkoutSuggestionRowMinimal(
                        set: suggestionBinding,
                        accept: acceptSuggestion,
                        dismiss: dismissSuggestion
                    )
                }

                ForEach(storage.sets) { set in
                    WorkoutRowMinimal(
                        set: binding(for: set.id),
                        isDraft: set.isGhostDraft,
                        canDeleteDraft: set.isGhostDraft && storage.sets.allSatisfy(\.isGhostDraft),
                        duplicate: { duplicate(set.id) },
                        delete: { delete(set.id) },
                        finishEditing: finishEditing
                    )
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 7)
            .frame(width: previewWidth)
            .background(
                MinimalWorkoutRowPalette.groupSurface,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .opacity(isSessionActive ? 1 : 0.45)
            .allowsHitTesting(isSessionActive)

            if !isSessionActive {
                Button(action: showEditModeRequiredToast) {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Session needs to be in edit mode")
            }
        }
    }

    private var suggestionBinding: Binding<WorkoutSet> {
        Binding(
            get: { storage.suggestedSet },
            set: { updatedSet in
                var updatedStorage = storage
                updatedStorage.suggestedSet = updatedSet
                commit(updatedStorage)
            }
        )
    }

    private func binding(for id: WorkoutSet.ID) -> Binding<WorkoutSet> {
        Binding(
            get: {
                storage.sets.first(where: { $0.id == id })
                    ?? WorkoutSet(id: id)
            },
            set: { updatedSet in
                guard let index = storage.sets.firstIndex(where: { $0.id == id }) else {
                    return
                }

                var updatedStorage = storage
                let wasDraft = updatedStorage.sets[index].isGhostDraft
                var persistedSet = updatedSet
                let materializedDraft = wasDraft && Self.hasText(persistedSet)

                if materializedDraft {
                    persistedSet.isGhostDraft = false
                    updatedStorage.isSuggestionVisible = false
                }

                updatedStorage.sets[index] = persistedSet
                Self.ensureTrailingDraft(in: &updatedStorage)
                commit(updatedStorage)

                if materializedDraft {
                    startBreakTimer()
                }
            }
        )
    }

    private func acceptSuggestion() {
        var updatedStorage = storage
        var acceptedSet = updatedStorage.suggestedSet
        acceptedSet.isGhostDraft = false

        let insertionIndex = updatedStorage.sets.firstIndex(where: \.isGhostDraft)
            ?? updatedStorage.sets.endIndex
        updatedStorage.sets.insert(acceptedSet, at: insertionIndex)
        updatedStorage.suggestedSet = WorkoutSet()
        updatedStorage.isSuggestionVisible = false
        Self.ensureTrailingDraft(in: &updatedStorage)
        commit(updatedStorage)
        finishEditing()
        startBreakTimer()
    }

    private func dismissSuggestion() {
        var updatedStorage = storage
        updatedStorage.isSuggestionVisible = false
        commit(updatedStorage)
        finishEditing()
    }

    private func duplicate(_ id: WorkoutSet.ID) {
        guard let index = storage.sets.firstIndex(where: { $0.id == id }),
              !storage.sets[index].isGhostDraft else { return }

        var updatedStorage = storage
        var copy = updatedStorage.sets[index]
        copy.id = UUID()
        copy.remoteSetID = nil
        updatedStorage.sets.insert(copy, at: index + 1)
        commit(updatedStorage)
        startBreakTimer()
    }

    private func delete(_ id: WorkoutSet.ID) {
        guard let set = storage.sets.first(where: { $0.id == id }) else { return }

        if set.isGhostDraft,
           storage.sets.allSatisfy(\.isGhostDraft) {
            requestDeleteGhostExercise()
            return
        }

        var updatedStorage = storage
        updatedStorage.sets.removeAll { $0.id == id }
        Self.ensureTrailingDraft(in: &updatedStorage)
        commit(updatedStorage)
        finishEditing()
    }

    private func commit(_ updatedStorage: WorkoutRowsStorage) {
        guard updatedStorage != storage else { return }
        storage = updatedStorage
        save(updatedStorage)
    }

    private func finishEditing() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }

    private static func ensureTrailingDraft(in storage: inout WorkoutRowsStorage) {
        guard !storage.sets.contains(where: \.isGhostDraft) else { return }
        storage.sets.append(WorkoutSet(isGhostDraft: true))
    }

    private static func hasText(_ set: WorkoutSet) -> Bool {
        [set.weight, set.reps].contains {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

private struct WorkoutRowMinimal: View {
    @Binding var set: WorkoutSet
    let isDraft: Bool
    let canDeleteDraft: Bool
    let duplicate: () -> Void
    let delete: () -> Void
    let finishEditing: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            MinimalWorkoutIconButton(
                systemName: "square.filled.on.square",
                accessibilityLabel: "Duplicate set",
                action: duplicate
            )
            .disabled(isDraft)
            .opacity(isDraft ? 0.16 : 1)

            HStack(spacing: 6) {
                MinimalWorkoutTextField(
                    unit: "lbs",
                    text: $set.weight,
                    keyboardType: .decimalPad,
                    accessibilityLabel: "Weight"
                )

                MinimalWorkoutTextField(
                    unit: "reps",
                    text: $set.reps,
                    keyboardType: .numberPad,
                    accessibilityLabel: "Repetitions"
                )
            }
            .opacity(isDraft ? 0.62 : 1)

            MinimalWorkoutIconButton(
                systemName: "checkmark",
                accessibilityLabel: "Finish editing set",
                action: finishEditing
            )
            .disabled(isDraft)
            .opacity(isDraft ? 0.16 : 1)

            MinimalWorkoutIconButton(
                systemName: "delete.left.fill",
                accessibilityLabel: isDraft ? "Remove exercise" : "Delete set",
                action: delete
            )
            .disabled(isDraft && !canDeleteDraft)
            .opacity(isDraft && !canDeleteDraft ? 0.16 : 1)
        }
        .frame(height: 52)
    }
}

private struct WorkoutSuggestionRowMinimal: View {
    @Binding var set: WorkoutSet
    let accept: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            MinimalWorkoutIconButton(
                systemName: "sparkles",
                accessibilityLabel: "Accept suggested set",
                fill: Color.accentColor,
                foreground: .white,
                action: accept
            )

            HStack(spacing: 6) {
                MinimalWorkoutTextField(
                    unit: "lbs",
                    text: $set.weight,
                    keyboardType: .decimalPad,
                    accessibilityLabel: "Suggested weight",
                    showsSuggestionBorder: true
                )

                MinimalWorkoutTextField(
                    unit: "reps",
                    text: $set.reps,
                    keyboardType: .numberPad,
                    accessibilityLabel: "Suggested repetitions",
                    showsSuggestionBorder: true
                )
            }

            MinimalWorkoutIconButton(
                systemName: "checkmark",
                accessibilityLabel: "Accept suggested set",
                action: accept
            )

            MinimalWorkoutIconButton(
                systemName: "xmark",
                accessibilityLabel: "Dismiss suggested set",
                action: dismiss
            )
        }
        .frame(height: 52)
    }
}

private struct MinimalWorkoutTextField: View {
    let unit: String
    @Binding var text: String
    let keyboardType: UIKeyboardType
    let accessibilityLabel: String
    var showsSuggestionBorder = false

    var body: some View {
        HStack(spacing: 4) {
            TextField(unit, text: $text)
                .keyboardType(keyboardType)
                .multilineTextAlignment(text.isEmpty ? .center : .trailing)
                .textFieldStyle(.plain)
                .font(.system(size: 18, weight: .medium, design: .rounded))

            if !text.isEmpty {
                Text(unit)
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(
            MinimalWorkoutRowPalette.inputSurface,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            if showsSuggestionBorder {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [.blue, .purple, .pink, .orange],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 2
                    )
            }
        }
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct MinimalWorkoutIconButton: View {
    let systemName: String
    let accessibilityLabel: String
    var fill: Color = .clear
    var foreground: Color = .primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: 34, height: 34)
                .background(fill, in: Circle())
                .frame(width: 44, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

private enum MinimalWorkoutRowPalette {
    static let groupSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.15, alpha: 0.9)
            : UIColor(white: 0.92, alpha: 1)
    })

    static let inputSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.22, alpha: 1)
            : UIColor(white: 1, alpha: 0.96)
    })
}
