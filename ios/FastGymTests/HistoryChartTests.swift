import UIKit
import XCTest
@testable import FastGym

@MainActor
final class HistoryChartTests: XCTestCase {
    func testWeightLabelsAlignAcrossDifferentSetsAndCurrentSession() throws {
        let warmup = HistorySet(kind: "strength", reps: 6, weight: 135)
        let working = HistorySet(kind: "strength", reps: 4, weight: 225)
        func set(_ weight: Double) -> HistorySet {
            HistorySet(kind: "strength", reps: 3, weight: weight)
        }
        let chart = HistoryChartView(frame: CGRect(x: 0, y: 0, width: 390, height: 306))
        chart.setHistory([
            HistorySession(date: Date(timeIntervalSince1970: 3), sets: [set(95), warmup, working, set(330)]),
            HistorySession(date: Date(timeIntervalSince1970: 2), sets: [warmup, working, set(265)]),
            HistorySession(date: Date(timeIntervalSince1970: 1), sets: [warmup, working, set(270), set(280)]),
        ], kind: "strength")
        chart.setCurrent([warmup, working])
        chart.layoutIfNeeded()

        func labels(in view: UIView, matching text: String) -> [UILabel] {
            view.subviews.flatMap { subview in
                if let label = subview as? UILabel, label.accessibilityLabel == text { return [label] }
                return labels(in: subview, matching: text)
            }
        }

        for entry in [warmup, working] {
            let description = SetSummary([entry.summarySet]).accessibilityLabel
            let matching = labels(in: chart, matching: description)
            XCTAssertEqual(matching.count, 4)
            let positions = matching.map { $0.convert($0.bounds, to: chart).minY }
            XCTAssertEqual(try XCTUnwrap(positions.min()), try XCTUnwrap(positions.max()), accuracy: 0.01)
        }
    }
}
