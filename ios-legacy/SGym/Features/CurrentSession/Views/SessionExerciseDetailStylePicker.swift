import SwiftUI

struct SessionExerciseDetailTransition: ViewModifier {
    var usesZoom: Bool
    var sourceID: String
    var namespace: Namespace.ID

    @ViewBuilder
    func body(content: Content) -> some View {
        if usesZoom {
            content.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            content
        }
    }
}

