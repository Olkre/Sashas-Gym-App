import XCTest
import UIKit
@testable import FastGym

/// The SGym-style exercise page: shared break timer, recommendations,
/// the suggested draft row and the timed-set editor.
@MainActor
final class ExercisePageTests: XCTestCase {
    private func exercise(_ id: String, _ categories: [String], archived: Bool = false) -> CatalogExercise {
        CatalogExercise(id: id, name: id, exerciseType: "barbell", categories: categories, activations: [], isArchived: archived)
    }

    // MARK: Break timer

    func testBreakCannotStartBeforeAWorkoutLoads() {
        let suite = "FastGymBreakTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GymStore(startsServices: false, breakDefaults: defaults)
        XCTAssertNil(store.breakEnd)
        store.startBreak()
        XCTAssertNil(store.breakEnd)
        store.toggleBreak()
        XCTAssertNil(store.breakEnd)
        store.deactivate()
    }

    // MARK: Recommendations

    func testRecommendationsSkipCurrentArchivedAndTheExerciseItself() {
        let catalog = [
            exercise("bench", ["Chest"]),
            exercise("incline", ["Chest"]),
            exercise("fly", ["Chest"]),
            exercise("squat", ["Upper Legs"]),
            exercise("old", ["Chest"], archived: true),
        ]
        let picks = ExerciseRecommendations.recommend(
            for: "bench", catalog: catalog, currentIds: ["bench", "fly"],
            recentRanks: [:], lastUsed: [:], weeklyTargets: []
        ).map(\.id)
        XCTAssertEqual(Set(picks), ["incline", "squat"])
        XCTAssertEqual(picks.first, "incline", "The same muscle comes first while it is light in the workout")
    }

    func testRecommendationsFavorUndertrainedMuscles() {
        let catalog = [
            exercise("bench", ["Chest"]),
            exercise("incline", ["Chest"]),
            exercise("decline", ["Chest"]),
            exercise("row", ["Back"]),
            exercise("curl", ["Biceps"]),
        ]
        let targets = [
            WeeklyTarget(id: "back", name: "Back", currentSets: 0, targetSets: 12, lastTrainedAt: nil),
            WeeklyTarget(id: "biceps", name: "Biceps", currentSets: 9, targetSets: 9, lastTrainedAt: nil),
        ]
        let picks = ExerciseRecommendations.recommend(
            for: "bench", catalog: catalog, currentIds: ["bench"],
            recentRanks: ["curl": 0], lastUsed: [:], weeklyTargets: targets, limit: 3
        ).map(\.id)
        XCTAssertEqual(picks.count, 3)
        XCTAssertTrue(picks.contains("row"), "An untrained muscle this week should be suggested")
        XCTAssertFalse(picks.contains("curl"), "A muscle already at its weekly goal ranks last")
        XCTAssertEqual(picks.first, "incline", "The same muscle leads while it is light in the workout")
    }

    // MARK: Set rows

    func testSuggestedRowAcceptsAndDismissesInsteadOfCopyAndRemove() {
        // The pill shows the unit picked in Settings; 135 is in pounds.
        let oldUnit = WeightUnit.current
        WeightUnit.current = .pounds
        defer { WeightUnit.current = oldUnit }
        let row = SetRowView(setId: "draft", set: HistorySet(kind: "strength", reps: 6, weight: 135), number: 1, suggested: true)
        var accepted = false
        var dismissed = false
        row.onDuplicate = { accepted = true }
        row.onRemove = { dismissed = true }
        let buttons = descendants(row, of: UIButton.self)
        let accept = buttons.first { $0.accessibilityLabel == "Accept suggested set" }
        let dismiss = buttons.first { $0.accessibilityLabel == "Dismiss suggested set" }
        XCTAssertNotNil(accept)
        XCTAssertNotNil(dismiss)
        accept?.sendActions(for: .touchUpInside)
        dismiss?.sendActions(for: .touchUpInside)
        XCTAssertTrue(accepted)
        XCTAssertTrue(dismissed)
        XCTAssertTrue(descendants(row, of: UILabel.self).contains { $0.text == "135" }, "Values show in pills like SGym")
    }

