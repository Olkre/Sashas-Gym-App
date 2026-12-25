import Foundation
import Combine
import SwiftUI
import UIKit
import Charts

private func coachStreamLog(_ message: String) {
    #if DEBUG
    print("[CoachStream] \(message)")
    #endif
}

private struct CoachChatScrollMetrics: Equatable {
    let offset: CGFloat
    let isNearBottom: Bool
    /// True while rubber-banding past either end; bounce-back isn't a scroll direction.
    let isOverscrolled: Bool
}

struct CoachChatView: View {
    let authToken: String?
    let refreshAuthToken: () async -> String?
    let userID: String
    let bodyMapGender: BodyMapGender
    let linkedPlannedWorkoutID: String?
    let onLinkedPlannedWorkoutOpened: (() -> Void)?
    let sessionContext: String?
    let onAddExercise: ((String) -> Void)?
    let onApprovePlannedSet: ((String, String, String) -> Bool)?
    let hasActiveUnfinishedWorkout: Bool
    let onAddPlannedWorkout: (([PlannedWorkoutPlanExercise]) -> Bool)?
    let onOpenCurrentSession: (() -> Void)?
    let recentSessions: [RecentSession]
    let exercises: [Exercise]
    let onOpenRecentSession: ((RecentSession) -> Void)?
    let restartSession: ((RecentSession) async -> Void)?
    let editSession: ((RecentSession) async throws -> Void)?
    let deleteSession: ((RecentSession) async throws -> Void)?
    let onScrollDirectionChanged: ((Bool) -> Void)?
    let onInputFocusChanged: ((Bool) -> Void)?
    let onDetailPresented: (() -> Void)?
    /// When true the view is shown inside the main tab bar and must not
    /// offer a back button that would try to dismiss the tab.
    let isEmbeddedInTab: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isInputFocused
    @StateObject private var viewModel: CoachChatViewModel
    @State private var showingChatHistory = false
    @State private var showingAIUsage = false
    @State private var sessionDetailToPresent: RecentSession?
    @State private var selectedExerciseForDetail: Exercise?
    @State private var previousScrollOffset: CGFloat?
    @State private var scrollTravel: CGFloat = 0
    @State private var isUserScrolling = false
    @State private var isFollowingResponse = true

    init(
        authToken: String?,
        refreshAuthToken: @escaping () async -> String?,
        userID: String,
        bodyMapGender: BodyMapGender,
        linkedPlannedWorkoutID: String? = nil,
        onLinkedPlannedWorkoutOpened: (() -> Void)? = nil,
        sessionContext: String? = nil,
        onAddExercise: ((String) -> Void)? = nil,
        onApprovePlannedSet: ((String, String, String) -> Bool)? = nil,
        hasActiveUnfinishedWorkout: Bool = false,
        onAddPlannedWorkout: (([PlannedWorkoutPlanExercise]) -> Bool)? = nil,
        onOpenCurrentSession: (() -> Void)? = nil,
        recentSessions: [RecentSession] = [],
        exercises: [Exercise] = [],
        onOpenRecentSession: ((RecentSession) -> Void)? = nil,
        restartSession: ((RecentSession) async -> Void)? = nil,
        editSession: ((RecentSession) async throws -> Void)? = nil,
        deleteSession: ((RecentSession) async throws -> Void)? = nil,
        onScrollDirectionChanged: ((Bool) -> Void)? = nil,
        onInputFocusChanged: ((Bool) -> Void)? = nil,
        onDetailPresented: (() -> Void)? = nil,
        isEmbeddedInTab: Bool = false
    ) {
        self.authToken = authToken
        self.refreshAuthToken = refreshAuthToken
        self.userID = userID
        self.bodyMapGender = bodyMapGender
        self.linkedPlannedWorkoutID = linkedPlannedWorkoutID
        self.onLinkedPlannedWorkoutOpened = onLinkedPlannedWorkoutOpened
        self.sessionContext = sessionContext
        self.onAddExercise = onAddExercise
        self.onApprovePlannedSet = onApprovePlannedSet
        self.hasActiveUnfinishedWorkout = hasActiveUnfinishedWorkout
        self.onAddPlannedWorkout = onAddPlannedWorkout
        self.onOpenCurrentSession = onOpenCurrentSession
        self.recentSessions = recentSessions
        self.exercises = exercises
        self.onOpenRecentSession = onOpenRecentSession
        self.restartSession = restartSession
        self.editSession = editSession
        self.deleteSession = deleteSession
        self.onScrollDirectionChanged = onScrollDirectionChanged
        self.onInputFocusChanged = onInputFocusChanged
        self.onDetailPresented = onDetailPresented
        self.isEmbeddedInTab = isEmbeddedInTab
        _viewModel = StateObject(wrappedValue: CoachChatViewModel(userID: userID, sessionContext: sessionContext))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if viewModel.messages.isEmpty {
                        ContentUnavailableView(
                            "SGym",
                            systemImage: "sparkles",
                            description: Text("Ask about your training, progress, or next workout.")
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.top, 100)
                    }

                    ForEach(Array(viewModel.messages.enumerated()), id: \.element.id) { index, message in
                        CoachMessageBubble(
                            message: message,
                            bodyMapGender: bodyMapGender,
                            onAddExercise: onAddExercise,
                            onApprovePlannedSet: onApprovePlannedSet,
                            hasActiveUnfinishedWorkout: hasActiveUnfinishedWorkout,
                            onAddPlannedWorkout: onAddPlannedWorkout,
                            onOpenCurrentSession: onOpenCurrentSession,
                            onOpenSession: { block in
                                handleOpenSession(block: block)
                            },
                            onSelectExercise: { item in
                                handleSelectExercise(item: item)
                            },
                            isLastMessage: index == viewModel.messages.count - 1,
                            isSending: viewModel.isSending && index == viewModel.messages.count - 1,
                            fallbackModel: viewModel.selectedModelID,
                            onFollowUp: { question in
                                viewModel.draft = question
                                send()
                            },
                            onRegenerate: {
                                regenerate()
                            }
                        )
                        .id(message.id)
                    }
                    Color.clear.frame(height: 1)
                        .id("coach-bottom")
                        .accessibilityHidden(true)
                }
                .padding()
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(viewModel.messages.isEmpty ? .top : .bottom, for: .alignment)
            .onScrollGeometryChange(for: [CGFloat].self) { geometry in
                [geometry.containerSize.width, geometry.containerSize.height, geometry.contentSize.height]
            } action: { _, _ in
                guard isFollowingResponse, !isUserScrolling else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                    proxy.scrollTo("coach-bottom", anchor: .bottom)
                }
            }
            .onScrollGeometryChange(for: CoachChatScrollMetrics.self) { geometry in
                let distanceToBottom = geometry.contentSize.height - geometry.contentOffset.y
                    - geometry.containerSize.height + geometry.contentInsets.bottom
                return CoachChatScrollMetrics(
                    offset: geometry.contentOffset.y,
                    isNearBottom: distanceToBottom < 56,
                    isOverscrolled: geometry.contentOffset.y < -geometry.contentInsets.top || distanceToBottom < 0
                )
            } action: { _, metrics in
                defer { previousScrollOffset = metrics.offset }
                guard isUserScrolling else { return }
                isFollowingResponse = metrics.isNearBottom
                guard let previousScrollOffset, !metrics.isOverscrolled else { return }

                // Report a direction only after sustained travel one way; a
                // reversal restarts the count, so jitter never toggles the bar.
                let movement = metrics.offset - previousScrollOffset
                guard movement != 0 else { return }
                if scrollTravel != 0, (movement > 0) != (scrollTravel > 0) {
                    scrollTravel = 0
                }
                scrollTravel += movement
                guard abs(scrollTravel) >= 32 else { return }
                onScrollDirectionChanged?(scrollTravel > 0)
                scrollTravel = 0
            }
            .onScrollPhaseChange { _, phase in
                isUserScrolling = phase == .tracking || phase == .interacting || phase == .decelerating
                if !isUserScrolling {
                    scrollTravel = 0
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                chatBottomAccessory
            }
            .onChange(of: viewModel.messages.count) { _, _ in
                guard isFollowingResponse else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                    proxy.scrollTo("coach-bottom", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.selectedThreadID) { _, _ in
                isFollowingResponse = true
                proxy.scrollTo("coach-bottom", anchor: .bottom)
            }
            .onChange(of: viewModel.isSending) { _, sending in
                if sending {
                    isFollowingResponse = true
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                        proxy.scrollTo("coach-bottom", anchor: .bottom)
                    }
                }
            }
            .onChange(of: viewModel.errorMessage) { _, newValue in
                if newValue != nil, isFollowingResponse {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                        proxy.scrollTo("coach-bottom", anchor: .bottom)
                    }
                }
            }
            .onChange(of: isInputFocused) { _, isFocused in
                onInputFocusChanged?(isFocused)
            }
            .onAppear {
                proxy.scrollTo("coach-bottom", anchor: .bottom)
            }
        }
            .animation(.snappy(duration: 0.25), value: viewModel.errorMessage != nil)
            .background(AppTheme.dashboardBackground.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                if !isEmbeddedInTab {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.primary)
                        }
                        .accessibilityLabel("Back")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.startNewThread()
                    } label: {
                        Image(systemName: "plus.message")
                    }
                    .accessibilityLabel("New chat")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Menu {
                            Picker("Model", selection: $viewModel.selectedModelID) {
                                ForEach(viewModel.availableModels) { model in
                                    Text(model.name).tag(model.id)
                                }
                            }
                        } label: {
                            Label("Model", systemImage: "brain.head.profile")
                        }

                        Button {
                            viewModel.draft = CoachChatViewModel.uiDemoPrompt
                            isInputFocused = true
                        } label: {
                            Label("Run UI demo", systemImage: "rectangle.3.group")
                        }
                        if isInputFocused {
                            Button {
                                isInputFocused = false
                            } label: {
                                Label("Dismiss keyboard", systemImage: "keyboard.chevron.compact.down")
                            }
                        }
                        Button {
                            showingAIUsage = true
                        } label: {
                            Label("AI usage", systemImage: "chart.bar.xaxis")
                        }
                        Button {
                            showingChatHistory = true
                        } label: {
                            Label("Previous chats", systemImage: "clock.arrow.circlepath")
                        }
                        Button(role: .destructive) {
                            viewModel.clearCurrentThread()
                        } label: {
                            Label("Clear current chat", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Chat options")
                    .sheet(isPresented: $showingAIUsage) {
                        NavigationStack {
                            AIUsageView(authToken: authToken, refreshAuthToken: refreshAuthToken)
                        }
                    }
                }
            }
            .sheet(isPresented: $showingChatHistory) {
                CoachThreadListView(viewModel: viewModel) {
                    showingChatHistory = false
                }
            }
            .fullScreenCover(item: $sessionDetailToPresent) { session in
                PreviousSessionCurrentView(
                    session: session,
                    authToken: authToken,
                    refreshAuthToken: refreshAuthToken,
                    restartSession: { recentSession in
                        sessionDetailToPresent = nil
                        dismiss()
                        await restartSession?(recentSession)
                    },
                    editSession: { recentSession in
                        sessionDetailToPresent = nil
                        dismiss()
                        try await editSession?(recentSession)
                    },
                    deleteSession: { recentSession in
                        try await deleteSession?(recentSession)
                        sessionDetailToPresent = nil
                    },
                    onSessionImageUpdated: { updated in
                        sessionDetailToPresent = updated
                    }
                )
            }
            .navigationDestination(item: $selectedExerciseForDetail) { exercise in
                ExerciseHistoryView(exercise: exercise, authToken: authToken)
            }
            .onChange(of: selectedExerciseForDetail != nil) { _, isPresented in
                // Bring the bar back with the push so the pushed screen and the
                // root never disagree about it mid-transition.
                if isPresented {
                    onDetailPresented?()
                }
            }
            .onAppear {
                isInputFocused = false
            }
            .onChange(of: viewModel.selectedModelID) { _, newValue in
                viewModel.rememberSelectedModel(newValue)
            }
            .task {
                await viewModel.loadAllowedModels()
                if let linkedPlannedWorkoutID {
                    await viewModel.openLinkedPlannedWorkout(
                        id: linkedPlannedWorkoutID,
                        authToken: authToken,
                        refreshAuthToken: refreshAuthToken
                    )
                    onLinkedPlannedWorkoutOpened?()
                } else {
                    await viewModel.loadLatestPlannedWorkout(authToken: authToken, refreshAuthToken: refreshAuthToken)
                }
            }
            .onChange(of: viewModel.selectedThreadID) { _, _ in
                guard linkedPlannedWorkoutID == nil else { return }
                Task { await viewModel.loadLatestPlannedWorkout(authToken: authToken, refreshAuthToken: refreshAuthToken) }
            }
            .onChange(of: linkedPlannedWorkoutID) { _, id in
                guard let id else { return }
                Task {
                    await viewModel.openLinkedPlannedWorkout(
                        id: id,
                        authToken: authToken,
                        refreshAuthToken: refreshAuthToken
                    )
                    onLinkedPlannedWorkoutOpened?()
                }
            }
    }

    private var chatBottomAccessory: some View {
        VStack(spacing: 0) {
            if viewModel.messages.last?.followUps.isEmpty != false {
                CoachSuggestedPrompts(isDisabled: viewModel.isSending) { prompt in
                    viewModel.draft = prompt
                    isInputFocused = false
                    send()
                }
            }

            if let errorMessage = viewModel.errorMessage {
                CoachInlineNotificationView(
                    message: errorMessage,
                    onRetry: viewModel.canRetry ? { regenerate() } : nil,
                    onDismiss: {
                        withAnimation(.snappy(duration: 0.25)) {
                            viewModel.errorMessage = nil
                        }
                    }
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
                .transition(.asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .opacity.combined(with: .scale(scale: 0.95))
                ))
            }

            composerBar
        }
    }

    private var composerBar: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                TextField("Ask SGym…", text: $viewModel.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($isInputFocused)
                    .submitLabel(.send)
                    .onSubmit { send() }
                    .padding(.horizontal, 16)
                    .padding(.top, 13)
                    .padding(.bottom, 6)

                HStack(alignment: .center, spacing: 8) {
                    Menu {
                        Picker("Model", selection: $viewModel.selectedModelID) {
                            ForEach(viewModel.availableModels) { model in
                                Text(model.name).tag(model.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 12, weight: .semibold))
                            Text(CoachModel.displayName(for: viewModel.selectedModelID, in: viewModel.availableModels) ?? "Model")
                                .font(.system(size: 12, weight: .medium))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Color.primary.opacity(0.06),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(action: send) {
                        Image(systemName: viewModel.isSending ? "stop.fill" : "arrow.up")
                            .font(.system(size: 14, weight: .bold))
                            .frame(width: 32, height: 32)
                            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                            .background(
                                colorScheme == .dark ? Color.white : Color.black,
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(
                        !viewModel.isSending
                            && viewModel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                    .opacity(
                        !viewModel.isSending
                            && viewModel.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? 0.35
                            : 1
                    )
                    .accessibilityLabel(viewModel.isSending ? "Stop response" : "Send message")
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
            .modifier(SwiftChatGlassContainerModifier())
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private func send() {
        let token = authToken
        Task {
            let refreshedToken = await refreshAuthToken() ?? token
            await viewModel.send(authToken: refreshedToken)
        }
    }

    private func regenerate() {
        let token = authToken
        Task {
            let refreshedToken = await refreshAuthToken() ?? token
            await viewModel.regenerateLastResponse(authToken: refreshedToken)
        }
    }

    private func handleOpenSession(block: CoachSessionOverviewBlock) {
        if let sessionId = block.resolvedSessionID,
           let matched = recentSessions.first(where: { $0.id == sessionId }) {
            sessionDetailToPresent = matched
            onOpenRecentSession?(matched)
            return
        }

        if !block.title.isEmpty,
           block.title.lowercased() != "session overview",
           block.title.lowercased() != "last session",
           let matched = recentSessions.first(where: {
               $0.titleText.localizedCaseInsensitiveContains(block.title) ||
               block.title.localizedCaseInsensitiveContains($0.titleText)
           }) {
            sessionDetailToPresent = matched
            onOpenRecentSession?(matched)
            return
        }

        if let first = recentSessions.first {
            sessionDetailToPresent = first
            onOpenRecentSession?(first)
            return
        }

        let fallback = block.makeFallbackRecentSession()
        sessionDetailToPresent = fallback
        onOpenRecentSession?(fallback)
    }

    private func handleSelectExercise(item: CoachExerciseListBlock.Item) {
        if let matched = exercises.first(where: {
            if let id = item.rawId, !id.isEmpty { return $0.id == id }
            return $0.name.lowercased() == item.name.lowercased()
        }) {
            selectedExerciseForDetail = matched
            return
        }

        let fallback = Exercise(
            id: item.rawId ?? item.name,
            name: item.name,
            exerciseType: item.exerciseType ?? "strength",
            isArchived: false,
            categories: [],
            primaryMuscleCategoryName: nil,
            hasMuscleActivations: false,
            activationCount: 0,
            lastUsed: item.lastUsedAt,
            icon: item.icon
        )
        selectedExerciseForDetail = fallback
    }
}

private struct CoachThreadListView: View {
    @ObservedObject var viewModel: CoachChatViewModel
    let close: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Button {
                    viewModel.startNewThread()
                    close()
                } label: {
                    Label("New chat", systemImage: "plus.message")
                        .font(.headline)
                }

                Section("Previous chats") {
                    ForEach(viewModel.threads) { thread in
                        Button {
                            viewModel.selectThread(thread.id)
                            close()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: thread.id == viewModel.selectedThreadID ? "checkmark.circle.fill" : "bubble.left.and.bubble.right")
                                    .foregroundStyle(thread.id == viewModel.selectedThreadID ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(thread.title)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(thread.updatedAt, style: .relative)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                    }
                    .onDelete { offsets in
                        viewModel.deleteThreads(at: offsets)
                    }
                }
            }
            .navigationTitle("Chats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done", action: close)
                }
            }
        }
    }
}

private struct CoachInlineNotificationView: View {
    let message: String
    let onRetry: (() -> Void)?
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var isCancellation: Bool {
        let lower = message.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower == "cancelled" || lower.contains("cancel")
    }

    private var title: String {
        if isCancellation {
            return "Request cancelled"
        }
        return "Coach unavailable"
    }

    private var detail: String {
        if isCancellation {
            return "Response generation was stopped."
        }
        return message
    }

    private var iconName: String {
        if isCancellation {
            return "info.circle.fill"
        }
        return "exclamationmark.circle.fill"
    }

    private var iconColor: Color {
        if isCancellation {
            return .secondary
        }
        return .orange
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: iconName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(iconColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(detail)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onRetry {
                Button {
                    onRetry()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Retry")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        colorScheme == .dark ? Color.white.opacity(0.15) : Color.black.opacity(0.08),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }

            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(
                        Color.primary.opacity(0.06),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss notification")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            if #available(iOS 26, *) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.regularMaterial)
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.95))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                    lineWidth: 0.8
                )
        }
    }
}

private struct CoachSuggestedPrompts: View {
    var isDisabled = false
    let select: (String) -> Void

    private let prompts = [
        "Show me a full SGym UI demo",
        "What should I train today?",
        "How am I progressing?",
        "Show my weekly targets",
        "Which muscles need more work?",
        "Give me a recovery plan"
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(prompts, id: \.self) { prompt in
                    Button(prompt) { select(prompt) }
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(AppTheme.surface, in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.7))
                        .disabled(isDisabled)
                        .opacity(isDisabled ? 0.55 : 1)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 10)
    }
}

private struct SwiftChatGlassContainerModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .glassEffect(
                    .regular,
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(
                            colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                            lineWidth: 0.8
                        )
                }
        } else {
            content
                .background(
                    .regularMaterial,
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(
                            colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                            lineWidth: 0.8
                        )
                }
        }
    }
}

