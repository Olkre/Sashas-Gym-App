import SwiftUI

/// Sheet container that animates its presentation detent to match the height
/// of its content, so nested multi-step flows resize smoothly as steps change.
struct DynamicSheet<Content: View>: View {
    var animation: Animation
    var includesBottomSafeArea = false
    var allowsExpansion = false
    var isExpanded: Binding<Bool> = .constant(false)
    @ViewBuilder var content: () -> Content

    @State private var sheetHeight: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                content()
                    .fixedSize(horizontal: false, vertical: !allowsExpansion)
                    .frame(maxHeight: allowsExpansion ? .infinity : nil, alignment: .top)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
                        guard !isExpanded.wrappedValue else { return }
                        // A height detent adds the bottom safe area itself. Subtract it
                        // when the content already supplies padding to the sheet edge.
                        let bottomInset = includesBottomSafeArea ? proxy.safeAreaInsets.bottom : 0
                        let cappedHeight = max(1, min(newSize.height - bottomInset, proxy.size.height - 110))
                        if sheetHeight == .zero {
                            sheetHeight = cappedHeight
                        } else {
                            withAnimation(animation) {
                                sheetHeight = cappedHeight
                            }
                        }
                    }
            }
            .modifier(
                SheetHeightModifier(
                    height: sheetHeight,
                    allowsExpansion: allowsExpansion,
                    isExpanded: isExpanded
                )
            )
            .presentationContentInteraction(.scrolls)
        }
    }
}

private struct SheetHeightModifier: ViewModifier, Animatable {
    var height: CGFloat
    var allowsExpansion: Bool
    var isExpanded: Binding<Bool>

    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        let compactDetent: PresentationDetent = height == .zero ? .medium : .height(height)
        // Keep the same content identity when a flow enables expansion. The
        // selection follows the interpolated height, so it always names a detent.
        content.presentationDetents(
            allowsExpansion ? [compactDetent, .large] : [compactDetent],
            selection: Binding(
                get: { allowsExpansion && isExpanded.wrappedValue ? .large : compactDetent },
                set: { isExpanded.wrappedValue = allowsExpansion && $0 == .large }
            )
        )
    }
}

extension View {
    func disabledWithOpacity(_ isDisabled: Bool) -> some View {
        self
            .disabled(isDisabled)
            .opacity(isDisabled ? 0.5 : 1)
    }
}
