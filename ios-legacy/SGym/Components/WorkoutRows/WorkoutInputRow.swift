import SwiftUI

struct WorkoutInputRow: View {
    @Binding var set: WorkoutSet
    @Binding var focusedWorkoutField: WorkoutField?
    var style: Style = .normal
    var duplicate: () -> Void
    var delete: () -> Void
    var accept: () -> Void = {}
    var dismiss: () -> Void = {}
    var prRepsSuggestion: Int?
    var recentWeightSuggestion: Double?
    var showsTrophy: Bool = false
    var isCollapsingBeforeAccept = false
    var canDeleteGhostRow = false

    enum Style {
        case normal
        case suggested
    }

    var body: some View {
        GeometryReader { outer in
            let sideOpacity = set.isGhostDraft ? 0.18 : 1.0
            let inputOpacity = set.isGhostDraft ? 0.62 : 1.0
            let isSuggested = style == .suggested
            let sideSpacing: CGFloat = 4
            let inputSpacing: CGFloat = 6
            let totalFixed: CGFloat = 48 * 3 + sideSpacing * 3 + (inputSpacing - sideSpacing)
            let remaining = outer.size.width - totalFixed
            let comfortable = remaining > 120
            let horizontalPad: CGFloat = comfortable ? 16 : max(4, remaining * 0.05)

            let weightFocused = Binding<Bool>(
                get: { focusedWorkoutField == WorkoutField(rowID: set.id, kind: .weight) },
                set: { isFocused in
                    if isFocused {
                        focusedWorkoutField = WorkoutField(rowID: set.id, kind: .weight)
                    } else if focusedWorkoutField == WorkoutField(rowID: set.id, kind: .weight) {
                        focusedWorkoutField = nil
                    }
                }
            )

            let repsFocused = Binding<Bool>(
                get: { focusedWorkoutField == WorkoutField(rowID: set.id, kind: .reps) },
                set: { isFocused in
                    if isFocused {
                        focusedWorkoutField = WorkoutField(rowID: set.id, kind: .reps)
                    } else if focusedWorkoutField == WorkoutField(rowID: set.id, kind: .reps) {
                        focusedWorkoutField = nil
                    }
                }
            )

            let inputVisibility = inputOpacity

            HStack(spacing: sideSpacing) {
                ZStack {
                    CrossfadingSideIconButton(
                        suggestedSystemName: "sparkles",
                        normalSystemName: "square.filled.on.square",
                        suggestedStyle: IconButtonStyle(fill: Color.accentColor, foreground: .white, fillSize: 34),
                        normalStyle: IconButtonStyle(),
                        suggestedFontSize: 15,
                        normalFontSize: 17,
                        suggestedWeight: .semibold,
                        normalWeight: .semibold,
                        suggestedIconSize: 26,
                        normalIconSize: 36,
                        isSuggested: isSuggested,
                        isCrossfadingOut: isCollapsingBeforeAccept,
                        sideOpacity: sideOpacity,
                        isDisabled: set.isGhostDraft || isCollapsingBeforeAccept
                    ) {
                        if isSuggested {
                            accept()
                        } else if !set.isGhostDraft {
                            duplicate()
                        }
                    }

                }

                HStack(spacing: inputSpacing) {
                    AdaptiveInputField(
                        text: $set.weight,
                        unit: "lbs",
                        shortUnit: "lb",
                        keyboard: .decimalPad,
                        isFocused: weightFocused,
                        horizontalPad: horizontalPad,
                        fieldKind: .weight,
                        prRepsSuggestion: nil,
                        recentWeightSuggestion: recentWeightSuggestion,
                        accessoryWeight: $set.weight,
                        accessoryReps: $set.reps,
                        onAccessoryDismiss: { focusedWorkoutField = nil },
                        onAccessoryAccept: accept,
                        animatesAccessoryValues: true
                    )
                    .opacity(inputVisibility)
                    .suggestedInputBorder(isSuggested: isSuggested, isDismissing: isCollapsingBeforeAccept)
                    .overlay(alignment: .topLeading) {
                        if showsTrophy {
                            Image(systemName: "trophy.fill")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.orange)
                                .rotationEffect(.degrees(-12))
                                .offset(x: -1, y: -6)
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                                .allowsHitTesting(false)
                                .zIndex(2)
                        }
                    }
                    .zIndex(showsTrophy ? 1 : 0)

                    AdaptiveInputField(
                        text: $set.reps,
                        unit: "reps",
                        shortUnit: "r",
                        keyboard: .numberPad,
                        isFocused: repsFocused,
                        horizontalPad: horizontalPad,
                        fieldKind: .reps,
                        prRepsSuggestion: prRepsSuggestion,
                        recentWeightSuggestion: nil,
                        accessoryWeight: $set.weight,
                        accessoryReps: $set.reps,
                        onAccessoryDismiss: { focusedWorkoutField = nil },
                        onAccessoryAccept: accept,
                        animatesAccessoryValues: true
                    )
                    .opacity(inputVisibility)
                    .suggestedInputBorder(isSuggested: isSuggested, isDismissing: isCollapsingBeforeAccept)
                }

                CrossfadingSideIconButton(
                    suggestedSystemName: "checkmark",
                    normalSystemName: "message.fill",
                    suggestedStyle: IconButtonStyle(),
                    normalStyle: IconButtonStyle(),
                    suggestedFontSize: 21,
                    normalFontSize: 17,
                    suggestedWeight: .semibold,
                    normalWeight: .regular,
                    suggestedIconSize: 36,
                    normalIconSize: 36,
                    isSuggested: isSuggested,
                    isCrossfadingOut: isCollapsingBeforeAccept,
                    sideOpacity: sideOpacity,
                    isDisabled: set.isGhostDraft || isCollapsingBeforeAccept
                ) {
                    if isSuggested {
                        accept()
                    } else if !set.isGhostDraft {
                        WorkoutHaptics.selection()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            set.isCommentVisible.toggle()
                        }
                    }
                }

                CrossfadingSideIconButton(
                    suggestedSystemName: "xmark",
                    normalSystemName: "delete.left.fill",
                    suggestedStyle: IconButtonStyle(),
                    normalStyle: IconButtonStyle(),
                    suggestedFontSize: 21,
                    normalFontSize: 17,
                    suggestedWeight: .semibold,
                    normalWeight: .regular,
                    suggestedIconSize: 36,
                    normalIconSize: 36,
                    isSuggested: isSuggested,
                    isCrossfadingOut: isCollapsingBeforeAccept,
                    sideOpacity: sideOpacity,
                    isDisabled: (set.isGhostDraft && !canDeleteGhostRow) || isCollapsingBeforeAccept
                ) {
                    if isSuggested {
                        dismiss()
                    } else if !set.isGhostDraft || canDeleteGhostRow {
                        delete()
                    }
                }
            }
            .padding(.horizontal, 8)
            .frame(width: outer.size.width, height: 48)
            .animation(.spring(response: 0.42, dampingFraction: 0.88), value: set.isGhostDraft)
            .animation(.spring(response: 0.34, dampingFraction: 0.78), value: showsTrophy)
        }
    }
}
