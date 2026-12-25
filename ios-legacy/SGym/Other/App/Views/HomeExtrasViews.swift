import Charts
import SwiftUI

struct RecentExercisesSection: View {
    let exercises: [Exercise]
    let authToken: String?
    @State private var showsCreateExerciseSheet = false
    private var recent: [Exercise] { Array(exercises.sortedByLastUsed().filter { $0.lastUsedDate != nil }.prefix(12)) }

    var body: some View {
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Recent Exercises").font(.headline)
                    Spacer()
                    HStack(spacing: 8) {
                        NavigationLink("View all") { ExerciseLibraryView(exercises: exercises, authToken: authToken) }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .modifier(LiquidGlassPillButtonStyle())
                            .buttonStyle(.plain)

                        Button {
                            showsCreateExerciseSheet = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.caption.weight(.bold))
                                .frame(width: 34, height: 34)
                        }
                        .modifier(LiquidGlassPillButtonStyle())
                        .buttonStyle(.plain)
                        .disabled(authToken == nil)
                        .accessibilityLabel("Create exercise")
                    }
                }
                ScrollView(.horizontal) {
                    LazyHStack(spacing: AppTheme.Spacing.compact) {
                        ForEach(recent) { exercise in
                            NavigationLink { ExerciseHistoryView(exercise: exercise, authToken: authToken) } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(alignment: .top, spacing: 8) {
                                        SessionExerciseIcon(exercise: exercise, size: 30)
                                            .foregroundStyle(AppCardItem.iconColors(for: exercise.name).foreground)
                                            .frame(width: 30, height: 30)
                                            .accessibilityHidden(true)

                                        Spacer(minLength: 0)

                                        Text(compactLastUsedText(for: exercise))
                                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                            .frame(height: 30, alignment: .topTrailing)
                                    }

                                    Text(exercise.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .lineLimit(3)
                                        .minimumScaleFactor(0.72)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .padding(10)
                                .frame(width: 124, height: 86, alignment: .topLeading)
                                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 15))
                                .contentShape(RoundedRectangle(cornerRadius: 15))
                            }
                            .buttonStyle(AppStoreButtonStyle())
                        }
                    }.scrollTargetLayout()
                }
                .scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned)
                .contentMargins(.horizontal, 20, for: .scrollContent).padding(.horizontal, -20)
            }
            .sheet(isPresented: $showsCreateExerciseSheet) {
                if let authToken {
                    CreateExerciseSheet(authToken: authToken) { _ in }
                }
            }
        }
    }

    private func compactLastUsedText(for exercise: Exercise) -> String {
        guard let lastUsedDate = exercise.lastUsedDate else { return "never" }

        let calendar = Calendar.current
        let startOfLastUsed = calendar.startOfDay(for: lastUsedDate)
        let startOfToday = calendar.startOfDay(for: Date())
        let days = max(calendar.dateComponents([.day], from: startOfLastUsed, to: startOfToday).day ?? 0, 0)

        switch days {
        case 0:
            return "today"
        case 1..<7:
            return "\(days)d"
        case 7..<30:
            return "\(days / 7)wk"
        default:
            return "\(days / 30)mo"
        }
    }
}

struct ExerciseLibraryView: View {
    private static let priorityExerciseTypes = ["Cardio", "Activity", "Activities", "Hold", "Holds"]

    let exercises: [Exercise]
    let authToken: String?
    @State private var search = ""
    @State private var showsCreateExerciseSheet = false

    @State private var selectedMuscleCategory: String?
    @State private var selectedExerciseType: String?

    private var hasActiveFilters: Bool {
        selectedMuscleCategory != nil || selectedExerciseType != nil
    }

