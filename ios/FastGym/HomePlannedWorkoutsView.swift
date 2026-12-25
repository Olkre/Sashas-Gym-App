import UIKit

/// One plan in Home's "Planned workouts": `plannedWorkouts:upcomingForHome`,
/// or a `plannedWorkouts:listMine` row on servers without that query.
struct UpcomingPlan: Decodable, Equatable {
    var id: String
    var title: String
    var scheduledFor: String?
    var plannedBy: String?
    var createdInLibrary: Bool?
    var exerciseCount: Int
    var targetCount: Int?
    var exerciseNames: [String]?
    /// Missing from servers before Home sorted plans by day.
    var createdAt: Double?
    /// Every exercise with its planned sets; servers before this send only names,
    /// so Home fetches today's plan in full instead.
    var exercises: [Exercise]?

    struct Exercise: Decodable, Equatable {
        var exerciseId: String?
        var exerciseName: String
        var sets: [WorkoutPlan.PlannedSet]
    }

    /// Made by Coach, "Plan this session" or an MCP agent rather than saved by hand.
    var isGenerated: Bool { createdInLibrary != true && plannedBy != nil }

    /// The plan's day as YYYY-MM-DD when `scheduledFor` starts with one.
    var day: String? {
        guard let text = scheduledFor?.trimmingCharacters(in: .whitespacesAndNewlines), text.count >= 10 else { return nil }
        let prefix = String(text.prefix(10))
        return Self.dayFormatter.date(from: prefix) == nil ? nil : prefix
    }

    /// The device's local day, as the server's `today` argument expects it.
    static func today(_ date: Date = Date()) -> String { dayFormatter.string(from: date) }

    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// Soonest first, matching `upcomingForHome`: today, upcoming days in order,
    /// then undated plans newest first. Plans whose day has passed have expired
    /// and are left out; they stay in the plan library.
    static func soonestFirst(_ plans: [UpcomingPlan], today: String = UpcomingPlan.today()) -> [UpcomingPlan] {
        func rank(_ day: String?) -> Int {
            guard let day else { return 2 }
            return day == today ? 0 : 1
        }
        return plans.enumerated().filter { $0.element.day.map { $0 >= today } ?? true }.sorted { lhs, rhs in
            let (a, b) = (lhs.element, rhs.element)
            let (rankA, rankB) = (rank(a.day), rank(b.day))
            if rankA != rankB { return rankA < rankB }
            if let dayA = a.day, let dayB = b.day, dayA != dayB { return dayA < dayB }
            if let createdA = a.createdAt, let createdB = b.createdAt, createdA != createdB { return createdA > createdB }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// "Today", "Tomorrow", a weekday this week, or a short date; free-form text
    /// as written; undated plans say when they were saved ("Saved Nov 3").
    var dayLabel: String? {
        guard let day, let date = Self.dayFormatter.date(from: day) else {
            let text = scheduledFor?.trimmingCharacters(in: .whitespacesAndNewlines)
            if text?.isEmpty == false { return text }
            guard let createdAt else { return nil }
            let saved = Date(timeIntervalSince1970: createdAt / 1000)
            let sameYear = Calendar.current.isDate(saved, equalTo: Date(), toGranularity: .year)
            let format: Date.FormatStyle = sameYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year()
            return AppLanguage.text("Saved") + " " + saved.formatted(format.locale(AppLanguage.locale))
        }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let days = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0
        if days == 0 { return AppLanguage.text("Today") }
        if days == 1 { return AppLanguage.text("Tomorrow") }
        if days > 1 && days < 7 { return date.formatted(.dateTime.weekday(.wide).locale(AppLanguage.locale)) }
        return date.formatted(.dateTime.month(.abbreviated).day().locale(AppLanguage.locale))
    }

    /// A few exercise names and how many more, e.g. "Bench Press, Squat +3".
    var exerciseSummary: String? {
        let names = (exerciseNames ?? exercises?.prefix(4).map(\.exerciseName) ?? [])
            .map { AppLanguage.displayName($0, category: "exercise") }
        guard !names.isEmpty else { return nil }
        let more = exerciseCount - names.count
        return names.joined(separator: ", ") + (more > 0 ? " +\(more)" : "")
    }

    /// The day, then the exercise and set counts: "Tomorrow · 5 exercises · 18 sets".
    var countsLine: String {
        let exercises = "\(exerciseCount) \(AppLanguage.countUnit(exerciseCount, english: ("exercise", "exercises"), ukrainian: ("вправа", "вправи", "вправ")))"
        let sets = targetCount.flatMap { $0 > 0 ? "\($0) \(AppLanguage.countUnit($0, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів")))" : nil }
        return [dayLabel, exercises, sets].compactMap { $0 }.joined(separator: " · ")
    }
}


