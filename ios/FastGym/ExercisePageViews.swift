import UIKit

// UIKit ports of the pieces of SGym's exercise detail page
// (`DetailView`, `CurrentSessionDetailPage`, `PreviousEntriesSection`).

/// Liquid Glass on iOS 26, a tinted material before it. Purely decorative:
/// it never takes touches, so the control it sits in handles them.
final class GlassBackgroundView: UIView {
    enum Shape {
        case capsule
        case circle
        case rounded(CGFloat)
    }

    private let effectView = UIVisualEffectView(effect: nil)
    private let tintOverlay = UIView()
    private let shape: Shape
    private let interactive: Bool
    private var tint: UIColor?

    init(shape: Shape, tint: UIColor? = nil, interactive: Bool = false) {
        self.shape = shape
        self.tint = tint
        self.interactive = interactive
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        effectView.frame = bounds
        effectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(effectView)
        applyEffect()
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Updates the glass tint (supports dynamic colors across light/dark).
    func setTint(_ tint: UIColor?) {
        self.tint = tint
        applyEffect()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        applyEffect()
    }

    private func applyEffect() {
        let resolved = tint?.resolvedColor(with: traitCollection)
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect(style: .regular)
            effect.tintColor = resolved
            effect.isInteractive = interactive
            effectView.effect = effect
            switch shape {
            case .capsule, .circle: effectView.cornerConfiguration = .capsule()
            case .rounded(let radius): effectView.cornerConfiguration = .corners(radius: .fixed(radius))
            }
        } else {
            effectView.effect = UIBlurEffect(style: .systemUltraThinMaterial)
            effectView.clipsToBounds = true
            tintOverlay.backgroundColor = resolved
            if tintOverlay.superview == nil {
                tintOverlay.frame = effectView.contentView.bounds
                tintOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                effectView.contentView.addSubview(tintOverlay)
            }
            effectView.layer.borderWidth = 0.8
            effectView.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard effectView.clipsToBounds else { return }
        effectView.layer.cornerCurve = .continuous
        switch shape {
        case .capsule, .circle: effectView.layer.cornerRadius = bounds.height / 2
        case .rounded(let radius): effectView.layer.cornerRadius = radius
        }
    }
}

/// A control that shrinks a little while pressed, like SGym's button styles.
class PressableControl: UIControl {
    var pressedScale: CGFloat = 0.96
    var pressedAlpha: CGFloat = 0.85

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            let pressed = isHighlighted
            let reduce = UIAccessibility.isReduceMotionEnabled
            UIView.animate(withDuration: pressed ? 0.1 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = pressed && !reduce ? CGAffineTransform(scaleX: self.pressedScale, y: self.pressedScale) : .identity
                self.alpha = pressed ? self.pressedAlpha : 1
            }
        }
    }
}

extension UIFont {
    /// SF Rounded with tabular digits.
    static func roundedDigits(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
    }
}

// MARK: - Header

/// The exercise icon and name at the top of the detail page.
final class ExerciseHeaderView: UIView {
    private let iconView = UIImageView()
    private let nameLabel = UILabel()

    init(name: String, icon: ExerciseIcon.Source, accent: UIColor) {
        super.init(frame: .zero)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = accent
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
        iconView.image = ExerciseIcon.placeholder(for: icon)
        if case .remote(let url) = icon {
            ExerciseIcon.load(url) { [weak iconView] image in
                if let image { iconView?.image = image }
            }
        }
        iconView.isAccessibilityElement = false

        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.text = name
        nameLabel.font = UIFontMetrics(forTextStyle: .title1).scaledFont(for: HistoryChartView.rounded(28, .bold))
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textColor = .label
        nameLabel.numberOfLines = 0
        nameLabel.accessibilityTraits = .header
        addSubview(iconView)
        addSubview(nameLabel)

        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: topAnchor),
            iconView.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 48),
            iconView.heightAnchor.constraint(equalTo: iconView.widthAnchor),
            nameLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 15),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            nameLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }
}

// MARK: - Top-right controls

/// SGym's `SessionDetailBreakTimerButton`: play + 3:00 when idle, a counting
/// timer while the break runs, red once it runs over. Tap to start or stop.
final class BreakTimerButton: PressableControl {
    var store: GymStore? {
        didSet { refresh() }
    }

    private let icon = UIImageView()
    private let label = UILabel()
    private var ticker: Timer?
    private var scheduledEnd: Date?

    override init(frame: CGRect) {
        super.init(frame: frame)
        pressedScale = 0.95
        pressedAlpha = 0.9
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        icon.contentMode = .center
        label.font = .roundedDigits(15, .semibold)
        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .horizontal
        stack.spacing = 6
        stack.alignment = .center
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            self?.store?.toggleBreak()
        }, for: .touchUpInside)
        NotificationCenter.default.addObserver(self, selector: #selector(breakChanged), name: GymStore.breakDidChange, object: nil)
        refresh()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refresh()
    }

    @objc private func breakChanged() {
        refresh()
    }

    private func refresh(now: Date = Date()) {
        let end = store?.breakEnd
        let remaining = end.map { $0.timeIntervalSince(now) }
        let overdue = (remaining ?? 0) < 0
        icon.image = UIImage(systemName: end == nil ? "play.fill" : "timer")
        icon.tintColor = overdue ? .systemRed : Theme.breakTint
        label.textColor = overdue ? .systemRed : .label
        label.text = Self.text(remaining ?? GymStore.breakDuration)
        accessibilityLabel = end == nil ? "Start \(GymStore.breakDurationText(GymStore.breakDuration)) break" : "Stop break timer"
        accessibilityValue = end == nil ? nil : label.text
        // Tick only while a break runs and the button is on screen. Reschedule
        // whenever the break deadline changes so restarted timers keep a 1 s cadence.
        if let end, window != nil {
            if ticker == nil || scheduledEnd != end {
                ticker?.invalidate()
                scheduledEnd = end
                let delay = Self.nextTickDelay(remaining: end.timeIntervalSince(now))
                let timer = Timer(fire: now.addingTimeInterval(delay), interval: 1, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                }
                timer.tolerance = 0.02
                RunLoop.main.add(timer, forMode: .common)
                ticker = timer
            }
        } else {
            ticker?.invalidate()
            ticker = nil
            scheduledEnd = nil
        }
    }

    static func nextTickDelay(remaining: TimeInterval) -> TimeInterval {
        if remaining > 0 {
            let fractional = remaining.truncatingRemainder(dividingBy: 1)
            return (fractional > 0 ? fractional : 1) + 0.005
        }
        let fractional = (-remaining).truncatingRemainder(dividingBy: 1)
        return (1 - fractional) + 0.005
    }

    static func text(_ interval: TimeInterval) -> String {
        let total = interval > 0 ? Int(interval.rounded(.up)) : Int(abs(interval).rounded(.down))
        let prefix = interval < 0 && total > 0 ? "-" : ""
        return "\(prefix)\(total / 60):\(String(format: "%02d", total % 60))"
    }
}