    private var muscleCategoryOptions: [String] {
        Set(exercises.flatMap { exercise in
            if !exercise.categories.isEmpty {
                return exercise.categories
            }

            return exercise.primaryMuscleCategoryName.map { [$0] } ?? []
        })
        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var exerciseTypeOptions: [String] {
        Set(exercises.map(\.exerciseTypeDisplay))
            .sorted { first, second in
                let firstRank = Self.priorityExerciseTypes.firstIndex(of: first) ?? Int.max
                let secondRank = Self.priorityExerciseTypes.firstIndex(of: second) ?? Int.max

                if firstRank != secondRank {
                    return firstRank < secondRank
                }

                return first.localizedCaseInsensitiveCompare(second) == .orderedAscending
            }
    }

    @State private var filteredExercises: [Exercise] = []
    @State private var isPreparingExercises = true

    // Include the fields used by search, filters, ordering, and row content so
    // a home refresh also updates an already-open library.
    private var preparationID: [String] {
        [search, selectedMuscleCategory ?? "", selectedExerciseType ?? ""]
            + exercises.flatMap {
                [$0.id, $0.name, $0.lastUsed ?? "", $0.exerciseType,
                 $0.icon ?? "", $0.primaryMuscleCategoryName ?? ""] + $0.categories
            }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                searchField

                filterRow

                if isPreparingExercises {
                    loadingSkeleton
                } else if filteredExercises.isEmpty {
                    emptyState
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(filteredExercises.enumerated()), id: \.element.id) { index, exercise in
                            NavigationLink {
                                ExerciseHistoryView(exercise: exercise, authToken: authToken)
                            } label: {
                                ExerciseLibraryRow(
                                    exercise: exercise,
                                    search: search,
                                    isFirst: index == 0,
                                    isLast: index == filteredExercises.count - 1
                                )
                            }
                            .buttonStyle(AppStoreButtonStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(AppTheme.dashboardBackground)
        .navigationTitle("All Exercises")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showsCreateExerciseSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(authToken == nil)
                .accessibilityLabel("Create exercise")
            }
        }
        .task(id: preparationID) {
            // Give SwiftUI a frame to present the destination and placeholders
            // before preparing the library. A changed query cancels stale work.
            do {
                try await Task.sleep(for: .milliseconds(16))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            filteredExercises = exercises.filter { exercise in
                matchesSearch(exercise.name)
                    && matchesMuscleCategory(exercise)
                    && matchesExerciseType(exercise)
            }.sortedByLastUsed()
            isPreparingExercises = false
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $showsCreateExerciseSheet) {
            if let authToken {
                CreateExerciseSheet(authToken: authToken) { _ in }
            }
        }
    }

    private var loadingSkeleton: some View {
        VStack(spacing: 4) {
            ForEach(0..<10) { _ in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(AppTheme.skeletonFillSubtle)
                        .frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().fill(AppTheme.skeletonFill).frame(width: 180, height: 15)
                        Capsule().fill(AppTheme.skeletonFillSubtle).frame(width: 110, height: 12)
                    }
                    Spacer()
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading exercises")
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryText)

            TextField("Search exercises", text: $search)
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var filterRow: some View {
        HStack(spacing: 10) {
            filterMenu(
                title: "Muscle Category",
                selection: selectedMuscleCategory,
                options: muscleCategoryOptions,
                select: { selectedMuscleCategory = $0 }
            )

            filterMenu(
                title: "Category",
                selection: selectedExerciseType,
                options: exerciseTypeOptions,
                select: { selectedExerciseType = $0 }
            )

            Button {
                guard hasActiveFilters else { return }
                selectedMuscleCategory = nil
                selectedExerciseType = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))

                    Text("Reset")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                }
                .foregroundStyle(hasActiveFilters ? AppTheme.accent : AppTheme.secondaryText)
                .frame(height: 40)
                .padding(.horizontal, 12)
                .background(AppTheme.controlSurface, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!hasActiveFilters)
            .opacity(hasActiveFilters ? 1 : 0.62)
            .accessibilityLabel("Clear filters")
        }
    }

    private func filterMenu(
        title: String,
        selection: String?,
        options: [String],
        select: @escaping (String?) -> Void
    ) -> some View {
        Menu {
            Button("All") {
                select(nil)
            }

            if !options.isEmpty {
                Divider()
            }

            ForEach(options, id: \.self) { option in
                Button(option) {
                    select(option)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selection ?? title)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .foregroundStyle(AppTheme.primaryText)
            .frame(maxWidth: .infinity, minHeight: 40)
            .padding(.horizontal, 12)
            .background(AppTheme.controlSurface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var emptyState: some View {
        Text(search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasActiveFilters
             ? "No exercises yet. Create one to get started."
             : "No exercises match your search or filters.")
            .font(.system(size: 15, weight: .medium, design: .rounded))
            .foregroundStyle(AppTheme.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
    }

    private func matchesSearch(_ name: String) -> Bool {
        ExerciseSearchMatcher.matches(name, query: search)
    }

    private func matchesMuscleCategory(_ exercise: Exercise) -> Bool {
        guard let selectedMuscleCategory else { return true }

        return exercise.categories.contains(selectedMuscleCategory)
            || exercise.primaryMuscleCategoryName == selectedMuscleCategory
    }

    private func matchesExerciseType(_ exercise: Exercise) -> Bool {
        guard let selectedExerciseType else { return true }

        return exercise.exerciseTypeDisplay == selectedExerciseType
    }
}

private struct ExerciseLibraryRow: View {
    @Environment(\.colorScheme) private var colorScheme

    let exercise: Exercise
    let search: String
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        let iconColors = AppCardItem.iconColors(for: exercise.name)

        HStack(spacing: 10) {
            SessionExerciseIcon(exercise: exercise, size: 42)
                .foregroundStyle(iconColors.foreground)
                .frame(width: 42, height: 42)
                .modifier(
                    PassiveLiquidGlassCircleStyle(
                        colorScheme: colorScheme,
                        tint: iconColors.foreground
                    )
                )

            VStack(alignment: .leading, spacing: 3) {
                SearchHighlightedText(title: exercise.name, query: search)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                Text("\(lastSetText) • \(exercise.exerciseTypeDisplay)")
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: rowCornerRadius, style: .continuous))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var rowCornerRadius: CGFloat {
        if isFirst || isLast {
            return 24
        }

        return 16
    }

    private var lastSetText: String {
        guard let lastUsedDate = exercise.lastUsedDate else {
            return "Never done"
        }

        return "Last set \(lastUsedDate.formatted(.relative(presentation: .named)))"
    }
}

struct ExerciseHistoryView: View {
    let exercise: Exercise
    let authToken: String?

    @State private var displayedExercise: Exercise
    @State private var progress: ExerciseProgressResponse?
    @State private var overview: ExerciseOverviewResponse?
    @State private var chartAxisMode: ProgressChartAxisMode = .weight
    @State private var didApplyPreferredAxisMode = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var isEditingExercise = false

    init(exercise: Exercise, authToken: String?) {
        self.exercise = exercise
        self.authToken = authToken
        _displayedExercise = State(initialValue: exercise)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppTheme.Spacing.content) {
                exerciseIcon

                Text(displayedExercise.name)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 5)
                    .padding(.top, 4)
                    .padding(.bottom, 4)

                if isLoading && progress == nil && overview == nil {
                    ProgressView("Loading exercise")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                }

                if let errorMessage, progress == nil && overview == nil {
                    ContentUnavailableView(
                        "Couldn’t Load Exercise",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage)
                    )
                }

                progressSection
                activationSection
                leaderboardSection
                lifetimeSection
            }
            .padding(AppTheme.Spacing.content)
            .padding(.bottom, AppTheme.Spacing.section)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background(AppTheme.exerciseBackground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isEditingExercise = true
                } label: {
                    Text("Edit")
                        .fontWeight(.semibold)
                }
                .disabled(authToken == nil)
                .accessibilityLabel("Edit exercise")
            }
        }
        .sheet(isPresented: $isEditingExercise) {
            if let authToken {
                CreateExerciseSheet(
                    exercise: displayedExercise,
                    authToken: authToken
                ) { updatedExercise in
                    displayedExercise = updatedExercise
                    Task { await load() }
                }
            }
        }
        .task(id: "\(displayedExercise.id)-\(authToken ?? "guest")") {
            didApplyPreferredAxisMode = false
            await load()
        }
    }

    private var exerciseIcon: some View {
        ExerciseGlassBadge(exercise: displayedExercise)
        .padding(.horizontal, 5)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var lifetimeSection: some View {
        if let stats = progress?.stats {
            ExerciseHistorySection(title: "Lifetime") {
                HStack(spacing: AppTheme.Spacing.related) {
                    ExerciseHistoryMetricCard(
                        title: "Sessions",
                        value: stats.totalSessions.formatted(),
                        systemImage: "calendar",
                        tint: .blue
                    )

                    ExerciseHistoryMetricCard(
                        title: "Sets",
                        value: stats.totalSets.formatted(),
                        systemImage: "square.stack.3d.up.fill",
                        tint: .purple
                    )

                    ExerciseHistoryMetricCard(
                        title: "Best Weight",
                        value: personalBestValue,
                        systemImage: "trophy.fill",
                        tint: .orange
                    )
                }
            }
        }
    }

    private var personalBestValue: String {
        guard let highestWeight = progress?.highestWeight else { return "—" }
        return "\(WorkoutMetricFormat.formatWeight(highestWeight.weight)) lb"
    }

    @ViewBuilder
    private var progressSection: some View {
        if let history = progress?.repHistory, !history.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    Text("Previously")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)

                    Spacer(minLength: 0)

                    ProgressChartAxisPicker(
                        axisMode: $chartAxisMode,
                        metricStyle: ProgressChartMetricStyle(exercise: displayedExercise)
                    )
                }

                ProgressChartView(
                    repHistory: history,
                    currentSessionSets: [],
                    axisMode: $chartAxisMode,
                    metricStyle: ProgressChartMetricStyle(exercise: displayedExercise),
                    showsTitle: false,
                    showsControls: false,
                    chartHorizontalPadding: 15,
                    allowsLoadingMoreHistory: true
                )
                .padding(.horizontal, -15)

                PreviousEntriesList(
                    entries: previousEntries,
                    metricStyle: ProgressChartMetricStyle(exercise: displayedExercise)
                )
            }
        }
    }

    @MainActor
    private var previousEntries: [PreviousExerciseEntry] {
        (progress?.repHistory ?? [])
            .sorted { first, second in
                (first.dateValue ?? .distantPast) > (second.dateValue ?? .distantPast)
            }
            .map { PreviousExerciseEntry(progressSession: $0) }
    }

    @ViewBuilder
    private var activationSection: some View {
        if let overview {
            ExerciseHistorySection(title: "Muscle Activation") {
                ExerciseActivationMapCard(activations: overview.activations)
            }
        }
    }

    @ViewBuilder
    private var leaderboardSection: some View {
        if let overview {
            ExerciseHistorySection(
                title: "Exercise Leaderboard"
            ) {
                ExerciseLeaderboardCard(
                    performers: overview.topPerformers,
                    authToken: authToken
                )
            }
        }
    }

    @MainActor
    private func load() async {
        guard let authToken else {
            isLoading = false
            errorMessage = "Sign in again to view exercise details."
            return
        }

        isLoading = true
        errorMessage = nil
        let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

        do {
            progress = try await client.query(
                path: "sessions:getExerciseProgress",
                args: ExerciseProgressArgs(exerciseId: displayedExercise.id),
                authToken: authToken,
                as: ExerciseProgressResponse?.self
            )
            applyPreferredAxisModeIfNeeded()
        } catch {
            errorMessage = error.localizedDescription
        }

        do {
            overview = try await client.query(
                path: "sessions:getExerciseOverview",
                args: ExerciseProgressArgs(exerciseId: displayedExercise.id),
                authToken: authToken,
                as: ExerciseOverviewResponse?.self
            )
        } catch {
            if progress == nil {
                errorMessage = error.localizedDescription
            }
        }

        isLoading = false
    }

    @MainActor
    private func applyPreferredAxisModeIfNeeded() {
        guard !didApplyPreferredAxisMode else {
            return
        }
        guard let history = progress?.repHistory, !history.isEmpty else {
            return
        }

        didApplyPreferredAxisMode = true
        chartAxisMode = .preferredDefault(
            repHistory: history,
            metricStyle: ProgressChartMetricStyle(exercise: displayedExercise)
        )
    }
}

