import CoreHaptics
import Metal
import QuartzCore
import UIKit

/// The Start session flourish. A wide wall of fire rises past the Start bar:
/// flickering yellow tips, then orange, red and embers. A frozen Home stays
/// above it, scorching and burning away along the edge; behind the edge the
/// overlay is clear, so the real workout screen, opened in place underneath,
/// shows through the flames, glass and all. The streak rides up in the fire,
/// ticking to its new count when this is the day's first workout. Drawn by
/// StartSessionWave.metal.
///
/// Frames are drawn on a render thread of their own, so the sweep keeps
/// moving while the main thread is busy starting and building the workout.
///
/// Usage: `prepare` before the screen changes (it freezes the current look),
/// `begin()` on the tap, then `open(in:push:)` to push the workout under it;
/// `cancel()` if the change didn't happen. Returns nil with Reduce Motion or
/// without Metal, so callers keep their normal transition.
@MainActor
final class StartSessionWave: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private let renderer: WaveRenderer
    private let haptics: WaveHaptics?
    /// Plays in a window of its own, above the app's.
    private var overlay: UIWindow?
    private var inPlace: InPlacePush?
    private var finished = false
    private var begun = false
    private var badge: StreakBadge?

    /// `streak` is the count before and after this workout (the same when
    /// today already counts); nil shows no badge.
    static func prepare(from origin: UIView?, in window: UIWindow?,
                        streak: (from: Int, to: Int)? = nil) -> StartSessionWave? {
        guard !UIAccessibility.isReduceMotionEnabled, let window = window ?? origin?.window,
              let resources = WaveResources.shared,
              let home = resources.texture(of: window) else { return nil }
        let originFrame = origin.map { $0.convert($0.bounds, to: window) }
            ?? CGRect(x: 0, y: window.bounds.maxY - window.safeAreaInsets.bottom - 40, width: window.bounds.width, height: 40)
        let wave = StartSessionWave(frame: window.bounds, resources: resources, home: home,
                                    displayScale: window.traitCollection.displayScale)
        // A window of its own, above the app's: the live Start button's glass
        // draws above ordinary subviews, so it would show through. The frozen
        // Home picture already has the button in it, and the band warps it away.
        guard let scene = window.windowScene else { return nil }
        let overlay = UIWindow(windowScene: scene)
        overlay.frame = window.frame
        overlay.windowLevel = window.windowLevel + 1
        overlay.backgroundColor = .clear
        overlay.addSubview(wave)
        overlay.isHidden = false
        wave.overlay = overlay
        if let streak, streak.to > 0 {
            let badge = StreakBadge.present(from: streak.from, to: streak.to, resources: resources,
                                            above: window, start: CGPoint(x: window.bounds.midX, y: originFrame.midY))
            wave.badge = badge
            if let badge {
                wave.renderer.holdForBadge()
                // While the fire holds, the workout below is already usable.
                wave.renderer.onReveal = { [weak badge, weak wave] in
                    badge?.form()
                    DispatchQueue.main.async {
                        wave?.isUserInteractionEnabled = false
                        wave?.overlay?.isUserInteractionEnabled = false
                    }
                }
                badge.onFireOut = { [weak wave] in wave?.renderer.releaseBadgeHold() }
            }
        }
        // Draw the frozen first frame now, so nothing blank shows before play().
        wave.renderer.renderFirstFrame()
        return wave
    }

    private init(frame: CGRect, resources: WaveResources, home: MTLTexture, displayScale: CGFloat) {
        // Fixed for this one sweep; a new sweep reads it again.
        let scale = min(2, displayScale)
        haptics = WaveHaptics()
        renderer = WaveRenderer(resources: resources, home: home,
                                timeline: WaveTimeline(size: frame.size))
        super.init(frame: frame)
        let layer = self.layer as! CAMetalLayer
        renderer.layer = layer
        layer.device = resources.device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.contentsScale = scale
        layer.drawableSize = CGSize(width: frame.width * scale, height: frame.height * scale)
        // Clear behind the band's edge, where the workout screen shows through.
        layer.isOpaque = false
        backgroundColor = .clear
        // Swallows taps while it plays, so a second tap can't land on the
        // workout screen that just appeared underneath.
        isUserInteractionEnabled = true
        accessibilityElementsHidden = true
        // Played from the render thread, so it stays in step with the band.
        renderer.onSettle = { [haptics] in haptics?.settle() }
        renderer.onFinish = { [weak self] in
            DispatchQueue.main.async { self?.finish() }
        }
    }

    required init?(coder: NSCoder) { nil }

    /// Starts the sweep at once, on the tap; it runs on its own thread, so
    /// the work of starting the workout doesn't hold it up.
    func begin() {
        guard !begun else { return }
        begun = true
        renderer.start()
        haptics?.sweep()
        // Core Animation plays it, so like the fire it keeps going while
        // the main thread is busy.
        badge?.ride(timeline: renderer.timeline, duration: WaveTimeline.sweepDuration)
    }

    /// Takes the streak away early, e.g. when the workout screen closes.
    static func dismissStreak() {
        StreakBadge.showing?.dismiss()
    }

    /// Pushes the workout with `push` (an animated push), but without the
    /// slide: it appears in place under the overlay for the fire to reveal.
    func open(in navigation: UINavigationController, push: () -> Void) {
        begin()
        let previous = navigation.delegate
        let inPlace = InPlacePush { [weak self] in self?.renderer.liveReady() }
        inPlace.onDone = { [weak navigation, weak self] in
            if navigation?.delegate === self?.inPlace { navigation?.delegate = previous }
            self?.inPlace = nil
        }
        self.inPlace = inPlace
        navigation.delegate = inPlace
        push()
        // If no transition ran (the screen was already there), show it anyway.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.renderer.liveReady()
            self?.inPlace?.onDone?()
        }
    }

    func cancel() {
        badge?.dismiss()
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        renderer.stop()
        removeFromSuperview()
        overlay?.isHidden = true
        overlay = nil
    }
}

