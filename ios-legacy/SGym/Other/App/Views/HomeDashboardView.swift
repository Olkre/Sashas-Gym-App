import SwiftUI

struct HomeDashboardView: View {
    let user: AppUser
    let exercises: [Exercise]
    let recentSessions: [RecentSession]
    let calendarSummary: CalendarSummary?
    let muscleUsageSummary: [MuscleUsageSummaryItem]?
    let muscleMapPeriodLabel: String
    let isBrowsingCurrentWeek: Bool
    let communityActivity: [CommunityActivity]
    let communityRanks: [String: Int]
    let authToken: String?
    let weeklyTargets: [WeeklyTargetItem]
    @Binding var selectedWeekStart: Date
    let refresh: () async -> Void
    let refreshWeeklyTargets: () async -> Void
    let isShowingCachedError: Bool
    let isSessionStatusLoaded: Bool
    let workoutExercises: [WorkoutExercise]
    let sessionStartDate: Date?
    let isStartingNewSession: Bool
    let startSession: () -> Void
    let continueSession: () -> Void
    let openRecentSession: (RecentSession) -> Void
    let deleteRecentSession: (RecentSession) async throws -> Void

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var sessionDeletion: SessionDeletionUndo
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    private var isCompactHeight: Bool { verticalSizeClass == .compact }

    private var isSessionActive: Bool {
        !isStartingNewSession && (sessionStartDate != nil || !workoutExercises.isEmpty)
    }

    var body: some View {
        GeometryReader { geometry in
            let horizontalInset = AppTheme.Spacing.screen * 2
            let availableWidth = max(0, geometry.size.width - horizontalInset)
            let usesColumns = availableWidth >= 720 && !dynamicTypeSize.isAccessibilitySize
            // Duo can report either a compact-height half-open width or a tall
            // unfolded canvas. In both cases the two panes are peers, so avoid
            // letting the dashboard sidebar collapse to a narrow rail.
            let usesBalancedColumns = availableWidth >= 1_400
                || (verticalSizeClass == .compact && availableWidth >= 900)

            if usesColumns {
                let columnSpacing = AppTheme.Spacing.standard
                let sidebarWidth = usesBalancedColumns
                    ? max(0, (availableWidth - columnSpacing) / 2)
                    : min(430, max(300, availableWidth * 0.38))
                HStack(alignment: .top, spacing: AppTheme.Spacing.standard) {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
                            Color.clear
                                .frame(height: AppTheme.Spacing.content)
                            if let calendarSummary {
                                HomeHighlightsStrip(
                                    calendarSummary: calendarSummary,
                                    selectedMonth: selectedWeekStart,
                                    isCompact: true
                                )
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            bodyMap(height: min(620, max(300, geometry.size.height - 150)))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(width: sidebarWidth, alignment: .topLeading)
                        .padding(.bottom, AppTheme.Spacing.standard)
                    }
                    .scrollIndicators(.hidden)
                    .frame(width: sidebarWidth)
                    .frame(maxHeight: .infinity, alignment: .top)

                    rightColumn
                        .frame(width: max(0, availableWidth - sidebarWidth - columnSpacing), alignment: .top)
                }
                .padding(.horizontal, AppTheme.Spacing.screen)
                .padding(.top, 0)
                .padding(.bottom, 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                homeScrollView(includesSummary: true)
            }
        }
        .modifier(SessionDeletionToast(deletion: sessionDeletion, showsBanner: false))
    }

    private var rightColumn: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppTheme.Spacing.standard) {
                if isShowingCachedError {
                    Label("Some data is cached. Pull to refresh or try again later.", systemImage: "wifi.exclamationmark")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.orange)
                }

