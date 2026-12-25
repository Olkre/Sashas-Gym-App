import SwiftUI
import UIKit

final class SessionViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating, UISearchControllerDelegate, UISearchBarDelegate, UIGestureRecognizerDelegate {
    private let store: GymStore
    private var observer: UUID?
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let searchContainer = UIView()
    private let searchBackdrop = SearchBackdropView()
    private let searchController = UISearchController(searchResultsController: nil)
    private let controls = SessionControlStrip()
    /// A labeled capsule in the top bar, beside the grid menu, until the first
    /// exercise: one tap at the gym door, and it never moves the workout below it.
    private lazy var gymCheckInItem: UIBarButtonItem = {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = .prominentGlass() } else { configuration = .borderedProminent() }
        configuration.title = AppLanguage.text("Check in")
        configuration.image = UIImage(systemName: GymCheckIn.symbol,
                                      withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        configuration.imagePadding = 6
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 18)
        configuration.baseForegroundColor = .white
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
            return attributes
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.openGymCheckIn() })
        button.tintColor = Theme.accent
        // Press and hold offers to hide it for this workout.
        button.menu = UIMenu(children: [
            UIAction(title: AppLanguage.text("Hide for this workout"), image: UIImage(systemName: "eye.slash")) { [weak self] _ in
                self?.hideGymCheckIn()
            },
        ])
        button.accessibilityLabel = AppLanguage.text(GymCheckIn.title)
        button.accessibilityHint = AppLanguage.text("Press and hold to hide for this workout")
        button.accessibilityIdentifier = "workout.gymCheckIn"
        let item = UIBarButtonItem(customView: button)
        if #available(iOS 26.0, *) { item.hidesSharedBackground = true }
        item.isHidden = true
        return item
    }()
    private let coachResponder: WorkoutCoachSearchView.Responder?
    private lazy var coachSearch = WorkoutCoachSearchView(store: store, responder: coachResponder)
    private let recentSearchesView = RecentSearchQueriesView()
    private var recentSearchQueries: [String] = []
    private var coachToOpenAfterSearch: [CoachChatMessage]?
    private var showsCoachSearch: Bool {
        AISettings.enabled && searchShown && store.session != nil && !query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (results.isEmpty || WorkoutCoachSearch.isQuestion(query.text) || WorkoutCoachSearch.editsStartTime(query.text))
    }
    /// The Coach card in the table header. While it would only show its Ask
    /// Coach button and the Create row is up, that button sits in the Create row instead.
    private var showsCoachHeader: Bool {
        showsCoachSearch && !(createMatchShown && coachSearch.isIdle)
    }
    private var showsRecentSearches: Bool {
        SearchHistorySettings.enabled && searchShown && store.session != nil && store.phase == .ready
            && query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !recentSearchQueries.isEmpty
    }
    /// Break timer, elapsed time and End Session, with room above and below.
    private let overview = WeeklyOverviewView()
    /// A saved Coach plan, suggested under the body map until started or dismissed.
    private let planSuggestion = PlannedWorkoutSuggestionView()
    private var suggestedPlan: WorkoutPlan?
    private var planSuggestionBusy = false
    private var transitioningSuggestedPlan = false
    private var planAdjusting = false
    /// The plan dismissed today, so turning "AI plan" back on can show it again.
    private var dismissedPlanToday: WorkoutPlan?
    /// A dismissed plan shown again from the menu. It's archived on the server,
    /// so a refresh that finds no plan keeps it instead of hiding it.
    private var restoredPlanID: String?
    private var planSuggestionTask: Task<Void, Never>?
    /// A plan just added from the card: Undo takes its exercises back out.
    /// The plan is archived only once the toast goes away, so Undo can bring the card back.
    private struct PendingPlanUndo {
        let plan: WorkoutPlan
        let addedIDs: [String]
        let previousTargets: [String: [SuggestedSet]]
        let importedTargets: [String: [SuggestedSet]]
        let timer: Timer
    }
    private var pendingPlanUndo: PendingPlanUndo?
    /// "Plan this session": shown in the card's place while the workout is empty and no plan is waiting.
    private let planPrompt = PlanSessionPromptView()
    /// The first suggestion fetch finished, so an empty slot really means "no plan".
    private var planSuggestionLoaded = false
    private let undoToast = UndoToast()
    /// Suggested next exercises, under the workout's exercise list.
    private let nextRow = NextExerciseRowView()
    private let nextFooter = NextExerciseFooterView()
    private let nextMemory = NextExerciseMemory()
    private var nextStrip: NextExercises.Strip?
    private var nextKey = ""
    /// Large "Create “…”" button for a search with no match, just above the
    /// filter pills so it sits by the search bar and the thumb.
    private let createMatchButton = UIButton(type: .system)
    /// Ask Coach, beside the Create button in the same row.
    private let createMatchAsk = UIButton(type: .system)
    private let createMatchRow = UIStackView()
    private var createMatchShown = false
    /// When the search does match exercises, creating one is a quiet button
    /// after the results instead of the floating row.
    private let createFooter = UIView()
    private let createFooterButton = UIButton(type: .system)
    private var createFooterShown = false
    private lazy var removal = ExerciseRemoval { [store] id in
        try await store.removeExercise(id)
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
    private lazy var controlsHeight = controls.heightAnchor.constraint(equalToConstant: SessionControlStrip.height)
    /// Wide screens (an open iPhone Duo) keep the controls and body map in a
    /// left column, with the exercise list on the right.
    private let sideScroll = UIScrollView()
    /// Lets card rows run under a side bar to the screen edge, but not into the left column.
    private let listClip = UIView()
    private let panel = UIView()
    /// Takes the panel's place above the list in two columns; holds the Coach search card.
    private let listHeader = UIView()
    private var isTwoColumn = false
    private var gymCheckInWasShown = false
    /// The bar's buttons sit 11 pt past the safe edge, so this leaves the same 20 pt gap as between the columns.
    private static let columnTrailing: CGFloat = 9
    private var panelWidth: CGFloat { isTwoColumn ? sideScroll.bounds.width : table.bounds.width }
    private var fullWidthLeading: NSLayoutConstraint?
    private var secondColumnLeading: NSLayoutConstraint?
    private var tableLeading: NSLayoutConstraint?
    private func headerHeight(contentTop: CGFloat) -> CGFloat {
        if searchShown, !isTwoColumn {
            if showsCoachHeader {
                return contentTop + coachSearch.height(for: max(1, table.bounds.width - 40)) + 12
            }
            if showsRecentSearches {
                return contentTop + recentSearchesView.height(for: max(1, table.bounds.width)) + 8
            }
            return contentTop
        }
        return contentTop + overview.height + 12 + planSuggestionHeight
    }
    /// SGym's glass filter pills, showing exercise types or muscle groups.
    private let pillBar = GlassPillTrack()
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
        item.accessibilityLabel = AppLanguage.text("Create exercise")
        return item
    }()
    /// Restored on launch: the last grouping picked with the filter button.
    private var filterMode = FilterMode.saved {
        didSet { UserDefaults.standard.set(filterMode.rawValue, forKey: FilterMode.defaultsKey) }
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
    private var filterScopes: [FilterScope] = []
    private let countLabel = UILabel()
    private let catalogHeader = CatalogHeaderView()
    private var groupHeaders: [String: CatalogHeaderView] = [:]
    /// Catalog rows by muscle group. A nil group is SGym's "Others are doing" row.
    private var groups: [(group: MuscleGroup?, exercises: [CatalogExercise])] = []
    private var rowOffsets: [String: CGFloat] = [:]
    private var query = ExerciseQuery()
    private var results: [CatalogExercise] = []
    /// Index in `groups` of the closing "In this workout" section, when any match is already added.
    private var addedGroupIndex: Int?
    private var clockTimer: Timer?
    private var renderedSession: WorkoutSession?
    /// Planned targets the rows were drawn with; a rejected one must leave the row's preview.
    private var renderedPlanned: [String: [SuggestedSet]] = [:]
    private var renderedWeightUnit: String?
    private var chipSignature = ""
    /// What `results` was ranked from; unchanged inputs skip the re-rank and table reload.
    private var rankedQuery: ExerciseQuery?
    private var rankedCatalog = -1
    private var rankedReady = false
    private var starting = false
    private var adding = false
    private var exerciseToOpenAfterSearch: String?
    private var searchHeight: NSLayoutConstraint?
    /// Pins the filter chips above the floating glass toolbar / search.
    private var searchBottom: NSLayoutConstraint?
    /// The grid menu: training features, plus the session photo while a workout is open.
    private var featuresItem: UIBarButtonItem?
    private var renderedPhoto: String??
    private var uploadingPhoto = false

    init(store: GymStore, coachResponder: WorkoutCoachSearchView.Responder? = nil) {
        self.store = store
        self.coachResponder = coachResponder
        super.init(nibName: nil, bundle: nil)
        // The workout keeps its own search toolbar, so the Home / Coach / Profile
        // menu steps aside the way it does for Exercises and other detail screens.
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        coachSearch.cancel()
        clockTimer?.invalidate()
        if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
        if let observer { store.stopObserving(observer) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(planDeleted(_:)), name: .workoutPlanDeleted, object: store)
        // No title: the control strip heads the screen.
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.backButtonDisplayMode = .minimal
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "chevron.left"),
            primaryAction: UIAction { [weak self] _ in self?.goBackFromSession() }
        )
        navigationItem.leftBarButtonItem?.accessibilityLabel = AppLanguage.text("Back")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "person.crop.circle"),
            primaryAction: UIAction { [weak self] _ in self?.showAccountMenu() }
        )
        navigationItem.rightBarButtonItem?.accessibilityLabel = AppLanguage.text("Account")
        let features = UIBarButtonItem(image: UIImage(systemName: "square.grid.2x2"), menu: UIMenu(children: [
            // Rebuilt each time the menu opens so the photo actions match the current session.
            UIDeferredMenuElement.uncached { [weak self] done in done(self?.gymCheckInMenuElements() ?? []) },
            UIDeferredMenuElement.uncached { [weak self] done in done(self?.photoMenuElements() ?? []) },
            UIDeferredMenuElement.uncached { done in
                let on = !NextExerciseSettings.isOff
                var items: [UIMenuElement] = [
                    UIAction(title: AppLanguage.text("Suggestions"), image: UIImage(systemName: "rectangle.stack"), state: on ? .on : .off) { [weak self] _ in
                        NextExerciseSettings.isOff = on
                        self?.render()
                    },
                ]
                if AISettings.enabled {
                    let planOn = !AIPlanVisibility.isHiddenToday
                    items.append(UIAction(title: AppLanguage.text("AI plan"), image: UIImage(systemName: "sparkles"), state: planOn ? .on : .off) { [weak self] _ in
                        self?.setAIPlanShown(!planOn)
                    })
                }
                done([UIMenu(options: .displayInline, children: items)])
            },
            // Friends who are training or online, one tap from linking.
            UIDeferredMenuElement.uncached { [weak self] done in
                guard let self, self.store.session != nil, self.store.cachedPartnerLink?.canInvite ?? true else { done([]); return }
                if let at = self.store.quickLinksFetchedAt, Date().timeIntervalSince(at) < 20 {
                    done(self.quickLinkMenuElements())
                    return
                }
                Task { @MainActor [weak self] in
                    await self?.store.refreshQuickLinks()
                    done(self?.quickLinkMenuElements() ?? [])
                }
            },
            UIMenu(options: .displayInline, children: [
                UIAction(title: AppLanguage.text("Workout history"), image: UIImage(systemName: "clock.arrow.circlepath")) { [weak self] _ in self?.openLibrary(plans: false) },
                UIAction(title: AppLanguage.text("Workout plans"), image: UIImage(systemName: "list.bullet.clipboard")) { [weak self] _ in self?.openLibrary(plans: true) },
                UIAction(title: AppLanguage.text("1RM calculator"), image: UIImage(systemName: "function")) { [weak self] _ in
                    self?.navigationController?.pushViewController(OneRepMaxViewController(), animated: true)
                },
                UIAction(title: AppLanguage.text("Input scrubbing"), image: UIImage(systemName: "hand.draw")) { [weak self] _ in
                    self?.presentInputScrubLesson()
                },
                UIAction(title: AppLanguage.text("Form check"), image: UIImage(systemName: "figure.strengthtraining.traditional")) { [weak self] _ in
                    guard let self else { return }
                    self.navigationController?.pushViewController(LiftFormViewController(store: self.store), animated: true)
                },
                UIDeferredMenuElement.uncached { [weak self] done in
                    guard AISettings.enabled else { done([]); return }
                    done([UIAction(title: AppLanguage.text("Coach"), image: UIImage(systemName: "sparkles")) { [weak self] _ in
                        guard let self else { return }
                        self.navigationController?.pushViewController(CoachViewController(store: self.store), animated: true)
                    }])
                },
                UIAction(title: AppLanguage.text("Workout together"), image: UIImage(systemName: "person.2")) { [weak self] _ in
                    guard let self else { return }
                    self.navigationController?.pushViewController(PartnerWorkoutViewController(store: self.store), animated: true)
                },
            ]),
        ]))
        features.accessibilityLabel = AppLanguage.text("Training features")
        featuresItem = features
        navigationItem.rightBarButtonItems = [navigationItem.rightBarButtonItem!, features, gymCheckInItem]
        view.backgroundColor = Theme.pageBackground
        definesPresentationContext = true
        configureTable()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (screen: SessionViewController, _) in
            screen.table.estimatedRowHeight = screen.usesAccessibleCatalog ? 100 : 0
            screen.table.reloadData()
            screen.resizeHeader()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refreshSetSummaries), name: WeightUnit.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(recentSearchesSettingChanged), name: SearchHistorySettings.didChange, object: nil)
        ParticleDissolve.prepare()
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
            MainActor.assumeIsolated {
                self?.commitPendingRemoval()
                self?.commitPendingPlanAdd()
            }
        }
        observer = store.observe { [weak self] in self?.render() }
        store.onWriteError = { [weak self] error in self?.presentError(error) }
        store.bootstrap()
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.updateClock()
        }
        render()
    }

    private func configureNextRow() {
        // The footer sits inside the list's side margins; the cards scroll past them to the screen edges.
        nextFooter.clipsToBounds = false
        nextFooter.row = nextRow
        nextRow.margin = 0
        nextRow.titleInset = 4
        // Same as the muscle group headers below it.
        nextRow.titleFont = .systemFont(ofSize: 20, weight: .bold)
        nextRow.fixedCardWidth = 156
        nextRow.isHidden = true
        nextRow.translatesAutoresizingMaskIntoConstraints = false
        nextFooter.addSubview(nextRow)
        NSLayoutConstraint.activate([
            nextRow.topAnchor.constraint(equalTo: nextFooter.topAnchor, constant: 12),
            nextRow.leadingAnchor.constraint(equalTo: nextFooter.leadingAnchor),
            nextRow.trailingAnchor.constraint(equalTo: nextFooter.trailingAnchor),
        ])
        nextRow.onPick = { [weak self] exercise in self?.addAndOpen(exercise) }
        nextRow.hideRowLabel = AppLanguage.text("Hide for this workout")
        nextRow.onHideRow = { [weak self] in
            guard let self, let id = self.store.session?.id else { return }
            NextExerciseSettings.hide(forSession: id)
            self.render()
        }
        nextRow.onDismiss = { [weak self] item in
            guard let self else { return }
            self.nextMemory.dismiss(item.exerciseId, after: self.visibleExercises.last?.exerciseId)
            self.render()
        }
    }

    private func configureTable() {
        configureNextRow()
        table.dataSource = self
        table.delegate = self
        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = Theme.pageBackground
        table.keyboardDismissMode = .onDrag
        table.separatorStyle = .none
        table.sectionHeaderTopPadding = 0
        // Grouped tables otherwise add a ~17pt footer after every muscle group.
        table.sectionFooterHeight = 0
        table.estimatedSectionFooterHeight = 0
        // Every row and header has a fixed height; exact sizes let category
        // taps scroll straight to a group that hasn't been laid out yet.
        table.estimatedRowHeight = usesAccessibleCatalog ? 100 : 0
        table.estimatedSectionHeaderHeight = 0
        if #available(iOS 26.0, *) {
            table.topEdgeEffect.style = .soft
            // Cards fade softly under the chips and search bar.
            table.bottomEdgeEffect.style = .soft
        }
        table.register(SessionExerciseCell.self, forCellReuseIdentifier: "session")
        table.register(UITableViewCell.self, forCellReuseIdentifier: "catalog")
        table.register(ExerciseCatalogListCell.self, forCellReuseIdentifier: "accessibleExercise")
        table.register(ExerciseCardRowCell.self, forCellReuseIdentifier: "cards")
        table.register(ExerciseCardGridCell.self, forCellReuseIdentifier: "grid")
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in
            Task {
                if self?.store.workoutSyncError != nil { self?.store.retry() }
                await self?.store.refreshSession()
                await self?.store.reloadCatalog()
                self?.table.refreshControl?.endRefreshing()
            }
        }, for: .valueChanged)
        table.refreshControl = refresh

        let header = panel
        header.frame = CGRect(x: 0, y: 0, width: 0, height: headerHeight(contentTop: 4 + controlsHeight.constant + 12))
        header.addSubview(overview)
        header.addSubview(planSuggestion)
        planSuggestion.isHidden = true
        planSuggestion.onStart = { [weak self] plan in self?.startSuggestedPlan(plan) }
        planSuggestion.onDismiss = { [weak self] plan in self?.dismissSuggestedPlan(plan) }
        planSuggestion.onAdjust = { [weak self] plan in self?.askToAdjustPlan(plan) }
        planSuggestion.catalogEntry = { [weak self] name in
            guard let self else { return nil }
            return PlanExerciseMatcher.resolve(name, catalog: store.catalog)
        }
        header.addSubview(planPrompt)
        planPrompt.isHidden = true
        planPrompt.addAction(UIAction { [weak self] _ in self?.generateSessionPlan() }, for: .touchUpInside)
        planPrompt.onHeightChange = { [weak self] in self?.animateHeaderResize() }
        header.addSubview(coachSearch)
        coachSearch.onEditStart = { [weak self] date in self?.editStartTime(date) }
        coachSearch.onHeightChange = { [weak self] in
            self?.updateCreateMatchAsk()
            self?.resizeHeader()
            self?.updateSearchInset()
        }
        coachSearch.onOpenExercise = { [weak self] exercise in self?.openCoachExercise(exercise) }
        coachSearch.onContinue = { [weak self] messages in self?.continueWithCoach(messages) }
        coachSearch.onSubmit = { [weak self] submitted in
            guard let self else { return }
            SearchQueryHistory.record(submitted, for: .exercises, account: self.store.accountCacheKey)
            self.refreshRecentSearches()
        }
        recentSearchesView.isHidden = true
        recentSearchesView.onSelect = { [weak self] selected in self?.applyRecentSearch(selected) }
        recentSearchesView.onClear = { [weak self] in self?.clearRecentSearches() }
        header.addSubview(recentSearchesView)
        overview.onHeightChange = { [weak self] _ in self?.resizeHeader() }
        overview.onSelectRegion = { [weak self] id, showsWeek in
            guard let self else { return }
            let week = Calendar.current.fastStartOfWeek(containing: Date())
            MuscleActivityViewController.present(
                region: id, scope: showsWeek ? .week(week) : .workout({ [weak self] in self?.store.session }, live: true),
                store: self.store, canvas: self.overview.canvas, from: self)
        }
        overview.onSelectCategory = { [weak self] name in self?.selectCategory(named: name) }
        overview.onAddExercise = { [weak self] exerciseId in self?.addSuggestedExercise(exerciseId) }
        controls.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: header.topAnchor, constant: 4),
            controls.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            controls.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),
            controlsHeight,
        ])
        table.tableHeaderView = header
        sideScroll.translatesAutoresizingMaskIntoConstraints = false
        sideScroll.alwaysBounceVertical = true
        sideScroll.showsVerticalScrollIndicator = false
        sideScroll.contentInsetAdjustmentBehavior = .never
        sideScroll.isHidden = true
        view.addSubview(sideScroll)
        listClip.clipsToBounds = true
        listClip.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(listClip)
        table.clipsToBounds = false
        listClip.addSubview(table)
        // No longer a direct subview, so name it for the bars' edge effects.
        setContentScrollView(table)
        table.addGestureRecognizer(listSwipe)
    }

    private func configureSearch() {
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.searchResultsUpdater = self
        searchController.delegate = self
        let searchBar = searchController.searchBar
        searchBar.placeholder = AppLanguage.text("Search or ask Coach")
        searchBar.delegate = self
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
        pillBar.accessibilityLabel = AppLanguage.text("Exercise filters")
        pillBar.translatesAutoresizingMaskIntoConstraints = false
        pillBar.onSelect = { [weak self] index in self?.selectFilter(at: index) }
        pillBar.onReselect = { [weak self] in self?.showFilterMenu() }

        searchContainer.backgroundColor = .clear
        searchContainer.translatesAutoresizingMaskIntoConstraints = false
        searchContainer.addSubview(pillBar)
        // The band from the pills down swallows taps, so nothing scrolled under
        // the pills and the glass toolbar can be tapped through them.
        searchBackdrop.passThroughHeight = 48
        searchBackdrop.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(bottomBandTapped)))
        searchBackdrop.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBackdrop)
        view.addSubview(searchContainer)
        let height = searchContainer.heightAnchor.constraint(equalToConstant: 44)
        searchHeight = height
        let bottom = searchContainer.bottomAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.bottomAnchor,
            constant: FilterPillPlacement.bottomConstant(toolbarTop: nil, safeAreaBottom: 0, toolbarHidden: false)
        )
        searchBottom = bottom
        let safe = view.safeAreaLayoutGuide
        let fullWidth = listClip.leadingAnchor.constraint(equalTo: safe.leadingAnchor)
        fullWidthLeading = fullWidth
        // The list and the panel each carry a 20 pt margin; sharing one leaves a 20 pt gap.
        // Scrolled cards stop halfway across that gap.
        secondColumnLeading = listClip.leadingAnchor.constraint(equalTo: safe.centerXAnchor)
        let listLeading = table.leadingAnchor.constraint(equalTo: listClip.leadingAnchor)
        tableLeading = listLeading
        NSLayoutConstraint.activate([
            sideScroll.topAnchor.constraint(equalTo: view.topAnchor),
            sideScroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sideScroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            sideScroll.trailingAnchor.constraint(equalTo: safe.centerXAnchor, constant: 10),
            table.topAnchor.constraint(equalTo: view.topAnchor),
            fullWidth,
            listClip.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            listClip.topAnchor.constraint(equalTo: view.topAnchor),
            listClip.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            listLeading,
            table.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            searchContainer.leadingAnchor.constraint(equalTo: table.leadingAnchor),
            searchContainer.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            bottom,
            searchBackdrop.topAnchor.constraint(equalTo: searchContainer.topAnchor, constant: -48),
            searchBackdrop.leadingAnchor.constraint(equalTo: table.leadingAnchor),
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

    @objc private func refreshSetSummaries() {
        table.reloadData()
        resizeHeader()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Warm the workout-together link so exercise pages open with their
        // You / partner switch already in place.
        if store.session != nil { Task { _ = await store.checkPartnerLink() } }
        navigationController?.setNavigationBarHidden(false, animated: animated)
        navigationController?.setToolbarHidden(store.session == nil || store.phase != .ready, animated: animated)
        // On the navigation controller's view so it also sees touches the
        // glass toolbar handles itself.
        navigationController?.view.addGestureRecognizer(toolbarSwipe)
        searchController.searchBar.placeholder = AppLanguage.text(AISettings.enabled ? "Search or ask Coach" : "Search exercises")
        overviewSignature = ""
        render()
        resizeHeader()
        refreshPlanSuggestion()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Starting a workout pushes this screen with an in-place transition that
        // completes without running the tab menu's hide animation. Reconcile
        // once the screen is actually up, including when coming back to it.
        (navigationController?.parent as? MainTabBarController)?.reconcileMenu()
        // Re-measure once the bar finishes sliding in, in case dynamic sizing differs from the resting estimate.
        updateFilterPillPlacement()
        // Give workout restoration a chance to present its exercise sheet first.
        Task { @MainActor [weak self] in
            guard let self, self.store.session != nil, !self.searchController.isActive,
                  InputScrubLesson.shouldOffer() else { return }
            self.presentInputScrubLesson()
        }
    }

    private func presentInputScrubLesson() {
        guard viewIfLoaded?.window != nil, navigationController?.topViewController === self else { return }
        let presenter: UIViewController = searchController.isActive ? searchController : self
        guard presenter.presentedViewController == nil,
              searchController.isActive || navigationController?.presentedViewController == nil else { return }
        let lesson = UINavigationController(rootViewController: InputScrubLessonViewController())
        lesson.modalPresentationStyle = .pageSheet
        lesson.sheetPresentationController?.prefersScrollingExpandsWhenScrolledToEdge = false
        presenter.present(lesson, animated: true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent { commitPendingPlanAdd() }
        coachSearch.cancel()
        navigationController?.setNavigationBarHidden(false, animated: animated)
        navigationController?.setToolbarHidden(true, animated: animated)
        toolbarSwipe.view?.removeGestureRecognizer(toolbarSwipe)
        // The streak from Start session sits in this screen's bar; it goes with it.
        StartSessionWave.dismissStreak()
    }

    /// The integrated search pill draws taller than its text field hit-tests;
    /// a tap on its rim lands here and still starts search.
    @objc private func bottomBandTapped(_ tap: UITapGestureRecognizer) {
        let field = searchController.searchBar.searchTextField
        guard field.window != nil, !field.isFirstResponder else { return }
        let pill = field.convert(field.bounds, to: view).insetBy(dx: -6, dy: -14)
        if pill.contains(tap.location(in: view)) { field.becomeFirstResponder() }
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
        guard !searchShown, !searchContainer.isHidden, presentedViewController == nil, filterScopes.count > 1,
              navigationController?.topViewController === self else { return false }
        var current = touch.view
        while let candidate = current, candidate !== table {
            if candidate is UIControl || candidate is UIScrollView
                || candidate is ExerciseCardRowCell || candidate is SessionExerciseCell { return false }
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
        updateColumns()
        if #available(iOS 26.0, *) {
            // The integrated search item otherwise keeps its phone-sized width
            // on the open Duo. Leave room for the two toolbar buttons and margins.
            let searchItem = navigationItem.searchBarPlacementBarButtonItem
            let width = isTwoColumn ? max(0, view.safeAreaLayoutGuide.layoutFrame.width - 152) : 0
            if abs(searchItem.width - width) > 0.5 { searchItem.width = width }
        }
        // Filters scroll past the edges of a phone, but not under a side bar.
        searchContainer.clipsToBounds = view.safeAreaInsets.left + view.safeAreaInsets.right > 0
        // Beside a side bar the system drops the rows' margin; keep them in line with the header.
        // The list already ends at the bar, so its margins leave the safe area out.
        let besideBar = view.safeAreaInsets.left + view.safeAreaInsets.right > 0
        if table.insetsLayoutMarginsFromSafeArea == besideBar { table.insetsLayoutMarginsFromSafeArea = !besideBar }
        let trailing = isTwoColumn ? Self.columnTrailing : 20
        if besideBar, abs(table.layoutMargins.right - trailing) > 0.5 { table.layoutMargins.right = trailing }
        if !besideBar, table.layoutMargins.right < 20 { table.layoutMargins.right = 20 }
        if table.layoutMargins.left < 20 { table.layoutMargins.left = 20 }
        updateFilterPillPlacement()
        updateSearchInset()
        resizeHeader()
    }

    /// Keep All / Chest / … just above the floating Search toolbar.
    /// Measured from the bar itself (see `FilterPillPlacement`): guessing its
    /// height on top of a safe area that already clears it parked the chips on
    /// top of the exercise list.
    private func updateFilterPillPlacement() {
        let hidden = navigationController?.isToolbarHidden ?? true
        let toolbarTop = FilterPillPlacement.toolbarTop(of: navigationController, in: view)
        let constant = FilterPillPlacement.bottomConstant(
            toolbarTop: toolbarTop,
            safeAreaBottom: view.safeAreaLayoutGuide.layoutFrame.maxY,
            toolbarHidden: hidden
        )
        guard let searchBottom, abs(searchBottom.constant - constant) > 0.5 else { return }
        searchBottom.constant = constant
        UIView.performWithoutAnimation {
            view.layoutIfNeeded()
        }
    }

    /// Moves the controls and body map between the list's header and the left column.
    private func updateColumns() {
        let wide = view.safeAreaLayoutGuide.layoutFrame.width >= HomeViewController.twoColumnMinimumWidth
            && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        guard wide != isTwoColumn else { return }
        isTwoColumn = wide
        table.tableHeaderView = nil
        tableLeading?.constant = wide ? -10 : 0
        if wide {
            fullWidthLeading?.isActive = false
            secondColumnLeading?.isActive = true
            panel.frame.origin = .zero
            sideScroll.addSubview(panel)
            listHeader.addSubview(coachSearch)
            listHeader.addSubview(recentSearchesView)
            table.tableHeaderView = listHeader
        } else {
            secondColumnLeading?.isActive = false
            fullWidthLeading?.isActive = true
            panel.addSubview(coachSearch)
            panel.addSubview(recentSearchesView)
            overview.mapHeight = WeeklyOverviewView.defaultMapHeight
            table.tableHeaderView = panel
        }
        sideScroll.isHidden = !wide || table.isHidden
        UIView.performWithoutAnimation { view.layoutIfNeeded() }
        // Row heights and the cards per row follow the list's width.
        table.reloadData()
    }

    /// The check-in button helps before the workout has started; once an exercise
    /// is in, the workout has begun and it goes.
    private var showsGymCheckIn: Bool {
        guard !searchShown, let session = store.session, store.phase == .ready else { return false }
        // The store still lists an exercise whose removal is waiting on undo; either list retires the button.
        return GymCheckIn.isOffered(forSession: session.id, startedAt: session.startedAt,
                                    hasExercises: !visibleExercises.isEmpty || !session.exercises.isEmpty)
    }

    private func animateGymCheckInChange() {
        updateGymCheckInItem()
    }

    private func updateGymCheckInItem() {
        let shows = showsGymCheckIn
        guard shows != gymCheckInWasShown || gymCheckInItem.isHidden == shows else { return }
        gymCheckInWasShown = shows
        gymCheckInItem.isHidden = !shows
    }

    /// Keeps the table header sized to its contents; the overview card's
    /// height changes while swiping between its pages.
    private func resizeHeader() {
        let header = panel
        let width = panelWidth
        controlsHeight.constant = controls.fittingHeight(width: width - 40, traits: traitCollection)
        var top = 4 + controlsHeight.constant + 12
        updateGymCheckInItem()
        overview.isHidden = searchShown && !isTwoColumn
        coachSearch.isHidden = !showsCoachHeader
        recentSearchesView.isHidden = !showsRecentSearches
        if isTwoColumn {
            resizeListHeader()
            // The body map takes the height left in its column.
            let inset = view.safeAreaInsets.top
            if abs(sideScroll.contentInset.top - inset) > 0.5 {
                sideScroll.contentInset.top = inset
                sideScroll.contentOffset.y = -inset
            }
            // As far from the bottom edge as the controls are from the top.
            let room = sideScroll.bounds.height - inset - top - planSuggestionHeight - inset - 4
            overview.mapHeight = max(WeeklyOverviewView.defaultMapHeight, room)
        } else if showsCoachHeader {
            coachSearch.frame = CGRect(x: 20, y: top, width: max(1, width - 40), height: coachSearch.height(for: max(1, width - 40)))
        } else if showsRecentSearches {
            recentSearchesView.frame = CGRect(x: 0, y: top, width: width, height: recentSearchesView.height(for: width))
        }
        // Full width: the card's pages travel with their margins.
        overview.frame = CGRect(x: 0, y: top, width: width, height: overview.height)
        layoutPlanSuggestion(below: top + overview.height + 12, width: width)
        let height = headerHeight(contentTop: top)
        if isTwoColumn {
            // At least a full column, so a short panel stays put.
            let size = CGSize(width: width, height: max(height, sideScroll.bounds.height - sideScroll.contentInset.top))
            if header.frame.size != size { header.frame = CGRect(origin: .zero, size: size) }
            if sideScroll.contentSize != size { sideScroll.contentSize = size }
            return
        }
        guard abs(header.frame.width - width) > 0.5 || abs(header.frame.height - height) > 0.5 else { return }
        header.frame.size = CGSize(width: width, height: height)
        table.tableHeaderView = header
    }

    /// In two columns only the Coach search card sits above the list.
    private func resizeListHeader() {
        let width = table.bounds.width
        let cardWidth = max(1, width - 20 - Self.columnTrailing)
        // Rows carry 3 pt above their card, so the first one lines up with the controls.
        var height: CGFloat = 1
        if showsCoachHeader {
            let cardHeight = coachSearch.height(for: cardWidth)
            coachSearch.frame = CGRect(x: 20, y: height, width: cardWidth, height: cardHeight)
            height += cardHeight + 12
        } else if showsRecentSearches {
            let cardHeight = recentSearchesView.height(for: width)
            recentSearchesView.frame = CGRect(x: 0, y: height, width: width, height: cardHeight)
            height += cardHeight + 8
        }
        guard abs(listHeader.frame.width - width) > 0.5 || abs(listHeader.frame.height - height) > 0.5 else { return }
        listHeader.frame.size = CGSize(width: width, height: height)
        table.tableHeaderView = listHeader
    }

    /// The table header and its manually laid-out body map need their final
    /// width before the launch cover is removed.
    func prepareForLaunchReveal() {
        UIView.performWithoutAnimation {
            view.setNeedsLayout()
            view.layoutIfNeeded()
            table.layoutIfNeeded()
            resizeHeader()
            overview.setNeedsLayout()
            overview.layoutIfNeeded()
            table.layoutIfNeeded()
        }
    }

    /// Adds a coach suggestion to the workout and opens its card, as tapping it in
    /// the workout does. It works offline too; the store queues it.
    private func addSuggestedExercise(_ exerciseId: String) {
        do {
            open(try store.addExercise(exerciseId))
        } catch {
            presentError(error)
        }
    }

    /// Feeds the overview card; skipped when nothing it shows has changed.
    private func updateOverview() {
        var session = store.session
        session?.exercises = visibleExercises
        let sessionSets = session?.exercises.map { "\($0.exerciseId):\($0.loggedSets.count)" }.joined(separator: ",") ?? ""
        let suggestionKey = store.coachSuggestions?.muscles.map { "\($0.muscleId):\($0.weekSets):\($0.exercises.count)" }.joined(separator: ",") ?? ""
        let signature = "\(AISettings.enabled)|\(sessionSets)|\(store.catalog.count)|\(store.weeklyTargets.map { "\($0.id)\($0.currentSets)/\($0.targetSets)" })|\(store.weekMuscleUsage.count):\(store.weekMuscleUsage.reduce(0) { $0 + $1.sets })|\(suggestionKey)"
        guard signature != overviewSignature else { return }
        overviewSignature = signature
        // Suggestions follow the sets in this workout; a new key fetches them again.
        let coachKey = "\(session?.id ?? "")|\(sessionSets)"
        if AISettings.enabled { Task { await store.refreshCoachSuggestions(key: coachKey) } }
        let counts = WeeklyProgress.sessionSetCounts(session: session, catalog: store.catalog)
        overview.update(
            sessionUsage: WeeklyProgress.sessionUsage(session: session, catalog: store.catalog),
            weekUsage: store.weekMuscleUsage,
            targets: store.weeklyTargets,
            items: WeeklyProgress.items(targets: store.weeklyTargets, sessionCounts: counts),
            // Exercises already in this workout are not suggested again.
            suggestions: AISettings.enabled ? store.coachSuggestions?.excluding(Set(session?.exercises.map(\.exerciseId) ?? [])) : nil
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
        // Clear the floating chips and the glass toolbar beneath them.
        var inset: CGFloat = 0
        if !searchContainer.isHidden, searchContainer.bounds.height > 0 {
            inset = max(0, view.bounds.maxY - searchContainer.frame.minY) + 8
        }
        if showsCoachSearch { inset += 16 }
        if createMatchShown { inset += Self.createMatchHeight + 12 }
        guard abs(table.contentInset.bottom - inset) > 0.5 else { return }
        table.contentInset.bottom = inset
        table.verticalScrollIndicatorInsets.bottom = inset
    }

    /// Draws the exercise list once behind Home while it sits idle, so the
    /// first frame of the Start session sweep doesn't have to draw it all.
    func prewarmList(in window: UIWindow) {
        guard isViewLoaded, view.window == nil, store.session == nil,
              window.rootViewController?.view.window === window else { return }
        let wasHidden = table.isHidden
        table.isHidden = false
        view.frame = window.bounds
        // Bottom of the window, under everything. UIKit can wrap the root
        // view in its own container, and `insertSubview(_:belowSubview:)`
        // with a view that isn't a direct subview adds this on top instead,
        // which flashed the empty workout over Home after launch.
        window.insertSubview(view, at: 0)
        view.layoutIfNeeded()
        // Drawn with the next commit, then taken out again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, self.view.superview === window else { return }
            self.view.removeFromSuperview()
            if self.store.session == nil { self.table.isHidden = wasHidden }
        }
    }

    private func render(transitioningPlan: Bool = false) {
        // Keep the current workout on screen until its completion transition
        // finishes; clearing the store first would flash the empty-session view.
        if finishing, store.session == nil { return }
        navigationItem.prompt = store.workoutSyncStatus

        // A sync acknowledgement must not reload cells midway through a table transition.
        // Its completion renders the latest store snapshot.
        guard !insertingExercise, transitioningPlan || !transitioningSuggestedPlan else { return }
        if let notice = store.featureNotice, presentedViewController == nil, navigationController?.topViewController === self, view.window != nil {
            store.featureNotice = nil
            let alert = UIAlertController(title: AppLanguage.text("Exercise artwork"), message: notice, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
        let live = store.session
        let sessionIdentityChanged = renderedSessionID != live?.id
        if sessionIdentityChanged {
            coachSearch.update(query: "")
            if showsCoachSearch { coachSearch.update(query: query.text) }
        }
        navigationItem.rightBarButtonItem?.isHidden = live != nil
        let showList = live != nil && store.phase == .ready
        if store.phase == .ready, live == nil {
            // The workout ended elsewhere: close any open exercise sheet.
            // The workout summary is meant for after the workout, so it stays.
            if let sheet = presentedViewController as? UINavigationController,
               !(sheet.viewControllers.first is SessionSummaryViewController) {
                dismiss(animated: true)
            }
            contentUnavailableConfiguration = nil
            renderedSession = nil
            renderedWeightUnit = nil
            renderedSessionID = nil
            renderedExerciseIDs = []
            // Off screen, keep the exercise list built, so starting a workout
            // only fills it in and the Start session sweep shows it at once.
            if view.window == nil { refreshResults(sessionChanged: false) }
            if let navigation = navigationController,
               navigation.viewControllers.contains(self),
               navigation.viewControllers.first !== self {
                navigation.popToRootViewController(animated: false)
            }
            return
        }
        table.isHidden = !showList
        sideScroll.isHidden = !showList || !isTwoColumn
        searchContainer.isHidden = !showList
        searchBackdrop.isHidden = !showList
        searchHeight?.constant = showList ? 44 : 0
        if navigationController?.topViewController === self { navigationController?.setToolbarHidden(!showList, animated: false) }
        // Back to Home; hidden only if this screen is ever the root.
        navigationItem.leftBarButtonItem?.isHidden = navigationController?.viewControllers.first === self
        updateSearchInset()
        updateCreateMatchButton()
        updateClock()
        updatePhotoItem()

        if !showList {
            contentUnavailableConfiguration = unavailable()
            renderedSession = nil
            renderedWeightUnit = nil
            renderedSessionID = nil
            renderedExerciseIDs = []
            return
        }
        contentUnavailableConfiguration = nil
        let sessionChanged = live != renderedSession || WeightUnit.current.rawValue != renderedWeightUnit
            || store.plannedSuggestions != renderedPlanned
        renderedSession = live
        renderedPlanned = store.plannedSuggestions
        renderedWeightUnit = WeightUnit.current.rawValue
        let exerciseIDs = visibleExercises.map(\.exerciseId)
        let exercisesEmptinessChanged = renderedSessionID == live?.id && exerciseIDs.isEmpty != renderedExerciseIDs.isEmpty
        let addedRows: [IndexPath]
        if !transitioningPlan, renderedSessionID == live?.id, !searchShown,
           exerciseIDs.count > renderedExerciseIDs.count,
           Array(exerciseIDs.prefix(renderedExerciseIDs.count)) == renderedExerciseIDs {
            addedRows = (renderedExerciseIDs.count..<exerciseIDs.count).map { IndexPath(row: $0, section: 0) }
        } else {
            addedRows = []
        }
        // An exercise added while suggestions were showing: remember which ones were passed over.
        if nextStrip != nil, renderedSessionID == live?.id,
           exerciseIDs.count == renderedExerciseIDs.count + 1, Array(exerciseIDs.dropLast()) == renderedExerciseIDs {
            nextMemory.recordOutcome(shown: nextRow.visibleIDs, picked: exerciseIDs.last, after: renderedExerciseIDs.last)
        }
        renderedSessionID = live?.id
        renderedExerciseIDs = exerciseIDs
        // Before the list refresh below, whose own header resize would otherwise snap.
        if exercisesEmptinessChanged { animateGymCheckInChange() }
        updateOverview()
        updatePlanSuggestionAction()
        let nextChanged = updateNextStrip()
        refreshResults(sessionChanged: sessionChanged, addedRows: addedRows, sessionIdentityChanged: sessionIdentityChanged)
        // The row's footer grows or closes even when no cell changed.
        if nextChanged, view.window != nil, !transitioningPlan { table.performBatchUpdates(nil) }
    }

    /// The "Next" row: shown before the first exercise, and again each time the last
    /// exercise has its usual number of sets. Returns whether it appeared or went away.
    private func updateNextStrip() -> Bool {
        let exercises = visibleExercises
        let ids = exercises.map(\.exerciseId)
        let hidden = nextMemory.hidden(after: ids.last)
        // Closed for this workout, or turned off in the menu.
        if NextExerciseSettings.isOff || NextExerciseSettings.isHidden(forSession: store.session?.id) {
            let changed = nextStrip != nil
            nextStrip = nil
            nextRow.isHidden = true
            return changed
        }
        // Suggestions follow the exercises and sets in this workout; a new key fetches them again.
        let key = [store.accountCacheKey ?? "", store.session?.id ?? "",
                   exercises.map { "\($0.exerciseId):\($0.loggedSets.count)" }.joined(separator: ","),
                   hidden.sorted().joined(separator: ",")].joined(separator: "|")
        if key != nextKey {
            nextKey = key
            Task { await store.refreshNextExercises(key: key, exerciseIds: ids, hidden: hidden, limit: ids.isEmpty ? 6 : 4) }
        }
        let strip = store.nextExercises?.strip(
            for: exercises.map { ($0.exerciseId, $0.loggedSets.count) },
            hidden: hidden,
            available: Set(store.catalog.map(\.id)),
            hasActiveSession: store.session != nil
        )
        let changed = (strip == nil) != (nextStrip == nil)
        nextStrip = strip
        nextRow.isHidden = strip == nil
        if let strip {
            nextFooter.setNeedsLayout()
            nextRow.update(title: AppLanguage.text(ids.isEmpty ? "Start with" : "Next"), strip: strip, catalog: store.catalog)
        }
        return changed
    }

    private func unavailable() -> UIContentUnavailableConfiguration? {
        switch store.phase {
        case .starting:
            var configuration = UIContentUnavailableConfiguration.loading()
            configuration.text = AppLanguage.text("Signing in")
            return configuration
        case .failed(let message):
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "wifi.exclamationmark")
            configuration.text = "Can't reach the workout"
            configuration.secondaryText = message
            configuration.button = .borderedProminent()
            configuration.button.title = AppLanguage.text("Try again")
            configuration.button.baseBackgroundColor = Theme.accent
            configuration.button.baseForegroundColor = .white
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in
                self?.store.retry()
            }
            return configuration
        case .ready:
            return nil
        }
    }

    private func updateClock() {
        controls.update(
            startedAt: store.session?.startedAt,
            hasExercises: !(store.session?.exercises.isEmpty ?? true),
            sessionID: store.session?.id
        )
    }

    private func hideGymCheckIn() {
        guard let session = store.session else { return }
        GymCheckIn.dismiss(forSession: session.id, startedAt: session.startedAt)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        updateGymCheckInItem()
    }

    private func openGymCheckIn() {
        guard let session = store.session, !finishing else { return }
        GymCheckIn.openSaved(for: session, from: self) { [weak self] opened in
            if opened { self?.updateGymCheckInItem() }
        }
    }

    /// The grid menu keeps check-in a tap away for the whole workout, after the
    /// header button has gone, and points to its setup until a link is saved.
    private func gymCheckInMenuElements() -> [UIMenuElement] {
        guard store.session != nil else { return [] }
        let action: UIAction
        if GymCheckIn.savedURL() != nil {
            action = UIAction(title: AppLanguage.text(GymCheckIn.title), image: UIImage(systemName: GymCheckIn.symbol)) { [weak self] _ in
                self?.openGymCheckIn()
            }
        } else {
            action = UIAction(title: AppLanguage.text("Set up gym check-in"), image: UIImage(systemName: GymCheckIn.symbol)) { [weak self] _ in
                self?.navigationController?.pushViewController(UIHostingController(rootView: GymCheckInSettingsView()), animated: true)
            }
        }
        return [UIMenu(options: .displayInline, children: [action])]
    }

    @objc private func recentSearchesSettingChanged() {
        refreshRecentSearches()
        resizeHeader()
    }

    private func refreshRecentSearches() {
        recentSearchQueries = SearchHistorySettings.enabled
            ? SearchQueryHistory.queries(for: .exercises, account: store.accountCacheKey)
            : []
        recentSearchesView.configure(queries: recentSearchQueries)
    }

    private func applyRecentSearch(_ selected: String) {
        SearchQueryHistory.record(selected, for: .exercises, account: store.accountCacheKey)
        refreshRecentSearches()
        searchController.searchBar.text = selected
        updateSearchResults(for: searchController)
    }

    private func clearRecentSearches() {
        SearchQueryHistory.clear(for: .exercises, account: store.accountCacheKey)
        refreshRecentSearches()
        resizeHeader()
    }

    func willPresentSearchController(_ searchController: UISearchController) {
        refreshRecentSearches()
        resizeHeader()
    }

    func updateSearchResults(for searchController: UISearchController) {
        let searchText = searchController.searchBar.text ?? ""
        refreshRecentSearches()
        // Also called when search opens or closes, with the text unchanged.
        guard searchText != query.text || searchShown != isSearching else { return }
        let wasSearching = searchShown
        searchShown = isSearching
        if searchShown { table.isScrollEnabled = true }
        if searchText != query.text { rowOffsets.removeAll() }
        query.text = searchText
        coachSearch.update(query: searchShown ? searchText : "")
        resizeHeader()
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
        if !searchShown, !isTwoColumn { content.append(overview) }
        if showsRecentSearches { content.append(recentSearchesView) }
        content.sort {
            $0.convert($0.bounds, to: table).minY < $1.convert($1.bounds, to: table).minY
        }
        for (index, item) in content.enumerated() {
            FilterReveal.animate(item.layer, index: min(index, 2),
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

    /// Sort key for a category section: (0 when it holds an added exercise, else 1), then its weekly rank.
    private func sectionSortKey(
        _ section: (group: MuscleGroup?, exercises: [CatalogExercise]),
        ranks: [String: Int],
        isAdded: (CatalogExercise) -> Bool
    ) -> (Int, Int) {
        let hasAdded = section.exercises.contains(where: isAdded)
        let rank = section.group.flatMap { ranks[$0.rawValue.lowercased()] } ?? Int.max
        return (hasAdded ? 0 : 1, rank)
    }

    /// The weekly card's category order, as a rank per lowercased category name.
    private func weeklyCategoryRanks() -> [String: Int] {
        let counts = WeeklyProgress.sessionSetCounts(session: store.session, catalog: store.catalog)
        let items = WeeklyProgress.sorted(WeeklyProgress.items(targets: store.weeklyTargets, sessionCounts: counts))
        var ranks: [String: Int] = [:]
        for (index, item) in items.enumerated() where !item.isAll {
            ranks[item.name.lowercased()] = index
        }
        return ranks
    }

    private func refreshResults(sessionChanged: Bool, addedRows: [IndexPath] = [], sessionIdentityChanged: Bool = false) {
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
            results = ExerciseSearch.rank(store.catalog, query: query)
        }
        let session = store.session
        let isAdded: (CatalogExercise) -> Bool = { session?.sessionExerciseId(for: $0.id) != nil }
        // Exercises already in the workout stay in their category, moved to the end with a dot.
        groups = MuscleGroup.group(results).map { group in
            (group.group, group.exercises.filter { !isAdded($0) } + group.exercises.filter(isAdded))
        }
        // Categories with an exercise already in the workout (the dot) lead. The rest follow the
        // weekly card's order: least complete first, then least recently trained.
        let ranks = weeklyCategoryRanks()
        groups = groups.enumerated().sorted { lhs, rhs in
            let leftKey = sectionSortKey(lhs.element, ranks: ranks, isAdded: isAdded)
            let rightKey = sectionSortKey(rhs.element, ranks: ranks, isAdded: isAdded)
            return leftKey == rightKey ? lhs.offset < rhs.offset : leftKey < rightKey
        }.map(\.element)
        // Search keeps other categories visible; the chosen category leads.
        if creatableName != nil, let selected = query.muscleGroup,
           let index = groups.firstIndex(where: { $0.group == selected }) {
            groups.insert(groups.remove(at: index), at: 0)
        }
        let others = othersDoing()
        if !others.isEmpty { groups.insert((nil, others), at: 0) }
        addedGroupIndex = nil
        if store.catalog.isEmpty {
            countLabel.text = store.catalogReady ? AppLanguage.text("No exercises") : AppLanguage.text("Loading exercises")
        } else if results.isEmpty {
            countLabel.text = creatableName == nil ? AppLanguage.text("No matches") : nil
        } else {
            countLabel.text = nil
        }
        catalogHeader.setNeedsLayout()
        resizeHeader()
        updateCreateMatchButton()
        let types = Equipment.types(in: store.catalog, keeping: query.equipment).joined(separator: ",")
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
            // Swap filtering results instantly; FilterReveal supplies their motion.
            UIView.performWithoutAnimation {
                // The session can disappear while this screen is prewarmed offscreen.
                // Reloading only catalog sections then leaves section 0's old row
                // count in UIKit, which makes its batch validation abort at launch.
                table.reloadData()
                table.layoutIfNeeded()
            }
        }
        if wasAtTop || sessionIdentityChanged { offset.y = -table.adjustedContentInset.top }
        table.setContentOffset(offset, animated: false)
        // UIKit owns the entire insertion; do not stack a layer translation on it.
        for (index, path) in (canInsert ? [] : addedRows).enumerated() {
            guard let cell = table.cellForRow(at: path) else { continue }
            FilterReveal.animate(cell.layer, index: index,
                                 reduceMotion: UIAccessibility.isReduceMotionEnabled,
                                 offset: 0, duration: 0.24)
        }
    }

    /// Same scopes as SGym's session search: "All", then exercise types or muscle groups.
    private func rebuildPills() {
        filterScopes = FilterScope.scopes(for: filterMode, catalog: store.catalog, selectedTypes: query.equipment)
        let selected = filterScopes.firstIndex {
            $0.type.map { query.equipment == [$0] } ?? $0.muscle.map { query.muscleGroup == $0 } ?? false
        } ?? 0
        pillBar.reduceMotion = UIAccessibility.isReduceMotionEnabled
        pillBar.configure(
            tabs: filterScopes.map { GlassPillItem(id: $0.id, title: $0.title, accent: Theme.accent) },
            position: CGFloat(selected)
        )
    }

    private func selectFilter(at index: Int) {
        guard filterScopes.indices.contains(index) else { return }
        apply(filterScopes[index])
    }

    private func apply(_ scope: FilterScope) {
        let nextEquipment: Set<String> = scope.type.map { [$0] } ?? []
        let changed = query.equipment != nextEquipment || query.muscleGroup != scope.muscle
        table.layer.removeAnimation(forKey: "filterContentChange")
        for cell in table.visibleCells {
            cell.layer.removeAnimation(forKey: "filterReveal")
            let cards = (cell as? ExerciseCardGridCell)?.revealCards ?? (cell as? ExerciseCardRowCell)?.revealCards ?? []
            cards.forEach { $0.layer.removeAnimation(forKey: "filterReveal") }
        }
        query.equipment = scope.type.map { [$0] } ?? []
        query.categories.removeAll()
        query.muscleGroup = scope.muscle
        // Rows that show the same cards at the same height before and after
        // (the tapped category's first row) must not move or flash.
        let steady = changed ? visibleCatalogRows() : [:]
        rowOffsets.removeAll()
        refreshResults(sessionChanged: false)
        if changed { animateFilteredRows(keeping: steady) }
    }

    /// Visible catalog rows by their height in the table, with the cards they show.
    private func visibleCatalogRows() -> [Int: [String]] {
        var rows: [Int: [String]] = [:]
        for path in table.indexPathsForVisibleRows ?? [] where path.section > 0 {
            guard let ids = catalogRowIds(path) else { continue }
            rows[Int(table.rectForRow(at: path).minY.rounded())] = ids
        }
        return rows
    }

    /// The first cards a catalog row shows, or nil when that isn't known
    /// (a sideways row scrolled away from its start).
    private func catalogRowIds(_ path: IndexPath) -> [String]? {
        guard let entry = groups[safe: path.section - 1] else { return nil }
        if usesAccessibleCatalog { return entry.exercises[safe: path.row].map { [$0.id] } }
        let columns = cardColumns
        if showsGrid {
            return entry.exercises.dropFirst(path.row * columns).prefix(columns).map(\.id)
        }
        guard (rowOffsets[sectionKey(path.section - 1)] ?? 0) < 1 else { return nil }
        return entry.exercises.prefix(columns).map(\.id)
    }

    /// Tapping "All" again lists every pill, like SGym's category menu.
    private func showFilterMenu() {
        guard query.equipment.isEmpty, query.muscleGroup == nil, filterScopes.count > 1 else { return }
        let menu = UIAlertController(title: AppLanguage.text("Choose a category"), message: nil, preferredStyle: .actionSheet)
        for scope in filterScopes.dropFirst() {
            menu.addAction(UIAlertAction(title: scope.title, style: .default) { [weak self] _ in self?.apply(scope) })
        }
        menu.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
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

    private func animateFilteredRows(keeping steady: [Int: [String]] = [:]) {
        guard table.window != nil, !table.isHidden else { return }
        let paths = (table.indexPathsForVisibleRows ?? []).filter { path in
            guard path.section > 0 else { return false }
            let y = Int(table.rectForRow(at: path).minY.rounded())
            return steady[y] == nil || steady[y] != catalogRowIds(path)
        }.sorted()
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        // Cards rise in one after another, reading order, so the new results arrive as a cascade.
        var order = 0
        for path in paths.prefix(6) {
            guard let cell = table.cellForRow(at: path) else { continue }
            let cards = (cell as? ExerciseCardGridCell)?.revealCards ?? (cell as? ExerciseCardRowCell)?.revealCards
            for layer in cards?.map(\.layer) ?? [cell.layer] {
                FilterReveal.animate(layer, index: order, reduceMotion: reduceMotion,
                                     offset: 14, duration: 0.42, fromOpacity: 0,
                                     stagger: 0.035, maxIndex: 10)
                order += 1
            }
        }
    }

    private func updateFilterModeItem() {
        filterModeItem.accessibilityLabel = filterMode == .types ? AppLanguage.text("Filter by muscles") : AppLanguage.text("Filter by exercise types")
        filterModeItem.accessibilityValue = filterMode == .types ? AppLanguage.text("Exercise types") : AppLanguage.text("Muscle categories")
    }

    private func openLibrary(plans: Bool) {
        navigationController?.pushViewController(WorkoutLibraryViewController(store: store, plans: plans), animated: true)
    }

    private func startSession() {
        guard !starting else { return }
        starting = true
        Task {
            defer { self.starting = false }
            do {
                try await store.startSession()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } catch {
                presentError(error)
            }
        }
    }

    private func finish() {
        guard !finishing else { return }
        commitPendingPlanAdd()
        finishing = true
        Task {
            defer { finishing = false }
            do {
                guard await removal.flush() else {
                    controls.finishFailed()
                    return
                }
                let summary = store.session.map {
                    SessionSummary(session: $0, catalog: store.catalog, personalRecordNames: store.personalRecordNames)
                }
                let cancelingEmptySession = store.session?.exercises.isEmpty == true
                try await store.endSession()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                let navigation = navigationController
                let backToHome = navigation != nil && navigation?.viewControllers.first !== self
                // Badges are awarded when the finish lands on the server; congratulate once the summary is up.
                BadgeCelebration.showPending(store: store, in: view.window, delay: 1.1, attempts: 4)
                if let summary, summary.setCount > 0 {
                    // SGym's "Nice work." screen once the workout is saved,
                    // with Home underneath when it closes.
                    let sheet = SessionSummaryViewController.sheet(summary: summary)
                    if backToHome, let navigation {
                        navigation.present(sheet, animated: true) { navigation.popToRootViewController(animated: false) }
                    } else {
                        present(sheet, animated: true)
                    }
                } else if backToHome {
                    if cancelingEmptySession, let navigation {
                        dissolveCanceledSession(in: navigation)
                    } else {
                        navigation?.popToRootViewController(animated: true)
                    }
                }
            } catch {
                controls.finishFailed()
                presentError(error)
            }
        }
    }

    /// Snapshot only after cancellation succeeds. Home is revealed immediately
    /// beneath the particles, with no competing navigation slide.
    private func dissolveCanceledSession(in navigation: UINavigationController) {
        if ParticleDissolve.run(view: navigation.view) {
            navigation.popToRootViewController(animated: false)
        } else {
            // Reduce Motion, unavailable Metal and thermal limits use a fade.
            UIView.transition(with: navigation.view, duration: 0.18,
                              options: [.transitionCrossDissolve, .allowUserInteraction]) {
                navigation.popToRootViewController(animated: false)
            }
        }
    }

    private var showsOnlyCoach: Bool {
        groups.isEmpty && showsCoachSearch
            && (WorkoutCoachSearch.isQuestion(query.text) || WorkoutCoachSearch.editsStartTime(query.text))
    }

    /// Section 0 is the live session; later sections are catalog groups or an empty-state row.
    func numberOfSections(in tableView: UITableView) -> Int {
        showsOnlyCoach ? 1 : 1 + max(groups.count, 1)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        // A table with zero rows exposes its Coach header as an inaccessible
        // "Empty list" in the search presentation.
        if showsOnlyCoach { return 1 }
        if section == 0 { return searchShown ? 0 : visibleExercises.count }
        if usesAccessibleCatalog, let entry = groups[safe: section - 1] { return entry.exercises.count }
        if showsGrid, let entry = groups[safe: section - 1] {
            return (entry.exercises.count + cardColumns - 1) / cardColumns
        }
        return 1
    }

    /// With one muscle picked, or when results fall into only one or two
    /// categories, exercises show as a 3-column grid instead of sideways rows.
    private var usesAccessibleCatalog: Bool { traitCollection.preferredContentSizeCategory.isAccessibilityCategory }

    private var cardColumns: Int { ExerciseCardGridCell.columns(for: table.bounds.width - 40) }

    private var showsGrid: Bool {
        !groups.isEmpty && (query.muscleGroup != nil || groups.count <= 2)
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        if section == 0 { return .leastNormalMagnitude }
        guard groups.indices.contains(section - 1) else { return 36 }
        return CatalogHeaderView.height(text: sectionTitle(section - 1), width: tableView.bounds.width,
                                        baseSize: 20, minimum: 40, traits: traitCollection)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if showsOnlyCoach { return 1 }
        if indexPath.section == 0, let exercise = visibleExercises[safe: indexPath.row] {
            let cardWidth = tableView.bounds.width - tableView.layoutMargins.left - tableView.layoutMargins.right
            let name = store.catalog.first { $0.id == exercise.exerciseId }?.displayName
            return SessionExerciseCell.height(for: exercise, displayName: name, planned: plannedSets(for: exercise),
                                              cardWidth: cardWidth, traits: traitCollection)
        }
        if usesAccessibleCatalog { return UITableView.automaticDimension }
        // The table has self-sizing turned off (estimatedRowHeight = 0), so
        // the message row needs an explicit height or its two lines overlap.
        if groups.isEmpty { return showsCreateMatch || showsCoachSearch ? 112 : 64 }
        return ExerciseCardRowCell.cardHeight + ExerciseCardRowCell.spacing
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        guard section == 0, !searchShown else { return 0 }
        return nextStrip == nil ? 8 : NextExerciseRowView.height + 26
    }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        section == 0 ? nextFooter : nil
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        if section == 0 { return nil }
        guard groups.indices.contains(section - 1) else { return catalogHeader }
        let index = section - 1
        let key = sectionKey(index)
        let header = groupHeaders[key] ?? CatalogHeaderView()
        if header.label == nil {
            let label = UILabel()
            label.textColor = .label
            label.accessibilityTraits = .header
            header.label = label
        }
        header.label?.font = CatalogHeaderView.font(baseSize: 20, traits: traitCollection)
        header.label?.numberOfLines = usesAccessibleCatalog ? 0 : 1
        header.label?.text = sectionTitle(index)
        header.showsDot = sectionHasAdded(index)
        if let group = groups[index].group {
            // Pressing the title filters by the category, or clears the filter when it's already selected.
            header.onSelect = { [weak self] in
                guard let self else { return }
                if self.query.muscleGroup == group { self.clearSectionFilter() } else { self.selectSection(group) }
            }
            header.onClear = query.muscleGroup == group ? { [weak self] in self?.clearSectionFilter() } : nil
        } else {
            header.onSelect = nil
            header.onClear = nil
        }
        header.updateActions()
        groupHeaders[key] = header
        return header
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if showsOnlyCoach {
            let spacer = UITableViewCell(style: .default, reuseIdentifier: nil)
            spacer.backgroundConfiguration = .clear()
            spacer.selectionStyle = .none
            spacer.isAccessibilityElement = false
            spacer.isUserInteractionEnabled = false
            return spacer
        }
        if indexPath.section == 0 {
            return sessionCell(tableView, indexPath)
        }
        return catalogCell(tableView, indexPath)
    }

    /// A plan's remaining target sets for this exercise (shown with a sparkle until logged).
    private func plannedSets(for exercise: SessionExercise) -> [SuggestedSet] {
        (exercise.liveSetSuggestions ?? []) + (store.plannedSuggestions[exercise.exerciseId] ?? []).filter { $0.role == .working }
    }

    private func sessionCell(_ tableView: UITableView, _ indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "session", for: indexPath) as! SessionExerciseCell
        if let exercise = visibleExercises[safe: indexPath.row] {
            let catalogExercise = store.catalog.first { $0.id == exercise.exerciseId }
            cell.configure(exercise, icon: catalogExercise?.icon, displayName: catalogExercise?.displayName, planned: plannedSets(for: exercise))
            cell.onOpen = { [weak self] in self?.open(exercise) }
            cell.onRemove = { [weak self, weak cell] in self?.remove(exercise, from: cell) }
            cell.onReveal = { [weak self, weak cell] in self?.closeRevealedRows(except: cell) }
        }
        return cell
    }

    private func catalogCell(_ tableView: UITableView, _ indexPath: IndexPath) -> UITableViewCell {
        guard let entry = groups[safe: indexPath.section - 1] else {
            let cell = tableView.dequeueReusableCell(withIdentifier: "catalog", for: indexPath)
            var content = UIListContentConfiguration.cell()
            content.textProperties.alignment = .center
            content.secondaryTextProperties.alignment = .center
            content.textToSecondaryTextVerticalPadding = 6
            if showsCreateMatch, let name = creatableName {
                // The create button itself floats above the filter pills.
                content.text = "No exercises match “\(name)”"
                content.textProperties.font = .preferredFont(forTextStyle: .headline)
                content.textProperties.numberOfLines = usesAccessibleCatalog ? 0 : 2
                content.secondaryText = AppLanguage.text("Check the spelling or filter, or create it as a new exercise.")
                content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
                content.secondaryTextProperties.color = .secondaryLabel
                content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 20, leading: 24, bottom: 20, trailing: 24)
            } else if showsCoachSearch && groups.isEmpty {
                content.text = AppLanguage.text("No exercises found")
                content.secondaryText = AppLanguage.text("Ask Coach above, or try another exercise name.")
            } else {
                content.text = store.catalog.isEmpty ? AppLanguage.text("Exercises are still loading") : AppLanguage.text("Try another muscle, name, or equipment")
                content.textProperties.color = .secondaryLabel
            }
            cell.contentConfiguration = content
            cell.backgroundConfiguration = .clear()
            cell.selectionStyle = .none
            cell.accessibilityTraits = .staticText
            return cell
        }
        if usesAccessibleCatalog {
            let exercise = entry.exercises[indexPath.row]
            var item = cardItem(exercise)
            if entry.group == nil, indexPath.section - 1 != addedGroupIndex,
               let other = store.othersDoing.first(where: { $0.id == exercise.id }) {
                item.lastUsed = other.activeUsers.isEmpty ? other.label() : other.timeLabel()
                item.people = other.activeUsers
                item.peopleCount = other.activeUserCount
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: "accessibleExercise", for: indexPath) as! ExerciseCatalogListCell
            cell.configure(with: item)
            return cell
        }
        if showsGrid {
            let cell = tableView.dequeueReusableCell(withIdentifier: "grid", for: indexPath) as! ExerciseCardGridCell
            let start = indexPath.row * cardColumns
            let slice = entry.exercises.dropFirst(start).prefix(cardColumns)
            cell.configure(items: ArraySlice(slice.map(cardItem)), columns: cardColumns)
            cell.onTap = { [weak self] exercise in self?.addAndOpen(exercise) }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "cards", for: indexPath) as! ExerciseCardRowCell
        let group = sectionKey(indexPath.section - 1)
        let others = entry.group == nil && indexPath.section - 1 != addedGroupIndex
            ? Dictionary(store.othersDoing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            : [:]
        let items = entry.exercises.map { exercise in
            let other = others[exercise.id]
            // With faces on the card, the label only needs the time.
            let othersLabel = other.map { $0.activeUsers.isEmpty ? $0.label() : $0.timeLabel() }
            return ExerciseCardRowCell.Item(
                exercise: exercise,
                lastUsed: othersLabel ?? store.lastUsed[exercise.id].map { Recency.label(sinceMilliseconds: $0) },
                added: store.session?.sessionExerciseId(for: exercise.id) != nil,
                highlight: query.text,
                compactPickerName: true,
                people: other?.activeUsers ?? [],
                peopleCount: other?.activeUserCount ?? 0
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
        if usesAccessibleCatalog, indexPath.section > 0,
           let exercise = groups[safe: indexPath.section - 1]?.exercises[safe: indexPath.row] {
            addAndOpen(exercise)
        } else if !searchShown, indexPath.section == 0, let exercise = visibleExercises[safe: indexPath.row] {
            open(exercise)
        }
    }

    private func addAndOpen(_ exercise: CatalogExercise) {
        guard !adding else { return }
        if searchShown, !query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            SearchQueryHistory.record(query.text, for: .exercises, account: store.accountCacheKey)
            refreshRecentSearches()
        }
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

    /// Rows reveal their own round trash button (SessionExerciseCell), so the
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
        for case let cell as SessionExerciseCell in table.visibleCells where cell !== keep && cell.isRevealed {
            cell.close()
        }
    }

    /// The workout's exercises minus any waiting to be removed.
    private var visibleExercises: [SessionExercise] {
        let hidden = removal.hiddenIDs
        return (store.session?.exercises ?? []).filter { !hidden.contains($0.id) }
    }

    /// Fades the row out and offers Undo; the server delete waits for the toast.
    private func remove(_ exercise: SessionExercise, from cell: SessionExerciseCell?) {
        commitPendingPlanAdd()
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
        animateGymCheckInChange()
    }

    private func undoRemoval() {
        guard let exercise = removal.undo() else { return }
        defer { animateGymCheckInChange() }
        ParticleDissolve.cancel(in: view.window)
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

    /// The detail sheet returns here so its action shares the visible card's
    /// dissolve, delayed removal, Undo and failure recovery.
    private func removeFromExercisePage(_ id: String) {
        guard !searchShown, !finishing,
              let index = visibleExercises.firstIndex(where: { $0.id == id }) else { return }
        let exercise = visibleExercises[index]
        let path = IndexPath(row: index, section: 0)
        table.scrollToRow(at: path, at: .middle, animated: false)
        table.layoutIfNeeded()
        remove(exercise, from: table.cellForRow(at: path) as? SessionExerciseCell)
    }

    /// Sends the waiting removal to the server (toast expired, another removal, or backgrounding).
    private func commitPendingRemoval() {
        removal.commit()
    }

    private func configureUndoToast() {
        undoToast.translatesAutoresizingMaskIntoConstraints = false
        undoToast.alpha = 0
        undoToast.isHidden = true
        undoToast.onUndo = { [weak self] in
            guard let self else { return }
            if pendingPlanUndo != nil { undoPlanAdd() } else { undoRemoval() }
        }
        undoToast.onDismiss = { [weak self] in self?.commitPendingPlanAdd() }
        view.addSubview(undoToast)
        NSLayoutConstraint.activate([
            undoToast.leadingAnchor.constraint(equalTo: table.leadingAnchor, constant: 20),
            undoToast.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            undoToast.bottomAnchor.constraint(equalTo: searchContainer.topAnchor, constant: -10),
        ])
    }

    private static let createMatchHeight: CGFloat = 54

    /// Offer creation whenever the search text can name a new exercise.
    private var showsCreateMatch: Bool {
        searchShown && creatableName != nil && !store.catalog.isEmpty
    }

    private static let createFooterHeight: CGFloat = 84

    private func configureCreateFooter() {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .gray()
            configuration.cornerStyle = .capsule
        }
        configuration.baseForegroundColor = .secondaryLabel
        configuration.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        configuration.imagePadding = 6
        configuration.titleLineBreakMode = .byTruncatingMiddle
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 15, weight: .medium)
            return attributes
        }
        configuration.contentInsets = .init(top: 10, leading: 16, bottom: 10, trailing: 18)
        createFooterButton.configuration = configuration
        createFooterButton.accessibilityIdentifier = "workoutSearch.createFooter"
        createFooterButton.addAction(UIAction { [weak self] _ in
            guard let self, let name = self.creatableName else { return }
            self.createExercise(named: name)
        }, for: .primaryActionTriggered)
        createFooterButton.translatesAutoresizingMaskIntoConstraints = false
        createFooter.addSubview(createFooterButton)
        NSLayoutConstraint.activate([
            createFooterButton.centerXAnchor.constraint(equalTo: createFooter.centerXAnchor),
            createFooterButton.topAnchor.constraint(equalTo: createFooter.topAnchor, constant: 12),
            createFooterButton.leadingAnchor.constraint(greaterThanOrEqualTo: createFooter.leadingAnchor, constant: 20),
            createFooterButton.trailingAnchor.constraint(lessThanOrEqualTo: createFooter.trailingAnchor, constant: -20),
        ])
    }

    /// The quiet create button after the results, while the search matches something.
    private func updateCreateFooter() {
        let show = showsCreateMatch && !results.isEmpty && !searchContainer.isHidden
        if show, let name = creatableName {
            createFooterButton.configuration?.title = AppLanguage.text("Create") + " “\(name)”"
            createFooterButton.accessibilityLabel = "Create exercise \(name)"
        }
        guard show != createFooterShown else { return }
        createFooterShown = show
        if show {
            createFooter.frame = CGRect(x: 0, y: 0, width: table.bounds.width, height: Self.createFooterHeight)
            table.tableFooterView = createFooter
        } else {
            table.tableFooterView = nil
        }
    }

    private func configureCreateMatchButton() {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .prominentGlass()
        } else {
            configuration = .filled()
            configuration.cornerStyle = .capsule
        }
        configuration.baseBackgroundColor = Theme.accent
        configuration.baseForegroundColor = .white
        // The toolbar's create-exercise art, drawn at the title's size.
        configuration.image = createExerciseItem.image.map { art in
            let size = CGSize(width: 26, height: 26)
            return UIGraphicsImageRenderer(size: size).image { _ in art.draw(in: CGRect(origin: .zero, size: size)) }
                .withRenderingMode(.alwaysTemplate)
        }
        configuration.imagePadding = 8
        configuration.titleLineBreakMode = .byTruncatingMiddle
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 18, weight: .semibold)
            return attributes
        }
        configuration.contentInsets = .init(top: 0, leading: 16, bottom: 0, trailing: 18)
        configuration.titleAlignment = .leading
        configuration.titlePadding = 1
        configuration.subtitleLineBreakMode = .byTruncatingMiddle
        configuration.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 13, weight: .medium)
            attributes.foregroundColor = UIColor.white.withAlphaComponent(0.85)
            return attributes
        }
        createMatchButton.configuration = configuration
        createMatchButton.addAction(UIAction { [weak self] _ in
            guard let self, let name = self.creatableName else { return }
            self.createExercise(named: name)
        }, for: .primaryActionTriggered)

        var ask: UIButton.Configuration
        if #available(iOS 26.0, *) {
            ask = .glass()
        } else {
            ask = .gray()
            ask.cornerStyle = .capsule
        }
        ask.title = AppLanguage.text("Ask Coach")
        ask.image = UIImage(systemName: "sparkles", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        ask.imagePadding = 6
        ask.baseForegroundColor = .label
        ask.contentInsets = .init(top: 0, leading: 18, bottom: 0, trailing: 18)
        ask.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 17, weight: .semibold)
            return attributes
        }
        createMatchAsk.configuration = ask
        createMatchAsk.accessibilityIdentifier = "workoutSearch.createRow.askCoach"
        createMatchAsk.setContentHuggingPriority(.required, for: .horizontal)
        createMatchAsk.setContentCompressionResistancePriority(.required, for: .horizontal)
        createMatchAsk.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.coachSearch.submit()
            self.resizeHeader()
            self.updateSearchInset()
        }, for: .primaryActionTriggered)

        createMatchRow.axis = .horizontal
        createMatchRow.spacing = 10
        createMatchRow.alignment = .fill
        createMatchRow.addArrangedSubview(createMatchAsk)
        createMatchRow.addArrangedSubview(createMatchButton)
        configureCreateFooter()
        createMatchRow.translatesAutoresizingMaskIntoConstraints = false
        createMatchRow.alpha = 0
        createMatchRow.isHidden = true
        view.addSubview(createMatchRow)
        NSLayoutConstraint.activate([
            createMatchRow.leadingAnchor.constraint(equalTo: table.leadingAnchor, constant: 20),
            createMatchRow.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            createMatchRow.heightAnchor.constraint(equalToConstant: Self.createMatchHeight),
            createMatchRow.bottomAnchor.constraint(equalTo: searchContainer.topAnchor, constant: -12),
        ])
    }

    /// Ask Coach shows in the Create row only while the Coach card has nothing else to show.
    private func updateCreateMatchAsk() {
        let show = showsCoachSearch && coachSearch.isIdle
        if createMatchAsk.isHidden == show { createMatchAsk.isHidden = !show }
        let editsStart = WorkoutCoachSearch.editsStartTime(query.text)
        createMatchAsk.configuration?.title = AppLanguage.text(editsStart ? "Edit start time" : "Ask Coach")
        createMatchAsk.configuration?.image = UIImage(systemName: editsStart ? "clock.arrow.circlepath" : "sparkles", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
    }

    private func updateCreateMatchButton() {
        updateCreateFooter()
        // With matches, the quiet footer button offers creation instead.
        let show = showsCreateMatch && results.isEmpty && !searchContainer.isHidden
        if show, let name = creatableName {
            // Beside Ask Coach the row is too narrow for "Create “long name”",
            // so the name moves to a second line.
            createMatchButton.configuration?.title = AppLanguage.text("Create")
            createMatchButton.configuration?.subtitle = "“\(name)”"
            createMatchButton.accessibilityLabel = "Create exercise \(name)"
        }
        updateCreateMatchAsk()
        guard show != createMatchShown else { return }
        createMatchShown = show
        updateSearchInset()
        resizeHeader()
        let reduce = UIAccessibility.isReduceMotionEnabled
        let hidden = CGAffineTransform(translationX: 0, y: 12)
        if show {
            createMatchRow.isHidden = false
            view.bringSubviewToFront(createMatchRow)
            createMatchRow.transform = reduce ? .identity : hidden
        }
        UIView.animate(withDuration: show ? 0.24 : 0.16, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
            self.createMatchRow.alpha = show ? 1 : 0
            self.createMatchRow.transform = show || reduce ? .identity : hidden
        } completion: { _ in
            if !self.createMatchShown { self.createMatchRow.isHidden = true }
        }
    }

    private func showUndoToast(for exercise: SessionExercise) {
        undoToast.configure(symbol: "trash.fill", action: "Undo", actionSymbol: "arrow.uturn.backward")
        undoToast.show(name: exercise.name)
        presentUndoToast()
        UIAccessibility.post(notification: .announcement, argument: "Removed \(exercise.name). Undo available.")
    }

    private func presentUndoToast() {
        undoToast.layer.removeAllAnimations()
        undoToast.isHidden = false
        view.bringSubviewToFront(undoToast)
        let reduce = UIAccessibility.isReduceMotionEnabled
        undoToast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.9, y: 0.9)
        UIView.animate(withDuration: reduce ? 0.2 : 0.45, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.undoToast.alpha = 1
            self.undoToast.transform = .identity
        }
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

    private func open(_ exercise: SessionExercise) {
        open(exercise.id)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let trimmed = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            SearchQueryHistory.record(trimmed, for: .exercises, account: store.accountCacheKey)
            refreshRecentSearches()
        }
        guard showsCoachSearch else {
            searchBar.resignFirstResponder()
            return
        }
        // Return keeps ordinary exercise lookup intact; questions and empty
        // results explicitly submit the Coach request.
        if WorkoutCoachSearch.isQuestion(query.text) || WorkoutCoachSearch.editsStartTime(query.text) || results.isEmpty {
            searchBar.resignFirstResponder()
            coachSearch.submit()
        }
    }

    private func openCoachExercise(_ exercise: CatalogExercise) {
        addAndOpen(exercise)
    }

    private func continueWithCoach(_ messages: [CoachChatMessage]) {
        coachToOpenAfterSearch = messages
        let waitsForDismissal = searchController.isActive || presentedViewController === searchController
        searchController.searchBar.text = nil
        searchController.isActive = false
        updateSearchResults(for: searchController)
        if !waitsForDismissal { openPendingCoach() }
    }

    private func openPendingCoach() {
        guard let messages = coachToOpenAfterSearch else { return }
        coachToOpenAfterSearch = nil
        navigationController?.pushViewController(CoachViewController(store: store, initialConversation: messages), animated: true)
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        openPendingCoach()
        guard let id = exerciseToOpenAfterSearch else { return }
        exerciseToOpenAfterSearch = nil
        open(id)
    }

    private func open(_ sessionExerciseId: String) {
        // Search is itself a presented controller. Release its presentation
        // before opening the exercise sheet, rather than silently dropping it.
        if searchController.isActive || presentedViewController === searchController {
            exerciseToOpenAfterSearch = sessionExerciseId
            searchController.searchBar.text = nil
            searchController.isActive = false
            updateSearchResults(for: searchController)
            return
        }
        guard presentedViewController == nil, store.session?.exercise(sessionExerciseId) != nil else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        let controller = ExercisePagerViewController(store: store, sessionExerciseId: sessionExerciseId)
        controller.onRemoveExercise = { [weak self] id in self?.removeFromExercisePage(id) }
        ExercisePresentationStyle.current.present(controller, from: self)
    }

    /// Reopens the exercise that was showing when the app last closed. It runs
    /// under the launch splash, so nothing animates.
    func restoreExercise(sessionExerciseId: String, exerciseId: String) {
        guard let session = store.session, presentedViewController == nil,
              let exercise = session.exercise(sessionExerciseId) ?? session.exercises.first(where: { $0.exerciseId == exerciseId })
        else { return }
        let controller = ExercisePagerViewController(store: store, sessionExerciseId: exercise.id)
        controller.onRemoveExercise = { [weak self] id in self?.removeFromExercisePage(id) }
        // This screen was pushed a moment ago and isn't in the window yet; its navigation is.
        ExercisePresentationStyle.current.present(controller, from: navigationController ?? self, animated: false)
    }

    private func goBackFromSession() {
        navigationController?.popViewController(animated: true)
    }

    /// Where the account menu and its alerts appear: Home, or this screen.
    private weak var accountHost: UIViewController?
    private var host: UIViewController { accountHost ?? self }

    private func showAccountMenu() {
        showAccountMenu(from: self, item: navigationItem.rightBarButtonItem)
    }

    func showAccountMenu(from host: UIViewController, item: UIBarButtonItem?) {
        let menu = UIAlertController(title: AppLanguage.text("Account"), message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: AppLanguage.text("Sign out"), style: .destructive) { [weak self, weak host] _ in
            guard let host else { return }
            self?.signOut(from: host)
        })
        menu.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        menu.popoverPresentationController?.barButtonItem = item
        host.present(menu, animated: true)
    }

    func signOut(from host: UIViewController) {
        Task {
            guard await removal.flush(), store.canSwitchAccount else {
                let alert = UIAlertController(title: AppLanguage.text("Couldn't sign out"), message: AppLanguage.text("Wait for your workout changes to finish, then try again."), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                host.present(alert, animated: true)
                return
            }
            guard let window = host.view.window else { return }
            await store.signOut()
            window.rootViewController = AuthViewController.makeRoot()
        }
    }

    // MARK: - Session photo

    /// Warms the photo cache so "View Photo" opens instantly.
    private func updatePhotoItem() {
        let url = store.session?.imageUrl
        guard renderedPhoto != .some(url) else { return }
        renderedPhoto = .some(url)
        if let url { Task { _ = await SessionPhotoLoader.load(url) } }
    }

    /// "Link with Sasha" rows for the grid menu: live workouts first, then
    /// friends with the app open. Empty when nobody is around. While linked,
    /// "Add Sasha" brings a third or fourth person into the workout.
    private func quickLinkMenuElements() -> [UIMenuElement] {
        guard store.session != nil, store.cachedPartnerLink?.canInvite ?? true else { return [] }
        let linked = store.cachedPartnerLink != nil
        let actions = store.quickLinks.prefix(4).map { friend in
            let action = UIAction(
                title: String(format: AppLanguage.text(linked ? "Add %@" : "Link with %@"), locale: AppLanguage.locale, friend.person.firstName),
                image: Self.quickLinkImage(friend)
            ) { [weak self] _ in self?.confirmQuickLink(friend) }
            action.subtitle = friend.isLive
                ? String(format: AppLanguage.text("Training · %@"), locale: AppLanguage.locale, Self.minutesSince(friend.since))
                : AppLanguage.text("Online")
            return action
        }
        guard !actions.isEmpty else { return [] }
        return [UIMenu(title: AppLanguage.text("Workout together"), options: .displayInline, children: actions)]
    }

    private static func minutesSince(_ ms: Double) -> String {
        let minutes = max(0, Int(Date().timeIntervalSince1970 - ms / 1000) / 60)
        return minutes < 60 ? "\(minutes) \(AppLanguage.text("min"))" : "\(minutes / 60) \(AppLanguage.text("h")) \(minutes % 60) \(AppLanguage.text("min"))"
    }

    /// The friend's photo in a circle with a status dot: green online,
    /// the activity color when they're mid-workout.
    private static func quickLinkImage(_ friend: GymStore.QuickLinkFriend) -> UIImage? {
        let photo = friend.imageUrl.flatMap(URL.init(string:)).flatMap(ProfileAvatar.cached)
        let size = CGSize(width: 30, height: 30)
        let format = UIGraphicsImageRendererFormat.preferred()
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let circle = CGRect(x: 1, y: 1, width: 26, height: 26)
            UIBezierPath(ovalIn: circle).addClip()
            if let photo {
                let scale = max(circle.width / photo.size.width, circle.height / photo.size.height)
                let drawn = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
                photo.draw(in: CGRect(x: circle.midX - drawn.width / 2, y: circle.midY - drawn.height / 2, width: drawn.width, height: drawn.height))
            } else {
                UIColor.systemGray3.setFill()
                UIRectFill(circle)
                let initials = ProfileAvatar.initials(friend.name) as NSString
                let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: UIColor.white]
                let textSize = initials.size(withAttributes: attributes)
                initials.draw(at: CGPoint(x: circle.midX - textSize.width / 2, y: circle.midY - textSize.height / 2), withAttributes: attributes)
            }
            context.cgContext.resetClip()
            let dot = CGRect(x: 19, y: 19, width: 10, height: 10)
            UIColor.systemBackground.setFill()
            UIBezierPath(ovalIn: dot).fill()
            (friend.isLive ? Theme.accent : UIColor.systemGreen).setFill()
            UIBezierPath(ovalIn: dot.insetBy(dx: 1.5, dy: 1.5)).fill()
        }
        return image.withRenderingMode(.alwaysOriginal)
    }

    private func confirmQuickLink(_ friend: GymStore.QuickLinkFriend) {
        guard let sessionId = store.session?.id else { return }
        let linked = store.cachedPartnerLink != nil
        let message = friend.isLive
            ? AppLanguage.text("Your workouts will share exercises. Each of you keeps your own sets.")
            : AppLanguage.text("This starts a workout for them, linked to yours. Each of you keeps your own sets.")
        let alert = UIAlertController(title: String(format: AppLanguage.text(linked ? "Add %@ to your workout?" : "Link with %@?"), locale: AppLanguage.locale, friend.name), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: AppLanguage.text("Link workouts"), style: .default) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                do {
                    let _: String = try await self.store.featureMutation("sessionInvites:invite", args: ["sessionId": sessionId, "friendUserId": friend.userId])
                    Analytics.track(.sharedSessionJoined, properties: ["role": "initiator"])
                    self.store.invalidatePartnerLink()
                    _ = await self.store.checkPartnerLink()
                    self.navigationController?.pushViewController(PartnerWorkoutViewController(store: self.store), animated: true)
                } catch {
                    self.showQuickLinkError(error)
                }
            }
        })
        present(alert, animated: true)
    }

    private func showQuickLinkError(_ error: Error) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: AppLanguage.text("Couldn’t finish"), message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    /// SGym's session photo inside the grid menu: add one, or view, replace or remove it.
    private func photoMenuElements() -> [UIMenuElement] {
        guard let session = store.session, store.phase == .ready else { return [] }
        let actions: [UIMenuElement]
        if uploadingPhoto {
            actions = [UIAction(title: AppLanguage.text("Uploading Photo…"), image: UIImage(systemName: "arrow.up.circle"), attributes: .disabled) { _ in }]
        } else if let url = session.imageUrl {
            actions = [
                UIAction(title: AppLanguage.text("View Photo"), image: UIImage(systemName: "photo")) { [weak self] _ in
                    self?.present(SessionPhotoViewController.sheet(url: url), animated: true)
                },
                UIAction(title: AppLanguage.text("Replace Photo"), image: UIImage(systemName: "photo.badge.arrow.down")) { [weak self] _ in
                    self?.pickPhoto()
                },
                UIAction(title: AppLanguage.text("Remove Photo"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                    self?.removePhoto()
                },
            ]
        } else {
            actions = [UIAction(title: AppLanguage.text("Add Photo"), image: UIImage(systemName: "camera")) { [weak self] _ in self?.pickPhoto() }]
        }
        return [UIMenu(title: AppLanguage.text("Workout photo"), options: .displayInline, children: actions)]
    }

    private func pickPhoto() {
        SessionPhotoPicker.present(from: self) { [weak self] image in
            self?.upload(image)
        }
    }

    private func upload(_ image: UIImage) {
        guard !uploadingPhoto else { return }
        uploadingPhoto = true
        updatePhotoItem()
        Task {
            defer {
                uploadingPhoto = false
                renderedPhoto = nil
                updatePhotoItem()
            }
            do {
                let jpeg = try await Task.detached(priority: .userInitiated) {
                    guard let data = SessionPhotoCompressor.jpegData(from: image) else {
                        throw ConvexError(message: "Couldn't read that photo.")
                    }
                    return data
                }.value
                try await store.uploadSessionPhoto(jpeg)
                if let url = store.session?.imageUrl { SessionPhotoLoader.store(image, for: url) }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                presentError(error)
            }
        }
    }

    private func removePhoto() {
        let alert = UIAlertController(title: AppLanguage.text("Remove workout photo?"), message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: AppLanguage.text("Remove Photo"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                do { try await self.store.removeSessionPhoto() } catch { self.presentError(error) }
            }
        })
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        alert.popoverPresentationController?.barButtonItem = featuresItem
        present(alert, animated: true)
    }

    private func cardItem(_ exercise: CatalogExercise) -> ExerciseCardRowCell.Item {
        ExerciseCardRowCell.Item(
            exercise: exercise,
            lastUsed: store.lastUsed[exercise.id].map { Recency.label(sinceMilliseconds: $0) },
            added: store.session?.sessionExerciseId(for: exercise.id) != nil,
            highlight: query.text,
            compactPickerName: true
        )
    }

    /// Whether the category contains an exercise already in the workout.
    private func sectionHasAdded(_ index: Int) -> Bool {
        groups[index].exercises.contains { store.session?.sessionExerciseId(for: $0.id) != nil }
    }

    private func sectionTitle(_ index: Int) -> String {
        if index == addedGroupIndex { return AppLanguage.text("In this workout") }
        guard let group = groups[safe: index]?.group else { return AppLanguage.text("Others are doing") }
        return AppLanguage.displayName(group.rawValue, category: "muscle")
    }

    private func sectionKey(_ index: Int) -> String {
        index == addedGroupIndex ? "added" : Self.rowKey(groups[safe: index]?.group)
    }

    private static func rowKey(_ group: MuscleGroup?) -> String {
        group?.rawValue ?? "others"
    }

    /// SGym's "Others are doing": exercises in other people's live workouts
    /// that aren't in this one, shown above the catalog while not filtering.
    private func othersDoing() -> [CatalogExercise] {
        guard query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              query.equipment.isEmpty, query.categories.isEmpty, query.muscleGroup == nil,
              let session = store.session else { return [] }
        let catalog = Dictionary(store.catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return store.othersDoing.compactMap { catalog[$0.id] }
            .filter { session.sessionExerciseId(for: $0.id) == nil }
    }

    /// A goal tile in the overview selects its category and scrolls down to its exercises.
    private func selectCategory(named name: String) {
        guard let group = MuscleGroup.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        selectSection(group)
        // Once the filtered list is laid out, bring its exercises into view.
        DispatchQueue.main.async { [weak self] in self?.scrollToGroup(named: name) }
    }

    private func selectSection(_ group: MuscleGroup) {
        filterMode = .muscles
        UserDefaults.standard.set(filterMode.rawValue, forKey: FilterMode.defaultsKey)
        updateFilterModeItem()
        // Keep the scroll position: the list changes under the reader, not the place they're reading.
        apply(FilterScope(id: "muscle-\(group.rawValue)", title: AppLanguage.displayName(group.rawValue, category: "muscle"), muscle: group))
    }

    private func clearSectionFilter() {
        apply(.all)
    }

    /// The search text, when there is some, as a new exercise's name.
    private var creatableName: String? {
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !WorkoutCoachSearch.isQuestion(text), !WorkoutCoachSearch.editsStartTime(text) else { return nil }
        return text
    }

    private func createExercise(named name: String? = nil) {
        if searchShown, !query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            SearchQueryHistory.record(query.text, for: .exercises, account: store.accountCacheKey)
            refreshRecentSearches()
        }
        let sheet = CreateExerciseViewController.sheet(store: store, name: name ?? creatableName ?? "") { [weak self] exerciseId in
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
        let sessionID = store.session?.id
        let sheet = StartTimePickerViewController.sheet(start: start) { [weak self] date in
            guard let self, self.store.session?.id == sessionID else { return }
            Task {
                do {
                    try await self.store.updateStartTime(date)
                    self.controls.update(
                        startedAt: self.store.session?.startedAt,
                        hasExercises: !(self.store.session?.exercises.isEmpty ?? true),
                        sessionID: self.store.session?.id
                    )
                } catch {
                    self.presentError(error)
                }
            }
        }
        (searchController.isActive ? searchController : self).present(sheet, animated: true)
    }

    private func presentError(_ error: Error) {
        let alert = UIAlertController(title: "Couldn't update the workout", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

/// Fades scrolling cards into the screen background before they reach the filters.
final class SearchBackdropView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    /// The faded strip at the top: it lets touches through to the list and
    /// the gradient reaches its peak where it ends, at the pills.
    var passThroughHeight: CGFloat = 0 {
        didSet { setNeedsLayout() }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        point.y >= passThroughHeight && super.point(inside: point, with: event)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            (view: SearchBackdropView, _: UITraitCollection) in
            view.setNeedsLayout()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let gradient = layer as? CAGradientLayer else { return }
        let background = Theme.pageBackground.resolvedColor(with: traitCollection)
        // Ease-in-out ramp that tops out below full opacity, so cards stay
        // faintly visible behind the pills and search bar.
        let peak: CGFloat = 0.86
        // Full strength from the top of the pills down, so nothing under them
        // reads as clearly as the pill labels.
        let rampEnd = bounds.height > 0 ? min(1, max(passThroughHeight, 1) / bounds.height) : 0.45
        let steps = 10
        let stops = (0...steps).map { CGFloat($0) / CGFloat(steps) }
        gradient.colors = stops.map { x in
            let eased = x * x * (3 - 2 * x)
            return background.withAlphaComponent(peak * eased).cgColor
        } + [background.withAlphaComponent(peak).cgColor]
        gradient.locations = (stops.map { $0 * rampEnd } + [1]).map { NSNumber(value: Double($0)) }
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// Keep the compact glass pill easy to tap without enlarging its visible background.
private final class CatalogClearFilterButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -max(0, (44 - bounds.width) / 2),
                       dy: -max(0, (44 - bounds.height) / 2)).contains(point)
    }
}

/// Holds the "Start with"/"Next" strip under the workout, lining its title and
/// cards up with the muscle rows below and letting the cards run to the screen edges.
final class NextExerciseFooterView: UIView {
    weak var row: NextExerciseRowView?

    override class var layerClass: AnyClass { UnclippedLayer.self }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let row, let table = enclosingTable() else { return }
        // The first muscle row's cell frame is where the row cards start and end.
        var cardBounds = convert(table.bounds.inset(by: table.layoutMargins), from: table)
        if table.numberOfSections > 1, table.numberOfRows(inSection: 1) > 0 {
            cardBounds = convert(table.rectForRow(at: IndexPath(row: 0, section: 1)), from: table)
        }
        cardBounds.origin.x = max(0, cardBounds.minX)
        row.margin = cardBounds.minX
        row.overhang = convert(CGPoint.zero, to: table).x
    }

    private func enclosingTable() -> UITableView? {
        var ancestor = superview
        while let view = ancestor {
            if let table = view as? UITableView { return table }
            ancestor = view.superview
        }
        return nil
    }
}

