import PostHog
import SwiftUI

private struct WrappingFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        layout(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let result = layout(proposal: proposal, subviews: subviews)

        for (subview, position) in zip(subviews, result.positions) {
            subview.place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                anchor: .topLeading,
                proposal: .unspecified
            )
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maximumWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var occupiedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)

            if x > 0, x + size.width > maximumWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }

            positions.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            occupiedWidth = max(occupiedWidth, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }

        return (
            CGSize(width: proposal.width ?? occupiedWidth, height: y + rowHeight),
            positions
        )
    }
}

/// Interpolate only the presentation height; content and the floating action
/// keep their top and bottom anchors inside the sheet's live bounds.
private struct CreateExerciseSheetHeight: ViewModifier, Animatable {
    var height: CGFloat

    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content.presentationDetents([.height(height)])
    }
}

/// Keep the same text view while interpolating its font metrics between steps.
private struct ExerciseHeadingFont: ViewModifier, Animatable {
    var size: CGFloat

    var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .bold, design: .rounded))
    }
}

private struct ExerciseStepBlur: ViewModifier {
    var radius: CGFloat

    func body(content: Content) -> some View {
        content.blur(radius: radius)
    }
}

private struct ExerciseIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct GentlePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 1.02 : 1)
            .brightness(configuration.isPressed ? 0.04 : 0)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

private struct ExerciseMuscleCategory: Decodable, Identifiable {
    let id: String
    let name: String
    let muscles: [ExerciseMuscle]
}

private struct ExerciseMuscle: Decodable, Identifiable {
    let id: String
    let name: String
}

private struct EstimateMuscleActivationsArgs: Encodable {
    struct Muscle: Encodable {
        let id: String
        let name: String
    }

    let name: String
    let muscles: [Muscle]
}

private struct MuscleActivationEstimateResponse: Decodable {
    struct Activation: Decodable {
        let muscleGroupId: String
        let activationPercent: Int
    }

    let activations: [Activation]
    let diagnostic: String?
}

private struct CreateExerciseArgs: Encodable {
    struct MuscleActivation: Encodable {
        let muscleGroupId: String
        let activationPercent: Int
    }

    let name: String
    let description: String?
    let exerciseType: String
    let muscleActivations: [MuscleActivation]?
    let icon: String?
}

private struct UpdateExerciseArgs: Encodable {
    let preserveIcon: Bool
    let exerciseId: String
    let name: String
    let description: String?
    let exerciseType: String
    let muscleActivations: [CreateExerciseArgs.MuscleActivation]?
    let icon: String?
}

private struct CreatedExerciseResponse: Decodable {
    let id: String

    private enum CodingKeys: String, CodingKey {
        case id = "_id"
    }
}

private enum ExerciseFormStep: Int, CaseIterable, Identifiable {
    case basics
    case type
    case icon
    case muscles

    var id: Int { rawValue }
}

struct CreateExerciseSheet: View {
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @Environment(\.colorScheme) private var colorScheme
    private struct ExerciseType: Identifiable {
        let value: String
        let label: String
        let defaultIcon: String

        var id: String { value }

        var color: UIColor {
            switch value {
            case "dumbbell": .systemRed
            case "barbell": .systemIndigo
            case "machine": .systemOrange
            case "cable": .systemPurple
            case "smith": .systemTeal
            case "calisthenics": .systemBlue
            case "holds": .systemMint
            case "cardio": .systemPink
            default: .systemGreen
            }
        }
    }

    private struct ExerciseIcon: Identifiable {
        let assetName: String
        let label: String

        var id: String { assetName }
    }

    private static let generalIcon = "dumbbell.fill"

    private static let commonExerciseNameTerms = [
        "Abdominal", "Abduction", "Adduction", "Back", "Barbell", "Bench",
        "Bicep", "Bodyweight", "Cable", "Calf", "Chest", "Curl", "Deadlift",
        "Decline", "Dip", "Double-arm", "Dumbbell", "Extension", "Fly", "Front",
        "Glute", "Hamstring", "Hip", "Incline", "Kettlebell", "Lat", "Leg",
        "Lunge", "Machine", "Overhead", "Plank", "Preacher", "Press", "Pulldown",
        "Pull-up", "Push-up", "Raise", "Rear", "Romanian", "Row", "Seated",
        "Shoulder", "Single-arm", "Smith", "Squat", "Standing", "Tricep"
    ]

    private static let exerciseTypes = [
        ExerciseType(value: "dumbbell", label: "Dumbbell", defaultIcon: "dumbbell.fill"),
        ExerciseType(value: "barbell", label: "Barbell", defaultIcon: "ExerciseIcons/barbell"),
        ExerciseType(value: "machine", label: "Machine", defaultIcon: "ExerciseIcons/machine"),
        ExerciseType(value: "cable", label: "Cable", defaultIcon: "ExerciseIcons/cable"),
        ExerciseType(value: "smith", label: "Smith Machine", defaultIcon: "ExerciseIcons/smithmachine"),
        ExerciseType(value: "calisthenics", label: "Calisthenics", defaultIcon: "ExerciseIcons/bodyweight"),
        ExerciseType(value: "holds", label: "Holds", defaultIcon: "ExerciseIcons/stretch"),
        ExerciseType(value: "cardio", label: "Cardio", defaultIcon: "figure.run"),
        ExerciseType(value: "activity", label: "Activity", defaultIcon: "ExerciseIcons/stretch")
    ]

