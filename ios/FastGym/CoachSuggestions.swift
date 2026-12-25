import UIKit

/// `sessionCoach:suggestions`: under-trained muscles and the exercises the user usually does for them.
struct CoachSuggestions: Decodable, Equatable {
    struct Exercise: Decodable, Equatable {
        var exerciseId: String
        var name: String
        var exerciseType: String
        var icon: String?
        var activationPercent: Double
        var sessionCount: Int
        var lastPerformedAt: Double
        var lastSets: String?
    }

    struct Muscle: Decodable, Equatable {
        var muscleId: String
        var name: String
        var categoryName: String?
        var weekSets: Int
        var sessionSets: Int
        var exercises: [Exercise]
    }

    var windowDays: Int
    var sessionId: String?
    var muscles: [Muscle]

    /// The same suggestions without the given exercises; muscles left with none are dropped.
    func excluding(_ exerciseIds: Set<String>) -> CoachSuggestions {
        var copy = self
        copy.muscles = muscles.compactMap { muscle in
            var trimmed = muscle
            trimmed.exercises = muscle.exercises.filter { !exerciseIds.contains($0.exerciseId) }
            return trimmed.exercises.isEmpty ? nil : trimmed
        }
        return copy
    }
}

/// The coach page of the session overview: a card like the body-map card,
/// with a header, one block per muscle, and a row per suggested exercise.
/// Read-only; the card scrolls when the list is longer than `maxHeight`.
final class CoachSuggestionsView: UIView, UIScrollViewDelegate {
    /// The page stops growing here and scrolls instead.
    static let maxHeight: CGFloat = 330
    private static let padding: CGFloat = 12
    /// Extra room on the left so the content sits clear of the card edge.
    private static let leadingInset: CGFloat = 17
    /// The overview's dots sit in the card's top-right corner; the header keeps clear of them.
    private static let dotsClearance: CGFloat = 60

    var suggestions: CoachSuggestions? {
        didSet {
            guard suggestions != oldValue else { return }
            rebuild()
            setNeedsLayout()
        }
    }

    /// Height of the placeholder page, before suggestions arrive or when there are none.
    static let placeholderHeight: CGFloat = 220

    /// Called with an exercise id when its add button is tapped.
    var onAdd: ((String) -> Void)?

    private let card = UIView()
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    /// Progressive blur at the top and bottom edges; shown only where more content lies beyond.
    private let topBlur = CoachSuggestionsView.edgeBlur(fadesDown: true)
    private let bottomBlur = CoachSuggestionsView.edgeBlur(fadesDown: false)
    private static let blurHeight: CGFloat = 28

    override init(frame: CGRect) {
        super.init(frame: frame)
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        addSubview(card)
        scroll.showsVerticalScrollIndicator = true
        card.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 0
        scroll.addSubview(stack)
        scroll.delegate = self
        card.addSubview(topBlur)
        card.addSubview(bottomBlur)
        topBlur.alpha = 0
        bottomBlur.alpha = 0
    }

