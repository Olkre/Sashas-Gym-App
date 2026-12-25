import UIKit
import SwiftUI

/// `home:recentSessions`: completed workouts, newest first.
struct RecentSession: Codable, Equatable {
    struct Exercise: Codable, Equatable {
        var exerciseName: String
        var exerciseType: String?
        var icon: String?
        var setCount: Int
    }

    var id: String
    var startedAt: Double
    var title: String?
    var totalSets: Int
    var exercises: [Exercise]
    var topCategoryNames: [String]

    var startedAtDate: Date { Date(timeIntervalSince1970: startedAt / 1000) }

    /// SGym's `RecentSession.titleText`.
    var titleText: String {
        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty { return title }
        let names = exercises.map { $0.exerciseName.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.map { AppLanguage.displayName($0, category: "exercise") }
        if !names.isEmpty, names.count <= 2 { return names.joined(separator: ", ") }
        // Leg and arm parts merge, and a mostly upper-body day says so.
        if let muscles = SessionTitle.text(muscles: topCategoryNames) { return muscles }
        if !names.isEmpty { return names.prefix(3).joined(separator: ", ") }
        return AppLanguage.text("Workout")
    }

    /// The exercise with the most sets stands for the workout.
    var representativeExercise: Exercise? {
        exercises.max { $0.setCount < $1.setCount }
    }
}

/// SGym's home dashboard basics: the week calendar, that week's body map and
/// the previous sessions, with Start / Continue session pinned at the bottom.
/// The live workout opens on top of it.
final class HomeViewController: UIViewController {
    private let store: GymStore
    private var observer: UUID?
    private lazy var sessionController = SessionViewController(store: store)
    /// The live workout screen (Profile switches accounts through it).
    var workout: SessionViewController { sessionController }

    private let scroll = UIScrollView()
    private var scrollToViewBottom: NSLayoutConstraint!
    private var scrollToActionBar: NSLayoutConstraint!
    private var dashboardTop: NSLayoutConstraint!
    private var columnsTrailing: NSLayoutConstraint!
    private var actionBarBottom: NSLayoutConstraint!
    private var narrowActionBar: [NSLayoutConstraint] = []
    private var wideActionBar: [NSLayoutConstraint] = []
    private var tabBarHider: TabBarScrollHider?
    /// One column, or two side by side when the screen is wide (an open iPhone Duo).
    private let columns = UIStackView()
    private let stack = UIStackView()
    private let secondStack = UIStackView()
    private let firstColumn = UIView()
    private let secondColumn = UIView()
    /// Every section in the order the person chose; the columns are filled from it.
    private var sectionOrder: [UIView] = []
    private var usesTwoColumns = false
    /// The safe width where two columns still fit the calendar comfortably.
    static let twoColumnMinimumWidth: CGFloat = 620
    private static let actionBarMaximumWidth: CGFloat = 420
    private let highlights = HomeHighlightsStripView()
    private let calendarView = HomeWeekCalendarView()
    private let mapCard = UIView()
    private let mapTitle = UILabel()
    /// Shorter for the current week, which drops the title row.
    private lazy var mapHeight = mapCard.heightAnchor.constraint(equalToConstant: 264)
    private let mapButton = UIButton(type: .system)
    private var mapHeading: HomeSectionHeader!
    private let canvas = BodyMapCanvasView()
    private lazy var mapZoom = ZoomableBodyMapView(canvas: canvas)
    private static let mapHeadingTop: CGFloat = 12
    /// This week's targets, the same tiles as the live workout's overview.
    private let goals = WeeklyGoalsView()
    private let bodyWeight = HomeBodyWeightView()
    private var bodyWeightAccount: String?
    private let community = HomeCommunitySectionView()
    private let recentExercises = HomeRecentExercisesView()
    /// Saved and Coach plans not yet started; last on the page by default.
    private let plannedWorkouts = HomePlannedWorkoutsView()
    private var planLoadTask: Task<Void, Never>?
    /// Plans just added to a workout. Their archive may still be syncing, so a
    /// reload keeps them off Home until the server stops listing them.
    private var archivedPlanIDs: Set<String> = []
    var planUndoBottomAnchor: NSLayoutYAxisAnchor { actionBar.topAnchor }
    /// Suggested first exercises; shown while no workout is live.
    private let startWith = NextExerciseRowView(adaptsToHomeTextSize: true)
    private let nextMemory = NextExerciseMemory()
    private var startWithKey = ""
    private var starterRecommendations: HomeCache.StarterRecommendations?
    private let sessionsHeader = UIView()
    private let sessionsList = UIStackView()
    private let sessionsSection = UIStackView()
    private var draggedSection: UIView?
    private var dragSnapshot: UIView?
    private var dragOffset: CGFloat = 0
    private var dragLocation: CGPoint = .zero
    private var dragOriginalOrder: [UIView] = []
    private var dragScrollLink: CADisplayLink?
    private static let homeOrderKey = "FastGym.homeSectionOrder"
    /// The day ("yyyy-MM-dd" via dayKey) the "Start with" row was hidden.
    private static let startWithHiddenKey = "FastGym.startWithHiddenDay"
    private let actionBar = SessionActionBar()

    private var summary: CalendarSummary?
    private var recent: [RecentSession]?
    private var communityActivity: [CommunityActivity]?
    /// Leaderboard ranks for the top five, shown as badges on the cards.
    private var communityRanks: [String: Int] = [:]
    /// Muscle usage per week start, from completed workouts.
    private var weekUsage: [Date: [MuscleUsage]] = [:]
    private var loadedOnce = false
    private var loading = false
    private var renderedSessionID: String??
    private var starting = false

    /// Swiped-away sessions wait 5 seconds for Undo before the server delete.
    private lazy var deletion = SessionDeletionUndo { [store] id in
        let _: Ack = try await store.featureMutation("sessions:deleteSession", args: ["sessionId": id])
    }
    private let deletionToast = UndoToast()
    /// Sits above the connection toast while both show.
    private var deletionToastBottom: NSLayoutConstraint?
    /// Offline or sync trouble, with Reload; takes no room in the page.
    private let connectionToast = UndoToast()
    /// The message whose toast was swiped away; it stays away until the message changes.
    private var dismissedConnectionMessage: String?
    private var wasOffline = false
    /// Deletions whose toast was swiped away; it stays away until a new one.
    private var dismissedDeletionIDs: Set<String> = []
    /// The sessions the rows were last built from.
    private var renderedSessions: [RecentSession]?
    private var sessionRows: [String: SwipeToDeleteRow] = [:]

    init(store: GymStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        planLoadTask?.cancel()
        if let observer { store.stopObserving(observer) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = Theme.pageBackground
        configureLayout()
        calendarView.onWeekChange = { [weak self] week in self?.showWeek(week) }
        calendarView.onOpenSession = { [weak self] id in self?.openWorkout(id) }
        calendarView.onOpenSessions = { [weak self] ids, source in self?.chooseWorkout(ids, from: source) }
        actionBar.onTap = { [weak self] in self?.startOrContinue() }
        configureDeletion()
        NotificationCenter.default.addObserver(self, selector: #selector(planDeleted(_:)), name: .workoutPlanDeleted, object: store)
        NotificationCenter.default.addObserver(self, selector: #selector(planRestored), name: .workoutPlanRestored, object: store)
        NotificationCenter.default.addObserver(self, selector: #selector(planArchived(_:)), name: .workoutPlanArchived, object: store)
        configureConnectionToast()
        observer = store.observe { [weak self] in self?.render() }
        store.bootstrap()
        // After bootstrap, which restores the signed-in account the cache belongs to.
        restoreCachedHome()
        render()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
        tabBarHider?.reveal(animated: false)
        bodyWeight.refreshUnit()
        // Back from the workout or a past session: pick up new results.
        if loadedOnce { load() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        prepareWorkoutScreen()
        #if DEBUG
        replayStreakIfAsked()
        cancelEmptyWorkoutIfAsked()
        #endif
    }

    #if DEBUG
    private static var replayedStreak = false
    /// `-FastGymStartOnLaunch` taps Start session 2.5 s after launch (a real
    /// workout start), for recording and profiling the sweep and streak badge.
    private func replayStreakIfAsked() {
        guard ProcessInfo.processInfo.arguments.contains("-FastGymStartOnLaunch"), !Self.replayedStreak else { return }
        Self.replayedStreak = true
        // `-FastGymStartDelay <seconds>` waits longer, e.g. to attach a profiler first.
        let delay = UserDefaults.standard.object(forKey: "FastGymStartDelay") as? Double ?? 2.5
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.store.session == nil else { return }
            self.startOrContinue()
        }
    }

    /// `-FastGymCancelEmptyOnLaunch` cancels a live workout that has no
    /// exercises yet (one a test start left behind).
    func cancelEmptyWorkoutIfAsked() {
        guard ProcessInfo.processInfo.arguments.contains("-FastGymCancelEmptyOnLaunch") else { return }
        Task {
            for _ in 0..<40 where store.phase != .ready { try? await Task.sleep(for: .milliseconds(250)) }
            guard let session = store.session, session.exercises.isEmpty else { return }
            try? await store.endSession()
        }
    }
    #endif

    /// Builds the workout screen while Home sits idle. The Start session
    /// sweep shows it through the colour band, and building it the first time
    /// takes over a second, which would leave the band empty that long.
    private func prepareWorkoutScreen() {
        guard !sessionController.isViewLoaded else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, let window = self.view.window, !self.sessionController.isViewLoaded else { return }
            let screen = self.sessionController.view!
            screen.frame = window.bounds
            screen.layoutIfNeeded()
            self.sessionController.prewarmList(in: window)
        }
    }

    /// Shows the live workout (used by the `fastgym://workout` link too).
    func openWorkout(animated: Bool) {
        guard let navigation = navigationController else { return }
        guard store.session != nil else {
            navigation.popToRootViewController(animated: false)
            return
        }
        sessionController.hidesBottomBarWhenPushed = true
        if navigation.viewControllers.contains(sessionController) {
            navigation.popToViewController(sessionController, animated: animated)
        } else {
            navigation.popToRootViewController(animated: false)
            navigation.pushViewController(sessionController, animated: animated)
        }
    }

    // MARK: Layout

    private func configureLayout() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.showsVerticalScrollIndicator = false
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in self?.pullToRefresh() }, for: .valueChanged)
        scroll.refreshControl = refresh
        tabBarHider = TabBarScrollHider(scrollView: scroll, owner: self)
        view.addSubview(scroll)

        columns.axis = .horizontal
        columns.alignment = .top
        columns.distribution = .fillEqually
        columns.spacing = HomeSpacing.columnGap
        columns.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(columns)
        for (column, content) in [(firstColumn, stack), (secondColumn, secondStack)] {
            content.axis = .vertical
            content.spacing = HomeSpacing.sectionGap
            content.translatesAutoresizingMaskIntoConstraints = false
            column.addSubview(content)
            NSLayoutConstraint.activate([
                content.topAnchor.constraint(equalTo: column.topAnchor),
                content.bottomAnchor.constraint(equalTo: column.bottomAnchor),
                content.leadingAnchor.constraint(equalTo: column.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            ])
            columns.addArrangedSubview(column)
        }
        secondColumn.isHidden = true

        // Streak and totals lead the page, as in SGym; shown once the calendar loads.
        highlights.isHidden = true
        stack.addArrangedSubview(highlights)

        calendarView.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(calendarView)

        // Tapping a suggestion starts a workout with that exercise in it.
        startWith.margin = 0
        startWith.overhang = HomeSpacing.pageInset
        startWith.isHidden = true
        startWith.onPick = { [weak self] exercise in self?.startOrContinue(adding: exercise.id) }
        // Narrow enough that two and a bit cards show, hinting the row scrolls.
        startWith.fixedCardWidth = 200
        startWith.onHideRow = { [weak self] in
            guard let self else { return }
            UserDefaults.standard.set(HomeWeekCalendarView.dayKey.string(from: Date()), forKey: Self.startWithHiddenKey)
            UIView.animate(withDuration: 0.25) {
                self.startWith.isHidden = true
                self.startWith.alpha = 0
            } completion: { _ in self.startWith.alpha = 1 }
        }
        startWith.onDismiss = { [weak self] item in
            guard let self else { return }
            self.nextMemory.dismiss(item.exerciseId, after: nil)
            self.render()
        }
        stack.addArrangedSubview(startWith)

        configureMapCard()
        stack.addArrangedSubview(mapCard)

        bodyWeight.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.navigationController?.pushViewController(UIHostingController(rootView: BodyWeightView(store: self.store)), animated: true)
        }, for: .touchUpInside)
        bodyWeight.onLog = { [weak self] in self?.logBodyWeight() }
        stack.addArrangedSubview(bodyWeight)