/// Home's "Planned workouts": plans saved for later (by Coach, an AI agent or
/// the plan library) that haven't been started yet. Rows sit on the page with
/// hairlines between them, no card behind; they blur in one after another.
final class HomePlannedWorkoutsView: UIView, UIContextMenuInteractionDelegate {
    var onDelete: ((UpcomingPlan) -> Void)?
    private var menuPlans: [UIView: UpcomingPlan] = [:]
    private var swipeRows: [SwipeToDeleteRow] = []
    private var actionButtons: [(id: String, button: PlanQuickActionButton)] = []
    private var hostButtons: [UIView: PlanQuickActionButton] = [:]
    var onOpen: ((UpcomingPlan) -> Void)?
    /// The row's action button: add the plan to the live workout, or start one with it.
    var onUse: ((UpcomingPlan) -> Void)?
    /// Whether a workout is live, which turns "Start" into "Add to workout".
    var sessionActive = false {
        didSet { if sessionActive != oldValue { refreshActions() } }
    }
    /// The plan being added; its button shows progress and every button waits.
    var usingPlanID: String? {
        didSet { if usingPlanID != oldValue { refreshActions() } }
    }
    var onViewAll: (() -> Void)?
    var onCreate: (() -> Void)?
    /// "Plan a workout": the same Coach planning row as "Plan this session".
    var onPlanWithCoach: (() -> Void)?
    /// The library entry for a planned exercise, for its icon and type.
    var catalogEntry: ((_ id: String?, _ name: String) -> CatalogExercise?)?

    private let rows = UIStackView()
    private let message = UILabel()
    private var shown: [UpcomingPlan]?
    /// Grows into Coach's thinking view while a plan is made.
    let planPrompt = PlanSessionPromptView()
    private lazy var planPromptHeight = planPrompt.heightAnchor.constraint(equalToConstant: planPrompt.preferredHeight)

    override init(frame: CGRect) {
        super.init(frame: frame)

        let title = UILabel()
        title.text = AppLanguage.text("Planned workouts")
        title.font = .preferredFont(forTextStyle: .headline)
        title.accessibilityTraits = .header

        var viewAllConfiguration = UIButton.Configuration.glassOrGray()
        viewAllConfiguration.cornerStyle = .capsule
        viewAllConfiguration.title = AppLanguage.text("View all")
        viewAllConfiguration.baseForegroundColor = .label
        viewAllConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        viewAllConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
            return attributes
        }
        let viewAll = UIButton(configuration: viewAllConfiguration, primaryAction: UIAction { [weak self] _ in self?.onViewAll?() })
        viewAll.setContentHuggingPriority(.required, for: .horizontal)

