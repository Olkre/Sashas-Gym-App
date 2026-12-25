// Reused from ios/FastGym/ExerciseFormViews.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// The same four vector figures and pastel silhouettes used by SGym's sheet.
/// Like SGym, the tiles spring in one after another the first time the sheet
/// appears, each figure settling a beat after its container, and a touched
/// tile presses in slightly.
final class FWExerciseFormIllustrationView: UIView {
    private var tiles: [UIView] = []
    private var figures: [UIView] = []
    private var hasPlayedEntrance = false
    private weak var pressedTile: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = false; accessibilityElementsHidden = true
        let colors: [UIColor] = [
            .init(red: 254/255, green: 242/255, blue: 197/255, alpha: 1),
            .init(red: 212/255, green: 238/255, blue: 252/255, alpha: 1),
            .init(red: 208/255, green: 250/255, blue: 222/255, alpha: 1),
            .init(red: 253/255, green: 215/255, blue: 217/255, alpha: 1),
        ]
        // SGym's dark tints, blended over the dark sheet background so they stay solid.
        let darkColors: [UIColor] = [
            .init(red: 112/255, green: 88/255, blue: 28/255, alpha: 1),
            .init(red: 42/255, green: 100/255, blue: 139/255, alpha: 1),
            .init(red: 42/255, green: 112/255, blue: 72/255, alpha: 1),
            .init(red: 122/255, green: 67/255, blue: 76/255, alpha: 1),
        ]
        tiles = Array(repeating: UIView(), count: 4); figures = tiles
        for index in (0..<4).reversed() {
            let tile = UIView(frame: CGRect(x: CGFloat(index) * 47, y: 0, width: 64, height: 64))
            let container = UIImageView(image: UIImage(named: "CreateExerciseContainer\(index)")?.withRenderingMode(.alwaysTemplate))
            // Opaque in both modes so overlapping tiles never show through each other.
            container.tintColor = UIColor { traits in traits.userInterfaceStyle == .dark ? darkColors[index] : colors[index] }
            let figure = UIImageView(image: UIImage(named: "CreateExerciseFigure\(index)"))
            for image in [container, figure] {
                image.contentMode = .scaleAspectFit; image.frame = tile.bounds
                tile.addSubview(image)
            }
            addSubview(tile)
            tiles[index] = tile; figures[index] = figure
        }
        resetForEntrance()
    }
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !hasPlayedEntrance else { return }
        hasPlayedEntrance = true
        // The sheet attaches its view inside a non-animated presentation pass;
        // start on the next turn so the springs are not flattened by it.
        DispatchQueue.main.async { self.playEntrance() }
    }

    private func resetForEntrance() {
        for (index, tile) in tiles.enumerated() {
            tile.alpha = 0
            guard !UIAccessibility.isReduceMotionEnabled else { continue }
            let tilt = CGFloat(index.isMultiple(of: 2) ? -6 : 6) * .pi / 180
            tile.transform = CGAffineTransform(translationX: 0, y: 8).rotated(by: tilt).scaledBy(x: 0.92, y: 0.92)
            figures[index].transform = CGAffineTransform(translationX: 0, y: 5).scaledBy(x: 0.9, y: 0.9)
        }
    }

    private func playEntrance() {
        if UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.tiles.forEach { $0.alpha = 1 }
            }
            return
        }
        // Matches SGym: 0.5s spring, 0.2 bounce, 50ms stagger after a short intro delay.
        let introDelay = 0.075
        for (index, tile) in tiles.enumerated() {
            let delay = introDelay + Double(index) * 0.05
            UIView.animate(springDuration: 0.5, bounce: 0.2, delay: delay, options: [.allowUserInteraction]) {
                tile.alpha = 1
                tile.transform = .identity
            }
            UIView.animate(springDuration: 0.5, bounce: 0.2, delay: delay + 0.05, options: [.allowUserInteraction]) {
                self.figures[index].transform = .identity
            }
        }
    }

    // MARK: Press feedback

    private func tile(at touches: Set<UITouch>) -> UIView? {
        guard let point = touches.first?.location(in: self) else { return nil }
        // Tiles overlap; the leftmost sits on top, so search front to back.
        return subviews.reversed().first { $0.frame.contains(point) }
    }

    private func setPressed(_ tile: UIView?) {
        guard tile !== pressedTile else { return }
        let previous = pressedTile
        pressedTile = tile
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]) {
            previous?.transform = .identity
            tile?.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { setPressed(tile(at: touches)) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { setPressed(nil) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { setPressed(nil) }
}

/// Shared, cached generated artwork is loaded only for visible icon cells.
final class FWExerciseFormIconView: UIView {
    private let image = UIImageView()
    private var representedIcon = ""
    private var paddingConstraints: [NSLayoutConstraint] = []
    override init(frame: CGRect) {
        super.init(frame: frame)
        image.contentMode = .scaleAspectFit
        image.preferredSymbolConfiguration = .init(pointSize: 30)
        image.translatesAutoresizingMaskIntoConstraints = false; addSubview(image)
        paddingConstraints = [
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5), image.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            image.topAnchor.constraint(equalTo: topAnchor, constant: 5), image.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ]
        NSLayoutConstraint.activate(paddingConstraints)
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { nil }
    func setPadding(_ value: CGFloat) {
        for (index, constraint) in paddingConstraints.enumerated() { constraint.constant = index % 2 == 0 ? value : -value }
    }
    func setIcon(_ value: String) {
        guard value != representedIcon else { return }
        representedIcon = value
        let source = FWExerciseIcon.source(icon: value, title: "", exerciseType: nil)
        image.image = FWExerciseIcon.placeholder(for: source)
        if case .remote(let url) = source {
            FWExerciseIcon.load(url) { [weak self] image in
                guard let self, self.representedIcon == value else { return }
                self.image.image = image
            }
        }
    }
}

final class FWExerciseFormIconCell: UICollectionViewCell {
    private let icon = FWExerciseFormIconView()
    private let selection = FWGlassBackgroundView(shape: .capsule, tint: UIColor.systemBlue.withAlphaComponent(0.14))
    override init(frame: CGRect) {
        super.init(frame: frame)
        for child in [selection, icon] { child.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(child) }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: contentView.leadingAnchor), icon.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            icon.topAnchor.constraint(equalTo: contentView.topAnchor), icon.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            selection.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: -2), selection.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: 2),
            selection.topAnchor.constraint(equalTo: contentView.topAnchor), selection.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { nil }
    func configure(_ option: FWExerciseFormIcon, selected: Bool) {
        icon.setIcon(option.name); icon.tintColor = selected ? .systemBlue : .secondaryLabel
        selection.isHidden = !selected
        accessibilityLabel = "Use \(option.label) icon"
        accessibilityTraits = selected ? [.button, .selected] : .button
    }
    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = self.isHighlighted && !UIAccessibility.isReduceMotionEnabled ? .init(scaleX: 0.9, y: 0.9) : .identity
            }
        }
    }
}

