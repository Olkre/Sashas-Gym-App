// Reused from ios/FastGym/WeeklyOverviewView.swift; native state/auth are supplied by NativeWorkoutAdapter.
import SwiftUI
import UIKit

/// The session overview card from the main app: page one is a body map of
/// this session (or this week), page two is this week's targets. Swipe or tap
/// the dots to switch. Ported from `SessionMuscleMapSection`,
/// `SessionOverviewPager` and `SessionWeeklyGoalsCard`.
final class FWWeeklyOverviewView: UIView, UIScrollViewDelegate {
    static let mapHeight: CGFloat = 220
    private static let inset: CGFloat = 20

    /// Called whenever the card's height changes (while swiping between pages).
    var onHeightChange: ((CGFloat) -> Void)?
    /// Called when a weekly target tile is tapped.
    var onSelectCategory: ((String) -> Void)?

    private let scroller = UIScrollView()
    private let mapCard = UIView()
    private let canvas = FWBodyMapCanvasView()
    var gender: BodyMapGender = .male { didSet { canvas.gender = gender } }
    private let periodButton = UIButton(type: .system)
    private let goals = FWWeeklyGoalsView()
    private let dots = FWPageDotsButton()
    private var showsWeek = false
    private var progress: CGFloat = 0
    private var goalsHeight: CGFloat = 220
    private var sessionUsage: [FWMuscleUsage] = []
    private var weekUsage: [FWMuscleUsage] = []
    private var targets: [FWWeeklyTarget] = []
    private var hasGoals: Bool { !goals.isEmpty }

    /// The card's current height, between the map and goals heights.
    private(set) var height: CGFloat = FWWeeklyOverviewView.mapHeight

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true

        scroller.isPagingEnabled = true
        scroller.showsHorizontalScrollIndicator = false
        scroller.alwaysBounceVertical = false
        scroller.delegate = self
        scroller.contentInsetAdjustmentBehavior = .never
        addSubview(scroller)

        mapCard.backgroundColor = .secondarySystemGroupedBackground
        mapCard.layer.cornerRadius = 22
        mapCard.layer.cornerCurve = .continuous
        mapCard.clipsToBounds = true
        mapCard.addSubview(canvas)
        canvas.isAccessibilityElement = true
        canvas.accessibilityTraits = .image
        scroller.addSubview(mapCard)

        configurePeriodButton()
        mapCard.addSubview(periodButton)

        goals.onSelect = { [weak self] name in self?.onSelectCategory?(name) }
        scroller.addSubview(goals)

        dots.addAction(UIAction { [weak self] _ in self?.togglePage() }, for: .touchUpInside)
        addSubview(dots)
        updateDots()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func update(sessionUsage: [FWMuscleUsage], weekUsage: [FWMuscleUsage], targets: [FWWeeklyTarget], items: [FWWeeklyProgress.Item]) {
        self.sessionUsage = sessionUsage
        self.weekUsage = weekUsage
        self.targets = targets
        goals.items = FWWeeklyProgress.sorted(items)
        scroller.isScrollEnabled = hasGoals
        dots.isHidden = !hasGoals
        if !hasGoals, progress > 0 {
            scroller.setContentOffset(.zero, animated: false)
        }
        redrawMap()
        setNeedsLayout()
    }

