import UIKit

/// Where the bottom filter chips sit relative to `safeAreaLayoutGuide.bottom`.
///
/// The chips belong `toolbarGap` above the top of the visible bottom bar, so
/// the constant is that top edge minus the safe area's bottom edge, however
/// much of the bar the safe area already clears. Both numbers are measured on
/// screen; nothing here assumes a bar height.
///
/// Measuring takes care. On iOS 26 `UINavigationController.toolbar` is not in
/// the view hierarchy at all: its `bounds` span the whole screen and its
/// subviews have zero frames, while the glass Search / filter / create pills
/// are drawn by a separate `_UIFloatingBarContainerView`. Treating the toolbar
/// as unmeasurable and lifting by a guessed bar height (what shipped through
/// #87) parked the chips ~60pt above a safe area that already ended 10pt above
/// the pills.
enum FilterPillPlacement {
    /// Nestle into the home-indicator band when there is no toolbar.
    static let restingBottomConstant: CGFloat = 8
    /// Gap between the chip row and the top of the bar below it.
    static let toolbarGap: CGFloat = 8
    /// Floating Search / action glass is ~48–62pt. A measurement taller than
    /// this is a container, not a bar the chips should clear.
    static let maxToolbarHeight: CGFloat = 72
    /// How far below the safe area a bar may start and still count. Past this
    /// it is still sliding in (or a stale frame), so it is not measured yet.
    static let maxToolbarDrop: CGFloat = 24
    /// On iOS 26 the glass bar floats with its top edge ~10pt below the safe
    /// area's bottom (which reserves 52pt for a standard bar). Resting there
    /// before the bar finishes sliding in keeps the chips from jumping down.
    static let floatingBarOverlap: CGFloat = -10

    /// `toolbarTop` and `safeAreaBottom` are Y positions in the same view.
    /// Pass `toolbarTop == nil` when the bar is visible but not measurable;
    /// the chips then sit `toolbarGap` above the bar's resting position
    /// (above the safe area on iOS 17–25, or 10pt below it on iOS 26).
    /// `toolbarHidden` wins, so a stale frame can't keep the chips lifted.
    static func bottomConstant(
        toolbarTop: CGFloat?,
        safeAreaBottom: CGFloat,
        toolbarHidden: Bool,
        isFloatingBar: Bool? = nil
    ) -> CGFloat {
        guard !toolbarHidden else { return restingBottomConstant }
        let floating: Bool
        if let isFloatingBar {
            floating = isFloatingBar
        } else if #available(iOS 26.0, *) {
            floating = true
        } else {
            floating = false
        }
        let fallbackOverlap: CGFloat = floating ? floatingBarOverlap : 0
        let fallback = -(fallbackOverlap + toolbarGap)
        guard let toolbarTop, toolbarTop > 1 else { return fallback }
        let overlap = safeAreaBottom - toolbarTop
        // A full-screen frame would drag the chips (and their fade) up over the
        // whole list; a bar far below the safe area has not arrived yet.
        if overlap > maxToolbarHeight || overlap < -maxToolbarDrop { return fallback }
        // Negative overlap: the safe area ends above the bar, so the chips
        // come down toward it rather than sitting a bar height too high.
        return -(overlap + toolbarGap)
    }

    /// Top edge of the visible bottom bar in `view`'s coordinates, or nil when
    /// nothing usable has been laid out yet.
    static func toolbarTop(of navigationController: UINavigationController?, in view: UIView) -> CGFloat? {
        guard let navigationController, !navigationController.isToolbarHidden else { return nil }
        let toolbar = navigationController.toolbar
        // iOS 17–25: a real bar in the hierarchy. iOS 26: detached, so skip it.
        if let toolbar, toolbar.window != nil, let top = top(of: toolbar, in: view) { return top }
        return floatingBarTop(in: navigationController.view, avoiding: view)
    }

    /// The top of a standard `UIToolbar`, in `view`'s coordinates.
    static func top(of toolbar: UIToolbar, in view: UIView) -> CGFloat? {
        let floating = toolbar.subviews
            .filter { $0.bounds.height >= 36 && $0.bounds.height <= maxToolbarHeight }
            .max { $0.bounds.height < $1.bounds.height }
        let source: UIView = floating ?? toolbar
        let frame = view.convert(source.bounds, from: source)
        guard frame.height > 1, frame.minY > 1 else { return nil }
        if floating == nil, frame.height > maxToolbarHeight { return nil }
        return frame.minY
    }

    /// The iOS 26 glass bar: the highest bar-sized view in the lower half of
    /// the navigation controller's view, ignoring the screen's own content.
    /// Matching on size and place rather than UIKit's private class names keeps
    /// it working when those change.
    static func floatingBarTop(in container: UIView, avoiding content: UIView) -> CGFloat? {
        var top: CGFloat?
        func visit(_ candidate: UIView) {
            guard candidate !== content, !candidate.isHidden, candidate.alpha > 0.01 else { return }
            let frame = content.convert(candidate.bounds, from: candidate)
            let isBar = frame.height >= 36 && frame.height <= maxToolbarHeight
                && frame.width >= 36 && frame.width <= content.bounds.width
                && frame.minY > content.bounds.midY
            if isBar {
                top = min(top ?? frame.minY, frame.minY)
            } else {
                candidate.subviews.forEach(visit)
            }
        }
        container.subviews.forEach(visit)
        return top
    }
}

/// Presentation-only motion leaves layout and hit testing immediately ready.
/// The same keyed animation replaces an interrupted reveal on rapid selection.
enum FilterReveal {
    static func animate(_ layer: CALayer, index: Int, reduceMotion: Bool,
                        offset: CGFloat = 6, duration: TimeInterval = 0.18,
                        fromOpacity: Float = 0.25, stagger: TimeInterval = 0.03, maxIndex: Int = 4) {
        let duration = reduceMotion ? 0.12 : duration
        let key = "filterReveal"
        let interrupted = layer.animation(forKey: key) != nil
        let presentation = layer.presentation()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = interrupted ? presentation?.opacity ?? 1 : fromOpacity
        fade.toValue = 1
        fade.duration = duration
        var animations: [CAAnimation] = [fade]
        if !reduceMotion {
            let lift = CABasicAnimation(keyPath: "transform.translation.y")
            lift.fromValue = interrupted ? presentation?.value(forKeyPath: "transform.translation.y") ?? 0 : offset
            lift.toValue = 0
            lift.duration = duration
            animations.append(lift)
        }
        let reveal = CAAnimationGroup()
        reveal.animations = animations
        reveal.duration = duration
        reveal.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + (reduceMotion ? 0 : Double(min(index, maxIndex)) * stagger)
        reveal.fillMode = .backwards
        reveal.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        layer.add(reveal, forKey: key)
    }
}