        var createConfiguration = UIButton.Configuration.glassOrGray()
        createConfiguration.cornerStyle = .capsule
        createConfiguration.image = UIImage(systemName: "plus")
        createConfiguration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption1)
            .applying(UIImage.SymbolConfiguration(weight: .bold))
        createConfiguration.baseForegroundColor = .label
        let create = UIButton(configuration: createConfiguration, primaryAction: UIAction { [weak self] _ in self?.onCreate?() })
        create.accessibilityLabel = AppLanguage.text("New saved workout")
        NSLayoutConstraint.activate([
            create.widthAnchor.constraint(equalToConstant: 34),
            create.heightAnchor.constraint(equalToConstant: 34),
        ])

        let buttons = UIStackView(arrangedSubviews: [viewAll, create])
        buttons.spacing = HomeSpacing.itemGap
        buttons.alignment = .center
        let header = HomeSectionHeader(title: title, actions: buttons)

        rows.axis = .vertical
        rows.isHidden = true
        message.font = .preferredFont(forTextStyle: .subheadline)
        message.textColor = .secondaryLabel
        message.numberOfLines = 0
        message.text = AppLanguage.text("Loading…")

        planPrompt.idleTitle = AppLanguage.text("Plan a workout")
        planPrompt.addAction(UIAction { [weak self] _ in
            self?.revealPlanPrompt(animated: true)
            self?.onPlanWithCoach?()
        }, for: .touchUpInside)
        planPrompt.onHeightChange = { [weak self] in self?.resizePlanPrompt() }
        planPromptHeight.isActive = true

        let content = UIStackView(arrangedSubviews: [header, message, rows, planPrompt])
        content.axis = .vertical
        content.spacing = HomeSpacing.itemGap
        pin(content)
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Follows the prompt as it grows line by line, and shrinks back after.
    private func resizePlanPrompt() {
        guard planPromptHeight.constant != planPrompt.preferredHeight else { return }
        planPromptHeight.constant = planPrompt.preferredHeight
        let animate = window != nil && !UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: animate ? 0.4 : 0, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.window?.layoutIfNeeded()
            // Scrolls along with the growth so no line slips under the floating buttons.
            if self.planPrompt.isBusy { self.revealPlanPrompt(animated: false) }
        }
    }

    /// Scrolls Home so the whole prompt sits above the floating buttons.
    private func revealPlanPrompt(animated: Bool) {
        var view: UIView? = superview
        while let current = view, !(current is UIScrollView) { view = current.superview }
        guard let scroll = view as? UIScrollView else { return }
        // scrollRectToVisible treats the area under the floating action bar as
        // visible, so measure against the bottom inset that keeps content clear of it.
        let rect = planPrompt.convert(planPrompt.bounds, to: scroll)
        let visibleBottom = scroll.contentOffset.y + scroll.bounds.height - scroll.adjustedContentInset.bottom
        let overflow = rect.maxY + 16 - visibleBottom
        guard overflow > 0 else { return }
        let maxY = max(-scroll.adjustedContentInset.top,
                       scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let target = CGPoint(x: scroll.contentOffset.x, y: min(maxY, scroll.contentOffset.y + overflow))
        scroll.setContentOffset(target, animated: animated)
    }

    /// Nil plans mean the list couldn't load; the last good list stays.
    func update(_ plans: [UpcomingPlan]?) {
        guard let plans else {
            if shown == nil { message.text = AppLanguage.text("Couldn’t load your plans.") }
            return
        }
        guard plans != shown else { return }
        let firstFill = shown?.isEmpty ?? true
        let previousIDs = Set((shown ?? []).map(\.id))
        shown = plans
        message.text = AppLanguage.text("Plans from Coach and your saved workouts show up here.")
        message.isHidden = !plans.isEmpty
        rows.isHidden = plans.isEmpty
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        menuPlans.removeAll()
        swipeRows.removeAll()
        actionButtons.removeAll()
        hostButtons.removeAll()
        var added: [UIView] = []
        var arrived: [UIView] = []
        let today = UpcomingPlan.today()
        var needsLine = false
        for plan in plans {
            // Today's plan, or the only one, opens up into a card with every exercise and its sets.
            if Self.showsExpanded(plan, in: plans, today: today), let exercises = plan.exercises, !exercises.isEmpty {
                let button = makeActionButton(for: plan, style: .labeled)
                let card = TodayPlanCard(plan: plan, exercises: exercises, catalogEntry: catalogEntry, action: button)
                hostButtons[card] = button
                card.addAction(UIAction { [weak self] _ in self?.onOpen?(plan) }, for: .touchUpInside)
                let swipe = swipeable(card, plan: plan)
                rows.addArrangedSubview(swipe)
                rows.setCustomSpacing(HomeSpacing.itemGap, after: swipe)
                added.append(swipe)
                if !previousIDs.contains(plan.id) { arrived.append(swipe) }
                needsLine = false
                continue
            }
            if needsLine {
                let line = Hairline()
                rows.addArrangedSubview(line)
                added.append(line)
            }
            let button = makeActionButton(for: plan, style: .icon)
            let row = PlannedWorkoutRow(plan: plan, catalogEntry: catalogEntry, action: button)
            hostButtons[row] = button
            row.addAction(UIAction { [weak self] _ in self?.onOpen?(plan) }, for: .touchUpInside)
            let swipe = swipeable(row, plan: plan)
            rows.addArrangedSubview(swipe)
            added.append(swipe)
            if !previousIDs.contains(plan.id) { arrived.append(swipe) }
            needsLine = true
        }
        // Builds up row by row the first time plans appear; later only a new
        // plan (one Coach just made) blurs in.
        let reveal = firstFill ? added : arrived
        if !reveal.isEmpty, window != nil {
            layoutIfNeeded()
            BlurReveal.stagger(reveal)
        }
    }

    private func makeActionButton(for plan: UpcomingPlan, style: PlanQuickActionButton.Style) -> PlanQuickActionButton {
        let button = PlanQuickActionButton(style: style, planTitle: plan.title) { [weak self] in self?.onUse?(plan) }
        button.apply(sessionActive: sessionActive, busy: usingPlanID == plan.id, enabled: usingPlanID == nil)
        actionButtons.append((plan.id, button))
        return button
    }

    private func refreshActions() {
        for (id, button) in actionButtons {
            button.apply(sessionActive: sessionActive, busy: usingPlanID == id, enabled: usingPlanID == nil)
        }
        for (host, plan) in menuPlans { refreshAccessibilityActions(for: host, plan: plan) }
    }

    /// VoiceOver reads each plan as one element, so its button and Delete are custom actions.
    private func refreshAccessibilityActions(for host: UIView, plan: UpcomingPlan) {
        var actions: [UIAccessibilityCustomAction] = []
        if let button = hostButtons[host] {
            actions.append(UIAccessibilityCustomAction(name: button.accessibilityLabel ?? "") { [weak button] _ in
                guard let button, button.isEnabled else { return false }
                button.sendActions(for: .touchUpInside)
                return true
            })
        }
        actions.append(PlanDeletion.accessibilityAction(title: plan.title) { [weak self] in self?.onDelete?(plan) })
        host.accessibilityCustomActions = actions
    }

    func removePlan(id: String) {
        guard let shown, shown.contains(where: { $0.id == id }) else { return }
        let remaining = shown.filter { $0.id != id }
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else {
            update(remaining)
            return
        }
        UIView.transition(with: self, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.update(remaining)
            self.layoutIfNeeded()
        }
    }

    /// Slides left to uncover the trash pill, like Home's previous sessions.
    /// Deleting still asks first, and the row slides back if it's kept.
    private func swipeable(_ control: UIControl, plan: UpcomingPlan) -> SwipeToDeleteRow {
        let swipe = SwipeToDeleteRow(content: control, accessibilityName: plan.title)
        swipe.onReveal = { [weak self, weak swipe] in
            self?.swipeRows.filter { $0 !== swipe && $0.isRevealed }.forEach { $0.close() }
        }
        swipe.onDelete = { [weak self, weak swipe] in
            swipe?.close()
            self?.onDelete?(plan)
        }
        swipeRows.append(swipe)
        addDeleteActions(to: control, plan: plan)
        return swipe
    }

    private func addDeleteActions(to control: UIControl, plan: UpcomingPlan) {
        menuPlans[control] = plan
        control.addInteraction(UIContextMenuInteraction(delegate: self))
        refreshAccessibilityActions(for: control, plan: plan)
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let view = interaction.view, let plan = menuPlans[view] else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(children: [PlanDeletion.action { self?.onDelete?(plan) }])
        })
    }

    /// Today's plan, or a lone plan, shows in full rather than as a row.
    static func showsExpanded(_ plan: UpcomingPlan, in plans: [UpcomingPlan], today: String = UpcomingPlan.today()) -> Bool {
        plan.day == today || plans.count == 1
    }
}

