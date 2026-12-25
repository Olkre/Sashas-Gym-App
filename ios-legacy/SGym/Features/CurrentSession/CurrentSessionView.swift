import SwiftUI

struct SessionHeaderDetail: Identifiable {
    let label: String
    let value: String
    var secondaryValue: String?
    var systemImage: String?

    var id: String {
        label
    }
}

private struct SessionMuscleMapSection: View {
    private let mapHeight: CGFloat = 220
    let items: [MuscleUsageSummaryItem]
    let weeklyTargetItems: [WeeklyTargetSessionProgress.ProgressItem]
    var weeklyMuscleUsage: [MuscleUsageSummaryItem]?
    var weeklyTargets: [WeeklyTargetItem] = []
    var onSelectCategory: ((WeeklyTargetSessionProgress.ProgressItem) -> Void)?

    @AppStorage("SashasGym.bodyMapGender") private var bodyMapGender = "male"
    @State private var selectedPage = 0
    @State private var showsWeekMuscleUsage = false

    private var showsWeeklyGoals: Bool { selectedPage == 1 }

    private var currentWeekStart: Date {
        Calendar.current.startOfWeek(containing: Date())
    }

    private var mapItems: [MuscleUsageSummaryItem] {
        if showsWeekMuscleUsage {
            return MuscleUsageSummaryItem.merging(weeklyMuscleUsage ?? [], with: items)
        }
        return items
    }

    private var mapPeriodLabel: String {
        showsWeekMuscleUsage ? "This week" : "This session"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if weeklyTargetItems.isEmpty {
                bodyMapPage
            } else {
                SessionOverviewPager(
                    mapHeight: mapHeight,
                    selectedPage: $selectedPage,
                    mapContent: bodyMapPage,
                    goalsContent: SessionWeeklyGoalsCard(
                        items: weeklyTargetItems,
                        onSelectCategory: onSelectCategory
                    )
                )
                // Page margins travel with the cards; clipping is at screen edges.
                .padding(.horizontal, -20)
            }
        }
        .padding(.bottom, -12)
        .onChange(of: weeklyTargetItems.isEmpty) { _, isEmpty in
            if isEmpty {
                selectedPage = 0
            }
        }
        .sensoryFeedback(.selection, trigger: showsWeeklyGoals)
        .sensoryFeedback(.selection, trigger: showsWeekMuscleUsage)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            showsWeeklyGoals
                ? "Weekly training targets"
                : "Body map for \(mapPeriodLabel.lowercased())"
        )
    }

    private var bodyMapPage: some View {
        ZStack(alignment: .topLeading) {
            MuscleMapCardView(
                items: mapItems,
                weeklyTargets: showsWeekMuscleUsage ? weeklyTargets : nil,
                periodLabel: mapPeriodLabel,
                gender: BodyMapGender(profileValue: bodyMapGender),
                weekStart: showsWeekMuscleUsage ? currentWeekStart : nil,
                onShowCurrentWeek: nil,
                showsMetadata: false,
                diagramHeight: mapHeight,
                cardHeight: mapHeight,
                diagramPadding: 8,
                diagramVerticalOffset: 0,
                showsCardBackground: true
            )

            Button {
                withAnimation(.smooth(duration: 0.35, extraBounce: 0)) {
                    showsWeekMuscleUsage.toggle()
                }
            } label: {
                Label(
                    showsWeekMuscleUsage ? "This session" : "This week",
                    systemImage: showsWeekMuscleUsage
                        ? "figure.strengthtraining.traditional"
                        : "calendar"
                )
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppTheme.primaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(height: 30)
            .modifier(LiquidGlassPillButtonStyle())
            .buttonStyle(.plain)
            .padding(10)
            .accessibilityLabel(
                showsWeekMuscleUsage
                    ? "Show this session body map"
                    : "Show this week's body map"
            )
        }
    }
}

// Keep per-frame progress local to the viewport. The map and goal views are
// supplied as values so swiping does not rebuild their data in the session header.
private struct SessionOverviewPager<MapContent: View, GoalsContent: View>: View {
    let mapHeight: CGFloat
    @Binding var selectedPage: Int
    let mapContent: MapContent
    let goalsContent: GoalsContent

    @State private var scrollPosition = ScrollPosition(x: 0)
    @State private var pageProgress: CGFloat = 0
    @State private var goalsHeight: CGFloat = 220
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var viewportHeight: CGFloat {
        if reduceMotion {
            return selectedPage == 1 ? goalsHeight : mapHeight
        }
        return mapHeight + (goalsHeight - mapHeight) * pageProgress
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    mapContent
                        .frame(width: max(0, viewport.size.width - 40))
                        .padding(.horizontal, 20)
                        .id(0)

                    goalsContent
                        .frame(width: max(0, viewport.size.width - 40))
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { geometry in
                            geometry.size.height
                        } action: { height in
                            guard height > 0, abs(height - goalsHeight) > 0.5 else { return }
                            goalsHeight = height
                        }
                        .padding(.horizontal, 20)
                        .id(1)
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                let width = geometry.containerSize.width
                guard width > 0 else { return 0 }
                let offset = geometry.contentOffset.x + geometry.contentInsets.leading
                return min(1, max(0, offset / width))
            } action: { _, progress in
                // Follow drag, deceleration, reversal and indicator taps with the
                // same scroll position, without a second animation chasing it.
                pageProgress = progress
                let page = Int(progress.rounded())
                if selectedPage != page {
                    selectedPage = page
                }
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.topLeading, for: .alignment)
            // Clip the actual viewport so taller goals never cover the controls.
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
            .clipped()
        }
        .frame(height: viewportHeight)
        .overlay(alignment: .topTrailing) {
            pageIndicator
                // Keep the glass at its existing position while its 44pt touch
                // target extends 4pt horizontally and 10pt vertically around it.
                .padding(.trailing, 26)
        }
    }

    private var pageIndicator: some View {
        let dots = HStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { page in
                Circle()
                    .fill(selectedPage == page ? AppTheme.primaryText : AppTheme.secondaryText.opacity(0.35))
                    .frame(width: 6, height: 6)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .frame(width: 36, height: 24)
        return Button {
            withAnimation(.smooth(duration: 0.35, extraBounce: 0)) {
                scrollPosition.scrollTo(id: selectedPage == 0 ? 1 : 0, anchor: .topLeading)
            }
        } label: {
            Group {
                if #available(iOS 26.0, *) {
                    dots.glassEffect(.regular.interactive(), in: Capsule())
                } else {
                    dots
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.7))
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("session-overview-pagination")
        .accessibilityLabel(selectedPage == 0 ? "Show weekly goals" : "Show body map")
    }
}

private struct SessionWeeklyGoalsCard: View {
    let items: [WeeklyTargetSessionProgress.ProgressItem]
    var onSelectCategory: ((WeeklyTargetSessionProgress.ProgressItem) -> Void)?

    private var sortedItems: [WeeklyTargetSessionProgress.ProgressItem] {
        WeeklyTargetOrdering.sortedProgressItems(items)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("This week's target")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)

