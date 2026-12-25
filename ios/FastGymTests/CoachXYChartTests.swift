import XCTest
@testable import FastGym

final class CoachXYChartTests: XCTestCase {
    func testTickListAndAliases() {
        let chart = CoachXYChart.parse("""
        barChart
        title "Weight"
        x-axis [Sep 12, Sep 15]
        y-axis "lb" --> 155 | 160 | 170
        bar [158.5, 161.5]
        line [158, 162]
        """)
        XCTAssertEqual(chart?.series.count, 2)
        XCTAssertEqual(chart?.range?.lowerBound, 155)
        XCTAssertNil(CoachXYChart.parse("xychart-beta\nx-axis [A, B]\nbar [1]"))
    }
}
