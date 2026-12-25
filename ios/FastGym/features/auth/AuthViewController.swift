import AuthenticationServices
import UIKit

/// Account entry uses the same Convex password and OAuth flows as SGym.
@MainActor
final class AuthViewController: UIViewController, ASWebAuthenticationPresentationContextProviding {
    enum Screen { case welcome, signIn, signUp }
    private var screen = Screen.welcome
    private let email = UITextField()
    private let password = UITextField()
    private let name = UITextField()
    private let submit = UIButton(type: .system)
    private let stack = UIStackView()
    private let scroll = UIScrollView()
    private var browser: ASWebAuthenticationSession?
    private var busy = false
    private var activeButton: UIButton?
    private var guestButton: UIButton?
    private lazy var onboarding = makeOnboarding()

    // Explicit guest entry uses the same authenticated, keychain-backed session as email sign-in.
    static let guestSignInParameters = ["flow": "signIn", "email": "test@gmail.com", "password": "t"]

    private static let primaryFill = UIColor { $0.userInterfaceStyle == .dark ? .white : .black }
    /// The primary button's text: the opposite of its fill in each appearance, like the Start session bar.
    private static let primaryInk = UIColor { $0.userInterfaceStyle == .dark ? .black : .white }

    private let linkingStore: GymStore?
    init(linking store: GymStore? = nil, startingAt start: Screen = .welcome) {
        linkingStore = store
        screen = start
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    /// The first-run entry point. Forms push onto this stack, so they get the native back button.
    static func makeRoot(notice: String? = nil, restoreLocalWorkout: Bool = false) -> UINavigationController {
        let welcome = AuthViewController()
        welcome.notice = notice
        let navigation = UINavigationController(rootViewController: welcome)
        if restoreLocalWorkout && LocalWorkoutViewController.opensOnLaunch {
            navigation.pushViewController(LocalWorkoutViewController(), animated: false)
        }
        return navigation
    }

    /// Why the app signed out by itself; shown once the welcome appears.
    private var notice: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        view.tintColor = .label
        navigationItem.largeTitleDisplayMode = .never
        let bar = UINavigationBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = Theme.pageBackground
        bar.shadowColor = .clear
        navigationItem.standardAppearance = bar
        navigationItem.scrollEdgeAppearance = bar
        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        let preferredWidth = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48)
        preferredWidth.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            preferredWidth,
            stack.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
        ])
        configure(email, placeholder: "name@example.com", content: .username)
        email.keyboardType = .emailAddress
        email.returnKeyType = .next
        email.addAction(UIAction { [weak self] _ in self?.password.becomeFirstResponder() }, for: .editingDidEndOnExit)
        configure(password, placeholder: AppLanguage.text("Password"), content: .password)
        if screen == .signUp { password.textContentType = .newPassword }
        else if screen == .signIn, linkingStore == nil { email.text = LastSignIn.email }
        password.isSecureTextEntry = true
        password.returnKeyType = .go
        password.addAction(UIAction { [weak self] _ in self?.passwordAuth() }, for: .editingDidEndOnExit)
        configure(name, placeholder: AppLanguage.text("Your name"), content: .name)
        name.autocapitalizationType = .words
        name.returnKeyType = .next
        name.addAction(UIAction { [weak self] _ in self?.email.becomeFirstResponder() }, for: .editingDidEndOnExit)
        style(submit, title: AppLanguage.text("Sign in"), primary: true)
        submit.addAction(UIAction { [weak self] _ in self?.passwordAuth() }, for: .touchUpInside)
        if linkingStore == nil && screen == .welcome {
            onboarding.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(onboarding)
            NSLayoutConstraint.activate([
                onboarding.topAnchor.constraint(equalTo: view.topAnchor),
                onboarding.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                onboarding.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                onboarding.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
        }
        render()
    }

    /// The first-run welcome: feature slides, then Google, Apple or Email.
    private func makeOnboarding() -> OnboardingView {
        let google = providerTile("Google", image: googleMark()) { [weak self] in self?.oauth("google") }
        let apple = providerTile("Apple", image: UIImage(systemName: "apple.logo")) { [weak self] in self?.oauth("apple") }
        // Someone who signed in with email before is coming back, not creating an account.
        let returning = LastSignIn.method == .email
        let email = providerTile("Email", image: UIImage(systemName: "envelope.fill")) { [weak self] in self?.showForm(creating: !returning) }
        switch LastSignIn.method {
        case .google: markLastUsed(google)
        case .apple: markLastUsed(apple)
        case .email: markLastUsed(email)
        case nil: break
        }
        let logIn = footerButton(AppLanguage.text("Log in")) { [weak self] in self?.showForm(creating: false) }
        let guest = footerButton(AppLanguage.text("Try as guest")) { [weak self] in self?.guestAuth() }
        guest.accessibilityIdentifier = "auth.signInAsGuest"
        guestButton = guest
        let policies = footerButton(AppLanguage.text("Privacy")) { [weak self] in self?.showPolicies() }
        let localWorkout = footerButton(AppLanguage.text("Use local workout log")) { [weak self] in
            guard let self, !busy, let navigationController, navigationController.topViewController === self else { return }
            LocalWorkoutViewController.opensOnLaunch = true
            navigationController.pushViewController(LocalWorkoutViewController(), animated: true)
        }
        localWorkout.accessibilityIdentifier = "auth.localWorkout"
        return OnboardingView(providers: [apple, google, email], footer: [logIn, guest, policies], localWorkout: localWorkout)
    }

    private func providerTile(_ title: String, image: UIImage?, action: @escaping () -> Void) -> UIButton {
        let tile = button(title) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        }
        // Liquid Glass on iOS 26; a thin blur material before it.
        var config: UIButton.Configuration
        if #available(iOS 26.0, *) {
            config = .glass()
        } else {
            config = .plain()
            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
            blur.isUserInteractionEnabled = false
            config.background.customView = blur
        }
        config.title = AppLanguage.text("Continue with \(title)")
        config.image = image
        config.imagePlacement = .leading
        config.imagePadding = 10
        let symbolSize: CGFloat = title == "Email" ? 15 : 20
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
        config.baseForegroundColor = .label
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 18, bottom: 12, trailing: 18)
        config.titleLineBreakMode = .byTruncatingTail
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var result = incoming
            result.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
            return result
        }
        tile.configuration = config
        tile.accessibilityLabel = AppLanguage.text("Continue with \(title)")
        tile.accessibilityIdentifier = "auth.continueWith\(title)"
        return tile
    }

    /// Keep the remembered provider visible without obscuring adjacent buttons.
    private func markLastUsed(_ tile: UIButton) {
        let badge = UIView()
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.backgroundColor = .tertiarySystemFill
        badge.layer.cornerRadius = 9
        badge.isUserInteractionEnabled = false

        let title = UILabel()
        title.translatesAutoresizingMaskIntoConstraints = false
        title.text = AppLanguage.text("Last used")
        title.font = .preferredFont(forTextStyle: .caption2).withWeight(.medium)
        title.textColor = .secondaryLabel
        title.adjustsFontForContentSizeCategory = true
        badge.addSubview(title)
        tile.addSubview(badge)
        NSLayoutConstraint.activate([
            badge.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -18),
            badge.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            title.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 7),
            title.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -7),
            title.topAnchor.constraint(equalTo: badge.topAnchor, constant: 3),
            title.bottomAnchor.constraint(equalTo: badge.bottomAnchor, constant: -3),
        ])
        tile.accessibilityValue = AppLanguage.text("Last used")
    }

    private func footerButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        let footer = button(title) {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        }
        var config = UIButton.Configuration.plain()
        config.title = title
        config.baseForegroundColor = .secondaryLabel
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var result = incoming
            result.font = .preferredFont(forTextStyle: .footnote).withWeight(.medium)
            return result
        }
        footer.configuration = config
        footer.constraints.filter { $0.firstAttribute == .height }.forEach { $0.isActive = false }
        return footer
    }

    /// Google's "G", drawn at symbol size so it sits like the Apple logo.
    private func googleMark() -> UIImage? {
        guard let mark = UIImage(named: "GoogleG") else { return nil }
        let size = CGSize(width: 22, height: 22)
        return UIGraphicsImageRenderer(size: size).image { _ in mark.draw(in: CGRect(origin: .zero, size: size)) }
            .withRenderingMode(.alwaysOriginal)
    }

    private func render() {
        view.endEditing(true)
        let welcome = screen == .welcome && linkingStore == nil
        if linkingStore == nil { onboarding.isHidden = !welcome }
        scroll.isHidden = welcome
        if welcome {
            onboarding.startAutoAdvance()
            return
        }
        if linkingStore == nil { onboarding.stopAutoAdvance() }
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        scroll.setContentOffset(.zero, animated: false)
        let space = UIView()
        space.heightAnchor.constraint(equalToConstant: screen == .welcome ? 90 : 64).isActive = true
        stack.addArrangedSubview(space)
        if screen == .welcome {
            let icon = UIImageView(image: appIcon())
            icon.contentMode = .scaleAspectFill
            icon.layer.cornerRadius = 30
            icon.clipsToBounds = true
            icon.isAccessibilityElement = false
            let holder = UIView()
            holder.addSubview(icon)
            icon.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
                icon.topAnchor.constraint(equalTo: holder.topAnchor),
                icon.widthAnchor.constraint(equalToConstant: 125),
                icon.heightAnchor.constraint(equalToConstant: 125),
                holder.heightAnchor.constraint(equalToConstant: 125),
            ])
            stack.addArrangedSubview(holder)
            stack.setCustomSpacing(24, after: holder)
        }
        let title = label(screen == .welcome ? AppLanguage.text("Welcome to Sasha’s Gym App!") : screen == .signUp ? AppLanguage.text("Create your account") : AppLanguage.text("Signing in to existing account"), size: 38, weight: .bold)
        title.accessibilityTraits.insert(.header)
        stack.addArrangedSubview(title)
        if linkingStore != nil {
            title.text = AppLanguage.text("Link a sign-in option")
            stack.addArrangedSubview(button(AppLanguage.text("Link Apple"), image: "apple.logo", primary: true) { [weak self] in self?.oauth("apple") })
            stack.addArrangedSubview(button(AppLanguage.text("Link Google"), primary: true) { [weak self] in self?.oauth("google") })
            stack.addArrangedSubview(button(AppLanguage.text("Cancel")) { [weak self] in self?.dismiss(animated: true) })
        } else {
            stack.setCustomSpacing(32, after: title)
            if screen == .signUp { addField(name, title: AppLanguage.text("Display name")) }
            addField(email, title: "Email")
            addField(password, title: AppLanguage.text("Password"))
            let visibility = UIButton(type: .system)
            visibility.setImage(UIImage(systemName: "eye.slash"), for: .normal)
            visibility.frame = CGRect(x: 0, y: 0, width: 48, height: 52)
            visibility.accessibilityLabel = AppLanguage.text("Show password")
            visibility.addAction(UIAction { [weak self, weak visibility] _ in
                guard let self else { return }
                self.password.isSecureTextEntry.toggle()
                visibility?.setImage(UIImage(systemName: self.password.isSecureTextEntry ? "eye.slash" : "eye"), for: .normal)
                visibility?.accessibilityLabel = self.password.isSecureTextEntry ? AppLanguage.text("Show password") : AppLanguage.text("Hide password")
            }, for: .touchUpInside)
            password.rightView = visibility
            password.rightViewMode = .always
            submit.configuration?.title = screen == .signUp ? AppLanguage.text("Create account") : AppLanguage.text("Sign in")
            submit.accessibilityIdentifier = "auth.submit"
            stack.addArrangedSubview(submit)
            let swap = button(screen == .signUp ? AppLanguage.text("Already have an account? Log in") : AppLanguage.text("New here? Create an account")) { [weak self] in
                guard let self else { return }
                self.showForm(creating: self.screen != .signUp)
            }
            swap.configuration = .plain()
            swap.configuration?.title = screen == .signUp ? AppLanguage.text("Already have an account? Log in") : AppLanguage.text("New here? Create an account")
            swap.configuration?.baseForegroundColor = .label
            stack.addArrangedSubview(swap)
            if screen == .signUp {
                let policies = button("By creating an account, you agree to our Data & Privacy Policy.") { [weak self] in self?.showPolicies() }
                policies.configuration = .plain()
                policies.configuration?.baseForegroundColor = .secondaryLabel
                policies.titleLabel?.font = .preferredFont(forTextStyle: .caption1)
                policies.titleLabel?.textAlignment = .center
                stack.addArrangedSubview(policies)
            }
        }
    }

    private func showPolicies() {
        let nav = UINavigationController(rootViewController: PoliciesViewController())
        nav.modalPresentationStyle = .pageSheet
        present(nav, animated: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // The welcome has no bar of its own; each form shows one so the native back button appears.
        navigationController?.setNavigationBarHidden(screen == .welcome, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Slides advance only while the welcome is on screen, not while a form is pushed over it.
        if screen == .welcome && linkingStore == nil { onboarding.startAutoAdvance() }
        if let notice {
            self.notice = nil
            let alert = UIAlertController(title: AppLanguage.text("You were signed out"), message: AppLanguage.text(notice), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if linkingStore == nil { onboarding.stopAutoAdvance() }
    }

    /// From the welcome, a form is pushed onto the stack. Inside a form, the swap link changes it in place.
    private func showForm(creating: Bool) {
        if screen == .welcome, linkingStore == nil, let navigationController {
            navigationController.pushViewController(AuthViewController(startingAt: creating ? .signUp : .signIn), animated: true)
            return
        }
        screen = creating ? .signUp : .signIn
        password.textContentType = creating ? .newPassword : .password
        render()
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor = .label) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFontMetrics(forTextStyle: size > 30 ? .largeTitle : .body).scaledFont(for: .systemFont(ofSize: size, weight: weight))
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    private func button(_ title: String, image: String? = nil, primary: Bool = false, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        style(button, title: title, primary: primary)
        if let image { button.configuration?.image = UIImage(systemName: image) }
        button.addAction(UIAction { [weak self, weak button] _ in
            guard let self, !self.busy else { return }
            self.activeButton = button
            action()
        }, for: .touchUpInside)
        return button
    }

    private func style(_ button: UIButton, title: String, primary: Bool) {
        var config: UIButton.Configuration
        // The primary button is a solid fill with explicit ink on iOS 26 too: prominent glass
        // can paint its title white over the white fill in dark mode.
        if primary {
            config = .filled()
            config.baseBackgroundColor = Self.primaryFill
            config.baseForegroundColor = Self.primaryInk
        } else if #available(iOS 26.0, *) {
            config = .glass()
            config.baseForegroundColor = .label
        } else {
            config = .filled()
            config.baseBackgroundColor = Theme.surface
            config.baseForegroundColor = .label
        }
        config.title = title
        config.cornerStyle = .capsule
        config.imagePadding = 8
        config.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var result = incoming
            result.font = .preferredFont(forTextStyle: .headline)
            // Set on the title itself too, so no button style can paint it over the fill.
            result.foregroundColor = primary ? Self.primaryInk : .label
            return result
        }
        button.configuration = config
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 54).isActive = true
    }

    private func configure(_ field: UITextField, placeholder: String, content: UITextContentType) {
        field.placeholder = placeholder
        field.textContentType = content
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.backgroundColor = Theme.surface
        field.layer.cornerRadius = 20
        field.layer.cornerCurve = .continuous
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 16, height: 1))
        field.leftViewMode = .always
        field.clearButtonMode = .whileEditing
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 56).isActive = true
        field.addAction(UIAction { [weak self, weak field] _ in
            guard let self, let field else { return }
            self.revealWhenKeyboardSettles(field)
        }, for: .editingDidBegin)
    }

    /// Scrolls a focused field above the keyboard once the keyboard has finished animating in.
    private func revealWhenKeyboardSettles(_ field: UIView) {
        Task { @MainActor [weak self, weak field] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, let field else { return }
            let rect = field.convert(field.bounds, to: self.scroll).insetBy(dx: 0, dy: -24)
            self.scroll.scrollRectToVisible(rect, animated: true)
        }
    }

    private func addField(_ field: UITextField, title: String) {
        let group = UIStackView(arrangedSubviews: [label(title, size: 19, weight: .medium, color: .secondaryLabel), field])
        group.axis = .vertical
        group.spacing = 10
        stack.addArrangedSubview(group)
        stack.setCustomSpacing(20, after: group)
    }

    private func appIcon() -> UIImage? {
        UIImage(named: "SGymBrandIcon")
    }

    private func guestAuth() {
        activeButton = guestButton
        signIn(parameters: Self.guestSignInParameters, method: "guest")
    }

    private func passwordAuth() {
        let address = (email.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let secret = password.text ?? ""
        let displayName = (name.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let creating = screen == .signUp
        guard address.contains("@") else { return showError(AppLanguage.text("Enter a valid email address.")) }
        guard !secret.isEmpty else { return showError(AppLanguage.text("Password is required.")) }
        guard !creating || secret.count >= 8 else { return showError("Use at least 8 characters for your password.") }
        guard !creating || !displayName.isEmpty else { return showError(AppLanguage.text("Add a display name.")) }
        var params = ["flow": creating ? "signUp" : "signIn", "email": address, "password": secret]
        if creating { params["name"] = displayName }
        activeButton = submit
        signIn(parameters: params, remembering: address, method: creating ? "signup" : "email")
    }

    /// `remembering` is the address to suggest next time; the guest account leaves none.
    private func signIn(parameters: [String: String], remembering address: String? = nil, method: String) {
        run {
            let response: SignInResponse = try await ConvexClient().action("auth:signIn", args: ["provider": "password", "params": parameters])
            guard let tokens = response.tokens else { throw ConvexError(message: "Sign in did not return a session.") }
            try await self.finish(tokens, method: method)
            if let address { LastSignIn.record(.email, email: address) }
        }
    }

    private func oauth(_ provider: String) {
        run {
            let client = ConvexClient(deployment: self.linkingStore?.deployment ?? Account.deployment)
            if let store = self.linkingStore { client.token = try await store.coachToken() }
            let start: SignInResponse = try await client.action("auth:signIn", args: ["provider": provider, "params": ["redirectTo": "sgymapp://auth"]])
            guard let redirect = start.redirect, let verifier = start.verifier else { throw ConvexError(message: "Could not start sign in.") }
            let callback = try await self.authenticate(redirect)
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let error = items.first(where: { $0.name == "error_description" || $0.name == "error" })?.value, !error.isEmpty { throw ConvexError(message: error) }
            guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else { throw ConvexError(message: "The sign-in callback did not include a code.") }
            let result: SignInResponse = try await client.action("auth:signIn", args: ["provider": provider, "params": ["code": code], "verifier": verifier])
            guard let tokens = result.tokens else { throw ConvexError(message: "Sign in did not return a session.") }
            try await self.finish(tokens, method: provider)
            // Linking adds a provider to the current account; it isn't how this device signed in.
            if self.linkingStore == nil, let method = LastSignIn.Method(rawValue: provider) { LastSignIn.record(method) }
        }
    }

    private func authenticate(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "sgymapp") { [weak self] url, error in
                self?.browser = nil
                if let url { continuation.resume(returning: url) }
                else { continuation.resume(throwing: error ?? ConvexError(message: "Sign in was canceled.")) }
            }
            session.presentationContextProvider = self
            browser = session
            if !session.start() {
                browser = nil
                continuation.resume(throwing: ConvexError(message: "Could not start the sign-in browser."))
            }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { view.window! }
    }

    private func finish(_ tokens: AuthTokens, method: String) async throws {
        if let linkingStore {
            try linkingStore.installLinkedSession(tokens)
            dismiss(animated: true)
            return
        }
        let client = ConvexClient()
        client.token = tokens.token
        let profile: UserProfile? = try await client.query("users:me")
        guard profile != nil else { throw ConvexError(message: "Signed in, but no user profile was returned.") }
        let store = GymStore()
        try store.installSession(tokens, isDefault: false)
        Analytics.identify(userId: store.convexUserId)
        Analytics.track(.userSignedIn, properties: ["method": method])
        guard let window = view.window else { return }
        // Start the store as a cold launch does, so the launch cover can lift once Home has content.
        store.bootstrap()
        let tabs = MainTabBarController(store: store)
        if let scene = window.windowScene?.delegate as? SceneDelegate {
            scene.presentSignedIn(tabs)
        } else {
            window.rootViewController = tabs
        }
        WorkoutLiveActivity.shared.start(store: store)
        WorkoutReminders.shared.start(store: store)
    }

    private func run(_ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        view.endEditing(true)
        activeButton?.configuration?.showsActivityIndicator = true
        view.isUserInteractionEnabled = false
        Task {
            defer {
                busy = false
                activeButton?.configuration?.showsActivityIndicator = false
                view.isUserInteractionEnabled = true
            }
            do { try await work() } catch { showError(error.localizedDescription) }
        }
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(title: "Couldn't sign in", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