private struct ExerciseHistorySection<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)

                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }

            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ExerciseHistoryMetricCard: View {
    let title: String
    let value: String
    let systemImage: String
    let tint: Color

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            metricIcon

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .monospacedDigit()
                    .tracking(-0.5)
                    .minimumScaleFactor(0.72)
                    .lineLimit(1)

                Text(title.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText)
                    .tracking(0.7)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 136, alignment: .leading)
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(tint.opacity(colorScheme == .dark ? 0.10 : 0.07))
        }
        .overlay(alignment: .topTrailing) {
            Circle()
                .fill(tint.opacity(colorScheme == .dark ? 0.22 : 0.14))
                .frame(width: 68, height: 68)
                .blur(radius: 15)
                .offset(x: 20, y: -22)
                .allowsHitTesting(false)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            .white.opacity(colorScheme == .dark ? 0.20 : 0.72),
                            tint.opacity(colorScheme == .dark ? 0.16 : 0.20)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        }
        .modifier(ExerciseHistoryMetricGlass(tint: tint, colorScheme: colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(value)")
    }

    @ViewBuilder
    private var metricIcon: some View {
        let icon = Image(systemName: systemImage)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 30, height: 30)

        if #available(iOS 26.0, *) {
            icon.glassEffect(
                .regular.tint(tint.opacity(colorScheme == .dark ? 0.22 : 0.14)),
                in: Circle()
            )
        } else {
            icon.background(
                tint.opacity(colorScheme == .dark ? 0.20 : 0.12),
                in: Circle()
            )
        }
    }
}

