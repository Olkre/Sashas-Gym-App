import SwiftUI
import UIKit

/// A pounds picker with a scrolling ruler and a personal-record marker.
struct WeightRulerPicker: View {
    @Binding var weight: Double
    var personalRecord: Int? = 100
    var recentWeights: [Int] = []
    var bestEverWeights: [Int] = []
    var topCornerRadius: CGFloat = 38
    var bottomCornerRadius: CGFloat = 12

    var onInteractionChanged: (Bool) -> Void = { _ in }
    var onReplayPersonalRecord: () -> Void = {}
    var startsEditing = false

    var backgroundColor = Color(uiColor: .fitnessRulerBackground)
    var valueTransition: Namespace.ID? = nil
    var labelsAtBottom = false
    var minorLabelsCloser = false
    var tickAlignment = FitnessRulerTickAlignment.bottom

    @State private var showsIncrements = false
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
                draft = Self.numberString(weight)
                inputError = nil
                isEditing = true
                inputFocused = true
            }
    }

    private var card: some View {
        VStack(spacing: 0) {
            HStack(spacing: showsIncrements ? 4 : 8) {
                weightInput
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !showsIncrements, !isEditing, !isRulerInteracting,
                   let best = bestEverWeights.max() ?? personalRecord, weight > Double(best) {
                    RulerNewBestBadge(action: onReplayPersonalRecord)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
                if showsIncrements {
                    HStack(spacing: 4) {
                        ForEach([2.5, 5, 10, 25, 45], id: \.self) { increment in
                            Button {
                                guard finishEditing() else { return }
                                weight = min(600, weight + increment)
                            }                             label: {
                                Text("+\(Self.numberString(increment))")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color(uiColor: .label))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 10)
                                    .frame(height: 34)
                                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                                    .frame(height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FitnessRulerPressButtonStyle())
                            .disabled(weight >= 600 && !isEditing)
                            .opacity(weight >= 600 && !isEditing ? 0.4 : 1)
                            .accessibilityLabel("Add \(Self.numberString(increment)) pounds")
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: 8)))
                }
                Button {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.3, bounce: 0.05)) {
                        showsIncrements.toggle()
                    }
                } label: {
                    Image(systemName: showsIncrements ? "xmark" : "ellipsis")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color(uiColor: .label))
                        .frame(width: 40, height: 40)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FitnessRulerPressButtonStyle())
                .accessibilityLabel(showsIncrements ? "Hide weight increments" : "Show weight increments")
                .accessibilityValue(showsIncrements ? "Expanded" : "Collapsed")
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
            FitnessValueRuler(value: $weight, unit: .pounds, personalRecord: personalRecord, recentValues: recentWeights, bestEverValues: bestEverWeights, onInteractionChanged: { active in
                withAnimation(.easeOut(duration: 0.2)) { isRulerInteracting = active }
                onInteractionChanged(active)
            }, labelsAtBottom: labelsAtBottom, minorLabelsCloser: minorLabelsCloser, tickAlignment: tickAlignment)
                .frame(height: labelsAtBottom ? 104 : 78)
                .padding(.top, labelsAtBottom ? -24 : -8)
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(backgroundColor, in: UnevenRoundedRectangle(
            topLeadingRadius: topCornerRadius,
            bottomLeadingRadius: bottomCornerRadius,
            bottomTrailingRadius: bottomCornerRadius,
            topTrailingRadius: topCornerRadius,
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

    private var weightInput: some View {
        HStack(spacing: 6) {
            Group {
                if isEditing {
                    FitnessRulerNumberField(text: $draft, focus: $inputFocused, unit: .pounds)
                        .frame(width: editingTextWidth + 20, height: 52)
                        .background {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(orange.opacity(0.1))
                                .frame(height: 36)
                        }
                        .frame(height: 44)
                        .accessibilityLabel("Weight in pounds")
                } else {
                    Button {
                        draft = Self.numberString(weight)
                        inputError = nil
                        isEditing = true
                        inputFocused = true
                    } label: {
                        Text(Self.numberString(weight))
                            .foregroundStyle(orange)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                            .background(orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit weight, \(Self.weightString(weight))")
                }
            }
            Text("lb")
                .foregroundStyle(Color(uiColor: .label))
        }
        // Move the complete weight label, including "lb", as one block.
        .modifier(SetRulerValueTransition(unit: .pounds, namespace: valueTransition))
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
            guard let value = Double(draft.replacingOccurrences(of: ",", with: ".")), value.isFinite else {
                inputError = "Enter a number between 0 and 600 lb."
                inputFocused = true
                return false
            }
            weight = min(600, max(0, (value * 100).rounded() / 100))
        }
        isEditing = false
        inputFocused = false
        inputError = nil
        return true
    }

    static func numberString(_ pounds: Double) -> String {
        pounds.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    static func weightString(_ pounds: Double) -> String {
        "\(numberString(pounds)) lb"
    }
}