/// A plan row: the plan's muscles (or a badge), the title, a few exercise names and the counts.
private final class PlannedWorkoutRow: UIControl {
    init(plan: UpcomingPlan, catalogEntry: ((String?, String) -> CatalogExercise?)?, action: PlanQuickActionButton) {
        super.init(frame: .zero)
        let title = UILabel()
        title.text = plan.title
        title.font = ExerciseRowCard.titleFont
        title.numberOfLines = 2

        let detail = UILabel()
        detail.text = plan.exerciseSummary
        detail.font = .preferredFont(forTextStyle: .subheadline)
        detail.textColor = .secondaryLabel
        detail.numberOfLines = 1
        detail.isHidden = detail.text == nil

        let meta = UILabel()
        meta.text = plan.countsLine
        meta.font = UIFont.preferredFont(forTextStyle: .footnote).withWeight(.medium)
        meta.textColor = .tertiaryLabel

        let text = UIStackView(arrangedSubviews: [title, detail, meta])
        text.axis = .vertical
        text.spacing = 2
        text.setCustomSpacing(4, after: detail)

        // The line ignores touches so the row opens the plan; the action
        // button floats over this slot and takes its own taps.
        let slot = UIView()
        slot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            slot.widthAnchor.constraint(equalToConstant: PlanQuickActionButton.iconSize),
            slot.heightAnchor.constraint(equalToConstant: PlanQuickActionButton.iconSize),
        ])
        slot.setContentHuggingPriority(.required, for: .horizontal)

        let leading = PlanThumbnail.make(for: plan, catalogEntry: catalogEntry, size: PlanThumbnail.homeSize)
        let line = UIStackView(arrangedSubviews: [leading, text, slot])
        line.alignment = .center
        line.spacing = 14
        line.isUserInteractionEnabled = false
        pin(line, insets: NSDirectionalEdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0))
        action.translatesAutoresizingMaskIntoConstraints = false
        addSubview(action)
        NSLayoutConstraint.activate([
            action.centerXAnchor.constraint(equalTo: slot.centerXAnchor),
            action.centerYAnchor.constraint(equalTo: slot.centerYAnchor),
        ])

        accessibilityTraits = .button
        accessibilityLabel = [plan.title, detail.text, meta.text].compactMap { $0 }.joined(separator: ", ")
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0.12 : 0.24, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
                self.alpha = self.isHighlighted ? 0.7 : 1
            }
        }
    }
}