/// An animated push without the slide: the new screen is put in place at
/// once (under the overlay) and the push completes a turn later. UIKit only
/// installs the new bar buttons and toolbar when the push completes. Complete
/// the push under the frozen Home frame so the mask reveals those controls too.
private final class InPlacePush: NSObject, UINavigationControllerDelegate, UIViewControllerAnimatedTransitioning {
    private let onShown: () -> Void
    var onDone: (() -> Void)?

    init(onShown: @escaping () -> Void) { self.onShown = onShown }

    func navigationController(_ navigationController: UINavigationController,
                              animationControllerFor operation: UINavigationController.Operation,
                              from fromVC: UIViewController, to toVC: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        operation == .push ? self : nil
    }

    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval { 0.35 }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let to = context.view(forKey: .to), let toVC = context.viewController(forKey: .to) else {
            context.completeTransition(!context.transitionWasCancelled)
            return
        }
        to.frame = context.finalFrame(for: toVC)
        context.containerView.addSubview(to)
        // Lay it out now, and only reveal it a turn later, once that has
        // been handed to the screen; otherwise Home shows through for a frame.
        to.layoutIfNeeded()
        DispatchQueue.main.async { [self] in
            context.completeTransition(!context.transitionWasCancelled)
            toVC.navigationController?.view.layoutIfNeeded()
            onShown()
            onDone?()
        }
    }
}

/// The streak, made from the fire: as the sweep leaves, the top of its fire
/// collapses into a sticker of the count and its caption, filled with live
/// fire (flames waver along the letters and lick up off them). When the count
/// goes up, the old number forms first and a burn front eats it away to
/// leave the new one. It sits over the workout's navigation bar while the
/// fire keeps burning along the top of the screen, for a while. Swipe it
/// away, tap it or tap Dismiss to end it sooner. It lives in a window of its
/// own that only catches touches on the badge and the button, so the workout
/// below stays usable, and outlasts the sweep.
private final class StreakBadge: UIView {
    /// The badge on screen now, which keeps itself (and its window) alive.
    @MainActor static var showing: StreakBadge?
    static let stay: Double = 3.75

    private let fire = BadgeFireView()
    /// Lets the held fire carry on and clear the top; called once, when the
    /// badge starts to go (or is gone).
    var onFireOut: (() -> Void)?
    private let dismissButton = UIButton(type: .system)
    /// Inside the Dismiss button: a warm fill that drains away over the
    /// badge's stay, showing how long it has left.
    private let timeLeft = UIView()
    private let timeLeftFill = UIView()
    private let burns: Bool
    private var host: UIWindow?
    private var restY: CGFloat = 0
    private var dismissed = false
    private var settled = false
    private var rest: CGPoint = .zero
    /// Where the glyphs' middle sits, from the badge's centre (the canvas
    /// has room above them for the flames).
    private(set) var glyphOffset: CGFloat = 0

