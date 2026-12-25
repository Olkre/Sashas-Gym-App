import SwiftUI

struct DetailView: View {
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var card: AppCardItem
    @ObservedObject var sessionStore: WorkoutSessionStore
    var exercise: Exercise? = nil
    var authToken: String?
    var safeArea: EdgeInsets
    var dismiss: () -> Void
    var breakDurationSeconds: TimeInterval? = nil
    var breakEndDate: Date? = nil
    var updateBreakEndDate: ((Date?) -> Void)? = nil
    var persistStorage: ((AppCardItem, WorkoutRowsStorage) -> Void)? = nil
    var updateExercise: (Exercise) -> Void = { _ in }
    var requestRemoveExercise: () -> Void = {}
    var recommendationContext: ExerciseRecommendationContext? = nil
    var requestRecommendationHistory: () async -> Void = {}
    var addRecommendedExercise: (Exercise) -> Void = { _ in }
    var isSessionActive = true
    @State private var showsFriend = false
    @State private var showPRToast = false
    @State private var chartAxisMode: ProgressChartAxisMode = .weight
    @State private var showingRemoveExerciseConfirmation = false
    @State private var showingEditExercise = false
    @State private var exerciseOverview: ExerciseOverviewResponse?
    @State private var isLoadingExerciseOverview = false
    @State private var exerciseOverviewError: String?
    @State private var exerciseOverviewRequestID = UUID()
    /// Muscle Activation and the leaderboard are built and loaded only once
    /// the page scrolls to within 200 pt of them, like Fast Gym's log.
    @State private var isOverviewRevealed = false
    @State private var recommendations: [ExerciseRecommendation] = []
    @State private var areRecommendationsDismissed = false
    @State private var hasRequestedRecommendations = false
    @State private var prToast = Toast.personalRecord(
        weight: "230",
        reps: "6",
        previousWeight: WorkoutPR.previousWeight,
        previousReps: WorkoutPR.previousReps,
        previousAchievedAt: WorkoutPR.lastAchievedAt
    )

    private var timedActivityMode: TimedActivitySetRow.Mode? {
        exercise?.timedActivityMode ?? card.timedActivityMode
    }

    private var exerciseAccentColor: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    private var shouldLoadRecommendations: Bool {
        // Keep recommendations behind an explicit request so the compact
        // "Recommended exercises" control under the set rows stays the entry point.
        hasRequestedRecommendations
    }

    private var recommendationTaskID: String {
        guard let context else { return "none" }
        let currentIDs = context.currentExercises.map(\.id).sorted().joined(separator: ",")
        let historyVersion = context.cachedHistory.isEmpty
            ? context.recentSessions.prefix(12).map(\.id).joined(separator: ",")
            : context.cachedHistory.prefix(24).map(\.id).joined(separator: ",")
        let targetVersion = context.weeklyTargets
            .map { "\($0.id):\($0.currentSets):\($0.targetSets)" }
            .sorted()
            .joined(separator: ",")
        return "\(exercise?.id ?? "none")|\(shouldLoadRecommendations)|\(currentIDs)|\(historyVersion)|\(targetVersion)"
    }

    private var displayedRecommendations: [ExerciseRecommendation] {
        guard let context else { return [] }
        let currentIDs = Set(context.currentExercises.map(\.id))
        return recommendations.filter { !currentIDs.contains($0.id) }
    }

    private var showsRecommendedExercises: Bool {
        isSessionActive
            && !showsFriend
            && shouldLoadRecommendations
            && !areRecommendationsDismissed
            && !displayedRecommendations.isEmpty
    }

    private var showsRecommendedExercisesButton: Bool {
        isSessionActive && !showsFriend && context != nil && !showsRecommendedExercises
    }

    private var context: ExerciseRecommendationContext? {
        recommendationContext
    }

