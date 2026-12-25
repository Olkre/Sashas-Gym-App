// Renders the production pager without workout data or a backend.
import SwiftUI
import UIKit

@MainActor
final class ExercisePagerFixtureModel: ObservableObject {
    @Published var selectedIndex = 2
    @Published var ids = Array(0..<7)
    @Published var revision = 0
    @Published var isPresented = true
    var pages: [Int: ExercisePagerFixturePage] = [:]
    var scrollingPage: Int?
    var reports = 0
}

final class ExercisePagerFixturePage: UIView {
    var effectsEnabled = false
    var id = 0
    var revision = 0
    var inheritedDarkMode = false
    weak var model: ExercisePagerFixtureModel?
}

struct ExercisePagerProbe: UIViewRepresentable {
    let id: Int
    let revision: Int
    let effectsEnabled: Bool
    let model: ExercisePagerFixtureModel

    func makeUIView(context: Context) -> ExercisePagerFixturePage {
        let view = ExercisePagerFixturePage()
        view.id = id
        view.model = model
        view.backgroundColor = .secondarySystemBackground
        model.pages[id] = view
        return view
    }

    func updateUIView(_ view: ExercisePagerFixturePage, context: Context) {
        view.effectsEnabled = effectsEnabled
        view.revision = revision
        view.inheritedDarkMode = context.environment.colorScheme == .dark
    }

    static func dismantleUIView(_ view: ExercisePagerFixturePage, coordinator: ()) {
        if view.model?.pages[view.id] === view { view.model?.pages.removeValue(forKey: view.id) }
    }
}

struct ExercisePagerFixture: View {
    @ObservedObject var model: ExercisePagerFixtureModel
    var body: some View {
        if model.isPresented {
            SessionExercisePager(pageIDs: model.ids, selectedIndex: $model.selectedIndex,
                                 onScrollingPageChange: { model.scrollingPage = $0; model.reports += 1 }) { index, effectsEnabled in
                ExercisePagerProbe(id: model.ids[index], revision: model.revision, effectsEnabled: effectsEnabled, model: model)
                    .id(model.ids[index])
            }
            .environment(\.colorScheme, .dark)
            .frame(width: 320, height: 600)
        }
    }
}

@main
final class ExercisePagerRegressionApp: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Pager", sessionRole: session.role)
        configuration.delegateClass = ExercisePagerRegressionScene.self
        return configuration
    }
}

