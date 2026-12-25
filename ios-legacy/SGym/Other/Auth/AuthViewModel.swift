import AuthenticationServices
import Combine
import Foundation
import PostHog
import SwiftUI
import UIKit

@MainActor
final class AuthViewModel: ObservableObject {
    @Published private(set) var user: AppUser?
    @Published private(set) var cachedUser: AppUser?
    @Published private(set) var signInProfiles: [SignInProfile] = []
    @Published private(set) var lastUserID: AppUser.ID?
    @Published private(set) var isLoadingUsers = false
    @Published private(set) var isSubmitting = false
    @Published private(set) var isAppleSubmitting = false
    @Published private(set) var isGoogleSubmitting = false
    @Published private(set) var isInitializing = true
    @Published private(set) var errorMessage: String?
    @Published private(set) var profileLoadErrorMessage: String?
    @Published private(set) var authToken: String?

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)
    private let oauthClient = ConvexAuthOAuthClient()
    private let store = AuthStore()
    private var authSession: AuthSession?
    private var pendingNewUser: AppUser?
    private var tokenRefreshTask: Task<String?, Never>?

    init() {
        lastUserID = store.lastUserID
        cachedUser = store.user
        user = store.cachedLaunchUser

        Task {
            let restoredSession = await store.loadAuthSession()
            authSession = restoredSession
            authToken = restoredSession?.token
            user = restoredSession == nil ? nil : cachedUser
            isInitializing = false
            await refreshCachedSession()
        }
    }

    func loadUsers() async {
        signInProfiles = cachedUser.map { [SignInProfile(cachedUser: $0)] } ?? []
        profileLoadErrorMessage = nil
    }

    func signInWithPassword(usernameOrEmail: String, password: String) async {
        let normalizedPassword = password
        guard let email = resolveEmail(from: usernameOrEmail) else {
            errorMessage = "Enter an email address or choose a recent account."
            return
        }
        guard !normalizedPassword.isEmpty else {
            errorMessage = "Password is required."
            return
        }

        isSubmitting = true
        errorMessage = nil

        do {
            let response = try await client.action(
                path: "auth:signIn",
                args: ConvexSignInArgs(
                    provider: "password",
                    params: [
                        "flow": "signIn",
                        "email": email,
                        "password": normalizedPassword,
                    ],
                    verifier: nil
                ),
                authToken: authSession?.token,
                as: ConvexAuthSignInResponse.self
            )

            guard let tokens = response.tokens else {
                throw AuthError.message("Sign in did not return an auth token.")
            }

            try await finishSignIn(with: tokens)
        } catch {
            errorMessage = normalizeAuthError(error, fallback: "Sign in failed.")
        }

        isSubmitting = false
    }

    @discardableResult
    func signUpWithPassword(email: String, password: String, displayName: String) async -> Bool {
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        guard normalizedEmail.contains("@") else {
            errorMessage = "Enter a valid email address."
            return false
        }
        guard password.count >= 8 else {
            errorMessage = "Use at least 8 characters for your password."
            return false
        }
        guard !normalizedName.isEmpty else {
            errorMessage = "Add a display name."
            return false
        }

        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            let response = try await client.action(
                path: "auth:signIn",
                args: ConvexSignInArgs(
                    provider: "password",
                    params: [
                        "flow": "signUp",
                        "email": normalizedEmail,
                        "password": password,
                        "name": normalizedName,
                    ],
                    verifier: nil
                ),
                authToken: nil,
                as: ConvexAuthSignInResponse.self
            )

            guard let tokens = response.tokens else {
                throw AuthError.message("Account creation did not return an auth token.")
            }

            authSession = tokens
            authToken = tokens.token
            store.saveAuthSession(tokens)

            let currentUser = try await loadCurrentUser(authToken: tokens.token)
            identify(currentUser)
            PostHogSDK.shared.capture("account_registered")
            pendingNewUser = currentUser
            cachedUser = currentUser
            lastUserID = currentUser.id
            store.saveUser(currentUser)
            store.saveLastUserID(currentUser.id)
            return true
        } catch {
            errorMessage = normalizeAuthError(error, fallback: "Could not create your account.")
            return false
        }
    }

    func completeNewAccountSetup() {
        guard let pendingNewUser else { return }
        user = pendingNewUser
        self.pendingNewUser = nil
    }

    func signInWithOAuth(provider: OAuthProvider) async {
        let setSubmitting: (Bool) -> Void = { [weak self] isSubmitting in
            switch provider {
            case .apple:
                self?.isAppleSubmitting = isSubmitting
            case .google:
                self?.isGoogleSubmitting = isSubmitting
            }
        }

        setSubmitting(true)
        errorMessage = nil

        do {
            let redirectTo = ConvexConfiguration.oauthRedirectURL.absoluteString
            let start = try await client.action(
                path: "auth:signIn",
                args: ConvexSignInArgs(
                    provider: provider.rawValue,
                    params: ["redirectTo": redirectTo],
                    verifier: nil
                ),
                authToken: authSession?.token,
                as: ConvexAuthSignInResponse.self
            )

            guard let redirect = start.redirect, let verifier = start.verifier else {
                throw AuthError.message("Could not start \(provider.displayName) sign-in.")
            }

            let callbackURL = try await oauthClient.authenticate(
                redirectURL: redirect,
                callbackScheme: ConvexConfiguration.oauthCallbackScheme
            )
            let callback = try OAuthCallback(url: callbackURL)

            let exchange = try await client.action(
                path: "auth:signIn",
                args: ConvexSignInArgs(
                    provider: provider.rawValue,
                    params: ["code": callback.code],
                    verifier: verifier
                ),
                authToken: authSession?.token,
                as: ConvexAuthSignInResponse.self
            )

            guard let tokens = exchange.tokens else {
                throw AuthError.message("\(provider.displayName) sign-in did not return an auth token.")
            }

            try await finishSignIn(with: tokens)
        } catch {
            errorMessage = normalizeAuthError(error, fallback: "\(provider.displayName) sign-in failed.")
        }

        setSubmitting(false)
    }

    func continueAsCachedUser() {
        guard let cachedUser else {
            return
        }

        identify(cachedUser)
        user = cachedUser
    }

    func logout() {
        let token = authSession?.token
        Task {
            if let token {
                _ = try? await client.action(
                    path: "auth:signOut",
                    args: ConvexEmptyArgs(),
                    authToken: token,
                    as: ConvexDiscardResponse.self
                )
            }
        }

        PostHogSDK.shared.reset()
        user = nil
        authSession = nil
        pendingNewUser = nil
        authToken = nil
        store.clearUser()
        store.clearAuthSession()
        errorMessage = nil
    }

    /// Data environments do not share sessions. Clear local credentials before
    /// rebuilding the app with a client for the newly selected deployment.
    func switchDataEnvironment() {
        PostHogSDK.shared.reset()
        user = nil
        cachedUser = nil
        authSession = nil
        pendingNewUser = nil
        authToken = nil
        store.clearUser()
        store.clearAuthSession()
        errorMessage = nil
        profileLoadErrorMessage = nil
    }

    func clearError() {
        errorMessage = nil
    }

    func refreshAuthSession() async -> String? {
        if let tokenRefreshTask {
            return await tokenRefreshTask.value
        }

        let task = Task { [weak self] () -> String? in
            guard let self else { return nil }
            await self.refreshSessionIfPossible(keepsCachedUserOnFailure: true)
            return self.authToken
        }
        tokenRefreshTask = task

        let refreshedToken = await task.value
        tokenRefreshTask = nil
        return refreshedToken
    }

    func refreshCurrentUser() async {
        guard let authToken else { return }

        do {
            let currentUser = try await loadCurrentUser(authToken: authToken)
            user = currentUser
            cachedUser = currentUser
            store.saveUser(currentUser)
        } catch {
            errorMessage = "Could not refresh your profile."
        }
    }

    private func refreshCachedSession() async {
        guard let authSession else {
            return
        }

        await refreshRestoredSession(authSession)
    }

    private func refreshRestoredSession(_ authSession: AuthSession) async {
        do {
            let currentUser = try await loadCurrentUser(authToken: authSession.token)
            identify(currentUser)
            user = currentUser
            cachedUser = currentUser
            store.saveUser(currentUser)
            store.saveLastUserID(currentUser.id)
            lastUserID = currentUser.id
        } catch {
            if cachedUser != nil {
                _ = await refreshAuthSession()
            } else {
                await refreshSessionIfPossible(keepsCachedUserOnFailure: false)
            }
        }
    }

    private func refreshSessionIfPossible(keepsCachedUserOnFailure: Bool) async {
        guard let refreshToken = authSession?.refreshToken else {
            if !keepsCachedUserOnFailure {
                user = nil
                authSession = nil
                authToken = nil
                store.clearAuthSession()
            }
            return
        }

        do {
            let response = try await client.action(
                path: "auth:signIn",
                args: ConvexRefreshTokenArgs(refreshToken: refreshToken),
                authToken: nil,
                as: ConvexAuthSignInResponse.self
            )
            guard let tokens = response.tokens else {
                throw AuthError.message("Session refresh failed.")
            }
            try await finishSignIn(with: tokens, identifiesUser: false)
        } catch {
            if !keepsCachedUserOnFailure {
                user = nil
                authSession = nil
                authToken = nil
                store.clearAuthSession()
            }
        }
    }

    private func finishSignIn(with tokens: AuthSession, identifiesUser: Bool = true) async throws {
        authSession = tokens
        authToken = tokens.token
        store.saveAuthSession(tokens)

        let currentUser = try await loadCurrentUser(authToken: tokens.token)
        if identifiesUser {
            identify(currentUser)
            PostHogSDK.shared.capture("user_signed_in")
            PostHogExportLogger.info("user authentication completed")
        }
        user = currentUser
        cachedUser = currentUser
        lastUserID = currentUser.id
        store.saveUser(currentUser)
        store.saveLastUserID(currentUser.id)
    }

    private func identify(_ user: AppUser) {
        // Use the app's stable account identifier for product analytics without
        // sending direct contact details to the analytics provider.
        PostHogSDK.shared.identify(user.id)
    }

    private func loadCurrentUser(authToken: String) async throws -> AppUser {
        guard let user = try await client.query(
            path: "users:me",
            args: ConvexEmptyArgs(),
            authToken: authToken,
            as: AppUser?.self
        ) else {
            throw AuthError.message("Signed in, but no user profile was returned.")
        }

        return user
    }

    private func resolveEmail(from usernameOrEmail: String) -> String? {
        let normalized = usernameOrEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            return nil
        }

        if normalized.contains("@") {
            return normalized
        }

        if let profile = signInProfiles.first(where: { profile in
            profile.username?.lowercased() == normalized ||
            profile.displayName.lowercased() == normalized ||
            profile.displayName
                .lowercased()
                .replacingOccurrences(of: " ", with: "") == normalized ||
            profile.email.split(separator: "@").first.map(String.init)?.lowercased() == normalized
        }) {
            return profile.email
        }

        return nil
    }

    private func normalizeAuthError(_ error: Error, fallback: String) -> String {
        let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else {
            return fallback
        }

        if message.contains("InvalidAccountId") {
            return "No password account found for this email. Use Apple or Google instead."
        }
        if message.contains("InvalidSecret") {
            return "Wrong password. Please try again."
        }
        if message.contains("cancel") || message.contains("canceled") {
            return "\(fallback) The browser sign-in was canceled."
        }
        if message.contains("[CONVEX") || message.contains("Request ID") || message.contains("Server Error") {
            return "Something went wrong on our side. Please try again."
        }

        return message.components(separatedBy: "\n").first ?? fallback
    }
}
