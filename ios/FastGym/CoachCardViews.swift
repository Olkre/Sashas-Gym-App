import UIKit

// UIKit versions of SGym's inline Coach cards. Actions that change the live
// workout (add exercise, add plan) only run from an explicit tap.

struct CoachCardActions {
    var openSession: (String) -> Void
    /// The catalog exercise id for a card row, when it can be added to the live workout.
    var addableExercise: (_ name: String, _ id: String?) -> String?
    var addExercise: (_ exerciseId: String) -> Bool
    var hasActiveWorkout: () -> Bool
    var importPlan: (WorkoutPlan) async throws -> [String]
    var openWorkout: () -> Void
    /// Plan-card edits saved with the chat; `sync` also updates the saved plan.
    /// True once the exercise library has loaded, so an unmatched name is a real miss.
    var hasCatalog: () -> Bool = { false }
    var planState: (_ key: String) -> CoachPlanState? = { _ in nil }
    var savePlanState: (_ block: CoachPlanBlock, _ state: CoachPlanState, _ sync: Bool) -> Void = { _, _, _ in }
    /// The library exercise a plan row refers to, by picked id or by name.
    var resolveExercise: (_ name: String, _ id: String?) -> CatalogExercise? = { _, _ in nil }
    var alternatives: (_ current: CatalogExercise, _ sets: [CoachPlanBlock.Exercise.Set], _ used: Set<String>) -> [CatalogExercise] = { _, _, _ in [] }
    var exerciseHistory: (_ exerciseId: String) async -> [HistorySession] = { _ in [] }
    var pickExercise: (_ title: String, _ suggested: [CatalogExercise], _ onPick: @escaping (CatalogExercise) -> Void) -> Void = { _, _, _ in }
    /// Puts a draft in the composer for the person to finish.
    var draftMessage: (String) -> Void = { _ in }
    /// Opens a library exercise's page.
    var openExercise: (CatalogExercise) -> Void = { _ in }
    /// Sends a message to Coach now, unless a reply is still being written.
    var sendMessage: (String) -> Void = { _ in }
    /// Store & navigation hooks for inline `app-setting` cards.
    var appSettings: CoachAppSettingActions? = nil
}

@MainActor enum CoachCardViews {
    static func view(for card: CoachCard, actions: CoachCardActions) -> UIView {
        switch card {
        case .sessionOverview(let block): CoachSessionCardView(session: block, actions: actions)
        case .workoutPlan(let block): CoachSessionCardView(plan: block, actions: actions)
        case .exerciseList(let block) where block.isSuggestions: CoachExerciseSuggestionsView(block: block, actions: actions)
        case .exerciseList(let block): CoachExerciseListView(block: block, actions: actions)
        case .progressChart(let block): CoachProgressCardView(block: block)
        case .usageGraph(let block): CoachUsageCardView(block: block)
        case .weeklyTargets(let block): CoachTargetsCardView(block: block)
        case .bodyMap(let block): CoachBodyMapCardView(block: block)
        case .appSetting(let block): CoachAppSettingCardView(block: block, actions: actions.appSettings)
        case .openSetting(let block): CoachOpenSettingCardView(block: block, actions: actions.appSettings)
        case .mermaid(let source): CoachMermaidCardView(source: source)
        }
    }

    static func surface(_ content: UIView, padding: CGFloat = 14) -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = CoachStyle.cardRadius
        card.layer.cornerCurve = .continuous
        card.pin(content, insets: .init(top: padding, leading: padding, bottom: padding, trailing: padding))
        return card
    }

    static func icon(title: String, type: String?, icon: String?, tint: UIColor = .label, size: CGFloat = 30) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.tintColor = tint
        let source = ExerciseIcon.source(icon: icon, title: title, exerciseType: type)
        view.image = ExerciseIcon.placeholder(for: source)
        if case .symbol = source { view.preferredSymbolConfiguration = .init(pointSize: size * 0.55, weight: .medium) }
        if case .remote(let url) = source {
            ExerciseIcon.load(url) { [weak view] image in
                guard let image else { return }
                DispatchQueue.main.async { view?.image = image }
            }
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([view.widthAnchor.constraint(equalToConstant: size), view.heightAnchor.constraint(equalToConstant: size)])
        view.setContentHuggingPriority(.required, for: .horizontal)
        return view
    }

    /// SGym's tinted Liquid Glass capsule action ("Open workout ↗").
    static func capsuleButton(_ title: String, symbol: String? = nil, tint: UIColor = Theme.exerciseAccent, action: @escaping () -> Void) -> CoachCapsuleButton {
        let button = CoachCapsuleButton(tint: tint)
        button.setTitle(title, symbol: symbol)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }
}

