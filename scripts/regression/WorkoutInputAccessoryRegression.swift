// Compiled with the production text field/accessory by WorkoutInputAccessoryRegression.py.
import SwiftUI
import UIKit

// Only the surrounding domain and haptics are doubled; the bridge and accessory are real.
enum WorkoutField {
    enum Kind { case weight, reps, duration, effort }
}
enum WorkoutHaptics {
    static func mediumImpact() {}
    static func lightImpact() {}
    static func success() {}
}

@MainActor
final class InputFixture: ObservableObject {
    @Published var values = ["20", "40"]
    @Published var row = 0
    @Published var focused = true
    var accepted = ""
}

struct InputFixtureView: View {
    @ObservedObject var fixture: InputFixture

    var body: some View {
        let row = fixture.row
        let snapshot = fixture.values[row]
        SelectAllTextField(
            text: Binding(get: { fixture.values[row] }, set: { fixture.values[row] = $0 }),
            isFocused: $fixture.focused,
            keyboard: .decimalPad,
            fieldKind: .weight,
            prRepsSuggestion: nil,
            recentWeightSuggestion: 25,
            accessoryWeight: Binding(get: { fixture.values[row] }, set: { fixture.values[row] = $0 }),
            accessoryReps: .constant("8"),
            onAccessoryDismiss: { fixture.focused = false },
            onAccessoryAccept: { fixture.accepted = snapshot }
        )
        .frame(width: 160, height: 48)
    }
}

@main
final class InputRegressionApp: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Regression", sessionRole: session.role)
        configuration.delegateClass = InputRegressionScene.self
        return configuration
    }
}