        // Hidden until the targets load.
        goals.isHidden = true
        goals.adaptsToHomeTextSize = true
        goals.onSelectItem = { [weak self] item in self?.openTarget(item) }
        goals.onEdit = { [weak self] in self?.editWeeklyTargets() }
        stack.addArrangedSubview(goals)

        community.onOpenProfile = { [weak self] item in self?.openProfile(item) }
        community.onOpenFeed = { [weak self] in self?.openCommunityFeed() }
        stack.addArrangedSubview(community)

        // SGym's Recent Exercises row, between Community Activity and Previous sessions.
        recentExercises.onOpen = { [weak self] exercise in self?.openExercise(exercise) }
        recentExercises.onViewAll = { [weak self] in self?.openExercises() }
        recentExercises.onCreate = { [weak self] in self?.createExercise() }
        stack.addArrangedSubview(recentExercises)

        configureSessionsHeader()
        sessionsSection.axis = .vertical
        sessionsSection.spacing = HomeSpacing.itemGap
        sessionsSection.addArrangedSubview(sessionsHeader)
        sessionsList.axis = .vertical
        sessionsList.spacing = HomeSpacing.itemGap
        sessionsSection.addArrangedSubview(sessionsList)
        stack.addArrangedSubview(sessionsSection)

        plannedWorkouts.onOpen = { [weak self] plan in self?.openPlan(plan.id) }
        plannedWorkouts.onUse = { [weak self] plan in self?.usePlan(plan) }
        plannedWorkouts.onDelete = { [weak self] plan in
            guard let self else { return }
            PlanDeletion.confirm(id: plan.id, title: plan.title, store: store, from: self)
        }
        plannedWorkouts.onViewAll = { [weak self] in self?.openLibrary(plans: true) }
        plannedWorkouts.onCreate = { [weak self] in self?.createPlan() }
        plannedWorkouts.onPlanWithCoach = { [weak self] in self?.planWithCoach() }
        plannedWorkouts.catalogEntry = { [weak self] id, name in
            guard let catalog = self?.store.catalog else { return nil }
            if let id, let match = catalog.first(where: { $0.id == id }) { return match }
            let key = name.trimmingCharacters(in: .whitespaces).lowercased()
            return catalog.first { $0.name.lowercased() == key }
        }
        stack.addArrangedSubview(plannedWorkouts)
        configureSectionReordering()

        actionBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(actionBar)

