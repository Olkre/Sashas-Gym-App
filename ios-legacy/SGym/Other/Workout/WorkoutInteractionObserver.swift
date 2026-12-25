import SwiftUI
import UIKit

/// Observe touches at the window so controls, scrolling, and presented sheets
/// all count as activity without taking their gestures away from them.
struct WorkoutInteractionObserver: UIViewRepresentable {
    func makeUIView(context: Context) -> InteractionView { InteractionView() }
    func updateUIView(_ uiView: InteractionView, context: Context) {}

    final class InteractionView: UIView {
        private var observer: InteractionRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let observer { observer.view?.removeGestureRecognizer(observer) }
            observer = nil
            guard let window else { return }
            let recognizer = InteractionRecognizer()
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            window.addGestureRecognizer(recognizer)
            observer = recognizer
        }
    }

    final class InteractionRecognizer: UIGestureRecognizer {
        private var lastRecordedAt = Date.distantPast

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

        private func record() {
            // Avoid sending an ActivityKit update on every frame of a scroll.
            guard Date().timeIntervalSince(lastRecordedAt) >= 1 else { return }
            lastRecordedAt = Date()
            NotificationCenter.default.post(
                name: WorkoutLiveActivityController.interactionNotification, object: nil
            )
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { record() }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { record() }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            record()
            if event.allTouches?.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) == true {
                state = .failed
            }
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    }
}
