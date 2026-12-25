import XCTest
import UIKit
@testable import FastGym

@MainActor
final class RemovalEffectsTests: XCTestCase {
    func testSetRowSnapshotDissolvesAndGlassUndoRemainsInteractive() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        controller.view.backgroundColor = .systemGroupedBackground
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            previous?.makeKeyAndVisible()
        }

        let data = try JSONSerialization.data(withJSONObject: [
            "_id": "preview", "exerciseId": "curl", "exerciseName": "Preacher Curl",
            "exerciseType": "machine", "order": 0, "sets": [],
        ])
        let exercise = try JSONDecoder().decode(SessionExercise.self, from: data)
        // Removed rows dissolve while the independent Undo control remains usable.
        let row = SetRowView(setId: "set-1", set: HistorySet(kind: "strength", reps: 8, weight: 135), number: 1)
        row.frame = CGRect(x: 20, y: 220, width: window.bounds.width - 40, height: 64)
        controller.view.addSubview(row)
        controller.view.layoutIfNeeded()
        row.layoutIfNeeded()
        let snapshot = try XCTUnwrap(row.dissolveSnapshot())
        XCTAssertGreaterThan(snapshot.image.size.width, 0)
        XCTAssertEqual(snapshot.frame.width, row.bounds.width, accuracy: 1)

        let toast = UndoToast()
        toast.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(toast)
        NSLayoutConstraint.activate([
            toast.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 20),
            toast.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor, constant: -20),
            toast.bottomAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.bottomAnchor, constant: -90),
        ])
        toast.show(name: exercise.name)
        var undone = false
        toast.onUndo = { undone = true }
        controller.view.layoutIfNeeded()
        XCTAssertFalse(toast.hasAmbiguousLayout)
        XCTAssertEqual(toast.bounds.height, 52, accuracy: 1)

        let initialSubviews = window.subviews.count
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "Reduce Motion intentionally uses the row fade")
        XCTAssertTrue(ParticleDissolve.run(view: row))
        row.isHidden = true
        XCTAssertEqual(window.subviews.count, initialSubviews + 1)
        let particles = try XCTUnwrap(window.subviews.last as? DissolveView)
        let button = try XCTUnwrap(toast.accessibilityElements?.last as? UIButton)
        XCTAssertEqual(button.accessibilityLabel, "Undo removing Preacher Curl")
        button.sendActions(for: .touchUpInside)
        XCTAssertTrue(undone)

        try await Task.sleep(for: .milliseconds(200))
        XCTAssertGreaterThan(particles.renderedFrames, 1, "The particle render loop must actually advance")
        XCTAssertEqual(window.subviews.count, initialSubviews + 1, "Particles should still be visible during their animation")
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "Particle removal and glass Undo"
        attachment.lifetime = .keepAlways
        add(attachment)
        try image.pngData()?.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("fastgym-removal-preview.png"))
        try await Task.sleep(for: .milliseconds(1300))
        XCTAssertEqual(window.subviews.count, initialSubviews, "Particle layers must be cleaned up after the effect")
        row.isHidden = false
        XCTAssertTrue(ParticleDissolve.run(view: row))
        ParticleDissolve.cancel(in: window)
        XCTAssertEqual(window.subviews.count, initialSubviews, "Undo must remove particles immediately")
    }
}
