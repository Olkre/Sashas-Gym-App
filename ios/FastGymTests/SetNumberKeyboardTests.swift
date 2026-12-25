import XCTest
import UIKit
@testable import FastGym

@MainActor
final class SetNumberKeyboardTests: XCTestCase {
    func testPersonalRecordRowFitsBothFullValues() throws {
        let oldUnit = WeightUnit.current
        WeightUnit.current = .pounds
        defer { WeightUnit.current = oldUnit }
        let row = SetRowView(setId: "record", set: HistorySet(kind: "strength", reps: 12, weight: 247.5), number: 1)
        row.setRecord(true, animated: false)
        let stack = UIStackView(arrangedSubviews: [row])
        stack.axis = .vertical
        stack.traitOverrides.preferredContentSizeCategory = .large

        let labels = descendants(row).compactMap { $0 as? PaddedLabel }
        for width: CGFloat in [363, 345] {
            stack.frame = CGRect(x: 0, y: 0, width: width, height: SetRowView.headerHeight)
            stack.layoutIfNeeded()
            for value in ["12", "247.5"] {
                let label = try XCTUnwrap(labels.first { $0.text == value })
                XCTAssertGreaterThanOrEqual(label.bounds.width, ceil(label.intrinsicContentSize.width),
                                            "Room for \(value) in a \(width)-point row")
            }
        }
    }

    func testHoldingAnywhereButTheValuesOffersBothMenuAndDrag() throws {
        let row = SetRowView(setId: "fixture", set: HistorySet(kind: "strength", reps: 6, weight: 135), number: 1)
        row.allowsReordering = true
        row.onReorder = { _, _ in }
        // Value hit-testing needs the row on screen.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 380, height: 200))
        window.addSubview(row)
        window.isHidden = false
        row.frame = CGRect(x: 0, y: 0, width: 380, height: 64)
        row.layoutIfNeeded()
        for label in ["Type reps", "Type weight"] {
            let input = try XCTUnwrap(descendants(row).first { $0.accessibilityLabel == label })
            let point = input.convert(CGPoint(x: input.bounds.midX, y: input.bounds.midY), to: row)
            XCTAssertFalse(row.canBeginReorder(at: point), "\(label) must keep its own hold-to-scrub")
        }
        let empty = try XCTUnwrap((0..<380).map { CGPoint(x: CGFloat($0), y: 32) }.first { row.canBeginReorder(at: $0) })
        let interaction = try XCTUnwrap(descendants(row).flatMap(\.interactions).compactMap { $0 as? UIContextMenuInteraction }.first)
        let host = try XCTUnwrap(interaction.view)
        XCTAssertNotNil(row.contextMenuInteraction(interaction, configurationForMenuAtLocation: row.convert(empty, to: host)),
                        "Holding opens the set menu; moving while holding turns it into a drag")
        XCTAssertTrue(descendants(row).flatMap(\.interactions).contains { ($0 as? UIDragInteraction)?.isEnabled == true })
        row.allowsReordering = false
        XCTAssertFalse(row.canBeginReorder(at: empty))
    }

    func testHoldingNumberBoxesDoesNotOpenTheSetMenu() throws {
        let row = SetRowView(setId: "fixture", set: HistorySet(kind: "strength", reps: 6, weight: 135), number: 1)
        row.frame = CGRect(x: 0, y: 0, width: 380, height: 64)
        row.layoutIfNeeded()
        let interaction = try XCTUnwrap(descendants(row).flatMap(\.interactions).compactMap { $0 as? UIContextMenuInteraction }.first)
        let header = try XCTUnwrap(interaction.view)
        for label in ["Type reps", "Type weight"] {
            let input = try XCTUnwrap(descendants(row).first { $0.accessibilityLabel == label })
            let point = input.convert(CGPoint(x: input.bounds.midX, y: input.bounds.midY), to: header)
            XCTAssertNil(row.contextMenuInteraction(interaction, configurationForMenuAtLocation: point))
        }
        XCTAssertNotNil(row.contextMenuInteraction(interaction, configurationForMenuAtLocation: CGPoint(x: 20, y: 32)),
                        "The rest of the row keeps its Add Note / Copy / Remove menu")
    }

    func testSuggestedRepsPillImmediatelyOpensSelectedNumberPadAndSavesEditedValue() async throws {
        try await checkTyping(suggested: true, weight: false, kilograms: false)
    }

    func testLoggedWeightPillImmediatelyOpensDecimalPadAndKeepsReps() async throws {
        try await checkTyping(suggested: false, weight: true, kilograms: false)
    }

    func testSuggestedKilogramWeightUsesDisplayedUnit() async throws {
        try await checkTyping(suggested: true, weight: true, kilograms: true)
    }