/// A 44 pt glass circle with an SF Symbol, e.g. SGym's close X.
final class GlassCircleButton: PressableControl {
    /// Small header buttons (a section's dismiss X): a 30 pt glass circle
    /// with a 12 pt glyph, still inside a 44 pt touch target.
    static let compactDiameter: CGFloat = 30

    /// `diameter` is the visible glass circle; the button itself stays
    /// 44 pt square so it's as easy to hit as any other.
    init(symbol: String, label: String, pointSize: CGFloat = 15, diameter: CGFloat = 44) {
        super.init(frame: .zero)
        pressedScale = 0.92
        let glass = GlassBackgroundView(shape: .circle, interactive: true)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)))
        icon.tintColor = .label
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 44),
            heightAnchor.constraint(equalToConstant: 44),
            glass.widthAnchor.constraint(equalToConstant: diameter),
            glass.heightAnchor.constraint(equalToConstant: diameter),
            glass.centerXAnchor.constraint(equalTo: centerXAnchor),
            glass.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = label
    }

    required init?(coder: NSCoder) {
        nil
    }
}

// MARK: - Set rows

/// SGym's "Recommended exercises" capsule and similar small glass chips.
final class GlassChipButton: PressableControl {
    let titleLabel = UILabel()
    /// Exposed so a surface that morphs out of the chip can stand in for them.
    let glassView = GlassBackgroundView(shape: .capsule, interactive: true)
    let iconView = UIImageView()

    init(title: String, symbol: String, tint: UIColor = .label) {
        super.init(frame: .zero)
        pressedScale = 0.97
        let glass = glassView
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        let font = HistoryChartView.rounded(13, .semibold)
        let icon = iconView
        icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: font))
        icon.tintColor = tint
        titleLabel.text = title
        titleLabel.font = font
        titleLabel.textColor = tint
        let stack = UIStackView(arrangedSubviews: [icon, titleLabel])
        stack.spacing = 6
        stack.alignment = .center
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = title
    }

    /// Strength percentile chip: swaps its title for the rank, e.g. "Percentile 72".
    func showPercentile(_ percentile: Double) {
        let rank = percentile.formatted(.number.precision(.fractionLength(0)).locale(AppLanguage.locale))
        let title = String(format: AppLanguage.text("Percentile %@"), rank)
        guard titleLabel.text != title else { return }
        accessibilityLabel = AppLanguage.text("Strength percentile")
        accessibilityValue = rank
        let change = { self.titleLabel.text = title }
        if window == nil || UIAccessibility.isReduceMotionEnabled {
            change()
        } else {
            UIView.transition(with: titleLabel, duration: 0.2, options: .transitionCrossDissolve, animations: change)
        }
        superview?.setNeedsLayout()
    }

    required init?(coder: NSCoder) {
        nil
    }
}

/// Chips side by side, left-aligned. When they don't fit the width (a narrow
/// screen or a longer translation) each takes its own line instead of
/// squeezing or truncating its title.
final class WrappingChipStack: UIStackView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        spacing = 8
        alignment = .center
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let container = superview, container.bounds.width > 0 else { return }
        let chips = arrangedSubviews.filter { !$0.isHidden }
        let natural = chips.reduce(CGFloat(0)) { $0 + $1.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width }
            + spacing * CGFloat(max(chips.count - 1, 0))
        let wanted: NSLayoutConstraint.Axis = natural > container.bounds.width - frame.minX + 0.5 ? .vertical : .horizontal
        guard wanted != axis else { return }
        axis = wanted
        alignment = wanted == .vertical ? .leading : .center
    }
}

// MARK: - Previously

/// SGym's empty chart state.
final class ProgressEmptyStateView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        let badge = UIView()
        badge.backgroundColor = Theme.sgymAccent.withAlphaComponent(0.1)
        badge.layer.cornerRadius = 32
        badge.translatesAutoresizingMaskIntoConstraints = false
        let icon = UIImageView(image: UIImage(systemName: "chart.xyaxis.line", withConfiguration: UIImage.SymbolConfiguration(font: HistoryChartView.rounded(28, .medium))))
        icon.tintColor = Theme.sgymAccent
        icon.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(icon)
        let title = UILabel()
        title.text = AppLanguage.text("Your progress starts here")
        title.font = HistoryChartView.rounded(16, .semibold)
        title.textAlignment = .center
        let body = UILabel()
        body.text = AppLanguage.text("Previous set data will show up here after you log this exercise.")
        body.font = HistoryChartView.rounded(14, .regular)
        body.textColor = .secondaryLabel
        body.numberOfLines = 0
        body.textAlignment = .center
        let text = UIStackView(arrangedSubviews: [title, body])
        text.axis = .vertical
        text.spacing = 4
        let stack = UIStackView(arrangedSubviews: [badge, text])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 220),
            badge.widthAnchor.constraint(equalToConstant: 64),
            badge.heightAnchor.constraint(equalToConstant: 64),
            icon.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
        ])
        isAccessibilityElement = true
        accessibilityLabel = AppLanguage.text("Your progress starts here. Previous set data will show up here after you log this exercise.")
    }

    required init?(coder: NSCoder) {
        nil
    }
}

