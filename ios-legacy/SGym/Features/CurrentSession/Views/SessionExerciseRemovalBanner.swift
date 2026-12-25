import SwiftUI

struct SessionExerciseRemovalBanner: View {
    @ObservedObject var removal: SessionExerciseRemovalUndo
    var body: some View {
        if let name = removal.name {
            HStack(spacing: 12) {
                Image(systemName: "trash").accessibilityHidden(true)
                Text("\(name) removed").lineLimit(1)
                Spacer(minLength: 8)
                Button("Undo") { removal.undo() }
                    .fontWeight(.semibold)
                    .accessibilityLabel("Undo removing \(name)")
            }
            .font(.subheadline)
            .padding(16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            .accessibilityElement(children: .contain)
        }
    }
}
