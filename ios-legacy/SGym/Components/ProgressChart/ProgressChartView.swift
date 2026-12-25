import SwiftUI

struct ProgressChartView: View {
    let repHistory: [ExerciseProgressSession]
    let currentSessionSets: [ExerciseProgressSet]
    @Binding var axisMode: ProgressChartAxisMode
    var metricStyle: ProgressChartMetricStyle = .strength
    var showsTitle = true
    var showsControls = true
    var animatesBarsOnAppear = true
    var chartHorizontalPadding: CGFloat = 16
    var scrollsToLatestOnAppear = true
    var allowsLoadingMoreHistory = false
    var isLoadingHistory = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @State private var selectedSessionID: String?
    @State private var historicalSessionLimit = Self.historyPageSize
    @State private var scrollToOlderHistoryAfterUpdate = false
    @State private var lastAutoLoadOlderHistoryAt = Date.distantPast
    @State private var cachedLayoutKey: LayoutCacheKey?
    @State private var cachedLayout: ProgressChartLayout?
    @State private var hasRevealedChart = false
    private static let historyPageSize = 12
    private let barWidth: CGFloat = 56
    private let barSpacing: CGFloat = 10
    private let chartHeight: CGFloat = 200
    private let loadOlderHistoryID = "progress-chart-load-older"
    private let trailingPaddingID = "progress-chart-trailing-padding"
    private var stackColors: [Color] {
        if ActivityColorSettings.isDefaultColor(higherActivityHex) {
            return [
                Color(red: 0.14, green: 0.39, blue: 0.94),
                Color(red: 0.21, green: 0.52, blue: 0.98),
                Color(red: 0.34, green: 0.65, blue: 1),
                Color(red: 0.52, green: 0.76, blue: 1)
            ]
        }

        return [0.93, 0.78, 0.63, 0.48].map {
            ActivityColorSettings.bodyMapColor(at: $0, from: higherActivityHex)
        }
    }
    private let currentColor = AppTheme.primaryText

    private struct LayoutCacheKey: Equatable {
        let history: [ExerciseProgressSession]
        let currentSets: [ExerciseProgressSet]
        let historicalSessionLimit: Int
        let allowsLoadingMoreHistory: Bool
        let axisMode: ProgressChartAxisMode
        let metricStyle: ProgressChartMetricStyle
        let chartHeight: CGFloat
        let isLoadingHistory: Bool
    }