/// Gets a set held in "Previously", the chip lifted off it, the press that
/// lifted it (still tracking the finger), and a closure that puts the
/// history back once the chip is gone.
typealias PickSetHandler = (HistorySet, UIView, UILongPressGestureRecognizer, @escaping () -> Void) -> Void

/// SGym's `PreviousEntriesList`: earlier sessions, newest first. Starts with
/// five and grows by ten each time "Show more" is tapped.
final class PreviousEntriesListView: UIView {
    static let initialCount = 5
    static let pageSize = 10
    private let stack = UIStackView()
    private var sessions: [HistorySession] = []
    private var kind = "strength"
    private var visibleCount = PreviousEntriesListView.initialCount
    private var rendered: [HistorySession] = []
    private var renderedHasMore = false
    private var renderedDay: Int = -1
    private var renderedUnit: WeightUnit?
    private var renderedCopyable = false
    private var renderedSize: UIContentSizeCategory?

    /// Long-pressing a set in a row copies it into the live workout. Gets the
    /// set, a chip already lifted above it in the window (nil for VoiceOver),
    /// and a closure that puts the row back once the chip is gone.
    var onCopySet: ((HistorySet, UIView?, @escaping () -> Void) -> Void)? {
        didSet { render() }
    }
    /// Checked on each press: false while the partner's side is showing.
    var canCopySet: () -> Bool = { true }
    /// A held set was lifted out as a chip. The handler follows `press` to
    /// let the chip be slid into the workout, and calls the closure once
    /// the chip is gone to put the row back.
    var onPickSet: PickSetHandler?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.surface
        layer.cornerRadius = 13.277
        layer.cornerCurve = .continuous
        clipsToBounds = true
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (list: PreviousEntriesListView, _) in
            list.render()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(weightUnitChanged), name: WeightUnit.didChange, object: nil)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Sessions newest first. Rebuilds only when the entries change.
    func setSessions(_ newestFirst: [HistorySession], kind: String) {
        sessions = newestFirst
        self.kind = kind
        render()
    }

    @objc private func weightUnitChanged() { render() }

    private func render() {
        let visible = Array(sessions.prefix(visibleCount))
        let hasMore = sessions.count > visible.count
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let copyable = onCopySet != nil
        let size = traitCollection.preferredContentSizeCategory
        guard visible != rendered || hasMore != renderedHasMore || day != renderedDay || renderedUnit != .current
            || copyable != renderedCopyable || size != renderedSize else { return }
        renderedSize = size
        renderedCopyable = copyable
        rendered = visible
        renderedHasMore = hasMore
        renderedDay = day
        renderedUnit = .current
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        isHidden = visible.isEmpty
        for (index, session) in visible.enumerated() {
            stack.addArrangedSubview(row(session, kind: kind))
            if index < visible.count - 1 || hasMore {
                stack.addArrangedSubview(Self.divider(inset: index < visible.count - 1 ? 66 : 0))
            }
        }
        if hasMore { stack.addArrangedSubview(showMoreButton()) }
    }

    private static func divider(inset: CGFloat) -> UIView {
        let divider = UIView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        divider.addSubview(line)
        NSLayoutConstraint.activate([
            divider.hairlineHeight(),
            line.topAnchor.constraint(equalTo: divider.topAnchor),
            line.bottomAnchor.constraint(equalTo: divider.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: divider.leadingAnchor, constant: inset),
            line.trailingAnchor.constraint(equalTo: divider.trailingAnchor),
        ])
        return divider
    }

    private func showMoreButton() -> UIView {
        var config = UIButton.Configuration.plain()
        config.attributedTitle = AttributedString(AppLanguage.text("Show more"), attributes: AttributeContainer([.font: HistoryChartView.rounded(15, .semibold)]))
        config.baseForegroundColor = Theme.sgymAccent
        let button = UIButton(configuration: config)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let remaining = sessions.count - visibleCount
        button.accessibilityHint = "Shows \(min(remaining, Self.pageSize)) more of \(remaining) earlier sessions"
        button.addAction(UIAction { [weak self] _ in self?.showMore() }, for: .primaryActionTriggered)
        return button
    }

    private func showMore() {
        visibleCount += Self.pageSize
        render()
    }

    private func row(_ session: HistorySession, kind: String) -> UIView {
        let view = EntryRow(sets: session.sets, kind: kind, font: SetSummary.Style.detail.font(for: traitCollection))
        let summary = view.summary
        let date = UILabel()
        date.text = HistoryChartView.shortDate.string(from: session.date)
        date.font = .systemFont(ofSize: 13.7, weight: .medium)
        date.textColor = .secondaryLabel
        summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let ago = UILabel()
        ago.text = Self.relative.localizedString(for: session.date, relativeTo: Date())
        ago.font = .systemFont(ofSize: 13.7, weight: .medium)
        ago.textColor = .secondaryLabel
        ago.setContentCompressionResistancePriority(.required, for: .horizontal)
        ago.setContentHuggingPriority(.required, for: .horizontal)
        let comments = session.sets.enumerated().compactMap { index, set -> String? in
            guard let comment = set.comment?.trimmingCharacters(in: .whitespacesAndNewlines), !comment.isEmpty else { return nil }
            return String(format: AppLanguage.text("Set %d: %@"), index + 1, comment)
        }
        let notes = UILabel()
        notes.text = comments.joined(separator: "\n")
        notes.font = .systemFont(ofSize: 13)
        notes.textColor = .secondaryLabel
        notes.numberOfLines = 0

        for subview in [date, summary, ago] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            date.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            date.widthAnchor.constraint(equalToConstant: 52),
            date.topAnchor.constraint(equalTo: summary.topAnchor, constant: 1),
            summary.leadingAnchor.constraint(equalTo: date.trailingAnchor, constant: 12),
            summary.topAnchor.constraint(equalTo: view.topAnchor, constant: 13),
            ago.leadingAnchor.constraint(equalTo: summary.trailingAnchor, constant: 12),
            ago.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            ago.topAnchor.constraint(equalTo: date.topAnchor),
        ])
        if comments.isEmpty {
            summary.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -13).isActive = true
        } else {
            notes.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(notes)
            NSLayoutConstraint.activate([
                notes.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 6),
                notes.leadingAnchor.constraint(equalTo: summary.leadingAnchor),
                notes.trailingAnchor.constraint(equalTo: ago.trailingAnchor),
                notes.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -13),
            ])
        }
        view.isAccessibilityElement = true
        view.accessibilityLabel = ([date.text, view.spoken, ago.text].compactMap { $0 } + comments)
            .joined(separator: ", ")
        if onCopySet != nil, !session.sets.isEmpty {
            let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
            press.minimumPressDuration = 0.35
            view.addGestureRecognizer(press)
            view.accessibilityCustomActions = session.sets.map { set in
                let text = SetSummary([set.summarySet]).accessibilityLabel
                return UIAccessibilityCustomAction(name: String(format: AppLanguage.text("Add %@ to this workout"), text)) { [weak self] _ in
                    guard let self, self.canCopySet() else { return false }
                    self.onCopySet?(set, nil, {})
                    return true
                }
            }
        }
        return view
    }

    @objc private func pressed(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, let row = press.view as? EntryRow, let window,
              canCopySet(), row.lifted == nil else { return }
        guard let index = row.setIndex(at: press.location(in: row.summary)) else { return }
        let set = row.sets[index]
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        // The chip starts above the set's text so the finger does not cover it.
        let token = row.summary.convert(row.tokenRect(index), to: window)
        row.lift(index)
        let restore: () -> Void = { [weak row] in row?.lift(nil) }
        let chip = Self.liftChip(for: set, kind: row.kind, over: token, in: window)
        onPickSet?(set, chip, press, restore)
    }

    /// Puts a chip for `set` above its text (`rect`, in window coordinates)
    /// so the finger does not cover the values, then lifts it off with a pop.
    static func liftChip(for set: HistorySet, kind: String, over rect: CGRect, in window: UIWindow) -> UIView {
        let chip = chip(for: set, kind: kind)
        chip.center = liftedChipCenter(for: chip.bounds.size, over: rect, in: window.bounds)
        window.addSubview(chip)
        guard !UIAccessibility.isReduceMotionEnabled else { return chip }
        chip.alpha = 0
        chip.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        UIView.animate(springDuration: 0.22, bounce: 0.3, options: [.allowUserInteraction, .beginFromCurrentState]) {
            chip.alpha = 1
            chip.transform = PreviousEntriesListView.liftedChipTransform
        }
        return chip
    }

    /// Gap between the finger (source midY) and the bottom of the lifted chip.
    static let liftedChipFingerClearance: CGFloat = 14

    /// Center for a lifted chip: same X as the source, raised so the chip
    /// sits above the finger, clamped inside the window.
    static func liftedChipCenter(for size: CGSize, over rect: CGRect, in window: CGRect) -> CGPoint {
        let halfHeight = size.height * liftedChipTransform.a / 2
        let preferredY = rect.midY - halfHeight - liftedChipFingerClearance
        let minY = window.minY + halfHeight + 8
        let maxY = window.maxY - halfHeight - 8
        return CGPoint(
            x: rect.midX,
            y: min(max(preferredY, minY), maxY)
        )
    }

    /// A lifted chip: a touch bigger than at rest.
    static let liftedChipTransform = CGAffineTransform(scaleX: 1.04, y: 1.04)

    /// The set as a small copy of a set row's card and values.
    private static func chip(for set: HistorySet, kind: String) -> CopyChipView {
        CopyChipView(set: set, kind: kind)
    }

    /// One session's row. Knows where each set sits in its summary so a
    /// press picks the set under the finger.
    private final class EntryRow: UIView {
        let sets: [HistorySet]
        let kind: String
        let summary = UITextView(usingTextLayoutManager: false)
        private(set) var lifted: Int?
        let spoken: String
        private let rendered: (text: NSAttributedString, ranges: [NSRange])

        init(sets: [HistorySet], kind: String, font: UIFont) {
            self.sets = sets
            self.kind = kind
            let values = SetSummary(sets.map(\.summarySet))
            spoken = values.accessibilityLabel
            rendered = values.rendered(font: font)
            super.init(frame: .zero)
            summary.attributedText = rendered.text
            summary.textContainer.lineBreakMode = .byWordWrapping
            summary.backgroundColor = .clear
            summary.isScrollEnabled = false
            summary.isUserInteractionEnabled = false
            summary.textContainerInset = .zero
            summary.textContainer.lineFragmentPadding = 0
        }

        required init?(coder: NSCoder) {
            nil
        }

        /// A set's text, in the summary view's coordinates.
        func tokenRect(_ index: Int) -> CGRect {
            let layout = summary.layoutManager
            let glyphs = layout.glyphRange(forCharacterRange: rendered.ranges[index], actualCharacterRange: nil)
            return layout.boundingRect(forGlyphRange: glyphs, in: summary.textContainer)
        }

        func setIndex(at point: CGPoint) -> Int? {
            guard summary.bounds.contains(point) else { return nil }
            return sets.indices.first { tokenRect($0).insetBy(dx: -2, dy: 0).contains(point) }
        }

        /// Dims the set that was lifted out, or puts it back.
        func lift(_ index: Int?) {
            lifted = index
            let text = rendered.text
            guard let index, rendered.ranges.indices.contains(index) else {
                UIView.transition(with: summary, duration: 0.2, options: .transitionCrossDissolve) { self.summary.attributedText = text }
                return
            }
            let dimmed = NSMutableAttributedString(attributedString: text)
            dimmed.addAttribute(.foregroundColor, value: UIColor.label.withAlphaComponent(0.15), range: rendered.ranges[index])
            summary.attributedText = dimmed
        }
    }

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