private struct ExerciseHistoryMetricGlass: ViewModifier {
    let tint: Color
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                .regular.tint(tint.opacity(colorScheme == .dark ? 0.12 : 0.08)),
                in: .rect(cornerRadius: 22)
            )
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

struct SessionsListView: View {
    private let pageSize = 8
    private let initialPageSize = 16
    let initialSessions: [RecentSession]
    let authToken: String?
    let openSession: (RecentSession) -> Void
    let deleteSession: (RecentSession) async throws -> Void
    @State private var sessions: [RecentSession] = []
    @State private var requestedLimit = 8
    @State private var hasMore = true
    @State private var isLoadingMore = false
    @EnvironmentObject private var sessionDeletion: SessionDeletionUndo

    var body: some View {
        List {
            ForEach(sessions.filter { !sessionDeletion.hiddenSessionIDs.contains($0.id) }) { session in
                Button { openSession(session) } label: {
                    RecentSessionRow(session: session, isFirst: true, isLast: true, isCompact: true)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        delete(session)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }

            if hasMore, !sessions.isEmpty {
                Button(action: loadMore) {
                    HStack(spacing: 8) {
                        if isLoadingMore {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(isLoadingMore ? "Loading…" : "Load more sessions")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .disabled(isLoadingMore || authToken == nil)
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 20, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(AppTheme.dashboardBackground)
        .navigationTitle("Sessions")
        .toolbarBackground(AppTheme.dashboardBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .modifier(SessionDeletionToast(deletion: sessionDeletion))
        .task {
            requestedLimit = initialPageSize
            sessions = Array(initialSessions.prefix(initialPageSize))
            hasMore = initialSessions.count >= initialPageSize
            await loadSessions(limit: initialPageSize)
        }
    }

    @MainActor
    private func loadMore() {
        guard !isLoadingMore else { return }
        let nextLimit = requestedLimit + pageSize
        requestedLimit = nextLimit
        Task { await loadSessions(limit: nextLimit) }
    }

    private func loadSessions(limit: Int) async {
        guard let authToken else {
            await MainActor.run { hasMore = false }
            return
        }

        await MainActor.run { isLoadingMore = !sessions.isEmpty }
        let loaded = try? await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).query(
            path: "home:recentSessions",
            args: ConvexLimitArgs(limit: limit),
            authToken: authToken,
            as: RecentSessionList.self
        )
        await MainActor.run {
            isLoadingMore = false
            guard let loaded else { return }
            sessions = loaded.sessions
            hasMore = loaded.sessions.count >= limit
        }
    }

    private func delete(_ session: RecentSession) {
        sessionDeletion.schedule(sessionID: session.id) {
            try await deleteSession(session)
            sessions.removeAll { $0.id == session.id }
        }
    }
}

struct WeightProgressSection: View {
    enum Unit: String, CaseIterable { case lb = "lb"; case kg = "kg" }
    private let logCardCornerRadius: CGFloat = 22
    private let logCardInset: CGFloat = 12
    let authToken: String?
    @AppStorage("SashasGym.weightUnit") private var weightUnit = "lb"
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @State private var progress: WeightProgress?
    @State private var selectedDate: Date?
    @State private var selectedWholeWeight = 150
    @State private var selectedWeightTenths = 0
    @State private var isSaving = false
    @State private var error: String?

    private var entries: [WeightEntry] {
        (progress?.entries ?? []).sorted { $0.recordedAt < $1.recordedAt }
    }

    private var latestEntry: WeightEntry? { entries.last }

    private var inspectedEntry: WeightEntry? {
        guard let selectedDate else { return latestEntry }
        return entries.min { first, second in
            abs(first.date.timeIntervalSince(selectedDate)) < abs(second.date.timeIntervalSince(selectedDate))
        }
    }

    private var inspectedWeeklyBaseline: WeightEntry? {
        guard let inspectedEntry else { return nil }
        return weeklyBaseline(for: inspectedEntry)
    }

    private var chartDomain: ClosedRange<Double> {
        let values = entries.map { display($0.weightLb) }
        guard let minimum = values.min(), let maximum = values.max() else { return 0...1 }
        let padding = max((maximum - minimum) * 0.18, unit == .lb ? 1.5 : 0.7)
        return (minimum - padding)...(maximum + padding)
    }

    private var selectedInputValue: Double {
        Double(selectedWholeWeight) + Double(selectedWeightTenths) / 10
    }

    private var unit: Unit {
        Unit(rawValue: weightUnit) ?? .lb
    }

    private var selectedKeyColor: Color {
        ActivityColorSettings.color(hex: higherActivityHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
            Text("Body Weight")
                .font(.headline)
                .foregroundStyle(AppTheme.primaryText)

            VStack(alignment: .leading, spacing: AppTheme.Spacing.standard) {
                logContainer
                chartContainer
            }
        }
        .fontDesign(.rounded)
        .task { await load() }
        .onChange(of: weightUnit) { previousUnit, newUnit in
            guard let previousUnit = Unit(rawValue: previousUnit),
                  let newUnit = Unit(rawValue: newUnit),
                  previousUnit != newUnit else { return }
            convertPickerInput(from: previousUnit, to: newUnit)
        }
    }

    private var chartContainer: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.content) {
            if entries.isEmpty {
                emptyHeader
                emptyState
            } else {
                currentWeightHeader
                weightChart
                inspectedCheckIn
            }
        }
        .padding(AppTheme.Spacing.content)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var logContainer: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.standard) {
            logWeightControl

            if let error {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
            }
        }
        .padding(logCardInset)
        .background(
            AppTheme.surface,
            in: RoundedRectangle(cornerRadius: logCardCornerRadius, style: .continuous)
        )
    }

    private var emptyHeader: some View {
        Text("Start tracking your trend")
            .font(.caption)
            .foregroundStyle(AppTheme.secondaryText)
    }

    private var currentWeightHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            if let latestEntry {
                Text("\(weightText(latestEntry.weightLb)) \(unit.rawValue)")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .tracking(-1)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.primaryText)

                if let weeklyBaseline = weeklyBaseline(for: latestEntry) {
                    changeBadge(
                        from: weeklyBaseline.weightLb,
                        to: latestEntry.weightLb,
                        period: "since last week"
                    )
                }
            }

        }
    }

