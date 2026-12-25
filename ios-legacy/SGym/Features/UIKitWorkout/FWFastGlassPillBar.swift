// Reused from ios/FastGym/FastGlassPillBar.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// A filter pill. Mirrors SGym's `FWGlassPillItem`, with a UIKit accent color.
struct FWGlassPillItem: Equatable {
    let id: String
    let title: String
    let accent: UIColor
}

/// UIKit port of SGym's glass pill bar (`ios-legacy/SGym/Components/MusclePills/GlassPillBar.swift`).
/// Tap a pill to select it, or hold the glass capsule and drag it between pills;
/// dragging toward an edge scrolls the row. Labels under the capsule turn white.
final class FWGlassPillTrack: UIView, UIGestureRecognizerDelegate {
    private let chipGap: CGFloat = 6
    private var chipWidths: [CGFloat] = []
    private var chipCenters: [CGFloat] = []
    static let inset: CGFloat = 16
    private let leadingInset: CGFloat = 24
    let scrollView = FWGlassPillScrollView()
    let indicator = UIVisualEffectView()
    private let selectedLabels = UIView()
    private let selectionMask = UIView()
    private let animationGeometry = UIView()
    private var whiteLabels: [UILabel] = []
    private var buttons: [UIButton] = []
    private var tabs: [FWGlassPillItem] = []
    private var displayedIndex = -1
    private var displayedTint: UIColor?
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private var progress: CGFloat = 0
    private var grabOffset: CGFloat = 0
    private var grabY: CGFloat = 0
    private var lastVelocity: CGFloat = 0
    private var dragViewportPoint: CGPoint = .zero
    private var edgeScrollVelocity: CGFloat = 0
    private var edgeScrollLink: CADisplayLink?
    private(set) var isTracking = false
    private var isSettling = false
    private var positionAnimator: UIViewPropertyAnimator?
    private var pressAnimator: UIViewPropertyAnimator?
    private var pressTargetTransform = CGAffineTransform.identity
    private var lastFollowedPosition: CGFloat?
    private var lastFollowedViewportWidth: CGFloat = 0
    private var lastFollowedContentWidth: CGFloat = 0
    var reduceMotion = false
    var followsPageProgress = false {
        didSet {
            guard followsPageProgress != oldValue else { return }
            // Following page progress must not change gesture ownership:
            // the capsule stays draggable and the surrounding row scrolls.
            lastFollowedPosition = nil
        }
    }
    var indicatorHeight: CGFloat = 44 {
        didSet {
            indicator.layer.cornerRadius = indicatorHeight / 2
            selectionMask.layer.cornerRadius = indicatorHeight / 2
        }
    }
    var onTrack: ((CGFloat) -> Void)?
    var onSelect: ((Int) -> Void)?
    var onReselect: (() -> Void)?

    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
    private lazy var press = UILongPressGestureRecognizer(target: self, action: #selector(pressed))

    override init(frame: CGRect) {
        super.init(frame: frame)
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        scrollView.clipsToBounds = false
        addSubview(scrollView)
        indicator.clipsToBounds = true
        indicator.layer.cornerRadius = 22
        scrollView.addSubview(indicator)
        // Glass may replace or resize its internal backing layers when tinted.
        // Animate a plain view alongside it to retain stable capsule geometry.
        animationGeometry.alpha = 0
        animationGeometry.isUserInteractionEnabled = false
        animationGeometry.accessibilityElementsHidden = true
        scrollView.addSubview(animationGeometry)
        // A second, stationary label row is visible only through the moving
        // capsule. Partial overlaps turn white without switching whole labels.
        selectedLabels.isUserInteractionEnabled = false
        selectedLabels.accessibilityElementsHidden = true
        selectionMask.backgroundColor = .black
        selectionMask.layer.cornerRadius = 22
        selectedLabels.mask = selectionMask
        scrollView.addSubview(selectedLabels)
        pan.delegate = self
        press.delegate = self
        press.minimumPressDuration = 0.3
        press.allowableMovement = 10
        // Labels remain independent buttons above the glass. Track touches
        // from the scroll view only when they start on the badge itself.
        scrollView.addGestureRecognizer(pan)
        scrollView.addGestureRecognizer(press)
        indicator.isUserInteractionEnabled = false
        // Do not make every chip tap wait for the indicator's pan recognizer.
        // A deliberate hold on the indicator pauses scrolling in beginTracking.
        // Ordinary drags, including those starting on a chip, scroll the row.
        press.cancelsTouchesInView = true
        indicator.isAccessibilityElement = false
        indicator.accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        let end = (chipCenters.last ?? Self.inset) + (chipWidths.last ?? 0) / 2
        scrollView.contentSize = CGSize(width: end + Self.inset, height: bounds.height)
        selectedLabels.frame = CGRect(origin: .zero, size: scrollView.contentSize)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: chipCenters[index] - chipWidths[index] / 2, y: bounds.midY - 26, width: chipWidths[index], height: 52)
            whiteLabels[index].bounds = button.bounds
            whiteLabels[index].center = button.center
        }
        if !isTracking && !isSettling {
            indicator.bounds = indicatorBounds(for: progress)
            indicator.center = center(for: progress)
            if followsPageProgress { followPagePosition() }
        }
        if positionAnimator?.isRunning == true || pressAnimator?.isRunning == true {
            synchronizeAnimatedSelectionMask()
        } else {
            updateSelectionMask()
        }
    }

    func configure(tabs: [FWGlassPillItem], position: CGFloat) {
        if self.tabs.map(\.id) != tabs.map(\.id) {
            lastFollowedPosition = nil
            stopPositionAnimation()
            if isTracking {
                isTracking = false
                edgeScrollLink?.invalidate()
                edgeScrollLink = nil
                edgeScrollVelocity = 0
                scrollView.isScrollEnabled = true
                animatePress(to: .identity)
            }
            self.tabs = tabs
            let font = UIFont.systemFont(ofSize: 14, weight: .semibold)
            chipWidths = tabs.map { tab in
                max(56, ceil((tab.title as NSString).size(withAttributes: [.font: font]).width) + 28)
            }
            var x = leadingInset
            chipCenters = chipWidths.map { width in
                let center = x + width / 2
                x += width + chipGap
                return center
            }
            buttons.forEach { $0.removeFromSuperview() }
            whiteLabels.forEach { $0.removeFromSuperview() }
            whiteLabels = tabs.map { tab in
                let label = UILabel()
                label.text = tab.title
                label.font = font
                label.textColor = .white
                label.textAlignment = .center
                selectedLabels.addSubview(label)
                return label
            }
            buttons = tabs.enumerated().map { index, tab in
                let button = UIButton(type: .system)
                var configuration = UIButton.Configuration.plain()
                configuration.title = tab.title
                configuration.baseForegroundColor = .secondaryLabel
                configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
                configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                    var attributes = attributes
                    attributes.font = .systemFont(ofSize: 14, weight: .semibold)
                    return attributes
                }
                button.configuration = configuration
                button.tag = index
                button.accessibilityLabel = tab.title
                button.addTarget(self, action: #selector(tapped), for: .touchUpInside)
                scrollView.addSubview(button)
                return button
            }
            scrollView.bringSubviewToFront(selectedLabels)
            displayedIndex = -1
            setNeedsLayout()
        }
        self.tabs = tabs
        guard !isTracking && !isSettling else { return }
        progress = clamped(position)
        indicator.bounds = indicatorBounds(for: progress)
        indicator.center = center(for: progress)
        updateSelectionMask()
        updateAppearance()
        if followsPageProgress {
            followPagePosition()
        } else {
            let index = Int(progress.rounded())
            if abs(progress - CGFloat(index)) < 0.001 { reveal(CGFloat(index), animated: !reduceMotion) }
        }
    }

    /// Keep All and its glass indicator anchored while the replacement chips
    /// settle in. Both label copies move together under the selection mask.
    func animateReplacement() {
        guard window != nil else { return }
        layoutIfNeeded()
        let viewport = scrollView.bounds
        let visible = buttons.indices.filter { $0 > 0 && buttons[$0].frame.intersects(viewport) }
        for (order, index) in visible.enumerated() {
            FWFilterReveal.animate(buttons[index].layer, index: min(order, 4), reduceMotion: reduceMotion)
            FWFilterReveal.animate(whiteLabels[index].layer, index: min(order, 4), reduceMotion: reduceMotion)
        }
    }

    func center(for progress: CGFloat) -> CGPoint {
        CGPoint(x: interpolated(chipCenters, at: progress), y: bounds.midY)
    }

    private func indicatorBounds(for progress: CGFloat) -> CGRect {
        CGRect(x: 0, y: 0, width: interpolated(chipWidths, at: progress), height: indicatorHeight)
    }

    private func interpolated(_ values: [CGFloat], at progress: CGFloat) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let position = clamped(progress)
        let lower = Int(position)
        let upper = min(lower + 1, values.count - 1)
        return values[lower] + (values[upper] - values[lower]) * (position - CGFloat(lower))
    }

    private func position(at x: CGFloat) -> CGFloat {
        guard let first = chipCenters.first, let last = chipCenters.last else { return 0 }
        if x <= first { return 0 }
        if x >= last { return CGFloat(chipCenters.count - 1) }
        for upper in 1..<chipCenters.count where x <= chipCenters[upper] {
            let lower = upper - 1
            return CGFloat(lower) + (x - chipCenters[lower]) / (chipCenters[upper] - chipCenters[lower])
        }
        return 0
    }

    private var localSpacing: CGFloat {
        let index = min(Int(progress), max(chipCenters.count - 2, 0))
        guard chipCenters.count > 1 else { return 80 }
        return chipCenters[index + 1] - chipCenters[index]
    }

    private func clamped(_ position: CGFloat) -> CGFloat {
        min(max(position, 0), CGFloat(max(tabs.count - 1, 0)))
    }

    private func stopPositionAnimation() {
        // Glass can expose a transient presentation layer when its material
        // updates. Read it only when our position spring is actually running.
        let presentedBounds = positionAnimator == nil ? indicator.bounds : (animationGeometry.layer.presentation()?.bounds ?? indicator.bounds)
        let presentedCenter = positionAnimator == nil
            ? indicator.center
            : presentedIndicatorCenter
        positionAnimator?.stopAnimation(true)
        positionAnimator = nil
        indicator.center = presentedCenter
        indicator.bounds = presentedBounds
        updateSelectionMask()
        progress = position(at: presentedCenter.x)
        isSettling = false
    }

    func beginTracking(at location: CGPoint) {
        guard !isTracking else { return }
        stopPositionAnimation()
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)
        scrollView.isScrollEnabled = false
        isTracking = true
        selectionFeedback.prepare()
        grabOffset = location.x - indicator.center.x
        grabY = location.y
        lastVelocity = 0
        dragViewportPoint = CGPoint(x: location.x - scrollView.contentOffset.x, y: location.y)
        edgeScrollVelocity = 0
        let target = FWGlassPillEdgeScrollTarget(track: self)
        let link = CADisplayLink(target: target, selector: #selector(FWGlassPillEdgeScrollTarget.tick))
        link.add(to: .main, forMode: .common)
        edgeScrollLink = link
        animatePress(to: CGAffineTransform(scaleX: 1.08, y: 1.10))
        onTrack?(progress)
    }

    func track(at location: CGPoint, velocity: CGFloat) {
        guard isTracking else { return }
        lastVelocity = velocity
        dragViewportPoint = CGPoint(x: location.x - scrollView.contentOffset.x, y: location.y)
        progress = position(at: location.x - grabOffset)
        indicator.bounds = indicatorBounds(for: progress)
        var dragCenter = center(for: progress)
        if !reduceMotion { dragCenter.y += min(max((location.y - grabY) * 0.2, -6), 6) }
        indicator.center = dragCenter
        if !reduceMotion {
            // Small directional deformation follows velocity without changing
            // the capsule's center or the snap coordinate.
            let direction = min(max(velocity / 1600, -1), 1)
            let deformation = CGAffineTransform(scaleX: 1.08 + abs(direction) * 0.035, y: 1.10 - abs(direction) * 0.02)
                .rotated(by: direction * 0.025)
            animatePress(to: deformation, duration: 0.20, dampingRatio: 1)
        }
        if pressAnimator?.isRunning == true {
            synchronizeAnimatedSelectionMask()
        } else {
            updateSelectionMask()
        }
        updateAppearance()
        onTrack?(progress)
    }

    /// Scroll content under a stationary finger. Badge geometry and pager
    /// progress are recomputed in content coordinates after each scroll step.
    func advanceEdgeScrolling(by elapsed: TimeInterval) {
        guard isTracking, bounds.width > 0 else { return }
        // Use the finger's requested center, even when the displayed badge is
        // clamped to a category. Pulling farther must keep increasing speed.
        let viewportCenter = dragViewportPoint.x - grabOffset
        let halfWidth = indicator.bounds.width / 2
        let edgeZone: CGFloat = 28
        let rightDepth = viewportCenter + halfWidth - (bounds.width - edgeZone)
        let leftDepth = edgeZone - (viewportCenter - halfWidth)
        let strength: CGFloat
        if rightDepth > 0 {
            strength = min(rightDepth / 120, 1)
        } else if leftDepth > 0 {
            strength = -min(leftDepth / 120, 1)
        } else {
            edgeScrollVelocity = 0
            return
        }
        let dt = CGFloat(min(max(elapsed, 0), 1.0 / 30))
        // Gentle near the edge, progressively faster with a deeper pull, up
        // to 1,200 pt/s. Retain the existing easing so speed changes stay smooth.
        let desiredVelocity = strength * (180 + 1020 * abs(strength))
        edgeScrollVelocity += (desiredVelocity - edgeScrollVelocity) * min(dt * 12, 1)
        let maximum = max(scrollView.contentSize.width - bounds.width, 0)
        let next = min(max(scrollView.contentOffset.x + edgeScrollVelocity * dt, 0), maximum)
        guard abs(next - scrollView.contentOffset.x) > 0.01 else { return }
        scrollView.setContentOffset(CGPoint(x: next, y: 0), animated: false)
        // UIKit rounds offsets to display pixels; follow the applied offset,
        // otherwise rounding errors accumulate between the finger and badge.
        let appliedOffset = scrollView.contentOffset.x
        track(at: CGPoint(x: dragViewportPoint.x + appliedOffset, y: dragViewportPoint.y), velocity: edgeScrollVelocity)
    }

    func finishTracking(cancelled: Bool = false) {
        guard isTracking else { return }
        isTracking = false
        edgeScrollLink?.invalidate()
        edgeScrollLink = nil
        edgeScrollVelocity = 0
        scrollView.isScrollEnabled = true
        let projection = cancelled ? 0 : min(max(lastVelocity * 0.06 / localSpacing, -0.2), 0.2)
        let index = Int(clamped(progress + projection).rounded())
        animatePress(to: .identity)
        select(index, velocity: cancelled ? 0 : lastVelocity)
    }

    func select(_ index: Int, velocity: CGFloat = 0) {
        guard !tabs.isEmpty else { return }
        stopPositionAnimation()
        let index = min(max(index, 0), tabs.count - 1)
        let destination = center(for: CGFloat(index))
        let destinationBounds = indicatorBounds(for: CGFloat(index))
        let distance = destination.x - indicator.center.x
        let distanceY = destination.y - indicator.center.y
        isSettling = true
        progress = CGFloat(index)
        updateAppearance()
        onSelect?(index)
        reveal(CGFloat(index), animated: !reduceMotion)
        if followsPageProgress { lastFollowedPosition = progress }
        guard !reduceMotion, hypot(distance, distanceY) > 0.1 else {
            indicator.center = destination
            indicator.bounds = destinationBounds
            updateSelectionMask()
            isSettling = false
            return
        }
        let normalizedVelocity = abs(distance) > 1 ? min(max(velocity / distance, -8), 8) : 0
        let timing = UISpringTimingParameters(dampingRatio: 0.86, initialVelocity: CGVector(dx: normalizedVelocity, dy: 0))
        let animator = UIViewPropertyAnimator(duration: 0.4, timingParameters: timing)
        animator.isUserInteractionEnabled = true
        animator.addAnimations {
            self.indicator.center = destination
            self.indicator.bounds = destinationBounds
            self.animationGeometry.center = destination
            self.animationGeometry.bounds = destinationBounds
        }
        animator.addCompletion { [weak self] position in
            guard let self, position == .end else { return }
            self.indicator.center = destination
            self.indicator.bounds = destinationBounds
            self.updateSelectionMask()
            self.isSettling = false
            self.positionAnimator = nil
        }
        positionAnimator = animator
        animator.startAnimation()
        startSelectionMaskAnimation()
    }

    private func animatePress(to transform: CGAffineTransform, duration: TimeInterval = 0.34, dampingRatio: CGFloat = 0.94) {
        guard transform != pressTargetTransform || reduceMotion else { return }
        pressTargetTransform = transform
        let presentation = pressAnimator?.isRunning == true ? presentedIndicatorTransform : indicator.transform
        pressAnimator?.stopAnimation(true)
        pressAnimator = nil
        indicator.transform = presentation
        updateSelectionMask()
        guard !reduceMotion else {
            indicator.transform = .identity
            updateSelectionMask()
            return
        }
        let animator = UIViewPropertyAnimator(duration: duration, dampingRatio: dampingRatio) {
            self.indicator.transform = transform
            self.animationGeometry.transform = transform
        }
        animator.isUserInteractionEnabled = true
        pressAnimator = animator
        animator.startAnimation()
        startSelectionMaskAnimation()
    }

    private var presentedIndicatorTransform: CGAffineTransform {
        animationGeometry.layer.presentation()?.affineTransform() ?? indicator.transform
    }

    private func updateSelectionMask() {
        UIView.performWithoutAnimation {
            animationGeometry.bounds = indicator.bounds
            animationGeometry.center = indicator.center
            animationGeometry.transform = indicator.transform
        }
        synchronizeAnimatedSelectionMask()
    }

    private func startSelectionMaskAnimation() {
        synchronizeAnimatedSelectionMask()
    }

    func synchronizeAnimatedSelectionMask() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        selectionMask.layer.bounds = animationGeometry.bounds
        selectionMask.layer.position = animationGeometry.center
        selectionMask.layer.setAffineTransform(animationGeometry.transform)
        selectionMask.layer.removeAllAnimations()
        // Use the plain view's complete animations, not glass's private layers.
        // The renderer moves the text mask even while SwiftUI builds a new page.
        for key in animationGeometry.layer.animationKeys() ?? [] {
            guard let animation = animationGeometry.layer.animation(forKey: key)?.copy() as? CAAnimation else { continue }
            animation.delegate = nil
            if animation.beginTime != 0 {
                animation.beginTime = selectionMask.layer.convertTime(animation.beginTime, from: animationGeometry.layer)
            }
            selectionMask.layer.add(animation, forKey: key)
        }
        // Only the capsule and its mask swell while held; titles keep their size.
        CATransaction.commit()
    }

    private var presentedIndicatorCenter: CGPoint {
        animationGeometry.layer.presentation()?.position ?? indicator.center
    }

    private func updateAppearance() {
        guard !tabs.isEmpty else { return }
        let index = min(max(Int(progress.rounded()), 0), tabs.count - 1)
        let selectionChanged = index != displayedIndex
        if selectionChanged {
            let shouldHaptic = displayedIndex >= 0
            displayedIndex = index
            if shouldHaptic {
                selectionFeedback.selectionChanged()
            }
        }
        let tab = tabs[index]
        let tint = tab.accent.withAlphaComponent(0.7)
        if displayedTint?.isEqual(tint) != true {
            if #available(iOS 26.0, *) {
                let effect = UIGlassEffect(style: .regular)
                effect.isInteractive = true
                effect.tintColor = tint
                indicator.effect = effect
            } else {
                // Before Liquid Glass, a tinted material keeps the white labels readable.
                indicator.effect = UIBlurEffect(style: .systemThinMaterial)
                indicator.contentView.backgroundColor = tint
            }
            displayedTint = tint
        }
        if selectionChanged {
            for (i, button) in buttons.enumerated() {
                button.accessibilityTraits = i == index ? [.button, .selected] : [.button]
            }
        }
    }

    private func followPagePosition() {
        // The page's native pan/deceleration already provides the animation.
        // Follow its fractional position directly; another UIScrollView
        // animation here would run after the page and capsule have settled.
        guard !scrollView.isTracking, !scrollView.isDecelerating else { return }
        guard bounds.width > 0, scrollView.contentSize.width > 0 else { return }
        // Only category/page motion or resizing should reposition the row.
        // Re-rendering the same page must preserve where the user scrolled.
        guard lastFollowedPosition != progress
                || lastFollowedViewportWidth != bounds.width
                || lastFollowedContentWidth != scrollView.contentSize.width else { return }
        lastFollowedPosition = progress
        lastFollowedViewportWidth = bounds.width
        lastFollowedContentWidth = scrollView.contentSize.width
        reveal(progress, animated: false)
    }

    private func reveal(_ position: CGFloat, animated: Bool) {
        guard bounds.width > 0 else { return }
        let maximum = max(scrollView.contentSize.width - bounds.width, 0)
        let x = min(max(center(for: position).x - bounds.midX, 0), maximum)
        if abs(scrollView.contentOffset.x - x) > 0.01 {
            scrollView.setContentOffset(CGPoint(x: x, y: 0), animated: animated)
        }
    }

    private var rowDragStart: CGFloat = 0
    private var rowDragAnimator: UIViewPropertyAnimator?

    /// Scrolls the row from a swipe that started outside it (the empty toolbar space).
    func beginRowDrag() {
        rowDragAnimator?.stopAnimation(true)
        rowDragAnimator = nil
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)
        rowDragStart = scrollView.contentOffset.x
    }

    func dragRow(by translation: CGFloat) {
        let maximum = max(scrollView.contentSize.width - bounds.width, 0)
        var x = rowDragStart - translation
        // Rubber-band past the ends, like the row's own scrolling.
        if x < 0 { x /= 3 } else if x > maximum { x = maximum + (x - maximum) / 3 }
        scrollView.contentOffset.x = x
    }

    /// Glides on with the swipe's velocity, then rests inside the row.
    func endRowDrag(velocity: CGFloat) {
        let maximum = max(scrollView.contentSize.width - bounds.width, 0)
        let projected = reduceMotion ? scrollView.contentOffset.x : scrollView.contentOffset.x - velocity * 0.3
        let target = min(max(projected, 0), maximum)
        let distance = target - scrollView.contentOffset.x
        guard abs(distance) > 0.5 else { return }
        let timing = UISpringTimingParameters(
            dampingRatio: 1,
            initialVelocity: CGVector(dx: min(max(-velocity / distance, -30), 30), dy: 0)
        )
        let animator = UIViewPropertyAnimator(duration: reduceMotion ? 0.2 : 0.55, timingParameters: timing)
        animator.isUserInteractionEnabled = true
        animator.addAnimations { self.scrollView.contentOffset.x = target }
        animator.addCompletion { [weak self] _ in self?.rowDragAnimator = nil }
        rowDragAnimator = animator
        animator.startAnimation()
    }

    @objc private func tapped(_ sender: UIButton) {
        if sender.tag == displayedIndex {
            onReselect?()
        } else {
            select(sender.tag)
        }
    }

    @objc private func pressed(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began: beginTracking(at: recognizer.location(in: scrollView))
        case .ended: finishTracking()
        case .cancelled, .failed: finishTracking(cancelled: true)
        default: break
        }
    }

    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            beginTracking(at: recognizer.location(in: scrollView))
            track(at: recognizer.location(in: scrollView), velocity: recognizer.velocity(in: scrollView).x)
        case .changed: track(at: recognizer.location(in: scrollView), velocity: recognizer.velocity(in: scrollView).x)
        case .ended: finishTracking()
        case .cancelled, .failed: finishTracking(cancelled: true)
        default: break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === pan || gestureRecognizer === press else { return true }
        let point = touch.location(in: scrollView)
        let frame: CGRect
        if positionAnimator != nil,
           let presentation = animationGeometry.layer.presentation() {
            frame = presentation.frame
        } else {
            frame = indicator.frame
        }
        return frame.contains(point)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // The badge pan is reserved for a hold that has already begun. Before
        // that, native scrolling can cancel the chip's pending touch-up action.
        gestureRecognizer !== pan || isTracking
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        let isBadgeGesture = gestureRecognizer === pan || gestureRecognizer === press
        let isOtherBadgeGesture = otherGestureRecognizer === pan || otherGestureRecognizer === press
        if isBadgeGesture && otherGestureRecognizer === scrollView.panGestureRecognizer {
            return true
        }
        if isOtherBadgeGesture && gestureRecognizer === scrollView.panGestureRecognizer {
            return true
        }
        return (gestureRecognizer === pan && otherGestureRecognizer === press)
            || (gestureRecognizer === press && otherGestureRecognizer === pan)
    }
}

/// UIButton normally retains its touch inside UIScrollView. Allow the native
/// scroll pan to cancel that touch so a swipe never selects the starting chip.
final class FWGlassPillScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        view is UIControl || super.touchesShouldCancel(in: view)
    }
}

/// The display link retains this target, which holds the control weakly.
/// Removing the view during a gesture cannot keep the view alive.
private final class FWGlassPillEdgeScrollTarget: NSObject {
    weak var track: FWGlassPillTrack?

    init(track: FWGlassPillTrack) { self.track = track }

    @objc func tick(_ link: CADisplayLink) {
        guard let track else { link.invalidate(); return }
        track.advanceEdgeScrolling(by: link.targetTimestamp - link.timestamp)
    }
}