// MARK: - Overview

/// A titled section at the bottom of the page ("Muscle Activation", "Exercise Leaderboard").
final class OverviewSectionView: UIStackView {
    /// Corner radius of the cards in these sections.
    static let cardRadius: CGFloat = 20

    init(title: String, subtitle: String?, content: UIView) {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 10
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = HistoryChartView.rounded(17, .semibold)
        titleLabel.accessibilityTraits = .header
        let header = UIStackView(arrangedSubviews: [titleLabel])
        header.axis = .vertical
        header.spacing = 2
        // Lines up with the "Previously" header above.
        header.isLayoutMarginsRelativeArrangement = true
        header.layoutMargins = UIEdgeInsets(top: 0, left: 9, bottom: 0, right: 9)
        if let subtitle {
            let label = UILabel()
            label.text = subtitle
            label.font = .preferredFont(forTextStyle: .caption1)
            label.textColor = .secondaryLabel
            header.addArrangedSubview(label)
        }
        addArrangedSubview(header)
        addArrangedSubview(content)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// SGym's `ExerciseActivationMapCard` without the summary list: the body map
/// with each muscle colored by how much this exercise works it.
final class MuscleActivationCardView: UIView {
    private let canvas = BodyMapCanvasView()
    private let emptyLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.surface
        layer.cornerRadius = OverviewSectionView.cardRadius
        layer.cornerCurve = .continuous
        canvas.translatesAutoresizingMaskIntoConstraints = false
        addSubview(canvas)
        emptyLabel.text = AppLanguage.text("No activation map yet")
        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 252),
            canvas.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            canvas.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
            canvas.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            canvas.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        isAccessibilityElement = true
        accessibilityLabel = AppLanguage.text("Muscle activation map")
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Percent per muscle name; the most-used muscle gets the strongest color.
    func setActivations(_ activations: [(name: String, percent: Double)]) {
        let strongest = max(activations.map(\.percent).max() ?? 0, 1)
        let usage = activations.map {
            MuscleUsage(name: $0.name, sets: 1, activationWeightedSets: 3 * $0.percent / strongest)
        }
        canvas.regions = WeeklyProgress.regions(from: usage)
        canvas.targets = nil
        canvas.setNeedsDisplay()
        emptyLabel.isHidden = !activations.isEmpty
        accessibilityValue = activations
            .sorted { $0.percent > $1.percent }
            .map { "\($0.name) \(Int($0.percent.rounded())) percent" }
            .joined(separator: ", ")
    }
}

/// SGym's `ExerciseLeaderboardCard`: up to ten best performances, as rows in
/// one surface card with hairlines between them, like "Previously".
final class LeaderboardView: UIStackView {
    private static let avatarSize: CGFloat = 40
    /// Rank badges, whose ring follows the card color in light and dark.
    private var rankBadges: [UILabel] = []
    /// Tapping another athlete's row opens their community profile.
    var onSelect: ((ExerciseOverview.Performer) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        backgroundColor = Theme.surface
        layer.cornerRadius = OverviewSectionView.cardRadius
        layer.cornerCurve = .continuous
        clipsToBounds = true
        isLayoutMarginsRelativeArrangement = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            let ring = Theme.surface.resolvedColor(with: self.traitCollection).cgColor
            self.rankBadges.forEach { $0.layer.borderColor = ring }
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setPerformers(_ performers: [ExerciseOverview.Performer]) {
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        rankBadges = []
        guard !performers.isEmpty else {
            let label = UILabel()
            label.text = AppLanguage.text("No recorded performance data yet.")
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.textColor = .secondaryLabel
            label.textAlignment = .center
            label.heightAnchor.constraint(equalToConstant: 72).isActive = true
            addArrangedSubview(label)
            return
        }
        for (index, performer) in performers.enumerated() {
            if index > 0 { addArrangedSubview(Self.divider()) }
            addArrangedSubview(row(performer, rank: performer.rank ?? index + 1))
        }
    }

    /// A hairline that starts under the name, at the same inset as the
    /// history list's hairlines.
    private static func divider() -> UIView {
        let divider = UIView()
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        divider.addSubview(line)
        NSLayoutConstraint.activate([
            divider.hairlineHeight(),
            line.topAnchor.constraint(equalTo: divider.topAnchor),
            line.bottomAnchor.constraint(equalTo: divider.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: divider.leadingAnchor, constant: 14 + avatarSize + 12),
            line.trailingAnchor.constraint(equalTo: divider.trailingAnchor),
        ])
        return divider
    }

    private static func rankColor(_ rank: Int) -> UIColor? {
        switch rank {
        case 1: .systemOrange
        case 2: .systemBlue
        case 3: .systemPurple
        default: nil
        }
    }

    private func row(_ performer: ExerciseOverview.Performer, rank: Int) -> UIView {
        let view = UIView()

        // The rank sits on the avatar's corner: medal colors for the podium,
        // a quiet number for everyone else.
        let rankLabel = UILabel()
        rankLabel.text = "\(rank)"
        rankLabel.font = .roundedDigits(11, .bold)
        rankLabel.textAlignment = .center
        rankLabel.layer.cornerRadius = 10
        rankLabel.layer.borderWidth = 2
        rankLabel.layer.borderColor = Theme.surface.resolvedColor(with: traitCollection).cgColor
        rankLabel.clipsToBounds = true
        rankLabel.translatesAutoresizingMaskIntoConstraints = false
        rankBadges.append(rankLabel)
        if let color = Self.rankColor(rank) {
            rankLabel.textColor = .white
            rankLabel.backgroundColor = color
        } else {
            rankLabel.textColor = .secondaryLabel
            rankLabel.backgroundColor = Theme.controlSurface
        }

        let avatar = UIImageView()
        avatar.backgroundColor = Theme.secondarySurface
        avatar.layer.cornerRadius = Self.avatarSize / 2
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        let initials = UILabel()
        initials.text = Self.initials(performer.userName)
        initials.font = HistoryChartView.rounded(14, .semibold)
        initials.textColor = .secondaryLabel
        initials.textAlignment = .center
        initials.translatesAutoresizingMaskIntoConstraints = false
        avatar.addSubview(initials)
        if let string = performer.userImageUrl, let url = URL(string: string) {
            Self.loadAvatar(url) { [weak avatar, weak initials] image in
                guard let image else { return }
                avatar?.image = image
                initials?.isHidden = true
            }
        }

        let name = UILabel()
        name.text = performer.userName
        name.font = HistoryChartView.rounded(15, .semibold)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.setContentHuggingPriority(.required, for: .horizontal)
        let nameRow = UIStackView(arrangedSubviews: [name])
        nameRow.spacing = 6
        nameRow.alignment = .center
        if performer.isSelf == true {
            let you = PaddedLabel(insets: UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6))
            you.text = "You"
            you.font = HistoryChartView.rounded(11, .bold)
            you.textColor = Theme.sgymAccent
            you.backgroundColor = Theme.sgymAccentBackground
            you.layer.cornerRadius = 8
            you.layer.cornerCurve = .continuous
            you.clipsToBounds = true
            you.setContentCompressionResistancePriority(.required, for: .horizontal)
            nameRow.addArrangedSubview(you)
        }
        // Keeps the name and tag together on the leading side.
        nameRow.addArrangedSubview(UIView())

        let performance = UILabel()
        performance.attributedText = Self.performance(performer)
        performance.textAlignment = .right
        let date = UILabel()
        let seconds = performer.performedAt < 1_000_000_000_000 ? performer.performedAt : performer.performedAt / 1000
        date.text = Self.dateFormatter.string(from: Date(timeIntervalSince1970: seconds))
        date.font = HistoryChartView.rounded(12, .medium)
        date.textColor = .secondaryLabel
        date.textAlignment = .right
        let trailing = UIStackView(arrangedSubviews: [performance, date])
        trailing.axis = .vertical
        trailing.alignment = .trailing
        trailing.spacing = 1
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
        trailing.setContentHuggingPriority(.required, for: .horizontal)

        let avatarHolder = UIView()
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatarHolder.addSubview(avatar)
        avatarHolder.addSubview(rankLabel)
        let stack = UIStackView(arrangedSubviews: [avatarHolder, nameRow, trailing])
        stack.spacing = 12
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            avatarHolder.widthAnchor.constraint(equalToConstant: Self.avatarSize),
            avatarHolder.heightAnchor.constraint(equalToConstant: Self.avatarSize),
            avatar.topAnchor.constraint(equalTo: avatarHolder.topAnchor),
            avatar.bottomAnchor.constraint(equalTo: avatarHolder.bottomAnchor),
            avatar.leadingAnchor.constraint(equalTo: avatarHolder.leadingAnchor),
            avatar.trailingAnchor.constraint(equalTo: avatarHolder.trailingAnchor),
            rankLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 20),
            rankLabel.heightAnchor.constraint(equalToConstant: 20),
            rankLabel.trailingAnchor.constraint(equalTo: avatarHolder.trailingAnchor, constant: 5),
            rankLabel.bottomAnchor.constraint(equalTo: avatarHolder.bottomAnchor, constant: 4),
            initials.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
            initials.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
        ])
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Rank \(rank), \(performer.userName)\(performer.isSelf == true ? ", you" : ""), \(performer.label)"
        guard performer.isSelf != true else { return view }
        // Other athletes open their profile, with a highlight while pressed.
        let control = PressableRow()
        control.pin(view)
        view.isUserInteractionEnabled = false
        control.isAccessibilityElement = true
        control.accessibilityLabel = view.accessibilityLabel
        control.accessibilityTraits = .button
        control.accessibilityHint = AppLanguage.text("Opens their profile")
        control.addAction(UIAction { [weak self] _ in self?.onSelect?(performer) }, for: .touchUpInside)
        return control
    }

    private static func performance(_ performer: ExerciseOverview.Performer) -> NSAttributedString {
        let font = HistoryChartView.rounded(15, .semibold)
        let strong: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
        let dim: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label.withAlphaComponent(0.52)]
        if performer.kind == "strength", let reps = performer.reps, let weight = performer.weightLb {
            let text = NSMutableAttributedString(string: Format.load(reps), attributes: strong)
            text.append(NSAttributedString(string: " @ ", attributes: dim))
            text.append(NSAttributedString(string: WeightUnit.value(weight), attributes: strong))
            text.append(NSAttributedString(string: " \(WeightUnit.current.rawValue)", attributes: dim))
            return text
        }
        return NSAttributedString(string: performer.label, attributes: strong)
    }

    private static func initials(_ name: String) -> String {
        ProfileAvatar.initials(name)
    }

    private static func loadAvatar(_ url: URL, completion: @escaping (UIImage?) -> Void) {
        ProfileAvatar.load(url, completion: completion)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}

