import UIKit

/// What one weekly target counted this week: the live workout's sets, then
/// each finished workout's exercises for that muscle group. "All" merges
/// every group. Ported from SGym's `WeeklyCategoryActivitySheet`, which reads
/// the same `home:weeklyCategoryActivity` query.
final class WeeklyTargetDetailViewController: UIViewController, UIScrollViewDelegate {
    struct Activity: Decodable {
        let categoryName: String
        let sessions: [Session]
        let lastExercise: LastExercise?
    }

    struct Session: Decodable {
        let sessionId: String
        let startedAt: Double
        let title: String?
        var exercises: [Exercise]
    }

    struct Exercise: Decodable {
        let exerciseName: String
        let setCount: Int
        var exerciseType: String? = nil
        var icon: String? = nil
        var sets: [SetDetail] = []
        /// Set for "All", where rows mix groups.
        var groupName: String?

        private enum CodingKeys: String, CodingKey { case exerciseName, setCount, exerciseType, icon, sets, groupName }

        init(exerciseName: String, setCount: Int, exerciseType: String? = nil, icon: String? = nil, sets: [SetDetail] = [], groupName: String? = nil) {
            self.exerciseName = exerciseName
            self.setCount = setCount
            self.exerciseType = exerciseType
            self.icon = icon
            self.sets = sets
            self.groupName = groupName
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            exerciseName = try values.decode(String.self, forKey: .exerciseName)
            setCount = try values.decode(Int.self, forKey: .setCount)
            exerciseType = try values.decodeIfPresent(String.self, forKey: .exerciseType)
            icon = try values.decodeIfPresent(String.self, forKey: .icon)
            sets = try values.decodeIfPresent([SetDetail].self, forKey: .sets) ?? []
            groupName = try values.decodeIfPresent(String.self, forKey: .groupName)
        }
    }

    struct SetDetail: Decodable {
        var kind: String
        var reps: Double?
        var weightLb: Double?
        var durationMinutes: Double?
        var durationSeconds: Double?
        var distanceMiles: Double?
        var effort: Double?
        var quality: Double?

        var historySet: HistorySet {
            switch kind {
            case "holds": HistorySet(kind: kind, reps: durationSeconds ?? 0, weight: quality ?? 0, weightLb: weightLb)
            case "activity": HistorySet(kind: kind, reps: durationMinutes ?? 0, weight: effort ?? 0)
            case "cardio": HistorySet(kind: kind, reps: durationMinutes ?? 0, weight: distanceMiles ?? 0)
            default: HistorySet(kind: "strength", reps: reps ?? 0, weight: weightLb ?? 0)
            }
        }
    }

    struct LastExercise: Decodable {
        let exerciseName: String
        let trainedAt: Double
        let setCount: Int
    }

    private let store: GymStore
    private let item: WeeklyProgress.Item
    /// Every target, so "All" can ask each group for its sets.
    private let targets: [WeeklyTarget]
    /// Opens the live workout.
    var onOpenLiveWorkout: (() -> Void)?

