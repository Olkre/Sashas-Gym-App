// Reused from ios/FastGym/ExercisePageDots.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// Exercise page dots in a glass capsule, ported from the main app's `SessionExercisePageIndicator`.
/// Tap a dot to jump to it, or drag across the capsule to scrub through exercises.
final class FWExercisePageDots: UIControl {
    private static let dotSize: CGFloat = 6
    private static let slotWidth: CGFloat = 11
    private static let slotHeight: CGFloat = 18
    private static let horizontalPadding: CGFloat = 8
    private static let height: CGFloat = 24
    private static let minimumWidth: CGFloat = 36

    /// Titles of the pages, used for the dot count and VoiceOver.
    var titles: [String] = [] {
        didSet {
            guard titles != oldValue else { return }
            rebuildDots()
        }
    }

    /// The committed page.
    private(set) var selectedIndex = 0
    /// The dot that looks active; follows a swipe live before the page settles.
    private var highlightedIndex = 0
    /// Called when a tap or scrub picks a page. `animated` is false while scrubbing.
    var onSelect: ((Int, Bool) -> Void)?

    private let background: UIVisualEffectView
    private let stack = UIStackView()
    private var dots: [UIView] = []
    private var scrubStartIndex: Int?
    private let feedback = UISelectionFeedbackGenerator()

    override init(frame: CGRect) {
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect()
            glass.isInteractive = true
            background = UIVisualEffectView(effect: glass)
        } else {
            background = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
            background.layer.borderWidth = 0.7
        }
        super.init(frame: frame)
        // Touches must land on the glass itself for interactive Liquid Glass to
        // respond (press, stretch and shimmer); the gestures below still fire.
        background.isUserInteractionEnabled = true
        if #available(iOS 26.0, *) {
            background.cornerConfiguration = .capsule()
        } else {
            background.clipsToBounds = true
            background.layer.cornerCurve = .continuous
        }
        addSubview(background)

        stack.axis = .horizontal
        stack.spacing = 0
        stack.isUserInteractionEnabled = false
        background.contentView.addSubview(stack)

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(scrubbed(_:))))

        isAccessibilityElement = true
        accessibilityLabel = "Exercise pages"
        accessibilityTraits = .adjustable
        updateBorder()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: CGSize {
        let width = CGFloat(titles.count) * Self.slotWidth + 2 * Self.horizontalPadding
        return CGSize(width: max(width, Self.minimumWidth), height: Self.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        background.frame = bounds
        if #unavailable(iOS 26.0) {
            background.layer.cornerRadius = bounds.height / 2
        }
        let dotsWidth = CGFloat(titles.count) * Self.slotWidth
        stack.frame = CGRect(
            x: (bounds.width - dotsWidth) / 2,
            y: (bounds.height - Self.slotHeight) / 2,
            width: dotsWidth,
            height: Self.slotHeight
        )
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateBorder()
        applyColors()
    }

    /// Sets the committed page, for example after a swipe settles.
    func setSelected(_ index: Int) {
        selectedIndex = clamp(index)
        setHighlighted(selectedIndex)
    }

    /// Moves the active dot without committing, for live swipe feedback.
    func setHighlighted(_ index: Int) {
        let index = clamp(index)
        guard index != highlightedIndex else { return }
        highlightedIndex = index
        let animate = !UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: animate ? 0.24 : 0, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.applyColors()
        }
        updateAccessibilityValue()
    }

    private func rebuildDots() {
        dots.forEach { $0.superview?.removeFromSuperview() }
        dots = titles.indices.map { _ in
            let dot = UIView()
            dot.layer.cornerRadius = Self.dotSize / 2
            dot.translatesAutoresizingMaskIntoConstraints = false
            let slot = UIView()
            slot.addSubview(dot)
            NSLayoutConstraint.activate([
                slot.widthAnchor.constraint(equalToConstant: Self.slotWidth),
                slot.heightAnchor.constraint(equalToConstant: Self.slotHeight),
                dot.widthAnchor.constraint(equalToConstant: Self.dotSize),
                dot.heightAnchor.constraint(equalToConstant: Self.dotSize),
                dot.centerXAnchor.constraint(equalTo: slot.centerXAnchor),
                dot.centerYAnchor.constraint(equalTo: slot.centerYAnchor),
            ])
            stack.addArrangedSubview(slot)
            return dot
        }
        selectedIndex = clamp(selectedIndex)
        highlightedIndex = clamp(highlightedIndex)
        applyColors()
        updateAccessibilityValue()
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    private func applyColors() {
        for (index, dot) in dots.enumerated() {
            dot.backgroundColor = index == highlightedIndex
                ? .label
                : UIColor.secondaryLabel.withAlphaComponent(0.35)
        }
    }

    private func updateBorder() {
        guard background.layer.borderWidth > 0 else { return }
        background.layer.borderColor = UIColor.label.withAlphaComponent(0.08).resolvedColor(with: traitCollection).cgColor
    }

    private func updateAccessibilityValue() {
        guard titles.indices.contains(highlightedIndex) else {
            accessibilityValue = nil
            return
        }
        accessibilityValue = "Exercise \(highlightedIndex + 1) of \(titles.count), \(titles[highlightedIndex])"
    }

    private func clamp(_ index: Int) -> Int {
        min(max(index, 0), max(titles.count - 1, 0))
    }

    private func choose(_ index: Int, animated: Bool) {
        let index = clamp(index)
        guard index != selectedIndex else { return }
        feedback.selectionChanged()
        setSelected(index)
        onSelect?(index, animated)
        sendActions(for: .valueChanged)
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let x = gesture.location(in: stack).x
        choose(Int(x / Self.slotWidth), animated: true)
    }

    @objc private func scrubbed(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            scrubStartIndex = selectedIndex
            feedback.prepare()
        case .changed:
            // Follow the finger: pulling right selects a dot to the right.
            let start = scrubStartIndex ?? selectedIndex
            let offset = Int((gesture.translation(in: self).x / Self.slotWidth).rounded())
            choose(start + offset, animated: false)
        default:
            scrubStartIndex = nil
        }
    }

    override func accessibilityIncrement() {
        choose(selectedIndex + 1, animated: true)
    }

    override func accessibilityDecrement() {
        choose(selectedIndex - 1, animated: true)
    }
}
