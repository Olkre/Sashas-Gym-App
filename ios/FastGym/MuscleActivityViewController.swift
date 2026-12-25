import UIKit

/// What was done for one muscle. The sheet carries its own body map, so
/// another muscle is one tap away and the details follow the selection.
final class MuscleActivityViewController: UIViewController, UIAdaptivePresentationControllerDelegate {
    enum Scope {
        /// One workout, live or finished; read again on each render.
        case workout(() -> WorkoutSession?, live: Bool)
        /// The week starting on this date.
        case week(Date)
        /// No period of its own, only history.
        case recent
    }

    /// One exercise's work for the selected muscle.
    struct Work: Equatable {
        var exercise: SessionExercise
        /// How much the exercise works the muscle, 0...100.
        var percent: Double

        /// Same cut-off the body map uses for primary work.
        var isDirect: Bool { percent >= 60 }
    }

    struct Totals: Equatable {
        var direct = 0
        var assisting = 0
        /// Pounds lifted in direct sets.
        var volume = 0.0
    }

    /// The exercises in a workout that work a region, strongest first.
    static func work(in session: WorkoutSession?, regions: Set<Int>, catalog: [String: CatalogExercise]) -> [Work] {
        guard let session else { return [] }
        return session.exercises.compactMap { exercise -> Work? in
            guard !exercise.loggedSets.isEmpty, let entry = catalog[exercise.exerciseId] else { return nil }
            let percent: Double
            if entry.activations.isEmpty {
                percent = entry.categories.contains { !regions.isDisjoint(with: WeeklyProgress.regionIDs(for: $0)) } ? 100 : 0
            } else {
                percent = entry.activations.filter { !regions.isDisjoint(with: WeeklyProgress.regionIDs(for: $0.muscleName)) }
                    .map(\.percent).max() ?? 0
            }
            return percent > 0 ? Work(exercise: exercise, percent: min(100, percent)) : nil
        }.sorted { $0.percent > $1.percent }
    }

    static func totals(_ work: [Work]) -> Totals {
        work.reduce(into: Totals()) { totals, item in
            let sets = item.exercise.loggedSets
            guard item.isDirect else { totals.assisting += sets.count; return }
            totals.direct += sets.count
            totals.volume += sets.filter { $0.metrics.kind == "strength" }.reduce(0) { $0 + $1.metrics.reps * $1.metrics.weightLb }
        }
    }

    private let store: GymStore
    private let scope: Scope
    private var region: Int
    /// Keeps the map on the page behind in step; nil clears it.
    private let onSelection: (Int?) -> Void

    private var history: [WorkoutSession] = []
    private var loading = true
    private var loadFailed = false
    private var observer: UUID?
    private var lastLive: WorkoutSession?

    private let scroll = UIScrollView()
    private let columns = UIStackView()
    private let canvas = BodyMapCanvasView()
    private lazy var map = ZoomableBodyMapView(canvas: canvas)
    private let content = UIStackView()
    private lazy var mapHeight = map.heightAnchor.constraint(equalToConstant: 260)

