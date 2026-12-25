import XCTest
import Darwin

final class RulerRecordingUITests: XCTestCase {
    func testRecordedInteraction() throws {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.sgym.timer-reference-preview")
        app.launch()
        XCTAssertTrue(app.buttons["Add set"].waitForExistence(timeout: 10))
        print("SGYM_RECORDING_READY")
        fflush(stdout)
        pause(6)

        app.buttons["Add set"].tap()
        let reps = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Repetitions")).firstMatch
        let weight = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Weight in pounds")).firstMatch
        XCTAssertTrue(reps.waitForExistence(timeout: 5))
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        pause(RulerRecordingScenario.settleSeconds)

        try slide(reps, to: RulerRecordingScenario.reps, spacing: 15)
        pause(RulerRecordingScenario.settleSeconds)

        // Launch the coarse ruler, then catch and correct its landing point.
        weight.swipeLeft(velocity: XCUIGestureVelocity(rawValue: RulerRecordingScenario.weightFlickVelocity))
        try slide(weight, to: RulerRecordingScenario.coarseWeight, spacing: 10)
        pause(RulerRecordingScenario.settleSeconds)

        try slide(weight, to: RulerRecordingScenario.finalWeight, spacing: 80, precision: true)
        pause(RulerRecordingScenario.finalPauseSeconds)
        XCTAssertEqual(try value(of: reps), RulerRecordingScenario.reps, accuracy: 0.01)
        XCTAssertEqual(try value(of: weight), RulerRecordingScenario.finalWeight, accuracy: 0.01)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)

        let setHeader = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND value == %@", "Set,", "Expanded")).firstMatch
        XCTAssertTrue(setHeader.waitForExistence(timeout: 5))
        setHeader.tap()
        pause(RulerRecordingScenario.settleSeconds)
        XCTAssertFalse(reps.exists, "Set should be collapsed before removal")
        let removeButtons = app.buttons.matching(identifier: "Remove set")
        XCTAssertEqual(removeButtons.count, 2)
        removeButtons.element(boundBy: 1).tap()
        pause(RulerRecordingScenario.settleSeconds)
        XCTAssertEqual(removeButtons.count, 1, "The added set should be removed")
        let ending = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        ending.name = "After set removal"
        ending.lifetime = .keepAlways
        add(ending)
        pause(4)
        print("SGYM_RECORDING_DONE")
        fflush(stdout)
        pause(2) // Let the recorder stop before XCTest closes the preview.
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    private func value(of ruler: XCUIElement) throws -> Double {
        guard let text = ruler.value as? String,
              let token = text.split(separator: " ").first,
              let number = Double(token) else {
            throw NSError(domain: "RulerRecording", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot read ruler value: \(String(describing: ruler.value))"])
        }
        return number
    }

    private func slide(_ ruler: XCUIElement, to target: Double, spacing: Double, precision: Bool = false) throws {
        for _ in 0..<6 {
            let current = try value(of: ruler)
            if abs(current - target) < 0.01 { return }
            let frame = ruler.frame
            let delta = (current - target) * spacing
            // UIKit consumes the first few points before recognizing a pan.
            // Include that distance; corrections remain real drags because
            // tapping near a multiple of five intentionally snaps to that tick.
            let distance = min(abs(delta) + RulerRecordingScenario.dragSlopPoints, frame.width * 0.98)
            let direction: CGFloat = delta < 0 ? -1 : 1
            let startX: CGFloat = direction < 0 ? 0.99 : 0.01
            let start = ruler.coordinate(withNormalizedOffset: CGVector(dx: startX, dy: 0.53))
            let end = start.withOffset(CGVector(dx: direction * distance, dy: 0))
            start.press(forDuration: precision ? RulerRecordingScenario.precisionHoldSeconds : 0.05,
                        thenDragTo: end,
                        withVelocity: XCUIGestureVelocity(rawValue: precision ? 240 : 400),
                        thenHoldForDuration: 0.35)
            pause(RulerRecordingScenario.settleSeconds)
        }
        XCTAssertEqual(try value(of: ruler), target, accuracy: 0.01, "Gesture did not reach its scripted target")
    }
}
