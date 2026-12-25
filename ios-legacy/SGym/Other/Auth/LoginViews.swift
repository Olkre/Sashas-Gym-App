import SwiftUI

struct LoginView: View {
    @ObservedObject var viewModel: AuthViewModel
    let setDataEnvironment: (DataEnvironment) -> Void

    var body: some View {
        AuthFlowView(viewModel: viewModel, setDataEnvironment: setDataEnvironment)
    }
}

enum LoginField: Hashable {
    case username
    case password
}

struct LoginForm: View {
    @Binding var username: String
    @Binding var password: String
    @Binding var isPasswordVisible: Bool
    var focusedField: FocusState<LoginField?>.Binding

    let canSubmit: Bool
    let submit: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Email or username")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText)

                TextField("name@example.com", text: $username)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused(focusedField, equals: .username)
                    .onSubmit {
                        focusedField.wrappedValue = .password
                    }
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(AppTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Password")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText)

                HStack(spacing: 10) {
                    Group {
                        if isPasswordVisible {
                            TextField("Password", text: $password)
                        } else {
                            SecureField("Password", text: $password)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused(focusedField, equals: .password)
                    .onSubmit {
                        if canSubmit {
                            submit()
                        }
                    }
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)

                    Button {
                        isPasswordVisible.toggle()
                    } label: {
                        Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityLabel(isPasswordVisible ? "Hide password" : "Show password")
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .padding(.vertical, 8)
                .background(AppTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button(action: submit) {
                HStack(spacing: 8) {
                    Image(systemName: "person.fill.checkmark")
                        .font(.system(size: 16, weight: .bold))
                    Text("Sign In")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(canSubmit ? Color.white : AppTheme.secondaryText)
                .background(canSubmit ? AppTheme.accent : AppTheme.controlSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(!canSubmit)
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.3 : 0.05), radius: 12, y: 6)
    }
}

struct OAuthButtonStack: View {
    let isAppleLoading: Bool
    let isGoogleLoading: Bool
    let isDisabled: Bool
    let signInWithApple: () -> Void
    let signInWithGoogle: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 12) {
            Button(action: signInWithApple) {
                HStack(spacing: 8) {
                    if isAppleLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(colorScheme == .dark ? .black : .white)
                        Text("Signing in...")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                    } else {
                        Image(systemName: "apple.logo")
                            .font(.system(size: 18, weight: .bold))
                        Text("Continue with Apple")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                .background(colorScheme == .dark ? Color.white : Color.black, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(isDisabled || isAppleLoading || isGoogleLoading)
            .buttonStyle(.plain)

            Button(action: signInWithGoogle) {
                HStack(spacing: 8) {
                    if isGoogleLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(AppTheme.primaryText)
                        Text("Signing in...")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                    } else {
                        Image(systemName: "g.circle.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.blue)
                        Text("Continue with Google")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(AppTheme.primaryText)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                )
            }
            .disabled(isDisabled || isAppleLoading || isGoogleLoading)
            .buttonStyle(.plain)
        }
    }
}

struct AccountCard: View {
    let profile: SignInProfile
    let isLastUser: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 4) {
                    UserAvatarView(
                        imageURLString: profile.imageUrl,
                        initials: profile.initials,
                        size: 42
                    )
                    
                    Spacer(minLength: 0)
                    
                    if isLastUser {
                        Text("Last")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(AppTheme.accentBackground, in: Capsule())
                    } else {
                        ProviderBadges(profile: profile)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.displayName)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    Text(profile.email)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isLastUser ? AppTheme.accent.opacity(0.5) : Color.primary.opacity(0.06), lineWidth: isLastUser ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Use \(profile.displayName)")
    }
}

struct ProviderBadges: View {
    let profile: SignInProfile

    var body: some View {
        HStack(spacing: 6) {
            if profile.supportsPasswordSignIn {
                Image(systemName: "key.fill")
            }
            if profile.supportsAppleSignIn {
                Image(systemName: "apple.logo")
            }
            if profile.supportsGoogleSignIn {
                Image(systemName: "g.circle")
            }
        }
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(AppTheme.secondaryText)
        .frame(height: 18, alignment: .leading)
    }
}

struct LoginErrorView: View {
    let message: String
    let cachedUser: AppUser?
    let continueAsCachedUser: () -> Void
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.orange)

            Text("Can't load accounts")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)

            Text(message)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)

            if let cachedUser {
                Button {
                    continueAsCachedUser()
                } label: {
                    HStack(spacing: 10) {
                        UserAvatarView(
                            imageURLString: cachedUser.image,
                            initials: cachedUser.initials,
                            size: 28
                        )

                        Text("Continue as \(cachedUser.displayName)")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Color.white)
                    .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Button(action: retry) {
                Text("Retry")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(AppTheme.primaryText)
                    .background(AppTheme.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .frame(maxWidth: 340)
        .frame(maxWidth: .infinity)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
