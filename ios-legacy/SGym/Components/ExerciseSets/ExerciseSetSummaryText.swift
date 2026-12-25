import SwiftUI

struct ExerciseSetSummaryText: View {
    var sets: [ExerciseSetSummary]
    var plannedSuggestions: [WorkoutSet] = []
    var metricStyle: ProgressChartMetricStyle = .strength
    var emptyText = "No sets yet"
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    var body: some View {
        summaryText
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var meaningfulPlannedSuggestions: [WorkoutSet] {
        plannedSuggestions.filter(\.hasMeaningfulStrengthMetrics)
    }

    private var plannedSuggestionTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    private var summaryText: Text {
        var text = Text("")
        if sets.isEmpty {
            text = Text(segment(emptyText, weight: .medium, color: AppTheme.secondaryText))
        } else {
            for (index, set) in sets.enumerated() {
                text = appending(Text(tokenText(for: set, isLast: index == sets.indices.last)), to: text)
            }
        }

        if !meaningfulPlannedSuggestions.isEmpty {
            let sparkle = Text(Image(systemName: "sparkles"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(plannedSuggestionTint)
            text = appending(Text("  "), to: text)
            text = appending(sparkle, to: text)
            // A nonbreaking space keeps the marker attached to the first planned set.
            text = appending(Text("\u{00A0}"), to: text)
            for (index, set) in meaningfulPlannedSuggestions.enumerated() {
                if index > 0 {
                    text = appending(Text(segment(", ", weight: .regular, color: plannedSuggestionTint)), to: text)
                }
                text = appending(Text(segment(String(max(set.repsValue, 0)), weight: .medium, color: plannedSuggestionTint)), to: text)
                text = appending(Text(segment("@", weight: .regular, color: plannedSuggestionTint.opacity(0.5))), to: text)
                text = appending(Text(segment(WorkoutMetricFormat.formatWeight(set.weightValue), weight: .medium, color: plannedSuggestionTint)), to: text)
                text = appending(Text(segment("lb", weight: .regular, color: plannedSuggestionTint.opacity(0.5))), to: text)
            }
        }
        return text
    }

    private func tokenText(for set: ExerciseSetSummary, isLast: Bool) -> AttributedString {
        switch metricStyle {
        case .strength:
            var text = AttributedString()
            text.append(segment(set.reps.isEmpty ? "0" : set.reps, weight: .medium, color: AppTheme.primaryText))
            text.append(segment("@", weight: .regular, color: AppTheme.secondaryText.opacity(0.5)))
            text.append(segment(set.weight.isEmpty ? "0" : set.weight, weight: .medium, color: AppTheme.primaryText))
            text.append(segment(isLast ? "lb" : "lb, ", weight: .regular, color: AppTheme.secondaryText.opacity(0.5)))
            return text
        case let .timed(intensityTitle):
            let seconds = Int(set.reps) ?? 0
            let percent = Double(set.weight) ?? 0
            var text = AttributedString()
            text.append(segment(WorkoutMetricFormat.durationPhrase(seconds: seconds), weight: .medium, color: AppTheme.primaryText))
            text.append(segment(" · ", weight: .regular, color: AppTheme.secondaryText))
            text.append(segment("\(WorkoutMetricFormat.percentLabel(percent))% \(intensityTitle.lowercased())", weight: .medium, color: AppTheme.secondaryText))
            text.append(segment(isLast ? "" : ", ", weight: .regular, color: AppTheme.secondaryText))
            return text
        }
    }

    private func segment(_ value: String, weight: Font.Weight, color: Color) -> AttributedString {
        var segment = AttributedString(value)
        segment.font = .system(size: 13.7, weight: weight)
        segment.foregroundColor = color
        return segment
    }

    private func appending(_ next: Text, to text: Text) -> Text {
        Text("\(text)\(next)")
    }
}
