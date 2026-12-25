import XCTest
import UIKit
@testable import FastGym

@MainActor
final class GeneratedIconSizingTests: XCTestCase {
    func testExistingPaddedIconsBecomeCenteredWithoutStretching() throws {
        for rect in [CGRect(x: 12, y: 40, width: 24, height: 96), CGRect(x: 50, y: 18, width: 120, height: 30)] {
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let source = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).image { context in
                UIColor.black.setFill(); context.fill(rect)
                UIColor.black.withAlphaComponent(0.01).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            let result = GeneratedExerciseIconSizing.normalized(source)
            let bounds = try XCTUnwrap(result.cgImage.flatMap(GeneratedExerciseIconSizing.visibleBounds))
            XCTAssertEqual(result.size, CGSize(width: 512, height: 512))
            XCTAssertEqual(max(bounds.width, bounds.height) / 512, GeneratedExerciseIconSizing.fill, accuracy: 0.01)
            XCTAssertEqual(bounds.width / bounds.height, rect.width / rect.height, accuracy: 0.03)
            XCTAssertEqual(bounds.midX, 256, accuracy: 1)
            XCTAssertEqual(bounds.midY, 256, accuracy: 1)
            let again = GeneratedExerciseIconSizing.normalized(result)
            let againBounds = try XCTUnwrap(again.cgImage.flatMap(GeneratedExerciseIconSizing.visibleBounds))
            XCTAssertEqual(againBounds.width, bounds.width, accuracy: 2)
            XCTAssertEqual(againBounds.height, bounds.height, accuracy: 2)
        }
    }

    func testTransparentImageIsLeftAlone() {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let blank = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32), format: format).image { _ in }
        XCTAssertTrue(GeneratedExerciseIconSizing.normalized(blank) === blank)
    }

    func testTargetTracksAverageBundledArtworkSize() throws {
        let names = ["hammercurl", "benchpress", "barbellrow", "legcurl", "dipstation", "cable", "bodyweight", "squat", "overheadpress", "pullupbar", "legextension", "facepull"]
        var fractions: [Double] = []
        for name in names {
            guard let image = UIImage(named: "ExerciseIcons/\(name)") else { continue }
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let rendered = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).image { _ in
                image.withRenderingMode(.alwaysOriginal).draw(in: CGRect(x: 0, y: 0, width: 128, height: 128))
            }
            let cg = try XCTUnwrap(rendered.cgImage)
            var pixels = [UInt8](repeating: 0, count: 128 * 128 * 4)
            let context = try XCTUnwrap(CGContext(data: &pixels, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 512, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 128, height: 128))
            var minX = 128, minY = 128, maxX = -1, maxY = -1
            for y in 0..<128 { for x in 0..<128 where pixels[(y * 128 + x) * 4 + 3] > 16 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            } }
            let fraction = Double(max(maxX - minX + 1, maxY - minY + 1)) / 128
            fractions.append(fraction)
        }
        XCTAssertGreaterThan(fractions.count, 5)
        XCTAssertEqual(Double(GeneratedExerciseIconSizing.fill), fractions.reduce(0, +) / Double(fractions.count), accuracy: 0.04)
    }
}