    private var weightChart: some View {
        Chart {
            ForEach(entries) { entry in
                AreaMark(
                    x: .value("Date", entry.date),
                    yStart: .value("Chart minimum", chartDomain.lowerBound),
                    yEnd: .value("Weight", display(entry.weightLb))
                )
                .interpolationMethod(.linear)
                .foregroundStyle(
                    LinearGradient(
                        colors: [selectedKeyColor.opacity(0.20), selectedKeyColor.opacity(0.015)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Date", entry.date),
                    y: .value("Weight", display(entry.weightLb))
                )
                .interpolationMethod(.linear)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .foregroundStyle(selectedKeyColor)
            }

            if let inspectedEntry {
                RuleMark(x: .value("Selected date", inspectedEntry.date))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    .foregroundStyle(AppTheme.secondaryText.opacity(0.45))

                PointMark(
                    x: .value("Selected date", inspectedEntry.date),
                    y: .value("Selected weight", display(inspectedEntry.weightLb))
                )
                .symbolSize(62)
                .foregroundStyle(AppTheme.surface)
                .annotation(position: .overlay) {
                    Circle()
                        .fill(selectedKeyColor)
                        .frame(width: 8, height: 8)
                }
            }
        }
        .chartYScale(domain: chartDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .foregroundStyle(AppTheme.secondaryText)
                AxisTick().foregroundStyle(.clear)
                AxisGridLine().foregroundStyle(.clear)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisValueLabel {
                    if let weight = value.as(Double.self) {
                        Text(weight.formatted(.number.precision(.fractionLength(0...1))))
                            .font(.caption2)
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(AppTheme.secondaryText)
                AxisTick().foregroundStyle(.clear)
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4]))
                    .foregroundStyle(AppTheme.skeletonFill)
            }
        }
        .chartXSelection(value: $selectedDate)
        .frame(height: 176)
        .accessibilityLabel("Body weight history in \(unit.rawValue)")
    }