/// Grouped rows: outer corners round, inner corners tight (SGym's `ExerciseCardShape`).
final class CoachGroupedRowBackground: UIView {
    private let shape = CAShapeLayer()
    var isFirst = true { didSet { setNeedsLayout() } }
    var isLast = true { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.insertSublayer(shape, at: 0)
    }
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top: CGFloat = isFirst ? 18 : 10, bottom: CGFloat = isLast ? 18 : 10
        let r = bounds
        let path = UIBezierPath()
        path.move(to: CGPoint(x: r.minX + top, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - top, y: r.minY))
        path.addArc(withCenter: CGPoint(x: r.maxX - top, y: r.minY + top), radius: top, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - bottom))
        path.addArc(withCenter: CGPoint(x: r.maxX - bottom, y: r.maxY - bottom), radius: bottom, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: r.minX + bottom, y: r.maxY))
        path.addArc(withCenter: CGPoint(x: r.minX + bottom, y: r.maxY - bottom), radius: bottom, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + top))
        path.addArc(withCenter: CGPoint(x: r.minX + top, y: r.minY + top), radius: top, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
        path.close()
        shape.path = path.cgPath
        shape.fillColor = Theme.surface.resolvedColor(with: traitCollection).cgColor
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        setNeedsLayout()
    }
}

final class CoachCapsuleButton: PressableControl {
    private let label = UILabel()
    private let image = UIImageView()
    private let tint: UIColor

    init(tint: UIColor) {
        self.tint = tint
        super.init(frame: .zero)
        pressedScale = 0.97
        let glass = GlassBackgroundView(shape: .capsule, tint: tint.withAlphaComponent(0.16), interactive: true)
        glass.frame = bounds
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(glass)
        backgroundColor = tint.withAlphaComponent(0.10)
        layer.cornerRadius = 23
        layer.cornerCurve = .continuous
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = tint
        image.tintColor = tint
        image.preferredSymbolConfiguration = .init(pointSize: 13, weight: .semibold)
        let row = CoachStyle.stack([label, image], axis: .horizontal, spacing: 8, alignment: .center)
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: centerXAnchor), row.centerYAnchor.constraint(equalTo: centerYAnchor),
            row.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 46),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { nil }

    func setTitle(_ title: String, symbol: String? = nil) {
        label.text = title
        image.image = symbol.flatMap { UIImage(systemName: $0) }
        image.isHidden = symbol == nil
        accessibilityLabel = title
    }

    override var isEnabled: Bool { didSet { alpha = isEnabled ? 1 : 0.5 } }
}

// MARK: - Session overview

// MARK: - Exercise list