    @MainActor
    static func present(from: Int, to: Int, resources: WaveResources, above window: UIWindow, start: CGPoint) -> StreakBadge? {
        guard let scene = window.windowScene else { return nil }
        showing?.dismiss()
        let badge = StreakBadge(from: from, to: to, resources: resources)
        let host = BadgeWindow(windowScene: scene)
        host.frame = window.frame
        host.windowLevel = window.windowLevel + 2
        host.backgroundColor = .clear
        let top = window.safeAreaInsets.top

        host.addSubview(badge)

        // Over the navigation bar and the top of the controls, like a sticker.
        badge.restY = top + 66 - badge.glyphOffset
        badge.center = CGPoint(x: start.x, y: badge.restY)

        // Where the grid button is; it's covered while the badge shows.
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = .glass() } else { configuration = .plain() }
        configuration.title = AppLanguage.text("Dismiss")
        configuration.baseForegroundColor = .label
        badge.dismissButton.configuration = configuration
        badge.dismissButton.sizeToFit()
        let size = CGSize(width: max(88, badge.dismissButton.bounds.width), height: 44)
        badge.dismissButton.frame = CGRect(x: window.bounds.width - max(16, window.safeAreaInsets.right) - size.width, y: top + 22 - size.height / 2,
                                           width: size.width, height: size.height)
        badge.dismissButton.alpha = 0
        badge.dismissButton.isUserInteractionEnabled = false
        badge.dismissButton.addAction(UIAction { [weak badge] _ in badge?.burnOut() }, for: .touchUpInside)
        badge.timeLeft.frame = badge.dismissButton.bounds
        badge.timeLeft.layer.cornerRadius = size.height / 2
        badge.timeLeft.layer.cornerCurve = .continuous
        badge.timeLeft.clipsToBounds = true
        badge.timeLeft.isUserInteractionEnabled = false
        badge.timeLeft.alpha = 0.5
        // The gradient stays put; the fill over it is cut back from the right.
        badge.timeLeftFill.frame = badge.timeLeft.bounds
        badge.timeLeftFill.clipsToBounds = true
        let gradient = GradientView(frame: badge.timeLeft.bounds)
        gradient.gradient.colors = [UIColor(red: 1, green: 0.82, blue: 0.25, alpha: 1).cgColor,
                                              UIColor(red: 1, green: 0.38, blue: 0.08, alpha: 1).cgColor]
        gradient.gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.gradient.endPoint = CGPoint(x: 1, y: 0.5)
        badge.timeLeftFill.addSubview(gradient)
        badge.timeLeft.addSubview(badge.timeLeftFill)
        // Under the title, over the glass (the title sits in a view of the
        // button's own, so the fill goes in there, just below it).
        badge.dismissButton.layoutIfNeeded()
        if let label = badge.dismissButton.titleLabel, let holder = label.superview {
            badge.timeLeft.frame = holder.convert(badge.dismissButton.bounds, from: badge.dismissButton)
            holder.insertSubview(badge.timeLeft, belowSubview: label)
        } else {
            badge.dismissButton.addSubview(badge.timeLeft)
        }
        host.addSubview(badge.dismissButton)

