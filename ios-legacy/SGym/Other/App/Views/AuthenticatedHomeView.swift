import ActivityKit
import PostHog
import SwiftUI
import UIKit
import WidgetKit

private enum SessionPresentationRoute {
    case session
    case summary(SessionSummaryData)
}

private enum AppTab: Hashable {
    case home
    case chat
    case settings
}

struct AuthenticatedHomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel: ExerciseHomeViewModel
    @StateObject private var sessionDeletion = SessionDeletionUndo()
    @State private var profileTabImage: UIImage?
    @State private var selectedTab: AppTab = .home
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tabBarVisibility = TabBarVisibilityController()
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @State private var showsExerciseLibrary = false
    @State private var didAttemptLaunchRouting = false
    @State private var sessionPresentationRoute: SessionPresentationRoute?
    @State private var isStartingNewSession = false
    @State private var isEndingCurrentSession = false
    @State private var sessionSaveError: String?
    @State private var pendingSaveSummary: SessionSummaryData?
    @State private var endingSessionStartDate: Date?
    @State private var endingSessionEndDate: Date?
    @State private var endingSessionCards: [AppCardItem]?
    @State private var endingSessionExercises: [WorkoutExercise]?
    @State private var selectedRecentSession: RecentSession?
    @State private var linkedPlannedWorkoutID: String?
    @ObservedObject private var universalLinks = UniversalLinkCenter.shared
    @ObservedObject private var appIntentCenter = SGymAppIntentCenter.shared
    @State private var showStreakToast = false
    @State private var streakToast = Toast.streakContinuation(days: 1)
    @Namespace private var currentSessionNamespace

    let user: AppUser
    let authToken: String?
    let isRestoringSession: Bool
    let refreshAuthToken: () async -> String?
    let refreshCurrentUser: () async -> Void
    let linkOAuth: (OAuthProvider) async -> Void
    let logout: () -> Void
    let changeDataEnvironment: (DataEnvironment) -> Void

    init(
        user: AppUser,
        authToken: String?,
        isRestoringSession: Bool = false,
        refreshAuthToken: @escaping () async -> String?,
        refreshCurrentUser: @escaping () async -> Void,
        linkOAuth: @escaping (OAuthProvider) async -> Void,
        logout: @escaping () -> Void,
        changeDataEnvironment: @escaping (DataEnvironment) -> Void
    ) {
        self.user = user
        self.authToken = authToken
        self.isRestoringSession = isRestoringSession
        self.refreshAuthToken = refreshAuthToken
        self.refreshCurrentUser = refreshCurrentUser
        self.linkOAuth = linkOAuth
        self.logout = logout
        self.changeDataEnvironment = changeDataEnvironment
        _viewModel = StateObject(wrappedValue: ExerciseHomeViewModel(cacheUserID: user.id))
        _sessionPresentationRoute = State(initialValue:
            ExerciseHomeViewModel.hasCachedLaunchSession(cacheUserID: user.id) ? .session : nil
        )
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                homeContent
                    .navigationTitle("")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(isPresented: $showsExerciseLibrary) {
                        ExerciseLibraryView(exercises: viewModel.exercises, authToken: authToken)
                    }
            }
            .tabItem {
                Image(uiImage: HomeTabIcon.image)
                    .renderingMode(.template)
                    .accessibilityLabel("Home")
            }
            .tag(AppTab.home)

            NavigationStack {
                coachTabContent
                    .toolbarVisibility(tabBarVisibility.isHidden ? .hidden : .visible, for: .tabBar)
            }
            .tabItem {
                Image(systemName: "message.fill")
                    .accessibilityLabel("Chat")
            }
            .tag(AppTab.chat)

            AccountSettingsView(
                user: user,
                authToken: authToken,
                refreshAuthToken: refreshAuthToken,
                refreshUser: refreshCurrentUser,
                linkOAuth: linkOAuth,
                signOut: logout,
                changeDataEnvironment: changeDataEnvironment,
                clearLocalSessionCache: viewModel.clearLocalSessionCache,
                isEmbeddedInTab: true
            )
            .tabItem {
                if let profileTabImage {
                    Image(uiImage: profileTabImage)
                        .renderingMode(.original)
                        .accessibilityLabel("Settings")
                } else {
                    Image(systemName: "person.crop.circle")
                        .accessibilityLabel("Settings")
                }
            }
            .tag(AppTab.settings)
        }
        .safeAreaInset(edge: .bottom) {
            if sessionPresentationRoute == nil {
                sessionSaveSnackbar
            }
        }
        .tint(tabIconTint)
        .onChange(of: selectedTab) { _, tab in
            if tab != .chat {
                tabBarVisibility.reveal()
            }
        }
        .onChange(of: reduceMotion, initial: true) { _, reduceMotion in
            tabBarVisibility.reduceMotion = reduceMotion
        }
        .task(id: user.image) {
            await loadProfileTabImage()
        }
        .fullScreenCover(
                isPresented: sessionPresentationBinding,
                onDismiss: {
                    isStartingNewSession = false
                    if viewModel.isEditingCompletedSession && !isEndingCurrentSession {
                        viewModel.discardCompletedSessionEdits()
                    }
                    resetCurrentSessionPresentation()
                }
            ) {
                CurrentSessionCover(route: sessionPresentationRoute) {
                    CurrentSessionContainerView(
                        viewModel: viewModel,
                        cards: endingSessionCards ?? currentSessionCards,
                        exercises: viewModel.exercises,
                        authToken: authToken,
                        refreshAuthToken: refreshAuthToken,
                        userID: user.id,
                        bodyMapGender: user.bodyMapGender,
                        namespace: currentSessionNamespace,
                        sessionStartDate: endingSessionStartDate ?? viewModel.sessionStartDate,
                        sessionEndDate: endingSessionEndDate,
                        summary: presentedSessionSummary,
                        isSummaryRestartEnabled: !isEndingCurrentSession && sessionSaveError == nil,
                        onSummaryDone: { sessionPresentationRoute = nil },
                        onSummaryRestart: restartSessionFromSummary,
                        onSummaryBack: { sessionPresentationRoute = .session },
                        finish: finishCurrentSessionView,
                        reauthenticate: logout,
                        communityActivity: viewModel.communityActivity
                    )
                    .id(viewModel.sessionReplacementGeneration)
                }
                .safeAreaInset(edge: .bottom) {
                    sessionSaveSnackbar
                }
                .interactiveDismissDisabled(presentedSessionSummary == nil && isEndingCurrentSession)
                .task {
                    // Let the cover render before draft/widget persistence runs.
                    guard isStartingNewSession else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    viewModel.startSession()
                    // Celebrate the existing streak when a new workout opens.
                    // Starting a workout does not count it as completed.
                    guard let days = viewModel.calendarSummary?.streak, days > 0 else { return }
                    do {
                        try await Task.sleep(for: .milliseconds(500))
                    } catch {
                        return
                    }
                    guard !Task.isCancelled, !isEndingCurrentSession,
                          case .session = sessionPresentationRoute else { return }
                    streakToast = .streakContinuation(days: days)
                    showStreakToast = true
                }
            }
            .fullScreenCover(item: $selectedRecentSession) { session in
                PreviousSessionCurrentView(
                    session: session,
                    authToken: authToken,
                    refreshAuthToken: refreshAuthToken,
                    restartSession: { recentSession in
                        await MainActor.run {
                            guard !isEndingCurrentSession, sessionSaveError == nil else { return }
                            viewModel.restartCompletedSession(recentSession)
                            openCurrentSession()
                        }
                    },
                    editSession: { recentSession in
                        guard !isEndingCurrentSession, sessionSaveError == nil else {
                            throw ConvexClientError.query("Your workout is still saving. Try again in a moment.")
                        }
                        let effectiveAuthToken = await refreshAuthToken() ?? authToken
                        guard !isEndingCurrentSession, sessionSaveError == nil else {
                            throw ConvexClientError.query("Your workout is still saving. Try again in a moment.")
                        }
                        try await viewModel.editCompletedSession(
                            recentSession,
                            authToken: effectiveAuthToken
                        )
                        await MainActor.run {
                            openCurrentSession()
                        }
                    },
                    deleteSession: { recentSession in
                        guard let authToken else {
                            throw NSError(
                                domain: "AuthenticatedHomeView",
                                code: 401,
                                userInfo: [NSLocalizedDescriptionKey: "Sign in again to delete sessions."]
                            )
                        }
                        try await viewModel.deleteCompletedSession(recentSession, authToken: authToken)
                    },
                    onSessionImageUpdated: { updated in
                        viewModel.updateRecentSessionImage(updated)
                    }
                )
            }
            .dynamicIslandToast(isPresented: $showStreakToast, value: streakToast)
            .task(id: "\(universalLinks.generation)-\(isRestoringSession)-\(authToken ?? "")") {
                await openPendingUniversalLink()
            }
            .task(id: "\(appIntentCenter.generation)-\(isRestoringSession)") {
                handlePendingAppIntent()
            }
            .task(id: "\(authToken ?? "guest")-\(isRestoringSession)") {
                guard !isRestoringSession else { return }
                await AppVersionReporter.reportIfDue(userID: user.id, authToken: authToken)
            }
            .task(id: "\(authToken ?? "guest")-\(isRestoringSession)") {
                guard !isRestoringSession, !isEndingCurrentSession, sessionSaveError == nil else { return }
                let shouldPresentRestoredSession = !didAttemptLaunchRouting && !viewModel.hasFreshActiveSession
                didAttemptLaunchRouting = true
                let didRestoreSession = await viewModel.checkAndRestoreActiveSession(authToken: authToken)
                guard !Task.isCancelled else { return }
                if didRestoreSession, shouldPresentRestoredSession, selectedTab == .home, !isEndingCurrentSession, sessionSaveError == nil {
                    openCurrentSession()
                }

                await viewModel.loadExercises(
                    authToken: authToken,
                    refreshAuthToken: refreshAuthToken
                )
            }
            .onChange(of: viewModel.sessionRestorationGeneration) { _, _ in
                if viewModel.sessionStartDate == nil, !isEndingCurrentSession,
                   sessionSaveError == nil, case .session = sessionPresentationRoute {
                    sessionPresentationRoute = nil
                }
            }
            .task(id: user.bodyMapGender.rawValue) {
                if WeeklyBodyMapStorage.saveBodyMapGender(user.bodyMapGender.rawValue) {
                    WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyBodyMapWidget")
                }
            }
            .onChange(of: scenePhase) { _, phase in
                guard !isRestoringSession else { return }
                switch phase {
                case .active:
                    viewModel.setHistoryPreloadingEnabled(true)
                    Task {
                        await refreshHome()
                        await AppVersionReporter.reportIfDue(userID: user.id, authToken: authToken)
                    }
                case .inactive, .background:
                    viewModel.setHistoryPreloadingEnabled(false)
                    Task {
                        await viewModel.flushPendingWorkoutChanges()
                    }
                @unknown default:
                    break
                }
            }
        .environmentObject(sessionDeletion)
        .disabled(isRestoringSession)
    }

    private var tabIconTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    private func openPendingUniversalLink() async {
        guard !isRestoringSession, let destination = universalLinks.pending else { return }
        switch destination {
        case .home:
            universalLinks.clear(destination)
        case .dashboard:
            selectedTab = .home
            universalLinks.clear(destination)
        case .exercises:
            selectedTab = .home
            showsExerciseLibrary = true
            universalLinks.clear(destination)
        case .session(let id):
            await openLinkedSession(id, destination: destination)
        case .plannedWorkout(let id):
            await openLinkedPlannedWorkout(id, destination: destination)
        }
    }

    private func handlePendingAppIntent() {
        guard !isRestoringSession, let action = appIntentCenter.pendingAction else { return }
        appIntentCenter.clear(action)
        switch action {
        case .startWorkout:
            openStartedSession()
        case .openExercises:
            selectedTab = .home
            showsExerciseLibrary = true
        case .openCoach:
            selectedTab = .chat
        }
    }

    private func openLinkedSession(_ id: String, destination: UniversalLinkDestination) async {
        if let existing = viewModel.recentSessions.first(where: { $0.id == id }) {
            guard universalLinks.pending == destination else { return }
            universalLinks.clear(destination)
            linkedPlannedWorkoutID = nil
            openRecentSession(existing)
            return
        }

        guard let authToken else { return }
        let session: RecentSession?
        do {
            session = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL).queryOptional(
                path: "home:sessionForLink",
                args: ConvexSessionIdArgs(sessionId: id),
                authToken: authToken,
                as: RecentSession.self
            )
        } catch {
            guard !Task.isCancelled, universalLinks.pending == destination else { return }
            universalLinks.clear(destination)
            return
        }

        guard !Task.isCancelled, universalLinks.pending == destination else { return }
        universalLinks.clear(destination)
        guard let session else { return }

        if session.status == "active" {
            guard !isEndingCurrentSession, sessionSaveError == nil else {
                openCurrentSession()
                return
            }
            if viewModel.remoteSessionID != session.id {
                _ = await viewModel.checkAndRestoreActiveSession(authToken: authToken)
            }
            guard !Task.isCancelled else { return }
            if viewModel.remoteSessionID == session.id {
                linkedPlannedWorkoutID = nil
                selectedRecentSession = nil
                openCurrentSession()
            }
            return
        }

        linkedPlannedWorkoutID = nil
        openRecentSession(session)
    }

    private func openLinkedPlannedWorkout(_ id: String, destination: UniversalLinkDestination) async {
        guard !Task.isCancelled, universalLinks.pending == destination else { return }
        universalLinks.clear(destination)
        linkedPlannedWorkoutID = id
        selectedTab = .chat
    }

    private func openStartedSession() {
        guard sessionPresentationRoute == nil else { return }
        if isEndingCurrentSession || sessionSaveError != nil {
            openCurrentSession()
            return
        }
        isStartingNewSession = true
        openCurrentSession()
    }

    private func openCurrentSession() {
        guard sessionPresentationRoute == nil else { return }
        if let pendingSaveSummary, isEndingCurrentSession || sessionSaveError != nil {
            sessionPresentationRoute = .summary(pendingSaveSummary)
            return
        }
        resetCurrentSessionPresentation()
        sessionPresentationRoute = .session
    }

    private func resetCurrentSessionPresentation() {
        // Dismissing the cover must not reset the in-flight save or retry snapshot.
        guard !isEndingCurrentSession, sessionSaveError == nil else { return }
        pendingSaveSummary = nil
        endingSessionStartDate = nil
        endingSessionEndDate = nil
        endingSessionCards = nil
        endingSessionExercises = nil
        isEndingCurrentSession = false
    }

    private func restartSessionFromSummary() {
        guard let endingSessionExercises else { return }
        viewModel.restartSession(
            from: endingSessionExercises,
            startedAt: endingSessionStartDate ?? Date()
        )
        self.endingSessionExercises = nil
        endingSessionCards = nil
        endingSessionStartDate = nil
        endingSessionEndDate = nil
        sessionSaveError = nil
        sessionPresentationRoute = .session
    }

    private func openRecentSession(_ session: RecentSession) {
        selectedRecentSession = session
    }

    private func refreshHome() async {
        guard !isEndingCurrentSession, sessionSaveError == nil else { return }
        let effectiveAuthToken = await refreshAuthToken() ?? authToken
        _ = await viewModel.checkAndRestoreActiveSession(authToken: effectiveAuthToken)
        guard !Task.isCancelled else { return }
        await viewModel.loadExercises(
            authToken: effectiveAuthToken,
            refreshAuthToken: refreshAuthToken
        )
    }

    private func finishCurrentSessionView(_ summary: SessionSummaryData?) async {
        guard !isEndingCurrentSession else { return }
        isEndingCurrentSession = true
        showStreakToast = false
        let isEditingHistory = viewModel.isEditingCompletedSession
        let isRetryingSave = sessionSaveError != nil
        endingSessionStartDate = viewModel.sessionStartDate
        endingSessionEndDate = isEditingHistory ? viewModel.sessionEndDate : Date()
        endingSessionCards = currentSessionCards
        endingSessionExercises = viewModel.workoutExercises

        sessionSaveError = nil
        pendingSaveSummary = summary
        // The summary is a snapshot; saving can finish while it is visible.
        if !isEditingHistory, let summary, !isRetryingSave {
            sessionPresentationRoute = .summary(summary)
        }

        let effectiveAuthToken = await refreshAuthToken() ?? authToken
        let didEnd: Bool
        if isEditingHistory {
            didEnd = await viewModel.saveEditedCompletedSession(authToken: effectiveAuthToken)
                && viewModel.sessionStartDate == nil
                && viewModel.workoutExercises.isEmpty
        } else {
            didEnd = await viewModel.endSession(authToken: effectiveAuthToken)
                && viewModel.sessionStartDate == nil
                && viewModel.workoutExercises.isEmpty
        }

        if didEnd {
            PostHogSDK.shared.capture(
                isEditingHistory ? "workout_updated" : "workout_completed",
                properties: [
                    "exercise_count": endingSessionExercises?.count ?? 0,
                    "exercise_card_count": endingSessionCards?.count ?? 0,
                ]
            )
            PostHogExportLogger.info(
                "workout save completed",
                attributes: [
                    "operation": isEditingHistory ? "update" : "create",
                    "exercise_count": endingSessionExercises?.count ?? 0,
                    "exercise_card_count": endingSessionCards?.count ?? 0,
                ]
            )
            if isEditingHistory {
                sessionPresentationRoute = nil
            } else {
                // Keep a visible summary, but never reopen one the user dismissed.
                if summary == nil {
                    sessionPresentationRoute = nil
                }
            }
        } else {
            if !isEditingHistory, summary != nil {
                sessionSaveError = viewModel.errorMessage ?? "Your workout is still on this device. Try saving again."
            } else {
                endingSessionStartDate = nil
                endingSessionEndDate = nil
                endingSessionCards = nil
            }
        }

        isEndingCurrentSession = false
        if didEnd {
            pendingSaveSummary = nil
            if sessionPresentationRoute == nil {
                resetCurrentSessionPresentation()
            }
        }
    }

    private var presentedSessionSummary: SessionSummaryData? {
        if case .summary(let summary) = sessionPresentationRoute {
            return summary
        }
        return nil
    }

    @ViewBuilder
    private var sessionSaveSnackbar: some View {
        if let summary = pendingSaveSummary,
           isEndingCurrentSession || sessionSaveError != nil {
            HStack(spacing: 12) {
                if isEndingCurrentSession {
                    ProgressView()
                    Text("Saving workout…")
                } else {
                    Image(systemName: "exclamationmark.circle")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Couldn't save workout")
                            .fontWeight(.semibold)
                        Text(sessionSaveError ?? "Try again.")
                            .font(.caption)
                    }
                    Spacer(minLength: 0)
                    Button("Retry") {
                        Task { await finishCurrentSessionView(summary) }
                    }
                    Button("Back") {
                        sessionSaveError = nil
                        viewModel.clearErrorMessage()
                        pendingSaveSummary = nil
                        sessionPresentationRoute = .session
                    }
                }
            }
            .font(.subheadline)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private var currentSessionCards: [AppCardItem] {
        viewModel.workoutExercises.map(\.exerciseCardItem)
    }

    @MainActor
    private func loadProfileTabImage() async {
        profileTabImage = nil
        guard let imageURL = user.image?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: imageURL),
              !imageURL.isEmpty else { return }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard !Task.isCancelled, let image = UIImage(data: data) else { return }
            profileTabImage = Self.circularTabImage(from: image)
        } catch {
            // Keep the standard profile symbol when the remote image is unavailable.
        }
    }

    private static func circularTabImage(from image: UIImage) -> UIImage? {
        let size = CGSize(width: 28, height: 28)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let bounds = CGRect(origin: .zero, size: size)
            renderer.cgContext.addEllipse(in: bounds)
            renderer.cgContext.clip()

            let scale = max(size.width / image.size.width, size.height / image.size.height)
            let imageSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let imageRect = CGRect(
                x: (size.width - imageSize.width) / 2,
                y: (size.height - imageSize.height) / 2,
                width: imageSize.width,
                height: imageSize.height
            )
            image.draw(in: imageRect)
        }.withRenderingMode(.alwaysOriginal)
    }

    private var sessionPresentationBinding: Binding<Bool> {
        Binding(
            get: { sessionPresentationRoute != nil },
            set: { isPresented in
                if !isPresented {
                    sessionPresentationRoute = nil
                }
            }
        )
    }

    private var homeContent: some View {
        ZStack {
            AppTheme.dashboardBackground
                .ignoresSafeArea()

            Group {
                if viewModel.isLoading && viewModel.exercises.isEmpty {
                    LoadingStateView(message: "Loading exercises")
                } else if let message = viewModel.errorMessage,
                          viewModel.isLoading,
                          viewModel.exercises.isEmpty {
                    ErrorStateView(message: message) {
                        Task {
                            await refreshHome()
                        }
                    }
                } else {
                    HomeDashboardView(
                        user: user,
                        exercises: viewModel.exercises,
                        recentSessions: viewModel.recentSessions,
                        calendarSummary: viewModel.calendarSummary,
                        muscleUsageSummary: viewModel.displayedMuscleUsageSummary,
                        muscleMapPeriodLabel: viewModel.muscleMapPeriodLabel,
                        isBrowsingCurrentWeek: viewModel.isBrowsingCurrentWeek,
                        communityActivity: viewModel.communityActivity,
                        communityRanks: viewModel.communityRanks,
                        authToken: authToken,
                        weeklyTargets: viewModel.displayedWeeklyTargets,
                        selectedWeekStart: Binding(
                            get: { viewModel.browsedWeekStart },
                            set: { viewModel.selectWeek($0, authToken: authToken) }
                        ),
                        refresh: {
                            await refreshHome()
                        },
                        refreshWeeklyTargets: {
                            await refreshHome()
                        },
                        isShowingCachedError: viewModel.errorMessage != nil,
                        isSessionStatusLoaded: viewModel.isSessionStatusLoaded,
                        workoutExercises: viewModel.workoutExercises,
                        sessionStartDate: viewModel.sessionStartDate,
                        isStartingNewSession: isStartingNewSession,
                        startSession: openStartedSession,
                        continueSession: openCurrentSession,
                        openRecentSession: openRecentSession,
                        deleteRecentSession: { session in
                            let effectiveAuthToken = await refreshAuthToken() ?? authToken
                            guard let effectiveAuthToken else {
                                throw NSError(domain: "AuthenticatedHomeView", code: 401, userInfo: [NSLocalizedDescriptionKey: "Sign in again to delete sessions."])
                            }
                            try await viewModel.deleteCompletedSession(session, authToken: effectiveAuthToken)
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        }
    }

    private var coachTabContent: some View {
        CoachChatView(
            authToken: authToken,
            refreshAuthToken: refreshAuthToken,
            userID: user.id,
            bodyMapGender: user.bodyMapGender,
            linkedPlannedWorkoutID: linkedPlannedWorkoutID,
            onLinkedPlannedWorkoutOpened: { linkedPlannedWorkoutID = nil },
            onApprovePlannedSet: { name, reps, weight in
                guard !isEndingCurrentSession, sessionSaveError == nil else { return false }
                let catalog = viewModel.exercises.map { (id: $0.id, name: $0.name) }
                guard let exerciseID = PlannedWorkoutSessionMerge.resolveExerciseID(named: name, in: catalog),
                      let exercise = viewModel.exercises.first(where: { $0.id == exerciseID }) else {
                    return false
                }
                viewModel.addPlannedSet(to: exercise, reps: reps, weight: weight)
                openCurrentSession()
                return true
            },
            hasActiveUnfinishedWorkout: viewModel.hasActiveUnfinishedWorkout,
            onAddPlannedWorkout: { plan in
                guard !isEndingCurrentSession, sessionSaveError == nil else { return false }
                let hadSession = viewModel.hasActiveUnfinishedWorkout
                let application = viewModel.importPlannedWorkout(plan)
                guard application.didApply else { return false }
                if hadSession {
                    openCurrentSession()
                } else {
                    openStartedSession()
                }
                return true
            },
            onOpenCurrentSession: openCurrentSession,
            recentSessions: viewModel.recentSessions,
            exercises: viewModel.exercises,
            onOpenRecentSession: { session in
                openRecentSession(session)
            },
            restartSession: { recentSession in
                await MainActor.run {
                    guard !isEndingCurrentSession, sessionSaveError == nil else { return }
                    viewModel.restartCompletedSession(recentSession)
                    openCurrentSession()
                }
            },
            editSession: { recentSession in
                guard !isEndingCurrentSession, sessionSaveError == nil else {
                    throw ConvexClientError.query("Your workout is still saving. Try again in a moment.")
                }
                let effectiveAuthToken = await refreshAuthToken() ?? authToken
                guard !isEndingCurrentSession, sessionSaveError == nil else {
                    throw ConvexClientError.query("Your workout is still saving. Try again in a moment.")
                }
                try await viewModel.editCompletedSession(
                    recentSession,
                    authToken: effectiveAuthToken
                )
                await MainActor.run {
                    openCurrentSession()
                }
            },
            deleteSession: { recentSession in
                guard let authToken else {
                    throw NSError(
                        domain: "AuthenticatedHomeView",
                        code: 401,
                        userInfo: [NSLocalizedDescriptionKey: "Sign in again to delete sessions."]
                    )
                }
                try await viewModel.deleteCompletedSession(recentSession, authToken: authToken)
            },
            onScrollDirectionChanged: { scrollingDown in
                tabBarVisibility.scrollDirectionChanged(scrollingDown: scrollingDown)
            },
            onInputFocusChanged: { isFocused in
                tabBarVisibility.inputFocusChanged(isFocused)
            },
            onDetailPresented: {
                tabBarVisibility.reveal()
            },
            isEmbeddedInTab: true
        )
    }
}

/// Rasterized template image of the supplied 24×24 home SVG. UIKit tab bars
/// reliably render `Image` values and apply their selected/unselected tint.
private enum HomeTabIcon {
    static var image: UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24), format: format)
        let image = renderer.image { context in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 21, y: 19.0017))
            path.addLine(to: CGPoint(x: 21, y: 12.2687))
            path.addCurve(
                to: CGPoint(x: 20.6756, y: 10.6907),
                controlPoint1: CGPoint(x: 21, y: 11.7262),
                controlPoint2: CGPoint(x: 20.8896, y: 11.1893)
            )
            path.addCurve(
                to: CGPoint(x: 19.755, y: 9.36872),
                controlPoint1: CGPoint(x: 20.4616, y: 10.1922),
                controlPoint2: CGPoint(x: 20.1483, y: 9.7424)
            )
            path.addLine(to: CGPoint(x: 13.378, y: 3.31172))
            path.addCurve(
                to: CGPoint(x: 12.0005, y: 2.76172),
                controlPoint1: CGPoint(x: 13.0063, y: 2.95861),
                controlPoint2: CGPoint(x: 12.5132, y: 2.76172)
            )
            path.addCurve(
                to: CGPoint(x: 10.623, y: 3.31172),
                controlPoint1: CGPoint(x: 11.4878, y: 2.76172),
                controlPoint2: CGPoint(x: 10.9947, y: 2.95861)
            )
            path.addLine(to: CGPoint(x: 4.245, y: 9.36872))
            path.addCurve(
                to: CGPoint(x: 3.3244, y: 10.6907),
                controlPoint1: CGPoint(x: 3.85165, y: 9.7424),
                controlPoint2: CGPoint(x: 3.53844, y: 10.1922)
            )
            path.addCurve(
                to: CGPoint(x: 3, y: 12.2687),
                controlPoint1: CGPoint(x: 3.11037, y: 11.1893),
                controlPoint2: CGPoint(x: 3, y: 11.7262)
            )
            path.addLine(to: CGPoint(x: 3, y: 19.0017))
            path.addCurve(
                to: CGPoint(x: 3.58579, y: 20.4159),
                controlPoint1: CGPoint(x: 3, y: 19.5322),
                controlPoint2: CGPoint(x: 3.21071, y: 20.0409)
            )
            path.addCurve(
                to: CGPoint(x: 5, y: 21.0017),
                controlPoint1: CGPoint(x: 3.96086, y: 20.791),
                controlPoint2: CGPoint(x: 4.46957, y: 21.0017)
            )
            path.addLine(to: CGPoint(x: 19, y: 21.0017))
            path.addCurve(
                to: CGPoint(x: 20.4142, y: 20.4159),
                controlPoint1: CGPoint(x: 19.5304, y: 21.0017),
                controlPoint2: CGPoint(x: 20.0391, y: 20.791)
            )
            path.addCurve(
                to: CGPoint(x: 21, y: 19.0017),
                controlPoint1: CGPoint(x: 20.7893, y: 20.0409),
                controlPoint2: CGPoint(x: 21, y: 19.5322)
            )
            path.close()
            context.cgContext.translateBy(x: 12, y: 12)
            context.cgContext.scaleBy(x: 1.15, y: 1.15)
            context.cgContext.translateBy(x: -12, y: -12)
            UIColor.black.setFill()
            path.fill()
        }

        return image.withRenderingMode(.alwaysTemplate)
    }
}