        scrollToViewBottom = scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        scrollToActionBar = scroll.bottomAnchor.constraint(equalTo: actionBar.topAnchor)
        dashboardTop = columns.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor)
        columnsTrailing = columns.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -HomeSpacing.pageInset)
        actionBarBottom = actionBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -HomeSpacing.actionBottomInset)
        // Side by side, the button lines up with the second column and covers only that one.
        wideActionBar = [
            actionBar.leadingAnchor.constraint(equalTo: secondColumn.leadingAnchor),
            actionBar.trailingAnchor.constraint(equalTo: secondColumn.trailingAnchor),
        ]
        // As wide as the page allows, up to the limit below.
        let actionBarWidth = actionBar.widthAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.widthAnchor, constant: -2 * HomeSpacing.pageInset)
        actionBarWidth.priority = .defaultHigh
        narrowActionBar = [
            actionBar.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            actionBar.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: HomeSpacing.pageInset),
            actionBar.widthAnchor.constraint(lessThanOrEqualToConstant: Self.actionBarMaximumWidth),
            actionBarWidth,
        ]
        NSLayoutConstraint.activate(narrowActionBar + [
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dashboardTop,
            // The safe area also keeps content clear of a bar on the screen's side.
            columns.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: HomeSpacing.pageInset),
            columnsTrailing,
            columns.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -HomeSpacing.contentBottomClearance),
            actionBarBottom,
        ])
        updateScrollBoundary()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (home: HomeViewController, _) in
            home.updateScrollBoundary()
        }
    }

    private func updateScrollBoundary() {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        NSLayoutConstraint.deactivate([stacked ? scrollToViewBottom : scrollToActionBar])
        NSLayoutConstraint.activate([stacked ? scrollToActionBar : scrollToViewBottom])
        updateDashboardTop()
    }

    /// Content tucks up under a navigation bar's empty space. With no bar above
    /// it, as on iPhone Duo's inner screen, it keeps a gap from the screen edge.
    private func updateDashboardTop() {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let safeArea = view.safeAreaInsets
        // Two columns keep the same distance from the top, left and bottom edges.
        let top: CGFloat = usesTwoColumns ? HomeSpacing.pageInset - safeArea.top : safeArea.top < 40 ? 20 : stacked ? 8 : -24
        if dashboardTop.constant != top { dashboardTop.constant = top }
        // Nothing is below the button when the tab bar is on the screen's side.
        let sideBar = safeArea.top < 40 && safeArea.right > 40
        let bottom = usesTwoColumns || sideBar ? safeArea.bottom - HomeSpacing.pageInset : -HomeSpacing.actionBottomInset
        if actionBarBottom.constant != bottom { actionBarBottom.constant = bottom }
    }

    // Each identifier remains stable as sections are added in future releases.
    private var homeSections: [(String, UIView)] {
        [("highlights", highlights), ("calendar", calendarView), ("startWith", startWith), ("bodyMap", mapCard), ("bodyWeight", bodyWeight),
         ("goals", goals), ("community", community), ("recentExercises", recentExercises),
         ("sessions", sessionsSection), ("plannedWorkouts", plannedWorkouts)]
    }

    private func configureSectionReordering() {
        let sections = homeSections
        let saved = UserDefaults.standard.stringArray(forKey: Self.homeOrderKey) ?? []
        var ordered = saved.compactMap { id in sections.first { $0.0 == id }?.1 }
        // A section added after the order was saved takes its default place, not the end.
        if !saved.isEmpty {
            for (index, section) in sections.enumerated() where !saved.contains(section.0) {
                ordered.insert(section.1, at: min(index, ordered.count))
            }
        }
        var seen = Set<ObjectIdentifier>()
        sectionOrder = (ordered + sections.map(\.1)).filter { seen.insert(ObjectIdentifier($0)).inserted }
        placeSections()
        for (_, section) in sections {
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(reorderSection(_:)))
            hold.minimumPressDuration = 0.5
            section.addGestureRecognizer(hold)
        }
    }

    /// Side by side, this week and what's planned are on the left; the rest is on the right.
    private func isInSecondColumn(_ section: UIView) -> Bool {
        ![highlights, calendarView, mapCard, goals, plannedWorkouts].contains { $0 === section }
    }

    /// Fills the columns from `sectionOrder`, which also orders each column.
    private func placeSections() {
        for section in sectionOrder {
            (section.superview as? UIStackView)?.removeArrangedSubview(section)
        }
        for section in sectionOrder {
            (usesTwoColumns && isInSecondColumn(section) ? secondStack : stack).addArrangedSubview(section)
        }
        applyHomeCardSpacing()
    }

    /// Opening or closing the iPhone Duo changes the width while Home is on screen.
    private func updateColumns() {
        let wide = view.safeAreaLayoutGuide.layoutFrame.width >= Self.twoColumnMinimumWidth
            && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        // A drag in progress keeps its columns until it ends.
        guard wide != usesTwoColumns, draggedSection == nil else { return }
        usesTwoColumns = wide
        secondColumn.isHidden = !wide
        startWith.fitsColumn = wide
        startWith.overhang = wide ? 0 : HomeSpacing.pageInset
        community.fitsColumn = wide
        recentExercises.fitsColumn = wide
        // The side bar already has room around it.
        columnsTrailing.constant = -(wide ? HomeSpacing.cardGap : HomeSpacing.pageInset)
        NSLayoutConstraint.deactivate(wide ? narrowActionBar : wideActionBar)
        NSLayoutConstraint.activate(wide ? wideActionBar : narrowActionBar)
        updateDashboardTop()
        placeSections()
        view.setNeedsLayout()
    }

    private func applyHomeCardSpacing() {
        for content in [stack, secondStack] {
            for section in content.arrangedSubviews {
                content.setCustomSpacing(section === highlights || section === calendarView
                    ? HomeSpacing.cardGap : usesTwoColumns ? HomeSpacing.columnGap : HomeSpacing.sectionGap, after: section)
            }
        }
    }

    @objc private func reorderSection(_ gesture: UILongPressGestureRecognizer) {
        guard let section = gesture.view else { return }
        dragLocation = gesture.location(in: view)
        switch gesture.state {
        case .began:
            guard draggedSection == nil, let snapshot = section.snapshotView(afterScreenUpdates: false) else { return }
            dragOriginalOrder = sectionOrder
            draggedSection = section
            let frame = section.convert(section.bounds, to: view)
            snapshot.frame = frame
            dragOffset = dragLocation.y - frame.midY
            snapshot.layer.shadowColor = UIColor.black.cgColor
            snapshot.layer.shadowOpacity = 0.18
            snapshot.layer.shadowRadius = 14
            snapshot.layer.shadowOffset = CGSize(width: 0, height: 6)
            view.addSubview(snapshot)
            dragSnapshot = snapshot
            section.alpha = 0.15
            scroll.isScrollEnabled = false
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(withDuration: 0.2) { snapshot.transform = CGAffineTransform(scaleX: 1.02, y: 1.02) }
            }
            let link = CADisplayLink(target: self, selector: #selector(scrollDuringSectionDrag))
            link.add(to: .main, forMode: .common)
            dragScrollLink = link
        case .changed:
            updateSectionDrag()
        case .ended, .cancelled, .failed:
            guard draggedSection === section else { return }
            dragScrollLink?.invalidate()
            dragScrollLink = nil
            scroll.isScrollEnabled = true
            if gesture.state != .ended {
                sectionOrder = dragOriginalOrder
            } else {
                let ids = sectionOrder.compactMap { item in homeSections.first { $0.1 === item }?.0 }
                UserDefaults.standard.set(ids, forKey: Self.homeOrderKey)
            }
            placeSections()
            view.layoutIfNeeded()
            let destination = section.convert(section.bounds, to: view)
            let snapshot = dragSnapshot
            draggedSection = nil
            dragSnapshot = nil
            view.setNeedsLayout()
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2, animations: {
                snapshot?.transform = .identity
                snapshot?.frame = destination
            }, completion: { _ in
                section.alpha = 1
                snapshot?.removeFromSuperview()
            })
        default: break
        }
    }

    private func updateSectionDrag() {
        guard let section = draggedSection, let snapshot = dragSnapshot else { return }
        snapshot.center.y = dragLocation.y - dragOffset
        if usesTwoColumns {
            snapshot.center.x = dragLocation.x
            return swapSectionUnderFinger(section)
        }
        let center = stack.convert(CGPoint(x: snapshot.center.x, y: snapshot.center.y), from: view).y
        let candidates = sectionOrder.filter { $0 !== section && !$0.isHidden }
        guard let target = candidates.first(where: { center < $0.frame.midY }) ?? candidates.last,
              let current = sectionOrder.firstIndex(of: section),
              let targetIndex = sectionOrder.firstIndex(of: target) else { return }
        let insertAt = center < target.frame.midY ? targetIndex : targetIndex + 1
        let adjusted = insertAt > current ? insertAt - 1 : insertAt
        guard adjusted != current else { return }
        sectionOrder.remove(at: current)
        sectionOrder.insert(section, at: adjusted)
        sectionsMoved()
    }

    /// Two columns trade places one for one, so the other sections stay put.
    private func swapSectionUnderFinger(_ section: UIView) {
        guard let current = sectionOrder.firstIndex(of: section),
              let target = sectionOrder.firstIndex(where: { item in
                  guard item !== section, !item.isHidden, isInSecondColumn(item) == isInSecondColumn(section) else { return false }
                  // Only its middle counts, so a swap doesn't immediately swap back.
                  let frame = item.convert(item.bounds, to: view)
                  return frame.insetBy(dx: 0, dy: frame.height / 4).contains(dragLocation)
              }) else { return }
        sectionOrder.swapAt(current, target)
        sectionsMoved()
    }

    private func sectionsMoved() {
        placeSections()
        UISelectionFeedbackGenerator().selectionChanged()
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.view.layoutIfNeeded()
        }
    }

    @objc private func scrollDuringSectionDrag() {
        guard draggedSection != nil else { return }
        let top = view.safeAreaInsets.top + 60
        let bottom = actionBar.frame.minY - 20
        let velocity: CGFloat
        if dragLocation.y < top { velocity = -min(12, (top - dragLocation.y) * 0.2) }
        else if dragLocation.y > bottom { velocity = min(12, (dragLocation.y - bottom) * 0.2) }
        else { return }
        let minY = -scroll.adjustedContentInset.top
        let maxY = max(minY, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        scroll.contentOffset.y = min(maxY, max(minY, scroll.contentOffset.y + velocity))
        updateSectionDrag()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateDashboardTop()
        updateColumns()
        updateMapHeadingHeight()
        // Reserve the part of the action bar overlap that UIKit's automatic inset doesn't cover.
        let automaticInset = scroll.adjustedContentInset.bottom - scroll.contentInset.bottom
        let inset = max(0, scroll.frame.maxY - actionBar.frame.minY - automaticInset)
        if abs(scroll.contentInset.bottom - inset) > 0.5 {
            scroll.contentInset.bottom = inset
            scroll.verticalScrollIndicatorInsets.bottom = inset
        }
    }

    private func configureMapCard() {
        mapCard.backgroundColor = Theme.surface
        mapCard.layer.cornerRadius = 24
        mapCard.layer.cornerCurve = .continuous
        mapCard.clipsToBounds = true
        mapCard.translatesAutoresizingMaskIntoConstraints = false

        mapTitle.font = .preferredFont(forTextStyle: .headline)
        mapTitle.accessibilityTraits = .header

        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .gray()
        }
        configuration.cornerStyle = .capsule
        configuration.title = AppLanguage.text("This week")
        configuration.image = UIImage(systemName: "arrow.uturn.backward")
        configuration.imagePadding = 6
        configuration.baseForegroundColor = .label
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
            return attributes
        }
        mapButton.configuration = configuration
        mapButton.accessibilityLabel = AppLanguage.text("Show this week")
        mapButton.addAction(UIAction { [weak self] _ in self?.calendarView.jumpToCurrentWeek() }, for: .touchUpInside)
        mapHeading = HomeSectionHeader(title: mapTitle, actions: mapButton)
        mapHeading.translatesAutoresizingMaskIntoConstraints = false
        mapCard.addSubview(mapHeading)

        canvas.isAccessibilityElement = true
        canvas.accessibilityTraits = .image
        // A little room at rest; zooming still uses the whole card.
        canvas.fill = 0.94
        // Keeps the figures below the title laid over the map.
        canvas.contentInsets = UIEdgeInsets(top: 40, left: 0, bottom: 8, right: 0)
        mapZoom.translatesAutoresizingMaskIntoConstraints = false
        mapCard.insertSubview(mapZoom, at: 0)
        mapZoom.onRegionTap = { [weak self] id in self?.showMuscle(id) }
        canvas.setRegionActions { [weak self] id in self?.showMuscle(id) }

        NSLayoutConstraint.activate([
            mapHeight,
            mapHeading.topAnchor.constraint(equalTo: mapCard.topAnchor, constant: Self.mapHeadingTop),
            mapHeading.leadingAnchor.constraint(equalTo: mapCard.leadingAnchor, constant: HomeSpacing.pageInset),
            mapHeading.trailingAnchor.constraint(equalTo: mapCard.trailingAnchor, constant: -HomeSpacing.pageInset),
            // The map fills the whole card; the title and button float over it.
            mapZoom.topAnchor.constraint(equalTo: mapCard.topAnchor),
            mapZoom.leadingAnchor.constraint(equalTo: mapCard.leadingAnchor),
            mapZoom.trailingAnchor.constraint(equalTo: mapCard.trailingAnchor),
            mapZoom.bottomAnchor.constraint(equalTo: mapCard.bottomAnchor),
        ])
    }

    private func configureSessionsHeader() {
        let title = UILabel()
        title.text = AppLanguage.text("Previous sessions")
        title.font = .preferredFont(forTextStyle: .headline)
        title.accessibilityTraits = .header

        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .gray()
        }
        configuration.cornerStyle = .capsule
        configuration.title = AppLanguage.text("View all")
        configuration.baseForegroundColor = .label
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
            return attributes
        }
        let viewAll = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.openLibrary(plans: false) })
        sessionsHeader.pin(HomeSectionHeader(title: title, actions: viewAll))
    }

    // MARK: Data

    private func render() {
        updateConnectionToast()
        navigationItem.rightBarButtonItems?.first?.isHidden = store.session != nil
        actionBar.update(session: store.session, phase: store.phase, starting: starting)
        plannedWorkouts.sessionActive = store.session != nil
        renderGoals()
        recentExercises.update(catalog: store.catalog, lastUsed: store.lastUsed)
        renderStartWith()

        guard store.phase == .ready else { return }
        // Load once signed in, and again whenever a workout starts or ends.
        let sessionID = store.session?.id
        if !loadedOnce || renderedSessionID != .some(sessionID) {
            let ended = loadedOnce && sessionID == nil
            renderedSessionID = .some(sessionID)
            if !loadedOnce || ended { load() }
        }
    }

    private var canShowStartWith: Bool {
        // The header's close button hides the row until tomorrow.
        let hiddenToday = UserDefaults.standard.string(forKey: Self.startWithHiddenKey) == HomeWeekCalendarView.dayKey.string(from: Date())
        return store.session == nil && store.phase == .ready && !starting && !hiddenToday && !NextExerciseSettings.isOff
    }

    /// The "Start with" row: suggested first exercises while no workout is live.
    private func renderStartWith() {
        guard canShowStartWith else {
            if store.session != nil {
                startWithKey = ""
            }
            startWith.isHidden = true
            return
        }
        let hidden = nextMemory.hidden(after: nil)
        let day = HomeWeekCalendarView.dayKey.string(from: Date())
        // Fetched once a day, and again after a workout or a dismissal.
        let key = ["home", store.accountCacheKey ?? "", day,
                   "\(store.lastUsed.values.max() ?? 0)", hidden.sorted().joined(separator: ",")].joined(separator: "|")
        if key != startWithKey {
            startWithKey = key
            Task { [weak self] in
                guard let self,
                      let answer = await store.refreshNextExercises(key: key, exerciseIds: [], hidden: hidden, limit: 6),
                      startWithKey == key, store.session == nil else { return }
                starterRecommendations = .init(day: day, answer: answer)
                renderStartWith()
                saveHomeCache()
            }
        }
        let answer = starterRecommendations.flatMap { $0.day == day ? $0.answer : nil }
        let strip = answer?.strip(for: [], hidden: hidden, available: Set(store.catalog.map(\.id)))
        if let strip { startWith.update(title: AppLanguage.text("Start with"), strip: strip, catalog: store.catalog) }
        startWith.isHidden = strip == nil
    }

    private func pullToRefresh() {
        if case .failed = store.phase { store.retry() }
        else if store.pendingWorkoutWriteCount > 0 || store.workoutSyncError != nil { store.retry() }
        load { [weak self] in self?.scroll.refreshControl?.endRefreshing() }
    }

    private func load(completion: (() -> Void)? = nil) {
        guard store.phase == .ready, !loading else {
            completion?()
            return
        }
        loading = true
        loadedOnce = true
        let timeZone = TimeZone.current.identifier
        let week = displayedWeek ?? calendarView.weekStart
        loadBodyWeight()
        loadCommunity(timeZone: timeZone)
        loadPlans()
        Task {
            defer {
                loading = false
                completion?()
            }
            async let summary: CalendarSummary? = try? store.featureQuery("home:calendarSummary", args: ["days": 365, "timeZone": timeZone])
            async let recent: [RecentSession]? = try? store.featureQuery("home:recentSessions", args: ["limit": 8])
            async let usage: [MuscleUsage]? = try? fetchUsage(week)
            let (newSummary, newRecent, newUsage) = await (summary, recent, usage)
            if let newSummary {
                self.summary = newSummary
                calendarView.update(summary: newSummary)
                highlights.update(summary: newSummary, month: displayedWeek ?? calendarView.weekStart, animated: true)
                TrainingWidgetBridge.saveInsights(
                    store: store, streak: newSummary.streak, title: newRecent?.first?.titleText,
                    workoutDays: newSummary.sessions.filter { $0.count > 0 }.map(\.date))
                WorkoutReminders.shared.update(
                    workoutDays: newSummary.sessions.filter { $0.count > 0 }.map(\.date), streak: newSummary.streak)
            }
            if let newRecent {
                self.recent = newRecent
            } else if self.recent == nil {
                self.recent = []
            }
            renderSessions()
            // Other weeks can't change from here except by a finished workout; start fresh.
            weekUsage = newUsage.map { [week: $0] } ?? weekUsage
            showWeek(displayedWeek ?? calendarView.weekStart, animated: true)
            if newSummary != nil || newRecent != nil || newUsage != nil { saveHomeCache() }
        }
    }

    private func loadBodyWeight() {
        let account = store.accountCacheKey
        if account != bodyWeightAccount {
            bodyWeightAccount = account
            bodyWeight.account = account
            bodyWeight.showLoading()
        }
        Task {
            do {
                let progress: HomeBodyWeightProgress = try await store.featureQuery("home:weightProgress", args: ["limit": 60])
                guard account == store.accountCacheKey else { return }
                bodyWeight.update(progress)
            } catch {
                guard account == store.accountCacheKey else { return }
                bodyWeight.showUnavailable()
            }
        }
    }

    /// The card's "Log today" button: the weigh-in sheet, without leaving Home.
    private func logBodyWeight() {
        let sheet = UIHostingController(rootView: BodyWeightEntrySheet(store: store, lastWeightLb: bodyWeight.latestWeightLb) { [weak self] in
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self?.loadBodyWeight()
        })
        sheet.sheetPresentationController?.detents = [.medium()]
        present(sheet, animated: true)
    }

    /// Plans waiting to be started, soonest first. Servers without
    /// `upcomingForHome` fall back to the newest library plans, which include
    /// started ones. Today's plan is shown in full, so on servers that send
    /// only exercise names it is fetched on its own.
    private func loadPlans() {
        planLoadTask?.cancel()
        planLoadTask = Task { [weak self, store] in
            let today = UpcomingPlan.today()
            let hidden = self?.archivedPlanIDs ?? []
            // Servers from before `today` reject the argument, so ask again without it.
            var plans: [UpcomingPlan]? = try? await store.featureQuery("plannedWorkouts:upcomingForHome", args: ["limit": 5, "today": today])
            if plans == nil {
                plans = try? await store.featureQuery("plannedWorkouts:upcomingForHome", args: ["limit": 5])
            }
            if plans == nil {
                let page: LibraryPage<UpcomingPlan>? = try? await store.featureQuery(
                    "plannedWorkouts:listMine", args: ["paginationOpts": ["numItems": 5, "cursor": NSNull()]])
                plans = page?.page
            }
            let listed = Set(plans?.map(\.id) ?? [])
            plans = plans?.filter { !hidden.contains($0.id) }
            if var sorted = plans.map({ UpcomingPlan.soonestFirst($0, today: today) }) {
                if let index = sorted.firstIndex(where: { plan in
                    plan.exercises == nil && HomePlannedWorkoutsView.showsExpanded(plan, in: sorted, today: today)
                }) {
                    let full: WorkoutPlan? = try? await store.featureQuery("plannedWorkouts:getForLink", args: ["plannedWorkoutId": sorted[index].id])
                    sorted[index].exercises = full?.exercises.map {
                        UpcomingPlan.Exercise(exerciseId: $0.exerciseId, exerciseName: $0.exerciseName, sets: $0.sets)
                    }
                }
                plans = sorted
            }
            guard !Task.isCancelled, let self else { return }
            if plans != nil { archivedPlanIDs.formIntersection(listed) }
            plannedWorkouts.update(plans)
        }
    }

    @objc private func planArchived(_ notification: Notification) {
        guard let id = notification.userInfo?["id"] as? String else { return }
        archivedPlanIDs.insert(id)
        plannedWorkouts.removePlan(id: id)
        loadPlans()
    }

    /// The plan row's button: adds the plan to the live workout, or starts one
    /// with it. The plan is archived once it's in, so it leaves this list.
    private func usePlan(_ summary: UpcomingPlan) {
        guard plannedWorkouts.usingPlanID == nil else { return }
        guard store.phase == .ready else {
            showUnavailableAlert()
            return
        }
        plannedWorkouts.usingPlanID = summary.id
        Task { [weak self] in
            guard let self else { return }
            defer { plannedWorkouts.usingPlanID = nil }
            do {
                let loaded: WorkoutPlan? = try await store.featureQuery("plannedWorkouts:getForLink", args: ["plannedWorkoutId": summary.id])
                guard let plan = loaded else {
                    throw ConvexError(message: AppLanguage.text("This workout is unavailable for your account."))
                }
                if plan.unresolvedCount > 0, !(await confirmMatchedExercisesOnly()) { return }
                let starting = store.session == nil
                let missing = try await store.useSavedPlan(plan.usingMatchedExercises())
                UINotificationFeedbackGenerator().notificationOccurred(missing.isEmpty ? .success : .warning)
                if missing.isEmpty {
                    if starting { openWorkout(animated: true) }
                    return
                }
                let alert = UIAlertController(
                    title: AppLanguage.text("Plan added"),
                    message: AppLanguage.text("These exercises couldn’t be matched and were skipped: ") + missing.joined(separator: ", "),
                    preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AppLanguage.text(starting ? "Open workout" : "OK"), style: .default) { [weak self] _ in
                    if starting { self?.openWorkout(animated: true) }
                })
                present(alert, animated: true)
            } catch {
                let alert = UIAlertController(title: AppLanguage.text("Couldn’t finish"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                present(alert, animated: true)
            }
        }
    }

    private func confirmMatchedExercisesOnly() async -> Bool {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: AppLanguage.text("Unresolved exercises"), message: AppLanguage.text("Continue with the matched exercises only?"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(UIAlertAction(title: AppLanguage.text("Continue"), style: .default) { _ in continuation.resume(returning: true) })
            present(alert, animated: true)
        }
    }

    @objc private func planDeleted(_ notification: Notification) {
        if let id = notification.userInfo?["id"] as? String {
            plannedWorkouts.removePlan(id: id)
        }
        loadPlans()
    }

    @objc private func planRestored() { loadPlans() }

    /// The feed is slower than the rest of Home, so it fills in on its own.
    private func loadCommunity(timeZone: String) {
        Task {
            async let feed: [CommunityActivity]? = try? store.featureQuery("home:activityFeed", args: ["limit": 20, "timeZone": timeZone])
            async let board: [CommunityRank]? = try? store.featureQuery("home:leaderboard")
            let (newFeed, newBoard) = await (feed, board)
            if let newFeed { communityActivity = newFeed } else if communityActivity == nil { communityActivity = [] }
            if let newBoard {
                communityRanks = Dictionary(newBoard.compactMap { entry in
                    entry.rank.flatMap { (1...5).contains($0) ? (entry.userId, $0) : nil }
                }, uniquingKeysWith: { first, _ in first })
            }
            community.update(activity: communityActivity, ranks: communityRanks)
            if newFeed != nil || newBoard != nil { saveHomeCache() }
        }
    }

    // MARK: Offline cache

    /// Draws the last saved Home at once, so it is complete offline and
    /// doesn't flash "Loading" on launch. Fresh data replaces it as it arrives.
    private func restoreCachedHome() {
        guard let cached = HomeCache.load(account: store.accountCacheKey) else { return }
        starterRecommendations = cached.startWith
        if let cachedSummary = cached.summary {
            summary = cachedSummary
            calendarView.update(summary: cachedSummary)
            highlights.update(summary: cachedSummary, month: calendarView.weekStart, animated: false)
        }
        recent = cached.recent
        if recent != nil { renderSessions() }
        if let feed = cached.community {
            communityActivity = feed
            communityRanks = cached.ranks
            community.update(activity: feed, ranks: cached.ranks)
        }
        // Only this week's map is kept; an older week would be the wrong one now.
        let currentWeek = Calendar.current.fastStartOfWeek(containing: Date())
        if let week = cached.week, let usage = cached.weekUsage, Calendar.current.isDate(week, inSameDayAs: currentWeek) {
            weekUsage[currentWeek] = usage
            showWeek(currentWeek, animated: false)
        }
    }

    private func saveHomeCache() {
        guard let account = store.accountCacheKey else { return }
        let currentWeek = Calendar.current.fastStartOfWeek(containing: Date())
        let usage = weekUsage.first { Calendar.current.isDate($0.key, inSameDayAs: currentWeek) }?.value
        HomeCache.save(.init(account: account, summary: summary, recent: recent, community: communityActivity,
                             ranks: communityRanks, week: usage == nil ? nil : currentWeek, weekUsage: usage,
                             startWith: starterRecommendations))
    }

    // MARK: Connection toast

    private func configureConnectionToast() {
        connectionToast.configure(symbol: "wifi.slash", action: AppLanguage.text("Reload"), actionSymbol: "arrow.clockwise")
        connectionToast.translatesAutoresizingMaskIntoConstraints = false
        connectionToast.alpha = 0
        connectionToast.isHidden = true
        connectionToast.onUndo = { [weak self] in self?.reloadFromToast() }
        connectionToast.onDismiss = { [weak self] in
            guard let self else { return }
            self.dismissedConnectionMessage = self.connectionMessage
            self.placeDeletionToast()
        }
        view.addSubview(connectionToast)
        NSLayoutConstraint.activate([
            connectionToast.leadingAnchor.constraint(equalTo: actionBar.leadingAnchor),
            connectionToast.trailingAnchor.constraint(equalTo: actionBar.trailingAnchor),
            connectionToast.bottomAnchor.constraint(equalTo: actionBar.topAnchor, constant: -8),
        ])
    }

    /// What's wrong with the connection, in a few words; nil when all is well.
    private var connectionMessage: String? {
        if case .failed = store.phase { return "Can't reach SGym" }
        if store.workoutSyncError != nil { return AppLanguage.text("Changes not synced") }
        guard store.isOffline else { return nil }
        return store.pendingWorkoutWriteCount > 0 ? "Offline · Syncs later" : "You're offline"
    }

    private func updateConnectionToast() {
        // Back online: refresh what was shown from the cache.
        if wasOffline, !store.isOffline, store.phase == .ready { load() }
        wasOffline = store.isOffline

        let message = connectionMessage
        if message != dismissedConnectionMessage { dismissedConnectionMessage = nil }
        let show = message != nil && message != dismissedConnectionMessage
        if let message {
            connectionToast.show(message: message, undoLabel: AppLanguage.text("Reload"))
        }
        guard show == connectionToast.isHidden else { return }
        let reduce = UIAccessibility.isReduceMotionEnabled
        if show {
            connectionToast.isHidden = false
            connectionToast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.9, y: 0.9)
        }
        placeDeletionToast()
        UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.connectionToast.alpha = show ? 1 : 0
            self.connectionToast.transform = show || reduce ? .identity : CGAffineTransform(translationX: 0, y: 16).scaledBy(x: 0.95, y: 0.95)
            self.view.layoutIfNeeded()
        } completion: { _ in
            if self.connectionMessage == nil || self.connectionMessage == self.dismissedConnectionMessage {
                self.connectionToast.isHidden = true
                self.connectionToast.alpha = 0
            }
        }
    }

    /// The deletion toast stacks above the connection toast while both show.
    private func placeDeletionToast() {
        let showing = connectionMessage != nil && connectionMessage != dismissedConnectionMessage
        deletionToastBottom?.constant = showing ? -8 - 52 - 8 : -8
    }

    private func reloadFromToast() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if case .failed = store.phase { store.retry() }
        else if store.pendingWorkoutWriteCount > 0 || store.workoutSyncError != nil { store.retry() }
        load()
        guard store.isOffline else { return }
        // Still offline: a small shake says the reload had nothing to reach.
        UIAccessibility.post(notification: .announcement, argument: AppLanguage.text("Still offline. Showing saved data."))
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = [0, -8, 7, -5, 3, 0]
        shake.duration = 0.4
        connectionToast.layer.add(shake, forKey: "shake")
    }

    private func fetchUsage(_ week: Date) async throws -> [MuscleUsage] {
        var args: [String: Any] = ["timeZone": TimeZone.current.identifier]
        if !Calendar.current.isDate(week, inSameDayAs: Calendar.current.fastStartOfWeek(containing: Date())) {
            args["weekAnchor"] = week.timeIntervalSince1970 * 1000
        }
        return try await store.featureQuery("home:muscleUsageSummary", args: args)
    }

    // MARK: Body map

    private func showMuscle(_ region: Int) {
        MuscleActivityViewController.present(
            region: region, scope: .week(displayedWeek ?? calendarView.weekStart), store: store, canvas: canvas, from: self)
    }

    private func showWeek(_ week: Date, animated: Bool = true) {
        displayedWeek = week
        let calendar = Calendar.current
        let current = calendar.isDate(week, inSameDayAs: calendar.fastStartOfWeek(containing: Date()))
        // The current week needs no title; other weeks name theirs.
        let weekDate = week.formatted(.dateTime.month(.abbreviated).day().locale(AppLanguage.locale))
        let headingChanges = mapHeading.isHidden != current
        // Settle unrelated pending layout before animating the heading. A refresh
        // on navigation return must not animate the session rows' width.
        if headingChanges, animated, view.window != nil {
            UIView.performWithoutAnimation { view.layoutIfNeeded() }
        }
        mapTitle.text = current ? nil : String(format: AppLanguage.text("Week of %@"), locale: AppLanguage.locale, weekDate)
        mapHeading.isHidden = current
        updateMapHeadingHeight()
        if headingChanges, animated, view.window != nil {
            UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
                self.view.layoutIfNeeded()
            }
        }
        // SGym counts lifts in the month the calendar's week starts in.
        highlights.update(summary: nil, month: week, animated: animated)
        canvas.accessibilityLabel = "Body map for \(mapTitle.text ?? "this week")"
        if let usage = weekUsage[week] {
            // Live logged sets count on the current week, same as the target tiles.
            let live = current ? WeeklyProgress.sessionUsage(session: store.session, catalog: store.catalog) : []
            let mapTargets = current && !store.weeklyTargets.isEmpty
                ? WeeklyProgress.targetsIncludingLiveSession(store.weeklyTargets, session: store.session, catalog: store.catalog)
                : nil
            canvas.setUsage(regions: WeeklyProgress.regions(from: usage + live),
                            targets: mapTargets,
                            animated: animated)
            canvas.setNeedsDisplay()
            return
        }
        guard store.phase == .ready else { return }
        Task {
            guard let usage = try? await fetchUsage(week) else { return }
            weekUsage[week] = usage
            // Only draw it if that week is still showing.
            if let displayedWeek, calendar.isDate(displayedWeek, inSameDayAs: week) { showWeek(week) }
        }
    }

    /// The week the body map shows; it leads the calendar while it slides.
    private func updateMapHeadingHeight() {
        guard let mapHeading else { return }
        let width = max(1, mapCard.bounds.width - 2 * HomeSpacing.pageInset)
        let topInset = mapHeading.isHidden ? Self.mapHeadingTop : Self.mapHeadingTop + HomeSpacing.itemGap + ceil(mapHeading.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height)
        guard topInset != canvas.contentInsets.top else { return }
        canvas.contentInsets.top = topInset
        mapHeight.constant = 212 + topInset
        canvas.setNeedsDisplay()
    }

    private var displayedWeek: Date?

    // MARK: Weekly targets

    /// Like the live workout, a running session's logged sets count toward the week.
    private func renderGoals() {
        let counts = WeeklyProgress.sessionSetCounts(session: store.session, catalog: store.catalog)
        var items = WeeklyProgress.sorted(WeeklyProgress.items(targets: store.weeklyTargets, sessionCounts: counts))
        #if DEBUG
        // Sample progress for checking the target bars on an account with no sets this week.
        if ProcessInfo.processInfo.arguments.contains("-FastGymWeeklyTargetDemo") {
            let fractions = [0.0, 0.1, 0.25, 0.4, 0.5, 0.7, 0.9, 1.0]
            items = items.enumerated().map { index, item in
                var demo = item
                demo.target.currentSets = Int((Double(item.targetSets) * fractions[index % fractions.count]).rounded())
                demo.sessionSets = index % 3 == 1 ? 1 : 0
                return demo
            }
        }
        #endif
        goals.items = items
        goals.isHidden = items.isEmpty
        // Keep the body map's live-session tint in sync with the tiles.
        if let displayedWeek,
           weekUsage[displayedWeek] != nil,
           Calendar.current.isDate(displayedWeek, inSameDayAs: Calendar.current.fastStartOfWeek(containing: Date())) {
            showWeek(displayedWeek, animated: false)
        }
    }

    // MARK: Sessions

    private func renderSessions() {
        // Sessions waiting out their Undo window stay hidden.
        let shown = recent.map { Array($0.filter { !deletion.hiddenIDs.contains($0.id) }.prefix(5)) }
        // A refresh that brings the same sessions keeps the rows on screen.
        if let shown, !shown.isEmpty, shown == renderedSessions { return }
        let firstFill = sessionRows.isEmpty
        renderedSessions = shown
        sessionsList.arrangedSubviews.forEach { $0.removeFromSuperview() }
        sessionRows = [:]
        guard let shown else {
            sessionsList.addArrangedSubview(Self.message(AppLanguage.text("Loading sessions…")))
            return
        }
        guard !shown.isEmpty else {
            sessionsList.addArrangedSubview(Self.message(AppLanguage.text("Completed workouts will show up here after your first synced session.")))
            return
        }
        var added: [UIView] = []
        for session in shown {
            let row = RecentSessionRowView(session: session)
            let swipe = SwipeToDeleteRow(content: row, accessibilityName: session.titleText)
            row.addAction(UIAction { [weak self, weak swipe] _ in
                // A tap on an open row just closes it.
                if let swipe, swipe.isRevealed { swipe.close() } else { self?.openWorkout(session.id) }
            }, for: .touchUpInside)
            swipe.onReveal = { [weak self, weak swipe] in self?.closeRevealedRows(except: swipe) }
            swipe.onDelete = { [weak self, weak swipe] in
                guard let self, let swipe else { return }
                self.delete(session, row: swipe)
            }
            sessionRows[session.id] = swipe
            sessionsList.addArrangedSubview(swipe)
            added.append(swipe)
        }
        // New rows get their size now. Laid out for the first time inside a
        // later animation (the body map's heading), they'd grow from a zero
        // frame and look like they scale in.
        guard view.window != nil else { return }
        UIView.performWithoutAnimation { view.layoutIfNeeded() }
        // Built up row by row when they replace "Loading", like the plans below.
        if firstFill { BlurReveal.stagger(added) }
    }

    private func closeRevealedRows(except keep: SwipeToDeleteRow? = nil) {
        for row in sessionRows.values where row !== keep && row.isRevealed { row.close() }
    }

    // MARK: Deleting sessions

    private func configureDeletion() {
        deletionToast.translatesAutoresizingMaskIntoConstraints = false
        deletionToast.alpha = 0
        deletionToast.isHidden = true
        deletionToast.onUndo = { [weak self] in self?.undoDeletion() }
        deletionToast.onDismiss = { [weak self] in
            guard let self else { return }
            self.dismissedDeletionIDs = Set(self.deletion.pendingIDs)
        }
        view.addSubview(deletionToast)
        let bottom = deletionToast.bottomAnchor.constraint(equalTo: actionBar.topAnchor, constant: -8)
        deletionToastBottom = bottom
        NSLayoutConstraint.activate([
            deletionToast.leadingAnchor.constraint(equalTo: actionBar.leadingAnchor),
            deletionToast.trailingAnchor.constraint(equalTo: actionBar.trailingAnchor),
            bottom,
        ])
        deletion.onChange = { [weak self] in self?.updateDeletionToast() }
        NotificationCenter.default.addObserver(forName: .workoutDeleted, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.weekUsage = [:]
                self.load()
            }
        }
        deletion.onFinish = { [weak self] error in
            guard let self else { return }
            if let error {
                self.renderSessions()
                let alert = UIAlertController(title: AppLanguage.text("Couldn't delete session"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                self.present(alert, animated: true)
            } else {
                // The calendar, highlights and body map drop the workout too.
                self.weekUsage = [:]
                self.load()
            }
        }
    }

    /// SGym's swipe to delete: the row leaves at once, the server delete waits for Undo.
    private func delete(_ session: RecentSession, row: SwipeToDeleteRow) {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        deletion.schedule(session.id)
        UIAccessibility.post(notification: .announcement, argument: AppLanguage.text("Session deleted. Undo available."))
        let reduce = UIAccessibility.isReduceMotionEnabled
        row.isUserInteractionEnabled = false
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            if !reduce { row.content.transform = CGAffineTransform(translationX: -row.bounds.width, y: 0) }
            row.alpha = 0
        } completion: { _ in
            UIView.animate(withDuration: reduce ? 0 : 0.3, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: []) {
                row.isHidden = true
                self.sessionsList.layoutIfNeeded()
            } completion: { _ in
                self.renderSessions()
            }
        }
    }

    private func undoDeletion() {
        guard let id = deletion.pendingIDs.last else { return }
        deletion.undo()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        renderSessions()
        guard let row = sessionRows[id], !UIAccessibility.isReduceMotionEnabled else { return }
        row.alpha = 0
        row.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0, options: []) {
            row.alpha = 1
            row.transform = .identity
        }
    }

    private func updateDeletionToast() {
        dismissedDeletionIDs.formIntersection(deletion.pendingIDs)
        let show = deletion.pendingIDs.contains { !dismissedDeletionIDs.contains($0) }
        guard show || !deletionToast.isHidden else { return }
        let reduce = UIAccessibility.isReduceMotionEnabled
        if show {
            deletionToast.show(message: AppLanguage.text("Session deleted"), undoLabel: AppLanguage.text("Undo session deletion"))
            deletionToast.isHidden = false
            view.bringSubviewToFront(deletionToast)
            deletionToast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.9, y: 0.9)
        }
        UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.deletionToast.alpha = show ? 1 : 0
            self.deletionToast.transform = show || reduce ? .identity : CGAffineTransform(translationX: 0, y: 16).scaledBy(x: 0.95, y: 0.95)
        } completion: { _ in
            if !self.deletion.pendingIDs.contains(where: { !self.dismissedDeletionIDs.contains($0) }) {
                self.deletionToast.isHidden = true
            }
        }
    }

    private static func message(_ text: String) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.pin(label, insets: NSDirectionalEdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20))
        return card
    }

    // MARK: Actions

    private func openWorkout(_ id: String) {
        navigationController?.pushViewController(PastWorkoutViewController(store: store, id: id), animated: true)
    }

    /// A calendar day with several workouts: list them by start time and
    /// exercises, and open the one picked.
    private func chooseWorkout(_ ids: [String], from source: UIView) {
        UISelectionFeedbackGenerator().selectionChanged()
        Task {
            let store = store
            var loaded: [String: WorkoutSession] = [:]
            await withTaskGroup(of: (String, WorkoutSession?).self) { group in
                for id in ids {
                    group.addTask { (id, try? await store.featureQuery("sessions:getMineByIdWithSets", args: ["sessionId": id]) as WorkoutSession) }
                }
                for await (id, workout) in group { loaded[id] = workout }
            }
            let ordered = ids.sorted { (loaded[$0]?.startedAt ?? 0) < (loaded[$1]?.startedAt ?? 0) }
            let day = loaded.values.first.map { Date(timeIntervalSince1970: $0.startedAt / 1000) }
            let sheet = UIAlertController(
                title: "\(ids.count) workouts",
                message: day?.formatted(.dateTime.weekday(.wide).month(.wide).day()),
                preferredStyle: .actionSheet
            )
            for (index, id) in ordered.enumerated() {
                sheet.addAction(UIAlertAction(title: workoutChoiceTitle(loaded[id], index: index), style: .default) { [weak self] _ in
                    self?.openWorkout(id)
                })
            }
            sheet.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
            sheet.popoverPresentationController?.sourceView = source
            sheet.popoverPresentationController?.sourceRect = source.bounds
            guard view.window != nil, presentedViewController == nil else { return }
            present(sheet, animated: true)
        }
    }

    /// "6:50 PM · Bench Press, Squat +2", or "Workout 2" when it didn't load.
    private func workoutChoiceTitle(_ workout: WorkoutSession?, index: Int) -> String {
        guard let workout else { return "Workout \(index + 1)" }
        let time = Date(timeIntervalSince1970: workout.startedAt / 1000).formatted(date: .omitted, time: .shortened)
        let names = workout.historyExercises.sorted { $0.order < $1.order }.map(\.name)
        guard !names.isEmpty else { return "\(time) · No exercises" }
        let shown = names.prefix(2).joined(separator: ", ")
        return names.count > 2 ? "\(time) · \(shown) +\(names.count - 2)" : "\(time) · \(shown)"
    }

    private func openProfile(_ item: CommunityActivity) {
        let profile = CommunityProfileViewController(store: store, userId: item.userId, name: item.userName, imageUrl: item.userImageUrl)
        navigationController?.pushViewController(profile, animated: true)
    }

    /// What counted toward one weekly target this week.
    private func openTarget(_ item: WeeklyProgress.Item) {
        let detail = WeeklyTargetDetailViewController(store: store, item: item, targets: store.weeklyTargets)
        detail.onOpenLiveWorkout = { [weak self] in self?.openWorkout(animated: true) }
        let sheet = UINavigationController(rootViewController: detail)
        sheet.modalPresentationStyle = .pageSheet
        if let presentation = sheet.sheetPresentationController {
            presentation.detents = [.medium(), .large()]
            presentation.selectedDetentIdentifier = .large
            presentation.prefersGrabberVisible = true
            presentation.preferredCornerRadius = 28
        }
        present(sheet, animated: true)
    }

    private func editWeeklyTargets() {
        let editor = WeeklyTargetSettingsViewController(store: store)
        editor.presentAsSheet = true
        let sheet = UINavigationController(rootViewController: editor)
        sheet.modalPresentationStyle = .pageSheet
        if let presentation = sheet.sheetPresentationController {
            presentation.detents = [.medium(), .large()]
            presentation.selectedDetentIdentifier = .large
            presentation.prefersGrabberVisible = true
            presentation.preferredCornerRadius = 28
        }
        present(sheet, animated: true)
    }

    private func openCommunityFeed() {
        let feed = CommunityFeedViewController(store: store, openProfile: { [weak self] post in
            guard let self else { return }
            let profile = CommunityProfileViewController(store: store, userId: post.userId, name: post.userName, imageUrl: post.userImageUrl?.absoluteString)
            navigationController?.pushViewController(profile, animated: true)
        }, openLeaderboard: { [weak self] in self?.openLeaderboard() })
        navigationController?.pushViewController(feed, animated: true)
    }

    private func openLeaderboard() {
        navigationController?.pushViewController(CommunityViewController(store: store), animated: true)
    }

    private func openExercise(_ exercise: CatalogExercise) {
        navigationController?.pushViewController(ExerciseLogViewController(store: store, browsing: exercise), animated: true)
    }

    private func openExercises() {
        navigationController?.pushViewController(ExercisesViewController(store: store), animated: true)
    }

    private func createExercise() {
        present(CreateExerciseViewController.sheet(store: store, name: "") { _ in }, animated: true)
    }

    private func openPlan(_ id: String) {
        let detail = PlannedWorkoutDetailViewController(store: store, id: id) { [weak self] in self?.loadPlans() }
        navigationController?.pushViewController(detail, animated: true)
    }

    /// "Plan a workout": the same Coach planner as "Plan this session" in a
    /// workout, with the same thinking view. The new plan joins the list.
    private func planWithCoach() {
        let prompt = plannedWorkouts.planPrompt
        guard !prompt.isBusy else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        prompt.start(traces: PlanningTraces.make(store: store), expected: PlanTiming.expected)
        let startedAt = Date()
        Task { [weak self] in
            guard let self else { return }
            do {
                let _: WorkoutPlan = try await store.featureAction("sessionPlanner:generateForSession", args: ["timeZone": TimeZone.current.identifier])
                PlanTiming.record(Date().timeIntervalSince(startedAt))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                prompt.finish { [weak self] in
                    prompt.reset()
                    self?.loadPlans()
                }
            } catch {
                prompt.reset()
                let alert = UIAlertController(title: AppLanguage.text("Couldn’t plan a workout"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }

    /// The plan library's "+": a new saved workout, opened once it's saved.
    private func createPlan() {
        let editor = SavedWorkoutEditorViewController(store: store, plan: nil) { [weak self] id in
            guard let self else { return }
            loadPlans()
            openPlan(id)
        }
        present(UINavigationController(rootViewController: editor), animated: true)
    }

    private func openLibrary(plans: Bool) {
        navigationController?.pushViewController(WorkoutLibraryViewController(store: store, plans: plans), animated: true)
    }

    /// The streak before and after starting: the day's first workout adds a
    /// day to it (shown ahead, as the workout begins). Nil until it's loaded.
    private func streakAfterStart() -> (from: Int, to: Int)? {
        guard let summary else { return nil }
        let today = HomeWeekCalendarView.dayKey.string(from: Date())
        let trainedToday = summary.sessions.contains { $0.date == today && $0.count > 0 }
        return (summary.streak, trainedToday ? summary.streak : summary.streak + 1)
    }

    /// Opens the live workout, or starts one. `exerciseId` is added to a workout started here.
    /// Whatever the store's state, a tap ends in the workout or a message with the fix.
    /// `afterRetry` is set once a recovery attempt has run, so a state that is
    /// still broken is shown instead of retried again.
    private func startOrContinue(adding exerciseId: String? = nil, afterRetry: Bool = false) {
        let decision = store.startDecision
        if decision == .openWorkout {
            openWorkout(animated: true)
            return
        }
        guard !starting else { return }
        switch decision {
        case .openWorkout:
            break
        case .start:
            beginWorkout(adding: exerciseId)
        case .connecting:
            awaitConnection(adding: exerciseId)
        case .reconnect(let message):
            if afterRetry { showReconnectAlert(message: message, adding: exerciseId) } else { retryConnection(adding: exerciseId) }
        case .signInAgain(let message):
            showSignInAlert(message: message)
        case .unavailable(let message):
            showStartAlert(title: AppLanguage.text("Can't start a workout"), message: message)
        case .unsyncedWork(let work):
            if afterRetry || work.isOffline { showUnsyncedAlert(work, adding: exerciseId) } else { retryUnsynced(adding: exerciseId) }
        }
    }

    private func beginWorkout(adding exerciseId: String?) {
        // Freeze Home as it looks before "Starting…", so the colour rises
        // from the Start bar and the workout opens underneath it.
        let wave = StartSessionWave.prepare(from: actionBar, in: view.window, streak: streakAfterStart())
        wave?.begin()
        starting = true
        render()
        Task {
            defer {
                starting = false
                render()
            }
            do {
                try await store.startSession()
                if let exerciseId { try store.addExercise(exerciseId) }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                // Let UIKit settle the navigation bar's large-title geometry
                // under the snapshot wave. A nonanimated push can leave the
                // session's corner buttons and table header below their normal
                // position until the next navigation transition.
                if let wave, let navigation = navigationController {
                    wave.open(in: navigation) { openWorkout(animated: true) }
                } else {
                    openWorkout(animated: true)
                }
            } catch {
                wave?.cancel()
                showStartAlert(title: AppLanguage.text("Couldn't start the workout"), message: error.localizedDescription)
            }
        }
    }

    /// Runs `work` behind the Start bar's spinner, then decides again.
    private func recover(adding exerciseId: String?, _ work: @escaping @MainActor () async -> Void) {
        starting = true
        render()
        Task { [weak self] in
            await work()
            guard let self else { return }
            starting = false
            render()
            startOrContinue(adding: exerciseId, afterRetry: true)
        }
    }

    /// Signing in can take a moment on a fresh account; wait for it instead of ignoring the tap.
    private func awaitConnection(adding exerciseId: String?) {
        starting = true
        render()
        Task { [weak self] in
            guard let self else { return }
            for _ in 0..<60 where store.phase == .starting { try? await Task.sleep(for: .milliseconds(100)) }
            starting = false
            render()
            if store.startDecision == .connecting {
                showStartAlert(title: AppLanguage.text("Still connecting"), message: AppLanguage.text("SGym is still signing you in. Try again in a moment."))
            } else {
                startOrContinue(adding: exerciseId, afterRetry: true)
            }
        }
    }

    private func retryConnection(adding exerciseId: String?) {
        recover(adding: exerciseId) { [store] in await store.reconnect() }
    }

    private func retryUnsynced(adding exerciseId: String?) {
        recover(adding: exerciseId) { [store] in await store.retrySync() }
    }

    private func showStartAlert(title: String, message: String, actions: [UIAlertAction] = []) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        for action in actions { alert.addAction(action) }
        if actions.isEmpty { alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default)) }
        present(alert, animated: true)
    }

    private func showReconnectAlert(message: String, adding exerciseId: String?) {
        showStartAlert(title: AppLanguage.text("Can't reach SGym"), message: message, actions: [
            UIAlertAction(title: AppLanguage.text("Try again"), style: .default) { [weak self] _ in self?.retryConnection(adding: exerciseId) },
            UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel),
        ])
    }

    /// For actions that need the account loaded, when it isn't.
    private func showUnavailableAlert() {
        switch store.startDecision {
        case .signInAgain(let message):
            showSignInAlert(message: message)
        case .reconnect(let message), .unavailable(let message):
            showStartAlert(title: AppLanguage.text("Can't reach SGym"), message: message, actions: [
                UIAlertAction(title: AppLanguage.text("Try again"), style: .default) { [weak self] _ in self?.store.retry() },
                UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel),
            ])
        default:
            showStartAlert(title: AppLanguage.text("Still connecting"), message: AppLanguage.text("SGym is still signing you in. Try again in a moment."))
        }
    }

    private func showSignInAlert(message: String) {
        showStartAlert(title: AppLanguage.text("Sign in again"), message: message, actions: [
            UIAlertAction(title: AppLanguage.text("Sign in"), style: .default) { [weak self] _ in self?.store.signInAgain() },
            UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel),
        ])
    }

    /// The last workout is saved on this device but not on the server, and the
    /// server would merge a new one into it. Retrying, or discarding after a
    /// confirmation, are the ways out.
    private func showUnsyncedAlert(_ work: UnsyncedWork, adding exerciseId: String?) {
        let pending = AppLanguage.text(work.blockedTitle)
        var message: String
        if work.isOffline {
            message = AppLanguage.text("You're offline. Your last workout is saved on this device and will sync when you reconnect. Then you can start a new one.")
        } else if let error = work.error {
            message = String(format: AppLanguage.text("SGym couldn't send %@ to the server (%@). It is saved on this device."), pending, error)
        } else {
            message = String(format: AppLanguage.text("SGym is still waiting to send %@. It is saved on this device."), pending)
        }
        if work.writeCount > 1 {
            message += " " + String(format: AppLanguage.text("%lld saved changes are waiting behind it."), work.writeCount - 1)
        }
        var actions = [UIAlertAction(title: AppLanguage.text("Retry sync"), style: .default) { [weak self] _ in self?.retryUnsynced(adding: exerciseId) }]
        if work.canDiscard {
            actions.append(UIAlertAction(title: AppLanguage.text("Discard…"), style: .destructive) { [weak self] _ in
                self?.confirmDiscard(work, adding: exerciseId)
            })
        }
        actions.append(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        showStartAlert(title: AppLanguage.text("Your last workout hasn't synced"), message: message, actions: actions)
    }

    private func confirmDiscard(_ work: UnsyncedWork, adding exerciseId: String?) {
        let pending = AppLanguage.text(work.blockedTitle)
        let message = String(format: AppLanguage.text("This permanently removes %@ from this device, and any changes that depend on it. Other saved changes stay and keep syncing."), pending)
        showStartAlert(title: AppLanguage.text("Discard unsynced change?"), message: message, actions: [
            UIAlertAction(title: AppLanguage.text("Discard"), style: .destructive) { [weak self] _ in
                guard let self else { return }
                do {
                    try store.discardBlockedWorkoutWrite(expectedID: work.blockedID)
                    startOrContinue(adding: exerciseId, afterRetry: true)
                } catch {
                    showStartAlert(title: AppLanguage.text("Couldn't discard the change"), message: error.localizedDescription)
                }
            },
            UIAlertAction(title: AppLanguage.text("Keep"), style: .cancel),
        ])
    }
}

