import UIKit

/// Covers restoration and initial layout without delaying a ready workout.
final class LaunchSplashView: UIView {
    private let mark = UIImageView(image: UIImage(named: "FastGymLaunchArtwork"))
    private let shine = CAGradientLayer()
    private let shineContainer = CALayer()
    private let shineMask = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground
        mark.translatesAutoresizingMaskIntoConstraints = false
        mark.contentMode = .scaleAspectFit
        mark.layer.cornerRadius = 22
        mark.clipsToBounds = true
        addSubview(mark)
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: 96),
            mark.heightAnchor.constraint(equalToConstant: 96),
            mark.centerXAnchor.constraint(equalTo: centerXAnchor),
            mark.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        isAccessibilityElement = true
        accessibilityLabel = "Opening SGym"
        shine.colors = [UIColor.clear.cgColor, UIColor.white.withAlphaComponent(0.45).cgColor, UIColor.clear.cgColor]
        shine.startPoint = CGPoint(x: 0, y: 0.3)
        shine.endPoint = CGPoint(x: 1, y: 0.7)
        shineContainer.name = "splash.shimmer"
        shine.name = "splash.shimmer.band"
        shineMask.contents = mark.image.flatMap(Self.shimmerMask)
        shineMask.contentsGravity = .resizeAspect
        shineContainer.mask = shineMask
        shineContainer.addSublayer(shine)
        mark.layer.addSublayer(shineContainer)
    }

    /// The app icon is opaque on white. Extract its artwork for the shine mask
    /// so neither the white tile nor its surrounding background catches a glint.
    static func shimmerMask(for image: UIImage) -> CGImage? {
        guard let source = image.cgImage else { return nil }
        let width = source.width, height = source.height
        guard width > 0, height > 0, width <= 2048, height <= 2048 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        return pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let bytes = buffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            for offset in stride(from: 0, to: width * height * 4, by: 4) {
                let darkest = min(Int(bytes[offset]), Int(bytes[offset + 1]), Int(bytes[offset + 2]))
                let strength = max(0, min(255, (247 - darkest) * 255 / 24))
                let alpha = UInt8(Int(bytes[offset + 3]) * strength / 255)
                bytes[offset] = alpha; bytes[offset + 1] = alpha
                bytes[offset + 2] = alpha; bytes[offset + 3] = alpha
            }
            return context.makeImage()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The mask belongs to the stationary container; only the band moves.
        // Putting the mask on the moving band would drag the silhouette with it.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shineContainer.frame = mark.bounds
        shineMask.frame = shineContainer.bounds
        shine.frame = shineContainer.bounds
        CATransaction.commit()
        shine.isHidden = UIAccessibility.isReduceMotionEnabled
        guard !UIAccessibility.isReduceMotionEnabled else {
            shine.removeAllAnimations()
            shine.isHidden = true
            return
        }
        guard shine.animation(forKey: "shimmer") == nil else { return }
        let shimmer = CABasicAnimation(keyPath: "transform.translation.x")
        shimmer.fromValue = -120
        shimmer.toValue = 120
        shimmer.duration = 1.4
        shimmer.repeatCount = .infinity
        shimmer.timingFunction = CAMediaTimingFunction(name: .linear)
        shine.add(shimmer, forKey: "shimmer")
    }
}
