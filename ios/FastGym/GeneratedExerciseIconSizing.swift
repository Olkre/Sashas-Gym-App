import UIKit

/// Normalizes downloaded artwork, including icons generated before server-side sizing.
enum GeneratedExerciseIconSizing {
    // Kept in sync with convex/lib/exerciseIconMask.ts.
    static let fill: CGFloat = 0.95
    static let canvasSize = 512

    static func normalized(_ image: UIImage) -> UIImage {
        guard let source = image.cgImage, let bounds = visibleBounds(of: source),
              let cropped = source.cropping(to: bounds),
              let context = CGContext(data: nil, width: canvasSize, height: canvasSize, bitsPerComponent: 8,
                                      bytesPerRow: canvasSize * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return image }
        let side = CGFloat(canvasSize)
        let scale = side * fill / max(bounds.width, bounds.height)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                         width: size.width, height: size.height))
        guard let output = context.makeImage() else { return image }
        return UIImage(cgImage: output, scale: 1, orientation: .up)
    }

    static func visibleBounds(of image: CGImage) -> CGRect? {
        let width = image.width, height = image.height
        guard width > 0, height > 0, width <= 4096, height <= 4096, width * height <= 4_194_304 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        return pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let bytes = buffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var minX = width, minY = height, maxX = -1, maxY = -1
            for y in 0..<height {
                for x in 0..<width where bytes[(y * width + x) * 4 + 3] > 16 {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
            guard maxX >= minX, maxY >= minY else { return nil }
            return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        }
    }
}
