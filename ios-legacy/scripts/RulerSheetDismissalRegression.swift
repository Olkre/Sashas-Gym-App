import SwiftUI
import UIKit

// Compile this fixture with FitnessValueRuler.swift and NativeSessionExerciseSheet.swift.
enum WorkoutField { enum Kind { case weight, reps, duration, effort } }
enum WorkoutHaptics { static func mediumImpact() {}; static func lightImpact() {}; static func success() {} }
enum AppTheme { static let exerciseBackground = Color.white }

@main
struct RulerSheetDismissalRegression: App {
    @State private var didRunChecks = false
    var body: some Scene {
        WindowGroup {
            Text("Ruler sheet regression")
                .onAppear {
                    guard !didRunChecks else { return }
                    didRunChecks = true
                    Task { await runChecks() }
                }
        }
    }

    @MainActor private func runChecks() async {
        let host = UIViewController()
        let ruler = FitnessValueRulerView(unit: .pounds)
        host.view.addSubview(ruler)
        ruler.setValue(35)
        ruler.frame = CGRect(x: 0, y: 0, width: 370, height: 90)
        ruler.layoutIfNeeded()
        var changes: [Double] = []
        var interactions: [Bool] = []
        ruler.onChange = { changes.append($0) }
        ruler.onInteractionChanged = { interactions.append($0) }
        ruler.scrollViewDidScroll(UIScrollView())
        let controller = NativeSessionExerciseSheet<Color>.Controller()
        let presentation = UIPresentationController(presentedViewController: host, presenting: UIViewController())
        var failures: [String] = []
        if !changes.isEmpty { failures.append("Idle UIKit callback published a ruler edit") }
        if !controller.presentationControllerShouldDismiss(presentation) { failures.append("Idle sheet cannot dismiss") }
        ruler.scrollViewWillBeginDragging(UIScrollView())
        ruler.scrollViewWillBeginDragging(UIScrollView())
        if interactions != [true] { failures.append("Drag start was not reported exactly once") }
        if controller.presentationControllerShouldDismiss(presentation) { failures.append("Ruler drag allowed sheet dismissal") }
        ruler.scrollViewDidEndDragging(UIScrollView(), willDecelerate: true)
        if interactions != [true] { failures.append("Draft was committed before momentum settled") }
        ruler.scrollViewDidEndDecelerating(UIScrollView())
        if interactions != [true, false] { failures.append("Settled drag did not release the draft") }
        if controller.presentationControllerShouldDismiss(presentation) { failures.append("Ruler flick allowed immediate sheet dismissal") }
        try? await Task.sleep(for: .milliseconds(450))
        if !controller.presentationControllerShouldDismiss(presentation) { failures.append("Sheet remains locked after gesture settles") }
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController {
            // The actual numeric bridge must start the keyboard request in the
            // same turn once attached, without another main-queue handoff.
            for unit in [FitnessRulerUnit.pounds, .reps] {
                var focused = true
                var draft = "25"
                let bridge = FitnessRulerNumberField(
                    text: Binding(get: { draft }, set: { draft = $0 }),
                    focus: Binding(get: { focused }, set: { focused = $0 }),
                    unit: unit
                )
                let coordinator = bridge.makeCoordinator()
                let field = UITextField(frame: CGRect(x: 20, y: 80, width: 120, height: 44))
                field.text = draft
                field.keyboardType = unit == .pounds ? .decimalPad : .numberPad
                field.delegate = coordinator
                root.view.addSubview(field)
                coordinator.configureAccessory(field)
                coordinator.requestFocus(field)
                if !field.isFirstResponder {
                    failures.append("\(unit) keyboard request was deferred after the input was ready")
                }
                if field.selectedTextRange.map({ field.offset(from: $0.start, to: $0.end) }) != draft.count {
                    failures.append("\(unit) input did not immediately select its value")
                }
                // Dismissal must invalidate any focus work before another field opens.
                focused = false
                coordinator.requestFocus(field)
                try? await Task.sleep(for: .milliseconds(50))
                if field.isFirstResponder { failures.append("Dismissed input stole focus") }
                field.removeFromSuperview()

                // Also exercise make/update/didMoveToWindow through SwiftUI,
                // where a newly opened row creates its native input.
                focused = true
                let editor = UIHostingController(rootView: bridge)
                root.addChild(editor)
                editor.view.frame = CGRect(x: 20, y: 80, width: 120, height: 44)
                root.view.addSubview(editor.view)
                editor.didMove(toParent: root)
                try? await Task.sleep(for: .milliseconds(100))
                if let mounted = findField(editor.view) {
                    if !mounted.isFirstResponder { failures.append("New \(unit) editor failed to focus on attachment") }
                    mounted.text = "30"
                    mounted.sendActions(for: .editingChanged)
                    if draft != "30" { failures.append("New \(unit) editor lost its text binding") }
                } else {
                    failures.append("New \(unit) editor did not mount")
                }
                focused = false
                editor.willMove(toParent: nil)
                editor.view.removeFromSuperview()
                editor.removeFromParent()
            }
            root.addChild(controller)
            root.view.addSubview(controller.view)
            controller.didMove(toParent: root)
            controller.makeDetail = { Color.blue }
            controller.onDismiss = { controller.wantsPresentation = false }
            for iteration in 0..<2 {
                controller.wantsPresentation = true
                controller.schedulePresentationUpdate()
                for _ in 0..<100 {
                    let presenting = Mirror(reflecting: controller).children.first { $0.label == "isPresenting" }?.value as? Bool ?? false
                    if controller.presentedViewController != nil && !presenting { break }
                    try? await Task.sleep(for: .milliseconds(50))
                }
                if controller.presentedViewController == nil { failures.append("Detail sheet failed to open/reopen") }
                if controller.presentedViewController?.sheetPresentationController?.prefersGrabberVisible != true {
                    failures.append("Native dismissal grabber is missing")
                }
                if controller.presentedViewController?.sheetPresentationController?.detents.count != 1 {
                    failures.append("Detail sheet changed its full-height editing space")
                }
                // A programmatic UIKit dismissal does not invoke the sheet delegate.
                let presented = controller.presentedViewController
                if let presented {
                    await withCheckedContinuation { continuation in
                        presented.dismiss(animated: false) { continuation.resume() }
                    }
                }
                try? await Task.sleep(for: .milliseconds(100))
                controller.schedulePresentationUpdate()
                try? await Task.sleep(for: .milliseconds(100))
                if controller.wantsPresentation {
                    let flags = Mirror(reflecting: controller).children.filter { ["isPresenting", "isDismissing", "updateScheduled"].contains($0.label ?? "") }.map { "\($0.label ?? "?")=\($0.value)" }.joined(separator: ", ")
                    let hosted = Mirror(reflecting: controller).children.first { $0.label == "hostedDetail" }?.value as? UIHostingController<Color>
                    failures.append("Iteration \(iteration): \(flags), presenterVisible=\(controller.view.window != nil), presented=\(controller.presentedViewController != nil), oldStillPresented=\(presented?.presentingViewController != nil), hostPresented=\(hosted?.presentingViewController != nil), sameHost=\(hosted === presented)")
                }
            }
            controller.willMove(toParent: nil)
            controller.view.removeFromSuperview()
            controller.removeFromParent()
        } else {
            failures.append("Simulator window unavailable for sheet reopen test")
        }
        let result = failures.isEmpty ? "PASS" : "FAIL\n" + failures.joined(separator: "\n")
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("result.txt")
        try! result.write(to: url, atomically: true, encoding: .utf8)
    }

    private func findField(_ view: UIView) -> UITextField? {
        if let field = view as? UITextField { return field }
        return view.subviews.lazy.compactMap(findField).first
    }
}
