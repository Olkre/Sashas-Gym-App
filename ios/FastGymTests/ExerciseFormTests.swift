import XCTest
import UIKit
@testable import FastGym

final class ExerciseFormDraftTests: XCTestCase {
    private let category = MuscleCategory(id: "chest", name: "Chest", muscles: [.init(id: "upper", name: "Upper Chest"), .init(id: "lower", name: "Lower Chest")])
    func testChangingEquipmentUpdatesOnlyTheDefaultIcon() {
        var draft = ExerciseFormDraft(name: "Press")
        draft.selectType("barbell")
        XCTAssertEqual(draft.icon, "ExerciseIcons/barbell")
        XCTAssertTrue(draft.iconDirty)
        XCTAssertNil(draft.savedIcon, "Default equipment artwork is resolved by the app")
        draft.selectIcon("ExerciseIcons/benchpress")
        draft.selectType("machine")
        XCTAssertEqual(draft.savedIcon, "ExerciseIcons/benchpress", "A deliberate artwork choice survives equipment changes")
    }
    func testUntouchedGeneratedArtworkIsPreservedOnEdit() {
        var draft = ExerciseFormDraft(name: "Press")
        draft.icon = "generated:existing"
        XCTAssertFalse(draft.iconDirty)
        draft.selectType("barbell")
        XCTAssertEqual(draft.icon, "generated:existing")
        XCTAssertFalse(draft.iconDirty)
    }
    func testCategoryChipsAddWholeGroupsAndRemoveTheirActivations() {
        var draft = ExerciseFormDraft(name: "Press")
        draft.toggle(category)
        XCTAssertEqual(draft.activations, ["upper": 80, "lower": 80])
        draft.activations["upper"] = 35
        draft.toggle(category)
        XCTAssertTrue(draft.selectedCategories.isEmpty)
        XCTAssertTrue(draft.activations.isEmpty)
    }
    func testEstimateFiltersUnknownMusclesAndSelectsItsCategories() {
        var draft = ExerciseFormDraft(name: "Press")
        draft.applyEstimate(["upper": 125, "lower": -5, "unknown": 75], categories: [category])
        XCTAssertEqual(draft.activations, ["upper": 100, "lower": 0])
        XCTAssertEqual(draft.selectedCategories, ["chest"])
    }
    func testGeneratedDescriptionsNeverOverwriteManualEditsEvenIfCleared() {
        var draft = ExerciseFormDraft(name: "Press")
        XCTAssertFalse(draft.applyDescriptionSuggestion("Generated", requestedName: "Press", requestedType: "dumbbell", manuallyEdited: true))
        draft.description = "My setup"
        XCTAssertFalse(draft.applyDescriptionSuggestion("Generated", requestedName: "Press", requestedType: "dumbbell", manuallyEdited: false))
        XCTAssertEqual(draft.description, "My setup")
    }
    func testDescriptionAppliesOnlyToTheUnchangedEmptyDraft() {
        var draft = ExerciseFormDraft(name: "Press")
        XCTAssertFalse(draft.applyDescriptionSuggestion("Generated", requestedName: "Curl", requestedType: "dumbbell", manuallyEdited: false))
        XCTAssertFalse(draft.applyDescriptionSuggestion("Generated", requestedName: "Press", requestedType: "cable", manuallyEdited: false))
        XCTAssertTrue(draft.applyDescriptionSuggestion("Generated", requestedName: "Press", requestedType: "dumbbell", manuallyEdited: false))
        XCTAssertEqual(draft.description, "Generated")
    }
    func testProgressiveMuscleSuggestionsKeepEditedValuesAndRemoveStaleAutomaticOnes() {
        var draft = ExerciseFormDraft(name: "Press")
        draft.activations = ["upper": 35, "obsolete": 90]
        draft.mergeSuggestedActivations(["upper": 80, "lower": 95], categories: [category], protectedIds: ["upper"])
        XCTAssertEqual(draft.activations, ["upper": 35, "lower": 95])
        XCTAssertEqual(draft.selectedCategories, ["chest"])
        draft.mergeSuggestedActivations(["upper": 90], categories: [category], protectedIds: ["upper", "lower"])
        XCTAssertEqual(draft.activations["lower"], 95)
    }
    func testNameCompletionsUseOnlyTheTrailingWord() {
        XCTAssertEqual(ExerciseFormDraft.completions(for: "Cable Pr", candidates: ["Press", "Preacher", "Press", "Cable"]), ["Preacher", "Press"])
        XCTAssertTrue(ExerciseFormDraft.completions(for: "Cable ", candidates: ["Cable"]).isEmpty)
        XCTAssertTrue(ExerciseFormDraft.completions(for: "", candidates: ["Press"]).isEmpty)
    }
    func testHasUnsavedEditsDetectsChangesAndIgnoresUneditedDescription() {
        let baseline = ExerciseFormDraft(name: "Bench", description: "", type: "barbell", icon: "ExerciseIcons/barbell", selectedCategories: ["chest"], activations: ["upper": 65])
        var draft = baseline
        XCTAssertFalse(draft.hasUnsavedEdits(comparedTo: baseline, descriptionEdited: false))
        draft.description = "Auto-generated suggestion"
        XCTAssertFalse(draft.hasUnsavedEdits(comparedTo: baseline, descriptionEdited: false))
        XCTAssertTrue(draft.hasUnsavedEdits(comparedTo: baseline, descriptionEdited: true))
        draft.description = ""
        draft.selectType("dumbbell")
        XCTAssertTrue(draft.hasUnsavedEdits(comparedTo: baseline, descriptionEdited: false))
        draft.selectType("barbell")
        XCTAssertFalse(draft.hasUnsavedEdits(comparedTo: baseline, descriptionEdited: false))
    }
}

