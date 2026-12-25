import XCTest
import UIKit
@testable import FastGym

@MainActor
final class AddExerciseScreenTests: XCTestCase {
    func testFilterChipsSitAGapAboveTheMeasuredToolbar() {
        let gap = FilterPillPlacement.toolbarGap
        // iOS 26 on an iPhone 18 Pro: the safe area ends 10pt above the glass pills
        // (788 vs 798). The chips come down to 8pt above the pills instead of being
        // lifted by a guessed bar height on top of that.
        XCTAssertEqual(FilterPillPlacement.bottomConstant(toolbarTop: 798, safeAreaBottom: 788, toolbarHidden: false), 798 - gap - 788)
        // A standard bar: the safe area already ends at the bar. Only the gap.
        XCTAssertEqual(FilterPillPlacement.bottomConstant(toolbarTop: 776, safeAreaBottom: 776, toolbarHidden: false, isFloatingBar: false), -gap)
        // The safe area is still the home indicator; clear the part of the bar that overlaps it, plus the gap.
        XCTAssertEqual(FilterPillPlacement.bottomConstant(toolbarTop: 776, safeAreaBottom: 818, toolbarHidden: false, isFloatingBar: false), -50)
        // A full-screen toolbar frame must not drag the chips up the list.
        let capped = FilterPillPlacement.bottomConstant(toolbarTop: 10, safeAreaBottom: 818, toolbarHidden: false, isFloatingBar: false)
        XCTAssertEqual(capped, -gap)
        // Not measurable yet, or still sliding in from below the safe area:
        // On iOS 26 with floating bar, resting in place before the bar finishes sliding in keeps chips from jumping.
        let floatingResting = -(FilterPillPlacement.floatingBarOverlap + gap)
        XCTAssertEqual(FilterPillPlacement.bottomConstant(toolbarTop: nil, safeAreaBottom: 788, toolbarHidden: false, isFloatingBar: true), floatingResting)
        XCTAssertEqual(FilterPillPlacement.bottomConstant(toolbarTop: 874, safeAreaBottom: 788, toolbarHidden: false, isFloatingBar: true), floatingResting)
        // On iOS 17–25 standard toolbar: stays a gap above the safe area.
        XCTAssertEqual(FilterPillPlacement.bottomConstant(toolbarTop: nil, safeAreaBottom: 818, toolbarHidden: false, isFloatingBar: false), -gap)
        XCTAssertEqual(FilterPillPlacement.bottomConstant(toolbarTop: 874, safeAreaBottom: 788, toolbarHidden: false, isFloatingBar: false), -gap)
        XCTAssertEqual(FilterPillPlacement.bottomConstant(toolbarTop: 776, safeAreaBottom: 818, toolbarHidden: true), FilterPillPlacement.restingBottomConstant)
    }

    func testFloatingBarIsFoundBesideTheContentNotInsideIt() {
        // iOS 26 draws the glass bar in a view beside the screen's content; the
        // detached UIToolbar's own frame is useless. The nearest bar-sized view in
        // the lower half wins, and the content's own subviews are ignored.
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let content = UIView(frame: container.bounds)
        let decoy = UIView(frame: CGRect(x: 20, y: 700, width: 362, height: 48))
        content.addSubview(decoy)
        let bar = UIView(frame: container.bounds)
        let pill = UIView(frame: CGRect(x: 88, y: 798, width: 226, height: 48))
        let close = UIView(frame: CGRect(x: 28, y: 802, width: 48, height: 48))
        bar.addSubview(pill)
        bar.addSubview(close)
        container.addSubview(content)
        container.addSubview(bar)
        XCTAssertEqual(FilterPillPlacement.floatingBarTop(in: container, avoiding: content), 798)
        bar.isHidden = true
        XCTAssertNil(FilterPillPlacement.floatingBarTop(in: container, avoiding: content))
    }

    func testAddedPlanStaysHiddenForThatSessionAfterItsIdChanges() {
        let key = "FastGym.appliedSessionPlans"
        let previous = UserDefaults.standard.object(forKey: key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)

        let local = "local-workout"
        let server = "server-workout"
        AppliedSessionPlans.remember("plan-friday", sessionIDs: [local])
        let aliases = AppliedSessionPlans.sessionIDs(server, localToServer: [local: server], serverToLocal: [server: local])
        XCTAssertTrue(AppliedSessionPlans.contains("plan-friday", sessionIDs: aliases), "Sync replacing the local workout id must still count as the same session")
        XCTAssertTrue(AppliedSessionPlans.containsAny(sessionIDs: aliases), "A different suggestion must also stay hidden")
        XCTAssertFalse(AppliedSessionPlans.containsAny(sessionIDs: ["other-workout"]))
        AppliedSessionPlans.forget("plan-friday", sessionIDs: aliases)
        XCTAssertFalse(AppliedSessionPlans.containsAny(sessionIDs: aliases), "Undo has to be able to bring the card back")
    }

    func testWorkoutPushHidesTheTabMenuEvenWhenTheTransitionDoesNotAnimate() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AddExerciseScreenProtocol.self]
        let api = ConvexClient(deployment: URL(string: "https://add-exercise-screen.invalid")!, configuration: config)
        let body = Data(#"{"sub":"add-exercise","exp":4102444800}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        api.token = "header.\(body).signature"
        let store = GymStore(client: api, journalDirectory: directory, startsServices: false)
        defer { store.deactivate(); try? FileManager.default.removeItem(at: directory) }

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let tabs = MainTabBarController(store: store)
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        tabs.view.layoutIfNeeded()
        XCTAssertTrue(tabs.isTabMenuVisible)

        let session = SessionViewController(store: store)
        XCTAssertTrue(session.hidesBottomBarWhenPushed)
        let navigation = try XCTUnwrap(tabs.home.navigationController)
        navigation.pushViewController(session, animated: false)
        XCTAssertFalse(tabs.isTabMenuVisible, "The workout screen keeps its own toolbar, so the Home / Coach / Profile menu steps aside")
        XCTAssertEqual(session.additionalSafeAreaInsets.bottom, 0)
        XCTAssertNotNil(navigation.popViewController(animated: false))
        XCTAssertTrue(tabs.isTabMenuVisible)

        // The Start session sweep completes the push on the next turn, without
        // a UIView animation, so the menu's alongside hide never commits.
        let animator = ImmediateWorkoutPush()
        navigation.delegate = animator
        navigation.pushViewController(session, animated: true)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(tabs.isTabMenuVisible)
        XCTAssertEqual(session.additionalSafeAreaInsets.bottom, 0)
    }
}

/// Matches the in-place Start session push: the new screen is installed and
/// the transition completes on the next turn, with no animation block.
private final class ImmediateWorkoutPush: NSObject, UINavigationControllerDelegate, UIViewControllerAnimatedTransitioning {
    func navigationController(_ navigationController: UINavigationController, animationControllerFor operation: UINavigationController.Operation, from fromVC: UIViewController, to toVC: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        operation == .push ? self : nil
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval { 0.3 }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        guard let to = transitionContext.view(forKey: .to), let toVC = transitionContext.viewController(forKey: .to) else {
            transitionContext.completeTransition(false)
            return
        }
        to.frame = transitionContext.finalFrame(for: toVC)
        transitionContext.containerView.addSubview(to)
        DispatchQueue.main.async { transitionContext.completeTransition(true) }
    }
}

private final class AddExerciseScreenProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}
