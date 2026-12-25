import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var splash: LaunchSplashView?
    private var revealingLaunch = false
    /// Only a cold launch returns to the last place; a fresh sign-in starts on Home.
    private var restoresLastPlace = false

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        AppAppearance.apply(to: windowScene)
        let window = WorkoutTouchWindow(windowScene: windowScene)
        do {
            if let saved = try TokenKeychain.load(), AccountRecovery.canRestore(saved) {
                GymStore.shared.bootstrap()
                window.rootViewController = MainTabBarController(store: .shared)
                WorkoutLiveActivity.shared.start(store: .shared)
                WorkoutReminders.shared.start(store: .shared)
            } else {
                TokenKeychain.clear()
                DiskCache.clear()
                window.rootViewController = AuthViewController.makeRoot(restoreLocalWorkout: true)
            }
        } catch {
            // A keychain error must not erase a potentially recoverable workout.
            window.rootViewController = AuthViewController.makeRoot(restoreLocalWorkout: true)
        }
        #if DEBUG
        // Preview the welcome slides without signing out.
        if ProcessInfo.processInfo.arguments.contains("-FastGymShowOnboarding") {
            window.rootViewController = AuthViewController.makeRoot()
        }
        #endif
        window.tintColor = Theme.accent
        self.window = window
        NotificationCenter.default.addObserver(forName: GymStore.sessionEndedNotification, object: nil, queue: .main) { [weak self] note in
            let store = note.object as? GymStore
            let message = note.userInfo?["message"] as? String
            MainActor.assumeIsolated { self?.presentSignedOut(store: store, message: message) }
        }
        if let tabs = window.rootViewController as? MainTabBarController {
            restoresLastPlace = true
            installLaunchCover(on: tabs)
        }
        window.makeKeyAndVisible()
        if let splash { splash.superview?.bringSubviewToFront(splash) }
        #if DEBUG
        BadgeCelebration.runLaunchDemoIfRequested(in: window)
        LiftFormViewController.runLaunchDemoIfRequested(in: window)
        PlateEditor.runLaunchDemoIfRequested(in: window)
        #endif
        if let userActivity = connectionOptions.userActivities.first(where: { $0.activityType == NSUserActivityTypeBrowsingWeb }),
           let url = userActivity.webpageURL {
            FastGymLinkCenter.shared.receive(url)
        }
        for context in connectionOptions.urlContexts {
            FastGymLinkCenter.shared.receive(context.url)
        }
        if connectionOptions.shortcutItem?.type == GymCheckIn.quickActionType {
            FastGymLinkCenter.shared.receive(GymCheckIn.quickActionURL)
        }
        dispatchPendingLinkIfPossible()
        // Let UIKit finish installing the destination and its safe-area layout.
        Task { @MainActor [weak self] in self?.revealLaunchIfReady() }
    }

    /// Covers freshly created tabs while UIKit installs the first screen.
    private func installLaunchCover(on tabs: MainTabBarController) {
        guard let window else { return }
        let splash = LaunchSplashView(frame: window.bounds)
        splash.translatesAutoresizingMaskIntoConstraints = false
        tabs.view.addSubview(splash)
        NSLayoutConstraint.activate([
            splash.leadingAnchor.constraint(equalTo: tabs.view.leadingAnchor),
            splash.trailingAnchor.constraint(equalTo: tabs.view.trailingAnchor),
            splash.topAnchor.constraint(equalTo: tabs.view.topAnchor),
            splash.bottomAnchor.constraint(equalTo: tabs.view.bottomAnchor),
        ])
        self.splash = splash
        revealingLaunch = false
        tabs.onFirstAppearance = { [weak self] in self?.revealLaunchIfReady() }
    }

    /// Called after an in-app sign-in. Crossfades to the signed-in tabs under the same
    /// launch cover as a cold start while the tabs are installed.
    func presentSignedIn(_ tabs: MainTabBarController) {
        guard let window else { return }
        installLaunchCover(on: tabs)
        UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve) {
            window.rootViewController = tabs
        }
        if let splash { splash.superview?.bringSubviewToFront(splash) }
        dispatchPendingLinkIfPossible()
    }

    /// The session could not be renewed: back to the login screen, saying why.
    private func presentSignedOut(store: GymStore?, message: String?) {
        guard let window, let tabs = window.rootViewController as? MainTabBarController, tabs.store === store else { return }
        splash = nil
        tabs.dismiss(animated: false)
        UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve) {
            window.rootViewController = AuthViewController.makeRoot(notice: message)
        }
    }

    func refreshLanguage() {
        guard let window, window.rootViewController is MainTabBarController else { return }
        let tabs = MainTabBarController(store: .shared)
        tabs.select(.profile)
        window.rootViewController = tabs
    }

    private func revealLaunchIfReady() {
        guard let splash, !revealingLaunch,
              let tabs = window?.rootViewController as? MainTabBarController,
              tabs.hasAppeared else { return }
        revealingLaunch = true
        if tabs.store.phase == .ready {
            let live = tabs.store.session != nil
            let place = lastPlaceToRestore(in: tabs, workoutIsLive: live)
            if let place, place.tab != MainTabBarController.Tab.home.rawValue || !place.screens.isEmpty {
                restoresLastPlace = false
                UIView.performWithoutAnimation { tabs.restore(place) }
                // A restored sheet sits above the tabs; keep the splash over it too.
                if tabs.presentedViewController != nil, let window {
                    splash.removeFromSuperview()
                    splash.translatesAutoresizingMaskIntoConstraints = true
                    splash.frame = window.bounds
                    splash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                    window.addSubview(splash)
                }
            } else if live, place == nil, FastGymLinkCenter.shared.pending == nil,
                      tabs.selectedIndex == MainTabBarController.Tab.home.rawValue {
                UIView.performWithoutAnimation { tabs.home.openWorkout(animated: false) }
            }
        }
        restoresLastPlace = false
        // A nonanimated navigation change still installs child views on the
        // next main-loop pass. Keep them covered until that layout commits.
        DispatchQueue.main.async { [weak self] in
            self?.finishLaunchReveal(tabs: tabs, splash: splash)
        }
    }

    /// The saved place this launch should reopen, if any. A link that opened the app wins.
    private func lastPlaceToRestore(in tabs: MainTabBarController, workoutIsLive: Bool) -> LastPlace? {
        guard restoresLastPlace, FastGymLinkCenter.shared.pending == nil,
              let place = LastPlace.load(),
              place.shouldRestore(account: tabs.store.accountCacheKey, workoutIsLive: workoutIsLive) else { return nil }
        return place
    }

    func sceneWillResignActive(_ scene: UIScene) {
        GymCheckIn.updateQuickAction()
        // Under the splash nothing has been restored yet; keep the older record.
        guard splash == nil, let tabs = window?.rootViewController as? MainTabBarController,
              let account = tabs.store.accountCacheKey else { return }
        let current = tabs.currentPlace()
        LastPlace(account: account, tab: current.tab, screens: current.screens, savedAt: Date()).save()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        WorkoutReminders.shared.appBecameActive()
        guard splash == nil, let tabs = window?.rootViewController as? MainTabBarController else { return }
        tabs.offerTrainingSetupIfPending()
    }

    func finishLaunchReveal(tabs: MainTabBarController, splash: LaunchSplashView) {
        UIView.performWithoutAnimation {
            window?.layoutIfNeeded()
            tabs.view.layoutIfNeeded()
            tabs.presentedViewController?.view.layoutIfNeeded()
            if let navigation = tabs.selectedViewController as? UINavigationController {
                navigation.view.layoutIfNeeded()
                navigation.topViewController?.view.layoutIfNeeded()
                (navigation.topViewController as? SessionViewController)?.prepareForLaunchReveal()
            }
            // UIKit owns the glass and bar layers below this view. Cancelling
            // their animations can strand materials with a missing background.
            splash.removeFromSuperview()
        }
        self.splash = nil
        dispatchPendingLinkIfPossible()
        tabs.offerTrainingSetupIfPending()
        if !UIAccessibility.isReduceMotionEnabled {
            // Animate only presentation-layer translation. UIKit layout and
            // safe-area changes must never become part of the launch animation.
            let slide = CABasicAnimation(keyPath: "transform.translation.y")
            slide.fromValue = 8
            slide.toValue = 0
            slide.duration = 0.18
            slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
            tabs.view.layer.add(slide, forKey: "launchReveal")
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts {
            FastGymLinkCenter.shared.receive(context.url)
        }
        dispatchPendingLinkIfPossible()
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        guard shortcutItem.type == GymCheckIn.quickActionType else { completionHandler(false); return }
        FastGymLinkCenter.shared.receive(GymCheckIn.quickActionURL)
        dispatchPendingLinkIfPossible()
        completionHandler(true)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = userActivity.webpageURL else { return }
        FastGymLinkCenter.shared.receive(url)
        dispatchPendingLinkIfPossible()
    }

    private func dispatchPendingLinkIfPossible() {
        if let tabs = window?.rootViewController as? MainTabBarController {
            guard splash == nil, tabs.hasAppeared else { return }
            if let destination = FastGymLinkCenter.shared.takePending() {
                tabs.handleLink(destination)
            }
        } else if let top = (window?.rootViewController as? UINavigationController)?.topViewController ?? window?.rootViewController,
                  let auth = top as? AuthViewController {
            if FastGymLinkCenter.shared.pending == .policies {
                _ = FastGymLinkCenter.shared.takePending()
                let nav = UINavigationController(rootViewController: PoliciesViewController())
                nav.modalPresentationStyle = .pageSheet
                auth.present(nav, animated: true)
            }
        }
    }
}
