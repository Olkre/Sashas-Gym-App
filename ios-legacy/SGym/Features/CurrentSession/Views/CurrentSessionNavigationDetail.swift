import SwiftUI

struct CurrentSessionNavigationDetail: View {
    @ObservedObject var sessionStore: WorkoutSessionStore
    @Binding var cards: [AppCardItem]
    @Binding var exercises: [Exercise]
    var authToken: String?
    var namespace: Namespace.ID
    var initialIndex: Int
    var breakDurationSeconds: TimeInterval?
    var breakEndDate: Date?
    var updateBreakEndDate: ((Date?) -> Void)?
    var recentSessions: [RecentSession] = []
    var recommendationHistory: [ExerciseRecommendationHistorySession] = []
    var weeklyTargets: [WeeklyTargetItem] = []
    var loadRecommendationHistory: () async -> Void = {}
    var persistAddedExercise: ((AppCardItem) -> AppCardItem?)?
    var persistRemovedExercise: ((AppCardItem) -> Void)?
    var requestRemoveExercise: ((AppCardItem) -> Void)?
    var persistStorage: ((AppCardItem, WorkoutRowsStorage) -> Void)?
    var isSessionActive = true
    @Binding var selectedIndex: Int
    @State private var scrollingPage: Int?
    var usesZoomTransition = true
    var managesNavigationBar = true
    var showsNavigationBackButton = false
    var close: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    private var selectedCard: AppCardItem? {
        guard !cards.isEmpty else { return nil }
        return cards[min(selectedIndex, max(cards.count - 1, 0))]
    }

    init(
        sessionStore: WorkoutSessionStore,
        cards: Binding<[AppCardItem]>,
        exercises: Binding<[Exercise]>,
        authToken: String? = nil,
        namespace: Namespace.ID,
        initialIndex: Int,
        breakDurationSeconds: TimeInterval? = nil,
        breakEndDate: Date? = nil,
        updateBreakEndDate: ((Date?) -> Void)? = nil,
        recentSessions: [RecentSession] = [],
        recommendationHistory: [ExerciseRecommendationHistorySession] = [],
        weeklyTargets: [WeeklyTargetItem] = [],
        loadRecommendationHistory: @escaping () async -> Void = {},
        persistAddedExercise: ((AppCardItem) -> AppCardItem?)? = nil,
        persistRemovedExercise: ((AppCardItem) -> Void)? = nil,
        requestRemoveExercise: ((AppCardItem) -> Void)? = nil,
        persistStorage: ((AppCardItem, WorkoutRowsStorage) -> Void)? = nil,
        isSessionActive: Bool = true,
        selectedIndex: Binding<Int>,
        usesZoomTransition: Bool = true,
        showsNavigationBackButton: Bool = false,
        managesNavigationBar: Bool = true,
        close: (() -> Void)? = nil
    ) {
        self.sessionStore = sessionStore
        self._cards = cards
        self._exercises = exercises
        self.authToken = authToken
        self.namespace = namespace
        self.initialIndex = initialIndex
        self.breakDurationSeconds = breakDurationSeconds
        self.breakEndDate = breakEndDate
        self.updateBreakEndDate = updateBreakEndDate
        self.recentSessions = recentSessions
        self.recommendationHistory = recommendationHistory
        self.weeklyTargets = weeklyTargets
        self.loadRecommendationHistory = loadRecommendationHistory
        self.persistAddedExercise = persistAddedExercise
        self.persistRemovedExercise = persistRemovedExercise
        self.requestRemoveExercise = requestRemoveExercise
        self.persistStorage = persistStorage
        self.isSessionActive = isSessionActive
        self._selectedIndex = selectedIndex
        self.usesZoomTransition = usesZoomTransition
        self.managesNavigationBar = managesNavigationBar
        self.showsNavigationBackButton = showsNavigationBackButton
        self.close = close
    }