    private var catalog: [String: CatalogExercise] {
        Dictionary(store.catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Presents the sheet for a muscle and highlights it on the tapped map.
    static func present(region: Int, scope: Scope, store: GymStore, canvas: BodyMapCanvasView?, from presenter: UIViewController) {
        guard presenter.presentedViewController == nil else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        let controller = MuscleActivityViewController(store: store, scope: scope, region: region) { [weak canvas] id in
            canvas?.select(id, animated: true)
        }
        canvas?.select(region, animated: true)
        let sheet = UINavigationController(rootViewController: controller)
        sheet.modalPresentationStyle = .pageSheet
        sheet.presentationController?.delegate = controller
        if let presentation = sheet.sheetPresentationController {
            // Just short of full height, where iOS 26 draws the sheet as Liquid Glass.
            presentation.detents = [.custom { $0.maximumDetentValue * 0.86 }, .large()]
            presentation.prefersGrabberVisible = true
        }
        presenter.present(sheet, animated: true)
    }

    private init(store: GymStore, scope: Scope, region: Int, onSelection: @escaping (Int?) -> Void) {
        self.store = store
        self.scope = scope
        self.region = region
        self.onSelection = onSelection
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 26.0, *) {
            view.backgroundColor = .clear
        } else {
            view.backgroundColor = Theme.pageBackground
        }
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.onSelection(nil)
            self?.dismiss(animated: true)
        })

        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        canvas.fill = 1
        canvas.inactiveColor = UIColor.label.withAlphaComponent(0.14)
        map.onRegionTap = { [weak self] id in self?.select(id) }
        canvas.setRegionActions { [weak self] id in self?.select(id) }
        content.axis = .vertical
        content.spacing = 12
        columns.axis = .vertical
        columns.spacing = 16
        columns.addArrangedSubview(map)
        columns.addArrangedSubview(content)
        columns.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(columns)
        NSLayoutConstraint.activate([
            mapHeight,
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            columns.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            columns.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            columns.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            columns.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])
        lastLive = store.session
        observer = store.observe { [weak self] in
            guard let self, self.store.session != self.lastLive else { return }
            self.lastLive = self.store.session
            self.render(animated: false)
        }
        render(animated: false)
        canvas.select(region, animated: false)
        load()
    }

    deinit {
        guard let observer else { return }
        let store = store
        Task { @MainActor in store.stopObserving(observer) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        canvas.select(region, animated: true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Side by side on a wide sheet, such as the open iPhone Duo.
        let wide = view.safeAreaLayoutGuide.layoutFrame.width >= 560
            && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let axis: NSLayoutConstraint.Axis = wide ? .horizontal : .vertical
        guard columns.axis != axis else { return }
        columns.axis = axis
        columns.alignment = wide ? .top : .fill
        columns.distribution = wide ? .fillEqually : .fill
        mapHeight.constant = wide ? 320 : 260
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        onSelection(nil)
    }

    // MARK: Selection

    private func select(_ id: Int) {
        guard id != region else { return }
        region = id
        UISelectionFeedbackGenerator().selectionChanged()
        canvas.select(id, animated: true)
        onSelection(id)
        render(animated: true)
        UIAccessibility.post(notification: .announcement, argument: muscleName)
    }

    private var muscleName: String {
        (canvas.gender == .female && region == 1 ? "Chest" : WeeklyProgress.regionName(region)).map { AppLanguage.displayName($0, category: "muscle") } ?? ""
    }

    // MARK: Loading

    private struct Summary: Decodable {
        var id: String
        var startedAt: Double
    }

    private func load() {
        loading = true
        loadFailed = false
        Task {
            do {
                // Older weeks need a longer list to reach back to them.
                let older = weekRange.map { $0.upperBound <= Date() } ?? false
                let all: [Summary] = try await store.featureQuery("home:recentSessions", args: ["limit": older ? 100 : 20])
                let end = weekRange?.upperBound ?? .distantFuture
                let before = all.filter { Self.date($0.startedAt) < end }
                let inWeek = before.filter { weekRange?.contains(Self.date($0.startedAt)) ?? false }
                let wanted = Array((inWeek + before.filter { item in !inWeek.contains { $0.id == item.id } }).prefix(max(14, inWeek.count)))
                let store = store
                var loaded: [WorkoutSession] = []
                await withTaskGroup(of: WorkoutSession?.self) { group in
                    for item in wanted {
                        group.addTask {
                            (try? await store.featureQuery("sessions:getMineByIdWithSets", args: ["sessionId": item.id]) as WorkoutSession?) ?? nil
                        }
                    }
                    for await workout in group { if let workout { loaded.append(workout) } }
                }
                history = loaded.sorted { $0.startedAt > $1.startedAt }
                loadFailed = loaded.count < wanted.count
            } catch {
                loadFailed = true
            }
            loading = false
            render(animated: true)
        }
    }

    private static func date(_ milliseconds: Double) -> Date {
        Date(timeIntervalSince1970: milliseconds / 1000)
    }

    private var weekRange: Range<Date>? {
        guard case .week(let start) = scope,
              let end = Calendar.current.date(byAdding: .day, value: 7, to: start) else { return nil }
        return start..<end
    }

    /// Workouts in the period, newest first, and the rest of the history.
    private func split() -> (period: [WorkoutSession], earlier: [WorkoutSession]) {
        let finished = history.filter { $0.status != "active" && $0.id != store.session?.id }
        switch scope {
        case .workout(let session, _):
            guard let session = session() else { return ([], finished) }
            return ([session], finished.filter { $0.id != session.id && $0.startedAt < session.startedAt })
        case .week:
            guard let range = weekRange else { return ([], finished) }
            let live = store.session.map { [$0] } ?? []
            return ((live + finished).filter { range.contains(Self.date($0.startedAt)) },
                    finished.filter { Self.date($0.startedAt) < range.lowerBound })
        case .recent:
            return ([], finished)
        }
    }

    private var scopeTitle: String {
        switch scope {
        case .workout(_, let live): return AppLanguage.text(live ? "This session" : "This workout")
        case .week(let start):
            if weekRange?.contains(Date()) == true { return AppLanguage.text("This week") }
            let date = start.formatted(.dateTime.month(.abbreviated).day().locale(AppLanguage.locale))
            return String(format: AppLanguage.text("Week of %@"), locale: AppLanguage.locale, date)
        case .recent: return AppLanguage.text("Recent")
        }
    }

    // MARK: Rendering

    private func render(animated: Bool) {
        let catalog = catalog
        // The female figure draws the whole chest as one region.
        let regions: Set<Int> = canvas.gender == .female && region == 1 ? [1, 2] : [region]
        let (period, earlier) = split()
        let shown = period.isEmpty && isRecent ? earlier : period
        var usage: [MuscleUsage] = []
        for session in shown { usage += WeeklyProgress.sessionUsage(session: session, catalog: store.catalog) }
        canvas.setUsage(regions: WeeklyProgress.regions(from: usage), targets: nil, animated: false)

        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        func matches(_ sessions: [WorkoutSession]) -> [(WorkoutSession, [Work])] {
            sessions.compactMap { session in
                let work = Self.work(in: session, regions: regions, catalog: catalog)
                return work.isEmpty ? nil : (session, work)
            }
        }
        let current = matches(period)
        let past = matches(earlier)
        let totals = Self.totals((isRecent ? past : current).flatMap(\.1))

        content.addArrangedSubview(header(totals))
        if !isRecent {
            if current.isEmpty {
                // A week's workouts arrive with the history.
                let waiting = loading && weekRange != nil
                content.addArrangedSubview(note(AppLanguage.text(waiting ? "Loading…" : "No sets for this muscle yet.")))
            }
            for (session, work) in current {
                if weekRange != nil { content.addArrangedSubview(workoutButton(session)) }
                addRows(work, catalog: catalog)
            }
        }
        if !past.isEmpty {
            content.setCustomSpacing(28, after: content.arrangedSubviews.last!)
            let title = UILabel()
            title.text = AppLanguage.text(isRecent ? "Recent" : "Earlier")
            title.font = .preferredFont(forTextStyle: .headline)
            title.adjustsFontForContentSizeCategory = true
            title.accessibilityTraits = .header
            content.addArrangedSubview(title)
            for (session, work) in past.prefix(5) {
                content.addArrangedSubview(workoutButton(session))
                addRows(work, catalog: catalog)
            }
        } else if loading, weekRange == nil || !current.isEmpty {
            content.addArrangedSubview(note(AppLanguage.text("Loading…")))
        } else if isRecent, !loading, !loadFailed {
            content.addArrangedSubview(note(AppLanguage.text("No sets for this muscle yet.")))
        }
        if loadFailed {
            content.addArrangedSubview(note(AppLanguage.text("Some workouts couldn’t load.")))
            var retry = UIButton.Configuration.glassOrGray()
            retry.title = AppLanguage.text("Try again")
            retry.cornerStyle = .capsule
            let button = UIButton(configuration: retry, primaryAction: UIAction { [weak self] _ in
                self?.load()
                self?.render(animated: false)
            })
            let row = UIStackView(arrangedSubviews: [button, UIView()])
            content.addArrangedSubview(row)
        }
        guard animated, view.window != nil else { return }
        view.layoutIfNeeded()
        BlurReveal.stagger(Array(content.arrangedSubviews.prefix(10)))
    }

    private var isRecent: Bool {
        if case .recent = scope { return true }
        return false
    }

    private func header(_ totals: Totals) -> UIView {
        let name = UILabel()
        name.text = muscleName
        name.font = UIFontMetrics(forTextStyle: .title1).scaledFont(for: .rounded(30, .bold))
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 0
        name.accessibilityTraits = .header
        let period = UILabel()
        period.text = scopeTitle
        period.font = .preferredFont(forTextStyle: .subheadline)
        period.adjustsFontForContentSizeCategory = true
        period.textColor = .secondaryLabel

        var stats = [stat("\(totals.direct)", AppLanguage.text("Direct sets")), stat("\(totals.assisting)", AppLanguage.text("Assisting sets"))]
        if totals.volume > 0 {
            let value = WeightUnit.current.display(pounds: totals.volume).rounded().formatted(.number.locale(AppLanguage.locale))
            stats.append(stat("\(value) \(WeightUnit.current.rawValue)", AppLanguage.text("Volume")))
        }
        let row = UIStackView(arrangedSubviews: stats)
        row.spacing = 24
        row.alignment = .top
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            row.axis = .vertical
            row.alignment = .leading
        } else {
            row.addArrangedSubview(UIView())
        }
        let stack = UIStackView(arrangedSubviews: [name, period, row])
        stack.axis = .vertical
        stack.spacing = 2
        stack.setCustomSpacing(14, after: period)
        return stack
    }

    private func stat(_ value: String, _ label: String) -> UIView {
        let number = UILabel()
        number.text = value
        number.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .rounded(22, .bold))
        number.adjustsFontForContentSizeCategory = true
        let caption = UILabel()
        caption.text = label
        caption.font = .preferredFont(forTextStyle: .caption1)
        caption.adjustsFontForContentSizeCategory = true
        caption.textColor = .secondaryLabel
        let stack = UIStackView(arrangedSubviews: [number, caption])
        stack.axis = .vertical
        stack.isAccessibilityElement = true
        stack.accessibilityLabel = "\(label), \(value)"
        return stack
    }

    private func note(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        return label
    }

    /// The workout's day; opens it.
    private func workoutButton(_ session: WorkoutSession) -> UIView {
        let live = session.id == store.session?.id
        let date = Self.date(session.startedAt)
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 0, bottom: 4, trailing: 0)
        configuration.baseForegroundColor = live ? .systemGreen : .secondaryLabel
        if live {
            configuration.title = AppLanguage.text("Now")
        } else if Calendar.current.isDateInToday(date) {
            configuration.title = AppLanguage.text("Today")
        } else if Calendar.current.isDateInYesterday(date) {
            configuration.title = AppLanguage.text("Yesterday")
        } else {
            configuration.title = date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(AppLanguage.locale))
        }
        if !live {
            configuration.image = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            configuration.imagePlacement = .trailing
            configuration.imagePadding = 5
        }
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
            return attributes
        }
        let button = UIButton(configuration: configuration, primaryAction: live ? nil : UIAction { [weak self] _ in
            guard let self else { return }
            self.navigationController?.pushViewController(PastWorkoutViewController(store: self.store, id: session.id), animated: true)
        })
        button.contentHorizontalAlignment = .leading
        button.isUserInteractionEnabled = !live
        return button
    }

    private func addRows(_ work: [Work], catalog: [String: CatalogExercise]) {
        for item in work { content.addArrangedSubview(row(item, entry: catalog[item.exercise.exerciseId])) }
    }

    private func row(_ item: Work, entry: CatalogExercise?) -> UIView {
        let icon = UIImageView()
        let source = ExerciseIcon.source(icon: entry?.icon, title: item.exercise.name, exerciseType: item.exercise.exerciseType)
        icon.image = ExerciseIcon.placeholder(for: source)
        icon.tintColor = ExerciseIcon.color(for: item.exercise.name)
        icon.contentMode = .scaleAspectFit
        icon.widthAnchor.constraint(equalToConstant: 36).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 36).isActive = true
        if case .remote(let url) = source {
            ExerciseIcon.load(url) { [weak icon] image in if let image { icon?.image = image } }
        }
        let name = UILabel()
        name.text = entry?.displayName ?? item.exercise.name
        name.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        name.numberOfLines = 2
        let role = UILabel()
        role.text = AppLanguage.text(item.isDirect ? "Direct" : "Assisting") + " · \(Int(item.percent.rounded()))%"
        role.font = .preferredFont(forTextStyle: .caption1)
        role.textColor = .secondaryLabel
        let logged = item.exercise.loggedSets
        let sets = SetSummaryLabel {
            SetSummary(logged.map { set in
                let m = set.metrics
                switch m.kind {
                case "holds": return HistorySet(kind: m.kind, reps: m.durationSeconds, weight: m.quality, weightLb: m.weightLb).summarySet
                case "cardio": return HistorySet(kind: m.kind, reps: m.durationMinutes, weight: m.distanceMiles).summarySet
                case "activity": return HistorySet(kind: m.kind, reps: m.durationMinutes, weight: m.effort).summarySet
                default: return HistorySet(kind: "strength", reps: m.reps, weight: m.weightLb).summarySet
                }
            })
        }
        let details = UIStackView(arrangedSubviews: [name, sets, role])
        details.axis = .vertical
        details.spacing = 3
        let line = UIStackView(arrangedSubviews: [icon, details])
        line.alignment = .center
        line.spacing = 12
        line.isAccessibilityElement = true
        line.accessibilityLabel = [name.text, sets.accessibilityLabel ?? sets.text, role.text].compactMap { $0 }.joined(separator: ", ")
        return line
    }
}
