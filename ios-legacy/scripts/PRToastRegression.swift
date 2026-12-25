import SwiftUI
import UIKit
import Darwin

// Runs the production toast and emitter, including replacement and dismissal.
@main
struct PRToastRegressionApp: App {
    @State private var presented = true
    @State private var toast = Toast.personalRecord(value: "140 lb", previousBest: "135 lb")

    var body: some Scene {
        WindowGroup {
            Text("PR celebration regression")
                .dynamicIslandToast(isPresented: $presented, value: toast, autoDismissAfter: 2)
                .task { await verify() }
        }
    }

    @MainActor
    private func verify() async {
        try? await Task.sleep(for: .milliseconds(800))
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).flatMap(\.windows)
            .compactMap({ $0 as? PassThroughWindow }).first,
              window.isPresented, window.toast?.id == toast.id,
              let firstEmitter = emitter(in: window) else {
            fail("Initial PR notification and confetti did not appear")
        }
        guard let particleLayer = firstEmitter.emitter,
              particleLayer.position == .zero,
              abs(particleLayer.emitterPosition.x - firstEmitter.bounds.midX) < 1 else {
            fail("Confetti origin is horizontally shifted")
        }
        let belowToast = CGPoint(x: window.bounds.midX, y: window.bounds.height * 0.6)
        guard window.hitTest(belowToast, with: nil) == nil,
              window.hitTest(CGPoint(x: 8, y: window.bounds.height * 0.3), with: nil) == nil,
              !window.toastHitFrame.isEmpty,
              window.hitTest(CGPoint(x: window.toastHitFrame.midX, y: window.toastHitFrame.midY), with: nil) != nil else {
            fail("Overlay blocks workout touches or notification is not interactive")
        }
        guard firstEmitter.emitter != nil, !firstEmitter.isUserInteractionEnabled else {
            fail("Confetti did not start or blocks input")
        }

        toast.message = "155.5 lb · Previous best: 150 lb"
        try? await Task.sleep(for: .milliseconds(200))
        guard window.toast?.message == toast.message, emitter(in: window) === firstEmitter,
              firstEmitter.emitter === particleLayer else {
            fail("Editing the PR message restarts confetti or leaves stale text")
        }

        toast = .personalRecord(value: "145 lb", previousBest: "140 lb")
        try? await Task.sleep(for: .milliseconds(350))
        guard window.isPresented, window.toast?.id == toast.id,
              let replacement = emitter(in: window), replacement !== firstEmitter else {
            fail("A second PR did not replace the notification and restart confetti")
        }
        try? await Task.sleep(for: .milliseconds(1100))
        guard window.isPresented else { fail("The old dismissal timer hid the new PR") }
        try? await Task.sleep(for: .milliseconds(1100))
        guard !presented, !window.isPresented, emitter(in: window) == nil,
              firstEmitter.emitter == nil, replacement.emitter == nil else {
            fail("Notification or confetti survived dismissal")
        }
        print("PASS: PR presentation, centered confetti, workout touch passthrough, notification interaction, replacement and cleanup")
        fflush(stdout)
        exit(0)
    }

    @MainActor
    private func emitter(in view: UIView) -> ConfettiEmitterView? {
        if let emitter = view as? ConfettiEmitterView { return emitter }
        return view.subviews.compactMap { emitter(in: $0) }.first
    }

    private func fail(_ message: String) -> Never {
        print("FAIL: \(message)")
        fflush(stdout)
        exit(1)
    }
}