    var body: some View {
        // The bounded detail sections need exact heights and a stable lifetime:
        // laziness here can discard the editor/chart while the keyboard scrolls.
        VStack(alignment: .leading, spacing: 15) {
            if let friend = sessionStore.inviteState?.friend {
                SessionParticipantSwitch(me: sessionStore.inviteState?.me, friend: friend, showsFriend: $showsFriend)
            }
            if let error = sessionStore.inviteRefreshError {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 12) {
                ZStack {
                    let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
                    if #available(iOS 26.0, *) {
                        shape
                            .fill(exerciseAccentColor.opacity(0.14))
                            .glassEffect(
                                .regular.tint(exerciseAccentColor.opacity(0.2)).interactive(),
                                in: shape
                            )
                    } else {
                        shape
                            .fill(.ultraThinMaterial)
                            .overlay {
                                shape.fill(exerciseAccentColor.opacity(0.12))
                            }
                    }

                    SessionExerciseIcon(card: card, size: 92)
                        .environment(\.sessionExerciseIconColorHex, ActivityColorSettings.defaultHigherHex)
                        .foregroundStyle(exerciseAccentColor)
                }
                .frame(width: 92, height: 92)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5)

            Text(card.title)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .padding(.horizontal, 5)

            if showsFriend, let state = sessionStore.inviteState, let friend = state.friend {
                if let row = state.friendExercises.first(where: { $0.exerciseId == card.exerciseID }),
                   let editor = sessionStore.partnerEditor(for: card, state: state, exercise: row) {
                    VStack(alignment: .leading, spacing: 15) {
                        PartnerSetEditorView(editor: editor, timedMode: timedActivityMode,
                            startBreakTimer: startBreakTimer)
                        PreviousEntriesSection(
                            card: editor.card,
                            sessionStore: editor.rowsStore,
                            authToken: authToken,
                            axisMode: $chartAxisMode,
                            metricStyle: ProgressChartMetricStyle(exercise: exercise),
                            linkedSessionID: state.sessionId
                        )
                    }
                } else {
                    VStack(spacing: 10) {
                        if let error = sessionStore.partnerExerciseError {
                            Text(error).font(.footnote).foregroundStyle(.secondary)
                            Button("Try again") {
                                Task { await sessionStore.ensurePartnerExercise(for: card) }
                            }
                            .font(.subheadline.weight(.semibold))
                        } else {
                            ProgressView("Adding to \(friend.name)’s session…")
                                .font(.subheadline)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 96)
                    .task(id: "\(state.sessionId ?? "none")-\(card.exerciseID ?? "none")") {
                        await sessionStore.ensurePartnerExercise(for: card)
                    }
                }
            } else {
                CardRowDesignPreview(
                    card: card,
                    sessionStore: sessionStore,
                    timedMode: timedActivityMode,
                    requestDeleteGhostExercise: { showingRemoveExerciseConfirmation = true },
                    persistStorage: persistStorage,
                    startBreakTimer: startBreakTimer,
                    isSessionActive: isSessionActive,
                    showPRToast: $showPRToast,
                    prToast: $prToast,
                    requestRecommendedExercises: requestRecommendedExercises
                )
                    .id(card.id)
                    .modifier(SessionSetEditorStyle(isTimedActivity: timedActivityMode != nil))
            }

            if showsRecommendedExercisesButton {
                recommendedExercisesButton
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if showsRecommendedExercises {
                RecommendedExercisesEntrance {
                    RecommendedExercisesSection(
                        recommendations: displayedRecommendations,
                        add: addRecommendedExercise,
                        dismiss: { areRecommendationsDismissed = true }
                    )
                }
                .transition(.opacity)
            }

            if !showsFriend {
                PreviousEntriesSection(
                    card: card,
                    sessionStore: sessionStore,
                    authToken: authToken,
                    axisMode: $chartAxisMode,
                    metricStyle: ProgressChartMetricStyle(exercise: exercise)
                )
                .id(card.exerciseID ?? card.id.uuidString)
            }

            overviewActions

            if !isOverviewRevealed {
                overviewRevealSentinel
                    // Re-check once sign-in or the exercise id arrives.
                    .id(authToken != nil && card.exerciseID != nil)
            }

            if isOverviewRevealed, let exerciseOverview {
                detailOverviewSection(
                    title: "Muscle Activation",
                    subtitle: "Muscles used by this exercise"
                ) {
                    ExerciseActivationMapCard(
                        activations: exerciseOverview.activations,
                        showsActivationSummary: false
                    )
                }
                .transition(.opacity)
            } else if isOverviewRevealed, exerciseOverviewError == nil {
                detailOverviewSection(
                    title: "Muscle Activation",
                    subtitle: "Muscles used by this exercise"
                ) {
                    ExerciseActivationMapCard(
                        activations: [],
                        showsActivationSummary: false,
                        isLoading: true
                    )
                }
                .transition(.opacity)
            }

            if isOverviewRevealed, let exerciseOverview {
                detailOverviewSection(
                    title: "Exercise Leaderboard"
                ) {
                    ExerciseLeaderboardCard(
                        performers: exerciseOverview.topPerformers,
                        authToken: authToken
                    )
                }
                .transition(.opacity)
            } else if isOverviewRevealed, exerciseOverviewError == nil {
                detailOverviewSection(title: "Exercise Leaderboard") {
                    ExerciseLeaderboardSkeleton()
                }
                .transition(.opacity)
            }

        }
        .onChange(of: sessionStore.inviteState?.friend?.userId) { _, _ in showsFriend = false }
        .padding(15)
        // Keep the final controls above the paging cover's pagination dots.
        .padding(.bottom, safeArea.bottom + 72)
        .animation(
            reduceMotion
                ? .easeOut(duration: 0.2)
                : .timingCurve(0.77, 0, 0.175, 1, duration: 0.28),
            value: showsRecommendedExercises
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: isOverviewRevealed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: exerciseOverview == nil)
        .dynamicIslandToast(isPresented: $showPRToast, value: prToast, autoDismissAfter: 10)
        .confirmationDialog("Remove exercise?", isPresented: $showingRemoveExerciseConfirmation, titleVisibility: .visible) {
            Button("Remove Exercise", role: .destructive) {
                requestRemoveExercise()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This exercise only has an empty draft row. Remove it from the current session?")
        }
        .sheet(isPresented: $showingEditExercise) {
            if let exercise, let authToken {
                CreateExerciseSheet(
                    exercise: exercise,
                    authToken: authToken,
                    onUpdated: updateExercise
                )
            }
        }
        .task(id: recommendationTaskID) {
            refreshRecommendations()
            if shouldLoadRecommendations, context?.cachedHistory.isEmpty == true {
                await requestRecommendationHistory()
            }
        }
        .onChange(of: card.exerciseID) { _, _ in
            exerciseOverviewRequestID = UUID()
            exerciseOverview = nil
            exerciseOverviewError = nil
            isLoadingExerciseOverview = false
            isOverviewRevealed = false
        }
    }

    private var recommendedExercisesButton: some View {
        Button {
            WorkoutHaptics.selection()
            withAnimation(
                .timingCurve(0.23, 1, 0.32, 1, duration: reduceMotion ? 0.16 : 0.22)
            ) {
                requestRecommendedExercises()
            }
        } label: {
            Label("Recommended exercises", systemImage: "sparkles")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassEffect(.regular.interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
        .accessibilityLabel("Show recommended exercises")
        .accessibilityHint("Suggests strong next exercises for this workout")
    }

    /// Reveals Muscle Activation and the leaderboard, and starts loading
    /// them, once the page is scrolled to within 200 pt of this spot. Pages
    /// kept alive beside the visible one in the pager stay unloaded.
    private var overviewRevealSentinel: some View {
        Color.clear
            .frame(height: 1)
            .accessibilityHidden(true)
            .onGeometryChange(for: Bool.self) { proxy in
                guard let visible = proxy.bounds(of: .scrollView(axis: .vertical)) else { return false }
                // Local y 0 is this spot; visible is the scroll view's viewport here.
                guard visible.maxY + 200 > 0 else { return false }
                if let pager = proxy.bounds(of: .scrollView(axis: .horizontal)) {
                    return pager.maxX > 1 && pager.minX < proxy.size.width - 1
                }
                return true
            } action: { isNear in
                guard isNear, !isOverviewRevealed,
                      authToken != nil, card.exerciseID != nil else { return }
                isOverviewRevealed = true
                Task { await loadExerciseOverviewIfNeeded() }
            }
    }

    private var overviewActions: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                if exercise != nil, authToken != nil {
                    overviewButton(
                        title: "Change Exercise",
                        systemImage: "pencil"
                    ) {
                        WorkoutHaptics.selection()
                        showingEditExercise = true
                    }
                }
            }

            if !isLoadingExerciseOverview, let exerciseOverviewError {
                HStack(spacing: 10) {
                    Text(exerciseOverviewError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button {
                        Task { await loadExerciseOverviewIfNeeded() }
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func overviewButton(
        title: String,
        systemImage: String,
        isSelected: Bool? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .medium))
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
                .foregroundStyle(isSelected == true ? AppTheme.accent : AppTheme.primaryText)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .modifier(ExerciseDetailActionSurface(isSelected: isSelected == true))
        }
        .buttonStyle(ExerciseDetailActionButtonStyle())
        .disabled(!isEnabled)
        .accessibilityLabel(title)
        .accessibilityValue(isSelected.map { $0 ? "Shown" : "Hidden" } ?? "")
    }

    private func detailOverviewSection<Content: View>(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)

            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            content()
        }
    }

    @MainActor
    private func loadExerciseOverviewIfNeeded() async {
        guard exerciseOverview == nil,
              !isLoadingExerciseOverview,
              let exerciseID = card.exerciseID,
              let authToken else {
            return
        }

        let requestID = UUID()
        exerciseOverviewRequestID = requestID
        isLoadingExerciseOverview = true
        exerciseOverviewError = nil
        defer {
            if exerciseOverviewRequestID == requestID {
                isLoadingExerciseOverview = false
            }
        }

        do {
            let overview = try await ConvexClient(
                deploymentURL: ConvexConfiguration.deploymentURL
            ).query(
                path: "sessions:getExerciseOverview",
                args: ExerciseProgressArgs(exerciseId: exerciseID),
                authToken: authToken,
                as: ExerciseOverviewResponse?.self
            )
            guard exerciseOverviewRequestID == requestID,
                  card.exerciseID == exerciseID else { return }
            guard let overview else {
                exerciseOverviewError = "Could not load exercise details."
                return
            }
            exerciseOverview = overview
        } catch {
            guard exerciseOverviewRequestID == requestID,
                  card.exerciseID == exerciseID else { return }
            exerciseOverviewError = "Could not load exercise details."
        }
    }

    private func startBreakTimer() {
        guard let breakDurationSeconds, let updateBreakEndDate else { return }
        updateBreakEndDate(Date().addingTimeInterval(breakDurationSeconds))
    }

    private func refreshRecommendations() {
        guard isSessionActive,
              shouldLoadRecommendations,
              let exercise,
              let context else {
            recommendations = []
            return
        }

        let nextRecommendations = ExerciseRecommendationEngine.recommendations(
            for: exercise,
            exercises: context.exercises,
            currentExercises: context.currentExercises,
            recentSessions: context.recentSessions,
            cachedHistory: context.cachedHistory,
            weeklyTargets: context.weeklyTargets
        )

        if recommendations.isEmpty, !nextRecommendations.isEmpty {
            withAnimation(
                .timingCurve(0.23, 1, 0.32, 1, duration: reduceMotion ? 0.18 : 0.24)
            ) {
                recommendations = nextRecommendations
            }
        } else {
            recommendations = nextRecommendations
        }
    }

    private func requestRecommendedExercises() {
        guard isSessionActive else { return }
        areRecommendationsDismissed = false
        hasRequestedRecommendations = true
        refreshRecommendations()
        if context?.cachedHistory.isEmpty == true {
            Task {
                await requestRecommendationHistory()
                refreshRecommendations()
            }
        }
    }

}

private struct RecommendedExercisesEntrance<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRevealed = false

    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .opacity(isRevealed ? 1 : 0)
            .offset(y: reduceMotion || isRevealed ? 0 : -16)
            .task {
                guard !isRevealed else { return }
                await Task.yield()

                withAnimation(
                    .timingCurve(0.23, 1, 0.32, 1, duration: reduceMotion ? 0.16 : 0.34)
                ) {
                    isRevealed = true
                }
            }
    }
}