/// A wrapping chip layout with no nested scrolling or per-frame allocations.
final class FWExerciseFormFlowView: UIView {
    private var items: [UIView] = []
    private var measuredWidth: CGFloat = 0
    func setViews(_ views: [UIView]) {
        items.forEach { $0.removeFromSuperview() }
        items = views
        items.forEach(addSubview)
        invalidateIntrinsicContentSize(); setNeedsLayout()
    }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: arrange(width: max(bounds.width, 1), apply: false)) }
    override func layoutSubviews() {
        super.layoutSubviews()
        if measuredWidth != bounds.width { measuredWidth = bounds.width; invalidateIntrinsicContentSize() }
        _ = arrange(width: bounds.width, apply: true)
    }
    private func arrange(width: CGFloat, apply: Bool) -> CGFloat {
        guard width > 0 else { return 44 }
        var x: CGFloat = 0; var y: CGFloat = 0; var rowHeight: CGFloat = 0
        for item in items {
            let size = item.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            let itemWidth = min(width, size.width)
            let height = max(40, size.height)
            if x > 0 && x + itemWidth > width { x = 0; y += rowHeight + 8; rowHeight = 0 }
            if apply { item.frame = CGRect(x: x, y: y, width: itemWidth, height: height) }
            rowHeight = max(rowHeight, height); x += itemWidth + 8
        }
        return y + rowHeight
    }
}

final class FWExerciseFormActivationRow: UIView {
    var onChange: ((Int) -> Void)?
    private let percent = UILabel()
    private let slider = UISlider()
    private var adjustmentStartValue: Float?
    init(name: String, value: Int) {
        super.init(frame: .zero)
        let label = UILabel(); label.text = name; label.font = .preferredFont(forTextStyle: .subheadline); label.numberOfLines = 2
        label.widthAnchor.constraint(equalToConstant: 92).isActive = true
        percent.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); percent.textAlignment = .right
        percent.widthAnchor.constraint(equalToConstant: 40).isActive = true
        slider.minimumValue = 0; slider.maximumValue = 100; slider.value = Float(value)
        slider.accessibilityLabel = "\(name) activation"
        slider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.adjustmentStartValue = self.slider.value
        }, for: .touchDown)
        slider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            defer { self.adjustmentStartValue = nil }
            guard let start = self.adjustmentStartValue, start != self.slider.value else { return }
            // One confirmation on release, rather than buzzing through every 5% step.
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        }, for: [.touchUpInside, .touchUpOutside])
        slider.addAction(UIAction { [weak self] _ in
            self?.adjustmentStartValue = nil
        }, for: .touchCancel)
        slider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let value = Int((self.slider.value / 5).rounded()) * 5
            self.slider.value = Float(value)
            self.update(value)
            self.onChange?(value)
        }, for: .valueChanged)
        let row = UIStackView(arrangedSubviews: [label, slider, percent]); row.spacing = 12; row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false; addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor), heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        update(value)
    }
    required init?(coder: NSCoder) { nil }
    private func update(_ value: Int) {
        percent.text = "\(value)%"
        slider.accessibilityValue = "\(value) percent"
        slider.minimumTrackTintColor = FWWeeklyProgress.bodyMapColor(level: Double(value) / 100)
    }
}