        host.isHidden = false
        badge.host = host
        showing = badge
        return badge
    }

    private init(from: Int, to: Int, resources: WaveResources) {
        burns = from != to
        super.init(frame: .zero)
        isUserInteractionEnabled = false

        // The count and its caption are drawn into stencils, one per count:
        // red is the fire-filled letters, green their white outline, blue a
        // hard dark shadow dropped just below the outline. The shader burns them, licking flames
        // off their tops, and burns the old count away to show the new one.
        // Fixed-width digits, so a digit that stays the same sits in the
        // same place in both counts and doesn't burn.
        let numberFont = UIFont(descriptor: UIFont.rounded(104, .black).fontDescriptor.addingAttributes([
            .featureSettings: [[UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
                                UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector]]]), size: 104)
        let captionFont = UIFont.rounded(34, .black)
        let caption = to == 1 ? "day streak" : "days streak"
        func size(_ text: String, _ font: UIFont) -> CGSize {
            (text as NSString).size(withAttributes: [.font: font])
        }
        let numberSize = CGSize(width: ceil(max(size("\(from)", numberFont).width, size("\(to)", numberFont).width)),
                                height: ceil(numberFont.lineHeight))
        let captionSize = size(caption, captionFont)
        let overlap: CGFloat = 24
        let slant: CGFloat = 0.12
        let room = UIEdgeInsets(top: 52, left: 30, bottom: 18, right: 30)
        let blockHeight = numberSize.height + captionSize.height - overlap
        let blockWidth = max(numberSize.width, captionSize.width) + blockHeight * slant
        let glyphs = CGRect(x: room.left, y: room.top, width: blockWidth, height: blockHeight)
        let canvas = CGSize(width: glyphs.maxX + room.right, height: glyphs.maxY + room.bottom)
        let numberRect = CGRect(x: glyphs.midX - numberSize.width / 2, y: glyphs.minY,
                                width: numberSize.width, height: numberSize.height)
        let captionOrigin = CGPoint(x: glyphs.midX - captionSize.width / 2, y: numberRect.maxY - overlap)

        let format = UIGraphicsImageRendererFormat()
        format.scale = min(2, traitCollection.displayScale)
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        func stencil(_ number: String) -> MTLTexture? {
            let image = renderer.image { context in
                let cg = context.cgContext
                cg.setLineJoin(.round)
                // Slanted forward, about the middle.
                cg.translateBy(x: glyphs.midX, y: glyphs.midY)
                cg.concatenate(CGAffineTransform(a: 1, b: 0, c: -slant, d: 1, tx: 0, ty: 0))
                cg.translateBy(x: -glyphs.midX, y: -glyphs.midY)
                // (colour, outside the letters in points, drop): shadow,
                // outline, fill.
                let passes: [(UIColor, CGFloat, CGFloat)] = [(UIColor(red: 0, green: 0, blue: 1, alpha: 1), 7, 6),
                                                             (UIColor(red: 0, green: 1, blue: 1, alpha: 1), 7, 0),
                                                             (.white, 0, 0)]
                for (color, outside, drop) in passes {
                    func draw(_ text: String, _ font: UIFont, at point: CGPoint) {
                        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                        if outside > 0 {
                            attributes[.strokeColor] = color
                            attributes[.strokeWidth] = -(outside * 2 / font.pointSize * 100)
                        }
                        (text as NSString).draw(at: point, withAttributes: attributes)
                    }
                    let numberWidth = size(number, numberFont).width
                    draw(number, numberFont, at: CGPoint(x: numberRect.midX - numberWidth / 2, y: numberRect.minY + drop))
                    draw(caption, captionFont, at: CGPoint(x: captionOrigin.x, y: captionOrigin.y + drop))
                }
            }
            return image.cgImage.flatMap(resources.makeTexture)
        }

        bounds = CGRect(origin: .zero, size: canvas)
        fire.frame = bounds
        glyphOffset = glyphs.midY - bounds.midY
        if let after = stencil("\(to)") {
            let before = burns ? stencil("\(from)") ?? after : after
            let numbers = SIMD4<Float>(Float(numberRect.minX / canvas.width), Float(numberRect.minY / canvas.height),
                                       Float(numberRect.maxX / canvas.width), Float(numberRect.maxY / canvas.height))
            fire.setUp(resources: resources, before: before, after: after, numbers: numbers,
                       burnAt: burns ? Self.formDuration * 0.7 : nil)
        }
        addSubview(fire)
    }

    /// How long the fire takes to gather into the badge.
    static let formDuration: Double = 0.55

    required init?(coder: NSCoder) { nil }

    /// Starts its fire (still invisible: nothing has formed yet).
    @MainActor
    func ride(timeline: WaveTimeline, duration: Double) {
        fire.start()
    }

    /// The sweep's fire is collapsing into the badge: the old count forms out
    /// of it, then burns away to show the new one, while the fire keeps
    /// burning along the top. Then it can be swiped away, and otherwise
    /// burns out on its own after its stay. Called from the sweep's render thread.
    nonisolated func form() {
        fire.beginForming()
        DispatchQueue.main.async { [weak self] in
            let formed = DispatchTime.now() + Self.formDuration
            DispatchQueue.main.asyncAfter(deadline: formed) { [weak self] in self?.settle() }
            DispatchQueue.main.asyncAfter(deadline: formed + Self.stay) { [weak self] in
                guard let self, !self.dragging else { return }
                self.burnOut()
            }
        }
    }

    private var dragging = false

    @MainActor
    private func settle() {
        guard !dismissed, !settled else { return }
        settled = true
        rest = CGPoint(x: center.x, y: restY)
        isUserInteractionEnabled = true
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        dismissButton.isUserInteractionEnabled = true
        UIView.animate(withDuration: 0.3) { self.dismissButton.alpha = 1 }
        // Drains from the right, in step with the stay.
        UIView.animate(withDuration: Self.stay, delay: 0, options: [.curveLinear, .allowUserInteraction]) {
            self.timeLeftFill.frame.size.width = 0
        }
    }

    /// Only the letters, not the flames' headroom around them.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: 16, dy: 0).inset(by: UIEdgeInsets(top: 40, left: 0, bottom: 4, right: 0)).contains(point)
    }

    /// Follows the finger (reluctantly downwards, into the workout); a flick
    /// or a drag far enough up or sideways throws it off screen, anything
    /// less springs it back.
    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        let move = pan.translation(in: superview)
        switch pan.state {
        case .began, .changed:
            dragging = true
            let down = max(0, move.y)
            center = CGPoint(x: rest.x + move.x, y: rest.y + min(0, move.y) + down * 0.2)
            layer.opacity = Float(1 - min(0.5, hypot(move.x, min(0, move.y)) / 300))
        default:
            dragging = false
            let velocity = pan.velocity(in: superview)
            let away = move.y < -24 || abs(move.x) > 70 || velocity.y < -400 || abs(velocity.x) > 500
            if away, pan.state == .ended {
                // Off in the direction it was going (up if it was mostly still).
                var direction = CGVector(dx: velocity.x, dy: min(velocity.y, 0))
                if hypot(direction.dx, direction.dy) < 200 { direction = CGVector(dx: move.x, dy: min(move.y, -1)) }
                leave(by: direction)
            } else {
                UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0,
                               options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.center = self.rest
                    self.layer.opacity = 1
                }
            }
        }
    }

    @objc private func tapped() { leave(by: CGVector(dx: 0, dy: -1)) }

    /// Fades away with the fire behind it, thrown along `direction` if it has one.
    @MainActor
    private func leave(by direction: CGVector) {
        guard !dismissed else { return }
        isUserInteractionEnabled = false
        dismissButton.isUserInteractionEnabled = false
        let length = hypot(direction.dx, direction.dy)
        let throwDistance: CGFloat = 260
        let offset = length > 0 ? CGPoint(x: direction.dx / length * throwDistance, y: direction.dy / length * throwDistance) : .zero
        if length > 0 { UISelectionFeedbackGenerator().selectionChanged() }
        UIView.animate(withDuration: length > 0 ? 0.3 : 0.6, delay: 0, options: [length > 0 ? .curveEaseOut : .curveEaseIn, .beginFromCurrentState]) {
            self.center.x += offset.x
            self.center.y += offset.y
            self.layer.opacity = 0
            self.dismissButton.alpha = 0
        } completion: { _ in
            self.dismiss()
        }
    }

    /// How long it takes to burn away.
    static let burnOutDuration: Double = 0.95
    private func putOutFire() {
        onFireOut?()
        onFireOut = nil
    }

    /// Its time is up (or Dismiss): the fire behind it goes out, clearing
    /// the top, while the letters char and burn away from the bottom up.
    @MainActor
    private func burnOut() {
        guard !dismissed, !burningOut else { return }
        burningOut = true
        isUserInteractionEnabled = false
        dismissButton.isUserInteractionEnabled = false
        UIView.animate(withDuration: 0.25) { self.dismissButton.alpha = 0 }
        putOutFire()
        fire.beginBurnOut()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.burnOutDuration) { [weak self] in self?.dismiss() }
    }

    private var burningOut = false

    @MainActor
    func dismiss() {
        guard !dismissed else { return }
        dismissed = true
        fire.stop()
        host?.isHidden = true
        host = nil
        if Self.showing === self { Self.showing = nil }
        putOutFire()
    }
}

