import SwiftUI

struct ExerciseCardRow: View {
    var card: AppCardItem
    var currentSets: [ExerciseSetSummary]
    var plannedSuggestions: [WorkoutSet] = []
    var isExpanded: Bool
    var isFirst: Bool
    var isLast: Bool
    var namespace: Namespace.ID
    var isMatchedGeometrySource: Bool = false
    var usesIconMatchedGeometry: Bool = true
    var topSafeAreaInset: CGFloat = 0

    var body: some View {
        if isExpanded {
            ExpandedExerciseCardRow(
                card: card,
                namespace: namespace,
                isMatchedGeometrySource: isMatchedGeometrySource,
                usesIconMatchedGeometry: usesIconMatchedGeometry,
                topSafeAreaInset: topSafeAreaInset
            )
        } else {
            CollapsedExerciseCardRow(
                card: card,
                currentSets: currentSets,
                plannedSuggestions: plannedSuggestions,
                isFirst: isFirst,
                isLast: isLast,
                namespace: namespace,
                isMatchedGeometrySource: isMatchedGeometrySource,
                usesIconMatchedGeometry: usesIconMatchedGeometry
            )
        }
    }
}

private struct ExpandedExerciseCardRow: View {
    var card: AppCardItem
    var namespace: Namespace.ID
    var isMatchedGeometrySource: Bool
    var usesIconMatchedGeometry: Bool
    var topSafeAreaInset: CGFloat = 0

    var body: some View {
        VStack {
            ExerciseCardIcon(
                card: card,
                isExpanded: true,
                namespace: namespace,
                isMatchedGeometrySource: isMatchedGeometrySource,
                usesMatchedGeometry: usesIconMatchedGeometry
            )
                .frame(width: 92, height: 92)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 24 + topSafeAreaInset)
    }
}

private struct CollapsedExerciseCardRow: View {
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    var card: AppCardItem
    var currentSets: [ExerciseSetSummary]
    var plannedSuggestions: [WorkoutSet]
    var isFirst: Bool
    var isLast: Bool
    var namespace: Namespace.ID
    var isMatchedGeometrySource: Bool
    var usesIconMatchedGeometry: Bool

    private var cardShape: UnevenRoundedRectangle {
        ExerciseCardShape.roundedRectangle(isFirst: isFirst, isLast: isLast)
    }

    private var metricStyle: ProgressChartMetricStyle {
        switch card.exerciseType {
        case "activity": .timed(intensityTitle: "Effort")
        case "holds": .timed(intensityTitle: "Quality")
        default: .strength
        }
    }

    private var emptySummaryText: String {
        metricStyle.usesTimedMetrics ? "No time recorded" : "No sets yet"
    }

    private var exerciseActionTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    private var arrowButton: some View {
        let arrow = Image(systemName: "arrow.right")
            .font(.system(size: 13.7, weight: .medium))
            .frame(width: 40, height: 34)
            .foregroundStyle(exerciseActionTint)

        return Group {
            if #available(iOS 26.0, *) {
                arrow.glassEffect(
                    .regular.tint(exerciseActionTint.opacity(0.18)).interactive(),
                    in: Capsule()
                )
            } else {
                arrow.background(exerciseActionTint.opacity(0.16), in: Capsule())
            }
        }
        .accessibilityHidden(true)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ExerciseCardIcon(
                card: card,
                isExpanded: false,
                namespace: namespace,
                isMatchedGeometrySource: isMatchedGeometrySource,
                usesMatchedGeometry: usesIconMatchedGeometry
            )
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 4) {
                Text(card.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)

                ExerciseSetSummaryText(
                    sets: currentSets,
                    plannedSuggestions: plannedSuggestions,
                    metricStyle: metricStyle,
                    emptyText: emptySummaryText
                )
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)

            arrowButton
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 67, alignment: .leading)
        .background(AppTheme.surface, in: cardShape)
    }
}

private struct ExerciseCardIcon: View {
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    var card: AppCardItem
    var isExpanded: Bool
    var namespace: Namespace.ID
    var isMatchedGeometrySource: Bool
    var usesMatchedGeometry: Bool

    var body: some View {
        icon
            .conditionalMatchedGeometryEffect(
                id: card.id,
                namespace: namespace,
                isSource: isMatchedGeometrySource,
                isEnabled: usesMatchedGeometry
            )
    }

    private var icon: some View {
        let size: CGFloat = isExpanded ? 92 : 42

        return SessionExerciseIcon(card: card, size: size)
            .foregroundStyle(iconForeground)
            .frame(width: size, height: size)
    }

    private var iconForeground: Color {
        guard !ActivityColorSettings.isDefaultColor(higherActivityHex) else {
            return card.iconColors.foreground
        }
        return ActivityColorSettings.exerciseIconColor(for: card.title, from: higherActivityHex)
    }

}

private extension View {
    @ViewBuilder
    func conditionalMatchedGeometryEffect(
        id: UUID,
        namespace: Namespace.ID,
        isSource: Bool,
        isEnabled: Bool
    ) -> some View {
        if isEnabled {
            matchedGeometryEffect(id: id, in: namespace, isSource: isSource)
        } else {
            self
        }
    }
}