/// A leaderboard row that dims while pressed.
private final class PressableRow: UIControl {
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.backgroundColor = self.isHighlighted ? UIColor.label.withAlphaComponent(0.06) : .clear
            }
        }
    }
}

/// A label with padding, for small badges and value pills.
final class PaddedLabel: UILabel {
    var insets: UIEdgeInsets

    init(insets: UIEdgeInsets) {
        self.insets = insets
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }
}

// MARK: - Suggested set beam

/// SGym's `SuggestedSetBeam`: a colorful border light that circles the
/// suggested set. One Core Animation rotation, so it costs no main-thread work.
final class SuggestedBeamView: UIView {
    private let container = CALayer()
    private let gradient = CAGradientLayer()
    private let glowContainer = CALayer()
    private let glowGradient = CAGradientLayer()
    private let borderMask = CAShapeLayer()
    private let glowMask = CAShapeLayer()
    private let hairline = CAShapeLayer()
    /// Clips everything to the row's outline, like SGym's `strokeBorder` +
    /// `clipShape`: the glow lives inside the card, so no edge or corner of
    /// the row can crop it.
    private let outline = CAShapeLayer()
    /// The moving light plays briefly when a suggestion appears, then settles
    /// into a quiet, stable outline so it stops pulling focus while editing.
    private var isFlashing = false
    private var settleWork: DispatchWorkItem?
    private var hasAppeared = false
    private static let borderOpacity: Float = 0.75
    private static let glowOpacity: Float = 0.22
    private static let flashLength: TimeInterval = 7.2
    /// Follows the row's shape: 24 pt all round, tighter at the bottom when open.
    var radii: (top: CGFloat, bottom: CGFloat) = (24, 24) {
        didSet { setNeedsLayout() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let colors: [UIColor] = [
            .clear, .clear,
            UIColor(red: 0.16, green: 0.55, blue: 1, alpha: 1),
            UIColor(red: 0.2, green: 0.78, blue: 0.31, alpha: 1),
            UIColor(red: 0.39, green: 0.27, blue: 1, alpha: 1),
            UIColor(red: 0.94, green: 0.2, blue: 0.71, alpha: 1),
            UIColor(red: 1, green: 0.47, blue: 0.16, alpha: 1),
            .clear,
        ]
        for layer in [gradient, glowGradient] {
            layer.type = .conic
            layer.startPoint = CGPoint(x: 0.5, y: 0.5)
            layer.endPoint = CGPoint(x: 0.5, y: 0)
            layer.colors = colors.map(\.cgColor)
            layer.locations = [0, 0.3, 0.42, 0.55, 0.66, 0.76, 0.86, 0.95]
        }
        hairline.fillColor = nil
        hairline.lineWidth = 1
        layer.addSublayer(hairline)
        borderMask.fillColor = nil
        borderMask.strokeColor = UIColor.black.cgColor
        borderMask.lineWidth = 1.5
        glowMask.fillColor = nil
        glowMask.strokeColor = UIColor.black.cgColor
        // A soft inner haze: a thin core (3 pt inside the outline, since the
        // stroke is centred on the edge) feathered by a wide blur.
        glowMask.lineWidth = 6
        glowMask.shadowColor = UIColor.black.cgColor
        glowMask.shadowOpacity = 1
        glowMask.shadowRadius = 8
        glowMask.shadowOffset = .zero
        glowContainer.mask = glowMask
        glowContainer.opacity = 0
        glowContainer.addSublayer(glowGradient)
        container.mask = borderMask
        container.opacity = 0
        container.addSublayer(gradient)
        layer.addSublayer(glowContainer)
        layer.addSublayer(container)
        outline.fillColor = UIColor.black.cgColor
        layer.mask = outline
        NotificationCenter.default.addObserver(self, selector: #selector(updateAnimation), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateAnimation), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let animation = inheritedAnimation(forKey: "path")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The border and hairline sit just inside the edge; the glow is
        // centred on the edge itself and the outline clips its outer half.
        let inset = UnevenRoundedView.path(in: bounds.insetBy(dx: 0.75, dy: 0.75), top: radii.top - 0.75, bottom: radii.bottom - 0.75)
        let edge = UnevenRoundedView.path(in: bounds, top: radii.top, bottom: radii.bottom)
        for layer in [container, glowContainer, outline] { layer.frame = bounds }
        for shape in [borderMask, hairline] {
            shape.setPath(inset, animation: animation?.copy() as? CABasicAnimation)
        }
        for shape in [glowMask, outline] {
            shape.setPath(edge, animation: animation?.copy() as? CABasicAnimation)
        }
        // The settled outline: a calm tint of the suggestion blue.
        hairline.strokeColor = UIColor.systemBlue.withAlphaComponent(0.35).resolvedColor(with: traitCollection).cgColor
        // A square larger than the row, so it covers the border while it spins.
        let side = hypot(bounds.width, bounds.height)
        let square = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        gradient.frame = square
        glowGradient.frame = square
        CATransaction.commit()
        updateAnimation()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, !hasAppeared {
            hasAppeared = true
            flash()
        }
        updateAnimation()
    }

    /// Plays the light around the border, then fades it to the quiet outline.
    /// With Reduce Motion the outline shows on its own.
    func flash() {
        settleWork?.cancel()
        guard !UIAccessibility.isReduceMotionEnabled else {
            settle(animated: false)
            return
        }
        isFlashing = true
        for layer in [container, glowContainer] { layer.removeAnimation(forKey: "settle") }
        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = container.presentation()?.opacity ?? 0
        fadeIn.duration = 0.25
        container.add(fadeIn, forKey: "appear")
        let glowIn = CABasicAnimation(keyPath: "opacity")
        glowIn.fromValue = glowContainer.presentation()?.opacity ?? 0
        glowIn.duration = 0.25
        glowContainer.add(glowIn, forKey: "appear")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.opacity = Self.borderOpacity
        glowContainer.opacity = Self.glowOpacity
        CATransaction.commit()
        updateAnimation()
        let work = DispatchWorkItem { [weak self] in self?.settle(animated: true) }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.flashLength, execute: work)
    }

    private func settle(animated: Bool) {
        isFlashing = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, !self.isFlashing else { return }
            self.updateAnimation()
        }
        for layer in [container, glowContainer] {
            if animated {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
                fade.toValue = 0
                fade.duration = 0.8
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(fade, forKey: "settle")
            }
            layer.opacity = 0
        }
        CATransaction.commit()
    }