private struct CurrentSessionCover<SessionContent: View>: View {
    let route: SessionPresentationRoute?
    let sessionContent: () -> SessionContent

    init(
        route: SessionPresentationRoute?,
        @ViewBuilder sessionContent: @escaping () -> SessionContent
    ) {
        self.route = route
        self.sessionContent = sessionContent
    }

    @ViewBuilder
    var body: some View {
        switch route {
        case .summary, .session:
            sessionContent()
        case nil:
            // Keep the cover empty while it dismisses so Done cannot resurrect
            // the still-mounted workout session underneath the summary.
            Color.clear.accessibilityHidden(true)
        }
    }
}

private enum PendingSessionCompletion {
    case withSummary
    case withoutSummary
}

private struct CurrentSessionContainerView: View {
    @AppStorage("SashasGym.useLegacySetControls") private var useLegacySetControls = false
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var inviteModel = SessionInviteModel()
    @State private var showsInviteSheet = false
    @State private var partnerSaveError: String?
    @StateObject private var sessionStore: WorkoutSessionStore
    @ObservedObject private var viewModel: ExerciseHomeViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showCustomTimerAlert = false
    @State private var showingCompleteWithoutSummaryConfirmation = false
    @State private var pendingSessionCompletion: PendingSessionCompletion?
    @State private var isCompletingSession = false
    @State private var showingCancelSessionConfirmation = false
    @State private var sessionErrorTitle = "Session error"
    @State private var customTimerInput = ""
    @AppStorage("SashasGym.sessionExerciseSortOrder") private var exerciseSortOrderRaw = ExerciseLibrarySortOrder.weeklyTarget.rawValue