    func testTimedEditorSavesTheWheelTimeAndLoad() {
        let editor = TimedSetEditorView(setId: "set", mode: .hold, number: 1, seconds: 30, load: 90, hasLoad: true, weightLb: 25)
        var saved: (Int, Double, Double)?
        editor.onCommit = { saved = ($0, $1, $2) }
        let picker = descendants(editor, of: UIPickerView.self)[0]
        picker.selectRow(1, inComponent: 1, animated: false)
        picker.selectRow(15, inComponent: 2, animated: false)
        editor.pickerView(picker, didSelectRow: 15, inComponent: 2)
        XCTAssertEqual(saved?.0, 75)
        XCTAssertEqual(saved?.1, 90)
        XCTAssertEqual(saved?.2, 25)
        XCTAssertEqual(editor.seconds, 75)
    }

    func testTimedRowReadsLikeASetRowWithItsValuesInPills() throws {
        // The weight pill shows the unit picked in Settings; 25 is in pounds.
        let oldUnit = WeightUnit.current
        WeightUnit.current = .pounds
        defer { WeightUnit.current = oldUnit }
        let row = TimedSetEditorView(setId: "set", mode: .hold, number: 2, seconds: 90, load: 100, hasLoad: true, weightLb: 25)
        let texts = descendants(row, of: UILabel.self).compactMap(\.text)
        XCTAssertTrue(texts.contains("1:30"), "A hold reads as m:ss")
        XCTAssertTrue(texts.contains("min"))
        XCTAssertTrue(texts.contains("@"))
        XCTAssertTrue(texts.contains("100"))
        XCTAssertTrue(texts.contains("25"))
        XCTAssertTrue(texts.contains("lb"))
        let labels = descendants(row, of: UIButton.self).compactMap(\.accessibilityLabel)
        XCTAssertTrue(labels.contains("Copy set 2"))
        XCTAssertTrue(labels.contains("Remove set 2"))
        let header = try XCTUnwrap(descendants(row, of: UIControl.self).first { $0.accessibilityLabel?.hasPrefix("Set 2") == true })
        XCTAssertEqual(header.accessibilityValue, "Collapsed")
        row.setExpanded(true, animated: false)
        XCTAssertTrue(row.isExpanded)
        XCTAssertEqual(header.accessibilityValue, "Expanded")
        let rulers = try XCTUnwrap(descendants(row, of: RulerSetComposer.self).first)
        XCTAssertFalse(rulers.showsReps, "A hold reuses the weight ruler without exposing the reps ruler")
        rulers.set(weight: 35, reps: 1)
        XCTAssertEqual(row.weightLb, 35)
    }

    func testSwipeRevealsACommentButtonThatEditsTheSetNote() throws {
        let row = SetRowView(setId: "set", set: HistorySet(kind: "strength", reps: 6, weight: 135), number: 1)
        row.onRemove = {}
        var edits = 0
        row.onEditNote = { edits += 1 }
        let button = try XCTUnwrap(descendants(row, of: UIButton.self).first { $0.accessibilityLabel == "Add note" })
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(edits, 1)
        row.setNote("Belt on")
        XCTAssertEqual(button.accessibilityLabel, "Edit note")
        row.setNote(nil)
        XCTAssertEqual(button.accessibilityLabel, "Add note")
    }

    func testNoteEditorLimitsTheTypedLength() {
        let long = String(repeating: "a", count: SetNoteView.maxLength + 40)
        XCTAssertEqual(SetNoteView.clamped(long).count, SetNoteView.maxLength)
        XCTAssertEqual(SetNoteView.clamped("felt easy"), "felt easy")
        let editor = SetNoteView.editor(note: nil) { _ in }
        XCTAssertEqual(editor.message, "0/\(SetNoteView.maxLength)")
    }

    func testCompactHoldEditorRevealsPreciseTimeAndPreservesWeight() throws {
        let row = TimedSetEditorView(setId: "set", mode: .hold, number: 1, seconds: 70, load: 100, hasLoad: true, weightLb: 75)
        row.onSaveNote = { _ in }
        row.setExpanded(true, animated: false)
        let picker = try XCTUnwrap(descendants(row, of: UIPickerView.self).first)
        XCTAssertTrue(picker.isHidden)
        let duration = try XCTUnwrap(descendants(row, of: UIButton.self).first { $0.configuration?.title == "Adjust" })
        duration.sendActions(for: .touchUpInside)
        XCTAssertFalse(picker.isHidden)
        XCTAssertEqual(picker.selectedRow(inComponent: 1), 1)
        XCTAssertEqual(picker.selectedRow(inComponent: 2), 10)
        duration.sendActions(for: .touchUpInside)
        XCTAssertTrue(picker.isHidden)
        var saves = 0
        row.onCommit = { seconds, quality, weight in
            XCTAssertEqual(seconds, 70)
            XCTAssertEqual(quality, 87)
            XCTAssertEqual(weight, 75)
            saves += 1
        }
        let slider = try XCTUnwrap(descendants(row, of: UISlider.self).first)
        slider.value = 87.2
        slider.sendActions(for: .valueChanged)
        XCTAssertEqual(saves, 1)
        XCTAssertEqual(slider.accessibilityValue, "87%")
        // The stopwatch leads even at zero; the wheel waits behind Adjust.
        row.update(seconds: 0, load: 100, hasLoad: true, number: 1)
        row.setExpanded(false, animated: false)
        row.setExpanded(true, animated: false)
        XCTAssertTrue(picker.isHidden)
    }