    private func configurePeriodButton() {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .gray()
            configuration.cornerStyle = .capsule
        }
        configuration.imagePadding = 6
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        configuration.baseForegroundColor = .label
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).fwWithWeight(.semibold)
            return attributes
        }
        periodButton.configuration = configuration
        periodButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.showsWeek.toggle()
            UISelectionFeedbackGenerator().selectionChanged()
            self.redrawMap(animated: true)
        }, for: .touchUpInside)
        updatePeriodButton()
    }

    private func updatePeriodButton() {
        // The button names the other view, like the main app.
        periodButton.configuration?.title = showsWeek ? "This session" : "This week"
        periodButton.configuration?.image = UIImage(systemName: showsWeek ? "figure.strengthtraining.traditional" : "calendar")
        periodButton.accessibilityLabel = showsWeek ? "Show this session body map" : "Show this week's body map"
    }

    private func redrawMap(animated: Bool = false) {
        updatePeriodButton()
        let usage = showsWeek ? weekUsage + sessionUsage : sessionUsage
        canvas.setUsage(regions: FWWeeklyProgress.regions(from: usage),
                        targets: showsWeek ? targets : nil, animated: animated)
        canvas.accessibilityLabel = "Body map for \(showsWeek ? "this week" : "this session")"
        canvas.setNeedsDisplay()
        // The pill's label changes length.
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let pageWidth = width - 2 * Self.inset
        goalsHeight = goals.height(forWidth: pageWidth)
        scroller.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        scroller.contentSize = CGSize(width: hasGoals ? width * 2 : width, height: bounds.height)
        mapCard.frame = CGRect(x: Self.inset, y: 0, width: pageWidth, height: Self.mapHeight)
        canvas.frame = mapCard.bounds.insetBy(dx: 8, dy: 8)
        let buttonSize = periodButton.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 30))
        periodButton.frame = CGRect(x: 10, y: 10, width: buttonSize.width, height: 30)
        goals.frame = CGRect(x: width + Self.inset, y: 0, width: pageWidth, height: goalsHeight)
        // 44pt touch target; the 36x24 glass sits 10pt inside the card's corner.
        dots.frame = CGRect(x: width - Self.inset - 10 - 36 - 4, y: 0, width: 44, height: 44)
        updateHeight()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0 else { return }
        progress = min(1, max(0, scrollView.contentOffset.x / scrollView.bounds.width))
        updateDots()
        updateHeight()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func updateHeight() {
        let target: CGFloat
        if UIAccessibility.isReduceMotionEnabled {
            target = progress >= 0.5 ? goalsHeight : Self.mapHeight
        } else {
            target = Self.mapHeight + (goalsHeight - Self.mapHeight) * progress
        }
        guard abs(target - height) > 0.5 else { return }
        height = target
        onHeightChange?(target)
    }

    private func updateDots() {
        let page = progress >= 0.5 ? 1 : 0
        dots.page = page
        dots.accessibilityLabel = page == 0 ? "Show weekly goals" : "Show body map"
    }

    private func togglePage() {
        let page = progress >= 0.5 ? 0 : 1
        UISelectionFeedbackGenerator().selectionChanged()
        scroller.setContentOffset(CGPoint(x: CGFloat(page) * scroller.bounds.width, y: 0), animated: !UIAccessibility.isReduceMotionEnabled)
    }
}

/// Two dots in an interactive glass capsule; tapping switches pages.
private final class FWPageDotsButton: UIButton {
    var page = 0 {
        didSet { if page != oldValue { applyDots() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        var style: UIButton.Configuration
        if #available(iOS 26.0, *) {
            style = .glass()
        } else {
            style = .gray()
        }
        style.cornerStyle = .capsule
        // Keep the compact capsule inside its full 44-point touch target.
        style.background.backgroundInsets = NSDirectionalEdgeInsets(top: 10, leading: 4, bottom: 10, trailing: 4)
        configuration = style
        isAccessibilityElement = true
        accessibilityTraits = .button
        applyDots()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyDots()
    }

    private func applyDots() {
        // Native image content participates in the glass button's deformation;
        // sibling dot views remain stationary while its glass scales.
        let image = UIGraphicsImageRenderer(size: CGSize(width: 17, height: 6)).image { _ in
            for index in 0..<2 {
                let color = index == page ? UIColor.label : UIColor.secondaryLabel.withAlphaComponent(0.35)
                color.resolvedColor(with: traitCollection).setFill()
                UIBezierPath(ovalIn: CGRect(x: CGFloat(index) * 11, y: 0, width: 6, height: 6)).fill()
            }
        }
        configuration?.image = image.withRenderingMode(.alwaysOriginal)
    }
}

/// "This week's target" title over a two-column grid of goal tiles.
private final class FWWeeklyGoalsView: UIView {
    var onSelect: ((String) -> Void)?
    var items: [FWWeeklyProgress.Item] = [] {
        didSet {
            guard items != oldValue else { return }
            rebuild()
        }
    }

