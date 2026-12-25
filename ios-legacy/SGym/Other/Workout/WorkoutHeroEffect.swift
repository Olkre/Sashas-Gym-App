import SwiftUI
import UIKit

enum GymHaptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func lightImpact() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func mediumImpact() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

struct WorkoutHeroEffectConfig {
    var expandedExerciseID: WorkoutExercise.ID?

    var spacing: CGFloat = 10
    var destinationCornerRadius: CGFloat = 38

    var isExpanded: Bool {
        expandedExerciseID != nil
    }
}

struct WorkoutHeroSourceList<Content: View>: View {
    @Binding var config: WorkoutHeroEffectConfig
    let namespace: Namespace.ID
    let workoutExercises: [WorkoutExercise]
    var cardHeight: CGFloat = 72
    var spacing: CGFloat? = nil
    @ViewBuilder let content: (WorkoutExercise) -> Content

    var body: some View {
        VStack(spacing: spacing ?? config.spacing) {
            ForEach(workoutExercises) { workoutExercise in
                ZStack {
                    if !config.isExpanded {
                        content(workoutExercise)
                            .background {
                                Rectangle()
                                    .foregroundStyle(.clear)
                                    .matchedGeometryEffect(
                                        id: workoutExercise.heroCardID,
                                        in: namespace
                                    )
                            }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: cardHeight)
                .contentShape(.rect)
            }
        }
        .allowsHitTesting(!config.isExpanded)
    }
}

struct WorkoutHeroDetailCarousel<Content: View>: View {
    @Binding var config: WorkoutHeroEffectConfig
    let namespace: Namespace.ID
    let workoutExercises: [WorkoutExercise]
    @ViewBuilder let content: (WorkoutExercise, CGFloat) -> Content

    @State private var activeIndex = 0
    @State private var isTrackingDismissDrag = false
    @State private var isHorizontalPagingLocked = false
    @State private var dismissScale: CGFloat = 1
    @State private var dismissProgress: CGFloat = 0

    @Environment(\.colorScheme) private var colorScheme

    private let dismissScaleDistance: CGFloat = 460
    private let cardHorizontalPadding: CGFloat = 12
    private let cardTopClearance: CGFloat = 8
    private let cardBottomPadding: CGFloat = 8
    private let carouselSpacing: CGFloat = 6
    private let dismissAnimation: Animation = .smooth(duration: 0.3, extraBounce: 0)

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size

            if let expandedExerciseID = config.expandedExerciseID,
               let sourceIndex = workoutExercises.firstIndex(where: { $0.id == expandedExerciseID }) {
                let dragProgress = min(max(dismissProgress, 0), 1)
                let cardTopPadding = proxy.safeAreaInsets.top + cardTopClearance
                let cardWidth = max(size.width - (cardHorizontalPadding * 2), 1)
                let carouselHeight = max(size.height - cardTopPadding - cardBottomPadding, 1)

                VStack(spacing: 0) {
                    ScrollView(.horizontal) {
                        HStack(spacing: carouselSpacing) {
                            ForEach(workoutExercises) { workoutExercise in
                                Rectangle()
                                    .foregroundStyle(.clear)
                                    .overlay {
                                        GeometryReader { innerProxy in
                                            let innerSize = innerProxy.size
                                            let progress = max(min(innerSize.width / cardWidth, 1), 0)

                                            content(workoutExercise, progress)
                                                .frame(width: cardWidth, height: carouselHeight)
                                                .frame(
                                                    width: innerSize.width,
                                                    height: innerSize.height,
                                                    alignment: .top
                                                )
                                                .background(WorkoutHeroColors.cardBackground)
                                                .clipShape(.rect(
                                                    cornerRadius: config.destinationCornerRadius,
                                                    style: .continuous
                                                ))
                                        }
                                    }
                                    .matchedGeometryEffect(
                                        id: workoutExercise.heroCardID,
                                        in: namespace
                                    )
                                    .frame(width: cardWidth, height: carouselHeight)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
                    .defaultScrollAnchor(initialAnchor(for: sourceIndex), for: .initialOffset)
                    .scrollClipDisabled()
                    .scrollIndicators(.hidden)
                    .scrollDisabled(isHorizontalPagingLocked)
                    .onScrollGeometryChange(for: Int.self) { geometry in
                        guard cardWidth > 0 else { return activeIndex }

                        let offset = geometry.contentOffset.x + geometry.contentInsets.leading
                        let rawIndex = Int((offset / cardWidth).rounded())

                        return min(max(rawIndex, 0), max(workoutExercises.count - 1, 0))
                    } action: { _, newValue in
                        guard !isHorizontalPagingLocked else {
                            return
                        }

                        activeIndex = newValue

                        guard workoutExercises.indices.contains(newValue) else {
                            return
                        }

                        config.expandedExerciseID = workoutExercises[newValue].id
                    }
                }
                .overlay(alignment: .bottom) {
                    if workoutExercises.count > 1 {
                        WorkoutHeroPageDotsIndicator(
                            count: workoutExercises.count,
                            activeIndex: activeIndex
                        )
                        .padding(.bottom, -20)
                        .opacity(Double(max(CGFloat(0), CGFloat(1) - (dragProgress * 1.4))))
                    }
                }
                .padding(.horizontal, cardHorizontalPadding)
                .padding(.top, cardTopPadding)
                .padding(.bottom, cardBottomPadding)
                .frame(width: size.width, height: size.height, alignment: .top)
                .scaleEffect(dismissScale, anchor: .bottom)
                .gesture(
                    WorkoutDismissPanGesture { gesture in
                        handleDismissPan(gesture)
                    }
                )
                .transaction { transaction in
                    if isTrackingDismissDrag {
                        transaction.animation = nil
                    }
                }
                .onAppear {
                    activeIndex = sourceIndex
                }
                .onDisappear {
                    isTrackingDismissDrag = false
                    isHorizontalPagingLocked = false
                    dismissScale = 1
                    dismissProgress = 0
                    config = .init()
                }
            }
        }
        .background {
            if config.isExpanded {
                ZStack {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .opacity(1)

                    Rectangle()
                        .fill(.black.opacity(colorScheme == .dark ? 0.65 : 0.38))
                }
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(config.isExpanded)
    }

    private func initialAnchor(for sourceIndex: Int) -> UnitPoint {
        guard workoutExercises.count > 1 else {
            return .center
        }

        return UnitPoint(
            x: CGFloat(sourceIndex) / CGFloat(workoutExercises.count - 1),
            y: 0.5
        )
    }

    private func handleDismissPan(_ gesture: UIPanGestureRecognizer) {
        let state = gesture.state
        let translationY = gesture.translation(in: gesture.view).y

        if state == .began || state == .changed {
            isTrackingDismissDrag = true
            isHorizontalPagingLocked = true

            let progress = max(min(translationY / dismissScaleDistance, 1), 0)
            dismissProgress = progress
            dismissScale = 1 - (progress * 0.2)
        } else {
            isTrackingDismissDrag = false
            isHorizontalPagingLocked = false

            if dismissScale < 0.9 {
                completeDismiss()
            } else {
                resetDismissDrag()
            }
        }
    }

    private func resetDismissDrag() {
        withAnimation(dismissAnimation) {
            dismissScale = 1
            dismissProgress = 0
        }
    }

    private func completeDismiss() {
        guard config.isExpanded else {
            return
        }

        withAnimation(dismissAnimation) {
            dismissScale = 1
            dismissProgress = 0
            config.expandedExerciseID = nil
        }
    }
}

private struct WorkoutDismissPanGesture: UIGestureRecognizerRepresentable {
    var handle: (UIPanGestureRecognizer) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let gesture = UIPanGestureRecognizer()
        gesture.delegate = context.coordinator
        return gesture
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {}

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        handle(recognizer)
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if let scrollView = otherGestureRecognizer.view as? UIScrollView {
                return scrollView.contentOffset.y.rounded() <= 1
            }

            return false
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let panGesture = gestureRecognizer as? UIPanGestureRecognizer else {
                return false
            }

            let velocity = panGesture.velocity(in: panGesture.view)
            guard velocity.y > abs(velocity.x) else {
                return false
            }

            if let scrollView = scrollViewUnderTouch(for: panGesture),
               scrollView.contentOffset.y.rounded() > 1 {
                return false
            }

            return true
        }

        private func scrollViewUnderTouch(for gesture: UIPanGestureRecognizer) -> UIScrollView? {
            guard let rootView = gesture.view else {
                return nil
            }

            let location = gesture.location(in: rootView)
            var touchedView = rootView.hitTest(location, with: nil)

            while let view = touchedView {
                if let scrollView = view as? UIScrollView {
                    return scrollView
                }

                touchedView = view.superview
            }

            return nil
        }
    }
}

struct WorkoutExercisePreviewCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let workoutExercise: WorkoutExercise
    let namespace: Namespace.ID
    var isFirst: Bool = false
    var isLast: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            icon