    func testOpenSetStopwatchStartsStopsAndResets() throws {
        let row = TimedSetEditorView(setId: "set", mode: .activity, number: 1, seconds: 0, load: 70, hasLoad: true)
        var saved: [Int] = []
        row.onCommit = { seconds, _, _ in saved.append(seconds) }
        row.setExpanded(true, animated: false)
        let controls = descendants(row, of: UIControl.self)
        let start = try XCTUnwrap(controls.first { $0.accessibilityLabel == "Start timer" && !($0 is UIButton) })
        let reset = try XCTUnwrap(controls.first { $0.accessibilityLabel == "Reset" })
        XCTAssertFalse(reset.isEnabled, "Nothing to reset at zero")
        start.sendActions(for: .touchUpInside)
        XCTAssertTrue(row.isExpanded, "The set stays open while it's timed")
        XCTAssertEqual(start.accessibilityLabel, "Stop the timer")
        start.sendActions(for: .touchUpInside)
        XCTAssertEqual(start.accessibilityLabel, "Start timer")
        XCTAssertEqual(saved, [0])
        row.update(seconds: 42, load: 70, hasLoad: true, number: 1)
        XCTAssertTrue(reset.isEnabled)
        reset.sendActions(for: .touchUpInside)
        XCTAssertEqual(row.seconds, 0)
        XCTAssertEqual(saved, [0, 0])
    }

    func testStopwatchReadoutLooksLikeTheClockApp() {
        XCTAssertEqual(TimedSetStopwatch.readout(45.326), "0:45.32")
        XCTAssertEqual(TimedSetStopwatch.readout(725.7), "12:05.70")
        XCTAssertEqual(TimedSetStopwatch.readout(3725.7), "1:02:05.70")
    }

    func testTimedRowShowsANoteAndAsksToEditIt() throws {
        let row = TimedSetEditorView(setId: "set", mode: .hold, number: 1, seconds: 30, load: 100, hasLoad: true)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(row)
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        var saved: [String] = []
        row.onSaveNote = { saved.append($0) }
        XCTAssertNil(row.note)
        row.setExpanded(true, animated: false)
        let empty = try XCTUnwrap(descendants(row, of: UITextField.self).first { $0.accessibilityLabel == "Set note" })
        XCTAssertTrue(empty.isHidden)
        let swipe = try XCTUnwrap(descendants(row, of: UIButton.self).first { $0.accessibilityLabel == "Add note" })
        swipe.sendActions(for: .touchUpInside)
        XCTAssertTrue(empty.isFirstResponder)
        empty.resignFirstResponder()
        XCTAssertTrue(empty.isHidden)
        XCTAssertTrue(saved.isEmpty)
        row.setExpanded(false, animated: false)
        row.setNote("  Belt on, bracing hard  ")
        XCTAssertEqual(row.note, "Belt on, bracing hard")
        XCTAssertTrue(descendants(row, of: UILabel.self).contains { $0.text == "Belt on, bracing hard" })
        // Tapping the note opens the set and puts the cursor in its field.
        let noteView = try XCTUnwrap(descendants(row, of: SetNoteView.self).first)
        noteView.sendActions(for: .touchUpInside)
        XCTAssertTrue(row.isExpanded)
        let field = try XCTUnwrap(descendants(row, of: UITextField.self).first { $0.accessibilityLabel == AppLanguage.text("Set note") })
        XCTAssertEqual(field.text, "Belt on, bracing hard")
        XCTAssertTrue(field.isFirstResponder)
        // The typed note saves when editing ends, with no alert.
        field.text = "  Belt on, bracing harder "
        field.resignFirstResponder()
        XCTAssertEqual(saved, ["Belt on, bracing harder"])
        XCTAssertEqual(row.note, "Belt on, bracing harder")
        row.setExpanded(false, animated: false)
        let header = try XCTUnwrap(descendants(row, of: UIControl.self).first { $0.accessibilityValue == "Collapsed" })
        XCTAssertTrue(header.accessibilityCustomActions?.contains { $0.name == AppLanguage.text("Edit note") } == true)
        row.setNote("")
        XCTAssertNil(row.note)
        XCTAssertTrue(header.accessibilityCustomActions?.contains { $0.name == AppLanguage.text("Add note") } == true)
    }

