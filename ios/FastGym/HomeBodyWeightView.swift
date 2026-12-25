import UIKit

struct HomeBodyWeightProgress: Decodable {
    struct Entry: Decodable {
        let weightLb: Double
        let recordedAt: Double
    }
    let entries: [Entry]
}

/// Home's body-weight card, in the same language as the highlight and weekly
/// target cards: a glass symbol chip with a compact rounded heading, the
/// latest weigh-in beside a live trend line, one line of insight, and a row
/// of this week's weigh-ins next to a glass "Log today" button. Tapping the
/// card itself opens the full tracker.
final class HomeBodyWeightView: UIControl {
    /// Called by the "Log today" button.
    var onLog: (() -> Void)?
    /// The account the goal is saved under.
    var account: String? { didSet { if account != oldValue { render() } } }
    /// The latest weigh-in, to prefill the log sheet's placeholder.
    var latestWeightLb: Double? { progress?.entries.last?.weightLb }

    private let titleLabel = UILabel()
    private let whenLabel = UILabel()
    private let streakLabel = UILabel()
    private let valueLabel = UILabel()
    private let insightLabel = UILabel()
    private let sparkline = BodyWeightSparkline()
    private let goalBar = UIProgressView(progressViewStyle: .bar)
    private let goalLabel = UILabel()
    private let goalRow = UIStackView()
    private let weekRow = UIStackView()
    private let logButton = UIButton(type: .system)
    private var progress: HomeBodyWeightProgress?
    private var unavailable = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.surface
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
        accessibilityTraits = .button