@MainActor
final class ExerciseFormPresentationTests: XCTestCase {
    private func store() -> GymStore {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ExerciseFormURLProtocol.self]
        return GymStore(client: ConvexClient(deployment: URL(string: "https://exercise-form-tests.invalid")!, configuration: configuration))
    }
    private func host(_ controller: UIViewController, dark: Bool = false) async throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        let root = UIViewController(); root.view.backgroundColor = .systemGroupedBackground
        window.rootViewController = root; window.makeKeyAndVisible()
        root.present(controller, animated: false)
        try await Task.sleep(nanoseconds: 400_000_000)
        window.layoutIfNeeded()
        return window
    }
    private func snapshot(_ window: UIWindow, name: String) {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: image); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func buttons(in view: UIView) -> [UIButton] {
        (view as? UIButton).map { [$0] } ?? view.subviews.flatMap { buttons(in: $0) }
    }
    private func fields(in view: UIView) -> [UITextField] {
        (view as? UITextField).map { [$0] } ?? view.subviews.flatMap { fields(in: $0) }
    }
    private func control(id: String, in view: UIView) -> UIControl? {
        view.allFormSubviews.compactMap { $0 as? UIControl }.first { $0.accessibilityIdentifier == id }
    }
    private func assertPrimaryVisible(_ window: UIWindow, controller: CreateExerciseViewController, file: StaticString = #filePath, line: UInt = #line) throws {
        func find(_ view: UIView) -> UIView? {
            if view.accessibilityIdentifier == "exercise.primary" { return view }
            return view.subviews.compactMap(find).first
        }
        let primary = try XCTUnwrap(find(controller.view), file: file, line: line)
        XCTAssertGreaterThan(primary.bounds.width, 150, file: file, line: line)
        XCTAssertLessThanOrEqual(primary.convert(primary.bounds, to: controller.view).maxY, controller.view.keyboardLayoutGuide.layoutFrame.minY, "The action must clear the keyboard", file: file, line: line)
        XCTAssertTrue(window.bounds.contains(primary.convert(primary.bounds, to: window)), "The bottom action must stay inside the visible window", file: file, line: line)
    }
    func testCreateSheetKeepsNameAndInlineDescriptionAcrossAllSteps() async throws {
        let presentation = CreateExerciseViewController.sheet(store: store(), name: "Cable Press") { _ in XCTFail("Preview must never save") }
        let navigation = try XCTUnwrap(presentation as? UINavigationController)
        let controller = try XCTUnwrap(navigation.viewControllers.first as? CreateExerciseViewController)
        let window = try await host(presentation)
        defer { window.isHidden = true }
        try assertPrimaryVisible(window, controller: controller)
        snapshot(window, name: "Create-Name-Keyboard")
        controller.view.endEditing(true)
        try await Task.sleep(nanoseconds: 350_000_000)
        window.layoutIfNeeded()
        snapshot(window, name: "Create-Basics-Light")
        let description = try XCTUnwrap(controller.view.allFormSubviews.compactMap { $0 as? UITextView }.first)
        XCTAssertFalse(description.isHidden, "Description is always visible, even when empty")
        description.text = "Bench at 30°. Keep wrists stacked."
        controller.textViewDidChange(description)
        controller.advance()
        try await Task.sleep(nanoseconds: 350_000_000)
        window.layoutIfNeeded()
        XCTAssertEqual(controller.step, .type)
        try assertPrimaryVisible(window, controller: controller)
        let iconControl = try XCTUnwrap(buttons(in: controller.view).first { $0.accessibilityIdentifier == "exercise.changeIcon" })
        let visibleScroll = try XCTUnwrap(iconControl.superview?.superview?.superview as? UIScrollView)
        XCTAssertTrue(visibleScroll.bounds.contains(iconControl.convert(iconControl.bounds, to: visibleScroll)), "Equipment and its icon control should fit without scrolling")
        snapshot(window, name: "Create-Equipment-Light")
        controller.show(.icons, animated: false)
        window.layoutIfNeeded()
        try assertPrimaryVisible(window, controller: controller)
        snapshot(window, name: "Create-Icons-Light")
        controller.advance()
        XCTAssertEqual(controller.step, .type, "Confirming an icon must return to the equipment step")
        controller.advance()
        try await Task.sleep(nanoseconds: 350_000_000)
        window.layoutIfNeeded()
        XCTAssertEqual(controller.step, .muscles)
        XCTAssertFalse(controller.draft.activations.isEmpty, "Entering muscles automatically estimates when the draft has no activations")
        try assertPrimaryVisible(window, controller: controller)
        snapshot(window, name: "Create-Muscles-Light")
        controller.show(.basics, animated: false)
        XCTAssertEqual(fields(in: controller.view).first?.text, "Cable Press")
        XCTAssertEqual(controller.draft.description, "Bench at 30°. Keep wrists stacked.")
    }
    func testCreateIconStartsImmediatelyAndShowsHistoricalEstimateOnWhiteSheet() async throws {
        let presentation = CreateExerciseViewController.sheet(store: store(), name: "Cable Press") { _ in XCTFail("Preview must never save") }
        let controller = try XCTUnwrap((presentation as? UINavigationController)?.viewControllers.first as? CreateExerciseViewController)
        let window = try await host(presentation)
        defer { controller.dismiss(animated: false); window.isHidden = true }
        XCTAssertEqual(controller.view.backgroundColor?.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)), UIColor.white)
        controller.view.endEditing(true)
        controller.show(.icons, animated: false)
        let generate = try XCTUnwrap(buttons(in: controller.view).first { $0.configuration?.title == "Generate an icon" })
        generate.sendActions(for: .touchUpInside)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(generate.isEnabled)
        XCTAssertEqual(controller.draft.icon, "generated:draft-job")
        XCTAssertFalse(controller.draft.generateAfterSave, "Saving adopts the draft instead of starting a duplicate job")
        let progress = try XCTUnwrap(controller.view.allFormSubviews.compactMap { $0 as? UIProgressView }.first)
        XCTAssertFalse(progress.isHidden)
        XCTAssertLessThan(progress.progress, 1)
        XCTAssertTrue(controller.view.allFormSubviews.compactMap { $0 as? UILabel }.contains { $0.text?.contains("4 previous generations") == true })
        snapshot(window, name: "Create-Icon-Historical-Progress")
    }

    func testEditSheetLoadsSavedDetailsWithoutChangingTheIcon() async throws {
        let exercise = CatalogExercise(id: "bench", name: "Bench", exerciseType: "barbell", categories: [], activations: [], isArchived: false, icon: "ExerciseIcons/benchpress")
        let presentation = CreateExerciseViewController.sheet(store: store(), editing: exercise) { _ in XCTFail("Preview must never save") }
        let controller = try XCTUnwrap((presentation as? UINavigationController)?.viewControllers.first as? CreateExerciseViewController)
        let window = try await host(presentation, dark: true)
        defer { window.isHidden = true }
        XCTAssertEqual(controller.draft.description, "Saved setup cue")
        XCTAssertFalse(controller.draft.iconDirty)
        XCTAssertEqual(controller.draft.activations["upper"], 65)
        snapshot(window, name: "Edit-Basics-Dark")
        controller.advance()
        try await Task.sleep(nanoseconds: 350_000_000)
        window.layoutIfNeeded()
        snapshot(window, name: "Edit-Equipment-Dark")
        controller.advance()
        try await Task.sleep(nanoseconds: 350_000_000)
        window.layoutIfNeeded()
        XCTAssertEqual(controller.draft.activations["upper"], 65, "Existing activations must not trigger an automatic replacement estimate")
        try assertPrimaryVisible(window, controller: controller)
        snapshot(window, name: "Edit-Muscles-Dark")
    }
    func testCreateSendsDescriptionArtworkAndActivationsInOneMutation() async throws {
        ExerciseFormURLProtocol.clearMutations()
        let id = try await store().createExercise(name: "Cable Press", type: "cable", activations: ["upper": 80], description: "  Setup cue  ", icon: "ExerciseIcons/cable")
        XCTAssertEqual(id, "new-exercise")
        let writes = ExerciseFormURLProtocol.mutations()
        XCTAssertEqual(writes.count, 1, "Creating with details must not follow up with a second edit mutation")
        let write = try XCTUnwrap(writes.first)
        XCTAssertEqual(write["path"] as? String, "exercises:createExercise")
        let args = try XCTUnwrap(write["args"] as? [String: Any])
        XCTAssertEqual(args["description"] as? String, "Setup cue")
        XCTAssertEqual(args["icon"] as? String, "ExerciseIcons/cable")
        XCTAssertEqual((args["muscleActivations"] as? [[String: Any]])?.first?["activationPercent"] as? Int, 80)
    }
    func testEditDistinguishesPreservingArtworkFromReturningToTheDefault() async throws {
        ExerciseFormURLProtocol.clearMutations()
        let store = store()
        try await store.updateExercise("bench", name: "Bench", type: "barbell", activations: ["upper": 65], description: "Cue")
        try await store.updateExercise("bench", name: "Bench", type: "barbell", activations: ["upper": 65], description: "Cue", preserveIcon: false)
        let writes = ExerciseFormURLProtocol.mutations()
        XCTAssertEqual(writes.count, 2)
        let first = try XCTUnwrap(writes.first?["args"] as? [String: Any])
        let last = try XCTUnwrap(writes.last?["args"] as? [String: Any])
        XCTAssertEqual(first["preserveIcon"] as? Bool, true)
        XCTAssertEqual(last["preserveIcon"] as? Bool, false)
        XCTAssertNil(last["icon"], "Clearing an icon uses the equipment default, rather than storing an invented replacement")
    }
    func testLateEditResponseDoesNotOverwriteTyping() async throws {
        let exercise = CatalogExercise(id: "bench", name: "Bench", exerciseType: "barbell", categories: [], activations: [], isArchived: false)
        let controller = CreateExerciseViewController(store: store(), editing: exercise) { _ in }
        controller.loadViewIfNeeded()
        let field = try XCTUnwrap(fields(in: controller.view).first)
        field.text = "My edited name"; field.sendActions(for: .editingChanged)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(controller.draft.name, "My edited name")
        XCTAssertEqual(field.text, "My edited name")
    }
    func testCreateSheetUsesCloseButtonInsteadOfCheckmark() async throws {
        let presentation = CreateExerciseViewController.sheet(store: store(), name: "Cable Press") { _ in XCTFail("Close must never save") }
        let controller = try XCTUnwrap((presentation as? UINavigationController)?.viewControllers.first as? CreateExerciseViewController)
        let window = try await host(presentation)
        defer { window.isHidden = true }
        XCTAssertNotNil(control(id: "exercise.close", in: controller.view))
        XCTAssertNil(control(id: "exercise.save", in: controller.view))
    }
    func testEditSheetTopRightCheckmarkSavesImmediatelyFromAnyStep() async throws {
        ExerciseFormURLProtocol.clearMutations()
        let exercise = CatalogExercise(id: "bench", name: "Bench", exerciseType: "barbell", categories: [], activations: [], isArchived: false, icon: "ExerciseIcons/barbell")
        var savedId: String?
        let presentation = CreateExerciseViewController.sheet(store: store(), editing: exercise, onDiscard: { _ in
            XCTFail("Saving must not trigger discard")
        }) { id in
            savedId = id
        }
        let controller = try XCTUnwrap((presentation as? UINavigationController)?.viewControllers.first as? CreateExerciseViewController)
        let window = try await host(presentation)
        defer { window.isHidden = true }
        XCTAssertNil(control(id: "exercise.close", in: controller.view))
        let saveButton = try XCTUnwrap(control(id: "exercise.save", in: controller.view))
        XCTAssertTrue(saveButton.isEnabled)
        controller.advance()
        try await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertEqual(controller.step, .type)
        let picker = try XCTUnwrap(controller.view.allFormSubviews.compactMap { $0 as? UIPickerView }.first)
        controller.pickerView(picker, didSelectRow: 0, inComponent: 0)
        saveButton.sendActions(for: .touchUpInside)
        try await Task.sleep(nanoseconds: 400_000_000)
        let writes = ExerciseFormURLProtocol.mutations()
        XCTAssertEqual(writes.count, 1)
        XCTAssertEqual(writes.first?["path"] as? String, "exercises:updateExercise")
        let args = try XCTUnwrap(writes.first?["args"] as? [String: Any])
        XCTAssertEqual(args["exerciseType"] as? String, "dumbbell")
        XCTAssertEqual(savedId, "bench")
    }
    func testEditSheetCheckmarkDisablesWhenNameIsCleared() async throws {
        let exercise = CatalogExercise(id: "bench", name: "Bench", exerciseType: "barbell", categories: [], activations: [], isArchived: false)
        let presentation = CreateExerciseViewController.sheet(store: store(), editing: exercise) { _ in }
        let controller = try XCTUnwrap((presentation as? UINavigationController)?.viewControllers.first as? CreateExerciseViewController)
        let window = try await host(presentation)
        defer { window.isHidden = true }
        let saveButton = try XCTUnwrap(control(id: "exercise.save", in: controller.view))
        XCTAssertTrue(saveButton.isEnabled)
        let field = try XCTUnwrap(fields(in: controller.view).first)
        field.text = "   "; field.sendActions(for: .editingChanged)
        XCTAssertFalse(saveButton.isEnabled)
    }
    func testEditSheetDismissWithoutChangesDoesNotDiscard() async throws {
        let exercise = CatalogExercise(id: "bench", name: "Bench", exerciseType: "barbell", categories: [], activations: [], isArchived: false, icon: "ExerciseIcons/benchpress")
        var discarded: CreateExerciseViewController.EditDraftSnapshot?
        let presentation = CreateExerciseViewController.sheet(store: store(), editing: exercise, onDiscard: { discarded = $0 }) { _ in }
        let window = try await host(presentation)
        defer { window.isHidden = true }
        presentation.dismiss(animated: false)
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertNil(discarded)
    }
    func testEditSheetDismissWithUnsavedEditsDiscardsAndUndoRestoresState() async throws {
        ExerciseFormURLProtocol.clearMutations()
        let exercise = CatalogExercise(id: "bench", name: "Bench", exerciseType: "barbell", categories: [], activations: [], isArchived: false, icon: "ExerciseIcons/barbell")
        var discarded: CreateExerciseViewController.EditDraftSnapshot?
        let presentation = CreateExerciseViewController.sheet(store: store(), editing: exercise, onDiscard: { discarded = $0 }) { _ in
            XCTFail("Dismiss must cancel, not save")
        }
        let controller = try XCTUnwrap((presentation as? UINavigationController)?.viewControllers.first as? CreateExerciseViewController)
        let window = try await host(presentation)
        defer { window.isHidden = true }
        let field = try XCTUnwrap(fields(in: controller.view).first)
        field.text = "Paused Bench"; field.sendActions(for: .editingChanged)
        controller.advance()
        try await Task.sleep(nanoseconds: 350_000_000)
        let picker = try XCTUnwrap(controller.view.allFormSubviews.compactMap { $0 as? UIPickerView }.first)
        controller.pickerView(picker, didSelectRow: 0, inComponent: 0)
        presentation.dismiss(animated: false)
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertTrue(ExerciseFormURLProtocol.mutations().isEmpty, "Dismissing must not save edits")
        let snapshot = try XCTUnwrap(discarded)
        XCTAssertEqual(snapshot.step, .type)
        XCTAssertEqual(snapshot.draft.name, "Paused Bench")
        XCTAssertEqual(snapshot.draft.type, "dumbbell")

        let reopened = CreateExerciseViewController.sheet(store: store(), restoring: snapshot) { _ in }
        let reopenedController = try XCTUnwrap((reopened as? UINavigationController)?.viewControllers.first as? CreateExerciseViewController)
        window.rootViewController?.present(reopened, animated: false)
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(reopenedController.step, .type)
        XCTAssertEqual(reopenedController.draft.name, "Paused Bench")
        XCTAssertEqual(reopenedController.draft.type, "dumbbell")
        XCTAssertTrue(reopenedController.hasUnsavedChanges)
    }
    func testCreateSheetKeepsAccessoryAndHeightStableWhileTypingCompletions() async throws {
        let presentation = CreateExerciseViewController.sheet(store: store(), name: "Testing Ba") { _ in XCTFail("Preview must never save") }
        let controller = try XCTUnwrap((presentation as? UINavigationController)?.viewControllers.first as? CreateExerciseViewController)
        let window = try await host(presentation)
        defer { window.isHidden = true }

        let field = try XCTUnwrap(fields(in: controller.view).first)
        let description = try XCTUnwrap(controller.view.allFormSubviews.compactMap { $0 as? UITextView }.first)
        let primary = try XCTUnwrap(control(id: "exercise.primary", in: controller.view))
        let toolbar = try XCTUnwrap(field.inputAccessoryView as? UIToolbar)
        let descriptionToolbar = try XCTUnwrap(description.inputAccessoryView as? UIToolbar)

        let initialHeight = controller.view.bounds.height
        let initialDescriptionHeight = description.bounds.height
        XCTAssertEqual(toolbar.items?.compactMap(\.title), ["Back", "Barbell"])
        XCTAssertTrue(primary.isEnabled)

        field.text = "Testing Barbell"
        field.sendActions(for: .editingChanged)
        window.layoutIfNeeded()
        XCTAssertTrue(field.inputAccessoryView === toolbar, "Completing a word must keep the accessory toolbar mounted without reloading input views")
        XCTAssertEqual(toolbar.items?.compactMap(\.title), [])
        XCTAssertEqual(controller.view.bounds.height, initialHeight, accuracy: 0.5)
        XCTAssertEqual(description.bounds.height, initialDescriptionHeight, accuracy: 0.5)
        XCTAssertTrue(primary.isEnabled)

        field.text = "Testing Barbell Something So Sh"
        field.sendActions(for: .editingChanged)
        window.layoutIfNeeded()
        XCTAssertTrue(field.inputAccessoryView === toolbar)
        XCTAssertEqual(toolbar.items?.compactMap(\.title), ["Shoulder"])
        XCTAssertEqual(controller.view.bounds.height, initialHeight, accuracy: 0.5)

        field.text = "Testing Barbell Something So Shoulder"
        field.sendActions(for: .editingChanged)
        window.layoutIfNeeded()
        XCTAssertTrue(field.inputAccessoryView === toolbar)
        XCTAssertEqual(toolbar.items?.compactMap(\.title), [])
        XCTAssertEqual(controller.view.bounds.height, initialHeight, accuracy: 0.5)
        XCTAssertEqual(description.bounds.height, initialDescriptionHeight, accuracy: 0.5)

        description.becomeFirstResponder()
        window.layoutIfNeeded()
        XCTAssertTrue(description.inputAccessoryView === descriptionToolbar)
        XCTAssertEqual(controller.view.bounds.height, initialHeight, accuracy: 0.5)
        XCTAssertTrue(primary.isEnabled)
    }
}