/// Section header whose title lines up with the first card in the table, wherever the table puts the header.
final class CatalogHeaderView: UIView {
    var onSelect: (() -> Void)?
    var onClear: (() -> Void)?
    /// The table section whose first card the title lines up with; the workout screen's
    /// section 0 is the live session, so its groups start at section 1.
    var cardSection = 1
    private let titleButton = UIControl()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
    private let clearButton = CatalogClearFilterButton(type: .system)
    private let dot = UIView()
    private static let dotSize: CGFloat = 14

    static func font(baseSize: CGFloat, traits: UITraitCollection) -> UIFont {
        UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: baseSize, weight: .bold), compatibleWith: traits)
    }

    static func height(text: String, width: CGFloat, baseSize: CGFloat, minimum: CGFloat, traits: UITraitCollection) -> CGFloat {
        guard traits.preferredContentSizeCategory.isAccessibilityCategory, width > 134 else { return minimum }
        let textSize = (text as NSString).boundingRect(
            with: CGSize(width: width - 134, height: .greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin,
            attributes: [.font: font(baseSize: baseSize, traits: traits)], context: nil
        )
        return max(minimum, ceil(textSize.height) + 12)
    }

    /// Indicates that this category contains an exercise in the workout.
    var showsDot = false {
        didSet {
            guard showsDot != oldValue else { return }
            dot.isHidden = !showsDot
            titleButton.accessibilityValue = showsDot ? AppLanguage.text("Contains an exercise in this workout") : nil
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(titleButton)
        dot.backgroundColor = Theme.accent.withAlphaComponent(0.14)
        dot.layer.cornerRadius = Self.dotSize / 2
        let center = UIView(frame: CGRect(x: 4, y: 4, width: 6, height: 6))
        center.backgroundColor = Theme.accent
        center.layer.cornerRadius = 3
        center.isUserInteractionEnabled = false
        dot.addSubview(center)
        dot.isUserInteractionEnabled = false
        dot.isHidden = true
        addSubview(dot)
        chevron.tintColor = .secondaryLabel
        chevron.contentMode = .center
        chevron.isAccessibilityElement = false
        addSubview(chevron)
        clearButton.isHidden = true
        clearButton.alpha = 0
        addSubview(clearButton)
        titleButton.addAction(UIAction { [weak self] _ in
            self?.setTitlePressed(false)
            self?.onSelect?()
        }, for: .touchUpInside)
        titleButton.addAction(UIAction { [weak self] _ in self?.setTitlePressed(true) }, for: [.touchDown, .touchDragEnter])
        titleButton.addAction(UIAction { [weak self] _ in self?.setTitlePressed(false) }, for: [.touchUpOutside, .touchDragExit, .touchCancel])
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = .glass() }
        else { configuration = .gray() }
        configuration.title = AppLanguage.text("Clear filter")
        configuration.cornerStyle = .capsule
        configuration.baseForegroundColor = .label
        configuration.contentInsets = .init(top: 6, leading: 10, bottom: 6, trailing: 10)
        configuration.titleTextAttributesTransformer = .init { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .footnote).withWeight(.semibold)
            return attributes
        }
        clearButton.configuration = configuration
        clearButton.addAction(UIAction { [weak self] _ in self?.onClear?() }, for: .touchUpInside)
        updateActions()
    }

    required init?(coder: NSCoder) { nil }

    private func setTitlePressed(_ pressed: Bool) {
        let changes = {
            self.label?.alpha = pressed ? 0.65 : 1
            self.chevron.alpha = pressed ? 0.65 : 1
            self.dot.alpha = pressed ? 0.65 : 1
            self.label?.transform = pressed && !UIAccessibility.isReduceMotionEnabled
                ? CGAffineTransform(scaleX: 0.97, y: 0.97) : .identity
        }
        UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: changes)
    }

    /// Whether the header shows its filtered state; the clear pill keeps its slot while it animates out.
    private var filtered = false
    private var hasAppeared = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { hasAppeared = true }
    }

    func updateActions() {
        titleButton.isHidden = onSelect == nil
        chevron.isHidden = onSelect == nil
        let isFiltered = onClear != nil
        titleButton.accessibilityLabel = label?.text.map { "Filter by \($0)" }
        titleButton.accessibilityTraits = isFiltered ? [.button, .header, .selected] : [.button, .header]
        label?.isAccessibilityElement = onSelect == nil
        clearButton.accessibilityLabel = label?.text.map { "Clear \($0) filter" }
        clearButton.isUserInteractionEnabled = isFiltered
        clearButton.accessibilityElementsHidden = !isFiltered
        setNeedsLayout()
        guard isFiltered != filtered else { return }
        filtered = isFiltered
        let rotation = isFiltered ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
        // Collapsed: tucked toward the trailing edge, a little smaller, invisible.
        let tucked = CGAffineTransform(translationX: 18, y: 0).scaledBy(x: 0.86, y: 0.86)
        let snap = {
            self.chevron.transform = rotation
            self.clearButton.transform = .identity
            self.clearButton.alpha = isFiltered ? 1 : 0
            self.clearButton.isHidden = !isFiltered
        }
        if isFiltered { clearButton.isHidden = false }
        // A header that hasn't been on screen yet just shows its state.
        guard hasAppeared, !UIAccessibility.isReduceMotionEnabled else { return snap() }
        if isFiltered, clearButton.alpha == 0 { clearButton.transform = tucked }
        // Filtering reloads the table inside performWithoutAnimation (which would
        // swallow these) and briefly detaches cached headers; start once that pass is over.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.filtered == isFiltered else { return }
            guard self.window != nil else { return snap() }
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.chevron.transform = rotation
            }
            UIView.animate(withDuration: isFiltered ? 0.44 : 0.22, delay: isFiltered ? 0.04 : 0,
                           usingSpringWithDamping: isFiltered ? 0.78 : 1, initialSpringVelocity: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.clearButton.alpha = isFiltered ? 1 : 0
                self.clearButton.transform = isFiltered ? .identity : tucked
            } completion: { _ in
                guard !self.filtered else { return }
                self.clearButton.isHidden = true
                self.clearButton.transform = .identity
            }
        }
    }

    var label: UILabel? {
        didSet {
            oldValue?.removeFromSuperview()
            if let label { addSubview(label) }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let label else { return }
        var cardBounds = bounds
        var ancestor = superview
        while let view = ancestor {
            if let table = view as? UITableView {
                if table.numberOfSections > cardSection, table.numberOfRows(inSection: cardSection) > 0 {
                    cardBounds = convert(table.rectForRow(at: IndexPath(row: 0, section: cardSection)), from: table)
                }
                break
            }
            ancestor = view.superview
        }
        let leading = cardBounds.minX + 4
        let trailing = cardBounds.maxX - 4
        let available = max(0, trailing - leading)
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        if largeText, clearButton.configuration?.title != nil {
            clearButton.configuration?.title = nil
            clearButton.configuration?.image = UIImage(systemName: "xmark")
        } else if !largeText, clearButton.configuration?.title == nil {
            clearButton.configuration?.title = AppLanguage.text("Clear filter")
            clearButton.configuration?.image = nil
        }
        let buttonHeight: CGFloat = largeText ? 44 : 32
        let buttonWidth = clearButton.isHidden ? 0 : largeText ? 44 : min(clearButton.sizeThatFits(CGSize(width: available, height: 32)).width, available * 0.6)
        let reservedWidth = filtered ? buttonWidth + 12 : 0
        let chevronWidth: CGFloat = chevron.isHidden ? 0 : 18
        let dotWidth: CGFloat = dot.isHidden ? 0 : Self.dotSize + 6
        let dotX = max(0, leading - dotWidth)
        let labelLeading = dot.isHidden ? leading : max(leading, dotX + dotWidth)
        let labelWidth = max(0, trailing - labelLeading - chevronWidth - reservedWidth)
        let size = label.sizeThatFits(CGSize(width: labelWidth, height: bounds.height))
        let centerY = bounds.height - size.height / 2 - 4
        // Bounds/center keep layout stable while the text's press transform is active.
        label.bounds = CGRect(x: 0, y: 0, width: min(size.width, labelWidth), height: size.height)
        label.center = CGPoint(x: labelLeading + label.bounds.width / 2, y: centerY)
        dot.frame = CGRect(x: dotX, y: centerY - Self.dotSize / 2, width: Self.dotSize, height: Self.dotSize)
        chevron.bounds = CGRect(x: 0, y: 0, width: 14, height: 14)
        chevron.center = CGPoint(x: labelLeading + label.bounds.width + 11, y: centerY)
        let hitHeight = min(max(44, size.height), bounds.height)
        let hitY = max(0, min(bounds.height - hitHeight, centerY - hitHeight / 2))
        let hitX = dot.isHidden ? leading : dotX
        titleButton.frame = CGRect(x: hitX, y: hitY, width: max(44, labelLeading - hitX + label.bounds.width + chevronWidth), height: hitHeight)
        // Bounds/center so the slide-in transform doesn't disturb the frame.
        clearButton.bounds = CGRect(x: 0, y: 0, width: buttonWidth, height: buttonHeight)
        clearButton.center = CGPoint(x: trailing - buttonWidth / 2, y: centerY)
    }
}

