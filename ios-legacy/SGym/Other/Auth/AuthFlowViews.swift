import PhotosUI
import SwiftUI
import UIKit

private enum AuthFlowStep: Int {
    case welcome
    case signIn
    case signUp
    case preferences
    case metrics
    case success
}

private enum EffortScale: String, CaseIterable, Identifiable {
    case easy = "Go easy"
    case average = "Average"
    case lockedIn = "Locked in"

    var id: String { rawValue }
}

private enum GenderSelection: String, CaseIterable, Identifiable {
    case male = "Male"
    case female = "Female"

    var id: String { rawValue }
}

struct AuthFlowView: View {
    @ObservedObject var viewModel: AuthViewModel
    let setDataEnvironment: (DataEnvironment) -> Void

    @State private var step = AuthFlowStep.welcome
    @State private var email = ""
    @State private var password = ""
    @State private var displayName = ""
    @State private var gender = GenderSelection.male
    @State private var effort = EffortScale.average
    @AppStorage("SashasGym.weightUnit") private var weightUnit = "lb"
    @State private var weight = 160
    @State private var weightDecimal = 0
    @State private var heightFeet = 6
    @State private var heightInches = 0
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var profileImageData: Data?

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.dashboardBackground
                    .ignoresSafeArea()

                Group {
                    switch step {
                    case .welcome:
                        WelcomeAuthScreen(
                            viewModel: viewModel,
                            createWithEmail: { move(to: .signUp) },
                            signIn: { move(to: .signIn) }
                        )
                    case .signIn:
                        ExistingAccountScreen(
                            viewModel: viewModel,
                            email: $email,
                            password: $password
                        )
                    case .signUp:
                        EmailSignUpScreen(
                            email: $email,
                            password: $password,
                            displayName: $displayName,
                            selectedPhoto: $selectedPhoto,
                            profileImageData: profileImageData,
                            errorMessage: viewModel.errorMessage,
                            next: { move(to: .preferences) }
                        )
                    case .preferences:
                        PreferencesScreen(
                            gender: $gender,
                            effort: $effort,
                            weightUnit: $weightUnit,
                            next: { move(to: .metrics) }
                        )
                    case .metrics:
                        MetricsScreen(
                            viewModel: viewModel,
                            weight: $weight,
                            weightDecimal: $weightDecimal,
                            weightUnit: $weightUnit,
                            heightFeet: $heightFeet,
                            heightInches: $heightInches,
                            createAccount: createAccount
                        )
                    case .success:
                        AccountCreatedScreen {
                            viewModel.completeNewAccountSetup()
                        }
                    }
                }
                .id(step)
                .transition(.opacity.combined(with: .move(edge: transitionEdge)))
            }
            .toolbar {
                if step == .welcome || step == .signIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        let environment = ConvexConfiguration.dataEnvironment
                        Menu {
                            ForEach(DataEnvironment.allCases) { option in
                                Button {
                                    guard option != environment else { return }
                                    setDataEnvironment(option)
                                } label: {
                                    HStack {
                                        Text(option.displayName)
                                        Spacer()
                                        if option == environment {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            Text(environment == .production ? "Prod" : "Test")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(AppTheme.secondarySurface, in: Capsule())
                        }
                        .accessibilityLabel("Data environment: \(environment.displayName)")
                        .accessibilityHint("Choose the test or production data environment")
                    }
                }
                if step != .welcome && step != .success {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: goBack) {
                            Image(systemName: "chevron.left")
                        }
                        .accessibilityLabel("Back")
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .tint(AppTheme.primaryText)
            .task {
                await viewModel.loadUsers()
                prefillLastAccountIfNeeded()
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task {
                    profileImageData = try? await item.loadTransferable(type: Data.self)
                }
            }
            .onChange(of: viewModel.signInProfiles) { _, _ in
                prefillLastAccountIfNeeded()
            }
            .onChange(of: weightUnit) { previousUnit, newUnit in
                guard previousUnit != newUnit else { return }
                convertOnboardingWeight(from: previousUnit, to: newUnit)
            }
        }
    }

    private var transitionEdge: Edge {
        step == .welcome ? .leading : .trailing
    }

    private func move(to nextStep: AuthFlowStep) {
        viewModel.clearError()
        withAnimation(.smooth(duration: 0.36)) {
            step = nextStep
        }
    }

    private func goBack() {
        switch step {
        case .signIn, .signUp:
            move(to: .welcome)
        case .preferences:
            move(to: .signUp)
        case .metrics:
            move(to: .preferences)
        case .welcome, .success:
            break
        }
    }

    private func createAccount() {
        Task {
            let created = await viewModel.signUpWithPassword(
                email: email,
                password: password,
                displayName: displayName
            )
            if created {
                move(to: .success)
            }
        }
    }

    private func prefillLastAccountIfNeeded() {
        guard email.isEmpty,
              let lastUserID = viewModel.lastUserID,
              let profile = viewModel.signInProfiles.first(where: { $0.id == lastUserID }) else {
            return
        }
        email = profile.email
    }

    private func convertOnboardingWeight(from previousUnit: String, to newUnit: String) {
        let selectedWeight = Double(weight) + Double(weightDecimal) / 10
        let pounds = previousUnit == "kg" ? selectedWeight / 0.45359237 : selectedWeight
        let convertedWeight = newUnit == "kg" ? pounds * 0.45359237 : pounds
        let roundedTenths = Int((convertedWeight * 10).rounded())
        weight = roundedTenths / 10
        weightDecimal = roundedTenths % 10
    }
}

