import UIKit

/// Colors for the three lifts: the activity color, then two neighbouring hues,
/// so the ring and lift icons match whatever theme color is picked.
enum ThousandClubStyle {
    static func liftColor(_ index: Int) -> UIColor {
        let shift: CGFloat = [0, 0.07, 0.14][min(max(index, 0), 2)]
        return UIColor { traits in
            let base = Theme.accent.resolvedColor(with: traits)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard base.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return base }
            let hue = (h + shift).truncatingRemainder(dividingBy: 1)
            return UIColor(hue: hue, saturation: s * (1 - shift), brightness: min(1, b + shift * 0.6), alpha: a)
        }
    }

    static func fallbackSymbol(for lift: String) -> String {
        switch lift {
        case "squat": "figure.strengthtraining.functional"
        case "bench": "figure.strengthtraining.traditional"
        default: "figure.cross.training"
        }
    }
}

/// 1000 club hero: a ring split by lift, the total, and each lift with its icon.
final class ThousandClubCell: UITableViewCell {
    /// Exercise icon name and type for a lift, looked up in the catalog.
    struct IconInfo { var icon: String?; var exerciseType: String? }

    var onEstimatedChange: ((Bool) -> Void)?

    private let ring = ThousandClubRingView()
    private let totalLabel = UILabel()
    private let goalLabel = UILabel()
    private let centerStack = UIStackView()
    private let progressLabel = UILabel()
    private let estimatedLabel = UILabel()
    private let estimatedSwitch = UISwitch()
    private let liftsStack = UIStackView()
    private var liftRows: [LiftRow] = []

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .secondarySystemGroupedBackground