    private let cards: [AppCardItem]
    private let exercises: [Exercise]
    private let authToken: String?
    private let refreshAuthToken: () async -> String?
    private let userID: String
    private let bodyMapGender: BodyMapGender
    private let namespace: Namespace.ID
    private let sessionStartDate: Date?
    private let sessionEndDate: Date?
    private let summary: SessionSummaryData?
    private let isSummaryRestartEnabled: Bool
    private let onSummaryDone: () -> Void
    private let onSummaryRestart: () -> Void
    private let onSummaryBack: () -> Void
    private let finish: (SessionSummaryData?) async -> Void
    private let reauthenticate: () -> Void
    private let communityActivity: [CommunityActivity]

    init(
        viewModel: ExerciseHomeViewModel,
        cards: [AppCardItem],
        exercises: [Exercise],
        authToken: String?,
        refreshAuthToken: @escaping () async -> String?,
        userID: String,
        bodyMapGender: BodyMapGender,
        namespace: Namespace.ID,
        sessionStartDate: Date?,
        sessionEndDate: Date?,
        summary: SessionSummaryData?,
        isSummaryRestartEnabled: Bool,
        onSummaryDone: @escaping () -> Void,
        onSummaryRestart: @escaping () -> Void,
        onSummaryBack: @escaping () -> Void,
        finish: @escaping (SessionSummaryData?) async -> Void,
        reauthenticate: @escaping () -> Void,
        communityActivity: [CommunityActivity] = []
    ) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
        self.cards = cards
        self.exercises = exercises
        self.authToken = authToken
        self.refreshAuthToken = refreshAuthToken
        self.userID = userID
        self.bodyMapGender = bodyMapGender
        self.namespace = namespace
        self.sessionStartDate = sessionStartDate
        self.sessionEndDate = sessionEndDate
        self.summary = summary
        self.isSummaryRestartEnabled = isSummaryRestartEnabled
        self.onSummaryDone = onSummaryDone
        self.onSummaryRestart = onSummaryRestart
        self.onSummaryBack = onSummaryBack
        self.finish = finish
        self.reauthenticate = reauthenticate
        self.communityActivity = communityActivity
        let store = WorkoutSessionStore(cards: cards, exerciseHistory: viewModel.exerciseHistory)
        for workout in viewModel.workoutExercises where !workout.plannedSuggestions.isEmpty {
            store.setPlannedSuggestions(workout.plannedSuggestions, for: workout.exerciseCardItem)
        }
        _sessionStore = StateObject(wrappedValue: store)
    }

    var body: some View {
        currentSessionContent
            .onChange(of: viewModel.sessionRestorationGeneration) { _, _ in
                sessionStore.applyRestoredWorkout(viewModel.workoutExercises)
            }
            .onChange(of: showingCompleteWithoutSummaryConfirmation) { _, isPresented in
                handlePendingCompletion(isPresented: isPresented)
            }
    }

    private var currentSessionContent: some View {
        Group {
            if summary == nil && !viewModel.isEditingCompletedSession && !useLegacySetControls && inviteModel.state?.friend == nil {
                NativeUIKitWorkoutView(
                    viewModel: viewModel, sessionStore: sessionStore, refreshAuthToken: refreshAuthToken,
                    bodyMapGender: bodyMapGender, settings: timerToolbarActions,
                    persistAddedExercise: persistAddedExercise, persistRemovedExercise: persistRemovedExercise,
                    persistStorage: persistStorage,
                    finish: { await completeSession(showSummary: true) },
                    dismiss: { dismiss() }
                )
                .ignoresSafeArea(.container, edges: .vertical)
            } else {
        CurrentSessionView(
            sessionStore: sessionStore,
            namespace: namespace,
            cards: cards,
            showsDismissButton: true,
            sessionStartDate: viewModel.sessionStartDate ?? sessionStartDate,
            sessionEndDate: viewModel.sessionEndDate ?? sessionEndDate,
            breakDurationSeconds: viewModel.breakDurationSeconds,
            breakEndDate: viewModel.breakEndDate,
            updateBreakEndDate: viewModel.isEditingCompletedSession ? { _ in } : viewModel.updateBreakEndDate,
            updateSessionDate: viewModel.isEditingCompletedSession
                ? { viewModel.updateEditingSessionDate($0) }
                : nil,
            updateSessionStartDate: viewModel.isEditingCompletedSession
                ? { viewModel.updateEditingSessionStartDate($0) }
                : { viewModel.updateActiveSessionStartTime($0) },
            updateSessionEndDate: viewModel.isEditingCompletedSession
                ? { viewModel.updateEditingSessionEndDate($0) }
                : nil,
            isEditingCompletedSession: viewModel.isEditingCompletedSession,
            exercises: exercises,
            authToken: authToken,
            refreshAuthToken: refreshAuthToken,
            userID: userID,
            bodyMapGender: bodyMapGender,
            title: viewModel.isEditingCompletedSession ? "Edit Session" : "New Session",
            sessionMuscleUsage: nil,
            weeklyMuscleUsage: viewModel.muscleUsageSummary,
            recentSessions: viewModel.recentSessions,
            weeklyTargets: viewModel.weeklyTargets,
            trailingToolbarActions: timerToolbarActions,
            summary: summary,
            isSummaryRestartEnabled: isSummaryRestartEnabled,
            onSummaryDone: onSummaryDone,
            onSummaryRestart: onSummaryRestart,
            onSummaryBack: onSummaryBack,
            finish: {
                guard !isCompletingSession else { return }
                if viewModel.isEditingCompletedSession {
                    Task {
                        await completeSession(showSummary: false)
                    }
                } else {
                    sessionErrorTitle = "Could not end session"
                    Task {
                        await completeSession(showSummary: true)
                    }
                }
            },
            persistAddedExercise: persistAddedExercise,
            persistRemovedExercise: persistRemovedExercise,
            persistStorage: persistStorage,
            importPlannedWorkout: importPlannedWorkout
        )
            }
        }
        .onReceive(inviteModel.$state) { state in
            sessionStore.updatePartnerEditors(state: state, authToken: refreshAuthToken)
            sessionStore.inviteState = state
            guard let state else { return }
            let update = viewModel.mergeLinkedSessionExercises(state)
            for workout in update.removed {
                sessionStore.removeStorage(for: workout.exerciseCardItem)
            }
            let added = update.added
            let newCards = added.map(\.exerciseCardItem)
            for workout in added {
                let card = workout.exerciseCardItem
                var storage = WorkoutRowsStorage(card: card)
                let recordedSets = workout.sets.filter { workout.exercise.usesTimedMetrics ? $0.hasMeaningfulTimedMetrics : $0.hasMeaningfulStrengthMetrics }
                storage.sets = workout.exercise.exerciseType == "activity"
                    ? workout.sets
                    : recordedSets + [WorkoutSet(isGhostDraft: true)]
                sessionStore.save(storage, for: card)
            }
            if !newCards.isEmpty { sessionStore.externallyAddedCards = newCards }
        }
        .onReceive(inviteModel.$refreshError) { sessionStore.inviteRefreshError = $0 }
        .task(id: "\(scenePhase == .active)-\(summary != nil)-\(isCompletingSession)-\(authToken ?? "guest")") {
            guard scenePhase == .active, summary == nil, !isCompletingSession, !viewModel.isEditingCompletedSession else { return }
            var lastExerciseRefreshAt = Date.distantPast
            while !Task.isCancelled {
                guard !isCompletingSession, let token = await refreshAuthToken() else { break }
                await inviteModel.refresh(sessionID: viewModel.remoteSessionID, authToken: token)
                if Date().timeIntervalSince(lastExerciseRefreshAt) >= 60 {
                    let update = await viewModel.refreshExternallyAddedSessionExercises(authToken: token)
                    for workout in update.removed {
                        sessionStore.removeStorage(for: workout.exerciseCardItem)
                    }
                    let added = update.added
                    if !added.isEmpty {
                        let newCards = added.map(\.exerciseCardItem)
                        for workout in added {
                            let card = workout.exerciseCardItem
                            var storage = WorkoutRowsStorage(card: card)
                            let recordedSets = workout.sets.filter {
                                workout.exercise.usesTimedMetrics
                                    ? $0.hasMeaningfulTimedMetrics
                                    : $0.hasMeaningfulStrengthMetrics
                            }
                            storage.sets = workout.exercise.exerciseType == "activity"
                                ? workout.sets
                                : recordedSets + [WorkoutSet(isGhostDraft: true)]
                            sessionStore.save(storage, for: card)
                        }
                        sessionStore.externallyAddedCards = newCards
                    }
                    lastExerciseRefreshAt = Date()
                }
                do { try await Task.sleep(for: .seconds(inviteModel.state?.friend == nil ? 15 : 5)) }
                catch { break }
            }
        }
        .sheet(isPresented: $showsInviteSheet) {
            SessionInviteSheet(model: inviteModel, sessionID: viewModel.remoteSessionID,
                authToken: refreshAuthToken,
                prepareSession: { try await viewModel.prepareSessionForInvite(authToken: $0) },
                beforeUnlink: { try await sessionStore.flushPartnerSets() })
        }
        .onAppear {
            viewModel.preloadExerciseHistory()
            syncBreakEndDateFromLiveActivity()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                viewModel.setHistoryPreloadingEnabled(true)
                syncBreakEndDateFromLiveActivity()
            } else {
                viewModel.setHistoryPreloadingEnabled(false)
            }
        }
        .alert("Could not save partner’s sets", isPresented: Binding(
            get: { partnerSaveError != nil }, set: { if !$0 { partnerSaveError = nil } }
        )) { Button("OK", role: .cancel) { partnerSaveError = nil } }
        message: { Text(partnerSaveError ?? "Please try again.") }
        .alert("Timer Length", isPresented: $showCustomTimerAlert) {
            TextField("Minutes", text: $customTimerInput)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) { }
            Button("Save") {
                if let minutes = Double(customTimerInput), minutes > 0 {
                    viewModel.breakDurationSeconds = minutes * 60
                }
            }
        } message: {
            Text("Enter custom break duration in minutes.")
        }
        .alert(
            sessionErrorTitle,
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        viewModel.clearErrorMessage()
                    }
                }
            )
        ) {
            if sessionErrorRequiresSignIn {
                Button("Sign In") {
                    viewModel.clearErrorMessage()
                    reauthenticate()
                }
            }
            Button("OK", role: .cancel) {
                viewModel.clearErrorMessage()
            }
        } message: {
            Text(viewModel.errorMessage ?? "Try again.")
        }
        .alert("Complete without summary?", isPresented: $showingCompleteWithoutSummaryConfirmation) {
            Button("Complete Session", role: .destructive) {
                sessionErrorTitle = "Could not end session"
                pendingSessionCompletion = .withoutSummary
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will save the workout to your account and skip the session summary.")
        }
        .alert("Cancel session?", isPresented: $showingCancelSessionConfirmation) {
            Button("Cancel Session", role: .destructive) {
                cancelSession()
            }
            Button("Keep Session", role: .cancel) { }
        } message: {
            Text("This deletes the workout draft and removes it from your history, as if it never happened.")
        }
    }

    private var timerToolbarActions: [SessionToolbarAction] {
        if viewModel.isEditingCompletedSession {
            return [
                SessionToolbarAction(
                    systemImage: "checkmark.circle.fill",
                    title: "Save",
                    accessibilityLabel: "Save session edits",
                    role: nil,
                    isDisabled: isCompletingSession
                ) {
                    guard !isCompletingSession else { return }
                    Task {
                        await completeSession(showSummary: false)
                    }
                },
            ]
        }

        return [
            SessionToolbarAction(
                systemImage: "gearshape.fill",
                accessibilityLabel: "Session settings",
                role: nil,
                isDisabled: isCompletingSession,
                menuItems: [
                    SessionToolbarMenuItem(
                        title: inviteModel.state?.friend == nil ? "Invite someone" : "Training partner",
                        systemImage: "person.badge.plus",
                        role: nil
                    ) { showsInviteSheet = true },
                    SessionToolbarMenuItem(
                        title: "Timer Length",
                        systemImage: "timer",
                        role: nil,
                        submenuItems: timerLengthMenuItems,
                        action: { }
                    ),
                    SessionToolbarMenuItem(
                        title: "Exercise Order",
                        systemImage: "arrow.up.arrow.down",
                        role: nil,
                        submenuItems: exerciseSortOrderMenuItems,
                        action: { }
                    ),
                    SessionToolbarMenuItem(
                        title: "Legacy set controls",
                        systemImage: useLegacySetControls ? "checkmark.square.fill" : "square",
                        role: nil
                    ) {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        useLegacySetControls.toggle()
                    },
                    SessionToolbarMenuItem(
                        title: "Complete without summary",
                        systemImage: "checkmark.circle",
                        role: nil
                    ) {
                        showCompleteWithoutSummaryConfirmationAfterDismissal()
                    },
                    SessionToolbarMenuItem(
                        title: "Cancel Session",
                        systemImage: "trash",
                        role: .destructive
                    ) {
                        showCancelSessionConfirmationAfterDismissal()
                    }
                ]
            ) { }
        ]
    }

    private var sessionErrorRequiresSignIn: Bool {
        viewModel.errorMessage?.localizedCaseInsensitiveContains("sign in") == true
    }

    private var timerLengthMenuItems: [SessionToolbarMenuItem] {
        [1, 2, 3, 5].map { minutes in
            SessionToolbarMenuItem(
                title: "\(minutes) \(minutes == 1 ? "minute" : "minutes")",
                systemImage: "timer",
                role: nil
            ) {
                viewModel.breakDurationSeconds = TimeInterval(minutes * 60)
            }
        } + [
            SessionToolbarMenuItem(
                title: "Other…",
                systemImage: "ellipsis",
                role: nil
            ) {
                prepareCustomTimerInput()
                showCustomTimerAlertAfterDismissal()
            }
        ]
    }

    private var exerciseSortOrderMenuItems: [SessionToolbarMenuItem] {
        ExerciseLibrarySortOrder.allCases.map { order in
            SessionToolbarMenuItem(
                title: order.title + (order.rawValue == exerciseSortOrderRaw ? " ✓" : ""),
                systemImage: order.systemImage,
                role: nil
            ) {
                exerciseSortOrderRaw = order.rawValue
            }
        }
    }

    private func prepareCustomTimerInput() {
        customTimerInput = String(format: "%.1f", viewModel.breakDurationSeconds / 60)
        if customTimerInput.hasSuffix(".0") {
            customTimerInput = String(customTimerInput.dropLast(2))
        }
    }

    private func showCustomTimerAlertAfterDismissal() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            showCustomTimerAlert = true
        }
    }

    private func showCompleteWithoutSummaryConfirmationAfterDismissal() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            showingCompleteWithoutSummaryConfirmation = true
        }
    }

    private func showCancelSessionConfirmationAfterDismissal() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            showingCancelSessionConfirmation = true
        }
    }

    private func handlePendingCompletion(isPresented: Bool) {
        guard !isPresented, let pendingSessionCompletion else { return }
        self.pendingSessionCompletion = nil
        Task {
            await completeSession(showSummary: pendingSessionCompletion == .withSummary)
        }
    }

    private func completeSession(showSummary: Bool) async {
        guard !isCompletingSession else { return }
        sessionStore.exerciseRemoval.commit()
        isCompletingSession = true
        let saveStartedAt = Date()
        do { try await sessionStore.flushPartnerSets() }
        catch {
            partnerSaveError = error.localizedDescription
            SentryMonitoring.captureSessionSaveFailure(
                error,
                phase: "flush_partner_sets",
                durationSeconds: Date().timeIntervalSince(saveStartedAt),
                exerciseCount: viewModel.workoutExercises.count,
                setCount: viewModel.workoutExercises.reduce(0) { $0 + $1.meaningfulSets.count }
            )
            isCompletingSession = false
            return
        }
        flushSessionStoreToViewModel()
        let summary = showSummary ? makeSessionSummary() : nil
        await finish(summary)
        isCompletingSession = false
    }

    private func flushSessionStoreToViewModel() {
        for workoutExercise in viewModel.workoutExercises {
            persistStorage(
                workoutExercise.exerciseCardItem,
                storage: sessionStore.storage(for: workoutExercise.exerciseCardItem)
            )
        }
    }

    private func cancelSession() {
        sessionErrorTitle = "Could not cancel session"
        Task {
            do { try await sessionStore.flushPartnerSets() }
            catch { partnerSaveError = error.localizedDescription; return }
            let wasCancelled = await viewModel.cancelSession(authToken: authToken)
            if wasCancelled {
                dismiss()
            }
        }
    }

    private func makeSessionSummary() -> SessionSummaryData {
        let endDate = sessionEndDate ?? Date()
        let exercises = viewModel.workoutExercises
        let meaningfulSets = exercises.flatMap { $0.meaningfulSets }
        let totalSets = max(exercises.reduce(0) { $0 + $1.sets.filter { !$0.isGhostDraft }.count }, meaningfulSets.count)
        let volume = meaningfulSets.reduce(0.0) { $0 + ($1.weightValue * Double($1.repsValue)) }
        let newExercises = exercises
            .filter { $0.exercise.lastUsedDate == nil }
            .map { $0.exercise.name }
        let personalRecords = exercises.compactMap { workoutExercise -> String? in
            let card = workoutExercise.exerciseCardItem
            let storage = sessionStore.storage(for: card)
            guard let benchmark = storage.personalRecordBenchmark,
                  storage.sets.contains(where: { benchmark.isPersonalRecord(weight: $0.weight, reps: $0.reps) }) else {
                return nil
            }
            return workoutExercise.exercise.name
        }
        let duration = exercises.recordedActivityDuration ??
            max(0, endDate.timeIntervalSince(sessionStartDate ?? endDate))
        let nearbyBuddy = communityActivity.first { activity in
            let timeGap = abs(activity.startDate.timeIntervalSince(sessionStartDate ?? endDate))
            return timeGap <= 90 * 60 && abs(activity.setsCount - meaningfulSets.count) <= max(4, meaningfulSets.count / 2)
        }
        let muscleEntries = exercises.flatMap { workoutExercise -> [(muscle: String, exercise: String, sets: Int, weightedSets: Double)] in
            let setCount = workoutExercise.meaningfulSets.count
            if let activations = workoutExercise.exercise.muscleActivations, !activations.isEmpty {
                return activations.map {
                    (
                        muscle: $0.muscleName,
                        exercise: workoutExercise.exercise.name,
                        sets: setCount,
                        weightedSets: Double(setCount) * max(0, min($0.activationPercent, 100)) / 100
                    )
                }
            }

            let categories = workoutExercise.exercise.categories.isEmpty
                ? [workoutExercise.exercise.primaryMuscleCategoryName].compactMap { $0 }
                : workoutExercise.exercise.categories
            guard !categories.isEmpty else { return [] }
            return categories.map {
                (
                    muscle: $0,
                    exercise: workoutExercise.exercise.name,
                    sets: setCount,
                    weightedSets: Double(setCount)
                )
            }
        }
        let groupedMuscleEntries = Dictionary(grouping: muscleEntries, by: { $0.muscle.lowercased() })
        let muscleUsage: [MuscleUsageSummaryItem] = groupedMuscleEntries
            .map { key, entries in
                MuscleUsageSummaryItem(
                    id: key,
                    name: entries[0].muscle,
                    sets: entries.reduce(0) { $0 + $1.sets },
                    activationWeightedSets: entries.reduce(0) { $0 + $1.weightedSets },
                    exercises: entries.map { MuscleUsageExerciseSummary(name: $0.exercise, sets: Double($0.sets)) }
                )
            }
            .sorted { ($0.activationWeightedSets ?? Double($0.sets)) > ($1.activationWeightedSets ?? Double($1.sets)) }

        return SessionSummaryData(
            title: exercises.isEmpty ? "Workout complete" : exercises.map { $0.exercise.name }.prefix(2).joined(separator: " + "),
            endedAt: endDate,
            duration: duration,
            exerciseCount: exercises.count,
            setCount: meaningfulSets.count,
            plannedSetCount: totalSets,
            volume: volume,
            newExerciseNames: newExercises,
            personalRecordNames: personalRecords,
            buddyName: nearbyBuddy?.userName,
            muscleUsage: muscleUsage
        )
    }

    private func syncBreakEndDateFromLiveActivity() {
        if let activity = Activity<WorkoutSessionAttributes>.activities.first {
            let liveBreakEndDate = activity.content.state.breakEndDate
            if viewModel.breakEndDate != liveBreakEndDate {
                viewModel.updateBreakEndDate(liveBreakEndDate)
            }
        } else if viewModel.breakEndDate != nil {
            viewModel.updateBreakEndDate(nil)
        }
    }

    private func persistAddedExercise(_ card: AppCardItem) -> AppCardItem? {
        guard let exerciseID = card.exerciseID else {
            return nil
        }

        let exercise = exercises.first(where: { $0.id == exerciseID }) ?? Exercise(
            id: exerciseID,
            name: card.title,
            exerciseType: card.exerciseType ?? "general",
            isArchived: false,
            categories: [],
            primaryMuscleCategoryName: nil,
            hasMuscleActivations: false,
            activationCount: 0,
            lastUsed: card.lastUsed
        )

        let workoutExerciseID = viewModel.addExercise(exercise)
        return viewModel.workoutExercises
            .first(where: { $0.id == workoutExerciseID })?
            .exerciseCardItem
    }

    private func persistRemovedExercise(_ card: AppCardItem) {
        viewModel.removeExercise(card.id)
    }

    private func persistStorage(_ card: AppCardItem, storage: WorkoutRowsStorage) {
        viewModel.replaceSets(in: card.id, with: storage.persistedWorkoutSets)
        viewModel.replacePlannedSuggestions(in: card.id, with: storage.plannedSuggestions)
    }

    private func importPlannedWorkout(_ plan: [PlannedWorkoutPlanExercise]) -> PlannedWorkoutApplication {
        viewModel.importPlannedWorkout(plan)
    }
}
