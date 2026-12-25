import UIKit

/// Live workout controls under the title, ported from the main app's
/// `WorkoutSessionControlStrip`: a break timer, start time with elapsed
/// time, and End Session (tap once, then Confirm).
final class SessionControlStrip: UIView {
    static let height: CGFloat = 65
    static var breakDuration: TimeInterval { GymStore.breakDuration }

    static let breakTint = UIColor(red: 0.157, green: 0.639, blue: 1, alpha: 1)
    static let endTint = UIColor(red: 0.969, green: 0, blue: 0.145, alpha: 1)
    static let startedTint = UIColor(red: 0.757, green: 0.427, blue: 0, alpha: 1)

    /// Called when End Session is confirmed.
    var onFinish: (() -> Void)?
    /// Called when the start time is tapped, with the current start.
    var onEditStartTime: ((Date) -> Void)?
    /// Owns the break timer, which the exercise page shares.
    weak var store: GymStore? {
        didSet { update(now: Date()) }
    }

    private let breakTile = ControlTile()
    private let elapsedTile = ControlTile()
    private let endTile = ControlTile()
    private let stack = UIStackView()
    private var inlineWidths: [NSLayoutConstraint] = []
    private var breakEnd: Date? { store?.breakEnd }
    private var notifiedBreakEnd: Date?
    private var confirmingEnd = false
    private var isFinishing = false
    private var confirmReset: DispatchWorkItem?
    private var startedAt: Date?
    private var hasExercises = false
    private var sessionID: String?