final class CoachExerciseListView: UIView {
    init(block: CoachExerciseListBlock, actions: CoachCardActions) {
        super.init(frame: .zero)
        var views: [UIView] = []
        views.append(CoachStyle.label(block.title, font: .preferredFont(forTextStyle: .headline), lines: 0))
        for item in block.items {
            let name = CoachStyle.label(item.name, font: .systemFont(ofSize: 16, weight: .semibold))
            name.adjustsFontSizeToFitWidth = true
            name.minimumScaleFactor = 0.82
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            var nameRow: [UIView] = [name]
            if let activation = item.activationPercent, activation >= 50 {
                let badge = CoachPaddedLabel(insets: .init(top: 2, left: 6, bottom: 2, right: 6))
                badge.text = "\(Int(activation))%"
                badge.font = .rounded(11, .bold)
                badge.textColor = Theme.exerciseAccent
                badge.backgroundColor = Theme.exerciseAccent.withAlphaComponent(0.12)
                badge.layer.cornerRadius = 9
                badge.clipsToBounds = true
                badge.setContentHuggingPriority(.required, for: .horizontal)
                badge.setContentCompressionResistancePriority(.required, for: .horizontal)
                nameRow.append(badge)
            }
            nameRow.append(UIView())
            let usage = SetSummaryLabel(style: .compact) {
                if let prescription = item.usageInfo, !prescription.isEmpty {
                    return CoachSetFormat.summary(prescription)
                }
                let date = Self.lastUsed(item.lastUsedAt)
                var entries = [SetSummary.Entry(runs: [.init(text: date)], spoken: date)]
                if let best = item.bestPerformance {
                    let label = AppLanguage.text("Best") + ": "
                    var bestEntries = CoachSetFormat.summary(best).entries
                    if !bestEntries.isEmpty {
                        bestEntries[0].runs.insert(.init(text: label), at: 0)
                        bestEntries[0].spoken = label + bestEntries[0].spoken
                        entries.append(contentsOf: bestEntries)
                    }
                }
                return SetSummary(entries: entries)
            }
            let text = CoachStyle.stack([CoachStyle.stack(nameRow, axis: .horizontal, spacing: 6, alignment: .center), usage], spacing: 4)
            var rowViews: [UIView] = [CoachCardViews.icon(title: item.name, type: item.exerciseType, icon: item.icon), text]
            if let exerciseId = actions.addableExercise(item.name, item.id) {
                var config = UIButton.Configuration.plain()
                config.image = UIImage(systemName: "plus.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20))
                config.baseForegroundColor = Theme.exerciseAccent
                let add = UIButton(configuration: config)
                add.accessibilityLabel = "Add \(item.name) to workout"
                add.addAction(UIAction { [weak add] _ in
                    guard actions.addExercise(exerciseId) else { return }
                    add?.configuration?.image = UIImage(systemName: "checkmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20))
                    add?.isEnabled = false
                    add?.accessibilityLabel = "\(item.name) added"
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }, for: .touchUpInside)
                add.setContentHuggingPriority(.required, for: .horizontal)
                rowViews.append(add)
            }
            let row = CoachStyle.stack(rowViews, axis: .horizontal, spacing: 12, alignment: .center)
            views.append(CoachCardViews.surface(row, padding: 10))
        }
        pin(CoachStyle.stack(views, spacing: 8))
    }
    required init?(coder: NSCoder) { nil }

    private static func lastUsed(_ last: String?) -> String {
        guard let last else { return "Not used yet" }
        guard let date = GymStore.parseISO(last) else { return last }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: Calendar.current.startOfDay(for: Date())).day ?? 0
        return switch days {
        case ...0: "Today"
        case 1: "Yesterday"
        case 2..<7: "\(days) days ago"
        case 7...21: days / 7 == 1 ? "1 week ago" : "\(days / 7) weeks ago"
        default: date.formatted(.dateTime.month(.abbreviated).day().year())
        }
    }
}

// MARK: - Exercise suggestions

/// Exercises Coach recommends, as grouped rows like a plan's: icon, name,
/// dose and a one-line reason. A row opens the exercise's page; the pill
/// asks Coach to turn the list into a workout.
final class CoachExerciseSuggestionsView: UIView {
    private var pieces: [UIView] = []