/// A view whose layer is a gradient, so it follows the view's size as it animates.
private final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}

/// The streak badge's window: touches on the badge are its own, everything
/// else falls through to the app below.
private final class BadgeWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self || hit === rootViewController?.view ? nil : hit
    }
}

/// Live fire for the streak badge, drawn from a
/// thread of its own like the sweep, so it keeps burning while the main
/// thread is busy.
private final class BadgeFireView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    nonisolated(unsafe) private var renderer: BadgeFireRenderer?

    private func prepareLayer(_ resources: WaveResources) -> CAMetalLayer {
        let scale = min(2, traitCollection.displayScale)
        let layer = self.layer as! CAMetalLayer
        layer.device = resources.device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.isOpaque = false
        layer.contentsScale = scale
        layer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        return layer
    }

    func setUp(resources: WaveResources, before: MTLTexture, after: MTLTexture, numbers: SIMD4<Float>, burnAt: Double?) {
        renderer = BadgeFireRenderer(resources: resources, layer: prepareLayer(resources), size: bounds.size,
                                     pipeline: resources.badgePipeline,
                                     before: before, after: after, numbers: numbers, burnAt: burnAt)
        renderer?.draw(time: 0)
    }

    func start() { renderer?.start() }
    func stop() { renderer?.stop() }
    nonisolated func beginForming() { renderer?.beginForming() }
    func beginBurnOut() { renderer?.beginBurnOut() }
}

/// Matches `BadgeUniforms` in StartSessionWave.metal.
private struct BadgeUniforms {
    var view: SIMD4<Float>
    var numbers: SIMD4<Float>
    var phase: SIMD4<Float>
}

private final class BadgeFireRenderer: NSObject, @unchecked Sendable {
    private let resources: WaveResources
    private weak var layer: CAMetalLayer?
    private let size: CGSize
    private let pipeline: MTLRenderPipelineState
    private let before: MTLTexture?
    private let after: MTLTexture?
    private let numbers: SIMD4<Float>
    private let burnAt: Double?
    private let lock = NSLock()
    private var stopped = false
    private var started: CFTimeInterval?
    private var formingAt: CFTimeInterval?
    private var burningAt: CFTimeInterval?