    var body: some View {
        Group {
            if managesNavigationBar {
                detailContent
                    .navigationBarBackButtonHidden(!showsNavigationBackButton)
                    .toolbar(showsNavigationBackButton ? .visible : .hidden, for: .navigationBar)
            } else {
                // Sheets share the session navigation environment. Leave its toolbar in place.
                detailContent
            }
        }
    }

    private var detailContent: some View {
        Group {
            if cards.isEmpty {
                Color.clear
            } else {
                GeometryReader { proxy in
                    let fullHeight = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
                    SessionExercisePager(
                        pageIDs: cards.map(\.id),
                        selectedIndex: $selectedIndex,
                        onScrollingPageChange: { page in
                            if scrollingPage != page { scrollingPage = page }
                        }
                    ) { pageIndex, effectsEnabled in
                        CurrentSessionDetailPage(
                            sessionStore: sessionStore,
                            card: cards[pageIndex],
                            exercise: exercise(for: cards[pageIndex]),
                            authToken: authToken,
                            namespace: namespace,
                            breakDurationSeconds: breakDurationSeconds,
                            breakEndDate: breakEndDate,
                            updateBreakEndDate: updateBreakEndDate,
                            persistStorage: persistStorage,
                            recommendationContext: recommendationContext,
                            loadRecommendationHistory: loadRecommendationHistory,
                            isSessionActive: isSessionActive,
                            index: pageIndex,
                            safeArea: proxy.safeAreaInsets,
                            updateExercise: { updateExercise($0, at: pageIndex) },
                            addRecommendedExercise: addRecommendedExercise,
                            removeExercise: { removeExercise(at: pageIndex) },
                            dismiss: closeDetail
                        )
                        .id(cards[pageIndex].id)
                        .environment(\.suggestedSetEffectsEnabled, effectsEnabled)
                    }
                    .frame(width: proxy.size.width, height: fullHeight)
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 18) {
                            if let breakDurationSeconds, let updateBreakEndDate {
                                TimelineView(.periodic(from: .now, by: 1)) { context in
                                    SessionDetailBreakTimerButton(
                                        now: context.date,
                                        breakDurationSeconds: breakDurationSeconds,
                                        breakEndDate: breakEndDate,
                                        updateBreakEndDate: updateBreakEndDate
                                    )
                                }
                            }

                            Button {
                                closeDetail()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Circle())
                                    .glassEffect(.regular.interactive(), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Close")
                        }
                        .padding(.top, proxy.safeAreaInsets.top + 12)
                        .padding(.trailing, 15)
                    }
                    .overlay(alignment: .bottom) {
                        if cards.count > 1 {
                            SessionExercisePageIndicator(
                                cards: cards,
                                selectedIndex: $selectedIndex,
                                highlightedIndex: scrollingPage ?? selectedIndex
                            )
                            .padding(.horizontal, 15)
                            .padding(.top, 10)
                            .padding(.bottom, proxy.safeAreaInsets.bottom + 1)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        SessionExerciseRemovalBanner(removal: sessionStore.exerciseRemoval)
                            .padding(.horizontal, 16)
                            .padding(.bottom, proxy.safeAreaInsets.bottom + 70)
                    }
                    .ignoresSafeArea(.container, edges: .vertical)
                    .background(AppTheme.exerciseBackground)
                    .onAppear {
                        selectedIndex = initialIndex
                    }
                    .onChange(of: initialIndex) { _, newIndex in
                        selectedIndex = newIndex
                    }
                }
            }
        }
        .modifier(SessionExerciseDetailTransition(
            usesZoom: usesZoomTransition,
            sourceID: selectedCard?.zoomTransitionID ?? "session-detail-empty",
            namespace: namespace
        ))
    }

    private func closeDetail() {
        if let close {
            close()
        } else {
            dismiss()
        }
    }

    private func removeExercise(at index: Int) {
        guard cards.indices.contains(index) else { return }

        let card = cards[index]
        if let requestRemoveExercise {
            requestRemoveExercise(card)
            if cards.isEmpty { closeDetail() }
            return
        }
        sessionStore.removeStorage(for: card)
        persistRemovedExercise?(card)
        cards.remove(at: index)

        if cards.isEmpty {
            closeDetail()
            return
        }

        selectedIndex = min(selectedIndex, cards.count - 1)
    }

