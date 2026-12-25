import SwiftUI
import UIKit

/// A whole-number reps picker using the same ruler interaction as weight.
struct RepsRulerPicker: View {
    @Binding var reps: Int
    var bottomCornerRadius: CGFloat = 38
    var previousReps: Int? = nil
    var recentReps: [Int] = []
    var bestEverReps: [Int] = []

    var onInteractionChanged: (Bool) -> Void = { _ in }
    var onReplayPersonalRecord: () -> Void = {}
    var startsEditing = false

    var backgroundColor = Color(uiColor: .fitnessRulerBackground)
    var valueTransition: Namespace.ID? = nil
    var labelsAtBottom = false
    var minorLabelsCloser = false
    var tickAlignment = FitnessRulerTickAlignment.bottom

    @State private var showsPresets = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isEditing = false
    @State private var isRulerInteracting = false
    @State private var draft = ""
    @State private var inputError: String?
    @State private var inputFocused = false

    @Environment(\.fitnessRulerAccent) private var accent
    private var orange: Color { Color(uiColor: accent ?? .fitnessRulerAccent) }

    var body: some View {
        card
            .onAppear {
                guard startsEditing else { return }
                draft = Self.numberString(reps)
                inputError = nil
                isEditing = true
                inputFocused = true
            }
    }

    private var card: some View {
        VStack(spacing: 0) {
            HStack(spacing: showsPresets ? 4 : 8) {
                repsInput
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !showsPresets, !isEditing, !isRulerInteracting,
                   let best = bestEverReps.max(), reps > best {
                    RulerNewBestBadge(action: onReplayPersonalRecord)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
                if showsPresets {
                    HStack(spacing: 4) {
                        ForEach([6, 8, 10, 12, 15], id: \.self) { count in
                            Button {
                                guard finishEditing() else { return }
                                reps = count
                            } label: {
                                Text(Self.numberString(count))
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color(uiColor: .label))
                                    .padding(.horizontal, 10)
                                    .frame(height: 34)
                                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                                    .frame(height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FitnessRulerPressButtonStyle())
                            .accessibilityLabel("\(Self.numberString(count)) reps")
                            .accessibilityAddTraits(reps == count ? .isSelected : [])
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: 8)))
                }
                Button {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.3, bounce: 0.05)) {
                        showsPresets.toggle()
                    }
                } label: {
                    Image(systemName: showsPresets ? "xmark" : "ellipsis")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color(uiColor: .label))
                        .frame(width: 40, height: 40)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FitnessRulerPressButtonStyle())
                .accessibilityLabel(showsPresets ? "Hide reps presets" : "Show reps presets")
                .accessibilityValue(showsPresets ? "Expanded" : "Collapsed")
            }
            .foregroundStyle(orange)
            .padding(.leading, 10)
            .padding(.trailing, 8)
            if let inputError {
                Text(inputError)
                    .font(.caption)
                    .foregroundStyle(orange)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
            }
            FitnessValueRuler(value: Binding(get: { Double(reps) }, set: { reps = max(1, Int($0.rounded())) }), unit: .reps, previousValue: previousReps, recentValues: recentReps, bestEverValues: bestEverReps, onInteractionChanged: { active in
                withAnimation(.easeOut(duration: 0.2)) { isRulerInteracting = active }
                onInteractionChanged(active)
            }, labelsAtBottom: labelsAtBottom, minorLabelsCloser: minorLabelsCloser, tickAlignment: tickAlignment)
                .frame(height: labelsAtBottom ? 104 : 78)
                .padding(.top, labelsAtBottom ? -24 : -8)
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(backgroundColor, in: UnevenRoundedRectangle(
            topLeadingRadius: 12,
            bottomLeadingRadius: bottomCornerRadius,
            bottomTrailingRadius: bottomCornerRadius,
            topTrailingRadius: 12,
            style: .continuous
        ))
    }

    private var editingTextWidth: CGFloat {
        let systemFont = UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        let font = systemFont.fontDescriptor.withDesign(.rounded).map {
            UIFont(descriptor: $0, size: 20)
        } ?? systemFont
        let text = (draft.isEmpty ? "0" : draft) as NSString
        return ceil(text.size(withAttributes: [.font: font]).width) + 2
    }

    private var repsInput: some View {
        HStack(spacing: 6) {
            Group {
                if isEditing {
                    FitnessRulerNumberField(text: $draft, focus: $inputFocused, unit: .reps)
                        .frame(width: editingTextWidth + 20, height: 52)
                        .background {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(orange.opacity(0.1))
                                .frame(height: 36)
                        }
                        .frame(height: 44)
                        .accessibilityLabel("Repetitions")
                } else {
                    Button {
                        draft = Self.numberString(reps)
                        inputError = nil
                        isEditing = true
                        inputFocused = true
                    } label: {
                        Text(Self.numberString(reps))
                            .foregroundStyle(orange)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                            .background(orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit reps, \(Self.repsString(reps))")
                }
            }
            .modifier(SetRulerValueTransition(unit: .reps, namespace: valueTransition))
            Text("reps")
                .foregroundStyle(Color(uiColor: .label))
        }
        .font(.system(size: 20, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .frame(minHeight: 44)
        .onChange(of: inputFocused) { _, focused in
            if !focused && isEditing { finishEditing() }
        }
        .onDisappear {
            // A collapsed row or a switch to legacy removes the text field.
            // Commit its valid draft before the local editor state is discarded.
            if isEditing { finishEditing() }
        }
    }

    @discardableResult
    private func finishEditing() -> Bool {
        guard isEditing else { return true }
        if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let value = Int(draft.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                inputError = "Enter a whole number between 1 and 50 reps."
                inputFocused = true
                return false
            }
            reps = min(50, max(1, value))
        }
        isEditing = false
        inputFocused = false
        inputError = nil
        return true
    }

    static func numberString(_ count: Int) -> String { String(count) }

    static func repsString(_ count: Int) -> String { "\(count) reps" }
}