    var isEmpty: Bool { items.isEmpty }

    private let title = UILabel()
    private var tiles: [FWGoalTileView] = []
    private static let spacing: CGFloat = 6
    private static let titleTop: CGFloat = 14
    private static let titleHeight: CGFloat = 22
    private static let titleGap: CGFloat = 12

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.text = "This week's target"
        title.font = UIFont.fwRounded(18, .bold)
        title.textColor = .label
        title.accessibilityTraits = .header
        addSubview(title)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        let rows = (items.count + 1) / 2
        guard rows > 0 else { return FWWeeklyOverviewView.mapHeight }
        return Self.titleTop + Self.titleHeight + Self.titleGap
            + CGFloat(rows) * FWGoalTileView.height + CGFloat(rows - 1) * Self.spacing
    }

    private func rebuild() {
        tiles.forEach { $0.removeFromSuperview() }
        tiles = items.map { item in
            let tile = FWGoalTileView(item: item)
            tile.addAction(UIAction { [weak self] _ in self?.onSelect?(item.name) }, for: .touchUpInside)
            addSubview(tile)
            return tile
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        title.frame = CGRect(x: 0, y: Self.titleTop, width: bounds.width, height: Self.titleHeight)
        let columnWidth = (bounds.width - Self.spacing) / 2
        let top = Self.titleTop + Self.titleHeight + Self.titleGap
        for (index, tile) in tiles.enumerated() {
            let row = CGFloat(index / 2)
            let column = CGFloat(index % 2)
            tile.frame = CGRect(
                x: column * (columnWidth + Self.spacing),
                y: top + row * (FWGoalTileView.height + Self.spacing),
                width: columnWidth,
                height: FWGoalTileView.height
            )
        }
    }
}

/// One category: name, when last trained, sets/goal, and a segmented bar.
private final class FWGoalTileView: UIControl {
    static let height: CGFloat = 66

    private let name = UILabel()
    private let ago = UILabel()
    private let count = UILabel()
    private let bar = FWSegmentBarView()
    private let pressTint = UIView()

    init(item: FWWeeklyProgress.Item) {
        super.init(frame: .zero)
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous

        name.text = item.name
        name.font = UIFont.fwRounded(15, .semibold)
        name.textColor = .label
        let agoText = FWWeeklyProgress.lastTrainedText(item)
        ago.text = agoText
        ago.font = UIFont.fwRounded(11, .regular)
        ago.textColor = .secondaryLabel
        let countText = NSMutableAttributedString(string: "\(item.totalSets)", attributes: [.foregroundColor: UIColor.label])
        countText.append(NSAttributedString(string: "/\(item.targetSets)", attributes: [.foregroundColor: UIColor.secondaryLabel]))
        count.attributedText = countText
        count.font = UIFont.fwRounded(12, .bold)
        count.textAlignment = .right
        for label in [name, ago, count] {
            label.isUserInteractionEnabled = false
            addSubview(label)
        }
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        bar.item = item
        bar.isUserInteractionEnabled = false
        addSubview(bar)

        // Tint only the surface on press; scaling a frame-laid-out tile can
        // distort its spacing when the overview lays out during tracking.
        pressTint.backgroundColor = UIColor.label.withAlphaComponent(0.05)
        pressTint.layer.cornerRadius = 16
        pressTint.layer.cornerCurve = .continuous
        pressTint.isUserInteractionEnabled = false
        pressTint.accessibilityElementsHidden = true
        pressTint.alpha = 0
        insertSubview(pressTint, at: 0)

        // "All" is a readable summary, rather than a disabled-looking button.
        isEnabled = !item.isAll
        isAccessibilityElement = true
        accessibilityTraits = item.isAll ? .staticText : .button
        accessibilityLabel = [item.name, "\(item.totalSets) of \(item.targetSets) sets", agoText].compactMap { $0 }.joined(separator: ", ")
        accessibilityHint = item.isAll ? nil : "Shows \(item.name) exercises"
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pressTint.frame = bounds
        let inset: CGFloat = 10
        let countWidth = count.intrinsicContentSize.width
        count.frame = CGRect(x: bounds.width - inset - countWidth, y: 10, width: countWidth, height: 20)
        let nameWidth = min(name.intrinsicContentSize.width, count.frame.minX - inset - 6)
        name.frame = CGRect(x: inset, y: 10, width: nameWidth, height: 20)
        let agoX = name.frame.maxX + 4
        ago.frame = CGRect(x: agoX, y: 11, width: max(0, count.frame.minX - 2 - agoX), height: 18)
        bar.frame = CGRect(x: inset, y: 36, width: bounds.width - 2 * inset, height: 20)
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            UIView.animate(withDuration: isHighlighted ? 0.1 : 0.16, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                self.pressTint.alpha = self.isHighlighted && self.isEnabled ? 1 : 0
            }
        }
    }
}