private struct WelcomeAuthScreen: View {
    @ObservedObject var viewModel: AuthViewModel
    let createWithEmail: () -> Void
    let signIn: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { proxy in
            let usesColumns = proxy.size.width >= 650 && !dynamicTypeSize.isAccessibilitySize
            ScrollView {
                let layout = usesColumns
                    ? AnyLayout(HStackLayout(alignment: .center, spacing: 40))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 36))
                layout {
                    welcomeContent(isWide: usesColumns)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    signInActions
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 24)
                .padding(.top, usesColumns ? 16 : max(105, proxy.size.height * 0.21))
                .padding(.bottom, 24)
                .frame(minHeight: proxy.size.height, alignment: usesColumns ? .center : .top)
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func welcomeContent(isWide: Bool) -> some View {
        VStack(alignment: .leading, spacing: isWide ? 16 : 22) {
            AuthAppIcon(size: isWide ? 88 : 135)
            VStack(alignment: .leading, spacing: 12) {
                AuthTitle("Welcome to Sasha’s Gym App!")
                Text("Track your workout data here")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .frame(maxWidth: 290, alignment: .leading)
    }

    private var signInActions: some View {
        VStack(spacing: 12) {
            AuthActionButton(
                title: viewModel.isAppleSubmitting ? "Signing in…" : "Continue with Apple",
                systemImage: viewModel.isAppleSubmitting ? nil : "apple.logo",
                style: .apple,
                isLoading: viewModel.isAppleSubmitting
            ) {
                Task { await viewModel.signInWithOAuth(provider: .apple) }
            }

            AuthActionButton(
                title: viewModel.isGoogleSubmitting ? "Signing in…" : "Continue with Google",
                imageAssetName: viewModel.isGoogleSubmitting ? nil : "GoogleG",
                style: .google,
                isLoading: viewModel.isGoogleSubmitting
            ) {
                Task { await viewModel.signInWithOAuth(provider: .google) }
            }

            AuthActionButton(title: "Create via Email", style: .glass, action: createWithEmail)

            Text("or")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(AppTheme.secondaryText)

            AuthActionButton(title: "Log in to existing account", style: .glass, action: signIn)

            AuthActionButton(
                title: viewModel.isSubmitting ? "Signing in…" : "Sign in as guest",
                systemImage: "person.crop.circle",
                style: .glass,
                isLoading: viewModel.isSubmitting,
                isDisabled: viewModel.isSubmitting || viewModel.isAppleSubmitting || viewModel.isGoogleSubmitting
            ) {
                Task {
                    await viewModel.signInWithPassword(usernameOrEmail: "test@gmail.com", password: "t")
                }
            }
            .accessibilityIdentifier("auth.signInAsGuest")

            AuthErrorMessage(message: viewModel.errorMessage)
        }
    }

}

private struct ExistingAccountScreen: View {
    @ObservedObject var viewModel: AuthViewModel
    @Binding var email: String
    @Binding var password: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var showsPassword = false
    @State private var showsUsers = false
    @FocusState private var field: LoginField?

    private var canSignIn: Bool {
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !password.isEmpty &&
        !viewModel.isSubmitting
    }

    private var sortedProfiles: [SignInProfile] {
        viewModel.signInProfiles.sorted { lhs, rhs in
            switch (lhs.rank, rhs.rank) {
            case let (lhsRank?, rhsRank?) where lhsRank != rhsRank:
                return lhsRank < rhsRank
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                let nameOrder = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                if nameOrder != .orderedSame {
                    return nameOrder == .orderedAscending
                }
                return lhs.id < rhs.id
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let usesColumns = proxy.size.width >= 650 && !dynamicTypeSize.isAccessibilitySize
            ScrollViewReader { scrollProxy in
                ScrollView {
                    let layout = usesColumns
                        ? AnyLayout(HStackLayout(alignment: .top, spacing: 40))
                        : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                    layout {
                        AuthTitle("Signing in to existing account")
                            .frame(maxWidth: usesColumns ? .infinity : 330, alignment: .leading)
                            .padding(.top, usesColumns ? 16 : max(220, proxy.size.height * 0.32))

                        VStack(spacing: 20) {
                            AuthTextField(
                                label: "Email",
                                placeholder: "name@example.com",
                                text: $email,
                                field: .username,
                                focusedField: $field,
                                keyboardType: .emailAddress,
                                submitLabel: .next,
                                onSubmit: { field = .password }
                            )

                            AuthPasswordField(
                                password: $password,
                                showsPassword: $showsPassword,
                                focusedField: $field,
                                onSubmit: submit
                            )

                            AuthActionButton(
                                title: viewModel.isSubmitting ? "Signing in…" : "Sign in",
                                style: .signIn,
                                isLoading: viewModel.isSubmitting,
                                isDisabled: !canSignIn,
                                action: submit
                            )

                            AuthErrorMessage(message: viewModel.errorMessage)

                            if !viewModel.signInProfiles.isEmpty {
                                Button {
                                    if showsUsers {
                                        withAnimation(.smooth) {
                                            showsUsers = false
                                        }
                                    } else {
                                        revealUsers(using: scrollProxy)
                                    }
                                } label: {
                                    Label(showsUsers ? "Hide users" : "Reveal users", systemImage: showsUsers ? "chevron.down.2" : "chevron.up.2")
                                        .font(.system(size: 17, weight: .medium))
                                        .foregroundStyle(AppTheme.secondaryText)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .id("user-reveal-control")
                            }

                            if showsUsers {
                                LazyVGrid(
                                    columns: Array(
                                        repeating: GridItem(.flexible(), spacing: 8),
                                        count: 3
                                    ),
                                    spacing: 8
                                ) {
                                    ForEach(sortedProfiles) { profile in
                                        AccountCard(profile: profile, isLastUser: profile.id == viewModel.lastUserID) {
                                            email = profile.email
                                            password = ""
                                            viewModel.clearError()
                                            field = .password
                                        }
                                    }
                                }
                                .id("recent-users")
                            }
                        }
                        .padding(.top, usesColumns ? 0 : 32)
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, usesColumns ? 24 : 16)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                    .frame(minHeight: proxy.size.height, alignment: .top)
                    .frame(maxWidth: 1000)
                    .frame(maxWidth: .infinity)
                }
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y
                } action: { previousOffset, currentOffset in
                    guard !showsUsers,
                          field == nil,
                          !viewModel.signInProfiles.isEmpty,
                          currentOffset > previousOffset else {
                        return
                    }
                    revealUsers(using: scrollProxy)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollIndicators(.hidden)
            }
        }
    }

    private func revealUsers(using scrollProxy: ScrollViewProxy) {
        guard !showsUsers, !viewModel.signInProfiles.isEmpty else { return }

        withAnimation(.smooth) {
            showsUsers = true
        }

        // Wait for the grid to enter the hierarchy, then keep the reveal
        // control moving upward with the newly exposed content.
        DispatchQueue.main.async {
            withAnimation(.smooth) {
                scrollProxy.scrollTo("user-reveal-control", anchor: .top)
            }
        }
    }

    private func submit() {
        guard canSignIn else { return }
        Task {
            await viewModel.signInWithPassword(usernameOrEmail: email, password: password)
        }
    }
}

private struct EmailSignUpScreen: View {
    @Binding var email: String
    @Binding var password: String
    @Binding var displayName: String
    @Binding var selectedPhoto: PhotosPickerItem?
    let profileImageData: Data?
    let errorMessage: String?
    let next: () -> Void

    @State private var showsPassword = false
    @FocusState private var focusedField: SignUpField?

    private var canContinue: Bool {
        email.contains("@") && password.count >= 8 && !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        ZStack {
                            Circle()
                                .fill(.white.opacity(0.72))
                                .frame(width: 155, height: 155)

                            if let profileImageData, let image = UIImage(data: profileImageData) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 155, height: 155)
                                    .clipShape(Circle())
                            } else {
                                VStack(spacing: 6) {
                                    Image(systemName: "photo.badge.plus")
                                        .font(.system(size: 40, weight: .medium))
                                    Text("Add Profile\nimage")
                                        .font(.system(size: 16, weight: .semibold))
                                        .multilineTextAlignment(.center)
                                }
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 40)

                    Spacer(minLength: max(60, proxy.size.height * 0.08))

                    AuthTitle("Sign up with Email")

                    VStack(spacing: 20) {
                        SignUpTextField(
                            label: "EMAIL",
                            placeholder: "name@example.com",
                            text: $email,
                            field: .email,
                            focusedField: $focusedField,
                            keyboardType: .emailAddress,
                            submitLabel: .next,
                            onSubmit: { focusedField = .password }
                        )

                        SignUpPasswordField(
                            password: $password,
                            showsPassword: $showsPassword,
                            focusedField: $focusedField,
                            onSubmit: { focusedField = .name }
                        )

                        SignUpTextField(
                            label: "DISPLAY NAME",
                            placeholder: "John A.",
                            text: $displayName,
                            field: .name,
                            focusedField: $focusedField,
                            keyboardType: .default,
                            submitLabel: .continue,
                            onSubmit: { if canContinue { next() } }
                        )

                        if !password.isEmpty && password.count < 8 {
                            Text("Use at least 8 characters for your password.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(AppTheme.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        AuthErrorMessage(message: errorMessage)
                    }
                    .padding(.top, 32)

                    Spacer(minLength: 28)

                    AuthActionButton(title: "Next", style: .black, isDisabled: !canContinue, action: next)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 38)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
        }
    }
}

private enum SignUpField: Hashable {
    case email
    case password
    case name
}

private struct PreferencesScreen: View {
    @Binding var gender: GenderSelection
    @Binding var effort: EffortScale
    @Binding var weightUnit: String
    let next: () -> Void

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                Spacer()

                AuthTitle("Profile Settings")

                VStack(alignment: .leading, spacing: 32) {
                    AuthSegmentedSection(title: "GENDER") {
                        Picker("Gender", selection: $gender) {
                            ForEach(GenderSelection.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    AuthSegmentedSection(
                        title: "EFFORT SCALE",
                        detail: "This will determine recommendations for volume and strength overload"
                    ) {
                        Picker("Effort scale", selection: $effort) {
                            ForEach(EffortScale.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    AuthSegmentedSection(title: "WEIGHT UNIT") {
                        Picker("Weight unit", selection: $weightUnit) {
                            Text("Pounds").tag("lb")
                            Text("Kilograms").tag("kg")
                        }
                        .pickerStyle(.segmented)
                    }
                }
                .padding(.top, 26)

                Spacer()

                AuthActionButton(title: "Next", style: .black, action: next)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 38)
            .frame(minHeight: proxy.size.height)
        }
    }
}

private struct MetricsScreen: View {
    @ObservedObject var viewModel: AuthViewModel
    @Binding var weight: Int
    @Binding var weightDecimal: Int
    @Binding var weightUnit: String
    @Binding var heightFeet: Int
    @Binding var heightInches: Int
    let createAccount: () -> Void

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                AuthTitle("Profile Settings")
                    .padding(.top, 36)

                MetricPickerSection(title: "WEIGHT") {
                    HStack(spacing: 0) {
                        Picker("Weight", selection: $weight) {
                            ForEach(weightUnit == "kg" ? 30...225 : 70...500, id: \.self) { Text("\($0)").tag($0) }
                        }
                        .frame(width: 90)

                        Picker("Decimal", selection: $weightDecimal) {
                            ForEach(0...9, id: \.self) { Text(".\($0)").tag($0) }
                        }
                        .frame(width: 70)

                        Text(weightUnit == "kg" ? "KG" : "LBS")
                            .font(.system(size: 20, weight: .medium, design: .rounded))
                            .frame(width: 62)
                    }
                }
                .padding(.top, 22)

                MetricPickerSection(title: "HEIGHT") {
                    HStack(spacing: 0) {
                        Picker("Feet", selection: $heightFeet) {
                            ForEach(3...8, id: \.self) { Text("\($0)").tag($0) }
                        }
                        .frame(width: 82)

                        Picker("Inches", selection: $heightInches) {
                            ForEach(0...11, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                        }
                        .frame(width: 82)

                        Text("feet")
                            .font(.system(size: 20, weight: .medium, design: .rounded))
                            .frame(width: 62)
                    }
                }
                .padding(.top, 32)

                AuthErrorMessage(message: viewModel.errorMessage)
                    .padding(.top, 12)

                Spacer(minLength: 20)

                AuthActionButton(
                    title: viewModel.isSubmitting ? "Creating Account…" : "Create Account",
                    style: .black,
                    isLoading: viewModel.isSubmitting,
                    isDisabled: viewModel.isSubmitting,
                    action: createAccount
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 38)
            .frame(minHeight: proxy.size.height)
        }
    }
}

private struct AccountCreatedScreen: View {
    let begin: () -> Void

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(.black.opacity(0.9))
                        .frame(width: 222, height: 222)
                        .shadow(color: .black.opacity(0.16), radius: 18, y: 9)

                    Image(systemName: "checkmark")
                        .font(.system(size: 92, weight: .black))
                        .foregroundStyle(.white)
                }

                AuthTitle("Account created\nsuccessfully!")
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                    .padding(.top, 54)

                Text("Go ahead and start with the workouts")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 18)

                Spacer()

                AuthActionButton(title: "Begin", style: .black, action: begin)
            }
            .padding(.horizontal, 24)
            .padding(.top, 80)
            .padding(.bottom, 38)
            .frame(minHeight: proxy.size.height)
        }
    }
}

