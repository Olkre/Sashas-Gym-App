import SwiftUI

struct ExerciseCardHeroView: View {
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
            Rectangle()
                .foregroundStyle(AppTheme.screenBackground)
                .overlay(alignment: .center) {
                    cardRow
                }
                .clipShape(expandedHeroShape)
        } else {
            cardRow
                .background(AppTheme.dashboardBackground)
        }
    }

    private var cardRow: some View {
        ExerciseCardRow(
            card: card,
            currentSets: currentSets,
            plannedSuggestions: plannedSuggestions,
            isExpanded: isExpanded,
            isFirst: isFirst,
            isLast: isLast,
            namespace: namespace,
            isMatchedGeometrySource: isMatchedGeometrySource,
            usesIconMatchedGeometry: usesIconMatchedGeometry,
            topSafeAreaInset: topSafeAreaInset
        )
    }

    private var expandedHeroShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 0,
            bottomLeadingRadius: isExpanded ? 12 : 0,
            bottomTrailingRadius: isExpanded ? 12 : 0,
            topTrailingRadius: 0
        )
    }
}