private struct CoachMessageBubble: View {
    let message: CoachChatMessage
    let bodyMapGender: BodyMapGender
    let onAddExercise: ((String) -> Void)?
    var onApprovePlannedSet: ((String, String, String) -> Bool)? = nil
    var hasActiveUnfinishedWorkout = false
    var onAddPlannedWorkout: (([PlannedWorkoutPlanExercise]) -> Bool)? = nil
    var onOpenCurrentSession: (() -> Void)? = nil
    var onOpenSession: ((CoachSessionOverviewBlock) -> Void)? = nil
    var onSelectExercise: ((CoachExerciseListBlock.Item) -> Void)? = nil
    var isLastMessage: Bool = false
    var isSending: Bool = false
    var fallbackModel: String? = nil
    var onFollowUp: ((String) -> Void)? = nil
    var onRegenerate: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var showCopyFeedback = false

    private var hasRunningTool: Bool {
        (message.activity ?? []).contains { $0.kind == .tool && $0.status == .running }
    }

    private var preparationTitle: String {
        hasRunningTool ? "Gathering training data" : "Preparing response"
    }

    private var responseMetadataLine: String? {
        var parts: [String] = []
        if let duration = message.responseDuration {
            let formattedDuration = duration < 1
                ? "\(max(1, Int((duration * 1_000).rounded()))) ms"
                : String(format: "%.1f s", duration)
            parts.append("Responded in \(formattedDuration)")
        }
        if let modelName = CoachModel.displayName(for: message.model ?? fallbackModel) {
            parts.append(modelName)
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        if message.role == .assistant {
            VStack(alignment: .leading, spacing: 6) {
                if let activity = message.activity, !activity.isEmpty {
                    CoachActivityTrace(steps: activity, isSending: isSending)
                }
                if message.content.isEmpty {
                    if isSending {
                        CoachResponsePreparation(title: preparationTitle)
                    }
                } else {
                    CoachRichMessageView(
                        content: message.content,
                        activity: message.activity,
                        traces: message.traces,
                        tokenUsage: message.tokenUsage,
                        followUps: message.followUps,
                        onFollowUp: onFollowUp,
                        totalDuration: message.responseDuration,
                        isSending: isSending,
                        bodyMapGender: bodyMapGender,
                        onAddExercise: onAddExercise,
                        onApprovePlannedSet: onApprovePlannedSet,
                        hasActiveUnfinishedWorkout: hasActiveUnfinishedWorkout,
                        onAddPlannedWorkout: onAddPlannedWorkout,
                        onOpenCurrentSession: onOpenCurrentSession,
                        onOpenSession: onOpenSession,
                        onSelectExercise: onSelectExercise
                    )

                    if isSending {
                        CoachWorkingIndicator(title: hasRunningTool ? "Gathering training data" : "Writing response")
                            .padding(.vertical, 8)
                    }

                    if !isSending {
                        HStack(spacing: 12) {
                            Button {
                                UIPasteboard.general.string = message.content
                                showCopyFeedback = true
                                Task {
                                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                                    showCopyFeedback = false
                                }
                            } label: {
                                Image(systemName: showCopyFeedback ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(showCopyFeedback ? Color.green : Color.secondary.opacity(0.8))
                                    .frame(width: 28, height: 28)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Copy response")

                            if isLastMessage {
                                Button {
                                    onRegenerate?()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Color.secondary.opacity(0.8))
                                        .frame(width: 28, height: 28)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Regenerate response")
                            }

                            if let responseMetadataLine {
                                Text(responseMetadataLine)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }

                            Spacer()
                        }
                        .padding(.top, 4)

                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack {
                Spacer(minLength: 44)
                CoachMarkdownText(content: message.content)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .foregroundStyle(.white)
                    .background {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.black)
                    }
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = message.content
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                    }
            }
        }
    }
}

private struct CoachActivityTrace: View {
    let steps: [CoachActivityStep]
    let isSending: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let toolSteps = steps.filter { $0.kind == .tool }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(toolSteps) { step in
                CoachToolCallRow(name: step.tool ?? "Training data", status: status(for: step)) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(step.title).font(.caption.weight(.medium))
                        if let detail = step.detail, !detail.isEmpty {
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                        if let milliseconds = step.milliseconds {
                            Text(milliseconds < 1_000 ? "\(milliseconds) ms" : String(format: "%.1f s", Double(milliseconds) / 1_000))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if let args = step.args, meaningful(args) {
                            Text("Input").font(.caption.weight(.medium))
                            Text(args).font(.caption2.monospaced()).textSelection(.enabled)
                        }
                        if let result = step.result, meaningful(result) {
                            Text("Result").font(.caption.weight(.medium))
                            Text(result).font(.caption2.monospaced()).textSelection(.enabled)
                        }
                    }
                    .foregroundStyle(.secondary)
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: toolSteps.count)
    }

    private func status(for step: CoachActivityStep) -> CoachToolCallStatus {
        switch step.status {
        case .running: isSending ? .running : .interrupted
        case .done: .completed
        case .error: .failed
        }
    }

    private func meaningful(_ value: String) -> Bool {
        !["", "{}", "[]", "null"].contains(value.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

private struct CoachMarkdownText: View {
    let content: String

    var body: some View {
        Text(attributedContent)
            .textSelection(.enabled)
    }

    private var attributedContent: AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        if let markdown = try? AttributedString(markdown: content, options: options) {
            return markdown
        }
        return AttributedString(content)
    }
}

private struct CoachRichMessageView: View {
    let content: String
    let activity: [CoachActivityStep]?
    let traces: [CoachToolTrace]
    let tokenUsage: CoachTokenUsage?
    var followUps: [String] = []
    var onFollowUp: ((String) -> Void)? = nil
    var totalDuration: TimeInterval? = nil
    var isSending: Bool = false
    let bodyMapGender: BodyMapGender
    let onAddExercise: ((String) -> Void)?
    var onApprovePlannedSet: ((String, String, String) -> Bool)? = nil
    var hasActiveUnfinishedWorkout = false
    var onAddPlannedWorkout: (([PlannedWorkoutPlanExercise]) -> Bool)? = nil
    var onOpenCurrentSession: (() -> Void)? = nil
    var onOpenSession: ((CoachSessionOverviewBlock) -> Void)? = nil
    var onSelectExercise: ((CoachExerciseListBlock.Item) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let parts = CoachInlineContent.parse(content, isStreaming: isSending)
        VStack(alignment: .leading, spacing: 6) {
            let remainingTraces = traces.filter { trace in
                !(activity ?? []).contains { $0.kind == .tool && $0.tool == trace.tool && $0.result != nil }
            }
            if !remainingTraces.isEmpty {
                CoachToolTraceList(traces: remainingTraces)
            }

            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                Group {
                    switch part {
                    case .text(let text):
                        CoachStreamingMarkdownText(content: text, isStreaming: isSending)
                    case .placeholder(let kind):
                        CoachStreamingCardPlaceholder(kind: kind)
                    case .bodyMap(let block):
                        CoachBodyMapBlockView(block: block, gender: bodyMapGender)
                    case .progressChart(let block):
                        CoachProgressChartBlockView(block: block)
                    case .exerciseList(let block):
                        CoachExerciseListBlockView(
                            block: block,
                            onAddExercise: onAddExercise,
                            onSelectExercise: onSelectExercise
                        )
                    case .usageGraph(let block):
                        CoachUsageGraphBlockView(block: block)
                    case .weeklyTargets(let block):
                        CoachWeeklyTargetsBlockView(block: block)
                    case .sessionOverview(let block):
                        CoachSessionOverviewBlockView(
                            block: block,
                            onOpenSession: onOpenSession
                        )
                    case .plannedWorkout(let block):
                        CoachPlannedWorkoutBlockView(
                            block: block,
                            onApprove: onApprovePlannedSet,
                            hasActiveUnfinishedWorkout: hasActiveUnfinishedWorkout,
                            onAddToSession: onAddPlannedWorkout,
                            onOpenCurrentSession: onOpenCurrentSession
                        )
                    }
                }
                .transition(CoachStreamingReveal(reduceMotion: reduceMotion))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: part.isPlaceholder)
            }

            if !content.isEmpty {
                if !followUps.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Follow-ups")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .padding(.bottom, 2)
                        ForEach(followUps, id: \.self) { question in
                            Button { onFollowUp?(question) } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "arrowshape.turn.up.left")
                                        .font(.system(size: 12, weight: .regular))
                                        .foregroundStyle(.tertiary)
                                    Text(question)
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .contentShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 8)
                }
                if let tokenUsageDetails = tokenUsageDetailsLine {
                    Text(tokenUsageDetails)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: parts.count)
    }

    private var tokenUsageDetailsLine: String? {
        guard let tokenUsage else { return nil }
        return "Input \(formattedTokens(tokenUsage.input)) · Output \(formattedTokens(tokenUsage.output)) tokens"
    }

    private func formattedTokens(_ count: Int) -> String {
        if count >= 1_000 {
            return String(format: "%.1fk", Double(count) / 1_000)
        }
        return "\(count)"
    }
}

private struct CoachToolTraceList: View {
    let traces: [CoachToolTrace]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(traces) { trace in
                CoachToolCallRow(name: trace.tool, status: .completed) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Input").font(.caption.weight(.medium))
                        Text(trace.query).font(.caption2.monospaced()).textSelection(.enabled)
                        Text("Result").font(.caption.weight(.medium))
                        Text(trace.returned).font(.caption2.monospaced()).textSelection(.enabled)
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private enum CoachInlineContent {
    case text(String)
    case placeholder(String)
    case bodyMap(CoachBodyMapBlock)
    case progressChart(CoachProgressChartBlock)
    case exerciseList(CoachExerciseListBlock)
    case usageGraph(CoachUsageGraphBlock)
    case weeklyTargets(CoachWeeklyTargetsBlock)
    case sessionOverview(CoachSessionOverviewBlock)
    case plannedWorkout(CoachPlannedWorkoutBlock)

    var isPlaceholder: Bool {
        if case .placeholder = self { return true }
        return false
    }

    static func parse(_ content: String, isStreaming: Bool = false) -> [CoachInlineContent] {
        var parts: [CoachInlineContent] = []
        var remainder = content

        while let marker = remainder.range(of: ":::sgym-ui") {
            let prefix = String(remainder[..<marker.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty { parts.append(.text(prefix)) }
            remainder = String(remainder[marker.upperBound...])

            guard let jsonStart = remainder.firstIndex(of: "{") else {
                parts.append(isStreaming ? .placeholder(remainder.trimmingCharacters(in: .whitespacesAndNewlines)) : .text(":::sgym-ui\(remainder)"))
                return parts
            }

            let rawType = String(remainder[..<jsonStart])
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let jsonString: String
            if let matchEnd = findMatchingBrace(in: remainder, from: jsonStart) {
                jsonString = String(remainder[jsonStart...matchEnd])

                // Consume only adjacent closing delimiters. Searching the whole
                // suffix would swallow prose or the next card in a multi-card turn.
                var after = String(remainder[remainder.index(after: matchEnd)...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if after.hasPrefix("```") {
                    after = String(after.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if after.hasPrefix(":::"), !after.hasPrefix(":::sgym-ui") {
                    after = String(after.dropFirst(3))
                } else if isStreaming, !after.isEmpty,
                          (":::".hasPrefix(after) || "```".hasPrefix(after)) {
                    after = ""
                }
                remainder = after
            } else if let closing = remainder.range(of: ":::", range: jsonStart..<remainder.endIndex) {
                jsonString = String(remainder[jsonStart..<closing.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                remainder = String(remainder[closing.upperBound...])
            } else {
                parts.append(isStreaming ? .placeholder(rawType) : .text(":::sgym-ui \(remainder)"))
                return parts
            }

            if let block = decode(type: rawType, json: jsonString) {
                parts.append(block)
            } else {
                parts.append(.text(":::sgym-ui \(rawType)\n\(jsonString)\n:::\n"))
            }
        }

        if isStreaming {
            // The marker itself can straddle network chunks. Hold its partial
            // suffix rather than briefly showing protocol text in the answer.
            let marker = ":::sgym-ui"
            for length in stride(from: min(marker.count - 1, remainder.count), through: 1, by: -1) {
                if remainder.hasSuffix(String(marker.prefix(length))) {
                    remainder = String(remainder.dropLast(length))
                    break
                }
            }
        }
        let trailingText = remainder.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trailingText.isEmpty { parts.append(.text(trailingText)) }
        return parts
    }

    private static func findMatchingBrace(in string: String, from startIndex: String.Index) -> String.Index? {
        var depth = 0
        var inString = false
        var isEscaping = false
        var index = startIndex

        while index < string.endIndex {
            let char = string[index]
            if inString {
                if isEscaping {
                    isEscaping = false
                } else if char == "\\" {
                    isEscaping = true
                } else if char == "\"" {
                    inString = false
                }
            } else {
                if char == "\"" {
                    inString = true
                } else if char == "{" {
                    depth += 1
                } else if char == "}" {
                    depth -= 1
                    if depth == 0 {
                        return index
                    }
                }
            }
            index = string.index(after: index)
        }
        return nil
    }

    private static func decode(type: String, json: String) -> CoachInlineContent? {
        let normalizedType = type.lowercased().replacingOccurrences(of: "_", with: "-")
        let data = Data(json.utf8)
        let decoder = JSONDecoder()
        switch normalizedType {
        case "body-map":
            return try? .bodyMap(decoder.decode(CoachBodyMapBlock.self, from: data))
        case "progress-chart":
            return try? .progressChart(decoder.decode(CoachProgressChartBlock.self, from: data))
        case "exercise-list", "exercises":
            return try? .exerciseList(decoder.decode(CoachExerciseListBlock.self, from: data))
        case "muscle-usage", "usage-graph":
            return try? .usageGraph(decoder.decode(CoachUsageGraphBlock.self, from: data))
        case "weekly-targets", "targets":
            return try? .weeklyTargets(decoder.decode(CoachWeeklyTargetsBlock.self, from: data))
        case "session-overview", "session-summary", "session", "workout-overview", "workout-summary", "workout":
            return try? .sessionOverview(decoder.decode(CoachSessionOverviewBlock.self, from: data))
        case "workout-plan", "planned-workout":
            return try? .plannedWorkout(decoder.decode(CoachPlannedWorkoutBlock.self, from: data))
        default:
            return nil
        }
    }
}

private struct CoachBodyMapBlock: Codable {
    struct Muscle: Codable {
        let name: String
        let activation: Double?
        let role: String?
    }

    let title: String?
    let muscles: [Muscle]
    let note: String?
}

private struct CoachProgressChartBlock: Codable {
    struct Point: Codable {
        let label: String
        let value: Double
        let detail: String?
    }

    let title: String
    let metric: String
    let unit: String?
    let points: [Point]
    let color: String?
}

private struct CoachExerciseListBlock: Decodable {
    struct Item: Decodable, Identifiable {
        let rawId: String?
        let name: String
        let exerciseType: String?
        let icon: String?
        let activationPercent: Double?
        let lastUsedAt: String?
        let usageInfo: String?
        let totalSets: Int?
        let bestPerformance: String?

        var id: String { rawId ?? name }

        enum CodingKeys: String, CodingKey {
            case rawId = "id"
            case name, exerciseType, icon, activationPercent, lastUsedAt, usageInfo, totalSets, bestPerformance
        }

        init(
            id: String? = nil,
            name: String,
            exerciseType: String? = nil,
            icon: String? = nil,
            activationPercent: Double? = nil,
            lastUsedAt: String? = nil,
            usageInfo: String? = nil,
            totalSets: Int? = nil,
            bestPerformance: String? = nil
        ) {
            self.rawId = id
            self.name = name
            self.exerciseType = exerciseType
            self.icon = icon
            self.activationPercent = activationPercent
            self.lastUsedAt = lastUsedAt
            self.usageInfo = usageInfo
            self.totalSets = totalSets
            self.bestPerformance = bestPerformance
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.rawId = try? container.decode(String.self, forKey: .rawId)
            self.name = (try? container.decode(String.self, forKey: .name)) ?? "Exercise"
            self.exerciseType = try? container.decode(String.self, forKey: .exerciseType)
            self.icon = try? container.decode(String.self, forKey: .icon)
            if let doubleVal = try? container.decode(Double.self, forKey: .activationPercent) {
                self.activationPercent = doubleVal
            } else if let intVal = try? container.decode(Int.self, forKey: .activationPercent) {
                self.activationPercent = Double(intVal)
            } else {
                self.activationPercent = nil
            }
            self.lastUsedAt = try? container.decode(String.self, forKey: .lastUsedAt)
            self.usageInfo = try? container.decode(String.self, forKey: .usageInfo)
            self.totalSets = try? container.decode(Int.self, forKey: .totalSets)
            self.bestPerformance = try? container.decode(String.self, forKey: .bestPerformance)
        }
    }

    let title: String
    let muscle: String?
    let items: [Item]
}

private struct CoachUsageGraphBlock: Decodable {
    struct Item: Decodable, Identifiable {
        var id: String { name }
        let name: String
        let sets: Int
        let activation: Double?
    }

    let title: String
    let period: String?
    let items: [Item]

    private enum CodingKeys: String, CodingKey {
        case title, period, items, muscles
    }

    private struct MusclePayload: Decodable {
        let name: String
        let sets: Int?
        let activation: Double?
        let activationWeightedSets: Double?

        private enum CodingKeys: String, CodingKey {
            case name, sets, activation, activationWeightedSets
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            sets = try container.decodeIfPresent(Int.self, forKey: .sets)
            activation = try container.decodeIfPresent(Double.self, forKey: .activation)
            activationWeightedSets = try container.decodeIfPresent(Double.self, forKey: .activationWeightedSets)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        period = try container.decodeIfPresent(String.self, forKey: .period)

        if let items = try container.decodeIfPresent([Item].self, forKey: .items) {
            self.items = items
        } else {
            let muscles = try container.decodeIfPresent([MusclePayload].self, forKey: .muscles) ?? []
            items = muscles.map { muscle in
                Item(
                    name: muscle.name,
                    sets: muscle.sets ?? max(0, Int((muscle.activationWeightedSets ?? 0).rounded())),
                    activation: muscle.activation ?? muscle.activationWeightedSets
                )
            }
        }
    }
}

private struct CoachWeeklyTargetsBlock: Codable {
    struct Item: Codable, Identifiable {
        var id: String { name }
        let name: String
        let currentSets: Int
        let targetSets: Int
        var lastTrainedAt: Double? = nil
    }

    let title: String
    let items: [Item]
}

private struct CoachPlannedWorkoutBlock: Codable, Identifiable {
    struct Exercise: Codable, Identifiable {
        struct Set: Codable {
            let reps: Double?
            let weightLb: Double?
            let durationMinutes: Double?
            let distanceMiles: Double?
            let durationSeconds: Double?
            let notes: String?
        }

        var id: String { "\(exerciseName)-\(sets.count)" }
        let exerciseName: String
        let notes: String?
        let sets: [Set]
    }

    let id: String
    let title: String
    let plannedBy: String?
    let userQuestion: String?
    let scheduledFor: String?
    let comments: String?
    let exercises: [Exercise]
    let createdAt: Double?
}

private struct CoachPlannedWorkoutBlockView: View {
    let block: CoachPlannedWorkoutBlock
    var onApprove: ((String, String, String) -> Bool)? = nil
    var hasActiveUnfinishedWorkout = false
    var onAddToSession: (([PlannedWorkoutPlanExercise]) -> Bool)? = nil
    var onOpenCurrentSession: (() -> Void)? = nil
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @State private var rejectedExercises: Set<Int> = []
    @State private var approvedExercises: Set<Int> = []
    @State private var failedApprovals: Set<Int> = []
    @State private var didAddToSession = false
    @State private var failedPlanImport = false

    private var actionTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Planned by \(block.plannedBy ?? "AI agent")", systemImage: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(block.title)
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(block.exercises.enumerated()), id: \.offset) { exerciseIndex, exercise in
                    if !rejectedExercises.contains(exerciseIndex) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .center, spacing: 8) {
                                SessionExerciseIcon(title: exercise.exerciseName, exerciseType: nil, selectedIconName: nil, size: 42)
                                    .foregroundStyle(actionTint)
                                    .frame(width: 42, height: 42)
                                Text(exercise.exerciseName)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                if approvedExercises.contains(exerciseIndex) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .frame(width: 34, height: 34)
                                        .accessibilityLabel("Exercise added to session")
                                } else {
                                    Button {
                                        rejectedExercises.insert(exerciseIndex)
                                        failedApprovals.remove(exerciseIndex)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(AppTheme.primaryText)
                                            .frame(width: 34, height: 34)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Reject \(exercise.exerciseName)")

                                    Button {
                                        approveExercise(exercise, at: exerciseIndex)
                                    } label: {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(AppTheme.primaryText)
                                            .frame(width: 34, height: 34)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Approve \(exercise.exerciseName)")
                                }
                            }
                            Text(setsDescription(exercise.sets))
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 54)
                            if failedApprovals.contains(exerciseIndex) {
                                Text("Couldn't find this exercise in your session.")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                                    .padding(.leading, 54)
                            }
                        }
                        .padding(10)
                        .background(
                            AppTheme.surface,
                            in: ExerciseCardShape.roundedRectangle(
                                isFirst: exerciseIndex == block.exercises.startIndex,
                                isLast: exerciseIndex == block.exercises.index(before: block.exercises.endIndex)
                            )
                        )
                    }
                }
            }

            if onAddToSession != nil, (!importablePlan.isEmpty || didAddToSession) {
                Button {
                    if didAddToSession {
                        onOpenCurrentSession?()
                    } else {
                        addPlanToSession()
                    }
                } label: {
                    Text(didAddToSession ? "Open session" : PlannedWorkoutSessionMerge.buttonTitle(hasActiveUnfinishedWorkout: hasActiveUnfinishedWorkout))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(actionTint)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background {
                    let shape = Capsule()
                    if #available(iOS 26, *) {
                        shape.fill(actionTint.opacity(0.10))
                            .glassEffect(.regular.tint(actionTint.opacity(0.16)).interactive(), in: shape)
                    } else {
                        shape.fill(.ultraThinMaterial)
                            .overlay(shape.fill(actionTint.opacity(0.10)))
                            .overlay(shape.stroke(actionTint.opacity(0.20), lineWidth: 0.8))
                    }
                }
                .accessibilityLabel(
                    didAddToSession
                        ? "Open session"
                        : PlannedWorkoutSessionMerge.buttonTitle(hasActiveUnfinishedWorkout: hasActiveUnfinishedWorkout)
                )
                if failedPlanImport {
                    Text("Couldn't match these exercises to your library.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private var importablePlan: [PlannedWorkoutPlanExercise] {
        block.exercises.enumerated().compactMap { exerciseIndex, exercise in
            guard !rejectedExercises.contains(exerciseIndex),
                  !approvedExercises.contains(exerciseIndex) else { return nil }
            let metrics = exercise.sets.compactMap { set -> PlannedSetMetrics? in
                let metrics = Self.strengthMetrics(set)
                guard !metrics.reps.isEmpty || !metrics.weight.isEmpty else { return nil }
                return PlannedSetMetrics(reps: metrics.reps, weight: metrics.weight)
            }
            guard !metrics.isEmpty else { return nil }
            return PlannedWorkoutPlanExercise(name: exercise.exerciseName, sets: metrics)
        }
    }

    private func addPlanToSession() {
        guard let onAddToSession, !didAddToSession else { return }
        let plan = importablePlan
        guard onAddToSession(plan) else {
            failedPlanImport = true
            return
        }
        failedPlanImport = false
        didAddToSession = true
        let importedNames = Set(plan.map(\.name))
        for (exerciseIndex, exercise) in block.exercises.enumerated() {
            if importedNames.contains(exercise.exerciseName) {
                approvedExercises.insert(exerciseIndex)
            }
        }
    }

    private func approveExercise(_ exercise: CoachPlannedWorkoutBlock.Exercise, at index: Int) {
        let sets = exercise.sets.compactMap { set -> PlannedSetMetrics? in
            let metrics = Self.strengthMetrics(set)
            guard !metrics.reps.isEmpty || !metrics.weight.isEmpty else { return nil }
            return PlannedSetMetrics(reps: metrics.reps, weight: metrics.weight)
        }
        guard !sets.isEmpty else {
            failedApprovals.insert(index)
            return
        }

        let didApprove: Bool
        if let onAddToSession {
            didApprove = onAddToSession([PlannedWorkoutPlanExercise(name: exercise.exerciseName, sets: sets)])
        } else if let onApprove {
            didApprove = sets.allSatisfy { set in
                onApprove(exercise.exerciseName, set.reps ?? "", set.weight ?? "")
            }
        } else {
            didApprove = false
        }

        if didApprove {
            approvedExercises.insert(index)
            failedApprovals.remove(index)
        } else {
            failedApprovals.insert(index)
        }
    }

    /// Converts the planned exercise's metrics to the import payload format.
    private static func strengthMetrics(_ set: CoachPlannedWorkoutBlock.Exercise.Set) -> (reps: String, weight: String) {
        let reps = set.reps.map { String(Int($0)) } ?? ""
        let weight = set.weightLb.map { String($0) } ?? ""
        return (reps, weight)
    }

    private func setsDescription(_ sets: [CoachPlannedWorkoutBlock.Exercise.Set]) -> AttributedString {
        sets.enumerated().reduce(into: AttributedString()) { summary, item in
            if item.offset > 0 {
                summary.append(setDescriptionSegment(", ", color: AppTheme.secondaryText))
            }
            summary.append(setDescription(item.element))
        }
    }

    private func setDescription(_ set: CoachPlannedWorkoutBlock.Exercise.Set) -> AttributedString {
        var parts: [AttributedString] = []
        if let reps = set.reps, let weight = set.weightLb {
            var strength = setDescriptionSegment(String(Int(reps)))
            strength.append(setDescriptionSegment("@", color: AppTheme.primaryText.opacity(0.5)))
            strength.append(setDescriptionSegment(weight.formatted(.number.precision(.fractionLength(0...1)))))
            strength.append(setDescriptionSegment("lb", color: AppTheme.primaryText.opacity(0.5)))
            parts.append(strength)
        } else if let reps = set.reps {
            parts.append(setDescriptionSegment("\(Int(reps)) reps"))
        } else if let weight = set.weightLb {
            var weightDescription = setDescriptionSegment(weight.formatted(.number.precision(.fractionLength(0...1))))
            weightDescription.append(setDescriptionSegment(" lb", color: AppTheme.primaryText.opacity(0.5)))
            parts.append(weightDescription)
        }
        if let duration = set.durationMinutes {
            parts.append(setDescriptionSegment("\(duration.formatted(.number.precision(.fractionLength(0...1)))) min"))
        }
        if let distance = set.distanceMiles {
            parts.append(setDescriptionSegment("\(distance.formatted(.number.precision(.fractionLength(0...2)))) mi"))
        }
        if let seconds = set.durationSeconds {
            parts.append(setDescriptionSegment("\(Int(seconds)) sec"))
        }
        if let notes = set.notes, !notes.isEmpty {
            parts.append(setDescriptionSegment(notes, color: AppTheme.secondaryText))
        }

        guard !parts.isEmpty else { return setDescriptionSegment("Planned set") }
        return parts.enumerated().reduce(AttributedString()) { result, element in
            var text = result
            if element.offset > 0 {
                text.append(setDescriptionSegment(" · ", color: AppTheme.secondaryText))
            }
            text.append(element.element)
            return text
        }
    }

    private func setDescriptionSegment(_ value: String, color: Color = AppTheme.primaryText) -> AttributedString {
        var segment = AttributedString(value)
        segment.font = .system(size: 16, weight: .medium, design: .rounded)
        segment.foregroundColor = color
        return segment
    }
}

private struct CoachInlineBlockCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 18
    var padding: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                AppTheme.surface,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
    }
}

private extension View {
    func coachInlineBlockCard(cornerRadius: CGFloat = 18, padding: CGFloat = 14) -> some View {
        modifier(CoachInlineBlockCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}

private struct CoachBodyMapBlockView: View {
    let block: CoachBodyMapBlock
    let gender: BodyMapGender
    @State private var selectedMuscleID: Int?
    @State private var isZoomed = false

    private var displayItems: [MuscleUsageDisplayItem] {
        block.muscles.flatMap { muscle in
            MuscleMapResolver.resolveIDs(for: muscle.name).map { id in
                MuscleUsageDisplayItem(
                    id: id,
                    name: muscle.name,
                    sets: max(1, Int((muscle.activation ?? 50) / 10)),
                    activity: muscle.activation ?? 50,
                    exercises: []
                )
            }
        }
    }

    var body: some View {
        MuscleDiagramView(
            items: displayItems,
            weeklyTargets: nil,
            gender: gender,
            isLoading: false,
            selectedMuscleId: $selectedMuscleID,
            isZoomed: $isZoomed
        )
        .frame(height: 220)
        .coachInlineBlockCard(padding: 0)
    }
}

private struct CoachProgressChartBlockView: View {
    let block: CoachProgressChartBlock
    @State private var selectedPointIndex: Int? = nil
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    private var chartTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    private var inspectedPoint: CoachProgressChartBlock.Point? {
        let index = selectedPointIndex.flatMap { block.points.indices.contains($0) ? $0 : nil }
            ?? block.points.indices.last
        guard let index else { return nil }
        return block.points[index]
    }

    private var chartDomain: ClosedRange<Double> {
        let values = block.points.map(\.value)
        guard let minimum = values.min(), let maximum = values.max() else { return 0...1 }
        let span = maximum - minimum
        let padding = max(span * 0.2, max(abs(maximum) * 0.04, 1))
        return (minimum - padding)...(maximum + padding)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let inspectedPoint {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(inspectedPoint.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.primaryText)
                        if let detail = inspectedPoint.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    Text("\(inspectedPoint.value.formatted(.number.precision(.fractionLength(0...1))))\(block.unit.map { " \($0)" } ?? "")")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(AppTheme.primaryText)
                }
            }

            if block.points.isEmpty {
                Text("No chart data")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 130)
            } else {
                Chart {
                    ForEach(Array(block.points.enumerated()), id: \.offset) { index, point in
                        LineMark(
                            x: .value("Point", index),
                            y: .value("Value", point.value)
                        )
                        .interpolationMethod(.linear)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(chartTint)

                        PointMark(
                            x: .value("Point", index),
                            y: .value("Value", point.value)
                        )
                        .symbolSize(selectedPointIndex == index ? 72 : 42)
                        .foregroundStyle(chartTint)

                        if selectedPointIndex == index {
                            RuleMark(x: .value("Selected point", index))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                                .foregroundStyle(AppTheme.secondaryText.opacity(0.45))
                        }
                    }
                }
                .chartXScale(domain: (-0.5)...(Double(block.points.count) - 0.5))
                .chartYScale(domain: chartDomain)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartXSelection(value: $selectedPointIndex)
                .frame(height: 130)
                .accessibilityLabel("Interactive progress chart")
            }
        }
        .coachInlineBlockCard()
    }
}

private struct CoachUsageGraphBlockView: View {
    let block: CoachUsageGraphBlock

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(block.title).font(.headline)
                Spacer()
                if let period = block.period { Text(period).font(.caption).foregroundStyle(.secondary) }
            }
            ForEach(block.items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(item.name).font(.caption)
                        Spacer()
                        Text("\(item.sets) sets").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    GeometryReader { geometry in
                        Capsule()
                            .fill(Color.accentColor.opacity(0.18))
                            .overlay(alignment: .leading) {
                                Capsule().fill(Color.accentColor).frame(width: geometry.size.width * min(CGFloat(item.sets) / CGFloat(max(block.items.map(\.sets).max() ?? 1, 1)), 1))
                            }
                    }
                    .frame(height: 7)
                }
            }
        }
        .coachInlineBlockCard()
    }
}

private struct CoachExerciseListBlockView: View {
    let block: CoachExerciseListBlock
    let onAddExercise: ((String) -> Void)?
    var onSelectExercise: ((CoachExerciseListBlock.Item) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(block.items) { item in
                Button {
                    onSelectExercise?(item)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        SessionExerciseIcon(
                            title: item.name,
                            exerciseType: item.exerciseType,
                            selectedIconName: item.icon,
                            size: 42
                        )
                        .foregroundStyle(AppTheme.primaryText)
                        .frame(width: 42, height: 42)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(item.name)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)

                                if let act = item.activationPercent, act >= 50 {
                                    Text("\(Int(act))%")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                                }
                            }

                            Text(resolvedUsage(for: item))
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(AppTheme.secondaryText)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let onAddExercise {
                            Button {
                                onAddExercise(item.name)
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(PressScaleButtonStyle(pressedScale: 0.9))
                            .accessibilityLabel("Add \(item.name) to workout")
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.secondaryText.opacity(0.5))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(WorkoutExercisePressButtonStyle())
            }
        }
    }

    private func resolvedUsage(for item: CoachExerciseListBlock.Item) -> String {
        if let usage = item.usageInfo, !usage.isEmpty {
            return usage
        }
        if let last = item.lastUsedAt {
            if let date = Self.coachLastUsedDate(from: last) {
                var text = Self.coachRelativeDayString(for: date)
                if let best = item.bestPerformance {
                    text += " · Best: \(best)"
                }
                return text
            }
            return last
        }
        return "Not used yet"
    }

    private static func coachLastUsedDate(from value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    private static func coachRelativeDayString(for date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now)
        ).day ?? 0
        if days <= 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        if days < 7 { return "\(days) days ago" }
        if days <= 21 {
            let weeks = days / 7
            return weeks == 1 ? "1 week ago" : "\(weeks) weeks ago"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }
}

private struct CoachSessionOverviewBlock: Codable {
    struct ExerciseItem: Codable, Identifiable {
        var id: String { name + (details ?? "") }
        let name: String
        let sets: Int?
        let details: String?
        let exerciseType: String?
        let icon: String?

        enum CodingKeys: String, CodingKey {
            case name, sets, details, exerciseType, icon
        }

        init(name: String, sets: Int?, details: String?, exerciseType: String? = nil, icon: String? = nil) {
            self.name = name
            self.sets = sets
            self.details = details
            self.exerciseType = exerciseType
            self.icon = icon
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try container.decode(String.self, forKey: .name)
            if let intVal = try? container.decode(Int.self, forKey: .sets) {
                self.sets = intVal
            } else if let strVal = try? container.decode(String.self, forKey: .sets), let parsed = Int(strVal) {
                self.sets = parsed
            } else {
                self.sets = nil
            }
            self.details = try? container.decode(String.self, forKey: .details)
            self.exerciseType = try? container.decode(String.self, forKey: .exerciseType)
            self.icon = try? container.decode(String.self, forKey: .icon)
        }
    }

    struct MuscleItem: Codable, Identifiable {
        var id: String { name }
        let name: String
        let sets: Int?

        enum CodingKeys: String, CodingKey {
            case name, sets
        }

        init(name: String, sets: Int?) {
            self.name = name
            self.sets = sets
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try container.decode(String.self, forKey: .name)
            if let intVal = try? container.decode(Int.self, forKey: .sets) {
                self.sets = intVal
            } else if let strVal = try? container.decode(String.self, forKey: .sets), let parsed = Int(strVal) {
                self.sets = parsed
            } else {
                self.sets = nil
            }
        }
    }

    let id: String?
    let sessionId: String?
    let title: String
    let date: String?
    let duration: String?
    let totalSets: Int?
    let exercises: [ExerciseItem]?
    let topMuscles: [MuscleItem]?

    var resolvedSessionID: String? {
        sessionId ?? id
    }

    var calculatedTotalSets: Int {
        if let totalSets, totalSets > 0 {
            return totalSets
        }
        return exercises?.reduce(0) { $0 + ($1.sets ?? 1) } ?? 0
    }

    enum CodingKeys: String, CodingKey {
        case id, sessionId, title, date, duration, totalSets, exercises, topMuscles
    }

    init(
        id: String? = nil,
        sessionId: String? = nil,
        title: String,
        date: String?,
        duration: String?,
        totalSets: Int?,
        exercises: [ExerciseItem]?,
        topMuscles: [MuscleItem]? = nil
    ) {
        self.id = id
        self.sessionId = sessionId
        self.title = title
        self.date = date
        self.duration = duration
        self.totalSets = totalSets
        self.exercises = exercises
        self.topMuscles = topMuscles
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try? container.decode(String.self, forKey: .id)
        self.sessionId = try? container.decode(String.self, forKey: .sessionId)
        self.title = (try? container.decode(String.self, forKey: .title)) ?? "Session Overview"
        self.date = try? container.decode(String.self, forKey: .date)
        self.duration = try? container.decode(String.self, forKey: .duration)
        if let intVal = try? container.decode(Int.self, forKey: .totalSets) {
            self.totalSets = intVal
        } else if let strVal = try? container.decode(String.self, forKey: .totalSets), let parsed = Int(strVal) {
            self.totalSets = parsed
        } else {
            self.totalSets = nil
        }
        self.exercises = try? container.decode([ExerciseItem].self, forKey: .exercises)
        self.topMuscles = try? container.decode([MuscleItem].self, forKey: .topMuscles)
    }

    func makeFallbackRecentSession() -> RecentSession {
        let exerciseList = (exercises ?? []).enumerated().map { (idx, ex) -> RecentSessionExercise in
            let setTokens = (ex.details ?? "").components(separatedBy: ",")
            let sets = setTokens.enumerated().map { (setIdx, token) -> RecentSessionSet in
                let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
                var reps = "10"
                var weight = "100"
                if cleaned.contains("@") {
                    let parts = cleaned.components(separatedBy: "@")
                    reps = parts.first?.trimmingCharacters(in: .whitespaces) ?? "10"
                    weight = parts.last?.replacingOccurrences(of: "lb", with: "").replacingOccurrences(of: "lbs", with: "").trimmingCharacters(in: .whitespaces) ?? "100"
                }
                return RecentSessionSet(
                    id: "set_\(idx)_\(setIdx)",
                    order: Double(setIdx + 1),
                    reps: reps,
                    weight: weight
                )
            }
            return RecentSessionExercise(
                sessionExerciseId: "se_\(idx)",
                exerciseId: "ex_\(idx)",
                exerciseName: ex.name,
                exerciseType: ex.exerciseType ?? "strength",
                icon: ex.icon,
                setCount: ex.sets ?? max(1, sets.count),
                sets: sets
            )
        }

        return RecentSession(
            id: resolvedSessionID ?? "session_\(UUID().uuidString)",
            status: "completed",
            startedAt: Date().timeIntervalSince1970 * 1000 - 3600000,
            endedAt: Date().timeIntervalSince1970 * 1000,
            title: title.isEmpty ? "Workout Session" : title,
            exercises: exerciseList,
            topCategoryNames: [],
            muscleUsageSummary: [MuscleUsageSummaryItem]?.none,
            totalSets: calculatedTotalSets
        )
    }
}

private struct CoachSessionOverviewBlockView: View {
    let block: CoachSessionOverviewBlock
    var onOpenSession: ((CoachSessionOverviewBlock) -> Void)? = nil
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    private var actionTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                onOpenSession?(block)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(block.title.isEmpty ? "Session Overview" : block.title)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)

                    Spacer()

                    HStack(spacing: 5) {
                        if let date = block.date?.trimmingCharacters(in: .whitespacesAndNewlines), !date.isEmpty {
                            Text(date)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AppTheme.secondaryText)
                                .lineLimit(1)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let exercises = block.exercises, !exercises.isEmpty {
                VStack(spacing: 6) {
                    ForEach(exercises.indices, id: \.self) { index in
                        let exercise = exercises[index]
                        Button {
                            onOpenSession?(block)
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                SessionExerciseIcon(
                                    title: exercise.name,
                                    exerciseType: exercise.exerciseType,
                                    selectedIconName: exercise.icon,
                                    size: 42
                                )
                                .foregroundStyle(AppTheme.primaryText)
                                .frame(width: 42, height: 42)

                                VStack(alignment: .leading, spacing: 0) {
                                    Text(exercise.name)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .lineLimit(1)

                                    if let details = exercise.details, !details.isEmpty {
                                        CoachSetSummaryText(details: details, suggestionTint: actionTint)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                AppTheme.surface,
                                in: ExerciseCardShape.roundedRectangle(
                                    isFirst: index == exercises.startIndex,
                                    isLast: index == exercises.index(before: exercises.endIndex)
                                )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                onOpenSession?(block)
            } label: {
                HStack(spacing: 8) {
                    Text("Open Workout")
                        .font(.system(size: 15, weight: .semibold))
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(actionTint)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .background {
                let shape = Capsule()
                if #available(iOS 26, *) {
                    shape.fill(actionTint.opacity(0.10))
                        .glassEffect(.regular.tint(actionTint.opacity(0.16)).interactive(), in: shape)
                } else {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(actionTint.opacity(0.10)))
                        .overlay(shape.stroke(actionTint.opacity(0.20), lineWidth: 0.8))
                }
            }
            .padding(.bottom, 12)
        }
        .padding(.top, 8)
        .padding(.vertical, 4)
    }
}

private struct CoachSetSummaryText: View {
    let details: String
    let suggestionTint: Color

    var body: some View {
        summaryText
            .lineLimit(2)
            .multilineTextAlignment(.leading)
    }

    private var summaryText: Text {
        let marker = "\u{E000}"
        let normalizedDetails = details
            .replacingOccurrences(of: "􀫸", with: marker)
            .replacingOccurrences(of: "✦", with: marker)
        let sections = normalizedDetails.components(separatedBy: marker)
        var result = Text("")

        for (sectionIndex, section) in sections.enumerated() {
            if sectionIndex > 0 {
                let sparkle = Text(Image(systemName: "sparkles"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(suggestionTint)
                // Keep the suggested marker with its first set when the summary wraps.
                result = appending(Text("\u{00A0}"), to: appending(sparkle, to: result))
            }
            result = appending(formattedSetList(section, isSuggested: sectionIndex > 0), to: result)
        }
        return result
    }

    private func formattedSetList(_ section: String, isSuggested: Bool) -> Text {
        let tokens = section.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return styledText(section, color: AppTheme.secondaryText) }

        let valueColor = isSuggested ? suggestionTint : AppTheme.primaryText
        let separatorColor = isSuggested ? suggestionTint : AppTheme.secondaryText
        let mutedColor = isSuggested ? suggestionTint.opacity(0.5) : AppTheme.secondaryText.opacity(0.5)
        var result = Text("")
        for (index, token) in tokens.enumerated() {
            if index > 0 {
                result = appending(styledText(", ", color: separatorColor), to: result)
            }
            if let parsed = parseSetToken(token) {
                result = appending(styledText(parsed.reps, color: valueColor, weight: .medium), to: result)
                result = appending(styledText("@", color: mutedColor, weight: .regular), to: result)
                result = appending(styledText(parsed.weight, color: valueColor, weight: .medium), to: result)
                result = appending(styledText("lb", color: mutedColor, weight: .regular), to: result)
            } else {
                result = appending(styledText(token, color: valueColor, weight: .medium), to: result)
            }
        }
        return result
    }

    private func styledText(
        _ value: String,
        color: Color,
        weight: Font.Weight = .medium
    ) -> Text {
        Text(value)
            .font(.system(size: 13, weight: weight, design: .rounded))
            .foregroundColor(color)
    }

    private func appending(_ next: Text, to text: Text) -> Text {
        Text("\(text)\(next)")
    }

    private func parseSetToken(_ token: String) -> (reps: String, weight: String)? {
        let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return nil }

        if cleaned.contains("@") {
            let parts = cleaned.components(separatedBy: "@")
            if parts.count == 2 {
                var reps = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                if reps.lowercased().hasSuffix("reps") {
                    reps = String(reps.dropLast(4)).trimmingCharacters(in: .whitespaces)
                } else if reps.lowercased().hasSuffix("rep") {
                    reps = String(reps.dropLast(3)).trimmingCharacters(in: .whitespaces)
                }
                var weight = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = weight.lowercased()
                if lower.hasSuffix("lbs") {
                    weight = String(weight.dropLast(3)).trimmingCharacters(in: .whitespaces)
                } else if lower.hasSuffix("lb") {
                    weight = String(weight.dropLast(2)).trimmingCharacters(in: .whitespaces)
                }
                if !reps.isEmpty && !weight.isEmpty {
                    return (reps, weight)
                }
            }
        }

        let separators = ["×", "x", "X", "*"]
        for sep in separators {
            if cleaned.contains(sep) {
                let parts = cleaned.components(separatedBy: sep)
                if parts.count == 2 {
                    var cleanP0 = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    var cleanP1 = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    for unit in ["lbs", "lb", "kg"] {
                        if cleanP0.lowercased().hasSuffix(unit) {
                            cleanP0 = String(cleanP0.dropLast(unit.count)).trimmingCharacters(in: .whitespaces)
                        }
                        if cleanP1.lowercased().hasSuffix(unit) {
                            cleanP1 = String(cleanP1.dropLast(unit.count)).trimmingCharacters(in: .whitespaces)
                        }
                    }
                    if let n0 = Double(cleanP0), let n1 = Double(cleanP1) {
                        if n0 > n1 && n1 <= 50 {
                            let repsStr = cleanP1.hasSuffix(".0") ? String(cleanP1.dropLast(2)) : cleanP1
                            let weightStr = cleanP0.hasSuffix(".0") ? String(cleanP0.dropLast(2)) : cleanP0
                            return (reps: repsStr, weight: weightStr)
                        } else if n1 > n0 && n0 <= 50 {
                            let repsStr = cleanP0.hasSuffix(".0") ? String(cleanP0.dropLast(2)) : cleanP0
                            let weightStr = cleanP1.hasSuffix(".0") ? String(cleanP1.dropLast(2)) : cleanP1
                            return (reps: repsStr, weight: weightStr)
                        } else {
                            let repsStr = cleanP1.hasSuffix(".0") ? String(cleanP1.dropLast(2)) : cleanP1
                            let weightStr = cleanP0.hasSuffix(".0") ? String(cleanP0.dropLast(2)) : cleanP0
                            return (reps: repsStr, weight: weightStr)
                        }
                    }
                }
            }
        }
        return nil
    }
}

private struct CoachWeeklyTargetsBlockView: View {
    let block: CoachWeeklyTargetsBlock
    @State private var isExpanded = false

    private var targetItems: [WeeklyTargetItem] {
        block.items.map { item in
            WeeklyTargetItem(
                id: item.name.lowercased(),
                name: item.name,
                currentSets: item.currentSets,
                targetSets: item.targetSets,
                lastTrainedAt: item.lastTrainedAt
            )
        }
    }

    private var sortedItems: [WeeklyTargetItem] {
        WeeklyTargetOrdering.sorted(targetItems)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.related) {
            HStack {
                Button {
                    withAnimation(.smooth(duration: 0.36, extraBounce: 0.04)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: AppTheme.Spacing.related) {
                        Text(block.title.isEmpty ? "Weekly targets" : block.title)
                            .font(.headline)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                }
                .buttonStyle(.plain)

                Spacer()
            }

            if sortedItems.isEmpty {
                Text("No weekly targets specified.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AppTheme.Spacing.content)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            } else if isExpanded {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 6),
                        GridItem(.flexible())
                    ],
                    spacing: 6
                ) {
                    ForEach(sortedItems) { item in
                        WeeklyTargetCard(item: item, useLiquidGlass: true, isCompact: false)
                    }
                }
                .transition(.opacity)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 6),
                        GridItem(.flexible())
                    ],
                    spacing: 6
                ) {
                    ForEach(Array(sortedItems.prefix(2))) { item in
                        WeeklyTargetCard(item: item, useLiquidGlass: true, isCompact: true)
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CoachToolTrace: Codable, Equatable, Identifiable {
    let tool: String
    let query: String
    let returned: String

    var id: String {
        "\(tool)-\(query)"
    }
}

private struct CoachTokenUsage: Codable, Equatable {
    let input: Int
    let output: Int
}

private struct CoachActivityStep: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case jev, tool, response }
    enum Status: String, Codable { case running, done, error }

    let id: UUID
    let kind: Kind
    var title: String
    var detail: String?
    var status: Status
    var args: String?
    var milliseconds: Int?
    var tool: String?
    var result: String?
    var resultBytes: Int?
    var startedAt: Date?
    var selectionPending: Bool?

    init(kind: Kind, title: String, detail: String? = nil, status: Status = .running, args: String? = nil, milliseconds: Int? = nil, tool: String? = nil, result: String? = nil, resultBytes: Int? = nil, startedAt: Date? = nil, selectionPending: Bool? = nil) {
        id = UUID()
        self.kind = kind
        self.title = title
        self.detail = detail
        self.status = status
        self.args = args
        self.milliseconds = milliseconds
        self.tool = tool
        self.result = result
        self.resultBytes = resultBytes
        self.startedAt = startedAt
        self.selectionPending = selectionPending
    }
}

private struct CoachChatMessage: Identifiable, Equatable, Codable {
    enum Role: String, Codable { case user, assistant }

    let id: UUID
    let role: Role
    var content: String
    var traces: [CoachToolTrace]
    var responseDuration: TimeInterval?
    var tokenUsage: CoachTokenUsage?
    var model: String?
    var activity: [CoachActivityStep]?
    var followUps: [String]

    init(
        id: UUID,
        role: Role,
        content: String,
        traces: [CoachToolTrace] = [],
        responseDuration: TimeInterval? = nil,
        tokenUsage: CoachTokenUsage? = nil,
        model: String? = nil,
        followUps: [String] = [],
        activity: [CoachActivityStep]? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.traces = traces
        self.responseDuration = responseDuration
        self.tokenUsage = tokenUsage
        self.model = model
        self.followUps = followUps
        self.activity = activity
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, content, traces, responseDuration, tokenUsage, model, followUps, activity
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        role = try container.decode(Role.self, forKey: .role)
        content = try container.decode(String.self, forKey: .content)
        traces = try container.decodeIfPresent([CoachToolTrace].self, forKey: .traces) ?? []
        responseDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .responseDuration)
        tokenUsage = try container.decodeIfPresent(CoachTokenUsage.self, forKey: .tokenUsage)
        model = try container.decodeIfPresent(String.self, forKey: .model)
        activity = try container.decodeIfPresent([CoachActivityStep].self, forKey: .activity)
        followUps = try container.decodeIfPresent([String].self, forKey: .followUps) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(role, forKey: .role)
        try container.encode(content, forKey: .content)
        try container.encode(traces, forKey: .traces)
        try container.encodeIfPresent(responseDuration, forKey: .responseDuration)
        try container.encodeIfPresent(tokenUsage, forKey: .tokenUsage)
        try container.encodeIfPresent(model, forKey: .model)
        try container.encodeIfPresent(activity, forKey: .activity)
        try container.encode(followUps, forKey: .followUps)
    }
}

private struct CoachThread: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var messages: [CoachChatMessage]
    let createdAt: Date
    var updatedAt: Date
}

private struct CoachModel: Identifiable {
    let id: String
    let name: String

    static let fallbackOptions = [
        CoachModel(id: "openai/gpt-6-luna", name: "GPT-6 Luna"),
        CoachModel(id: "anthropic/claude-haiku-5.5", name: "Claude Haiku 5.5"),
        CoachModel(id: "meta/muse-spark-1.3-contributor", name: "Muse Spark 1.3 Contributor"),
        CoachModel(id: "openai/gpt-5.4-nano", name: "GPT-5.4 Nano"),
        CoachModel(id: "openai/gpt-5-nano", name: "GPT-5 Nano"),
        CoachModel(id: "openai/gpt-oss-120b:nitro", name: "GPT-OSS 120B Nitro"),
        CoachModel(id: "upstage/solar-mini4", name: "Solar Mini 4"),
        CoachModel(id: "google/gemini-3.5-flash-lite", name: "Gemini 3.5 Flash Lite"),
        CoachModel(id: "deepseek/deepseek-v3.2", name: "DeepSeek V3.2"),
        CoachModel(id: "qwen/qwen3-30b-a3b", name: "Qwen3 30B A3B"),
        CoachModel(id: "openrouter/free", name: "OpenRouter Free")
    ]

    static func displayName(for rawID: String?, in options: [CoachModel] = fallbackOptions) -> String? {
        guard let rawID, !rawID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = options.first(where: { $0.id.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return exact.name
        }
        let lastSegment = trimmed.components(separatedBy: "/").last ?? trimmed
        if let match = options.first(where: {
            let optLast = $0.id.components(separatedBy: "/").last ?? $0.id
            return optLast.caseInsensitiveCompare(lastSegment) == .orderedSame
        }) {
            return match.name
        }
        let isFree = lastSegment.contains(":free")
        let cleaned = lastSegment.replacingOccurrences(of: ":free", with: "")
        let components = cleaned.split(separator: "-").map { part -> String in
            let str = String(part)
            if str.first?.isNumber == true { return str }
            return str.prefix(1).uppercased() + str.dropFirst()
        }
        let result = components.joined(separator: " ")
        return isFree ? "\(result) (Free)" : result
    }
}

@MainActor
private final class CoachChatViewModel: ObservableObject {
    static let uiDemoPrompt = "Show me a complete SGym UI demo using my current data. Include one body map for a recent exercise, one progress chart, one exercise list, one session overview, one planned workout, and one weekly targets card. Call the required SGym tools first and use only the returned data."
    static let shortUIDemoPrompt = "Show me a full SGym UI demo"
    static let hardCodedDemoResponse = """
    Here is a sample SGym dashboard response with every inline component:

    :::sgym-ui session-overview
    {"sessionId":"demo_session","title":"Chest & Triceps","date":"Yesterday, 5:45 PM","duration":"48m","totalSets":7,"exercises":[{"name":"Flat Bench Press (Barbell)","exerciseType":"barbell","icon":"ExerciseIcons/benchpress","sets":5,"details":"4@135lb, 3@185lb, 1@245lb, 1@270lb, 5@235lb"},{"name":"Tricep Overhead Extensions (Cable)","exerciseType":"cable","icon":"ExerciseIcons/tricepoverheadextension","sets":2,"details":"10@70lb, 8@100lb"}]}
    :::
    This press emphasizes the upper chest, with the triceps assisting the movement. Keep the movement controlled and stop if you feel sharp pain.
    :::sgym-ui body-map
    {"muscles":[{"name":"Upper Chest","activation":100},{"name":"Triceps","activation":70}]}
    :::
    :::sgym-ui progress-chart
    {"title":"Demo bench press progress","metric":"Estimated 1RM","unit":"lb","points":[{"label":"Week 1","value":145},{"label":"Week 2","value":155},{"label":"Week 3","value":165}]}
    :::
    :::sgym-ui exercise-list
    {"title":"Top Upper Chest exercises","muscle":"Upper Chest","items":[{"id":"demo_incline_db","name":"Incline Dumbbell Press","exerciseType":"strength","icon":"ExerciseIcons/benchpress","activationPercent":85,"usageInfo":"3 days ago · Best: 8@80lb"},{"id":"demo_incline_bb","name":"Incline Barbell Bench Press","exerciseType":"strength","icon":"ExerciseIcons/benchpress","activationPercent":80,"usageInfo":"2 weeks ago · Best: 5@185lb"},{"id":"demo_cable_fly","name":"Low-to-High Cable Fly","exerciseType":"strength","icon":"ExerciseIcons/cable","activationPercent":75,"usageInfo":"Nov 8, 2025 · Best: 12@30lb"}]}
    :::
    :::sgym-ui weekly-targets
    {"title":"Demo weekly targets","items":[{"name":"Chest","currentSets":10,"targetSets":12},{"name":"Back","currentSets":8,"targetSets":10},{"name":"Legs","currentSets":6,"targetSets":10}]}
    :::
    :::sgym-ui planned-workout
    {"id":"demo_planned_workout","title":"Demo Upper Body Strength Plan","plannedBy":"SGym Coach","userQuestion":"Build strength while keeping each set controlled.","scheduledFor":"Next workout","comments":"Increase weight only when all reps feel strong and controlled.","exercises":[{"exerciseName":"Flat Bench Press","notes":"Rest 2–3 minutes between sets.","sets":[{"reps":8,"weightLb":135},{"reps":6,"weightLb":155},{"reps":5,"weightLb":165}]},{"exerciseName":"Lat Pulldown","notes":"Keep the torso steady.","sets":[{"reps":10,"weightLb":100},{"reps":8,"weightLb":110}]},{"exerciseName":"Dumbbell Shoulder Press","sets":[{"reps":10,"weightLb":30},{"reps":8,"weightLb":35}]}]}
    :::
    """

    @Published var messages: [CoachChatMessage] = []
    @Published private(set) var threads: [CoachThread] = []
    @Published private(set) var selectedThreadID: UUID
    @Published var draft = ""
    @Published var isSending = false
    @Published var errorMessage: String?
    @Published var selectedModelID = CoachModel.fallbackOptions[0].id
    @Published var availableModels = CoachModel.fallbackOptions

    private let userID: String
    private let sessionContext: String?

    init(userID: String, sessionContext: String? = nil) {
        self.userID = userID
        self.sessionContext = sessionContext
        var resolvedModelID = CoachModel.fallbackOptions[0].id
        if let savedModelID = UserDefaults.standard.string(forKey: Self.modelKey(for: userID)),
           !savedModelID.isEmpty {
            resolvedModelID = savedModelID
        }
        selectedModelID = resolvedModelID
        let initialThreads: [CoachThread]
        if let data = UserDefaults.standard.data(forKey: Self.threadsKey(for: userID)),
           let savedThreads = try? JSONDecoder().decode([CoachThread].self, from: data),
           !savedThreads.isEmpty {
            initialThreads = savedThreads
        } else if let data = UserDefaults.standard.data(forKey: Self.historyKey(for: userID)),
                  let savedMessages = try? JSONDecoder().decode([CoachChatMessage].self, from: data) {
            let migrated = CoachThread(
                id: UUID(),
                title: Self.title(for: savedMessages),
                messages: savedMessages,
                createdAt: Date(),
                updatedAt: Date()
            )
            initialThreads = [migrated]
        } else {
            initialThreads = [Self.newThread()]
        }
        let backfillModelID = resolvedModelID
        threads = initialThreads.map { thread in
            var thread = thread
            thread.messages = thread.messages.map { message in
                var message = message
                if message.role == .assistant && message.model == nil {
                    message.model = backfillModelID
                }
                return message
            }
            return thread
        }
        selectedThreadID = initialThreads[0].id
        messages = initialThreads[0].messages
        persistThreads()
    }

    var showError: Bool {
        get { errorMessage != nil }
        set {
            if !newValue { errorMessage = nil }
        }
    }

    var canRetry: Bool {
        !isSending && !messages.isEmpty && messages.last?.role == .user
    }

    private var responseTask: Task<Void, Never>?
    deinit {
        responseTask?.cancel()
    }

    func regenerateLastResponse(authToken: String?) async {
        guard !isSending, !messages.isEmpty else { return }
        errorMessage = nil
        if messages.last?.role == .assistant {
            messages.removeLast()
        }
        guard let lastUser = messages.last, lastUser.role == .user else { return }
        let text = lastUser.content
        messages.removeLast()
        draft = text
        await send(authToken: authToken)
    }

    func send(authToken: String?) async {
        if isSending {
            responseTask?.cancel()
            responseTask = nil
            isSending = false
            return
        }

        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return
        }
        let isDemo = text.caseInsensitiveCompare(Self.uiDemoPrompt) == .orderedSame
            || text.caseInsensitiveCompare(Self.shortUIDemoPrompt) == .orderedSame
        guard isDemo || authToken != nil else {
            errorMessage = "Sign in again to use SGym Coach."
            return
        }

        draft = ""
        errorMessage = nil
        let history = messages.map { CoachHistoryMessage(role: $0.role.rawValue, content: $0.content) }
        messages.append(CoachChatMessage(id: UUID(), role: .user, content: text))
        let assistantID = UUID()
        messages.append(CoachChatMessage(id: assistantID, role: .assistant, content: ""))
        updateCurrentThread(titleIfNeeded: text)
        isSending = true

        responseTask = Task {
            let startedAt = Date()
            do {
                if isDemo {
                    let demoTool = CoachActivityStep(
                        kind: .tool,
                        title: "Offline UI preview",
                        detail: "Simulated tool call; no request is sent.",
                        tool: "Demo training data"
                    )
                    updateActivity([demoTool], for: assistantID)
                    try await Task.sleep(for: .milliseconds(900))
                    var completedTool = demoTool
                    completedTool.status = .done
                    completedTool.milliseconds = 900
                    completedTool.result = "Sample training data for the offline UI demo."
                    updateActivity([completedTool], for: assistantID)
                    applyStreamActivity(["type": "response_start"], for: assistantID)
                    try await Task.sleep(for: .milliseconds(700))
                    var remainder = Self.hardCodedDemoResponse[...]
                    while !remainder.isEmpty {
                        try Task.checkCancellation()
                        let end = remainder.index(remainder.startIndex, offsetBy: min(48, remainder.count))
                        append(String(remainder[..<end]), to: assistantID)
                        remainder = remainder[end...]
                        try await Task.sleep(for: .milliseconds(30))
                    }
                    applyStreamActivity(["type": "response_done"], for: assistantID)
                    updateResponseDuration(Date().timeIntervalSince(startedAt), for: assistantID)
                    updateModel(selectedModelID, for: assistantID)
                    persistThreads()
                    isSending = false
                    responseTask = nil
                    return
                }

                guard let authToken else {
                    errorMessage = "Sign in again to use SGym Coach."
                    isSending = false
                    responseTask = nil
                    return
                }
                let requestModelID = selectedModelID
                let response = try await streamCoachResponse(
                    args: CoachRequest(
                        message: text,
                        model: requestModelID,
                        history: history,
                        conversationId: selectedThreadID.uuidString,
                        context: sessionContext,
                        useJev: false
                    ),
                    authToken: authToken,
                    assistantID: assistantID
                )
                updateTraces(response.traces ?? [], for: assistantID)
                updateResponseDuration(Date().timeIntervalSince(startedAt), for: assistantID)
                updateTokenUsage(response.usage, for: assistantID)
                updateModel(response.model ?? requestModelID, for: assistantID)
                updateFollowUps(response.followUps ?? [], for: assistantID)
                persistThreads()
            } catch {
                let nsError = error as NSError
                coachStreamLog("Request failed domain=\(nsError.domain) code=\(nsError.code) type=\(String(describing: type(of: error)))")
                if !Self.isCancellation(error) {
                    // A partial assistant message makes canRetry false and
                    // leaves truncated output looking like a complete answer.
                    messages.removeAll { $0.id == assistantID }
                }
                persistThreads()
                if Self.isCancellation(error) {
                    errorMessage = "cancelled"
                } else {
                    errorMessage = error.localizedDescription
                }
            }
            isSending = false
            responseTask = nil
        }
        await responseTask?.value
    }

    private func streamCoachResponse(
        args: CoachRequest,
        authToken: String,
        assistantID: UUID
    ) async throws -> CoachStreamCompletion {
        guard var components = URLComponents(url: ConvexConfiguration.deploymentURL, resolvingAgainstBaseURL: false),
              let host = components.host else {
            throw URLError(.badURL)
        }
        components.host = host.replacingOccurrences(of: ".convex.cloud", with: ".convex.site")
        components.path = "/coach/stream"
        guard let endpoint = components.url else { throw URLError(.badURL) }
        coachStreamLog("Opening stream host=\(endpoint.host ?? "unknown") model=\(args.model) historyMessages=\(args.history.count) jev=\(args.useJev)")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(args)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        coachStreamLog("HTTP status=\(http.statusCode) contentType=\(http.value(forHTTPHeaderField: "Content-Type") ?? "missing")")
        guard (200..<300).contains(http.statusCode) else {
            var body = ""
            for try await line in bytes.lines { body += line }
            let message = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: String])?["error"]
            coachStreamLog("HTTP error status=\(http.statusCode) bodyBytes=\(body.utf8.count) serverMessagePresent=\(message != nil)")
            throw NSError(domain: "CoachStream", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: message ?? "Coach request failed (\(http.statusCode))."])
        }

        var parser = CoachEventStreamParser()
        var completion: CoachStreamCompletion?
        var eventCounts: [String: Int] = [:]
        for try await byte in bytes {
            try Task.checkCancellation()
            guard let event = parser.append(byte) else { continue }
            eventCounts[event.name, default: 0] += 1
            logCoachStreamEvent(event.name, payloadBytes: event.data.utf8.count, count: eventCounts[event.name] ?? 1)
            completion = try consumeCoachStreamEvent(event.name, data: event.data, assistantID: assistantID) ?? completion
            if event.name == "done" { break }
        }
        if completion == nil, let event = parser.finish() {
            eventCounts[event.name, default: 0] += 1
            logCoachStreamEvent(event.name, payloadBytes: event.data.utf8.count, count: eventCounts[event.name] ?? 1)
            completion = try consumeCoachStreamEvent(event.name, data: event.data, assistantID: assistantID) ?? completion
        }
        guard let completion else {
            coachStreamLog("Stream ended without done event. Event counts=\(eventCounts)")
            throw NSError(domain: "CoachStream", code: -1, userInfo: [NSLocalizedDescriptionKey: "The coach stream ended before the response was complete."])
        }
        coachStreamLog("Stream completed traces=\(completion.traces?.count ?? 0) followUps=\(completion.followUps?.count ?? 0) hasUsage=\(completion.usage != nil) responseModel=\(completion.model ?? "missing")")
        return completion
    }

    private func logCoachStreamEvent(_ event: String, payloadBytes: Int, count: Int) {
        if event == "chunk" {
            if count == 1 || count.isMultiple(of: 25) {
                coachStreamLog("Received text delta count=\(count) latestPayloadBytes=\(payloadBytes)")
            }
        } else {
            coachStreamLog("Received event=\(event) payloadBytes=\(payloadBytes)")
        }
    }

    private func consumeCoachStreamEvent(_ event: String, data: String, assistantID: UUID) throws -> CoachStreamCompletion? {
        let eventData = Data(data.utf8)
        let json: [String: Any]
        do {
            guard let object = try JSONSerialization.jsonObject(with: eventData) as? [String: Any] else { return nil }
            json = object
        } catch {
            throw NSError(
                domain: "CoachStream",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: "The coach sent an unreadable \(event) update (\(eventData.count) bytes)."]
            )
        }
        switch event {
        case "chunk":
            if let content = json["content"] as? String, !content.isEmpty { append(content, to: assistantID) }
        case "activity":
            coachStreamLog("Activity update type=\(json["type"] as? String ?? "unknown") tool=\(json["tool"] as? String ?? "none")")
            applyStreamActivity(json, for: assistantID)
        case "done":
            let traces = (json["traces"] as? [[String: Any]])?.compactMap { trace -> CoachToolTrace? in
                guard let tool = trace["tool"] as? String,
                      let query = trace["query"] as? String,
                      let returned = trace["returned"] as? String else { return nil }
                return CoachToolTrace(tool: tool, query: query, returned: returned)
            } ?? []
            let usageObject = json["usage"] as? [String: Any]
            let usage: CoachTokenUsage? = {
                guard let input = usageObject?["input"] as? NSNumber,
                      let output = usageObject?["output"] as? NSNumber else { return nil }
                return CoachTokenUsage(input: input.intValue, output: output.intValue)
            }()
            coachStreamLog("Decoded completion traces=\(traces.count) followUps=\((json["followUps"] as? [String])?.count ?? 0) hasUsage=\(usage != nil)")
            return CoachStreamCompletion(
                traces: traces,
                usage: usage,
                model: json["model"] as? String,
                followUps: json["followUps"] as? [String] ?? []
            )
        case "error":
            let message = json["message"] as? String ?? "The coach could not respond right now."
            throw NSError(domain: "CoachStream", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
        default:
            break
        }
        return nil
    }

    private func append(_ chunk: String, to id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].content += chunk
    }

    private func updateTraces(_ traces: [CoachToolTrace], for id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].traces = traces
    }

