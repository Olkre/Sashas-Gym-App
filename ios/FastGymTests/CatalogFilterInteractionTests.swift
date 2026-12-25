import XCTest
import UIKit
@testable import FastGym

@MainActor
final class CatalogFilterInteractionTests: XCTestCase {
    func testTitleSelectsMuscleTabAndClearPreservesSearchAndRestoresOtherMatches() async throws {
        let oldMode = UserDefaults.standard.object(forKey: "FastGym.filterMode")
        UserDefaults.standard.set("types", forKey: "FastGym.filterMode")
        defer {
            if let oldMode { UserDefaults.standard.set(oldMode, forKey: "FastGym.filterMode") }
            else { UserDefaults.standard.removeObject(forKey: "FastGym.filterMode") }
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SearchPresentationProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://search-presentation.invalid")!, configuration: configuration)
        let body = Data(#"{"sub":"filter-test","exp":4102444800}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        client.token = "header.\(body).signature"
        let store = GymStore(client: client, journalDirectory: directory, startsServices: false)
        defer { store.deactivate(); try? FileManager.default.removeItem(at: directory) }
        let catalog = [
            CatalogExercise(id: "bench", name: "Bench Press", exerciseType: "barbell", categories: ["Chest"], activations: [], isArchived: false),
            CatalogExercise(id: "shoulder", name: "Shoulder Press", exerciseType: "dumbbell", categories: ["Shoulders"], activations: [], isArchived: false),
            CatalogExercise(id: "curl", name: "Curl", exerciseType: "dumbbell", categories: ["Biceps"], activations: [], isArchived: false),
        ]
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
        controller.view.layoutIfNeeded()
        let table = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? UITableView }.first)
        XCTAssertEqual(table.numberOfSections, 4)
        let headers = (1..<table.numberOfSections).compactMap { controller.tableView(table, viewForHeaderInSection: $0) }
        let title = try XCTUnwrap(headers.flatMap(descendants).compactMap { $0 as? UIControl }.first { $0.accessibilityLabel == "Filter by Chest" })
        title.sendActions(for: .touchUpInside)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "FastGym.filterMode"), "muscles")
        XCTAssertEqual(table.numberOfSections, 2, "Tapping Chest should narrow browsing to Chest")
        let selected = try XCTUnwrap(controller.tableView(table, viewForHeaderInSection: 1))
        let clear = try XCTUnwrap(descendants(selected).compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "Clear Chest filter" })
        XCTAssertFalse(clear.isHidden)
        XCTAssertEqual(clear.configuration?.title, "Clear filter")
        selected.layoutIfNeeded()
        let heading = try XCTUnwrap(descendants(selected).compactMap { $0 as? UILabel }.first { $0.text == "Chest" })
        XCTAssertEqual(heading.center.y, clear.center.y, accuracy: 0.5)
        XCTAssertEqual(clear.bounds.height, 32)
        XCTAssertNil(clear.configuration?.image)
        XCTAssertTrue(clear.point(inside: CGPoint(x: clear.bounds.midX, y: -5), with: nil), "The compact pill should retain a comfortable tap target")
        XCTAssertLessThanOrEqual(heading.frame.maxX + 8, clear.frame.minX)
        let headingControl = try XCTUnwrap(descendants(selected).compactMap { $0 as? UIControl }.first { $0.accessibilityLabel == "Filter by Chest" })
        headingControl.sendActions(for: .touchDown)
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertLessThan(heading.alpha, 1, "A title press should visibly acknowledge the touch")
        if !UIAccessibility.isReduceMotionEnabled { XCTAssertLessThan(heading.transform.a, 1) }
        headingControl.sendActions(for: .touchCancel)
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertEqual(heading.alpha, 1, accuracy: 0.01)
        XCTAssertTrue(heading.transform.isIdentity)
        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        attachment.name = "Selected category with glass Clear filter"
        attachment.lifetime = .keepAlways
        add(attachment)
        let search = try XCTUnwrap(controller.navigationItem.searchController)
        search.searchBar.text = "press"
        controller.updateSearchResults(for: search)
        XCTAssertEqual(table.numberOfSections, 3, "Search must keep the matching Shoulders section too")
        let first = try XCTUnwrap(controller.tableView(table, viewForHeaderInSection: 1))
        XCTAssertTrue(descendants(first).compactMap { $0 as? UILabel }.contains { $0.text == "Chest" })
        clear.sendActions(for: .touchUpInside)
        XCTAssertEqual(search.searchBar.text, "press")
        XCTAssertEqual(table.numberOfSections, 3)
        let cleared = try XCTUnwrap(controller.tableView(table, viewForHeaderInSection: 1))
        XCTAssertTrue(descendants(cleared).compactMap { $0 as? UIButton }.allSatisfy(\.isHidden))
        search.searchBar.text = ""
        controller.updateSearchResults(for: search)
        XCTAssertEqual(table.numberOfSections, 4, "Clearing the filter must restore all categories")
    }

    private func descendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}
