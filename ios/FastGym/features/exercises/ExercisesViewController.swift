import UIKit

/// The Exercises tab: the whole exercise library, grouped by muscle like the
/// workout's catalog, searchable, and browsable without a workout. Tapping an
/// exercise opens its card (history, muscles, leaderboard, details) without
/// adding it to anything.
///
/// The list is a child table rather than the controller's own view, so the
/// chips, the fade and the bottom bar sit above it and keep taking touches.
final class ExercisesViewController: UIViewController, UISearchResultsUpdating, UISearchControllerDelegate, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate {
    private let store: GymStore
    private var observer: UUID?
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let searchController = UISearchController(searchResultsController: nil)
    private let recentSearchesView = RecentSearchQueriesView()
    private var recentSearchQueries: [String] = []
    private var isSearchPresented = false
    private var query = ExerciseQuery()
    private var groups: [(group: MuscleGroup, exercises: [CatalogExercise])] = []
    /// What `groups` was built from; unchanged inputs skip the rebuild.
    private var rankedQuery: ExerciseQuery?
    private var rankedCatalog = -1
    /// Sideways scroll position of each muscle group's row, kept while the list reloads.
    private var rowOffsets: [MuscleGroup: CGFloat] = [:]
    /// SGym's glass filter chips along the bottom, the same ones the add-exercise search shows.
    private let pillBar = GlassPillTrack()
    private let searchContainer = UIView()
    private let searchBackdrop = SearchBackdropView()
    /// Pins the filter chips above the floating glass toolbar / search.
    private var searchBottom: NSLayoutConstraint?
    private var filterScopes: [FilterScope] = []
    private var chipSignature = ""
    private lazy var filterItem: UIBarButtonItem = {
        let item = UIBarButtonItem(image: UIImage(systemName: "line.3.horizontal.decrease"), style: .plain, target: nil, action: nil)
        item.primaryAction = UIAction(image: UIImage(systemName: "line.3.horizontal.decrease")) { [weak self] _ in
            self?.toggleFilterMode()
        }
        return item
    }()
    /// Chips show equipment types or muscle groups; the choice is shared with the add-exercise search.
    private var filterMode = FilterMode.saved {
        didSet {
            UserDefaults.standard.set(filterMode.rawValue, forKey: FilterMode.defaultsKey)
            updateFilterItem()
        }
    }

    init(store: GymStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        title = AppLanguage.text("Exercises")
        // Like the workout screen, this one keeps its own bottom bar, so the tab menu steps aside.
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) { nil }

    isolated deinit {
        if let observer { store.stopObserving(observer) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.backButtonDisplayMode = .minimal

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.pageBackground
        tableView.separatorStyle = .none
        // Card rows run under a side bar to the screen edge.
        tableView.clipsToBounds = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(ExerciseCardRowCell.self, forCellReuseIdentifier: "cards")
        tableView.register(ExerciseCardGridCell.self, forCellReuseIdentifier: "grid")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "message")
        tableView.register(ExerciseCatalogListCell.self, forCellReuseIdentifier: "accessibleExercise")
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (screen: ExercisesViewController, _) in
            screen.tableView.reloadData()
        }
        tableView.keyboardDismissMode = .onDrag
        // Soft top edge under the large title and back button, as on the workout screen.
        if #available(iOS 26.0, *) { tableView.topEdgeEffect.style = .soft }
        view.addSubview(tableView)

