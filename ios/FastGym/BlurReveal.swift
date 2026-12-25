import CoreImage
import ObjectiveC
import QuartzCore
import UIKit

/// Blur-in and blur-out entrances: a view rises a few points and comes into
/// focus while it fades in. `stagger` runs them one after another so a screen
/// builds up piece by piece instead of popping in at once.
///
/// UIKit has no public blur for a single view, so the view is snapshotted
/// once and blurred at a few strengths. A layer steps through those frames,
/// cross-fading between neighbours, so the blur radius itself shrinks to zero
/// (a focus pull), then hands over to the live view. With Reduce Motion on,
/// views only fade.
@MainActor
enum BlurReveal {
    /// Delay between pieces in a stagger.
    nonisolated static let interval: TimeInterval = 0.045
    nonisolated static let duration: TimeInterval = 0.38
    nonisolated static let rise: CGFloat = 8
    nonisolated static let radius: CGFloat = 12

    /// Hides views so a later `stagger` or `blurIn` can bring them in.
    static func hide(_ views: [UIView]) {
        for view in views { view.prepareBlurIn() }
    }

    /// Brings views in one after another, each `interval` after the last.
    static func stagger(_ views: [UIView], delay: TimeInterval = 0, interval: TimeInterval = interval,
                        duration: TimeInterval = duration, rise: CGFloat = rise) {
        for (index, view) in views.enumerated() {
            view.blurIn(delay: delay + Double(index) * interval, duration: duration, rise: rise)
        }
    }

    /// Blur strength of each frame, as a share of the full radius. Spaced so
    /// the blur clears quickly at first and settles gently into focus.
    fileprivate static let steps: [CGFloat] = [1, 0.62, 0.38, 0.22, 0.11, 0.04, 0]

    fileprivate static let context = CIContext(options: [.cacheIntermediates: false])
    fileprivate static var ghostKey: UInt8 = 0
}

extension UIView {
    /// Hides the view at the start of a blur-in, cancelling one in flight.
    func prepareBlurIn() {
        removeBlurGhost()
        layer.removeAllAnimations()
        alpha = 0
        transform = .identity
    }