    private var activity: Activity?
    private var loadError: String?

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let content = UIStackView()
    private let nameLabel = UILabel()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEEMMMd")
        return formatter
    }()

    init(store: GymStore, item: WeeklyProgress.Item, targets: [WeeklyTarget]) {
        self.store = store
        self.item = item
        self.targets = targets
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // The header shows the name; the bar takes it once the header scrolls away.
        navigationItem.title = nil
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        view.backgroundColor = Theme.pageBackground

        scroll.alwaysBounceVertical = true
        scroll.delegate = self
        if #available(iOS 26.0, *) {
            scroll.topEdgeEffect.style = .soft
            scroll.bottomEdgeEffect.style = .soft
        }
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 28
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])

        stack.addArrangedSubview(header())

        content.axis = .vertical
        content.spacing = 12
        stack.addArrangedSubview(content)
        render()
        load()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Sets logged in the live workout since the last visit.
        if isViewLoaded, activity != nil { render() }
    }

    // MARK: Loading

    private func load() {
        Task {
            do {
                activity = try await fetch()
                loadError = activity == nil ? "This muscle group's activity is unavailable." : nil
            } catch {
                loadError = error.localizedDescription
            }
            render()
        }
    }

    private func fetch() async throws -> Activity? {
        let timeZone = TimeZone.current.identifier
        guard item.isAll else {
            return try await store.featureQuery("home:weeklyCategoryActivity", args: ["categoryId": item.id, "timeZone": timeZone])
        }
        // The query takes one group, so "All" asks each and merges by workout.
        let groups = targets.filter { $0.id != "all" }
        let results = try await withThrowingTaskGroup(of: (Int, Activity?).self) { group in
            for (index, target) in groups.enumerated() {
                group.addTask {
                    let activity: Activity? = try await self.store.featureQuery(
                        "home:weeklyCategoryActivity", args: ["categoryId": target.id, "timeZone": timeZone]
                    )
                    return (index, activity)
                }
            }
            var results: [(Int, Activity?)] = []
            for try await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.compactMap(\.1)
        }
        var sessions: [String: Session] = [:]
        for activity in results {
            for session in activity.sessions {
                let tagged = session.exercises.map { exercise -> Exercise in
                    var exercise = exercise
                    exercise.groupName = activity.categoryName
                    return exercise
                }
                if sessions[session.sessionId] == nil {
                    var copy = session
                    copy.exercises = tagged
                    sessions[session.sessionId] = copy
                } else {
                    sessions[session.sessionId]?.exercises += tagged
                }
            }
        }
        return Activity(
            categoryName: item.name,
            sessions: sessions.values.sorted { $0.startedAt > $1.startedAt },
            lastExercise: nil
        )
    }

    /// The live workout's logged sets that count toward this target, the same
    /// way Home's tile counts them (each exercise credits its main group).
    private func liveExercises() -> [Exercise] {
        guard let session = store.session else { return [] }
        let byId = Dictionary(store.catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let wanted = WeeklyProgress.normalize(item.name)
        return session.exercises.compactMap { exercise in
            let sets = exercise.loggedSets.count
            guard sets > 0, let entry = byId[exercise.exerciseId] else { return nil }
            let group = MuscleGroup.of(entry)
            guard group != .other else { return nil }
            guard item.isAll || WeeklyProgress.normalize(group.rawValue) == wanted else { return nil }
            let catalogExercise = byId[exercise.exerciseId]
            let details = exercise.loggedSets.map { set in
                SetDetail(kind: set.metrics.kind, reps: set.metrics.reps, weightLb: set.metrics.weightLb,
                          durationMinutes: set.metrics.durationMinutes, durationSeconds: set.metrics.durationSeconds,
                          distanceMiles: set.metrics.distanceMiles, effort: set.metrics.effort, quality: set.metrics.quality)
            }
            return Exercise(exerciseName: exercise.name, setCount: sets, exerciseType: catalogExercise?.exerciseType,
                            icon: catalogExercise?.icon, sets: details, groupName: item.isAll ? group.rawValue : nil)
        }
    }

    // MARK: Header

    /// Name, when it was last trained, and this week's sets against the target.
    private func header() -> UIView {
        nameLabel.text = item.isAll ? "This week" : item.name
        nameLabel.font = .rounded(30, .bold)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.numberOfLines = 0
        nameLabel.accessibilityTraits = .header

        let subtitle = UILabel()
        if item.isAll {
            subtitle.text = "All muscle groups"
        } else if let ago = WeeklyProgress.lastTrainedText(item) {
            subtitle.text = "Last trained " + (ago.hasSuffix("ago") ? ago : ago.lowercased())
        } else {
            subtitle.text = "Not trained yet"
        }
        subtitle.font = .preferredFont(forTextStyle: .subheadline)
        subtitle.textColor = .secondaryLabel
        subtitle.numberOfLines = 0
        let titles = UIStackView(arrangedSubviews: [nameLabel, subtitle])
        titles.axis = .vertical
        titles.spacing = 2

        let count = UILabel()
        let countText = NSMutableAttributedString(string: "\(item.totalSets)", attributes: [
            .font: UIFont.rounded(34, .bold), .foregroundColor: UIColor.label,
        ])
        countText.append(NSAttributedString(string: " / \(item.targetSets) sets", attributes: [
            .font: UIFont.rounded(17, .semibold), .foregroundColor: UIColor.secondaryLabel,
        ]))
        count.attributedText = countText
        count.setContentCompressionResistancePriority(.required, for: .horizontal)

        let remaining = max(0, item.targetSets - item.totalSets)
        let status = UILabel()
        status.font = .rounded(15, .semibold)
        status.textAlignment = .right
        if item.targetSets > 0, remaining == 0 {
            let done = NSMutableAttributedString(attachment: NSTextAttachment(image: UIImage(systemName: "checkmark.circle.fill")!.withTintColor(.systemGreen, renderingMode: .alwaysOriginal)))
            done.append(NSAttributedString(string: " Target hit"))
            status.attributedText = done
            status.textColor = .systemGreen
        } else if item.targetSets > 0 {
            status.text = "\(remaining) to go"
            status.textColor = .secondaryLabel
        }
        let countRow = UIStackView(arrangedSubviews: [count, status])
        countRow.alignment = .lastBaseline
        countRow.spacing = 8

        let progress = UIStackView(arrangedSubviews: [countRow])
        progress.axis = .vertical
        progress.spacing = 10
        // An all-empty track only adds noise; show it once something counts.
        if item.totalSets > 0, item.targetSets > 0 {
            let bar = TargetProgressBar(item: item)
            bar.heightAnchor.constraint(equalToConstant: 8).isActive = true
            progress.addArrangedSubview(bar)
        }

        let header = UIStackView(arrangedSubviews: [titles, progress])
        header.axis = .vertical
        header.spacing = 16
        header.isAccessibilityElement = true
        header.accessibilityTraits = .header
        header.accessibilityLabel = [nameLabel.text, subtitle.text, "\(item.totalSets) of \(item.targetSets) sets", status.attributedText?.string ?? status.text]
            .compactMap { $0 }.joined(separator: ", ")
        return header
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let nameBottom = nameLabel.convert(nameLabel.bounds, to: scrollView).maxY
        let showsTitle = scrollView.contentOffset.y + scrollView.adjustedContentInset.top > nameBottom
        let title = showsTitle ? nameLabel.text : nil
        if navigationItem.title != title { navigationItem.title = title }
    }

    // MARK: Rendering

    private func render() {
        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let live = liveExercises()
        guard let activity else {
            if !live.isEmpty { content.addArrangedSubview(liveCard(live)) }
            content.addArrangedSubview(Self.message(loadError.map { "Couldn’t load this week.\n\($0)" } ?? "Loading…"))
            return
        }

        let sessions = activity.sessions
        let exerciseCount = sessions.reduce(live.count) { $0 + $1.exercises.count }
        let workoutCount = sessions.count + (live.isEmpty ? 0 : 1)

        guard workoutCount > 0 else {
            content.addArrangedSubview(emptyNote(activity))
            if let last = activity.lastExercise {
                content.setCustomSpacing(28, after: content.arrangedSubviews.last!)
                content.addArrangedSubview(Self.sectionHeader("Last time", detail: title(for: Date(timeIntervalSince1970: last.trainedAt / 1000))))
                content.addArrangedSubview(lastTimeCard(last))
            }
            return
        }

        let summary = [
            workoutCount == 1 ? "1 workout" : "\(workoutCount) workouts",
            exerciseCount == 1 ? "1 exercise" : "\(exerciseCount) exercises",
        ].joined(separator: " · ")
        content.addArrangedSubview(Self.sectionHeader("This week", detail: summary))
        if !live.isEmpty { content.addArrangedSubview(liveCard(live)) }
        for session in sessions { content.addArrangedSubview(sessionCard(session)) }
    }

    private func liveCard(_ exercises: [Exercise]) -> UIView {
        let card = WorkoutCardView(title: "Now", subtitle: "Live workout", exercises: exercises, live: true)
        card.addAction(UIAction { [weak self] _ in self?.onOpenLiveWorkout?() }, for: .touchUpInside)
        return card
    }

    private func sessionCard(_ session: Session) -> UIView {
        let date = Date(timeIntervalSince1970: session.startedAt / 1000)
        let title = title(for: date)
        let card = WorkoutCardView(title: title, subtitle: session.title, exercises: session.exercises, live: false)
        card.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.navigationController?.pushViewController(PastWorkoutViewController(store: self.store, id: session.sessionId), animated: true)
        }, for: .touchUpInside)
        return card
    }

    /// A quiet line on the page rather than a card of its own.
    private func emptyNote(_ activity: Activity) -> UIView {
        let label = UILabel()
        label.text = item.isAll
            ? "Nothing logged yet. Finished workouts will show up here."
            : "No \(activity.categoryName.lowercased()) sets logged this week."
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        return label
    }

    private func lastTimeCard(_ last: LastExercise) -> UIView {
        Self.card([Self.exerciseRow(Exercise(exerciseName: last.exerciseName, setCount: last.setCount))], spacing: 0, padding: 14)
    }

    private static func sectionHeader(_ title: String, detail: String? = nil) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .headline)
        label.accessibilityTraits = .header
        label.setContentHuggingPriority(.required, for: .horizontal)
        let detailLabel = UILabel()
        detailLabel.text = detail
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.textColor = .secondaryLabel
        detailLabel.textAlignment = .right
        detailLabel.isHidden = detail == nil
        let row = UIStackView(arrangedSubviews: [label, detailLabel])
        row.alignment = .firstBaseline
        row.spacing = 8
        return row
    }

    private func title(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return Self.dateFormatter.string(from: date)
    }

    fileprivate static func exerciseRow(_ exercise: Exercise) -> UIView {
        let row = UIView()
        row.isUserInteractionEnabled = false

        let name = UILabel()
        name.text = exercise.exerciseName
        name.font = .preferredFont(forTextStyle: .subheadline)
        name.numberOfLines = 2
        let group = UILabel()
        group.text = exercise.groupName
        group.font = .preferredFont(forTextStyle: .caption1)
        group.textColor = .secondaryLabel
        group.isHidden = exercise.groupName == nil
        let names = UIStackView(arrangedSubviews: [name, group])
        names.axis = .vertical
        names.spacing = 1

        let setSummary: UILabel
        if exercise.sets.isEmpty {
            let count = UILabel()
            count.text = "\(exercise.setCount) " + AppLanguage.countUnit(
                exercise.setCount, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів")
            )
            count.font = .preferredFont(forTextStyle: .subheadline)
            count.adjustsFontForContentSizeCategory = true
            count.textColor = .secondaryLabel
            count.numberOfLines = 0
            setSummary = count
        } else {
            setSummary = SetSummaryLabel {
                SetSummary(exercise.sets.map { $0.historySet.summarySet })
            }
        }

        let icon = UIImageView()
        let source = ExerciseIcon.source(icon: exercise.icon, title: exercise.exerciseName, exerciseType: exercise.exerciseType)
        icon.image = ExerciseIcon.placeholder(for: source)
        icon.tintColor = ExerciseIcon.color(for: exercise.exerciseName)
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 36), icon.heightAnchor.constraint(equalToConstant: 36)])
        if case .remote(let url) = source {
            ExerciseIcon.load(url) { [weak icon] image in icon?.image = image }
        }

        let details = UIStackView(arrangedSubviews: [names, setSummary])
        details.axis = .vertical
        details.spacing = 4
        let line = UIStackView(arrangedSubviews: [icon, details])
        line.axis = .horizontal
        line.alignment = .center
        line.spacing = 12
        row.pin(line)
        row.isAccessibilityElement = true
        row.accessibilityLabel = [exercise.exerciseName, exercise.groupName, setSummary.accessibilityLabel ?? setSummary.text].compactMap { $0 }.joined(separator: ", ")
        return row
    }

    private static func card(_ views: [UIView], spacing: CGFloat, padding: CGFloat = 16, radius: CGFloat = 18) -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = radius
        card.layer.cornerCurve = .continuous
        let inner = UIStackView(arrangedSubviews: views)
        inner.axis = .vertical
        inner.spacing = spacing
        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: padding),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -padding),
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: padding),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -padding),
        ])
        return card
    }

    private static func message(_ text: String) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }
}

