import XCTest
import UIKit
@testable import FastGym

@MainActor
final class LaunchSplashAppearanceTests: XCTestCase {
    func testSystemLaunchScreenMatchesAnimatedSplashBeforeAnyAppContent() throws {
        for suffix in ["", "@2x", "@3x"] {
            XCTAssertNotNil(Bundle.main.url(forResource: "FastGymLaunchArtwork" + suffix, withExtension: "png"), "System launch artwork must be available as standalone PNGs at every scale")
        }
        let name = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UILaunchStoryboardName") as? String)
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen"), "There must be only one system launch configuration")
        let system = try XCTUnwrap(UIStoryboard(name: name, bundle: .main).instantiateInitialViewController())
        system.loadViewIfNeeded()
        let size = CGRect(x: 0, y: 0, width: 393, height: 852)
        system.view.frame = size
        system.view.layoutIfNeeded()
        let splash = LaunchSplashView(frame: size)
        splash.layoutIfNeeded()
        let systemIcon = try XCTUnwrap(system.view.subviews.compactMap { $0 as? UIImageView }.first)
        let animatedIcon = try XCTUnwrap(splash.subviews.compactMap { $0 as? UIImageView }.first)
        XCTAssertNotNil(systemIcon.image)
        XCTAssertEqual(systemIcon.image?.pngData(), animatedIcon.image?.pngData(), "The system must never display a different icon before the shimmer appears")
        XCTAssertEqual(systemIcon.frame, animatedIcon.frame)
        XCTAssertEqual(system.view.backgroundColor, splash.backgroundColor)
    }

    func testShimmerMaskExcludesWhiteAndTransparentPixelsButKeepsArtwork() throws {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 1), format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            UIColor.black.setFill(); context.fill(CGRect(x: 1, y: 0, width: 1, height: 1))
            UIColor.blue.setFill(); context.fill(CGRect(x: 2, y: 0, width: 1, height: 1))
        }
        let mask = try XCTUnwrap(LaunchSplashView.shimmerMask(for: image))
        let data = try XCTUnwrap(mask.dataProvider?.data) as Data
        XCTAssertEqual(data[3], 0, "The white app-icon matte must not shimmer")
        XCTAssertEqual(data[7], 255)
        XCTAssertEqual(data[11], 255)
        XCTAssertEqual(data[15], 0)
    }

    func testSplashMaskStaysFixedWhileItsBandMoves() throws {
        let splash = LaunchSplashView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        splash.layoutIfNeeded()
        let mark = try XCTUnwrap(splash.subviews.compactMap { $0 as? UIImageView }.first)
        XCTAssertEqual(mark.image?.size, CGSize(width: 96, height: 96), "The system launch image and overlay must use the same 96pt artwork")
        let container = try XCTUnwrap(mark.layer.sublayers?.first { $0.name == "splash.shimmer" })
        let mask = try XCTUnwrap(container.mask)
        let band = try XCTUnwrap(container.sublayers?.first { $0.name == "splash.shimmer.band" })
        XCTAssertNotNil(mask.contents)
        XCTAssertEqual(mask.frame, mark.bounds)
        XCTAssertNil(band.mask)
        band.transform = CATransform3DMakeTranslation(60, 0, 0)
        XCTAssertEqual(mask.frame, mark.bounds, "The silhouette must stay aligned with the icon through the sweep")
    }
}