private struct AuthTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 32, weight: .heavy, design: .rounded))
            .tracking(-0.32)
            .foregroundStyle(AppTheme.primaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private enum AuthActionStyle {
    case apple
    case black
    case google
    case glass
    case signIn
}

private struct AuthActionButton: View {
    let title: String
    var systemImage: String? = nil
    var imageAssetName: String? = nil
    let style: AuthActionStyle
    var isLoading = false
    var isDisabled = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var foregroundColor: Color {
        switch style {
        case .apple:
            colorScheme == .dark ? .black : .white
        case .black:
            .white
        case .google:
            .white
        case .glass:
            AppTheme.primaryText
        case .signIn:
            colorScheme == .dark ? .black : .white
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(foregroundColor)
                } else if let imageAssetName {
                    Image(imageAssetName)
                        .renderingMode(colorScheme == .dark ? .template : .original)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20)
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 18, weight: .bold))
                }

                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .tracking(-0.35)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(foregroundColor)
        .background {
            switch style {
            case .apple:
                if colorScheme == .dark {
                    Capsule()
                        .fill(.white.opacity(0.72))
                        .glassEffect(.regular.tint(.white.opacity(0.88)).interactive(), in: Capsule())
                } else {
                    Capsule().fill(.black)
                }
            case .black:
                Capsule().fill(.black)
            case .google:
                if colorScheme == .dark {
                    Capsule()
                        .fill(.white.opacity(0.44))
                        .glassEffect(.regular.interactive(), in: Capsule())
                } else {
                    Capsule().fill(Color(red: 0.025, green: 0.02, blue: 0.34))
                }
            case .glass:
                Capsule()
                    .fill(.white.opacity(0.44))
                    .glassEffect(.regular.interactive(), in: Capsule())
            case .signIn:
                Capsule().fill(colorScheme == .dark ? .white : .black)
            }
        }
        .shadow(color: .black.opacity(style == .glass ? 0.10 : 0.16), radius: 6, y: 3)
        .opacity(isDisabled ? 0.42 : 1)
        .disabled(isDisabled || isLoading)
    }
}

