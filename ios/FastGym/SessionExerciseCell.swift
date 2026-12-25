import UIKit

/// One exercise in the live workout: its own fully rounded card with the
/// exercise icon, name, logged sets, and a Liquid Glass button to open it.
final class SessionExerciseCell: UITableViewCell {
    static let rowHeight: CGFloat = 76
    private static let gap: CGFloat = 6
    /// The trash button is a wide pill.
    private static let trashWidth: CGFloat = 76
    private static let trashHeight: CGFloat = 52
    /// How far the card slides to reveal the trash button.
    private static let revealWidth: CGFloat = trashWidth + 10

    // The table rounds and clips the whole section; each card rounds itself instead.
    override class var layerClass: AnyClass { UnclippedLayer.self }

    private let card = ExerciseRowCard()
    private let trash = UIButton(type: .system)
    private var exerciseId: String?
    private var loggedSets: [HistorySet] = []
    private var plannedSets: [SuggestedSet] = []
    private var offset: CGFloat = 0
    private var panStart: CGFloat = 0
    private var trashWidthConstraint: NSLayoutConstraint?
    /// Past this point, letting go deletes the exercise.
    private var isArmed = false
    private let armFeedback = UIImpactFeedbackGenerator(style: .medium)
    var onOpen: (() -> Void)?
    var onRemove: (() -> Void)?
    /// Called when this row's trash button is revealed, so the list can close the others.
    var onReveal: (() -> Void)?
    var isRevealed: Bool { offset < 0 }

    func dissolve() -> Bool { ParticleDissolve.run(view: card) }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundConfiguration = .clear()
        selectionStyle = .none
        contentView.clipsToBounds = false

        card.translatesAutoresizingMaskIntoConstraints = false

        // Sits behind the card; the card slides left to reveal it.
        var trashConfiguration = UIButton.Configuration.filled()
        trashConfiguration.image = UIImage(systemName: "trash.fill")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        trashConfiguration.baseBackgroundColor = .systemRed
        trashConfiguration.baseForegroundColor = .white
        trashConfiguration.cornerStyle = .capsule
        trash.configuration = trashConfiguration
        trash.accessibilityLabel = "Remove"
        trash.alpha = 0
        trash.translatesAutoresizingMaskIntoConstraints = false
        trash.addAction(UIAction { [weak self] _ in self?.onRemove?() }, for: .touchUpInside)
        contentView.addSubview(trash)
        contentView.addSubview(card)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.delegate = self
        card.addGestureRecognizer(pan)
        card.addAction(UIAction { [weak self] _ in self?.cardTapped() }, for: .touchUpInside)