            VStack(alignment: .leading, spacing: 4) {
                Text(workoutExercise.exercise.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)

                setSummary
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)

            Image(systemName: "arrow.right")
                .font(.system(size: 13.7, weight: .medium))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 37, height: 26.55)
                .background(AppTheme.accentBackground, in: .rect(cornerRadius: 13.277))
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 67, alignment: .leading)
        .background(AppTheme.surface, in: cardShape)
    }

    private var cardShape: UnevenRoundedRectangle {
        let baseRadius: CGFloat = 13.277
        let outerRadius: CGFloat = 21

        return UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? outerRadius : baseRadius,
            bottomLeadingRadius: isLast ? outerRadius : baseRadius,
            bottomTrailingRadius: isLast ? outerRadius : baseRadius,
            topTrailingRadius: isFirst ? outerRadius : baseRadius
        )
    }

    private var icon: some View {
        SessionExerciseIcon(exercise: workoutExercise.exercise, size: 42)
            .foregroundStyle(Color(red: 0.039, green: 0.588, blue: 0.039))
            .frame(width: 42, height: 42)
            .modifier(
                PassiveLiquidGlassCircleStyle(
                    colorScheme: colorScheme,
                    tint: Color(red: 0.039, green: 0.588, blue: 0.039)
                )
            )
            .matchedGeometryEffect(id: workoutExercise.heroIconID, in: namespace)
    }

    private var setSummary: some View {
        HStack(spacing: 8) {
            if workoutExercise.meaningfulSets.isEmpty {
                Text("No sets yet")
                    .font(.system(size: 13.7, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText.opacity(0.58))
            } else {
                ForEach(Array(workoutExercise.meaningfulSets.enumerated()), id: \.element.id) { index, set in
                    HStack(spacing: 0) {
                        Text(set.reps.isEmpty ? "0" : set.reps)
                            .font(.system(size: 13.7, weight: .medium))
                            .foregroundStyle(AppTheme.primaryText)

                        Text("@")
                            .font(.system(size: 13.7, weight: .regular))
                            .foregroundStyle(AppTheme.secondaryText)

                        Text(set.weight.isEmpty ? "0" : set.weight)
                            .font(.system(size: 13.7, weight: .medium))
                            .foregroundStyle(AppTheme.primaryText)

                        Text(index == workoutExercise.meaningfulSets.indices.last ? "lbs" : "lbs,")
                            .font(.system(size: 13.7, weight: .regular))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
            }

        }
    }
}

struct WorkoutExercisePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.smooth(duration: 0.12, extraBounce: 0), value: configuration.isPressed)
    }
}

struct WorkoutExerciseHeroDetailView: View {
    @Environment(\.colorScheme) private var colorScheme

    @Binding var config: WorkoutHeroEffectConfig
    let workoutExercise: WorkoutExercise
    let progress: CGFloat
    let namespace: Namespace.ID
    var authToken: String?
    var isReadOnly = false
    var breakDurationSeconds: TimeInterval = 180
    var breakEndDate: Date?
    var updateBreakEndDate: ((Date?) -> Void)?
    let addSet: () -> Void
    let removeExercise: () -> Void
    let removeSet: (WorkoutSet.ID) -> Void
    let duplicateSet: (WorkoutSet.ID) -> Void
    let updateSet: (WorkoutSet.ID, String, String) -> Void

    @State private var contentHeight: CGFloat = 0

    var body: some View {
        GeometryReader { _ in
            ScrollView(.vertical) {
                measuredDetailContent
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .overlay(alignment: .topTrailing) {
                closeButton
            }
        }
    }

    private var measuredDetailContent: some View {
        detailContent
            .workoutHeroReadHeight { contentHeight = $0 }
    }

    private var detailContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(workoutExercise.exercise.name)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .lineLimit(2)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity, alignment: .leading)
                .compositingGroup()
                .blur(radius: blur)
                .opacity(opacity)

            HeroWorkoutSetEditorSection(
                workoutExercise: workoutExercise,
                isReadOnly: isReadOnly,
                authToken: authToken,
                addSet: addSet,
                removeExercise: removeWorkoutExercise,
                removeSet: removeSet,
                duplicateSet: duplicateSet,
                updateSet: updateSet,
                startBreakTimer: startBreakTimer
            )
            .padding(.horizontal, -9)
            .compositingGroup()
            .blur(radius: blur)
            .opacity(opacity)

            PreviousRecordsSection(
                exerciseID: workoutExercise.exercise.id,
                authToken: authToken,
                currentSessionSets: isReadOnly ? [] : workoutExercise.sets,
                metricStyle: ProgressChartMetricStyle(exercise: workoutExercise.exercise),
                canMountProgressChart: progress >= 0.98
            )
                // Keep the chart entrance independent of this section's other effects.
                .opacity(opacity)
        }
        .padding(.horizontal, 18)
        .padding(.top, 104)
        .padding(.bottom, 42)
        .overlay(alignment: .topLeading) {
            HStack(spacing: 12) {
                heroIcon

                if !isReadOnly, updateBreakEndDate != nil {
                    HeroBreakTimerButton(
                        breakDurationSeconds: breakDurationSeconds,
                        breakEndDate: breakEndDate,
                        updateBreakEndDate: updateBreakEndDate
                    )
                    .compositingGroup()
                    .blur(radius: blur)
                    .opacity(opacity)
                }
            }
            .padding(.top, 18)
            .padding(.leading, 18)
        }
    }

    private var heroIcon: some View {
        SessionExerciseIcon(exercise: workoutExercise.exercise, size: 64)
            .foregroundStyle(workoutExercise.exercise.workoutTint)
            .frame(width: 64, height: 64)
            .modifier(
                PassiveLiquidGlassCircleStyle(
                    colorScheme: colorScheme,
                    tint: workoutExercise.exercise.workoutTint
                )
            )
            .matchedGeometryEffect(id: workoutExercise.heroIconID, in: namespace)
    }

    private var closeButton: some View {
        Button {
            withAnimation(.interpolatingSpring(duration: 0.3)) {
                config.expandedExerciseID = nil
            }
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(Color.primary.secondary)
                .padding(15)
                .contentShape(.rect)
        }
        .opacity(opacity)
        .accessibilityLabel("Close exercise detail")
    }

    private var opacity: CGFloat {
        progress > 0.7 ? min((progress - 0.7) * 3.4, 1) : 0
    }

    private var blur: CGFloat {
        (1 - progress) * 6
    }

    private func removeWorkoutExercise() {
        withAnimation(.interpolatingSpring(duration: 0.3)) {
            config.expandedExerciseID = nil
        }
        removeExercise()
    }

    private func startBreakTimer() {
        updateBreakEndDate?(Date().addingTimeInterval(breakDurationSeconds))
    }
}

/// Which field to auto-focus when a ghost row pill is tapped.
private enum GhostFocusTarget: Equatable { case weight, reps }

