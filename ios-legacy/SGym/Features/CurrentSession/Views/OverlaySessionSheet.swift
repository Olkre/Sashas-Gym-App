import SwiftUI

/// An overlay-based sheet that stays within the NavigationStack content area,
/// so the navigation bar toolbar items remain visible and interactive.
///
/// Unlike UIKit's `present(_:animated:)` with `.pageSheet` (which dims and covers
/// the entire presenting view including the navigation bar), this sheet renders as
/// a SwiftUI overlay. The NavigationStack's navigation bar sits above the content
/// area, so it stays visible when the overlay appears.
struct OverlaySessionSheet<Detail: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    var isPresented: Bool
    var onDismiss: () -> Void
    var requestDismissal: () -> Void
    @ViewBuilder var detail: () -> Detail

    @State private var dragOffset: CGFloat = 0
    @State private var isShowing = false
    @State private var detailContent: Detail?

    private let cornerRadius: CGFloat = 20
    private let grabberHeight: CGFloat = 16
    private let dismissThreshold: CGFloat = 120
    private let dismissVelocityThreshold: CGFloat = 600

    var body: some View {
        ZStack(alignment: .bottom) {
            // Dimming background
            if isShowing {
                ZStack {
                    Color.black.opacity(dimmingOpacity)
                    if colorScheme == .dark {
                        Color.white.opacity(0.10)
                    }
                }
                    .ignoresSafeArea()
                    .onTapGesture {
                        requestDismissal()
                    }
                    .transition(.opacity)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Dismiss")
            }

            // Sheet content
            if isShowing {
                VStack(spacing: 0) {
                    // Keep a small top inset without drawing the system-style grabber.
                    Color.clear
                        .frame(height: grabberHeight)

                    // Detail content fills the rest
                    detail()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(AppTheme.exerciseBackground)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: cornerRadius, topTrailingRadius: cornerRadius))
                .ignoresSafeArea(.container, edges: .bottom)
                .offset(y: max(dragOffset, 0))
                .gesture(dragGesture)
                .transition(.move(edge: .bottom))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.92), value: isShowing)
        .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.85), value: dragOffset)
        .onChange(of: isPresented) { _, presented in
            if presented {
                isShowing = true
            } else {
                isShowing = false
            }
        }
        .onChange(of: isShowing) { _, showing in
            if !showing {
                // Wait for the animation to finish before cleaning up state
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                    if !isShowing {
                        onDismiss()
                    }
                }
            }
        }
    }

    private var dimmingOpacity: Double {
        let base: Double = 0.35
        if dragOffset > 0 {
            let progress = min(dragOffset / 400, 1)
            return base * (1 - progress)
        }
        return base
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                let translation = value.translation.height
                // Only allow downward dragging
                if translation > 0 {
                    dragOffset = translation
                } else {
                    // Rubber-band upward
                    dragOffset = translation * 0.1
                }
            }
            .onEnded { value in
                let velocity = value.predictedEndTranslation.height - value.translation.height
                let shouldDismiss = dragOffset > dismissThreshold || velocity > dismissVelocityThreshold

                if shouldDismiss {
                    dragOffset = 0
                    requestDismissal()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        dragOffset = 0
                    }
                }
            }
    }
}
