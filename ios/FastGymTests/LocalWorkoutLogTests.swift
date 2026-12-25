import Foundation
import UIKit
import XCTest
@testable import FastGym

final class LocalWorkoutLogTests: XCTestCase {
    @MainActor
    func testDraftAndCompletedWorkoutReopenFromDeviceStorage() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }

        let first = LocalWorkoutLog(directory: directory)
        try first.start()
        try first.setUnit(.kilograms)
        try first.logSet(exercise: "  Squat  ", reps: 8, weight: 80)
        let firstDraft = try XCTUnwrap(first.state?.active)
        try first.cancelEmptyWorkout()
        XCTAssertEqual(first.state?.active, firstDraft)

        let second = LocalWorkoutLog(directory: directory)
        XCTAssertEqual(second.state?.active, firstDraft)
        XCTAssertEqual(second.state?.unit, .kilograms)
        let set = try XCTUnwrap(second.state?.active?.sets.first)
        XCTAssertEqual(set.exercise, "Squat")
        XCTAssertEqual(set.weightLb, WeightUnit.kilograms.pounds(fromDisplayed: 80))
        try second.finish()

        let third = LocalWorkoutLog(directory: directory)
        XCTAssertNil(third.state?.active)
        XCTAssertEqual(third.state?.history.first?.sets, [set])
        XCTAssertNotNil(third.state?.history.first?.endedAt)
    }

    @MainActor
    func testInvalidSetCannotChangeTheDraft() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = LocalWorkoutLog(directory: directory)
        try log.start()
        let initial = log.state
        XCTAssertThrowsError(try log.logSet(exercise: "Squat", reps: 0, weight: 80))
        XCTAssertThrowsError(try log.logSet(exercise: "Squat", reps: 8, weight: .infinity))
        XCTAssertThrowsError(try log.logSet(exercise: " ", reps: 8, weight: 80))
        XCTAssertEqual(log.state, initial)
        XCTAssertEqual(LocalWorkoutLog(directory: directory).state, initial)
    }

    @MainActor
    func testExportIncludesOnlyCompletedWorkoutsInSGymFormats() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = LocalWorkoutLog(directory: directory)
        XCTAssertTrue(log.completedExportSessions().isEmpty)
        try log.setUnit(.kilograms)
        try log.start()
        try log.logSet(exercise: "Squat, paused", reps: 8, weight: 80)
        try log.logSet(exercise: "Row", reps: 10, weight: 40)
        try log.logSet(exercise: "Squat, paused", reps: 5, weight: 85)
        try log.finish()
        try log.start()
        try log.logSet(exercise: "Unfinished exercise", reps: 4, weight: 20)

        let reloaded = LocalWorkoutLog(directory: directory)
        let sessions = reloaded.completedExportSessions()
        XCTAssertEqual(sessions.count, 1)
        let session = try XCTUnwrap(sessions.first)
        XCTAssertNotNil(session.endedAt)
        XCTAssertEqual(session.exercises?.map(\.exerciseName), ["Squat, paused", "Row"])
        XCTAssertEqual(session.exercises?.first?.sets?.compactMap { $0.metrics?.reps }, [8, 5])
        XCTAssertEqual(session.exercises?.first?.sets?.first?.metrics?.weightLb,
                       WeightUnit.kilograms.pounds(fromDisplayed: 80))

        let csv = WorkoutDataExport.csv(sessions)
        XCTAssertTrue(csv.hasPrefix(WorkoutDataExport.csvHeader.joined(separator: ",")))
        XCTAssertTrue(csv.contains("\"Squat, paused\",,1,8,176.4,80,"))
        XCTAssertFalse(csv.contains("Unfinished exercise"))
        let json = try WorkoutDataExport.json(sessions)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        XCTAssertEqual(payload["weightUnit"] as? String, "lb")
        let workouts = try XCTUnwrap(payload["workouts"] as? [[String: Any]])
        XCTAssertEqual(workouts.map { $0["id"] as? String }, [session._id])
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("Unfinished exercise"))
    }

    @MainActor
    func testWelcomeOpensAndRestoresLocalWorkoutWithoutSigningIn() throws {
        let original = LocalWorkoutViewController.opensOnLaunch
        defer { LocalWorkoutViewController.opensOnLaunch = original }
        LocalWorkoutViewController.opensOnLaunch = false

        let navigation = AuthViewController.makeRoot()
        let welcome = try XCTUnwrap(navigation.topViewController)
        func localButton(in view: UIView) -> UIButton? {
            if let button = view as? UIButton, button.accessibilityIdentifier == "auth.localWorkout" { return button }
            return view.subviews.lazy.compactMap(localButton(in:)).first
        }
        try XCTUnwrap(localButton(in: welcome.view)).sendActions(for: .touchUpInside)
        XCTAssertTrue(navigation.topViewController is LocalWorkoutViewController)
        XCTAssertTrue(LocalWorkoutViewController.opensOnLaunch)

        let relaunched = AuthViewController.makeRoot(restoreLocalWorkout: true)
        XCTAssertTrue(relaunched.topViewController is LocalWorkoutViewController)
        relaunched.popViewController(animated: false)
        XCTAssertFalse(LocalWorkoutViewController.opensOnLaunch)
    }
}