private struct HeroWorkoutSetEditorSection: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let workoutExercise: WorkoutExercise
    let isReadOnly: Bool
    let authToken: String?
    let addSet: () -> Void
    let removeExercise: () -> Void
    let removeSet: (WorkoutSet.ID) -> Void
    let duplicateSet: (WorkoutSet.ID) -> Void
    let updateSet: (WorkoutSet.ID, String, String) -> Void
    let startBreakTimer: () -> Void

    /// Field to focus in the set that will be appended by `addSet()`.
    @State private var pendingFocus: GhostFocusTarget? = nil
    @State private var suggestedWarmup: SuggestedWarmupSet?
    @State private var personalRecordBenchmark: PersonalRecordBenchmark?
    @State private var historicalSets: [HistoricalSet] = []
    @State private var focusedWorkoutField: WorkoutField?
    @State private var duplicateBurst: DuplicateBurst?
    @State private var duplicateRippleBurst: DuplicateRippleBurst?
    @State private var dissolveBurst: DissolveBurst?
    @State private var suggestionBurst: SuggestionBurst?
    @State private var isSuggestionAcceptCollapsing = false
    @State private var acceptedRowIDs: Set<WorkoutSet.ID> = []
    @State private var celebratedPRSignatures: Set<LiftPerformance> = []
    @State private var pendingPRRowIDs: Set<WorkoutSet.ID> = []
    @State private var showPRToast = false
    @State private var prToast = Toast.personalRecord(
        weight: "0",
        reps: "0",
        previousWeight: 0,
        previousReps: 0,
        previousAchievedAt: .now
    )
    @State private var isSuggestionDismissed = false

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    /// Show the ghost row only once the last real set has at least one non-zero property.
    private var lastSetHasValue: Bool {
        guard let last = workoutExercise.sets.last else { return false }
        if workoutExercise.exercise.usesTimedMetrics {
            return last.hasMeaningfulTimedMetrics
        }
        let hasWeight = (Double(last.weight) ?? 0) > 0
        let hasReps   = (Double(last.reps)   ?? 0) > 0
        return hasWeight || hasReps
    }

    private var shouldShowGhostRow: Bool {
        if workoutExercise.exercise.exerciseType == "activity" {
            return displayedSets.isEmpty
        }
        return workoutExercise.sets.isEmpty || lastSetHasValue
    }

    private var displayedSets: [WorkoutSet] {
        guard workoutExercise.exercise.exerciseType == "activity" else {
            return workoutExercise.sets
        }
        return workoutExercise.sets.filter { !$0.isGhostDraft }
    }

    private var suggestedWarmupTargetSetID: WorkoutSet.ID? {
        guard shouldShowSuggestion else { return nil }
        return workoutExercise.sets.first(where: { !$0.hasMeaningfulStrengthMetrics })?.id ?? workoutExercise.sets.first?.id
    }

    private var isSuggestionVisible: Bool {
        suggestedWarmup != nil && shouldShowSuggestion
    }

    var body: some View {
        VStack(spacing: 8) {
            suggestedWarmupRow

            ForEach(Array(displayedSets.enumerated()), id: \.element.id) { index, set in
                workoutSetRow(index: index, set: set, isLastRow: index == displayedSets.count - 1)
            }

            ghostRow
        }
        .padding(.vertical, 11)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(WorkoutHeroColors.groupBackground)
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: workoutExercise.sets.map(\.id))
        .animation(
            reduceMotion
                ? .easeOut(duration: 0.2)
                : .timingCurve(0.23, 1, 0.32, 1, duration: 0.25),
            value: isSuggestionVisible
        )
        .dynamicIslandToast(isPresented: $showPRToast, value: prToast, autoDismissAfter: 10)
        .onAppear {
            acceptedRowIDs.formUnion(workoutExercise.sets.filter(\.hasMeaningfulStrengthMetrics).map(\.id))
        }
        .onChange(of: focusedWorkoutField) { oldValue, newValue in
            if let newID = newValue?.rowID, newID != oldValue?.rowID {
                acceptedRowIDs.remove(newID)
            }
            if oldValue?.rowID != newValue?.rowID, let oldID = oldValue?.rowID {
                finalizeRowIfNeeded(oldID)
            }
        }
        .task(id: "\(workoutExercise.exercise.id)-\(authToken ?? "guest")") {
            await loadProgressSupport()
        }
    }

    @ViewBuilder
    private var suggestedWarmupRow: some View {
        if let suggestedWarmup, isSuggestionVisible {
            HeroSuggestedWorkoutInputRow(
                suggestion: suggestedWarmup,
                focusedWorkoutField: $focusedWorkoutField,
                suggestionBurst: suggestionBurst,
                isCollapsingBeforeAccept: isSuggestionAcceptCollapsing,
                prRepsSuggestion: suggestedPRRepsSuggestion(for: suggestedWarmup),
                accept: acceptSuggestion,
                dismiss: rejectSuggestion
            )
            .transition(
                reduceMotion ? .opacity : .offset(x: -24).combined(with: .opacity)
            )
        }
    }

    private func workoutSetRow(index: Int, set: WorkoutSet, isLastRow: Bool) -> some View {

        return ZStack {
            Group {
                if let timedMode = workoutExercise.exercise.timedActivityMode {
                    TimedActivitySetRow(
                        setNumber: index + 1,
                        set: timedSetBinding(for: set),
                        mode: timedMode,
                        isReadOnly: isReadOnly,
                        canRemove: displayedSets.count > 1,
                        duplicate: { duplicateAnimated(set.id) },
                        add: { addSet() },
                        remove: { removeAnimated(set.id) }
                    )
                } else {
                    HeroWorkoutSetRow(
                        setNumber: index + 1,
                        set: set,
                        isGhost: false,
                        isReadOnly: isReadOnly,
                        focusTrigger: isLastRow ? pendingFocus : nil,
                        onFocusTriggerConsumed: { pendingFocus = nil },
                        updateSet: { reps, weight in
                            updateSetValue(set.id, reps: reps, weight: weight)
                        },
                        beginEditing: {
                            if acceptedRowIDs.contains(set.id) {
                                acceptedRowIDs.remove(set.id)
                            }
                        },
                        duplicateSet: { duplicateAnimated(set.id) },
                        removeSet: { removeAnimated(set.id) },
                        focusedWorkoutField: $focusedWorkoutField,
                        duplicateRippleBurst: duplicateRippleBurst?.rowID == set.id ? duplicateRippleBurst : nil,
                        showsTrophy: showsTrophy(for: set),
                        prRepsSuggestion: prRepsSuggestion(for: set),
                        recentWeightSuggestion: recentWeightSuggestion(for: set, at: index)
                    )
                }
            }
            .opacity(dissolveBurst?.rowID == set.id ? 0 : 1)

            if let duplicateBurst, duplicateBurst.rowID == set.id {
                DissolveParticles()
                    .id(duplicateBurst.id)
                    .frame(height: 48)
                    .allowsHitTesting(false)
            }

            if let dissolveBurst, dissolveBurst.rowID == set.id {
                DissolveParticles()
                    .id(dissolveBurst.id)
                    .frame(height: 48)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private var ghostRow: some View {
        if !isReadOnly && shouldShowGhostRow {
            if workoutExercise.exercise.usesTimedMetrics {
                if displayedSets.isEmpty {
                    Button(action: addTimedSetFromGhostRow) {
                        Label(timedAddLabel, systemImage: "plus")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(WorkoutRowInputSurface.color, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(PressScaleButtonStyle())
                    .padding(.horizontal, 8)
                }
            } else {
                HeroWorkoutSetGhostRow(
                    setNumber: workoutExercise.sets.count + 1,
                    canRemoveExercise: workoutExercise.sets.isEmpty,
                    onTapWeight: addWeightSetFromGhostRow,
                    onTapReps: addRepsSetFromGhostRow,
                    onRemoveExercise: removeExerciseFromGhostRow
                )
                .accessibilityLabel("Add set \(workoutExercise.sets.count + 1)")
            }
        }
    }

    private func timedSetBinding(for set: WorkoutSet) -> Binding<WorkoutSet> {
        Binding(
            get: { workoutExercise.sets.first(where: { $0.id == set.id }) ?? set },
            set: { updated in updateSetValue(set.id, reps: updated.reps, weight: updated.weight) }
        )
    }

    private func addTimedSetFromGhostRow() {
        GymHaptics.mediumImpact()
        addSet()
    }

    private var timedAddLabel: String {
        workoutExercise.exercise.exerciseType == "holds" ? "Add hold" : "Add activity"
    }

    private func addWeightSetFromGhostRow() {
        GymHaptics.mediumImpact()
        addSet()
        startBreakTimer()
        DispatchQueue.main.async { pendingFocus = .weight }
    }

    private func addRepsSetFromGhostRow() {
        GymHaptics.mediumImpact()
        addSet()
        startBreakTimer()
        DispatchQueue.main.async { pendingFocus = .reps }
    }

    private func removeExerciseFromGhostRow() {
        GymHaptics.mediumImpact()
        removeExercise()
    }

    private var shouldShowSuggestion: Bool {
        !isReadOnly && !isSuggestionDismissed && !workoutExercise.sets.contains { $0.hasMeaningfulStrengthMetrics }
    }

    @MainActor
    private func loadProgressSupport() async {
        guard let authToken else {
            suggestedWarmup = nil
            personalRecordBenchmark = nil
            historicalSets = []
            return
        }

        do {
            let progress = try await client.query(
                path: "sessions:getExerciseProgress",
                args: ExerciseProgressArgs(exerciseId: workoutExercise.exercise.id),
                authToken: authToken,
                as: ExerciseProgressResponse?.self
            )
            suggestedWarmup = SuggestedWarmupSet(progress: progress)
            personalRecordBenchmark = progress?.personalRecordBenchmark
            historicalSets = progress?.repHistory.historicalSetsByRecency ?? []
            celebratePendingPersonalRecordIfNeeded()
        } catch {
            suggestedWarmup = nil
            personalRecordBenchmark = nil
            historicalSets = []
        }
    }

    private func updateSetValue(_ id: WorkoutSet.ID, reps: String, weight: String) {
        updateSet(id, reps, weight)
        startBreakTimer()
    }

    private func acceptSuggestion(_ suggestionSet: WorkoutSet) {
        guard let targetSet = workoutExercise.sets.first(where: { !$0.hasMeaningfulStrengthMetrics }) ?? workoutExercise.sets.first else {
            return
        }
        guard !isSuggestionAcceptCollapsing else { return }

        WorkoutHaptics.success()
        isSuggestionAcceptCollapsing = true
        suggestionBurst = SuggestionBurst(isReject: false)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            updateSet(targetSet.id, suggestionSet.reps, suggestionSet.weight)
            startBreakTimer()
            acceptedRowIDs.insert(targetSet.id)
            celebratePersonalRecordIfNeeded(rowID: targetSet.id, weight: suggestionSet.weight, reps: suggestionSet.reps)
            withAnimation(.smooth(duration: 0.22, extraBounce: 0)) {
                isSuggestionDismissed = true
            }
            isSuggestionAcceptCollapsing = false
            clearSuggestionBurstLater()
        }
    }

    private func rejectSuggestion() {
        WorkoutHaptics.warning()
        suggestionBurst = SuggestionBurst(isReject: true)
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            isSuggestionDismissed = true
        }
        clearSuggestionBurstLater()
    }

    private func clearSuggestionBurstLater() {
        let burstID = suggestionBurst?.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if suggestionBurst?.id == burstID {
                suggestionBurst = nil
            }
        }
    }

    private func duplicateAnimated(_ id: WorkoutSet.ID) {
        guard duplicateBurst == nil else { return }
        WorkoutHaptics.mediumImpact()
        duplicateRippleBurst = DuplicateRippleBurst(rowID: id)
        duplicateSet(id)
        startBreakTimer()

        DispatchQueue.main.async {
            guard let sourceIndex = workoutExercise.sets.firstIndex(where: { $0.id == id }) else { return }
            let insertedIndex = workoutExercise.sets.index(after: sourceIndex)
            guard workoutExercise.sets.indices.contains(insertedIndex) else { return }
            duplicateBurst = DuplicateBurst(rowID: workoutExercise.sets[insertedIndex].id)
        }

        clearDuplicateBurstsLater()
    }

    private func clearDuplicateBurstsLater() {
        let burstID = duplicateBurst?.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.68) {
            if duplicateBurst?.id == burstID {
                duplicateBurst = nil
            }
        }

        let rippleID = duplicateRippleBurst?.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.72) {
            if duplicateRippleBurst?.id == rippleID {
                duplicateRippleBurst = nil
            }
        }
    }

    private func removeAnimated(_ id: WorkoutSet.ID) {
        guard dissolveBurst?.rowID != id else { return }
        WorkoutHaptics.warning()
        if focusedWorkoutField?.rowID == id {
            focusedWorkoutField = nil
        }

        let burst = DissolveBurst(rowID: id)
        dissolveBurst = burst
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) {
            guard dissolveBurst?.id == burst.id else { return }
            removeSet(id)
            dissolveBurst = nil
        }
    }

    private func prRepsSuggestion(for set: WorkoutSet) -> Int? {
        HistoricalSet.suggestedReps(for: set.weightValue, history: historicalSets)
    }

    private func suggestedPRRepsSuggestion(for suggestion: SuggestedWarmupSet) -> Int? {
        HistoricalSet.suggestedReps(for: suggestion.weight, history: historicalSets)
    }

    private func recentWeightSuggestion(for set: WorkoutSet, at index: Int) -> Double? {
        let enteredWeight = set.weightValue
        guard enteredWeight > 0 else { return nil }
        return HistoricalSet.suggestedNextWeight(after: enteredWeight, history: historicalSets)
    }

    private func finalizeRowIfNeeded(_ rowID: WorkoutSet.ID) {
        guard let set = workoutExercise.sets.first(where: { $0.id == rowID }), set.hasMeaningfulStrengthMetrics else { return }
        acceptedRowIDs.insert(rowID)
        celebratePersonalRecordIfNeeded(rowID: rowID, weight: set.weight, reps: set.reps)
    }

    private func personalRecordSetID() -> WorkoutSet.ID? {
        personalRecordBenchmark?.bestPersonalRecordSetID(
            in: workoutExercise.sets,
            candidateIDs: acceptedRowIDs
        )
    }

    private func showsTrophy(for set: WorkoutSet) -> Bool {
        guard acceptedRowIDs.contains(set.id) else { return false }
        guard focusedWorkoutField?.rowID != set.id else { return false }
        return set.id == personalRecordSetID()
    }

    private func celebratePersonalRecordIfNeeded(rowID: WorkoutSet.ID, weight: String, reps: String) {
        guard let benchmark = personalRecordBenchmark else {
            pendingPRRowIDs.insert(rowID)
            return
        }
        guard let signature = LiftPerformance(weight: weight, reps: reps),
              benchmark.isPersonalRecord(signature) else { return }
        guard rowID == personalRecordSetID() else { return }
        guard !celebratedPRSignatures.contains(signature) else { return }

        celebratedPRSignatures.insert(signature)
        WorkoutHaptics.success()
        prToast = benchmark.toast(weight: weight, reps: reps)
        showPRToast = true
    }

    private func celebratePendingPersonalRecordIfNeeded() {
        guard personalRecordBenchmark != nil else { return }
        let pendingIDs = pendingPRRowIDs
        pendingPRRowIDs.removeAll()

        guard let rowID = personalRecordSetID(),
              pendingIDs.contains(rowID),
              let set = workoutExercise.sets.first(where: { $0.id == rowID }) else {
            return
        }
        celebratePersonalRecordIfNeeded(rowID: rowID, weight: set.weight, reps: set.reps)
    }

}

