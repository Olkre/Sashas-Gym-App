import SwiftUI

@Observable
class PassThroughWindow: UIWindow {
    var toast: Toast?
    var isPresented = false

    // Only the notification card owns touches. The full-screen hosting view
    // and particle layer must never intercept the workout's gestures.
    @ObservationIgnored var toastHitFrame = CGRect.zero

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isPresented, toastHitFrame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }
}