    /// Brings the view into focus from a soft blur while it rises `rise` points.
    func blurIn(delay: TimeInterval = 0, duration: TimeInterval = BlurReveal.duration,
                rise: CGFloat = BlurReveal.rise, radius: CGFloat = BlurReveal.radius) {
        prepareBlurIn()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled,
              let ghost = makeBlurGhost(radius: radius) else {
            UIView.animate(withDuration: 0.25, delay: delay, options: [.allowUserInteraction, .curveEaseOut]) {
                self.alpha = 1
            }
            return
        }
        let start = CGAffineTransform(translationX: 0, y: rise)
        transform = start
        ghost.view.transform = start
        ghost.view.alpha = 0
        // The blur radius shrinks from full to zero; the last frame is sharp.
        ghost.focus(from: ghost.frames.count - 1, to: 0, delay: delay, duration: duration * 0.75,
                    timing: CAMediaTimingFunction(controlPoints: 0.3, 0.4, 0.4, 1))
        UIView.animateKeyframes(withDuration: duration, delay: delay, options: [.allowUserInteraction]) {
            // Fades up while still soft, so nothing sharp flashes in.
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.3) { ghost.view.alpha = 1 }
            // As it comes into focus the live view fades in under it. The
            // snapshot can't draw Liquid Glass, so this brings the glass in
            // gradually instead of popping it in at the end.
            UIView.addKeyframe(withRelativeStartTime: 0.45, relativeDuration: 0.4) { self.alpha = 1 }
            UIView.addKeyframe(withRelativeStartTime: 0.65, relativeDuration: 0.35) { ghost.view.alpha = 0 }
        } completion: { _ in
            if self.blurGhost === ghost {
                self.removeBlurGhost()
                self.alpha = 1
            }
        }
        UIView.animate(withDuration: duration, delay: delay, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            self.transform = .identity
            ghost.view.transform = .identity
        }
    }

    /// Blurs and fades the view out, then calls `completion`. The view is left
    /// hidden; reset its alpha when it should show again.
    func blurOut(duration: TimeInterval = 0.18, radius: CGFloat = BlurReveal.radius, completion: (() -> Void)? = nil) {
        removeBlurGhost()
        layer.removeAllAnimations()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled,
              let ghost = makeBlurGhost(radius: radius) else {
            UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseIn]) { self.alpha = 0 } completion: { _ in completion?() }
            return
        }
        // The sharp copy stands in for the view, then loses focus as it fades.
        alpha = 0
        ghost.view.alpha = 1
        ghost.focus(from: 0, to: ghost.frames.count - 1, delay: 0, duration: duration,
                    timing: CAMediaTimingFunction(name: .easeIn))
        UIView.animate(withDuration: duration * 0.6, delay: duration * 0.4, options: [.curveEaseIn]) {
            ghost.view.alpha = 0
        } completion: { _ in
            if self.blurGhost === ghost { self.removeBlurGhost() }
            completion?()
        }
    }

    // MARK: - The blurred copy

    private var blurGhost: BlurGhost? {
        get { objc_getAssociatedObject(self, &BlurReveal.ghostKey) as? BlurGhost }
        set { objc_setAssociatedObject(self, &BlurReveal.ghostKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    private func removeBlurGhost() {
        blurGhost?.view.layer.removeAllAnimations()
        blurGhost?.view.removeFromSuperview()
        blurGhost = nil
    }

    /// Snapshots the view, blurs it at each step, and places the copy just
    /// above the view in its superview.
    private func makeBlurGhost(radius: CGFloat) -> BlurGhost? {
        guard let superview, bounds.width > 0, bounds.height > 0,
              bounds.width * bounds.height < 1_200_000 else { return nil }
        let scale = min(window?.screen.scale ?? 2, 2)
        let savedAlpha = alpha, savedTransform = transform
        alpha = 1
        transform = .identity
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            layer.render(in: context.cgContext)
        }
        alpha = savedAlpha
        transform = savedTransform
        guard let input = CIImage(image: image) else { return nil }

        // Every frame shares one padded canvas so the blur can spread past the
        // view's edges and the frames line up when they cross-fade.
        let pad = radius * 2
        let extent = input.extent.insetBy(dx: -pad * scale, dy: -pad * scale)
        var frames: [CGImage] = []
        for step in BlurReveal.steps {
            let sigma = radius * step * scale / 2
            let blurred: CIImage
            if sigma < 0.05 {
                blurred = input
            } else {
                // Blur against clear edges so the outline softens too.
                blurred = input.applyingGaussianBlur(sigma: sigma)
            }
            guard let cg = BlurReveal.context.createCGImage(blurred.cropped(to: extent), from: extent) else { return nil }
            frames.append(cg)
        }

        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.translatesAutoresizingMaskIntoConstraints = true
        view.layer.contentsScale = scale
        view.layer.contentsGravity = .resize
        view.layer.contents = frames.last
        view.bounds = CGRect(x: 0, y: 0, width: bounds.width + pad * 2, height: bounds.height + pad * 2)
        view.center = superview.convert(CGPoint(x: bounds.midX, y: bounds.midY), from: self)
        superview.insertSubview(view, aboveSubview: self)
        let ghost = BlurGhost(view: view, frames: frames)
        blurGhost = ghost
        return ghost
    }
}

/// A view's blurred stand-in: one layer and its frames, sharp first.
private final class BlurGhost: NSObject {
    let view: UIView
    /// Sharp first, strongest blur last.
    let frames: [CGImage]

    init(view: UIView, frames: [CGImage]) {
        self.view = view
        self.frames = frames.reversed()
    }

    /// Steps the layer from frame `from` to frame `to`, cross-fading between
    /// neighbours. Frame 0 is sharp.
    @MainActor
    func focus(from: Int, to: Int, delay: TimeInterval, duration: TimeInterval, timing: CAMediaTimingFunction) {
        let path = from <= to ? Array(frames[from...to]) : Array(frames[to...from].reversed())
        view.layer.contents = path.last
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = path
        animation.calculationMode = .linear
        animation.timingFunction = timing
        animation.duration = duration
        animation.beginTime = view.layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        animation.fillMode = .backwards
        animation.isRemovedOnCompletion = true
        view.layer.add(animation, forKey: "focus")
    }
}
