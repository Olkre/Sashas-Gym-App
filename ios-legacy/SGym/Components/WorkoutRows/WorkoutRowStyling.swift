import SwiftUI

enum WorkoutRowInputSurface {
    static let color = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.205, green: 0.21, blue: 0.228, alpha: 1)
            : UIColor(white: 1, alpha: 0.96)
    })
}

private enum IconCrossfade {
    static let enteringScale: CGFloat = 0.55
    static let exitingScale: CGFloat = 0.6
    static let collapsedBlur: CGFloat = 5
    static let hiddenOpacity: Double = 0
    static let duration: Double = 0.28
    static let animation = Animation.easeInOut(duration: 0.28)
}

struct PressScaleButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct IconButtonStyle: ButtonStyle {
    var fill: Color = .clear
    var foreground: Color = .primary
    var fillSize: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 48, height: 48)
            .foregroundStyle(foreground)
            .background(
                Circle()
                    .fill(configuration.isPressed ? Color(.systemGray4) : fill)
                    .frame(width: fillSize, height: fillSize)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CrossfadingSideIconButton: View {
    let suggestedSystemName: String
    let normalSystemName: String
    let suggestedStyle: IconButtonStyle
    let normalStyle: IconButtonStyle
    let suggestedFontSize: CGFloat
    let normalFontSize: CGFloat
    let suggestedWeight: Font.Weight
    let normalWeight: Font.Weight
    let suggestedIconSize: CGFloat
    let normalIconSize: CGFloat
    let isSuggested: Bool
    let isCrossfadingOut: Bool
    let sideOpacity: Double
    let isDisabled: Bool
    let action: () -> Void

    @State private var suggestedScale: CGFloat = 1
    @State private var suggestedOpacity: Double = 1
    @State private var suggestedBlur: CGFloat = 0
    @State private var normalScale: CGFloat = IconCrossfade.enteringScale
    @State private var normalOpacity: Double = IconCrossfade.hiddenOpacity
    @State private var normalBlur: CGFloat = IconCrossfade.collapsedBlur

    var body: some View {
        Button(action: action) {
            ZStack {
                iconLayer(
                    systemName: normalSystemName,
                    fontSize: normalFontSize,
                    weight: normalWeight,
                    iconSize: normalIconSize,
                    style: normalStyle,
                    scale: normalScale,
                    opacity: normalOpacity,
                    blur: normalBlur
                )

                iconLayer(
                    systemName: suggestedSystemName,
                    fontSize: suggestedFontSize,
                    weight: suggestedWeight,
                    iconSize: suggestedIconSize,
                    style: suggestedStyle,
                    scale: suggestedScale,
                    opacity: suggestedOpacity,
                    blur: suggestedBlur
                )
                .allowsHitTesting(suggestedOpacity > 0.05)
            }
            .frame(width: 48, height: 48)
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(sideOpacity)
        .disabled(isDisabled)
        .onAppear { syncLayers(animated: false) }
        .onChange(of: isCrossfadingOut) { _, _ in syncLayers(animated: true) }
        .onChange(of: isSuggested) { _, _ in syncLayers(animated: false) }
    }

    @ViewBuilder
    private func iconLayer(
        systemName: String,
        fontSize: CGFloat,
        weight: Font.Weight,
        iconSize: CGFloat,
        style: IconButtonStyle,
        scale: CGFloat,
        opacity: Double,
        blur: CGFloat
    ) -> some View {
        Image(systemName: systemName)
            .font(.system(size: fontSize, weight: weight))
            .frame(width: iconSize, height: iconSize)
            .foregroundStyle(style.foreground)
            .background(alignment: .center) {
                Circle()
                    .fill(style.fill)
                    .frame(width: style.fillSize, height: style.fillSize)
            }
            .compositingGroup()
            .scaleEffect(scale, anchor: .center)
            .blur(radius: blur)
            .opacity(opacity)
            .frame(width: 48, height: 48)
    }

    private func syncLayers(animated: Bool) {
        if isCrossfadingOut {
            animateCrossfade()
            return
        }

        if isSuggested {
            setSuggestedVisible(animated: animated)
        } else {
            setNormalVisible(animated: animated)
        }
    }

    private func animateCrossfade() {
        normalScale = IconCrossfade.enteringScale
        normalOpacity = IconCrossfade.hiddenOpacity
        normalBlur = IconCrossfade.collapsedBlur

        withAnimation(IconCrossfade.animation) {
            suggestedScale = IconCrossfade.exitingScale
            suggestedOpacity = IconCrossfade.hiddenOpacity
            suggestedBlur = IconCrossfade.collapsedBlur

            normalScale = 1
            normalOpacity = 1
            normalBlur = 0
        }
    }

    private func setSuggestedVisible(animated: Bool) {
        let updates = {
            suggestedScale = 1
            suggestedOpacity = 1
            suggestedBlur = 0
            normalScale = IconCrossfade.enteringScale
            normalOpacity = IconCrossfade.hiddenOpacity
            normalBlur = IconCrossfade.collapsedBlur
        }

        if animated {
            withAnimation(IconCrossfade.animation, updates)
        } else {
            updates()
        }
    }

    private func setNormalVisible(animated: Bool) {
        let updates = {
            suggestedScale = IconCrossfade.exitingScale
            suggestedOpacity = IconCrossfade.hiddenOpacity
            suggestedBlur = IconCrossfade.collapsedBlur
            normalScale = 1
            normalOpacity = 1
            normalBlur = 0
        }

        if animated {
            withAnimation(IconCrossfade.animation, updates)
        } else {
            updates()
        }
    }
}

extension View {
    func suggestedInputBorder(isSuggested: Bool, isDismissing: Bool = false) -> some View {
        modifier(SuggestedInputBorderModifier(showBorder: isSuggested && !isDismissing))
    }

}

private struct SuggestedInputBorderModifier: ViewModifier {
    let showBorder: Bool

    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    LinearGradient(
                        colors: [.blue, .purple, .pink, .orange, .yellow],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: showBorder ? 2 : 0
                )
        }
        .animation(.easeOut(duration: 0.22), value: showBorder)
    }
}
