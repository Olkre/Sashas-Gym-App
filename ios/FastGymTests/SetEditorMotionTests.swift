import XCTest
import UIKit
@testable import FastGym

@MainActor
final class SetEditorMotionTests: XCTestCase {
    private var window: UIWindow!
    private var previousWindow: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        previousWindow?.makeKeyAndVisible()
        window = nil
        super.tearDown()
    }

    private func mount(_ controller: UIViewController) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        previousWindow = scene.windows.first(where: \.isKeyWindow)
        window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
    }

    private func descendants<T: UIView>(_ root: UIView, of type: T.Type) -> [T] {
        root.subviews.flatMap { child in
            (child as? T).map { [$0] } ?? []
        } + root.subviews.flatMap { descendants($0, of: type) }
    }

    func testOpeningPlateEditorLeavesSetUntouched() async throws {
        let controller = UIViewController()
        let composer = RulerSetComposer()
        composer.exerciseType = "barbell"
        controller.view.backgroundColor = .systemBackground
        controller.view.addSubview(composer)
        composer.frame = CGRect(x: 20, y: 70, width: 350, height: 252)
        try mount(controller)
        composer.set(weight: 185, reps: 6, notify: false)
        composer.onChange = { XCTFail("Preview must not log a set") }
        let button = try XCTUnwrap(descendants(composer, of: UIButton.self).first {
            $0.accessibilityIdentifier == "set.weight.plates"
        })
        button.sendActions(for: .touchUpInside)
        let sheet = try XCTUnwrap(controller.presentedViewController)
        if let transition = sheet.transitionCoordinator {
            let finished = expectation(description: "Plate editor presented")
            transition.animate(alongsideTransition: nil) { _ in finished.fulfill() }
            await fulfillment(of: [finished], timeout: 5)
        }
        sheet.dismiss(animated: false)
        XCTAssertEqual(composer.weight, 185)
        XCTAssertEqual(composer.reps, 6)
    }

    func testRestoringMountedRulersPositionsThemBeforeTheyAppear() throws {
        let controller = UIViewController()
        let composer = RulerSetComposer()
        controller.view.addSubview(composer)
        composer.frame = CGRect(x: 20, y: 120, width: 350, height: 252)
        try mount(controller)
        composer.layoutIfNeeded()
        composer.set(weight: 0, reps: 8, notify: false)
        let weight = try XCTUnwrap(descendants(composer, of: FitnessValueRulerView.self).first {
            $0.accessibilityLabel == "Weight in pounds"
        })
        let scroll = try XCTUnwrap(descendants(weight, of: UIScrollView.self).first)
        XCTAssertEqual(scroll.contentOffset.x, 0, accuracy: 0.5,
                       "Restoring a set must not visibly scroll from the ruler's default weight")
        composer.set(weight: 100, reps: 8, animated: true, notify: false)
        composer.set(weight: 100, reps: 8, notify: false)
        XCTAssertEqual(scroll.contentOffset.x, 1000, accuracy: 0.5,
                       "Restoring the current target must also finish an interrupted ruler animation")
    }

    private func fixture(_ id: String, order: Int) throws -> SessionSet {
        let data = try JSONSerialization.data(withJSONObject: [
            "_id": id, "order": order,
            "metrics": ["kind": "strength", "reps": 8, "weightLb": 0],
        ])
        return try JSONDecoder().decode(SessionSet.self, from: data)
    }

    private func editor() throws -> ExerciseLogViewController {
        let controller = ExerciseLogViewController(store: GymStore(), exerciseId: "fixture",
            sessionExerciseId: "fixture", name: "Motion fixture", exerciseType: "machine")
        try mount(controller)
        return controller
    }

    func testAddingExpandedSetKeepsExistingRowAnchored() throws {
        let controller = try editor()
        let first = try fixture("first", order: 0)
        controller.syncRows([first], opensNewRow: true)
        controller.view.layoutIfNeeded()
        let row = try XCTUnwrap(descendants(controller.view, of: SetRowView.self).first)
        let originalY = row.convert(row.bounds, to: controller.view).minY
        controller.syncRows([first, try fixture("second", order: 1)], opensNewRow: true)
        controller.view.layoutIfNeeded()
        XCTAssertEqual(row.convert(row.bounds, to: controller.view).minY, originalY, accuracy: 0.5)
        XCTAssertFalse(row.isExpanded)
        let added = try XCTUnwrap(descendants(controller.view, of: SetRowView.self).first { $0.setId == "second" })
        XCTAssertTrue(added.isExpanded)
        XCTAssertTrue(added.clipsToBounds, "Collapsing editor content must not overlap following rows")
        let scroll = try XCTUnwrap(descendants(controller.view, of: UIScrollView.self).first)
        XCTAssertGreaterThanOrEqual(scroll.contentOffset.y, -scroll.adjustedContentInset.top)
    }

    func testCopiedSetLandsWithTheLiveRowArtworkAndFrame() async throws {
        let controller = try editor()
        let first = try fixture("first", order: 0)
        controller.syncRows([first])
        controller.view.layoutIfNeeded()
        let addSet = try XCTUnwrap(descendants(controller.view, of: UIControl.self).first { $0.accessibilityLabel == "Add set" })
        let originalButtonY = addSet.layer.position.y
        controller.syncRows([first, try fixture("copied", order: 1)])
        let row = try XCTUnwrap(descendants(controller.view, of: SetRowView.self).first { $0.setId == "copied" })
        let scroll = try XCTUnwrap(descendants(controller.view, of: UIScrollView.self).first)
        let chip = CopyChipView(set: row.set, kind: row.set.kind)
        chip.center = CGPoint(x: 230, y: 540)
        window.addSubview(chip)

        controller.morphCopyChip(chip, into: row)

        let flight = try XCTUnwrap(scroll.subviews.compactMap { $0 as? UIImageView }.first { $0.image != nil })
        let artwork = try XCTUnwrap(flight.image)
        XCTAssertEqual(row.alpha, 0)
        let destination = row.convert(row.bounds, to: scroll)
        XCTAssertEqual(flight.frame.minX, destination.minX, accuracy: 0.001)
        XCTAssertEqual(flight.frame.minY, destination.minY, accuracy: 0.001)
        XCTAssertEqual(flight.frame.width, destination.width, accuracy: 0.001)
        XCTAssertEqual(flight.frame.height, destination.height, accuracy: 0.001)

        let finalButtonY = addSet.layer.position.y
        XCTAssertGreaterThan(finalButtonY, originalButtonY)
        try await Task.sleep(for: .milliseconds(100))
        let movingButton = try XCTUnwrap(addSet.layer.presentation())
        XCTAssertGreaterThan(movingButton.position.y, originalButtonY)
        XCTAssertLessThan(movingButton.position.y, finalButtonY, "Add set should glide through intermediate positions")

        let landed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "alpha == 1"), object: row)
        await fulfillment(of: [landed], timeout: 3)
        XCTAssertNil(flight.superview)
        XCTAssertNil(chip.superview)
        XCTAssertEqual(row.alpha, 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = artwork.scale
        let liveRow = UIGraphicsImageRenderer(bounds: row.bounds, format: format).image { context in
            row.layer.render(in: context.cgContext)
        }
        XCTAssertEqual(artwork.pngData(), liveRow.pngData(), "The last frame of the flight should match the live row")
    }

    func testLastRemovalDoesNotInsertLabelOrReflowAgainAfterStoreUpdate() async throws {
        let controller = try editor()
        let first = try fixture("first", order: 0)
        controller.syncRows([first], opensNewRow: true)
        controller.view.layoutIfNeeded()
        let completed = expectation(description: "Removal finished")
        let overlays = window.subviews.count
        controller.animateRemoval("first") { completed.fulfill() }
        // A store refresh arriving during the animation must not tear out the row.
        controller.syncRows([])
        XCTAssertEqual(descendants(controller.view, of: SetRowView.self).count, 1)
        // The removal dissolves the row in a particle overlay on the window, so one extra view is expected here.
        XCTAssertLessThanOrEqual(window.subviews.count, overlays + 1, "Only the outgoing particle snapshot may be added")
        await fulfillment(of: [completed], timeout: 2)
        // The overlay removes itself after the dissolve (0.48 s plus a 0.1 s safety timer).
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(window.subviews.count, overlays, "The particle snapshot must be removed when the dissolve ends")
        controller.view.layoutIfNeeded()
        let button = try XCTUnwrap(descendants(controller.view, of: UIControl.self).first {
            $0.accessibilityLabel == "Add set"
        })
        let finalY = button.convert(button.bounds, to: controller.view).minY
        controller.syncRows([])
        controller.view.layoutIfNeeded()
        XCTAssertEqual(button.convert(button.bounds, to: controller.view).minY, finalY, accuracy: 0.5)
        XCTAssertFalse(descendants(controller.view, of: UILabel.self).contains { $0.text == "No sets logged yet." })
        XCTAssertTrue(descendants(controller.view, of: SetRowView.self).isEmpty)
        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: controller.view.bounds).image { _ in
            controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
        })
        attachment.name = "Empty strength editor after last removal"
        attachment.lifetime = .keepAlways
        add(attachment)
    }


    func testCollapseKeepsFollowingButtonOutsideVisibleRowAndCanBeInterrupted() async throws {
        let controller = try editor()
        controller.syncRows([try fixture("first", order: 0)], opensNewRow: true)
        controller.view.layoutIfNeeded()
        let row = try XCTUnwrap(descendants(controller.view, of: SetRowView.self).first)
        let button = try XCTUnwrap(descendants(controller.view, of: UIControl.self).first {
            $0.accessibilityLabel == "Add set"
        })
        row.onExpansionRequested?(false)
        try await Task.sleep(for: .milliseconds(100))
        if let rowLayer = row.layer.presentation(), let buttonLayer = button.layer.presentation(),
           let root = controller.view.layer.presentation() {
            let visibleRow = rowLayer.convert(rowLayer.bounds, to: root)
            let visibleButton = buttonLayer.convert(buttonLayer.bounds, to: root)
            XCTAssertLessThanOrEqual(visibleRow.maxY, visibleButton.minY + 1,
                                    "Add set must not pass through the collapsing editor")
        } else {
            XCTFail("The collapse should have an active presentation animation")
        }
        row.onExpansionRequested?(true)
        try await Task.sleep(for: .milliseconds(80))
        row.onExpansionRequested?(false)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertFalse(row.isExpanded)
        XCTAssertEqual(row.bounds.height, 64, accuracy: 1)
        XCTAssertLessThanOrEqual(row.convert(row.bounds, to: controller.view).maxY,
                                 button.convert(button.bounds, to: controller.view).minY)
    }

}
