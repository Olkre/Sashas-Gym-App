import UIKit

/// A saved Coach plan, suggested on the workout screen under the body map.
/// It previews the exercises with their sets; tapping it starts the workout
/// with the plan (or adds it to the live one), Adjust asks Coach to change
/// it, and the close button archives the plan so it stops being suggested.
final class PlannedWorkoutSuggestionView: PressableControl {
    var onStart: ((WorkoutPlan) -> Void)?
    var onDismiss: ((WorkoutPlan) -> Void)?
    var onAdjust: ((WorkoutPlan) -> Void)?
    /// Looks up a plan exercise in the library, for its icon and display name.
    var catalogEntry: ((String) -> CatalogExercise?)?
    private(set) var plan: WorkoutPlan?

    private static let inset: CGFloat = 18
    private static let closeSize: CGFloat = 30
    private static let maxRows = 6
    private let planner = UILabel()
    private let title = UILabel()
    private let comments = UILabel()
    private let rows = UIStackView()
    private let more = UILabel()
    private let action = UILabel()
    private let actionIcon = UIImageView(image: UIImage(systemName: "arrow.right.circle.fill"))
    private let adjust = UIButton(type: .system)
    private let close = UIButton(type: .system)
    private let stack: UIStackView

    override init(frame: CGRect) {
        // A flexible spacer keeps the arrow at its natural size in the full-width stack.
        let actionRow = UIStackView(arrangedSubviews: [action, actionIcon, UIView()])
        actionRow.spacing = 6
        actionRow.alignment = .center
        stack = UIStackView(arrangedSubviews: [planner, title, comments, rows, more, actionRow])
        super.init(frame: frame)
        pressedScale = 0.98
        let glass = GlassBackgroundView(shape: .rounded(26), tint: Theme.exerciseAccent.withAlphaComponent(0.06), interactive: true)
        glass.frame = bounds
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glass.isUserInteractionEnabled = false
        addSubview(glass)

        planner.font = .systemFont(ofSize: 13, weight: .medium)
        planner.textColor = .secondaryLabel
        title.font = .systemFont(ofSize: 20, weight: .bold)
        title.textColor = .label
        title.numberOfLines = 2
        comments.font = .systemFont(ofSize: 14, weight: .regular)
        comments.textColor = .secondaryLabel
        comments.numberOfLines = 3
        rows.axis = .vertical
        rows.spacing = 12
        more.font = .systemFont(ofSize: 13, weight: .medium)
        more.textColor = .tertiaryLabel
        action.font = .systemFont(ofSize: 15, weight: .semibold)
        action.textColor = Theme.exerciseAccent
        actionIcon.tintColor = Theme.exerciseAccent
        actionIcon.preferredSymbolConfiguration = .init(pointSize: 15, weight: .semibold)
        for view in [action, actionIcon] as [UIView] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        stack.axis = .vertical
        stack.spacing = 2
        stack.setCustomSpacing(6, after: title)
        stack.setCustomSpacing(14, after: comments)
        stack.setCustomSpacing(8, after: rows)
        stack.setCustomSpacing(14, after: more)
        stack.alignment = .fill
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        close.configuration = Self.glassButton(image: UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)))
        close.accessibilityLabel = AppLanguage.text("Dismiss plan")
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addAction(UIAction { [weak self] _ in
            guard let self, let plan = self.plan else { return }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            self.onDismiss?(plan)
        }, for: .touchUpInside)
        addSubview(close)

        var adjustConfig = Self.glassButton(image: UIImage(systemName: "wand.and.sparkles", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        adjustConfig.title = AppLanguage.text("Adjust")
        adjustConfig.imagePadding = 5
        adjustConfig.baseForegroundColor = Theme.exerciseAccent
        adjustConfig.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 13)
        adjustConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var attributes = $0
            attributes.font = .systemFont(ofSize: 14, weight: .semibold)
            return attributes
        }
        adjust.configuration = adjustConfig
        adjust.translatesAutoresizingMaskIntoConstraints = false
        adjust.addAction(UIAction { [weak self] _ in
            guard let self, let plan = self.plan else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self.onAdjust?(plan)
        }, for: .touchUpInside)
        addSubview(adjust)

        let inset = Self.inset
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: inset - 2),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset),
            planner.trailingAnchor.constraint(lessThanOrEqualTo: close.leadingAnchor, constant: -8),
            close.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            close.widthAnchor.constraint(equalToConstant: Self.closeSize),
            close.heightAnchor.constraint(equalToConstant: Self.closeSize),
            adjust.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            adjust.centerYAnchor.constraint(equalTo: actionRow.centerYAnchor),
        ])
        // The title stays clear of the close button.
        title.preferredMaxLayoutWidth = 0
        addAction(UIAction { [weak self] _ in
            guard let self, let plan = self.plan else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self.onStart?(plan)
        }, for: .touchUpInside)
        isAccessibilityElement = false
        accessibilityElements = [stack, adjust, close]
        stack.isAccessibilityElement = true
        stack.accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { nil }

    private static func glassButton(image: UIImage?) -> UIButton.Configuration {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = .glass() } else { configuration = .plain() }
        configuration.image = image
        configuration.baseForegroundColor = .secondaryLabel
        configuration.cornerStyle = .capsule
        configuration.contentInsets = .zero
        return configuration
    }

    /// Shows a plan; `busy` shows the add in progress, `adjusting` a revision.
    func update(plan: WorkoutPlan, workoutHasExercises: Bool, busy: Bool, adjusting: Bool = false) {
        self.plan = plan
        let by = plan.plannedBy?.trimmingCharacters(in: .whitespaces)
        let exercises = plan.exercises.count
        let sets = plan.exercises.reduce(0) { $0 + $1.sets.count }
        let counts = "\(exercises) \(AppLanguage.countUnit(exercises, english: ("exercise", "exercises"), ukrainian: ("вправа", "вправи", "вправ")))"
            + (sets > 0 ? " · \(sets) \(AppLanguage.countUnit(sets, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів")))" : "")
        planner.text = ((by?.isEmpty ?? true) ? "SGym Coach" : by!) + " · " + counts
        title.text = plan.title
        let note = plan.comments?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        comments.text = note
        comments.isHidden = note.isEmpty

        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for exercise in plan.exercises.prefix(Self.maxRows) { rows.addArrangedSubview(row(for: exercise)) }
        let hidden = plan.exercises.count - Self.maxRows
        more.text = hidden > 0 ? String(format: AppLanguage.text("+ %d more"), hidden) : nil
        more.isHidden = hidden <= 0
        stack.setCustomSpacing(hidden > 0 ? 8 : 14, after: rows)

        action.text = busy ? AppLanguage.text("Adding…")
            : adjusting ? AppLanguage.text("Adjusting…")
            : AppLanguage.text(workoutHasExercises ? "Add to current workout" : "Start with this plan")
        actionIcon.isHidden = busy || adjusting
        isEnabled = !busy && !adjusting
        close.isEnabled = !busy && !adjusting
        adjust.isEnabled = !busy && !adjusting
        rows.alpha = adjusting ? 0.45 : 1
        if adjusting, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.8, delay: 0, options: [.autoreverse, .repeat, .allowUserInteraction]) { self.action.alpha = 0.45 }
        } else {
            action.layer.removeAllAnimations()
            action.alpha = 1
        }
        let preview = plan.exercises.prefix(Self.maxRows).map { "\($0.exerciseName), \(SetSummary($0.sets.map(\.summarySet), collapse: true, showsNotes: false).accessibilityLabel)" }
        stack.accessibilityLabel = ([planner.text, title.text, note] + preview + [action.text]).compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Brings the exercise rows in one after another, after a plan is generated or adjusted.
    func revealRows(delay: TimeInterval = 0.12) {
        guard window != nil else { return }
        BlurReveal.hide(rows.arrangedSubviews + [more])
        BlurReveal.stagger(rows.arrangedSubviews + (more.isHidden ? [] : [more]), delay: delay, interval: 0.06)
    }

    func height(for width: CGFloat) -> CGFloat {
        guard plan != nil else { return 0 }
        let size = systemLayoutSizeFitting(CGSize(width: width, height: 0),
                                           withHorizontalFittingPriority: .required,
                                           verticalFittingPriority: .fittingSizeLevel)
        return ceil(size.height)
    }

    // MARK: Rows

    /// The exercise icon, name, and planned sets.
    private func row(for exercise: WorkoutPlan.Exercise) -> UIView {
        let entry = catalogEntry?(exercise.exerciseName)
        let icon = CoachCardViews.icon(title: exercise.exerciseName, type: entry?.exerciseType, icon: entry?.icon,
                                       tint: ExerciseIcon.color(for: exercise.exerciseName), size: 34)
        let name = UILabel()
        name.text = entry?.displayName ?? exercise.exerciseName
        name.font = .systemFont(ofSize: 16, weight: .semibold)
        name.textColor = .label
        name.numberOfLines = 2
        let sets = SetSummaryLabel(style: .compact) {
            SetSummary(exercise.sets.map(\.summarySet), collapse: true, showsNotes: false)
        }
        let text = UIStackView(arrangedSubviews: [name, sets])
        text.axis = .vertical
        text.spacing = 1
        let line = UIStackView(arrangedSubviews: [icon, text])
        line.spacing = 12
        line.alignment = .center
        return line
    }
}