/// The plan's direct action on Home: a glass "+" (add to the live workout) or
/// "play" (start one with the plan), or the same with a label on today's card.
/// Opening the plan stays on the row itself.
private final class PlanQuickActionButton: UIButton {
    enum Style { case icon, labeled }
    static let iconSize: CGFloat = 34

    private let style: Style
    private let planTitle: String

    init(style: Style, planTitle: String, onTap: @escaping () -> Void) {
        self.style = style
        self.planTitle = planTitle
        super.init(frame: .zero)
        addAction(UIAction { _ in
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onTap()
        }, for: .touchUpInside)
        if style == .icon {
            NSLayoutConstraint.activate([
                widthAnchor.constraint(equalToConstant: Self.iconSize),
                heightAnchor.constraint(equalToConstant: Self.iconSize),
            ])
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    func apply(sessionActive: Bool, busy: Bool, enabled: Bool) {
        var configuration = UIButton.Configuration.glassOrGray()
        configuration.cornerStyle = .capsule
        configuration.baseForegroundColor = .systemGreen
        configuration.image = UIImage(systemName: sessionActive ? "plus" : "play.fill")
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption1)
            .applying(UIImage.SymbolConfiguration(weight: .bold))
        configuration.showsActivityIndicator = busy
        if style == .labeled {
            configuration.title = AppLanguage.text(sessionActive ? "Add to workout" : "Start workout")
            configuration.imagePadding = 6
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
                return attributes
            }
        } else {
            configuration.contentInsets = .zero
        }
        self.configuration = configuration
        isEnabled = enabled
        accessibilityLabel = String(format: AppLanguage.text(sessionActive ? "Add %@ to current workout" : "Start workout with %@"), planTitle)
    }
}

