import UIKit
import SwiftUI

/// SGym's three tabs in UIKit: Home, Coach chat and Profile & Settings,
/// switched by a compact segmented menu that floats at the bottom.
/// Screens pushed with `hidesBottomBarWhenPushed` hide the menu (the workout, …).
/// On iPhone Duo the system tab bar replaces the menu.
final class MainTabBarController: UIViewController {
    enum Tab: Int { case home, coach, profile }

    let store: GymStore
    let home: HomeViewController
    private let profile: ProfileViewController
    let viewControllers: [TabNavigationController]
    private(set) var selectedIndex = Tab.home.rawValue
    var selectedViewController: UIViewController? { viewControllers[selectedIndex] }
    private let menu = CompactTabMenu(items: [
        .init(title: AppLanguage.text("Home"), image: CompactTabMenu.icon(HomeTabIcon.image, fit: 20)),
        .init(title: AppLanguage.text("Coach"), image: CompactTabMenu.icon(UIImage(systemName: "message.fill"), fit: 22)),
        .init(title: AppLanguage.text("Profile"), image: CompactTabMenu.icon(UIImage(systemName: "person.crop.circle.fill"), fit: 20)),
    ])
    /// The system tab bar, used instead of the menu on iPhone Duo.
    private var nativeTabs: UITabBarController?
    private var aiObserver: NSObjectProtocol?
    /// The child on screen, which gets appearance calls and drives the status bar.
    private var activeChild: UIViewController? { nativeTabs ?? selectedViewController }
    /// Coach hides the menu while its chat scrolls down.
    private(set) var isMenuHiddenByScroll = false
    /// How far the menu reaches above the bottom safe area; tab screens get it as extra inset.
    private var menuInset: CGFloat = CompactTabMenu.height
    private(set) var hasAppeared = false
    private enum Appearance { case hidden, appearing, visible }
    /// Where this screen is between its appearance calls, so a child swapped
    /// in mid-transition gets the same ones.
    private var appearance = Appearance.hidden
    var onFirstAppearance: (() -> Void)?
    private var checkedTrainingSetup = false
    private var checkingTrainingSetup = false

    init(store: GymStore) {
        self.store = store
        home = HomeViewController(store: store)
        profile = ProfileViewController(store: store)

        let homeNavigation = TabNavigationController(rootViewController: home)
        homeNavigation.navigationBar.prefersLargeTitles = true

        // Coach builds its chat only when the tab is first opened, once the account is known.
        let coachNavigation = TabNavigationController()
        coachNavigation.hidesMenuOnPush = true
        coachNavigation.makeRoot = { [store] in CoachViewController(store: store) }

        let profileNavigation = TabNavigationController(rootViewController: profile)
        profileNavigation.navigationBar.prefersLargeTitles = true
        profileNavigation.navigationBar.isTranslucent = true
        let softHeader = UINavigationBarAppearance()
        if #available(iOS 26.0, *) {
            // No bar background, so the table's soft top edge effect fades content under the title.
            softHeader.configureWithTransparentBackground()
        } else {
            softHeader.configureWithDefaultBackground()
            softHeader.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
            softHeader.backgroundColor = Theme.pageBackground.withAlphaComponent(0.72)
            softHeader.shadowColor = .clear
        }
        profileNavigation.navigationBar.standardAppearance = softHeader
        profileNavigation.navigationBar.scrollEdgeAppearance = softHeader
        profileNavigation.navigationBar.compactAppearance = softHeader

