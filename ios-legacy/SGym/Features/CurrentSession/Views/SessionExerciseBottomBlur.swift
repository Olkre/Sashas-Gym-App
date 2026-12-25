import SwiftUI
import UIKit

/// One viewport-sized backdrop, independent of the number of catalog tiles.
enum SessionExerciseBottomBlur {
    nonisolated static let height: CGFloat = 161
    nonisolated static let backgroundFade: Double = 0.25
}

struct SessionExerciseBottomBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if reduceTransparency {
                AppTheme.dashboardBackground
            } else {
                SessionDockBlur()
            }
        }
        .overlay { SessionExerciseBottomFade() }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SessionDockBlur: UIViewRepresentable {
    func makeUIView(context: Context) -> DockBlurView { DockBlurView() }
    func updateUIView(_ view: DockBlurView, context: Context) {}
}

private final class DockBlurView: UIVisualEffectView {
    private let ramp = CAGradientLayer()

    init() {
        super.init(effect: UIBlurEffect(style: .systemUltraThinMaterial))
        isUserInteractionEnabled = false
        ramp.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        ramp.locations = [0, 1]
        layer.mask = ramp
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ramp.frame = bounds
        CATransaction.commit()
    }
}

struct SessionExerciseBottomFade: View {
    var body: some View {
        LinearGradient(
            colors: [.clear, AppTheme.dashboardBackground.opacity(SessionExerciseBottomBlur.backgroundFade)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