    private static let icons = [
        ExerciseIcon(assetName: "dumbbell.fill", label: "Dumbbell"),
        ExerciseIcon(assetName: "figure.run", label: "Running"),
        ExerciseIcon(assetName: "figure.walk", label: "Walking"),
        ExerciseIcon(assetName: "figure.hiking", label: "Hiking"),
        ExerciseIcon(assetName: "figure.outdoor.cycle", label: "Cycling"),
        ExerciseIcon(assetName: "figure.pool.swim", label: "Swimming"),
        ExerciseIcon(assetName: "figure.basketball", label: "Basketball"),
        ExerciseIcon(assetName: "figure.soccer", label: "Soccer"),
        ExerciseIcon(assetName: "figure.tennis", label: "Tennis"),
        ExerciseIcon(assetName: "figure.volleyball", label: "Volleyball"),
        ExerciseIcon(assetName: "figure.baseball", label: "Baseball"),
        ExerciseIcon(assetName: "figure.golf", label: "Golf"),
        ExerciseIcon(assetName: "figure.boxing", label: "Boxing"),
        ExerciseIcon(assetName: "figure.martial.arts", label: "Martial arts"),
        ExerciseIcon(assetName: "figure.jumprope", label: "Jump rope"),
        ExerciseIcon(assetName: "figure.yoga", label: "Yoga"),
        ExerciseIcon(assetName: "figure.dance", label: "Dance"),
        ExerciseIcon(assetName: "figure.climbing", label: "Climbing"),
        ExerciseIcon(assetName: "ExerciseIcons/absmachine", label: "Abs machine"),
        ExerciseIcon(assetName: "ExerciseIcons/barbell", label: "Barbell"),
        ExerciseIcon(assetName: "ExerciseIcons/barbellrow", label: "Barbell row"),
        ExerciseIcon(assetName: "ExerciseIcons/bench", label: "Bench"),
        ExerciseIcon(assetName: "ExerciseIcons/benchpress", label: "Bench press"),
        ExerciseIcon(assetName: "ExerciseIcons/bodyweight", label: "Bodyweight"),
        ExerciseIcon(assetName: "ExerciseIcons/bouldering", label: "Bouldering"),
        ExerciseIcon(assetName: "ExerciseIcons/calfextensionmachine", label: "Calf extension machine"),
        ExerciseIcon(assetName: "ExerciseIcons/cable", label: "Cable"),
        ExerciseIcon(assetName: "ExerciseIcons/cablelateralraise", label: "Cable lateral raise"),
        ExerciseIcon(assetName: "ExerciseIcons/cablerow", label: "Cable row"),
        ExerciseIcon(assetName: "ExerciseIcons/dipstation", label: "Dip station"),
        ExerciseIcon(assetName: "ExerciseIcons/facepull", label: "Face pull"),
        ExerciseIcon(assetName: "ExerciseIcons/forearmbarbellcurl", label: "Forearm barbell curl"),
        ExerciseIcon(assetName: "ExerciseIcons/glutelift", label: "Glute lift"),
        ExerciseIcon(assetName: "ExerciseIcons/hammercurl", label: "Hammer curl"),
        ExerciseIcon(assetName: "ExerciseIcons/hipabductionadduction", label: "Hip abduction/adduction"),
        ExerciseIcon(assetName: "ExerciseIcons/inclinedumbbellpress", label: "Incline dumbbell press"),
        ExerciseIcon(assetName: "ExerciseIcons/kettlebell", label: "Kettlebell"),
        ExerciseIcon(assetName: "ExerciseIcons/kneelingsinglecablelatpulldown", label: "Kneeling single-cable lat pulldown"),
        ExerciseIcon(assetName: "ExerciseIcons/latpulldown", label: "Lat pulldown"),
        ExerciseIcon(assetName: "ExerciseIcons/lateraldumbbellraise", label: "Lateral dumbbell raise"),
        ExerciseIcon(assetName: "ExerciseIcons/legcurl", label: "Leg curl"),
        ExerciseIcon(assetName: "ExerciseIcons/legextension", label: "Leg extension"),
        ExerciseIcon(assetName: "ExerciseIcons/legpress", label: "Leg press"),
        ExerciseIcon(assetName: "ExerciseIcons/machine", label: "Machine"),
        ExerciseIcon(assetName: "ExerciseIcons/overheadpress", label: "Overhead press"),
        ExerciseIcon(assetName: "ExerciseIcons/pecdeck", label: "Pec deck"),
        ExerciseIcon(assetName: "ExerciseIcons/pullupbar", label: "Pull-up bar"),
        ExerciseIcon(assetName: "ExerciseIcons/seatedoverheadshoulderpress", label: "Seated overhead shoulder press"),
        ExerciseIcon(assetName: "ExerciseIcons/singlearmdumbbellpreachercurl", label: "Single-arm dumbbell preacher curl"),
        ExerciseIcon(assetName: "ExerciseIcons/singlearmmtsrow", label: "Single-arm MTS row"),
        ExerciseIcon(assetName: "ExerciseIcons/smithmachine", label: "Smith machine"),
        ExerciseIcon(assetName: "ExerciseIcons/squat", label: "Squat"),
        ExerciseIcon(assetName: "ExerciseIcons/stretch", label: "Stretch"),
        ExerciseIcon(assetName: "ExerciseIcons/tricepoverheadextension", label: "Tricep overhead extension")
    ]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let authToken: String
    let editingExercise: Exercise?
    let onCreated: (Exercise) -> Void

