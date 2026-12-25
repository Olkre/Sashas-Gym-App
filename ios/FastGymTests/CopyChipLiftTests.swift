import XCTest
@testable import FastGym

final class CopyChipLiftTests: XCTestCase {
    func testLiftedChipCenterSitsAboveTheSource() {
        let size = CGSize(width: 120, height: 40)
        let source = CGRect(x: 100, y: 400, width: 80, height: 24)
        let window = CGRect(x: 0, y: 0, width: 390, height: 844)

        let center = PreviousEntriesListView.liftedChipCenter(for: size, over: source, in: window)
        let halfHeight = size.height * PreviousEntriesListView.liftedChipTransform.a / 2
        let chipBottom = center.y + halfHeight

        XCTAssertEqual(center.x, source.midX)
        XCTAssertLessThan(chipBottom, source.midY, "chip bottom stays above the finger")
        XCTAssertEqual(
            source.midY - chipBottom,
            PreviousEntriesListView.liftedChipFingerClearance,
            accuracy: 0.001
        )
    }

    func testLiftedChipCenterStaysInsideTheWindowNearTheTop() {
        let size = CGSize(width: 120, height: 40)
        let source = CGRect(x: 100, y: 20, width: 80, height: 24)
        let window = CGRect(x: 0, y: 0, width: 390, height: 844)

        let center = PreviousEntriesListView.liftedChipCenter(for: size, over: source, in: window)
        let halfHeight = size.height * PreviousEntriesListView.liftedChipTransform.a / 2

        XCTAssertGreaterThanOrEqual(center.y - halfHeight, window.minY)
        XCTAssertLessThanOrEqual(center.y + halfHeight, window.maxY)
    }
}