    static let startFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mma"
        formatter.amSymbol = "AM"
        formatter.pmSymbol = "PM"
        return formatter
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        [breakTile, elapsedTile, endTile].forEach(stack.addArrangedSubview)
        stack.axis = .horizontal
        stack.spacing = 4
        stack.distribution = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        inlineWidths = [
            elapsedTile.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.38),
            breakTile.widthAnchor.constraint(equalTo: endTile.widthAnchor),
        ]
        NSLayoutConstraint.activate(inlineWidths)
        elapsedTile.isAccessibilityElement = true

        breakTile.addAction(UIAction { [weak self] _ in self?.toggleBreak() }, for: .touchUpInside)
        // Long-press picks a different break length.
        breakTile.menuProvider = { [weak self] in self?.breakLengthMenu() }
        endTile.addAction(UIAction { [weak self] _ in self?.endTapped() }, for: .touchUpInside)
        elapsedTile.addAction(UIAction { [weak self] _ in
            guard let self, let startedAt = self.startedAt else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            self.onEditStartTime?(startedAt)
        }, for: .touchUpInside)
        update(now: Date())
        NotificationCenter.default.addObserver(self, selector: #selector(breakChanged), name: GymStore.breakDidChange, object: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func fittingHeight(width: CGFloat, traits: UITraitCollection) -> CGFloat {
        let stacked = traits.preferredContentSizeCategory.isAccessibilityCategory
        if stacked != (stack.axis == .vertical) {
            NSLayoutConstraint.deactivate(inlineWidths)
            stack.axis = stacked ? .vertical : .horizontal
            if !stacked { NSLayoutConstraint.activate(inlineWidths) }
        }
        for tile in [breakTile, elapsedTile, endTile] { tile.updateTypography(traits: traits) }
        guard width > 0 else { return Self.height }
        return ceil(stack.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height)
    }

    @objc private func breakChanged() {
        animateChange(of: breakTile)
    }

    /// Refreshes the clocks; call once a second.
    func update(startedAt milliseconds: Double?, hasExercises: Bool, sessionID: String?, now: Date = Date()) {
        if self.sessionID != sessionID {
            self.sessionID = sessionID
            confirmingEnd = false
            isFinishing = false
            confirmReset?.cancel()
        }
        startedAt = milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) }
        self.hasExercises = hasExercises
        update(now: now)
    }

    private func update(now: Date) {
        // Break timer.
        if let breakEnd {
            let remaining = breakEnd.timeIntervalSince(now)
            breakTile.showValue(
                Self.breakText(remaining),
                color: remaining < 0 ? Self.endTint : Self.breakTint,
                caption: AppLanguage.text("Reset")
            )
            breakTile.accessibilityLabel = AppLanguage.text("Reset break timer")
            breakTile.accessibilityValue = remaining < 0
                ? String(format: AppLanguage.text("Over by %@"), Self.breakText(-remaining))
                : String(format: AppLanguage.text("%@ left"), Self.breakText(remaining))
            // Once per break, and only when it ends while on screen.
            if remaining <= 0, remaining > -1.5, notifiedBreakEnd != breakEnd, window != nil {
                notifiedBreakEnd = breakEnd
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        } else {
            let duration = GymStore.breakDurationText(Self.breakDuration)
            breakTile.showIcon("play.circle.fill", color: Self.breakTint, caption: String(format: AppLanguage.text("%@ break"), duration))
            breakTile.accessibilityLabel = String(format: AppLanguage.text("Start %@ break"), duration)
            breakTile.accessibilityValue = nil
        }

        // Start time and elapsed time.
        let started = String(format: AppLanguage.text("Started %@"), startedAt.map { Self.startFormatter.string(from: $0) } ?? "--")
        elapsedTile.secondary.text = started
        elapsedTile.secondary.textColor = Self.startedTint
        let elapsed = Self.elapsedText(startedAt.map { now.timeIntervalSince($0) } ?? 0)
        elapsedTile.primary.text = elapsed
        elapsedTile.accessibilityLabel = "\(started), \(elapsed)"
        elapsedTile.accessibilityHint = AppLanguage.text("Change session start time")

        // End Session.
        let pendingCaption = hasExercises ? AppLanguage.text("Saving…") : AppLanguage.text("Removing…")
        endTile.showIcon(
            isFinishing ? "arrow.triangle.2.circlepath" : (confirmingEnd ? "checkmark.circle.fill" : (hasExercises ? "stop.circle.fill" : "xmark.circle.fill")),
            color: Self.endTint,
            caption: isFinishing ? pendingCaption : (confirmingEnd ? AppLanguage.text("Confirm") : (hasExercises ? AppLanguage.text("End Session") : AppLanguage.text("Cancel Session")))
        )
        endTile.isEnabled = !isFinishing
        endTile.backgroundColor = confirmingEnd || isFinishing
            ? Self.endTint.withAlphaComponent(0.12)
            : .secondarySystemGroupedBackground
        endTile.accessibilityLabel = isFinishing ? pendingCaption : AppLanguage.text(confirmingEnd ? (hasExercises ? "Confirm ending session" : "Confirm cancelling session") : (hasExercises ? "End Session" : "Cancel Session"))
        endTile.accessibilityHint = isFinishing ? AppLanguage.text("Please wait") : AppLanguage.text(confirmingEnd ? "Tap again to confirm" : "Double tap, then confirm")
    }

    private func toggleBreak() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        store?.toggleBreak()
    }

    private func breakLengthMenu() -> UIMenu {
        let current = Self.breakDuration
        let actions = GymStore.breakDurationChoices.map { duration in
            UIAction(
                title: GymStore.breakDurationText(duration),
                state: abs(duration - current) < 1 ? .on : .off
            ) { [weak self] _ in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                self?.store?.startBreak(duration: duration)
            }
        }
        return UIMenu(title: AppLanguage.text("Break length"), children: actions)
    }

    private func endTapped() {
        guard !isFinishing else { return }
        if confirmingEnd {
            confirmReset?.cancel()
            confirmingEnd = false
            isFinishing = true
            animateChange(of: endTile)
            onFinish?()
            return
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        confirmingEnd = true
        animateChange(of: endTile)
        // Back to the current session action if the confirmation isn't tapped.
        let reset = DispatchWorkItem { [weak self] in
            guard let self, self.confirmingEnd else { return }
            self.confirmingEnd = false
            self.animateChange(of: self.endTile)
        }
        confirmReset?.cancel()
        confirmReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: reset)
    }

    func finishFailed() {
        isFinishing = false
        confirmingEnd = false
        confirmReset?.cancel()
        animateChange(of: endTile)
    }

    private func animateChange(of tile: ControlTile) {
        tile.transitionContent(forward: tile === breakTile ? breakEnd != nil : (confirmingEnd || isFinishing), flash: nil) {
            self.update(now: Date())
        }
    }

    private static func breakText(_ interval: TimeInterval) -> String {
        BreakTimerButton.text(interval)
    }

    static func elapsedText(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int(max(0, seconds) / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        let minutesText = "\(minutes) \(minutes == 1 ? "min" : "mins")"
        guard hours > 0 else { return minutesText }
        return "\(hours) \(hours == 1 ? "hour" : "hours") \(minutesText)"
    }
}