    /// A blur that is strongest at its outer edge and fades to clear toward the content.
    private static func edgeBlur(fadesDown: Bool) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
        view.isUserInteractionEnabled = false
        let mask = CAGradientLayer()
        let solid = UIColor.black.cgColor
        let clear = UIColor.black.withAlphaComponent(0).cgColor
        // Gradient runs from the outer edge (opaque) to the content (clear).
        mask.colors = fadesDown ? [solid, clear] : [clear, solid]
        mask.startPoint = CGPoint(x: 0.5, y: 0)
        mask.endPoint = CGPoint(x: 0.5, y: 1)
        view.layer.mask = mask
        return view
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateEdgeBlurs()
    }

    private func updateEdgeBlurs() {
        let maxOffset = max(0, scroll.contentSize.height - scroll.bounds.height)
        let showsTop = scroll.contentOffset.y > 1
        let showsBottom = scroll.contentOffset.y < maxOffset - 1
        UIView.animate(withDuration: 0.2) {
            self.topBlur.alpha = showsTop ? 1 : 0
            self.bottomBlur.alpha = showsBottom ? 1 : 0
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// The height the page needs at this width, capped at `maxHeight`.
    func height(forWidth width: CGFloat) -> CGFloat {
        guard let suggestions, !suggestions.muscles.isEmpty else { return Self.placeholderHeight }
        let inner = max(0, width - Self.leadingInset - Self.padding)
        let fitted = stack.systemLayoutSizeFitting(
            CGSize(width: inner, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        return min(Self.maxHeight, ceil(fitted) + 2 * Self.padding)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        card.frame = bounds
        scroll.frame = card.bounds
        let inner = max(0, bounds.width - Self.leadingInset - Self.padding)
        let fitted = stack.systemLayoutSizeFitting(
            CGSize(width: inner, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        stack.frame = CGRect(x: Self.leadingInset, y: Self.padding, width: inner, height: ceil(fitted))
        scroll.contentSize = CGSize(width: bounds.width, height: stack.frame.maxY + Self.padding)
        topBlur.frame = CGRect(x: 0, y: 0, width: card.bounds.width, height: Self.blurHeight)
        bottomBlur.frame = CGRect(x: 0, y: card.bounds.height - Self.blurHeight, width: card.bounds.width, height: Self.blurHeight)
        topBlur.layer.mask?.frame = topBlur.bounds
        bottomBlur.layer.mask?.frame = bottomBlur.bounds
        updateEdgeBlurs()
    }

    // MARK: Building the card

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // Still loading: a skeleton keeps the page (and its dot) in place.
        guard let suggestions else {
            stack.addArrangedSubview(header())
            stack.setCustomSpacing(16, after: stack.arrangedSubviews.last!)
            for index in 0..<3 {
                if index > 0 { stack.setCustomSpacing(18, after: stack.arrangedSubviews.last!) }
                stack.addArrangedSubview(skeletonBlock())
            }
            return
        }
        guard !suggestions.muscles.isEmpty else {
            stack.addArrangedSubview(header())
            stack.setCustomSpacing(12, after: stack.arrangedSubviews.last!)
            stack.addArrangedSubview(label("No suggestions yet", font: .preferredFont(forTextStyle: .subheadline), color: .secondaryLabel))
            return
        }

        stack.addArrangedSubview(header())
        for muscle in suggestions.muscles {
            stack.setCustomSpacing(18, after: stack.arrangedSubviews.last!)
            stack.addArrangedSubview(divider())
            stack.setCustomSpacing(14, after: stack.arrangedSubviews.last!)
            stack.addArrangedSubview(block(for: muscle))
        }
    }

    /// A gray placeholder for one muscle block, pulsing while the suggestions load.
    private func skeletonBlock() -> UIView {
        func bar(width: CGFloat, height: CGFloat) -> UIView {
            let view = UIView()
            view.backgroundColor = .tertiarySystemFill
            view.layer.cornerRadius = height / 2
            view.layer.cornerCurve = .continuous
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: width).isActive = true
            view.heightAnchor.constraint(equalToConstant: height).isActive = true
            return view
        }
        let block = UIStackView(arrangedSubviews: [
            bar(width: 120, height: 16),
            bar(width: 200, height: 12),
            bar(width: 170, height: 12),
        ])
        block.axis = .vertical
        block.alignment = .leading
        block.spacing = 10
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1
        pulse.toValue = 0.4
        pulse.duration = 0.9
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        block.layer.add(pulse, forKey: "skeleton.pulse")
        return block
    }

    private func header() -> UIView {
        let title = label("Coach suggestions", font: .preferredFont(forTextStyle: .title3).withWeight(.semibold), color: .label)
        // Keeps the title clear of the dots in the card's corner.
        let row = UIStackView(arrangedSubviews: [title])
        row.axis = .vertical
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: Self.dotsClearance)
        row.isLayoutMarginsRelativeArrangement = true
        return row
    }

    private func block(for muscle: CoachSuggestions.Muscle) -> UIView {
        let name = label(muscle.name, font: .preferredFont(forTextStyle: .headline).withWeight(.semibold), color: .label)
        name.setContentCompressionResistancePriority(.required, for: .horizontal)
        let pill = countPill(sets: muscle.weekSets)
        let top = UIStackView(arrangedSubviews: [name, UIView(), pill])
        top.axis = .horizontal
        top.alignment = .center
        top.spacing = 8

        var parts: [UIView] = [top]
        let exercises = UIStackView(arrangedSubviews: muscle.exercises.map(row(for:)))
        exercises.axis = .vertical
        exercises.spacing = 12
        exercises.layoutMargins = UIEdgeInsets(top: 6, left: 0, bottom: 0, right: 0)
        exercises.isLayoutMarginsRelativeArrangement = true
        parts.append(exercises)

        let block = UIStackView(arrangedSubviews: parts)
        block.axis = .vertical
        block.spacing = 4
        return block
    }

    private func row(for exercise: CoachSuggestions.Exercise) -> UIView {
        let name = label(exercise.name, font: .preferredFont(forTextStyle: .subheadline).withWeight(.medium), color: .label)
        let detail = exercise.lastSets ?? ""
        let meta = SetSummaryLabel(style: .compact) { CoachSetFormat.summary(detail) }
        let column = UIStackView(arrangedSubviews: detail.isEmpty ? [name] : [name, meta])
        column.axis = .vertical
        column.spacing = 2

        // Same glass capsule as the arrow on added exercises, in the exercise accent.
        let add = UIButton(type: .system)
        if #available(iOS 26.0, *) {
            var configuration = UIButton.Configuration.prominentGlass()
            configuration.image = UIImage(systemName: "plus")?
                .withConfiguration(UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
                .withTintColor(Theme.exerciseAccent, renderingMode: .alwaysOriginal)
            configuration.cornerStyle = .capsule
            add.configuration = configuration
            add.tintColor = Theme.exerciseAccent.withAlphaComponent(0.16)
        } else {
            var configuration = UIButton.Configuration.tinted()
            configuration.image = UIImage(systemName: "plus")
            configuration.baseForegroundColor = Theme.exerciseAccent
            configuration.baseBackgroundColor = Theme.exerciseAccent.withAlphaComponent(0.16)
            configuration.cornerStyle = .capsule
            add.configuration = configuration
        }
        add.accessibilityLabel = "Add \(exercise.name) to this workout"
        add.setContentCompressionResistancePriority(.required, for: .horizontal)
        // Sized to the arrow on added exercises (a wider capsule, about 48 x 34 pt).
        add.widthAnchor.constraint(equalToConstant: 48).isActive = true
        add.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let exerciseId = exercise.exerciseId
        add.addAction(UIAction { [weak self] _ in
            UISelectionFeedbackGenerator().selectionChanged()
            self?.onAdd?(exerciseId)
        }, for: .touchUpInside)

        // Same colour the exercise's own cards use, so it's recognisable across screens.
        let icon = CoachCardViews.icon(title: exercise.name, type: exercise.exerciseType, icon: exercise.icon,
                                       tint: ExerciseIcon.color(for: exercise.name), size: 30)
        let row = UIStackView(arrangedSubviews: [icon, column, UIView(), add])
        row.axis = .horizontal
        row.alignment = .center
        // Wider gap so exercise names start on the guide line.
        row.spacing = 19

        // The whole row adds the exercise; the plus button is a control of its own inside it.
        let container = UIControl()
        row.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            row.topAnchor.constraint(equalTo: container.topAnchor),
            row.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        container.addAction(UIAction { [weak self] _ in
            UISelectionFeedbackGenerator().selectionChanged()
            self?.onAdd?(exerciseId)
        }, for: .touchUpInside)
        container.addAction(UIAction { [weak container] _ in container?.alpha = 0.6 }, for: .touchDown)
        container.addAction(UIAction { [weak container] _ in container?.alpha = 1 },
                            for: [.touchUpOutside, .touchDragExit, .touchCancel])
        return container
    }

    /// The set count as plain text; red when nothing is logged yet.
    private func countPill(sets: Int) -> UIView {
        label("\(sets) sets", font: .preferredFont(forTextStyle: .caption1).withWeight(.semibold),
              color: sets == 0 ? .systemPink : .secondaryLabel)
    }

    private func divider() -> UIView {
        let line = UIView()
        line.backgroundColor = .separator
        line.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return line
    }

    private func label(_ text: String, font: UIFont, color: UIColor) -> UILabel {
        let view = UILabel()
        view.text = text
        view.font = font
        view.textColor = color
        view.numberOfLines = 0
        return view
    }
}
