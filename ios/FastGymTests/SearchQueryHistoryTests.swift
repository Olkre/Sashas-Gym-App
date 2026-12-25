import XCTest
import UIKit
@testable import FastGym

@MainActor
final class SearchQueryHistoryTests: XCTestCase {
    private var previousSetting: Any?

    override func setUp() {
        super.setUp()
        previousSetting = UserDefaults.standard.object(forKey: SearchHistorySettings.preferenceKey)
        UserDefaults.standard.removeObject(forKey: SearchHistorySettings.preferenceKey)
        SearchQueryHistory.removeAll(account: nil)
    }

    override func tearDown() {
        SearchQueryHistory.removeAll(account: nil)
        if let previousSetting {
            UserDefaults.standard.set(previousSetting, forKey: SearchHistorySettings.preferenceKey)
        } else {
            UserDefaults.standard.removeObject(forKey: SearchHistorySettings.preferenceKey)
        }
        super.tearDown()
    }

    func testSettingDefaultsOffAndNotifiesOnChange() throws {
        let suiteName = "SearchHistorySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertFalse(SearchHistorySettings.isEnabled(defaults: defaults))

        var notifications = 0
        let observer = NotificationCenter.default.addObserver(
            forName: SearchHistorySettings.didChange, object: nil, queue: .main
        ) { _ in notifications += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        SearchHistorySettings.setEnabled(true, defaults: defaults)
        XCTAssertTrue(SearchHistorySettings.isEnabled(defaults: defaults))
        XCTAssertEqual(notifications, 1)

        SearchHistorySettings.setEnabled(true, defaults: defaults)
        XCTAssertEqual(notifications, 1)

        SearchHistorySettings.setEnabled(false, defaults: defaults)
        XCTAssertFalse(SearchHistorySettings.isEnabled(defaults: defaults))
        XCTAssertEqual(notifications, 2)
    }

    func testHistoryDeduplicatesOrdersMostRecentFirstAndEnforcesLimit() throws {
        let suiteName = "SearchQueryHistoryTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        SearchQueryHistory.record("   \n\t  ", for: .exercises, account: "user:a", defaults: defaults)
        XCTAssertTrue(SearchQueryHistory.queries(for: .exercises, account: "user:a", defaults: defaults).isEmpty)

        SearchQueryHistory.record("  bench   press ", for: .exercises, account: "user:a", limit: 3, defaults: defaults)
        SearchQueryHistory.record("squat", for: .exercises, account: "user:a", limit: 3, defaults: defaults)
        SearchQueryHistory.record("deadlift", for: .exercises, account: "user:a", limit: 3, defaults: defaults)
        XCTAssertEqual(
            SearchQueryHistory.queries(for: .exercises, account: "user:a", defaults: defaults),
            ["deadlift", "squat", "bench press"]
        )

        // Re-recording a case-variant moves it to the top without duplicating.
        SearchQueryHistory.record("Bench Press", for: .exercises, account: "user:a", limit: 3, defaults: defaults)
        XCTAssertEqual(
            SearchQueryHistory.queries(for: .exercises, account: "user:a", defaults: defaults),
            ["Bench Press", "deadlift", "squat"]
        )

        // Exceeding limit evicts the oldest entry.
        SearchQueryHistory.record("lat pulldown", for: .exercises, account: "user:a", limit: 3, defaults: defaults)
        XCTAssertEqual(
            SearchQueryHistory.queries(for: .exercises, account: "user:a", defaults: defaults),
            ["lat pulldown", "Bench Press", "deadlift"]
        )

        // Scopes and accounts remain isolated.
        SearchQueryHistory.record("kg", for: .settings, account: "user:a", defaults: defaults)
        XCTAssertTrue(SearchQueryHistory.queries(for: .exercises, account: "user:b", defaults: defaults).isEmpty)
        XCTAssertEqual(SearchQueryHistory.queries(for: .settings, account: "user:a", defaults: defaults), ["kg"])

        SearchQueryHistory.removeAll(account: "user:a", defaults: defaults)
        XCTAssertTrue(SearchQueryHistory.queries(for: .exercises, account: "user:a", defaults: defaults).isEmpty)
        XCTAssertTrue(SearchQueryHistory.queries(for: .settings, account: "user:a", defaults: defaults).isEmpty)
    }

    func testSettingsToggleRegistryAndCoachSnapshotIncludeRecentSearches() async throws {
        let store = GymStore()
        defer { store.deactivate() }

        let settings = ProfileViewController(store: store, page: .settings)
        settings.loadViewIfNeeded()
        let table = try XCTUnwrap(settings.tableView)

        let section = try XCTUnwrap((0..<settings.numberOfSections(in: table)).first {
            settings.tableView(table, titleForHeaderInSection: $0) == AppLanguage.text("Preferences")
        })
        let row = try XCTUnwrap((0..<settings.tableView(table, numberOfRowsInSection: section)).first {
            let cell = settings.tableView(table, cellForRowAt: IndexPath(row: $0, section: section))
            return (cell.contentConfiguration as? UIListContentConfiguration)?.text == AppLanguage.text("Recent searches")
        })
        let cell = settings.tableView(table, cellForRowAt: IndexPath(row: row, section: section))
        let toggle = try XCTUnwrap(cell.accessoryView as? UISwitch)
        XCTAssertFalse(toggle.isOn)
        XCTAssertEqual(AppSettingsSnapshot.dictionary(user: nil, trainingSetup: nil)["recentSearches"] as? String, "off")

        toggle.isOn = true
        toggle.sendActions(for: .valueChanged)
        XCTAssertTrue(SearchHistorySettings.enabled)
        XCTAssertEqual(AppSettingsSnapshot.dictionary(user: nil, trainingSetup: nil)["recentSearches"] as? String, "on")

        let intent = try XCTUnwrap(SettingsIntent.change(for: "turn off recent searches"))
        XCTAssertEqual(intent.setting, .recentSearches)
        XCTAssertEqual(intent.value, "off")

        let previousAI = AISettings.enabled
        defer { AISettings.enabled = previousAI }
        AISettings.enabled = true
        try await intent.apply()
        XCTAssertFalse(SearchHistorySettings.enabled)
    }

    func testWorkoutSearchShowsAndReusesRecentQueriesOnlyWhenEnabled() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SearchHistoryURLProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://search-history.invalid")!, configuration: config)
        let body = Data(#"{"sub":"search-history-test","exp":4102444800}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        api.token = "header.\(body).signature"
        let store = GymStore(client: api, journalDirectory: directory, startsServices: false)
        let account = try XCTUnwrap(store.accountCacheKey)
        defer {
            SearchQueryHistory.removeAll(account: account)
            store.deactivate()
            try? FileManager.default.removeItem(at: directory)
        }
        let catalog = [
            CatalogExercise(id: "bench", name: "Bench Press", exerciseType: "barbell", categories: ["Chest"], activations: [], isArchived: false),
            CatalogExercise(id: "squat", name: "Back Squat", exerciseType: "barbell", categories: ["Legs"], activations: [], isArchived: false),
        ]
        let session = try JSONDecoder().decode(WorkoutSession.self, from: Data(#"{"_id":"session","startedAt":1000,"exercises":[]}"#.utf8))
        try WorkoutJournal(directory: directory).save(.init(session: session, catalog: catalog), account: try XCTUnwrap(store.workoutJournalAccountKey))
        try store.restoreWorkoutJournal()
        store.networkChanged(available: false)

        SearchQueryHistory.record("Bench Press", for: .exercises, account: account)

        let controller = SessionViewController(store: store)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        controller.view.layoutIfNeeded()

        let search = try XCTUnwrap(controller.navigationItem.searchController)
        let recentView = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? RecentSearchQueriesView }.first)

        // Setting is off by default: opening empty search must not show recent queries.
        search.isActive = true
        controller.updateSearchResults(for: search)
        XCTAssertTrue(recentView.isHidden)

        // Turn the setting on: opening empty search shows recent queries.
        SearchHistorySettings.enabled = true
        controller.updateSearchResults(for: search)
        XCTAssertFalse(recentView.isHidden)

        // Tapping the chip reuses it as the search and hides the empty-query strip.
        let chip = try XCTUnwrap(descendants(recentView).compactMap { $0 as? UIButton }.first {
            $0.accessibilityIdentifier == "recentSearch.chip.0"
        })
        XCTAssertEqual(chip.configuration?.title, "Bench Press")
        chip.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(search.searchBar.text, "Bench Press")
        XCTAssertTrue(recentView.isHidden)

        // Submitting another query records it most recent first.
        search.searchBar.text = "Back Squat"
        controller.updateSearchResults(for: search)
        controller.searchBarSearchButtonClicked(search.searchBar)
        XCTAssertEqual(SearchQueryHistory.queries(for: .exercises, account: account), ["Back Squat", "Bench Press"])

        // Clearing search returns to empty query and shows updated recent chips.
        search.searchBar.text = ""
        controller.updateSearchResults(for: search)
        XCTAssertFalse(recentView.isHidden)
        let clear = try XCTUnwrap(descendants(recentView).compactMap { $0 as? UIButton }.first {
            $0.accessibilityIdentifier == "recentSearch.clear"
        })
        clear.sendActions(for: .touchUpInside)
        XCTAssertTrue(recentView.isHidden)
        XCTAssertTrue(SearchQueryHistory.queries(for: .exercises, account: account).isEmpty)
    }

    func testExerciseLibrarySearchShowsAndReusesRecentQueriesWhenEnabled() throws {
        let store = GymStore()
        defer { store.deactivate() }
        SearchQueryHistory.record("squat", for: .exercises, account: store.accountCacheKey)

        let controller = ExercisesViewController(store: store)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        controller.view.layoutIfNeeded()

        let search = try XCTUnwrap(controller.navigationItem.searchController)
        let table = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? UITableView }.first)

