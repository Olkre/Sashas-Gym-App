import CoreGraphics
import UIKit
import XCTest
@testable import FastGym

/// Form check key frames, what Ask Coach is given, which recordings are kept,
/// and which saved checks an exercise page lists.
@MainActor
final class LiftFormKeyFramesTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("LiftFormKeyFramesTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func frames(count: Int = 160) -> [PoseFrame] {
        (0..<count).map { index in
            let dip = 0.1 * sin(Double(index) / 6)
            return PoseFrame(time: Double(index) / 20, aspect: 9.0 / 16, joints: [
                .leftShoulder: CGPoint(x: 0.5, y: 0.30 + dip),
                .leftHip: CGPoint(x: 0.48, y: 0.55 + dip),
                .leftKnee: CGPoint(x: 0.55, y: 0.72),
                .leftAnkle: CGPoint(x: 0.5, y: 0.9),
            ])
        }
    }

    private func summary(reps count: Int = 5, cautionOnRep: Int? = 3) -> LiftFormSummary {
        let reps = (1...count).map { number in
            LiftRep(
                number: number, startTime: Double(number), bottomTime: Double(number) + 0.5, lockoutTime: Double(number) + 0.95,
                bottomAngle: 70, depth: 0.1,
                feedback: [
                    FormFeedback(check: .depth, level: .good, value: 0.1),
                    FormFeedback(check: .torsoLean, level: number == cautionOnRep ? .caution : .good, value: number == cautionOnRep ? 61 : 40),
                ]
            )
        }
        return LiftFormSummary(lift: .squat, view: .side, reps: reps)
    }

    // MARK: - Coach picks

    func testCoachGetsEveryBottomThenLockoutsInTimeOrder() {
        let panels = FormReviewPanel.choose(lift: .squat, reps: summary().reps, frames: frames())
        let picks = LiftFormKeyFrames.coachPicks(panels)
        XCTAssertEqual(picks.count, 6)
        XCTAssertEqual(picks.filter { $0.phase == .bottom }.map(\.rep), [1, 3, 5], "the bottom of each rep on the sheet")
        XCTAssertEqual(picks.filter { $0.phase == .lockout }.count, 3)
        XCTAssertEqual(picks.map(\.number), picks.map(\.number).sorted())
    }

    func testCoachPicksNeverExceedThePanels() {
        let panels = FormReviewPanel.choose(lift: .squat, reps: summary(reps: 1, cautionOnRep: nil).reps, frames: frames())
        XCTAssertEqual(LiftFormKeyFrames.coachPicks(panels).count, min(6, panels.count))
        XCTAssertTrue(LiftFormKeyFrames.coachPicks([]).isEmpty)
    }

    func testStillDescriptionNamesRepPhaseAndAngles() throws {
        let frames = frames()
        let panel = try XCTUnwrap(FormReviewPanel.choose(lift: .squat, reps: summary().reps, frames: frames).first { $0.phase == .bottom })
        let text = LiftFormKeyFrames.stillDescription(panel, frame: frames[panel.frameIndex])
        XCTAssertTrue(text.hasPrefix("Still \(panel.number) (rep 1, bottom"), text)
        XCTAssertTrue(text.contains("knee"), text)
    }

    func testDraftListsFlaggedChecksOrSaysNothingWasFlagged() {
        let previous = AppLanguage.current
        defer { AppLanguage.current = previous }
        AppLanguage.current = .english
        let flagged = LiftFormKeyFrames.coachDraft(exercise: "Barbell Squat", date: Date(), summary: summary())
        XCTAssertTrue(flagged.contains("Barbell Squat"), flagged)
        XCTAssertTrue(flagged.contains("5 reps"), flagged)
        XCTAssertTrue(flagged.contains("flagged:"), flagged)
        XCTAssertTrue(flagged.hasSuffix("What should I fix?"))
        let clean = LiftFormKeyFrames.coachDraft(exercise: "Barbell Squat", date: Date(), summary: summary(cautionOnRep: nil))
        XCTAssertTrue(clean.contains("nothing flagged"), clean)
    }

    func testMeasurementsCarryTheEarlierReview() {
        let review = StoredFormReview(
            review: FormReview(headline: "Keep your chest up", verdict: .minor,
                               cues: [.init(title: "Brace", detail: "Breathe in before each rep", evidence: [], reps: [3], panels: [7])],
                               visual: [], trend: nil, limits: [], confidence: .medium),
            model: "m", promptVersion: 1, language: "en", inputHash: "h", createdAt: Date(), panelTimes: []
        )
        let text = LiftFormKeyFrames.coachMeasurements(json: "{}", review: review)
        XCTAssertTrue(text.contains("{}"))
        XCTAssertTrue(text.contains("Keep your chest up"))
        XCTAssertTrue(text.contains("- Brace: Breathe in before each rep"))
        XCTAssertFalse(LiftFormKeyFrames.coachMeasurements(json: "{}", review: nil).contains("review"))
    }

    // MARK: - Saving

    func testUploadsAreKeptEvenWithoutReps() {
        XCTAssertFalse(LiftFormReportViewController.savesRightAway(source: .camera, reps: 0), "a failed live set waits")
        XCTAssertTrue(LiftFormReportViewController.savesRightAway(source: .camera, reps: 3))
        XCTAssertTrue(LiftFormReportViewController.savesRightAway(source: .photos, reps: 0))
        XCTAssertTrue(LiftFormReportViewController.savesRightAway(source: .files, reps: 0))
    }

    // MARK: - Exercise page

    func testExercisePageListsItsChecksAndDetectedOnesForThePlainestLift() async throws {
        let history = LiftFormHistory(directory: directory)
        let catalog = [
            CatalogExercise(id: "squat-id", name: "Barbell Squat", exerciseType: "strength", categories: [], activations: [], isArchived: false),
            CatalogExercise(id: "front-id", name: "Front Squat", exerciseType: "strength", categories: [], activations: [], isArchived: false),
        ]
        let frames = frames()
        let own = try await history.save(.init(frames: frames, summary: summary(), exercise: .init(id: "squat-id", name: "Barbell Squat", lift: .squat), source: .camera, aspect: 9.0 / 16))
        let detected = try await history.save(.init(frames: frames, summary: summary(), exercise: nil, source: .photos, aspect: 9.0 / 16))
        let front = try await history.save(.init(frames: frames, summary: summary(), exercise: .init(id: "front-id", name: "Front Squat", lift: .squat), source: .camera, aspect: 9.0 / 16))

        let plain = history.records(forExerciseId: "squat-id", lift: .squat, catalog: catalog).map(\.id)
        XCTAssertEqual(Set(plain), [own.id, detected.id], "detected squats show on the plainest squat")
        XCTAssertEqual(history.records(forExerciseId: "front-id", lift: .squat, catalog: catalog).map(\.id), [front.id])
        XCTAssertTrue(history.records(forExerciseId: "bench-id", lift: .bench, catalog: catalog).isEmpty)
        XCTAssertEqual(plain.first, detected.id, "newest first")
    }

    func testRecordingsSectionShowsAddMenuWhenEmptyAndUpdatesWithSavedChecks() async throws {
        let previousAccount = LiftFormHistory.demoAccount
        let account = "LiftFormKeyFramesTests-\(UUID().uuidString)"
        LiftFormHistory.demoAccount = account
        let history = LiftFormHistory.current(nil)
        defer {
            LiftFormHistory.demoAccount = previousAccount
            try? FileManager.default.removeItem(at: history.directory)
        }

        let store = GymStore(journalDirectory: directory, startsServices: false)
        let host = UIViewController()
        let section = FormCheckRecordingsSection(store: store, exerciseId: "bench-id", exerciseName: "Bench Press", lift: .bench, host: host)

        XCTAssertFalse(section.isHidden)
        let buttons = descendants(section, of: UIButton.self)
        let addButton = try XCTUnwrap(buttons.first { $0.accessibilityLabel == AppLanguage.text("Add recording") })
        XCTAssertFalse(addButton.isHidden)
        XCTAssertTrue(addButton.showsMenuAsPrimaryAction)
        let menuTitles = (addButton.menu?.children.compactMap { ($0 as? UIAction)?.title }) ?? []
        XCTAssertEqual(menuTitles, [
            AppLanguage.text("Record set"),
            AppLanguage.text("Choose from Photos"),
            AppLanguage.text("Choose from Files"),
        ])

        let seeAll = try XCTUnwrap(buttons.first { $0.configuration?.title == AppLanguage.text("See all") })
        let scroll = try XCTUnwrap(descendants(section, of: UIScrollView.self).first)
        XCTAssertTrue(seeAll.isHidden)
        XCTAssertFalse(scroll.isHidden)
        XCTAssertTrue(addButton.isDescendant(of: scroll))
        XCTAssertEqual(addButton.configuration?.cornerStyle, .fixed)
        XCTAssertEqual(addButton.configuration?.background.cornerRadius, 16)

        section.frame = CGRect(x: 0, y: 0, width: 390, height: 400)
        section.layoutIfNeeded()
        XCTAssertEqual(addButton.bounds.width, 112, accuracy: 0.5)
        XCTAssertEqual(addButton.bounds.height, 112 * 4 / 3, accuracy: 0.5)

        let exercise = LiftFormViewController.Exercise(id: "bench-id", name: "Bench Press", lift: .bench)
        _ = try await history.save(.init(frames: frames(), summary: summary(), exercise: exercise, source: .photos, aspect: 9.0 / 16))
        XCTAssertFalse(seeAll.isHidden)
        XCTAssertFalse(scroll.isHidden)
        XCTAssertEqual(seeAll.configuration?.title, AppLanguage.text("See all"))

        _ = try await history.save(.init(frames: frames(), summary: summary(), exercise: exercise, source: .camera, aspect: 9.0 / 16))
        XCTAssertEqual(seeAll.configuration?.title, String(format: AppLanguage.text("See all %d"), 2))

        let row = try XCTUnwrap(scroll.subviews.compactMap { $0 as? UIStackView }.first)
        XCTAssertEqual(row.arrangedSubviews.count, 3)
        XCTAssertTrue(row.arrangedSubviews.last === addButton)
    }

    private func descendants<T: UIView>(_ root: UIView, of type: T.Type) -> [T] {
        root.subviews.flatMap { child in
            ((child as? T).map { [$0] } ?? []) + descendants(child, of: type)
        }
    }
}