    func testSuggestedTimedRowAcceptsAndDismissesAndTakesNoNote() {
        let row = TimedSetEditorView(setId: "draft", mode: .hold, number: 1, seconds: 45, load: 100, hasLoad: true)
        row.isDraft = true
        row.setSuggestion("Planned")
        var accepted = false
        var dismissed = false
        row.onAccept = { accepted = true }
        row.onRemove = { dismissed = true }
        row.setNote("Should not show")
        XCTAssertNil(row.note, "A suggestion has no note")
        let buttons = descendants(row, of: UIButton.self)
        buttons.first { $0.accessibilityLabel == "Accept suggested set" }?.sendActions(for: .touchUpInside)
        buttons.first { $0.accessibilityLabel == "Dismiss suggested set" }?.sendActions(for: .touchUpInside)
        XCTAssertTrue(accepted)
        XCTAssertTrue(dismissed)
    }

    func testBlankTimedDraftHasNothingToCopy() throws {
        let row = TimedSetEditorView(setId: "draft", mode: .hold, number: 1, seconds: 0, load: 100, hasLoad: true)
        let copy = try XCTUnwrap(descendants(row, of: UIButton.self).first { $0.accessibilityLabel == "Copy set 1" })
        XCTAssertFalse(copy.isHidden)
        row.isDraft = true
        XCTAssertTrue(copy.isHidden)
        let header = try XCTUnwrap(descendants(row, of: UIControl.self).first { $0.accessibilityLabel?.hasPrefix("Set 1") == true })
        XCTAssertFalse(header.accessibilityCustomActions?.contains { $0.name == "Copy set" || $0.name == "Add note" } == true)
    }

    func testTimedPageShowsADraftInsteadOfTextFields() throws {
        let controller = ExerciseLogViewController(store: GymStore(), exerciseId: "plank",
            sessionExerciseId: "plank", name: "Plank", exerciseType: "holds")
        controller.loadViewIfNeeded()
        XCTAssertTrue(descendants(controller.view, of: UITextField.self).isEmpty, "No old weight/reps text fields")
        XCTAssertTrue(descendants(controller.view, of: SetRowView.self).isEmpty)
    }

    func testBreakTimerFormattingAndTickAlignment() {
        XCTAssertEqual(BreakTimerButton.text(180), "3:00")
        XCTAssertEqual(BreakTimerButton.text(179.999), "3:00")
        XCTAssertEqual(BreakTimerButton.text(178.999), "2:59")
        XCTAssertEqual(BreakTimerButton.text(0.5), "0:01")
        XCTAssertEqual(BreakTimerButton.text(0), "0:00")
        XCTAssertEqual(BreakTimerButton.text(-0.5), "0:00")
        XCTAssertEqual(BreakTimerButton.text(-1.2), "-0:01")
        XCTAssertEqual(BreakTimerButton.nextTickDelay(remaining: 179.999), 1.004, accuracy: 0.001)
        XCTAssertEqual(BreakTimerButton.nextTickDelay(remaining: 180), 1.005, accuracy: 0.001)
        XCTAssertEqual(BreakTimerButton.nextTickDelay(remaining: -1.2), 0.805, accuracy: 0.001)
    }

    func testPrepareForNextSuggestionUpdatesRowInPlace() {
        let row = SetRowView(setId: "draft", set: HistorySet(kind: "strength", reps: 6, weight: 240), number: 2, suggested: true)
        row.prepareForNextSuggestion()
        row.update(set: HistorySet(kind: "strength", reps: 6, weight: 230), number: 3)
        XCTAssertEqual(row.set.weight, 230)
        XCTAssertEqual(row.set.reps, 6)
    }

    private func descendants<T: UIView>(_ root: UIView, of type: T.Type) -> [T] {
        root.subviews.flatMap { child in
            ((child as? T).map { [$0] } ?? []) + descendants(child, of: type)
        }
    }
}
