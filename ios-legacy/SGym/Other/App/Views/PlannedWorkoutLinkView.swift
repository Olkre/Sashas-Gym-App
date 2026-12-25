import SwiftUI

struct LinkedPlannedWorkout: Decodable, Identifiable {
    struct Exercise: Decodable {
        struct Set: Decodable {
            let reps: Double?
            let weightLb: Double?
            let durationMinutes: Double?
            let distanceMiles: Double?
            let durationSeconds: Double?
            let notes: String?
        }

        let exerciseName: String
        let notes: String?
        let sets: [Set]
    }

    let id: String
    let title: String
    let plannedBy: String?
    let userQuestion: String?
    let scheduledFor: String?
    let comments: String?
    let exercises: [Exercise]
    let createdAt: Double?
}

/// Read-only planned workout opened from a universal link.
/// Approval stays on the coach chat card, which is tied to the live workout.
struct PlannedWorkoutLinkView: View {
    let workout: LinkedPlannedWorkout
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Planned by \(workout.plannedBy ?? "AI agent")", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(workout.title)
                        .font(.headline)
                    if let scheduledFor = workout.scheduledFor, !scheduledFor.isEmpty {
                        Label(scheduledFor, systemImage: "calendar")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if workout.exercises.isEmpty {
                        Text("No exercises in this plan.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, exercise in
                        exerciseSection(exercise)
                    }
                    if let comments = workout.comments, !comments.isEmpty {
                        Divider()
                        Text(comments)
                            .font(.subheadline)
                            .textSelection(.enabled)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(AppTheme.dashboardBackground)
            .navigationTitle("Planned workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func exerciseSection(_ exercise: LinkedPlannedWorkout.Exercise) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 11) {
                SessionExerciseIcon(title: exercise.exerciseName, exerciseType: nil, selectedIconName: nil, size: 34)
                    .foregroundStyle(AppTheme.primaryText)
                    .frame(width: 36, height: 36)
                    .modifier(PassiveLiquidGlassCircleStyle(colorScheme: colorScheme, tint: AppTheme.accent))
                VStack(alignment: .leading, spacing: 3) {
                    Text(exercise.exerciseName)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    if let notes = exercise.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(AppTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if exercise.sets.isEmpty {
                Text("No sets planned")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 54)
            } else {
                ForEach(Array(exercise.sets.enumerated()), id: \.offset) { index, set in
                    HStack(spacing: 8) {
                        Text("Set \(index + 1)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(setDescription(set))
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, 54)
                }
            }
        }
    }

    private func setDescription(_ set: LinkedPlannedWorkout.Exercise.Set) -> String {
        var parts: [String] = []
        if let reps = set.reps, let weight = set.weightLb {
            parts.append("\(Int(reps))@\(quantity(weight))lb")
        } else if let reps = set.reps {
            parts.append("\(Int(reps)) reps")
        } else if let weight = set.weightLb {
            parts.append("\(quantity(weight)) lb")
        }
        if let duration = set.durationMinutes {
            parts.append("\(quantity(duration)) min")
        }
        if let distance = set.distanceMiles {
            parts.append("\(distance.formatted(.number.precision(.fractionLength(0...2)))) mi")
        }
        if let seconds = set.durationSeconds {
            parts.append("\(Int(seconds)) sec")
        }
        if let notes = set.notes, !notes.isEmpty {
            parts.append(notes)
        }
        return parts.isEmpty ? "Planned set" : parts.joined(separator: " · ")
    }

    private func quantity(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}
