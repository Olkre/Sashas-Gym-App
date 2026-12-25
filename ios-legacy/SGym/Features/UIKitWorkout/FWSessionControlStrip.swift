// Reused from ios/FastGym/SessionControlStrip.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// Live workout controls under the title, ported from the main app's
/// `WorkoutSessionControlStrip`: a break timer, start time with elapsed
/// time, and End Session (tap once, then Confirm).
final class FWSessionControlStrip: UIView {
    static let height: CGFloat = 65
    var breakDuration: TimeInterval { store?.viewModel.breakDurationSeconds ?? 180 }

    private static let breakTint = UIColor(red: 0.157, green: 0.639, blue: 1, alpha: 1)
    private static let endTint = UIColor(red: 0.969, green: 0, blue: 0.145, alpha: 1)
    private static let startedTint = UIColor(red: 0.757, green: 0.427, blue: 0, alpha: 1)

    /// Called when End Session is confirmed.
    var onFinish: (() -> Void)?
    /// Called when the start time is tapped, with the current start.
    var onEditStartTime: ((Date) -> Void)?
    /// Owns the break timer, which the exercise page shares.
    weak var store: NativeWorkoutAdapter? {
        didSet { update(now: Date()) }
    }

    private let breakTile = FWTile()
    private let elapsedTile = FWTile()
    private let endTile = FWTile()
    private var breakEnd: Date? { store?.breakEnd }
    private var notifiedBreakEnd: Date?
    private var confirmingEnd = false
    private var confirmReset: DispatchWorkItem?
    private var startedAt: Date?

