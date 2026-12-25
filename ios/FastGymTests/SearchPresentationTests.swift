import XCTest
import UIKit
@testable import FastGym

@MainActor
final class SearchPresentationTests: XCTestCase {
    func testAddingFromActiveSearchOpensExerciseCardAndDoesNotDuplicateIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SearchPresentationProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://search-presentation.invalid")!, configuration: config)
        let body = Data(#"{"sub":"search-test","exp":4102444800}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        api.token = "header.\(body).signature"
        let store = GymStore(client: api, journalDirectory: directory, startsServices: false)
        defer { store.deactivate(); try? FileManager.default.removeItem(at: directory) }
        let catalog = [CatalogExercise(id: "bench", name: "Bench press", exerciseType: "barbell", categories: [], activations: [], isArchived: false)]
        let session = try JSONDecoder().decode(WorkoutSession.self, from: Data(#"{"_id":"session","startedAt":1000,"exercises":[]}"#.utf8))
        try WorkoutJournal(directory: directory).save(.init(session: session, catalog: catalog), account: try XCTUnwrap(store.workoutJournalAccountKey))
        try store.restoreWorkoutJournal()
        store.networkChanged(available: false)
        let controller = SessionViewController(store: store)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UINavigationController(rootViewController: controller)
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        try await Task.sleep(for: .milliseconds(400))
        let search = try XCTUnwrap(controller.navigationItem.searchController)
        let selected = try XCTUnwrap(store.catalog.first { !$0.isArchived })
        search.isActive = true
        search.searchBar.text = selected.name
        controller.updateSearchResults(for: search)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(controller.presentedViewController === search, "Exercise selection must run while search owns presentation")
        let table = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? UITableView }.first)
        let cell = controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: 1))
        if let row = cell as? ExerciseCardRowCell { row.onTap?(selected) }
        else if let grid = cell as? ExerciseCardGridCell { grid.onTap?(selected) }
        else { XCTFail("Expected a tappable search result") }
        try await Task.sleep(for: .milliseconds(1000))
        let sheet = controller.presentedViewController as? UINavigationController
        XCTAssertTrue(sheet?.topViewController is ExercisePagerViewController, "Adding from search must open the added exercise's card")
        XCTAssertEqual(store.session?.exercises.count, 1)
        XCTAssertFalse(search.isActive)
        XCTAssertTrue((search.searchBar.text ?? "").isEmpty)
        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        attachment.name = "Exercise card opened from search"
        attachment.lifetime = .keepAlways
        add(attachment)
        sheet?.dismiss(animated: false)
        try await Task.sleep(for: .milliseconds(100))
        search.isActive = true
        search.searchBar.text = selected.name
        controller.updateSearchResults(for: search)
        try await Task.sleep(for: .milliseconds(400))
        let existing = controller.tableView(table, cellForRowAt: IndexPath(row: 0, section: 1))
        if let row = existing as? ExerciseCardRowCell { row.onTap?(selected) }
        else if let grid = existing as? ExerciseCardGridCell { grid.onTap?(selected) }
        else { XCTFail("Expected the already-added search result") }
        try await Task.sleep(for: .milliseconds(1000))
        XCTAssertTrue((controller.presentedViewController as? UINavigationController)?.topViewController is ExercisePagerViewController)
        XCTAssertEqual(store.session?.exercises.count, 1, "Selecting an added search result must reopen the card without duplicating it")
        controller.dismiss(animated: false)
    }

    private func descendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}

final class SearchPresentationProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}
