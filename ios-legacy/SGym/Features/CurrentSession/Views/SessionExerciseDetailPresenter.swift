import SwiftUI

/// Keep modal observation and presentation outside the large session layout.
struct SessionExerciseDetailPresenter<Detail: View>: View {
    var presentation: SessionExerciseDetailPresentation
    var close: () -> Void
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .fullScreenCover(isPresented: binding(for: .current)) {
                detail()
            }
            .background {
                NativeSessionExerciseSheet(
                    isEnabled: presentation.style == .sheet,
                    isPresented: presentation.style == .sheet && presentation.isSheetPresented,
                    onDismiss: presentation.finishSheetDismissal,
                    detail: detail
                )
                .frame(width: 0, height: 0)
            }
            .navigationDestination(isPresented: binding(for: .push)) {
                detail()
            }

        // Overlay-based sheet for .smoothSheet — stays within NavigationStack
        // content area so the navigation bar toolbar items remain visible.
        if presentation.style == .smoothSheet {
            OverlaySessionSheet(
                isPresented: presentation.usesSheetPresentation && presentation.isSheetPresented,
                onDismiss: presentation.finishSheetDismissal,
                requestDismissal: close,
                detail: detail
            )
        }
    }

    private func binding(for style: SessionExerciseDetailStyle) -> Binding<Bool> {
        Binding(
            get: { presentation.style == style && presentation.activeIndex != nil },
            set: { isPresented in
                guard !isPresented, presentation.style == style else { return }
                close()
            }
        )
    }
}
