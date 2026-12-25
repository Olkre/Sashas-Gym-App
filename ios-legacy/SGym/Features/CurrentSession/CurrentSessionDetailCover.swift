import SwiftUI

struct CurrentSessionDetailCover: View {
    @ObservedObject var sessionStore: WorkoutSessionStore
    var namespace: Namespace.ID
    @Binding var selectedCardIndex: Int
    @Binding var showFullScreenCover: Bool
    @Binding var hiddenSourceCardIndex: Int?
    var sourceRects: [Int: CGRect]

    var body: some View {
        PagingTransitionCover(
            itemCount: appCards.count,
            selectedIndex: $selectedCardIndex,
            showFullScreenCover: $showFullScreenCover,
            hiddenSourceIndex: $hiddenSourceCardIndex,
            sourceRects: sourceRects
        ) { index, isExpanded, _ in
            ExerciseCardHeroView(
                card: appCards[index],
                currentSets: sessionStore.currentSets(for: appCards[index]),
                plannedSuggestions: sessionStore.currentPlannedSuggestions(for: appCards[index]),
                isExpanded: isExpanded,
                isFirst: index == appCards.indices.first,
                isLast: index == appCards.indices.last,
                namespace: namespace
            )
        } content: { index, safeArea, dismiss in
            DetailView(
                card: appCards[index],
                sessionStore: sessionStore,
                safeArea: safeArea,
                dismiss: dismiss
            )
        }
    }
}