/// One rounded control tile: an icon or value on top, a caption below.
final class ControlTile: UIControl {
    static let titleFont = rounded(13.5, .semibold)
    static let valueFont = rounded(20, .bold)

    let primary = UILabel()
    let secondary = UILabel()
    private let icon = UIImageView()
    private let stack = UIStackView()
    private var typographyCategory: UIContentSizeCategory?

    static func rounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button

        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        icon.contentMode = .center
        for label in [primary, secondary] {
            label.textAlignment = .center
            label.numberOfLines = 1
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.74
            label.textColor = .label
        }
        primary.font = Self.valueFont
        secondary.font = Self.titleFont

        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        // Elapsed tile: caption on top, value below. Others reorder in show*().
        stack.addArrangedSubview(secondary)
        stack.addArrangedSubview(primary)
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: SessionControlStrip.height),
            stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 8),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }

    func updateTypography(traits: UITraitCollection) {
        let category = traits.preferredContentSizeCategory
        guard category != typographyCategory else { return }
        typographyCategory = category
        primary.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: Self.valueFont, compatibleWith: traits)
        secondary.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: Self.titleFont, compatibleWith: traits)
        for label in [primary, secondary] {
            label.numberOfLines = category.isAccessibilityCategory ? 0 : 1
            label.adjustsFontSizeToFitWidth = !category.isAccessibilityCategory
            label.minimumScaleFactor = 0.74
        }
        stack.axis = category.isAccessibilityCategory && stack.arrangedSubviews.contains(icon) ? .horizontal : .vertical
        stack.spacing = stack.axis == .horizontal ? 12 : 4
    }

    /// Icon over a caption (break idle, End Session).
    func showIcon(_ symbol: String, color: UIColor, caption: String) {
        arrange([icon, secondary])
        icon.image = UIImage(systemName: symbol)
        icon.tintColor = color
        secondary.text = caption
        secondary.textColor = .label
    }

    /// A large value over a caption (running break timer).
    func showValue(_ value: String, color: UIColor, caption: String) {
        arrange([primary, secondary])
        primary.text = value
        primary.textColor = color
        secondary.text = caption
        secondary.textColor = .label
    }

    private var outgoing: UIView?

    /// When set, a long press shows this menu instead of tapping.
    var menuProvider: (() -> UIMenu?)? {
        didSet { isContextMenuInteractionEnabled = menuProvider != nil }
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let menuProvider else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in menuProvider() }
    }

    /// Update frequently used controls immediately so repeated taps stay responsive.
    func transitionContent(forward: Bool, flash: UIColor?, changes: @escaping () -> Void) {
        guard window != nil else {
            changes()
            return
        }
        // These controls are used throughout a workout; update immediately so
        // repeated taps never wait for a decorative transition to settle.
        outgoing?.removeFromSuperview()
        stack.layer.removeAllAnimations()
        stack.transform = .identity
        stack.alpha = 1
        changes()
    }

    private func arrange(_ views: [UIView]) {
        guard stack.arrangedSubviews != views else { return }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        views.forEach(stack.addArrangedSubview)
        stack.axis = typographyCategory?.isAccessibilityCategory == true && views.contains(icon) ? .horizontal : .vertical
        stack.spacing = stack.axis == .horizontal ? 12 : 4
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
            }
        }
    }
}
