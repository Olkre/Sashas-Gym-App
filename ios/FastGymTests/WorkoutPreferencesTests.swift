import XCTest
import UIKit
@testable import FastGym

@MainActor
final class WorkoutPreferencesTests: XCTestCase {
    private var previousUnit: WeightUnit!
    override func setUp() async throws { previousUnit = .current; WeightUnit.current = .pounds }
    override func tearDown() async throws { WeightUnit.current = previousUnit; GoalSettingsProtocol.handler = nil }

    private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }

    func testGymCheckInAcceptsAppLinksAndEncodesShortcutNames() throws {
        XCTAssertEqual(GymCheckIn.appLink(" https://gym.example/pass ")?.absoluteString, "https://gym.example/pass")
        XCTAssertNil(GymCheckIn.appLink("https://"))
        XCTAssertNil(GymCheckIn.appLink("https://gym.example/club pass"))
        XCTAssertNil(GymCheckIn.appLink("http://gym.example/pass"))
        XCTAssertNil(GymCheckIn.appLink("https://gym.example@other.example/pass"))
        XCTAssertNil(GymCheckIn.shortcut(named: " \n "))
        let shortcut = try XCTUnwrap(GymCheckIn.shortcut(named: " Planet Fitness + Клуб & Check-in "))
        XCTAssertTrue(shortcut.absoluteString.contains("%2B"))
        let saved = try XCTUnwrap(GymCheckIn.savedLink(shortcut.absoluteString))
        XCTAssertEqual(GymCheckIn.shortcutName(in: saved), "Planet Fitness + Клуб & Check-in")
        XCTAssertNil(GymCheckIn.savedLink("shortcuts://run-shortcut?name=Check%20In&input=clipboard"))
        XCTAssertNil(GymCheckIn.savedLink("shortcuts://open-shortcut?name=Check%20In"))
    }

    func testGymCheckInVisibilityKeepsTheSavedLinkAndUsesReplacements() throws {
        let suiteName = "GymCheckInTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let first = "https://gym.example/pass"
        defaults.set(first, forKey: GymCheckIn.linkKey)
        XCTAssertNil(GymCheckIn.workoutLink(defaults: defaults))
        defaults.set(true, forKey: GymCheckIn.visibleKey)
        XCTAssertEqual(GymCheckIn.workoutLink(defaults: defaults)?.absoluteString, first)
        defaults.set(false, forKey: GymCheckIn.visibleKey)
        XCTAssertNil(GymCheckIn.workoutLink(defaults: defaults))
        XCTAssertEqual(defaults.string(forKey: GymCheckIn.linkKey), first)
        let second = try XCTUnwrap(GymCheckIn.shortcut(named: "Planet Fitness"))
        defaults.set(second.absoluteString, forKey: GymCheckIn.linkKey)
        defaults.set(true, forKey: GymCheckIn.visibleKey)
        XCTAssertEqual(GymCheckIn.workoutLink(defaults: defaults), second)
        defaults.removeObject(forKey: GymCheckIn.linkKey)
        XCTAssertNil(GymCheckIn.workoutLink(defaults: defaults))
    }

    func testGymCheckInDismissalCoversOnlyTheCheckedInSession() throws {
        let suiteName = "GymCheckInDismissalTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        XCTAssertFalse(GymCheckIn.isDismissed(forSession: "session-1", startedAt: 1000, defaults: defaults))
        GymCheckIn.dismiss(forSession: "session-1", startedAt: 1000, defaults: defaults)
        XCTAssertTrue(GymCheckIn.isDismissed(forSession: "session-1", startedAt: 1000, defaults: defaults))
        // The local id becoming the server id keeps the dismissal via startedAt.
        XCTAssertTrue(GymCheckIn.isDismissed(forSession: "session-1-server", startedAt: 1000, defaults: defaults))
        // The next workout shows the button again.
        XCTAssertFalse(GymCheckIn.isDismissed(forSession: "session-2", startedAt: 2000, defaults: defaults))
        XCTAssertFalse(GymCheckIn.isDismissed(forSession: nil, startedAt: nil, defaults: defaults))
    }

    func testKilogramsConvertDisplayAndRulerInputWithoutChangingStoredPounds() throws {
        WeightUnit.current = .kilograms
        let composer = RulerSetComposer()
        composer.set(weight: 135, reps: 8, notify: false)
        XCTAssertEqual(composer.weight, 135)
        XCTAssertEqual(WeightUnit.current.display(pounds: composer.weight), 61.23496995, accuracy: 0.000001)
        let ruler = try XCTUnwrap(descendants(composer).compactMap { $0 as? FitnessValueRulerView }.first { $0.accessibilityLabel == "Weight in kilograms" })
        ruler.onChange?(60)
        XCTAssertEqual(composer.weight, 132.2773573109, accuracy: 0.000001)
        XCTAssertEqual(composer.reps, 8)
        XCTAssertEqual(WeightUnit.text(composer.weight), "60 kg")
        WeightUnit.current = .pounds
        XCTAssertEqual(composer.weight, 132.2773573109, accuracy: 0.000001)
        XCTAssertTrue(descendants(composer).compactMap { $0 as? UILabel }.contains { $0.text == "lb" })
    }

    func testChangingUnitsDoesNotEmitAWorkoutEditOrAlterReps() {
        let composer = RulerSetComposer()
        composer.set(weight: 185, reps: 12, notify: false)
        var edits = 0
        composer.onChange = { edits += 1 }
        for _ in 0..<5 { WeightUnit.current = .kilograms; WeightUnit.current = .pounds }
        XCTAssertEqual(edits, 0)
        XCTAssertEqual(composer.weight, 185)
        XCTAssertEqual(composer.reps, 12)
        XCTAssertEqual(WeightUnit.kilograms.pounds(fromDisplayed: FitnessRulerUnit.kilograms.maximum), FitnessRulerUnit.pounds.maximum, accuracy: 0.000001)
    }

    func testStrengthHistoryPlansAndSummaryUseTheSelectedUnitWhileTimedValuesStayUnchanged() throws {
        WeightUnit.current = .kilograms
        let strength = HistorySet(kind: "strength", reps: 8, weight: 135)
        let text = SetSummary([strength.summarySet], locale: Locale(identifier: "en"), ukrainian: false).text
        XCTAssertEqual(text, "8 @ 61.2 kg")
        let timed = SetSummary([HistorySet(kind: "cardio", reps: 20, weight: 2).summarySet], locale: Locale(identifier: "en"), ukrainian: false).text
        XCTAssertEqual(timed, "20 min · 2 mi")
        let plan = try JSONDecoder().decode(WorkoutPlan.self, from: Data(#"{"id":"p","title":"Plan","exercises":[{"exerciseName":"Bench","sets":[{"reps":8,"weightLb":135}]}]}"#.utf8))
        XCTAssertEqual(SetSummary([try XCTUnwrap(plan.exercises.first?.sets.first).summarySet], locale: Locale(identifier: "en"), ukrainian: false).text, "8 @ 61.2 kg")
        XCTAssertEqual(plan.exercises.first?.sets.first?.weightLb, 135)
    }

    func testWeeklyTargetEditorShowsBoundedControlsAndKeepsEditsLocalUntilSave() async throws {
        let store = store()
        defer { store.deactivate() }
        var mutations = 0
        GoalSettingsProtocol.handler = { path, _, _ in
            if path == "goals:muscleGoals" {
                return ["status": "success", "value": [["categoryId": "chest", "name": "Chest", "description": "Weekly working sets", "targetSets": 10]]]
            }
            mutations += 1
            return ["status": "success", "value": []]
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let editor = WeeklyTargetSettingsViewController(store: store)
        window.rootViewController = UINavigationController(rootViewController: editor)
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        editor.loadViewIfNeeded()
        for _ in 0..<20 {
            if editor.tableView.numberOfRows(inSection: 0) == 1 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        editor.view.layoutIfNeeded()
        XCTAssertEqual(editor.tableView.numberOfRows(inSection: 0), 1)
        let cell = try XCTUnwrap(editor.tableView.cellForRow(at: IndexPath(row: 0, section: 0)))
        let stepper = try XCTUnwrap(cell.accessoryView as? UIStepper)
        XCTAssertEqual(stepper.minimumValue, 0)
        XCTAssertEqual(stepper.maximumValue, 40)
        stepper.value = 14
        stepper.sendActions(for: .valueChanged)
        XCTAssertTrue(cell.textLabel?.text?.contains("14 sets") == true)
        XCTAssertEqual(mutations, 0)
        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        attachment.name = "Weekly target editor"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func store() -> GymStore {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GoalSettingsProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://goal-settings.invalid")!, configuration: config)
        api.token = "test-token"
        return GymStore(client: api)
    }

    func testWeeklyTargetsSaveOwnedCategoriesAndImmediatelyRefreshProgress() async throws {
        let store = store()
        defer { store.deactivate() }
        var paths: [String] = []
        GoalSettingsProtocol.handler = { path, args, authorization in
            XCTAssertEqual(authorization, "Bearer test-token")
            paths.append(path)
            switch path {
            case "goals:setMuscleGoals":
                let goals = try XCTUnwrap(args["goals"] as? [[String: Any]])
                XCTAssertEqual(goals.first?["categoryId"] as? String, "chest")
                XCTAssertEqual(goals.first?["targetSets"] as? Int, 14)
                return ["status": "success", "value": ["ok": true]]
            case "home:recommendedToTrain":
                return ["status": "success", "value": [["id": "chest", "name": "Chest", "targetSets": 14, "currentSets": 4]]]
            default: return ["status": "success", "value": []]
            }
        }
        try await store.saveMuscleGoals([.init(categoryId: "chest", name: "Chest", description: "", targetSets: 14)])
        XCTAssertEqual(store.weeklyTargets.first?.targetSets, 14)
        XCTAssertTrue(paths.contains("home:recommendedToTrain"))
    }

    func testInvalidAndUnauthorizedTargetsDoNotLookSaved() async throws {
        let store = store()
        defer { store.deactivate() }
        var called = false
        GoalSettingsProtocol.handler = { _, _, _ in called = true; return ["status": "error", "errorMessage": "Unauthorized"] }
        do {
            try await store.saveMuscleGoals([.init(categoryId: "chest", name: "Chest", description: "", targetSets: 41)])
            XCTFail("Reject targets outside the editor range")
        } catch {}
        XCTAssertFalse(called)
        do {
            try await store.saveMuscleGoals([.init(categoryId: "chest", name: "Chest", description: "", targetSets: 10)])
            XCTFail("An unauthorized target update must fail")
        } catch { XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("sign in")) }
        XCTAssertTrue(store.weeklyTargets.isEmpty)
    }
}

private final class GoalSettingsProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((String, [String: Any], String?) throws -> [String: Any])?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "goal-settings.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            var body = request.httpBody ?? Data()
            if body.isEmpty, let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable { let count = stream.read(&buffer, maxLength: buffer.count); if count <= 0 { break }; body.append(contentsOf: buffer.prefix(count)) }
            }
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            guard let handler = Self.handler else { throw URLError(.cancelled) }
            let response = try handler(json["path"] as? String ?? "", json["args"] as? [String: Any] ?? [:], request.value(forHTTPHeaderField: "Authorization"))
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: response))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
