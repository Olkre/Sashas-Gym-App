import Foundation
import CoreGraphics
import Observation

/// Observe confirmation in the control strip, not the whole exercise library.
@Observable
final class SessionEndConfirmation {
    var isConfirming = false
    @ObservationIgnored var buttonFrame: CGRect = .null

    func cancel() {
        guard isConfirming else { return }
        isConfirming = false
    }
}