        viewControllers = [homeNavigation, coachNavigation, profileNavigation]
        super.init(nibName: nil, bundle: nil)
        profile.workout = { [weak self] in self?.home.workout }
        profile.onImportData = { [weak self] in self?.openWorkoutImport() }
        profile.onTrainingSetup = { [weak self] in self?.presentTrainingSetup() }
        profile.onAISettingsChanged = { [weak self] in self?.updateAIVisibility() }
        aiObserver = NotificationCenter.default.addObserver(forName: AISettings.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateAIVisibility() }
        }
        for navigation in viewControllers {
            navigation.onStackChange = { [weak self, weak navigation] animated in
                guard let self, let navigation else { return }
                self.stackChanged(navigation, animated: animated)
            }
        }
    }

    required init?(coder: NSCoder) { nil }

    // The selected tab gets appearance calls; hidden tabs don't.
    override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }
    override var childForStatusBarStyle: UIViewController? { activeChild }
    override var childForStatusBarHidden: UIViewController? { activeChild }
    override var childForHomeIndicatorAutoHidden: UIViewController? { activeChild }
    override var childForScreenEdgesDeferringSystemGestures: UIViewController? { activeChild }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        menu.translatesAutoresizingMaskIntoConstraints = false
        menu.onSelect = { [weak self] index in self?.menuSelected(index) }
        view.addSubview(menu)
        // The menu sits low, partly over the home indicator area like the
        // system bar did, but always clear of the screen edge.
        let low = menu.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: 8)
        low.priority = .defaultHigh
        NSLayoutConstraint.activate([
            menu.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            menu.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -12),
            low,
        ])
        updateAIVisibility()
        if Self.usesNativeTabs(traitCollection) || Self.usesNativeTabs(connectedSceneTraits) {
            installNativeTabs()
        } else {
            install(viewControllers[selectedIndex])
        }
        menu.select(selectedIndex, animated: false)
        // A scene can report its bar edge only once its window is up.
        if #available(iOS 27.1, *) {
            registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) { (self: Self, _: UITraitCollection) in
                if Self.usesNativeTabs(self.traitCollection) { self.installNativeTabs() }
            }
        }
        // Load the profile early; the Profile screen refreshes it on open.
        profile.loadProfile()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard nativeTabs == nil else { return }
        // Measure without the hide transform, so a hidden menu keeps its room.
        let menuTop = menu.center.y - menu.bounds.height / 2
        let inset = max(0, (view.bounds.maxY - view.safeAreaInsets.bottom) - menuTop)
        guard abs(inset - menuInset) > 0.5 else { return }
        menuInset = inset
        viewControllers.forEach(applyInsets)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        appearance = .appearing
        activeChild?.beginAppearanceTransition(true, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appearance = .visible
        activeChild?.endAppearanceTransition()
        guard !hasAppeared else {
            if let destination = FastGymLinkCenter.shared.takePending() {
                handleLink(destination)
            }
            return
        }
        hasAppeared = true
        onFirstAppearance?()
        onFirstAppearance = nil
        if let destination = FastGymLinkCenter.shared.takePending() {
            handleLink(destination)
        }
    }

    /// Profile's data import opens as a focused, standalone workflow.
    func openWorkoutImport() {
        let navigation = viewControllers[Tab.profile.rawValue]
        let openCoach: (() -> Void)? = AISettings.enabled ? { [weak self] in
            guard let self else { return }
            self.select(.coach)
            let coachNavigation = self.viewControllers[Tab.coach.rawValue]
            coachNavigation.loadViewIfNeeded()
            coachNavigation.popToRootViewController(animated: false)
            (coachNavigation.viewControllers.first as? CoachViewController)?.startImport()
        } : nil
        navigation.pushViewController(WorkoutImportViewController(store: store, openCoach: openCoach), animated: true)
    }

    private var canOfferTrainingSetup: Bool {
        AISettings.enabled && hasAppeared && view.window != nil && presentedViewController == nil &&
            FastGymLinkCenter.shared.pending == nil && selectedIndex == Tab.home.rawValue &&
            viewControllers[Tab.home.rawValue].topViewController === home &&
            store.session == nil
    }

    func offerTrainingSetupIfPending() {
        guard !checkedTrainingSetup, !checkingTrainingSetup, canOfferTrainingSetup else { return }
        checkingTrainingSetup = true
        Task {
            defer { checkingTrainingSetup = false }
            do {
                let snapshot: TrainingSetupSnapshot? = try await store.featureQuery("coachMemory:trainingSetup")
                guard canOfferTrainingSetup else { return }
                checkedTrainingSetup = true
                if let snapshot, snapshot.pending { presentTrainingSetup(snapshot: snapshot) }
            } catch {
                // A connection failure shouldn't interrupt launch. Try again on activation.
            }
        }
    }

    private func presentTrainingSetup(snapshot: TrainingSetupSnapshot? = nil) {
        guard presentedViewController == nil else { return }
        let automatic = snapshot != nil
        let host = UIHostingController<TrainingSetupView?>(rootView: nil)
        host.rootView = TrainingSetupView(store: store, automatic: automatic, initialSnapshot: snapshot) { [weak self, weak host] wantsPlan in
            guard let host, !host.isBeingDismissed else { return }
            host.dismiss(animated: true) { [weak self] in
                guard let self else { return }
                if wantsPlan {
                    openCoachTrainingPlan()
                } else if automatic {
                    select(.home)
                    viewControllers[Tab.home.rawValue].popToRootViewController(animated: false)
                }
            }
        }
        host.modalPresentationStyle = .formSheet
        host.isModalInPresentation = true
        present(host, animated: true)
    }

    private func openCoachTrainingPlan() {
        select(.coach)
        let navigation = viewControllers[Tab.coach.rawValue]
        navigation.loadViewIfNeeded()
        navigation.popToRootViewController(animated: false)
        (navigation.viewControllers.first as? CoachViewController)?.startTrainingPlan()
    }

    func handleLink(_ destination: FastGymLinkDestination) {
        // A Live Activity opens the current workout. Keep its exercise pager
        // in place when that workout is already on screen.
        if destination == .workout, case .workoutExercise = currentPlace().screens.last {
            return
        }
        if presentedViewController != nil {
            dismiss(animated: false)
        }

        switch destination {
        case .home, .dashboard:
            select(.home)
            (selectedViewController as? UINavigationController)?.popToRootViewController(animated: false)

        case .coach:
            guard AISettings.enabled else { return }
            select(.coach)
            (selectedViewController as? UINavigationController)?.popToRootViewController(animated: false)

        case .workout:
            select(.home)
            (selectedViewController as? UINavigationController)?.popToRootViewController(animated: false)
            home.openWorkout(animated: true)

        case .exercises:
            select(.home)
            let nav = viewControllers[Tab.home.rawValue]
            nav.popToRootViewController(animated: false)
            nav.pushViewController(ExercisesViewController(store: store), animated: true)

        case .exercise(let nameOrId):
            select(.home)
            let nav = viewControllers[Tab.home.rawValue]
            nav.popToRootViewController(animated: false)
            if let exercise = linkedExercise(nameOrId) {
                nav.pushViewController(ExerciseLogViewController(store: store, browsing: exercise), animated: true)
            } else {
                let library = ExercisesViewController(store: store)
                nav.pushViewController(library, animated: true)
                // A link from MCP can refer to an exercise created since the last catalog load.
                Task { [weak self, weak library] in
                    guard let self else { return }
                    await store.reloadCatalog()
                    guard let library, selectedIndex == Tab.home.rawValue, nav.topViewController === library,
                          let exercise = linkedExercise(nameOrId) else { return }
                    let detail = ExerciseLogViewController(store: store, browsing: exercise)
                    nav.setViewControllers(Array(nav.viewControllers.dropLast()) + [detail], animated: true)
                }
            }

        case .session(let id):
            select(.home)
            let nav = viewControllers[Tab.home.rawValue]
            nav.popToRootViewController(animated: false)
            if store.session?.id == id {
                home.openWorkout(animated: true)
            } else {
                nav.pushViewController(PastWorkoutViewController(store: store, id: id), animated: true)
            }

        case .plannedWorkout(let id):
            select(.home)
            let nav = viewControllers[Tab.home.rawValue]
            nav.popToRootViewController(animated: false)
            nav.pushViewController(PlannedWorkoutDetailViewController(store: store, id: id), animated: true)

        case .user(let id):
            select(.home)
            let nav = viewControllers[Tab.home.rawValue]
            nav.popToRootViewController(animated: false)
            nav.pushViewController(CommunityProfileViewController(store: store, userId: id), animated: true)

        case .policies:
            let nav = UINavigationController(rootViewController: PoliciesViewController())
            nav.modalPresentationStyle = .pageSheet
            present(nav, animated: true)

        case .gymCheckIn:
            // Coming back from the gym app lands on the live workout.
            if store.session != nil {
                select(.home)
                (selectedViewController as? UINavigationController)?.popToRootViewController(animated: false)
                home.openWorkout(animated: false)
            }
            if GymCheckIn.savedURL() == nil {
                openProfileSetting(.gymCheckIn)
            } else {
                GymCheckIn.openSaved(for: store.session, from: self)
            }
        }
    }

    func openProfileSetting(_ row: ProfileSettingRow, run: Bool = false) {
        select(.profile)
        let nav = viewControllers[Tab.profile.rawValue]
        nav.popToRootViewController(animated: false)
        profile.openSetting(row, run: run)
    }

    private func linkedExercise(_ nameOrId: String) -> CatalogExercise? {
        store.catalog.first {
            $0.id == nameOrId || $0.name.compare(nameOrId, options: .caseInsensitive) == .orderedSame
        }
    }

    // MARK: Last place

    /// The selected tab and the screens above its first one that launch can reopen.
    func currentPlace() -> (tab: Int, screens: [LastPlace.Screen]) {
        let navigation = viewControllers[selectedIndex]
        var screens: [LastPlace.Screen] = []
        for controller in navigation.viewControllers.dropFirst() {
            // A screen that can't be reopened ends the trail; the ones above it rest on it.
            guard let screen = (controller as? LastPlaceScreen)?.lastPlaceScreen else { break }
            screens.append(screen)
        }
        // The exercise sheet over the workout.
        if screens.last == .workout, navigation.topViewController === home.workout,
           let sheet = navigation.presentedViewController as? UINavigationController,
           let exercise = (sheet.viewControllers.first as? LastPlaceScreen)?.lastPlaceScreen {
            screens.append(exercise)
        }
        return (selectedIndex, screens)
    }

    /// Rebuilds a saved place at launch, under the splash. A screen that no
    /// longer exists ends the trail at the one below it.
    func restore(_ place: LastPlace) {
        guard let tab = Tab(rawValue: place.tab), tab != .coach || AISettings.enabled else { return }
        select(tab)
        let navigation = viewControllers[tab.rawValue]
        navigation.loadViewIfNeeded()
        guard let root = navigation.viewControllers.first else { return }
        var stack = [root]
        var exercise: (sessionExerciseId: String, exerciseId: String)?
        trail: for screen in place.screens {
            let controller: UIViewController
            switch screen {
            case .workout:
                guard tab == .home, store.session != nil, stack.count == 1 else { break trail }
                controller = home.workout
                controller.hidesBottomBarWhenPushed = true
            case .workoutExercise(let sessionExerciseId, let exerciseId):
                if stack.last === home.workout { exercise = (sessionExerciseId, exerciseId) }
                break trail
            case .exercises:
                controller = ExercisesViewController(store: store)
            case .exercise(let id):
                guard let found = store.catalog.first(where: { $0.id == id }) else { break trail }
                controller = ExerciseLogViewController(store: store, browsing: found)
            case .pastWorkout(let id):
                controller = PastWorkoutViewController(store: store, id: id)
            }
            if navigation.hidesMenuOnPush { controller.hidesBottomBarWhenPushed = true }
            stack.append(controller)
        }
        if stack.count > 1 { navigation.setViewControllers(stack, animated: false) }
        if let exercise {
            home.workout.restoreExercise(sessionExerciseId: exercise.sessionExerciseId, exerciseId: exercise.exerciseId)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        activeChild?.beginAppearanceTransition(false, animated: animated)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        appearance = .hidden
        activeChild?.endAppearanceTransition()
    }

    func select(_ tab: Tab) {
        guard tab != .coach || AISettings.enabled else { return }
        show(tab.rawValue)
    }

    private func updateAIVisibility() {
        if !AISettings.enabled && selectedIndex == Tab.coach.rawValue { show(Tab.home.rawValue) }
        menu.setCoachVisible(AISettings.enabled)
        if let nativeTabs, nativeTabs.viewControllers != visibleTabs {
            nativeTabs.setViewControllers(visibleTabs, animated: false)
            nativeTabs.selectedViewController = viewControllers[selectedIndex]
        }
        menu.select(selectedIndex, animated: false)
    }

    /// Hides or shows the menu for a scrolling tab screen (Coach).
    func setMenuHiddenByScroll(_ hidden: Bool, animated: Bool) {
        // The system tab bar doesn't cover the chat, so it stays.
        guard nativeTabs == nil else { return }
        guard hidden != isMenuHiddenByScroll else { return }
        isMenuHiddenByScroll = hidden
        let navigation = viewControllers[selectedIndex]
        let changes = {
            self.applyInsets(navigation)
            self.applyMenuVisibility()
            navigation.view.layoutIfNeeded()
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { return changes() }
        UIView.animate(
            withDuration: 0.24, delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction],
            animations: changes
        )
    }

    // MARK: System tab bar (iPhone Duo)

    private static func usesNativeTabs(_ traits: UITraitCollection?) -> Bool {
        guard #available(iOS 27.1, *), let traits else { return false }
        // Only iPhone Duo has an edge for a vertical bar.
        return traits.verticalBarEdge != .unspecified
    }

    private var connectedSceneTraits: UITraitCollection? {
        UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first?.traitCollection
    }

    private var visibleTabs: [UIViewController] {
        AISettings.enabled ? viewControllers : viewControllers.enumerated().filter { $0.offset != Tab.coach.rawValue }.map(\.element)
    }

    /// Moves the tabs into a system tab bar controller. It stays for the life of
    /// the app: folding the phone changes the bar's edge, not the container.
    private func installNativeTabs() {
        guard nativeTabs == nil else { return }
        let old = viewControllers[selectedIndex]
        if old.parent === self {
            if appearance != .hidden { old.beginAppearanceTransition(false, animated: false) }
            old.view.removeFromSuperview()
            if appearance != .hidden { old.endAppearanceTransition() }
        }
        for navigation in viewControllers where navigation.parent === self {
            navigation.willMove(toParent: nil)
            navigation.removeFromParent()
        }
        let icons: [(String, UIImage?)] = [
            ("Home", HomeTabIcon.image),
            ("Coach", UIImage(systemName: "message.fill")),
            ("Profile", UIImage(systemName: "person.crop.circle.fill")),
        ]
        for (navigation, icon) in zip(viewControllers, icons) {
            navigation.tabBarItem = UITabBarItem(title: AppLanguage.text(icon.0), image: icon.1, selectedImage: nil)
        }
        menu.isHidden = true
        isMenuHiddenByScroll = false
        menuInset = 0
        let tabs = UITabBarController()
        tabs.delegate = self
        tabs.setViewControllers(visibleTabs, animated: false)
        tabs.selectedViewController = old
        nativeTabs = tabs
        viewControllers.forEach(applyInsets)
        addChild(tabs)
        tabs.view.frame = view.bounds
        tabs.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if appearance != .hidden { tabs.beginAppearanceTransition(true, animated: false) }
        view.insertSubview(tabs.view, at: 0)
        // Still appearing: viewDidAppear ends it.
        if appearance == .visible { tabs.endAppearanceTransition() }
        tabs.didMove(toParent: self)
        setNeedsStatusBarAppearanceUpdate()
    }

    // MARK: Tabs

    private func menuSelected(_ index: Int) {
        let navigation = viewControllers[index]
        if index == selectedIndex {
            navigation.popToRootViewController(animated: true)
            return
        }
        show(index)
        // The Home tab always lands on Home, not a workout left on top of it.
        if navigation.viewControllers.first === home {
            navigation.popToRootViewController(animated: false)
        }
    }

    private func show(_ index: Int) {
        guard index != selectedIndex else { return }
        let old = viewControllers[selectedIndex]
        let new = viewControllers[index]
        selectedIndex = index
        isMenuHiddenByScroll = false
        guard isViewLoaded else { return }
        if let nativeTabs {
            nativeTabs.selectedViewController = new
            menu.select(index, animated: false)
            return
        }
        let onScreen = view.window != nil
        if onScreen {
            old.beginAppearanceTransition(false, animated: false)
            new.beginAppearanceTransition(true, animated: false)
        }
        old.view.removeFromSuperview()
        install(new)
        if onScreen {
            old.endAppearanceTransition()
            new.endAppearanceTransition()
        }
        menu.select(index, animated: onScreen)
        applyInsets(new)
        applyMenuVisibility()
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
    }

    private func install(_ navigation: TabNavigationController) {
        if navigation.parent == nil { addChild(navigation) }
        navigation.view.frame = view.bounds
        navigation.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(navigation.view, belowSubview: menu)
        navigation.didMove(toParent: self)
        applyInsets(navigation)
    }

    // MARK: Menu visibility

    private func stackChanged(_ navigation: TabNavigationController, animated: Bool) {
        applyInsets(navigation)
        guard navigation === selectedViewController, isViewLoaded else { return }
        if animated, let coordinator = navigation.transitionCoordinator {
            coordinator.animate(alongsideTransition: { _ in self.applyMenuVisibility() }) { _ in
                // Always reapply. A cancelled swipe restores the screen that
                // stayed, and the in-place Start session push completes without
                // committing the alongside hide, which left the menu on screen.
                // Check once more after that completion, in case UIKit drops
                // the in-flight hide and restores the menu's alpha.
                self.applyInsets(navigation)
                self.applyMenuVisibility()
                DispatchQueue.main.async { [weak self] in self?.applyMenuVisibility() }
            }
        } else {
            applyMenuVisibility()
            // UIKit can queue a push that starts during another transition, such as
            // the live workout opening at launch. It then changes the stack without
            // calling back here, so check again once the queue has run.
            DispatchQueue.main.async { [weak self] in self?.applyMenuVisibility() }
        }
    }

    /// Like UIKit's bar: a screen pushed with `hidesBottomBarWhenPushed`
    /// hides the menu for itself and everything above it.
    private static func menuAllowed(upTo index: Int, in stack: [UIViewController]) -> Bool {
        !stack.prefix(index + 1).dropFirst().contains { $0.hidesBottomBarWhenPushed }
    }

    private func applyMenuVisibility() {
        let stack = viewControllers[selectedIndex].viewControllers
        let visible = Self.menuAllowed(upTo: stack.count - 1, in: stack) && !isMenuHiddenByScroll
        menu.alpha = visible ? 1 : 0
        menu.transform = visible ? .identity : CGAffineTransform(translationX: 0, y: 16).scaledBy(x: 0.94, y: 0.94)
        menu.isUserInteractionEnabled = visible
        menu.accessibilityElementsHidden = !visible
    }

    /// True while Home / Coach / Profile can be tapped.
    var isTabMenuVisible: Bool { menu.alpha > 0.01 && menu.isUserInteractionEnabled }

    /// The menu's visibility and the content inset that clears it, from the
    /// stack as it is now. Called again when a transition finishes, because
    /// the Start session push can complete without committing the hide.
    func reconcileMenu() {
        guard isViewLoaded, viewControllers.indices.contains(selectedIndex) else { return }
        let navigation = viewControllers[selectedIndex]
        applyInsets(navigation)
        applyMenuVisibility()
    }

    /// Screens shown with the menu keep their content above it. A screen that
    /// hides the menu drops that clearance; leaving it in place lifts the
    /// workout's filter chips by the menu height as well as the search bar.
    private func applyInsets(_ navigation: TabNavigationController) {
        let stack = navigation.viewControllers
        for (index, controller) in stack.enumerated() {
            let allowed = Self.menuAllowed(upTo: index, in: stack)
            let scrolledAway = isMenuHiddenByScroll && navigation === selectedViewController && controller === stack.last
            let inset: CGFloat = allowed && !scrolledAway ? menuInset : 0
            if controller.additionalSafeAreaInsets.bottom != inset {
                controller.additionalSafeAreaInsets.bottom = inset
            }
        }
    }
}

