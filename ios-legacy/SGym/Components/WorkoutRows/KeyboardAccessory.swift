import SwiftUI

struct KeyboardAccessory: View {
    var focusedKind: WorkoutField.Kind
    var prRepsSuggestion: Int?
    var recentWeightSuggestion: Double?
    var dismiss: () -> Void
    var accept: () -> Void = {}
    var onValueApplied: () -> Void = {}
    @Binding var weight: String
    @Binding var reps: String

    private var actions: [String] {
        switch focusedKind {
        case .weight:
            ["+2.5", "+5", "+10", "+25", "+45"]
        case .reps:
            ["6", "8", "10", "12", "15"]
        case .duration:
            ["+15s", "+30s", "+1:00", "+5:00", "+10:00"]
        case .effort:
            ["20", "40", "60", "80", "100"]
        }
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            GeometryReader { proxy in
                HStack(spacing: 6) {
                    actionButtons
                        .id(focusedKind)
                        .transition(
                            .asymmetric(
                                insertion: .scale(scale: 0.96, anchor: .bottom).combined(with: .opacity),
                                removal: .scale(scale: 1.03, anchor: .top).combined(with: .opacity)
                            )
                        )
                    Spacer(minLength: 42)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .frame(height: 48)
            .zIndex(1)

            dismissButton
                .zIndex(2)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 56)
        .animation(.spring(response: 0.34, dampingFraction: 0.78), value: focusedKind)
    }

    private var actionButtons: some View {
        HStack(spacing: 1) {
            if let recentWeightSuggestion, focusedKind == .weight {
                Button {
                    WorkoutHaptics.mediumImpact()
                    applyRecentWeightSuggestion(recentWeightSuggestion)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                        Text(Self.formatWeight(recentWeightSuggestion))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.blue)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 2)
                    .frame(minWidth: 46, minHeight: 34)
                    .contentShape(.capsule)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .accessibilityLabel("Use recent next weight \(Self.formatWeight(recentWeightSuggestion)) pounds")
            }

            if let prRepsSuggestion, focusedKind == .reps {
                Button {
                    WorkoutHaptics.mediumImpact()
                    applyPRSuggestion(prRepsSuggestion)
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "trophy.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text("\(prRepsSuggestion)")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 2)
                    .frame(minWidth: 36, minHeight: 34)
                    .contentShape(.capsule)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }

            ForEach(actions, id: \.self) { action in
                Button {
                    WorkoutHaptics.lightImpact()
                    apply(action)
                } label: {
                    Text(action)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 2)
                        .frame(minWidth: actionMinWidth(action), minHeight: 34)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func actionMinWidth(_ action: String) -> CGFloat {
        if action == "+2.5" { return 34 }
        if action.contains(":") || action.hasSuffix("s") { return 40 }
        return 27
    }

    private var dismissButton: some View {
        Button {
            WorkoutHaptics.success()
            accept()
            dismiss()
        } label: {
            Image(systemName: "checkmark")
                .font(.system(size: 20, weight: .bold))
                .frame(width: 23, height: 31)
        }
        .buttonStyle(.glassProminent)
        .tint(.yellow)
        .buttonBorderShape(.circle)
        .transition(.asymmetric(insertion: .scale.combined(with: .opacity), removal: .opacity))
    }

    private func apply(_ action: String) {
        switch focusedKind {
        case .weight:
            incrementWeight(by: action)
        case .reps:
            reps = action
        case .duration:
            incrementDuration(by: action)
        case .effort:
            weight = action
        }
        onValueApplied()
    }

    private func incrementDuration(by action: String) {
        let current = Int(reps.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        reps = String(max(0, current + Self.durationIncrement(from: action)))
    }

    private static func durationIncrement(from action: String) -> Int {
        switch action {
        case "+15s": 15
        case "+30s": 30
        case "+1:00": 60
        case "+5:00": 300
        case "+10:00": 600
        default: 0
        }
    }

    private func applyPRSuggestion(_ suggestion: Int) {
        reps = String(suggestion)
        onValueApplied()
    }

    private func applyRecentWeightSuggestion(_ suggestion: Double) {
        weight = Self.formatWeight(suggestion)
        onValueApplied()
    }

    private func incrementWeight(by action: String) {
        let increment = action.replacingOccurrences(of: "+", with: "")
        let current = Double(weight) ?? 0
        let value = Double(increment) ?? 0
        let newValue = current + value

        if newValue.truncatingRemainder(dividingBy: 1) == 0 {
            weight = String(Int(newValue))
        } else {
            weight = String(newValue)
        }
    }

    private static func formatWeight(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.2f", value)
            .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\.$", with: "", options: .regularExpression)
    }
}