extension SessionViewController: LastPlaceScreen {
    var lastPlaceScreen: LastPlace.Screen? { store.session == nil ? nil : .workout }
}

// MARK: Planned workout suggestion

extension SessionViewController {
    private var showsPlanSuggestion: Bool {
        guard suggestedPlan != nil, !store.hasAppliedPlan else { return false }
        return AISettings.enabled && !AIPlanVisibility.isHiddenToday && (!searchShown || isTwoColumn)
    }

    /// Offered only before the first exercise: once the workout has content, a plan is no longer the next step.
    private var showsPlanPrompt: Bool {
        AISettings.enabled && !AIPlanVisibility.isHiddenToday && planSuggestionLoaded && suggestedPlan == nil && (!searchShown || isTwoColumn) && !store.hasAppliedPlan
            && (planPrompt.isBusy || (store.session?.exercises.isEmpty ?? true))
    }

    fileprivate var planSuggestionHeight: CGFloat {
        if showsPlanSuggestion { return planSuggestion.height(for: max(1, panelWidth - 40)) + 12 }
        return showsPlanPrompt ? planPrompt.preferredHeight + 12 : 0
    }

    fileprivate func layoutPlanSuggestion(below top: CGFloat, width: CGFloat) {
        let promptWasHidden = planPrompt.isHidden
        planPrompt.isHidden = !showsPlanPrompt
        if showsPlanPrompt {
            planPrompt.frame = CGRect(x: 20, y: top, width: max(1, width - 40), height: planPrompt.preferredHeight)
            if promptWasHidden, view.window != nil { planPrompt.blurIn(delay: 0.05) }
        }
        planSuggestion.isHidden = !showsPlanSuggestion
        guard showsPlanSuggestion else { return }
        let cardWidth = max(1, width - 40)
        planSuggestion.frame = CGRect(x: 20, y: top, width: cardWidth, height: planSuggestion.height(for: cardWidth))
    }

