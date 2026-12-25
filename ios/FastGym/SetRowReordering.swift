import UIKit

/// Moves the existing set views while dragging; commits their IDs only on drop.
@MainActor
final class SetRowReordering {
    private let stack: UIStackView
    private let scroll: UIScrollView
    private unowned let canvas: UIView
    var onCommit: (([String]) -> Bool)?
    var onFinish: (() -> Void)?
    private var row: SetRowView?
    private var snapshot: UIView?
    private var original: [UIView] = []
    private var point: CGPoint = .zero
    private var offset: CGFloat = 0
    private var wasScrollEnabled = true
    private var displayLink: CADisplayLink?
    var isDragging: Bool { row != nil }

    init(stack: UIStackView, scroll: UIScrollView, canvas: UIView) {
        self.stack = stack
        self.scroll = scroll
        self.canvas = canvas
    }

    func handle(_ gesture: UILongPressGestureRecognizer, row candidate: SetRowView) {
        point = gesture.location(in: canvas)
        switch gesture.state {
        case .began:
            start(candidate, showsSnapshot: true)
        case .changed:
            update()
        case .ended:
            finish(commit: true)
        case .cancelled, .failed:
            cancel()
        default: break
        }
    }

    func cancel() { finish(commit: false) }

    /// The phases of a system drag that lifted a set row from its context menu.
    enum DragPhase { case began, ended, finished }

    /// Reorders with a system drag: the drag preview follows the finger, so the
    /// row's own floating copy stays hidden and only the stack rearranges.
    func handle(_ phase: DragPhase, session: UIDragSession, row candidate: SetRowView) {
        switch phase {
        case .began:
            self.session = session
            point = session.location(in: canvas)
            start(candidate, showsSnapshot: false)
        case .ended:
            if let session = self.session { point = session.location(in: canvas) }
            self.session = nil
            finish(commit: true)
        case .finished:
            // The drop animates the preview back onto the row first.
            candidate.alpha = 1
        }
    }

    private var session: UIDragSession?

    private func start(_ candidate: SetRowView, showsSnapshot: Bool) {
        guard row == nil, snapshot == nil, let copy = candidate.snapshotView(afterScreenUpdates: false) else { return }
        canvas.endEditing(true)
        canvas.layoutIfNeeded()
        original = stack.arrangedSubviews
        row = candidate
        copy.frame = candidate.convert(candidate.bounds, to: canvas)
        offset = point.y - copy.center.y
        if showsSnapshot {
            copy.layer.shadowColor = UIColor.black.cgColor
            copy.layer.shadowOpacity = 0.16
            copy.layer.shadowRadius = 12
            copy.layer.shadowOffset = CGSize(width: 0, height: 5)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } else {
            copy.alpha = 0
        }
        canvas.addSubview(copy)
        snapshot = copy
        candidate.alpha = showsSnapshot ? 0.15 : 0
        restoresAlpha = showsSnapshot
        wasScrollEnabled = scroll.isScrollEnabled
        scroll.isScrollEnabled = false
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private var restoresAlpha = true

    @objc private func tick(_ link: CADisplayLink) {
        guard row != nil else { return }
        if let session { point = session.location(in: canvas) }
        let viewport = scroll.convert(scroll.bounds, to: canvas)
        let top = viewport.minY + scroll.adjustedContentInset.top
        let bottom = viewport.maxY - scroll.adjustedContentInset.bottom
        let edge: CGFloat = 56
        let velocity = point.y < top + edge ? -min(1, (top + edge - point.y) / edge)
            : point.y > bottom - edge ? min(1, (point.y - bottom + edge) / edge) : 0
        let minimum = -scroll.adjustedContentInset.top
        let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let dt = CGFloat(link.targetTimestamp - link.timestamp)
        scroll.contentOffset.y = min(maximum, max(minimum, scroll.contentOffset.y + velocity * 480 * dt))
        update()
    }

    private func update() {
        guard let row, let snapshot else { return }
        snapshot.center.y = point.y - offset
        let center = stack.convert(snapshot.center, from: canvas).y
        let candidates = stack.arrangedSubviews.compactMap { $0 as? SetRowView }
            .filter { $0 !== row && !$0.isSuggested && !$0.isHidden }
        guard let target = candidates.first(where: { center < $0.frame.midY }) ?? candidates.last,
              let current = stack.arrangedSubviews.firstIndex(of: row),
              let targetIndex = stack.arrangedSubviews.firstIndex(of: target) else { return }
        let position = center < target.frame.midY ? targetIndex : targetIndex + 1
        let adjusted = position > current ? position - 1 : position
        guard adjusted != current else { return }
        stack.removeArrangedSubview(row)
        stack.insertArrangedSubview(row, at: adjusted)
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.18,
                       delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
            self.canvas.layoutIfNeeded()
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func finish(commit: Bool) {
        guard let row else { return }
        displayLink?.invalidate()
        displayLink = nil
        self.row = nil
        scroll.isScrollEnabled = wasScrollEnabled
        let ids = stack.arrangedSubviews.compactMap { $0 as? SetRowView }.filter { !$0.isSuggested }.map(\.setId)
        if !commit || onCommit?(ids) != true {
            for item in original {
                stack.removeArrangedSubview(item)
                stack.addArrangedSubview(item)
            }
        }
        original = []
        onFinish?()
        canvas.layoutIfNeeded()
        let copy = snapshot
        let restoresAlpha = self.restoresAlpha
        let destination = row.convert(row.bounds, to: canvas)
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.18,
                       delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
            copy?.frame = destination
        } completion: { [weak self] _ in
            if restoresAlpha { row.alpha = 1 }
            copy?.removeFromSuperview()
            self?.snapshot = nil
        }
    }
}