/// Up to 12 segments (20 for "All"): completed sets solid with a darker
/// leading edge, this session's sets faded, the rest gray.
private final class FWSegmentBarView: UIView {
    var item: FWWeeklyProgress.Item? {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func draw(_ rect: CGRect) {
        guard let item else { return }
        let segments = max(1, min(item.targetSets, item.isAll ? 20 : 12))
        func filled(_ sets: Int) -> Int {
            guard item.targetSets > 0 else { return 0 }
            return min(segments, Int((Double(sets) / Double(item.targetSets) * Double(segments)).rounded(.up)))
        }
        let completed = filled(item.completedSets)
        let total = filled(item.totalSets)
        let color = FWWeeklyProgress.progressColor(item).resolvedColor(with: traitCollection)
        let empty = UIColor.secondaryLabel.withAlphaComponent(0.16).resolvedColor(with: traitCollection)
        let gap: CGFloat = 2
        let width = (bounds.width - gap * CGFloat(segments - 1)) / CGFloat(segments)

        for index in 0..<segments {
            let frame = CGRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: bounds.height)
            let path = segmentPath(frame, first: index == 0, last: index == segments - 1)
            if index < completed {
                color.setFill()
                path.fill()
                let shade: CGFloat = [3: 0.15, 2: 0.25, 1: 0.35][completed - index] ?? 0
                if shade > 0 {
                    UIColor.black.withAlphaComponent(shade).setFill()
                    path.fill()
                }
            } else if index < total {
                color.withAlphaComponent(0.42).setFill()
                path.fill()
            } else {
                empty.setFill()
                path.fill()
            }
        }
    }

    /// Outer ends are rounder (8) than the inner joins (5).
    private func segmentPath(_ rect: CGRect, first: Bool, last: Bool) -> UIBezierPath {
        let outer: CGFloat = 8, inner: CGFloat = 5
        let left = min(first ? outer : inner, rect.width / 2)
        let right = min(last ? outer : inner, rect.width / 2)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + left, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - right, y: rect.minY))
        path.addArc(withCenter: CGPoint(x: rect.maxX - right, y: rect.minY + right), radius: right, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - right))
        path.addArc(withCenter: CGPoint(x: rect.maxX - right, y: rect.maxY - right), radius: right, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + left, y: rect.maxY))
        path.addArc(withCenter: CGPoint(x: rect.minX + left, y: rect.maxY - left), radius: left, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + left))
        path.addArc(withCenter: CGPoint(x: rect.minX + left, y: rect.minY + left), radius: left, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
        path.close()
        return path
    }
}