/// One workout: its day and name, a chevron, and the exercises that counted.
/// Tapping opens that workout.
private final class WorkoutCardView: UIControl {
    private let pressTint = UIView()

    init(title: String, subtitle: String?, exercises: [WeeklyTargetDetailViewController.Exercise], live: Bool) {
        super.init(frame: .zero)
        backgroundColor = Theme.surface
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous

        pressTint.backgroundColor = UIColor.label.withAlphaComponent(0.05)
        pressTint.layer.cornerRadius = 18
        pressTint.layer.cornerCurve = .continuous
        pressTint.alpha = 0
        pressTint.isUserInteractionEnabled = false
        pressTint.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pressTint)

        let heading = UILabel()
        heading.text = title
        heading.font = .rounded(17, .semibold)
        heading.setContentHuggingPriority(.required, for: .horizontal)
        let sub = UILabel()
        sub.text = subtitle
        sub.font = .preferredFont(forTextStyle: .subheadline)
        sub.textColor = live ? .systemGreen : .secondaryLabel
        sub.isHidden = subtitle?.isEmpty ?? true
        sub.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var headerViews: [UIView] = [heading, sub, spacer, chevron]
        if live {
            let dot = UIView()
            dot.backgroundColor = .systemGreen
            dot.layer.cornerRadius = 4
            dot.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 8), dot.heightAnchor.constraint(equalToConstant: 8)])
            headerViews.insert(dot, at: 0)
        }
        let header = UIStackView(arrangedSubviews: headerViews)
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 8

        // Exercises share the card, split by hairlines instead of nested tiles.
        var rows: [UIView] = []
        for (index, exercise) in exercises.enumerated() {
            if index > 0 { rows.append(Self.separator()) }
            rows.append(WeeklyTargetDetailViewController.exerciseRow(exercise))
        }
        let inner = UIStackView(arrangedSubviews: [header] + rows)
        inner.axis = .vertical
        inner.spacing = 10
        inner.setCustomSpacing(14, after: header)
        inner.isUserInteractionEnabled = false
        inner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(inner)
        NSLayoutConstraint.activate([
            pressTint.topAnchor.constraint(equalTo: topAnchor),
            pressTint.bottomAnchor.constraint(equalTo: bottomAnchor),
            pressTint.leadingAnchor.constraint(equalTo: leadingAnchor),
            pressTint.trailingAnchor.constraint(equalTo: trailingAnchor),
            inner.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            inner.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            inner.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            inner.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        let sets = exercises.reduce(0) { $0 + $1.setCount }
        accessibilityLabel = [title, subtitle, "\(exercises.count) exercises, \(sets) sets"].compactMap { $0 }.joined(separator: ", ")
        accessibilityHint = live ? "Opens the live workout" : "Opens this workout"
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// A hairline that starts under the exercise name, past the icon.
    private static func separator() -> UIView {
        let line = UIView()
        line.backgroundColor = .separator
        let wrapper = UIView()
        line.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: wrapper.topAnchor),
            line.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 48),
            line.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            line.hairlineHeight(),
        ])
        return wrapper
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            UIView.animate(withDuration: isHighlighted ? 0.1 : 0.16, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                self.pressTint.alpha = self.isHighlighted ? 1 : 0
            }
        }
    }
}

/// One continuous bar: finished sets solid, the live workout's sets faded.
private final class TargetProgressBar: UIView {
    private let item: WeeklyProgress.Item

    init(item: WeeklyProgress.Item) {
        self.item = item
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func draw(_ rect: CGRect) {
        let radius = bounds.height / 2
        UIColor.secondaryLabel.withAlphaComponent(0.16).setFill()
        UIBezierPath(roundedRect: bounds, cornerRadius: radius).fill()
        guard item.targetSets > 0 else { return }
        let color = WeeklyProgress.progressColor(item).resolvedColor(with: traitCollection)
        func width(_ sets: Int) -> CGFloat {
            let ratio = min(1, CGFloat(sets) / CGFloat(item.targetSets))
            return sets > 0 ? max(bounds.height, bounds.width * ratio) : 0
        }
        let clip = UIBezierPath(roundedRect: bounds, cornerRadius: radius)
        clip.addClip()
        color.withAlphaComponent(0.42).setFill()
        UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: width(item.totalSets), height: bounds.height), cornerRadius: radius).fill()
        color.setFill()
        UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: width(item.completedSets), height: bounds.height), cornerRadius: radius).fill()
    }
}
