import XCTest
import UIKit
@testable import FastGym

@MainActor
final class WorkoutCoachSearchTests: XCTestCase {
    func testSetProposalRequiresMatchingExerciseAndValidMetrics() {
        let block = #":::sgym-ui exercise-list {"items":[{"id":"press","name":"Press","logSet":{"reps":8,"weightLb":125}}]} :::"#
        XCTAssertEqual(WorkoutCoachSearch.proposedSet(in: block, exerciseID: "press")?.weightLb, 125)
        XCTAssertNil(WorkoutCoachSearch.proposedSet(in: block, exerciseID: "row"))
        XCTAssertNil(WorkoutCoachSearch.proposedSet(in: block.replacingOccurrences(of: "125", with: "-1"), exerciseID: "press"))
        XCTAssertNil(WorkoutCoachSearch.proposedSet(in: block + "\n" + block, exerciseID: "press"))
    }

    func testQuestionsAndExerciseNamesKeepTheirReturnBehavior() {
        for question in ["Plan a back workout", "Based on my recent workouts, suggest one exercise to start with today.", "what should I finish my session with", "Should I do more chest?", "recommend a finisher", "як завершити тренування"] {
            XCTAssertTrue(WorkoutCoachSearch.isQuestion(question), question)
        }
        for name in ["bench", "chest", "Dumbbell Bench Press", "", "Hanging leg raises"] {
            XCTAssertFalse(WorkoutCoachSearch.isQuestion(name), name)
        }
    }

    func testRecommendationsResolveOnlyRealActiveExercisesAndDeduplicate() {
        let bench = CatalogExercise(id: "bench", name: "Bench Press", exerciseType: "barbell", categories: [], activations: [], isArchived: false)
        let archived = CatalogExercise(id: "old", name: "Old Press", exerciseType: "barbell", categories: [], activations: [], isArchived: true)
        let content = """
        Try two light sets.
        :::sgym-ui exercise-list
        {"items":[{"id":"bench","name":"Bench Press"},{"name":"bench press"},{"id":"invented","name":"Imaginary Lift"},{"id":"old","name":"Old Press"}]}
        :::
        """
        XCTAssertEqual(WorkoutCoachSearch.recommendations(content, catalog: [bench, archived]).map(\.id), ["bench"])
        XCTAssertTrue(WorkoutCoachSearch.recommendations("Do some imaginary lifts", catalog: [bench]).isEmpty)
        XCTAssertEqual(WorkoutCoachSearch.recommendations("Start with **Bench Press**. You last did it on Monday.", catalog: [bench]), [bench])
        XCTAssertTrue(WorkoutCoachSearch.recommendations("Skip Bench Press today.", catalog: [bench]).isEmpty)
        XCTAssertTrue(WorkoutCoachSearch.recommendations("Start with Bench Press Machine.", catalog: [bench]).isEmpty)
        XCTAssertTrue(WorkoutCoachSearch.recommendations("Start with Old Press.", catalog: [archived]).isEmpty)
    }

    func testBackWorkoutTableBecomesOrderedAddableExercises() {
        let names = ["Lat Pulldown (Wide Grip)", "T-bar Row", "Seated Row"]
        let catalog = names.map {
            CatalogExercise(id: $0, name: $0, exerciseType: "machine", categories: [], activations: [], isArchived: false)
        }
        let reply = """
        ### Back-muscle focus this week
        Your back is seven sets short of your target.

        | Exercise | Sets | Reps | Suggested load |
        | :--- | --- | --- | --- |
        | **Lat Pulldown (Wide Grip)** | 3 × | 8–12 | Warm up first |
        | T-bar Row | 3 × | 8–12 | Use a moderate load |
        | Seated Row | 3 × | 8–12 | Maintain control |

        Rest between sets.
        """
        XCTAssertEqual(WorkoutCoachSearch.recommendations(reply, catalog: Array(catalog.reversed())).map(\.name), names)
        XCTAssertEqual(WorkoutCoachSearch.tableDose(for: catalog[0], in: reply), "3 × 8–12")
        let prose = WorkoutCoachSearch.prose(reply, streaming: false, catalog: catalog)
        XCTAssertFalse(prose.contains("|"))
        XCTAssertTrue(prose.contains("Rest between sets."))
        XCTAssertTrue(WorkoutCoachSearch.prose(reply, streaming: false, catalog: []).contains("• T-bar Row"))
        XCTAssertFalse(WorkoutCoachSearch.prose(reply, streaming: true, catalog: catalog).contains("|"))
        XCTAssertEqual(WorkoutCoachSearch.recommendations("Your back is below its weekly target. Try T-bar rows: 2–3 sets of 8–12.", catalog: catalog).map(\.name), [names[1]])
        let bullets = "- **T-bar Row**: 2 sets of 8–12.\n- Seated Row: 2 × 10."
        XCTAssertEqual(WorkoutCoachSearch.recommendations(bullets, catalog: catalog).map(\.name), Array(names.dropFirst()))
        XCTAssertTrue(WorkoutCoachSearch.recommendations("- T-bar Row: Skip this today.", catalog: catalog).isEmpty)
    }

