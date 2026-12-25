import XCTest
import UIKit
@testable import FastGym

@MainActor
final class HomeCalendarLayoutTests: XCTestCase {
    func testPastWeekAndExpandedMonthKeepDatesVisibleAndUseWiderGrid() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        let controller = UIViewController()
        controller.view.backgroundColor = Theme.pageBackground
        let anchor = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 18)))
        let calendar = HomeWeekCalendarView(weekStart: anchor)
        calendar.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(calendar)
        let width = calendar.widthAnchor.constraint(equalToConstant: 360)
        NSLayoutConstraint.activate([calendar.topAnchor.constraint(equalTo: controller.view.topAnchor, constant: 100), calendar.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 20), width])
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"
        calendar.update(summary: CalendarSummary(sessions: [18, 19, 20, 24].map { day in
            let date = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: day))!
            return .init(date: formatter.string(from: date), count: 1, sessionIds: ["session-\(day)"])
        }, streak: 3, totalSessions: 4))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        for cardWidth in [CGFloat(320), 360, 382] {
            width.constant = cardWidth
            controller.view.layoutIfNeeded()
            assertDatesNotClipped(in: calendar)
            let circles = descendants(calendar).filter { $0.accessibilityIdentifier == "calendar.dayCircle" && visible($0, in: calendar) }
            XCTAssertEqual(circles.count, 7)
            if cardWidth == 360 {
                let first = try XCTUnwrap(circles.first)
                XCTAssertGreaterThan(first.bounds.width, 38)
                XCTAssertLessThan(first.convert(first.bounds, to: calendar).minX, 20)
            }
            // The label box is shifted so the digits' cap height, not the line box, sits on the circle's centre.
            for view in descendants(calendar).filter({ $0.accessibilityIdentifier == "calendar.dayNumber" && visible($0, in: calendar) }) {
                let number = try XCTUnwrap(view as? UILabel)
                let font = try XCTUnwrap(number.font)
                let capCenter = number.frame.midY + (font.ascender - font.capHeight / 2) - font.lineHeight / 2
                XCTAssertEqual(capCenter, try XCTUnwrap(number.superview).bounds.midY, accuracy: 0.6)
            }
        }
        width.constant = 360; controller.view.layoutIfNeeded()
        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(bounds: calendar.bounds).image { _ in
            calendar.drawHierarchy(in: calendar.bounds, afterScreenUpdates: true)
        })
        attachment.name = "Calendar full dates and wider circles"
        attachment.lifetime = .keepAlways
        add(attachment)
        let expand = try XCTUnwrap(descendants(calendar).compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "Show month" })
        expand.sendActions(for: .touchUpInside)
        try await Task.sleep(for: .milliseconds(350))
        controller.view.layoutIfNeeded()
        XCTAssertTrue(calendar.isExpanded)
        assertDatesNotClipped(in: calendar)
    }

    func testLargestTextWrapsWeekWhilePreservingWorkoutAndMonthActions() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        let controller = UIViewController()
        controller.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        let anchor = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 18)))
        let calendar = HomeWeekCalendarView(weekStart: anchor)
        calendar.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(calendar)
        NSLayoutConstraint.activate([
            calendar.topAnchor.constraint(equalTo: controller.view.topAnchor),
            calendar.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
            calendar.widthAnchor.constraint(equalToConstant: 335),
        ])
        calendar.update(summary: .init(
            sessions: [.init(date: HomeWeekCalendarView.dayKey.string(from: anchor), count: 2, sessionIds: ["a", "b"])],
            streak: 1, totalSessions: 2
        ))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        controller.view.layoutIfNeeded()
        controller.view.layoutIfNeeded()

        let dates = descendants(calendar).filter {
            $0.accessibilityIdentifier == "calendar.dayDate" && visible($0, in: calendar)
        }
        XCTAssertEqual(dates.count, 7)
        let positions = dates.map { $0.convert($0.bounds, to: calendar).origin }
        XCTAssertEqual(Set(positions.map { round($0.x) }).count, 2)
        XCTAssertEqual(Set(positions.map { round($0.y) }).count, 4)
        assertDatesNotClipped(in: calendar)

        var opened: [String] = []
        calendar.onOpenSessions = { ids, _ in opened = ids }
        let day = try XCTUnwrap(descendants(calendar).compactMap { $0 as? UIControl }.first {
            $0.isEnabled && $0.accessibilityLabel?.contains("2 workouts") == true && visible($0, in: calendar)
        })
        day.sendActions(for: .touchUpInside)
        XCTAssertEqual(opened, ["a", "b"])

        let expand = try XCTUnwrap(descendants(calendar).compactMap { $0 as? UIButton }.first {
            $0.accessibilityLabel == "Show month"
        })
        expand.sendActions(for: .touchUpInside)
        try await Task.sleep(for: .milliseconds(450))
        controller.view.layoutIfNeeded()
        XCTAssertTrue(calendar.isExpanded)
        assertDatesNotClipped(in: calendar)

        let next = try XCTUnwrap(descendants(calendar).compactMap { $0 as? UIButton }.first {
            $0.accessibilityLabel == "Next month"
        })
        next.sendActions(for: .touchUpInside)
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(Calendar.current.component(.month, from: calendar.weekStart), 11)
    }

    private func assertDatesNotClipped(in calendar: UIView, file: StaticString = #filePath, line: UInt = #line) {
        let dates = descendants(calendar).filter { $0.accessibilityIdentifier == "calendar.dayDate" && visible($0, in: calendar) }
        XCTAssertFalse(dates.isEmpty, file: file, line: line)
        for date in dates {
            var parent = date.superview
            while let view = parent {
                if view.clipsToBounds || view === calendar {
                    XCTAssertTrue(view.bounds.contains(date.convert(date.bounds, to: view)), "Date must fit every clipping ancestor", file: file, line: line)
                }
                if view === calendar { break }
                parent = view.superview
            }
        }
    }

    private func visible(_ view: UIView, in root: UIView) -> Bool {
        var current: UIView? = view
        while let item = current {
            if item.isHidden || item.alpha < 0.01 { return false }
            if item === root { return true }
            current = item.superview
        }
        return false
    }
    private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }
}
