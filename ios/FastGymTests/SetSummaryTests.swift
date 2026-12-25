import XCTest
@testable import FastGym

final class SetSummaryTests: XCTestCase {
    private let english = Locale(identifier: "en_US")

    func testWeightedSetsHaveSeparateValuesAndUnitsAndAnUnbrokenToken() {
        let summary = SetSummary([.init(reps: 4, weightLb: 235), .init(reps: 1, weightLb: 225)],
                                 unit: .pounds, locale: english, ukrainian: false)
        XCTAssertEqual(summary.text, "4 @ 235 lb, 1 @ 225 lb")
        XCTAssertEqual(summary.entries[0].text, "4\u{2060}\u{200A}\u{2060}@\u{2060}\u{200A}\u{2060}235\u{2060}\u{200A}\u{2060}lb")
        XCTAssertEqual(summary.entries[0].runs.filter(\.isValue).map(\.text), ["4", "235"])
        XCTAssertEqual(summary.accessibilityLabel, "4 reps at 235 pounds, 1 rep at 225 pounds")
    }

    func testOnlyAdjacentIdenticalSetsCollapseAndNotesKeepSetsDistinct() {
        let working = SetSummary.Set(reps: 6, weightLb: 235)
        var warmup = working
        warmup.warmup = true
        var withNote = working
        withNote.note = "Pause at the bottom"
        let summary = SetSummary([working, working, warmup, working, withNote], collapse: true,
                                 unit: .pounds, locale: english, ukrainian: false)
        XCTAssertEqual(summary.text, "2 × 6 @ 235 lb, 6 @ 235 lb · Warm-up, 6 @ 235 lb, 6 @ 235 lb · Pause at the bottom")
        XCTAssertEqual(summary.entries[0].spoken, "2 sets: 6 reps at 235 pounds")
    }

    func testRepsRangesTimedAndDistanceTargets() {
        let summary = SetSummary([.init(reps: 15, weightLb: 0), .init(reps: 8, repsMax: 10),
                                  .init(seconds: 45), .init(seconds: 90), .init(minutes: 14, miles: 1.5), .init(miles: 1)],
                                 unit: .pounds, locale: english, ukrainian: false)
        XCTAssertEqual(summary.text, "15 reps, 8–10 reps, 45 s, 1:30, 14 min · 1.5 mi, 1 mi")
        XCTAssertEqual(summary.entries[2].text, "45\u{2060}\u{200A}\u{2060}s")
        XCTAssertTrue(summary.entries[4].text.contains("14\u{2060}\u{200A}\u{2060}min"))
        XCTAssertEqual(summary.entries[3].spoken, "1 minute 30 seconds")
        XCTAssertEqual(summary.entries[4].spoken, "14 minutes, 1.5 miles")
        XCTAssertEqual(summary.entries[5].spoken, "1 mile")
    }

    func testWeightedHoldKeepsAddedLoadSeparateFromQuality() {
        let summary = SetSummary([.init(weightLb: 25, seconds: 45, percent: 80)],
                                 unit: .pounds, locale: english, ukrainian: false)
        XCTAssertEqual(summary.text, "45 s · 25 lb · 80 %")
        XCTAssertEqual(summary.accessibilityLabel, "45 seconds with 25 pounds, 80 percent")
    }

    func testUkrainianUsesSelectedUnitsLocalizedNumbersAndPluralForms() {
        let summary = SetSummary([.init(reps: 4, weightLb: 135), .init(reps: 11), .init(seconds: 21)],
                                 unit: .kilograms, locale: Locale(identifier: "uk"), ukrainian: true)
        XCTAssertEqual(summary.text, "4 @ 61,2 кг, 11 повт., 21 с")
        XCTAssertEqual(summary.entries[0].text, "4\u{2060}\u{200A}\u{2060}@\u{2060}\u{200A}\u{2060}61,2\u{2060}\u{200A}\u{2060}кг")
        XCTAssertEqual(summary.entries[2].text, "21\u{2060}\u{200A}\u{2060}с")
        XCTAssertEqual(summary.accessibilityLabel, "4 повторення з вагою 61,2 кілограма, 11 повторень, 21 секунда")
    }

    func testEmptySummaryCanBeOmittedOrHaveAnAccessiblePlaceholder() {
        XCTAssertTrue(SetSummary([]).entries.isEmpty)
        XCTAssertEqual(SetSummary([], empty: "No sets yet").accessibilityLabel, "No sets yet")
    }
}