        totalLabel.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .rounded(36, .bold), maximumPointSize: 44)
        totalLabel.adjustsFontForContentSizeCategory = true
        totalLabel.adjustsFontSizeToFitWidth = true
        totalLabel.minimumScaleFactor = 0.6
        totalLabel.textAlignment = .center
        goalLabel.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .rounded(13, .semibold), maximumPointSize: 17)
        goalLabel.adjustsFontForContentSizeCategory = true
        goalLabel.textColor = .secondaryLabel
        goalLabel.textAlignment = .center
        let center = centerStack
        center.addArrangedSubview(totalLabel)
        center.addArrangedSubview(goalLabel)
        center.axis = .vertical
        center.spacing = 0
        center.isAccessibilityElement = true
        center.accessibilityTraits = .header
        center.translatesAutoresizingMaskIntoConstraints = false
        ring.addSubview(center)
        ring.translatesAutoresizingMaskIntoConstraints = false
        ring.isAccessibilityElement = false

        progressLabel.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        progressLabel.adjustsFontForContentSizeCategory = true
        progressLabel.numberOfLines = 0
        progressLabel.textAlignment = .center

        estimatedLabel.text = "Estimated"
        estimatedLabel.font = .preferredFont(forTextStyle: .body)
        estimatedLabel.adjustsFontForContentSizeCategory = true
        estimatedSwitch.addAction(UIAction { [weak self] action in
            self?.onEstimatedChange?((action.sender as? UISwitch)?.isOn ?? false)
        }, for: .valueChanged)

        let toggleRow = UIStackView(arrangedSubviews: [estimatedLabel, UIView(), estimatedSwitch])
        toggleRow.alignment = .center
        toggleRow.spacing = 8

        liftsStack.axis = .vertical
        liftsStack.spacing = 14

        let divider = UIView()
        divider.backgroundColor = .separator
        divider.hairlineHeight().isActive = true

        let ringHolder = UIView()
        ringHolder.addSubview(ring)
        let stack = UIStackView(arrangedSubviews: [ringHolder, progressLabel, liftsStack, divider, toggleRow])
        stack.axis = .vertical
        stack.spacing = 16
        stack.setCustomSpacing(8, after: ringHolder)
        stack.setCustomSpacing(22, after: progressLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.layoutMarginsGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: contentView.layoutMarginsGuide.bottomAnchor, constant: -2),
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),

            ring.topAnchor.constraint(equalTo: ringHolder.topAnchor),
            ring.bottomAnchor.constraint(equalTo: ringHolder.bottomAnchor),
            ring.centerXAnchor.constraint(equalTo: ringHolder.centerXAnchor),
            ring.widthAnchor.constraint(equalToConstant: 208),
            ring.heightAnchor.constraint(equalTo: ring.widthAnchor),

            center.centerXAnchor.constraint(equalTo: ring.centerXAnchor),
            center.centerYAnchor.constraint(equalTo: ring.centerYAnchor),
            center.widthAnchor.constraint(lessThanOrEqualTo: ring.widthAnchor, constant: -2 * ring.lineWidth - 16),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(
        summary: ThousandClubSummary?,
        estimated: Bool,
        loading: Bool,
        icons: [String: IconInfo] = [:],
        animated: Bool = true
    ) {
        estimatedSwitch.isOn = estimated
        estimatedSwitch.isEnabled = summary != nil
        let unit = WeightUnit.current.rawValue
        let goal = summary?.goalInCurrentUnit ?? WeightUnit.current.display(pounds: 1000)
        goalLabel.text = "of \(Format.load(goal)) \(unit)"

        guard let summary else {
            totalLabel.text = loading ? "…" : "—"
            progressLabel.textColor = .secondaryLabel
            progressLabel.text = loading
                ? "Loading your squat, bench, and deadlift…"
                : "Log squat, bench press, and deadlift to track your total."
            ring.setSegments([], animated: false)
            liftsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            liftRows = []
            centerStack.accessibilityLabel = progressLabel.text
            return
        }

        let total = summary.total(estimated: estimated)
        totalLabel.text = total.map { WeightUnit.value($0) } ?? "—"

        progressLabel.textColor = .label
        if let total {
            let displayedTotal = WeightUnit.current.display(pounds: total)
            let remaining = max(0, goal - displayedTotal)
            if remaining <= 0.05 {
                progressLabel.textColor = Theme.accent
                progressLabel.text = estimated
                    ? "Estimated total clears the \(Format.load(goal)) \(unit) club"
                    : "You’re in the \(Format.load(goal)) \(unit) club"
            } else {
                let fraction = min(1, total / summary.validGoalLb)
                let percent = Int((fraction * 100).rounded(.down))
                progressLabel.text = "\(Format.load(remaining)) \(unit) to go · \(percent)%"
            }
        } else {
            progressLabel.textColor = .secondaryLabel
            progressLabel.text = estimated
                ? "Need logged sets for each lift to estimate a total."
                : "Need recorded sets for squat, bench, and deadlift."
        }
        centerStack.accessibilityLabel = [
            total.map { "Total \(WeightUnit.text($0)) of \(Format.load(goal)) \(unit)" } ?? "No total yet",
            progressLabel.text,
        ].compactMap { $0 }.joined(separator: ". ")

        // Segments are shares of the goal; past the goal the ring fills by share of the total.
        let values = summary.lifts.map { summary.value(for: $0, estimated: estimated) ?? 0 }
        let scale = max(summary.validGoalLb, values.reduce(0, +))
        ring.setSegments(
            values.enumerated().map { (CGFloat($0.element / scale), ThousandClubStyle.liftColor($0.offset)) },
            animated: animated && !UIAccessibility.isReduceMotionEnabled
        )

        if liftRows.count != summary.lifts.count {
            liftsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            liftRows = summary.lifts.map { _ in LiftRow() }
            liftRows.forEach(liftsStack.addArrangedSubview)
        }
        for (index, pair) in zip(summary.lifts, liftRows).enumerated() {
            let (lift, row) = pair
            let value = summary.value(for: lift, estimated: estimated)
            row.configure(
                lift: lift,
                value: value.map { WeightUnit.value($0) } ?? "—",
                unit: value == nil ? "" : unit,
                detail: Self.detail(for: lift, value: value, estimated: estimated),
                color: ThousandClubStyle.liftColor(index),
                icon: icons[lift.lift]
            )
        }
    }

    /// Clears the arcs without animating, so the next configure fills them in.
    func emptyRing() {
        ring.setSegments(ring.segmentColors.map { (0, $0) }, animated: false)
    }

    private static func detail(for lift: ThousandClubSummary.Lift, value: Double?, estimated: Bool) -> (prefix: String, summary: SetSummary?) {
        let exercise = lift.exerciseName
        if estimated, let weight = ThousandClub.validAmount(lift.volumeWeightLb),
           let reps = ThousandClub.validAmount(lift.volumeReps) {
            let prefix = [exercise, AppLanguage.text("Based on")].compactMap { $0 }.joined(separator: " · ")
            return (prefix, SetSummary([.init(reps: reps > 1 ? reps : nil, weightLb: weight)]))
        }
        if !estimated, let reps = ThousandClub.validAmount(lift.recordedReps), let value {
            let prefix = [exercise, AppLanguage.text(reps <= 1 ? "Recorded single" : "Heaviest set")].compactMap { $0 }.joined(separator: " · ")
            return (prefix, reps > 1 ? SetSummary([.init(reps: reps, weightLb: value)]) : nil)
        }
        return (exercise ?? AppLanguage.text("Not logged yet"), nil)
    }
}

/// Track plus one arc per lift, laid end to end from 12 o'clock.
final class ThousandClubRingView: UIView {
    let lineWidth: CGFloat = 20
    private let track = CAShapeLayer()
    private var arcs: [CAShapeLayer] = []
    private var colors: [UIColor] = []
    var segmentColors: [UIColor] { colors }

    override init(frame: CGRect) {
        super.init(frame: frame)
        for layer in [track] {
            layer.fillColor = nil
            layer.lineWidth = lineWidth
            self.layer.addSublayer(layer)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: ThousandClubRingView, _) in
            view.applyColors()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = min(bounds.width, bounds.height) / 2 - lineWidth / 2
        let path = UIBezierPath(
            arcCenter: CGPoint(x: bounds.midX, y: bounds.midY),
            radius: max(1, radius),
            startAngle: -.pi / 2,
            endAngle: 1.5 * .pi,
            clockwise: true
        ).cgPath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = bounds
        track.path = path
        for arc in arcs {
            arc.frame = bounds
            arc.path = path
        }
        CATransaction.commit()
    }