private struct HeroBreakTimerButton: View {
    let breakDurationSeconds: TimeInterval
    let breakEndDate: Date?
    let updateBreakEndDate: ((Date?) -> Void)?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remainingBreakTime = remainingBreakTime(now: context.date)

            Button {
                GymHaptics.mediumImpact()
                toggleBreakTimer(now: context.date)
            } label: {
                HStack(spacing: 8) {
                    if let remainingBreakTime {
                        Image(systemName: "arrow.counterclockwise.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color(red: 0.157, green: 0.639, blue: 1))

                        Text(Self.breakTimeText(from: remainingBreakTime))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.157, green: 0.639, blue: 1))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    } else {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color(red: 0.157, green: 0.639, blue: 1))

                        Text("\(Int(breakDurationSeconds / 60))m")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                    }
                }
                .id(remainingBreakTime == nil)
                .transition(.heroBreakTimerState)
                .animation(.bouncy(duration: 0.42, extraBounce: 0.18), value: remainingBreakTime == nil)
                .padding(.horizontal, 14)
                .frame(height: 52)
                .background(AppTheme.surface, in: .capsule)
            }
            .buttonStyle(HeroTimerButtonStyle())
            .accessibilityLabel(remainingBreakTime == nil ? "Start \(Int(breakDurationSeconds / 60)) minute break" : "Reset break timer")
        }
    }

    private func remainingBreakTime(now: Date) -> TimeInterval? {
        guard let breakEndDate else {
            return nil
        }

        return breakEndDate.timeIntervalSince(now)
    }

    private func toggleBreakTimer(now: Date) {
        withAnimation(.bouncy(duration: 0.42, extraBounce: 0.18)) {
            if breakEndDate != nil {
                updateBreakEndDate?(nil)
            } else {
                updateBreakEndDate?(now.addingTimeInterval(breakDurationSeconds))
            }
        }
    }

    private static func breakTimeText(from interval: TimeInterval) -> String {
        let totalSeconds = Int(abs(interval).rounded(.down))
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        let prefix = interval < 0 ? "-" : ""
        return "\(prefix)\(minutes):\(String(format: "%02d", seconds))"
    }
}

