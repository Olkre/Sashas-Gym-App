import XCTest
import UIKit
@testable import FastGym

@MainActor
final class ProfileSettingsTests: XCTestCase {
    func testProfileCacheIsScopedToAccountAndClearedOnSignOut() {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { ProfileCache.clear(at: url) }
        let profile = UserProfile(name: "Training User", email: "training@example.test", isPrivate: true)

        ProfileCache.save(profile, account: "test:user:one", to: url)
        XCTAssertEqual(ProfileCache.load(account: "test:user:one", from: url), profile)
        XCTAssertNil(ProfileCache.load(account: "test:user:two", from: url))
        XCTAssertNil(ProfileCache.load(account: "production:user:one", from: url))

        ProfileCache.clear(at: url)
        XCTAssertNil(ProfileCache.load(account: "test:user:one", from: url))
    }

    func testTrainingCardEditButtonHasBothProfileActions() throws {
        let cell = ProfileHeaderCell(style: .default, reuseIdentifier: nil)
        cell.configure(user: UserProfile(name: "Training User"), status: nil, highlights: nil, loading: false, showsBadges: false)
        let actions = try XCTUnwrap(cell.accessibilityElements?.compactMap { $0 as? UIButton })
        let edit = try XCTUnwrap(actions.first { $0.configuration?.title == AppLanguage.text("Edit profile") })

        XCTAssertTrue(edit.isEnabled)
        XCTAssertTrue(edit.showsMenuAsPrimaryAction)
        XCTAssertTrue(edit.constraints.contains { $0.firstAttribute == .height && $0.constant >= 44 })
        XCTAssertEqual(edit.menu?.children.map(\.title), [
            AppLanguage.text("Edit display name"),
            AppLanguage.text("Change profile photo"),
        ])
    }

