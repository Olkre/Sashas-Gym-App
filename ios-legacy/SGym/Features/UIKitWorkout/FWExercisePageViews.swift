// Reused from ios/FastGym/ExercisePageViews.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

// UIKit ports of the pieces of SGym's exercise detail page
// (`DetailView`, `CurrentSessionDetailPage`, `PreviousEntriesSection`).

/// Liquid Glass on iOS 26, a tinted material before it. Purely decorative:
/// it never takes touches, so the control it sits in handles them.
final class FWGlassBackgroundView: UIView {
    enum Shape {
        case capsule
        case circle
        case rounded(CGFloat)
    }

    private let effectView = UIVisualEffectView(effect: nil)
    private let tintOverlay = UIView()
    private let shape: Shape

    init(shape: Shape, tint: UIColor? = nil, interactive: Bool = false) {
        self.shape = shape
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        effectView.frame = bounds
        effectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(effectView)
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect(style: .regular)
            effect.tintColor = tint
            effect.isInteractive = interactive
            effectView.effect = effect
            switch shape {
            case .capsule, .circle: effectView.cornerConfiguration = .capsule()
            case .rounded(let radius): effectView.cornerConfiguration = .corners(radius: .fixed(radius))
            }
        } else {
            effectView.effect = UIBlurEffect(style: .systemUltraThinMaterial)
            effectView.clipsToBounds = true
            tintOverlay.backgroundColor = tint
            tintOverlay.frame = effectView.contentView.bounds
            tintOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            effectView.contentView.addSubview(tintOverlay)
            effectView.layer.borderWidth = 0.8
            effectView.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
        }
    }

    required init?(coder: NSCoder) {
        nil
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
class FWPressableControl: UIControl {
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
    static func fwRoundedDigits(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
    }
}

// MARK: - Header

/// SGym's detail header: a 92 pt accent-tinted glass tile holding the icon,
/// then the exercise name in 34 pt rounded bold.
final class FWExerciseHeaderView: UIView {
    private let tile = UIView()
    private let iconView = UIImageView()
    private let nameLabel = UILabel()

    init(name: String, icon: FWExerciseIcon.Source, accent: UIColor) {
        super.init(frame: .zero)
        tile.translatesAutoresizingMaskIntoConstraints = false
        tile.backgroundColor = accent.withAlphaComponent(0.14)
        tile.layer.cornerRadius = 26
        tile.layer.cornerCurve = .continuous
        let glass = FWGlassBackgroundView(shape: .rounded(26), tint: accent.withAlphaComponent(0.2))
        glass.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(glass)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = accent
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .semibold)
        iconView.image = FWExerciseIcon.placeholder(for: icon)
        if case .remote(let url) = icon {
            FWExerciseIcon.load(url) { [weak iconView] image in
                if let image { iconView?.image = image }
            }
        }
        tile.addSubview(iconView)
        tile.isAccessibilityElement = false

        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.text = name
        nameLabel.font = FWHistoryChartView.fwRounded(34, .bold)
        nameLabel.textColor = .label
        nameLabel.numberOfLines = 2
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.72
        nameLabel.accessibilityTraits = .header
        addSubview(tile)
        addSubview(nameLabel)

        NSLayoutConstraint.activate([
            tile.topAnchor.constraint(equalTo: topAnchor),
            tile.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            tile.widthAnchor.constraint(equalToConstant: 92),
            tile.heightAnchor.constraint(equalToConstant: 92),
            glass.topAnchor.constraint(equalTo: tile.topAnchor),
            glass.leadingAnchor.constraint(equalTo: tile.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: tile.trailingAnchor),
            glass.bottomAnchor.constraint(equalTo: tile.bottomAnchor),
            iconView.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 64),
            iconView.heightAnchor.constraint(equalToConstant: 64),
            nameLabel.topAnchor.constraint(equalTo: tile.bottomAnchor, constant: 15),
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
final class FWBreakTimerButton: FWPressableControl {
    var store: NativeWorkoutAdapter? {
        didSet { refresh() }
    }

    private let icon = UIImageView()
    private let label = UILabel()
    private var ticker: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        pressedScale = 0.95
        pressedAlpha = 0.9
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        icon.contentMode = .center
        label.font = .fwRoundedDigits(15, .semibold)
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
        NotificationCenter.default.addObserver(self, selector: #selector(breakChanged), name: NativeWorkoutAdapter.breakDidChange, object: nil)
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

    private func refresh() {
        let end = store?.breakEnd
        let remaining = end.map { $0.timeIntervalSinceNow }
        let overdue = (remaining ?? 0) < 0
        icon.image = UIImage(systemName: end == nil ? "play.fill" : "timer")
        icon.tintColor = overdue ? .systemRed : FWTheme.breakTint
        label.textColor = overdue ? .systemRed : .label
        label.text = Self.text(remaining ?? (store?.viewModel.breakDurationSeconds ?? 180))
        accessibilityLabel = end == nil ? "Start \(NativeWorkoutAdapter.breakDurationText((store?.viewModel.breakDurationSeconds ?? 180))) break" : "Stop break timer"
        accessibilityValue = end == nil ? nil : label.text
        // Tick only while a break runs and the button is on screen.
        if end != nil, window != nil {
            if ticker == nil {
                let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                }
                timer.tolerance = 0.1
                RunLoop.main.add(timer, forMode: .common)
                ticker = timer
            }
        } else {
            ticker?.invalidate()
            ticker = nil
        }
    }

    private static func text(_ interval: TimeInterval) -> String {
        let total = Int(abs(interval).rounded(.down))
        return "\(interval < 0 ? "-" : "")\(total / 60):\(String(format: "%02d", total % 60))"
    }
}

/// A 44 pt glass circle with an SF Symbol, e.g. SGym's close X.
final class FWGlassCircleButton: FWPressableControl {
    init(symbol: String, label: String, pointSize: CGFloat = 15) {
        super.init(frame: .zero)
        pressedScale = 0.92
        let glass = FWGlassBackgroundView(shape: .circle, interactive: true)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)))
        icon.tintColor = .label
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 44),
            heightAnchor.constraint(equalToConstant: 44),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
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
final class FWGlassChipButton: FWPressableControl {
    let titleLabel = UILabel()

    init(title: String, symbol: String) {
        super.init(frame: .zero)
        pressedScale = 0.97
        let glass = FWGlassBackgroundView(shape: .capsule, interactive: true)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        let font = FWHistoryChartView.fwRounded(13, .semibold)
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: font)))
        icon.tintColor = .label
        titleLabel.text = title
        titleLabel.font = font
        titleLabel.textColor = .label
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

    required init?(coder: NSCoder) {
        nil
    }
}