private extension AnyTransition {
    static var heroBreakTimerState: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .bottom)
                .combined(with: .modifier(
                    active: HeroTimerBlurModifier(radius: 10, opacity: 0),
                    identity: HeroTimerBlurModifier(radius: 0, opacity: 1)
                )),
            removal: .move(edge: .top)
                .combined(with: .modifier(
                    active: HeroTimerBlurModifier(radius: 8, opacity: 0),
                    identity: HeroTimerBlurModifier(radius: 0, opacity: 1)
                ))
        )
    }
}

private struct HeroTimerBlurModifier: ViewModifier {
    let radius: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .blur(radius: radius)
            .opacity(opacity)
    }
}

private struct HeroTimerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.smooth(duration: 0.12, extraBounce: 0), value: configuration.isPressed)
    }
}

private struct SuggestedWarmupSet: Identifiable, Equatable {
    let id: String
    let reps: Int
    let weight: Double

    var repsText: String {
        String(reps)
    }

    var weightText: String {
        if weight.rounded() == weight {
            return String(Int(weight))
        }
        return String(weight)
    }

    init?(progress: ExerciseProgressResponse?) {
        guard let progress else {
            return nil
        }

        let firstSets = progress.repHistory
            .filter { session in
                guard let date = session.dateValue else { return false }
                return !Calendar.current.isDateInToday(date)
            }
            .sorted { first, second in
                (first.dateValue ?? .distantPast) > (second.dateValue ?? .distantPast)
            }
            .prefix(3)
            .compactMap { session -> ExerciseProgressSet? in
                session.sets.first(where: { $0.reps > 0 || $0.weight > 0 })
            }

        guard !firstSets.isEmpty else {
            return nil
        }

        let sortedWeights = firstSets.map(\.weight).sorted()
        let sortedReps = firstSets.map(\.reps).sorted()

        let medianWeight: Double
        if sortedWeights.count % 2 == 1 {
            medianWeight = sortedWeights[sortedWeights.count / 2]
        } else {
            medianWeight = (sortedWeights[sortedWeights.count / 2 - 1] + sortedWeights[sortedWeights.count / 2]) / 2.0
        }

        let medianReps: Int
        if sortedReps.count % 2 == 1 {
            medianReps = sortedReps[sortedReps.count / 2]
        } else {
            medianReps = (sortedReps[sortedReps.count / 2 - 1] + sortedReps[sortedReps.count / 2]) / 2
        }

        reps = max(1, medianReps)
        weight = max(0, medianWeight)
        id = "suggested-\(reps)-\(weight)"
    }
}

private struct HeroSuggestedWorkoutInputRow: View {
    let suggestion: SuggestedWarmupSet
    @Binding var focusedWorkoutField: WorkoutField?
    let suggestionBurst: SuggestionBurst?
    let isCollapsingBeforeAccept: Bool
    let prRepsSuggestion: Int?
    let accept: (WorkoutSet) -> Void
    let dismiss: () -> Void
    @State private var suggestedSet: WorkoutSet

    init(
        suggestion: SuggestedWarmupSet,
        focusedWorkoutField: Binding<WorkoutField?>,
        suggestionBurst: SuggestionBurst?,
        isCollapsingBeforeAccept: Bool,
        prRepsSuggestion: Int?,
        accept: @escaping (WorkoutSet) -> Void,
        dismiss: @escaping () -> Void
    ) {
        self.suggestion = suggestion
        _focusedWorkoutField = focusedWorkoutField
        self.suggestionBurst = suggestionBurst
        self.isCollapsingBeforeAccept = isCollapsingBeforeAccept
        self.prRepsSuggestion = prRepsSuggestion
        self.accept = accept
        self.dismiss = dismiss
        _suggestedSet = State(initialValue: WorkoutSet(id: UUID(), reps: suggestion.repsText, weight: suggestion.weightText))
    }

    var body: some View {
        ZStack {
            WorkoutInputRow(
                set: $suggestedSet,
                focusedWorkoutField: $focusedWorkoutField,
                style: .suggested,
                duplicate: {},
                delete: {},
                accept: { accept(suggestedSet) },
                dismiss: dismiss,
                prRepsSuggestion: prRepsSuggestion,
                isCollapsingBeforeAccept: isCollapsingBeforeAccept
            )
            .frame(height: 48)

            if let suggestionBurst {
                if suggestionBurst.isReject {
                    DissolveParticles()
                        .id(suggestionBurst.id)
                        .frame(height: 48)
                        .allowsHitTesting(false)
                } else {
//                    DuplicateParticles()
//                        .id(suggestionBurst.id)
//                        .frame(height: 48)
//                        .allowsHitTesting(false)
                    DissolveParticles()
                        .id(suggestionBurst.id)
                        .frame(height: 48)
                        .allowsHitTesting(false)
                }
            }
        }
        .onChange(of: suggestion.id) { _, _ in
            suggestedSet = WorkoutSet(id: UUID(), reps: suggestion.repsText, weight: suggestion.weightText)
        }
    }
}

private struct HeroWorkoutSetRow: View {
    let setNumber: Int
    let set: WorkoutSet
    var suggestedWarmup: SuggestedWarmupSet? = nil
    let isGhost: Bool
    let isReadOnly: Bool
    /// Which field to focus when this row first appears (used for ghost → real conversion).
    var focusTrigger: GhostFocusTarget? = nil
    var onFocusTriggerConsumed: () -> Void = {}
    let updateSet: (String, String) -> Void
    var beginEditing: () -> Void = {}
    let duplicateSet: () -> Void
    let removeSet: () -> Void
    @Binding var focusedWorkoutField: WorkoutField?
    var duplicateRippleBurst: DuplicateRippleBurst?
    var showsTrophy = false
    var prRepsSuggestion: Int?
    var recentWeightSuggestion: Double?

    private var displayedReps: String {
        guard set.reps.isEmpty else { return set.reps }
        return suggestedWarmup?.repsText ?? set.reps
    }

    private var displayedWeight: String {
        guard set.weight.isEmpty else { return set.weight }
        return suggestedWarmup?.weightText ?? set.weight
    }

    private var rowBinding: Binding<WorkoutSet> {
        Binding(
            get: {
                WorkoutSet(
                    id: set.id,
                    reps: displayedReps,
                    weight: displayedWeight,
                    remoteSetID: set.remoteSetID,
                    comment: set.comment,
                    isCommentVisible: set.isCommentVisible,
                    isGhostDraft: set.isGhostDraft
                )
            },
            set: { newValue in
                updateSet(newValue.reps, newValue.weight)
            }
        )
    }

