import SwiftUI
import UIKit

/// Cold-launch splash.
///
/// The system launch screen (SGym-Launch-Info.plist) shows the app icon's
/// dumbbell centred on the system background. This overlay's first frame is
/// identical, so the hand-off is invisible. Then a highlight glints across the
/// chrome S, the dumbbell winds up with a small dip and lift, and its silhouette
/// is punched out of the splash and grows until the app underneath fills the screen.
///
/// The app renders and starts loading beneath the overlay from the first frame.
/// The overlay is removed when the reveal ends, so nothing wraps the app afterwards.
struct LaunchSplashOverlay: ViewModifier {
    @State private var isHandedOff = false

    func body(content: Content) -> some View {
        content.overlay {
            // Static stand-in for the first frames, until the splash window is up.
            if !isHandedOff {
                LaunchSplashStill()
                    .ignoresSafeArea()
                    .onAppear {
                        LaunchSplashPresenter.present()
                        isHandedOff = true
                    }
            }
        }
    }
}

extension View {
    func launchSplash() -> some View { modifier(LaunchSplashOverlay()) }
}

/// Runs the animation in its own window above the app, so full-screen covers
/// that the app presents at launch (like a live workout) stay underneath it.
@MainActor
enum LaunchSplashPresenter {
    private static var window: UIWindow?
    private static var didPresent = false

    static func present() {
        guard !didPresent,
              let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState != .unattached })
                ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        didPresent = true

        let host = UIHostingController(rootView: LaunchSplashView { dismiss() }.ignoresSafeArea())
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        self.window = window
    }

    private static func dismiss() {
        window?.isHidden = true
        window = nil
    }
}

private struct LaunchSplashStill: View {
    var body: some View {
        ZStack {
            Color(.systemBackground)
            Image("SplashDumbbell")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 172, height: 172)
        }
    }
}

private struct LaunchSplashView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var artScale: CGFloat = 1
    @State private var artLift: CGFloat = 0
    @State private var glint: CGFloat = 0
    @State private var holeVisible = false
    @State private var holeScale: CGFloat = 1
    @State private var overlayOpacity: Double = 1

    /// Matches the launch-screen image: 516px @3x.
    private static let artSize: CGFloat = 172
    /// A point inside the hex head, in the artwork's unit space. The reveal
    /// grows around it so the solid head, not the thin handle, fills the screen.
    private static let revealAnchor = UnitPoint(x: 0.53, y: 0.40)
    private static let revealScale: CGFloat = 24

    var body: some View {
        ZStack {
            Color(.systemBackground)

            art
                .scaleEffect(artScale)
                .offset(y: artLift)

            if holeVisible {
                artwork
                    .scaleEffect(holeScale, anchor: Self.revealAnchor)
                    .scaleEffect(artScale)
                    .offset(y: artLift)
                    .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
        .opacity(overlayOpacity)
        .allowsHitTesting(!holeVisible)
        .accessibilityHidden(true)
        .task { await run() }
    }

    private var artwork: some View {
        Image("SplashDumbbell")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: Self.artSize, height: Self.artSize)
    }

    /// The dumbbell photo with a diagonal highlight clipped to its shape.
    private var art: some View {
        artwork.overlay {
            GeometryReader { proxy in
                let w = proxy.size.width
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0), location: 0.40),
                        .init(color: .white.opacity(0.7), location: 0.5),
                        .init(color: .white.opacity(0), location: 0.60),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: w * 3, height: w * 3)
                // glint 0 → band off the top-left, 1 → off the bottom-right.
                .offset(x: (glint * 2 - 2) * w, y: (glint * 2 - 2) * w)
            }
            .blendMode(.plusLighter)
            .mask(artwork)
            .allowsHitTesting(false)
        }
    }

    @MainActor
    private func run() async {
        print("SPLASHDBG start", CACurrentMediaTime())
        // The system keeps its launch screen up until the scene is active, and
        // startup work can stall the main thread before then. Wait for both, so
        // the animation plays on screen instead of behind the launch screen.
        while UIApplication.shared.applicationState != .active {
            try? await Task.sleep(for: .milliseconds(30))
        }
        try? await Task.sleep(for: .milliseconds(150))

        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.25)) { overlayOpacity = 0 }
            try? await Task.sleep(for: .milliseconds(260))
            onFinish()
            return
        }

        print("SPLASHDBG active", CACurrentMediaTime())
        // 1. Glint across the chrome S.
        withAnimation(.easeInOut(duration: 0.38)) { glint = 1 }
        try? await Task.sleep(for: .milliseconds(240))

        // 2. Wind-up: a small dip, then the lift.
        withAnimation(.easeOut(duration: 0.12)) {
            artScale = 0.9
            artLift = 6
        }
        try? await Task.sleep(for: .milliseconds(120))

        // 3. Reveal: the silhouette becomes a window onto the app and grows.
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
        holeVisible = true
        withAnimation(.timingCurve(0.55, 0, 0.9, 0.4, duration: 0.42)) {
            holeScale = Self.revealScale
            artLift = -10
        }
        try? await Task.sleep(for: .milliseconds(430))
        print("SPLASHDBG done", CACurrentMediaTime())
        onFinish()
    }
}