    @State private var sheetContentHeight: CGFloat = 400
    @State private var viewportHeight: CGFloat = 844
    @State private var viewportBottomInset: CGFloat = 0
    @State private var step: ExerciseFormStep = .basics
    @State private var name = ""
    @State private var description = ""
    @State private var showsDescription = false
    @State private var isChoosingIcon = false
    @FocusState private var isDescriptionFocused: Bool
    @State private var exerciseType = "dumbbell"
    @State private var icon = "dumbbell.fill"
    @State private var hasCustomIcon = false
    @State private var isIconDirty = false
    /// Generated icons seen in this sheet, newest first, so they stay pickable in the grid.
    @State private var generatedIconHistory: [String] = []
    @State private var lastAppliedGeneratedIcon: String?
    @State private var generateIconAfterCreation = false
    @ObservedObject private var iconGeneration = ExerciseIconGeneration.shared
    @State private var muscleCategories: [ExerciseMuscleCategory] = []
    @State private var selectedCategoryIDs = Set<String>()
    @State private var activations: [String: Int] = [:]
    @State private var activeMuscleID: String?
    @State private var isSaving = false
    @State private var isEstimatingMuscles = false
    @State private var activationRevealToken = 0
    @State private var hasAttemptedAutomaticEstimate = false
    @State private var errorTitle: String?
    @State private var errorMessage: String?
    @State private var muscleEstimateError: String?
    @State private var inputShake = false
    @FocusState private var isNameFieldFocused: Bool
    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    private var formAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.3, extraBounce: 0)
    }

    /// Muscle data loads asynchronously, so the muscles step only exists once
    /// categories are available.
    private var steps: [ExerciseFormStep] {
        let allSteps = ExerciseFormStep.allCases.filter { $0 != .icon }
        return muscleCategories.isEmpty ? allSteps.filter { $0 != .muscles } : allSteps
    }

    private var isFinalStep: Bool {
        step == steps.last
    }

    private var headerTitle: String {
        if isChoosingIcon {
            return "Icon"
        }

        return switch step {
        case .basics:
            isEditing ? "Edit Exercise" : "New Exercise"
        case .type:
            "Exercise Type"
        case .icon:
            "Choose Icon"
        case .muscles:
            "Muscle Activation"
        }
    }

    private var actionButtonTitle: String {
        if isChoosingIcon {
            return "Confirm"
        }

        if !isFinalStep {
            return "Continue"
        }

        return isEditing ? "Save Changes" : "Create Exercise"
    }

    private var canProceed: Bool {
        switch step {
        case .basics:
            canSave
        case .type, .icon, .muscles:
            !isSaving
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving
    }

    private var canEstimateMuscles: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !muscleCategories.isEmpty
            && !isEstimatingMuscles
    }

    private var nameCompletionSuggestions: [String] {
        let muscleTerms = muscleCategories.flatMap(\.muscles).flatMap { muscle in
            muscle.name.components(separatedBy: CharacterSet.alphanumerics.inverted)
        }
        let equipmentTerms = (Self.exerciseTypes.map(\.label) + Self.icons.map(\.label)).flatMap {
            $0.components(separatedBy: CharacterSet.alphanumerics.inverted)
        }
        return ExerciseSearchMatcher.suggestedTerms(
            for: name,
            candidates: Self.commonExerciseNameTerms + equipmentTerms + muscleTerms
        )
    }

    init(authToken: String, initialName: String = "", onCreated: @escaping (Exercise) -> Void) {
        self.authToken = authToken
        self.editingExercise = nil
        self.onCreated = onCreated
        _name = State(initialValue: initialName)
    }

    init(exercise: Exercise, authToken: String, onUpdated: @escaping (Exercise) -> Void) {
        self.authToken = authToken
        self.editingExercise = exercise
        self.onCreated = onUpdated
        _name = State(initialValue: exercise.name)
        _exerciseType = State(initialValue: exercise.exerciseType)

        let initialIcon = Self.exerciseTypes
            .first(where: { $0.value == exercise.exerciseType })?
            .defaultIcon ?? Self.generalIcon
        _icon = State(initialValue: exercise.icon ?? initialIcon)
        _hasCustomIcon = State(initialValue: exercise.icon != nil && exercise.icon != initialIcon)
    }

    private var isEditing: Bool {
        editingExercise != nil
    }

    private var isMuscleStep: Bool {
        step == .muscles && !isChoosingIcon
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: isMuscleStep ? 10 : 16) {
                if !isMuscleStep {
                    header
                        .zIndex(1)
                }

                ZStack(alignment: .top) {
                    if isChoosingIcon {
                        iconStep
                            .geometryGroup()
                            .transition(stepTransition)
                    } else {
                        switch step {
                        case .basics:
                            basicsStep
                                .geometryGroup()
                                .transition(stepTransition)
                        case .type:
                            typeStep
                                .geometryGroup()
                                .transition(stepTransition)
                        case .icon:
                            iconStep
                                .geometryGroup()
                                .transition(stepTransition)
                        case .muscles:
                            musclesStep
                                .geometryGroup()
                                .transition(stepTransition)
                        }
                    }
                }
                .geometryGroup()
                .frame(height: isMuscleStep ? muscleStepContentHeight : nil)
                .frame(
                    maxHeight: isMuscleStep
                        ? muscleStepContentHeight
                        : (isChoosingIcon ? iconPickerMaxHeight : stepContentMaxHeight),
                    alignment: .top
                )

                if !isChoosingIcon && !isMuscleStep {
                    // Reserve the button's height and bottom inset so it clears
                    // the last row while remaining anchored to the sheet.
                    Color.clear.frame(height: 90)
                }
            }
            .padding(.bottom, isChoosingIcon || isMuscleStep ? 0 : 24)
            .padding(.horizontal, isMuscleStep ? 12 : 24)
            .padding(.top, isMuscleStep ? 0 : 24)
            .frame(maxWidth: .infinity, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                // Measure the content independently of the animated sheet bounds.
                guard height > 1, abs(sheetContentHeight - height) > 0.5 else { return }
                withAnimation(formAnimation) {
                    sheetContentHeight = height
                }
            }
            .onChange(of: proxy.size.height, initial: true) { _, height in
                guard height > 1 else { return }
                viewportHeight = height
            }
            .onChange(of: proxy.safeAreaInsets.bottom, initial: true) { _, inset in
                viewportBottomInset = inset
            }
        }
        .overlay(alignment: .bottom) {
            primaryActionButton
                .frame(maxWidth: isChoosingIcon ? 180 : .infinity)
                .padding(.horizontal, isChoosingIcon ? 0 : 24)
                .padding(.bottom, 24)
                .opacity(isMuscleStep ? 0 : 1)
                .allowsHitTesting(!isMuscleStep)
                .accessibilityHidden(isMuscleStep)
                .animation(formAnimation, value: isChoosingIcon)
        }
        .modifier(CreateExerciseSheetHeight(height: sheetDetentHeight))
        .presentationContentInteraction(.scrolls)
        .ignoresSafeArea(.container, edges: .bottom)
        .presentationDragIndicator(.hidden)
        .presentationBackground(Color(uiColor: .systemBackground))
        .task {
            guard step == .basics else { return }
            if !isEditing {
                isNameFieldFocused = true
            }
            await loadInitialData()
        }
        .onReceive(iconGeneration.$completed) { completed in
            // Select a new generation once; later picks by the user stick.
            guard let id = editingExercise?.id, let generated = completed[id]?.icon,
                  generated != lastAppliedGeneratedIcon else { return }
            lastAppliedGeneratedIcon = generated
            withAnimation(iconSelectionAnimation) {
                if !generatedIconHistory.contains(generated) { generatedIconHistory.insert(generated, at: 0) }
                icon = generated
            }
            hasCustomIcon = true
        }
        .alert(errorTitle ?? (isEditing ? "Couldn’t Update Exercise" : "Couldn’t Create Exercise"), isPresented: errorBinding) {
            Button("OK", role: .cancel) {
                errorTitle = nil
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "Try again.")
        }
    }

    private var sheetDetentHeight: CGFloat {
        // Keep the detent tied to the presenting window. The live sheet
        // geometry can briefly become zero while the keyboard is changing
        // size, which otherwise creates a self-reinforcing collapsed sheet.
        let window = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?
            .windows.first(where: \.isKeyWindow)
        let bottomInset = window?.safeAreaInsets.bottom ?? viewportBottomInset
        let windowHeight = window?.bounds.height ?? viewportHeight
        let maximumHeight = max(1, windowHeight - 110)
        let measuredHeight = max(1, sheetContentHeight - bottomInset)
        return min(measuredHeight, maximumHeight)
    }

    // Size against the presenting window, not the sheet itself: using the
    // live sheet height here feeds each resize back into a smaller detent.
    private var presentingWindowHeight: CGFloat {
        let window = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?
            .windows.first(where: \.isKeyWindow)
        return window?.bounds.height ?? viewportHeight
    }

    private var stepContentMaxHeight: CGFloat {
        presentingWindowHeight * 0.58
    }

    private var iconPickerMaxHeight: CGFloat {
        presentingWindowHeight * 0.78
    }

    private var muscleStepContentHeight: CGFloat {
        // Keep the map, wrapping chips, and primary action visible while
        // leaving less unused space below the chips. Activation sliders scroll.
        max(1, presentingWindowHeight - 180)
    }

    private var stepTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity
            .combined(with: .modifier(
                active: ExerciseStepBlur(radius: 4),
                identity: ExerciseStepBlur(radius: 0)
            ))
            .combined(with: .offset(y: 6))
    }

    // MARK: - Chrome

    private var header: some View {
        let showsBack = isChoosingIcon || steps.firstIndex(of: step).flatMap({ $0 > 0 }) == true
        let showsIllustration = step == .basics && !isChoosingIcon

        return HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .topLeading) {
                CreateExerciseIllustration()
                    .frame(width: 204, height: 64)
                    .blur(radius: showsIllustration || reduceMotion ? 0 : 8)
                    .opacity(showsIllustration ? 1 : 0)
                    .allowsHitTesting(showsIllustration)
                    .accessibilityHidden(true)

                Button {
                    withAnimation(formAnimation) {
                        if isChoosingIcon {
                            isChoosingIcon = false
                        } else {
                            backtrackStep()
                        }
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)
                        .frame(width: 32, height: 32)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                .opacity(showsBack ? 1 : 0)
                .allowsHitTesting(showsBack)
                .accessibilityHidden(!showsBack)

                ZStack(alignment: .leading) {
                    Text(headerTitle)
                        .id(headerTitle)
                        .transition(
                            reduceMotion ? .opacity : .opacity.combined(with: .modifier(
                                active: ExerciseStepBlur(radius: 4),
                                identity: ExerciseStepBlur(radius: 0)
                            ))
                        )
                }
                    .modifier(ExerciseHeadingFont(size: showsIllustration ? 30 : 22))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: showsIllustration ? 36 : 32, alignment: .leading)
                    .padding(.trailing, showsBack ? 44 : 0)
                    // Resolve text replacement inside one moving geometry group:
                    // both text values travel together instead of fading at their endpoints.
                    .geometryGroup()
                    .offset(x: showsBack ? 44 : 0, y: showsIllustration ? 80 : 0)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: showsIllustration ? 116 : 32, alignment: .top)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(width: 32, height: 32)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .animation(reduceMotion ? nil : formAnimation, value: showsIllustration)
        .animation(reduceMotion ? nil : formAnimation, value: showsBack)
        .animation(reduceMotion ? nil : formAnimation, value: headerTitle)
    }

    private var progressDots: some View {
        HStack(spacing: 6) {
            ForEach(steps) { stepOption in
                Capsule()
                    .fill(stepOption == step ? AppTheme.accent : AppTheme.secondaryText.opacity(0.35))
                    .frame(width: stepOption == step ? 22 : 7, height: 6)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(formAnimation, value: step)
    }

    private var primaryActionButton: some View {
        Button {
            guard !isSaving else { return }

            if isChoosingIcon {
                withAnimation(formAnimation) {
                    isChoosingIcon = false
                }
            } else if step == .basics, !canSave {
                isNameFieldFocused = true
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.06).repeatCount(4, autoreverses: true)) {
                    if !reduceMotion { inputShake.toggle() }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    withAnimation(.easeOut(duration: 0.1)) {
                        inputShake = false
                    }
                }
            } else if isFinalStep {
                Task { await save() }
            } else {
                withAnimation(formAnimation) { advanceStep() }
            }
        } label: {
            GlassEffectContainer(spacing: 0) {
                HStack(spacing: 8) {
                    ZStack {
                        Text(actionButtonTitle)
                            .id(actionButtonTitle)
                            .transition(stepTransition)
                    }
                    .font(.body.weight(.semibold))
                    .animation(formAnimation, value: actionButtonTitle)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, isChoosingIcon ? 12 : 20)
                .foregroundStyle(colorScheme == .light ? .white : .black)
                .contentShape(Capsule())
                .glassEffect(
                    .regular.tint(colorScheme == .light ? .black : .white.opacity(0.96)),
                    in: Capsule()
                )
            }
        }
        .buttonStyle(GentlePressButtonStyle())
        .allowsHitTesting(!(isFinalStep && isSaving))
    }

    // MARK: - Steps

    private var basicsStep: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    TextField("Exercise name", text: $name)
                        .focused($isNameFieldFocused)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .font(.system(size: 18))
                        .accessibilityLabel("Exercise name")
                        .toolbar {
                            ToolbarItemGroup(placement: .keyboard) {
                                ForEach(nameCompletionSuggestions, id: \.self) { suggestion in
                                    Button(suggestion) {
                                        completeName(with: suggestion)
                                    }
                                }

                                Spacer()

                                Button {
                                    isNameFieldFocused = false
                                } label: {
                                    Image(systemName: "keyboard.chevron.compact.down")
                                }
                                .accessibilityLabel("Dismiss keyboard")
                            }
                        }
                    if !name.isEmpty {
                        Button {
                            name = ""
                            isNameFieldFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                                .font(.system(size: 19))
                                .frame(width: 32, height: 32)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear exercise name")
                    }
                }
                .offset(x: inputShake ? 6 : 0)
                .frame(minHeight: 32)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

                if showsDescription || !description.isEmpty {
                    TextField("Add notes like equipment setup or cues", text: $description, axis: .vertical)
                        .focused($isDescriptionFocused)
                        .lineLimit(3...6)
                        .padding(14)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityLabel("Description")
                        .transition(stepTransition)
                } else {
                    Button {
                        withAnimation(formAnimation) { showsDescription = true }
                        isDescriptionFocused = true
                    } label: {
                        Label("Add description", systemImage: "plus.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .transition(stepTransition)
                }

            }

        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
    }

    private var typeStep: some View {
        VStack(spacing: 8) {
            ExerciseTypeWheel(selection: Binding(get: { exerciseType }, set: {
                exerciseType = $0
                if !hasCustomIcon { isIconDirty = true }
            }))
            .frame(height: 204)
            // Let the picker extend past the step's content margins so the
            // native selected-row material reads as a wider, calmer band.
            .padding(.horizontal, -44)
            .onAppear {
                if !Self.exerciseTypes.contains(where: { $0.value == exerciseType }) {
                    exerciseType = "dumbbell"
                }
            }
            .onChange(of: exerciseType) { oldValue, newValue in
                if oldValue != newValue {
                    WorkoutHaptics.selection()
                }
                if !hasCustomIcon {
                    icon = selectedType.defaultIcon
                }
            }

            Divider()

            Button {
                withAnimation(formAnimation) {
                    isChoosingIcon = true
                }
            } label: {
                HStack(spacing: 12) {
                ZStack {
                    if reduceMotion {
                        pickerImage(named: icon, padding: 8)
                            .id(icon)
                            .transition(.opacity)
                    } else {
                        pickerImage(named: icon, padding: 8)
                            .id(icon)
                            .transition(.blurReplace)
                    }
                }
                .frame(width: 44, height: 44)
                .foregroundStyle(.blue)
                .glassEffect(
                    .regular.tint(.blue.opacity(0.12)).interactive(),
                    in: Circle()
                )
                .phaseAnimator([false, true], trigger: icon) { content, isSettled in
                    content.scaleEffect(isSettled ? 0.86 : 0.76)
                } animation: { _ in
                    .easeInOut(duration: 0.2)
                }
                .animation(.easeInOut(duration: 0.2), value: icon)
                .accessibilityHidden(true)

                Text("Icon")
                    .font(.body.weight(.semibold))

                Spacer(minLength: 8)

                Text("Change")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .glassEffect(
                        .regular.tint(.blue.opacity(0.12)).interactive(),
                        in: Capsule()
                    )
                    .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change exercise icon")
            .padding(.vertical, 2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// UIKit exposes row height directly, keeping the wheel and its selection
    /// indicator native while giving every category more breathing room.
    private struct ExerciseTypeWheel: UIViewRepresentable {
        @Binding var selection: String

        func makeCoordinator() -> Coordinator { Coordinator(self) }

        func makeUIView(context: Context) -> UIPickerView {
            let picker = UIPickerView()
            picker.dataSource = context.coordinator
            picker.delegate = context.coordinator
            picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return picker
        }

        func updateUIView(_ picker: UIPickerView, context: Context) {
            context.coordinator.parent = self
            let row = CreateExerciseSheet.exerciseTypes.firstIndex { $0.value == selection } ?? 0
            if picker.selectedRow(inComponent: 0) != row {
                picker.selectRow(row, inComponent: 0, animated: false)
            }
        }

        final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
            var parent: ExerciseTypeWheel

            init(_ parent: ExerciseTypeWheel) { self.parent = parent }

            func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }

            func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
                CreateExerciseSheet.exerciseTypes.count
            }

            func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 52 }

            func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
                parent.selection = CreateExerciseSheet.exerciseTypes[row].value
            }

            func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
                let type = CreateExerciseSheet.exerciseTypes[row]
                let image = type.defaultIcon.hasPrefix("ExerciseIcons/")
                    ? UIImage(named: type.defaultIcon)
                    : UIImage(systemName: type.defaultIcon)
                let iconView = UIImageView(image: image?.withRenderingMode(.alwaysTemplate))
                iconView.tintColor = type.color
                iconView.contentMode = .scaleAspectFit
                iconView.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    iconView.widthAnchor.constraint(equalToConstant: 27),
                    iconView.heightAnchor.constraint(equalToConstant: 27)
                ])

                let label = UILabel()
                label.text = type.label
                label.font = .preferredFont(forTextStyle: .title2)
                label.adjustsFontSizeToFitWidth = true
                label.minimumScaleFactor = 0.75
                label.textColor = .label

                let stack = UIStackView(arrangedSubviews: [iconView, label])
                stack.spacing = 10
                stack.alignment = .center
                stack.translatesAutoresizingMaskIntoConstraints = false
                let container = UIView()
                container.addSubview(stack)
                NSLayoutConstraint.activate([
                    stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                    stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                    stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 8),
                    stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -8)
                ])
                container.isAccessibilityElement = true
                container.accessibilityLabel = type.label
                return container
            }
        }
    }

    private var iconSelectionAnimation: Animation {
        reduceMotion ? .linear(duration: 0.1) : .spring(response: 0.22, dampingFraction: 0.86)
    }

    private var iconStep: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                if let editingExercise {
                    iconGenerationControls(for: editingExercise)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            generateIconAfterCreation.toggle()
                        } label: {
                            iconGenerationLabel(
                                title: generateIconAfterCreation ? "Icon will be generated" : "Generate an icon",
                                systemImage: generateIconAfterCreation ? "checkmark.circle.fill" : "sparkles",
                                isRunning: false
                            ) { iconStyleReferences }
                        }
                        .buttonStyle(.plain)
                        iconGenerationCaption("Made after you save. You can close this sheet.")
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 14) {
                    ForEach(iconOptions) { iconOption in
                        Button {
                            withAnimation(iconSelectionAnimation) {
                                selectIcon(iconOption)
                            }
                        } label: {
                            ZStack {
                                pickerImage(for: iconOption)
                                    .frame(width: 42, height: 42)
                                    .foregroundStyle(icon == iconOption.assetName
                                        ? AppTheme.accent
                                        : AppTheme.secondaryText)
                                    .scaleEffect(icon == iconOption.assetName ? 0.94 : 1)
                                    .animation(iconSelectionAnimation, value: icon)
                            }
                            .frame(maxWidth: .infinity)
                            .aspectRatio(1, contentMode: .fit)
                            .background {
                                if icon == iconOption.assetName {
                                    GeometryReader { proxy in
                                        Capsule()
                                            .fill(Color.clear)
                                            .frame(
                                                width: proxy.size.width + 8,
                                                height: min(54, proxy.size.height + 2)
                                            )
                                            .glassEffect(
                                                .regular.tint(.blue.opacity(0.14)).interactive(),
                                                in: Capsule()
                                            )
                                            .position(
                                                x: proxy.size.width / 2,
                                                y: proxy.size.height / 2
                                            )
                                    }
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ExerciseIconButtonStyle())
                        .zIndex(icon == iconOption.assetName ? 1 : 0)
                        .accessibilityLabel("Use \(iconOption.label) icon")
                        .accessibilityAddTraits(icon == iconOption.assetName ? .isSelected : [])
                    }
                }
            }
            .padding(.top, 12)
            .padding(.bottom, isChoosingIcon ? 100 : 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .onChange(of: icon, initial: true) { _, newIcon in
            // Keep a generated icon in the grid after the user picks a different one.
            if newIcon.hasPrefix("generated:"), !generatedIconHistory.contains(newIcon) {
                generatedIconHistory.insert(newIcon, at: 0)
            }
        }
    }

    private func iconGenerationControls(for exercise: Exercise) -> some View {
        let isRunning = iconGeneration.isRunning(exercise.id)
        let generatedIcon = iconGeneration.completed[exercise.id]?.icon
        let title = isRunning ? "Generating icon…" : generatedIcon != nil ? "Generate again" : "Generate an icon"
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                Task {
                    do { try await iconGeneration.start(exerciseID: exercise.id, authToken: authToken) }
                    catch {
                        errorTitle = "Couldn’t Generate Icon"
                        errorMessage = error.localizedDescription
                    }
                }
            } label: {
                iconGenerationLabel(
                    title: title,
                    systemImage: "sparkles",
                    isRunning: isRunning,
                    progressSince: isRunning ? (iconGeneration.startDate(for: exercise.id) ?? .now) : nil
                ) {
                    if isRunning {
                        iconGenerationTimer(since: iconGeneration.startDate(for: exercise.id))
                    } else if let generatedIcon, let url = ExerciseIconGeneration.imageURL(for: generatedIcon) {
                        GeneratedExerciseIconImage(url: url)
                            .frame(width: 30, height: 30)
                            .foregroundStyle(AppTheme.accent)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                            .accessibilityLabel("Generated icon")
                    } else {
                        iconStyleReferences
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(isRunning)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: "\(isRunning)-\(generatedIcon ?? "")")
            iconGenerationCaption(iconGenerationHint(isRunning: isRunning, hasResult: generatedIcon != nil))
        }
    }

    private func iconGenerationHint(isRunning: Bool, hasResult: Bool) -> String {
        if hasResult && !isRunning { return "New icon applied. Pick another below anytime." }
        let estimate = iconGeneration.averageDuration.map { "Usually takes about \(Self.formatDuration($0)). " } ?? ""
        return isRunning
            ? estimate + "You can close this sheet."
            : estimate + "Applied automatically when ready."
    }

    /// Elapsed time against the average, e.g. "0:12 / ~0:40".
    private func iconGenerationTimer(since start: Date?) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(start ?? context.date))
            HStack(spacing: 0) {
                Text(Self.formatClock(elapsed))
                    .foregroundStyle(AppTheme.accent)
                if let average = iconGeneration.averageDuration {
                    Text(" / ~\(Self.formatClock(average))")
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .font(.subheadline.weight(.medium).monospacedDigit())
        }
    }

    private var iconStyleReferences: some View {
        HStack(spacing: 4) {
            ForEach(["ExerciseIcons/hammercurl", "ExerciseIcons/cablerow", "ExerciseIcons/legextension"], id: \.self) { reference in
                Image(reference)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
            }
        }
        .foregroundStyle(AppTheme.secondaryText.opacity(0.7))
        .accessibilityHidden(true)
    }

    private static func formatClock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return total < 60 ? "\(total) s" : total % 60 == 0 ? "\(total / 60) min" : "\(total / 60) min \(total % 60) s"
    }

    /// Generate button row. The trailing slot shows the style references, the
    /// running timer, or the finished icon.
    private func iconGenerationLabel<Trailing: View>(
        title: String,
        systemImage: String,
        isRunning: Bool,
        progressSince: Date? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 10) {
            if isRunning { ProgressView() } else { Image(systemName: systemImage) }
            Text(title)
                .font(.body.weight(.semibold))
                .lineLimit(1)
            Spacer(minLength: 8)
            trailing()
        }
        .frame(minHeight: 30)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background {
            ZStack(alignment: .leading) {
                AppTheme.accent.opacity(0.12)
                if let progressSince {
                    iconGenerationProgressFill(since: progressSince)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    /// Fills the row left to right over the average generation time. It eases
    /// toward 95% so a slow job never looks finished before it is.
    private func iconGenerationProgressFill(since start: Date) -> some View {
        let expected = iconGeneration.averageDuration ?? Self.defaultIconGenerationEstimate
        return TimelineView(.animation(minimumInterval: 1.0 / 15)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(start))
            let linear = elapsed / expected
            let progress = linear < 0.85 ? linear : 0.95 - 0.1 * exp(-(linear - 0.85) * 3)
            GeometryReader { proxy in
                Rectangle()
                    .fill(AppTheme.accent.opacity(0.18))
                    .frame(width: proxy.size.width * progress)
            }
        }
        .accessibilityHidden(true)
    }

    /// Used until a first generation has been timed on this device.
    private static let defaultIconGenerationEstimate: TimeInterval = 45

    private func iconGenerationCaption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(AppTheme.secondaryText)
            .padding(.horizontal, 4)
    }

    /// Generated icons lead the grid, ahead of the bundled set.
    private var iconOptions: [ExerciseIcon] {
        var generated = generatedIconHistory
        if icon.hasPrefix("generated:"), !generated.contains(icon) { generated.insert(icon, at: 0) }
        return generated.map { ExerciseIcon(assetName: $0, label: "Generated") } + Self.icons
    }

    private func selectIcon(_ option: ExerciseIcon) {
        isIconDirty = true
        guard icon != option.assetName else { return }
        icon = option.assetName
        hasCustomIcon = option.assetName != selectedType.defaultIcon
        WorkoutHaptics.selection()
    }

    private var musclesStep: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                ExerciseActivationMapCard(
                    activations: activationPreview,
                    showsActivationSummary: false,
                    diagramHeight: 320,
                    cardHeight: 326,
                    isLoading: isEstimatingMuscles,
                    revealsOnAppear: true,
                    revealToken: activationRevealToken
                )

                GlassEffectContainer(spacing: 8) {
                    WrappingFlowLayout(spacing: 8) {
                        estimateMusclesButton
                        ForEach(muscleCategories) { category in
                            choiceChip(category.name, isSelected: selectedCategoryIDs.contains(category.id)) {
                                toggle(category)
                            }
                        }
                    }
                }

                ForEach(Array(muscleCategories.filter { selectedCategoryIDs.contains($0.id) }.enumerated()), id: \.element.id) { index, category in
                    if index > 0 {
                        Divider()
                            .padding(.vertical, 4)
                    }
                    muscleActivationControls(for: category)
                }
            }
            .padding(.bottom, 12)
            .padding(.horizontal, 4)
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            header
                .padding(.horizontal, 12)
                .padding(.top, 24)
                .padding(.bottom, 10)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            primaryActionButton
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 24)
        }
        .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .task {
            guard !hasAttemptedAutomaticEstimate,
                  activations.isEmpty else { return }
            hasAttemptedAutomaticEstimate = true
            await estimateMuscleActivations()
        }
    }

    private var estimateMusclesButton: some View {
        Button {
            muscleEstimateError = nil
            Task { await estimateMuscleActivations() }
        } label: {
            Label {
                Text("Estimate")
            } icon: {
                Image(systemName: "sparkles")
                    .symbolEffect(
                        .bounce.up.byLayer,
                        options: .repeat(.periodic(delay: 0.8)),
                        isActive: isEstimatingMuscles
                    )
            }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.blue)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .glassEffect(.regular.tint(.blue.opacity(0.12)).interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabledWithOpacity(!canEstimateMuscles)
    }

    // MARK: - Shared Pieces

    private var selectedType: ExerciseType {
        Self.exerciseTypes.first(where: { $0.value == exerciseType })
            ?? ExerciseType(value: "general", label: "General", defaultIcon: Self.generalIcon)
    }

    private var activationPreview: [ExerciseActivation] {
        muscleCategories
            .filter { selectedCategoryIDs.contains($0.id) }
            .flatMap { category in
                category.muscles.compactMap { muscle in
                    guard let percent = activations[muscle.id], percent > 0 else { return nil }

                    return ExerciseActivation(
                        muscleGroupId: muscle.id,
                        muscleName: muscle.name,
                        categoryId: category.id,
                        categoryName: category.name,
                        activationPercent: Double(percent)
                    )
                }
            }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: {
                if !$0 {
                    errorTitle = nil
                    errorMessage = nil
                }
            }
        )
    }

    private func fieldSection<Content: View>(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(AppTheme.primaryText)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            content()
        }
    }

    private func choiceChip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(isSelected ? .white : AppTheme.primaryText)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .glassEffect(
                    .regular.tint((isSelected ? Color(uiColor: .systemBlue) : AppTheme.controlSurface).opacity(isSelected ? 0.9 : 0.5)).interactive(),
                    in: Capsule()
                )
                .animation(
                    .timingCurve(0.23, 1, 0.32, 1, duration: 0.16),
                    value: isSelected
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// A label adds useful hierarchy only when it groups a meaningful set of
    /// controls. One- and two-muscle categories read more clearly as direct
    /// slider rows, without repeating their only muscle name.
    @ViewBuilder
    private func muscleActivationControls(for category: ExerciseMuscleCategory) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if category.muscles.count > 2 {
                Text(category.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
            }

            ForEach(category.muscles) { muscle in
                muscleActivationSlider(for: muscle)
            }
        }
    }

    private func muscleActivationSlider(for muscle: ExerciseMuscle) -> some View {
        let percent = activations[muscle.id] ?? 80
        let color = activationSliderColor(for: Double(percent))
        let isEditing = activeMuscleID == muscle.id

        return HStack(spacing: 12) {
            Text(muscle.name)
                .font(.subheadline)
                .foregroundStyle(AppTheme.primaryText)
                .frame(width: 92, alignment: .leading)
            Slider(value: activationBinding(for: muscle.id), in: 0...100, step: 5) { editing in
                activeMuscleID = editing ? muscle.id : nil
            }
                .tint(color)
                // The thumb should track the user's finger immediately. Any
                // motion belongs to the feedback around the control, not the
                // value being dragged.
                .transaction { transaction in
                    transaction.animation = nil
                }
            Text("\(activations[muscle.id] ?? 80)%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.black)
                .frame(width: 34, alignment: .trailing)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .scaleEffect(reduceMotion ? 1 : (isEditing ? 1.1 : 1))
                .animation(
                    reduceMotion ? nil : .smooth(duration: 0.16, extraBounce: 0),
                    value: percent
                )
                .animation(
                    reduceMotion ? nil : .smooth(duration: 0.2, extraBounce: 0),
                    value: isEditing
                )
        }
    }

    private func activationSliderColor(for percent: Double) -> Color {
        MuscleActivationPalette.color(for: percent, activityHex: higherActivityHex)
    }

    private func activationBinding(for muscleID: String) -> Binding<Double> {
        Binding(
            get: { Double(activations[muscleID] ?? 80) },
            set: { activations[muscleID] = Int($0.rounded()) }
        )
    }

    @ViewBuilder
    private func pickerImage(for iconOption: ExerciseIcon) -> some View {
        pickerImage(named: iconOption.assetName, padding: 4, symbolSize: 30)
    }

    @ViewBuilder
    private func pickerImage(
        named iconName: String,
        padding: CGFloat = 11,
        symbolSize: CGFloat = 20
    ) -> some View {
        let resolvedIconName = normalizedIconName(iconName)
        if let url = ExerciseIconGeneration.imageURL(for: resolvedIconName) {
            GeneratedExerciseIconImage(url: url, padding: padding)
        } else if resolvedIconName.hasPrefix("ExerciseIcons/") {
            Image(resolvedIconName)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .padding(padding)
        } else {
            Image(systemName: resolvedIconName)
                .font(.system(size: symbolSize))
        }
    }

    private func normalizedIconName(_ iconName: String) -> String {
        iconName == "ExerciseIcons/cardio" ? "figure.run" : iconName
    }

    // MARK: - Navigation

    private func advanceStep() {
        guard let currentIndex = steps.firstIndex(of: step), currentIndex < steps.count - 1 else {
            return
        }

        WorkoutHaptics.lightImpact()
        isNameFieldFocused = false
        isDescriptionFocused = false
        step = steps[currentIndex + 1]
    }

    private func backtrackStep() {
        guard let currentIndex = steps.firstIndex(of: step), currentIndex > 0 else {
            return
        }

        WorkoutHaptics.lightImpact()
        step = steps[currentIndex - 1]
    }

    // MARK: - Data

    private func toggle(_ category: ExerciseMuscleCategory) {
        WorkoutHaptics.selection()
        if selectedCategoryIDs.contains(category.id) {
            selectedCategoryIDs.remove(category.id)
            category.muscles.forEach { activations.removeValue(forKey: $0.id) }
        } else {
            selectedCategoryIDs.insert(category.id)
            category.muscles.forEach { muscle in
                if activations[muscle.id] == nil { activations[muscle.id] = 80 }
            }
        }
    }

    private func completeName(with suggestion: String) {
        let trailingWordRange = name.range(
            of: "[^\\s]+$",
            options: .regularExpression
        )

        if let trailingWordRange {
            name.replaceSubrange(trailingWordRange, with: suggestion)
        } else {
            name += suggestion
        }

        name += " "
    }

    private func loadMuscleCategories() async {
        do {
            muscleCategories = try await client.query(
                path: "exercises:listMuscleGroupsForPicker",
                args: ConvexEmptyArgs(),
                authToken: authToken,
                as: [ExerciseMuscleCategory].self
            )
        } catch {
            // Exercise creation remains useful if optional muscle data is unavailable.
            muscleCategories = []
        }
    }

    private func estimateMuscleActivations() async {
        guard canEstimateMuscles else { return }
        isEstimatingMuscles = true
        defer { isEstimatingMuscles = false }

        let allMuscles = muscleCategories.flatMap(\.muscles)
        do {
            let estimate = try await client.action(
                path: "exerciseEstimation:estimateMuscleActivations",
                args: EstimateMuscleActivationsArgs(
                    name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                    muscles: allMuscles.map { .init(id: $0.id, name: $0.name) }
                ),
                authToken: authToken,
                as: MuscleActivationEstimateResponse.self
            )

            if let diagnostic = estimate.diagnostic {
                muscleEstimateError = diagnostic
                return
            }

            let estimatedActivations = Dictionary(
                uniqueKeysWithValues: estimate.activations.map {
                    ($0.muscleGroupId, $0.activationPercent)
                }
            )
            activations = estimatedActivations
            selectedCategoryIDs = Set(
                muscleCategories.compactMap { category in
                    category.muscles.contains { estimatedActivations[$0.id] != nil } ? category.id : nil
                }
            )
            activationRevealToken += 1
        } catch {
            muscleEstimateError = muscleEstimateErrorMessage(for: error)
        }
    }

    private func muscleEstimateErrorMessage(for error: Error) -> String {
        let message = error.localizedDescription
        if message.localizedCaseInsensitiveContains("server error") {
            return "Convex could not run the estimate. Deploy exerciseEstimation:estimateMuscleActivations, then verify that the \"openrouter\" environment variable is set for this same Convex deployment."
        }
        return message
    }

    private func loadInitialData() async {
        await loadMuscleCategories()
        guard let editingExercise else { return }

        do {
            let overview = try await client.query(
                path: "sessions:getExerciseOverview",
                args: ExerciseProgressArgs(exerciseId: editingExercise.id),
                authToken: authToken,
                as: ExerciseOverviewResponse?.self
            )
            guard let overview else { return }

            name = overview.exercise.name
            description = overview.exercise.description ?? ""
            exerciseType = overview.exercise.exerciseType

            let defaultIcon = Self.exerciseTypes
                .first(where: { $0.value == overview.exercise.exerciseType })?
                .defaultIcon ?? Self.generalIcon
            let persistedIcon = overview.exercise.icon.map(normalizedIconName)
            icon = persistedIcon ?? defaultIcon
            hasCustomIcon = persistedIcon != nil && persistedIcon != defaultIcon
            activations = Dictionary(
                uniqueKeysWithValues: overview.activations.map {
                    ($0.muscleGroupId, Int($0.activationPercent.rounded()))
                }
            )
            selectedCategoryIDs = Set(overview.activations.compactMap(\.categoryId))
        } catch {
            errorMessage = "Could not load all exercise details. Try again."
        }
    }

    private func save() async {
        guard canSave else { return }
        isSaving = true
        defer { isSaving = false }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let muscleActivations = activations.compactMap { id, percent -> CreateExerciseArgs.MuscleActivation? in
            guard percent > 0 else { return nil }
            return CreateExerciseArgs.MuscleActivation(muscleGroupId: id, activationPercent: percent)
        }

        do {
            let savedID: String
            if let editingExercise {
                let updated = try await client.mutation(
                    path: "exercises:updateExercise",
                    args: UpdateExerciseArgs(
                        preserveIcon: !isIconDirty,
                        exerciseId: editingExercise.id,
                        name: trimmedName,
                        description: trimmedDescription.isEmpty ? nil : trimmedDescription,
                        exerciseType: exerciseType,
                        muscleActivations: muscleActivations.isEmpty ? nil : muscleActivations,
                        icon: hasCustomIcon ? icon : nil
                    ),
                    authToken: authToken,
                    as: CreatedExerciseResponse.self
                )
                savedID = updated.id
            } else {
                let created = try await client.mutation(
                    path: "exercises:createExercise",
                    args: CreateExerciseArgs(
                        name: trimmedName,
                        description: trimmedDescription.isEmpty ? nil : trimmedDescription,
                        exerciseType: exerciseType,
                        muscleActivations: muscleActivations.isEmpty ? nil : muscleActivations,
                        icon: hasCustomIcon ? icon : nil
                    ),
                    authToken: authToken,
                    as: CreatedExerciseResponse.self
                )
                savedID = created.id
            }

            let categoryNames = muscleCategories
                .filter { selectedCategoryIDs.contains($0.id) }
                .map(\.name)
            PostHogSDK.shared.capture(
                isEditing ? "exercise_updated" : "exercise_created",
                properties: [
                    "exercise_type": exerciseType,
                    "muscle_activation_count": muscleActivations.count,
                    "has_custom_icon": hasCustomIcon,
                ]
            )
            PostHogExportLogger.info(
                "exercise library save completed",
                attributes: [
                    "operation": isEditing ? "update" : "create",
                    "exercise_type": exerciseType,
                    "muscle_activation_count": muscleActivations.count,
                ]
            )
            if isIconDirty { iconGeneration.clearCompleted(exerciseID: savedID) }
            if !isEditing && generateIconAfterCreation {
                do {
                    try await iconGeneration.start(exerciseID: savedID, authToken: authToken)
                } catch {
                    iconGeneration.showStartError(error.localizedDescription)
                }
            }
            onCreated(
                Exercise(
                    id: savedID,
                    name: trimmedName,
                    exerciseType: exerciseType,
                    isArchived: false,
                    categories: categoryNames,
                    primaryMuscleCategoryName: categoryNames.first,
                    hasMuscleActivations: !muscleActivations.isEmpty,
                    activationCount: Double(muscleActivations.count),
                    lastUsed: nil,
                    icon: hasCustomIcon ? icon : nil
                )
            )
            dismiss()
        } catch {
            errorTitle = isEditing ? "Couldn’t Update Exercise" : "Couldn’t Create Exercise"
            errorMessage = error.localizedDescription
        }
    }
}