        controller.willPresentSearchController(search)
        XCTAssertNil(table.tableHeaderView)

        SearchHistorySettings.enabled = true
        controller.willPresentSearchController(search)
        let recentView = try XCTUnwrap(table.tableHeaderView as? RecentSearchQueriesView)
        let chip = try XCTUnwrap(descendants(recentView).compactMap { $0 as? UIButton }.first {
            $0.accessibilityIdentifier == "recentSearch.chip.0"
        })
        chip.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(search.searchBar.text, "squat")
        XCTAssertNil(table.tableHeaderView)
    }

    func testProfileSearchShowsAndReusesRecentQueriesWhenEnabled() throws {
        let store = GymStore()
        defer { store.deactivate() }
        SearchQueryHistory.record("Weight unit", for: .settings, account: store.accountCacheKey)

        let controller = ProfileViewController(store: store)
        controller.loadViewIfNeeded()
        let search = try XCTUnwrap(controller.navigationItem.searchController)
        let table = try XCTUnwrap(controller.tableView)
        let originalSectionCount = controller.numberOfSections(in: table)

        controller.willPresentSearchController(search)
        XCTAssertEqual(controller.numberOfSections(in: table), originalSectionCount)

        SearchHistorySettings.enabled = true
        controller.willPresentSearchController(search)
        XCTAssertEqual(controller.numberOfSections(in: table), 1)
        XCTAssertEqual(controller.tableView(table, titleForHeaderInSection: 0), AppLanguage.text("Recent searches"))
        let recentCell = controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual((recentCell.contentConfiguration as? UIListContentConfiguration)?.text, "Weight unit")

        controller.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(search.searchBar.text, "Weight unit")
        let resultCell = controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual((resultCell.contentConfiguration as? UIListContentConfiguration)?.text, "Weight unit")
    }

    private func descendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}

private final class SearchHistoryURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}