    var body: some View {
        Group {
            if let layout = chartLayout {
                VStack(alignment: .leading, spacing: 14) {
                    if showsTitle || showsControls {
                        HStack(alignment: .center, spacing: 12) {
                            if showsTitle {
                                Text("Progress")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(AppTheme.primaryText)
                                Spacer(minLength: 0)
                            }
                            if showsControls {
                                ProgressChartAxisPicker(axisMode: $axisMode, metricStyle: metricStyle)
                            }
                            if !showsTitle || !showsControls {
                                Spacer(minLength: 0)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                    }

                    chart(layout)
                        // Reveal the already-laid-out chart as one surface. Segment
                        // geometry and lazily mounted bar identities stay unchanged.
                        .opacity(shouldAnimateBars && !hasRevealedChart ? 0 : 1)
                        .offset(y: shouldAnimateBars && !hasRevealedChart ? 8 : 0)
                    tooltip(layout)
                        .padding(.horizontal, chartHorizontalPadding * 2)
                        .padding(.bottom, 16)
                }
                .transition(.opacity)
                .task {
                    guard !hasRevealedChart else { return }
                    if selectedSessionID == nil {
                        selectedSessionID = layout.sessions.last?.id
                    }
                    guard shouldAnimateBars else {
                        hasRevealedChart = true
                        return
                    }
                    // onAppear runs before the first frame and can coalesce the
                    // hidden and revealed states. Leave a frame for initial layout
                    // and the trailing scroll anchor before starting the entrance.
                    do { try await Task.sleep(for: .milliseconds(16)) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.28)) {
                        hasRevealedChart = true
                    }
                }
                .onChange(of: layout.sessionIDs) { _, ids in
                    if ids.isEmpty {
                        selectedSessionID = nil
                    } else if selectedSessionID.map({ ids.contains($0) }) != true {
                        selectedSessionID = ids.last
                    }

                }
                .onChange(of: repHistory.first?.id) { _, _ in
                    historicalSessionLimit = Self.historyPageSize
                    lastAutoLoadOlderHistoryAt = .distantPast
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    if showsTitle || showsControls {
                        HStack {
                            if showsTitle {
                                Text("Progress")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(AppTheme.primaryText)
                            }
                            Spacer()
                            if showsControls {
                                ProgressChartAxisPicker(axisMode: $axisMode, metricStyle: metricStyle)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                    }
                    ProgressChartLoadingPlaceholder()
                }
                .transition(.opacity)
            }
        }
        // Loading and loaded content occupy the same chart/tooltip footprint.
        .frame(minHeight: 320, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: cachedLayout == nil)

        .task(id: layoutCacheKey) {
            let key = layoutCacheKey
            guard !isLoadingHistory, cachedLayoutKey != key else { return }
            let history = repHistory
            let sets = currentSessionSets
            let limit = historicalSessionLimit
            let allowsMore = allowsLoadingMoreHistory
            let axis = axisMode
            let style = metricStyle
            let height = chartHeight
            let built = await Task.detached(priority: .userInitiated) {
                ProgressChartLayout.build(
                    repHistory: history,
                    currentSessionSets: sets,
                    historicalSessionLimit: limit,
                    allowsLoadingMoreHistory: allowsMore,
                    axisMode: axis,
                    metricStyle: style,
                    chartHeight: height
                )
            }.value
            guard !Task.isCancelled else { return }
            cachedLayoutKey = key
            cachedLayout = built
        }
    }
    private var shouldAnimateBars: Bool {
        animatesBarsOnAppear && !reduceMotion
    }

    private var chartLayoutAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.2)
            : .timingCurve(0.77, 0, 0.175, 1, duration: 0.26)
    }

    private var layoutCacheKey: LayoutCacheKey {
        LayoutCacheKey(
            history: repHistory,
            currentSets: currentSessionSets,
            historicalSessionLimit: historicalSessionLimit,
            allowsLoadingMoreHistory: allowsLoadingMoreHistory,
            axisMode: axisMode,
            metricStyle: metricStyle,
            chartHeight: chartHeight,
            isLoadingHistory: isLoadingHistory
        )
    }

    private var chartLayout: ProgressChartLayout? {
        isLoadingHistory ? nil : cachedLayout
    }

    private func loadOlderHistory() {
        GymHaptics.selection()
        scrollToOlderHistoryAfterUpdate = true
        historicalSessionLimit += Self.historyPageSize
    }

    private func autoLoadOlderHistoryIfNeeded(canLoadMoreHistory: Bool) {
        guard canLoadMoreHistory else { return }
        let now = Date()
        // Throttle while the user rests at the leading edge so one arrival
        // loads one page instead of chaining every geometry update.
        guard now.timeIntervalSince(lastAutoLoadOlderHistoryAt) > 0.8 else { return }
        lastAutoLoadOlderHistoryAt = now
        scrollToOlderHistoryAfterUpdate = true
        historicalSessionLimit += Self.historyPageSize
    }

    private func chart(_ layout: ProgressChartLayout) -> some View {
        ScrollViewReader { scrollProxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: barSpacing) {
                    if layout.canLoadMoreHistory {
                        loadOlderHistoryButton
                            .id(loadOlderHistoryID)
                            .onAppear {
                                autoLoadOlderHistoryIfNeeded(canLoadMoreHistory: layout.canLoadMoreHistory)
                            }
                    }

                    ForEach(layout.barModels) { model in
                        ProgressChartBar(
                            model: model,
                            metricStyle: metricStyle,
                            chartHeight: chartHeight,
                            barWidth: barWidth,
                            stackColors: stackColors,
                            currentColor: currentColor,
                            isSelected: selectedSessionID == model.session.id
                        ) {
                            GymHaptics.selection()
                            withAnimation(.snappy(duration: 0.2, extraBounce: 0.02)) {
                                selectedSessionID = selectedSessionID == model.session.id ? nil : model.session.id
                            }
                        }
                        .id(model.session.id)
                        .transition(
                            model.session.isCurrent
                                ? (reduceMotion
                                    ? .opacity
                                    : .offset(x: barWidth + barSpacing).combined(with: .opacity))
                                : .identity
                        )
                    }

                    Color.clear
                        .frame(width: max(chartHorizontalPadding - barSpacing, 0), height: 1)
                        .id(trailingPaddingID)
                }
                .padding(.top, 24)
                .padding(.bottom, 4)
                .padding(.horizontal, chartHorizontalPadding)
                .animation(chartLayoutAnimation, value: layout.sessionIDs)
            }
            .contentShape(.rect)
            .onTapGesture {
                guard selectedSessionID != nil else {
                    return
                }

                GymHaptics.selection()
                withAnimation(.snappy(duration: 0.2, extraBounce: 0.02)) {
                    selectedSessionID = nil
                }
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(scrollsToLatestOnAppear ? .trailing : .leading)
            .frame(height: chartHeight + 48)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.x + geometry.contentInsets.leading
            } action: { _, offsetX in
                guard offsetX <= 48 else { return }
                autoLoadOlderHistoryIfNeeded(canLoadMoreHistory: layout.canLoadMoreHistory)
            }

            .onChange(of: layout.sessionIDs) { previousIDs, sessionIDs in
                // Exercise history loads after this chart has appeared. Re-anchor
                // after that update so the latest session is visible immediately.
                guard !sessionIDs.isEmpty else { return }

                if scrollToOlderHistoryAfterUpdate {
                    scrollToOlderHistoryAfterUpdate = false
                    Task { @MainActor in
                        await Task.yield()
                        withAnimation(chartLayoutAnimation) {
                            if layout.canLoadMoreHistory {
                                scrollProxy.scrollTo(loadOlderHistoryID, anchor: .leading)
                            } else if let oldestSessionID = sessionIDs.first {
                                scrollProxy.scrollTo(oldestSessionID, anchor: .leading)
                            }
                        }
                    }
                    return
                }

                guard scrollsToLatestOnAppear else { return }

                Task { @MainActor in
                    await Task.yield()
                    // Cached/initial history starts at its final offset. Only
                    // an addition to an already visible chart needs to scroll.
                    withAnimation(previousIDs.isEmpty ? nil : chartLayoutAnimation) {
                        scrollProxy.scrollTo(trailingPaddingID, anchor: .trailing)
                    }
                }
            }
        }
    }

    private var loadOlderHistoryButton: some View {
        Button {
            loadOlderHistory()
        } label: {
            VStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AppTheme.primaryText.opacity(0.06))
                    .overlay {
                        VStack(spacing: 7) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .bold))

                            Text("Load\nolder")
                                .font(.system(size: 11, weight: .semibold))
                                .multilineTextAlignment(.center)
                                .lineSpacing(1)
                        }
                        .foregroundStyle(AppTheme.secondaryText)
                    }
                    .frame(width: barWidth, height: chartHeight)

                Text("Older")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: barWidth)
            }
        }
        .buttonStyle(WorkoutExercisePressButtonStyle())
        .accessibilityLabel("Load older chart data")
        .accessibilityHint("Adds older exercise sessions to the chart")
    }

    private func tooltip(_ layout: ProgressChartLayout) -> some View {
        let selectedSession = selectedSession(in: layout)

        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                if let selectedSession {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(selectedSession.isCurrent ? "Now" : Self.longDateFormatter.string(from: selectedSession.dateValue ?? Date()))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)

                        Text(selectedSession.isCurrent ? "Current session" : relativeDateText(for: selectedSession.dateValue))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    if axisMode == .oneRepMax, let best = ProgressChartLayout.bestEstimatedOneRepMax(in: selectedSession.sets) {
                        estimatedRecordText(best.set)
                    } else {
                        formattedSetsText(selectedSession.sets, baseOpacity: 0.82)
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.72)
                    }
                } else if let record = personalRecord(in: layout) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(axisMode == .oneRepMax ? "Best estimated 1RM" : "Personal record")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)

                        Text(relativeDateText(for: record.date))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    if axisMode == .oneRepMax {
                        estimatedRecordText(record.set)
                    } else {
                        formattedRecordText(record.set, baseOpacity: 0.82)
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .minHeight(42)
    }

    private func estimatedRecordText(_ set: ExerciseProgressSet) -> some View {
        Text("≈ \(WorkoutMetricFormat.formatWeight(ProgressChartLayout.estimatedOneRepMax(set).rounded())) lb est. 1RM · from \(set.reps) @ \(WorkoutMetricFormat.formatWeight(set.weight)) lb")
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(AppTheme.secondaryText)
            .lineLimit(2)
    }

    private func selectedSession(in layout: ProgressChartLayout) -> ProgressChartSession? {
        guard let selectedSessionID else { return nil }
        return layout.sessions.first { $0.id == selectedSessionID }
    }

    private func personalRecord(in layout: ProgressChartLayout) -> (sessionID: String, set: ExerciseProgressSet, date: Date?)? {
        if axisMode == .oneRepMax {
            guard let bar = layout.barModels.first(where: { $0.segments.contains(where: \.isPersonalRecord) }),
                  let set = bar.segments.first?.set else { return nil }
            return (bar.session.id, set, bar.session.dateValue)
        }
        let allSets = layout.sessions.flatMap { session in
            session.sets.map { set in
                (sessionID: session.id, set: set, date: session.dateValue)
            }
        }

        let rankedSets: [(sessionID: String, set: ExerciseProgressSet, date: Date?)]
        switch metricStyle {
        case .strength:
            rankedSets = allSets.filter { $0.set.weight > 0 }
        case .timed:
            rankedSets = allSets.filter { $0.set.reps > 0 }
        }

        guard let bestSet = rankedSets.max(by: { lhs, rhs in
            isWorseRecord(lhs.set, than: rhs.set)
        }) else {
            return nil
        }

        return allSets.first {
            isSameRecord($0.set, as: bestSet.set)
        }
    }

    private func isWorseRecord(_ lhs: ExerciseProgressSet, than rhs: ExerciseProgressSet) -> Bool {
        switch metricStyle {
        case .strength:
            if lhs.weight != rhs.weight {
                return lhs.weight < rhs.weight
            }
            return lhs.reps < rhs.reps
        case .timed:
            if lhs.reps != rhs.reps {
                return lhs.reps < rhs.reps
            }
            return lhs.weight < rhs.weight
        }
    }

    private func isSameRecord(_ lhs: ExerciseProgressSet, as rhs: ExerciseProgressSet) -> Bool {
        switch metricStyle {
        case .strength:
            return lhs.weight > 0
                && abs(lhs.weight - rhs.weight) < 0.001
                && lhs.reps == rhs.reps
        case .timed:
            return lhs.reps > 0
                && lhs.reps == rhs.reps
                && abs(lhs.weight - rhs.weight) < 0.001
        }
    }

    private func formattedSetsText(_ sets: [ExerciseProgressSet], baseOpacity: Double = 0.82) -> Text {
        var result = Text("")
        let baseColor = AppTheme.primaryText.opacity(baseOpacity)
        let semitransparentColor = AppTheme.primaryText.opacity(baseOpacity * 0.5)
        
        for (index, set) in sets.enumerated() {
            if index > 0 {
                result = Text("\(result)\(Text("  •  ").foregroundColor(semitransparentColor))")
            }
            result = Text("\(result)\(formattedSetText(set, baseColor: baseColor, secondaryColor: semitransparentColor))")
        }
        return result
    }

    private func formattedRecordText(_ set: ExerciseProgressSet, baseOpacity: Double = 0.82) -> Text {
        let baseColor = AppTheme.primaryText.opacity(baseOpacity)
        let semitransparentColor = AppTheme.primaryText.opacity(baseOpacity * 0.5)
        
        return formattedSetText(set, baseColor: baseColor, secondaryColor: semitransparentColor)
    }

    private func formattedSetText(
        _ set: ExerciseProgressSet,
        baseColor: Color,
        secondaryColor: Color
    ) -> Text {
        switch metricStyle {
        case .strength:
            return Text("\(Text("\(set.reps)").foregroundColor(baseColor))\(Text(" @ ").foregroundColor(secondaryColor))\(Text(WorkoutMetricFormat.formatWeight(set.weight)).foregroundColor(baseColor))\(Text(" lbs").foregroundColor(secondaryColor))")
        case .timed:
            return Text("\(Text(WorkoutMetricFormat.durationPhrase(seconds: set.reps)).foregroundColor(baseColor))\(Text("  •  ").foregroundColor(secondaryColor))\(Text("\(WorkoutMetricFormat.percentLabel(set.weight))%").foregroundColor(baseColor))")
        }
    }

    private func relativeDateText(for date: Date?) -> String {
        guard let date else { return "" }
        return Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    private static let longDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

private extension View {
    func minHeight(_ height: CGFloat) -> some View {
        frame(minHeight: height, alignment: .topLeading)
    }
}

struct ProgressChartLoadingPlaceholder: View {

    private let barHeights: [CGFloat] = [92, 126, 110, 154, 134]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: 10) {
                Spacer(minLength: 0)

                ForEach(Array(barHeights.enumerated()), id: \.offset) { _, height in
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AppTheme.primaryText.opacity(0.09))
                        .frame(width: 56, height: height)
                }
            }
            .frame(height: 224, alignment: .bottom)
            .padding(.horizontal, 15)
            .padding(.top, 24)

            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(AppTheme.primaryText.opacity(0.10))
                    .frame(width: 136, height: 12)

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(AppTheme.primaryText.opacity(0.07))
                    .frame(width: 92, height: 10)
            }
            .padding(.horizontal, 30)
            .padding(.bottom, 16)
        }
        .frame(height: 320)
        .background(AppTheme.surface, in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading previous exercise data")
    }
}