private struct RecommendedExercisesSection: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let recommendations: [ExerciseRecommendation]
    let add: (Exercise) -> Void
    let dismiss: () -> Void

    private var recommendationCardBackground: Color {
        colorScheme == .light ? Color.white : AppTheme.surface
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text("Recommended next")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)

                Spacer(minLength: 0)

                Button {
                    withAnimation(
                        .timingCurve(0.23, 1, 0.32, 1, duration: reduceMotion ? 0.16 : 0.18)
                    ) {
                        dismiss()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss recommendations")
            }
            .padding(.horizontal, 0)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 6), count: 3),
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(recommendations) { recommendation in
                    AddExerciseTile(
                        card: recommendation.exercise.currentSessionLibraryCard,
                        width: nil,
                        background: recommendationCardBackground
                    ) {
                        WorkoutHaptics.selection()
                        add(recommendation.exercise)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ExerciseDetailActionSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let isSelected: Bool

    private var tint: Color {
        isSelected
            ? AppTheme.accentBackground.opacity(colorScheme == .dark ? 0.72 : 0.56)
            : AppTheme.dashboardBackground.opacity(colorScheme == .dark ? 0.72 : 0.56)
    }

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(
                .regular
                    .tint(tint)
                    .interactive(),
                in: Capsule()
            )
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule().fill(tint)
                }
                .overlay {
                    Capsule().stroke(
                        .white.opacity(colorScheme == .dark ? 0.14 : 0.38),
                        lineWidth: 0.8
                    )
                }
        }
    }
}