    /// Fetches the next scheduled plan that hasn't been started or dismissed here.
    /// Any failure (offline, an older server) just leaves the suggestion off.
    fileprivate func refreshPlanSuggestion() {
        guard !planSuggestionBusy else { return }
        planSuggestionTask?.cancel()
        planSuggestionTask = Task { [weak self, store] in
            let plan: WorkoutPlan? = try? await store.featureQuery("plannedWorkouts:suggestedForSession", args: ["today": UpcomingPlan.today()])
            guard let self, !Task.isCancelled, !planSuggestionBusy, !planPrompt.isBusy, !planAdjusting else { return }
            if store.hasAppliedPlan {
                // Recover an archive that was interrupted before the Undo window closed.
                if let plan, plan.id != pendingPlanUndo?.plan.id, store.hasAppliedPlan(plan.id) {
                    do { try store.archiveUsedPlan(plan.id) }
                    catch { presentError(error) }
                }
                planSuggestionLoaded = true
                showPlanSuggestion(nil, animated: false)
                return
            }
            if plan == nil, let current = suggestedPlan, current.id == restoredPlanID { return }
            planSuggestionLoaded = true
            showPlanSuggestion(plan, animated: plan?.id != suggestedPlan?.id)
        }
    }

    @objc private func planDeleted(_ notification: Notification) {
        guard let id = notification.userInfo?["id"] as? String else { return }
        planSuggestionTask?.cancel()
        if restoredPlanID == id { restoredPlanID = nil }
        if suggestedPlan?.id == id { showPlanSuggestion(nil, animated: view.window != nil) }
    }