/// Front and back anatomy with each region filled by its activity level.
/// Ported from the main app's `MuscleDiagramCanvasView` (male anatomy, no reveal animation).
final class FWBodyMapCanvasView: UIView {
    /// Optional contrast treatment for maps presented directly on a sheet.
    var inactiveColor: UIColor? { didSet { setNeedsDisplay() } }
    var regions: [Int: FWWeeklyProgress.Region] = [:]
    /// Weekly targets color regions against their goal; nil uses relative activation.
    var targets: [FWWeeklyTarget]?

    var gender: BodyMapGender = .male { didSet { if gender != oldValue { finishReveal() } } }
    private var bodyBounds: CGRect { CGRect(x: 0, y: 0, width: gender == .female ? 604 : 533, height: 578) }
    private var musclePaths: [Int: [Path]] { gender == .female ? FemaleMuscleMapSVGRegistry.musclePaths : MuscleMapSVGRegistry.musclePaths }
    private var revealLayers: [String: CAShapeLayer] = [:]
    private var revealGeneration = 0
    private var revealBounds = CGRect.zero
    private static let revealDelays: [Int: Double] = [
        1: 0.26, 2: 0.07, 3: 0.19, 4: 0.12, 5: 0.14, 6: 0.22,
        7: 0.24, 8: 0.16, 9: 0.26, 10: 0.28, 11: 0.30, 12: 0.45,
        13: 0.42, 14: 0.38, 15: 0.18, 16: 0.52, 17: 0.39,
    ]

