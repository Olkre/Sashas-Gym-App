import Foundation
import SwiftUI
import UIKit

struct WorkoutExerciseCard: View {
    let workoutExercise: WorkoutExercise
    let addSet: () -> Void
    let removeExercise: () -> Void
    let removeSet: (WorkoutSet.ID) -> Void
    let duplicateSet: (WorkoutSet.ID) -> Void
    let updateSet: (WorkoutSet.ID, String, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(workoutExercise.exercise.name)
                        .font(.headline)
                        .lineLimit(2)

                    Text("\(workoutExercise.sets.count) \(workoutExercise.sets.count == 1 ? "set" : "sets")")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                Button(action: removeExercise) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
                .accessibilityLabel("Remove \(workoutExercise.exercise.name)")
            }

            WorkoutSetEditorSection(
                workoutExercise: workoutExercise,
                addSet: addSet,
                removeSet: removeSet,
                duplicateSet: duplicateSet,
                updateSet: updateSet
            )
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(.background.opacity(0.82))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(.teal.opacity(0.24), lineWidth: 1)
                )
        }
    }
}

struct WorkoutSetEditorSection: View {
    let workoutExercise: WorkoutExercise
    let showsAddSetRow: Bool
    let addSet: () -> Void
    let removeSet: (WorkoutSet.ID) -> Void
    let duplicateSet: (WorkoutSet.ID) -> Void
    let updateSet: (WorkoutSet.ID, String, String) -> Void

    init(
        workoutExercise: WorkoutExercise,
        showsAddSetRow: Bool = true,
        addSet: @escaping () -> Void,
        removeSet: @escaping (WorkoutSet.ID) -> Void,
        duplicateSet: @escaping (WorkoutSet.ID) -> Void,
        updateSet: @escaping (WorkoutSet.ID, String, String) -> Void
    ) {
        self.workoutExercise = workoutExercise
        self.showsAddSetRow = showsAddSetRow
        self.addSet = addSet
        self.removeSet = removeSet
        self.duplicateSet = duplicateSet
        self.updateSet = updateSet
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(workoutExercise.sets.enumerated()), id: \.element.id) { index, set in
                WorkoutSetRow(
                    setNumber: index + 1,
                    set: set,
                    canRemove: workoutExercise.sets.count > 1,
                    updateSet: { reps, weight in
                        updateSet(set.id, reps, weight)
                    },
                    duplicateSet: {
                        duplicateSet(set.id)
                    },
                    removeSet: {
                        removeSet(set.id)
                    }
                )
            }

            if showsAddSetRow {
                Button(action: addSet) {
                    WorkoutSetGhostRow(setNumber: workoutExercise.sets.count + 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add set \(workoutExercise.sets.count + 1)")
            }
        }
    }
}

struct WorkoutSetRow: View {
    let setNumber: Int
    let set: WorkoutSet
    let canRemove: Bool
    let updateSet: (String, String) -> Void
    let duplicateSet: () -> Void
    let removeSet: () -> Void
    @State private var focusedWorkoutField: WorkoutField?

    private var rowBinding: Binding<WorkoutSet> {
        Binding(
            get: { set },
            set: { newValue in
                updateSet(newValue.reps, newValue.weight)
            }
        )
    }

    var body: some View {
        WorkoutInputRow(
            set: rowBinding,
            focusedWorkoutField: $focusedWorkoutField,
            duplicate: duplicateSet,
            delete: {
                if canRemove {
                    removeSet()
                }
            }
        )
        .frame(height: 48)
        .accessibilityElement(children: .contain)
    }
}

struct WorkoutSetGhostRow: View {
    let setNumber: Int
    @State private var ghostSet = WorkoutSet(reps: "", weight: "", isGhostDraft: true)
    @State private var focusedWorkoutField: WorkoutField?

    var body: some View {
        WorkoutInputRow(
            set: $ghostSet,
            focusedWorkoutField: $focusedWorkoutField,
            duplicate: {},
            delete: {}
        )
        .frame(height: 48)
        .contentShape(Rectangle())
    }
}

struct GhostSetValueField: View {
    let value: String
    let unit: String

    var body: some View {
        HStack(spacing: 6) {
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Text(unit)
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 58)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.secondarySystemFill).opacity(0.72))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(.teal.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                }
        }
    }
}

struct SetValueField: View {
    @Binding var value: String
    @FocusState private var isInputFocused: Bool

    let unit: String
    let keyboardType: UIKeyboardType
    let accessoryOptions: [String]
    let accessoryBehavior: SetValueAccessoryBehavior
    let accessibilityLabel: String

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)

            HStack(spacing: 6) {
                TextField("0", text: $value)
                    .keyboardType(keyboardType)
                    .focused($isInputFocused)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .fixedSize()
                    .accessibilityLabel(accessibilityLabel)
                    .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in
                        DispatchQueue.main.async {
                            UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
                        }
                    }
                    .toolbar {
                        SetValueKeyboardAccessoryToolbar(
                            isPresented: isInputFocused,
                            options: accessoryOptions,
                            unit: unit,
                            behavior: accessoryBehavior,
                            onSelect: applyAccessoryOption,
                            onDone: {
                                isInputFocused = false
                            }
                        )
                    }

                Text(unit)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.secondarySystemFill))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            isInputFocused = true
        }
    }



    func applyAccessoryOption(_ option: String) {
        switch accessoryBehavior {
        case .replace:
            value = option
        case .increment:
            let increment = Double(option.replacingOccurrences(of: "+", with: "")) ?? 0
            let currentValue = Double(value) ?? 0
            value = Self.formattedNumber(currentValue + increment)
        }
    }

    func accessoryLabel(for option: String) -> String {
        switch accessoryBehavior {
        case .replace:
            "\(option) \(unit)"
        case .increment:
            "Add \(option.replacingOccurrences(of: "+", with: "")) \(unit)"
        }
    }

    static func formattedNumber(_ number: Double) -> String {
        if number.rounded() == number {
            return String(Int(number))
        }

        return String(format: "%.1f", number)
    }
}

enum SetValueAccessoryBehavior {
    case replace
    case increment
}
