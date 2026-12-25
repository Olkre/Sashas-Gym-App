import PhotosUI
import SwiftUI
import UIKit

private enum PreviousSessionActionConfirmation: String, Identifiable {
    case restart

    var id: String {
        rawValue
    }
}

private struct SessionImageUploadResponse: Decodable {
    let storageId: String
}

private struct SaveSessionImageArgs: Encodable {
    let sessionId: String
    let storageId: String
}

private enum PreviousSessionPhotoError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case let .message(text):
            return text
        }
    }
}

struct PreviousSessionCurrentView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @StateObject private var sessionStore: WorkoutSessionStore
    @Namespace private var namespace
    @State private var pendingConfirmation: PreviousSessionActionConfirmation?
    @State private var isDeleteConfirmationPresented = false
    @State private var isPerformingAction = false
    @State private var actionError: String?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isPhotoPickerPresented = false
    @State private var isUploadingPhoto = false
    @State private var displayedImageURL: String?

    private let session: RecentSession
    private let cards: [AppCardItem]
    private let authToken: String?
    private let refreshAuthToken: (() async -> String?)?
    private let restartSession: (RecentSession) async -> Void
    private let editSession: (RecentSession) async throws -> Void
    private let deleteSession: (RecentSession) async throws -> Void
    private let onSessionImageUpdated: ((RecentSession) -> Void)?
    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    init(
        session: RecentSession,
        authToken: String? = nil,
        refreshAuthToken: (() async -> String?)? = nil,
        restartSession: @escaping (RecentSession) async -> Void,
        editSession: @escaping (RecentSession) async throws -> Void,
        deleteSession: @escaping (RecentSession) async throws -> Void,
        onSessionImageUpdated: ((RecentSession) -> Void)? = nil
    ) {
        let cards = session.currentSessionCards
        self.session = session
        self.cards = cards
        self.authToken = authToken
        self.refreshAuthToken = refreshAuthToken
        self.restartSession = restartSession
        self.editSession = editSession
        self.deleteSession = deleteSession
        self.onSessionImageUpdated = onSessionImageUpdated
        _sessionStore = StateObject(wrappedValue: WorkoutSessionStore(cards: cards))
        _displayedImageURL = State(initialValue: session.imageUrl)
    }

    var body: some View {
        CurrentSessionView(
            sessionStore: sessionStore,
            namespace: namespace,
            cards: cards,
            showsDismissButton: true,
            showsFinishButton: false,
            allowsAddingExercises: false,
            isSessionActive: false,
            title: session.titleText,
            headerDetails: sessionHeaderDetails,
            sessionMuscleUsage: resolvedMuscleUsage,
            contentBottomPadding: verticalSizeClass == .compact ? 82 : 124,
            trailingToolbarActions: toolbarActions,
            showsHeaderOverviewCard: true,
            usesLandscapeColumns: verticalSizeClass == .compact,
            sessionImageURL: displayedImageURL,
            isUploadingSessionImage: isUploadingPhoto,
            onAddSessionPhoto: {
                isPhotoPickerPresented = true
            },
            onRemoveSessionPhoto: displayedImageURL == nil
                ? nil
                : {
                    Task {
                        do {
                            try await removePhoto()
                        } catch {
                            actionError = error.localizedDescription
                        }
                    }
                }
        )
        .safeAreaInset(edge: .bottom) {
            restartBar
        }
        .photosPicker(
            isPresented: $isPhotoPickerPresented,
            selection: $selectedPhoto,
            matching: .images,
            photoLibrary: .shared()
        )
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await uploadPhoto(item) }
        }
        .confirmationDialog(
            confirmationTitle,
            isPresented: confirmationBinding,
            titleVisibility: .visible
        ) {
            switch pendingConfirmation {
            case .restart:
                Button("Restart Session") {
                    runAction {
                        await restartSession(session)
                    }
                }
            case nil:
                EmptyView()
            }

            Button("Cancel", role: .cancel) {
                pendingConfirmation = nil
            }
        } message: {
            if let pendingConfirmation {
                Text(confirmationMessage(for: pendingConfirmation))
            }
        }
        .alert("Delete this session?", isPresented: $isDeleteConfirmationPresented) {
            Button("Delete Session", role: .destructive) {
                runAction {
                    try await deleteSession(session)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes the workout from your history.")
        }
        .alert("Couldn’t Complete Action", isPresented: actionErrorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionError ?? "Something went wrong.")
        }
    }

    private var sessionHeaderDetails: [SessionHeaderDetail] {
        let startedAt = session.startedAtDate
        let endedAt = session.endedAtDate ?? startedAt.addingTimeInterval(session.duration ?? 0)

        return [
            SessionHeaderDetail(
                label: "Date",
                value: Self.dayFormatter.string(from: startedAt),
                secondaryValue: Self.relativeDateFormatter.localizedString(for: startedAt, relativeTo: .now),
                systemImage: "calendar"
            ),
            SessionHeaderDetail(
                label: "Time",
                value: durationText,
                secondaryValue: "\(Self.timeFormatter.string(from: startedAt)) to \(Self.timeFormatter.string(from: endedAt))",
                systemImage: "clock"
            )
        ]
    }

    private var resolvedMuscleUsage: [MuscleUsageSummaryItem]? {
        if let muscleUsageSummary = session.muscleUsageSummary {
            return muscleUsageSummary
        }

        let fallback = session.fallbackMuscleUsageSummary
        return fallback.isEmpty ? nil : fallback
    }

    private var durationText: String {
        guard let duration = session.duration else {
            return "0 min"
        }

        let totalMinutes = max(Int(duration / 60), 0)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 && minutes > 0 {
            return "\(hours) hr \(minutes) min"
        }

        if hours > 0 {
            return "\(hours) hr"
        }

        return "\(minutes) min"
    }

    private var toolbarActions: [SessionToolbarAction] {
        [
            SessionToolbarAction(
                systemImage: "camera",
                accessibilityLabel: "Attach session photo",
                role: nil,
                isDisabled: isPerformingAction || isUploadingPhoto
            ) {
                isPhotoPickerPresented = true
            },
            SessionToolbarAction(
                systemImage: "pencil",
                accessibilityLabel: "Edit session",
                role: nil,
                isDisabled: isPerformingAction,
                menuItems: [
                    SessionToolbarMenuItem(
                        title: "Confirm Edit",
                        systemImage: "pencil",
                        role: nil
                    ) {
                        runAction {
                            try await editSession(session)
                        }
                    },
                    SessionToolbarMenuItem(
                        title: "Cancel",
                        systemImage: "xmark",
                        role: nil
                    ) {}
                ]
            ) {},
            SessionToolbarAction(
                systemImage: "trash",
                accessibilityLabel: "Delete session",
                role: nil,
                isDisabled: isPerformingAction,
                menuItems: [
                    SessionToolbarMenuItem(
                        title: "Delete Session",
                        systemImage: "trash",
                        role: .destructive
                    ) {
                        isDeleteConfirmationPresented = true
                    }
                ]
            ) {}
        ]
    }

    private var restartBar: some View {
        Group {
            if verticalSizeClass == .compact {
                GeometryReader { proxy in
                    let leftColumnWidth = max(0, (proxy.size.width - 24) / 2)
                    HStack(spacing: 24) {
                        Color.clear.frame(width: leftColumnWidth)
                        restartButton.frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 20)
                }
                .frame(height: 62)
            } else {
                restartButton
                    .padding(.horizontal, 20)
            }
        }
        .padding(.top, verticalSizeClass == .compact ? 4 : 10)
        .padding(.bottom, verticalSizeClass == .compact ? 6 : 12)
    }

    private var restartButton: some View {
        VStack(spacing: 0) {
            Button {
                pendingConfirmation = .restart
            } label: {
                Label("Restart", systemImage: "arrow.clockwise")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            .buttonStyle(.glass)
            .clipShape(Capsule())
            .disabled(isPerformingAction)
            .opacity(isPerformingAction ? 0.55 : 1)
        }
    }

    private func runAction(_ operation: @escaping () async throws -> Void) {
        isPerformingAction = true
        Task {
            do {
                try await operation()
                await MainActor.run {
                    isPerformingAction = false
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isPerformingAction = false
                    actionError = error.localizedDescription
                }
            }
        }
    }

    private var confirmationTitle: String {
        switch pendingConfirmation {
        case .restart:
            return "Restart this session?"
        case nil:
            return ""
        }
    }

    private func confirmationMessage(for action: PreviousSessionActionConfirmation) -> String {
        switch action {
        case .restart:
            return "This starts a new active workout using the same exercises."
        }
    }

    private var actionErrorBinding: Binding<Bool> {
        Binding(
            get: { actionError != nil },
            set: { isPresented in
                if !isPresented {
                    actionError = nil
                }
            }
        )
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(
            get: { pendingConfirmation != nil },
            set: { isPresented in
                if !isPresented {
                    pendingConfirmation = nil
                }
            }
        )
    }

    private func uploadPhoto(_ item: PhotosPickerItem) async {
        defer { selectedPhoto = nil }
        guard let token = await currentAuthToken() else {
            actionError = "Sign in again to attach a photo."
            return
        }

        isUploadingPhoto = true
        defer { isUploadingPhoto = false }

        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let jpegData = SessionImageCompressor.jpegData(from: data) else {
                throw PreviousSessionPhotoError.message("The selected photo could not be compressed.")
            }

            let uploadURL = try await client.mutation(
                path: "sessions:generateSessionImageUploadUrl",
                args: ConvexSessionIdArgs(sessionId: session.id),
                authToken: token,
                as: String.self
            )
            let storageID = try await upload(data: jpegData, to: uploadURL)
            let imageURL = try await client.mutation(
                path: "sessions:saveSessionImage",
                args: SaveSessionImageArgs(sessionId: session.id, storageId: storageID),
                authToken: token,
                as: String.self
            )
            displayedImageURL = imageURL
            onSessionImageUpdated?(session.withImageUrl(imageURL))
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func removePhoto() async throws {
        guard let token = await currentAuthToken() else {
            throw PreviousSessionPhotoError.message("Sign in again to remove this photo.")
        }

        isUploadingPhoto = true
        defer { isUploadingPhoto = false }

        try await client.mutation(
            path: "sessions:removeSessionImage",
            args: ConvexSessionIdArgs(sessionId: session.id),
            authToken: token
        )
        displayedImageURL = nil
        onSessionImageUpdated?(session.withImageUrl(nil))
    }

    private func upload(data: Data, to urlString: String) async throws -> String {
        guard let url = URL(string: urlString) else {
            throw PreviousSessionPhotoError.message("Invalid upload URL.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (responseData, response) = try await URLSession.shared.upload(for: request, from: data)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw PreviousSessionPhotoError.message("Photo upload failed.")
        }
        return try JSONDecoder().decode(SessionImageUploadResponse.self, from: responseData).storageId
    }

    private func currentAuthToken() async -> String? {
        if let refreshAuthToken, let refreshed = await refreshAuthToken() {
            return refreshed
        }
        return authToken
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMMM d"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    private static let relativeDateFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}
