import SwiftUI

private struct LinkedExerciseProgressArgs: Encodable {
    let exerciseId: String
    let linkedSessionId: String
    var historyOffset = 0
    let historyLimit = 30
}

struct PreviousEntriesSection: View {
    var card: AppCardItem
    @ObservedObject var sessionStore: WorkoutSessionStore
    var authToken: String?
    var linkedSessionID: String? = nil
    @Binding var axisMode: ProgressChartAxisMode
    var metricStyle: ProgressChartMetricStyle = .strength
    @State private var progress: ExerciseProgressResponse?
    @State private var didFinishLoadingProgress: Bool
    @State private var progressErrorMessage: String?
    @State private var didApplyPreferredAxisMode = false
    @State private var hasUserManuallySelectedAxisMode = false
    @State private var isRefreshingProgress = false

    @State private var visibleEntryLimit = 10
    @State private var isLoadingMore = false
    @State private var loadMoreError: String?
    @State private var historyRequestID = UUID()
    @State private var historyPageTask: Task<Void, Never>?

    init(
        card: AppCardItem,
        sessionStore: WorkoutSessionStore,
        authToken: String?,
        axisMode: Binding<ProgressChartAxisMode>,
        metricStyle: ProgressChartMetricStyle = .strength,
        linkedSessionID: String? = nil
    ) {
        self.card = card
        self.sessionStore = sessionStore
        self.authToken = authToken
        self._axisMode = axisMode
        self.metricStyle = metricStyle
        self.linkedSessionID = linkedSessionID

        let cachedProgress = linkedSessionID == nil ? authToken.flatMap { _ in
            card.exerciseID.flatMap(sessionStore.cachedProgress(forExerciseID:))
        } : nil
        self._progress = State(initialValue: cachedProgress)
        self._didFinishLoadingProgress = State(
            initialValue: cachedProgress != nil || card.exerciseID == nil || authToken == nil
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            chartContent
                .padding(.horizontal, -15)

            previousListContent
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            applyPreferredAxisMode(animated: false)
        }
        .task(id: "\(card.exerciseID ?? card.id.uuidString)-\(linkedSessionID ?? "me")") {
            historyPageTask?.cancel()
            historyPageTask = nil
            historyRequestID = UUID()
            visibleEntryLimit = 10
            isLoadingMore = false
            loadMoreError = nil
            hasUserManuallySelectedAxisMode = false
            applyPreferredAxisMode(animated: false)
            await loadProgress()
        }
        .onDisappear {
            historyRequestID = UUID()
            historyPageTask?.cancel()
            historyPageTask = nil
        }
        .onChange(of: authToken) { _, _ in
            historyRequestID = UUID()
            historyPageTask?.cancel()
            historyPageTask = nil
            isLoadingMore = false
        }
        .onChange(of: currentProgressSets) { _, _ in
            guard !hasUserManuallySelectedAxisMode else { return }
            applyPreferredAxisMode(animated: true)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Previously")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)

            Spacer(minLength: 0)

            ProgressChartAxisPicker(
                axisMode: $axisMode,
                metricStyle: metricStyle,
                onUserSelect: { _ in
                    hasUserManuallySelectedAxisMode = true
                }
            )
        }
        .padding(.horizontal, 9)
    }

    @ViewBuilder
    private var chartContent: some View {
        if shouldShowNoHistoryState {
            noHistoryView
        } else {
            ProgressChartView(
                repHistory: chartHistory,
                currentSessionSets: currentProgressSets,
                axisMode: $axisMode,
                metricStyle: metricStyle,
                showsTitle: false,
                showsControls: false,
                animatesBarsOnAppear: true,
                chartHorizontalPadding: 15,
                scrollsToLatestOnAppear: true,
                allowsLoadingMoreHistory: true,
                isLoadingHistory: shouldShowProgressSkeleton
            )
        }
    }

    private var shouldShowNoHistoryState: Bool {
        didFinishLoadingProgress
            && progressErrorMessage == nil
            && chartHistory.isEmpty
            && currentProgressSets.isEmpty
    }