    init(resources: WaveResources, layer: CAMetalLayer, size: CGSize, pipeline: MTLRenderPipelineState,
         before: MTLTexture?, after: MTLTexture?, numbers: SIMD4<Float>, burnAt: Double?) {
        self.resources = resources
        self.layer = layer
        self.size = size
        self.pipeline = pipeline
        self.before = before
        self.after = after
        self.numbers = numbers
        self.burnAt = burnAt
    }

    func start() {
        let thread = Thread { [self] in
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            // Same rate as the sweep's fire behind it, so the two move in step.
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .current, forMode: .default)
            while !isStopped {
                _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
            }
            link.invalidate()
        }
        thread.name = "StreakBadgeFire"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() {
        lock.lock(); stopped = true; lock.unlock()
    }

    func beginForming() {
        lock.lock()
        if formingAt == nil { formingAt = CACurrentMediaTime() }
        lock.unlock()
    }

    func beginBurnOut() {
        lock.lock()
        if burningAt == nil { burningAt = CACurrentMediaTime() }
        lock.unlock()
    }

    private var isStopped: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard !isStopped else { return }
        // The time this frame will show, so the motion is paced to the display.
        let now = link.targetTimestamp
        if started == nil { started = now }
        lock.lock()
        let formingAt = self.formingAt
        let burningAt = self.burningAt
        lock.unlock()
        draw(time: now - started!, age: formingAt.map { now - $0 } ?? -1, burning: burningAt.map { now - $0 } ?? -1)
    }

    /// How far the burn has eaten through the old count to the new one, 0…1.
    private func burn(at age: Double) -> Float {
        guard let burnAt else { return 1 }
        let x = min(1, max(0, (age - burnAt) / 1.0))
        return Float(x)
    }

    /// `age` is how long the badge has been forming (negative: not yet).
    /// `burning` is how long it has been burning out (negative: not yet).
    func draw(time: Double, age: Double = -1, burning: Double = -1) {
        guard let layer, let drawable = layer.nextDrawable(),
              let command = resources.queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = BadgeUniforms(view: SIMD4(Float(size.width), Float(size.height), Float(time), burn(at: age)),
                                     numbers: numbers, phase: SIMD4(Float(age), Float(burning), 0, 0))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<BadgeUniforms>.stride, index: 0)
        if let before, let after {
            encoder.setFragmentTexture(before, index: 0)
            encoder.setFragmentTexture(after, index: 1)
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }
}

// MARK: Motion

/// Where the band is and how it looks at a given moment. Runs on the render thread.
private struct WaveTimeline {
    let size: CGSize

    static let sweepDuration: Double = 1.4
    static let maxWait: Double = 4

    var radius: CGSize { CGSize(width: size.width * 1.35, height: size.height * 0.34) }
    let tail: CGFloat = 52
    // Start below the screen so the workout enters through the rim from its first pixel.
    private var rimStart: CGFloat { size.height + 16 }
    // Account for the lower sides of the arch and the noise at its edge.
    private var rimAboveScreen: CGFloat { -radius.height * 0.08 - 18 }
    private var rimEnd: CGFloat { rimAboveScreen - tail }

    func rim(progress: Double) -> CGFloat {
        rimStart + (rimEnd - rimStart) * Self.ease(progress)
    }

    /// While the streak badge shows, the band stretches so the fire fills about
    /// the top third of the screen behind it, then shrinks back as it clears.
    var heldTail: CGFloat { size.height * 0.34 - rimAboveScreen }

    /// The rim waits just past the top edge while the streak badge finishes.
    var badgeHold: Double { progress(rimAt: rimAboveScreen) }
    var badgeReveal: Double { progress(rimAt: size.height * 0.55) }

    private func progress(rimAt y: CGFloat) -> Double {
        let target = (y - rimStart) / (rimEnd - rimStart)
        // Invert the ease by bisection.
        var low = 0.0, high = 1.0
        for _ in 0..<30 {
            let mid = (low + high) / 2
            if Self.ease(mid) < target { low = mid } else { high = mid }
        }
        return (low + high) / 2
    }

    func uniforms(time: Double, progress: Double, workoutReady: Bool, held: Double = 0) -> WaveUniforms {
        let trail = tail + (heldTail - tail) * CGFloat(held)
        let opacity = Self.ramp(time, 0, 0.12)
        let bulge = 16 * Self.ramp(progress, 0, 0.08) * (1 - Self.ramp(progress, 0.6, 0.92))
        return WaveUniforms(
            view: SIMD4(Float(size.width), Float(size.height), Float(time), workoutReady ? 1 : 0),
            dome: SIMD4(Float(size.width / 2), Float(rim(progress: progress)), Float(radius.width), Float(radius.height)),
            look: SIMD4(Float(trail), Float(opacity), 3.4, 0),
            warp: SIMD4(Float(bulge), 2.5, 0, 0))
    }