    init(block: CoachExerciseListBlock, actions: CoachCardActions) {
        super.init(frame: .zero)
        let glyph = UIImageView(image: UIImage(systemName: "dumbbell.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        glyph.tintColor = Theme.exerciseAccent
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        let title = CoachStyle.label(block.title, font: .systemFont(ofSize: 13, weight: .semibold), color: .secondaryLabel, lines: 2)
        let header = CoachStyle.stack([glyph, title], axis: .horizontal, spacing: 6, alignment: .center)
        header.isAccessibilityElement = true
        header.accessibilityTraits = .header
        header.accessibilityLabel = block.title
        pieces.append(header)

        let rows = CoachStyle.stack([], spacing: 6)
        for (index, item) in block.items.enumerated() {
            let row = Self.row(item, first: index == 0, last: index == block.items.count - 1, actions: actions)
            rows.addArrangedSubview(row)
            pieces.append(row)
        }

        let names = block.items.map(\.name)
        let pill = CoachCardViews.capsuleButton(AppLanguage.text("Make it a workout"), symbol: "sparkles") {
            actions.sendMessage("Turn these \(names.count) exercises into a workout plan: \(names.joined(separator: ", ")).")
        }
        // The capsule has no intrinsic width; size it to its title instead of the column.
        let titleWidth = (AppLanguage.text("Make it a workout") as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 15, weight: .semibold)]).width
        pill.widthAnchor.constraint(equalToConstant: ceil(titleWidth) + 18 + 8 + 40).isActive = true
        let pillRow = CoachStyle.stack([pill, UIView()], axis: .horizontal)
        pieces.append(pillRow)

        let stack = CoachStyle.stack([header, rows, pillRow], spacing: 10)
        stack.setCustomSpacing(14, after: rows)
        pin(stack, insets: .init(top: 4, leading: 0, bottom: 4, trailing: 0))
    }
    required init?(coder: NSCoder) { nil }

    /// Blurs the header, each row, and the pill in one after another.
    func reveal() {
        BlurReveal.hide(pieces)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.layoutIfNeeded()
            BlurReveal.stagger(self.pieces, interval: 0.055)
        }
    }

    private static func row(_ item: CoachExerciseListBlock.Item, first: Bool, last: Bool, actions: CoachCardActions) -> UIView {
        let exercise = actions.resolveExercise(item.name, item.id)
        let background = CoachGroupedRowBackground()
        background.isFirst = first
        background.isLast = last
        let name = CoachStyle.label(exercise?.displayName ?? item.name, font: .systemFont(ofSize: 16, weight: .semibold), lines: 2)
        var text: [UIView] = [name]
        if let dose = item.dose {
            text.append(SetSummaryLabel(style: .compact) { CoachSetFormat.summary(dose) })
        }
        if let why = item.why {
            text.append(CoachStyle.label(why, font: .systemFont(ofSize: 13), color: .secondaryLabel, lines: 0))
        }
        let textStack = CoachStyle.stack(text, spacing: 2)
        var views: [UIView] = [CoachCardViews.icon(title: item.name, type: exercise?.exerciseType ?? item.exerciseType, icon: exercise?.icon ?? item.icon), textStack]
        if exercise != nil {
            let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
            chevron.tintColor = .tertiaryLabel
            chevron.setContentHuggingPriority(.required, for: .horizontal)
            views.append(chevron)
        }
        let content = CoachStyle.stack(views, axis: .horizontal, spacing: 12, alignment: .center)
        content.isUserInteractionEnabled = false
        background.pin(content, insets: .init(top: 12, leading: 12, bottom: 12, trailing: 14))
        let label = [item.name, item.dose.map { CoachSetFormat.summary($0).accessibilityLabel }, item.why].compactMap { $0 }.joined(separator: ", ")
        if let exercise {
            let control = UIButton(type: .custom)
            // Dims the row while pressed, like a list cell.
            control.addAction(UIAction { [weak background] _ in
                UIView.animate(withDuration: 0.12) { background?.alpha = 0.55 }
            }, for: [.touchDown, .touchDragEnter])
            control.addAction(UIAction { [weak background] _ in
                UIView.animate(withDuration: 0.24) { background?.alpha = 1 }
            }, for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
            control.addAction(UIAction { _ in actions.openExercise(exercise) }, for: .touchUpInside)
            control.isAccessibilityElement = true
            control.accessibilityTraits = .button
            control.accessibilityLabel = label
            background.pin(control)
        } else {
            background.isAccessibilityElement = true
            background.accessibilityLabel = label
        }
        return background
    }
}

final class CoachPaddedLabel: UILabel {
    private let insets: UIEdgeInsets
    init(insets: UIEdgeInsets) { self.insets = insets; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }
    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }
}

