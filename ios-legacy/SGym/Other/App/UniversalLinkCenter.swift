import Combine
import SwiftUI

/// Holds a universal link that may arrive before the signed-in home screen exists.
@MainActor
final class UniversalLinkCenter: ObservableObject {
    static let shared = UniversalLinkCenter()

    @Published private(set) var generation = 0
    private(set) var pending: UniversalLinkDestination?

    func receive(_ url: URL) {
        guard let destination = UniversalLink.destination(for: url) else { return }
        pending = destination
        generation += 1
    }

    func clear(_ destination: UniversalLinkDestination) {
        guard pending == destination else { return }
        pending = nil
    }
}