private struct ExerciseDetailActionButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(
                .easeOut(duration: reduceMotion ? 0.12 : 0.16),
                value: configuration.isPressed
            )
    }
}

private struct ExerciseLeaderboardSkeleton: View {
    var body: some View {
        VStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 12) {
                    Circle()
                        .fill(AppTheme.skeletonFillSubtle)
                        .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 7) {
                        Capsule()
                            .fill(AppTheme.skeletonFill)
                            .frame(width: 128, height: 13)
                        Capsule()
                            .fill(AppTheme.skeletonFillSubtle)
                            .frame(width: 88, height: 10)
                    }

                    Spacer(minLength: 8)

                    Capsule()
                        .fill(AppTheme.skeletonFillSubtle)
                        .frame(width: 62, height: 26)
                }
                .padding(10)
                .background(
                    AppTheme.dashboardBackground,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
        }
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading exercise leaderboard")
    }
}

struct SessionExerciseDetailView: View {
    @AppStorage("SashasGym.useLegacySetControls") private var useLegacySetControls = false
    var workoutExercise: WorkoutExercise
    var namespace: Namespace.ID
    var authToken: String?
    var replaceSets: ([WorkoutSet]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var showPRToast = false
    @State private var chartAxisMode: ProgressChartAxisMode = .weight
    @State private var prToast = Toast.personalRecord(
        weight: "0",
        reps: "0",
        previousWeight: 0,
        previousReps: 0,
        previousAchievedAt: .now
    )

    private var card: AppCardItem {
        workoutExercise.exerciseCardItem
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView(.vertical) {
                if verticalSizeClass == .compact {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 15) {
                            exerciseHero
                            previousSection
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)

                        exerciseSets
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .padding(15)
                    .padding(.bottom, proxy.safeAreaInsets.bottom)
                } else {
                    LazyVStack(alignment: .leading, spacing: 15) {
                        exerciseHero
                        exerciseSets
                        previousSection
                    }
                    .padding(15)
                    .padding(.bottom, proxy.safeAreaInsets.bottom)
                }
                /* LazyVStack(alignment: .leading, spacing: 15) {
                    ExerciseCardHeroView(
                        card: card,
                        currentSets: workoutExercise.exerciseSetSummaries,
                        isExpanded: true,
                        isFirst: false,
                        isLast: false,
                        namespace: namespace,
                        usesIconMatchedGeometry: false,
                        topSafeAreaInset: 0
                    )
                    .frame(height: 112)
                    .padding(.horizontal, -15)

                    Text(workoutExercise.exercise.name)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(3)
                        .minimumScaleFactor(0.68)
                        .padding(.horizontal, 5)

                    SessionCardRowDesignPreview(
                        workoutExercise: workoutExercise,
                        authToken: authToken,
                        replaceSets: replaceSets,
                        showPRToast: $showPRToast,
                        prToast: $prToast
                    )
                    .id(workoutExercise.id)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                    .background(useLegacySetControls ? AppTheme.dashboardBackground : .clear, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.bottom, 6)

                    previousSection
                }
                .padding(15)
                .padding(.bottom, proxy.safeAreaInsets.bottom) */
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .overlay(alignment: .topTrailing) {
                closeButton
                    .padding(.top, verticalSizeClass == .compact ? 20 : 0)
                    .padding(.trailing, verticalSizeClass == .compact ? 20 : 0)
            }
        }
        .background(AppTheme.exerciseBackground)
        .ignoresSafeArea(.container, edges: .vertical)
        .navigationBarBackButtonHidden()
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(.zoom(sourceID: workoutExercise.zoomTransitionID, in: namespace))
        .dynamicIslandToast(isPresented: $showPRToast, value: prToast, autoDismissAfter: 10)
    }