/// Separate vector layers let the figures settle just after their pastel containers.
private struct CreateExerciseIllustration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var appeared = false
    @State private var pressedIndex: Int?
    private let introDelay = 0.075

    var body: some View {
        HStack(spacing: -17) {
            ForEach(0..<4) { index in
                ZStack {
                    Color.clear
                        .glassEffect(.regular.tint(containerTint(index).opacity(colorScheme == .dark ? 0.78 : 0.45)),
                                     in: CreateExerciseGlassShape(index: index))
                    Image("CreateExerciseFigure\(index)")
                        .resizable()
                        .scaledToFit()
                        .brightness(colorScheme == .dark ? 0.08 : 0)
                        .scaleEffect(appeared || reduceMotion ? 1 : 0.9)
                        .offset(y: appeared || reduceMotion ? 0 : 5)
                        .animation(entrance(delay: introDelay + Double(index) * 0.05 + 0.05), value: appeared)
                }
                .frame(width: 64, height: 64)
                .scaleEffect(pressedIndex == index && !reduceMotion ? 0.94 : (appeared || reduceMotion ? 1 : 0.92))
                .rotationEffect(.degrees(appeared || reduceMotion ? 0 : (index.isMultiple(of: 2) ? -6 : 6)))
                .offset(y: appeared || reduceMotion ? 0 : 8)
                .opacity(appeared ? 1 : 0)
                .animation(entrance(delay: introDelay + Double(index) * 0.05), value: appeared)
                .animation(.smooth(duration: 0.16), value: pressedIndex)
                .zIndex(Double(4 - index))
                .contentShape(CreateExerciseGlassShape(index: index))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in pressedIndex = index }
                        .onEnded { _ in pressedIndex = nil }
                )
            }
        }
        .accessibilityHidden(true)
        .onAppear { appeared = true }
    }

    private func containerTint(_ index: Int) -> Color {
        if colorScheme == .dark {
            return switch index {
            case 0: Color(red: 112 / 255, green: 88 / 255, blue: 28 / 255)
            case 1: Color(red: 42 / 255, green: 100 / 255, blue: 139 / 255)
            case 2: Color(red: 42 / 255, green: 112 / 255, blue: 72 / 255)
            default: Color(red: 122 / 255, green: 67 / 255, blue: 76 / 255)
            }
        }

        return switch index {
        case 0: Color(red: 254 / 255, green: 242 / 255, blue: 197 / 255)
        case 1: Color(red: 212 / 255, green: 238 / 255, blue: 252 / 255)
        case 2: Color(red: 208 / 255, green: 250 / 255, blue: 222 / 255)
        default: Color(red: 253 / 255, green: 215 / 255, blue: 217 / 255)
        }
    }

    private func entrance(delay: Double) -> Animation {
        reduceMotion
            ? .easeOut(duration: 0.2)
            : .spring(duration: 0.5, bounce: 0.2).delay(delay)
    }
}

