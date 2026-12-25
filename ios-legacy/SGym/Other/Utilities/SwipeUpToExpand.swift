import SwiftUI

extension View {
    @ViewBuilder
    func swipeUpToExpand(_ threshold: CGFloat, isActive: Bool, onExpand: @escaping () -> Void) -> some View {
        self.modifier(SwipeUpToExpand(threshold: threshold, isActive: isActive, onExpand: onExpand))
    }
}

struct SwipeUpToExpand: ViewModifier {
    var threshold: CGFloat
    var isActive: Bool
    var onExpand: () -> Void

    /// Positive = content pulled past the bottom edge (rubber-band overscroll downward)
    @State private var bottomOverscroll: CGFloat = 0
    @GestureState private var isDragging: Bool = false
    @State private var isEligible: Bool = false
    @State private var isTriggered: Bool = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let overscroll: CGFloat = isActive ? max(bottomOverscroll, 0) : 0

        /// movement = distance over which the indicator fades/slides in
        let movement: CGFloat = 30
        let movementProgress: CGFloat = isTriggered ? 1 : max(min(overscroll / movement, 1), 0)
        let rawProgress: CGFloat = (overscroll - movement) / (threshold - movement)
        let cappedProgress: CGFloat = isEligible
            ? (isTriggered ? 1 : max(min(rawProgress, 1), 0))
            : 0
        let isFull: Bool = cappedProgress >= 1

        content
            .contentShape(.rect)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isDragging) { _, out, _ in
                        out = true
                    }
            )
            .overlay(alignment: .bottom) {
                let tint: Color = scheme == .dark ? .black : .white

                ZStack {
                    Circle()
                        .fill(Color.primary)
                        .opacity(isFull ? 1 : 0)

                    // Double-sided arc fills as the user pulls down
                    ZStack {
                        Circle()
                            .trim(from: 0, to: cappedProgress / 2)
                            .stroke(Color.primary, lineWidth: 3)
                            .rotationEffect(.degrees(90))

                        Circle()
                            .trim(from: 0, to: cappedProgress / 2)
                            .stroke(Color.primary, lineWidth: 3)
                            .rotationEffect(.degrees(90))
                            .scaleEffect(x: -1, y: 1)
                    }
                    .padding(3)

                    Image(systemName: "chevron.up")
                        .font(.title3)
                        .foregroundStyle(isFull ? tint : .primary)
                }
                .frame(width: 48, height: 48)
                .keyframeAnimator(
                    initialValue: 1.0,
                    trigger: isFull,
                    content: { c, scale in c.scaleEffect(scale) },
                    keyframes: { _ in
                        CubicKeyframe(1.12, duration: 0.15)
                        CubicKeyframe(1.0, duration: 0.15)
                    }
                )
                .allowsHitTesting(false)
                // Slides up into view from below as the overscroll starts
                .offset(y: movement - (movement * movementProgress))
                .opacity(movementProgress)
                .sensoryFeedback(.selection, trigger: isFull) { _, newValue in newValue }
                .padding(.bottom, 8)
            }
            // Track how far the content has been pulled past the bottom edge
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                let contentBottom = geo.contentSize.height + geo.contentInsets.top + geo.contentInsets.bottom
                let visibleBottom = geo.contentOffset.y + geo.bounds.height
                // Positive value means the view has been pulled past the bottom
                return visibleBottom - contentBottom
            } action: { _, newValue in
                bottomOverscroll = newValue
                checkAndTrigger(newValue)
            }
            .onChange(of: isDragging) { _, dragging in
                if dragging {
                    // Only eligible when near the bottom at the start of the drag
                    isEligible = isActive && bottomOverscroll > -(threshold * 1.5)
                }
                checkAndTrigger(bottomOverscroll)
            }
            // Reset trigger lock once the picker opens (isActive flips to false)
            .onChange(of: isActive) { _, active in
                if !active { isTriggered = false }
            }
    }

    private func checkAndTrigger(_ overscroll: CGFloat) {
        guard isActive else { return }

        if !isDragging && isEligible && overscroll >= threshold && !isTriggered {
            isTriggered = true
            onExpand()
        }

        if isTriggered && overscroll <= 10 && !isDragging {
            isTriggered = false
        }
    }
}
