// Reused from ios/FastGym/SessionExerciseCell.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// One exercise in the live workout: its own fully rounded card with the
/// exercise icon, name, logged sets, and a Liquid Glass button to open it.
final class FWSessionExerciseCell: UITableViewCell {
    static let rowHeight: CGFloat = 76
    private static let gap: CGFloat = 6
    /// The trash button is a wide pill.
    private static let trashWidth: CGFloat = 76
    private static let trashHeight: CGFloat = 52
    /// How far the card slides to reveal the trash button.
    private static let revealWidth: CGFloat = trashWidth + 10

    // The table rounds and clips the whole section; each card rounds itself instead.
    override class var layerClass: AnyClass { FWUnclippedLayer.self }

    private let card = UIView()
    private let icon = UIImageView()
    private let title = UILabel()
    private let subtitle = UILabel()
    private let arrow = UIButton(type: .system)
    private let trash = UIButton(type: .system)
    private var exerciseId: String?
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

    func dissolve() -> Bool { FWParticleDissolve.run(view: card) }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundConfiguration = .clear()
        selectionStyle = .none
        contentView.clipsToBounds = false

        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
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
        card.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(cardTapped)))

        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        title.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        title.textColor = .label
        subtitle.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        subtitle.textColor = .secondaryLabel
        subtitle.numberOfLines = 0
        subtitle.lineBreakMode = .byWordWrapping

        if #available(iOS 26.0, *) {
            // Interactive Liquid Glass, lightly tinted blue, with a blue arrow.
            var configuration = UIButton.Configuration.prominentGlass()
            configuration.image = UIImage(systemName: "arrow.right")?
                .withConfiguration(UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
                .withTintColor(.systemBlue, renderingMode: .alwaysOriginal)
            configuration.cornerStyle = .capsule
            arrow.configuration = configuration
            arrow.tintColor = UIColor.systemBlue.withAlphaComponent(0.16)
        } else {
            var configuration = UIButton.Configuration.tinted()
            configuration.image = UIImage(systemName: "arrow.right")
            configuration.baseForegroundColor = .systemBlue
            configuration.baseBackgroundColor = UIColor.systemBlue.withAlphaComponent(0.16)
            configuration.cornerStyle = .capsule
            arrow.configuration = configuration
        }
        arrow.addAction(UIAction { [weak self] _ in self?.onOpen?() }, for: .touchUpInside)

        let text = UIStackView(arrangedSubviews: [title, subtitle])
        text.axis = .vertical
        text.spacing = 2
        for view in [icon, text, arrow] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(view)
        }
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

            icon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            icon.topAnchor.constraint(equalTo: card.topAnchor, constant: 20),
            icon.widthAnchor.constraint(equalToConstant: 30),
            icon.heightAnchor.constraint(equalToConstant: 30),

            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 18),
            text.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            text.trailingAnchor.constraint(equalTo: arrow.leadingAnchor, constant: -10),

            arrow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            arrow.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            arrow.widthAnchor.constraint(equalToConstant: 48),
            arrow.heightAnchor.constraint(equalToConstant: 34),
        ])
    }

    /// Match the rendered text width so wrapped sets get their full height
    /// while the catalog keeps its exact row sizes and fast scroll positioning.
    static func height(for exercise: FWSessionExercise, cardWidth: CGFloat) -> CGFloat {
        let width = max(1, cardWidth - 18 - 30 - 18 - 10 - 48 - 12)
        let font = UIFont.systemFont(ofSize: 15, weight: .medium)
        let text = summary(exercise.loggedSets.map(\.historySet), font: font)
        let textHeight = ceil(text.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        ).height)
        return max(rowHeight, ceil(UIFont.systemFont(ofSize: 17, weight: .semibold).lineHeight) + 2 + textHeight + 24 + gap)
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

    func configure(_ exercise: FWSessionExercise, icon iconName: String?) {
        if exerciseId != exercise.id { setOffset(0, animated: false) }
        exerciseId = exercise.id
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Remove \(exercise.name)") { [weak self] _ in
                self?.onRemove?()
                return true
            },
        ]
        title.text = exercise.name
        subtitle.attributedText = Self.summary(exercise.loggedSets.map(\.historySet), font: subtitle.font)
        arrow.accessibilityLabel = "Open \(exercise.name)"

        let source = FWExerciseIcon.source(icon: iconName, title: exercise.name, exerciseType: exercise.exerciseType)
        icon.tintColor = FWExerciseIcon.color(for: exercise.name)
        icon.image = FWExerciseIcon.placeholder(for: source)
        if case .remote(let url) = source {
            let id = exercise.id
            FWExerciseIcon.load(url) { [weak self] image in
                guard let self, let image, self.exerciseId == id else { return }
                self.icon.image = image
            }
        }
    }

    /// Between tertiaryLabel (30%) and secondaryLabel (60%), so "@", "lb"
    /// and "reps" recede without washing out.
    private static let unitColor = UIColor { traits in
        UIColor.label.resolvedColor(with: traits).withAlphaComponent(0.45)
    }

    /// Logged sets as "reps @ weight lb", with half-width spaces, full-black
    /// numbers and a fainter "@" and "lb". Nonbreaking spaces keep each set
    /// together; the comma-space separators still allow wrapping between sets.
    /// Sets without weight keep their plain label ("8 reps"), with the same
    /// black number and faint unit.
    private static func summary(_ sets: [FWHistorySet], font: UIFont) -> NSAttributedString {
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.secondaryLabel]
        guard !sets.isEmpty else { return NSAttributedString(string: "No sets yet", attributes: base) }
        let faint: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: unitColor]
        let number: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
        let digits = try! NSRegularExpression(pattern: "[0-9.]+")
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: font]).width
        let halfSpace = NSAttributedString(string: "\u{00A0}", attributes: base.merging([.kern: -spaceWidth / 2]) { $1 })
        let result = NSMutableAttributedString()
        for (index, set) in sets.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: ", ", attributes: base)) }
            guard set.kind == "strength", set.weight > 0 else {
                let label = NSMutableAttributedString(
                    string: FWSetSuggestions.label(set).replacingOccurrences(of: " ", with: "\u{00A0}"),
                    attributes: faint
                )
                let text = label.string as NSString
                for match in digits.matches(in: label.string, range: NSRange(location: 0, length: text.length)) {
                    label.addAttribute(.foregroundColor, value: UIColor.label, range: match.range)
                }
                result.append(label)
                continue
            }
            result.append(NSAttributedString(string: "\(Int(set.reps.rounded()))", attributes: number))
            result.append(halfSpace)
            result.append(NSAttributedString(string: "@", attributes: faint))
            result.append(halfSpace)
            result.append(NSAttributedString(string: FWFormat.load(set.weight), attributes: number))
            result.append(halfSpace)
            result.append(NSAttributedString(string: "lb", attributes: faint))
        }
        return result
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        UIView.animate(withDuration: highlighted ? 0.08 : 0.2) {
            self.card.backgroundColor = highlighted ? .tertiarySystemGroupedBackground : .secondarySystemGroupedBackground
        }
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

    @objc private func cardTapped() {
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