/// Matches the silhouettes of the SVG containers so glass follows each outline.
private struct CreateExerciseGlassShape: Shape {
    let index: Int

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch index {
        case 0:
            path = Path(roundedRect: CGRect(x: 4.4, y: 5, width: 179.7, height: 179.7),
                        cornerRadius: 53.2)
        case 1:
            path = Path(ellipseIn: CGRect(x: 4.5, y: 5, width: 180.9, height: 180.9))
        case 2:
            path.move(to: CGPoint(x: 94.8, y: 185.6))
            path.addCurve(to: CGPoint(x: 131.6, y: 165.8), control1: CGPoint(x: 109.6, y: 185.6), control2: CGPoint(x: 123.4, y: 178.2))
            path.addLine(to: CGPoint(x: 176.4, y: 98.2))
            path.addCurve(to: CGPoint(x: 126.1, y: 4.4), control1: CGPoint(x: 203, y: 58), control2: CGPoint(x: 174.3, y: 4.4))
            path.addLine(to: CGPoint(x: 63.6, y: 4.4))
            path.addCurve(to: CGPoint(x: 13.2, y: 98.2), control1: CGPoint(x: 15.4, y: 4.4), control2: CGPoint(x: -13.4, y: 58))
            path.addLine(to: CGPoint(x: 58.1, y: 165.8))
            path.addCurve(to: CGPoint(x: 94.8, y: 185.6), control1: CGPoint(x: 66.3, y: 178.2), control2: CGPoint(x: 80, y: 185.6))
            path.closeSubpath()
        default:
            path.move(to: CGPoint(x: 70, y: 18))
            path.addCurve(to: CGPoint(x: 122.3, y: 18), control1: CGPoint(x: 85.6, y: 6.6), control2: CGPoint(x: 106.7, y: 6.6))
            path.addLine(to: CGPoint(x: 168.2, y: 51.4))
            path.addCurve(to: CGPoint(x: 184.2, y: 101.1), control1: CGPoint(x: 183.8, y: 62.7), control2: CGPoint(x: 190.2, y: 82.8))
            path.addLine(to: CGPoint(x: 166.9, y: 155))
            path.addCurve(to: CGPoint(x: 124.6, y: 185.7), control1: CGPoint(x: 160.9, y: 173.3), control2: CGPoint(x: 143.9, y: 185.7))
            path.addLine(to: CGPoint(x: 67.9, y: 185.7))
            path.addCurve(to: CGPoint(x: 25.7, y: 155), control1: CGPoint(x: 48.6, y: 185.7), control2: CGPoint(x: 31.7, y: 173.3))
            path.addLine(to: CGPoint(x: 8.2, y: 101))
            path.addCurve(to: CGPoint(x: 24.3, y: 51.4), control1: CGPoint(x: 2.2, y: 82.8), control2: CGPoint(x: 8.8, y: 62.7))
            path.closeSubpath()
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 191, y: rect.height / 191))
            .applying(CGAffineTransform(translationX: rect.minX, y: rect.minY))
    }
}