        // Header: same chip and rounded type as the highlight cards above.
        let chip = Self.makeChip()
        titleLabel.text = AppLanguage.text("Body weight")
        titleLabel.textColor = .label
        whenLabel.textColor = .secondaryLabel
        streakLabel.textColor = Theme.accent
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        for label in [titleLabel, whenLabel, streakLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.setContentHuggingPriority(.required, for: .horizontal)
        }
        whenLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let heading = UIStackView(arrangedSubviews: [chip, titleLabel, whenLabel, UIView(), streakLabel, chevron])
        heading.alignment = .center
        heading.spacing = 6
        heading.setCustomSpacing(8, after: chip)
        heading.setCustomSpacing(8, after: streakLabel)

        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.numberOfLines = 0
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)
        valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        sparkline.translatesAutoresizingMaskIntoConstraints = false
        sparkline.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let figures = UIStackView(arrangedSubviews: [valueLabel, sparkline])
        figures.alignment = .center
        figures.spacing = 16

        insightLabel.textColor = .secondaryLabel
        insightLabel.numberOfLines = 0
        insightLabel.adjustsFontForContentSizeCategory = true

        goalBar.progressTintColor = Theme.accent
        goalBar.trackTintColor = Theme.controlSurface
        goalBar.layer.cornerRadius = 2
        goalBar.clipsToBounds = true
        goalBar.translatesAutoresizingMaskIntoConstraints = false
        goalBar.heightAnchor.constraint(equalToConstant: 4).isActive = true
        goalLabel.textColor = .secondaryLabel
        goalLabel.numberOfLines = 0
        goalLabel.adjustsFontForContentSizeCategory = true
        goalLabel.setContentHuggingPriority(.required, for: .horizontal)
        goalLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        goalRow.addArrangedSubview(goalBar)
        goalRow.addArrangedSubview(goalLabel)
        goalRow.alignment = .center
        goalRow.spacing = 8

        // Same glass capsule as Home's Edit, Leaderboard and View all buttons.
        var log = UIButton.Configuration.glassOrGray()
        log.cornerStyle = .capsule
        log.imagePadding = 4
        log.baseForegroundColor = Theme.accent
        log.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 14)
        log.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
            return attributes
        }
        logButton.configuration = log
        logButton.setContentHuggingPriority(.required, for: .horizontal)
        logButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        logButton.addAction(UIAction { [weak self] _ in self?.onLog?() }, for: .touchUpInside)
        weekRow.spacing = 4
        let footerSpacer = UIView()
        let footer = UIStackView(arrangedSubviews: [weekRow, footerSpacer, logButton])
        footer.alignment = .center

        let content = UIStackView(arrangedSubviews: [heading, figures, insightLabel, goalRow, footer])
        content.axis = .vertical
        content.spacing = 8
        content.setCustomSpacing(10, after: heading)
        content.setCustomSpacing(10, after: goalRow)
        content.setCustomSpacing(10, after: insightLabel)
        pin(content, insets: NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 12))

        let updateLayout: (HomeBodyWeightView) -> Void = { card in
            let traits = card.traitCollection
            let stacked = traits.preferredContentSizeCategory.isAccessibilityCategory
            card.titleLabel.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .rounded(15, .semibold), compatibleWith: traits)
            card.whenLabel.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .rounded(11, .regular), compatibleWith: traits)
            card.streakLabel.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .rounded(12, .bold), compatibleWith: traits)
            card.insightLabel.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .rounded(13, .regular), compatibleWith: traits)
            card.goalLabel.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .rounded(12, .semibold), compatibleWith: traits)
            card.whenLabel.isHidden = stacked || card.whenLabel.text == nil
            footerSpacer.isHidden = stacked
            figures.axis = stacked ? .vertical : .horizontal
            figures.alignment = stacked ? .fill : .center
            card.goalRow.axis = stacked ? .vertical : .horizontal
            card.goalRow.alignment = stacked ? .fill : .center
            footer.axis = stacked ? .vertical : .horizontal
            footer.alignment = stacked ? .leading : .center
            footer.spacing = stacked ? 8 : 0
            card.logButton.setNeedsUpdateConfiguration()
            card.render()
        }
        updateLayout(self)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (card: HomeBodyWeightView, _) in updateLayout(card) }
        NotificationCenter.default.addObserver(self, selector: #selector(render), name: BodyWeightGoal.didChange, object: nil)
        showLoading()
    }

    required init?(coder: NSCoder) { nil }

    /// The glass symbol chip the highlight cards lead with.
    private static func makeChip() -> UIView {
        let chip = UIView()
        let tint = Theme.accent
        let icon = UIImageView(image: UIImage(systemName: "scalemass.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        icon.tintColor = tint
        icon.contentMode = .center
        let glass: UIView
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect()
            effect.tintColor = tint.withAlphaComponent(0.12)
            glass = UIVisualEffectView(effect: effect)
        } else {
            glass = UIView()
            glass.backgroundColor = tint.withAlphaComponent(0.08)
        }
        glass.isUserInteractionEnabled = false
        glass.layer.cornerRadius = 13
        glass.layer.cornerCurve = .circular
        glass.clipsToBounds = true
        chip.pin(glass)
        chip.pin(icon)
        chip.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([chip.widthAnchor.constraint(equalToConstant: 26), chip.heightAnchor.constraint(equalToConstant: 26)])
        return chip
    }

    /// The whole card opens the tracker; only the Log button keeps its own touches.
    /// Without this the inner stack views swallow taps and the card never fires.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        return hit.isDescendant(of: logButton) ? hit : self
    }

    override var isHighlighted: Bool {
        didSet { UIView.animate(withDuration: 0.15) { self.alpha = self.isHighlighted ? 0.7 : 1 } }
    }

    func showLoading() {
        progress = nil
        unavailable = false
        render()
    }

    func showUnavailable() {
        guard progress == nil else { return }
        unavailable = true
        render()
    }

    func update(_ progress: HomeBodyWeightProgress) {
        let firstData = self.progress == nil
        self.progress = Self.demoProgress ?? progress
        unavailable = false
        render()
        // The trend draws itself in the first time real numbers arrive.
        if firstData { sparkline.playDrawIn() }
    }

    func refreshUnit() { render() }

    /// DEBUG `-FastGymBodyWeightDemo`: five weeks of mornings drifting down, for screenshots.
    private static let demoProgress: HomeBodyWeightProgress? = {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-FastGymBodyWeightDemo") else { return nil }
        let now = Date().timeIntervalSince1970 * 1000
        let skipped: Set<Int> = [3, 9, 10, 16, 23, 24, 30]
        let entries = (0..<35).reversed().compactMap { daysAgo -> HomeBodyWeightProgress.Entry? in
            guard !skipped.contains(daysAgo) else { return nil }
            let swing = sin(Double(daysAgo) * 1.7) * 0.6 + cos(Double(daysAgo) * 0.9) * 0.3
            return .init(weightLb: 156.2 - Double(35 - daysAgo) * 0.12 + swing, recordedAt: now - Double(daysAgo) * 86_400_000)
        }
        return HomeBodyWeightProgress(entries: entries)
        #else
        return nil
        #endif
    }()

    @objc private func render() {
        let unit = WeightUnit.current
        let trend = BodyWeightTrend(samples: (progress?.entries ?? []).map {
            (weightLb: $0.weightLb, date: Date(timeIntervalSince1970: $0.recordedAt / 1000))
        })
        let goal = BodyWeightGoal.load(account: account)
        let loaded = progress != nil

        valueLabel.attributedText = valueText(trend.days.last.map { unit.bodyWeight($0.weightLb) } ?? "—")
        whenLabel.text = trend.daysSinceLast.map(BodyWeightCopy.lastWeighIn)
        whenLabel.isHidden = whenLabel.text == nil || traitCollection.preferredContentSizeCategory.isAccessibilityCategory

        if trend.streak >= 2 {
            let text = NSMutableAttributedString(attachment: NSTextAttachment(image: UIImage(systemName: "flame.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))?.withTintColor(Theme.accent, renderingMode: .alwaysOriginal) ?? UIImage()))
            text.append(NSAttributedString(string: " \(trend.streak)"))
            streakLabel.attributedText = text
            streakLabel.accessibilityLabel = BodyWeightCopy.streak(trend.streak)
            streakLabel.isHidden = false
        } else {
            streakLabel.isHidden = true
        }

        sparkline.show(days: Array(trend.days.suffix(30)), showsBaseline: trend.hasBaseline, goalLb: goal?.targetLb)

        if !loaded {
            insightLabel.text = AppLanguage.text(unavailable ? "Open tracker to try again" : "Loading…")
        } else {
            insightLabel.attributedText = insight(trend, goal: goal, unit: unit)
        }

        if let goal, let current = trend.currentLb {
            goalRow.isHidden = false
            goalBar.setProgress(Float(goal.progress(currentLb: current)), animated: window != nil)
            goalBar.progressTintColor = goal.reached(currentLb: current) ? .systemGreen : Theme.accent
            goalLabel.text = BodyWeightCopy.goal(goal, currentLb: current, unit: unit)
        } else {
            goalRow.isHidden = true
        }

        renderWeek(trend.lastWeek)
        logButton.isHidden = !loaded
        logButton.isEnabled = !trend.loggedToday
        logButton.configuration?.title = AppLanguage.text(trend.loggedToday ? "Logged" : "Log today")
        let logTint = trend.loggedToday ? UIColor.secondaryLabel : Theme.accent
        // Glass buttons draw symbols in the label color unless the image carries its own tint.
        logButton.configuration?.image = UIImage(
            systemName: trend.loggedToday ? "checkmark" : "plus",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))?
            .withTintColor(logTint, renderingMode: .alwaysOriginal)
        logButton.configuration?.baseForegroundColor = logTint

        accessibilityLabel = [
            AppLanguage.text("Body weight"), valueLabel.text, whenLabel.text, insightLabel.text,
            goalRow.isHidden ? nil : goalLabel.text, streakLabel.isHidden ? nil : streakLabel.accessibilityLabel,
        ].compactMap { $0 }.joined(separator: ", ")
    }

    /// "150.0 lb" with the number large and the unit small, like the highlight values.
    private func valueText(_ text: String) -> NSAttributedString {
        let traits = traitCollection
        let numberFont = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .roundedDigits(26, .bold), compatibleWith: traits)
        let unitFont = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .rounded(15, .semibold), compatibleWith: traits)
        let result = NSMutableAttributedString(string: text, attributes: [.font: numberFont, .foregroundColor: UIColor.label])
        if let space = text.lastIndex(of: " ") {
            let range = NSRange(space..<text.endIndex, in: text)
            result.addAttributes([.font: unitFont, .foregroundColor: UIColor.secondaryLabel], range: range)
        }
        return result
    }

    /// The insight sentence, with this week's change in green when it moves toward the goal.
    private func insight(_ trend: BodyWeightTrend, goal: BodyWeightGoal?, unit: WeightUnit) -> NSAttributedString {
        let text = BodyWeightCopy.insight(trend, unit: unit)
        let result = NSMutableAttributedString(string: text)
        if let goal, let change = trend.weeklyChangeLb, goal.isToward(changeLb: change),
           (trend.daysSinceLast ?? 0) < 4 {
            let range = (text as NSString).range(of: String(format: AppLanguage.text("%@ this week"), unit.bodyWeightChange(change)))
            if range.location != NSNotFound { result.addAttribute(.foregroundColor, value: UIColor.systemGreen, range: range) }
        }
        return result
    }

    /// Seven weekday dots ending today; filled ones have a weigh-in.
    private func renderWeek(_ logged: [Bool]) {
        weekRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var calendar = Calendar.current
        calendar.locale = AppLanguage.locale
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let font = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .rounded(10, .bold), compatibleWith: traitCollection)
        let diameter = max(22, ceil(font.lineHeight) + 8)
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        weekRow.axis = stacked ? .vertical : .horizontal
        weekRow.alignment = .leading
        let first = UIStackView()
        let second = UIStackView()
        if stacked {
            for row in [first, second] {
                row.spacing = 4
                weekRow.addArrangedSubview(row)
            }
        }
        let today = calendar.startOfDay(for: Date())
        for (index, done) in logged.enumerated() {
            let date = calendar.date(byAdding: .day, value: index - (logged.count - 1), to: today) ?? today
            let isToday = index == logged.count - 1
            let label = UILabel()
            label.text = symbols[calendar.component(.weekday, from: date) - 1]
            label.font = font
            label.textAlignment = .center
            label.textColor = done ? .white : (isToday ? Theme.accent : .tertiaryLabel)
            label.backgroundColor = done ? Theme.accent : Theme.controlSurface
            label.layer.cornerRadius = diameter / 2
            label.layer.masksToBounds = true
            if isToday && !done {
                label.backgroundColor = Theme.accent.withAlphaComponent(0.1)
                label.layer.borderWidth = 1.25
                label.layer.borderColor = Theme.accent.resolvedColor(with: traitCollection).cgColor
            }
            label.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([label.widthAnchor.constraint(equalToConstant: diameter), label.heightAnchor.constraint(equalToConstant: diameter)])
            (stacked ? (index < 4 ? first : second) : weekRow).addArrangedSubview(label)
        }
        weekRow.isAccessibilityElement = false
    }
}

