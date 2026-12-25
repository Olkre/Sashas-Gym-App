import XCTest
import UIKit
@testable import FastGym

final class ProfilePhotoCropTests: XCTestCase {
    func testMinimumZoomScaleCoversCropSquare() {
        XCTAssertEqual(ProfilePhotoCropMath.minimumZoomScale(imageSize: CGSize(width: 1200, height: 600), cropSide: 300), 0.5, accuracy: 0.0001)
        XCTAssertEqual(ProfilePhotoCropMath.minimumZoomScale(imageSize: CGSize(width: 600, height: 1200), cropSide: 300), 0.5, accuracy: 0.0001)
        XCTAssertEqual(ProfilePhotoCropMath.minimumZoomScale(imageSize: CGSize(width: 300, height: 300), cropSide: 300), 1.0, accuracy: 0.0001)
    }

    func testCenteredDefaultCropTakesCenterSquare() {
        let imageSize = CGSize(width: 1200, height: 600)
        let cropSide: CGFloat = 300
        let zoom = ProfilePhotoCropMath.minimumZoomScale(imageSize: imageSize, cropSide: cropSide)
        let offset = ProfilePhotoCropMath.centeredContentOffset(
            contentSize: CGSize(width: imageSize.width * zoom, height: imageSize.height * zoom),
            cropSide: cropSide
        )
        let rect = ProfilePhotoCropMath.cropRect(
            imageSize: imageSize,
            cropSide: cropSide,
            contentOffset: offset,
            zoomScale: zoom
        )
        XCTAssertEqual(rect.origin.x, 300, accuracy: 0.01)
        XCTAssertEqual(rect.origin.y, 0, accuracy: 0.01)
        XCTAssertEqual(rect.width, 600, accuracy: 0.01)
        XCTAssertEqual(rect.height, 600, accuracy: 0.01)
    }

    func testRenderCroppedImageCapsOutputAtMaxSide() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1600))
        let source = renderer.image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2400, height: 1600))
        }
        let cropped = ProfilePhotoCropMath.renderCroppedImage(
            source,
            cropRect: CGRect(x: 400, y: 0, width: 1600, height: 1600),
            maxOutputSide: 1024
        )
        XCTAssertNotNil(cropped)
        XCTAssertEqual(cropped?.size.width ?? 0, 1024, accuracy: 0.5)
        XCTAssertEqual(cropped?.size.height ?? 0, 1024, accuracy: 0.5)
    }
}
