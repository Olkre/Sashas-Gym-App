import UIKit
import SwiftUI

enum AISettings {
    static let key = "FastGym.aiDisabled"
    /// Posted when AI features are turned on or off outside Settings (a Coach card).
    static let didChange = Notification.Name("FastGym.aiSettingsDidChange")
    static var enabled: Bool {
        get { !UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(!newValue, forKey: key) }
    }
    static func requireEnabled() throws {
        guard enabled else { throw ConvexError(message: AppLanguage.text("AI is turned off in Settings.")) }
    }
}

/// `users:me`: the fields Profile & Settings shows.
struct UserProfile: Codable, Equatable {
    var name: String?
    var email: String?
    var image: String?
    var profileImageUrl: String?
    var isPrivate: Bool?
    var gender: String?

    var displayName: String {
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        return email?.components(separatedBy: "@").first ?? "Me"
    }

    /// An uploaded photo wins over the sign-in provider's picture, as in SGym.
    var photoURL: URL? {
        [profileImageUrl, image].lazy
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
            .flatMap(URL.init(string:))
    }
}

struct ProfileCache: Codable {
    var account: String
    var profile: UserProfile?

    static var url: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "fastgym-profile-v1.json")
    }

    static func load(account: String, from url: URL? = url) -> UserProfile? {
        guard let url, let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode(Self.self, from: data),
              cache.account == account else { return nil }
        return cache.profile
    }

    static func save(_ profile: UserProfile?, account: String, to url: URL? = url) {
        guard let url, let data = try? JSONEncoder().encode(Self(account: account, profile: profile)) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear(at url: URL? = url) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// SGym's Profile & Settings tab in UIKit: photo, display name, private
/// profile, Live Activities, account switching and account deletion.
final class ProfileViewController: UITableViewController, UISearchResultsUpdating, UISearchControllerDelegate, UISearchBarDelegate {
    /// Profile keeps you, your progress and training on top; every app setting
    /// lives one level down on the Settings page, which is the same controller.
    enum Page { case profile, settings }

    private enum Section: Int, CaseIterable {
        case card, profile, thousandClub, exercises, training, settings, preferences, appearance, workout, notifications, health, data, advanced, legal, account, danger

        var page: Page {
            switch self {
            case .card, .profile, .thousandClub, .exercises, .training, .settings, .account: .profile
            default: .settings
            }
        }
    }
    private typealias Row = ProfileSettingRow

    let page: Page
    private var sections: [Section] { Section.allCases.filter { $0.page == page } }
    private let store: GymStore
    private let settingsSearch = UISearchController(searchResultsController: nil)
    /// iOS 26: the system search field sits in the bottom toolbar, above the tab menu.
    private var usesToolbarSearch = false
    private var searchQuery = ""
    private var searchSections: [[Row]] = []
    private var isSearching: Bool { !searchQuery.isEmpty }
    private var isSearchPresented = false
    private var recentSearchQueries: [String] = []
    private var recentSearchesShown = false
    private var showsRecentSearches: Bool {
        page == .profile
            && SearchHistorySettings.enabled
            && (isSearchPresented || settingsSearch.isActive)
            && searchQuery.isEmpty
            && !recentSearchQueries.isEmpty
    }
    private var previewQuery = ""
    private var activePreviewCard: CoachCard?
    private var activePreviewCardView: UIView?
    private var isRemotePreview = false
    private var jevLookupTask: Task<Void, Never>?
    private var trainingSetupAnswers: [String: String]?
    private var user: UserProfile?
    private var profileAccount: String?
    private var profileTask: Task<Void, Never>?
    private var cardHighlights: BadgesResponse?
    private var cardHighlightsTask: Task<Void, Never>?
    private var showsCardBadges = false
    /// The card builds itself up once, the first time it shows real data.
    private var cardEntrancePlayed = false
    private var isOnScreen = false
    private var thousandClub: ThousandClubSummary?
    private var thousandClubLoading = false
    private var loadError: String?
    private var busy: String?
    private var savingPrivacy = false
    private var tabBarHider: TabBarScrollHider?
    private var weightUnitObserver: NSObjectProtocol?

    /// The workout screen owns pending removals, so account switching goes through it.
    var workout: () -> SessionViewController? = { nil }
    var onProfile: (UserProfile) -> Void = { _ in }
    /// Opens Coach with the import prompt; the tab bar owns the Coach tab.
    var onImportData: () -> Void = {}
    var onTrainingSetup: () -> Void = {}
    var onAISettingsChanged: () -> Void = {}

    init(store: GymStore, page: Page = .profile) {
        self.store = store
        self.page = page
        super.init(style: .insetGrouped)
    }

    /// The Settings page shares this controller's rows, toggles and actions.
    private func makeSettingsPage() -> ProfileViewController {
        let settings = ProfileViewController(store: store, page: .settings)
        settings.user = user
        settings.profileAccount = profileAccount
        settings.workout = { [weak self] in self?.workout() }
        settings.onProfile = { [weak self] profile in
            self?.user = profile
            self?.onProfile(profile)
        }
        settings.onImportData = { [weak self] in self?.onImportData() }
        settings.onTrainingSetup = { [weak self] in self?.onTrainingSetup() }
        settings.onAISettingsChanged = { [weak self] in
            self?.onAISettingsChanged()
            self?.reloadRows()
        }
        return settings
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = Theme.pageBackground
        // Titled headers keep their own spacing; untitled gaps come from the header/footer heights below.
        tableView.sectionHeaderTopPadding = 0
        if #available(iOS 26.0, *) { tableView.topEdgeEffect.style = .soft }
        // No title on top: the tab menu already says Profile, and the inline title
        // overlapped the header while scrolling. Pushed screens still go back to "Profile".
        navigationItem.title = nil
        navigationItem.backButtonTitle = AppLanguage.text("Profile")
        navigationItem.largeTitleDisplayMode = .never
        if page == .settings {
            // Search stays on Profile, where it reaches this page's rows too.
            navigationItem.title = AppLanguage.text("Settings")
            navigationItem.backButtonTitle = nil
            navigationItem.largeTitleDisplayMode = .always
        } else {
            settingsSearch.searchResultsUpdater = self
            settingsSearch.delegate = self
            settingsSearch.obscuresBackgroundDuringPresentation = false
            settingsSearch.hidesNavigationBarDuringPresentation = false
            settingsSearch.searchBar.delegate = self
            settingsSearch.searchBar.placeholder = AppLanguage.text("Search settings or ask AI what to change")
            navigationItem.searchController = settingsSearch
            navigationItem.hidesSearchBarWhenScrolling = false
            // The bar above Profile is empty (search sits at the bottom), so let the card
            // ride up into it instead of leaving a blank strip under the status bar.
            tableView.contentInset.top = -38
            if #available(iOS 26.0, *) {
                // The system's bottom search: UIKit moves the field into the toolbar,
                // which the tab container lifts above the Home / Coach / Profile menu.
                navigationItem.preferredSearchBarPlacement = .integratedButton
                navigationItem.searchBarPlacementAllowsToolbarIntegration = true
                toolbarItems = [UIBarButtonItem(systemItem: .flexibleSpace), navigationItem.searchBarPlacementBarButtonItem]
                usesToolbarSearch = true
            } else {
                navigationItem.preferredSearchBarPlacement = .stacked
            }
            definesPresentationContext = true
        }
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.register(ProfileHeaderCell.self, forCellReuseIdentifier: "header")
        tableView.register(ProfileSettingsPreviewCell.self, forCellReuseIdentifier: "preview")
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in self?.loadProfile() }, for: .valueChanged)
        refreshControl = refresh
        tabBarHider = TabBarScrollHider(scrollView: tableView, owner: self)
        weightUnitObserver = NotificationCenter.default.addObserver(
            forName: WeightUnit.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.reloadProfileSection(.thousandClub)
            self?.reloadProfileSection(.preferences)
        }
        NotificationCenter.default.addObserver(forName: HeightUnit.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.reloadProfileSection(.preferences)
        }
        NotificationCenter.default.addObserver(forName: BodyMapPreference.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.reloadProfileSection(.preferences)
        }
        NotificationCenter.default.addObserver(forName: SearchHistorySettings.didChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.reloadProfileSection(.preferences)
            if self.page == .profile { self.reloadRows() }
        }
    }

    private static let maximumWidth: CGFloat = 560
    private var narrowsRows = false
    private var defaultMargins: NSDirectionalEdgeInsets?

    /// On a wide screen the rows stay in a centered column.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = tableView.safeAreaInsets
        let width = tableView.bounds.width - safe.left - safe.right
        let side = ((width - Self.maximumWidth) / 2).rounded(.down)
        if width >= HomeViewController.twoColumnMinimumWidth {
            if !narrowsRows { defaultMargins = tableView.directionalLayoutMargins }
            narrowsRows = true
            let wanted = UIEdgeInsets(top: 0, left: safe.left + side, bottom: 0, right: safe.right + side)
            if abs(tableView.layoutMargins.left - wanted.left) > 0.5 || abs(tableView.layoutMargins.right - wanted.right) > 0.5 {
                tableView.insetsLayoutMarginsFromSafeArea = false
                tableView.layoutMargins = wanted
            }
        } else if narrowsRows, let defaultMargins {
            narrowsRows = false
            tableView.insetsLayoutMarginsFromSafeArea = true
            tableView.directionalLayoutMargins = defaultMargins
        }
    }

    isolated deinit {
        jevLookupTask?.cancel()
        if let weightUnitObserver {
            NotificationCenter.default.removeObserver(weightUnitObserver)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !settingsSearch.isActive { tabBarHider?.reveal(animated: false) }
        if usesToolbarSearch { navigationController?.setToolbarHidden(false, animated: animated) }
        if isSearching {
            (activePreviewCardView as? CoachAppSettingCardView)?.reload()
        }
        loadProfile()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if usesToolbarSearch { navigationController?.setToolbarHidden(true, animated: animated) }
        isOnScreen = false
        setCardLive(false)
    }

    /// The card follows the phone's tilt only while Profile is on screen.
    private func setCardLive(_ live: Bool) {
        guard isViewLoaded else { return }
        for case let cell as ProfileHeaderCell in tableView.visibleCells {
            cell.setLive(live)
        }
        if live { playCardEntranceIfReady() }
    }

    /// A setting opened from Profile search or Coach, flashed once this page is on screen.
    private var pendingHighlight: Row?
    /// A row Coach asked to run (Export data, Profile photo…), tapped once it's on screen.
    private var pendingRun: Row?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isOnScreen = true
        setCardLive(true)
        if let row = pendingHighlight {
            pendingHighlight = nil
            highlight(row)
        }
        if let row = pendingRun {
            pendingRun = nil
            run(row)
        }
    }

    /// Does what tapping the row does, as if the user tapped it.
    private func run(_ row: Row) {
        guard let path = indexPath(of: row) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.indexPath(of: row) == path else { return }
            self.tableView(self.tableView, didSelectRowAt: path)
        }
    }

    func loadProfile(force: Bool = false) {
        restoreCachedProfile(for: store.workoutJournalAccountKey)
        if force { profileTask?.cancel() }
        else if profileTask != nil { return }

        profileTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    profileTask = nil
                    refreshControl?.endRefreshing()
                }
            }
            // The account key becomes available once sign-in has supplied a token.
            for _ in 0..<20 where store.workoutJournalAccountKey == nil {
                do { try await Task.sleep(for: .milliseconds(250)) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            let requestAccount = store.workoutJournalAccountKey
            restoreCachedProfile(for: requestAccount)
            if page == .profile, let requestAccount { refreshCardHighlights(for: requestAccount) }
            do {
                let profile: UserProfile? = try await store.featureQuery("users:me")
                let responseAccount = store.workoutJournalAccountKey
                guard !Task.isCancelled, requestAccount == nil || requestAccount == responseAccount else { return }
                restoreCachedProfile(for: responseAccount)
                if page == .profile, requestAccount == nil, let responseAccount { refreshCardHighlights(for: responseAccount) }
                loadError = profile == nil ? AppLanguage.text("Sign in to see your profile.") : nil
                user = profile
                cacheCurrentProfile()
                if let profile {
                    BodyMapPreference.current = BodyMapGender(profileValue: profile.gender)
                    onProfile(profile)
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, requestAccount == nil || requestAccount == store.workoutJournalAccountKey else { return }
                loadError = error.localizedDescription
            }
            if isViewLoaded { reloadRows() }
            if page == .profile, let account = store.workoutJournalAccountKey {
                await loadThousandClub(for: account)
                if !Task.isCancelled, isViewLoaded { reloadProfileSection(.thousandClub) }
            }
        }
    }

    private func restoreCachedProfile(for account: String?) {
        guard account != profileAccount else { return }
        profileAccount = account
        loadError = nil
        user = account.flatMap { ProfileCache.load(account: $0) }
        if let user { onProfile(user) }
        if page == .profile {
            cardHighlightsTask?.cancel()
            cardHighlightsTask = nil
            cardHighlights = BadgesCache.load(account: account)
            showsCardBadges = false
            thousandClub = nil
        }
        if isViewLoaded { reloadRows() }
    }

    private func cacheCurrentProfile() {
        guard let account = profileAccount, account == store.workoutJournalAccountKey else { return }
        ProfileCache.save(user, account: account)
    }

    private func refreshCardHighlights(for account: String) {
        guard cardHighlightsTask == nil else { return }
        cardHighlightsTask = Task {
            let highlights: BadgesResponse? = try? await store.featureQuery(
                "badges:listMine", args: ["timeZone": TimeZone.current.identifier]
            )
            guard !Task.isCancelled else { return }
            cardHighlightsTask = nil
            guard store.workoutJournalAccountKey == account else { return }
            if let highlights {
                cardHighlights = highlights
                BadgesCache.save(highlights, account: account)
            }
            reloadProfileSection(.card)
        }
    }

    private func loadThousandClub(for account: String) async {
        thousandClubLoading = true
        defer { thousandClubLoading = false }
        do {
            let remote: ThousandClubSummary = try await store.featureQuery("thousandClub:getMine")
            guard !Task.isCancelled, store.workoutJournalAccountKey == account else { return }
            thousandClub = ThousandClub.applyingLiveSession(remote, session: store.session)
        } catch is CancellationError {
        } catch {
            // Keep any previous total rather than blanking the section on a transient failure.
        }
    }

    // MARK: Rows

    private func rows(_ section: Section) -> [Row] {
        switch section {
        // The member card floats on its own above your privacy and the pages about you.
        case .card: [.header]
        case .profile: [.privacy, .yearlyActivity, .badges, .bodyWeight]
        // Recordings live inside Form check; search still lists them on their own.
        case .thousandClub: [.thousandClub, .oneRepMax, .formCheck]
        case .exercises: [.exercises, .community]
        case .settings: [.settings]
        case .preferences: [.language, .weightUnit, .heightUnit, .anatomy, .ai, .recentSearches]
        case .training:
            if !AISettings.enabled { [.weeklyTargets] }
            else if user?.email?.lowercased() == AuthViewController.guestSignInParameters["email"] {
                [.weeklyTargets, .coachMemory]
            } else {
                [.weeklyTargets, .trainingSetup, .coachMemory]
            }
        case .appearance: [.theme, .activityColor, .appIcon]
        case .workout: [.liveActivities, .gymCheckIn]
        case .notifications: [.restReminder, .streakReminder, .weeklyTargetReminder]
        case .health: [.health, .healthHistory]
        case .data: [.importData, .exportData]
        case .advanced: [.advanced]
        case .legal: [.policies]
        case .account: [.signIn]
        case .danger: [.delete]
        }
    }

    // The expanded search field spans the bottom bar, so the tab menu steps aside while searching.
    func willPresentSearchController(_ searchController: UISearchController) {
        isSearchPresented = true
        if usesToolbarSearch { tabContainer?.setMenuHiddenByScroll(true, animated: true) }
        reloadRows()
        if showsRecentSearches {
            tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
        }
    }

    func willDismissSearchController(_ searchController: UISearchController) {
        isSearchPresented = false
        jevLookupTask?.cancel()
        jevLookupTask = nil
        if usesToolbarSearch { tabContainer?.setMenuHiddenByScroll(false, animated: true) }
        reloadRows()
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        isSearchPresented = false
        jevLookupTask?.cancel()
        jevLookupTask = nil
        if usesToolbarSearch { tabContainer?.setMenuHiddenByScroll(false, animated: true) }
        reloadRows()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        recordCurrentSearchIfSearching()
        searchBar.resignFirstResponder()
    }

    private func recordCurrentSearchIfSearching() {
        guard isSearching else { return }
        SearchQueryHistory.record(searchQuery, for: .settings, account: store.accountCacheKey)
        recentSearchQueries = SearchQueryHistory.queries(for: .settings, account: store.accountCacheKey)
    }

    private var tabContainer: MainTabBarController? {
        sequence(first: self as UIViewController, next: { $0.parent }).lazy.compactMap { $0 as? MainTabBarController }.first
    }

    func updateSearchResults(for searchController: UISearchController) {
        // Called on activation, focus and every keystroke, so the menu can't drift back while searching.
        if usesToolbarSearch { tabContainer?.setMenuHiddenByScroll(searchController.isActive, animated: true) }
        applySearch(searchController.searchBar.text ?? "")
    }

    private func applySearch(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if query == searchQuery {
            refreshRecentSearchQueries()
            if showsRecentSearches != recentSearchesShown {
                reloadRows()
                if showsRecentSearches {
                    tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
                }
            }
            return
        }
        searchQuery = query
        resetSearchPreview()
        reloadRows()
        if isSearching {
            tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
            scheduleJevLookupIfNeeded(for: query)
        } else if showsRecentSearches {
            tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
        }
    }

    private func resetSearchPreview() {
        jevLookupTask?.cancel()
        jevLookupTask = nil
        previewQuery = ""
        activePreviewCard = nil
        activePreviewCardView = nil
        isRemotePreview = false
        guard isSearching, AISettings.enabled else { return }
        if let change = SettingsIntent.change(for: searchQuery), !change.isCurrent,
           let block = ProfileSettingsCoach.localSettingBlock(for: searchQuery) {
            previewQuery = searchQuery
            activePreviewCard = .appSetting(block)
        }
    }

    private func scheduleJevLookupIfNeeded(for query: String) {
        guard AISettings.enabled, JevSettingsLookup.enabled, activePreviewCard == nil else { return }
        let words = ProfileSettingsSearch.words(query)
        guard words.count >= 2 || query.contains("?") else { return }
        jevLookupTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard let self, !Task.isCancelled, self.isSearching, self.searchQuery == query,
                  AISettings.enabled, JevSettingsLookup.enabled else { return }
            await self.fetchJevPreview(for: query)
        }
    }

    private func resolveCoachModel() async -> String? {
        if let preferred = UserDefaults.standard.string(forKey: "FastGym.coach.model"), !preferred.isEmpty {
            return preferred
        }
        if let data = UserDefaults.standard.data(forKey: "FastGym.coach.models"),
           let cached = try? JSONDecoder().decode([FastCoachModel].self, from: data),
           let first = cached.first?.id {
            return first
        }
        guard let loaded: [FastCoachModel] = try? await store.featureQuery("coachModels:listAllowed"),
              let first = loaded.first?.id else { return nil }
        if let data = try? JSONEncoder().encode(loaded) {
            UserDefaults.standard.set(data, forKey: "FastGym.coach.models")
        }
        return first
    }

    private func fetchJevPreview(for query: String) async {
        guard let model = await resolveCoachModel() else { return }
        if trainingSetupAnswers == nil,
           let setup: TrainingSetupSnapshot = try? await store.featureQuery("coachMemory:trainingSetup") {
            trainingSetupAnswers = setup.answers
        }
        guard !Task.isCancelled, isSearching, searchQuery == query, AISettings.enabled else { return }
        guard let reply = try? await ProfileSettingsCoach.ask(
            store: store, question: query, model: model, history: [],
            appSettings: AppSettingsSnapshot.dictionary(user: user, trainingSetup: trainingSetupAnswers)
        ) else { return }
        guard !Task.isCancelled, isSearching, searchQuery == query, AISettings.enabled,
              let card = reply.card else { return }
        previewQuery = query
        activePreviewCard = card
        activePreviewCardView = nil
        isRemotePreview = true
        reloadRows()
    }

    private func refreshRecentSearchQueries() {
        recentSearchQueries = (page == .profile && SearchHistorySettings.enabled)
            ? SearchQueryHistory.queries(for: .settings, account: store.accountCacheKey)
            : []
    }

    private func reloadRows() {
        refreshRecentSearchQueries()
        recentSearchesShown = !isSearching && showsRecentSearches
        if isSearching {
            let candidates: [(row: Row, section: String?)] = Section.allCases.flatMap { section in
                var items = rows(section).filter { $0 != .header && $0 != .settings }
                if section == .profile, user != nil { items += [.displayName, .profilePhoto] }
                if section == .thousandClub { items.append(.formRecordings) }
                if section == .advanced { items += ProfileAdvancedSettings.Destination.available.map(Row.advancedDestination) }
                return items.map { ($0, sectionTitle(section)) }
            }
            var matches = ProfileSettingsSearch.rank(candidates, query: searchQuery)
            // "switch to kilos" names a value, not the row: show the row it would change on top.
            if let row = SettingsIntent.change(for: searchQuery)?.setting.profileRow,
               candidates.contains(where: { $0.row == row }) {
                matches.removeAll { $0 == row }
                matches.insert(row, at: 0)
            }
            searchSections = [matches]
            if AISettings.enabled {
                let words = ProfileSettingsSearch.words(searchQuery)
                if activePreviewCard != nil {
                    let placesFirst = words.count >= 2 || isRemotePreview || matches.isEmpty
                    if matches.isEmpty {
                        searchSections = [[.askCoach]]
                    } else if placesFirst {
                        searchSections.insert([.askCoach], at: 0)
                    } else {
                        searchSections.append([.askCoach])
                    }
                } else {
                    // A question puts Ask Coach first.
                    let questionWords: Set<String> = ["how", "where", "what", "why", "can", "which", "як", "де", "що", "чому"]
                    let asks = searchQuery.contains("?") || words.first.map(questionWords.contains) == true
                    if asks, !matches.isEmpty { searchSections.insert([.askCoach], at: 0) } else { searchSections.append([.askCoach]) }
                }
            } else {
                jevLookupTask?.cancel()
                jevLookupTask = nil
            }
        }
        tableView.reloadData()
    }

    private func configureCard(_ cell: ProfileHeaderCell) {
        let showsHighlights = profileAccount != nil && profileAccount == store.workoutJournalAccountKey
        cell.configure(
            user: showsHighlights ? user : nil, status: busy, highlights: showsHighlights ? cardHighlights : nil,
            loading: showsHighlights && cardHighlightsTask != nil, showsBadges: showsHighlights && showsCardBadges
        )
    }

    /// The card builds up once, when it first has your name and numbers to show.
    private func playCardEntranceIfReady() {
        guard !cardEntrancePlayed, isOnScreen, user != nil, (cardHighlights != nil || cardHighlightsTask == nil),
              let cell = tableView.visibleCells.lazy.compactMap({ $0 as? ProfileHeaderCell }).first else { return }
        cardEntrancePlayed = true
        cell.playEntrance()
    }

    private func reloadProfileSection(_ section: Section) {
        guard isViewLoaded else { return }
        // Updating the card in place keeps its entrance, flip and tilt running.
        if section == .card, !isSearching,
           let cell = tableView.visibleCells.lazy.compactMap({ $0 as? ProfileHeaderCell }).first {
            configureCard(cell)
            playCardEntranceIfReady()
            return
        }
        if isSearching { reloadRows() }
        else if let index = sections.firstIndex(of: section) {
            tableView.reloadSections(IndexSet(integer: index), with: .none)
        }
    }

    private func visibleRows(in section: Int) -> [Row] {
        isSearching ? searchSections[section] : rows(sections[section])
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        if isSearching { return searchSections.count }
        return showsRecentSearches ? 1 : sections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if !isSearching, showsRecentSearches { return recentSearchQueries.count }
        return visibleRows(in: section).count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if isSearching { return section == 0 && searchSections[0].isEmpty ? AppLanguage.text("No settings found") : nil }
        if showsRecentSearches { return AppLanguage.text("Recent searches") }
        return sectionTitle(sections[section]).map(AppLanguage.text)
    }

    // Untitled sections sit close together; insetGrouped's default empty header and footer leave ~35 pt gaps.
    private static let compactSectionGap: CGFloat = 8

    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        self.tableView(tableView, titleForHeaderInSection: section) == nil ? Self.compactSectionGap : UITableView.automaticDimension
    }

    override func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        self.tableView(tableView, titleForFooterInSection: section) == nil ? Self.compactSectionGap : UITableView.automaticDimension
    }

    // UIKit only honors the small heights above when the section has a (blank) view of its own.
    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        if !isSearching, showsRecentSearches { return makeRecentSearchesHeaderView() }
        return self.tableView(tableView, titleForHeaderInSection: section) == nil ? UIView() : nil
    }

    private func makeRecentSearchesHeaderView() -> UIView {
        let container = UIView()
        let title = UILabel()
        title.text = AppLanguage.text("Recent searches")
        title.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .semibold))
        title.adjustsFontForContentSizeCategory = true
        title.textColor = .secondaryLabel
        title.accessibilityTraits = .header

        var clearConfig = UIButton.Configuration.plain()
        clearConfig.title = AppLanguage.text("Clear")
        clearConfig.baseForegroundColor = .secondaryLabel
        clearConfig.contentInsets = .init(top: 6, leading: 10, bottom: 6, trailing: 0)
        clearConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .preferredFont(forTextStyle: .subheadline)
            return out
        }
        let clear = UIButton(configuration: clearConfig)
        clear.accessibilityLabel = AppLanguage.text("Clear recent searches")
        clear.accessibilityIdentifier = "profileSearch.clearRecent"
        clear.setContentHuggingPriority(.required, for: .horizontal)
        clear.setContentCompressionResistancePriority(.required, for: .horizontal)
        clear.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            SearchQueryHistory.clear(for: .settings, account: self.store.accountCacheKey)
            self.reloadRows()
        }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, clear])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: container.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.layoutMarginsGuide.trailingAnchor),
        ])
        return container
    }

    override func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        self.tableView(tableView, titleForFooterInSection: section) == nil ? UIView() : nil
    }

    private func sectionTitle(_ section: Section) -> String? {
        switch section {
        case .card, .profile: nil
        case .thousandClub: nil
        case .exercises: nil
        case .settings: nil
        case .preferences: "Preferences"
        case .training: "Training"
        case .appearance: "Appearance"
        case .workout: "Workout"
        case .notifications: "Notifications"
        case .health: "Apple Health"
        case .data: "Your data"
        case .advanced: "Advanced"
        case .legal: "Legal"
        case .account: nil
        case .danger: "Danger zone"
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard !isSearching, !showsRecentSearches else { return nil }
        return switch sections[section] {
        case .card: nil
        case .profile: loadError
        case .thousandClub: nil
        case .exercises: nil
        case .settings: nil
        case .preferences: nil
        case .training: nil
        case .appearance: AppLanguage.text("Light or dark look, the accent color for charts and progress, and the Home Screen icon.")
        case .workout: AppLanguage.text("Shows the exercise, set count and rest timer on the Lock Screen and in the Dynamic Island.")
        case .notifications: AppLanguage.text("An alert when your rest ends, a reminder on the day your streak would end, and a Thursday nudge for muscle groups behind their weekly target.")
        case .health: AppLanguage.text("Optionally save completed workouts to Apple Health. Export up to 100 recent workouts; repeat exports update SGym’s own entries.")
        case .data: AppLanguage.text("Review an SGym CSV or JSON export before importing it, or export your completed workouts.")
        case .advanced: nil
        case .legal: AppLanguage.text("Review data collection, storage, and account deletion policies.")
        case .account: nil
        case .danger: AppLanguage.text("Permanently removes your account and related training data. This cannot be undone.")
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if !isSearching, showsRecentSearches {
            let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
            var content = cell.defaultContentConfiguration()
            content.text = recentSearchQueries[indexPath.row]
            content.image = UIImage(systemName: "clock.arrow.circlepath")
            content.imageProperties.tintColor = .secondaryLabel
            cell.accessoryView = nil
            cell.accessoryType = .none
            cell.selectionStyle = .default
            cell.contentConfiguration = content
            return cell
        }
        let row = visibleRows(in: indexPath.section)[indexPath.row]
        if row == .header {
            let cell = tableView.dequeueReusableCell(withIdentifier: "header", for: indexPath) as! ProfileHeaderCell
            configureCard(cell)
            cell.onFlip = { [weak self] in self?.showsCardBadges = $0 }
            cell.onOpenBadges = { [weak self] in self?.openBadges() }
            cell.onPhoto = { [weak self] in self?.pickPhoto() }
            cell.onEditName = { [weak self] in self?.editName() }
            DispatchQueue.main.async { [weak self] in
                cell.setLive(self?.isOnScreen == true)
                self?.playCardEntranceIfReady()
            }
            return cell
        }
        if row == .askCoach, AISettings.enabled, let card = activePreviewCard,
           let cardView = previewCardView(for: card) {
            let cell = tableView.dequeueReusableCell(withIdentifier: "preview", for: indexPath) as! ProfileSettingsPreviewCell
            cell.configure(with: cardView)
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = AppLanguage.text(row.title)
        // Profile rows are titles only; descriptions show on Settings and in search results.
        content.secondaryText = page == .settings || isSearching ? row.summary.map(AppLanguage.text) : nil
        cell.accessoryView = nil
        cell.accessoryType = .none
        cell.selectionStyle = .default
        switch row {
        case .header: break
        case .yearlyActivity:
            content.image = UIImage(systemName: "chart.bar.xaxis")
            cell.accessoryType = .disclosureIndicator
        case .badges:
            content.image = UIImage(systemName: "medal.fill")
            cell.accessoryType = .disclosureIndicator
        case .bodyWeight:
            content.image = UIImage(systemName: "chart.line.uptrend.xyaxis")
            cell.accessoryType = .disclosureIndicator
        case .thousandClub:
            content.image = UIImage(systemName: "scalemass.fill")
            content.secondaryText = thousandClubRowSubtitle()
            cell.accessoryType = .disclosureIndicator
        case .exercises:
            content.image = UIImage(systemName: "dumbbell.fill")
            if !store.catalog.isEmpty { content.secondaryText = "\(store.catalog.filter { !$0.isArchived }.count) exercises" }
            cell.accessoryType = .disclosureIndicator
        case .privacy:
            content.image = UIImage(systemName: "lock.fill")
            cell.accessoryView = toggle(isOn: user?.isPrivate ?? false, enabled: user != nil && !savingPrivacy) { [weak self] value in
                self?.savePrivacy(value)
            }
            cell.selectionStyle = .none
        case .community:
            content.image = UIImage(systemName: "person.2.fill")
            cell.accessoryType = .disclosureIndicator
        case .language:
            content.secondaryText = AppLanguage.current.title
            content.image = UIImage(systemName: "globe")
            cell.accessoryType = .disclosureIndicator
        case .weightUnit:
            content.image = UIImage(systemName: "scalemass")
            let selector = UISegmentedControl(items: WeightUnit.allCases.map(\.rawValue))
            selector.selectedSegmentIndex = WeightUnit.allCases.firstIndex(of: WeightUnit.current) ?? 0
            for index in 0..<selector.numberOfSegments { selector.setWidth(56, forSegmentAt: index) }
            selector.isEnabled = busy == nil
            selector.addAction(UIAction { [weak self] _ in
                self?.recordCurrentSearchIfSearching()
                WeightUnit.current = WeightUnit.allCases[selector.selectedSegmentIndex]
            }, for: .valueChanged)
            selector.setContentHuggingPriority(.required, for: .horizontal)
            cell.accessoryView = selector
            cell.selectionStyle = .none
        case .heightUnit:
            content.image = UIImage(systemName: "ruler")
            let selector = UISegmentedControl(items: HeightUnit.allCases.map(\.rawValue))
            selector.selectedSegmentIndex = HeightUnit.allCases.firstIndex(of: HeightUnit.current) ?? 1
            for index in 0..<selector.numberOfSegments { selector.setWidth(56, forSegmentAt: index) }
            selector.isEnabled = busy == nil
            selector.addAction(UIAction { [weak self] _ in
                self?.recordCurrentSearchIfSearching()
                HeightUnit.current = HeightUnit.allCases[selector.selectedSegmentIndex]
            }, for: .valueChanged)
            selector.setContentHuggingPriority(.required, for: .horizontal)
            cell.accessoryView = selector
            cell.selectionStyle = .none
        case .oneRepMax:
            content.image = UIImage(systemName: "function")
            cell.accessoryType = .disclosureIndicator
        case .formCheck:
            content.image = UIImage(systemName: "figure.strengthtraining.traditional")
            cell.accessoryType = .disclosureIndicator
        case .formRecordings:
            content.image = UIImage(systemName: "video")
            cell.accessoryType = .disclosureIndicator
        case .weeklyTargets:
            content.image = UIImage(systemName: "target")
            cell.accessoryType = .disclosureIndicator
        case .coachMemory:
            content.image = UIImage(systemName: "brain.head.profile")
            cell.accessoryType = .disclosureIndicator
        case .trainingSetup:
            content.image = UIImage(systemName: "list.clipboard")
            cell.accessoryType = .disclosureIndicator
        case .theme:
            content.image = UIImage(systemName: "circle.lefthalf.filled")
            let selector = UISegmentedControl(items: AppAppearance.allCases.map { AppLanguage.text($0.title) })
            selector.selectedSegmentIndex = AppAppearance.allCases.firstIndex(of: AppAppearance.current) ?? 0
            selector.addAction(UIAction { [weak self] _ in
                self?.recordCurrentSearchIfSearching()
                AppAppearance.current = AppAppearance.allCases[selector.selectedSegmentIndex]
            }, for: .valueChanged)
            selector.setContentHuggingPriority(.required, for: .horizontal)
            cell.accessoryView = selector
            cell.selectionStyle = .none
        case .activityColor:
            content.secondaryText = WeeklyProgress.activityColorName
            content.image = UIImage(systemName: "paintpalette")
            cell.accessoryType = .disclosureIndicator
        case .appIcon:
            content.secondaryText = AppLanguage.text(AppIconSettingsViewController.currentLabel)
            content.image = UIImage(systemName: "app.dashed")
            cell.accessoryType = .disclosureIndicator
        case .anatomy:
            content.image = UIImage(systemName: "figure.stand")
            let selector = UISegmentedControl(items: [AppLanguage.text("Male"), AppLanguage.text("Female")])
            selector.selectedSegmentIndex = BodyMapPreference.current == .male ? 0 : 1
            selector.isEnabled = user != nil && busy == nil
            selector.addAction(UIAction { [weak self] _ in
                self?.recordCurrentSearchIfSearching()
                self?.setAnatomy(selector.selectedSegmentIndex == 0 ? .male : .female)
            }, for: .valueChanged)
            selector.setContentHuggingPriority(.required, for: .horizontal)
            cell.accessoryView = selector
            cell.selectionStyle = .none
        case .ai:
            content.image = UIImage(systemName: "sparkles")
            cell.accessoryView = toggle(isOn: AISettings.enabled, enabled: true) { [weak self] value in
                AISettings.enabled = value
                self?.onAISettingsChanged()
                self?.reloadRows()
            }
            cell.selectionStyle = .none
        case .recentSearches:
            content.image = UIImage(systemName: "clock.arrow.circlepath")
            cell.accessoryView = toggle(isOn: SearchHistorySettings.enabled, enabled: true) { [weak self] value in
                SearchHistorySettings.enabled = value
                self?.reloadRows()
            }
            cell.selectionStyle = .none
        case .health:
            if isSearching { content.secondaryText = AppLanguage.text("Apple Health") }
            content.image = UIImage(systemName: "heart.fill")
            cell.accessoryView = toggle(isOn: FastHealthExport.enabled, enabled: busy == nil) { [weak self] value in
                guard let self else { return }
                if !value { FastHealthExport.enabled = false; return }
                self.setBusy(AppLanguage.text("Connecting Apple Health…"))
                Task {
                    defer { self.setBusy(nil); self.tableView.reloadData() }
                    do { try await FastHealthExport.authorize(); FastHealthExport.enabled = true }
                    catch { self.showError(error.localizedDescription) }
                }
            }
            cell.selectionStyle = .none
        case .healthHistory:
            if isSearching { content.secondaryText = AppLanguage.text("Apple Health") }
            content.image = UIImage(systemName: "heart.text.clipboard")
        case .liveActivities:
            content.image = UIImage(systemName: "platter.filled.bottom.iphone")
            cell.accessoryView = toggle(isOn: WorkoutLiveActivity.enabled, enabled: true) { value in
                WorkoutLiveActivity.setEnabled(value)
            }
            cell.selectionStyle = .none
        case .gymCheckIn:
            content.image = UIImage(systemName: GymCheckIn.symbol)
            cell.accessoryType = .disclosureIndicator
        case .restReminder:
            configureReminder(.restTimer, symbol: "timer", cell: cell, content: &content)
        case .streakReminder:
            configureReminder(.streak, symbol: "flame", cell: cell, content: &content)
        case .weeklyTargetReminder:
            configureReminder(.weeklyTargets, symbol: "flag.checkered", cell: cell, content: &content)
        case .importData:
            content.image = UIImage(systemName: "square.and.arrow.down")
            cell.accessoryType = .disclosureIndicator
        case .exportData:
            content.image = UIImage(systemName: "square.and.arrow.up")
            content.secondaryText = exportStatus
        case .advanced:
            content.image = UIImage(systemName: "gearshape.2")
            cell.accessoryType = .disclosureIndicator
        case .policies:
            content.image = UIImage(systemName: "hand.raised.fill")
            cell.accessoryType = .disclosureIndicator
        case .signIn:
            content.image = UIImage(systemName: "rectangle.portrait.and.arrow.right")
            content.textProperties.color = tintColor
        case .delete:
            content.image = UIImage(systemName: "trash")
            content.imageProperties.tintColor = .systemRed
            content.textProperties.color = .systemRed
        case .displayName:
            content.image = UIImage(systemName: "person.text.rectangle")
        case .profilePhoto:
            content.image = UIImage(systemName: "person.crop.circle")
        case .advancedDestination(let destination):
            content.image = UIImage(systemName: destination.symbol)
            content.secondaryText = AppLanguage.text("Advanced settings")
            cell.accessoryType = .disclosureIndicator
        case .askCoach:
            content.image = UIImage(systemName: "sparkles")
            cell.accessoryType = .disclosureIndicator
            if let change = SettingsIntent.change(for: searchQuery), !change.isCurrent, let value = change.valueLabel {
                content.secondaryText = AppLanguage.text(change.setting.title) + " → " + value
            }
        case .settings:
            content.image = UIImage(systemName: "gearshape.fill")
            cell.accessoryType = .disclosureIndicator
        }
        // Search results say where a setting lives; rows that show a live value keep it.
        if isSearching, ![.language, .activityColor, .appIcon, .exportData].contains(row),
           let place = searchLocation(of: row) {
            content.secondaryText = place
        }
        cell.contentConfiguration = content
        return cell
    }

    private var tintColor: UIColor { view.tintColor ?? Theme.accent }

    private func section(of row: Row) -> Section? {
        if case .advancedDestination = row { return .advanced }
        return Section.allCases.first { rows($0).contains(row) }
    }

    /// "Settings › Notifications" for a row one level down, "Form check" for recordings.
    private func searchLocation(of row: Row) -> String? {
        if row == .formRecordings { return AppLanguage.text("Form check") }
        guard let section = section(of: row), section.page == .settings else { return nil }
        let place = section == .advanced ? "Advanced" : sectionTitle(section)
        return ([AppLanguage.text("Settings")] + [place].compactMap { $0 }.map(AppLanguage.text)).joined(separator: " › ")
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if !isSearching, showsRecentSearches {
            let selected = recentSearchQueries[indexPath.row]
            SearchQueryHistory.record(selected, for: .settings, account: store.accountCacheKey)
            settingsSearch.searchBar.text = selected
            applySearch(selected)
            return
        }
        let row = visibleRows(in: indexPath.section)[indexPath.row]
        if isSearching {
            recordCurrentSearchIfSearching()
            settingsSearch.searchBar.resignFirstResponder()
        }
        if let page = pageController(for: row) {
            navigationController?.pushViewController(page, animated: true)
            return
        }
        switch row {
        case .badges:
            openBadges()
        case .language:
            chooseLanguage(from: tableView.cellForRow(at: indexPath))
        case .trainingSetup: onTrainingSetup()
        case .healthHistory: exportHealthHistory()
        case .importData: onImportData()
        case .exportData: exportData(from: indexPath)
        case .displayName: editName()
        case .profilePhoto: pickPhoto()
        case .askCoach:
            guard AISettings.enabled, activePreviewCard == nil else { return }
            presentAskCoach(request: searchQuery)
        case .advancedDestination(let destination):
            let screen = UIHostingController(rootView: destination.page(store: store))
            navigationController?.pushViewController(screen, animated: true)
        case .settings:
            navigationController?.pushViewController(makeSettingsPage(), animated: true)
        case .signIn: workout()?.signOut(from: self)
        case .delete: confirmDelete()
        default: break
        }
    }

    override func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
        if !isSearching, showsRecentSearches { return true }
        let row = visibleRows(in: indexPath.section)[indexPath.row]
        if row == .askCoach, activePreviewCard != nil { return false }
        return switch row {
        case .header, .privacy, .ai, .recentSearches, .health, .liveActivities, .restReminder, .streakReminder, .weeklyTargetReminder, .theme: false
        default: true
        }
    }

    private func previewCardView(for card: CoachCard) -> UIView? {
        if previewQuery == searchQuery, let existing = activePreviewCardView {
            return existing
        }
        let view: UIView? = switch card {
        case .appSetting(let block): CoachAppSettingCardView(block: block, actions: searchCardActions)
        case .openSetting(let block): CoachOpenSettingCardView(block: block, actions: searchCardActions)
        default: nil
        }
        previewQuery = searchQuery
        activePreviewCardView = view
        return view
    }

    private func reloadNonPreviewSearchSections() {
        guard isSearching else { return }
        if activePreviewCard != nil {
            let otherSections = searchSections.indices.filter { searchSections[$0] != [.askCoach] }
            if !otherSections.isEmpty {
                tableView.reloadSections(IndexSet(otherSections), with: .none)
            }
            return
        }
        reloadRows()
    }

    private lazy var searchCardActions = CoachAppSettingActions(
        store: { [weak self] in self?.store },
        userProfile: { [weak self] in self?.user },
        updateUserProfile: { [weak self] mutate in
            guard let self else { return }
            var profile = self.user ?? UserProfile()
            mutate(&profile)
            self.user = profile
            self.cacheCurrentProfile()
            self.onProfile(profile)
        },
        trainingSetup: { [weak self] in self?.trainingSetupAnswers },
        updateTrainingSetup: { [weak self] updated in
            self?.trainingSetupAnswers = updated
        },
        openSetting: { [weak self] row in
            self?.recordCurrentSearchIfSearching()
            self?.openSetting(row)
        },
        runSetting: { [weak self] row in
            self?.recordCurrentSearchIfSearching()
            self?.openSetting(row, run: true)
        },
        settingApplied: { [weak self] key in
            guard let self else { return }
            self.recordCurrentSearchIfSearching()
            self.reloadNonPreviewSearchSections()
            if key == "displayName" || key == "privateProfile" { self.loadProfile(force: true) }
            if key == "language" {
                (self.view.window?.windowScene?.delegate as? SceneDelegate)?.refreshLanguage()
            }
        },
        onLayoutChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.isSearching, self.tableView.window != nil else { return }
                self.tableView.performBatchUpdates(nil)
            }
        }
    )

    private func openBadges() {
        navigationController?.pushViewController(BadgesViewController(store: store), animated: true)
    }

    private func thousandClubRowSubtitle() -> String {
        if thousandClubLoading, thousandClub == nil { return AppLanguage.text("Loading…") }
        let estimated = UserDefaults.standard.bool(forKey: ThousandClub.estimatedPreferenceKey)
        guard let total = thousandClub?.total(estimated: estimated) else { return "Squat · Bench · Deadlift" }
        return "\(WeightUnit.text(total))"
    }

    private func configureReminder(_ kind: WorkoutReminder, symbol: String, cell: UITableViewCell, content: inout UIListContentConfiguration) {
        content.image = UIImage(systemName: symbol)
        cell.accessoryView = toggle(isOn: kind.isEnabled, enabled: true) { [weak self] value in
            Task {
                guard let self, !(await WorkoutReminders.shared.setEnabled(value, for: kind)) else { return }
                self.tableView.reloadData()
                self.showNotificationsRefused()
            }
        }
        cell.selectionStyle = .none
    }

    /// iOS asks only once; after a refusal the switch can only point at Settings.
    private func showNotificationsRefused() {
        let alert = UIAlertController(
            title: AppLanguage.text("Notifications are off"),
            message: AppLanguage.text("Allow notifications for SGym in Settings to get reminders."), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppLanguage.text("Open Settings"), style: .default) { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        })
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        present(alert, animated: true)
    }

    private func toggle(isOn: Bool, enabled: Bool, onChange: @escaping (Bool) -> Void) -> UISwitch {
        let control = UISwitch()
        control.isOn = isOn
        control.isEnabled = enabled
        control.addAction(UIAction { [weak self] action in
            self?.recordCurrentSearchIfSearching()
            onChange((action.sender as? UISwitch)?.isOn ?? false)
        }, for: .valueChanged)
        return control
    }

    // MARK: Actions

    private func chooseLanguage(from source: UIView?) {
        let menu = UIAlertController(title: AppLanguage.text("Language"), message: nil, preferredStyle: .actionSheet)
        for language in AppLanguage.allCases {
            let title = language.title + (language == AppLanguage.current ? " ✓" : "")
            let action = UIAlertAction(title: title, style: .default) { [weak self] _ in
                guard language != AppLanguage.current else { return }
                AppLanguage.current = language
                (self?.view.window?.windowScene?.delegate as? SceneDelegate)?.refreshLanguage()
            }
            menu.addAction(action)
        }
        menu.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        menu.popoverPresentationController?.sourceView = source ?? view
        menu.popoverPresentationController?.sourceRect = source?.bounds ?? view.bounds
        present(menu, animated: true)
    }

    private func setAnatomy(_ gender: BodyMapGender) {
        guard user != nil else { return }
        guard BodyMapPreference.current != gender, busy == nil else { return }
        let previous = BodyMapPreference.current
        BodyMapPreference.current = gender
        tableView.reloadData()
        setBusy(AppLanguage.text("Saving anatomy…"))
        Task {
            defer { self.setBusy(nil); self.tableView.reloadData() }
            do {
                let _: Ack = try await self.store.featureMutation("users:setProfileGender", args: ["gender": gender.rawValue])
                self.user?.gender = gender.rawValue
                self.cacheCurrentProfile()
            } catch {
                BodyMapPreference.current = previous
                self.showError(error.localizedDescription)
            }
        }
    }

    private func exportHealthHistory() {
        guard busy == nil else { return }
        setBusy(AppLanguage.text("Saving workouts to Apple Health…"))
        Task {
            defer { setBusy(nil) }
            do {
                let result = try await FastHealthExport.exportHistory(store: store)
                let alert = UIAlertController(title: AppLanguage.text("Apple Health"), message: "Saved \(result.saved) workouts. Skipped \(result.skipped); failed \(result.failed).", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                present(alert, animated: true)
            } catch { showError(error.localizedDescription) }
        }
    }

    private var exportStatus: String?
    private var exportTask: Task<Void, Never>?

    private func exportData(from indexPath: IndexPath) {
        guard exportTask == nil else { return }
        exportStatus = AppLanguage.text("Preparing…")
        tableView.reloadRows(at: [indexPath], with: .none)
        exportTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.exportTask = nil
                self.exportStatus = nil
                self.tableView.reloadData()
            }
            do {
                let files = try await WorkoutDataExport.export(store: self.store) { [weak self] count in
                    self?.exportStatus = "Fetched \(count) workouts…"
                    if let self, let path = self.indexPath(of: .exportData) { self.tableView.reloadRows(at: [path], with: .none) }
                }
                let share = UIActivityViewController(activityItems: files, applicationActivities: nil)
                share.popoverPresentationController?.sourceView = self.indexPath(of: .exportData).flatMap { self.tableView.cellForRow(at: $0) } ?? self.view
                self.present(share, animated: true)
            } catch {
                let alert = UIAlertController(title: AppLanguage.text("Couldn't export"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    /// Leaves Ask Coach for the row that owns a setting: a Profile row, scrolled to
    /// and flashed, or an Advanced page pushed over Profile.
    /// Ask Coach opens as a sheet over Profile, as on web, so search stays where it was underneath.
    private func presentAskCoach(request: String) {
        weak var sheet: UIViewController?
        let coach = CoachViewController(store: store, settingsCoach: ProfileSettingsCoach(
            request: request,
            onApplied: { [weak self] key in
                guard let self else { return }
                self.reloadRows()
                if key == "displayName" || key == "privateProfile" { self.loadProfile(force: true) }
                if key == "language" {
                    (self.view.window?.windowScene?.delegate as? SceneDelegate)?.refreshLanguage()
                }
            },
            onOpen: { [weak self] row, run in
                sheet?.dismiss(animated: true) { self?.openSetting(row, run: run) }
            }
        ))
        let navigation = UINavigationController(rootViewController: coach)
        sheet = navigation
        navigation.modalPresentationStyle = .pageSheet
        if let presentation = navigation.sheetPresentationController {
            presentation.detents = [.large()]
            presentation.prefersGrabberVisible = true
        }
        present(navigation, animated: true)
    }

    /// The screen a row opens when it leads to its own page (Activity color, Gym check-in…).
    private func pageController(for row: Row) -> UIViewController? {
        switch row {
        case .yearlyActivity: YearInTrainingViewController(store: store)
        case .bodyWeight: UIHostingController(rootView: BodyWeightView(store: store))
        case .thousandClub: ThousandClubViewController(store: store, summary: thousandClub)
        case .exercises: ExercisesViewController(store: store)
        case .community: CommunityViewController(store: store)
        case .oneRepMax: OneRepMaxViewController()
        case .formCheck: LiftFormViewController(store: store)
        case .formRecordings: LiftFormHistoryViewController(store: store, title: AppLanguage.text("Recordings"))
        case .coachMemory: CoachMemorySettingsViewController(store: store)
        case .weeklyTargets: WeeklyTargetSettingsViewController(store: store)
        case .activityColor: ActivityColorViewController()
        case .appIcon: AppIconSettingsViewController()
        case .gymCheckIn: UIHostingController(rootView: GymCheckInSettingsView())
        case .advanced: UIHostingController(rootView: ProfileAdvancedSettings(store: store))
        case .policies: PoliciesViewController()
        default: nil
        }
    }

    /// Shows a setting's row; with `run`, also does what tapping it does. A row that
    /// leads to its own page (Gym check-in, Activity color…) opens that page, so a link
    /// from Coach or search lands on the setting itself rather than its section.
    func openSetting(_ row: ProfileSettingRow, run: Bool = false) {
        guard let navigationController, let index = navigationController.viewControllers.firstIndex(of: self) else { return }
        let base = Array(navigationController.viewControllers.prefix(through: index))
        if isSearching { settingsSearch.searchBar.resignFirstResponder() }
        if case .advancedDestination(let destination) = row {
            let page = UIHostingController(rootView: destination.page(store: store))
            navigationController.setViewControllers(base + [page], animated: true)
            return
        }
        settingsSearch.isActive = false
        isSearchPresented = false
        searchQuery = ""
        resetSearchPreview()
        reloadRows()
        let onSettingsPage = page == .profile && section(of: row)?.page == .settings
        if let destination = pageController(for: row) {
            let settings = onSettingsPage ? [makeSettingsPage()] : []
            navigationController.setViewControllers(base + settings + [destination], animated: true)
            return
        }
        if onSettingsPage {
            let settings = makeSettingsPage()
            navigationController.setViewControllers(base + [settings], animated: true)
            settings.pendingHighlight = row
            if run || row == .trainingSetup { settings.pendingRun = row }
            return
        }
        navigationController.popToViewController(self, animated: true)
        highlight(row)
        if run { self.run(row) }
    }

    /// Scrolls to a row on this page and flashes it.
    private func highlight(_ row: Row) {
        guard let path = indexPath(of: row) else { return }
        tableView.scrollToRow(at: path, at: .middle, animated: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, let cell = self.tableView.cellForRow(at: path) else { return }
            let flash = UIView(frame: cell.bounds)
            flash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            flash.backgroundColor = self.tintColor.withAlphaComponent(0.2)
            flash.isUserInteractionEnabled = false
            cell.addSubview(flash)
            UIView.animate(withDuration: 0.9, delay: 0.3, options: .curveEaseOut) { flash.alpha = 0 } completion: { _ in
                flash.removeFromSuperview()
            }
        }
    }

    private func indexPath(of row: Row) -> IndexPath? {
        for section in 0..<numberOfSections(in: tableView) {
            if let index = visibleRows(in: section).firstIndex(of: row) { return IndexPath(row: index, section: section) }
        }
        return nil
    }

    private func savePrivacy(_ value: Bool) {
        savingPrivacy = true
        Task {
            defer { savingPrivacy = false; tableView.reloadData() }
            do {
                let _: Ack = try await store.featureMutation("users:setProfilePrivacy", args: ["isPrivate": value])
                user?.isPrivate = value
                cacheCurrentProfile()
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    private func editName() {
        guard let user else { return }
        let alert = UIAlertController(title: AppLanguage.text("Display name"), message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = user.displayName
            field.autocapitalizationType = .words
            field.clearButtonMode = .whileEditing
            field.returnKeyType = .done
        }
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: AppLanguage.text("Save"), style: .default) { [weak self, weak alert] _ in
            let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self?.saveName(name)
        })
        present(alert, animated: true)
    }

    private func saveName(_ name: String) {
        guard !name.isEmpty, name.count <= 80 else { return showError(AppLanguage.text("Display name must be between 1 and 80 characters.")) }
        guard name != user?.displayName else { return }
        setBusy(AppLanguage.text("Saving name…"))
        Task {
            defer { setBusy(nil) }
            do {
                let _: Ack = try await store.featureMutation("users:updateDisplayName", args: ["name": name])
                user?.name = name
                cacheCurrentProfile()
                if let user { onProfile(user) }
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    private func pickPhoto() {
        guard user != nil, busy == nil else { return }
        SessionPhotoPicker.present(from: self) { [weak self] image in
            self?.presentPhotoCropper(for: image)
        }
    }

    private func presentPhotoCropper(for image: UIImage) {
        let show = { [weak self] in
            guard let self else { return }
            let cropper = ProfilePhotoCropViewController(image: image) { [weak self] cropped in
                self?.dismiss(animated: true) {
                    self?.uploadPhoto(cropped)
                }
            } onCancel: { [weak self] in
                self?.dismiss(animated: true)
            }
            cropper.modalPresentationStyle = .fullScreen
            self.present(cropper, animated: true)
        }
        if let coordinator = presentedViewController?.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { _ in show() }
        } else if presentedViewController != nil {
            dismiss(animated: true, completion: show)
        } else {
            show()
        }
    }

    private func uploadPhoto(_ image: UIImage) {
        setBusy(AppLanguage.text("Uploading photo…"))
        Task {
            defer { setBusy(nil) }
            do {
                let resized = image.preparingThumbnail(of: Self.fit(image.size, max: 1024)) ?? image
                guard let jpeg = resized.jpegData(compressionQuality: 0.82) else {
                    throw ConvexError(message: AppLanguage.text("The selected photo could not be read."))
                }
                let uploadURL: String = try await store.featureMutation("users:generateProfileImageUploadUrl", args: [:])
                guard let url = URL(string: uploadURL) else { throw ConvexError(message: AppLanguage.text("Couldn't start the upload.")) }
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
                let (data, response) = try await URLSession.shared.upload(for: request, from: jpeg)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let stored = try? JSONDecoder().decode(StoredFile.self, from: data) else {
                    throw ConvexError(message: AppLanguage.text("The photo didn't upload. Try again."))
                }
                let _: Ack = try await store.featureMutation("users:saveProfileImage", args: ["storageId": stored.storageId])
                loadProfile(force: true)
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    private static func fit(_ size: CGSize, max side: CGFloat) -> CGSize {
        let scale = min(1, side / max(size.width, size.height, 1))
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    private func confirmDelete() {
        let alert = UIAlertController(
            title: AppLanguage.text("Delete account?"),
            message: AppLanguage.text("This permanently deletes your account and related training data. This action cannot be undone."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: AppLanguage.text("Delete account"), style: .destructive) { [weak self] _ in self?.deleteAccount() })
        present(alert, animated: true)
    }

    private func deleteAccount() {
        let account = store.accountCacheKey
        setBusy(AppLanguage.text("Deleting account…"))
        Task {
            do {
                let _: Ack = try await store.featureMutation("users:deleteAccountAndRelatedData", args: [:])
                LiftPercentilePreferences.remove(account: account)
                SearchQueryHistory.removeAll(account: account)
                setBusy(nil)
                workout()?.signOut(from: self)
            } catch {
                setBusy(nil)
                showError(error.localizedDescription)
            }
        }
    }

    private func setBusy(_ status: String?) {
        busy = status
        view.isUserInteractionEnabled = status == nil
        reloadProfileSection(.card)
        reloadProfileSection(.profile)
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(title: AppLanguage.text("Couldn't save"), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
        present(alert, animated: true)
    }
}