    @objc private func updateAnimation() {
        let animate = isFlashing && window != nil && !UIAccessibility.isReduceMotionEnabled && bounds.width > 0
        for layer in [gradient, glowGradient] {
            if animate {
                guard layer.animation(forKey: "spin") == nil else { continue }
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = 0
                spin.toValue = 2 * Double.pi
                spin.duration = 12
                spin.repeatCount = .infinity
                layer.add(spin, forKey: "spin")
            } else {
                layer.removeAnimation(forKey: "spin")
            }
        }
    }
}

/// The round glass + shown beside a set lifted out of "Previously". A ring
/// around it fills as the set is slid toward it; a full ring adds the set.
final class CopyPlusView: UIView {
    /// As tall as a lifted chip, so the two line up.
    static let size: CGFloat = 40
    private static let lineWidth: CGFloat = 3
    private let glass = GlassBackgroundView(shape: .circle)
    private let icon = UIImageView()
    private let track = CAShapeLayer()
    private let ring = CAShapeLayer()

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.size, height: Self.size))
        isUserInteractionEnabled = false
        glass.frame = bounds
        addSubview(glass)
        icon.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))
        icon.contentMode = .center
        icon.frame = bounds
        addSubview(icon)
        // The ring runs just inside the glass edge, concentric with it.
        let circle = UIBezierPath(arcCenter: CGPoint(x: bounds.midX, y: bounds.midY),
                                  radius: Self.size / 2 - Self.lineWidth / 2 - 1.5,
                                  startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true)
        for layer in [track, ring] {
            layer.path = circle.cgPath
            layer.fillColor = nil
            layer.lineWidth = Self.lineWidth
            layer.lineCap = .round
            self.layer.addSublayer(layer)
        }
        ring.strokeEnd = 0
        applyColors()
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 4)
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyColors()
    }

    /// The set row's value color, so the ring reads as part of the chip.
    private func applyColors() {
        let accent = UIColor.fitnessRulerAccent.resolvedColor(with: traitCollection)
        icon.tintColor = accent
        track.strokeColor = accent.withAlphaComponent(0.14).cgColor
        ring.strokeColor = accent.cgColor
    }

    /// Pops in beside the chip.
    func appear() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        alpha = 0
        transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        UIView.animate(springDuration: 0.3, bounce: 0.35, options: [.allowUserInteraction]) {
            self.alpha = 1
            self.transform = .identity
        }
    }

    /// Fills the ring to `progress` (0...1); the + swells a little with it.
    func setProgress(_ progress: CGFloat, animated: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        if animated { CATransaction.setAnimationDuration(0.2) }
        ring.strokeEnd = progress
        CATransaction.commit()
        let scale = 1 + 0.1 * progress
        icon.transform = CGAffineTransform(scaleX: scale, y: scale)
    }

    /// Full ring: the + turns into a check with a quick pop.
    func confirm() {
        setProgress(1)
        icon.image = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        transform = CGAffineTransform(scaleX: 1.14, y: 1.14)
        UIView.animate(springDuration: 0.3, bounce: 0.4) { self.transform = .identity }
    }
}