                calendarAndTargets
                activitySections
                AppVersionFooter()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, AppTheme.Spacing.content)
            .padding(.bottom, 0)
        }
        .defaultScrollAnchor(.top, for: .initialOffset)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .refreshable {
            await refresh()
        }
        .safeAreaInset(edge: .bottom) {
            sessionActionBar
                .frame(maxWidth: isCompactHeight ? 480 : 640)
                .padding(.horizontal, AppTheme.Spacing.screen)
                .padding(.bottom, isCompactHeight ? AppTheme.Spacing.compact : AppTheme.Spacing.standard)
                .frame(maxWidth: .infinity)
        }
    }

    private func homeScrollView(includesSummary: Bool) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppTheme.Spacing.standard) {
                if includesSummary {
                    highlights
                        // Keep the first dashboard content below the status bar.
                        // The previous negative inset made the calendar/header render
                        // underneath the Dynamic Island on tall iPhones.
                        .padding(.top, isCompactHeight ? AppTheme.Spacing.related : AppTheme.Spacing.content)
                        .padding(.bottom, AppTheme.Spacing.related)
                }

                if isShowingCachedError {
                    Label("Some data is cached. Pull to refresh or try again later.", systemImage: "wifi.exclamationmark")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                calendarAndTargets

                if includesSummary {
                    bodyMap()
                }

                activitySections
                AppVersionFooter()
            }
            .padding(.horizontal, includesSummary ? AppTheme.Spacing.screen : 0)
            .padding(.bottom, AppTheme.Spacing.standard)
        }
        .defaultScrollAnchor(.top, for: .initialOffset)
        .id(includesSummary)
        .refreshable {
            await refresh()
        }
        .safeAreaInset(edge: .bottom) {
            if includesSummary {
                sessionActionBar
                .frame(maxWidth: isCompactHeight ? 480 : 640)
                .padding(.horizontal, includesSummary ? AppTheme.Spacing.screen : 0)
                .padding(.bottom, isCompactHeight ? AppTheme.Spacing.compact : AppTheme.Spacing.standard)
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private var highlights: some View {
        if let calendarSummary {
            HomeHighlightsStrip(calendarSummary: calendarSummary, selectedMonth: selectedWeekStart)
        }
    }

    @ViewBuilder
    private var calendarAndTargets: some View {
        HomeWeekCalendar(
            summary: calendarSummary,
            recentSessions: recentSessions,
            openSession: openRecentSession,
            currentWeekStart: $selectedWeekStart
        )

        WeeklyTargetSection(
            items: weeklyTargets,
            exercises: exercises,
            authToken: authToken,
            refresh: refreshWeeklyTargets
        )
    }

    private func bodyMap(height: CGFloat? = nil) -> some View {
        MuscleMapCardView(
            items: muscleUsageSummary,
            weeklyTargets: isBrowsingCurrentWeek ? weeklyTargets : nil,
            periodLabel: muscleMapPeriodLabel,
            gender: user.bodyMapGender,
            weekStart: selectedWeekStart,
            onShowCurrentWeek: isBrowsingCurrentWeek
                ? nil
                : {
                    selectedWeekStart = Calendar.current.startOfWeek(containing: Date())
                },
            diagramHeight: height.map { max(80, $0 - 44) } ?? 286,
            cardHeight: height ?? 292,
            diagramPadding: height == nil ? AppTheme.Spacing.content : AppTheme.Spacing.compact,
            diagramVerticalOffset: height == nil ? -8 : 0,
            stacksMetadata: height != nil
        )
    }

    @ViewBuilder
    private var activitySections: some View {
        CommunityActivitySection(
            activity: communityActivity,
            ranks: communityRanks,
            authToken: authToken
        )

        RecentExercisesSection(exercises: exercises, authToken: authToken)
        previousSessionsSection
        WeightProgressSection(authToken: authToken)
        FeedbackSection(authToken: authToken)
        ChangelogSection()
    }

    private var sessionActionBar: some View {
        Group {
            VStack(spacing: 8) {
                if !sessionDeletion.pendingSessionIDs.isEmpty {
                    SessionDeletionToastBanner(deletion: sessionDeletion)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                Group {
                    if #available(iOS 26, *) {
                        GlassEffectContainer {
                            sessionActionButton
                                .glassEffect(
                                    .regular.tint(sessionActionTint.opacity(colorScheme == .dark ? 0.28 : 0.20)).interactive(),
                                    in: .rect(cornerRadius: 28, style: .continuous)
                                )
                        }
                    } else {
                        sessionActionButton
                            .background(sessionActionTint.opacity(colorScheme == .dark ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    }
                }
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.88), value: !sessionDeletion.pendingSessionIDs.isEmpty)
    }

    @Environment(\.colorScheme) private var colorScheme

    private var sessionActionButton: some View {
        Button {
            if isSessionActive {
                continueSession()
            } else {
                startSession()
            }
        } label: {
            VStack(alignment: .center, spacing: AppTheme.Spacing.compact) {
                HStack(spacing: AppTheme.Spacing.related) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(sessionActionTint)

                    Text(isSessionActive ? "Continue session" : "Start session")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText)
                }
                .frame(maxWidth: .infinity, alignment: .center)

                if let activeSessionMetadata {
                    Text(activeSessionMetadata)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(AppTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, AppTheme.Spacing.content)
            .padding(.vertical, isCompactHeight ? AppTheme.Spacing.related : AppTheme.Spacing.content)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var sessionActionTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    private var workoutStatusText: String {
        guard isSessionStatusLoaded else {
            return "Checking saved session"
        }

        if let sessionStartDate {
            let setCount = workoutExercises.reduce(0) { $0 + $1.sets.count }
            return "Started \(sessionStartDate.formatted(date: .abbreviated, time: .shortened)) with \(workoutExercises.count) exercises and \(setCount) sets"
        }

        if workoutExercises.isEmpty {
            return "No active workout"
        }

        return "\(workoutExercises.count) exercises in draft"
    }

    private var activeSessionMetadata: String? {
        guard !isStartingNewSession, isSessionStatusLoaded, let sessionStartDate else {
            return nil
        }

        let exerciseCount = workoutExercises.count
        let relativeStart = sessionStartDate.formatted(
            .relative(presentation: .named, unitsStyle: .wide)
        )

        return "Started \(relativeStart) with \(exerciseCount) \(exerciseCount == 1 ? "exercise" : "exercises")"
    }

    private var visibleRecentSessions: [RecentSession] {
        recentSessions.filter { !sessionDeletion.hiddenSessionIDs.contains($0.id) }
    }

    private var previousSessionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Previous sessions").font(.headline)
                Spacer()
                NavigationLink("View all") {
                    SessionsListView(
                        initialSessions: recentSessions,
                        authToken: authToken,
                        openSession: openRecentSession,
                        deleteSession: deleteRecentSession
                    )
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .modifier(LiquidGlassPillButtonStyle())
                .buttonStyle(.plain)
            }

            if visibleRecentSessions.isEmpty {
                Text("Completed workouts will show up here after your first synced session.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AppTheme.Spacing.content)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22))
            } else {
                let displayedSessions = Array(visibleRecentSessions.prefix(5))

                VStack(spacing: 2) {
                    ForEach(Array(displayedSessions.enumerated()), id: \.element.id) { index, session in
                        Button {
                            openRecentSession(session)
                        } label: {
                            RecentSessionRow(
                                session: session,
                                isFirst: index == displayedSessions.startIndex,
                                isLast: index == displayedSessions.index(before: displayedSessions.endIndex)
                            )
                        }
                        .foregroundStyle(.primary)
                        .buttonStyle(RecentSessionPressButtonStyle())
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                sessionDeletion.schedule(sessionID: session.id) {
                                    try await deleteRecentSession(session)
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct RecentSessionPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: configuration.isPressed)
    }
}

private struct ChangelogSection: View {
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    private let entries = [
        ChangelogEntry(
            title: "Live coach responses",
            detail: "See the coach’s tool activity and response appear as it works.",
            systemImage: "text.bubble"
        ),
        ChangelogEntry(
            title: "Faster exercise progress charts",
            detail: "Charts prepare in the background and animate bars as they come into view.",
            systemImage: "chart.bar.xaxis"
        ),
        ChangelogEntry(
            title: "Community exercise recommendations",
            detail: "See what others are training first, with consistent preview cards.",
            systemImage: "person.2"
        ),
        ChangelogEntry(
            title: "Coach fast router",
            detail: "Choose the Jev fast router from Coach chat settings.",
            systemImage: "brain.head.profile"
        ),
        ChangelogEntry(
            title: "Smoother exercise creation",
            detail: "The create-exercise sheet now adapts better to different screen sizes.",
            systemImage: "plus.circle"
        ),
        ChangelogEntry(
            title: "More reliable workout history",
            detail: "Recent sessions and completed workouts refresh more consistently.",
            systemImage: "clock.arrow.circlepath"
        ),
        ChangelogEntry(
            title: "Reset unfinished workouts",
            detail: "Clear the local session cache from Account → Advanced.",
            systemImage: "arrow.clockwise"
        )
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
            Text("Changelog")
                .font(.headline)

            VStack(alignment: .leading, spacing: AppTheme.Spacing.content) {
                ForEach(entries) { entry in
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.title)
                                .font(.subheadline.weight(.semibold))
                            Text(entry.detail)
                                .font(.footnote)
                                .foregroundStyle(AppTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: entry.systemImage)
                            .foregroundStyle(changelogTint)
                            .frame(width: 24)
                    }
                }
            }
            .padding(AppTheme.Spacing.content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private var changelogTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }
}

private struct ChangelogEntry: Identifiable {
    let title: String
    let detail: String
    let systemImage: String

    var id: String { title }
}

private struct AppVersionFooter: View {
    private var version: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "Unknown"
    }

    var body: some View {
        Text("Version \(version)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(AppTheme.secondaryText.opacity(0.68))
            .frame(maxWidth: .infinity)
            .padding(.top, AppTheme.Spacing.related)
            .textSelection(.enabled)
            .accessibilityLabel("App version \(version)")
    }
}