    var body: some View {
        if isReadOnly {
            readOnlyRow
        } else {
            WorkoutInputRow(
                set: rowBinding,
                focusedWorkoutField: $focusedWorkoutField,
                duplicate: {
                    beginEditing()
                    duplicateSet()
                },
                delete: removeSet,
                accept: beginEditing,
                prRepsSuggestion: prRepsSuggestion,
                recentWeightSuggestion: recentWeightSuggestion
            )
            .frame(height: 48)
            .onAppear(perform: applyFocusTrigger)
            .onChange(of: focusTrigger) { _, _ in
                applyFocusTrigger()
            }
        }
    }

    private var readOnlyRow: some View {
        HStack(spacing: 4) {

            // ── Duplicate / set-number (left edge) ────────────────────────────────
            Text("\(setNumber)")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 52)
                .accessibilityLabel("Set \(setNumber)")

            // ── Input fields (flex, share remaining space) ──────────────────────
            HeroReadonlySetValueField(
                value: set.weight.isEmpty ? "0" : set.weight,
                unit: "lbs", shortUnit: "lb"
            )
            HeroReadonlySetValueField(
                value: set.reps.isEmpty ? "0" : set.reps,
                unit: "reps", shortUnit: "r"
            )

            // ── Comment ──────────────────────────────────────────────────
            Button(action: {}) {
                Image(systemName: "message.fill")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(isReadOnly ? Color.secondary : HeroSetRowColors.commentIcon)
                    .frame(width: 44, height: 52)
                    .background(isReadOnly ? Color.clear : HeroSetRowColors.comment)
            }
            .buttonStyle(HeroSetActionButtonStyle())
            .accessibilityLabel("Set \(setNumber) notes")

            // ── Delete (right edge) ───────────────────────────────────────
            Color.clear.frame(width: 44, height: 52)
        }
        .frame(height: 52)
        .background(HeroSetRowColors.rowBackground)
    }

    private func applyFocusTrigger() {
        guard let focusTrigger else { return }

        beginEditing()
        focusedWorkoutField = WorkoutField(
            rowID: set.id,
            kind: focusTrigger == .weight ? .weight : .reps
        )
        onFocusTriggerConsumed()
    }
}

private struct HeroSetActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(.smooth(duration: 0.12, extraBounce: 0), value: configuration.isPressed)
    }
}

private enum HeroSetRowColors {
    static let duplicateIcon = AppTheme.primaryText
    static let commentIcon   = AppTheme.primaryText
    static let deleteIcon    = AppTheme.primaryText
    static let duplicate     = Color.clear
    static let comment       = Color.clear
    static let delete        = Color.clear
    static let rowBackground = Color.clear
}

private struct HeroReadonlySetValueField: View {
    let value: String
    let unit: String
    let shortUnit: String


