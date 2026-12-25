import XCTest
import UIKit
@testable import FastGym

@available(iOS 26.0, *)
@MainActor
final class GlassLifecycleTests: XCTestCase {
    func testLaunchRevealPreservesMaterialLayerAnimations() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SearchPresentationProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://search-presentation.invalid")!, configuration: configuration)
        client.token = "test-only-token"
        let store = GymStore(client: client, startsServices: false)
        store.networkChanged(available: false)
        defer { store.deactivate() }
        let tabs = MainTabBarController(store: store)
        tabs.loadViewIfNeeded()
        let glass = UIVisualEffectView(effect: UIGlassEffect())
        tabs.view.addSubview(glass)
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 0
        animation.toValue = 1
        animation.duration = 10
        glass.contentView.layer.add(animation, forKey: "material-lifecycle")
        let splash = LaunchSplashView(frame: tabs.view.bounds)
        tabs.view.addSubview(splash)
        SceneDelegate().finishLaunchReveal(tabs: tabs, splash: splash)
        XCTAssertNil(splash.superview)
        XCTAssertNotNil(glass.contentView.layer.animation(forKey: "material-lifecycle"),
                        "Revealing Home must not cancel descendant material animations, including the tab bar's")
    }

    func testUnchangedCalendarRefreshRetainsGlassEffects() {
        let calendar = HomeWeekCalendarView()
        calendar.frame = CGRect(x: 0, y: 0, width: 360, height: 200)
        calendar.layoutIfNeeded()
        let summary = CalendarSummary(sessions: [], streak: 0, totalSessions: 0)
        calendar.update(summary: summary)
        let effects = descendants(calendar).compactMap { $0 as? UIVisualEffectView }
            .filter { $0.accessibilityIdentifier == "calendar.dayGlass" && $0.effect is UIGlassEffect }
        XCTAssertFalse(effects.isEmpty, "Today's cell should have glass")
        var replacements = 0
        let observations = effects.map { view in
            view.observe(\.effect, options: [.new]) { _, _ in replacements += 1 }
        }
        calendar.update(summary: summary)
        withExtendedLifetime(observations) {
            XCTAssertEqual(replacements, 0, "An unchanged day must not restart its glass effect on every refresh")
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            calendar.update(summary: CalendarSummary(sessions: [
                .init(date: formatter.string(from: Date()), count: 1, sessionIds: ["workout"]),
            ], streak: 1, totalSessions: 1))
            XCTAssertGreaterThan(replacements, 0, "A changed workout day must still update its glass tint")
        }
    }

    private func descendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }
}