final class ExercisePagerRegressionScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let model = ExercisePagerFixtureModel()
        let host = UIHostingController(rootView: ExercisePagerFixture(model: model))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        self.window = window
        window.makeKeyAndVisible()
        Task { @MainActor in
            func wait() async { try? await Task.sleep(for: .milliseconds(400)) }
            func check(_ condition: Bool, _ message: String) {
                if !condition { print("FAIL: \(message)"); fflush(stdout); exit(1) }
            }
            @MainActor func findPager(_ root: UIViewController) -> UIPageViewController? {
                if let pager = root as? UIPageViewController { return pager }
                return root.children.lazy.compactMap { findPager($0) }.first
            }
            await wait()
            guard let pager = findPager(host), let scroll = pager.view.subviews.compactMap({ $0 as? UIScrollView }).first else {
                check(false, "Native page controller not found"); return
            }
            @MainActor func visibleID() -> Int? {
                guard let visible = pager.viewControllers?.first else { return nil }
                return model.pages.first { $0.value.isDescendant(of: visible.view) }?.key
            }
            @MainActor func checkSelected(_ message: String) {
                check(model.ids.indices.contains(model.selectedIndex), message + ": invalid selection")
                check(visibleID() == model.ids[model.selectedIndex], message + ": selected editor not visible")
            }
            check(Set(model.pages.keys) == Set([1, 2, 3]), "Initial neighbors were not prepared: \(model.pages.keys.sorted())")
            checkSelected("Initial selection")
            check(model.pages[2]?.effectsEnabled == true && model.pages[1]?.effectsEnabled == false
                  && model.pages[3]?.effectsEnabled == false, "Offscreen effects remained enabled")
            check(model.pages.values.allSatisfy(\.inheritedDarkMode), "SwiftUI environment was lost in UIKit hosts")
            let previous = model.pages[2], destination = model.pages[3]
            var initial = pager.viewControllers!
            var next = pager.dataSource!.pageViewController(pager, viewControllerAfter: initial[0])
            pager.delegate!.pageViewController?(pager, willTransitionTo: [next!])
            await wait()
            check(model.pages.values.allSatisfy { !$0.effectsEnabled }, "Effects did not pause during transition")
            check(model.selectedIndex == 2, "Selection committed before settlement")
            // Replay native offset progress without publishing a SwiftUI update on every frame.
            let reports = model.reports
            for step in 0..<50 {
                scroll.contentOffset.x = scroll.bounds.width * (1 + CGFloat(step) / 100)
            }
            check(model.reports == reports, "Sub-page progress caused repeated SwiftUI publications")
            scroll.contentOffset.x = scroll.bounds.width * 1.6
            check(model.scrollingPage == 3, "Live indicator did not follow the destination")
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                pager.setViewControllers([next!], direction: .forward, animated: true) { _ in continuation.resume() }
            }
            pager.delegate!.pageViewController?(pager, didFinishAnimating: true,
                                               previousViewControllers: initial, transitionCompleted: true)
            await wait()
            check(model.selectedIndex == 3 && Set(model.pages.keys) == Set([2, 3, 4]), "Settlement did not replenish bounded neighbors")
            check(model.pages[2] === previous && model.pages[3] === destination, "Adjacent editors lost their state")
            check(model.pages[3]?.effectsEnabled == true && model.scrollingPage == nil, "Settled effects/indicator did not resume")
            model.revision = 10
            await wait()
            check(model.pages[3] === destination && destination?.revision == 10, "Data update rebuilt or failed to refresh an editor")
            initial.removeAll()
            next = nil
            model.selectedIndex = 5
            await wait()
            checkSelected("Distant dot selection")
            check(Set(model.pages.keys) == Set([4, 5, 6]), "Distant selection retained unbounded editors: \(model.pages.keys.sorted())")
            // Canceled swipe keeps the old selection and resumes its effects.
            var beforeCancel = pager.viewControllers!
            var neighbor = pager.dataSource!.pageViewController(pager, viewControllerBefore: beforeCancel[0])
            pager.delegate!.pageViewController?(pager, willTransitionTo: [neighbor!])
            pager.delegate!.pageViewController?(pager, didFinishAnimating: true,
                                               previousViewControllers: beforeCancel, transitionCompleted: false)
            await wait()
            checkSelected("Canceled swipe")
            check(model.selectedIndex == 5 && model.pages[5]?.effectsEnabled == true, "Canceled swipe changed selection/effects")
            // Dot selection arriving during a transition must win once UIKit settles.
            pager.delegate!.pageViewController?(pager, willTransitionTo: [neighbor!])
            model.selectedIndex = 0
            await wait()
            pager.delegate!.pageViewController?(pager, didFinishAnimating: true,
                                               previousViewControllers: beforeCancel, transitionCompleted: false)
            await wait()
            checkSelected("Dot selection during swipe")
            check(model.selectedIndex == 0, "Pending dot selection was lost")
            beforeCancel.removeAll()
            neighbor = nil
            let zero = model.pages[0]
            model.ids.append(7)
            await wait()
            check(model.pages[0] === zero, "Appending rebuilt the current editor")
            model.selectedIndex = 7
            await wait()
            checkSelected("Appended exercise")
            check(Set(model.pages.keys) == Set([6, 7]), "Appending did not prepare neighbors")
            model.ids = [0, 1]
            await wait()
            check(model.selectedIndex == 1, "Removal did not clamp selection")
            checkSelected("Removal")
            // A same-count replacement must not reuse the removed exercise's editor.
            model.ids = [0, 90]
            await wait()
            checkSelected("Same-count replacement")
            check(model.pages[1] == nil && model.pages[90] != nil, "Replacement inherited removed exercise state")
            let ninety = model.pages[90]
            model.ids = [90, 0]
            model.selectedIndex = 0
            await wait()
            checkSelected("Reordering")
            check(model.pages[90] === ninety, "Reorder discarded stable exercise state")
            model.ids = []
            await wait()
            check(model.pages.isEmpty, "Empty pager retained editors")
            model.ids = [100]
            model.selectedIndex = 0
            await wait()
            checkSelected("First added exercise")
            check(pager.dataSource!.pageViewController(pager, viewControllerAfter: pager.viewControllers![0]) == nil,
                  "Single exercise has a next page")
            model.isPresented = false
            await wait()
            pager.view.setNeedsLayout()
            pager.view.layoutIfNeeded()
            check(pager.delegate == nil && pager.dataSource == nil, "Dismantled pager retained its callbacks")
            print("PASS: UIKit paging, bounded preparation/reuse, effects, environment, progress publications, cancel, dot jumps, additions, replacement, reorder, removal and teardown")
            fflush(stdout)
            exit(0)
        }
    }
}