    /// Fractions of the full circle, in drawing order.
    func setSegments(_ segments: [(fraction: CGFloat, color: UIColor)], animated: Bool) {
        while arcs.count < segments.count {
            let arc = CAShapeLayer()
            arc.fillColor = nil
            arc.lineWidth = lineWidth
            arc.lineCap = .butt
            arc.strokeStart = 0
            arc.strokeEnd = 0
            arc.frame = bounds
            arc.path = track.path
            layer.addSublayer(arc)
            arcs.append(arc)
        }
        colors = segments.map(\.color)
        applyColors()

        // A hairline gap between arcs keeps neighbouring shades apart.
        let gap: CGFloat = segments.filter { $0.fraction > 0 }.count > 1 ? 0.006 : 0
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.7)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1))
        var start: CGFloat = 0
        for (index, arc) in arcs.enumerated() {
            let value = index < segments.count ? segments[index].fraction : 0
            let fraction = value.isFinite ? min(max(0, value), 1) : 0
            let end = min(1, start + fraction)
            arc.strokeStart = min(end, start + (start > 0 ? gap / 2 : 0))
            arc.strokeEnd = max(arc.strokeStart, end - (end < 1 && fraction > 0 ? gap / 2 : 0))
            start = end
        }
        CATransaction.commit()
    }

    private func applyColors() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.strokeColor = UIColor.tertiarySystemFill.resolvedColor(with: traitCollection).cgColor
        for (index, arc) in arcs.enumerated() where index < colors.count {
            arc.strokeColor = colors[index].resolvedColor(with: traitCollection).cgColor
        }
        CATransaction.commit()
    }
}

private final class LiftRow: UIView {
    private let badge = UIView()
    private let icon = UIImageView()
    private let title = UILabel()
    private let value = UILabel()
    private let unit = UILabel()
    private let detail = UILabel()
    private var iconKey: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        badge.layer.cornerRadius = 12
        badge.layer.cornerCurve = .continuous
        badge.translatesAutoresizingMaskIntoConstraints = false
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        icon.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(icon)

        title.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
        title.adjustsFontForContentSizeCategory = true
        detail.font = .preferredFont(forTextStyle: .caption1)
        detail.textColor = .secondaryLabel
        detail.adjustsFontForContentSizeCategory = true
        detail.numberOfLines = 2
        value.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .rounded(20, .bold), maximumPointSize: 28)
        value.adjustsFontForContentSizeCategory = true
        unit.font = .preferredFont(forTextStyle: .caption1).withWeight(.semibold)
        unit.textColor = .secondaryLabel
        unit.adjustsFontForContentSizeCategory = true
        for label in [value, unit] {
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            label.setContentHuggingPriority(.required, for: .horizontal)
        }

        let text = UIStackView(arrangedSubviews: [title, detail])
        text.axis = .vertical
        text.spacing = 1
        let amount = UIStackView(arrangedSubviews: [value, unit])
        amount.spacing = 3
        amount.alignment = .firstBaseline
        let row = UIStackView(arrangedSubviews: [badge, text, amount])
        row.spacing = 12
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            badge.widthAnchor.constraint(equalToConstant: 44),
            badge.heightAnchor.constraint(equalToConstant: 44),
            icon.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 28),
            icon.heightAnchor.constraint(equalToConstant: 28),
        ])
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { nil }

    func configure(
        lift: ThousandClubSummary.Lift,
        value: String,
        unit: String,
        detail: (prefix: String, summary: SetSummary?),
        color: UIColor,
        icon info: ThousandClubCell.IconInfo?
    ) {
        title.text = lift.title
        self.value.text = value
        self.unit.text = unit
        let font = UIFont.preferredFont(forTextStyle: .caption1)
        let prefix = detail.summary == nil ? detail.prefix : detail.prefix + " "
        let text = NSMutableAttributedString(string: prefix, attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel])
        if let summary = detail.summary { text.append(summary.attributedText(font: font.withWeight(.medium))) }
        self.detail.attributedText = text
        badge.backgroundColor = color.withAlphaComponent(0.16)
        icon.tintColor = color
        accessibilityLabel = ["\(lift.title), \(value) \(unit)", detail.prefix, detail.summary?.accessibilityLabel]
            .compactMap { $0 }.joined(separator: ", ")

        guard let name = lift.exerciseName else {
            iconKey = nil
            icon.image = UIImage(systemName: ThousandClubStyle.fallbackSymbol(for: lift.lift))
            return
        }
        let key = "\(name)|\(info?.icon ?? "")"
        guard key != iconKey else { return }
        iconKey = key
        let source = ExerciseIcon.source(icon: info?.icon, title: name, exerciseType: info?.exerciseType)
        icon.image = ExerciseIcon.placeholder(for: source)
        if case .remote(let url) = source {
            ExerciseIcon.load(url) { [weak self] image in
                DispatchQueue.main.async {
                    guard let self, let image, self.iconKey == key else { return }
                    self.icon.image = image
                }
            }
        }
    }
}
