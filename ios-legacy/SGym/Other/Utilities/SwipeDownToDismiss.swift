import SwiftUI

extension ScrollView {
    @ViewBuilder
    func swipeDownToDismiss(_ threshold: CGFloat, onDismiss: @escaping () -> Void) -> some View {
        self.modifier(SwipeDownToDismiss(threshold: threshold, onDismiss: onDismiss))
    }
}

struct SwipeDownToDismiss: ViewModifier {
    var threshold: CGFloat
    var onDismiss: () -> Void

    // scrollOffset > 0 means content is pulled past the top (rubber-band overscroll)
    @State private var scrollOffset: CGFloat = 0
    @GestureState private var isDragging: Bool = false
    @State private var isEligible: Bool = false
    @State private var isDismissTriggered: Bool = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isDragging) { _, out, _ in
                        out = true
                    }
            )
            .overlay(alignment: .top) {
                // How far past the top the content is pulled
                let topOverscroll: CGFloat = max(scrollOffset, 0)

                // The indicator starts appearing after `movement` pts of overscroll
                let movement: CGFloat = 30
                let movementProgress: CGFloat = max(min(topOverscroll / movement, 1), 0)
                let progress: CGFloat = (topOverscroll - movement) / (threshold - movement)
                let cappedProgress: CGFloat = isEligible
                    ? (isDismissTriggered ? 1 : max(min(progress, 1), 0))
                    : 0
                let isFull: Bool = cappedProgress >= 1

                ZStack {
                    Circle()
                        .fill(Color.primary)
                        .opacity(isFull ? 1 : 0)

                    // Double-sided arc that fills as you pull
                    ZStack {
                        Circle()
                            .trim(from: 0, to: cappedProgress / 2)
                            .stroke(Color.primary, lineWidth: 3)
                            .rotationEffect(.degrees(-90))

                        Circle()
                            .trim(from: 0, to: cappedProgress / 2)
                            .stroke(Color.primary, lineWidth: 3)
                            .rotationEffect(.degrees(-90))
                            .scaleEffect(x: -1, y: 1)
                    }
                    .padding(3)

                    let tint: Color = scheme == .dark ? .black : .white
                    Image(systemName: "chevron.up")
                        .font(.title3)
                        .foregroundStyle(isFull ? tint : .primary)
                        // Rotate 180° → pointing down as the arc fills
                        .rotationEffect(.init(degrees: cappedProgress * 180))
                }
                .frame(width: 48, height: 48)
                .keyframeAnimator(
                    initialValue: 1.0,
                    trigger: isFull,
                    content: { content, scale in content.scaleEffect(scale) },
                    keyframes: { _ in
                        CubicKeyframe(1.12, duration: 0.15)
                        CubicKeyframe(1.0, duration: 0.15)
                    }
                )
                .allowsHitTesting(false)
                // Slides in from above as you start overscrolling
                .offset(y: -(movement - movement * movementProgress))
                .opacity(movementProgress)
                .sensoryFeedback(.selection, trigger: isFull) { _, newValue in newValue }
            }
            // Track content offset from the top (positive = pulled past top)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                let rawOffset = geo.contentOffset.y + geo.contentInsets.top
                // Negative rawOffset means content is pulled above its natural top
                return -rawOffset
            } action: { _, newValue in
                scrollOffset = newValue
                checkAndDismiss(newValue)
            }
            .onChange(of: isDragging) { _, newValue in
                if newValue {
                    // Only eligible when near the top at the start of the drag
                    isEligible = scrollOffset > -(threshold * 1.5)
                }
                checkAndDismiss(scrollOffset)
            }
    }

    private func checkAndDismiss(_ offset: CGFloat) {
        if !isDragging && isEligible && offset >= threshold && !isDismissTriggered {
            onDismiss()
            isDismissTriggered = true
        }

        if isDismissTriggered && offset <= 10 && !isDragging {
            isDismissTriggered = false
        }
    }
}