            // This small grid must report its exact height to the pager.
            // LazyVGrid can retain an estimated height and leave empty space.
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(Array(stride(from: 0, to: sortedItems.count, by: 2)), id: \.self) { index in
                    GridRow {
                        SessionWeeklyGoalCard(item: sortedItems[index], onSelect: onSelectCategory)
                        if index + 1 < sortedItems.count {
                            SessionWeeklyGoalCard(item: sortedItems[index + 1], onSelect: onSelectCategory)
                        } else {
                            Color.clear
                                .gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
        }
        .padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct SessionWeeklyGoalCard: View {
    let item: WeeklyTargetSessionProgress.ProgressItem
    var onSelect: ((WeeklyTargetSessionProgress.ProgressItem) -> Void)?
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    private var canScrollToCategory: Bool {
        item.id != "all" && onSelect != nil
    }

    private var segmentCount: Int {
        max(1, min(item.targetSets, item.id == "all" ? 20 : 12))
    }

    private var completedFilledCount: Int {
        filledSegments(for: item.completedSets)
    }

    private var totalFilledCount: Int {
        filledSegments(for: item.totalSets)
    }

    private var progressColor: Color {
        let ratio = item.targetSets > 0 ? Double(item.totalSets) / Double(item.targetSets) : 0
        if !ActivityColorSettings.isDefaultColor(higherActivityHex) {
            let shade = 0.82 + min(max(ratio, 0), 1) * 0.18
            return ActivityColorSettings.bodyMapColor(at: shade, from: higherActivityHex)
        }
        if ratio >= 1 { return .green }
        if ratio < 0.33 { return .orange }
        if ratio < 0.55 { return .purple }
        if ratio < 0.8 { return .blue }
        return .cyan
    }

    private var lastSetText: String {
        if item.sessionSets > 0 { return "Today" }
        guard let date = item.lastTrainedDate else { return "" }
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        let daysAgo = max(1, Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 1)
        return "\(daysAgo)d ago"
    }

    private func filledSegments(for setCount: Int) -> Int {
        guard item.targetSets > 0 else { return 0 }
        return min(
            segmentCount,
            Int((Double(setCount) / Double(item.targetSets) * Double(segmentCount)).rounded(.up))
        )
    }

    private func shadeOpacity(for index: Int, filledCount: Int) -> Double {
        switch filledCount - index {
        case 3: 0.15
        case 2: 0.25
        case 1: 0.35
        default: 0
        }
    }

    var body: some View {
        Button {
            guard canScrollToCategory else { return }
            onSelect?(item)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(item.name)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                        if !lastSetText.isEmpty {
                            Text(lastSetText)
                                .font(.system(size: 11, weight: .regular, design: .rounded))
                                .foregroundStyle(AppTheme.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        HStack(spacing: 0) {
                            Text("\(item.totalSets)")
                                .foregroundStyle(AppTheme.primaryText)
                            Text("/\(item.targetSets)")
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .accessibilityLabel("\(item.totalSets) of \(item.targetSets) sets")
                    }
                }

                HStack(spacing: 2) {
                    ForEach(0..<segmentCount, id: \.self) { index in
                        progressSegment(at: index)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!canScrollToCategory)
        .accessibilityHint(canScrollToCategory ? "Shows \(item.name) exercises" : "")
    }

    @ViewBuilder
    private func progressSegment(at index: Int) -> some View {
        let shape = segmentShape(at: index)

        if index < completedFilledCount {
            shape
                .fill(progressColor)
                .overlay {
                    shape
                        .fill(.black.opacity(shadeOpacity(for: index, filledCount: completedFilledCount)))
                }
                .frame(height: 20)
        } else if index < totalFilledCount {
            shape
                .fill(progressColor.opacity(0.42))
                .frame(height: 20)
        } else {
            shape
                .fill(Color.secondary.opacity(0.28))
                .frame(height: 20)
        }
    }

    private func segmentShape(at index: Int) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: .init(
                topLeading: index == 0 ? 8 : 5,
                bottomLeading: index == 0 ? 8 : 5,
                bottomTrailing: index == segmentCount - 1 ? 8 : 5,
                topTrailing: index == segmentCount - 1 ? 8 : 5
            ),
            style: .continuous
        )
    }
}

struct SessionToolbarAction: Identifiable {
    let id = UUID()
    let systemImage: String
    /// When set, the toolbar shows this title instead of only the symbol.
    var title: String? = nil
    let accessibilityLabel: String
    let role: ButtonRole?
    let isDisabled: Bool
    var menuItems: [SessionToolbarMenuItem] = []
    let action: () -> Void
}

struct SessionToolbarMenuItem: Identifiable {
    let id = UUID()
    let title: String
    let systemImage: String
    let role: ButtonRole?
    var submenuItems: [SessionToolbarMenuItem] = []
    let action: () -> Void
}

private enum SessionScrollAnchorID {
    static let addExerciseSection = "add-exercise-section"

    static func addExerciseCategory(_ title: String) -> String {
        "add-exercise-\(title)"
    }
}

struct CurrentSessionView: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    private static let searchResultColumns = Array(
        repeating: GridItem(.flexible(minimum: 0), spacing: 6, alignment: .top),
        count: 3
    )

    @State private var exerciseBlurViewportHeight: CGFloat = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var exerciseBarClearance: CGFloat = 8
    @ScaledMetric(relativeTo: .body) private var exerciseCatalogBottomPadding: CGFloat = 160
    @ObservedObject var sessionStore: WorkoutSessionStore
    var namespace: Namespace.ID
    var embedsInNavigationStack = true
    var showsDismissButton = false
    var showsFinishButton = true
    var allowsAddingExercises = true
    var isSessionActive = true
    var sessionStartDate: Date?
    var sessionEndDate: Date?
    var breakDurationSeconds: TimeInterval = 180
    var breakEndDate: Date?
    var updateBreakEndDate: ((Date?) -> Void)?
    var updateSessionDate: ((Date) -> Void)?
    var updateSessionStartDate: ((Date) -> Void)?
    var updateSessionEndDate: ((Date) -> Void)?
    var isEditingCompletedSession = false
    @State private var exercises: [Exercise]
    var authToken: String?
    var refreshAuthToken: (() async -> String?)?
    var userID: String?
    var bodyMapGender: BodyMapGender = .male
    var title = "New Session"
    var headerDetails: [SessionHeaderDetail] = []
    var sessionMuscleUsage: [MuscleUsageSummaryItem]?
    var weeklyMuscleUsage: [MuscleUsageSummaryItem]?
    var recentSessions: [RecentSession] = []
    var weeklyTargets: [WeeklyTargetItem] = []
    var contentBottomPadding: CGFloat = 20
    var showsHeaderOverviewCard = false
    var usesLandscapeColumns = false
    var sessionImageURL: String? = nil
    var isUploadingSessionImage = false
    var onAddSessionPhoto: (() -> Void)? = nil
    var onRemoveSessionPhoto: (() -> Void)? = nil
    var trailingToolbarActions: [SessionToolbarAction] = []
    var summary: SessionSummaryData?
    var isSummaryRestartEnabled = true
    var onSummaryDone: () -> Void = {}
    var onSummaryRestart: () -> Void = {}
    var onSummaryBack: () -> Void = {}
    var finish: () -> Void = {}
    var persistAddedExercise: ((AppCardItem) -> AppCardItem?)?
    var persistRemovedExercise: ((AppCardItem) -> Void)?
    var persistStorage: ((AppCardItem, WorkoutRowsStorage) -> Void)?
    var importPlannedWorkout: (([PlannedWorkoutPlanExercise]) -> PlannedWorkoutApplication)?
    @State private var navigationPath: [Int] = []
    @State private var endConfirmation = SessionEndConfirmation()
    @State private var detailPresentation = SessionExerciseDetailPresentation(style: .sheet)
    @State private var transitionFallbackIndex: Int?
    @State private var detailTransitionSetSummaries: [AppCardItem.ID: [ExerciseSetSummary]] = [:]
    @State private var clearTransitionFallbackTask: Task<Void, Never>?
    @State private var sessionCards: [AppCardItem]
    @State private var sessionCardHeights: [AppCardItem.ID: CGFloat] = [:]
    @State private var exerciseSearchText = ""
    @State private var catalogSource: SessionCatalogSource?
    @State private var catalogDataRevision: SessionCatalogDataKey?
    @State private var appliedCatalogQuery = ""
    @State private var catalogPages: [ExerciseFilterScope: SessionCatalogPageSnapshot] = [:]
    @State private var catalogRecommendations: [ExerciseFilterScope: [(recommendation: ExerciseRecommendation, card: AppCardItem)]] = [:]
    @State private var isExerciseSearchPresented = false
    @State private var exerciseSearchScope: ExerciseFilterScope = .all
    @State private var exerciseFilterMode: ExerciseFilterMode = .types
    @AppStorage("SashasGym.sessionExerciseTypeScope") private var savedExerciseTypeScopeID = "type-Machine"
    @State private var exercisePageProgress = ExercisePageProgress()
    @AppStorage("SashasGym.sessionExerciseSortOrder") private var exerciseSortOrderRaw = ExerciseLibrarySortOrder.weeklyTarget.rawValue
    @State private var showsCreateExerciseSheet = false
    @State private var showsCoachSheet = false
    @State private var exerciseNameToCreate = ""
    @State private var recentExercisesFromOthers: [RecentExerciseFromOther] = []
    @State private var recommendationHistory: [ExerciseRecommendationHistorySession] = []
    @State private var hasLoadedRecommendationHistory = false
    @State private var activationDataByExerciseID: [String: [ExerciseMuscleActivation]] = [:]
    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    init(
        sessionStore: WorkoutSessionStore,
        namespace: Namespace.ID,
        cards: [AppCardItem] = [],
        embedsInNavigationStack: Bool = true,
        showsDismissButton: Bool = false,
        showsFinishButton: Bool = true,
        allowsAddingExercises: Bool = true,
        isSessionActive: Bool = true,
        sessionStartDate: Date? = nil,
        sessionEndDate: Date? = nil,
        breakDurationSeconds: TimeInterval = 180,
        breakEndDate: Date? = nil,
        updateBreakEndDate: ((Date?) -> Void)? = nil,
        updateSessionDate: ((Date) -> Void)? = nil,
        updateSessionStartDate: ((Date) -> Void)? = nil,
        updateSessionEndDate: ((Date) -> Void)? = nil,
        isEditingCompletedSession: Bool = false,
        exercises: [Exercise] = [],
        authToken: String? = nil,
        refreshAuthToken: (() async -> String?)? = nil,
        userID: String? = nil,
        bodyMapGender: BodyMapGender = .male,
        title: String = "New Session",
        headerDetails: [SessionHeaderDetail] = [],
        sessionMuscleUsage: [MuscleUsageSummaryItem]? = nil,
        weeklyMuscleUsage: [MuscleUsageSummaryItem]? = nil,
        recentSessions: [RecentSession] = [],
        weeklyTargets: [WeeklyTargetItem] = [],
        contentBottomPadding: CGFloat = 20,
        trailingToolbarActions: [SessionToolbarAction] = [],
        summary: SessionSummaryData? = nil,
        isSummaryRestartEnabled: Bool = true,
        onSummaryDone: @escaping () -> Void = {},
        onSummaryRestart: @escaping () -> Void = {},
        onSummaryBack: @escaping () -> Void = {},
        showsHeaderOverviewCard: Bool = false,
        usesLandscapeColumns: Bool = false,
        sessionImageURL: String? = nil,
        isUploadingSessionImage: Bool = false,
        onAddSessionPhoto: (() -> Void)? = nil,
        onRemoveSessionPhoto: (() -> Void)? = nil,
        finish: @escaping () -> Void = {},
        persistAddedExercise: ((AppCardItem) -> AppCardItem?)? = nil,
        persistRemovedExercise: ((AppCardItem) -> Void)? = nil,
        persistStorage: ((AppCardItem, WorkoutRowsStorage) -> Void)? = nil,
        importPlannedWorkout: (([PlannedWorkoutPlanExercise]) -> PlannedWorkoutApplication)? = nil
    ) {
        self.sessionStore = sessionStore
        self.namespace = namespace
        self.embedsInNavigationStack = embedsInNavigationStack
        self.showsDismissButton = showsDismissButton
        self.showsFinishButton = showsFinishButton
        self.allowsAddingExercises = allowsAddingExercises
        self.isSessionActive = isSessionActive
        self.sessionStartDate = sessionStartDate
        self.sessionEndDate = sessionEndDate
        self.breakDurationSeconds = breakDurationSeconds
        self.breakEndDate = breakEndDate
        self.updateBreakEndDate = updateBreakEndDate
        self.updateSessionDate = updateSessionDate
        self.updateSessionStartDate = updateSessionStartDate
        self.updateSessionEndDate = updateSessionEndDate
        self.isEditingCompletedSession = isEditingCompletedSession
        _exercises = State(initialValue: exercises)
        self.authToken = authToken
        self.refreshAuthToken = refreshAuthToken
        self.userID = userID
        self.bodyMapGender = bodyMapGender
        self.title = title
        self.headerDetails = headerDetails
        self.sessionMuscleUsage = sessionMuscleUsage
        self.weeklyMuscleUsage = weeklyMuscleUsage
        self.recentSessions = recentSessions
        self.weeklyTargets = weeklyTargets
        self.contentBottomPadding = contentBottomPadding
        self.trailingToolbarActions = trailingToolbarActions
        self.summary = summary
        self.isSummaryRestartEnabled = isSummaryRestartEnabled
        self.onSummaryDone = onSummaryDone
        self.onSummaryRestart = onSummaryRestart
        self.onSummaryBack = onSummaryBack
        self.showsHeaderOverviewCard = showsHeaderOverviewCard
        self.usesLandscapeColumns = usesLandscapeColumns
        self.sessionImageURL = sessionImageURL
        self.isUploadingSessionImage = isUploadingSessionImage
        self.onAddSessionPhoto = onAddSessionPhoto
        self.onRemoveSessionPhoto = onRemoveSessionPhoto
        self.finish = finish
        self.persistAddedExercise = persistAddedExercise
        self.persistRemovedExercise = persistRemovedExercise
        self.persistStorage = persistStorage
        self.importPlannedWorkout = importPlannedWorkout
        _sessionCards = State(initialValue: cards)
    }

    private var exerciseLibraryCards: [AppCardItem] {
        guard !exercises.isEmpty else {
            return otherExerciseCards
        }

        return exercises.map(\.currentSessionLibraryCard)
    }

    private var exerciseSortOrder: ExerciseLibrarySortOrder {
        ExerciseLibrarySortOrder(rawValue: exerciseSortOrderRaw) ?? .weeklyTarget
    }

    private var exercisesByID: [String: Exercise] {
        Dictionary(uniqueKeysWithValues: exercises.map { ($0.id, $0) })
    }

    private var sessionWeeklyTargetCounts: [String: Int] {
        WeeklyTargetSessionProgress.sessionSetCounts(
            sessionCards: sessionCards,
            sessionStore: sessionStore,
            exercisesByID: exercisesByID
        )
    }

    private var displayedWeeklyTargetProgress: [WeeklyTargetSessionProgress.ProgressItem] {
        WeeklyTargetSessionProgress.progressItems(
            base: weeklyTargets,
            sessionCountsByCategory: sessionWeeklyTargetCounts
        )
    }

    private var displayedWeeklyTargets: [WeeklyTargetItem] {
        WeeklyTargetSessionProgress.mergedWeeklyTargetItems(
            base: weeklyTargets,
            sessionCountsByCategory: sessionWeeklyTargetCounts
        )
    }

    @MainActor
    private var catalogRequest: SessionCatalogRequest {
        let scopes = exerciseFilterScopes
        let selectedIndex = scopes.firstIndex(of: exerciseSearchScope) ?? 0
        // Prepare visible destinations first, then warm every remaining scope.
        // A second swipe must not wait for selection to schedule its catalog.
        let neighbors = scopes.enumerated().compactMap { index, scope in
            abs(index - selectedIndex) == 1 ? scope : nil
        }
        let priorityScopes = [exerciseSearchScope] + neighbors
        let preparedScopes = priorityScopes + scopes.filter { !priorityScopes.contains($0) }
        let history = recentSessions.map {
            SessionCatalogDataKey.HistoryKey(id: $0.id, startedAt: $0.startedAt, exerciseIDs: $0.exercises.map(\.exerciseId))
        } + recommendationHistory.map {
            SessionCatalogDataKey.HistoryKey(id: $0.id, startedAt: $0.startedAt, exerciseIDs: $0.exerciseIds)
        }
        return SessionCatalogRequest(
            data: SessionCatalogDataKey(
                userID: userID, exercises: exercises.map { SessionCatalogDataKey.ExerciseKey($0) },
                cards: sessionCards.map { SessionCatalogDataKey.CardKey($0) }, history: history,
                targets: displayedWeeklyTargets, peers: recentExercisesFromOthers.map { SessionCatalogDataKey.PeerKey($0) },
                sortOrder: exerciseSortOrderRaw
            ),
            isEnabled: allowsAddingExercises, query: trimmedExerciseSearchText, scopes: preparedScopes
        )
    }

    /// Tasks own all catalog work. View evaluation reads completed snapshots.
    /// SwiftUI cancels obsolete requests; results are checked after every yield.
    private func refreshCatalog(_ request: SessionCatalogRequest) async {
        guard request.isEnabled else { return }
        do {
            if !request.query.isEmpty, request.query != appliedCatalogQuery {
                try await Task.sleep(for: .milliseconds(100))
            } else {
                await Task.yield()
            }
            try Task.checkCancellation()
            if catalogDataRevision != request.data {
                catalogSource = SessionCatalogSource(exercises: exercises, sessionCards: sessionCards)
                // Same-owner cards remain visible until each fresh snapshot is
                // ready. Account changes still discard the previous owner’s data.
                if catalogDataRevision?.userID != request.data.userID { catalogPages = [:] }
                catalogRecommendations = [:]
                catalogDataRevision = request.data
            }
            guard let source = catalogSource else { return }
            let query = ExerciseSearchMatcher.PreparedText(request.query)
            for scope in request.scopes {
                try Task.checkCancellation()
                if let cached = catalogPages[scope], cached.data == request.data, cached.query == request.query {
                    continue
                }
                let groups = source.groups(scope: scope, query: query, order: exerciseSortOrder, targets: request.data.targets)
                let recentCards = source.recentCards(scope: scope, query: query, peers: recentExercisesFromOthers)
                var recommendations = catalogRecommendations[scope] ?? []
                if request.query.isEmpty, catalogRecommendations[scope] == nil {
                    recommendations = source.recommendations(scope: scope, sessions: recentSessions,
                                                            history: recommendationHistory, targets: request.data.targets)
                    catalogRecommendations[scope] = recommendations
                }
                try Task.checkCancellation()
                catalogPages[scope] = SessionCatalogPageSnapshot(data: request.data, query: request.query,
                                                                groups: groups, recentCards: recentCards,
                                                                recommendations: recommendations)
                appliedCatalogQuery = request.query
                await Task.yield()
            }
        } catch is CancellationError {
            // An edited query or data revision owns the next refresh.
        } catch {
            assertionFailure("Unexpected catalog refresh failure: \(error)")
        }
    }

    private var exerciseFilterScopes: [ExerciseFilterScope] {
        exerciseFilterScopes(for: exerciseFilterMode)
    }

    private func matchesExerciseScope(_ exerciseType: String?, muscleName: String? = nil, scope: ExerciseFilterScope? = nil) -> Bool {
        let filter = scope ?? exerciseSearchScope
        return (filter.typeValue == nil || exerciseType == filter.typeValue)
            && (filter.muscleName == nil || muscleName == filter.muscleName)
    }

    private var trimmedExerciseSearchText: String {
        exerciseSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canCreateExerciseFromSearch: Bool {
        guard authToken != nil, !trimmedExerciseSearchText.isEmpty else { return false }

        let names = exercises.isEmpty ? otherExerciseCards.map(\.title) : exercises.map(\.name)
        return !names.contains {
            $0.compare(
                trimmedExerciseSearchText,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) == .orderedSame
        }
    }

    private var detailTransitionIndex: Int {
        detailPresentation.activeIndex ?? transitionFallbackIndex ?? 0
    }

    /// Completed-session reviews receive the precise, activation-weighted
    /// payload from the server. During an active session, calculate the same
    /// per-muscle weighting from the selected exercises' activation data.
    private var displayedSessionMuscleUsage: [MuscleUsageSummaryItem]? {
        if let sessionMuscleUsage {
            return sessionMuscleUsage
        }

        guard isSessionActive else { return nil }

        let exercisesByID = Dictionary(uniqueKeysWithValues: exercises.map { ($0.id, $0) })
        let entries = sessionCards.flatMap { card -> [(muscle: String, exercise: String, sets: Int, weightedSets: Double)] in
            guard let exerciseID = card.exerciseID,
                  let exercise = exercisesByID[exerciseID] else {
                return []
            }

            let setCount = sessionStore.currentSets(for: card).count
            guard setCount > 0 else { return [] }

            let activations = activationDataByExerciseID[exerciseID] ?? exercise.muscleActivations
            if let activations, !activations.isEmpty {
                return activations.map {
                    (
                        muscle: $0.muscleName,
                        exercise: exercise.name,
                        sets: setCount,
                        weightedSets: Double(setCount) * max(0, min($0.activationPercent, 100)) / 100
                    )
                }
            }

            let categories = exercise.categories.isEmpty
                ? [exercise.primaryMuscleCategoryName].compactMap { $0 }
                : exercise.categories
            return categories.map {
                (muscle: $0, exercise: exercise.name, sets: setCount, weightedSets: Double(setCount))
            }
        }

        // Keep the body map visible while a new session has no exercises yet.
        // MuscleMapCardView renders an empty usage array as the neutral anatomy.
        guard !entries.isEmpty else { return [] }

        return Dictionary(grouping: entries) { $0.muscle.lowercased() }
            .map { key, entries in
                MuscleUsageSummaryItem(
                    id: key,
                    name: entries[0].muscle,
                    sets: entries.reduce(0) { $0 + $1.sets },
                    activationWeightedSets: entries.reduce(0) { $0 + $1.weightedSets },
                    exercises: entries.map {
                        MuscleUsageExerciseSummary(name: $0.exercise, sets: Double($0.sets))
                    }
                )
            }
            .sorted { ($0.activationWeightedSets ?? Double($0.sets)) > ($1.activationWeightedSets ?? Double($1.sets)) }
    }

    private var shouldShowSessionHeader: Bool {
        !headerDetails.isEmpty || !isSessionActive || displayedSessionMuscleUsage == nil
    }

    private func navigateToCard(at index: Int) {
        switch detailPresentation.style {
        case .smoothSheet, .sheet:
            detailPresentation.presentSheet(at: index)
        case .current:
            detailPresentation.activeIndex = index
            transitionFallbackIndex = index
            captureDetailTransitionSetSummaries()
        case .push:
            detailPresentation.activeIndex = index
        case .fade:
            withAnimation(.snappy(duration: 0.18)) {
                detailPresentation.activeIndex = index
            }
        }
    }

    private func captureDetailTransitionSetSummaries() {
        detailTransitionSetSummaries = Dictionary(
            uniqueKeysWithValues: sessionCards.map { card in
                (card.id, sessionStore.currentSets(for: card))
            }
        )
    }

    private func clearDetailTransitionState() {
        detailTransitionSetSummaries = [:]
    }

    private func displayedCurrentSets(for card: AppCardItem) -> [ExerciseSetSummary] {
        if detailPresentation.activeIndex != nil, let frozenSets = detailTransitionSetSummaries[card.id] {
            return frozenSets
        }

        return sessionStore.currentSets(for: card)
    }

    private func sessionCardButton(index: Int, card: AppCardItem) -> some View {
        CurrentSessionCardButton(
            card: card,
            currentSets: displayedCurrentSets(for: card),
            plannedSuggestions: sessionStore.currentPlannedSuggestions(for: card),
            index: index,
            cardCount: sessionCards.count,
            namespace: namespace,
            showsTransitionFallback: transitionFallbackIndex == index,
            usesZoomTransition: detailPresentation.style == .current,
            navigate: { navigateToCard(at: index) }
        )
    }

    private var allowsRemovingSessionExercises: Bool {
        allowsAddingExercises
    }

    /// The nested List needs an explicit height, but wrapped set summaries can
    /// exceed the 67pt minimum. Measure each card and include its 4pt row insets.
    private static let sessionCardListRowHeight: CGFloat = 71

    private var sessionCardsListHeight: CGFloat {
        sessionCards.reduce(CGFloat.zero) { height, card in
            height + max(Self.sessionCardListRowHeight, (sessionCardHeights[card.id] ?? 67) + 4)
        }
    }

    @ViewBuilder
    private var sessionCardsView: some View {
        if sessionCards.isEmpty {
            EmptySessionStateView()
                .padding(.horizontal, 20)
                .padding(.top, 12)
        } else if allowsRemovingSessionExercises {
            List {
                ForEach(Array(sessionCards.enumerated()), id: \.element.id) { index, card in
                    sessionCardButton(index: index, card: card)
                        .padding(.horizontal, 20)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.height
                        } action: { height in
                            guard height > 0, abs(height - (sessionCardHeights[card.id] ?? 0)) > 0.5 else { return }
                            sessionCardHeights[card.id] = height
                        }
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                .onDelete(perform: removeSessionCards)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .listSectionSpacing(0)
            .contentMargins(.vertical, 0, for: .scrollContent)
            .environment(\.defaultMinListRowHeight, 67)
            .frame(height: sessionCardsListHeight, alignment: .top)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(sessionCards.enumerated()), id: \.element.id) { index, card in
                    sessionCardButton(index: index, card: card)
                }
            }
        }
    }

    private func scheduleExerciseRemoval(_ card: AppCardItem, at index: Int) {
        sessionStore.exerciseRemoval.schedule(id: card.id, name: card.title, commit: {
            persistRemovedExercise?(card)
            sessionStore.removeStorage(for: card)
        }, restore: {
            guard !sessionCards.contains(where: { $0.id == card.id }) else { return }
            sessionCards.insert(card, at: min(index, sessionCards.count))
        })
    }

    private func finishAfterRemovals() {
        sessionStore.exerciseRemoval.commit()
        finish()
    }

    private func removeSessionCards(at offsets: IndexSet) {
        removeSessionCards(at: offsets, closingDetail: true)
    }

    private func removeSessionCards(at offsets: IndexSet, closingDetail: Bool) {
        let ordered = offsets.sorted(by: >)
        guard !ordered.isEmpty else { return }

        WorkoutHaptics.selection()
        withAnimation(.snappy(duration: 0.22)) {
            for index in ordered {
                guard sessionCards.indices.contains(index) else { continue }
                let card = sessionCards[index]
                scheduleExerciseRemoval(card, at: index)
                sessionCards.remove(at: index)

                if let activeIndex = detailPresentation.activeIndex {
                    if activeIndex == index {
                        if closingDetail || sessionCards.isEmpty {
                            detailPresentation.finishSheetDismissal()
                            navigationPath = []
                        } else {
                            detailPresentation.select(min(index, sessionCards.count - 1), cardCount: sessionCards.count)
                        }
                    } else if activeIndex > index {
                        detailPresentation.activeIndex = activeIndex - 1
                    }
                }

                if let transitionFallbackIndex {
                    if transitionFallbackIndex == index {
                        self.transitionFallbackIndex = nil
                    } else if transitionFallbackIndex > index {
                        self.transitionFallbackIndex = transitionFallbackIndex - 1
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var completedSessionMuscleMap: some View {
        if !isSessionActive, let displayedSessionMuscleUsage {
            SessionMuscleMapSection(
                items: displayedSessionMuscleUsage,
                weeklyTargetItems: [],
                weeklyMuscleUsage: weeklyMuscleUsage,
                weeklyTargets: displayedWeeklyTargets
            )
        }
    }

    var body: some View {
        if embedsInNavigationStack {
            NavigationStack(path: $navigationPath) {
                content
                    .navigationDestination(
                        isPresented: Binding(
                            get: { summary != nil },
                            set: { isPresented in
                                if !isPresented, isSummaryRestartEnabled {
                                    onSummaryBack()
                                }
                            }
                        )
                    ) {
                        if let summary {
                            SessionSummaryView(
                                summary: summary,
                                done: onSummaryDone,
                                restart: onSummaryRestart,
                                isRestartEnabled: isSummaryRestartEnabled,
                                embedsInNavigationStack: false
                            )
                            .navigationTransition(.zoom(sourceID: WorkoutSessionControlStrip.summaryZoomID, in: namespace))
                        }
                    }
            }
            .onChange(of: summary?.id) { oldID, newID in
                if oldID != nil, newID == nil {
                    endConfirmation.cancel()
                }
            }
        } else {
            content
        }
    }

    private var landscapeSessionColumns: some View {
        HStack(alignment: .top, spacing: 24) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 15)
                    if shouldShowSessionHeader {
                        CurrentSessionHeaderSection(
                            title: title,
                            headerDetails: headerDetails,
                            showsHeaderOverviewCard: showsHeaderOverviewCard,
                            showsTitle: true,
                            sessionImageURL: sessionImageURL,
                            isUploadingSessionImage: isUploadingSessionImage,
                            onAddSessionPhoto: onAddSessionPhoto,
                            onRemoveSessionPhoto: onRemoveSessionPhoto
                        )
                    }
                    completedSessionMuscleMap
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.hidden)

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 15).padding(.bottom, 14)
                    sessionCardsView
                }
                .padding(.bottom, 120)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var sessionExerciseContent: some View {
        if usesLandscapeColumns && !isSessionActive {
            landscapeSessionColumns
        } else {
            if shouldShowSessionHeader {
                CurrentSessionHeaderSection(
                    title: title,
                    headerDetails: headerDetails,
                    showsHeaderOverviewCard: showsHeaderOverviewCard,
                    showsTitle: !isSessionActive || displayedSessionMuscleUsage == nil,
                    sessionImageURL: sessionImageURL,
                    isUploadingSessionImage: isUploadingSessionImage,
                    onAddSessionPhoto: onAddSessionPhoto,
                    onRemoveSessionPhoto: onRemoveSessionPhoto
                )
            }
            sessionCardsView
                .padding(.horizontal, allowsRemovingSessionExercises ? -20 : 0)
                .padding(.top, 12)
            completedSessionMuscleMap
        }
    }

    @ToolbarContentBuilder
    private var currentSessionToolbar: some ToolbarContent {
            if isSessionActive, userID != nil, refreshAuthToken != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsCoachSheet = true
                    } label: {
                        Image(systemName: "sparkles.rectangle.stack")
                    }
                    .accessibilityLabel("Ask AI Coach about this workout")
                }
            }

            if allowsAddingExercises {
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        exerciseFilterMode = exerciseFilterMode == .types ? .muscles : .types
                        exerciseSearchScope = .all
                        exercisePageProgress.position = 0
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease")
                    }
                    .accessibilityLabel(exerciseFilterMode == .types ? "Filter by muscles" : "Filter by exercise types")
                    .accessibilityValue(exerciseFilterMode == .types ? "Exercise types" : "Muscle categories")
                }
                ToolbarSpacer(.fixed, placement: .bottomBar)
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }

            if allowsAddingExercises, authToken != nil, !isEditingCompletedSession {
                ToolbarSpacer(.fixed, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        presentCreateExercise()
                    } label: {
                        Image("SessionAddExercise")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 24, height: 24)
                    }
                    .accessibilityLabel("Create exercise")
                }
            }

            if showsDismissButton {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        sessionStore.exerciseRemoval.commit()
                        dismiss()
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                }

                if !trailingToolbarActions.isEmpty {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        ForEach(trailingToolbarActions) { toolbarAction in
                            if toolbarAction.menuItems.isEmpty {
                                Button(role: toolbarAction.role, action: toolbarAction.action) {
                                    if let title = toolbarAction.title {
                                        Text(title)
                                            .font(.body.weight(.semibold))
                                    } else {
                                        Image(systemName: toolbarAction.systemImage)
                                    }
                                }
                                .accessibilityLabel(toolbarAction.accessibilityLabel)
                                .disabled(toolbarAction.isDisabled)
                            } else {
                                Menu {
                                    ForEach(toolbarAction.menuItems) { menuItem in
                                        if menuItem.submenuItems.isEmpty {
                                            Button(role: menuItem.role, action: menuItem.action) {
                                                Label(menuItem.title, systemImage: menuItem.systemImage)
                                            }
                                        } else {
                                            Menu {
                                                ForEach(menuItem.submenuItems) { submenuItem in
                                                    Button(role: submenuItem.role, action: submenuItem.action) {
                                                        Label(submenuItem.title, systemImage: submenuItem.systemImage)
                                                    }
                                                }
                                            } label: {
                                                Label(menuItem.title, systemImage: menuItem.systemImage)
                                            }
                                        }
                                    }
                                } label: {
                                    Image(systemName: toolbarAction.systemImage)
                                }
                                .accessibilityLabel(toolbarAction.accessibilityLabel)
                                .disabled(toolbarAction.isDisabled)
                            }
                        }
                    }
                }

                if showsFinishButton && updateBreakEndDate == nil && trailingToolbarActions.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Finish") {
                            finishAfterRemovals()
                        }
                        .font(.headline)
                    }
                }
            }

    }

    private var content: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 12) {
                if let updateBreakEndDate, showsFinishButton {
                    WorkoutSessionControlStrip(
                        namespace: namespace,
                        confirmation: endConfirmation,
                        sessionStartDate: sessionStartDate,
                        sessionEndDate: sessionEndDate,
                        breakDurationSeconds: breakDurationSeconds,
                        breakEndDate: breakEndDate,
                        updateBreakEndDate: updateBreakEndDate,
                        updateSessionDate: updateSessionDate,
                        updateSessionStartDate: updateSessionStartDate,
                        updateSessionEndDate: updateSessionEndDate,
                        isEditingCompletedSession: isEditingCompletedSession,
                        finish: finishAfterRemovals
                    )
                }

                if isSessionActive, let displayedSessionMuscleUsage {
                    SessionMuscleMapSection(
                        items: displayedSessionMuscleUsage,
                        weeklyTargetItems: displayedWeeklyTargetProgress,
                        weeklyMuscleUsage: weeklyMuscleUsage,
                        weeklyTargets: displayedWeeklyTargets,
                        onSelectCategory: allowsAddingExercises
                            ? { item in scrollToAddExerciseCategory(item, proxy: proxy) }
                            : nil
                    )
                }

                sessionExerciseContent

                if allowsAddingExercises {
                    ExerciseTypeResultsPager(
                        selection: $exerciseSearchScope,
                        progress: exercisePageProgress,
                        scopes: exerciseFilterScopes
                    ) { scope in
                        exerciseTypeResults(for: scope)
                    }
                    .padding(.horizontal, -20)
                    .id(exerciseFilterMode)
                    .id(SessionScrollAnchorID.addExerciseSection)
                }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
                .padding(.top, verticalSizeClass == .compact && usesLandscapeColumns ? 0 : 4)
                // Allow the final cards to scroll above the floating chips and search.
                .padding(.bottom, max(contentBottomPadding, allowsAddingExercises ? exerciseCatalogBottomPadding : 20))
            }
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.height
            } action: { height in
                exerciseBlurViewportHeight = height
            }
            .scrollEdgeEffectHidden(allowsAddingExercises, for: .bottom)
            // Native iOS floating search chrome lets scroll content extend under
            // the bar. Reserve a separate viewport strip, not just extra content
            // padding (which protects only the final row).
            .padding(.bottom, allowsAddingExercises ? exerciseBarClearance : 0)
            // Cover the complete viewport, including the content clearance.
            .overlay(alignment: .bottom) {
                if allowsAddingExercises {
                    SessionExerciseBottomBackdrop()
                        .frame(height: min(SessionExerciseBottomBlur.height, exerciseBlurViewportHeight))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // Render exercise cards beneath the native bottom search controls.
            // The hidden bar background can then reveal actual scroll content.
            .ignoresSafeArea(.container, edges: allowsAddingExercises ? .bottom : [])
            .coordinateSpace(name: "session-scroll")
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .named("session-scroll"))
                    .onEnded { value in
                        if !endConfirmation.buttonFrame.contains(value.location) {
                            endConfirmation.cancel()
                        }
                    }
            )
            .scrollIndicators(.hidden)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(authToken ?? "guest")-\(exercises.map(\.id).joined(separator: ","))") {
            await loadActivationDataIfNeeded()
        }
        .task(id: catalogRequest) {
            await refreshCatalog(catalogRequest)
        }
        .modifier(CurrentSessionSearchModifier(
            text: $exerciseSearchText,
            isPresented: $isExerciseSearchPresented,
            scope: $exerciseSearchScope,
            progress: exercisePageProgress,
            scopes: exerciseFilterScopes,
            isEnabled: allowsAddingExercises
        ))
        .onAppear {
            guard exerciseFilterMode == .types else { return }
            let scopes = ExerciseFilterScope.types
            let restoredScope = scopes.first { $0.id == savedExerciseTypeScopeID } ?? .all
            exerciseSearchScope = restoredScope
            exercisePageProgress.position = CGFloat(scopes.firstIndex(of: restoredScope) ?? 0)
        }
        .onChange(of: exerciseSearchScope) { _, scope in
            guard exerciseFilterMode == .types else { return }
            savedExerciseTypeScopeID = scope.id
        }
        .toolbar {
            currentSessionToolbar
        }
        .background(AppTheme.dashboardBackground.ignoresSafeArea())
        .overlay {
            SessionExerciseDetailPresenter(
                presentation: detailPresentation,
                close: closeExerciseDetail,
                detail: { exerciseDetail }
            )
        }
        .overlay {
            if detailPresentation.isFadePresented {
                exerciseDetail
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            SessionExerciseRemovalBanner(removal: sessionStore.exerciseRemoval)
                .padding(.horizontal, 16)
                .padding(.bottom, allowsAddingExercises ? 164 : 16)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { sessionStore.exerciseRemoval.commit() }
        }
        .onDisappear {
            // A full-screen exercise cover can hide this view without leaving
            // the workout. Its Undo window remains available in the cover.
            if detailPresentation.activeIndex == nil { sessionStore.exerciseRemoval.commit() }
        }
        .onChange(of: navigationPath) { oldValue, newValue in
            clearTransitionFallbackTask?.cancel()

            if let pushedIndex = newValue.last {
                detailPresentation.activeIndex = pushedIndex
                transitionFallbackIndex = pushedIndex
                captureDetailTransitionSetSummaries()
                return
            }

            guard let poppedIndex = oldValue.last else { return }

            transitionFallbackIndex = detailPresentation.activeIndex ?? poppedIndex
            detailPresentation.activeIndex = nil
            clearDetailTransitionState()
            clearTransitionFallbackTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))

                guard !Task.isCancelled, navigationPath.isEmpty else { return }

                transitionFallbackIndex = nil
            }
        }
        .onReceive(sessionStore.$externallyAddedCards, perform: handleExternallyAddedCards)
        .task(id: authToken ?? "guest") {
            await loadRecentExercisesFromOthers()
        }
        .sheet(isPresented: $showsCreateExerciseSheet) {
            if let authToken {
                CreateExerciseSheet(authToken: authToken, initialName: exerciseNameToCreate) { exercise in
                    upsertExercise(exercise)
                    addExercise(exercise.currentSessionLibraryCard)
                }
                .id(exerciseNameToCreate)
            }
        }
        .navigationDestination(isPresented: $showsCoachSheet) {
            coachDestination
        }
    }

    @ViewBuilder
    private var coachDestination: some View {
        if let userID, let refreshAuthToken {
            CoachChatView(
                authToken: authToken,
                refreshAuthToken: refreshAuthToken,
                userID: userID,
                bodyMapGender: bodyMapGender,
                sessionContext: coachSessionContext,
                onAddExercise: addRecommendedExercise,
                hasActiveUnfinishedWorkout: isSessionActive,
                onAddPlannedWorkout: importPlannedWorkout == nil ? nil : { plan in
                    applyImportedPlannedWorkout(plan)
                },
                onOpenCurrentSession: { showsCoachSheet = false },
                exercises: exercises
            )
        }
    }

    private func handleExternallyAddedCards(_ cards: [AppCardItem]) {
        let existingExerciseIDs = Set(sessionCards.map(\.exerciseID))
        let newCards = cards.filter { !existingExerciseIDs.contains($0.exerciseID) }
        sessionCards.append(contentsOf: newCards)
    }

    private var coachSessionContext: String {
        let names = sessionCards.map(\.title)
        let completedWork = sessionCards.compactMap { card -> String? in
            let sets = sessionStore.currentSets(for: card)
            guard !sets.isEmpty else { return nil }
            let details = sets.prefix(6).map { "\($0.reps) reps @ \($0.weight)" }.joined(separator: ", ")
            return "\(card.title): \(sets.count) recorded set(s) [\(details)]"
        }
        let weeklyWork = (weeklyMuscleUsage ?? [])
            .sorted { $0.sets > $1.sets }
            .prefix(12)
            .map { item in
                let weighted = item.activationWeightedSets.map { String(format: "%.1f", $0) } ?? "n/a"
                return "\(item.name): \(item.sets) sets, weighted \(weighted)"
            }
        let preferredExercises = exercises
            .filter { !$0.isArchived }
            .sorted { first, second in
                if first.recentSessionCount != second.recentSessionCount {
                    return (first.recentSessionCount ?? 0) > (second.recentSessionCount ?? 0)
                }
                return (first.lastUsedDate ?? .distantPast) > (second.lastUsedDate ?? .distantPast)
            }
            .prefix(16)
            .map { exercise in
                let muscleNames = exercise.muscleActivations?
                    .sorted { $0.activationPercent > $1.activationPercent }
                    .prefix(3)
                    .map(\.muscleName)
                    ?? ([exercise.primaryMuscleCategoryName].compactMap { $0 })
                let muscles = muscleNames.isEmpty ? "unknown muscles" : muscleNames.joined(separator: ", ")
                let useCount = exercise.recentSessionCount.map(String.init) ?? "0"
                let lastUsed = exercise.lastUsedDate?.formatted(date: .abbreviated, time: .omitted) ?? "never"
                return "\(exercise.name) [muscles: \(muscles); recent sessions: \(useCount); last used: \(lastUsed)]"
            }

        return """
        Active workout exercises: \(names.isEmpty ? "none" : names.joined(separator: ", ")). Avoid recommending duplicates unless there is a clear reason.
        Recorded work in this session: \(completedWork.isEmpty ? "none yet" : completedWork.joined(separator: " | ")).
        Weekly muscle usage: \(weeklyWork.isEmpty ? "unavailable" : weeklyWork.joined(separator: " | ")).
        User exercise preferences inferred from recent use: \(preferredExercises.isEmpty ? "unavailable" : preferredExercises.joined(separator: " | ")).
        Use all of this context when choosing the next exercise and explain briefly why it fits.
        """
    }

    private func applyImportedPlannedWorkout(_ plan: [PlannedWorkoutPlanExercise]) -> Bool {
        guard let application = importPlannedWorkout?(plan), application.didApply else { return false }
        for workout in application.added {
            let card = workout.exerciseCardItem
            sessionStore.setPlannedSuggestions(workout.plannedSuggestions, for: card)
            if !sessionCards.contains(where: { $0.id == card.id || ($0.exerciseID != nil && $0.exerciseID == card.exerciseID) }) {
                sessionCards.append(card)
            }
        }
        for (exerciseID, suggestions) in application.updatedSuggestions {
            guard let card = sessionCards.first(where: { $0.id == exerciseID }) else { continue }
            sessionStore.setPlannedSuggestions(suggestions, for: card)
        }
        return true
    }

    private func addRecommendedExercise(_ name: String) {
        guard let exercise = exercises.first(where: {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) else { return }
        addExercise(exercise.currentSessionLibraryCard)
    }

    @MainActor
    private func loadActivationDataIfNeeded() async {
        guard isSessionActive,
              authToken != nil,
              exercises.contains(where: { $0.muscleActivations == nil }) else {
            return
        }

        do {
            let refreshedExercises = try await client.query(
                path: "exercises:listAllExercisesWithCategoriesAndActivations",
                as: [Exercise].self
            )
            activationDataByExerciseID = Dictionary(
                uniqueKeysWithValues: refreshedExercises.compactMap { exercise in
                    guard let activations = exercise.muscleActivations else { return nil }
                    return (exercise.id, activations)
                }
            )
        } catch {
            // The map retains its category-based fallback if activation metadata
            // is temporarily unavailable.
        }
    }

    private func scrollToAddExerciseCategory(
        _ item: WeeklyTargetSessionProgress.ProgressItem,
        proxy: ScrollViewProxy
    ) {
        guard item.id != "all" else { return }

        let group = AddExerciseMuscleGroup.muscleGroup(forCategoryName: item.name)
        let muscleScope = ExerciseFilterScope.muscle(group.rawValue)
        let muscleScopes = exerciseFilterScopes(for: .muscles)
        let scopeIndex = muscleScopes.firstIndex(of: muscleScope) ?? 0
        let needsSearchReset = !exerciseSearchText.isEmpty || isExerciseSearchPresented
        let animation: Animation? = reduceMotion ? nil : .smooth(duration: 0.35, extraBounce: 0)

        if needsSearchReset {
            exerciseSearchText = ""
            isExerciseSearchPresented = false
        }

        WorkoutHaptics.selection()

        // This button lives inside a horizontal pager nested in this vertical
        // scroll view. Let the pager finish processing the tap before switching
        // the catalog to that muscle category and scrolling it into view.
        DispatchQueue.main.async {
            var filterTransaction = Transaction(animation: nil)
            filterTransaction.disablesAnimations = true
            withTransaction(filterTransaction) {
                exerciseFilterMode = .muscles
                exerciseSearchScope = muscleScope
                exercisePageProgress.position = CGFloat(scopeIndex)
            }

            // Wait for the muscle-filter pager to remount before scrolling.
            DispatchQueue.main.async {
                withAnimation(animation) {
                    proxy.scrollTo(SessionScrollAnchorID.addExerciseSection, anchor: .top)
                }
            }
        }
    }

    private func exerciseFilterScopes(for mode: ExerciseFilterMode) -> [ExerciseFilterScope] {
        mode == .types
            ? ExerciseFilterScope.types
            : [.all] + AddExerciseMuscleGroup.allCases.map { .muscle($0.rawValue) }
    }

    private func exerciseTypeResults(for scope: ExerciseFilterScope) -> some View {
        let snapshot = catalogPages[scope].flatMap { $0.data.userID == userID ? $0 : nil }
        let groups = snapshot?.groups ?? []
        let displayedQuery = snapshot?.query ?? ""
        return VStack(alignment: .leading, spacing: 14) {
            exerciseRecommendationsSection(for: scope)
            if snapshot == nil || (groups.isEmpty && displayedQuery != trimmedExerciseSearchText) {
                ProgressView().frame(maxWidth: .infinity, minHeight: 300)
            } else if groups.isEmpty {
                Text(trimmedExerciseSearchText.isEmpty
                     ? "No available \(scope == .all ? "" : scope.filterLabel.lowercased() + " ")exercises."
                     : "No exercises match your search.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                    .padding(.horizontal, 20)
                if canCreateExerciseFromSearch {
                    Button {
                        presentCreateExercise(named: trimmedExerciseSearchText)
                    } label: {
                        Label("Create “\(trimmedExerciseSearchText)” exercise", systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 20)
                }
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(group.title)
                            .font(.system(.title3, design: .rounded).weight(.bold))
                        if group.isUsedInSession {
                            Circle().fill(.green).frame(width: 8, height: 8)
                                .accessibilityLabel("Used in this session")
                        }
                    }
                    .padding(.horizontal, 20)
                    if scope == .all {
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: 6) {
                                ForEach(group.cards) { card in
                                    AddExerciseTile(card: card, searchQuery: displayedQuery) {
                                        addExercise(card)
                                    }
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollClipDisabled()
                        .contentMargins(.horizontal, 20, for: .scrollContent)
                        .scrollIndicators(.hidden)
                        .scrollTargetBehavior(.viewAligned)
                    } else {
                        LazyVGrid(columns: Self.searchResultColumns, alignment: .leading, spacing: 6) {
                            ForEach(group.cards) { card in
                                AddExerciseTile(card: card, searchQuery: displayedQuery, width: nil) {
                                    addExercise(card)
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                .id(scope == exerciseSearchScope
                    ? SessionScrollAnchorID.addExerciseCategory(group.title)
                    : "\(scope.id)-\(group.title)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func exerciseRecommendationsSection(for scope: ExerciseFilterScope) -> some View {
        if !isExerciseSearchPresented && trimmedExerciseSearchText.isEmpty,
           catalogPages[scope]?.data.userID == userID {
            let recentCards = catalogPages[scope]?.recentCards ?? []
            let recommendations = catalogPages[scope]?.recommendations ?? []
            if !recentCards.isEmpty || !recommendations.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                        Text("Recommended")
                            .font(.title3.weight(.bold))
                    }
                    .padding(.horizontal, 20)

                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 6) {
                            ForEach(recentCards.indices, id: \.self) { index in
                                let item = recentCards[index]
                                OthersAreDoingTile(exercise: item.exercise, card: item.card) {
                                    addExercise(item.card)
                                }
                            }
                            ForEach(recommendations, id: \.card.id) { item in
                                AddExerciseTile(card: item.card) {
                                    addExercise(item.card)
                                }
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollClipDisabled()
                    .contentMargins(.horizontal, 20, for: .scrollContent)
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned)
                }
                .task {
                    if !recommendations.isEmpty {
                        await loadRecommendationHistory()
                    }
                }
            }
        }
    }

    private func addExercise(_ card: AppCardItem) {
        guard !sessionCards.contains(where: { $0.id == card.id || ($0.exerciseID != nil && $0.exerciseID == card.exerciseID) }) else { return }

        let persistedCard = persistAddedExercise?(card) ?? card
        let newCardIndex = sessionCards.count

        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            sessionCards.append(persistedCard)
        }

        navigateToCard(at: newCardIndex)
        WorkoutHaptics.selection()
    }

    private func presentCreateExercise(named name: String = "") {
        exerciseNameToCreate = name
        showsCreateExerciseSheet = true
    }

    private func upsertExercise(_ exercise: Exercise) {
        if let index = exercises.firstIndex(where: { $0.id == exercise.id }) {
            exercises[index] = exercise
        } else {
            exercises.append(exercise)
        }
    }

    private func loadRecentExercisesFromOthers() async {
        guard let authToken else {
            recentExercisesFromOthers = []
            return
        }

        do {
            recentExercisesFromOthers = try await client.query(
                path: "sessions:recentExercisesFromOthers",
                args: RecentExercisesFromOthersArgs(hours: 12, limit: 12),
                authToken: authToken,
                as: [RecentExerciseFromOther].self
            )
        } catch {
            recentExercisesFromOthers = []
        }
    }

    private func loadRecommendationHistory() async {
        guard !hasLoadedRecommendationHistory else { return }
        hasLoadedRecommendationHistory = true

        guard let authToken else {
            recommendationHistory = []
            return
        }

        do {
            recommendationHistory = try await client.query(
                path: "home:recommendationHistory",
                args: ConvexEmptyArgs(),
                authToken: authToken,
                as: [ExerciseRecommendationHistorySession].self
            )
        } catch {
            // The eight recent sessions already loaded by Home remain a good
            // local fallback if this single cached-document read fails.
            recommendationHistory = []
        }
    }

    private func closeExerciseDetail() {
        if detailPresentation.usesSheetPresentation {
            detailPresentation.requestSheetDismissal()
            return
        }

        transitionFallbackIndex = detailPresentation.activeIndex ?? transitionFallbackIndex
        if detailPresentation.style == .fade {
            withAnimation(.snappy(duration: 0.18)) {
                detailPresentation.activeIndex = nil
            }
        } else {
            detailPresentation.activeIndex = nil
        }
        clearDetailTransitionState()
        clearTransitionFallbackTask?.cancel()
        clearTransitionFallbackTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))

            guard !Task.isCancelled, detailPresentation.activeIndex == nil else { return }

            transitionFallbackIndex = nil
        }
    }

    @ViewBuilder
    private var exerciseDetail: some View {
        CurrentSessionNavigationDetail(
            sessionStore: sessionStore,
            cards: $sessionCards,
            exercises: $exercises,
            authToken: authToken,
            namespace: namespace,
            initialIndex: detailPresentation.activeIndex ?? detailPresentation.lastIndex,
            breakDurationSeconds: breakDurationSeconds,
            breakEndDate: breakEndDate,
            updateBreakEndDate: updateBreakEndDate,
            recentSessions: recentSessions,
            recommendationHistory: recommendationHistory,
            weeklyTargets: displayedWeeklyTargets,
            loadRecommendationHistory: loadRecommendationHistory,
            persistAddedExercise: persistAddedExercise,
            persistRemovedExercise: persistRemovedExercise,
            requestRemoveExercise: { card in
                if let index = sessionCards.firstIndex(where: { $0.id == card.id }) {
                    removeSessionCards(at: IndexSet(integer: index), closingDetail: false)
                }
            },
            persistStorage: persistStorage,
            isSessionActive: isSessionActive,
            selectedIndex: Binding(
                get: { detailPresentation.activeIndex ?? detailPresentation.lastIndex },
                set: { detailPresentation.select($0, cardCount: sessionCards.count) }
            ),
            usesZoomTransition: detailPresentation.style == .current,
            showsNavigationBackButton: detailPresentation.style == .push,
            managesNavigationBar: !detailPresentation.usesSheetPresentation,
            close: closeExerciseDetail
        )
    }
}
