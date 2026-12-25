import UIKit

/// SGym's `HomeHighlightsStrip`: the workout streak, lifts in the month the
/// calendar shows, and this week's lifts against a five-workout goal. Each
/// metric sits on its own card, matching the calendar and body map below.
final class HomeHighlightsStripView: UIView {
    private static let weeklyGoal = 5

    private let streak = HighlightMetricView(symbol: "flame.fill", tint: UIColor(red: 1, green: 0.35, blue: 0.12, alpha: 1))
    private let month = HighlightMetricView(symbol: "figure.strengthtraining.traditional", tint: .systemBlue)
    private let weekly = HighlightMetricView(symbol: "flag.pattern.checkered", tint: UIColor(red: 0.22, green: 0.74, blue: 0.38, alpha: 1), showsProgress: true)

    private var summary: CalendarSummary?
    private var monthAnchor = Date()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let row = UIStackView(arrangedSubviews: [streak, month, weekly])
        row.distribution = .fillEqually
        row.spacing = HomeSpacing.itemGap
        pin(row)
        let updateLayout: (UIContentSizeCategory) -> Void = { category in
            let stacked = category.isAccessibilityCategory || category == .extraExtraExtraLarge
            row.axis = stacked ? .vertical : .horizontal
            row.distribution = stacked ? .fill : .fillEqually
        }
        updateLayout(traitCollection.preferredContentSizeCategory)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (strip: HomeHighlightsStripView, _) in
            updateLayout(strip.traitCollection.preferredContentSizeCategory)
        }
        weekly.setLabel(AppLanguage.text("Weekly"), animated: false)
        streak.setLabel(AppLanguage.text("Streak"), animated: false)
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Animated changes slide the month label and roll the numbers.
    func update(summary: CalendarSummary?, month anchor: Date, animated: Bool) {
        let calendar = Calendar.current
        let monthChanged = !calendar.isDate(anchor, equalTo: monthAnchor, toGranularity: .month)
        self.summary = summary ?? self.summary
        monthAnchor = anchor
        isHidden = self.summary == nil
        guard let summary = self.summary else { return }

        let animate = animated && window != nil && !UIAccessibility.isReduceMotionEnabled
        let days = summary.sessions.compactMap { day in Self.dayKey.date(from: day.date).map { ($0, day.count) } }
        let monthCount = days.filter { calendar.isDate($0.0, equalTo: anchor, toGranularity: .month) }.reduce(0) { $0 + $1.1 }
        let weekStart = calendar.fastStartOfWeek(containing: Date())
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
        let weekCount = days.filter { $0.0 >= weekStart && $0.0 < weekEnd }.reduce(0) { $0 + $1.1 }

        streak.setValue(summary.streak, unit: " " + AppLanguage.countUnit(summary.streak, english: ("day", "days"), ukrainian: ("день", "дні", "днів")), animated: animate)
        // "This month" for the current month, the month's name when browsing back.
        let isCurrentMonth = calendar.isDate(anchor, equalTo: Date(), toGranularity: .month)
        month.setLabel(isCurrentMonth ? AppLanguage.text("This month") : anchor.formatted(.dateTime.month(.wide).locale(AppLanguage.locale)), animated: animate && monthChanged)
        month.setValue(monthCount, unit: " " + AppLanguage.countUnit(monthCount, english: ("lift", "lifts"), ukrainian: ("тренування", "тренування", "тренувань")), animated: animate)
        weekly.setValue(weekCount, unit: "/\(Self.weeklyGoal)", animated: animate)
        weekly.setProgress(CGFloat(weekCount) / CGFloat(Self.weeklyGoal), animated: animate)
    }

    private static let dayKey: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

/// One metric card: a tinted symbol chip with its label beside it, and a big
/// number with a small unit underneath. The weekly card rings its chip with progress.
private final class HighlightMetricView: UIView {
    private let chip = UIView()
    private let ring = CAShapeLayer()
    private let track = CAShapeLayer()
    private let tint: UIColor
    private let showsProgress: Bool
    private let labelClip = UIView()
    private var label = HighlightMetricView.makeLabel()
    private let value = UILabel()
    private var number: Int?