    private func exercise(for card: AppCardItem) -> Exercise? {
        guard let exerciseID = card.exerciseID else { return nil }
        return exercises.first(where: { $0.id == exerciseID })
    }

    private var recommendationContext: ExerciseRecommendationContext {
        let currentExerciseIDs = Set(cards.compactMap(\.exerciseID))
        return ExerciseRecommendationContext(
            exercises: exercises,
            currentExercises: exercises.filter { currentExerciseIDs.contains($0.id) },
            recentSessions: recentSessions,
            cachedHistory: recommendationHistory,
            weeklyTargets: weeklyTargets
        )
    }

    private func addRecommendedExercise(_ exercise: Exercise) {
        guard !cards.contains(where: { $0.exerciseID == exercise.id }) else { return }

        let card = persistAddedExercise?(exercise.currentSessionLibraryCard)
            ?? exercise.currentSessionLibraryCard
        cards.append(card)
        selectedIndex = cards.count - 1
    }

    private func updateExercise(_ exercise: Exercise, at index: Int) {
        guard cards.indices.contains(index) else { return }

        if let exerciseIndex = exercises.firstIndex(where: { $0.id == exercise.id }) {
            exercises[exerciseIndex] = exercise
        } else {
            exercises.append(exercise)
        }

        let card = cards[index]
        cards[index] = AppCardItem(
            id: card.id,
            exerciseID: exercise.id,
            icon: exercise.workoutIconName,
            title: exercise.name,
            exerciseType: exercise.exerciseType,
            sets: card.sets,
            previousEntries: card.previousEntries,
            image: card.image,
            lastUsed: card.lastUsed
        )
    }
}

private struct SessionExercisePageIndicator: View {
    let cards: [AppCardItem]
    @Binding var selectedIndex: Int
    /// Follows a swipe live; selection itself commits once the page settles.
    var highlightedIndex: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrubStartIndex: Int?
    @State private var lastScrubbedIndex: Int?

    var body: some View {
        let dots = HStack(spacing: 0) {
            ForEach(cards.indices, id: \.self) { index in
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()

                    if reduceMotion {
                        selectedIndex = index
                    } else {
                        withAnimation(.smooth(duration: 0.3, extraBounce: 0)) {
                            selectedIndex = index
                        }
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(index == highlightedIndex
                                ? AppTheme.primaryText
                                : AppTheme.secondaryText.opacity(0.35))
                            .frame(width: 6, height: 6)
                    }
                    .frame(width: 11, height: 18)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Exercise \(index + 1) of \(cards.count), \(cards[index].title)")
                .accessibilityAddTraits(index == highlightedIndex ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .frame(minWidth: 36, minHeight: 24)
        .fixedSize()

        Group {
            if #available(iOS 26.0, *) {
                dots.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                dots
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.7))
            }
        }
        .animation(.smooth(duration: 0.24, extraBounce: 0), value: highlightedIndex)
        .contentShape(Capsule())
        .highPriorityGesture(scrubGesture, including: .all)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Exercise pages")
    }

    private var scrubGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let startIndex = scrubStartIndex ?? selectedIndex
                scrubStartIndex = startIndex

                // Follow the dots: pulling right selects a dot to the right.
                let offset = Int((value.translation.width / 11).rounded())
                let index = min(max(startIndex + offset, 0), cards.count - 1)

                guard index != selectedIndex else { return }

                selectedIndex = index
                if lastScrubbedIndex != index {
                    UISelectionFeedbackGenerator().selectionChanged()
                    lastScrubbedIndex = index
                }
            }
            .onEnded { _ in
                scrubStartIndex = nil
                lastScrubbedIndex = nil
            }
    }
}

private struct SessionDetailBreakTimerButton: View {
    let now: Date
    let breakDurationSeconds: TimeInterval
    let breakEndDate: Date?
    let updateBreakEndDate: (Date?) -> Void

    private var remaining: TimeInterval? {
        breakEndDate.map { $0.timeIntervalSince(now) }
    }