// MARK: - Previously

/// SGym's empty chart state.
final class FWProgressEmptyStateView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        let badge = UIView()
        badge.backgroundColor = FWTheme.sgymAccent.withAlphaComponent(0.1)
        badge.layer.cornerRadius = 32
        badge.translatesAutoresizingMaskIntoConstraints = false
        let icon = UIImageView(image: UIImage(systemName: "chart.xyaxis.line", withConfiguration: UIImage.SymbolConfiguration(font: FWHistoryChartView.fwRounded(28, .medium))))
        icon.tintColor = FWTheme.sgymAccent
        icon.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(icon)
        let title = UILabel()
        title.text = "Your progress starts here"
        title.font = FWHistoryChartView.fwRounded(16, .semibold)
        title.textAlignment = .center
        let body = UILabel()
        body.text = "Previous set data will show up here after you log this exercise."
        body.font = FWHistoryChartView.fwRounded(14, .regular)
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
        accessibilityLabel = "Your progress starts here. Previous set data will show up here after you log this exercise."
    }

    required init?(coder: NSCoder) {
        nil
    }
}

/// SGym's `PreviousEntriesList`: earlier sessions, newest first. Starts with
/// five and grows by ten each time "Show more" is tapped.
final class FWPreviousEntriesListView: UIView {
    static let initialCount = 5
    static let pageSize = 10
    private let stack = UIStackView()
    private var sessions: [FWHistorySession] = []
    private var kind = "strength"
    private var visibleCount = FWPreviousEntriesListView.initialCount
    private var rendered: [FWHistorySession] = []
    private var renderedHasMore = false
    private var renderedDay: Int = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = FWTheme.surface
        layer.cornerRadius = 13.277
        layer.cornerCurve = .continuous
        clipsToBounds = true
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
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
    func setSessions(_ newestFirst: [FWHistorySession], kind: String) {
        sessions = newestFirst
        self.kind = kind
        render()
    }