/// Today's plan, opened up: a "Today" tag, the title and counts, then each
/// exercise with its icon and planned sets.
private final class TodayPlanCard: PressableControl {
    private static let shownExercises = 8
    private var accessibilitySummary: (() -> String)?

    override var accessibilityLabel: String? {
        get { accessibilitySummary?() ?? super.accessibilityLabel }
        set { super.accessibilityLabel = newValue }
    }

    init(plan: UpcomingPlan, exercises: [UpcomingPlan.Exercise], catalogEntry: ((String?, String) -> CatalogExercise?)?,
         action: PlanQuickActionButton) {
        super.init(frame: .zero)
        pressedScale = 0.98
        backgroundColor = Theme.surface
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous

        let tint: UIColor = plan.isGenerated ? .systemPurple : .systemBlue
        let tag = PaddedLabel(insets: UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8))
        tag.text = plan.dayLabel ?? AppLanguage.text("Today")
        tag.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 12, weight: .bold))
        tag.adjustsFontForContentSizeCategory = true
        tag.textColor = tint
        tag.backgroundColor = tint.withAlphaComponent(0.12)
        tag.layer.cornerRadius = 10
        tag.layer.cornerCurve = .continuous
        tag.clipsToBounds = true
        tag.setContentHuggingPriority(.required, for: .horizontal)

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        let tagRow = UIStackView(arrangedSubviews: [tag, UIView(), chevron])
        tagRow.alignment = .center

        let title = UILabel()
        title.text = plan.title
        title.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .systemFont(ofSize: 20, weight: .bold))
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 2

        let setCount = exercises.reduce(0) { $0 + $1.sets.count }
        let meta = UILabel()
        meta.text = [
            "\(plan.exerciseCount) \(AppLanguage.countUnit(plan.exerciseCount, english: ("exercise", "exercises"), ukrainian: ("вправа", "вправи", "вправ")))",
            setCount > 0 ? "\(setCount) \(AppLanguage.countUnit(setCount, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів")))" : nil,
        ].compactMap { $0 }.joined(separator: " · ")
        meta.font = UIFont.preferredFont(forTextStyle: .footnote).withWeight(.medium)
        meta.textColor = .secondaryLabel

        let list = UIStackView()
        list.axis = .vertical
        list.spacing = 12
        for exercise in exercises.prefix(Self.shownExercises) {
            list.addArrangedSubview(TodayPlanExerciseRow(exercise: exercise, entry: catalogEntry?(exercise.exerciseId, exercise.exerciseName)))
        }
        let hidden = max(plan.exerciseCount, exercises.count) - min(exercises.count, Self.shownExercises)
        if hidden > 0 {
            let more = UILabel()
            more.text = AppLanguage.text("+\(hidden) more")
            more.font = UIFont.preferredFont(forTextStyle: .footnote).withWeight(.semibold)
            more.textColor = .secondaryLabel
            list.addArrangedSubview(more)
        }

        let heading = UIStackView(arrangedSubviews: [tagRow, title, meta])
        heading.axis = .vertical
        heading.spacing = 4
        heading.setCustomSpacing(10, after: tagRow)
        var headerViews: [UIView] = [heading]
        // The trained part of the body, zoomed in, beside the title.
        if let map = PlanMuscleMapView(exercises: exercises, catalogEntry: catalogEntry, cornerRadius: 16) {
            map.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                map.widthAnchor.constraint(equalToConstant: 96),
                map.heightAnchor.constraint(equalToConstant: 96),
            ])
            headerViews.append(map)
            // The chevron moves off the tag row so the map can sit in the corner.
            chevron.isHidden = true
        }
        let header = UIStackView(arrangedSubviews: headerViews)
        header.alignment = .top
        header.spacing = 12

        // Content ignores touches so the card opens the plan; the action
        // button is laid over this footer slot and takes its own taps.
        let footer = UIView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.heightAnchor.constraint(equalToConstant: PlanQuickActionButton.iconSize).isActive = true

        let content = UIStackView(arrangedSubviews: [header, list, footer])
        content.axis = .vertical
        content.spacing = 16
        content.isUserInteractionEnabled = false
        pin(content, insets: NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
        action.translatesAutoresizingMaskIntoConstraints = false
        addSubview(action)
        NSLayoutConstraint.activate([
            action.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            action.trailingAnchor.constraint(equalTo: footer.trailingAnchor),
            action.topAnchor.constraint(equalTo: footer.topAnchor),
            action.bottomAnchor.constraint(equalTo: footer.bottomAnchor),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilitySummary = {
            ([tag.text, plan.title, meta.text] + list.arrangedSubviews.map(\.accessibilityLabel))
                .compactMap { $0 }.joined(separator: ", ")
        }
    }

    required init?(coder: NSCoder) {
        nil
    }
}

/// One exercise in today's plan: its icon, name and grouped set targets.
private final class TodayPlanExerciseRow: UIView {
    private let icon = UIImageView()
    private var iconURL: URL?
    private var accessibilitySummary: (() -> String)?

    override var accessibilityLabel: String? {
        get { accessibilitySummary?() ?? super.accessibilityLabel }
        set { super.accessibilityLabel = newValue }
    }

    init(exercise: UpcomingPlan.Exercise, entry: CatalogExercise?) {
        super.init(frame: .zero)
        let name = entry?.displayName ?? AppLanguage.displayName(exercise.exerciseName, category: "exercise")
        let source = ExerciseIcon.source(icon: entry?.icon, title: entry?.name ?? exercise.exerciseName, exerciseType: entry?.exerciseType)
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        icon.tintColor = ExerciseIcon.color(for: entry?.name ?? exercise.exerciseName)
        icon.image = ExerciseIcon.placeholder(for: source)
        if case .remote(let url) = source {
            iconURL = url
            ExerciseIcon.load(url) { [weak self] image in
                DispatchQueue.main.async {
                    guard let self, let image, self.iconURL == url else { return }
                    self.icon.image = image
                }
            }
        }
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 28),
            icon.heightAnchor.constraint(equalToConstant: 28),
        ])

        let title = UILabel()
        title.text = name
        title.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 1

        let sets = SetSummaryLabel(style: .compact) {
            SetSummary(exercise.sets.map(\.summarySet), collapse: true, showsNotes: false)
        }

        let text = UIStackView(arrangedSubviews: [title, sets])
        text.axis = .vertical
        text.spacing = 1

        let line = UIStackView(arrangedSubviews: [icon, text])
        line.alignment = .center
        line.spacing = 12
        pin(line)
        accessibilitySummary = {
            [name, sets.accessibilityLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }

    required init?(coder: NSCoder) {
        nil
    }
}