    func testExpandedWeightEditorStaysExpandedWhileTyping() async throws {
        try await checkTyping(suggested: false, weight: true, kilograms: false, initiallyExpanded: true)
    }

    func testSwitchingSuggestedWeightRepsAndWeightWaitsForDone() async throws {
        try await checkTyping(suggested: true, weight: true, kilograms: false, switchingFields: true)
    }

    func testSwitchingExpandedSuggestedFieldsWaitsForDone() async throws {
        try await checkTyping(suggested: true, weight: true, kilograms: true, initiallyExpanded: true, switchingFields: true)
    }

    private func checkTyping(suggested: Bool, weight: Bool, kilograms: Bool, initiallyExpanded: Bool = false, switchingFields: Bool = false) async throws {
        let oldUnit = WeightUnit.current
        WeightUnit.current = kilograms ? .kilograms : .pounds
        defer { WeightUnit.current = oldUnit }
        let row = SetRowView(setId: "fixture", set: HistorySet(kind: "strength", reps: 6, weight: 65), number: 1, suggested: suggested)
        let controller = UIViewController()
        controller.view.backgroundColor = Theme.pageBackground
        let stack = UIStackView(arrangedSubviews: [row])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor, constant: -20),
        ])
        row.onExpansionRequested = { expanded in
            XCTFail("Typing a number must not request a change in expansion")
            UIView.animate(withDuration: 0.35) {
                row.setExpanded(expanded, animated: false)
                controller.view.layoutIfNeeded()
            }
        }
        row.setExpanded(initiallyExpanded, animated: false)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        controller.view.layoutIfNeeded()
        let button = try XCTUnwrap(descendants(row).compactMap { $0 as? UIControl }.first {
            $0.accessibilityLabel == (initiallyExpanded ? (weight ? "Edit weight" : "Edit reps") : (weight ? "Type weight" : "Type reps"))
        })
        let center = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: controller.view)
        XCTAssertTrue(controller.view.hitTest(center, with: nil) === button, "The number itself must receive the tap")
        var saved: (Double, Double)?
        var saveCount = 0
        row.onSave = { saved = ($0, $1); saveCount += 1 }
        let heightBeforeTyping = row.bounds.height
        button.sendActions(for: .touchUpInside)
        controller.view.layoutIfNeeded()
        var field = try XCTUnwrap(descendants(row).compactMap { $0 as? UITextField }.first(where: \.isFirstResponder))
        XCTAssertEqual(row.isExpanded, initiallyExpanded)
        XCTAssertEqual(row.bounds.height, heightBeforeTyping, accuracy: 0.5, "Opening the keyboard must not reveal the rulers")
        let fieldFrame = field.convert(field.bounds, to: row)
        XCTAssertTrue(row.bounds.contains(fieldFrame), "The typed value must stay visible within the set row")
        XCTAssertEqual(field.keyboardType, weight ? .decimalPad : .numberPad)
        XCTAssertNotNil(field.selectedTextRange)
        if let range = field.selectedTextRange { XCTAssertEqual(field.text(in: range), field.text) }
        XCTAssertNil(saved, "Opening the keyboard must not accept a suggestion or change the set")
        if switchingFields {
            field.text = "70.5"
            let reps = try XCTUnwrap(descendants(row).compactMap { $0 as? UIControl }.first {
                $0.accessibilityLabel == (initiallyExpanded ? "Edit reps" : "Type reps")
            })
            reps.sendActions(for: .touchUpInside)
            field = try XCTUnwrap(descendants(row).compactMap { $0 as? UITextField }.first(where: \.isFirstResponder))
            XCTAssertEqual(field.keyboardType, .numberPad)
            field.text = "9"
            // The old 0.7-second autosave must not accept/rebuild the draft
            // even when the person pauses between changing the two values.
            try await Task.sleep(for: .milliseconds(850))
            XCTAssertNil(saved)
            button.sendActions(for: .touchUpInside)
            field = try XCTUnwrap(descendants(row).compactMap { $0 as? UITextField }.first(where: \.isFirstResponder))
            XCTAssertEqual(field.text, "70.5", "Switching back preserves the typed weight")
            try await Task.sleep(for: .milliseconds(850))
            XCTAssertNil(saved)
            XCTAssertEqual(saveCount, 0)
            XCTAssertEqual(row.isExpanded, initiallyExpanded)
            XCTAssertTrue(row.isSuggested)
        }
        let accessory = try XCTUnwrap(field.inputAccessoryView)
        accessory.frame.size.width = 320
        accessory.layoutIfNeeded()
        let shortcuts = descendants(accessory).compactMap { $0 as? UIButton }
        XCTAssertEqual(shortcuts.count, 6, "All five shortcuts and Done must fit without an overflow menu")
        for shortcut in shortcuts {
            let frame = shortcut.convert(shortcut.bounds, to: accessory)
            XCTAssertGreaterThanOrEqual(frame.minX, 0)
            XCTAssertLessThanOrEqual(frame.maxX, accessory.bounds.width)
            XCTAssertEqual(shortcut.bounds.height, 44)
        }
        field.text = weight ? "70.5" : "9"
        let shortcut = try XCTUnwrap(shortcuts.first { $0.configuration?.title == (weight ? "+2.5" : "10") })
        shortcut.sendActions(for: .touchUpInside)
        shortcut.sendActions(for: .touchUpInside)
        XCTAssertEqual(field.text, weight ? "75.5" : "10")
        XCTAssertTrue(field.isFirstResponder, "Shortcuts keep the keyboard open")
        XCTAssertNil(saved, "Shortcuts must not accept the suggested row before Done")
        let done = try XCTUnwrap(shortcuts.first { $0.configuration?.title == "Done" })
        done.sendActions(for: .touchUpInside)
        row.flushSave()
        XCTAssertEqual(row.isExpanded, initiallyExpanded, "Saving the typed number preserves expansion")
        XCTAssertEqual(saved?.0, switchingFields ? 9 : (weight ? 6 : 10))
        XCTAssertEqual(saveCount, 1, "The complete edit saves once after Done")
        XCTAssertEqual(try XCTUnwrap(saved?.1), weight ? (kilograms ? WeightUnit.kilograms.pounds(fromDisplayed: 75.5) : 75.5) : 65, accuracy: 0.001)
        row.setExpanded(false, animated: false)
    }

    func testAcceptingSuggestedRowWhileTypingCommitsTypedValueWithoutAutosavingNextSet() async throws {
        let oldUnit = WeightUnit.current
        WeightUnit.current = .pounds
        defer { WeightUnit.current = oldUnit }
        let row = SetRowView(setId: "draft", set: HistorySet(kind: "strength", reps: 6, weight: 225), number: 2, suggested: true)
        let controller = UIViewController()
        controller.view.addSubview(row)
        row.frame = CGRect(x: 0, y: 0, width: 380, height: 64)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        controller.view.layoutIfNeeded()

        var accepted: [HistorySet] = []
        var autosaved = 0
        row.onDuplicate = { accepted.append(row.set) }
        row.onSave = { _, _ in autosaved += 1 }

        let weightInput = try XCTUnwrap(descendants(row).compactMap { $0 as? UIControl }.first { $0.accessibilityLabel == "Type weight" })
        weightInput.sendActions(for: .touchUpInside)
        let field = try XCTUnwrap(descendants(row).compactMap { $0 as? UITextField }.first(where: \.isFirstResponder))
        field.text = "240"

        let accept = try XCTUnwrap(descendants(row).compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "Accept suggested set" })
        accept.sendActions(for: .touchUpInside)

        XCTAssertEqual(accepted.count, 1)
        XCTAssertEqual(accepted.first?.weight, 240)
        XCTAssertEqual(accepted.first?.reps, 6)
        row.prepareForNextSuggestion()
        row.update(set: HistorySet(kind: "strength", reps: 6, weight: 230), number: 3)
        XCTAssertEqual(row.set.weight, 230)
        try await Task.sleep(for: .milliseconds(850))
        XCTAssertEqual(autosaved, 0, "Accepting directly must not trigger a delayed autosave on the next suggestion")
    }

    func testDismissingSuggestedRowWhileTypingCancelsPendingAutosave() async throws {
        let oldUnit = WeightUnit.current
        WeightUnit.current = .pounds
        defer { WeightUnit.current = oldUnit }
        let row = SetRowView(setId: "draft", set: HistorySet(kind: "strength", reps: 6, weight: 225), number: 2, suggested: true)
        let controller = UIViewController()
        controller.view.addSubview(row)
        row.frame = CGRect(x: 0, y: 0, width: 380, height: 64)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        controller.view.layoutIfNeeded()

        var dismissed = false
        var autosaved = 0
        row.onRemove = { dismissed = true }
        row.onSave = { _, _ in autosaved += 1 }

        let weightInput = try XCTUnwrap(descendants(row).compactMap { $0 as? UIControl }.first { $0.accessibilityLabel == "Type weight" })
        weightInput.sendActions(for: .touchUpInside)
        let field = try XCTUnwrap(descendants(row).compactMap { $0 as? UITextField }.first(where: \.isFirstResponder))
        field.text = "240"

        let dismiss = try XCTUnwrap(descendants(row).compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "Dismiss suggested set" })
        dismiss.sendActions(for: .touchUpInside)

        XCTAssertTrue(dismissed)
        try await Task.sleep(for: .milliseconds(850))
        XCTAssertEqual(autosaved, 0, "Dismissing while typing must not autosave the dismissed suggestion")
    }

    private func descendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}
