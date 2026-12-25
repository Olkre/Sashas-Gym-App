import XCTest
import Security
import UIKit
@testable import FastGym

final class AccountSessionTests: XCTestCase {
    func testDeploymentConfigurationRequiresAnHTTPSOrigin() {
        XCTAssertNil(Account.configuredURL(nil))
        XCTAssertNil(Account.configuredURL("$(SGYM_CONVEX_URL)"))
        XCTAssertNil(Account.configuredURL("http://example.com"))
        XCTAssertNil(Account.configuredURL("https://example.com/path"))
        XCTAssertNil(Account.configuredURL("https://user:password@example.com"))
        XCTAssertEqual(Account.configuredURL(" https://example.convex.cloud ")?.host, "example.convex.cloud")
    }

    @MainActor
    func testWelcomeOffersGuestAndSeparateEmailForms() throws {
        let suite = "FastGym.lastSignIn.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let previousDefaults = LastSignIn.defaults
        LastSignIn.defaults = defaults
        defer {
            LastSignIn.defaults = previousDefaults
            defaults.removePersistentDomain(forName: suite)
        }
        let root = AuthViewController.makeRoot()
        let controller = try XCTUnwrap(root.topViewController as? AuthViewController)
        root.loadViewIfNeeded()
        func descendants(_ view: UIView) -> [UIView] {
            view.subviews.filter { !$0.isHidden }.flatMap { [$0] + descendants($0) }
        }
        func button(_ title: String, in screen: UIViewController) throws -> UIButton {
            try XCTUnwrap(descendants(screen.view).compactMap { $0 as? UIButton }.first {
                ($0.configuration?.title ?? $0.title(for: .normal)) == title
            })
        }
        XCTAssertEqual(try button("Try as guest", in: controller).accessibilityIdentifier, "auth.signInAsGuest")
        XCTAssertTrue(descendants(controller.view).compactMap { $0 as? UITextField }.isEmpty)
        try button("Continue with Email", in: controller).sendActions(for: .touchUpInside)
        // Account creation is a pushed screen with the native back button, not an in-place swap.
        let form = try XCTUnwrap(root.topViewController as? AuthViewController)
        XCTAssertEqual(root.viewControllers.count, 2)
        XCTAssertEqual(descendants(form.view).compactMap { $0 as? UITextField }.count, 3)
        XCTAssertEqual(try button("Create account", in: form).accessibilityIdentifier, "auth.submit")
        root.popViewController(animated: false)
        try button("Log in", in: controller).sendActions(for: .touchUpInside)
        let login = try XCTUnwrap(root.topViewController as? AuthViewController)
        XCTAssertEqual(descendants(login.view).compactMap { $0 as? UITextField }.count, 2)
        XCTAssertEqual(try button("Sign in", in: login).accessibilityIdentifier, "auth.submit")
        // Guest is always a password sign-in, even after visiting account creation.
        XCTAssertEqual(AuthViewController.guestSignInParameters, [
            "flow": "signIn", "email": "test@gmail.com", "password": "t",
        ])
    }

    @MainActor
    func testWelcomeCarouselShowsAllFeaturePreviews() {
        let welcome = OnboardingView(providers: [], footer: [])
        func slideTitles(in view: UIView) -> [String] {
            if let label = view as? UILabel, label.accessibilityTraits.contains(.header), let title = label.text {
                return [title]
            }
            return view.subviews.flatMap { slideTitles(in: $0) }
        }
        let demoMonth = Date().formatted(.dateTime.month(.wide))
        XCTAssertEqual(slideTitles(in: welcome).filter { $0 != demoMonth }, [
            "Log a set in a swipe",
            "PRs and 1RM, automatically",
            "A coach that knows your training",
            "Hundreds of exercises",
            "Widgets that keep you going",
            "Train together",
            "Build a streak",
            "See every muscle you hit",
            "Lift with friends",
        ])
    }