    /// Asks Coach to plan this session from goals, weekly targets and recent
    /// workouts. The saved plan then shows in the plan card like any other.
    private func generateSessionPlan() {
        guard !planPrompt.isBusy, !planSuggestionBusy else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        planPrompt.start(traces: PlanningTraces.make(store: store), expected: PlanTiming.expected)
        let startedAt = Date()
        Task { [weak self] in
            guard let self else { return }
            do {
                let plan: WorkoutPlan = try await store.featureAction("sessionPlanner:generateForSession", args: ["timeZone": TimeZone.current.identifier])
                PlanTiming.record(Date().timeIntervalSince(startedAt))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                planPrompt.finish { [weak self] in
                    self?.planPrompt.blurOut { [weak self] in
                        guard let self else { return }
                        planPrompt.resetQuietly()
                        planPrompt.alpha = 1
                        showPlanSuggestion(plan, animated: true)
                        planSuggestion.revealRows(delay: 0.18)
                    }
                }
            } catch {
                planPrompt.reset()
                presentError(error)
            }
        }
    }

    /// Asks what to change, then has Coach revise the plan in place.
    private func askToAdjustPlan(_ plan: WorkoutPlan) {
        guard !planAdjusting, !planSuggestionBusy else { return }
        let alert = UIAlertController(title: AppLanguage.text("Adjust plan"), message: AppLanguage.text("What should change? Coach keeps the rest."), preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = AppLanguage.text("Swap squats for leg press, shorter…")
            field.autocapitalizationType = .sentences
            field.returnKeyType = .done
        }
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        let submit = UIAlertAction(title: AppLanguage.text("Adjust"), style: .default) { [weak self, weak alert] _ in
            let request = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !request.isEmpty else { return }
            self?.adjustPlan(plan, request: request)
        }
        alert.addAction(submit)
        alert.preferredAction = submit
        present(alert, animated: true)
    }