    /// cubic-bezier(0.32, 0, 0.2, 1): picks up from the button, crosses the
    /// screen quickly, and decelerates as the workout comes into focus. The
    /// end point is just past the top, so the slow finish isn't a strip
    /// lingering at the edge.
    static func ease(_ x: Double) -> Double {
        let (x1, y1, x2, y2) = (0.32, 0.0, 0.2, 1.0)
        func curve(_ t: Double, _ a: Double, _ b: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t
        }
        func slope(_ t: Double, _ a: Double, _ b: Double) -> Double {
            3 * (1 - t) * (1 - t) * a + 6 * (1 - t) * t * (b - a) + 3 * t * t * (1 - b)
        }
        var t = x
        for _ in 0..<8 {
            let d = slope(t, x1, x2)
            guard abs(d) > 1e-6 else { break }
            t = min(1, max(0, t - (curve(t, x1, x2) - x) / d))
        }
        return curve(t, y1, y2)
    }

    static func ramp(_ t: Double, _ from: Double, _ to: Double) -> Double {
        min(1, max(0, (t - from) / (to - from)))
    }
}

/// Matches `WaveUniforms` in StartSessionWave.metal.
private struct WaveUniforms {
    var view: SIMD4<Float>
    var dome: SIMD4<Float>
    var look: SIMD4<Float>
    var warp: SIMD4<Float>
}

// MARK: Rendering

/// Draws the wave into its Metal layer from a thread of its own. The main
/// thread only says when the workout is in place; the clock, motion and
/// drawing all happen here.
private final class WaveRenderer: NSObject, @unchecked Sendable {
    let resources: WaveResources
    weak var layer: CAMetalLayer?
    private let home: MTLTexture
    private let badgeHold: Double
    /// 0 → 1 while the fire stretches behind the streak badge.
    private var heldMix: Double = 0
    private let badgeReveal: Double
    let timeline: WaveTimeline
    /// The rim has risen past the Start button.
    /// The workout is coming into focus; the band is on its way out.
    var onSettle: (() -> Void)?
    /// The fire is clearing the top of the screen (render thread).
    var onReveal: (() -> Void)?
    private var revealed = false
    var onFinish: (() -> Void)?

    private let lock = NSLock()
    private var liveAt: CFTimeInterval?
    private var stopped = false
    /// Holds the fire near the top (see `WaveTimeline.badgeHold`) until the
    /// streak badge is done. Set before `start()`.
    private var heldForBadge = false

    // Render-thread state.
    private var thread: Thread?
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval?
    private var elapsed: Double = 0
    private var progress: Double = 0
    private var settled = false

    init(resources: WaveResources, home: MTLTexture, timeline: WaveTimeline) {
        self.resources = resources
        self.home = home
        self.timeline = timeline
        badgeHold = timeline.badgeHold
        badgeReveal = timeline.badgeReveal
    }

    func renderFirstFrame() {
        draw(timeline.uniforms(time: 0, progress: 0, workoutReady: false))
    }

    func start() {
        let thread = Thread { [self] in runLoop() }
        thread.name = "StartSessionWave"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
    }

    func holdForBadge() {
        lock.lock(); heldForBadge = true; lock.unlock()
    }

    /// The badge is gone: the fire carries on and clears the top.
    func releaseBadgeHold() {
        lock.lock(); heldForBadge = false; lock.unlock()
    }

    /// The real workout screen is in place under the overlay.
    func liveReady() {
        lock.lock()
        if liveAt == nil { liveAt = CACurrentMediaTime() }
        lock.unlock()
    }

    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
    }

    private var isStopped: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    private func runLoop() {
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .current, forMode: .default)
        self.link = link
        while !isStopped {
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
        }
        link.invalidate()
        self.link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard !isStopped else { return }
        let now = CACurrentMediaTime()
        // Real time, so a late frame catches up instead of reading as a pause.
        // Only a long stall (backgrounding) is clamped.
        let step = min(0.1, now - (lastTick ?? now))
        lastTick = now
        elapsed += step

        lock.lock()
        let liveAt = self.liveAt
        let heldForBadge = self.heldForBadge
        lock.unlock()

        // Give UIKit a frame to commit the Session view before opening the mask.
        let workoutReady = liveAt.map { now - $0 >= 0.03 } ?? false
        if !workoutReady, elapsed >= WaveTimeline.maxWait {
            stop()
            onFinish?()
            return
        }
        var limit: Double = workoutReady ? 1 : 0
        if heldForBadge { limit = min(limit, badgeHold) }
        progress = min(limit, progress + step / WaveTimeline.sweepDuration)

        // Grow the band into a wall of fire behind the badge as the rim nears
        // the top, and let it burn back down once the badge lets go.
        let holdTarget: Double = heldForBadge && progress >= badgeReveal ? 1 : 0
        heldMix += (holdTarget - heldMix) * min(1, step * 5)

        if !revealed, heldForBadge, progress >= badgeReveal {
            revealed = true
            onReveal?()
        }

        if !settled, progress >= 0.8 {
            settled = true
            onSettle?()
        }

        let held = heldMix * heldMix * (3 - 2 * heldMix)
        draw(timeline.uniforms(time: elapsed, progress: progress, workoutReady: workoutReady, held: held))

        if progress >= 1, heldMix < 0.01 {
            stop()
            onFinish?()
        }
    }

    private func draw(_ uniforms: WaveUniforms) {
        guard let layer, let drawable = layer.nextDrawable(),
              let command = resources.queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = uniforms
        encoder.setRenderPipelineState(resources.pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<WaveUniforms>.stride, index: 0)
        encoder.setFragmentTexture(home, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }
}