    @MainActor
    func testAuthLayoutsInLightDarkAndLargeText() async throws {
        for (style, category) in [(UIUserInterfaceStyle.light, UIContentSizeCategory.large), (.dark, .large), (.light, .accessibilityExtraExtraExtraLarge)] {
            let controller = AuthViewController()
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            window.overrideUserInterfaceStyle = style
            window.rootViewController = controller
            controller.loadViewIfNeeded()
            controller.traitOverrides.preferredContentSizeCategory = category
            window.makeKeyAndVisible()
            try await Task.sleep(for: .milliseconds(100))
            window.layoutIfNeeded()
            controller.view.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { context in
                window.layer.render(in: context.cgContext)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = "Auth-\(style.rawValue)-\(category.rawValue)"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertFalse(controller.view.hasAmbiguousLayout)
            let scroll = try XCTUnwrap(controller.view.subviews.first as? UIScrollView)
            XCTAssertLessThanOrEqual(scroll.contentSize.width, scroll.bounds.width + 1, "Large text must wrap without horizontal scrolling")
            window.isHidden = true
        }
    }

    func testAppCanSecurelyPersistSessionData() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "space.sgym.fastgym.tests.\(UUID().uuidString)",
            kSecAttrAccount as String: "session",
        ]
        defer { SecItemDelete(query as CFDictionary) }
        let original = Data("test-session".utf8)
        var item = query
        item[kSecValueData as String] = original
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        XCTAssertEqual(status, errSecSuccess, "Session persistence requires a signed app with keychain access (OSStatus \(status))")
        guard status == errSecSuccess else { return }
        let updated = Data("refreshed-test-session".utf8)
        XCTAssertEqual(SecItemUpdate(query as CFDictionary, [kSecValueData as String: updated] as CFDictionary), errSecSuccess)
        var read = query
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(read as CFDictionary, &result), errSecSuccess)
        XCTAssertEqual(result as? Data, updated)
    }

    #if DEBUG && targetEnvironment(simulator)
    func testMissingEntitlementFallbackRestoresAndIsRemovedAfterKeychainSave() throws {
        let suite = "FastGym.session.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let previous = TokenKeychain.simulatorDefaults
        TokenKeychain.simulatorDefaults = defaults
        defer {
            TokenKeychain.simulatorUpdateOverride = nil
            TokenKeychain.simulatorAddOverride = nil
            TokenKeychain.simulatorDefaults = previous
            defaults.removePersistentDomain(forName: suite)
        }
        let tokens = AuthTokens(token: "fallback", refreshToken: "refresh")
        TokenKeychain.simulatorUpdateOverride = errSecMissingEntitlement
        try TokenKeychain.save(tokens, isDefault: false)
        XCTAssertEqual(try TokenKeychain.load()?.tokens, tokens)
        XCTAssertEqual(defaults.persistentDomain(forName: suite)?.count, 1)

        TokenKeychain.simulatorUpdateOverride = errSecItemNotFound
        TokenKeychain.simulatorAddOverride = errSecMissingEntitlement
        let updated = AuthTokens(token: "updated", refreshToken: "refresh")
        try TokenKeychain.save(updated, isDefault: false)
        XCTAssertEqual(try TokenKeychain.load()?.tokens, updated)

        TokenKeychain.simulatorAddOverride = errSecAuthFailed
        XCTAssertThrowsError(try TokenKeychain.save(tokens, isDefault: false))
        XCTAssertEqual(try TokenKeychain.load()?.tokens, updated)
        TokenKeychain.simulatorUpdateOverride = errSecSuccess
        try TokenKeychain.save(tokens, isDefault: false)
        XCTAssertTrue(defaults.persistentDomain(forName: suite)?.isEmpty ?? true)
    }
    #endif

    func testCustomAccountSessionKeepsItsIdentityWhenRestored() throws {
        let tokens = AuthTokens(token: "custom-token", refreshToken: "custom-refresh")
        let stored = TokenKeychain.SavedSession(tokens: tokens, isDefault: false)
        let restored = try XCTUnwrap(TokenKeychain.decode(JSONEncoder().encode(stored)))
        XCTAssertEqual(restored.tokens, tokens)
        XCTAssertFalse(restored.isDefault, "An expired custom session must not fall back to the default account")
    }

    func testExistingDefaultSessionIsNotRestored() throws {
        let tokens = AuthTokens(token: "default-token", refreshToken: "default-refresh")
        let restored = try XCTUnwrap(TokenKeychain.decode(JSONEncoder().encode(tokens)))
        XCTAssertEqual(restored.tokens, tokens)
        XCTAssertTrue(restored.isDefault)
        XCTAssertFalse(AccountRecovery.canRestore(restored))
    }

    func testPersonalSessionCanRestore() {
        let tokens = AuthTokens(token: "token", refreshToken: "refresh")
        XCTAssertTrue(AccountRecovery.canRestore(.init(tokens: tokens, isDefault: false)))
    }

    @MainActor
    func testOfflineWorkoutRequiresAnAuthenticatedAccount() async {
        let store = GymStore()
        store.networkChanged(available: false)
        do {
            try await store.startSession()
            XCTFail("Starting a workout requires an account to scope its saved draft")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Sign in"))
            XCTAssertNil(store.session)
        }
        store.deactivate()
    }

    func testInvalidSavedSessionIsRejected() {
        XCTAssertNil(TokenKeychain.decode(Data("not a session".utf8)))
    }
}