    private var inspectedCheckIn: some View {
        HStack(spacing: AppTheme.Spacing.standard) {
            VStack(alignment: .leading, spacing: 3) {
                Text(selectedDate == nil ? "Latest check-in" : "Selected check-in")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                Text(inspectedEntry?.date.formatted(date: .abbreviated, time: .omitted) ?? "—")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                if let inspectedEntry {
                    Text("\(weightText(inspectedEntry.weightLb)) \(unit.rawValue)")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.primaryText)

                    if let inspectedWeeklyBaseline {
                        Text(weeklyComparisonText(
                            from: inspectedWeeklyBaseline.weightLb,
                            to: inspectedEntry.weightLb
                        ))
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    } else {
                        Text("No check-in from last week")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, AppTheme.Spacing.standard)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(AppTheme.skeletonFill)
                .frame(height: 1)
        }
    }

    private var logWeightControl: some View {
        HStack(alignment: .top, spacing: AppTheme.Spacing.related) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)

                Picker("Whole weight", selection: $selectedWholeWeight) {
                    ForEach(1...999, id: \.self) { value in
                        Text("\(value)")
                            .font(.title2.weight(.medium))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .tag(value)
                    }
                }
                .pickerStyle(.wheel)
                .frame(width: 92)
                .clipped()

                Text(".")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .fontDesign(.rounded)
                    .foregroundStyle(AppTheme.primaryText)
                    .frame(width: 16)
                    .zIndex(1)

                Picker("Tenths", selection: $selectedWeightTenths) {
                    ForEach(0...9, id: \.self) { value in
                        Text("\(value)")
                            .font(.title2.weight(.medium))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .tag(value)
                    }
                }
                .pickerStyle(.wheel)
                .frame(width: 54)
                .clipped()

                Text(unit.rawValue)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(width: 34, alignment: .leading)

                Spacer(minLength: 0)
            }
            .frame(height: 116)
            .background(
                AppTheme.controlSurface,
                in: RoundedRectangle(
                    cornerRadius: logCardCornerRadius - logCardInset,
                    style: .continuous
                )
            )