/// SGym's `RecentSessionRow`, drawn like the live workout's exercise rows:
/// the busiest exercise's icon, the title, sets and how long ago. Home's
/// previous sessions and the History list share it.
final class RecentSessionRowView: ExerciseRowCard {
    init(session: RecentSession) {
        super.init(frame: .zero)
        let tint = Self.tint(sets: session.totalSets)
        if let representative = session.representativeExercise {
            setIcon(representative.icon, title: representative.exerciseName, exerciseType: representative.exerciseType, tint: tint)
        } else {
            setSymbol("dumbbell.fill", tint: tint)
        }
        title.text = session.titleText
        // Custom titles can still run long: two lines, then "…".
        title.numberOfLines = 2
        title.lineBreakMode = .byTruncatingTail
        let unit = AppLanguage.countUnit(session.totalSets, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів"))
        subtitle.text = "\(session.totalSets) \(unit)  ·  \(Self.when(session.startedAtDate))"
        accessibilityLabel = "\(session.titleText), \(subtitle.text ?? "")"
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// SGym's default set-count tint.
    private static func tint(sets: Int) -> UIColor {
        switch sets {
        case 0: .systemGray
        case 1...3: .systemIndigo
        case 4...7: .systemBlue
        case 8...12: .systemCyan
        case 13...18: .systemGreen
        case 19...25: .systemOrange
        default: .systemRed
        }
    }

    /// "2 days ago" within four weeks, otherwise the date.
    private static func when(_ date: Date) -> String {
        guard Date().timeIntervalSince(date) < 28 * 24 * 3600 else {
            return date.formatted(.dateTime.year().month(.abbreviated).day().locale(AppLanguage.locale))
        }
        return date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated).locale(AppLanguage.locale)).replacingOccurrences(of: ".", with: "")
    }
}