extension MainTabBarController: UITabBarControllerDelegate {
    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        guard let index = viewControllers.firstIndex(where: { $0 === viewController }), index != selectedIndex else { return }
        selectedIndex = index
        menu.select(index, animated: false)
        applyMenuVisibility()
        // The Home tab always lands on Home, not a workout left on top of it.
        if viewControllers[index].viewControllers.first === home {
            viewControllers[index].popToRootViewController(animated: false)
        }
    }
}

/// One tab's navigation stack. Tells the tab container when screens are
/// pushed or popped, so the menu can follow.
final class TabNavigationController: UINavigationController {
    /// Builds the first screen when the tab is first shown.
    var makeRoot: (() -> UIViewController)?
    /// Coach hides the menu for every screen pushed over its chat.
    var hidesMenuOnPush = false
    var onStackChange: ((_ animated: Bool) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        if viewControllers.isEmpty, let root = makeRoot?() { setViewControllers([root], animated: false) }
        makeRoot = nil
    }

    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        if hidesMenuOnPush, !viewControllers.isEmpty { viewController.hidesBottomBarWhenPushed = true }
        super.pushViewController(viewController, animated: animated)
        onStackChange?(animated)
    }

    override func popViewController(animated: Bool) -> UIViewController? {
        let popped = super.popViewController(animated: animated)
        onStackChange?(animated)
        return popped
    }

    override func popToRootViewController(animated: Bool) -> [UIViewController]? {
        let popped = super.popToRootViewController(animated: animated)
        onStackChange?(animated)
        return popped
    }

    override func popToViewController(_ viewController: UIViewController, animated: Bool) -> [UIViewController]? {
        let popped = super.popToViewController(viewController, animated: animated)
        onStackChange?(animated)
        return popped
    }

    override func setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        super.setViewControllers(viewControllers, animated: animated)
        onStackChange?(animated)
    }
}