            Button {
                Task { await save() }
            } label: {
                Group {
                    if isSaving {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text("Log")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: 44)
            }
            .buttonStyle(.plain)
            .modifier(PrimaryGlassPillButtonStyle(tint: selectedKeyColor))
            .disabled(isSaving)
        }
    }

    private var emptyState: some View {
        HStack(spacing: AppTheme.Spacing.standard) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.title3)
                .foregroundStyle(selectedKeyColor)
                .frame(width: 40, height: 40)
                .background(selectedKeyColor.opacity(0.08), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text("No weigh-ins yet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text("Add your weight below to begin a trend.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .padding(.vertical, AppTheme.Spacing.compact)
    }

    @ViewBuilder
    private func changeBadge(from previous: Double, to current: Double, period: String) -> some View {
        let change = display(current) - display(previous)
        HStack(spacing: 3) {
            Text("\(signedWeight(change)) \(unit.rawValue)")
                .monospacedDigit()
            Image(systemName: change == 0 ? "minus" : (change > 0 ? "arrow.up.right" : "arrow.down.right"))
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(AppTheme.primaryText)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(AppTheme.secondarySurface, in: Capsule())
        .accessibilityLabel("\(comparisonText(from: previous, to: current, period: period))")
    }

    private func weightText(_ pounds: Double) -> String {
        display(pounds).formatted(.number.precision(.fractionLength(1)))
    }

    private func signedWeight(_ value: Double) -> String {
        let prefix = value > 0 ? "+" : ""
        return "\(prefix)\(value.formatted(.number.precision(.fractionLength(1))))"
    }

    private func comparisonText(from previous: Double, to current: Double, period: String) -> String {
        let change = display(current) - display(previous)
        if abs(change) < 0.05 { return "No change \(period)" }
        return "\(signedWeight(change)) \(unit.rawValue) \(period)"
    }

    private func weeklyComparisonText(from previous: Double, to current: Double) -> String {
        comparisonText(from: previous, to: current, period: "since last week")
    }

    private func weeklyBaseline(for entry: WeightEntry) -> WeightEntry? {
        guard let oneWeekEarlier = Calendar.current.date(byAdding: .day, value: -7, to: entry.date) else {
            return nil
        }

        return entries.last { candidate in
            candidate.id != entry.id && candidate.date <= oneWeekEarlier
        }
    }

    private func display(_ pounds: Double) -> Double { unit == .lb ? pounds : pounds * 0.45359237 }
    private func pounds(_ value: Double) -> Double { unit == .lb ? value : value / 0.45359237 }
    private func convertPickerInput(from previousUnit: Unit, to newUnit: Unit) {
        let pounds = previousUnit == .lb ? selectedInputValue : selectedInputValue / 0.45359237
        let convertedValue = newUnit == .lb ? pounds : pounds * 0.45359237
        let roundedTenths = max(10, min(9_999, Int((convertedValue * 10).rounded())))
        selectedWholeWeight = roundedTenths / 10
        selectedWeightTenths = roundedTenths % 10
    }
    private func seedInput() {
        let fallback = unit == .lb ? 150.0 : 68.0
        let displayedWeight = progress?.latestWeightLb.map(display) ?? fallback
        let roundedTenths = max(10, min(Int((displayedWeight * 10).rounded()), 9_999))
        selectedWholeWeight = roundedTenths / 10
        selectedWeightTenths = roundedTenths % 10
    }
    private func load() async { guard let authToken else { return }; progress = try? await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).query(path: "home:weightProgress", args: ConvexLimitArgs(limit: 180), authToken: authToken, as: WeightProgress.self); seedInput() }
    private func save() async {
        guard let authToken else { return }
        isSaving = true; defer { isSaving = false }
        do { try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).mutation(path: "home:addWeightEntry", args: WeightEntryArgs(weightLb: pounds(selectedInputValue), recordedAt: Date().timeIntervalSince1970 * 1_000), authToken: authToken); await load(); error = nil } catch { self.error = error.localizedDescription }
    }
}