/// SGym's pinned Start / Continue session bar: a bolt, the action and, while
/// a workout is live, when it started and how many exercises it has.
private final class SessionActionBar: UIControl {
    var onTap: (() -> Void)?
    private let background: UIVisualEffectView
    private let tintLayer = UIView()
    private let bolt = UIImageView()
    private let title = UILabel()
    private let detail = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var contentTop: NSLayoutConstraint!
    private var contentBottom: NSLayoutConstraint!
    private static let startPadding: CGFloat = 22
    private static let continuePadding: CGFloat = 16
    /// Black in light mode, white in dark mode, so the bar always stands out.
    private static let fill = UIColor { $0.userInterfaceStyle == .dark ? .white : .black }
    /// The bolt, title and spinner: the opposite of the fill.
    private static let ink = UIColor { $0.userInterfaceStyle == .dark ? .black : .white }
    private static let inkDetail = UIColor { $0.userInterfaceStyle == .dark ? UIColor.black.withAlphaComponent(0.7) : UIColor.white.withAlphaComponent(0.75) }

    override init(frame: CGRect) {
        if #available(iOS 26.0, *) {
            background = UIVisualEffectView(effect: Self.glass(for: UITraitCollection.current))
        } else {
            background = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
        }
        super.init(frame: frame)
        background.isUserInteractionEnabled = false
        background.layer.cornerCurve = .continuous
        background.clipsToBounds = true
        pin(background)
        // iOS 26 keeps the glass itself, tinted with the fill; older systems use an opaque fill layer over the blur.
        if #available(iOS 26.0, *) {
            // The glass tint is resolved once, so set it again when light/dark changes.
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (bar: SessionActionBar, _: UITraitCollection) in
                bar.background.effect = Self.glass(for: bar.traitCollection)
            }
        } else {
            tintLayer.backgroundColor = Self.fill
            tintLayer.isUserInteractionEnabled = false
            background.contentView.pin(tintLayer)
        }

        bolt.image = UIImage(systemName: "bolt.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .bold))
        bolt.tintColor = Self.ink
        title.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .rounded(20, .bold))
        title.numberOfLines = 0
        title.textAlignment = .center
        title.textColor = Self.ink
        title.adjustsFontForContentSizeCategory = true
        detail.font = .preferredFont(forTextStyle: .footnote).withWeight(.medium)
        detail.textColor = Self.inkDetail
        detail.textAlignment = .center
        detail.numberOfLines = 0
        detail.adjustsFontForContentSizeCategory = true
        spinner.hidesWhenStopped = true
        spinner.color = Self.ink

        let line = UIStackView(arrangedSubviews: [spinner, bolt, title])
        line.spacing = 10
        line.alignment = .center
        let content = UIStackView(arrangedSubviews: [line, detail])
        content.axis = .vertical
        content.alignment = .center
        content.spacing = 6
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        contentTop = content.topAnchor.constraint(equalTo: topAnchor, constant: Self.startPadding)
        contentBottom = content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.startPadding)
        NSLayoutConstraint.activate([
            contentTop,
            contentBottom,
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
        ])
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (bar: SessionActionBar, _) in
            bar.updatePadding()
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) {
        nil
    }

    @available(iOS 26.0, *)
    private static func glass(for traits: UITraitCollection) -> UIGlassEffect {
        let glass = UIGlassEffect()
        glass.isInteractive = true
        glass.tintColor = fill.resolvedColor(with: traits)
        return glass
    }

    private func updatePadding() {
        let padding: CGFloat = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            ? 12 : detail.isHidden ? Self.startPadding : Self.continuePadding
        contentTop.constant = padding
        contentBottom.constant = -padding
    }

    func update(session: WorkoutSession?, phase: GymStore.Phase, starting: Bool) {
        if starting || phase == .starting {
            spinner.startAnimating()
            bolt.isHidden = true
        } else {
            spinner.stopAnimating()
            bolt.isHidden = false
        }
        // The taller Start bar gives way to a tighter bar when the subtitle shows.
        if let session {
            title.text = AppLanguage.text("Continue session")
            let started = Date(timeIntervalSince1970: session.startedAt / 1000)
                .formatted(Date.RelativeFormatStyle(presentation: .named, unitsStyle: .wide, locale: AppLanguage.locale))
            let count = session.exercises.count
            let exercises = AppLanguage.countUnit(count, english: ("exercise", "exercises"), ukrainian: ("вправа", "вправи", "вправ"))
            detail.text = String(format: AppLanguage.text("Started %@ with %@"), started, "\(count) \(exercises)")
            detail.isHidden = false
        } else {
            title.text = starting ? AppLanguage.text("Starting…") : AppLanguage.text("Start session")
            detail.isHidden = true
        }
        if case .failed = phase, session == nil {
            title.text = AppLanguage.text("Try again")
        }
        updatePadding()
        accessibilityLabel = [title.text, detail.isHidden ? nil : detail.text].compactMap { $0 }.joined(separator: ", ")
        isEnabled = !starting
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Fully rounded: a capsule at any height.
        background.layer.cornerRadius = bounds.height / 2
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.97, y: 0.97) : .identity
            }
        }
    }
}