/// A plan's leading picture: the muscles it trains, or a tinted glass badge
/// (sparkles for Coach's plans) when no exercise has known muscles.
enum PlanThumbnail {
    static let homeSize = CGSize(width: 50, height: 60)

    static func make(for plan: UpcomingPlan, catalogEntry: ((String?, String) -> CatalogExercise?)?, size: CGSize) -> UIView {
        let view: UIView
        if let exercises = plan.exercises,
           let map = PlanMuscleMapView(exercises: exercises, catalogEntry: catalogEntry, cornerRadius: 13) {
            view = map
        } else {
            view = badge(generated: plan.isGenerated, diameter: min(size.width, size.height))
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: size.width),
            view.heightAnchor.constraint(equalToConstant: size.height),
        ])
        return view
    }

    private static func badge(generated: Bool, diameter: CGFloat) -> UIView {
        let tint: UIColor = generated ? .systemPurple : .systemBlue
        let slot = UIView()
        slot.isUserInteractionEnabled = false
        let badge = UIView()
        let glass: UIView
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect()
            effect.tintColor = tint.withAlphaComponent(0.14)
            glass = UIVisualEffectView(effect: effect)
        } else {
            glass = UIView()
            glass.backgroundColor = tint.withAlphaComponent(0.1)
        }
        glass.isUserInteractionEnabled = false
        glass.layer.cornerRadius = diameter / 2
        glass.layer.cornerCurve = .circular
        glass.clipsToBounds = true
        badge.pin(glass)
        let symbol = generated ? "sparkles" : "list.bullet.clipboard"
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)))
        icon.tintColor = tint
        icon.contentMode = .center
        badge.pin(icon)
        badge.translatesAutoresizingMaskIntoConstraints = false
        slot.addSubview(badge)
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: diameter),
            badge.heightAnchor.constraint(equalToConstant: diameter),
            badge.centerXAnchor.constraint(equalTo: slot.centerXAnchor),
            badge.centerYAnchor.constraint(equalTo: slot.centerYAnchor),
        ])
        return slot
    }
}

