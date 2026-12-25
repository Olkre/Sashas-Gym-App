import SwiftUI

struct SessionDeletionToast: ViewModifier {
    @ObservedObject var deletion: SessionDeletionUndo
    var showsBanner = true

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                if showsBanner && !deletion.pendingSessionIDs.isEmpty {
                    SessionDeletionToastBanner(deletion: deletion)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.38, dampingFraction: 0.88), value: showsBanner && !deletion.pendingSessionIDs.isEmpty)
            .alert("Couldn’t delete session", isPresented: Binding(
                get: { deletion.errorMessage != nil },
                set: { if !$0 { deletion.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { deletion.errorMessage = nil }
            } message: {
                Text(deletion.errorMessage ?? "Please try again.")
            }
    }
}

struct SessionDeletionToastBanner: View {
    @ObservedObject var deletion: SessionDeletionUndo

    private let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Session deleted")
                .lineLimit(1)
            Spacer(minLength: 12)
            Button("Undo") { deletion.undo() }
                .fontWeight(.semibold)
                .accessibilityLabel("Undo session deletion")
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if #available(iOS 26, *) {
                shape
                    .fill(.clear)
                    .glassEffect(.regular, in: shape)
            } else {
                shape.fill(.regularMaterial)
            }
        }
        .overlay {
            shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
    }
}