private struct AuthAppIcon: View {
    let size: CGFloat

    var body: some View {
        Group {
            if let image = Self.primaryAppIcon {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "dumbbell.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.25)
                    .foregroundStyle(.black)
                    .background(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 6)
    }

    private static var primaryAppIcon: UIImage? {
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            guard let icons = Bundle.main.infoDictionary?[key] as? [String: Any],
                  let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
                  let files = primary["CFBundleIconFiles"] as? [String] else { continue }
            for filename in files.reversed() {
                if let image = UIImage(named: filename) { return image }
            }
        }
        return nil
    }
}

private struct AuthErrorMessage: View {
    let message: String?

    var body: some View {
        if let message, !message.isEmpty {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct AuthTextField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    let field: LoginField
    var focusedField: FocusState<LoginField?>.Binding
    let keyboardType: UIKeyboardType
    let submitLabel: SubmitLabel
    let onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText)

            HStack {
                TextField(placeholder, text: $text)
                    .textInputAutocapitalization(.never)
                    .keyboardType(keyboardType)
                    .autocorrectionDisabled()
                    .submitLabel(submitLabel)
                    .focused(focusedField, equals: field)
                    .onSubmit(onSubmit)
                    .foregroundStyle(AppTheme.primaryText)
                    .tint(AppTheme.primaryText)

                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear \(label.lowercased())")
                }
            }
            .font(.system(size: 17, weight: .regular))
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

private struct AuthPasswordField: View {
    @Binding var password: String
    @Binding var showsPassword: Bool
    var focusedField: FocusState<LoginField?>.Binding
    let onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Password")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText)