        searchController.searchResultsUpdater = self
        searchController.delegate = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.delegate = self
        searchController.searchBar.placeholder = AppLanguage.text("Name or muscle")
        searchController.searchBar.autocapitalizationType = .none
        searchController.searchBar.autocorrectionType = .no
        searchController.searchBar.returnKeyType = .search
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        if #available(iOS 26.0, *) {
            // The search field lives in the bottom toolbar, beside the filter and create buttons.
            navigationItem.preferredSearchBarPlacement = .integrated
            navigationItem.searchBarPlacementAllowsToolbarIntegration = true
            toolbarItems = [
                filterItem,
                UIBarButtonItem(systemItem: .flexibleSpace),
                navigationItem.searchBarPlacementBarButtonItem,
                UIBarButtonItem.fixedSpace(0),
                createItem,
            ]
        } else {
            navigationItem.preferredSearchBarPlacement = .stacked
            toolbarItems = [filterItem, UIBarButtonItem(systemItem: .flexibleSpace), createItem]
        }
        definesPresentationContext = true

        pillBar.indicatorHeight = 36
        pillBar.accessibilityLabel = AppLanguage.text("Exercise filters")
        pillBar.onSelect = { [weak self] index in self?.selectFilter(at: index) }
        pillBar.onReselect = { [weak self] in self?.showFilterMenu() }
        pillBar.translatesAutoresizingMaskIntoConstraints = false
        searchContainer.backgroundColor = .clear
        searchContainer.translatesAutoresizingMaskIntoConstraints = false
        searchContainer.addSubview(pillBar)
        searchBackdrop.isUserInteractionEnabled = false
        // Ramp from clear 48 pt above the chips to full strength at the chips, as on the workout screen.
        searchBackdrop.passThroughHeight = 48
        searchBackdrop.translatesAutoresizingMaskIntoConstraints = false
        // Fade and chips sit above the list, so the cards read through the fade.
        view.addSubview(searchBackdrop)
        view.addSubview(searchContainer)
        let bottom = searchContainer.bottomAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.bottomAnchor,
            constant: FilterPillPlacement.bottomConstant(toolbarTop: nil, safeAreaBottom: 0, toolbarHidden: false)
        )
        searchBottom = bottom
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            searchContainer.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            searchContainer.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            bottom,
            searchContainer.heightAnchor.constraint(equalToConstant: 44),
            searchBackdrop.topAnchor.constraint(equalTo: searchContainer.topAnchor, constant: -48),
            searchBackdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBackdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            searchBackdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            pillBar.topAnchor.constraint(equalTo: searchContainer.topAnchor),
            pillBar.bottomAnchor.constraint(equalTo: searchContainer.bottomAnchor),
            pillBar.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor),
            pillBar.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor),
        ])
        updateFilterItem()

        recentSearchesView.onSelect = { [weak self] selected in self?.applyRecentSearch(selected) }
        recentSearchesView.onClear = { [weak self] in self?.clearRecentSearches() }
        NotificationCenter.default.addObserver(self, selector: #selector(recentSearchesSettingChanged), name: SearchHistorySettings.didChange, object: nil)
        observer = store.observe { [weak self] in self?.refresh() }
        refresh()
        if store.catalog.isEmpty {
            Task { await store.reloadCatalog() }
        }
    }

    private var showsRecentSearches: Bool {
        SearchHistorySettings.enabled
            && (isSearchPresented || searchController.isActive)
            && query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !recentSearchQueries.isEmpty
    }

    @objc private func recentSearchesSettingChanged() {
        updateRecentSearchesHeader()
    }

    private func updateRecentSearchesHeader() {
        recentSearchQueries = SearchHistorySettings.enabled
            ? SearchQueryHistory.queries(for: .exercises, account: store.accountCacheKey)
            : []
        guard showsRecentSearches else {
            if tableView.tableHeaderView != nil {
                tableView.tableHeaderView = nil
            }
            return
        }
        recentSearchesView.configure(queries: recentSearchQueries)
        let width = max(1, tableView.bounds.width)
        let height = recentSearchesView.height(for: width)
        if tableView.tableHeaderView !== recentSearchesView
            || abs(recentSearchesView.frame.width - width) > 0.5
            || abs(recentSearchesView.frame.height - height) > 0.5 {
            recentSearchesView.frame = CGRect(x: 0, y: 0, width: width, height: height)
            tableView.tableHeaderView = recentSearchesView
        }
    }

    private func applyRecentSearch(_ selected: String) {
        SearchQueryHistory.record(selected, for: .exercises, account: store.accountCacheKey)
        searchController.searchBar.text = selected
        updateSearchResults(for: searchController)
    }

    private func clearRecentSearches() {
        SearchQueryHistory.clear(for: .exercises, account: store.accountCacheKey)
        updateRecentSearchesHeader()
    }

    private func refresh() {
        query.recent = store.recent
        rebuildFilters()
        updateRecentSearchesHeader()
        guard query != rankedQuery || store.catalogVersion != rankedCatalog else { return }
        rankedQuery = query
        rankedCatalog = store.catalogVersion
        let ranked = ExerciseSearch.rank(store.catalog.filter { !$0.isArchived }, query: query)
        groups = MuscleGroup.group(ranked).map { ($0.group, $0.exercises) }
        tableView.reloadData()
    }

    func willPresentSearchController(_ searchController: UISearchController) {
        isSearchPresented = true
        updateRecentSearchesHeader()
        if showsRecentSearches {
            tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
        }
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        isSearchPresented = false
        updateRecentSearchesHeader()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let trimmed = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            SearchQueryHistory.record(trimmed, for: .exercises, account: store.accountCacheKey)
            updateRecentSearchesHeader()
        }
        searchBar.resignFirstResponder()
    }

    func updateSearchResults(for searchController: UISearchController) {
        query.text = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(false, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Re-measure once the bar finishes sliding in, in case dynamic sizing differs from the resting estimate.
        updateFilterPillPlacement()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Folding the phone changes how many cards fit in a row.
        if renderedColumns != cardColumns {
            renderedColumns = cardColumns
            rowOffsets.removeAll()
            tableView.reloadData()
        }
        // Filters scroll past the edges of a phone, but not under a side bar.
        searchContainer.clipsToBounds = view.safeAreaInsets.left + view.safeAreaInsets.right > 0
        updateRecentSearchesHeader()
        updateFilterPillPlacement()
        // Keep the last rows clear of the chips and the glass toolbar beneath them.
        let inset = searchContainer.bounds.height > 0
            ? max(0, view.bounds.maxY - searchContainer.frame.minY) + 8
            : 0
        guard abs(tableView.contentInset.bottom - inset) > 0.5 else { return }
        tableView.contentInset.bottom = inset
        tableView.verticalScrollIndicatorInsets.bottom = inset
    }

    /// Keep All / Chest / … just above the floating Search toolbar.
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

    /// The create button from the workout screen: makes an exercise, then opens it.
    private lazy var createItem: UIBarButtonItem = {
        let size = CGSize(width: 24, height: 24)
        let image = UIImage(named: "SessionAddExercise").map { art in
            UIGraphicsImageRenderer(size: size).image { _ in art.draw(in: CGRect(origin: .zero, size: size)) }
                .withRenderingMode(.alwaysTemplate)
        }
        let item = UIBarButtonItem(image: image, primaryAction: UIAction { [weak self] _ in self?.createExercise() })
        item.accessibilityLabel = AppLanguage.text("Create exercise")
        return item
    }()

    private func createExercise() {
        if !query.text.isEmpty {
            SearchQueryHistory.record(query.text, for: .exercises, account: store.accountCacheKey)
            updateRecentSearchesHeader()
        }
        let sheet = CreateExerciseViewController.sheet(store: store, name: query.text) { [weak self] exerciseId in
            guard let self, let exercise = self.store.catalog.first(where: { $0.id == exerciseId }) else { return }
            self.open(exercise)
        }
        present(sheet, animated: true)
    }

    // MARK: Filter chips

    /// Rebuilds the chips only when their titles or selection change.
    private func rebuildFilters() {
        let types = Equipment.types(in: store.catalog, keeping: query.equipment).joined(separator: ",")
        let signature = "\(filterMode)|\(types)|\(query.equipment.sorted().joined(separator: ","))|\(query.muscleGroup?.rawValue ?? "")"
        guard signature != chipSignature else { return }
        chipSignature = signature
        filterScopes = FilterScope.scopes(for: filterMode, catalog: store.catalog, selectedTypes: query.equipment)
        let selected = filterScopes.firstIndex { $0.matches(query) } ?? 0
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
        query.equipment = scope.type.map { [$0] } ?? []
        query.categories.removeAll()
        query.muscleGroup = scope.muscle
        refresh()
    }

    /// Tapping the chip that is already selected offers every category, as in the add-exercise search.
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

    /// Switches the chips between equipment types and muscle groups, starting at "All".
    private func toggleFilterMode() {
        UISelectionFeedbackGenerator().selectionChanged()
        filterMode = filterMode == .types ? .muscles : .types
        pillBar.layer.removeAnimation(forKey: "filterContentChange")
        apply(.all)
        pillBar.animateReplacement()
    }

    private func updateFilterItem() {
        filterItem.accessibilityLabel = filterMode == .types ? AppLanguage.text("Filter by muscles") : AppLanguage.text("Filter by exercise types")
        filterItem.accessibilityValue = filterMode == .types ? AppLanguage.text("Exercise types") : AppLanguage.text("Muscle categories")
    }

    private func open(_ exercise: CatalogExercise) {
        if !query.text.isEmpty {
            SearchQueryHistory.record(query.text, for: .exercises, account: store.accountCacheKey)
            updateRecentSearchesHeader()
        }
        searchController.searchBar.resignFirstResponder()
        navigationController?.pushViewController(ExerciseLogViewController(store: store, browsing: exercise), animated: true)
    }

    // MARK: Table

    /// With All selected, each muscle group is one row of cards that scrolls sideways,
    /// as on the workout screen. A chip or a search that narrows the list shows a grid.
    private var usesAccessibleCatalog: Bool { traitCollection.preferredContentSizeCategory.isAccessibilityCategory }

    private var cardColumns: Int { ExerciseCardGridCell.columns(for: tableView.bounds.width - 40) }
    private var renderedColumns = 0

    private var showsGrid: Bool {
        query.muscleGroup != nil || !query.equipment.isEmpty
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        max(groups.count, 1)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard groups.indices.contains(section) else { return 1 }
        if usesAccessibleCatalog { return groups[section].exercises.count }
        guard showsGrid else { return 1 }
        let entry = groups[section]
        let columns = cardColumns
        return (entry.exercises.count + columns - 1) / columns
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        guard groups.indices.contains(section) else { return 0 }
        return CatalogHeaderView.height(text: AppLanguage.displayName(groups[section].group.rawValue, category: "muscle"),
                                        width: tableView.bounds.width, baseSize: 22, minimum: 44, traits: traitCollection)
    }

    /// A black, left-aligned title over each group; tapping it selects that category's chip.
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard groups.indices.contains(section) else { return nil }
        let group = groups[section].group
        let header = CatalogHeaderView()
        header.cardSection = section
        let label = UILabel()
        label.text = AppLanguage.displayName(group.rawValue, category: "muscle")
        label.font = CatalogHeaderView.font(baseSize: 22, traits: traitCollection)
        label.numberOfLines = usesAccessibleCatalog ? 0 : 1
        label.textColor = .label
        label.accessibilityTraits = .header
        header.label = label
        header.onSelect = { [weak self] in self?.selectGroup(group) }
        header.onClear = query.muscleGroup == group ? { [weak self] in self?.apply(.all) } : nil
        header.updateActions()
        return header
    }

    /// Selects the group's muscle chip, switching the chips to muscles if they show equipment.
    private func selectGroup(_ group: MuscleGroup) {
        if filterMode != .muscles { filterMode = .muscles }
        apply(FilterScope(id: "muscle-\(group.rawValue)", title: AppLanguage.displayName(group.rawValue, category: "muscle"), muscle: group))
        tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        groups.isEmpty || usesAccessibleCatalog ? UITableView.automaticDimension : ExerciseCardRowCell.cardHeight + ExerciseCardRowCell.spacing
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard groups.indices.contains(indexPath.section) else {
            let cell = tableView.dequeueReusableCell(withIdentifier: "message", for: indexPath)
            var content = UIListContentConfiguration.cell()
            if store.catalog.isEmpty {
                content.text = store.catalogReady ? AppLanguage.text("No exercises yet") : AppLanguage.text("Loading exercises…")
            } else if query.text.isEmpty {
                content.text = AppLanguage.text("No exercises for this filter")
            } else {
                content.text = "No exercises match “\(query.text)”"
            }
            content.textProperties.color = .secondaryLabel
            content.textProperties.alignment = .center
            cell.contentConfiguration = content
            cell.backgroundConfiguration = .clear()
            cell.selectionStyle = .none
            return cell
        }
        let entry = groups[indexPath.section]
        if usesAccessibleCatalog {
            let exercise = entry.exercises[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: "accessibleExercise", for: indexPath) as! ExerciseCatalogListCell
            cell.configure(with: .init(exercise: exercise,
                                       lastUsed: store.lastUsed[exercise.id].map { Recency.label(sinceMilliseconds: $0) },
                                       added: false, highlight: query.text))
            return cell
        }
        let items = entry.exercises.map { exercise in
            ExerciseCardRowCell.Item(
                exercise: exercise,
                lastUsed: store.lastUsed[exercise.id].map { Recency.label(sinceMilliseconds: $0) },
                added: false,
                highlight: query.text
            )
        }
        if showsGrid {
            let cell = tableView.dequeueReusableCell(withIdentifier: "grid", for: indexPath) as! ExerciseCardGridCell
            let start = indexPath.row * cardColumns
            let slice = items.dropFirst(start).prefix(cardColumns)
            cell.configure(items: ArraySlice(slice), columns: cardColumns)
            cell.onTap = { [weak self] exercise in self?.open(exercise) }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "cards", for: indexPath) as! ExerciseCardRowCell
        let group = entry.group
        cell.onScroll = nil
        cell.configure(items: items, scrollOffset: rowOffsets[group])
        cell.onTap = { [weak self] exercise in self?.open(exercise) }
        cell.onScroll = { [weak self] offset in self?.rowOffsets[group] = offset }
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard usesAccessibleCatalog, groups.indices.contains(indexPath.section) else { return }
        open(groups[indexPath.section].exercises[indexPath.row])
    }
}

extension ExercisesViewController: LastPlaceScreen {
    var lastPlaceScreen: LastPlace.Screen? { .exercises }
}