        let trashWidth = trash.widthAnchor.constraint(equalToConstant: Self.trashWidth)
        trashWidthConstraint = trashWidth
        NSLayoutConstraint.activate([
            trashWidth,
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Self.gap / 2),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Self.gap / 2),
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            trash.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            trash.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            trash.heightAnchor.constraint(equalToConstant: Self.trashHeight),
        ])
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: SessionExerciseCell, _) in
            cell.updateSummary()
        }
    }

    /// Match the rendered text width so wrapped sets get their full height
    /// while the catalog keeps its exact row sizes and fast scroll positioning.
    static func height(
        for exercise: SessionExercise, displayName: String? = nil, planned: [SuggestedSet] = [],
        cardWidth: CGFloat, traits: UITraitCollection = UITraitCollection(preferredContentSizeCategory: .large)
    ) -> CGFloat {
        let width = ExerciseRowCard.textWidth(cardWidth: cardWidth, traits: traits)
        let text = summary(
            loggedSummary(exercise.loggedSets.map(\.historySet), planned: planned),
            planned: SetSummary(planned.map(\.summarySet), collapse: true),
            font: ExerciseRowCard.subtitleFont(for: traits)
        )
        let title = NSAttributedString(
            string: displayName ?? exercise.name,
            attributes: [.font: ExerciseRowCard.titleFont(for: traits)]
        )
        let size = CGSize(width: width, height: .greatestFiniteMagnitude)
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let titleHeight = ceil(title.boundingRect(with: size, options: options, context: nil).height)
        let textHeight = ceil(text.boundingRect(with: size, options: options, context: nil).height)
        return max(rowHeight, titleHeight + ExerciseRowCard.textSpacing + textHeight + 2 * ExerciseRowCard.textPadding + gap)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        alpha = 1
        isArmed = false
        setOffset(0, animated: false)
    }

    func configure(_ exercise: SessionExercise, icon iconName: String?, displayName: String? = nil, planned: [SuggestedSet] = []) {
        if exerciseId != exercise.id { setOffset(0, animated: false) }
        exerciseId = exercise.id
        card.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Remove \(exercise.name)") { [weak self] _ in
                self?.onRemove?()
                return true
            },
        ]
        card.title.text = displayName ?? exercise.name
        loggedSets = exercise.loggedSets.map(\.historySet)
        plannedSets = planned
        updateSummary()
        card.setIcon(iconName, title: exercise.name, exerciseType: exercise.exerciseType, tint: ExerciseIcon.color(for: exercise.name))
    }

    private func updateSummary() {
        guard let title = card.title.text else { return }
        let logged = Self.loggedSummary(loggedSets, planned: plannedSets)
        let planned = SetSummary(plannedSets.map(\.summarySet), collapse: true)
        card.subtitle.attributedText = Self.summary(logged, planned: planned, font: ExerciseRowCard.subtitleFont(for: traitCollection))
        let targets = planned.entries.isEmpty ? nil : AppLanguage.text("Plan targets") + ": " + planned.accessibilityLabel
        card.accessibilityLabel = ([title, logged.accessibilityLabel, targets].compactMap { $0 })
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private static func loggedSummary(_ sets: [HistorySet], planned: [SuggestedSet]) -> SetSummary {
        SetSummary(sets.map(\.summarySet), empty: planned.isEmpty ? AppLanguage.text("No sets yet") : nil)
    }

    /// Logged sets followed by the remaining plan targets in the exercise accent.
    static func summary(_ sets: SetSummary, planned: SetSummary, font: UIFont) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: sets.attributedText(font: font))
        guard !planned.entries.isEmpty else { return result }
        if result.length > 0 { result.append(NSAttributedString(string: "  ", attributes: [.font: font])) }
        let tint = Theme.exerciseAccent
        let sparkle = UIImage(systemName: "sparkles", withConfiguration: UIImage.SymbolConfiguration(font: font))?
            .withTintColor(tint, renderingMode: .alwaysOriginal)
        if let sparkle {
            let attachment = NSTextAttachment(image: sparkle)
            attachment.bounds = CGRect(x: 0, y: font.descender + 1, width: sparkle.size.width, height: sparkle.size.height)
            result.append(NSAttributedString(attachment: attachment))
            result.append(NSAttributedString(string: "\u{00A0}", attributes: [.font: font]))
        }
        result.append(planned.attributedText(font: font, color: tint, muted: tint.withAlphaComponent(0.65)))
        return result
    }

    func close(animated: Bool = true) {
        isArmed = false
        setOffset(0, animated: animated)
    }

    private func setOffset(_ value: CGFloat, animated: Bool) {
        offset = value
        let apply = {
            self.card.transform = CGAffineTransform(translationX: value, y: 0)
            self.updateTrashWidth()
            self.contentView.layoutIfNeeded()
            // Fade and grow the trash button in as the card uncovers it.
            let progress = min(1, -value / Self.revealWidth)
            self.trash.alpha = progress
            self.trash.transform = CGAffineTransform(scaleX: 0.6 + 0.4 * progress, y: 0.6 + 0.4 * progress)
        }
        if animated, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: apply)
        } else {
            apply()
        }
    }

    /// How far left a drag must go before letting go deletes the exercise.
    private var deleteThreshold: CGFloat {
        max(Self.revealWidth + 60, contentView.bounds.width * 0.55)
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            panStart = offset
            armFeedback.prepare()
        case .changed:
            let raw = panStart + pan.translation(in: self).x
            // Follow the finger to the left; resist dragging right of rest.
            let value = raw > 0 ? raw * 0.2 : raw
            setOffset(value, animated: false)
            setArmed(-value >= deleteThreshold)
        case .ended, .cancelled:
            let velocity = pan.velocity(in: self).x
            if isArmed, pan.state == .ended, velocity < 300 {
                deleteBySwipe()
                return
            }
            setArmed(false)
            let reveal = velocity < -300 || (velocity < 300 && offset < -Self.revealWidth / 2)
            setOffset(reveal ? -Self.revealWidth : 0, animated: true)
            if reveal { onReveal?() }
        default:
            break
        }
    }

    /// Armed: the trash button stretches to fill the whole gap, with a tap of haptics.
    private func setArmed(_ armed: Bool) {
        guard armed != isArmed else { return }
        isArmed = armed
        armFeedback.impactOccurred()
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.updateTrashWidth()
            self.contentView.layoutIfNeeded()
        }
    }

    private func updateTrashWidth() {
        let uncovered = -offset - 10
        trashWidthConstraint?.constant = isArmed ? max(Self.trashWidth, uncovered) : Self.trashWidth
    }

    /// Released past the delete point: the list removes the card.
    private func deleteBySwipe() {
        isArmed = false
        onRemove?()
    }

    private func cardTapped() {
        if isRevealed {
            close()
        } else {
            onOpen?()
        }
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        // Horizontal drags only, so the list still scrolls vertically.
        let velocity = pan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }
}
