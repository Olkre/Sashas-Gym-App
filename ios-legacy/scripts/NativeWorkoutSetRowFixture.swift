import Combine
import SwiftUI
import UIKit

@MainActor final class NativeRowHarnessModel: ObservableObject {
    @Published var weight: Double = 135
    @Published var reps = 8
    @Published var expanded = false
}

struct NativeRowHarness: View {
    @ObservedObject var model: NativeRowHarnessModel
    var body: some View {
        NativeSetRulerPicker(weight: $model.weight, reps: $model.reps, isExpanded: $model.expanded,
            setNumber: 2, isSuggested: false, repHistory: [], recentWeights: [], bestEverWeights: [],
            onCopy: {}, onRemove: {}, onInteractionChanged: { _ in }, onReplayPersonalRecord: { _ in }, backgroundColor: .white)
    }
}

@main final class NativeRowsApp: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Rows", sessionRole: session.role)
        config.delegateClass = NativeRowsScene.self
        return config
    }
}

final class NativeRowsScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let controller = UIViewController()
        controller.view.backgroundColor = .systemGroupedBackground
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        self.window = window
        window.makeKeyAndVisible()
        Task { @MainActor in
            func check(_ pass: Bool, _ message: String) {
                if !pass { print("FAIL: \(message)"); fflush(stdout); exit(1) }
            }
            let collapsed = NativeWorkoutSetRow(frame: CGRect(x: 0, y: 0, width: 350, height: 64))
            collapsed.configure(weight: 100, reps: 8, expanded: false, number: 1, suggested: false,
                history: [], recent: [], best: [], background: .white, enabled: true)
            check(collapsed.subviews.count == 1, "Collapsed rows allocated ruler cards before expansion")
            let row = NativeWorkoutSetRow(frame: CGRect(x: 20, y: 130, width: 350, height: 320))
            controller.view.addSubview(row)
            var values: [(Double, Int)] = []
            var events: [String] = []
            row.onChange = { values.append(($0, $1)); events.append("value") }
            row.onInteractionChanged = { events.append($0 ? "start" : "end") }
            @MainActor func configure(_ expanded: Bool = true, _ enabled: Bool = true) {
                row.configure(weight: 100, reps: 8, expanded: expanded, number: 1, suggested: false,
                    history: [(100, 8), (150, 5)], recent: [100], best: [150], background: .secondarySystemGroupedBackground, enabled: enabled)
                row.layoutIfNeeded()
            }
            configure()
            let weightRuler = row.weightCard.ruler
            let repsRuler = row.repsCard.ruler
            row.weightCard.ruler.onInteractionChanged?(true)
            for value in 101...200 { row.weightCard.ruler.onChange?(Double(value)) }
            check(values.isEmpty, "Dragging published every tick to SwiftUI")
            row.weightCard.ruler.onInteractionChanged?(false)
            check(values.count == 1 && values[0].0 == 200, "Gesture settlement lost its newest value")
            check(events.last == "end", "Settled values were not followed by interaction end")
            check(events.filter { $0 == "start" }.count == 1 && events.filter { $0 == "end" }.count == 1,
                  "Gesture ticks repeatedly published interaction state to SwiftUI")
            configure(false); configure(true)
            check(row.weightCard.ruler === weightRuler && row.repsCard.ruler === repsRuler, "Expansion rebuilt native rulers")
            row.weightCard.startTyping()
            try? await Task.sleep(for: .milliseconds(250))
            @MainActor func field(in view: UIView) -> UITextField? {
                if let field = view as? UITextField { return field }
                return view.subviews.lazy.compactMap { field(in: $0) }.first
            }
            guard let input = field(in: row.weightCard) else { check(false, "Native field missing"); return }
            check(input.isFirstResponder && input.inputAccessoryView is KeyboardAccessoryHostView, "SGym keyboard accessory/focus was lost")
            input.text = "175,5"
            row.finishEditing()
            check(values.last?.0 == 175.5, "Keyboard decimal was not flushed")
            row.repsCard.startTyping()
            field(in: row.repsCard)?.text = "200"
            row.finishEditing()
            check(values.last?.1 == 50, "Keyboard reps were not clamped")
            configure(true, false)
            let count = values.count
            row.edit(weight: 500)
            row.finishEditing()
            check(values.count == count, "Read-only editor accepted an edit")
            configure()
            row.weightCard.ruler.setValue(225)
            row.weightCard.ruler.onChange?(225)
            // Record replay must see the newest pending value, not its old SwiftUI binding.
            var replayedWeight: Double?
            row.onReplayRecord = { _ in replayedWeight = values.last?.0 }
            configure(false)
            @MainActor func recordButton(in view: UIView) -> UIButton? {
                if let button = view as? UIButton, button.accessibilityLabel == "Replay personal record", !button.isHidden { return button }
                return view.subviews.lazy.compactMap { recordButton(in: $0) }.first
            }
            recordButton(in: row)?.sendActions(for: .touchUpInside)
            check(replayedWeight == 225, "Record replay saw a stale value")
            row.finishEditing()
            check(values.last?.0 == 225, "Departure flush lost the last edit")
            try? await Task.sleep(for: .milliseconds(400))
            let afterFlush = values.count
            row.finishEditing()
            check(values.count == afterFlush, "A pending task replayed the saved value")
            let model = NativeRowHarnessModel()
            let host = UIHostingController(rootView: NativeRowHarness(model: model))
            controller.addChild(host)
            host.view.frame = CGRect(x: 20, y: 500, width: 350, height: 340)
            controller.view.addSubview(host.view)
            host.didMove(toParent: controller)
            try? await Task.sleep(for: .milliseconds(200))
            @MainActor func nativeRow(in view: UIView) -> NativeWorkoutSetRow? {
                if let row = view as? NativeWorkoutSetRow { return row }
                return view.subviews.lazy.compactMap { nativeRow(in: $0) }.first
            }
            guard let bridged = nativeRow(in: host.view) else { check(false, "SwiftUI row bridge missing"); return }
            check(abs(bridged.bounds.height - 64) < 1, "Collapsed bridge height is incorrect")
            @MainActor func weightButton(in view: UIView) -> UIButton? {
                if let button = view as? UIButton, button.accessibilityLabel?.hasPrefix("Edit weight") == true { return button }
                return view.subviews.lazy.compactMap { weightButton(in: $0) }.first
            }
            weightButton(in: bridged)?.sendActions(for: .touchUpInside)
            try? await Task.sleep(for: .milliseconds(350))
            check(model.expanded && abs(bridged.bounds.height - 320) < 1, "Summary tap did not expand the bridged editor")
            check(field(in: bridged.weightCard)?.isFirstResponder == true, "Summary value tap did not focus native input")
            field(in: bridged.weightCard)?.text = "155.5"
            bridged.finishEditing()
            check(model.weight == 155.5, "Keyboard settlement did not update the SwiftUI binding")
            model.expanded = false
            try? await Task.sleep(for: .milliseconds(150))
            check(nativeRow(in: host.view) === bridged && abs(bridged.bounds.height - 64) < 1,
                  "Collapsing replaced the UIKit row or retained expanded height")
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try? image.pngData()?.write(to: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("rows.png"))
            print("PASS: native gesture settlement, retained rulers, SGym keyboard accessory, decimal/reps limits, departure flush and read-only guard")
            fflush(stdout)
            exit(0)
        }
    }
}