    private static let startFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mma"
        formatter.amSymbol = "AM"
        formatter.pmSymbol = "PM"
        return formatter
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let stack = UIStackView(arrangedSubviews: [breakTile, elapsedTile, endTile])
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
            elapsedTile.widthAnchor.constraint(equalToConstant: 146),
            breakTile.widthAnchor.constraint(equalTo: endTile.widthAnchor),
        ])

        elapsedTile.secondary.font = FWTile.titleFont
        elapsedTile.primary.font = FWTile.valueFont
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
        NotificationCenter.default.addObserver(self, selector: #selector(breakChanged), name: NativeWorkoutAdapter.breakDidChange, object: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    @objc private func breakChanged() {
        animateChange(of: breakTile)
    }

    /// Refreshes the clocks; call once a second.
    func update(startedAt milliseconds: Double?, now: Date = Date()) {
        startedAt = milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) }
        update(now: now)
    }

    private func update(now: Date) {
        // Break timer.
        if let breakEnd {
            let remaining = breakEnd.timeIntervalSince(now)
            breakTile.showValue(
                Self.breakText(remaining),
                color: remaining < 0 ? Self.endTint : Self.breakTint,
                caption: "Reset"
            )
            breakTile.accessibilityLabel = "Reset break timer"
            breakTile.accessibilityValue = remaining < 0 ? "Over by \(Self.breakText(-remaining))" : "\(Self.breakText(remaining)) left"
            // Once per break, and only when it ends while on screen.
            if remaining <= 0, remaining > -1.5, notifiedBreakEnd != breakEnd, window != nil {
                notifiedBreakEnd = breakEnd
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        } else {
            breakTile.showIcon("play.circle.fill", color: Self.breakTint, caption: "\(NativeWorkoutAdapter.breakDurationText(breakDuration)) break")
            breakTile.accessibilityLabel = "Start \(NativeWorkoutAdapter.breakDurationText(breakDuration)) break"
            breakTile.accessibilityValue = nil
        }

        // Start time and elapsed time.
        let started = startedAt.map { "Started \(Self.startFormatter.string(from: $0))" } ?? "Started --"
        elapsedTile.secondary.text = started
        elapsedTile.secondary.textColor = Self.startedTint
        let elapsed = Self.elapsedText(startedAt.map { now.timeIntervalSince($0) } ?? 0)
        elapsedTile.primary.text = elapsed
        elapsedTile.accessibilityLabel = "\(started), \(elapsed)"
        elapsedTile.accessibilityHint = "Change session start time"

        // End Session.
        endTile.showIcon(
            confirmingEnd ? "checkmark.circle.fill" : "stop.circle.fill",
            color: Self.endTint,
            caption: confirmingEnd ? "Confirm" : "End Session"
        )
        endTile.backgroundColor = confirmingEnd
            ? Self.endTint.withAlphaComponent(0.12)
            : .secondarySystemGroupedBackground
        endTile.accessibilityLabel = confirmingEnd ? "Confirm ending session" : "End session"
        endTile.accessibilityHint = confirmingEnd ? "Tap again to end this session" : "Double tap, then confirm"
    }

    private func toggleBreak() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        store?.toggleBreak()
    }

    private func breakLengthMenu() -> UIMenu {
        let current = breakDuration
        let actions = NativeWorkoutAdapter.breakDurationChoices.map { duration in
            UIAction(
                title: NativeWorkoutAdapter.breakDurationText(duration),
                state: abs(duration - current) < 1 ? .on : .off
            ) { [weak self] _ in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                self?.store?.startBreak(duration: duration)
            }
        }
        return UIMenu(title: "Break length", children: actions)
    }

    private func endTapped() {
        if confirmingEnd {
            confirmReset?.cancel()
            confirmingEnd = false
            update(now: Date())
            onFinish?()
            return
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        confirmingEnd = true
        animateChange(of: endTile)
        // Back to "End Session" if the confirmation isn't tapped.
        let reset = DispatchWorkItem { [weak self] in
            guard let self, self.confirmingEnd else { return }
            self.confirmingEnd = false
            self.animateChange(of: self.endTile)
        }
        confirmReset?.cancel()
        confirmReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: reset)
    }

    private func animateChange(of tile: FWTile) {
        // Starting a break or asking to confirm moves the content up;
        // going back to idle moves it down.
        let forward = tile === breakTile ? breakEnd != nil : confirmingEnd
        let flash = tile === breakTile && forward ? Self.breakTint : nil
        tile.transitionContent(forward: forward, flash: flash) {
            self.update(now: Date())
        }
    }

    private static func breakText(_ interval: TimeInterval) -> String {
        let total = Int(abs(interval).rounded(.down))
        return "\(interval < 0 ? "-" : "")\(total / 60):\(String(format: "%02d", total % 60))"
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
private final class FWTile: UIControl {
    static let titleFont = fwRounded(13.5, .semibold)
    static let valueFont = fwRounded(20, .bold)

    let primary = UILabel()
    let secondary = UILabel()
    private let icon = UIImageView()
    private let stack = UIStackView()

    static func fwRounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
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
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.74
            label.numberOfLines = 1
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
            heightAnchor.constraint(equalToConstant: FWSessionControlStrip.height),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        nil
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
        primary.font = .fwRoundedDigits(20, .bold)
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

    /// Swaps the tile's content: the old content shrinks and slides out
    /// while the new content springs in from the other side, with an
    /// optional tint wash over the tile. Reduce Motion gets a short crossfade.
    func transitionContent(forward: Bool, flash: UIColor?, changes: @escaping () -> Void) {
        guard window != nil else {
            changes()
            return
        }
        if UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: self, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction], animations: changes)
            return
        }

        // Settle any transition still running so rapid taps start cleanly.
        outgoing?.removeFromSuperview()
        stack.layer.removeAllAnimations()
        stack.transform = .identity
        stack.alpha = 1

        let snapshot = stack.snapshotView(afterScreenUpdates: false)
        if let snapshot {
            snapshot.frame = stack.frame
            snapshot.isUserInteractionEnabled = false
            addSubview(snapshot)
            outgoing = snapshot
        }

        changes()
        layoutIfNeeded()

        let shift: CGFloat = (forward ? -1 : 1) * 16
        let shrink = CGAffineTransform(scaleX: 0.78, y: 0.78)
        stack.alpha = 0
        stack.transform = shrink.translatedBy(x: 0, y: -shift / 0.78)

        if let snapshot {
            UIView.animate(withDuration: 0.14, delay: 0, options: [.curveEaseIn, .allowUserInteraction]) {
                snapshot.alpha = 0
                snapshot.transform = shrink.translatedBy(x: 0, y: shift / 0.78)
            } completion: { _ in
                snapshot.removeFromSuperview()
            }
        }
        UIView.animate(springDuration: 0.42, bounce: 0.18, initialSpringVelocity: 0, delay: 0.08, options: [.allowUserInteraction]) {
            self.stack.alpha = 1
            self.stack.transform = .identity
        }

        if let flash {
            let base = backgroundColor
            UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.backgroundColor = flash.withAlphaComponent(0.16)
            } completion: { _ in
                UIView.animate(withDuration: 0.5, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                    self.backgroundColor = base
                }
            }
        }
    }

    private func arrange(_ views: [UIView]) {
        guard stack.arrangedSubviews != views else { return }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        views.forEach(stack.addArrangedSubview)
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
            }
        }
    }
}