/// A set lifted out of "Previously" as a small Liquid Glass card.
final class CopyChipView: UIView {
    let content: UIView

    /// Row pill height (34) over held pill height (28).
    static let rowScale: CGFloat = 34 / 28
    static let padding: CGFloat = 5
    /// The row pills' 12pt corners, as they look scaled down.
    private static let pillRadius: CGFloat = 12 / rowScale
    /// Concentric with the pills inside it.
    static let cornerRadius = pillRadius + padding

    init(set: HistorySet, kind: String) {
        content = Self.makeContent(set, kind: kind)
        let glass = GlassBackgroundView(shape: .rounded(Self.cornerRadius))
        // Lay the values out at full size, then scale them for the held chip.
        let fitted = content.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let full = CGSize(width: ceil(fitted.width), height: max(34, ceil(fitted.height)))
        let inner = CGSize(width: full.width / Self.rowScale, height: full.height / Self.rowScale)
        let size = CGSize(width: ceil(inner.width + Self.padding * 2), height: ceil(inner.height + Self.padding * 2))
        super.init(frame: CGRect(origin: .zero, size: size))
        isUserInteractionEnabled = false
        glass.frame = bounds
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(glass)
        content.translatesAutoresizingMaskIntoConstraints = true
        content.bounds = CGRect(origin: .zero, size: full)
        content.layoutIfNeeded()
        content.transform = CGAffineTransform(scaleX: 1 / Self.rowScale, y: 1 / Self.rowScale)
        content.center = CGPoint(x: size.width / 2, y: size.height / 2)
        addSubview(content)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 4)
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Tinted values and separators for the held chip.
    private static func makeContent(_ set: HistorySet, kind: String) -> UIView {
        let summary = SetSummary([set.summarySet])
        guard kind == "strength" else {
            let label = UILabel()
            label.attributedText = summary.attributedText(font: SetRowView.valueFont, color: .fitnessRulerAccent)
            return label
        }
        func pill(_ text: String) -> UILabel {
            let pill = PaddedLabel(insets: UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10))
            pill.text = text
            pill.font = SetRowView.valueFont
            pill.textAlignment = .center
            pill.textColor = .fitnessRulerAccent
            pill.backgroundColor = UIColor.fitnessRulerAccent.withAlphaComponent(0.1)
            pill.layer.cornerRadius = 12
            pill.layer.cornerCurve = .continuous
            pill.clipsToBounds = true
            pill.heightAnchor.constraint(equalToConstant: 34).isActive = true
            return pill
        }
        func text(_ string: String) -> UILabel {
            let label = UILabel()
            label.text = string
            label.font = SetRowView.textFont
            label.textColor = .secondaryLabel
            return label
        }
        let parts: [UIView] = summary.entries.flatMap(\.runs).map { run in
            let value = run.text.trimmingCharacters(in: .whitespaces)
            return run.isValue ? pill(value) : text(value)
        }
        let stack = UIStackView(arrangedSubviews: parts)
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 4
        return stack
    }
}