    var body: some View {
        GeometryReader { geo in
            let cfg = adaptiveLayout(width: geo.size.width, text: value)
            HStack(spacing: cfg.spacing) {
                Text(value)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(cfg.scale)
                    .frame(width: cfg.textWidth)
                if let label = cfg.label {
                    Text(label)
                        .font(.system(size: 17, weight: .regular, design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .background {
            RoundedRectangle(cornerRadius: 14)
                .fill(WorkoutHeroColors.controlBackground)
        }
    }

    private func adaptiveLayout(width: CGFloat, text: String) -> AdaptiveLayout {
        HeroAdaptiveLayout.compute(
            text: text, unit: unit, shortUnit: shortUnit,
            containerWidth: width)
    }
}

private struct HeroSuggestedSetValueField: View {
    let value: String
    let unit: String
    let shortUnit: String

    var body: some View {
        GeometryReader { geo in
            let cfg = adaptiveLayout(width: geo.size.width, text: value)
            HStack(spacing: cfg.spacing) {
                Text(value)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(cfg.scale)
                    .frame(width: cfg.textWidth)

                if let label = cfg.label {
                    Text(label)
                        .font(.system(size: 17, weight: .regular, design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .background {
            RoundedRectangle(cornerRadius: 14)
                .fill(WorkoutHeroColors.controlBackground)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    LinearGradient(
                        colors: [.blue, .purple, .pink, .orange],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2.5
                )
        }
    }

    private func adaptiveLayout(width: CGFloat, text: String) -> AdaptiveLayout {
        HeroAdaptiveLayout.compute(
            text: text,
            unit: unit,
            shortUnit: shortUnit,
            containerWidth: width
        )
    }
}

private struct HeroWorkoutSetGhostRow: View {
    let setNumber: Int
    let canRemoveExercise: Bool
    let onTapWeight: () -> Void
    let onTapReps: () -> Void
    let onRemoveExercise: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            // Left icon — non-interactive placeholder
            Image(systemName: "square.filled.on.square")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(HeroSetRowColors.duplicateIcon)
                .frame(width: 44, height: 52)
                .background(HeroSetRowColors.duplicate)

            // Weight pill — tappable directly
            Button(action: onTapWeight) {
                HeroGhostSetValueField(value: "0", unit: "lbs", shortUnit: "lb")
            }
            .buttonStyle(GhostPillButtonStyle())

            // Reps pill — tappable directly
            Button(action: onTapReps) {
                HeroGhostSetValueField(value: "0", unit: "reps", shortUnit: "r")
            }
            .buttonStyle(GhostPillButtonStyle())

            Image(systemName: "message.fill")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(HeroSetRowColors.commentIcon)
                .frame(width: 44, height: 52)
                .background(HeroSetRowColors.comment)

            Button(action: onRemoveExercise) {
                Image(systemName: "delete.left.fill")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(HeroSetRowColors.deleteIcon)
                    .frame(width: 44, height: 52)
                    .background(HeroSetRowColors.delete)
            }
            .buttonStyle(HeroSetActionButtonStyle())
            .disabled(!canRemoveExercise)
            .accessibilityLabel("Remove exercise")
        }
        .frame(height: 52)
        .background(HeroSetRowColors.rowBackground)
        .opacity(canRemoveExercise ? 0.72 : 0.42)
    }
}

private struct GhostPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.12, extraBounce: 0), value: configuration.isPressed)
    }
}

private struct HeroSetValueField: View {
    @Binding var value: String
    @FocusState private var isInputFocused: Bool

    let unit: String
    let shortUnit: String
    let keyboardType: UIKeyboardType
    let accessoryOptions: [String]
    let accessoryBehavior: SetValueAccessoryBehavior
    let accessibilityLabel: String
    /// Set to `true` when this field should auto-focus (ghost → real row conversion).
    var triggerFocus: Bool = false
    var onFocusTriggerConsumed: () -> Void = {}
    var onBeginEditing: () -> Void = {}

    private static let semibold = HeroAdaptiveLayout.semibold
    private static let regular  = HeroAdaptiveLayout.regular

    var body: some View {
        GeometryReader { geo in
            let cfg = adaptiveLayout(width: geo.size.width)
            Button(action: {
                onBeginEditing()
                isInputFocused = true
            }) {
                HStack(spacing: cfg.spacing) {
                    TextField("0", text: $value)
                        .keyboardType(keyboardType)
                        .focused($isInputFocused)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(cfg.scale)
                        .frame(width: cfg.textWidth)
                        .accessibilityLabel(accessibilityLabel)
                        .onReceive(NotificationCenter.default.publisher(
                            for: UITextField.textDidBeginEditingNotification)) { _ in
                            DispatchQueue.main.async {
                                UIApplication.shared.sendAction(
                                    #selector(UIResponder.selectAll(_:)),
                                    to: nil, from: nil, for: nil)
                            }
                        }
                        .toolbar {
                            SetValueKeyboardAccessoryToolbar(
                                isPresented: isInputFocused,
                                options: accessoryOptions,
                                unit: unit,
                                behavior: accessoryBehavior,
                                onSelect: applyAccessoryOption,
                                onDone: { isInputFocused = false }
                            )
                        }
                    if let label = cfg.label {
                        Text(label)
                            .font(.system(size: 17, weight: .regular, design: .rounded))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .background {
            RoundedRectangle(cornerRadius: 14)
                .fill(isInputFocused ? Color.blue.opacity(0.05) : WorkoutHeroColors.controlBackground)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isInputFocused ? Color.blue.opacity(0.55) : .clear, lineWidth: 1.5)
        }
        .shadow(color: isInputFocused ? Color.blue.opacity(0.15) : .clear, radius: 6, x: 0, y: 3)
        .scaleEffect(isInputFocused ? 1.02 : 1)
        .animation(.smooth(duration: 0.18, extraBounce: 0), value: isInputFocused)
        // Auto-focus when promoted from ghost row.
        .onAppear {
            if triggerFocus {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isInputFocused = true
                    onFocusTriggerConsumed()
                }
            }
        }
        .onChange(of: triggerFocus) { _, newValue in
            if newValue {
                onBeginEditing()
                isInputFocused = true
                onFocusTriggerConsumed()
            }
        }
    }

    private func adaptiveLayout(width: CGFloat) -> AdaptiveLayout {
        HeroAdaptiveLayout.compute(
            text: value, unit: unit, shortUnit: shortUnit,
            containerWidth: width)
    }

    private func applyAccessoryOption(_ option: String) {
        switch accessoryBehavior {
        case .replace:
            value = option
        case .increment:
            let increment = Double(option.replacingOccurrences(of: "+", with: "")) ?? 0
            let currentValue = Double(value) ?? 0
            value = SetValueField.formattedNumber(currentValue + increment)
        }
    }
}

private struct HeroGhostSetValueField: View {
    let value: String
    let unit: String
    let shortUnit: String


    var body: some View {
        GeometryReader { geo in
            let cfg = HeroAdaptiveLayout.compute(
                text: value, unit: unit, shortUnit: shortUnit,
                containerWidth: geo.size.width)
            HStack(spacing: cfg.spacing) {
                Text(value)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(cfg.scale)
                    .frame(width: cfg.textWidth)
                if let label = cfg.label {
                    Text(label)
                        .font(.system(size: 17, weight: .regular, design: .rounded))
                        .fixedSize()
                }
            }
            .foregroundStyle(.secondary)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .background {
            RoundedRectangle(cornerRadius: 14)
                .fill(WorkoutHeroColors.controlBackground.opacity(0.62))
        }
    }
}

// MARK: - Adaptive layout engine

/// Resolved display parameters for one input pill.
struct AdaptiveLayout {
    let label: String?     // unit string to show, or nil to hide
    let spacing: CGFloat   // gap between TextField and label
    let textWidth: CGFloat // width for the TextField/Text (remaining space after label)
    let scale: CGFloat     // minimumScaleFactor (1.0 = no scaling)
}

enum HeroAdaptiveLayout {

    // Use SF Rounded for measurement so it matches .design(.rounded) rendering exactly.
    static let semibold: UIFont = {
        let base = UIFont.systemFont(ofSize: 17, weight: .semibold)
        return UIFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 17)
    }()

    static let regular: UIFont = {
        let base = UIFont.systemFont(ofSize: 17, weight: .regular)
        return UIFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 17)
    }()

    /// Determines which unit label to show and how to size the TextField.
    ///
    /// Key principle: `textWidth` is always the REMAINING inner width after the label,
    /// never just the measured text width. This guarantees the TextField frame is always
    /// wider than its content, so `minimumScaleFactor(1.0)` never falls back to "...".
    static func compute(
        text: String,
        unit: String,
        shortUnit: String,
        containerWidth: CGFloat
    ) -> AdaptiveLayout {
        let padding: CGFloat = 28  // 14pt each side
        let innerWidth = containerWidth - padding

        // Guard against the zero-width pass GeometryReader emits before first layout.
        guard innerWidth > 4 else {
            return AdaptiveLayout(label: unit, spacing: 5, textWidth: 20, scale: 1)
        }

        let displayText = text.isEmpty ? "0" : text
        let textW = displayText.heroWidth(using: semibold)
        let gap: CGFloat = 5

        let fullUnitW  = unit.heroWidth(using: regular)
        let shortUnitW = shortUnit.heroWidth(using: regular)

        // Tolerance: 6pt so the label doesn't flip for borderline cases (e.g. "00 reps").
        // textWidth is clamped to max(remaining, textW) so the TextField is never narrower
        // than its content even when the tolerance is in play.
        let tolerance: CGFloat = 6

        // Level 0 — full label with gap
        if textW + gap + fullUnitW <= innerWidth + tolerance {
            let fieldW = max(innerWidth - gap - fullUnitW, textW)
            return AdaptiveLayout(label: unit,      spacing: gap, textWidth: fieldW, scale: 1)
        }
        // Level 1 — abbreviated label with gap
        if textW + gap + shortUnitW <= innerWidth + tolerance {
            let fieldW = max(innerWidth - gap - shortUnitW, textW)
            return AdaptiveLayout(label: shortUnit, spacing: gap, textWidth: fieldW, scale: 1)
        }
        // Level 2 — abbreviated label, no gap
        if textW + shortUnitW <= innerWidth + tolerance {
            let fieldW = max(innerWidth - shortUnitW, textW)
            return AdaptiveLayout(label: shortUnit, spacing: 0,   textWidth: fieldW, scale: 1)
        }
        // Level 3 — no label, value scales to fill
        return AdaptiveLayout(label: nil, spacing: 0, textWidth: innerWidth, scale: 0.76)
    }
}

private extension String {
    func heroWidth(using font: UIFont) -> CGFloat {
        (self as NSString).size(withAttributes: [.font: font]).width
    }
}

private struct PreviousRecordsSection: View {
    let exerciseID: String
    let authToken: String?
    let currentSessionSets: [WorkoutSet]
    var metricStyle: ProgressChartMetricStyle = .strength
    let canMountProgressChart: Bool

    @State private var axisMode: ProgressChartAxisMode = .weight
    @State private var hasMountedProgressChart = false
    @State private var progress: ExerciseProgressResponse?
    @State private var isLoadingProgress = false
    @State private var progressErrorMessage: String?
    @State private var didApplyPreferredAxisMode = false

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    var body: some View {
        Group {
            if shouldShowFirstTimeMessage {
                FirstTimeExerciseMessage()
            } else {
                previousContent
            }
        }
        .task(id: canMountProgressChart) {
            guard canMountProgressChart else {
                hasMountedProgressChart = false
                return
            }

            hasMountedProgressChart = true
        }
        .task(id: "\(exerciseID)-\(authToken ?? "guest")-\(canMountProgressChart)") {
            guard canMountProgressChart else {
                return
            }

            await loadProgress()
        }
        .onChange(of: exerciseID) { _, _ in
            didApplyPreferredAxisMode = false
            axisMode = metricStyle.usesTimedMetrics ? .reps : .weight
        }
    }

    private var previousContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .center, spacing: 12) {
                Text("Previously")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText)

                Spacer(minLength: 0)

                ProgressChartAxisPicker(axisMode: $axisMode, metricStyle: metricStyle)
            }

            if progress == nil || hasPreviousData {
                Group {
                    if hasMountedProgressChart {
                        ExerciseProgressChartCard(
                            exerciseID: exerciseID,
                            authToken: authToken,
                            currentSessionSets: currentSessionSets,
                            axisMode: $axisMode,
                            metricStyle: metricStyle,
                            showsTitle: false,
                            showsControls: false,
                            chartHorizontalPadding: 18,
                            appliesPreferredAxisMode: false
                        )
                    }
                }
                .padding(.horizontal, -18)
            }

            if let personalRecord {
                PersonalRecordSummaryRow(record: personalRecord)
            }

            Group {
                if isLoadingProgress && progress == nil {
                    PreviousRecordsLoadingRows()
                } else if let progressErrorMessage, progress == nil {
                    Text(progressErrorMessage)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if previousRecords.isEmpty {
                    Text("No previous sets yet")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(previousRecords) { record in
                        PreviousRecordRow(record: record)
                    }
                }
            }
        }
    }

    private var shouldShowFirstTimeMessage: Bool {
        progress != nil && !hasPreviousData
    }

    private var hasPreviousData: Bool {
        guard let progress else {
            return false
        }

        return !progress.repHistory.isEmpty || progress.highestWeight != nil
    }

    private var previousRecords: [PreviousExerciseRecord] {
        guard let progress else {
            return []
        }

        return progress.repHistory
            .sorted { first, second in
                (first.dateValue ?? .distantPast) > (second.dateValue ?? .distantPast)
            }
            .prefix(3)
            .map { PreviousExerciseRecord(session: $0, metricStyle: metricStyle) }
    }

    private var personalRecord: PreviousPersonalRecord? {
        guard let highestWeight = progress?.highestWeight,
              let date = ExerciseHistoryFormatters.date(from: highestWeight.date) else {
            return nil
        }

        return PreviousPersonalRecord(
            id: "\(exerciseID)-personal-record",
            dateTitle: ExerciseHistoryFormatters.longDate.string(from: date),
            relativeDate: ExerciseHistoryFormatters.relative.localizedString(for: date, relativeTo: Date()),
            entry: WorkoutMetricFormat.setSummary(
                reps: highestWeight.reps,
                weight: highestWeight.weight,
                style: metricStyle
            )
        )
    }

    @MainActor
    private func loadProgress() async {
        guard let authToken else {
            progress = nil
            progressErrorMessage = nil
            return
        }

        isLoadingProgress = true
        progressErrorMessage = nil

        do {
            progress = try await client.query(
                path: "sessions:getExerciseProgress",
                args: ExerciseProgressArgs(exerciseId: exerciseID),
                authToken: authToken,
                as: ExerciseProgressResponse?.self
            )
            applyPreferredAxisModeIfNeeded()
        } catch {
            progressErrorMessage = "Could not load previous sets."
        }

        isLoadingProgress = false
    }

    @MainActor
    private func applyPreferredAxisModeIfNeeded() {
        guard !didApplyPreferredAxisMode else {
            return
        }
        guard let progress else {
            return
        }

        let currentProgressSets = currentSessionSets.compactMap {
            $0.progressChartSet(usesTimedMetrics: metricStyle.usesTimedMetrics)
        }
        guard !progress.repHistory.isEmpty || !currentProgressSets.isEmpty else {
            return
        }

        didApplyPreferredAxisMode = true
        axisMode = .preferredDefault(
            repHistory: progress.repHistory,
            currentSessionSets: currentProgressSets,
            metricStyle: metricStyle
        )
    }
}

private struct FirstTimeExerciseMessage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("First time doing this exercise")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(AppTheme.primaryText)

            Text("Your previous sets and PR will show up here after you finish a session.")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

private struct PreviousRecordRow: View {
    let record: PreviousExerciseRecord

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(record.dateTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)

                Text(record.entries.joined(separator: ",   "))
                    .font(.system(size: 13.7, weight: .regular))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(record.relativeDate)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.74)
        }
    }
}