    private func adjustPlan(_ plan: WorkoutPlan, request: String) {
        planAdjusting = true
        updatePlanSuggestionAction()
        Task { [weak self] in
            guard let self else { return }
            do {
                let revised: WorkoutPlan = try await store.featureAction("sessionPlanner:adjustPlan", args: [
                    "plannedWorkoutId": plan.id, "request": request, "timeZone": TimeZone.current.identifier,
                ])
                planAdjusting = false
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                suggestedPlan = revised
                updatePlanSuggestionAction()
                animateHeaderResize()
                planSuggestion.revealRows()
                UIAccessibility.post(notification: .announcement, argument: AppLanguage.text("Plan adjusted"))
            } catch {
                planAdjusting = false
                updatePlanSuggestionAction()
                presentError(error)
            }
        }
    }

    private func animateHeaderResize() {
        let animate = view.window != nil && !UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: animate ? 0.4 : 0, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.resizeHeader()
            self.table.layoutIfNeeded()
        }
    }

    /// Keeps the card's action in step with the workout ("Start with" vs "Add to"),
    /// and drops the "Plan this session" prompt once the first exercise is in.
    fileprivate func updatePlanSuggestionAction() {
        if let suggestedPlan {
            planSuggestion.update(plan: suggestedPlan, workoutHasExercises: !(store.session?.exercises.isEmpty ?? true), busy: planSuggestionBusy, adjusting: planAdjusting)
        }
        if planPrompt.isHidden == showsPlanPrompt || planSuggestion.isHidden == showsPlanSuggestion {
            UIView.performWithoutAnimation { resizeHeader() }
        }
    }

    private func showPlanSuggestion(_ plan: WorkoutPlan?, animated: Bool) {
        // A plan already added to this workout stays hidden, including after
        // leaving the screen and coming back, and after the local id is replaced.
        let plan = store.hasAppliedPlan ? nil : plan
        let appearing = plan != nil && suggestedPlan == nil
        suggestedPlan = plan
        updatePlanSuggestionAction()
        UIView.performWithoutAnimation { resizeHeader() }
        if appearing, animated, view.window != nil, !planSuggestion.isHidden {
            planSuggestion.blurIn(delay: 0.05)
        }
    }

    /// Starts the workout with the plan, or adds it to the live one, then
    /// archives the plan so it isn't suggested again.
    private func startSuggestedPlan(_ plan: WorkoutPlan) {
        guard !planSuggestionBusy, !store.hasAppliedPlan else { return }
        planSuggestionTask?.cancel()
        planSuggestionBusy = true
        showPlanSuggestion(plan, animated: false)
        Task { [weak self] in
            guard let self else { return }
            do {
                commitPendingPlanAdd()
                commitPendingRemoval()
                let before = Set(store.session?.exercises.map(\.id) ?? [])
                let previousTargets = store.plannedSuggestions
                let missing = try await store.importPlan(plan)
                let added = (store.session?.exercises ?? []).map(\.id).filter { !before.contains($0) }
                planSuggestionBusy = false
                let update = {
                    self.suggestedPlan = nil
                    self.render(transitioningPlan: true)
                    self.resizeHeader()
                    self.table.layoutIfNeeded()
                }
                if table.window != nil && !UIAccessibility.isReduceMotionEnabled {
                    transitioningSuggestedPlan = true
                    UIView.transition(with: table, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction], animations: update) { [weak self] _ in
                        self?.transitioningSuggestedPlan = false
                        self?.render()
                    }
                } else {
                    UIView.performWithoutAnimation(update)
                }
                showPlanAddedToast(plan, addedIDs: added, previousTargets: previousTargets)
                if !missing.isEmpty {
                    let alert = UIAlertController(title: AppLanguage.text("Plan added"), message: AppLanguage.text("These exercises couldn’t be matched and were skipped: ") + missing.joined(separator: ", "), preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    present(alert, animated: true)
                }
            } catch {
                planSuggestionBusy = false
                showPlanSuggestion(plan, animated: false)
                presentError(error)
            }
        }
    }

    /// "Added <plan>" with Undo, in the same glass toast as removing an exercise.
    private func showPlanAddedToast(_ plan: WorkoutPlan, addedIDs: [String], previousTargets: [String: [SuggestedSet]]) {
        let timer = Timer(timeInterval: 6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.commitPendingPlanAdd() }
        }
        pendingPlanUndo = PendingPlanUndo(plan: plan, addedIDs: addedIDs, previousTargets: previousTargets,
                                          importedTargets: store.plannedSuggestions, timer: timer)
        RunLoop.main.add(timer, forMode: .common)
        undoToast.configure(symbol: "list.bullet.clipboard", action: AppLanguage.text("Undo"), actionSymbol: "arrow.uturn.backward")
        let message = String(format: AppLanguage.text("Added %@"), plan.title)
        undoToast.show(message: message, undoLabel: String(format: AppLanguage.text("Undo adding %@"), plan.title))
        presentUndoToast()
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    /// The toast went away without Undo: stop suggesting the plan.
    fileprivate func commitPendingPlanAdd() {
        guard let pending = pendingPlanUndo else { return }
        pending.timer.invalidate()
        pendingPlanUndo = nil
        hideUndoToast()
        do { try store.archiveUsedPlan(pending.plan.id) }
        catch { presentError(error) }
    }

    /// Takes the plan's exercises back out and puts the plan card back.
    fileprivate func undoPlanAdd() {
        guard let pending = pendingPlanUndo else { return }
        pending.timer.invalidate()
        pendingPlanUndo = nil
        hideUndoToast()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        do {
            try store.undoSuggestedPlan(pending.plan.id, addedIDs: pending.addedIDs,
                                        previousTargets: pending.previousTargets, importedTargets: pending.importedTargets)
            showPlanSuggestion(pending.plan, animated: true)
            planSuggestion.revealRows(delay: 0.15)
        } catch {
            presentError(error)
        }
    }

    /// Archives the plan; it stays in the plan library but isn't suggested here again.
    private func dismissSuggestedPlan(_ plan: WorkoutPlan) {
        guard !planSuggestionBusy else { return }
        // Hides AI planning for the rest of the day; the grid menu's "AI plan" brings it back.
        AIPlanVisibility.isHiddenToday = true
        dismissedPlanToday = plan
        hidePlanSuggestion()
        Task { [weak self] in
            do {
                try await self?.store.coachMutation("plannedWorkouts:archiveMine", args: ["plannedWorkoutId": plan.id])
            } catch {
                // Bring it back so the dismiss can be retried.
                self?.showPlanSuggestion(plan, animated: true)
                self?.presentError(error)
            }
        }
    }

    /// The grid menu's "AI plan" toggle: brings back today's dismissed plan
    /// (or "Plan this session"), or hides AI planning until tomorrow.
    private func setAIPlanShown(_ shown: Bool) {
        AIPlanVisibility.isHiddenToday = !shown
        if shown, suggestedPlan == nil, let plan = dismissedPlanToday {
            dismissedPlanToday = nil
            restoredPlanID = plan.id
            showPlanSuggestion(plan, animated: true)
            planSuggestion.revealRows(delay: 0.15)
            return
        }
        animateHeaderResize()
    }

    private func hidePlanSuggestion() {
        planSuggestion.blurOut { [weak self] in
            guard let self else { return }
            suggestedPlan = nil
            let animate = view.window != nil && !UIAccessibility.isReduceMotionEnabled
            UIView.animate(withDuration: animate ? 0.32 : 0, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.resizeHeader()
                self.table.layoutIfNeeded()
            } completion: { _ in
                self.planSuggestion.alpha = 1
            }
        }
    }
}

/// "Hide for today" for the AI plan card and "Plan this session": set when a
/// plan is dismissed, cleared from the grid menu or by the next day.
enum AIPlanVisibility {
    private static let key = "FastGym.aiPlanHiddenDay"

    private static var today: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    static var isHiddenToday: Bool {
        get { UserDefaults.standard.string(forKey: key) == today }
        set { UserDefaults.standard.set(newValue ? today : nil, forKey: key) }
    }
}