    private func render() {
        let visible = Array(sessions.prefix(visibleCount))
        let hasMore = sessions.count > visible.count
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        guard visible != rendered || hasMore != renderedHasMore || day != renderedDay else { return }
        rendered = visible
        renderedHasMore = hasMore
        renderedDay = day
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
            divider.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            line.topAnchor.constraint(equalTo: divider.topAnchor),
            line.bottomAnchor.constraint(equalTo: divider.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: divider.leadingAnchor, constant: inset),
            line.trailingAnchor.constraint(equalTo: divider.trailingAnchor),
        ])
        return divider
    }

    private func showMoreButton() -> UIView {
        var config = UIButton.Configuration.plain()
        config.attributedTitle = AttributedString("Show more", attributes: AttributeContainer([.font: FWHistoryChartView.fwRounded(15, .semibold)]))
        config.baseForegroundColor = FWTheme.sgymAccent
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

    private func row(_ session: FWHistorySession, kind: String) -> UIView {
        let view = UIView()
        let date = UILabel()
        date.text = FWHistoryChartView.shortDate.string(from: session.date)
        date.font = .systemFont(ofSize: 13.7, weight: .medium)
        date.textColor = .secondaryLabel
        let summary = UILabel()
        summary.attributedText = Self.summary(session.sets, kind: kind)
        summary.adjustsFontSizeToFitWidth = true
        summary.minimumScaleFactor = 0.74
        summary.lineBreakMode = .byTruncatingTail
        summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let ago = UILabel()
        ago.text = Self.relative.localizedString(for: session.date, relativeTo: Date())
        ago.font = .systemFont(ofSize: 13.7, weight: .medium)
        ago.textColor = .secondaryLabel
        ago.setContentCompressionResistancePriority(.required, for: .horizontal)
        ago.setContentHuggingPriority(.required, for: .horizontal)
        for label in [date, summary, ago] {
            label.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(label)
        }
        NSLayoutConstraint.activate([
            view.heightAnchor.constraint(equalToConstant: 44),
            date.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            date.widthAnchor.constraint(equalToConstant: 52),
            date.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            summary.leadingAnchor.constraint(equalTo: date.trailingAnchor, constant: 12),
            summary.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            ago.leadingAnchor.constraint(greaterThanOrEqualTo: summary.trailingAnchor, constant: 12),
            ago.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            ago.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        view.isAccessibilityElement = true
        view.accessibilityLabel = [date.text, summary.attributedText?.string, ago.text].compactMap { $0 }.joined(separator: ", ")
        return view
    }

    /// "6@135lb, 8@135lb": numbers in the primary color, units dimmed, as SGym's
    /// `ExerciseSetSummaryText` draws them.
    static func summary(_ sets: [FWHistorySet], kind: String) -> NSAttributedString {
        let font = FWHistoryChartView.fwRounded(15, .semibold)
        let strong = UIColor.label
        let dim = UIColor.label.withAlphaComponent(0.35)
        let text = NSMutableAttributedString()
        for (index, set) in sets.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: ", ", attributes: [.font: font, .foregroundColor: dim])) }
            for (part, primary) in compactParts(set, kind: kind) {
                text.append(NSAttributedString(string: part, attributes: [.font: font, .foregroundColor: primary ? strong : dim]))
            }
        }
        return text
    }

    private static func compactParts(_ set: FWHistorySet, kind: String) -> [(String, Bool)] {
        switch kind {
        case "strength":
            [("\(Int(set.reps.rounded()))", true), ("@", false), (FWFormat.load(set.weight), true), ("lb", false)]
        default:
            FWHistoryChartView.parts(set, kind: kind)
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
final class FWOverviewSectionView: UIStackView {
    /// Corner radius of the cards in these sections.
    static let cardRadius: CGFloat = 20

    init(title: String, subtitle: String?, content: UIView) {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 10
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = FWHistoryChartView.fwRounded(17, .semibold)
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
final class FWMuscleActivationCardView: UIView {
    var gender: BodyMapGender = .male { didSet { canvas.gender = gender } }
    private let canvas = FWBodyMapCanvasView()
    private let emptyLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = FWTheme.surface
        layer.cornerRadius = FWOverviewSectionView.cardRadius
        layer.cornerCurve = .continuous
        canvas.translatesAutoresizingMaskIntoConstraints = false
        addSubview(canvas)
        emptyLabel.text = "No activation map yet"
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
        accessibilityLabel = "Muscle activation map"
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Percent per muscle name; the most-used muscle gets the strongest color.
    func setActivations(_ activations: [(name: String, percent: Double)]) {
        let strongest = max(activations.map(\.percent).max() ?? 0, 1)
        let usage = activations.map {
            FWMuscleUsage(name: $0.name, sets: 1, activationWeightedSets: 3 * $0.percent / strongest)
        }
        canvas.regions = FWWeeklyProgress.regions(from: usage)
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
final class FWLeaderboardView: UIStackView {
    private static let avatarSize: CGFloat = 40
    /// Rank badges, whose ring follows the card color in light and dark.
    private var rankBadges: [UILabel] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        backgroundColor = FWTheme.surface
        layer.cornerRadius = FWOverviewSectionView.cardRadius
        layer.cornerCurve = .continuous
        clipsToBounds = true
        isLayoutMarginsRelativeArrangement = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            let ring = FWTheme.surface.resolvedColor(with: self.traitCollection).cgColor
            self.rankBadges.forEach { $0.layer.borderColor = ring }
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setPerformers(_ performers: [FWExerciseOverview.Performer]) {
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        rankBadges = []
        guard !performers.isEmpty else {
            let label = UILabel()
            label.text = "No recorded performance data yet."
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
            divider.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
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

    private func row(_ performer: FWExerciseOverview.Performer, rank: Int) -> UIView {
        let view = UIView()

        // The rank sits on the avatar's corner: medal colors for the podium,
        // a quiet number for everyone else.
        let rankLabel = UILabel()
        rankLabel.text = "\(rank)"
        rankLabel.font = .fwRoundedDigits(11, .bold)
        rankLabel.textAlignment = .center
        rankLabel.layer.cornerRadius = 10
        rankLabel.layer.borderWidth = 2
        rankLabel.layer.borderColor = FWTheme.surface.resolvedColor(with: traitCollection).cgColor
        rankLabel.clipsToBounds = true
        rankLabel.translatesAutoresizingMaskIntoConstraints = false
        rankBadges.append(rankLabel)
        if let color = Self.rankColor(rank) {
            rankLabel.textColor = .white
            rankLabel.backgroundColor = color
        } else {
            rankLabel.textColor = .secondaryLabel
            rankLabel.backgroundColor = FWTheme.controlSurface
        }

        let avatar = UIImageView()
        avatar.backgroundColor = FWTheme.secondarySurface
        avatar.layer.cornerRadius = Self.avatarSize / 2
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        let initials = UILabel()
        initials.text = Self.initials(performer.userName)
        initials.font = FWHistoryChartView.fwRounded(14, .semibold)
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
        name.font = FWHistoryChartView.fwRounded(15, .semibold)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.setContentHuggingPriority(.required, for: .horizontal)
        let nameRow = UIStackView(arrangedSubviews: [name])
        nameRow.spacing = 6
        nameRow.alignment = .center
        if performer.isSelf == true {
            let you = FWPaddedLabel(insets: UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6))
            you.text = "You"
            you.font = FWHistoryChartView.fwRounded(11, .bold)
            you.textColor = FWTheme.sgymAccent
            you.backgroundColor = FWTheme.sgymAccentBackground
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
        date.font = FWHistoryChartView.fwRounded(12, .medium)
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
        return view
    }

    private static func performance(_ performer: FWExerciseOverview.Performer) -> NSAttributedString {
        let font = FWHistoryChartView.fwRounded(15, .semibold)
        let strong: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
        let dim: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label.withAlphaComponent(0.52)]
        if performer.kind == "strength", let reps = performer.reps, let weight = performer.weightLb {
            let text = NSMutableAttributedString(string: FWFormat.load(reps), attributes: strong)
            text.append(NSAttributedString(string: " @ ", attributes: dim))
            text.append(NSAttributedString(string: FWFormat.load(weight), attributes: strong))
            text.append(NSAttributedString(string: " lb", attributes: dim))
            return text
        }
        return NSAttributedString(string: performer.label, attributes: strong)
    }

    private static func initials(_ name: String) -> String {
        let text = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        return text.isEmpty ? "M" : text
    }

    private static let avatarCache = NSCache<NSURL, UIImage>()

    private static func loadAvatar(_ url: URL, completion: @escaping (UIImage?) -> Void) {
        if let cached = avatarCache.object(forKey: url as NSURL) {
            completion(cached)
            return
        }
        Task {
            // Decoding happens in the detached download task, off the main thread.
            let image = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let (data, response) = try? await URLSession.shared.data(from: url),
                      (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                return UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 120, height: 120))
            }.value
            if let image { avatarCache.setObject(image, forKey: url as NSURL) }
            completion(image)
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}

/// A label with padding, for small badges and value pills.
final class FWPaddedLabel: UILabel {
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
final class FWSuggestedBeamView: UIView {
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
        let inset = FWUnevenRoundedView.path(in: bounds.insetBy(dx: 0.75, dy: 0.75), top: radii.top - 0.75, bottom: radii.bottom - 0.75)
        let edge = FWUnevenRoundedView.path(in: bounds, top: radii.top, bottom: radii.bottom)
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