    func setUsage(regions: [Int: FWWeeklyProgress.Region], targets: [FWWeeklyTarget]?, animated: Bool) {
        let previous = self.regions
        let previousTargets = self.targets
        self.regions = regions
        self.targets = targets
        guard animated, window != nil, bounds.width > 0, !UIAccessibility.isReduceMotionEnabled else {
            finishReveal()
            return
        }
        revealGeneration += 1
        let generation = revealGeneration
        revealBounds = bounds
        let transform = currentTransform()
        let body = bodyColor
        let timeScale = 1.04 / 1.26 // SGym's MuscleReveal timing.
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in 1...17 {
            guard let paths = musclePaths[id] else { continue }
            let from = FWWeeklyProgress.level(for: id, regions: previous, targets: previousTargets)
                .map(FWWeeklyProgress.bodyMapColor(level:)) ?? body
            let to = FWWeeklyProgress.level(for: id, regions: regions, targets: targets)
                .map(FWWeeklyProgress.bodyMapColor(level:)) ?? body
            for (index, path) in paths.enumerated() {
                let key = "\(id):\(index)"
                let shape = revealLayers[key] ?? CAShapeLayer()
                let presentation = shape.presentation()
                let initialColor = presentation?.fillColor.map(UIColor.init(cgColor:)) ?? from
                let initialScale = presentation?.value(forKeyPath: "transform.scale") as? CGFloat ?? 1
                let initialOpacity = presentation?.opacity ?? 1
                shape.removeAllAnimations()
                let transformed = path.applying(transform)
                let rect = transformed.boundingRect
                shape.bounds = CGRect(origin: .zero, size: rect.size)
                shape.contentsScale = traitCollection.displayScale
                shape.position = CGPoint(x: rect.midX, y: rect.midY)
                var local = CGAffineTransform(translationX: -rect.minX, y: -rect.minY)
                shape.path = transformed.cgPath.copy(using: &local)
                shape.fillColor = to.resolvedColor(with: traitCollection).cgColor
                if revealLayers[key] == nil { layer.addSublayer(shape); revealLayers[key] = shape }
                let stagger = min(0.21, Double(paths.filter {
                    $0.boundingRect.midY < path.boundingRect.midY - 1
                        && ($0.boundingRect.midX < bodyBounds.midX) == (path.boundingRect.midX < bodyBounds.midX)
                }.count) * 0.03)
                let scale = CAKeyframeAnimation(keyPath: "transform.scale")
                scale.values = [initialScale, 0.6, 1.07, 0.984, 1]
                let opacity = CAKeyframeAnimation(keyPath: "opacity")
                opacity.values = [initialOpacity, 0.6, 0.93, 0.984, 1]
                let color = CAKeyframeAnimation(keyPath: "fillColor")
                color.values = [0.0, 0.3, 0.75, 0.94, 1.0].map { mix in
                    Self.mix(initialColor, to, fraction: mix, traits: traitCollection).cgColor
                }
                for animation in [scale, opacity, color] {
                    animation.keyTimes = [0, 0.28, 0.58, 0.78, 1]
                    animation.duration = 0.56 * timeScale
                }
                let group = CAAnimationGroup()
                group.animations = [scale, opacity, color]
                group.duration = 0.56 * timeScale
                group.beginTime = now + min(0.7, (Self.revealDelays[id] ?? 0) + stagger) * timeScale
                group.fillMode = .backwards
                shape.add(group, forKey: "muscleReveal")
            }
        }
        CATransaction.commit()
        setNeedsDisplay()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.04) { [weak self] in
            guard let self, self.revealGeneration == generation else { return }
            self.finishReveal()
        }
    }

    private static func mix(_ from: UIColor, _ to: UIColor, fraction: Double, traits: UITraitCollection) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var tr: CGFloat = 0, tg: CGFloat = 0, tb: CGFloat = 0, ta: CGFloat = 0
        from.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
        to.resolvedColor(with: traits).getRed(&tr, green: &tg, blue: &tb, alpha: &ta)
        let t = CGFloat(fraction)
        return UIColor(red: r + (tr-r)*t, green: g + (tg-g)*t, blue: b + (tb-b)*t, alpha: a + (ta-a)*t)
    }

    private func finishReveal() {
        revealGeneration += 1
        revealLayers.values.forEach { $0.removeFromSuperlayer() }
        revealLayers.removeAll()
        setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !revealLayers.isEmpty, bounds != revealBounds { finishReveal() }
    }

    private var bodyColor: UIColor {
        inactiveColor?.resolvedColor(with: traitCollection) ?? (traitCollection.userInterfaceStyle == .dark
            ? UIColor(red: 0.34, green: 0.37, blue: 0.43, alpha: 1)
            : UIColor(red: 0.933, green: 0.945, blue: 0.949, alpha: 1))
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        finishReveal()
    }

    private func currentTransform() -> CGAffineTransform {
        let body = bodyBounds
        let scale = min(bounds.width / 600, bounds.height / 600) * 0.86
        let offsetX = (bounds.width - 600 * scale) / 2 + ((600 - body.width) / 2 - body.minX) * scale
        let offsetY = (bounds.height - 600 * scale) / 2 + ((600 - body.height) / 2 - body.minY) * scale
        return CGAffineTransform.identity.translatedBy(x: offsetX, y: offsetY).scaledBy(x: scale, y: scale)
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0, bounds.height > 0 else { return }
        let transform = currentTransform()
        let bodyColor = self.bodyColor

        context.setFillColor(bodyColor.cgColor)
        for head in (gender == .female ? FemaleMuscleMapSVGRegistry.heads : MuscleMapSVGRegistry.heads) {
            context.addPath(head.applying(transform).cgPath)
            context.fillPath()
        }
        guard revealLayers.isEmpty else { return }
        for id in 1...17 {
            guard let paths = musclePaths[id] else { continue }
            let color = FWWeeklyProgress.level(for: id, regions: regions, targets: targets)
                .map(FWWeeklyProgress.bodyMapColor(level:)) ?? bodyColor
            context.setFillColor(color.cgColor)
            for path in paths {
                context.addPath(path.applying(transform).cgPath)
                context.fillPath()
            }
        }
    }
}

extension UIFont {
    static func fwRounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    func fwWithWeight(_ weight: UIFont.Weight) -> UIFont {
        UIFont.systemFont(ofSize: pointSize, weight: weight)
    }
}