    private var noHistoryView: some View {
        VStack(spacing: 12) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 28, weight: .medium, design: .rounded))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(AppTheme.accent)
                .frame(width: 64, height: 64)
                .background(AppTheme.accent.opacity(0.1), in: Circle())

            VStack(spacing: 4) {
                Text(linkedSessionID == nil ? "Your progress starts here" : "Their progress starts here")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                Text(linkedSessionID == nil
                    ? "Previous set data will show up here after you log this exercise."
                    : "Previous set data will show up here after they log this exercise.")
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 220)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var previousListContent: some View {
        if let progressErrorMessage, previousEntries.isEmpty {
            Text(progressErrorMessage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
        } else if !previousEntries.isEmpty {
            PreviousEntriesList(entries: previousEntries, metricStyle: metricStyle)
            if hasMoreEntries {
                Button {
                    historyPageTask?.cancel()
                    historyPageTask = Task { await showMoreHistory() }
                } label: {
                    HStack(spacing: 8) {
                        if isLoadingMore { ProgressView() }
                        Text(isLoadingMore ? "Loading older performances…" : "Show more")
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(isLoadingMore || isRefreshingProgress)
                .accessibilityLabel("Show older exercise performances")
            }
            if let loadMoreError {
                Text(loadMoreError).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var hasRemoteProgressSource: Bool {
        card.exerciseID != nil && authToken != nil
    }

    private var shouldShowProgressSkeleton: Bool {
        // Keep the initial placeholder until history AND preferred axis are
        // settled. Publishing history alone must not reveal a provisional layout.
        hasRemoteProgressSource && !didFinishLoadingProgress
    }

    private var chartHistory: [ExerciseProgressSession] {
        progress?.repHistory ?? card.progressHistory
    }

    private var currentProgressSets: [ExerciseProgressSet] {
        sessionStore.currentWorkoutSets(for: card).compactMap {
            $0.progressChartSet(usesTimedMetrics: metricStyle.usesTimedMetrics)
        }
    }

    @MainActor
    private var previousEntries: [PreviousExerciseEntry] {
        Array(allPreviousEntries.prefix(visibleEntryLimit))
    }

    @MainActor
    private var allPreviousEntries: [PreviousExerciseEntry] {
        let history = progress?.repHistory ?? card.progressHistory
        guard !history.isEmpty else { return Array(card.previousEntries.prefix(visibleEntryLimit)) }

        let sortedSessions = history.sorted { first, second in
            (first.dateValue ?? .distantPast) > (second.dateValue ?? .distantPast)
        }
        // Format only the rows that will actually be displayed.
        return sortedSessions.prefix(visibleEntryLimit).map { PreviousExerciseEntry(progressSession: $0) }
    }

    private var availableHistoryCount: Int {
        progress?.repHistory.count ?? max(card.progressHistory.count, card.previousEntries.count)
    }

    private var hasMoreEntries: Bool {
        availableHistoryCount > visibleEntryLimit || progress?.hasMoreHistory == true
    }

    @MainActor
    private func showMoreHistory() async {
        guard !isLoadingMore else { return }
        if availableHistoryCount > visibleEntryLimit {
            visibleEntryLimit += 10
            return
        }
        guard progress?.hasMoreHistory == true, let exerciseID = card.exerciseID, let authToken else { return }
        isLoadingMore = true
        loadMoreError = nil
        let requestID = historyRequestID
        let participant = linkedSessionID
        defer { if historyRequestID == requestID { isLoadingMore = false } }
        do {
            let offset = progress?.repHistory.count ?? 0
            let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)
            let page: ExerciseProgressResponse?
            if let participant {
                page = try await client.query(path: "sessions:getExerciseProgress",
                    args: LinkedExerciseProgressArgs(exerciseId: exerciseID, linkedSessionId: participant, historyOffset: offset),
                    authToken: authToken, as: ExerciseProgressResponse?.self)
            } else {
                page = try await client.exerciseProgress(exerciseID: exerciseID, authToken: authToken, offset: offset)
            }
            guard !Task.isCancelled, historyRequestID == requestID,
                  card.exerciseID == exerciseID, linkedSessionID == participant else { return }
            guard let page, page.exercise.id == exerciseID, let current = progress else { throw HistoryPageError.unavailable }
            progress = current.appendingHistoryPage(page)
            visibleEntryLimit += 10
        } catch {
            guard !Task.isCancelled, historyRequestID == requestID else { return }
            loadMoreError = "Could not load older performances. Tap Show more to retry."
        }
    }

    private enum HistoryPageError: Error { case unavailable }

    @MainActor
    private func loadProgress() async {
        guard let exerciseID = card.exerciseID, let authToken else {
            progress = nil
            didFinishLoadingProgress = true
            progressErrorMessage = nil
            applyPreferredAxisMode(animated: false)
            return
        }

        isRefreshingProgress = true
        defer { isRefreshingProgress = false }
        if linkedSessionID == nil, let cachedProgress = sessionStore.cachedProgress(forExerciseID: exerciseID) {
            progress = cachedProgress
            sessionStore.updateProgress(for: card, progress: cachedProgress)
            didFinishLoadingProgress = true
            progressErrorMessage = nil
            applyPreferredAxisMode(animated: false)
        }

        didFinishLoadingProgress = progress != nil
        progressErrorMessage = nil

        async let restoreCache: Void = sessionStore.restoreProgressCache()

        do {
            let result: ExerciseProgressResponse?
            if let linkedSessionID {
                result = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).query(
                    path: "sessions:getExerciseProgress",
                    args: LinkedExerciseProgressArgs(exerciseId: exerciseID, linkedSessionId: linkedSessionID),
                    authToken: authToken,
                    as: ExerciseProgressResponse?.self
                )
            } else {
                result = try await sessionStore.loadProgress(forExerciseID: exerciseID, authToken: authToken)
            }
            guard !Task.isCancelled else { return }
            progress = result
            if let result {
                // The selected participant owns this store, including their
                // positional suggestions and personal record benchmark.
                sessionStore.updateProgress(for: card, progress: result)
            }
            await restoreCache
            guard !Task.isCancelled else { return }
            // Initial history/axis selection settles before the chart entrance.
            applyPreferredAxisMode(animated: false)
        } catch is CancellationError {
            didFinishLoadingProgress = true
            return
        } catch {
            guard !Task.isCancelled else { return }
            await restoreCache
            guard !Task.isCancelled else { return }
            if linkedSessionID == nil, let cachedProgress = sessionStore.cachedProgress(forExerciseID: exerciseID) {
                progress = cachedProgress
                sessionStore.updateProgress(for: card, progress: cachedProgress)
                progressErrorMessage = nil
                applyPreferredAxisMode(animated: false)
            } else {
                progressErrorMessage = linkedSessionID == nil
                    ? "Could not load previous sets."
                    : "Could not load your friend’s exercise history."
            }
            applyPreferredAxisMode(animated: false)
        }

        didFinishLoadingProgress = true
    }

    @MainActor
    private func applyPreferredAxisMode(animated: Bool = false) {
        guard !hasUserManuallySelectedAxisMode else {
            return
        }

        let history = chartHistory
        if metricStyle.usesTimedMetrics, history.isEmpty, currentProgressSets.isEmpty {
            axisMode = .reps
            return
        }
        guard !history.isEmpty || !currentProgressSets.isEmpty else {
            return
        }

        didApplyPreferredAxisMode = true
        let preferred = ProgressChartAxisMode.preferredDefault(
            repHistory: history,
            currentSessionSets: currentProgressSets,
            metricStyle: metricStyle
        )
        if axisMode != preferred {
            if animated {
                withAnimation(.snappy(duration: 0.38, extraBounce: 0.05)) {
                    axisMode = preferred
                }
            } else {
                axisMode = preferred
            }
        }
    }
}

struct PreviousEntriesList: View {
    var entries: [PreviousExerciseEntry]
    var metricStyle: ProgressChartMetricStyle = .strength

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                PreviousEntryRow(entry: entry, metricStyle: metricStyle)

                if index != entries.count - 1 {
                    Divider()
                        .padding(.leading, 66)
                }
            }
        }
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 13.277))
    }
}