    func testFullWorkoutPreviewKeepsEveryExerciseAndItsTargets() throws {
        let reply = """
        :::sgym-ui workout-plan
        {"title":"Back workout","exercises":[
          {"exerciseName":"T-bar Row","sets":[{"reps":10,"weightLb":95},{"reps":8,"weightLb":105}]},
          {"exerciseName":"Seated Row","sets":[{"reps":10}]},
          {"exerciseName":"Lat Pulldown","sets":[{"reps":12}]},
          {"exerciseName":"Reverse plank","sets":[{"durationSeconds":30}]}
        ]}
        :::
        """
        let block = try XCTUnwrap(WorkoutCoachSearch.workoutPlan(in: reply))
        let state = CoachPlanState(block: block)
        let plan = state.workoutPlan(id: block.id, title: block.title, comments: block.comments, indices: state.pending)
        XCTAssertEqual(plan.exercises.map(\.exerciseName), ["T-bar Row", "Seated Row", "Lat Pulldown", "Reverse plank"])
        XCTAssertEqual(plan.exercises.first?.sets.compactMap(\.weightLb), [95, 105])
        XCTAssertEqual(plan.exercises.last?.sets.first?.durationSeconds, 30)
    }

    func testLiveContextDistinguishesUnperformedExercises() throws {
        let session = try JSONDecoder().decode(WorkoutSession.self, from: Data(#"{"_id":"session","startedAt":1000,"exercises":[{"_id":"e","exerciseId":"bench","exerciseName":"Bench Press","order":0,"sets":[]}]}"#.utf8))
        XCTAssertTrue(WorkoutCoachSearch.context(session).contains("Bench Press: no sets logged yet (unperformed)"))
        XCTAssertEqual(WorkoutCoachSearch.context(nil), "No workout is in progress.")
    }

    func testTypingDoesNotSendAndFollowUpCarriesConversation() async throws {
        let store = makeStore()
        defer { store.deactivate() }
        var questions: [String] = []
        var sentHistory: [[CoachChatMessage]] = []
        let panel = WorkoutCoachSearchView(store: store) { question, history, onText in
            questions.append(question)
            sentHistory.append(history)
            onText("Finish with two easy sets.")
            return ["Something easier"]
        }
        panel.update(query: "what should I finish with")
        XCTAssertTrue(questions.isEmpty)
        panel.submit()
        panel.submit() // A second tap while sending must not start another request.
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(questions.count, 1)
        XCTAssertTrue(sentHistory[0].isEmpty)
        XCTAssertGreaterThan(panel.height(for: 353), 80)
        panel.submit("Something easier")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(questions.count, 2)
        XCTAssertEqual(sentHistory[1].map(\.role), [.user, .assistant])
        var continued: [CoachChatMessage] = []
        panel.onContinue = { continued = $0 }
        let button = try XCTUnwrap(descendants(panel).compactMap { $0 as? UIButton }.first { $0.configuration?.title == AppLanguage.text("Ask a follow-up") })
        button.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(continued.count, 4)
        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(size: CGSize(width: 393, height: 650)).image { _ in
            panel.frame = CGRect(x: 20, y: 20, width: 353, height: panel.height(for: 353))
            panel.layoutIfNeeded()
            panel.drawHierarchy(in: panel.frame, afterScreenUpdates: true)
        })
        attachment.name = "Inline workout Coach answer"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testChangedQueryIgnoresLateResponseAndResetsConversation() async throws {
        let store = makeStore()
        defer { store.deactivate() }
        var finish: CheckedContinuation<Void, Never>?
        let panel = WorkoutCoachSearchView(store: store) { _, _, onText in
            await withCheckedContinuation { finish = $0 }
            onText("Stale answer")
            return []
        }
        panel.update(query: "What next?")
        panel.submit()
        try await Task.sleep(for: .milliseconds(30))
        panel.update(query: "bench")
        finish?.resume()
        try await Task.sleep(for: .milliseconds(30))
        let answer = try XCTUnwrap(descendants(panel).compactMap { $0 as? CoachMarkdownView }.first { $0.accessibilityIdentifier == "workoutSearch.answer" })
        XCTAssertTrue(answer.isHidden)
        XCTAssertFalse(descendants(answer).compactMap { $0 as? UITextView }.contains { $0.text.contains("Stale answer") })
    }

    func testQuestionReturnsInlineAnswerAndExerciseTapOpensWithoutDuplicating() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SearchPresentationProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://search-coach-presentation.invalid")!, configuration: config)
        let body = Data(#"{"sub":"coach-search-test","exp":4102444800}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        api.token = "header.\(body).signature"
        let store = GymStore(client: api, journalDirectory: directory, startsServices: false)
        defer { store.deactivate(); try? FileManager.default.removeItem(at: directory) }
        let catalog = [CatalogExercise(id: "leg-raise", name: "Hanging Leg Raises", exerciseType: "calisthenics", categories: ["Abs"], activations: [], isArchived: false)]
        let session = try JSONDecoder().decode(WorkoutSession.self, from: Data(#"{"_id":"session","startedAt":1000,"exercises":[]}"#.utf8))
        try WorkoutJournal(directory: directory).save(.init(session: session, catalog: catalog), account: try XCTUnwrap(store.workoutJournalAccountKey))
        try store.restoreWorkoutJournal()
        store.networkChanged(available: false)
        var requests = 0
        let controller = SessionViewController(store: store) { question, _, onText in
            requests += 1
            XCTAssertEqual(question, "What should I finish my session with?")
            onText("""
            Try two comfortable sets.

            :::sgym-ui exercise-list
            {"items":[{"id":"leg-raise","name":"Hanging Leg Raises","usageInfo":"2 sets × 8–12 reps"}]}
            :::

            """ + String(repeating: "\n\nRest between sets, and keep each repetition controlled.", count: 18))
            return ["Something easier", "Another option"]
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UINavigationController(rootViewController: controller)
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        try await Task.sleep(for: .milliseconds(400))
        let search = try XCTUnwrap(controller.navigationItem.searchController)
        search.isActive = true
        search.searchBar.text = "What should I finish my session with?"
        controller.updateSearchResults(for: search)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(requests, 0, "Typing a question must not send it")
        controller.searchBarSearchButtonClicked(search.searchBar)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(requests, 1)
        XCTAssertTrue(store.session?.exercises.isEmpty == true, "The answer must not add exercises")
        let panel = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? WorkoutCoachSearchView }.first)
        XCTAssertFalse(panel.isHidden)
        XCTAssertGreaterThan(panel.bounds.height, 150)
        let table = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? UITableView }.first)
        table.layoutIfNeeded()
        XCTAssertTrue(table.isScrollEnabled)
        let bottom = table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom
        XCTAssertGreaterThan(bottom, 0, "Long Coach replies must extend the workout's scroll range")
        table.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
        XCTAssertEqual(table.contentOffset.y, bottom, accuracy: 1)
        table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: false)
        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        attachment.name = "Workout search with inline Coach answer"
        attachment.lifetime = .keepAlways
        add(attachment)
        let exercise = try XCTUnwrap(descendants(panel).compactMap { $0 as? UIButton }.first { $0.configuration?.title?.contains("Hanging Leg Raises") == true })
        XCTAssertEqual(exercise.configuration?.subtitle, "2 sets × 8–12 reps")
        exercise.sendActions(for: .primaryActionTriggered)
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(store.session?.exercises.count, 1)
        XCTAssertEqual(exercise.configuration?.subtitle, "2 sets × 8–12 reps")
        XCTAssertTrue(search.isActive)
        exercise.sendActions(for: .primaryActionTriggered)
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(store.session?.exercises.count, 1)
        XCTAssertTrue((controller.presentedViewController as? UINavigationController)?.topViewController is ExercisePagerViewController)
        controller.dismiss(animated: false)
    }

    private func makeStore() -> GymStore {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SearchPresentationProtocol.self]
        return GymStore(client: ConvexClient(deployment: URL(string: "https://coach-search.invalid")!, configuration: configuration), startsServices: false)
    }
    private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }
}