    private func updateResponseDuration(_ duration: TimeInterval, for id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].responseDuration = max(0, duration)
    }

    private func updateTokenUsage(_ usage: CoachTokenUsage?, for id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].tokenUsage = usage
    }

    private func updateModel(_ model: String?, for id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].model = model
    }

    private func updateFollowUps(_ followUps: [String], for id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].followUps = followUps
    }

    private func updateActivity(_ steps: [CoachActivityStep], for id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].activity = steps
    }

    private func applyStreamActivity(_ event: [String: Any], for id: UUID) {
        guard let type = event["type"] as? String,
              let messageIndex = messages.firstIndex(where: { $0.id == id }) else { return }
        var steps = messages[messageIndex].activity ?? []
        switch type {
        case "jev_start":
            steps.append(CoachActivityStep(kind: .jev, title: "Picking an appropriate tool call", startedAt: Date()))
        case "jev_done":
            if let index = steps.lastIndex(where: { $0.kind == .jev && $0.status == .running }) {
                let tool = event["tool"] as? String
                let unavailable = event["unavailable"] as? Bool == true
                steps[index].status = unavailable ? .error : .done
                steps[index].tool = tool
                steps[index].title = tool.map { "Jev returned \(displayToolName($0)) tool call" }
                    ?? (unavailable ? "Jev unavailable" : "Jev did not select a tool")
                steps[index].detail = tool == nil && !unavailable ? "Continuing with Coach tool selection" : nil
                steps[index].milliseconds = event["ms"] as? Int
            }
        case "tool_selected":
            let tool = event["tool"] as? String ?? "training data"
            steps.append(CoachActivityStep(
                kind: .tool,
                title: "Coach selected \(displayToolName(tool))",
                detail: "Selected by Coach · Preparing arguments",
                args: event["args"] as? String,
                tool: tool,
                startedAt: Date(),
                selectionPending: true
            ))
        case "tool_arguments":
            let tool = event["tool"] as? String ?? "training data"
            if let index = steps.lastIndex(where: { $0.kind == .tool && $0.tool == tool && $0.status == .running && $0.selectionPending == true }) {
                steps[index].args = event["args"] as? String
            }
        case "tool_start":
            let tool = event["tool"] as? String ?? "Training data"
            let selectedBy = event["selectedBy"] as? String ?? "coach"
            let args = event["args"].flatMap { value -> String? in
                guard JSONSerialization.isValidJSONObject(value),
                      let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
                      let text = String(data: data, encoding: .utf8) else { return nil }
                return text
            }
            let detail = "Selected by \(selectedBy == "jev" ? "Jev" : "Coach")"
            if let index = steps.lastIndex(where: { $0.kind == .tool && $0.tool == tool && $0.status == .running && $0.selectionPending == true }) {
                steps[index].selectionPending = false
                steps[index].title = "Running \(displayToolName(tool))"
                steps[index].detail = detail
                steps[index].args = args
                steps[index].startedAt = Date()
            } else {
                steps.append(CoachActivityStep(kind: .tool, title: "Running \(displayToolName(tool))", detail: detail, args: args, tool: tool, startedAt: Date()))
            }
        case "tool_done":
            let tool = event["tool"] as? String ?? "Training data"
            if let index = steps.lastIndex(where: { $0.kind == .tool && $0.tool == tool && $0.status == .running }) {
                let error = event["error"] as? String
                steps[index].status = error == nil ? .done : .error
                steps[index].title = error == nil ? "\(displayToolName(tool)) received" : "\(displayToolName(tool)) failed"
                steps[index].detail = error
                steps[index].milliseconds = event["ms"] as? Int
                steps[index].result = event["result"] as? String
                steps[index].resultBytes = event["resultBytes"] as? Int
            }
        case "response_start":
            steps.append(CoachActivityStep(kind: .response, title: "Writing response"))
        case "response_done":
            if let index = steps.lastIndex(where: { $0.kind == .response && $0.status == .running }) {
                steps[index].status = .done
            }
        case "failed":
            let message = event["message"] as? String ?? "The coach could not respond right now."
            if let index = steps.lastIndex(where: { $0.status == .running }) {
                steps[index].status = .error
                steps[index].title = "Request failed"
                steps[index].detail = message
            } else {
                steps.append(CoachActivityStep(kind: .response, title: "Request failed", detail: message, status: .error))
            }
        default:
            break
        }
        updateActivity(steps, for: id)
    }

    private func displayToolName(_ tool: String) -> String {
        let name = tool.replacingOccurrences(of: "sgym_", with: "").replacingOccurrences(of: "_", with: " ")
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return true }
        if error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "cancelled" { return true }
        return false
    }

    func startNewThread() {
        responseTask?.cancel()
        responseTask = nil
        errorMessage = nil
        updateCurrentThread()
        let thread = Self.newThread()
        threads.insert(thread, at: 0)
        selectedThreadID = thread.id
        messages = []
        isSending = false
        persistThreads()
    }

    func selectThread(_ id: UUID) {
        guard id != selectedThreadID,
              let thread = threads.first(where: { $0.id == id }) else { return }
        responseTask?.cancel()
        responseTask = nil
        errorMessage = nil
        updateCurrentThread()
        selectedThreadID = id
        messages = thread.messages
        isSending = false
        persistThreads()
    }

    func deleteThreads(at offsets: IndexSet) {
        let deletedIDs = offsets.map { threads[$0].id }
        threads.remove(atOffsets: offsets)
        if threads.isEmpty {
            threads = [Self.newThread()]
        }
        if deletedIDs.contains(selectedThreadID) {
            selectedThreadID = threads[0].id
            messages = threads[0].messages
        }
        persistThreads()
    }

    func clearCurrentThread() {
        responseTask?.cancel()
        responseTask = nil
        errorMessage = nil
        messages = []
        isSending = false
        if let index = threads.firstIndex(where: { $0.id == selectedThreadID }) {
            threads[index].messages = []
            threads[index].title = "New chat"
            threads[index].updatedAt = Date()
        }
        persistThreads()
    }

    private func updateCurrentThread(titleIfNeeded: String? = nil) {
        guard let index = threads.firstIndex(where: { $0.id == selectedThreadID }) else { return }
        threads[index].messages = messages
        if let titleIfNeeded, threads[index].title == "New chat" {
            threads[index].title = Self.title(for: titleIfNeeded)
        }
        threads[index].updatedAt = Date()
    }

    private func persistThreads() {
        updateCurrentThread()
        guard let data = try? JSONEncoder().encode(threads) else { return }
        UserDefaults.standard.set(data, forKey: Self.threadsKey(for: userID))
    }

    func rememberSelectedModel(_ modelID: String) {
        guard availableModels.contains(where: { $0.id == modelID }) else { return }
        UserDefaults.standard.set(modelID, forKey: Self.modelKey(for: userID))
    }

    func loadAllowedModels() async {
        do {
            let loaded = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)
                .query(path: "coachModels:listAllowed", as: [RemoteCoachModel].self)
            let models = loaded.map { CoachModel(id: $0.id, name: $0.label) }
            guard !models.isEmpty else { return }
            availableModels = models
            if models.contains(where: { $0.id == selectedModelID }) { return }
            selectedModelID = models[0].id
        } catch {
            // Keep the bundled fallback list if the remote catalog is unavailable.
        }
    }

    func loadLatestPlannedWorkout(
        authToken: String?,
        refreshAuthToken: @escaping () async -> String?
    ) async {
        let targetThreadID = selectedThreadID
        var resolvedToken = authToken
        if resolvedToken == nil { resolvedToken = await refreshAuthToken() }
        guard let token = resolvedToken else { return }
        do {
            let plan = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)
                .query(
                    path: "plannedWorkouts:latestForChat",
                    args: ConvexEmptyArgs(),
                    authToken: token,
                    as: CoachPlannedWorkoutBlock?.self
                )
            guard let plan,
                  selectedThreadID == targetThreadID,
                  !messages.contains(where: { $0.content.contains("\"id\":\"\(plan.id)\"") }) else { return }
            appendPlannedWorkout(plan)
        } catch {
            // The coach remains usable when a saved plan cannot be fetched.
        }
    }

    func openLinkedPlannedWorkout(
        id: String,
        authToken: String?,
        refreshAuthToken: @escaping () async -> String?
    ) async {
        var resolvedToken = authToken
        if resolvedToken == nil { resolvedToken = await refreshAuthToken() }
        guard let token = resolvedToken else { return }
        do {
            guard let plan = try await ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)
                .queryOptional(
                    path: "plannedWorkouts:getForLink",
                    args: ConvexPlannedWorkoutIdArgs(plannedWorkoutId: id),
                    authToken: token,
                    as: CoachPlannedWorkoutBlock.self
                ) else { return }
            startNewThread()
            appendPlannedWorkout(plan)
        } catch {
            // Keep the chat available if a linked plan is missing or inaccessible.
        }
    }

    private func appendPlannedWorkout(_ plan: CoachPlannedWorkoutBlock) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(plan),
              let json = String(data: data, encoding: .utf8) else { return }
        let userQuestion = plan.userQuestion?.trimmingCharacters(in: .whitespacesAndNewlines)
        let question = userQuestion.flatMap { $0.isEmpty ? nil : $0 } ?? "Plan a workout"
        messages.append(CoachChatMessage(id: UUID(), role: .user, content: question))
        messages.append(CoachChatMessage(
            id: UUID(),
            role: .assistant,
            content: ":::sgym-ui workout-plan\n\(json)\n:::"
        ))
        updateCurrentThread(titleIfNeeded: question)
        persistThreads()
    }

    private static func newThread() -> CoachThread {
        CoachThread(id: UUID(), title: "New chat", messages: [], createdAt: Date(), updatedAt: Date())
    }

    private static func title(for messages: [CoachChatMessage]) -> String {
        title(for: messages.first(where: { $0.role == .user })?.content ?? "New chat")
    }

    private static func title(for message: String) -> String {
        let normalized = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(normalized.prefix(42)) + (normalized.count > 42 ? "…" : "")
    }

    private static func threadsKey(for userID: String) -> String {
        "SashasGym.coachThreads.\(userID)"
    }

    private static func modelKey(for userID: String) -> String {
        "SashasGym.coachModel.\(userID)"
    }

    private static func historyKey(for userID: String) -> String {
        "SashasGym.coachHistory.\(userID)"
    }


}