    func testAIPreferenceDefaultsOnAndBlocksRequestsWhenDisabled() throws {
        let previous = UserDefaults.standard.object(forKey: AISettings.key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: AISettings.key) }
            else { UserDefaults.standard.removeObject(forKey: AISettings.key) }
        }
        UserDefaults.standard.removeObject(forKey: AISettings.key)
        XCTAssertTrue(AISettings.enabled)
        XCTAssertNoThrow(try AISettings.requireEnabled())
        AISettings.enabled = false
        XCTAssertFalse(AISettings.enabled)
        XCTAssertThrowsError(try AISettings.requireEnabled())
        AISettings.enabled = true
        XCTAssertNoThrow(try AISettings.requireEnabled())
    }

    func testHiddenCoachTabPreservesProfileSelection() {
        let menu = CompactTabMenu(items: [
            .init(title: "Home", image: nil),
            .init(title: "Coach", image: nil),
            .init(title: "Profile", image: nil),
        ])
        menu.select(2, animated: false)
        menu.setCoachVisible(false)
        XCTAssertEqual(menu.selectedIndex, 2)
        menu.select(0, animated: false)
        XCTAssertEqual(menu.selectedIndex, 0)
        menu.select(2, animated: false)
        menu.setCoachVisible(true)
        XCTAssertEqual(menu.selectedIndex, 2)
    }

    func testAISettingsHideTrainingRows() throws {
        let previous = UserDefaults.standard.object(forKey: AISettings.key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: AISettings.key) }
            else { UserDefaults.standard.removeObject(forKey: AISettings.key) }
        }
        AISettings.enabled = false
        let store = GymStore()
        defer { store.deactivate() }
        let controller = ProfileViewController(store: store)
        controller.loadViewIfNeeded()
        let table = controller.tableView!
        let section = try XCTUnwrap((0..<controller.numberOfSections(in: table)).first {
            controller.tableView(table, titleForHeaderInSection: $0) == "Training"
        })
        XCTAssertEqual(controller.tableView(table, numberOfRowsInSection: section), 1)
        let cell = controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: section))
        XCTAssertEqual((cell.contentConfiguration as? UIListContentConfiguration)?.text, "Weekly targets")
    }

    func testSettingsSearchFindsAliasesTyposAndAdvancedPages() throws {
        let previousAI = AISettings.enabled
        let previousLanguage = AppLanguage.current
        defer { AISettings.enabled = previousAI; AppLanguage.current = previousLanguage }
        AISettings.enabled = true
        AppLanguage.current = .english
        let store = GymStore()
        defer { store.deactivate() }
        let controller = ProfileViewController(store: store)
        controller.loadViewIfNeeded()
        let search = try XCTUnwrap(controller.navigationItem.searchController)
        let table = try XCTUnwrap(controller.tableView)
        let originalSectionCount = controller.numberOfSections(in: table)

        func results(_ query: String) -> [String] {
            search.searchBar.text = query
            controller.updateSearchResults(for: search)
            return (0..<controller.numberOfSections(in: table)).flatMap { section in
                (0..<controller.tableView(table, numberOfRowsInSection: section)).compactMap { row in
                    let cell = controller.tableView(table, cellForRowAt: IndexPath(row: row, section: section))
                    return (cell.contentConfiguration as? UIListContentConfiguration)?.text
                }
            }
        }

        XCTAssertEqual(results("KG").first, "Weight unit")
        XCTAssertEqual(results("change my weight units").first, "Weight unit")
        XCTAssertEqual(results("dynmaic island").first, "Live Activities")
        XCTAssertTrue(results("HealthKit").contains("Save completed workouts"))
        XCTAssertEqual(results("kilograms").first, "Weight unit")
        XCTAssertEqual(results("blocked users").first, "Blocked people")
        XCTAssertEqual(results("CSV export").first, "Export data")
        XCTAssertEqual(results("кілограми").first, "Weight unit")
        XCTAssertEqual(results("Bosy weight").first, "Body weight")
        XCTAssertEqual(results("bodywieght").first, "Body weight")
        XCTAssertTrue(results("wieght").prefix(3).contains("Body weight"))
        XCTAssertEqual(results("Bosy weight").last, "Ask Coach")
        XCTAssertEqual(results("lanugage").first, "Language")
        XCTAssertEqual(results("unfindable test string"), ["Ask Coach"])
        AISettings.enabled = false
        XCTAssertFalse(results("AI usage").contains("AI usage"))
        XCTAssertFalse(results("AI usage").contains("Ask Coach"))
        XCTAssertFalse(results(" ").contains("Ask Coach"))
        XCTAssertEqual(controller.numberOfSections(in: table), originalSectionCount)
    }

    func testCoachSettingChangeValidatesBeforeApplying() async throws {
        let oldUnit = WeightUnit.current
        let oldAI = AISettings.enabled
        defer { WeightUnit.current = oldUnit; AISettings.enabled = oldAI }
        AISettings.enabled = true
        WeightUnit.current = .pounds
        let valid = ProfileSettingChange(setting: .weightUnit, value: "kg")
        XCTAssertNotNil(valid.valueLabel)
        XCTAssertEqual(WeightUnit.current, .pounds)

        let invalid = ProfileSettingChange(setting: .weightUnit, value: "on")
        do {
            try await invalid.apply()
            XCTFail("A value for another setting was accepted")
        } catch {
            XCTAssertEqual(WeightUnit.current, .pounds)
        }
        try await valid.apply()
        XCTAssertEqual(WeightUnit.current, .kilograms)
    }

    @MainActor func testCoachSettingControlsOfferEveryValidValue() {
        for setting in ProfileSettingChange.Setting.allCases {
            let options = setting.options
            XCTAssertTrue(options.contains(setting.currentValue), "\(setting) picker has no match for its current value")
            for value in options where value != setting.currentValue || setting != .activityColor {
                XCTAssertNotNil(setting.label(for: value), "\(setting) offers \(value) but cannot label it")
            }
            XCTAssertEqual(setting.isToggle, options.sorted() == ["off", "on"])
            XCTAssertEqual(setting.profileRow.title, setting.title)
        }
        XCTAssertEqual(ProfileSettingChange.Setting.exercisePresentation.profileRow, .advancedDestination(.exercisePages))
    }

    func testExerciseAndDataRowsAcceptTaps() throws {
        let store = GymStore()
        defer { store.deactivate() }
        let controller = ProfileViewController(store: store)
        controller.loadViewIfNeeded()
        let table = controller.tableView!
        for title in ["Badges", "Form check", "Exercises", "Import data", "Export data"] {
            var found: IndexPath?
            for section in 0..<controller.numberOfSections(in: table) {
                for row in 0..<controller.tableView(table, numberOfRowsInSection: section) {
                    let indexPath = IndexPath(row: row, section: section)
                    let cell = controller.tableView(table, cellForRowAt: indexPath)
                    if (cell.contentConfiguration as? UIListContentConfiguration)?.text == title { found = indexPath }
                }
            }
            let indexPath = try XCTUnwrap(found, "Missing \(title) row")
            XCTAssertTrue(controller.tableView(table, shouldHighlightRowAt: indexPath), "\(title) must accept taps")
        }
    }

    func testAllSelectableAppIconsAreRegistered() throws {
        let icons = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let alternate = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
        for name in ["AppIconBlue", "AppIconGreen", "AppIconPink", "AppIconBarbie", "AppIconPurple"] {
            XCTAssertNotNil(alternate[name], "The asset compiler must include \(name) in the app bundle")
        }
    }

    func testAppIconSettingsRowsShowBundledPreviews() {
        let controller = AppIconSettingsViewController(style: .insetGrouped)
        controller.loadViewIfNeeded()
        let table = controller.tableView!
        let previews = ["IconPreviewBlack", "IconPreviewBlue", "IconPreviewGreen", "IconPreviewPink", "IconPreviewBarbie", "IconPreviewPurple"]
        XCTAssertEqual(controller.tableView(table, numberOfRowsInSection: 0), previews.count)
        for (row, name) in previews.enumerated() {
            XCTAssertNotNil(UIImage(named: name), "Missing preview asset \(name)")
            let cell = controller.tableView(table, cellForRowAt: IndexPath(row: row, section: 0))
            let content = cell.contentConfiguration as? UIListContentConfiguration
            XCTAssertEqual(content?.image, UIImage(named: name), "Row \(row) must show \(name)")
            XCTAssertEqual(content?.imageProperties.maximumSize, CGSize(width: 40, height: 40))
            XCTAssertEqual(content?.imageProperties.cornerRadius, 9)
        }
    }

    func testWeightUnitAndWeeklyTargetPreferencesAreSelectable() throws {
        let store = GymStore()
        defer { store.deactivate() }
        let controller = ProfileViewController(store: store)
        controller.loadViewIfNeeded()
        let table = controller.tableView!
        let expected: [(section: String, title: String)] = [
            ("Preferences", "Weight unit"),
            ("Preferences", "Body-map anatomy"),
            ("Training", "Weekly targets"),
            ("Appearance", "Activity color"),
            ("Appearance", "App icon"),
        ]
        for item in expected {
            let section = try XCTUnwrap((0..<controller.numberOfSections(in: table)).first {
                controller.tableView(table, titleForHeaderInSection: $0) == item.section
            }, "Missing \(item.section) section")
            let row = try XCTUnwrap((0..<controller.tableView(table, numberOfRowsInSection: section)).first {
                let cell = controller.tableView(table, cellForRowAt: IndexPath(row: $0, section: section))
                return (cell.contentConfiguration as? UIListContentConfiguration)?.text == item.title
            }, "Missing \(item.title) in \(item.section)")
            XCTAssertTrue(
                controller.tableView(table, shouldHighlightRowAt: IndexPath(row: row, section: section)),
                "\(item.title) must accept taps to open its editor"
            )
        }
    }

    func testThousandClubOpensAsSubmenu() throws {
        let store = GymStore()
        defer { store.deactivate() }
        let controller = ProfileViewController(store: store)
        controller.loadViewIfNeeded()
        let table = controller.tableView!
        let section = try XCTUnwrap((0..<controller.numberOfSections(in: table)).first {
            controller.tableView(table, titleForFooterInSection: $0)?.contains("1000 club") == true
        })
        let row = try XCTUnwrap((0..<controller.tableView(table, numberOfRowsInSection: section)).first {
            let cell = controller.tableView(table, cellForRowAt: IndexPath(row: $0, section: section))
            return (cell.contentConfiguration as? UIListContentConfiguration)?.text == "1000 club"
        })
        let indexPath = IndexPath(row: row, section: section)
        XCTAssertTrue(controller.tableView(table, shouldHighlightRowAt: indexPath))
        let cell = controller.tableView(table, cellForRowAt: indexPath)
        XCTAssertEqual(cell.accessoryType, .disclosureIndicator)
        XCTAssertFalse(cell is ThousandClubCell)

        let detail = ThousandClubViewController(store: store)
        detail.loadViewIfNeeded()
        XCTAssertEqual(detail.title, "1000 club")
        XCTAssertTrue(detail.tableView(detail.tableView, cellForRowAt: IndexPath(row: 0, section: 0)) is ThousandClubCell)
    }

    func testAccountSettingsRequestsKeepBearerAuthentication() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ProfileSettingsURLProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://settings-tests.invalid")!, configuration: config)
        client.token = "test-account-token"
        let store = GymStore(client: client)
        ProfileSettingsURLProtocol.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-account-token")
            return #"{"status":"error","errorMessage":"Unauthorized"}"#
        }
        defer { ProfileSettingsURLProtocol.handler = nil; store.deactivate() }
        do {
            let _: [String] = try await store.featureQuery("users:listBlockedUsers")
            XCTFail("An unauthorized account must not receive an empty blocked list")
        } catch { XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("sign in")) }
    }

    func testMCPTokenCreationDoesNotSucceedWithoutAuthorization() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ProfileSettingsURLProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://settings-tests.invalid")!, configuration: config)
        client.token = "test-account-token"
        let store = GymStore(client: client)
        ProfileSettingsURLProtocol.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-account-token")
            return #"{"status":"error","errorMessage":"Unauthorized"}"#
        }
        defer { ProfileSettingsURLProtocol.handler = nil; store.deactivate() }
        do {
            let _: Ack = try await store.featureMutation("mcp:createAccessToken", args: [:])
            XCTFail("An unauthorized request must not create a token")
        } catch {
            XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("sign in"))
        }
    }

    func testActivityColorChangesMapPaletteAndRestoresDefault() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: WeeklyProgress.activityColorKey)
        defer {
            if let previous { defaults.set(previous, forKey: WeeklyProgress.activityColorKey) }
            else { defaults.removeObject(forKey: WeeklyProgress.activityColorKey) }
        }
        defaults.set("30A32E", forKey: WeeklyProgress.activityColorKey)
        let original = WeeklyProgress.bodyMapColor(level: 0.8)
        defaults.set("2563EB", forKey: WeeklyProgress.activityColorKey)
        XCTAssertEqual(WeeklyProgress.activityColorName, "Blue")
        XCTAssertNotEqual(original, WeeklyProgress.bodyMapColor(level: 0.8))
        defaults.set("30A32E", forKey: WeeklyProgress.activityColorKey)
        XCTAssertEqual(original, WeeklyProgress.bodyMapColor(level: 0.8))
    }

    func testCommunityProfileOpensRecentSessionsAndRendersReadOnlyPastWorkout() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ProfileSettingsURLProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://settings-tests.invalid")!, configuration: config)
        client.token = "test-account-token"
        let store = GymStore(client: client)
        defer { ProfileSettingsURLProtocol.handler = nil; store.deactivate() }

        ProfileSettingsURLProtocol.handler = { request in
            var path = ""
            if let bodyData = request.httpBody ?? request.bodyStreamAsData(),
               let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
               let requestPath = json["path"] as? String {
                path = requestPath
            }
            if path == "home:userProfileOverview" {
                return """
                {"status":"success","value":{
                    "userId":"athlete_42",
                    "isSelf":false,
                    "isBlocked":false,
                    "isPrivate":false,
                    "isFollowing":true,
                    "isFollowedBy":true,
                    "isFriend":true,
                    "name":"Alex Runner",
                    "imageUrl":null,
                    "gender":null,
                    "weeklySummary":{"sessions":[{"date":"2026-11-06","count":1,"sessionIds":["workout_99"]}],"streak":3,"totalSessions":12},
                    "weeklyMuscleUsage":[],
                    "recentSessions":[{
                        "id":"workout_99",
                        "startedAt":1730900000000,
                        "title":"Leg Day",
                        "totalSets":8,
                        "exercises":[{"exerciseName":"Squat","exerciseType":"barbell","icon":null,"setCount":4}],
                        "topCategoryNames":["Quads"]
                    }]
                }}
                """
            } else if path == "sessions:getByIdWithSets" {
                return """
                {"status":"success","value":{
                    "_id":"workout_99",
                    "userId":"athlete_42",
                    "isOwner":false,
                    "status":"completed",
                    "startedAt":1730900000000,
                    "endedAt":1730903600000,
                    "imageUrl":null,
                    "exercises":[]
                }}
                """
            }
            return #"{"status":"error","errorMessage":"Not Found"}"#
        }

        let profileController = CommunityProfileViewController(store: store, userId: "athlete_42", name: "Alex Runner")
        let navigation = UINavigationController(rootViewController: profileController)
        profileController.loadViewIfNeeded()

        // Wait for profile to load and render
        for _ in 0..<50 {
            let rows = profileController.view.findSubviews(RecentSessionRowView.self)
            if !rows.isEmpty { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        let sessionRows = profileController.view.findSubviews(RecentSessionRowView.self)
        XCTAssertEqual(sessionRows.count, 1, "Should render one recent session row")
        let row = try XCTUnwrap(sessionRows.first)
        XCTAssertTrue(row.showsArrow, "Row must show arrow")
        XCTAssertTrue(row.isUserInteractionEnabled, "Row must accept user interaction")
        XCTAssertTrue(row.accessibilityTraits.contains(.button), "Row accessibility trait must be a button")

        row.sendActions(for: .touchUpInside)
        let pastWorkout = try XCTUnwrap(navigation.topViewController as? PastWorkoutViewController)
        pastWorkout.loadViewIfNeeded()

        // Wait for past workout to load session
        for _ in 0..<50 {
            let status = pastWorkout.view.findSubviews(UILabel.self).first { $0.text == "Loading…" }
            if status?.isHidden == true { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        let tiles = pastWorkout.view.findSubviews(ControlTile.self)
        let repeatTile = try XCTUnwrap(tiles.first { $0.accessibilityLabel?.contains("Repeat") == true })
        let reopenTile = try XCTUnwrap(tiles.first { $0.accessibilityLabel?.contains("Reopen") == true })
        XCTAssertTrue(repeatTile.isHidden, "Repeat tile should be hidden for another user's workout")
        XCTAssertTrue(reopenTile.isHidden, "Reopen tile should be hidden for another user's workout")
        XCTAssertNil(pastWorkout.navigationItem.rightBarButtonItem, "Apple Health export button should be hidden for another user's workout")
    }

    func testSettingsSearchShowsUsablePreviewCardForGymCheckIn() async throws {
        let previousAI = AISettings.enabled
        let previousLanguage = AppLanguage.current
        let previousVisible = UserDefaults.standard.object(forKey: GymCheckIn.visibleKey)
        let previousLink = UserDefaults.standard.object(forKey: GymCheckIn.linkKey)
        defer {
            AISettings.enabled = previousAI
            AppLanguage.current = previousLanguage
            if let previousVisible { UserDefaults.standard.set(previousVisible, forKey: GymCheckIn.visibleKey) }
            else { UserDefaults.standard.removeObject(forKey: GymCheckIn.visibleKey) }
            if let previousLink { UserDefaults.standard.set(previousLink, forKey: GymCheckIn.linkKey) }
            else { UserDefaults.standard.removeObject(forKey: GymCheckIn.linkKey) }
        }
        AISettings.enabled = true
        AppLanguage.current = .english
        UserDefaults.standard.set(false, forKey: GymCheckIn.visibleKey)
        UserDefaults.standard.set("https://gym.example.com/checkin", forKey: GymCheckIn.linkKey)

        let store = GymStore()
        defer { store.deactivate() }
        let controller = ProfileViewController(store: store)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        let search = try XCTUnwrap(controller.navigationItem.searchController)
        let table = try XCTUnwrap(controller.tableView)

        search.searchBar.text = "Enable gym xhexk in"
        controller.updateSearchResults(for: search)

        XCTAssertEqual(controller.numberOfSections(in: table), 2)
        XCTAssertFalse(controller.tableView(table, shouldHighlightRowAt: IndexPath(row: 0, section: 0)))
        let previewCell = try XCTUnwrap(controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0)) as? ProfileSettingsPreviewCell)
        let card = try XCTUnwrap(previewCell.findSubviews(CoachAppSettingCardView.self).first)
        let rowCell = controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: 1))
        XCTAssertEqual((rowCell.contentConfiguration as? UIListContentConfiguration)?.text, "Gym check-in")

        let toggle = try XCTUnwrap(card.findSubviews(UISwitch.self).first)
        XCTAssertFalse(toggle.isOn)
        let turnOnButton = try XCTUnwrap(card.findSubviews(UIButton.self).first { $0.configuration?.title == "Turn on" })
        XCTAssertFalse(turnOnButton.superview?.isHidden ?? true)

        turnOnButton.sendActions(for: .touchUpInside)
        for _ in 0..<50 {
            if GymCheckIn.showsDuringWorkouts { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(GymCheckIn.showsDuringWorkouts)
        let updatedCell = try XCTUnwrap(controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0)) as? ProfileSettingsPreviewCell)
        let updatedCard = try XCTUnwrap(updatedCell.findSubviews(CoachAppSettingCardView.self).first)
        XCTAssertTrue(try XCTUnwrap(updatedCard.findSubviews(UISwitch.self).first).isOn)
        XCTAssertTrue(turnOnButton.superview?.isHidden ?? false)
    }

    func testSettingsSearchShowsJevResponsePreviewWhenEnabled() async throws {
        let previousAI = AISettings.enabled
        let previousLanguage = AppLanguage.current
        let previousJev = UserDefaults.standard.object(forKey: JevSettingsLookup.preferenceKey)
        let previousModel = UserDefaults.standard.object(forKey: "FastGym.coach.model")
        defer {
            AISettings.enabled = previousAI
            AppLanguage.current = previousLanguage
            if let previousJev { UserDefaults.standard.set(previousJev, forKey: JevSettingsLookup.preferenceKey) }
            else { UserDefaults.standard.removeObject(forKey: JevSettingsLookup.preferenceKey) }
            if let previousModel { UserDefaults.standard.set(previousModel, forKey: "FastGym.coach.model") }
            else { UserDefaults.standard.removeObject(forKey: "FastGym.coach.model") }
            ProfileSettingsURLProtocol.handler = nil
        }
        AISettings.enabled = true
        AppLanguage.current = .english
        UserDefaults.standard.set(true, forKey: JevSettingsLookup.preferenceKey)
        UserDefaults.standard.set("openai/gpt-5", forKey: "FastGym.coach.model")

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ProfileSettingsURLProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://settings-tests.invalid")!, configuration: config)
        client.token = "test-account-token"
        let store = GymStore(client: client)
        defer { store.deactivate() }

        ProfileSettingsURLProtocol.handler = { request in
            var path = ""
            if let bodyData = request.httpBody ?? request.bodyStreamAsData(),
               let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
               let requestPath = json["path"] as? String {
                path = requestPath
            }
            if path == "coach:chat" {
                return #"{"status":"success","value":{"content":"","followUps":[],"model":"jev","openSetting":"exportData","traces":[]}}"#
            }
            return #"{"status":"success","value":null}"#
        }

        let controller = ProfileViewController(store: store)
        controller.loadViewIfNeeded()
        let search = try XCTUnwrap(controller.navigationItem.searchController)
        let table = try XCTUnwrap(controller.tableView)

        search.searchBar.text = "where do I export my workouts"
        controller.updateSearchResults(for: search)

        for _ in 0..<80 {
            if controller.numberOfSections(in: table) > 0,
               controller.tableView(table, numberOfRowsInSection: 0) > 0,
               controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0)) is ProfileSettingsPreviewCell {
                break
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }

        let previewCell = try XCTUnwrap(controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0)) as? ProfileSettingsPreviewCell)
        XCTAssertFalse(previewCell.findSubviews(CoachOpenSettingCardView.self).isEmpty)
    }
}

private extension UIView {
    func findSubviews<T: UIView>(_ type: T.Type) -> [T] {
        var result: [T] = []
        for subview in subviews {
            if let matched = subview as? T {
                result.append(matched)
            }
            result.append(contentsOf: subview.findSubviews(type))
        }
        return result
    }
}

private extension URLRequest {
    func bodyStreamAsData() -> Data? {
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read > 0 { data.append(buffer, count: read) } else { break }
        }
        return data.isEmpty ? nil : data
    }
}

private final class ProfileSettingsURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> String)?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "settings-tests.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let responseBody = Self.handler?(request), let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(responseBody.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