            HStack {
                Group {
                    if showsPassword {
                        TextField("Password", text: $password)
                    } else {
                        SecureField("Password", text: $password)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused(focusedField, equals: .password)
                .onSubmit(onSubmit)
                .foregroundStyle(AppTheme.primaryText)
                .tint(AppTheme.primaryText)

                Button { showsPassword.toggle() } label: {
                    Image(systemName: showsPassword ? "eye" : "eye.slash")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsPassword ? "Hide password" : "Show password")
            }
            .font(.system(size: 17, weight: .regular))
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

private struct SignUpTextField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    let field: SignUpField
    var focusedField: FocusState<SignUpField?>.Binding
    let keyboardType: UIKeyboardType
    let submitLabel: SubmitLabel
    let onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AuthFieldLabel(label)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(field == .name ? .words : .never)
                .keyboardType(keyboardType)
                .autocorrectionDisabled(field != .name)
                .submitLabel(submitLabel)
                .focused(focusedField, equals: field)
                .onSubmit(onSubmit)
                .font(.system(size: 17))
                .foregroundStyle(AppTheme.primaryText)
                .tint(AppTheme.primaryText)
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

private struct SignUpPasswordField: View {
    @Binding var password: String
    @Binding var showsPassword: Bool
    var focusedField: FocusState<SignUpField?>.Binding
    let onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AuthFieldLabel("PASSWORD")
            HStack {
                Group {
                    if showsPassword { TextField("Password", text: $password) }
                    else { SecureField("Password", text: $password) }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused(focusedField, equals: .password)
                .onSubmit(onSubmit)
                .foregroundStyle(AppTheme.primaryText)
                .tint(AppTheme.primaryText)

                Button { showsPassword.toggle() } label: {
                    Image(systemName: showsPassword ? "eye" : "eye.slash")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 17))
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

private struct AuthFieldLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 18, weight: .medium, design: .rounded))
            .foregroundStyle(AppTheme.secondaryText)
    }
}

private struct AuthSegmentedSection<Content: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AuthFieldLabel(title)
            if let detail {
                Text(detail)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineSpacing(6)
            }
            content
                .frame(height: 62)
        }
    }
}

private struct MetricPickerSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AuthFieldLabel(title)
                .padding(.leading, 10)
            content
                .pickerStyle(.wheel)
                .frame(maxWidth: .infinity, minHeight: 205, maxHeight: 205)
                .background(.white, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .clipped()
        }
    }
}
