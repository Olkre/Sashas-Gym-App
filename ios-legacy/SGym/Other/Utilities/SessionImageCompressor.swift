import UIKit

enum SessionImageCompressor {
    /// Longest side after resize. Session photos are larger than avatars but still upload-friendly.
    static let maxPixelSide: CGFloat = 1_280
    static let jpegQuality: CGFloat = 0.72

    static func jpegData(from image: UIImage) -> Data? {
        let resized = resizedImage(image, maxPixelSide: maxPixelSide)
        return resized.jpegData(compressionQuality: jpegQuality)
    }

    static func jpegData(from rawData: Data) -> Data? {
        guard let image = UIImage(data: rawData) else { return nil }
        return jpegData(from: image)
    }

    private static func resizedImage(_ image: UIImage, maxPixelSide: CGFloat) -> UIImage {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longestSide = max(pixelWidth, pixelHeight)
        guard longestSide > maxPixelSide, longestSide > 0 else {
            return image
        }

        let scale = maxPixelSide / longestSide
        let targetSize = CGSize(
            width: max(1, (image.size.width * scale).rounded(.down)),
            height: max(1, (image.size.height * scale).rounded(.down))
        )
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