/// A small live chart: an accent line with a soft gradient under it, faint
/// dots for each weigh-in when the line is the 7-day baseline, a dashed goal
/// rule when the goal sits close enough, and a gently pulsing dot on today's
/// end. With fewer than two weigh-ins it draws a faint dashed placeholder
/// curve ending in the one dot there is, so the card never shows a hole.
final class BodyWeightSparkline: UIView {
    private let line = CAShapeLayer()
    private let fill = CAGradientLayer()
    private let fillMask = CAShapeLayer()
    private let dots = CAShapeLayer()
    private let goalRule = CAShapeLayer()
    private let endDot = CAShapeLayer()
    private let halo = CAShapeLayer()
    private var days: [BodyWeightTrend.Day] = []
    private var showsBaseline = false
    private var goalLb: Double?
    private var pendingDrawIn = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        line.fillColor = nil
        line.lineWidth = 2.5
        line.lineCap = .round
        line.lineJoin = .round
        goalRule.fillColor = nil
        goalRule.lineWidth = 1
        goalRule.lineDashPattern = [3, 3]
        fill.mask = fillMask
        fill.startPoint = CGPoint(x: 0.5, y: 0)
        fill.endPoint = CGPoint(x: 0.5, y: 1)
        [fill, goalRule, dots, line, halo, endDot].forEach(layer.addSublayer)
    }

    required init?(coder: NSCoder) { nil }

    func show(days: [BodyWeightTrend.Day], showsBaseline: Bool, goalLb: Double?) {
        self.days = days
        self.showsBaseline = showsBaseline
        self.goalLb = goalLb
        setNeedsLayout()
    }

    /// Draws the line in from the left and lets the end dot land, then pulse.
    func playDrawIn() {
        pendingDrawIn = true
        setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Core Animation drops repeating animations when a view leaves the window.
        if window != nil { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let accent = Theme.accent.resolvedColor(with: traitCollection)
        let faint = UIColor.tertiaryLabel.resolvedColor(with: traitCollection)
        endDot.fillColor = accent.cgColor
        halo.fillColor = accent.withAlphaComponent(0.25).cgColor
        dots.fillColor = accent.withAlphaComponent(0.35).cgColor
        goalRule.strokeColor = faint.cgColor
        fill.frame = bounds
        fillMask.frame = bounds
        fill.colors = [accent.withAlphaComponent(0.22).cgColor, accent.withAlphaComponent(0).cgColor]
        guard bounds.width > 8 else { return }
        let area = bounds.insetBy(dx: 5, dy: 6)

        guard days.count > 1, let first = days.first, let last = days.last else {
            drawPlaceholder(in: area, accent: accent, faint: faint, hasWeighIn: !days.isEmpty)
            return
        }

        line.strokeColor = accent.cgColor
        line.lineDashPattern = nil
        line.lineWidth = 2.5
        let values = days.flatMap { [$0.weightLb, $0.baselineLb] }
        var low = values.min() ?? 0, high = values.max() ?? 1
        // The goal joins the scale only when it wouldn't flatten the trend.
        let reach = max(high - low, 2) * 1.5
        let goal = goalLb.flatMap { $0 >= low - reach && $0 <= high + reach ? $0 : nil }
        if let goal { low = min(low, goal); high = max(high, goal) }
        let span = max(high - low, 0.5)
        let duration = max(last.date.timeIntervalSince(first.date), 1)
        func point(_ date: Date, _ value: Double) -> CGPoint {
            CGPoint(x: area.minX + area.width * date.timeIntervalSince(first.date) / duration,
                    y: area.maxY - area.height * (value - low) / span)
        }

        let points = days.map { point($0.date, showsBaseline ? $0.baselineLb : $0.weightLb) }
        let trendPath = Self.smoothPath(through: points)
        let dotPath = UIBezierPath()
        if showsBaseline {
            for day in days {
                dotPath.append(UIBezierPath(arcCenter: point(day.date, day.weightLb), radius: 1.6, startAngle: 0, endAngle: .pi * 2, clockwise: true))
            }
        }
        line.path = trendPath.cgPath
        line.opacity = showsBaseline ? 1 : 0.8
        dots.path = dotPath.cgPath

        let area2 = UIBezierPath(cgPath: trendPath.cgPath)
        if let start = points.first, let end = points.last {
            area2.addLine(to: CGPoint(x: end.x, y: bounds.maxY))
            area2.addLine(to: CGPoint(x: start.x, y: bounds.maxY))
            area2.close()
        }
        fillMask.path = area2.cgPath
        fill.isHidden = false

        placeEnd(at: points.last ?? .zero)
        if let goal {
            let rule = UIBezierPath()
            let y = point(first.date, goal).y
            rule.move(to: CGPoint(x: bounds.minX, y: y))
            rule.addLine(to: CGPoint(x: bounds.maxX, y: y))
            goalRule.path = rule.cgPath
        } else {
            goalRule.path = nil
        }
        runAnimations()
    }

    /// A faint dashed wave standing in for a trend that hasn't started yet.
    private func drawPlaceholder(in area: CGRect, accent: UIColor, faint: UIColor, hasWeighIn: Bool) {
        let points = (0...6).map { index -> CGPoint in
            let t = CGFloat(index) / 6
            return CGPoint(x: area.minX + area.width * t, y: area.midY + sin(t * .pi * 1.6 + 0.4) * area.height * 0.28)
        }
        line.path = Self.smoothPath(through: points).cgPath
        line.strokeColor = faint.cgColor
        line.lineDashPattern = [2, 5]
        line.lineWidth = 2
        line.opacity = 1
        fill.isHidden = true
        dots.path = nil
        goalRule.path = nil
        endDot.isHidden = !hasWeighIn
        halo.isHidden = !hasWeighIn
        if hasWeighIn { placeEnd(at: points.last ?? .zero) }
        runAnimations()
    }

    private func placeEnd(at point: CGPoint) {
        endDot.isHidden = false
        halo.isHidden = false
        endDot.bounds = CGRect(x: 0, y: 0, width: 7, height: 7)
        endDot.path = UIBezierPath(ovalIn: endDot.bounds).cgPath
        endDot.position = point
        halo.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        halo.path = UIBezierPath(ovalIn: halo.bounds).cgPath
        halo.position = point
    }

    private func runAnimations() {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        if pendingDrawIn, window != nil, bounds.width > 8 {
            pendingDrawIn = false
            if !reduceMotion {
                let draw = CABasicAnimation(keyPath: "strokeEnd")
                draw.fromValue = 0
                draw.toValue = 1
                draw.duration = 0.8
                draw.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1)
                line.add(draw, forKey: "draw")
                for shape in [fill, dots] as [CALayer] {
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = 0
                    fade.toValue = shape.opacity
                    fade.duration = 0.5
                    fade.beginTime = CACurrentMediaTime() + 0.35
                    fade.fillMode = .backwards
                    shape.add(fade, forKey: "fade")
                }
                let land = CASpringAnimation(keyPath: "transform.scale")
                land.fromValue = 0
                land.toValue = 1
                land.damping = 12
                land.initialVelocity = 4
                land.beginTime = CACurrentMediaTime() + 0.7
                land.duration = land.settlingDuration
                land.fillMode = .backwards
                endDot.add(land, forKey: "land")
            }
        }
        // A slow breathing halo marks the end as "now".
        guard !reduceMotion, !halo.isHidden, window != nil, halo.animation(forKey: "pulse") == nil else {
            if reduceMotion { halo.removeAllAnimations(); halo.opacity = 0 }
            return
        }
        halo.opacity = 1
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.45
        scale.toValue = 1.25
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.9
        fade.toValue = 0
        let pulse = CAAnimationGroup()
        pulse.animations = [scale, fade]
        pulse.duration = 1.8
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pulse.beginTime = CACurrentMediaTime() + 0.9
        pulse.fillMode = .backwards
        halo.add(pulse, forKey: "pulse")
    }

    /// A Catmull-Rom curve through the points, clamped so it never overshoots
    /// vertically past its neighbours (no fake peaks between weigh-ins).
    private static func smoothPath(through points: [CGPoint]) -> UIBezierPath {
        let path = UIBezierPath()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            points.dropFirst().forEach(path.addLine)
            return path
        }
        for index in 0..<(points.count - 1) {
            let p0 = points[max(index - 1, 0)], p1 = points[index]
            let p2 = points[index + 1], p3 = points[min(index + 2, points.count - 1)]
            let low = min(p1.y, p2.y), high = max(p1.y, p2.y)
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: min(max(p1.y + (p2.y - p0.y) / 6, low), high))
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: min(max(p2.y - (p3.y - p1.y) / 6, low), high))
            path.addCurve(to: p2, controlPoint1: c1, controlPoint2: c2)
        }
        return path
    }
}