/// The tab switcher: the system segmented control (with its glass selection),
/// on a white track with a gray highlight for the current tab.
final class CompactTabMenu: UIView {
    struct Item {
        let title: String
        let image: UIImage?
    }

    static let height: CGFloat = 40
    private static let segmentWidth: CGFloat = 50

    var onSelect: ((Int) -> Void)?
    var selectedIndex: Int {
        let index = control.selectedSegmentIndex
        return visibleIndices.indices.contains(index) ? visibleIndices[index] : UISegmentedControl.noSegment
    }
    private let control = TabSegmentedControl()
    private var titles: [String] = []
    private var items: [Item] = []
    private var visibleIndices: [Int] = []

    /// Every icon shares one canvas, so the glyphs read as the same size.
    static let iconSize: CGFloat = 22

    /// Scales `image` to fit a `fit`-point square, centered on the shared canvas.
    /// The fit is per glyph: each shape's own padding differs.
    static func icon(_ image: UIImage?, fit: CGFloat) -> UIImage? {
        guard let image, image.size.width > 0, image.size.height > 0 else { return nil }
        let canvas = CGSize(width: iconSize, height: iconSize)
        let scale = min(fit / image.size.width, fit / image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(
                x: (canvas.width - drawn.width) / 2,
                y: (canvas.height - drawn.height) / 2,
                width: drawn.width,
                height: drawn.height
            ))
        }.withRenderingMode(.alwaysTemplate)
    }

    init(items: [Item]) {
        super.init(frame: .zero)
        self.items = items
        titles = items.map(\.title)
        visibleIndices = Array(items.indices)
        for (index, item) in items.enumerated() {
            control.insertSegment(with: item.image, at: index, animated: false)
            control.setWidth(Self.segmentWidth, forSegmentAt: index)
        }
        control.backgroundColor = .clear
        control.selectedSegmentTintColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1, alpha: 0.12)
                : UIColor(white: 0.93, alpha: 1)
        }
        // Template icons follow the title colors: black for the current tab, gray otherwise.
        control.setTitleTextAttributes([.foregroundColor: UIColor.secondaryLabel], for: .normal)
        control.setTitleTextAttributes([.foregroundColor: UIColor.label], for: .selected)
        control.selectedSegmentIndex = 0
        control.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.updateAccessibility()
            self.onSelect?(self.selectedIndex)
        }, for: .valueChanged)
        // Tapping the current tab again pops it to its first screen, like a tab bar.
        control.onReselect = { [weak self] _ in
            guard let self else { return }
            self.onSelect?(self.selectedIndex)
        }
        control.translatesAutoresizingMaskIntoConstraints = false
        addSubview(control)
        NSLayoutConstraint.activate([
            control.topAnchor.constraint(equalTo: topAnchor),
            control.bottomAnchor.constraint(equalTo: bottomAnchor),
            control.leadingAnchor.constraint(equalTo: leadingAnchor),
            control.trailingAnchor.constraint(equalTo: trailingAnchor),
            control.heightAnchor.constraint(equalToConstant: Self.height),
        ])
        // A white capsule under the glass track keeps the menu white over content.
        backgroundColor = Theme.surface
        layer.cornerRadius = Self.height / 2
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.08
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 3)
        updateAccessibility()
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).cgPath
    }

    func setCoachVisible(_ visible: Bool) {
        let desired = visible ? Array(items.indices) : Array(items.indices).filter { $0 != 1 }
        guard desired != visibleIndices else { return }
        let previous = selectedIndex
        control.removeAllSegments()
        visibleIndices = desired
        for (index, itemIndex) in desired.enumerated() {
            control.insertSegment(with: items[itemIndex].image, at: index, animated: false)
            control.setWidth(Self.segmentWidth, forSegmentAt: index)
        }
        control.selectedSegmentIndex = desired.firstIndex(of: previous) ?? 0
        updateAccessibility()
    }

    func select(_ index: Int, animated: Bool) {
        guard let index = visibleIndices.firstIndex(of: index), control.selectedSegmentIndex != index else { return }
        if animated, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.24, delay: 0, options: .curveEaseOut) {
                self.control.selectedSegmentIndex = index
                self.control.layoutIfNeeded()
            }
        } else {
            control.selectedSegmentIndex = index
        }
        updateAccessibility()
    }

    func setImage(_ image: UIImage?, at index: Int) {
        guard let position = visibleIndices.firstIndex(of: index) else { return }
        control.setImage(image, forSegmentAt: position)
        updateAccessibility()
    }

    /// Image segments have no names of their own; give each its tab's title.
    private func updateAccessibility() {
        for (index, itemIndex) in visibleIndices.enumerated() {
            control.imageForSegment(at: index)?.accessibilityLabel = titles[itemIndex]
        }
    }

    private final class TabSegmentedControl: UISegmentedControl {
        var onReselect: ((Int) -> Void)?
        private var indexAtTouchStart = UISegmentedControl.noSegment

        override func layoutSubviews() {
            super.layoutSubviews()
            // The system track is drawn by image views directly inside the
            // control, tinted light gray. Hiding them lets the menu's white
            // capsule show; the glass selection is a separate view and stays.
            // If UIKit changes this layout, the control keeps its gray track.
            for case let track as UIImageView in subviews { track.isHidden = true }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            indexAtTouchStart = selectedSegmentIndex
            super.touchesBegan(touches, with: event)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesEnded(touches, with: event)
            guard let touch = touches.first, bounds.contains(touch.location(in: self)),
                  selectedSegmentIndex == indexAtTouchStart,
                  numberOfSegments > 0 else { return }
            let tapped = Int(touch.location(in: self).x / (bounds.width / CGFloat(numberOfSegments)))
            if tapped == selectedSegmentIndex { onReselect?(tapped) }
        }
    }
}

