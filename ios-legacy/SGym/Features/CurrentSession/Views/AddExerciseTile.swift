import SwiftUI

struct AddExerciseTile: View {
    var card: AppCardItem
    var searchQuery: String = ""
    var width: CGFloat? = 124
    var background: Color = AppTheme.surface
    var add: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsTapFeedback = false
    @State private var tapFeedbackID = 0

    var body: some View {
        let iconColors = card.iconColors
        let iconSize: CGFloat = 30

        Button {
            // A quick tap can end before ButtonStyle's held state is visible.
            // Keep its feedback alive without delaying the exercise action.
            showsTapFeedback = true
            tapFeedbackID += 1
            add()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    SessionExerciseIcon(card: card, size: iconSize)
                        .foregroundStyle(iconColors.foreground)
                        .frame(width: iconSize, height: iconSize)
                        .accessibilityHidden(true)

                    Spacer(minLength: 0)

                    Text(card.lastUsedDisplayString)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(height: iconSize, alignment: .topTrailing)
                }

                SearchHighlightedText(title: card.title, query: searchQuery)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(3)
                    .minimumScaleFactor(0.72)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(10)
            .frame(width: width, height: 86, alignment: .topLeading)
            .background(background, in: RoundedRectangle(cornerRadius: 15))
            .contentShape(RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(ExerciseTilePressStyle(showsTapFeedback: showsTapFeedback))
        .task(id: tapFeedbackID) {
            guard showsTapFeedback else { return }
            do {
                try await Task.sleep(for: .milliseconds(120))
            } catch {
                return
            }
            showsTapFeedback = false
        }
        .onDisappear {
            showsTapFeedback = false
        }
        .transition(.asymmetric(
            insertion: .identity,
            removal: (reduceMotion ? AnyTransition.opacity : .scale(scale: 0.95).combined(with: .opacity))
                .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12))
        ))
        .accessibilityLabel("Add \(card.title)")
    }
}

private struct ExerciseTilePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var showsTapFeedback: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed || showsTapFeedback

        configuration.label
            .scaleEffect(isPressed && !reduceMotion ? 0.95 : 1)
            .opacity(isPressed ? 0.85 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: isPressed)
    }
}