// MARK: - Progress chart

final class CoachProgressCardView: UIView {
    private let block: CoachProgressBlock
    private let pointLabel = CoachStyle.label(font: .preferredFont(forTextStyle: .subheadline).withWeight(.semibold))
    private let detailLabel = CoachStyle.label(font: .preferredFont(forTextStyle: .caption1), color: .secondaryLabel, lines: 2)
    private let valueLabel = CoachStyle.label(font: .monospacedDigitSystemFont(ofSize: 17, weight: .semibold))
    private let chart = CoachLineChartView()

    init(block: CoachProgressBlock) {
        self.block = block
        super.init(frame: .zero)
        var views: [UIView] = []
        views.append(CoachStyle.label(block.metric, font: .systemFont(ofSize: 13, weight: .semibold), color: .secondaryLabel))
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)
        valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        views.append(CoachStyle.stack([CoachStyle.stack([pointLabel, detailLabel], spacing: 2), valueLabel], axis: .horizontal, spacing: 10, alignment: .firstBaseline))
        if block.points.isEmpty {
            let empty = CoachStyle.label("No chart data", font: .preferredFont(forTextStyle: .caption1), color: .secondaryLabel)
            empty.textAlignment = .center
            empty.heightAnchor.constraint(equalToConstant: 130).isActive = true
            views.append(empty)
        } else {
            chart.values = block.points.map(\.value)
            chart.onSelect = { [weak self] index in self?.show(index) }
            chart.heightAnchor.constraint(equalToConstant: 130).isActive = true
            chart.isAccessibilityElement = true
            chart.accessibilityLabel = "Progress chart"
            chart.accessibilityValue = block.points.map { "\($0.label) \(Format.load($0.value))" }.joined(separator: ", ")
            views.append(chart)
        }
        pin(CoachCardViews.surface(CoachStyle.stack(views, spacing: 8)))
        show(nil)
    }
    required init?(coder: NSCoder) { nil }

    private func show(_ index: Int?) {
        guard let point = index.map({ block.points[$0] }) ?? block.points.last else { return }
        pointLabel.text = point.label
        detailLabel.text = point.detail
        detailLabel.isHidden = (point.detail ?? "").isEmpty
        let unit = block.unit?.lowercased()
        if ["lb", "lbs", "pounds", "kg"].contains(unit ?? "") {
            let pounds = unit == "kg" ? WeightUnit.kilograms.pounds(fromDisplayed: point.value) : point.value
            valueLabel.text = WeightUnit.text(pounds)
        } else {
            valueLabel.text = Format.load(point.value) + (block.unit.map { " \($0)" } ?? "")
        }
    }
}

/// Line with dots; drag or tap to inspect a point (SGym's chart selection).
final class CoachLineChartView: UIView {
    var values: [Double] = [] { didSet { setNeedsLayout() } }
    var onSelect: ((Int?) -> Void)?
    private let line = CAShapeLayer()
    private let dots = CAShapeLayer()
    private let rule = CAShapeLayer()
    private var selected: Int?
    private let tint = Theme.exerciseAccent