/// SGym's 24×24 home glyph, rasterized as a template so the menu tints it.
enum HomeTabIcon {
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


/// Hides the tab menu while a tab's content scrolls down and brings it back on
/// scroll up or near the top, like SGym's chat. Direction needs 32 pt of
/// travel, and changes are ignored briefly after each slide: the menu moving
/// changes the scroll view's insets, which must not read as a reversal.
@MainActor
final class TabBarScrollHider {
    private weak var owner: UIViewController?
    private var observation: NSKeyValueObservation?
    private var lastOffset: CGFloat = 0
    private var travel: CGFloat = 0
    private var lastChange = Date.distantPast

    init(scrollView: UIScrollView, owner: UIViewController) {
        self.owner = owner
        lastOffset = scrollView.contentOffset.y
        observation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] scrollView, _ in
            MainActor.assumeIsolated { self?.scrolled(scrollView) }
        }
    }

    /// Call from `viewWillAppear`: a tab never comes back with its menu hidden.
    func reveal(animated: Bool) {
        travel = 0
        setHidden(false, animated: animated)
    }

    private var tabs: MainTabBarController? {
        sequence(first: owner, next: { $0?.parent }).lazy.compactMap { $0 as? MainTabBarController }.first
    }

    private func scrolled(_ scrollView: UIScrollView) {
        let offset = scrollView.contentOffset.y
        defer { lastOffset = offset }
        guard let tabs,
              tabs.selectedIndex == MainTabBarController.Tab.coach.rawValue,
              scrollView.isTracking || scrollView.isDecelerating,
              owner?.navigationController?.topViewController === owner else {
            travel = 0
            return
        }
        // Near the top the menu always shows.
        if offset <= -scrollView.adjustedContentInset.top + 24 {
            travel = 0
            return setHidden(false, animated: true)
        }
        guard Date().timeIntervalSince(lastChange) > 0.45 else { return }
        let delta = offset - lastOffset
        // A change of direction starts counting again.
        if (delta > 0) != (travel > 0) { travel = 0 }
        travel += delta
        guard abs(travel) >= 32 else { return }
        setHidden(travel > 0, animated: true)
        travel = 0
    }

    private func setHidden(_ hidden: Bool, animated: Bool) {
        guard let tabs, tabs.isMenuHiddenByScroll != hidden else { return }
        lastChange = Date()
        tabs.setMenuHiddenByScroll(hidden, animated: animated)
    }
}
