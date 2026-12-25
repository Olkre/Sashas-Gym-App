import XCTest
import UIKit
@testable import FastGym

final class FastGymLinkTests: XCTestCase {
    func testUniversalLinkParsing() {
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi")!), .home)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/")!), .home)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/app")!), .home)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/app/dashboard")!), .dashboard)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/dashboard")!), .dashboard)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/workout")!), .workout)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/coach")!), .coach)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/chat")!), .coach)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/exercises")!), .exercises)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/app/exercises")!), .exercises)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/exercises/bench-press")!), .exercise(nameOrId: "bench-press"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/app/exercises/exercise123")!), .exercise(nameOrId: "exercise123"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/sessions/session123")!), .session(id: "session123"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/app/sessions/session123")!), .session(id: "session123"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/planned-workouts/plan456")!), .plannedWorkout(id: "plan456"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/app/planned-workouts/plan456")!), .plannedWorkout(id: "plan456"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/user/athlete789")!), .user(id: "athlete789"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/policies")!), .policies)
        XCTAssertEqual(FastGymLink.parse(URL(string: "https://sgym.fyi/privacy")!), .policies)

        // Ignore other hosts or schemes
        XCTAssertNil(FastGymLink.parse(URL(string: "https://google.com/sessions/123")!))
        XCTAssertNil(FastGymLink.parse(URL(string: "http://sgym.fyi/exercises")!))
    }

    func testCustomSchemeParsing() {
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://workout")!), .workout)
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://coach")!), .coach)
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://home")!), .home)
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://exercises")!), .exercises)
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://exercises/deadlift")!), .exercise(nameOrId: "deadlift"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://sessions/sess-999")!), .session(id: "sess-999"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://session/sess-999")!), .session(id: "sess-999"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://plans/plan-abc")!), .plannedWorkout(id: "plan-abc"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://user/user-123")!), .user(id: "user-123"))
        XCTAssertEqual(FastGymLink.parse(URL(string: "fastgym://policies")!), .policies)

        // Alternate scheme: sgymapp
        XCTAssertEqual(FastGymLink.parse(URL(string: "sgymapp://workout")!), .workout)
        XCTAssertEqual(FastGymLink.parse(URL(string: "sgymapp://coach")!), .coach)

        // Unsupported scheme
        XCTAssertNil(FastGymLink.parse(URL(string: "otherapp://workout")!))
    }

    @MainActor
    func testFastGymLinkCenter() {
        let center = FastGymLinkCenter.shared
        center.receive(URL(string: "fastgym://policies")!)
        XCTAssertEqual(center.pending, .policies)

        let taken = center.takePending()
        XCTAssertEqual(taken, .policies)
        XCTAssertNil(center.pending)

        center.receive(URL(string: "https://sgym.fyi/exercises/squat")!)
        XCTAssertEqual(center.pending, .exercise(nameOrId: "squat"))
        center.clear(.home)
        XCTAssertEqual(center.pending, .exercise(nameOrId: "squat"), "Clearing a different destination must be a no-op")
        center.clear(.exercise(nameOrId: "squat"))
        XCTAssertNil(center.pending)
    }

    @MainActor
    func testWorkoutLinkKeepsTheOpenExercise() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SearchPresentationProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://workout-link-tests.invalid")!, configuration: configuration)
        let claims = Data(#"{"sub":"workout-link-test","exp":4102444800}"#.utf8).base64EncodedString()
        client.token = "header.\(claims).signature"
        let store = GymStore(client: client, journalDirectory: directory, startsServices: false)
        defer { store.deactivate(); try? FileManager.default.removeItem(at: directory) }
        let workout = #"{"_id":"workout","startedAt":1000,"status":"active","exercises":[{"_id":"entry","exerciseId":"bench","exerciseName":"Bench press","exerciseType":"barbell","order":0,"sets":[]}]}"#
        let session = try JSONDecoder().decode(WorkoutSession.self, from: Data(workout.utf8))
        let account = try XCTUnwrap(store.workoutJournalAccountKey)
        try WorkoutJournal(directory: directory).save(.init(session: session), account: account)
        try store.restoreWorkoutJournal()
        store.networkChanged(available: false)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previousWindow = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; previousWindow?.makeKeyAndVisible() }
        let link = try XCTUnwrap(FastGymLink.parse(URL(string: "fastgym://workout")!))
        let screens: [LastPlace.Screen] = [.workout, .workoutExercise(sessionExerciseId: "entry", exerciseId: "bench")]

        for style in ExercisePresentationStyle.allCases {
            let tabs = MainTabBarController(store: store)
            window.rootViewController = tabs
            window.makeKeyAndVisible()
            try await Task.sleep(for: .milliseconds(100))
            tabs.handleLink(link)
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(tabs.currentPlace().screens, [.workout])

            let pager = ExercisePagerViewController(store: store, sessionExerciseId: "entry")
            style.present(pager, from: tabs.home.workout, animated: false)
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(tabs.currentPlace().screens, screens, "\(style) must open the exercise before the link arrives")

            tabs.handleLink(link)
            try await Task.sleep(for: .milliseconds(400))

            XCTAssertEqual(tabs.currentPlace().screens, screens, "\(style) must keep the exercise when the workout link arrives")
            tabs.dismiss(animated: false)
        }
    }

    @MainActor
    func testPoliciesViewControllerPresentation() {
        let policies = PoliciesViewController()
        policies.loadViewIfNeeded()
        XCTAssertEqual(policies.title, "Data & Privacy")
        XCTAssertNotNil(policies.view)
    }
}