/// The part of the body a plan trains: each exercise's muscle activations
/// times its planned sets, cropped to the busiest figure (front or back).
final class PlanMuscleMapView: UIView {
    private let canvas = BodyMapCanvasView()

    /// Nil when no exercise in the plan has known muscles.
    init?(exercises: [UpcomingPlan.Exercise], catalogEntry: ((String?, String) -> CatalogExercise?)?, cornerRadius: CGFloat) {
        var usage: [String: MuscleUsage] = [:]
        for exercise in exercises {
            let sets = Double(max(1, exercise.sets.count))
            guard let entry = catalogEntry?(exercise.exerciseId, exercise.exerciseName) else { continue }
            let parts: [(String, Double)] = entry.activations.isEmpty
                ? entry.categories.map { ($0, 1) }
                : entry.activations.map { ($0.muscleName, max(0, min($0.percent, 100)) / 100) }
            for (name, share) in parts {
                let key = WeeklyProgress.normalize(name)
                var item = usage[key] ?? MuscleUsage(name: name, sets: 0, activationWeightedSets: 0)
                item.sets += sets
                item.activationWeightedSets = (item.activationWeightedSets ?? 0) + sets * share
                usage[key] = item
            }
        }
        let regions = WeeklyProgress.regions(from: Array(usage.values))
        guard !regions.isEmpty else { return nil }
        super.init(frame: .zero)
        // The body sits on the same Liquid Glass as the View all button. The
        // glass is rounded with its own corner configuration and never
        // clipped, so it keeps its rim and shadow; only the map inside clips.
        isUserInteractionEnabled = false
        canvas.followsAppAnatomy = true
        // Untrained muscles stay white so the worked ones stand out.
        canvas.inactiveColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 0.78, alpha: 1) : .white
        }
        canvas.setUsage(regions: regions, targets: nil, animated: false)
        canvas.focus = canvas.focusRect(for: regions)
        canvas.layer.cornerRadius = cornerRadius
        canvas.layer.cornerCurve = .continuous
        canvas.clipsToBounds = true
        if #available(iOS 26.0, *) {
            let glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            glass.cornerConfiguration = .corners(radius: .fixed(cornerRadius))
            glass.isUserInteractionEnabled = false
            pin(glass)
            glass.contentView.pin(canvas)
        } else {
            backgroundColor = Theme.secondarySurface
            layer.cornerRadius = cornerRadius
            layer.cornerCurve = .continuous
            pin(canvas)
        }
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) {
        nil
    }
}

/// A one-pixel separator inset past the badge, like a grouped list.
private final class Hairline: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: PlanThumbnail.homeSize.width + 14),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.topAnchor.constraint(equalTo: topAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.hairlineHeight(),
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }
}
