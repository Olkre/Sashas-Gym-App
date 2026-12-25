import SwiftUI

struct AdaptiveInputField: View {
    private static let inputFont = UIFont.systemFont(ofSize: 17)
    private static let unitWidths: [String: CGFloat] = ["lbs", "lb", "reps", "r", "%", "min"].reduce(into: [:]) {
        $0[$1] = ($1 as NSString).size(withAttributes: [.font: inputFont]).width
    }

    @Binding var text: String
    var unit: String
    var shortUnit: String
    var keyboard: UIKeyboardType
    @Binding var isFocused: Bool
    var horizontalPad: CGFloat
    var fieldKind: WorkoutField.Kind
    var prRepsSuggestion: Int?
    var recentWeightSuggestion: Double?
    var accessoryWeight: Binding<String>
    var accessoryReps: Binding<String>
    var onAccessoryDismiss: () -> Void
    var onAccessoryAccept: () -> Void
    var animatesAccessoryValues: Bool = false
    @State private var valueConfirmScale: CGFloat = 1
    @State private var valueTextOpacity: Double = 1

    var body: some View {
        GeometryReader { geo in
            let unitWidth = max(
                Self.unitWidths[unit] ?? unit.width(using: Self.inputFont),
                Self.unitWidths[shortUnit] ?? shortUnit.width(using: Self.inputFont)
            )
            let contentWidth = text.width(using: Self.inputFont) + 4 + unitWidth
            let effectiveAvailable = max(geo.size.width - horizontalPad, geo.size.width - 4)
            let scale = min(1, effectiveAvailable / max(contentWidth, 1))

            ZStack {
                HStack(spacing: 4) {
                    SelectAllTextField(
                        text: $text,
                        isFocused: $isFocused,
                        keyboard: keyboard,
                        fieldKind: fieldKind,
                        prRepsSuggestion: prRepsSuggestion,
                        recentWeightSuggestion: recentWeightSuggestion,
                        accessoryWeight: accessoryWeight,
                        accessoryReps: accessoryReps,
                        onAccessoryDismiss: onAccessoryDismiss,
                        onAccessoryAccept: onAccessoryAccept,
                        onValueApplied: playAccessoryValueConfirm
                    )
                        .fixedSize()
                        .allowsHitTesting(isFocused)
                        .opacity(valueTextOpacity)
                    Text(unit)
                        .foregroundStyle(.secondary)
                        .frame(width: unitWidth, alignment: .leading)
                }
                .scaleEffect(scale * valueConfirmScale, anchor: .center)
                .frame(width: geo.size.width, height: geo.size.height)

                if !isFocused {
                    Button {
                        WorkoutHaptics.selection()
                        isFocused = true
                    } label: {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.black.opacity(0.001))
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                    .buttonStyle(PressScaleButtonStyle())
                    .accessibilityLabel("\(unit) input")
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .background(WorkoutRowInputSurface.color, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isFocused ? Color.accentColor : .clear, lineWidth: 2)
        )
    }

    private func playAccessoryValueConfirm() {
        guard animatesAccessoryValues else { return }

        withAnimation(.easeOut(duration: 0.1)) {
            valueConfirmScale = 0.985
            valueTextOpacity = 0.72
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.easeOut(duration: 0.14)) {
                valueConfirmScale = 1
                valueTextOpacity = 1
            }
        }
    }
}

private extension String {
    func width(using font: UIFont) -> CGFloat {
        (self as NSString).size(withAttributes: [.font: font]).width
    }
}