    override init(frame: CGRect) {
        super.init(frame: frame)
        line.fillColor = nil
        line.lineWidth = 3
        line.lineCap = .round
        line.lineJoin = .round
        rule.lineWidth = 1
        rule.lineDashPattern = [3, 4]
        [rule, line, dots].forEach(layer.addSublayer)
        let pan = UILongPressGestureRecognizer(target: self, action: #selector(track(_:)))
        pan.minimumPressDuration = 0
        addGestureRecognizer(pan)
    }
    required init?(coder: NSCoder) { nil }

    private func point(_ index: Int) -> CGPoint {
        guard let low = values.min(), let high = values.max() else { return .zero }
        let span = high - low
        let pad = max(span * 0.2, max(abs(high) * 0.04, 1))
        let minimum = low - pad, maximum = high + pad
        let step = bounds.width / CGFloat(max(values.count, 1))
        let x = step * (CGFloat(index) + 0.5)
        let y = bounds.height * (1 - CGFloat((values[index] - minimum) / (maximum - minimum)))
        return CGPoint(x: x, y: y)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let resolved = tint.resolvedColor(with: traitCollection).cgColor
        line.strokeColor = resolved
        dots.fillColor = resolved
        rule.strokeColor = UIColor.secondaryLabel.withAlphaComponent(0.45).resolvedColor(with: traitCollection).cgColor
        let path = UIBezierPath(), dotPath = UIBezierPath()
        for index in values.indices {
            let p = point(index)
            index == 0 ? path.move(to: p) : path.addLine(to: p)
            let radius: CGFloat = selected == index ? 4.8 : 3.6
            dotPath.append(UIBezierPath(ovalIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)))
        }
        line.path = path.cgPath
        dots.path = dotPath.cgPath
        if let selected {
            let x = point(selected).x
            let rulePath = UIBezierPath()
            rulePath.move(to: CGPoint(x: x, y: 0))
            rulePath.addLine(to: CGPoint(x: x, y: bounds.height))
            rule.path = rulePath.cgPath
        } else {
            rule.path = nil
        }
    }

    @objc private func track(_ gesture: UILongPressGestureRecognizer) {
        guard !values.isEmpty else { return }
        switch gesture.state {
        case .began, .changed:
            let step = bounds.width / CGFloat(values.count)
            let index = min(values.count - 1, max(0, Int(gesture.location(in: self).x / step)))
            if index != selected {
                selected = index
                UISelectionFeedbackGenerator().selectionChanged()
                onSelect?(index)
                setNeedsLayout()
            }
        default:
            break
        }
    }
}

// MARK: - Muscle usage

final class CoachUsageCardView: UIView {
    init(block: CoachUsageBlock) {
        super.init(frame: .zero)
        // Title and period stack so a long period never squeezes into the title.
        let title = CoachStyle.label(block.title, font: .preferredFont(forTextStyle: .headline), lines: 0)
        var header: [UIView] = [title]
        if let period = block.period, !period.isEmpty {
            header.append(CoachStyle.label(period, font: .preferredFont(forTextStyle: .caption1), color: .secondaryLabel, lines: 0))
        }
        var views: [UIView] = [CoachStyle.stack(header, spacing: 2)]
        let maximum = max(block.items.map(\.sets).max() ?? 1, 1)
        for item in block.items {
            let name = CoachStyle.label(item.name, font: .preferredFont(forTextStyle: .caption1))
            let sets = CoachStyle.label("\(item.sets) sets", font: .monospacedDigitSystemFont(ofSize: 12, weight: .regular), color: .secondaryLabel)
            let track = UIView()
            track.backgroundColor = Theme.exerciseAccent.withAlphaComponent(0.18)
            track.layer.cornerRadius = 3.5
            let fill = UIView()
            fill.backgroundColor = Theme.exerciseAccent
            fill.layer.cornerRadius = 3.5
            fill.translatesAutoresizingMaskIntoConstraints = false
            track.addSubview(fill)
            NSLayoutConstraint.activate([
                track.heightAnchor.constraint(equalToConstant: 7),
                fill.leadingAnchor.constraint(equalTo: track.leadingAnchor), fill.topAnchor.constraint(equalTo: track.topAnchor), fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
                fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: min(1, max(0.02, CGFloat(item.sets) / CGFloat(maximum)))),
            ])
            let row = CoachStyle.stack([CoachStyle.stack([name, UIView(), sets], axis: .horizontal), track], spacing: 4)
            row.isAccessibilityElement = true
            row.accessibilityLabel = "\(item.name), \(item.sets) sets"
            views.append(row)
        }
        pin(CoachCardViews.surface(CoachStyle.stack(views, spacing: 10)))
    }
    required init?(coder: NSCoder) { nil }
}

// MARK: - Weekly targets

