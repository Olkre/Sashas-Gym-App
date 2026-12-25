import SwiftUI

struct CurrentSessionCardButton: View {
    var card: AppCardItem
    var currentSets: [ExerciseSetSummary]
    var plannedSuggestions: [WorkoutSet] = []
    var index: Int
    var cardCount: Int
    var namespace: Namespace.ID
    var showsTransitionFallback: Bool
    var usesZoomTransition = true
    var navigate: () -> Void

    private var isFirst: Bool {
        index == 0
    }

    private var isLast: Bool {
        index == cardCount - 1
    }

    var body: some View {
        Button {
            navigate()
        } label: {
            ZStack {
                if showsTransitionFallback {
                    cardContent
                        .allowsHitTesting(false)
                }

                if usesZoomTransition {
                    cardContent
                        .matchedTransitionSource(id: card.zoomTransitionID, in: namespace)
                } else {
                    cardContent
                }
            }
            .clipShape(cardShape)
            .contentShape(cardShape)
        }
        .simultaneousGesture(TapGesture().onEnded {
            WorkoutHaptics.selection()
        })
        .buttonStyle(AppStoreButtonStyle())
        .frame(minHeight: 67)
    }

    private var cardContent: some View {
        ExerciseCardHeroView(
            card: card,
            currentSets: currentSets,
            plannedSuggestions: plannedSuggestions,
            isExpanded: false,
            isFirst: isFirst,
            isLast: isLast,
            namespace: namespace,
            usesIconMatchedGeometry: false
        )
    }

    private var cardShape: UnevenRoundedRectangle {
        ExerciseCardShape.roundedRectangle(isFirst: isFirst, isLast: isLast)
    }
}