private final class WaveResources: @unchecked Sendable {
    @MainActor static let shared = WaveResources()

    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let badgePipeline: MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        func pipeline(_ fragment: String) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "waveVertex")
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        guard let wave = pipeline("waveFragment"), let badge = pipeline("badgeFire") else { return nil }
        self.device = device; self.queue = queue; self.pipeline = wave; self.badgePipeline = badge
    }

    /// The app's screens as they look now (not this overlay), with mipmaps for the blur.
    @MainActor
    func texture(of window: UIWindow) -> MTLTexture? {
        guard let root = window.rootViewController?.view else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(2, window.screen.scale)
        format.opaque = true
        format.preferredRange = .standard
        var captured = false
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { context in
            (root.backgroundColor ?? .systemBackground).setFill()
            context.fill(window.bounds)
            captured = root.drawHierarchy(in: root.convert(root.bounds, to: window), afterScreenUpdates: false)
        }
        guard captured, let cgImage = image.cgImage else { return nil }
        return makeTexture(cgImage)
    }

    /// Uploads the pixels and builds the mip chain on the GPU.
    func makeTexture(_ image: CGImage) -> MTLTexture? {
        let width = image.width, height = image.height
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let rowBytes = width * 4
        var pixels = [UInt8](repeating: 0, count: rowBytes * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: rowBytes, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: buffer.baseAddress!, bytesPerRow: rowBytes)
            return true
        }
        guard drawn, let command = queue.makeCommandBuffer(), let blit = command.makeBlitCommandEncoder() else { return nil }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        command.commit()
        return texture
    }
}

/// The sweep's feel: a soft rumble that swells as the band speeds up the
/// screen and fades as it slows, then a crisp tick as the workout settles.
/// The tick is triggered by the sweep itself, so it lands on time even when
/// the band eased off for a slow workout. Silent on devices without haptics.
private final class WaveHaptics: @unchecked Sendable {
    private let engine: CHHapticEngine
    private let rumble: CHHapticPatternPlayer
    private let tick: CHHapticPatternPlayer

    init?() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine = try? CHHapticEngine() else { return nil }
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        let hum = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.25),
        ], relativeTime: 0, duration: 1.2)
        let swell = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.06),
            .init(relativeTime: 0.45, value: 0.4),
            .init(relativeTime: 0.7, value: 0.32),
            .init(relativeTime: 1.0, value: 0.08),
            .init(relativeTime: 1.2, value: 0),
        ], relativeTime: 0)
        let brighten = CHHapticParameterCurve(parameterID: .hapticSharpnessControl, controlPoints: [
            .init(relativeTime: 0, value: -0.1),
            .init(relativeTime: 0.6, value: 0.15),
            .init(relativeTime: 1.2, value: 0),
        ], relativeTime: 0)
        let click = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.55),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.75),
        ], relativeTime: 0)
        guard let rumblePattern = try? CHHapticPattern(events: [hum], parameterCurves: [swell, brighten]),
              let tickPattern = try? CHHapticPattern(events: [click], parameters: []),
              let rumble = try? engine.makePlayer(with: rumblePattern),
              let tick = try? engine.makePlayer(with: tickPattern),
              (try? engine.start()) != nil else { return nil }
        self.engine = engine
        self.rumble = rumble
        self.tick = tick
    }

    func sweep() { play(rumble) }
    func settle() {
        try? rumble.stop(atTime: CHHapticTimeImmediate)
        play(tick)
    }

    private func play(_ player: CHHapticPatternPlayer) {
        try? engine.start()
        try? player.start(atTime: CHHapticTimeImmediate)
    }
}