final class CoachTargetsCardView: UIView {
    private let block: CoachTargetsBlock
    private let grid = CoachStyle.stack([], spacing: 6)
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption1, scale: .default)))
    private var expanded = false

    init(block: CoachTargetsBlock) {
        self.block = block
        super.init(frame: .zero)
        let header = PressableControl()
        header.pressedScale = 1
        let title = CoachStyle.label(block.title, font: .preferredFont(forTextStyle: .headline))
        chevron.tintColor = .label
        let row = CoachStyle.stack([title, chevron, UIView()], axis: .horizontal, spacing: 8, alignment: .center)
        row.isUserInteractionEnabled = false
        header.pin(row)
        header.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .touchUpInside)
        header.isHidden = block.items.count <= 2
        header.accessibilityLabel = title.text
        header.accessibilityTraits = .button
        header.isAccessibilityElement = true
        if block.items.isEmpty {
            grid.addArrangedSubview(CoachCardViews.surface(CoachStyle.label("No weekly targets yet.", font: .preferredFont(forTextStyle: .subheadline), color: .secondaryLabel)))
        }
        var views: [UIView] = [header, grid]
        if header.isHidden { views[0] = title }
        if let period = block.period, !period.isEmpty {
            views.insert(CoachStyle.label(period, font: .preferredFont(forTextStyle: .caption1), color: .secondaryLabel, lines: 0), at: 1)
        }
        pin(CoachStyle.stack(views, spacing: 8))
        fill()
    }
    required init?(coder: NSCoder) { nil }

    private var items: [WeeklyProgress.Item] {
        let mapped = block.items.map {
            WeeklyProgress.Item(target: WeeklyTarget(id: $0.name.lowercased(), name: $0.name, currentSets: $0.currentSets, targetSets: $0.targetSets, lastTrainedAt: $0.lastTrainedAt), sessionSets: 0)
        }
        return WeeklyProgress.sorted(mapped)
    }

    private func fill() {
        guard !block.items.isEmpty else { return }
        grid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let shown = expanded ? items : Array(items.prefix(2))
        stride(from: 0, to: shown.count, by: 2).forEach { start in
            let tiles: [UIView] = shown[start..<min(start + 2, shown.count)].map { item in
                let tile = GoalTileView(item: item)
                tile.heightAnchor.constraint(equalToConstant: GoalTileView.height).isActive = true
                return tile
            }
            let row = CoachStyle.stack(tiles + (tiles.count == 1 ? [UIView()] : []), axis: .horizontal, spacing: 6)
            row.distribution = .fillEqually
            grid.addArrangedSubview(row)
        }
    }

    private func toggle() {
        expanded.toggle()
        let changes = {
            self.fill()
            self.chevron.transform = self.expanded ? CGAffineTransform(rotationAngle: .pi) : .identity
            self.window?.layoutIfNeeded()
        }
        UIAccessibility.isReduceMotionEnabled ? changes() : UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut, animations: changes)
    }
}

// MARK: - Body map

final class CoachBodyMapCardView: UIView {
    init(block: CoachBodyMapBlock) {
        super.init(frame: .zero)
        let canvas = BodyMapCanvasView()
        let usage = block.muscles.map { muscle -> MuscleUsage in
            let activation = max(0, min(muscle.activation ?? 50, 100))
            return MuscleUsage(name: muscle.name, sets: max(1, (activation / 10).rounded()), activationWeightedSets: activation / 10)
        }
        canvas.regions = WeeklyProgress.regions(from: usage)
        canvas.heightAnchor.constraint(equalToConstant: 220).isActive = true
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = "Body map: " + block.muscles.map(\.name).joined(separator: ", ")
        var views: [UIView] = []
        views.append(CoachStyle.label(block.title, font: .systemFont(ofSize: 13, weight: .semibold), color: .secondaryLabel))
        views.append(canvas)
        if let note = block.note, !note.isEmpty { views.append(CoachStyle.label(note, font: .preferredFont(forTextStyle: .footnote), color: .secondaryLabel, lines: 0)) }
        pin(CoachCardViews.surface(CoachStyle.stack(views, spacing: 8), padding: 10))
    }
    required init?(coder: NSCoder) { nil }
}