    private var exerciseHero: some View {
        VStack(alignment: .leading, spacing: 15) {
            ExerciseCardHeroView(
                card: card,
                currentSets: workoutExercise.exerciseSetSummaries,
                isExpanded: true,
                isFirst: false,
                isLast: false,
                namespace: namespace,
                usesIconMatchedGeometry: false,
                topSafeAreaInset: 0
            )
            .frame(height: 112)
            .padding(.horizontal, -15)

            Text(workoutExercise.exercise.name)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(3)
                .minimumScaleFactor(0.68)
                .padding(.horizontal, 5)
        }
    }

    private var exerciseSets: some View {
        SessionCardRowDesignPreview(
            workoutExercise: workoutExercise,
            authToken: authToken,
            replaceSets: replaceSets,
            showPRToast: $showPRToast,
            prToast: $prToast
        )
        .id(workoutExercise.id)
        .padding(.horizontal, 2)
        .padding(.vertical, 2)
        .background(useLegacySetControls ? AppTheme.dashboardBackground : .clear, in: RoundedRectangle(cornerRadius: 16))
        .padding(.bottom, 6)
    }

    private var previousSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text("Previously")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)

                Spacer(minLength: 0)

                ProgressChartAxisPicker(axisMode: $chartAxisMode, metricStyle: ProgressChartMetricStyle(exercise: workoutExercise.exercise))
            }
            .padding(.horizontal, 9)

            ExerciseProgressChartCard(
                exerciseID: workoutExercise.exercise.id,
                authToken: authToken,
                currentSessionSets: workoutExercise.sets,
                axisMode: $chartAxisMode,
                metricStyle: ProgressChartMetricStyle(exercise: workoutExercise.exercise),
                showsTitle: false,
                showsControls: false,
                chartHorizontalPadding: 15,
                showsEmptyState: true
            )
            .padding(.horizontal, -15)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(Color.primary.secondary)
                .padding(15)
                .contentShape(.rect)
        }
        .accessibilityLabel("Close exercise detail")
    }
}