    private var isActive: Bool {
        remaining != nil
    }

    private var isOverdue: Bool {
        (remaining ?? 0) < 0
    }

    private var displayedInterval: TimeInterval {
        isActive ? remaining ?? 0 : breakDurationSeconds
    }

    private var displayedSeconds: Int {
        Int(displayedInterval.rounded(.down))
    }

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            updateBreakEndDate(isActive ? nil : now.addingTimeInterval(breakDurationSeconds))
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isActive ? "timer" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(isOverdue ? Color.red : Color(red: 0.157, green: 0.639, blue: 1))

                Text(Self.breakTimeText(from: displayedInterval))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(isOverdue ? Color.red : AppTheme.primaryText)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: !isOverdue))
                    .animation(.smooth(duration: 0.24, extraBounce: 0), value: displayedSeconds)
                    .lineLimit(1)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(SessionDetailTimerButtonStyle())
        .accessibilityLabel(isActive ? "Stop break timer" : inactiveAccessibilityLabel)
    }

    private var inactiveAccessibilityLabel: String {
        if breakDurationSeconds < 60 {
            return "Start \(Int(breakDurationSeconds)) second break"
        }

        let minutes = breakDurationSeconds / 60
        if minutes.truncatingRemainder(dividingBy: 1) == 0 {
            return "Start \(Int(minutes)) minute break"
        }

        return String(format: "Start %.1f minute break", minutes)
    }

    private static func breakTimeText(from interval: TimeInterval) -> String {
        let totalSeconds = Int(abs(interval).rounded(.down))
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        let prefix = interval < 0 ? "-" : ""
        return "\(prefix)\(minutes):\(String(format: "%02d", seconds))"
    }
}

private struct SessionDetailTimerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.smooth(duration: 0.12, extraBounce: 0), value: configuration.isPressed)
    }
}

struct CurrentSessionDetailPage: View {
    @ObservedObject var sessionStore: WorkoutSessionStore
    var card: AppCardItem
    var exercise: Exercise?
    var authToken: String?
    var namespace: Namespace.ID
    var breakDurationSeconds: TimeInterval?
    var breakEndDate: Date?
    var updateBreakEndDate: ((Date?) -> Void)?
    var persistStorage: ((AppCardItem, WorkoutRowsStorage) -> Void)?
    var recommendationContext: ExerciseRecommendationContext?
    var loadRecommendationHistory: () async -> Void
    var isSessionActive = true
    var index: Int
    var safeArea: EdgeInsets
    var updateExercise: (Exercise) -> Void
    var addRecommendedExercise: (Exercise) -> Void
    var removeExercise: () -> Void
    var dismiss: () -> Void
    @Environment(\.suggestedSetEffectsEnabled) private var pageEffectsEnabled
    @State private var isScrolling = false

    var body: some View {
        ScrollView(.vertical) {
            DetailView(
                card: card,
                sessionStore: sessionStore,
                exercise: exercise,
                authToken: authToken,
                safeArea: safeArea,
                dismiss: dismiss,
                breakDurationSeconds: breakDurationSeconds,
                breakEndDate: breakEndDate,
                updateBreakEndDate: updateBreakEndDate,
                persistStorage: persistStorage,
                updateExercise: updateExercise,
                requestRemoveExercise: removeExercise,
                recommendationContext: recommendationContext,
                requestRecommendationHistory: loadRecommendationHistory,
                addRecommendedExercise: addRecommendedExercise,
                isSessionActive: isSessionActive
            )
            // With DetailView's own 15 pt, the icon sits 20 pt from the top,
            // matching its 20 pt leading inset (15 + 5).
            .padding(.top, safeArea.top + 5)
            .environment(\.suggestedSetEffectsEnabled, pageEffectsEnabled && !isScrolling)
        }
        .scrollClipDisabled()
        .onScrollPhaseChange { _, phase in
            isScrolling = phase != .idle
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.exerciseBackground)
        .ignoresSafeArea(.container, edges: .vertical)
    }
}