private struct PersonalRecordSummaryRow: View {
    let record: PreviousPersonalRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Personal Record")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(AppTheme.primaryText)

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.dateTitle)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)

                    Text(record.entry)
                        .font(.system(size: 13.7, weight: .regular))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(record.relativeDate)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)
            }
        }
        .padding(14)
        .background(Color(red: 1, green: 0.68, blue: 0.18).opacity(0.13), in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color(red: 1, green: 0.68, blue: 0.18).opacity(0.28), lineWidth: 1)
        }
    }
}

private struct PreviousRecordsLoadingRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            loadingRow(titleWidth: 78, detailWidth: 164)
            loadingRow(titleWidth: 96, detailWidth: 138)
        }
    }

    private func loadingRow(titleWidth: CGFloat, detailWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Capsule()
                .fill(AppTheme.skeletonFill)
                .frame(width: titleWidth, height: 14)

            Capsule()
                .fill(AppTheme.skeletonFillSubtle)
                .frame(width: detailWidth, height: 12)
        }
    }
}

enum WorkoutHeroColors {
    static let cardBackground = AppTheme.blackTintedSurface
    static let groupBackground = Color.clear
    static let controlBackground = AppTheme.controlSurface
}

private struct PreviousExerciseRecord: Identifiable {
    let id: String
    let dateTitle: String
    let relativeDate: String
    let entries: [String]

    init(session: ExerciseProgressSession, metricStyle: ProgressChartMetricStyle = .strength) {
        let date = session.dateValue
        id = session.id
        dateTitle = date.map { ExerciseHistoryFormatters.longDate.string(from: $0) } ?? "Previous session"
        relativeDate = date.map { ExerciseHistoryFormatters.relative.localizedString(for: $0, relativeTo: Date()) } ?? ""
        entries = session.sets.map { set in
            WorkoutMetricFormat.setSummary(reps: set.reps, weight: set.weight, style: metricStyle)
        }
    }
}

private struct PreviousPersonalRecord: Identifiable {
    let id: String
    let dateTitle: String
    let relativeDate: String
    let entry: String
}

private enum ExerciseHistoryFormatters {
    static let longDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM d"
        return formatter
    }()

    static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    static func date(from string: String) -> Date? {
        fractionalISO.date(from: string) ?? iso.date(from: string)
    }

    static func weight(_ weight: Double) -> String {
        weight.rounded() == weight ? String(Int(weight)) : String(format: "%.1f", weight)
    }

    private static let iso = ISO8601DateFormatter()

    private static let fractionalISO: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

private struct WorkoutHeroPageDotsIndicator: View {
    let count: Int
    let activeIndex: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == activeIndex ? Color.primary : Color.primary.opacity(0.28))
                    .frame(width: index == activeIndex ? 16 : 6, height: 6)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: .capsule)
        .animation(.snappy(duration: 0.2), value: activeIndex)
    }
}

private extension View {
    func workoutHeroReadHeight(_ onChange: @escaping (CGFloat) -> Void) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear
                    .preference(key: WorkoutHeroHeightPreferenceKey.self, value: proxy.size.height)
            }
        }
        .onPreferenceChange(WorkoutHeroHeightPreferenceKey.self, perform: onChange)
    }
}

private struct WorkoutHeroHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private extension WorkoutExercise {
    var heroCardID: String {
        "WORKOUT_CARD:\(id.uuidString)"
    }

    var heroIconID: String {
        "WORKOUT_ICON:\(id.uuidString)"
    }

    var compactSetSummary: String {
        let descriptions = meaningfulSets.enumerated().map { index, set in
            if exercise.usesTimedMetrics {
                return "\(index + 1): \(WorkoutMetricFormat.timedSetSummary(seconds: set.repsValue, percent: set.weightValue))"
            }
            let weight = set.weight.isEmpty ? "0" : set.weight
            let reps = set.reps.isEmpty ? "0" : set.reps
            return "\(index + 1): \(weight)lb x \(reps)"
        }

        return descriptions.joined(separator: ", ")
    }

    var sessionRowSetSummary: String {
        let descriptions = meaningfulSets.map { set in
            if exercise.usesTimedMetrics {
                return WorkoutMetricFormat.timedSetSummary(seconds: set.repsValue, percent: set.weightValue)
            }
            let weight = set.weight.isEmpty ? "0" : set.weight
            let reps = set.reps.isEmpty ? "0" : set.reps
            return "\(reps)@\(weight)lbs"
        }

        return descriptions.joined(separator: ",   ")
    }

    var detailSummary: String {
        let setCount = meaningfulSets.count
        return "\(setCount) \(setCount == 1 ? "set" : "sets") · \(exercise.exerciseTypeDisplay)"
    }
}

extension Exercise {
    var workoutSymbolName: String {
        switch exerciseType {
        case "cardio":
            "figure.run"
        case "activity":
            "figure.outdoor.cycle"
        case "dumbbell", "barbell", "smith":
            "dumbbell.fill"
        case "holds":
            "timer"
        case "calisthenics":
            "figure.core.training"
        case "cable":
            "figure.rower"
        default:
            "figure.strengthtraining.traditional"
        }
    }

    var workoutIconName: String {
        guard let icon = icon?.trimmingCharacters(in: .whitespacesAndNewlines),
              !icon.isEmpty else {
            return workoutSymbolName
        }
        return icon
    }

    var workoutTint: Color {
        switch exerciseType {
        case "dumbbell":
            .green
        case "barbell":
            .red
        case "smith":
            .orange
        case "machine":
            .blue
        case "cable":
            .cyan
        case "cardio":
            .pink
        case "calisthenics":
            .indigo
        case "holds":
            .purple
        case "activity":
            .mint
        default:
            .teal
        }
    }
}
