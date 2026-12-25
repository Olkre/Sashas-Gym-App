import XCTest
import UIKit
@testable import FastGym

@MainActor
final class SessionExerciseWrappingTests: XCTestCase {
    func testWeightedSetsWrapTogetherAtNarrowWidths() throws {
        try assertWholeSets(metrics: ["kind": "strength", "reps": 50, "weightLb": 25])
        try assertWholeSets(metrics: ["kind": "strength", "reps": 40, "weightLb": 25.5])
    }

    func testBodyweightAndTimedSetsWrapTogether() throws {
        try assertWholeSets(metrics: ["kind": "strength", "reps": 40, "weightLb": 0])
        try assertWholeSets(metrics: ["kind": "activity", "durationMinutes": 25])
    }

    func testWorkoutRowFitsLocalizedNameAndSetSummaryAtLargestTextSize() throws {
        let exercise = try JSONDecoder().decode(SessionExercise.self, from: Data(#"""
        {"_id":"exercise","exerciseId":"bench","exerciseName":"Bench press","sets":[
            {"_id":"set","order":0,"metrics":{"kind":"strength","reps":12,"weightLb":45}}
        ]}
        """#.utf8))
        let name = "Single-Arm Incline Dumbbell Bench Press"
        let width: CGFloat = 335
        let large = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let cell = SessionExerciseCell(style: .default, reuseIdentifier: nil)
        cell.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        cell.configure(exercise, icon: nil, displayName: name)
        let height = SessionExerciseCell.height(for: exercise, displayName: name, cardWidth: width, traits: large)
        XCTAssertGreaterThan(height, SessionExerciseCell.height(for: exercise, displayName: name, cardWidth: width))
        cell.frame = CGRect(x: 0, y: 0, width: width, height: height)
        cell.layoutIfNeeded()
        for label in labels(in: cell) where !label.isHidden && !(label.text ?? "").isEmpty {
            let fitted = label.sizeThatFits(CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude))
            XCTAssertGreaterThanOrEqual(label.bounds.height + 1, fitted.height, label.text ?? "")
        }
    }

    private func assertWholeSets(metrics: [String: Any], file: StaticString = #filePath, line: UInt = #line) throws {
        let exercise = try JSONDecoder().decode(SessionExercise.self, from: JSONSerialization.data(withJSONObject: [
            "_id": "exercise", "exerciseId": "curl", "exerciseName": "Cable Single Bicep Curl",
            "sets": (0..<4).map { ["_id": "set-\($0)", "order": $0, "metrics": metrics] },
        ]))
        let cell = SessionExerciseCell(style: .default, reuseIdentifier: nil)
        cell.configure(exercise, icon: nil)
        let label = try XCTUnwrap(labels(in: cell).first { $0.attributedText?.string.contains(", ") == true })
        let text = try XCTUnwrap(label.attributedText)
        let string = text.string as NSString
        let tokens = text.string.components(separatedBy: ", ")
        XCTAssertEqual(tokens.count, 4, file: file, line: line)

        // Exercise the card's actual attributed text using UIKit's line layout.
        // Each set fits by itself; the narrowest width forces several lines.
        for width in stride(from: CGFloat(90), through: 260, by: 10) {
            let storage = NSTextStorage(attributedString: text)
            let layout = NSLayoutManager()
            let container = NSTextContainer(size: CGSize(width: width, height: 1000))
            container.lineFragmentPadding = 0
            container.lineBreakMode = label.lineBreakMode
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
            layout.ensureLayout(for: container)
            var lines: [NSRange] = []
            layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, _, _, glyphs, _ in
                lines.append(layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
            }
            if width == 90 {
                XCTAssertGreaterThan(lines.count, 1, "Sets should still wrap between tokens", file: file, line: line)
            }
            var offset = 0
            for token in tokens {
                let range = NSRange(location: offset, length: (token as NSString).length)
                XCTAssertTrue(lines.contains { NSIntersectionRange($0, range).length == range.length },
                              "Split set at width \(width): \(lines.map { string.substring(with: $0) })", file: file, line: line)
                offset = NSMaxRange(range) + 2
            }

            let cardWidth = width + 18 + 30 + 18 + 10 + 48 + 12
            let requiredHeight = ceil(UIFont.systemFont(ofSize: 17, weight: .semibold).lineHeight)
                + 2 + ceil(layout.usedRect(for: container).height) + 24 + 6
            XCTAssertGreaterThanOrEqual(SessionExerciseCell.height(for: exercise, cardWidth: cardWidth),
                                        requiredHeight, "Wrapped text must fit the card", file: file, line: line)
        }
    }

    private func labels(in view: UIView) -> [UILabel] {
        view.subviews.flatMap { (($0 as? UILabel).map { [$0] } ?? []) + labels(in: $0) }
    }
}