    init(symbol: String, tint: UIColor, showsProgress: Bool = false) {
        self.tint = tint
        self.showsProgress = showsProgress
        super.init(frame: .zero)
        backgroundColor = Theme.surface
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous

        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        icon.tintColor = tint
        icon.contentMode = .center
        // A tinted Liquid Glass circle behind the symbol (a soft tint before iOS 26).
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
        glass.layer.cornerRadius = showsProgress ? 10.5 : 13
        glass.layer.cornerCurve = .circular
        glass.clipsToBounds = true
        // The weekly ring wraps around a smaller glass circle.
        chip.pin(glass, insets: showsProgress
            ? NSDirectionalEdgeInsets(top: 2.5, leading: 2.5, bottom: 2.5, trailing: 2.5) : .zero)
        chip.pin(icon)
        chip.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            chip.widthAnchor.constraint(equalToConstant: 26),
            chip.heightAnchor.constraint(equalToConstant: 26),
        ])
        if showsProgress {
            for shape in [track, ring] {
                shape.fillColor = nil
                shape.lineWidth = 2.5
                shape.lineCap = .round
                chip.layer.addSublayer(shape)
            }
            ring.strokeColor = tint.cgColor
            ring.strokeEnd = 0
        }

        // The month label swaps inside a clip, like SGym's `.clipped()` ZStack.
        labelClip.clipsToBounds = true
        labelClip.pin(label)

        value.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .rounded(20, .bold))
        value.adjustsFontForContentSizeCategory = true
        // Clips the value's roll so it doesn't spill past the card.
        let valueClip = UIView()
        valueClip.clipsToBounds = true
        valueClip.pin(value)

        let header = UIStackView(arrangedSubviews: [chip, labelClip])
        header.alignment = .center
        header.spacing = 6
        let content = UIStackView(arrangedSubviews: [header, valueClip])
        content.axis = .vertical
        content.alignment = .leading
        content.spacing = 6
        pin(content, insets: NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 10, trailing: 8))
        valueClip.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor).isActive = true
        header.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor).isActive = true
        isAccessibilityElement = true
        updateLines()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: HighlightMetricView, _: UITraitCollection) in
            view.updateLines()
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: HighlightMetricView, _: UITraitCollection) in
            view.track.strokeColor = view.tint.withAlphaComponent(0.18).resolvedColor(with: view.traitCollection).cgColor
        }
        track.strokeColor = tint.withAlphaComponent(0.18).cgColor
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// One line that shrinks to fit a narrow card; large text wraps instead.
    private func updateLines() {
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        for text in [value, label] {
            text.numberOfLines = largeText ? 0 : 1
            text.adjustsFontSizeToFitWidth = !largeText
            text.minimumScaleFactor = 0.7
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard showsProgress else { return }
        // The chip sits in a stack that may not have placed it yet (Home drawn from the cache).
        chip.superview?.layoutIfNeeded()
        let inset: CGFloat = 1.25
        let rect = chip.bounds.insetBy(dx: inset, dy: inset)
        let path = UIBezierPath(arcCenter: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2,
                                startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true).cgPath
        for shape in [track, ring] {
            shape.frame = chip.bounds
            shape.path = path
        }
    }

    func setProgress(_ progress: CGFloat, animated: Bool) {
        let end = min(max(progress, 0), 1)
        guard ring.strokeEnd != end else { return }
        if animated {
            let animation = CABasicAnimation(keyPath: "strokeEnd")
            animation.fromValue = ring.presentation()?.strokeEnd ?? ring.strokeEnd
            animation.duration = 0.45
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ring.add(animation, forKey: "progress")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeEnd = end
        CATransaction.commit()
    }

    func setLabel(_ text: String, animated: Bool) {
        guard label.text != text else { return }
        defer { updateAccessibility() }
        guard animated, label.text != nil else {
            label.attributedText = Self.labelText(text)
            label.accessibilityLabel = text
            return
        }
        // New month rises from below while the old one leaves through the top.
        let old = label
        let new = Self.makeLabel()
        new.attributedText = Self.labelText(text)
        new.accessibilityLabel = text
        labelClip.pin(new)
        labelClip.layoutIfNeeded()
        let distance = labelClip.bounds.height
        new.transform = CGAffineTransform(translationX: 0, y: distance)
        new.alpha = 0
        label = new
        updateLines()
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            new.transform = .identity
            new.alpha = 1
            old.transform = CGAffineTransform(translationX: 0, y: -distance)
            old.alpha = 0
        } completion: { _ in
            old.removeFromSuperview()
        }
    }

    func setValue(_ newNumber: Int, unit: String, animated: Bool) {
        let text = "\(newNumber)\(unit)"
        guard value.text != text else { return }
        if animated, let number {
            // UIKit's take on SwiftUI's `.numericText()` roll.
            let transition = CATransition()
            transition.type = .push
            transition.subtype = newNumber >= number ? .fromTop : .fromBottom
            transition.duration = 0.22
            transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
            value.layer.add(transition, forKey: "value")
        }
        number = newNumber
        value.text = text
        updateAccessibility()
    }

    private func updateAccessibility() {
        accessibilityLabel = [label.accessibilityLabel, value.text].compactMap { $0 }.joined(separator: ", ")
    }

    private static func makeLabel() -> UILabel {
        let label = UILabel()
        label.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .rounded(13, .semibold))
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textColor = .secondaryLabel
        return label
    }

    private static func labelText(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.kern: -0.1])
    }
}
