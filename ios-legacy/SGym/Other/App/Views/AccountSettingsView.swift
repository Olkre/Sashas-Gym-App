import PhotosUI
import SwiftUI
import UIKit
import WidgetKit

struct AccountSettingsView: View {
    let user: AppUser
    let authToken: String?
    let refreshAuthToken: () async -> String?
    let refreshUser: () async -> Void
    let linkOAuth: (OAuthProvider) async -> Void
    let signOut: () -> Void
    let changeDataEnvironment: (DataEnvironment) -> Void
    let clearLocalSessionCache: () -> Void
    /// When true the view is shown inside the main tab bar and must not
    /// offer a Done button that would try to dismiss the tab.
    let isEmbeddedInTab: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var isNameFocused = false
    @AppStorage("SashasGym.weightUnit") private var weightUnit = "lb"
    @AppStorage("SashasGym.bodyMapGender") private var bodyMapGender = "male"
    @AppStorage("SashasGym.saveWorkoutsToHealth") private var saveWorkoutsToHealth = false
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    @State private var name: String
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isProfilePrivate: Bool
    @State private var isEditingName = false
    @State private var isSavingPrivacy = false
    @State private var isSavingName = false
    @State private var isUploadingPhoto = false
    @State private var isSavingGender = false
    @State private var programmaticBodyMapGender: String?
    @State private var savedBodyMapGender = "male"
    @State private var isDeletingAccount = false
    @State private var errorMessage: String?
    @State private var showDeleteConfirmation = false
    @State private var isRecordingHealthHistory = false
    @State private var isLoadingHealthHistoryCount = false
    @State private var healthHistorySessions: [RecentSession]?
    @State private var healthHistoryStatus: String?

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    init(user: AppUser, authToken: String?, refreshAuthToken: @escaping () async -> String?, refreshUser: @escaping () async -> Void, linkOAuth: @escaping (OAuthProvider) async -> Void, signOut: @escaping () -> Void, changeDataEnvironment: @escaping (DataEnvironment) -> Void, clearLocalSessionCache: @escaping () -> Void, isEmbeddedInTab: Bool = false) {
        self.user = user
        self.authToken = authToken
        self.refreshAuthToken = refreshAuthToken
        self.refreshUser = refreshUser
        self.linkOAuth = linkOAuth
        self.signOut = signOut
        self.changeDataEnvironment = changeDataEnvironment
        self.clearLocalSessionCache = clearLocalSessionCache
        self.isEmbeddedInTab = isEmbeddedInTab
        _isProfilePrivate = State(initialValue: user.isPrivate ?? false)
        _name = State(initialValue: user.displayName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 16) {
                            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                ZStack {
                                    UserAvatarView(imageURLString: user.image, initials: user.initials, size: 88)
                                    if isEditingName {
                                        Circle()
                                            .fill(.black.opacity(0.28))
                                        Image(systemName: "arrow.up.to.line")
                                            .font(.system(size: 20, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: 88, height: 88)
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .frame(width: 88, height: 88)
                            .disabled(isUploadingPhoto || isDeletingAccount)
                            .accessibilityLabel("Change profile photo")

                            VStack(alignment: .leading, spacing: 4) {
                                if isEditingName {
                                    AccountNameTextField(
                                        name: $name,
                                        isFocused: $isNameFocused,
                                        canSave: canSaveName && !isSavingName && !isDeletingAccount,
                                        isSaving: isSavingName,
                                        onCancel: {
                                            name = user.displayName
                                            isEditingName = false
                                        },
                                        onSave: { Task { await saveName() } }
                                    )
                                } else {
                                    HStack(spacing: 8) {
                                        Text(user.displayName)
                                            .font(.headline)
                                            .lineLimit(1)

                                        Spacer(minLength: 4)

                                        Button {
                                            name = user.displayName
                                            isEditingName = true
                                        } label: {
                                            Text("Edit")
                                                .font(.footnote.weight(.semibold))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .modifier(LiquidGlassPillButtonStyle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Edit display name")
                                    }
                                }

                                Text(user.email)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                if isUploadingPhoto {
                                    ProgressView("Uploading photo…")
                                        .font(.footnote)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Divider()

                        Toggle("Private profile", isOn: Binding(
                            get: { isProfilePrivate },
                            set: { value in Task { await savePrivacy(value) } }
                        ))
                        .padding(.top, 6)
                        .disabled(isSavingPrivacy || isDeletingAccount)
                        if isSavingPrivacy {
                            ProgressView("Saving privacy setting…")
                                .font(.footnote)
                        }

                        Text("Hides your workouts from community activity and rankings. Your name and photo stay visible.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 10)
                }

                Section("Preferences") {
                    Picker("Weight unit", selection: $weightUnit) {
                        Text("Pounds (lbs)").tag("lb")
                        Text("Kilograms (kg)").tag("kg")
                    }
                    .pickerStyle(.segmented)

                    ActivityColorPicker(hex: $higherActivityHex)
                        .onAppear {
                            if WeeklyBodyMapStorage.saveActivityColor(higherActivityHex) {
                                WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyBodyMapWidget")
                            }
                        }
                        .onChange(of: higherActivityHex) { _, hex in
                            if WeeklyBodyMapStorage.saveActivityColor(hex) {
                                WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyBodyMapWidget")
                            }
                        }

                    BodyMapGenderPreviewPicker(
                        selection: $bodyMapGender,
                        isDisabled: isDeletingAccount || isSavingGender
                    )
                    .padding(.bottom, 16)
                    .onChange(of: bodyMapGender) { previousGender, gender in
                        if programmaticBodyMapGender == gender {
                            programmaticBodyMapGender = nil
                            return
                        }
                        guard previousGender != gender else { return }
                        print("[AccountSettings] Body map changed from \(previousGender) to \(gender); saving immediately.")
                        Task { await saveGender(gender) }
                    }
                }

                Section {
                    Toggle("Save workouts to Apple Health", isOn: Binding(
                        get: { saveWorkoutsToHealth },
                        set: { setHealthWorkoutSavingEnabled($0) }
                    ))
                    .disabled(isDeletingAccount)

                    Button {
                        Task { await recordExistingWorkoutsInHealth() }
                    } label: {
                        HStack {
                            if let healthHistorySessions {
                                let count = HealthKitWorkoutStore.saveablePastWorkoutCount(healthHistorySessions)
                                Text("Save \(count) existing workout\(count == 1 ? "" : "s")")
                            } else {
                                Text("Save existing workouts")
                            }
                            Spacer()
                            if isRecordingHealthHistory || isLoadingHealthHistoryCount {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isRecordingHealthHistory || isLoadingHealthHistoryCount || isDeletingAccount)

                    if let healthHistoryStatus {
                        Text(healthHistoryStatus)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text("Newly completed workouts are saved when enabled. You can also save up to 100 recent completed workouts from your history. SGym checks only its own workouts for existing entries and updates them when saving. Apple Health controls read and write access.")
                }

                Section("Labs") {
                    NavigationLink {
                        ProgressiveBlurDemoPage()
                    } label: {
                        Label("Progressive Blur", systemImage: "photo.stack")
                    }
                    NavigationLink {
                        MusclePillTabsView()
                    } label: {
                        Label("Muscle Pills", systemImage: "pill.fill")
                    }
                    NavigationLink {
                        WeightRulerPage()
                    } label: {
                        Label("Weight & Reps", systemImage: "slider.horizontal.3")
                    }
                    NavigationLink {
                        TimerRulerDemoPage()
                    } label: {
                        Label("Timer Ruler", systemImage: "timer")
                    }
                }

                Section("Advanced") {
                    NavigationLink {
                        AdvancedSettingsView(
                            authToken: authToken,
                            refreshAuthToken: refreshAuthToken,
                            linkOAuth: linkOAuth,
                            clearLocalSessionCache: clearLocalSessionCache,
                            changeDataEnvironment: switchDataEnvironment
                        )
                    } label: {
                        Label("Advanced settings", systemImage: "gearshape.2")
                    }
                }

                Section {
                    Button("Sign out", role: .destructive) {
                        dismiss()
                        signOut()
                    }
                    .disabled(isDeletingAccount)
                }

                Section("Danger zone") {
                    Button("Delete account", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                    .disabled(isDeletingAccount)

                    Text("Permanently removes your account and related training data. This cannot be undone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Data & Privacy") {
                    Text("We store account details, profile image, and workout records to synchronize your account across sessions and devices. Profile and workout information may be visible where community features allow it. You can permanently delete this data above.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(accountPageBackground)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isEmbeddedInTab {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }
                    }
                }
            }
            .alert("Couldn’t update account", isPresented: errorAlertBinding) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "Please try again.")
            }
            .confirmationDialog(
                "Delete account?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete account", role: .destructive) {
                    Task { await deleteAccount() }
                }
            } message: {
                Text("This permanently deletes your account and related training data. This action cannot be undone.")
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task { await uploadPhoto(item) }
            }
            .onChange(of: isEditingName) { _, isEditing in
                isNameFocused = isEditing
            }
            // Convex is the source of truth so a profile edited on another
            // device is reflected before this settings screen is shown.
            .onAppear {
                syncBodyMapGender(from: user)
                isProfilePrivate = user.isPrivate ?? false
                Task { await loadHealthHistorySessionsIfNeeded() }
            }
            .onChange(of: user.isPrivate) { _, value in isProfilePrivate = value ?? false }
            .onChange(of: user.gender) { _, _ in
                // `refreshUser` below updates the value from Convex. Apply
                // that returned value rather than trusting the picker alone.
                syncBodyMapGender(from: user)
            }
            .overlay(alignment: .bottom) {
                Group {
                    if isSavingGender {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Saving body map…")
                                .font(.subheadline.weight(.medium))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(.regularMaterial, in: Capsule())
                        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityElement(children: .combine)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: isSavingGender)
            }
        }
    }

    private var canSaveName: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 80 && trimmed != user.displayName
    }

    private var accountPageBackground: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? .systemGroupedBackground
                : UIColor(red: 237 / 255, green: 237 / 255, blue: 235 / 255, alpha: 1)
        })
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private struct ProfilePrivacyArgs: Encodable { let isPrivate: Bool }

    private func savePrivacy(_ value: Bool) async {
        guard !isSavingPrivacy else { return }
        isSavingPrivacy = true
        defer { isSavingPrivacy = false }
        guard let token = await currentAuthToken() else { return showError("Sign in again to update your privacy.") }
        do {
            try await client.mutation(path: "users:setProfilePrivacy", args: ProfilePrivacyArgs(isPrivate: value), authToken: token)
            isProfilePrivate = value
            await refreshUser()
        } catch { showError(error.localizedDescription) }
    }

    private func saveName() async {
        guard let authToken = await currentAuthToken() else { return showError("Sign in again to update your name.") }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80 else { return showError("Display name must be between 1 and 80 characters.") }
        isSavingName = true
        defer { isSavingName = false }
        do {
            try await client.mutation(path: "users:updateDisplayName", args: UpdateDisplayNameArgs(name: trimmed), authToken: authToken)
            await refreshUser()
            isEditingName = false
        } catch { showError(error.localizedDescription) }
    }

    private func saveGender(_ gender: String) async {
        guard gender == "male" || gender == "female" else { return }
        guard let authToken = await currentAuthToken() else { return showError("Sign in again to update your body map.") }
        let previousGender = savedBodyMapGender
        isSavingGender = true
        print("[AccountSettings] Saving body map preference to Convex: \(gender).")
        defer { isSavingGender = false }
        do {
            try await client.mutation(path: "users:setProfileGender", args: ProfileGenderArgs(gender: gender), authToken: authToken)
            print("[AccountSettings] Convex saved body map preference: \(gender). Refreshing profile.")
            await refreshUser()
            savedBodyMapGender = gender
            WeeklyBodyMapStorage.saveBodyMapGender(gender)
            WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyBodyMapWidget")
            print("[AccountSettings] Profile refresh completed after saving body map preference.")
        } catch {
            // The local AppStorage value changes as soon as the picker is
            // tapped. Restore the database-backed value if the mutation fails.
            setBodyMapGender(previousGender)
            print("[AccountSettings] Failed to save body map preference: \(error.localizedDescription)")
            showError(error.localizedDescription)
        }
    }

    private func syncBodyMapGender(from user: AppUser) {
        guard let remoteGender = user.gender else {
            savedBodyMapGender = bodyMapGender
            print("[AccountSettings] users:me did not include a body map gender; retaining locally saved value: \(bodyMapGender).")
            return
        }

        let normalizedGender = BodyMapGender(profileValue: remoteGender).rawValue
        savedBodyMapGender = normalizedGender
        print("[AccountSettings] Synced body map preference from Convex profile: raw=\(remoteGender), normalized=\(normalizedGender).")
        setBodyMapGender(normalizedGender)
    }

    private func setBodyMapGender(_ gender: String) {
        programmaticBodyMapGender = gender
        bodyMapGender = gender
    }

    private func uploadPhoto(_ item: PhotosPickerItem) async {
        guard let authToken = await currentAuthToken() else { return showError("Sign in again to update your photo.") }
        isUploadingPhoto = true
        defer { isUploadingPhoto = false; selectedPhoto = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpegData = image.jpegData(compressionQuality: 0.82) else {
                throw AccountSettingsError.message("The selected photo could not be read.")
            }
            let uploadURL = try await client.mutation(path: "users:generateProfileImageUploadUrl", args: ConvexEmptyArgs(), authToken: authToken, as: String.self)
            let storageID = try await upload(data: jpegData, to: uploadURL)
            try await client.mutation(path: "users:saveProfileImage", args: SaveProfileImageArgs(storageId: storageID), authToken: authToken)
            await refreshUser()
        } catch { showError(error.localizedDescription) }
    }

    private func upload(data: Data, to urlString: String) async throws -> String {
        guard let url = URL(string: urlString) else { throw AccountSettingsError.message("Invalid upload URL.") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.upload(for: request, from: data)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AccountSettingsError.message("Photo upload failed.")
        }
        return try JSONDecoder().decode(ProfileImageUploadResponse.self, from: data).storageId
    }

    private func deleteAccount() async {
        guard let authToken = await currentAuthToken() else { return showError("Sign in again to delete your account.") }
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        do {
            try await client.mutation(path: "users:deleteAccountAndRelatedData", args: ConvexEmptyArgs(), authToken: authToken)
            dismiss()
            signOut()
        } catch { showError(error.localizedDescription) }
    }

    private func switchDataEnvironment(to environment: DataEnvironment) {
        dismiss()
        changeDataEnvironment(environment)
    }

    private func currentAuthToken() async -> String? {
        await refreshAuthToken() ?? authToken
    }

    private func showError(_ message: String) { errorMessage = message }

    private func setHealthWorkoutSavingEnabled(_ enabled: Bool) {
        healthHistoryStatus = nil
        guard enabled else {
            saveWorkoutsToHealth = false
            return
        }

        Task {
            do {
                try await HealthKitWorkoutStore.requestWorkoutAuthorization()
                saveWorkoutsToHealth = true
            } catch {
                saveWorkoutsToHealth = false
                showError(error.localizedDescription)
            }
        }
    }

    private func recordExistingWorkoutsInHealth() async {
        guard !isRecordingHealthHistory else { return }
        isRecordingHealthHistory = true
        healthHistoryStatus = nil
        defer { isRecordingHealthHistory = false }

        do {
            let sessions: [RecentSession]
            if let healthHistorySessions {
                sessions = healthHistorySessions
            } else {
                sessions = try await fetchHealthHistorySessions()
                healthHistorySessions = sessions
            }
            let summary = try await HealthKitWorkoutStore.savePastWorkouts(sessions)
            saveWorkoutsToHealth = true
            var message = "Updated \(summary.updated) existing SGym workouts and saved \(summary.saved) additional workouts."
            if summary.skipped > 0 {
                message += " Skipped \(summary.skipped) without valid workout times."
            }
            if summary.failed > 0 {
                message += " \(summary.failed) could not be saved."
            }
            healthHistoryStatus = message
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func loadHealthHistorySessionsIfNeeded() async {
        guard healthHistorySessions == nil, !isLoadingHealthHistoryCount else { return }
        isLoadingHealthHistoryCount = true
        defer { isLoadingHealthHistoryCount = false }

        do {
            healthHistorySessions = try await fetchHealthHistorySessions()
        } catch {
            healthHistoryStatus = error.localizedDescription
        }
    }

    private func fetchHealthHistorySessions() async throws -> [RecentSession] {
        guard let effectiveAuthToken = await refreshAuthToken() ?? authToken else {
            throw AccountSettingsError.message("Sign in again to load your workout history.")
        }
        let response = try await client.query(
            path: "home:recentSessions",
            args: ConvexLimitArgs(limit: 100),
            authToken: effectiveAuthToken,
            as: RecentSessionList.self
        )
        return response.sessions
    }
}

private struct AdvancedSettingsView: View {
    let authToken: String?
    let refreshAuthToken: () async -> String?
    let linkOAuth: (OAuthProvider) async -> Void
    let clearLocalSessionCache: () -> Void
    let changeDataEnvironment: (DataEnvironment) -> Void

    @State private var pendingDataEnvironment: DataEnvironment?
    @State private var isConfirmingCacheClear = false

    var body: some View {
        Form {
            Section("Account access") {
                NavigationLink {
                    AIUsageView(authToken: authToken, refreshAuthToken: refreshAuthToken)
                } label: {
                    Label("AI usage", systemImage: "chart.bar.fill")
                }
                NavigationLink {
                    MCPAccessView(authToken: authToken, refreshAuthToken: refreshAuthToken)
                } label: {
                    Label("MCP connections", systemImage: "link.badge.plus")
                }
                NavigationLink {
                    LinkedSignInOptionsView(authToken: authToken, linkOAuth: linkOAuth)
                } label: {
                    Label("Linked sign-in options", systemImage: "link")
                }
                NavigationLink {
                    BlockedPeopleView(authToken: authToken)
                } label: {
                    Label("Blocked people", systemImage: "person.crop.circle.badge.xmark")
                }
            }

            Section("Data environment") {
                Toggle("Use production data", isOn: productionDataBinding)

                HStack {
                    Text("Current environment")
                    Spacer()
                    Text(ConvexConfiguration.dataEnvironment.displayName.uppercased())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }

                Text("Switching signs you out. Test and production accounts and workouts are separate.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Local data") {
                Button("Clear local session cache", role: .destructive) {
                    isConfirmingCacheClear = true
                }

                Text("Removes the unfinished workout and timer saved on this device. Your account and completed workouts are not changed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? .systemGroupedBackground
                : UIColor(red: 237 / 255, green: 237 / 255, blue: 235 / 255, alpha: 1)
        }))
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Clear local session cache?",
            isPresented: $isConfirmingCacheClear,
            titleVisibility: .visible
        ) {
            Button("Clear local session cache", role: .destructive) {
                clearLocalSessionCache()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This removes only the unfinished workout saved on this device. Completed workouts and account data stay untouched.")
        }
        .confirmationDialog(
            "Switch data environment?",
            isPresented: switchEnvironmentConfirmationBinding,
            titleVisibility: .visible
        ) {
            if let pendingDataEnvironment {
                Button("Switch to \(pendingDataEnvironment.displayName)") {
                    changeDataEnvironment(pendingDataEnvironment)
                }
            }
            Button("Cancel", role: .cancel) {
                pendingDataEnvironment = nil
            }
        } message: {
            Text("This signs you out and switches to \(pendingDataEnvironment?.displayName.lowercased() ?? "the selected environment") data. Test and production accounts and workouts are separate.")
        }
    }

    private var productionDataBinding: Binding<Bool> {
        Binding(
            get: { ConvexConfiguration.dataEnvironment == .production },
            set: { wantsProductionData in
                let requestedEnvironment: DataEnvironment = wantsProductionData ? .production : .test
                guard requestedEnvironment != ConvexConfiguration.dataEnvironment else { return }
                pendingDataEnvironment = requestedEnvironment
            }
        )
    }

    private var switchEnvironmentConfirmationBinding: Binding<Bool> {
        Binding(
            get: { pendingDataEnvironment != nil },
            set: { isPresented in
                if !isPresented { pendingDataEnvironment = nil }
            }
        )
    }
}

private struct UpdateDisplayNameArgs: Encodable { let name: String }
private struct ProfileGenderArgs: Encodable { let gender: String }
private struct SaveProfileImageArgs: Encodable { let storageId: String }
private struct ProfileImageUploadResponse: Decodable { let storageId: String }
private enum AccountSettingsError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case let .message(text):
            return text
        }
    }
}

/// Safari Tabs–style body map chooser with live Male/Female anatomy previews.
private struct BodyMapGenderPreviewPicker: View {
    @Binding var selection: String
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    var isDisabled = false

    private let options: [(gender: BodyMapGender, title: String)] = [
        (.male, "Male"),
        (.female, "Female")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Body map")
                .font(.body)
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 14) {
                ForEach([0.0, 0.4, 0.8, 1.0], id: \.self) { level in
                    activityLegend(
                        "\(Int((level * 100).rounded()))%",
                        color: ActivityColorSettings.bodyMapColor(at: level, from: higherActivityHex)
                    )
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                ForEach(options, id: \.gender) { option in
                    let isSelected = selection == option.gender.rawValue

                    Button {
                        guard !isDisabled else { return }
                        selection = option.gender.rawValue
                    } label: {
                        VStack(spacing: 10) {
                            BodyMapGenderPreviewSilhouette(
                                gender: option.gender,
                                activityHex: higherActivityHex
                            )
                                .frame(height: 118)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 8)
                                .padding(.top, 10)
                                .padding(.bottom, 16)
                                .background {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color(.secondarySystemFill).opacity(0.55))
                                }

                            HStack(spacing: 8) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.55))

                                Text(option.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(!isDisabled)
                    .accessibilityRespondsToUserInteraction(!isDisabled)
                    .accessibilityLabel(option.title)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    .accessibilityValue(isSelected ? "Selected" : "Not selected")
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func activityLegend(_ title: String, color: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
        }
    }
}

/// Compact non-interactive silhouette used by the body map gender picker.
private struct BodyMapGenderPreviewSilhouette: View {
    let gender: BodyMapGender
    let activityHex: String

    private var bodyMapBounds: CGRect {
        gender == .female
            ? CGRect(x: 0, y: 0, width: 604, height: 578)
            : CGRect(x: 0, y: 0, width: 533, height: 578)
    }

    private var heads: [Path] {
        gender == .female
            ? FemaleMuscleMapSVGRegistry.heads
            : MuscleMapSVGRegistry.heads
    }

    private var musclePaths: [Int: [Path]] {
        gender == .female
            ? FemaleMuscleMapSVGRegistry.musclePaths
            : MuscleMapSVGRegistry.musclePaths
    }

    private var fillColor: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.45, green: 0.50, blue: 0.58, alpha: 1)
                : UIColor(red: 0.72, green: 0.76, blue: 0.80, alpha: 1)
        })
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = min(
                proxy.size.width / bodyMapBounds.width,
                proxy.size.height / bodyMapBounds.height
            )
            let offsetX = (proxy.size.width - bodyMapBounds.width * scale) / 2
                - bodyMapBounds.minX * scale
            let offsetY = (proxy.size.height - bodyMapBounds.height * scale) / 2
                - bodyMapBounds.minY * scale
            let transform = CGAffineTransform.identity
                .translatedBy(x: offsetX, y: offsetY)
                .scaledBy(x: scale, y: scale)

            ZStack {
                ForEach(Array(heads.enumerated()), id: \.offset) { _, path in
                    path.applying(transform).fill(fillColor)
                }

                ForEach(1...17, id: \.self) { muscleID in
                    if let paths = musclePaths[muscleID] {
                        ForEach(Array(paths.enumerated()), id: \.offset) { _, path in
                            path.applying(transform).fill(previewColor(for: muscleID))
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func previewColor(for muscleID: Int) -> Color {
        let level: Double
        switch muscleID {
        case 1, 2: level = 1.0
        case 6, 13: level = 0.8
        case 4, 5, 7: level = 0.6
        case 10, 14: level = 0.4
        case 3, 16: level = 0.2
        case 9: level = 0.0
        default: return fillColor
        }
        return ActivityColorSettings.bodyMapColor(at: level, from: activityHex)
    }
}

/// Keep the picker color intact; hex persistence rounds RGB and must not feed
/// a reconstructed color back into UIKit while its picker is changing.
private enum ActivityColorTheme: String, CaseIterable, Identifiable, Equatable {
    case defaultTheme = "Default"
    case blue = "Blue"
    case green = "Green"
    case pink = "Pink"
    case purple = "Purple"
    case custom = "Custom"

    var id: String { rawValue }

    var hex: String? {
        switch self {
        case .defaultTheme: return ActivityColorSettings.defaultHigherHex
        case .blue: return "2563EB"
        case .green: return "16A34A"
        case .pink: return "DB2777"
        case .purple: return "9333EA"
        case .custom: return nil
        }
    }

    static let presets: [ActivityColorTheme] = [.defaultTheme, .blue, .green, .pink, .purple]

    static func selection(for hex: String) -> ActivityColorTheme {
        let normalizedHex = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).uppercased()
        if ActivityColorSettings.isDefaultColor(normalizedHex) { return .defaultTheme }
        return allCases.first { $0.hex?.uppercased() == normalizedHex } ?? .custom
    }
}

private struct ActivityColorPicker: View {
    @Binding var hex: String
    @State private var selection: Color
    @State private var isShowingCustomColorPicker = false

    private var selectedTheme: ActivityColorTheme {
        ActivityColorTheme.selection(for: hex)
    }

    init(hex: Binding<String>) {
        self._hex = hex
        self._selection = State(initialValue: ActivityColorSettings.color(hex: hex.wrappedValue))
    }

    var body: some View {
        HStack {
            Text("Activity color")
            Spacer()
            Menu {
                ForEach(ActivityColorTheme.presets) { theme in
                    Button {
                        if let presetHex = theme.hex { hex = presetHex }
                    } label: {
                        HStack {
                            Text(theme.rawValue)
                                .foregroundStyle(.primary)
                            colorSwatchImage(
                                ActivityColorSettings.color(hex: theme.hex ?? ActivityColorSettings.defaultHigherHex)
                            )
                        }
                    }
                }
                Button {
                    isShowingCustomColorPicker = true
                } label: {
                    HStack {
                        Text(ActivityColorTheme.custom.rawValue)
                            .foregroundStyle(.primary)
                        colorSwatchImage(selection)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(selectedTheme.hex.map { ActivityColorSettings.color(hex: $0) } ?? selection)
                        .frame(width: 12, height: 12)
                    Text(selectedTheme.rawValue)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(Color.accentColor)
            }
            .accessibilityLabel("Activity color theme")

            ColorPicker("", selection: $selection, supportsOpacity: false)
                .labelsHidden()
                .accessibilityLabel("Choose custom activity color")
        }
        .onChange(of: selection) { _, color in
            let selectedHex = ActivityColorSettings.hex(color: color)
            guard selectedHex != hex else { return }
            hex = selectedHex
        }
        .onChange(of: hex) { _, newHex in
            // Preset or external changes update the picker; its own writes do not.
            guard ActivityColorSettings.hex(color: selection) != newHex else { return }
            selection = ActivityColorSettings.color(hex: newHex)
        }
        .sheet(isPresented: $isShowingCustomColorPicker) {
            PresentedActivityColorPicker(selection: $selection)
                .ignoresSafeArea()
        }
    }

    private func colorSwatchImage(_ color: Color) -> Image {
        let configuration = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        let symbol = UIImage(systemName: "circle.fill", withConfiguration: configuration) ?? UIImage()
        return Image(uiImage: symbol.withTintColor(UIColor(color), renderingMode: .alwaysOriginal))
    }
}

private struct PresentedActivityColorPicker: UIViewControllerRepresentable {
    @Binding var selection: Color
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(selection)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {
        let selectedColor = UIColor(selection)
        if !picker.selectedColor.isEqual(selectedColor) {
            picker.selectedColor = selectedColor
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        private var parent: PresentedActivityColorPicker

        init(_ parent: PresentedActivityColorPicker) {
            self.parent = parent
        }

        func colorPickerViewControllerDidSelectColor(_ viewController: UIColorPickerViewController) {
            parent.selection = Color(uiColor: viewController.selectedColor)
        }

        func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
            parent.dismiss()
        }
    }
}

private struct AccountNameTextField: UIViewRepresentable {
    @Binding var name: String
    @Binding var isFocused: Bool
    let canSave: Bool
    let isSaving: Bool
    let onCancel: () -> Void
    let onSave: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let textField = UITextField()
        textField.placeholder = "Display name"
        textField.text = name
        textField.font = .preferredFont(forTextStyle: .headline)
        textField.adjustsFontForContentSizeCategory = true
        textField.autocapitalizationType = .words
        textField.autocorrectionType = .no
        textField.accessibilityLabel = "Display name"
        textField.delegate = context.coordinator
        textField.addTarget(
            context.coordinator,
            action: #selector(Coordinator.textDidChange(_:)),
            for: .editingChanged
        )
        textField.inputAccessoryView = context.coordinator.makeAccessoryToolbar()
        return textField
    }

    func updateUIView(_ textField: UITextField, context: Context) {
        context.coordinator.parent = self
        if textField.text != name {
            textField.text = name
        }
        context.coordinator.updateSaveButton()

        if isFocused && !textField.isFirstResponder {
            DispatchQueue.main.async { textField.becomeFirstResponder() }
        } else if !isFocused && textField.isFirstResponder {
            textField.resignFirstResponder()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: AccountNameTextField
        private weak var saveButton: UIBarButtonItem?

        init(_ parent: AccountNameTextField) {
            self.parent = parent
        }

        func makeAccessoryToolbar() -> UIToolbar {
            let toolbar = UIToolbar()
            toolbar.sizeToFit()
            toolbar.tintColor = .systemBlue

            let cancelButton = UIBarButtonItem(
                title: "Cancel",
                style: .plain,
                target: self,
                action: #selector(cancelTapped)
            )
            let saveButton = UIBarButtonItem(
                title: parent.isSaving ? "Saving…" : "Save",
                style: .plain,
                target: self,
                action: #selector(saveTapped)
            )
            self.saveButton = saveButton
            toolbar.items = [
                cancelButton,
                UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
                saveButton
            ]
            return toolbar
        }

        func updateSaveButton() {
            saveButton?.title = parent.isSaving ? "Saving…" : "Save"
            saveButton?.isEnabled = parent.canSave
        }

        @objc func textDidChange(_ textField: UITextField) {
            parent.name = textField.text ?? ""
        }

        @objc private func cancelTapped() {
            parent.onCancel()
        }

        @objc private func saveTapped() {
            parent.onSave()
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            if parent.isFocused {
                parent.isFocused = false
            }
        }
    }
}