private extension UIView {
    var allFormSubviews: [UIView] { subviews + subviews.flatMap(\.allFormSubviews) }
}

private final class ExerciseFormURLProtocol: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var writes: [[String: Any]] = []
    static func clearMutations() { lock.lock(); defer { lock.unlock() }; writes = [] }
    static func mutations() -> [[String: Any]] { lock.lock(); defer { lock.unlock() }; return writes }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "exercise-form-tests.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var data = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }; data.append(buffer, count: count)
            }
            body = data
        }
        let object = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let path = object?["path"] as? String ?? ""
        if request.url?.path == "/api/mutation", let object {
            Self.lock.lock(); Self.writes.append(object); Self.lock.unlock()
        }
        let value: String
        switch path {
        case "exercises:listMuscleGroupsForPicker":
            value = #"[{"id":"chest","name":"Chest","muscles":[{"id":"upper","name":"Upper Chest"},{"id":"lower","name":"Lower Chest"}]},{"id":"shoulders","name":"Shoulders","muscles":[{"id":"front","name":"Front Delts"}]},{"id":"triceps","name":"Triceps","muscles":[{"id":"triceps-muscle","name":"Triceps"}]},{"id":"back","name":"Back","muscles":[{"id":"lats","name":"Lats"}]},{"id":"legs","name":"Upper Legs","muscles":[{"id":"quads","name":"Quadriceps"}]}]"#
        case "sessions:getExerciseOverview":
            value = #"{"exercise":{"name":"Bench Press","description":"Saved setup cue","exerciseType":"barbell","icon":"ExerciseIcons/benchpress"},"activations":[{"muscleGroupId":"upper","activationPercent":65},{"muscleGroupId":"lower","activationPercent":90}]}"#
        case "exerciseEstimation:estimateMuscleActivations":
            value = #"{"activations":[{"muscleGroupId":"upper","activationPercent":80},{"muscleGroupId":"lower","activationPercent":95},{"muscleGroupId":"front","activationPercent":35},{"muscleGroupId":"triceps-muscle","activationPercent":50}]}"#
        case "exerciseDraftSuggestions:suggest": value = #"{"exerciseType":"cable","icon":"ExerciseIcons/cable","activations":[{"muscleGroupId":"upper","activationPercent":80},{"muscleGroupId":"lower","activationPercent":95}]}"#
        case "exerciseDescriptions:generate": value = #"{"description":"Set up with a stable stance. Press smoothly while keeping your wrists aligned."}"#
        case "exerciseIcons:generationTiming": value = #"{"sampleCount":4,"medianDurationMs":60000}"#
        case "exerciseIcons:startDraft": value = #""draft-job""#
        case "exerciseIcons:draftState": value = #"{"status":"generating","icon":null,"error":null}"#
        case "exerciseIcons:list", "exercises:listAllExercisesWithCategoriesAndActivations", "home:recommendedToTrain", "home:muscleUsageSummary", "home:recentExercises", "sessions:recentExercisesFromOthers": value = "[]"
        case "exercises:createExercise": value = #"{"_id":"new-exercise"}"#
        case "exercises:updateExercise": value = #"{"_id":"bench"}"#
        case "users:me": value = #"{"name":"Preview","gender":"male"}"#
        case "home:unfinishedSession": value = #"{"hasUnfinished":false,"session":null}"#
        default:
            XCTFail("Unexpected request in sheet preview: \(path)")
            value = "null"
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{\"status\":\"success\",\"value\":\(value)}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