private struct PreviousEntryRow: View {
    var entry: PreviousExerciseEntry
    var metricStyle: ProgressChartMetricStyle = .strength

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(entry.date)
                .font(.system(size: 13.7, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 52, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                ExerciseSetSummaryText(sets: entry.sets, metricStyle: metricStyle)
                ForEach(Array(entry.sets.enumerated()), id: \.offset) { _, set in
                    if let comment = set.comment?.trimmingCharacters(in: .whitespacesAndNewlines), !comment.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ExerciseSetSummaryText(sets: [set], metricStyle: metricStyle)
                            Text(comment)
                                .font(.system(size: 13))
                                .foregroundStyle(AppTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(entry.daysAgo)
                .font(.system(size: 13.7, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .frame(minHeight: 44, alignment: .top)
    }
}

extension PreviousExerciseEntry {
    init(progressSession: ExerciseProgressSession) {
        let date = progressSession.dateValue
        self.init(
            id: progressSession.sessionID,
            date: date.map { PreviousEntriesDateFormatters.shortDate.string(from: $0) } ?? "Prev",
            daysAgo: date.map { PreviousEntriesDateFormatters.relative.localizedString(for: $0, relativeTo: Date()) } ?? "",
            sets: progressSession.sets.map {
                ExerciseSetSummary(
                    reps: String($0.reps),
                    weight: PreviousEntriesDateFormatters.weight($0.weight),
                    comment: $0.comments
                )
            }
        )
    }
}

private enum PreviousEntriesDateFormatters {
    static let shortDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    static func weight(_ weight: Double) -> String {
        weight.rounded() == weight ? String(Int(weight)) : String(format: "%.1f", weight)
    }
}