private struct RemoteCoachModel: Decodable {
    let id: String
    let label: String
}

private struct CoachHistoryMessage: Codable {
    let role: String
    let content: String
}

private struct CoachRequest: Encodable {
    let message: String
    let model: String
    let history: [CoachHistoryMessage]
    let conversationId: String
    let context: String?
    let useJev: Bool

    private enum CodingKeys: String, CodingKey {
        case message, model, history, conversationId, context, useJev, timeZone
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(message, forKey: .message)
        try container.encode(model, forKey: .model)
        try container.encode(history, forKey: .history)
        try container.encode(conversationId, forKey: .conversationId)
        try container.encodeIfPresent(context, forKey: .context)
        try container.encode(useJev, forKey: .useJev)
        let localTimeZone = TimeZone.autoupdatingCurrent.identifier
        try container.encode(localTimeZone.isEmpty ? "America/New_York" : localTimeZone, forKey: .timeZone)
    }
}

private struct CoachResponse: Codable {
    let content: String
    let traces: [CoachToolTrace]
    let usage: CoachTokenUsage?
    let model: String?
    let followUps: [String]

    init(content: String, traces: [CoachToolTrace], usage: CoachTokenUsage?, model: String?, followUps: [String]) {
        self.content = content
        self.traces = traces
        self.usage = usage
        self.model = model
        self.followUps = followUps
    }

    private enum CodingKeys: String, CodingKey {
        case content, traces, usage, model, followUps
    }

    init(content: String, traces: [CoachToolTrace], usage: CoachTokenUsage?, model: String?) {
        self.content = content
        self.traces = traces
        self.usage = usage
        self.model = model
        self.followUps = []
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        content = try container.decode(String.self, forKey: .content)
        traces = try container.decodeIfPresent([CoachToolTrace].self, forKey: .traces) ?? []
        usage = try container.decodeIfPresent(CoachTokenUsage.self, forKey: .usage)
        model = try container.decodeIfPresent(String.self, forKey: .model)
        followUps = try container.decodeIfPresent([String].self, forKey: .followUps) ?? []
    }
}

private struct CoachStreamCompletion: Decodable {
    let traces: [CoachToolTrace]?
    let usage: CoachTokenUsage?
    let model: String?
    let followUps: [String]?
}