final class InputRegressionScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let fixture = InputFixture()
        let controller = UIHostingController(rootView: AnyView(InputFixtureView(fixture: fixture)))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        Task { @MainActor in
            await settle()
            var failures: [String] = []
            // The focused mode checks pager accessibility policy only; the
            // default run still exercises the full keyboard bridge first.
            if !CommandLine.arguments.contains("--reduce-motion-pager") && !CommandLine.arguments.contains("--pagination-button") {
                guard let field = findField(controller.view),
                      let host = field.inputAccessoryView as? KeyboardAccessoryHostView else {
                    finish(["text field and keyboard accessory did not mount"])
                }
                // The suggestion remains 25 throughout: updating only when suggestion
                // numbers change must not leave the Done callback on the original draft.
                field.text = "22"
                field.sendActions(for: .editingChanged)
                await settle()
                accessory(host).accept()
                if fixture.accepted != "22" {
                    failures.append("Done accepted stale draft \(fixture.accepted), expected 22")
                }
                if field.inputAccessoryView !== host {
                    failures.append("typing replaced the accessory host")
                }
                // Representable identity survives a binding handoff (ghost materialization).
                fixture.row = 1
                await settle()
                field.text = "45"
                field.sendActions(for: .editingChanged)
                await settle()
                if fixture.values != ["22", "45"] {
                    failures.append("coordinator wrote through a stale row binding: \(fixture.values)")
                }
                accessory(host).weight = "47.5"
                await settle()
                accessory(host).accept()
                if fixture.values != ["22", "47.5"] || fixture.accepted != "47.5" {
                    failures.append("suggestion/Done used stale accessory bindings or callbacks")
                }
            }
            fixture.focused = false
            let pagerSettings = PagerLayoutSettings()
            controller.rootView = AnyView(PagerLayoutFixture(settings: pagerSettings))
            await settle()
            await settle()
            let views = descendants(controller.view)
            guard let pager = views.compactMap({ $0 as? UIScrollView }).first(where: { $0.contentSize.width > $0.bounds.width * 1.5 }),
                  let marker = views.compactMap({ $0 as? PagerLayoutMarker }).first(where: { $0.accessibilityIdentifier == "pager-end" }),
                  let startMarker = views.compactMap({ $0 as? PagerLayoutMarker }).first(where: { $0.accessibilityIdentifier == "pager-start" }) else {
                finish(failures + ["pager and layout probe did not mount"])
            }
            // SwiftUI can retain a UIKit scroll surface as tall as its tallest
            // child while clipping its viewport. Measure the actual section's
            // layout, accounting for its existing -12pt bottom overlap.
            @MainActor func viewportHeight() -> CGFloat {
                marker.convert(.zero, to: window).y - startMarker.convert(.zero, to: window).y + 12
            }
            let mapHeight = viewportHeight()
            if abs(mapHeight - 220) > 1 {
                failures.append("body map reserves the taller goals page: \(mapHeight) points")
            }
            if CommandLine.arguments.contains("--pagination-button") {
                if PagerContentProbe.indicatorSize.width < 44 || PagerContentProbe.indicatorSize.height < 44 {
                    failures.append("pagination button needs a 44pt touch target, got \(PagerContentProbe.indicatorSize)")
                }
                for page in [1, 0] {
                    guard let activate = PagerContentProbe.activateIndicator else {
                        finish(failures + ["pagination button did not mount"])
                    }
                    activate()
                    await settle()
                    await settle()
                    if abs(pager.contentOffset.x - CGFloat(page) * pager.bounds.width) > 1 {
                        failures.append("pagination button did not toggle to page \(page)")
                    }
                    let expectedHeight: CGFloat = page == 1 ? 360 : 220
                    if abs(viewportHeight() - expectedHeight) > 1 {
                        failures.append("pagination button did not update the container height")
                    }
                }
                finish(failures)
            }
            if CommandLine.arguments.contains("--reduce-motion-pager") {
                for progress: CGFloat in [0.25, 0.75, 1, 0] {
                    pager.setContentOffset(CGPoint(x: pager.bounds.width * progress, y: 0), animated: false)
                    try? await Task.sleep(for: .milliseconds(30))
                    let expectedHeight: CGFloat = progress >= 0.5 ? 360 : 220
                    if abs(viewportHeight() - expectedHeight) > 1 {
                        failures.append("Reduce Motion should use the selected page height without continuous resizing")
                    }
                }
                finish(failures)
            }
            let mapPosition = marker.convert(.zero, to: window).y
            PagerContentProbe.mapBodyUpdates = 0
            for step in 0...10 {
                pager.setContentOffset(CGPoint(x: pager.bounds.width * CGFloat(step) / 10, y: 0), animated: false)
                try? await Task.sleep(for: .milliseconds(30))
                let expectedHeight = 220 + 140 * CGFloat(step) / 10
                if abs(viewportHeight() - expectedHeight) > 4 {
                    failures.append("swipe step \(step) has height \(viewportHeight()), expected \(expectedHeight) to follow horizontal progress")
                }
            }
            if PagerContentProbe.mapBodyUpdates > 2 {
                failures.append("continuous swipe rebuilt map content \(PagerContentProbe.mapBodyUpdates) times")
            }
            // A slow reverse and an abandoned swipe must track the same path.
            for progress: CGFloat in [0.8, 0.6, 0.4, 0.2, 0.4, 0.2, 0, 0.25, 0.5, 0.75, 1] {
                pager.setContentOffset(CGPoint(x: pager.bounds.width * progress, y: 0), animated: false)
                try? await Task.sleep(for: .milliseconds(30))
                let expectedHeight = 220 + 140 * progress
                if abs(viewportHeight() - expectedHeight) > 4 {
                    failures.append("reversed swipe height \(viewportHeight()) did not follow progress \(progress)")
                }
            }
            await settle()
            if abs(viewportHeight() - 360) > 1 {
                failures.append("weekly targets did not receive their measured height: \(viewportHeight())")
            }
            let goalsPosition = marker.convert(.zero, to: window).y
            if abs(goalsPosition - mapPosition - 140) > 1 {
                failures.append("following workout content did not follow the selected page height")
            }
            for height: CGFloat in [420, 180] {
                pagerSettings.goalsHeight = height
                await settle()
                if abs(viewportHeight() - height) > 1 {
                    failures.append("weekly targets retained an obsolete height after content changed: \(viewportHeight()), expected \(height)")
                }
            }
            // Shorter goals must interpolate too, and overscroll must clamp.
            for progress: CGFloat in [1.1, 0.75, 0.5, 0.25, 0, -0.1] {
                pager.setContentOffset(CGPoint(x: pager.bounds.width * progress, y: 0), animated: false)
                try? await Task.sleep(for: .milliseconds(30))
                let expectedHeight = 220 - 40 * min(1, max(0, progress))
                if abs(viewportHeight() - expectedHeight) > 4 {
                    failures.append("short goals/overscroll height \(viewportHeight()) did not follow progress \(progress)")
                }
            }
            pager.setContentOffset(.zero, animated: false)
            await settle()
            await settle()
            if abs(viewportHeight() - 220) > 1 || abs(marker.convert(.zero, to: window).y - mapPosition) > 1 {
                failures.append("returning to body map retained extra weekly-target space")
            }
            finish(failures)
        }
    }

    private func settle() async {
        try? await Task.sleep(for: .milliseconds(250))
    }

    private func findField(_ view: UIView) -> UITextField? {
        if let field = view as? UITextField { return field }
        return view.subviews.lazy.compactMap(findField).first
    }

    private func descendants(_ view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap(descendants)
    }

    private func accessory(_ host: KeyboardAccessoryHostView) -> KeyboardAccessory {
        // Inspect the real hosted view without adding test-only hooks to production.
        for child in Mirror(reflecting: host).children {
            if let controller = child.value as? UIHostingController<KeyboardAccessory> {
                return controller.rootView
            }
        }
        finish(["accessory hosting controller not found"])
    }

    private func finish(_ failures: [String]) -> Never {
        let result = failures.isEmpty ? "PASS: workout input accessory and pager layout regressions" : "FAIL: " + failures.joined(separator: "; ")
        print(result)
        fflush(stdout)
        exit(failures.isEmpty ? 0 : 1)
    }
}
