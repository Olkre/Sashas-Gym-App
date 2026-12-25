// Reused from ios/FastGym/features/workout/SessionViewController.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

final class FWSessionViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating, UIGestureRecognizerDelegate {
    let store: NativeWorkoutAdapter
    private var observer: UUID?
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let searchContainer = UIView()
    private let searchBackdrop = FWSearchBackdropView()
    private let searchController = UISearchController(searchResultsController: nil)
    private let controls = FWSessionControlStrip()
    /// Break timer, elapsed time and End Session, with room above and below.
    private let overview = FWWeeklyOverviewView()
    private let undoToast = FWUndoToast()
    /// Large "Create “…”" button for a search with no match, just above the
    /// filter pills so it sits by the search bar and the thumb.
    private let createMatchButton = UIButton(type: .system)
    private var createMatchShown = false
    private lazy var removal = FWExerciseRemoval(native: store.sessionStore.exerciseRemoval) { [store] id in
        try store.removeExerciseSynchronously(id)
    }
    private var backgroundObserver: NSObjectProtocol?
    private var finishing = false
    private var overviewSignature = ""
    private var renderedSessionID: String?
    // Catalog IDs survive the optimistic local-to-server exercise ID replacement.
    private var renderedExerciseIDs: [String] = []
    private var insertingExercise = false
    /// Break timer, elapsed time and End Session, then the body map / weekly
    /// targets card (hidden while searching).
    private var headerHeight: CGFloat {
        let controls = 4 + FWSessionControlStrip.height + 12
        return searchShown ? controls : controls + overview.height + 12
    }
    /// SGym's glass filter pills, showing exercise types or muscle groups.
    private let pillBar = FWGlassPillTrack()
    private let filterModeItem = UIBarButtonItem(image: UIImage(systemName: "line.3.horizontal.decrease"), style: .plain, target: nil, action: nil)
    /// SGym's create-exercise button, at the trailing end of the bottom toolbar.
    private lazy var createExerciseItem: UIBarButtonItem = {
        // The art is a 128pt vector; draw it at SGym's 24pt toolbar size.
        let size = CGSize(width: 24, height: 24)
        let image = UIImage(named: "SessionAddExercise").map { art in
            UIGraphicsImageRenderer(size: size).image { _ in art.draw(in: CGRect(origin: .zero, size: size)) }
                .withRenderingMode(.alwaysTemplate)
        }
        let item = UIBarButtonItem(image: image, primaryAction: UIAction { [weak self] _ in self?.createExercise() })
        item.accessibilityLabel = "Create exercise"
        return item
    }()
    /// Restored on launch: the last grouping picked with the filter button.
    private var filterMode = FWFilterMode.saved {
        didSet { UserDefaults.standard.set(filterMode.rawValue, forKey: FWFilterMode.defaultsKey) }
    }
    /// Horizontal swipes on the empty space around the filter pills (the
    /// gaps and the toolbar under them) slide the pills.
    private lazy var toolbarSwipe: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(toolbarSwiped))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        return pan
    }()
    /// Horizontal swipes over parts of the list that don't scroll sideways
    /// (section titles, gaps, the header) switch to the next or previous pill.
    private lazy var listSwipe: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(listSwiped))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        return pan
    }()
    private var filterScopes: [FWFilterScope] = []
    private let countLabel = UILabel()
    private let catalogHeader = FWCatalogHeaderView()
    private var groupHeaders: [String: FWCatalogHeaderView] = [:]
    /// Catalog rows by muscle group. A nil group is SGym's "Others are doing" row.
    private var groups: [(group: FWMuscleGroup?, exercises: [FWCatalogExercise])] = []
    private var rowOffsets: [String: CGFloat] = [:]
    private var query = FWExerciseQuery()
    private var results: [FWCatalogExercise] = []
    /// The filter a search found nothing under, when the results shown instead come from every exercise.
    private var fallbackFilter: String?
    /// Index in `groups` of the closing "In this workout" section, when any match is already added.
    private var addedGroupIndex: Int?
    private var clockTimer: Timer?
    private var renderedFingerprint: String?
    private var chipSignature = ""
    /// What `results` was ranked from; unchanged inputs skip the re-rank and table reload.
    private var rankedQuery: FWExerciseQuery?
    private var rankedCatalog = -1
    private var rankedReady = false
    private var starting = false
    private var adding = false
    private var searchHeight: NSLayoutConstraint?
    init(store: NativeWorkoutAdapter) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        clockTimer?.invalidate()
        if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
        if let observer { store.stopObserving(observer) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // No title: the control strip heads the screen.
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.backButtonDisplayMode = .minimal
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "chevron.left"),
            primaryAction: UIAction { [weak self] _ in self?.goBackFromSession() }
        )
        navigationItem.leftBarButtonItem?.accessibilityLabel = "Back"
        navigationItem.rightBarButtonItems = [UIBarButtonItem(image: UIImage(systemName: "gearshape"), menu: store.settingsMenu)]
        view.backgroundColor = FWTheme.exerciseBackground
        definesPresentationContext = true
        configureTable()
        FWParticleDissolve.prepare()
        configureSearch()
        configureCatalogHeader()
        controls.onFinish = { [weak self] in self?.finish() }
        controls.onEditStartTime = { [weak self] start in self?.editStartTime(start) }
        controls.store = store
        configureUndoToast()
        configureCreateMatchButton()
        removal.onCommit = { [weak self] in self?.hideUndoToast() }
        removal.onCompletion = { [weak self] error in
            guard let self else { return }
            self.table.reloadData()
            self.updateOverview()
            if let error { self.presentError(error) }
        }
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.commitPendingRemoval() }
        }
        observer = store.observe { [weak self] in self?.render() }
        store.onWriteError = { [weak self] error in self?.presentError(error) }
        store.bootstrap()
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.updateClock()
        }
        render()
    }

    private func configureTable() {
        table.dataSource = self
        table.delegate = self
        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = FWTheme.exerciseBackground
        table.keyboardDismissMode = .onDrag
        table.separatorStyle = .none
        table.sectionHeaderTopPadding = 0
        // Grouped tables otherwise add a ~17pt footer after every muscle group.
        table.sectionFooterHeight = 0
        table.estimatedSectionFooterHeight = 0
        // Every row and header has a fixed height; exact sizes let category
        // taps scroll straight to a group that hasn't been laid out yet.
        table.estimatedRowHeight = 0
        table.estimatedSectionHeaderHeight = 0
        if #available(iOS 26.0, *) {
            table.topEdgeEffect.style = .soft
            // Cards fade softly under the chips and search bar.
            table.bottomEdgeEffect.style = .soft
        }
        table.register(FWSessionExerciseCell.self, forCellReuseIdentifier: "session")
        table.register(UITableViewCell.self, forCellReuseIdentifier: "catalog")
        table.register(FWExerciseCardRowCell.self, forCellReuseIdentifier: "cards")
        table.register(FWExerciseCardGridCell.self, forCellReuseIdentifier: "grid")
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in
            Task {
                await self?.store.refreshSession()
                await self?.store.reloadCatalog()
                self?.table.refreshControl?.endRefreshing()
            }
        }, for: .valueChanged)
        table.refreshControl = refresh

        let header = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: headerHeight))
        header.addSubview(overview)
        overview.onHeightChange = { [weak self] _ in self?.resizeHeader() }
        overview.onSelectCategory = { [weak self] name in self?.scrollToGroup(named: name) }
        controls.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: header.topAnchor, constant: 4),
            controls.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            controls.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),
        ])
        table.tableHeaderView = header
        view.addSubview(table)
        table.addGestureRecognizer(listSwipe)
    }

    private func configureSearch() {
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.searchResultsUpdater = self
        let searchBar = searchController.searchBar
        searchBar.placeholder = "Name or muscle"
        searchBar.autocapitalizationType = .none
        searchBar.autocorrectionType = .no
        searchBar.returnKeyType = .search
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        if #available(iOS 26.0, *) {
            navigationItem.preferredSearchBarPlacement = .integrated
            navigationItem.searchBarPlacementAllowsToolbarIntegration = true
            toolbarItems = [
                filterModeItem,
                UIBarButtonItem(systemItem: .flexibleSpace),
                navigationItem.searchBarPlacementBarButtonItem,
                UIBarButtonItem.fixedSpace(0),
                createExerciseItem,
            ]
        } else {
            navigationItem.preferredSearchBarPlacement = .stacked
            toolbarItems = [filterModeItem, UIBarButtonItem(systemItem: .flexibleSpace), createExerciseItem]
        }
        filterModeItem.primaryAction = UIAction(image: UIImage(systemName: "line.3.horizontal.decrease")) { [weak self] _ in
            self?.toggleFilterMode()
        }
        updateFilterModeItem()

        pillBar.indicatorHeight = 36
        pillBar.accessibilityLabel = "Exercise filters"
        pillBar.translatesAutoresizingMaskIntoConstraints = false
        pillBar.onSelect = { [weak self] index in self?.selectFilter(at: index) }
        pillBar.onReselect = { [weak self] in self?.showFilterMenu() }

        searchContainer.backgroundColor = .clear
        searchContainer.translatesAutoresizingMaskIntoConstraints = false
        searchContainer.addSubview(pillBar)
        searchBackdrop.isUserInteractionEnabled = false
        searchBackdrop.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBackdrop)
        view.addSubview(searchContainer)
        let height = searchContainer.heightAnchor.constraint(equalToConstant: 44)
        searchHeight = height
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            searchContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            searchContainer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: 8),
            searchBackdrop.topAnchor.constraint(equalTo: searchContainer.topAnchor, constant: -48),
            searchBackdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBackdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            searchBackdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
            pillBar.topAnchor.constraint(equalTo: searchContainer.topAnchor),
            pillBar.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor),
            pillBar.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor),
            pillBar.bottomAnchor.constraint(equalTo: searchContainer.bottomAnchor),
        ])
    }

    private func configureCatalogHeader() {
        countLabel.font = .preferredFont(forTextStyle: .headline)
        countLabel.textColor = .label
        catalogHeader.label = countLabel
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        navigationController?.setToolbarHidden(store.session == nil || store.phase != .ready, animated: animated)
        // On the navigation controller's view so it also sees touches the
        // glass toolbar handles itself.
        navigationController?.view.addGestureRecognizer(toolbarSwipe)
        render()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        navigationController?.setToolbarHidden(true, animated: animated)
        toolbarSwipe.view?.removeGestureRecognizer(toolbarSwipe)
    }

    @objc private func toolbarSwiped(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began: pillBar.beginRowDrag()
        case .changed: pillBar.dragRow(by: pan.translation(in: pan.view).x)
        case .ended: pillBar.endRowDrag(velocity: pan.velocity(in: pan.view).x)
        case .cancelled, .failed: pillBar.endRowDrag(velocity: 0)
        default: break
        }
    }

    @objc private func listSwiped(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            // Stop the list from scrolling along while the swipe switches categories.
            table.panGestureRecognizer.isEnabled = false
            table.panGestureRecognizer.isEnabled = true
            table.isScrollEnabled = false
        case .ended:
            table.isScrollEnabled = true
            let distance = pan.translation(in: pan.view).x
            let speed = pan.velocity(in: pan.view).x
            guard abs(distance) > 60 || abs(speed) > 500 else { return }
            // Content follows the finger: swiping left shows the next category.
            let step = (abs(distance) > 60 ? distance : speed) < 0 ? 1 : -1
            let index = selectedFilterIndex + step
            guard filterScopes.indices.contains(index) else {
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.5)
                return
            }
            pillBar.select(index, velocity: -speed)
        case .cancelled, .failed:
            table.isScrollEnabled = true
        default:
            break
        }
    }

    /// The pill matching the current filter, as in `rebuildPills`.
    private var selectedFilterIndex: Int {
        filterScopes.firstIndex {
            $0.type.map { query.equipment == [$0] } ?? $0.muscle.map { query.muscleGroup == $0 } ?? false
        } ?? 0
    }

    /// Touches outside anything that already handles horizontal drags: the
    /// card rows, the exercise rows' swipe to remove, the overview pager and controls.
    private func listSwipeShouldReceive(_ touch: UITouch) -> Bool {
        guard !searchContainer.isHidden, presentedViewController == nil, filterScopes.count > 1,
              navigationController?.topViewController === self else { return false }
        var current = touch.view
        while let candidate = current, candidate !== table {
            if candidate is UIControl || candidate is UIScrollView
                || candidate is FWExerciseCardRowCell || candidate is FWSessionExerciseCell { return false }
            current = candidate.superview
        }
        return true
    }

    /// Only touches in the bottom band from the pill row down, outside the
    /// pills' own scroll view, the filter button and the search field.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === listSwipe { return listSwipeShouldReceive(touch) }
        guard gestureRecognizer === toolbarSwipe else { return true }
        guard !searchContainer.isHidden, !searchController.isActive, presentedViewController == nil,
              navigationController?.topViewController === self,
              touch.location(in: view).y >= searchContainer.frame.minY else { return false }
        var current = touch.view
        while let candidate = current {
            if candidate === pillBar.scrollView || candidate is UIControl
                || candidate is UISearchBar || candidate is UITextField { return false }
            current = candidate.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer === toolbarSwipe || gestureRecognizer === listSwipe
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === toolbarSwipe || gestureRecognizer === listSwipe,
              let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: pan.view)
        // A clearly sideways start, so vertical scrolling keeps working.
        return abs(velocity.x) > abs(velocity.y) * (pan === listSwipe ? 1.5 : 1)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateSearchInset()
        resizeHeader()
    }

    /// Keeps the table header sized to its contents; the overview card's
    /// height changes while swiping between its pages.
    private func resizeHeader() {
        guard let header = table.tableHeaderView else { return }
        let width = table.bounds.width
        let top = 4 + FWSessionControlStrip.height + 12
        overview.isHidden = searchShown
        // Full width: the card's pages travel with their margins.
        overview.frame = CGRect(x: 0, y: top, width: width, height: overview.height)
        let height = headerHeight
        guard abs(header.frame.width - width) > 0.5 || abs(header.frame.height - height) > 0.5 else { return }
        header.frame.size = CGSize(width: width, height: height)
        table.tableHeaderView = header
    }

    /// Feeds the overview card; skipped when nothing it shows has changed.
    private func updateOverview() {
        var session = store.session
        session?.exercises = visibleExercises
        let sessionSets = session?.exercises.map { "\($0.exerciseId):\($0.loggedSets.count)" }.joined(separator: ",") ?? ""
        let signature = "\(sessionSets)|\(store.catalog.count)|\(store.weeklyTargets.map { "\($0.id)\($0.currentSets)/\($0.targetSets)" })|\(store.weekMuscleUsage.count):\(store.weekMuscleUsage.reduce(0) { $0 + $1.sets })"
        guard signature != overviewSignature else { return }
        overviewSignature = signature
        let counts = FWWeeklyProgress.sessionSetCounts(session: session, catalog: store.catalog)
        overview.update(
            sessionUsage: FWWeeklyProgress.sessionUsage(session: session, catalog: store.catalog),
            weekUsage: store.weekMuscleUsage,
            targets: store.weeklyTargets,
            items: FWWeeklyProgress.items(targets: store.weeklyTargets, sessionCounts: counts)
        )
        overview.layoutIfNeeded()
    }

    /// Weekly target tiles jump to that muscle group's exercises.
    private func scrollToGroup(named name: String) {
        guard let index = groups.firstIndex(where: { $0.group?.rawValue.lowercased() == name.lowercased() }) else { return }
        let section = index + 1
        guard section < table.numberOfSections else { return }
        let rect = table.rectForHeader(inSection: section)
        let y = min(rect.minY - table.adjustedContentInset.top - 8, table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom)
        table.setContentOffset(CGPoint(x: 0, y: max(-table.adjustedContentInset.top, y)), animated: true)
    }

    private func updateSearchInset() {
        var inset = searchContainer.isHidden ? 0 : searchContainer.bounds.height + 8
        if createMatchShown { inset += Self.createMatchHeight + 12 }
        guard abs(table.contentInset.bottom - inset) > 0.5 else { return }
        table.contentInset.bottom = inset
        table.verticalScrollIndicatorInsets.bottom = inset
    }

    private func render() {
        // A sync acknowledgement must not reload cells midway through insertion.
        // The completion below renders the latest store snapshot.
        guard !insertingExercise else { return }
        if let notice = store.featureNotice, presentedViewController == nil, navigationController?.topViewController === self, view.window != nil {
            store.featureNotice = nil
            let alert = UIAlertController(title: "Exercise artwork", message: notice, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
        let live = store.session
        let showList = live != nil && store.phase == .ready
        table.isHidden = !showList
        searchContainer.isHidden = !showList
        searchBackdrop.isHidden = !showList
        searchHeight?.constant = showList ? 44 : 0
        if navigationController?.topViewController === self { navigationController?.setToolbarHidden(!showList, animated: false) }
        navigationItem.leftBarButtonItem?.isHidden = !showList
        updateSearchInset()
        updateCreateMatchButton()
        updateClock()

        if !showList {
            contentUnavailableConfiguration = unavailable()
            renderedFingerprint = nil
            renderedSessionID = nil
            renderedExerciseIDs = []
            return
        }
        contentUnavailableConfiguration = nil
        let fingerprint = live?.fingerprint ?? ""
        let sessionChanged = fingerprint != renderedFingerprint
        renderedFingerprint = fingerprint
        let exerciseIDs = visibleExercises.map(\.exerciseId)
        let addedRows: [IndexPath]
        if renderedSessionID == live?.id, !searchShown,
           exerciseIDs.count > renderedExerciseIDs.count,
           Array(exerciseIDs.prefix(renderedExerciseIDs.count)) == renderedExerciseIDs {
            addedRows = (renderedExerciseIDs.count..<exerciseIDs.count).map { IndexPath(row: $0, section: 0) }
        } else {
            addedRows = []
        }
        renderedSessionID = live?.id
        renderedExerciseIDs = exerciseIDs
        overview.gender = store.bodyMapGender
        updateOverview()
        refreshResults(sessionChanged: sessionChanged, addedRows: addedRows)
    }

    private func unavailable() -> UIContentUnavailableConfiguration {
        switch store.phase {
        case .starting:
            var configuration = UIContentUnavailableConfiguration.loading()
            configuration.text = "Signing in"
            return configuration
        case .failed(let message):
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "wifi.exclamationmark")
            configuration.text = "Can't reach the workout"
            configuration.secondaryText = message
            configuration.button = .borderedProminent()
            configuration.button.title = "Try again"
            configuration.button.baseBackgroundColor = FWTheme.accent
            configuration.button.baseForegroundColor = .white
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in
                self?.store.retry()
            }
            return configuration
        case .ready:
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "figure.strengthtraining.traditional")
            configuration.text = "No live session"
            configuration.secondaryText = "Start a workout and log sets from the numbers you used last time."
            configuration.button = .borderedProminent()
            configuration.button.title = "Start session"
            configuration.button.baseBackgroundColor = FWTheme.accent
            configuration.button.baseForegroundColor = .white
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in
                self?.startSession()
            }
            return configuration
        }
    }

    private func updateClock() {
        controls.update(startedAt: store.session?.startedAt)
    }

    func updateSearchResults(for searchController: UISearchController) {
        let searchText = searchController.searchBar.text ?? ""
        // Also called when search opens or closes, with the text unchanged.
        guard searchText != query.text || searchShown != isSearching else { return }
        let wasSearching = searchShown
        searchShown = isSearching
        if searchText != query.text { rowOffsets.removeAll() }
        query.text = searchText
        // Starting or clearing a search shows or hides the added-exercise list,
        // so reload every section rather than just the results.
        let toggled = wasSearching != searchShown
        if toggled { resizeHeader() }
        refreshResults(sessionChanged: toggled)
        if toggled, searchShown {
            table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: false)
        }
        if toggled {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.45)
            animateSearchTransition()
        }
    }

    private func animateSearchTransition() {
        table.layoutIfNeeded()
        // Animate content only: the timer and native search controls stay anchored.
        // Layout and filtering are already final, so taps never wait for the reveal.
        var content: [UIView] = table.visibleCells
        content += (Array(groupHeaders.values) + [catalogHeader]).filter {
            $0.isDescendant(of: table) && $0.convert($0.bounds, to: table).intersects(table.bounds)
        }
        if !searchShown { content.append(overview) }
        content.sort {
            $0.convert($0.bounds, to: table).minY < $1.convert($1.bounds, to: table).minY
        }
        for (index, item) in content.enumerated() {
            FWFilterReveal.animate(item.layer, index: min(index, 2),
                                 reduceMotion: UIAccessibility.isReduceMotionEnabled,
                                 offset: searchShown ? 12 : -12, duration: 0.22)
        }
    }

    /// While search is open (even before typing), the exercises already in
    /// the workout are hidden so results start right under the header.
    private var isSearching: Bool {
        searchController.isActive
            || !(searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    /// Whether the table currently reflects search mode.
    private var searchShown = false

    private func refreshResults(sessionChanged: Bool, addedRows: [IndexPath] = []) {
        guard !insertingExercise else { return }
        let previousGroups = groups.map { Self.rowKey($0.group) }
        query.recent = store.recent
        let rankChanged = query != rankedQuery || store.catalogVersion != rankedCatalog
        // Polls and unrelated store updates land here; skip work when nothing in the list moved.
        guard rankChanged || sessionChanged || store.catalogReady != rankedReady else { return }
        rankedReady = store.catalogReady
        if rankChanged {
            rankedQuery = query
            rankedCatalog = store.catalogVersion
            results = FWExerciseSearch.rank(store.catalog, query: query)
            fallbackFilter = nil
            // Nothing under the selected filter: say so, and show matches from every exercise instead.
            if results.isEmpty, creatableName != nil, let title = activeFilterTitle {
                var everywhere = query
                everywhere.equipment = []
                everywhere.categories = []
                everywhere.muscleGroup = nil
                let wider = FWExerciseSearch.rank(store.catalog, query: everywhere)
                if !wider.isEmpty {
                    results = wider
                    fallbackFilter = title
                }
            }
        }
        let session = store.session
        let isAdded: (FWCatalogExercise) -> Bool = { session?.sessionExerciseId(for: $0.id) != nil }
        groups = FWMuscleGroup.group(results.filter { !isAdded($0) }).map { ($0.group, $0.exercises) }
        let others = othersDoing()
        if !others.isEmpty { groups.insert((nil, others), at: 0) }
        // Exercises already in the workout stay findable, listed together at the very end.
        let added = results.filter(isAdded)
        addedGroupIndex = added.isEmpty ? nil : groups.count
        if !added.isEmpty { groups.append((nil, added)) }
        if store.catalog.isEmpty {
            countLabel.text = store.catalogReady ? "No exercises" : "Loading exercises"
        } else if results.isEmpty {
            countLabel.text = creatableName == nil ? "No matches" : nil
        } else {
            countLabel.text = nil
        }
        catalogHeader.setNeedsLayout()
        updateCreateMatchButton()
        let types = FWEquipment.types(in: store.catalog, keeping: query.equipment).joined(separator: ",")
        let signature = "\(filterMode)|\(types)|\(query.equipment.sorted().joined(separator: ","))|\(query.muscleGroup?.rawValue ?? "")"
        if signature != chipSignature {
            chipSignature = signature
            rebuildPills()
        }
        var offset = table.contentOffset
        // At the top (or before the first layout), stay pinned below the status bar.
        let wasAtTop = offset.y <= -table.adjustedContentInset.top + 1
        let sections = numberOfSections(in: table)
        let canInsert = !addedRows.isEmpty && !UIAccessibility.isReduceMotionEnabled
            && table.window != nil && table.numberOfSections == sections
            && table.numberOfRows(inSection: 0) + addedRows.count == visibleExercises.count
            && previousGroups == groups.map { Self.rowKey($0.group) }
            && (1..<sections).allSatisfy {
                table.numberOfRows(inSection: $0) == self.tableView(table, numberOfRowsInSection: $0)
            }
        if canInsert {
            insertingExercise = true
            // Keep the existing catalog cells moving with the table. Reloading them
            // here leaves outgoing snapshots drawn across the incoming workout row.
            table.performBatchUpdates {
                table.insertRows(at: addedRows, with: .fade)
            } completion: { [weak self] _ in
                guard let self else { return }
                self.insertingExercise = false
                self.rankedQuery = nil
                UIView.performWithoutAnimation { self.render() }
            }
            table.layoutIfNeeded()
        } else {
            // Swap filtering results instantly; FWFilterReveal supplies their motion.
            UIView.performWithoutAnimation {
                if !sessionChanged, table.numberOfSections == sections {
                    table.reloadSections(IndexSet(integersIn: 1..<sections), with: .none)
                } else {
                    table.reloadData()
                }
                table.layoutIfNeeded()
            }
        }
        if wasAtTop { offset.y = -table.adjustedContentInset.top }
        table.setContentOffset(offset, animated: false)
        // UIKit owns the entire insertion; do not stack a layer translation on it.
        for (index, path) in (canInsert ? [] : addedRows).enumerated() {
            guard let cell = table.cellForRow(at: path) else { continue }
            FWFilterReveal.animate(cell.layer, index: index,
                                 reduceMotion: UIAccessibility.isReduceMotionEnabled,
                                 offset: 0, duration: 0.24)
        }
    }

    /// Same scopes as SGym's session search: "All", then exercise types or muscle groups.
    private func rebuildPills() {
        if filterMode == .types {
            filterScopes = [.all] + FWEquipment.types(in: store.catalog, keeping: query.equipment).map {
                FWFilterScope(id: "type-\($0)", title: FWEquipment.title(for: $0), type: $0)
            }
        } else {
            filterScopes = [.all] + FWMuscleGroup.allCases.map {
                FWFilterScope(id: "muscle-\($0.rawValue)", title: $0.rawValue, muscle: $0)
            }
        }
        let selected = filterScopes.firstIndex {
            $0.type.map { query.equipment == [$0] } ?? $0.muscle.map { query.muscleGroup == $0 } ?? false
        } ?? 0
        pillBar.reduceMotion = UIAccessibility.isReduceMotionEnabled
        pillBar.configure(
            tabs: filterScopes.map { FWGlassPillItem(id: $0.id, title: $0.title, accent: FWTheme.accent) },
            position: CGFloat(selected)
        )
    }

    private func selectFilter(at index: Int) {
        guard filterScopes.indices.contains(index) else { return }
        apply(filterScopes[index])
    }

    private func apply(_ scope: FWFilterScope) {
        let nextEquipment: Set<String> = scope.type.map { [$0] } ?? []
        let changed = query.equipment != nextEquipment || query.muscleGroup != scope.muscle
        table.layer.removeAnimation(forKey: "filterContentChange")
        for cell in table.visibleCells { cell.layer.removeAnimation(forKey: "filterReveal") }
        query.equipment = scope.type.map { [$0] } ?? []
        query.categories.removeAll()
        query.muscleGroup = scope.muscle
        rowOffsets.removeAll()
        refreshResults(sessionChanged: false)
        if changed { animateFilteredRows() }
    }

    /// Tapping "All" again lists every pill, like SGym's category menu.
    private func showFilterMenu() {
        guard query.equipment.isEmpty, query.muscleGroup == nil, filterScopes.count > 1 else { return }
        let menu = UIAlertController(title: "Choose a category", message: nil, preferredStyle: .actionSheet)
        for scope in filterScopes.dropFirst() {
            menu.addAction(UIAlertAction(title: scope.title, style: .default) { [weak self] _ in self?.apply(scope) })
        }
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.sourceView = pillBar
        menu.popoverPresentationController?.sourceRect = pillBar.bounds
        present(menu, animated: true)
    }

    /// Switches the pills between exercise types and muscle groups, starting at "All".
    private func toggleFilterMode() {
        UISelectionFeedbackGenerator().selectionChanged()
        pillBar.layer.removeAnimation(forKey: "filterContentChange")
        filterMode = filterMode == .types ? .muscles : .types
        updateFilterModeItem()
        rankedQuery = nil  // the pills change even when the query doesn't
        apply(.all)
        pillBar.animateReplacement()
    }

    private func animateFilteredRows() {
        guard table.window != nil, !table.isHidden else { return }
        let paths = (table.indexPathsForVisibleRows ?? []).filter { $0.section > 0 }.sorted()
        for (index, path) in paths.prefix(5).enumerated() {
            guard let cell = table.cellForRow(at: path) else { continue }
            FWFilterReveal.animate(cell.layer, index: index, reduceMotion: UIAccessibility.isReduceMotionEnabled)
        }
    }

    private func updateFilterModeItem() {
        filterModeItem.accessibilityLabel = filterMode == .types ? "Filter by muscles" : "Filter by exercise types"
        filterModeItem.accessibilityValue = filterMode == .types ? "Exercise types" : "Muscle categories"
    }

    private func startSession() { }
    private func finish() {
        guard !finishing else { return }
        finishing = true
        Task {
            guard await removal.flush() else { finishing = false; return }
            await store.finishWorkout()
            finishing = false
        }
    }

    /// Section 0 is the live session; each later section is one muscle group (or a single message row).
    func numberOfSections(in tableView: UITableView) -> Int { 1 + max(groups.count, 1) }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return searchShown ? 0 : visibleExercises.count }
        if showsGrid, let entry = groups[fwSafe: section - 1] {
            return (entry.exercises.count + FWExerciseCardGridCell.columns - 1) / FWExerciseCardGridCell.columns
        }
        return 1
    }

    /// With one muscle picked, or when results fall into only one or two
    /// categories, exercises show as a 3-column grid instead of sideways rows.
    private var showsGrid: Bool {
        !groups.isEmpty && ((query.muscleGroup != nil && fallbackFilter == nil) || groups.count <= 2)
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        if section == 0 { return .leastNormalMagnitude }
        if section == 1, fallbackFilter != nil, !groups.isEmpty { return 84 }
        return groups.isEmpty ? 36 : 40
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 0, let exercise = visibleExercises[fwSafe: indexPath.row] {
            let cardWidth = tableView.bounds.width - tableView.layoutMargins.left - tableView.layoutMargins.right
            return FWSessionExerciseCell.height(for: exercise, cardWidth: cardWidth)
        }
        // The table has self-sizing turned off (estimatedRowHeight = 0), so
        // the message row needs an explicit height or its two lines overlap.
        if groups.isEmpty { return showsCreateMatch ? 112 : 64 }
        return FWExerciseCardRowCell.cardHeight + FWExerciseCardRowCell.spacing
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        section == 0 && !searchShown ? 8 : 0
    }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        nil
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        if section == 0 { return nil }
        guard groups.indices.contains(section - 1) else { return catalogHeader }
        if section == 1, let filter = fallbackFilter {
            return fallbackHeader(filter: filter, title: sectionTitle(section - 1))
        }
        let key = sectionKey(section - 1)
        if let header = groupHeaders[key] { return header }
        let label = UILabel()
        label.text = sectionTitle(section - 1)
        label.font = .systemFont(ofSize: 20, weight: .bold)
        label.textColor = .label
        label.accessibilityTraits = .header
        let header = FWCatalogHeaderView()
        header.label = label
        groupHeaders[key] = header
        return header
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            return sessionCell(tableView, indexPath)
        }
        return catalogCell(tableView, indexPath)
    }

    private func sessionCell(_ tableView: UITableView, _ indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "session", for: indexPath) as! FWSessionExerciseCell
        if let exercise = visibleExercises[fwSafe: indexPath.row] {
            let icon = store.catalog.first { $0.id == exercise.exerciseId }?.icon
            cell.configure(exercise, icon: icon)
            cell.onOpen = { [weak self] in self?.open(exercise) }
            cell.onRemove = { [weak self, weak cell] in self?.remove(exercise, from: cell) }
            cell.onReveal = { [weak self, weak cell] in self?.closeRevealedRows(except: cell) }
        }
        return cell
    }

    private func catalogCell(_ tableView: UITableView, _ indexPath: IndexPath) -> UITableViewCell {
        guard let entry = groups[fwSafe: indexPath.section - 1] else {
            let cell = tableView.dequeueReusableCell(withIdentifier: "catalog", for: indexPath)
            var content = UIListContentConfiguration.cell()
            content.textProperties.alignment = .center
            content.secondaryTextProperties.alignment = .center
            content.textToSecondaryTextVerticalPadding = 6
            if showsCreateMatch, let name = creatableName {
                // The create button itself floats above the filter pills.
                content.text = "No exercises match “\(name)”"
                content.textProperties.font = .preferredFont(forTextStyle: .headline)
                content.textProperties.numberOfLines = 2
                content.secondaryText = "Check the spelling or filter, or create it as a new exercise."
                content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
                content.secondaryTextProperties.color = .secondaryLabel
                content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 20, leading: 24, bottom: 20, trailing: 24)
            } else {
                content.text = store.catalog.isEmpty ? "Exercises are still loading" : "Try another muscle, name, or equipment"
                content.textProperties.color = .secondaryLabel
            }
            cell.contentConfiguration = content
            cell.backgroundConfiguration = .clear()
            cell.selectionStyle = .none
            cell.accessibilityTraits = .staticText
            return cell
        }
        if showsGrid {
            let cell = tableView.dequeueReusableCell(withIdentifier: "grid", for: indexPath) as! FWExerciseCardGridCell
            let start = indexPath.row * FWExerciseCardGridCell.columns
            let slice = entry.exercises.dropFirst(start).prefix(FWExerciseCardGridCell.columns)
            cell.configure(items: ArraySlice(slice.map(cardItem)))
            cell.onTap = { [weak self] exercise in self?.addAndOpen(exercise) }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "cards", for: indexPath) as! FWExerciseCardRowCell
        let group = sectionKey(indexPath.section - 1)
        let othersLabels = entry.group == nil && indexPath.section - 1 != addedGroupIndex
            ? Dictionary(store.othersDoing.map { ($0.id, $0.label()) }, uniquingKeysWith: { first, _ in first })
            : [:]
        let items = entry.exercises.map { exercise in
            FWExerciseCardRowCell.Item(
                exercise: exercise,
                lastUsed: othersLabels[exercise.id] ?? store.lastUsed[exercise.id].map { FWRecency.label(sinceMilliseconds: $0) },
                added: store.session?.sessionExerciseId(for: exercise.id) != nil,
                highlight: query.text
            )
        }
        cell.onScroll = nil
        cell.configure(items: items, scrollOffset: rowOffsets[group])
        cell.onTap = { [weak self] exercise in self?.addAndOpen(exercise) }
        cell.onScroll = { [weak self] offset in self?.rowOffsets[group] = offset }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0, let exercise = visibleExercises[fwSafe: indexPath.row] else { return }
        open(exercise)
    }

    private func addAndOpen(_ exercise: FWCatalogExercise) {
        guard !adding else { return }
        adding = true
        Task {
            defer { self.adding = false }
            do {
                let sessionExerciseId: String
                if let existing = store.session?.sessionExerciseId(for: exercise.id) {
                    // Tapping an exercise that's waiting to be removed brings it back.
                    if removal.pending?.id == existing { undoRemoval() }
                    sessionExerciseId = existing
                } else {
                    sessionExerciseId = try store.addExercise(exercise.id)
                }
                open(sessionExerciseId)
            } catch {
                presentError(error)
            }
        }
    }

    /// Rows reveal their own round trash button (FWSessionExerciseCell), so the
    /// table's clipped swipe actions are off.
    func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        nil
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === table else { return }
        closeRevealedRows()
    }

    private func closeRevealedRows(except keep: UITableViewCell? = nil) {
        for case let cell as FWSessionExerciseCell in table.visibleCells where cell !== keep && cell.isRevealed {
            cell.close()
        }
    }

    /// The workout's exercises minus any waiting to be removed.
    private var visibleExercises: [FWSessionExercise] {
        let hidden = removal.hiddenIDs
        return (store.session?.exercises ?? []).filter { !hidden.contains($0.id) }
    }

    /// Fades the row out and offers Undo; the server delete waits for the toast.
    private func remove(_ exercise: FWSessionExercise, from cell: FWSessionExerciseCell?) {
        commitPendingRemoval()
        guard !searchShown, !finishing,
              let row = visibleExercises.firstIndex(where: { $0.id == exercise.id }) else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        if cell?.dissolve() == true { cell?.alpha = 0 }
        removal.schedule(exercise)
        table.performBatchUpdates {
            table.deleteRows(at: [IndexPath(row: row, section: 0)], with: .fade)
        }
        showUndoToast(for: exercise)
        updateOverview()
    }

    private func undoRemoval() {
        guard let exercise = removal.undo() else { return }
        FWParticleDissolve.cancel(in: view.window)
        hideUndoToast()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        guard !searchShown, let row = visibleExercises.firstIndex(where: { $0.id == exercise.id }) else {
            table.reloadData()
            updateOverview()
            return
        }
        table.performBatchUpdates {
            table.insertRows(at: [IndexPath(row: row, section: 0)], with: .fade)
        }
        updateOverview()
    }

    /// Sends the waiting removal to the server (toast expired, another removal, or backgrounding).
    private func commitPendingRemoval() {
        removal.commit()
    }

    private func configureUndoToast() {
        undoToast.translatesAutoresizingMaskIntoConstraints = false
        undoToast.alpha = 0
        undoToast.isHidden = true
        undoToast.onUndo = { [weak self] in self?.undoRemoval() }
        view.addSubview(undoToast)
        NSLayoutConstraint.activate([
            undoToast.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            undoToast.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            undoToast.bottomAnchor.constraint(equalTo: searchContainer.topAnchor, constant: -10),
        ])
    }

    private static let createMatchHeight: CGFloat = 54

    /// True when a search found nothing and its text can name a new exercise.
    private var showsCreateMatch: Bool {
        searchShown && groups.isEmpty && creatableName != nil && !store.catalog.isEmpty
    }

    private func configureCreateMatchButton() {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .prominentGlass()
        } else {
            configuration = .filled()
            configuration.cornerStyle = .capsule
        }
        configuration.baseBackgroundColor = FWTheme.accent
        configuration.baseForegroundColor = .white
        configuration.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .bold))
        configuration.imagePadding = 8
        configuration.titleLineBreakMode = .byTruncatingMiddle
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 18, weight: .semibold)
            return attributes
        }
        createMatchButton.configuration = configuration
        createMatchButton.translatesAutoresizingMaskIntoConstraints = false
        createMatchButton.alpha = 0
        createMatchButton.isHidden = true
        createMatchButton.addAction(UIAction { [weak self] _ in
            guard let self, let name = self.creatableName else { return }
            self.createExercise(named: name)
        }, for: .primaryActionTriggered)
        view.addSubview(createMatchButton)
        NSLayoutConstraint.activate([
            createMatchButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            createMatchButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            createMatchButton.heightAnchor.constraint(equalToConstant: Self.createMatchHeight),
            createMatchButton.bottomAnchor.constraint(equalTo: searchContainer.topAnchor, constant: -12),
        ])
    }

    private func updateCreateMatchButton() {
        let show = showsCreateMatch && !searchContainer.isHidden
        if show, let name = creatableName {
            createMatchButton.configuration?.title = "Create “\(name)”"
            createMatchButton.accessibilityLabel = "Create exercise \(name)"
        }
        guard show != createMatchShown else { return }
        createMatchShown = show
        updateSearchInset()
        let reduce = UIAccessibility.isReduceMotionEnabled
        let hidden = CGAffineTransform(translationX: 0, y: 12)
        if show {
            createMatchButton.isHidden = false
            view.bringSubviewToFront(createMatchButton)
            createMatchButton.transform = reduce ? .identity : hidden
        }
        UIView.animate(withDuration: show ? 0.24 : 0.16, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
            self.createMatchButton.alpha = show ? 1 : 0
            self.createMatchButton.transform = show || reduce ? .identity : hidden
        } completion: { _ in
            if !self.createMatchShown { self.createMatchButton.isHidden = true }
        }
    }

    private func showUndoToast(for exercise: FWSessionExercise) {
        undoToast.layer.removeAllAnimations()
        undoToast.show(name: exercise.name)
        undoToast.isHidden = false
        view.bringSubviewToFront(undoToast)
        let reduce = UIAccessibility.isReduceMotionEnabled
        undoToast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.9, y: 0.9)
        UIView.animate(withDuration: reduce ? 0.2 : 0.45, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.undoToast.alpha = 1
            self.undoToast.transform = .identity
        }
        UIAccessibility.post(notification: .announcement, argument: "Removed \(exercise.name). Undo available.")
    }

    private func hideUndoToast() {
        guard !undoToast.isHidden else { return }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState]) {
            self.undoToast.alpha = 0
            if !UIAccessibility.isReduceMotionEnabled {
                self.undoToast.transform = CGAffineTransform(translationX: 0, y: 16).scaledBy(x: 0.95, y: 0.95)
            }
        } completion: { _ in
            if self.undoToast.alpha == 0 { self.undoToast.isHidden = true }
        }
    }

    private func open(_ exercise: FWSessionExercise) {
        open(exercise.id)
    }

    private func open(_ sessionExerciseId: String) {
        guard presentedViewController == nil else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        let controller = FWExercisePagerViewController(store: store, sessionExerciseId: sessionExerciseId)
        let sheet = UINavigationController(rootViewController: controller)
        sheet.modalPresentationStyle = .pageSheet
        if let presentation = sheet.sheetPresentationController {
            presentation.detents = [.large()]
            presentation.prefersGrabberVisible = false
        }
        present(sheet, animated: true)
    }

    private func goBackFromSession() {
        commitPendingRemoval()
        store.dismissWorkout()
    }

    private func cardItem(_ exercise: FWCatalogExercise) -> FWExerciseCardRowCell.Item {
        FWExerciseCardRowCell.Item(
            exercise: exercise,
            lastUsed: store.lastUsed[exercise.id].map { FWRecency.label(sinceMilliseconds: $0) },
            added: store.session?.sessionExerciseId(for: exercise.id) != nil,
            highlight: query.text
        )
    }

    private func sectionTitle(_ index: Int) -> String {
        if index == addedGroupIndex { return "In this workout" }
        return groups[fwSafe: index]?.group?.rawValue ?? "Others are doing"
    }

    private func sectionKey(_ index: Int) -> String {
        index == addedGroupIndex ? "added" : Self.rowKey(groups[fwSafe: index]?.group)
    }

    private static func rowKey(_ group: FWMuscleGroup?) -> String {
        group?.rawValue ?? "others"
    }

    /// SGym's "Others are doing": exercises in other people's live workouts
    /// that aren't in this one, shown above the catalog while not filtering.
    private func othersDoing() -> [FWCatalogExercise] {
        guard query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              query.equipment.isEmpty, query.categories.isEmpty, query.muscleGroup == nil,
              let session = store.session else { return [] }
        let catalog = Dictionary(store.catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return store.othersDoing.compactMap { catalog[$0.id] }
            .filter { session.sessionExerciseId(for: $0.id) == nil }
    }

    /// The selected type or muscle pill (or category filter), named for the "no matches here" note.
    private var activeFilterTitle: String? {
        if let group = query.muscleGroup { return group.rawValue }
        if !query.equipment.isEmpty {
            return query.equipment.sorted().map(FWEquipment.title(for:)).joined(separator: ", ")
        }
        if !query.categories.isEmpty { return query.categories.sorted().joined(separator: ", ") }
        return nil
    }

    /// First header when the selected filter had no matches: a short note above the first group's title.
    private func fallbackHeader(filter: String, title: String) -> UIView {
        let label = UILabel()
        label.numberOfLines = 0
        let text = NSMutableAttributedString(
            string: "Nothing in \(filter). Showing matches from all exercises.\n",
            attributes: [.font: UIFont.preferredFont(forTextStyle: .subheadline), .foregroundColor: UIColor.secondaryLabel]
        )
        let spacing = NSMutableParagraphStyle()
        spacing.paragraphSpacing = 10
        text.addAttribute(.paragraphStyle, value: spacing, range: NSRange(location: 0, length: text.length))
        text.append(NSAttributedString(string: title, attributes: [.font: UIFont.systemFont(ofSize: 20, weight: .bold), .foregroundColor: UIColor.label]))
        label.attributedText = text
        label.accessibilityLabel = "Nothing in \(filter). Showing matches from all exercises. \(title)"
        let header = FWCatalogHeaderView()
        header.label = label
        return header
    }

    /// The search text, when there is some, as a new exercise's name.
    private var creatableName: String? {
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private func createExercise(named name: String? = nil) {
        let sheet = FWCreateExerciseViewController.sheet(store: store, name: name ?? creatableName ?? "") { [weak self] exerciseId in
            guard let self else { return }
            guard self.store.session != nil else { return }
            self.searchController.searchBar.text = nil
            self.searchController.isActive = false
            if let exercise = self.store.catalog.first(where: { $0.id == exerciseId }) {
                self.addAndOpen(exercise)
            }
        }
        present(sheet, animated: true)
    }

    private func editStartTime(_ start: Date) {
        let sheet = FWStartTimePickerViewController.sheet(start: start) { [weak self] date in
            guard let self else { return }
            Task {
                do {
                    try await self.store.updateStartTime(date)
                    self.controls.update(startedAt: self.store.session?.startedAt)
                } catch {
                    self.presentError(error)
                }
            }
        }
        present(sheet, animated: true)
    }

    private func presentError(_ error: Error) {
        let alert = UIAlertController(title: "Couldn't update the workout", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

/// Fades scrolling cards into the screen background before they reach the filters.
private final class FWSearchBackdropView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            (view: FWSearchBackdropView, _: UITraitCollection) in
            view.setNeedsLayout()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let gradient = layer as? CAGradientLayer else { return }
        let background = FWTheme.exerciseBackground.resolvedColor(with: traitCollection)
        // Ease-in-out ramp that tops out below full opacity, so cards stay
        // faintly visible behind the pills and search bar.
        let peak: CGFloat = 0.86
        let rampEnd: CGFloat = 0.45
        let steps = 10
        let stops = (0...steps).map { CGFloat($0) / CGFloat(steps) }
        gradient.colors = stops.map { t in
            let x = min(1, t / rampEnd)
            let eased = x * x * (3 - 2 * x)
            return background.withAlphaComponent(peak * eased).cgColor
        }
        gradient.locations = stops.map { NSNumber(value: Double($0)) }
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
    }
}

private extension Array {
    subscript(fwSafe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// Section header whose title lines up with the first card in the table, wherever the table puts the header.
private final class FWCatalogHeaderView: UIView {
    var label: UILabel? {
        didSet {
            oldValue?.removeFromSuperview()
            if let label { addSubview(label) }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let label else { return }
        var cardLeading: CGFloat = 20
        if let table = superview as? UITableView, table.numberOfSections > 1, table.numberOfRows(inSection: 1) > 0 {
            cardLeading = table.rectForRow(at: IndexPath(row: 0, section: 1)).minX
        }
        let x = cardLeading - frame.minX + 4
        let size = label.sizeThatFits(CGSize(width: max(bounds.width - x - 16, 0), height: bounds.height))
        label.frame = CGRect(x: x, y: bounds.height - size.height - 4, width: size.width, height: size.height)
    }
}

private enum FWFilterMode: String {
    case types, muscles

    static let defaultsKey = "FastGym.filterMode"
    static var saved: FWFilterMode {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(FWFilterMode.init(rawValue:)) ?? .types
    }
}

private struct FWFilterScope {
    let id: String
    let title: String
    var type: String?
    var muscle: FWMuscleGroup?

    static let all = FWFilterScope(id: "all", title: "All")
}