struct FeedbackSection: View {
    let authToken: String?
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @State private var message = ""
    @State private var sent = false
    @State private var isSending = false

    private var actionTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    private var canSend: Bool {
        message.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 && !isSending
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.standard) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Send feedback")
                        .font(.headline)
                        .foregroundStyle(AppTheme.primaryText)
                    Text("Bugs, ideas, rough edges.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }

                Spacer()

                if sent {
                    Label("Sent", systemImage: "checkmark")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                }
            }

            TextField("What should be better?", text: $message, axis: .vertical)
                .font(.subheadline)
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(3...6)
                .padding(.horizontal, AppTheme.Spacing.standard)
                .padding(.vertical, 10)
                .frame(minHeight: 88, alignment: .topLeading)
                .background(
                    AppTheme.secondarySurface,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppTheme.primaryText.opacity(0.07), lineWidth: 1)
                }

            HStack {
                Spacer()

                Button {
                    Task { await send() }
                } label: {
                    Group {
                        if isSending {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text("Send")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .frame(width: 94, height: 48)
                }
                .buttonStyle(.plain)
                .modifier(PrimaryGlassPillButtonStyle(tint: actionTint))
                .opacity(canSend ? 1 : 0.45)
                .disabled(!canSend)
            }
        }
        .padding(AppTheme.Spacing.content)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func send() async {
        guard let authToken else { return }
        isSending = true
        defer { isSending = false }

        if (try? await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).mutation(
            path: "home:sendFeedback",
            args: FeedbackArgs(message: message),
            authToken: authToken,
            as: String.self
        )) != nil {
            message = ""
            sent = true
        }
    }
}

private struct PrimaryGlassPillButtonStyle: ViewModifier {
    var tint: Color = AppTheme.accent

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .foregroundStyle(.white)
                .glassEffect(.regular.tint(tint).interactive(), in: Capsule())
        } else {
            content
                .foregroundStyle(.white)
                .background(tint, in: Capsule())
        }
    }
}
