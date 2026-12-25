import UIKit

/// A private training summary for one year, opened from Profile. It starts on
/// the current year; the chevrons in the bar move to other years with workouts.
final class YearInTrainingViewController: UIViewController {
    private let store: GymStore
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let loading = UIActivityIndicatorView(style: .medium)
    /// The last 365 days by day, with the current streak. Fills the current year
    /// until its workouts arrive.
    private var summary: CalendarSummary?
    /// Completed workouts loaded so far, newest first. Pages load only as far
    /// back as the year on screen and the one before it.
    private var workouts: [WorkoutHistoryItem] = []
    private var cursor: String?
    private var reachedFirstWorkout = false
    private var loadTask: Task<Void, Never>?
    private var loadError: String?
    /// Every loaded session for each favorite exercise id, oldest first.
    private var progress: [String: [HistorySession]] = [:]
    /// Sections already shown, so a re-render only animates new ones.
    private var revealed: Set<String> = []
    /// Favorite picked for the big chart; nil shows the most improved one.
    private var selectedID: String?
    private let calendar = Calendar.current
    /// The year on screen.
    private var year: Int
    private let currentYear: Int
    private lazy var earlierButton = yearButton("chevron.left") { [weak self] in self?.earlierYear }
    private lazy var laterButton = yearButton("chevron.right") { [weak self] in self?.laterYear }

    init(store: GymStore) {
        self.store = store
        currentYear = Calendar.current.component(.year, from: Date())
        year = currentYear
        super.init(nibName: nil, bundle: nil)
        title = "Year in training"
        navigationItem.backButtonDisplayMode = .minimal
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        if #available(iOS 26.0, *) { scroll.topEdgeEffect.style = .soft }
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
        ])
        navigationItem.rightBarButtonItems = [laterButton, earlierButton]
        updateYearControls()
        loading.startAnimating()
        stack.addArrangedSubview(loading)
        load()
    }

    // MARK: Years

    private func yearButton(_ symbol: String, target: @escaping () -> Int?) -> UIBarButtonItem {
        UIBarButtonItem(image: UIImage(systemName: symbol), primaryAction: UIAction(image: UIImage(systemName: symbol)) { [weak self] _ in
            guard let year = target() else { return }
            self?.show(year)
        })
    }

    private func year(of workout: WorkoutHistoryItem) -> Int {
        calendar.component(.year, from: Date(timeIntervalSince1970: workout.startedAt / 1000))
    }

    /// The closest earlier year with workouts; years without any are skipped.
    private var earlierYear: Int? {
        workouts.lazy.map { self.year(of: $0) }.first { $0 < self.year }
    }

    private var laterYear: Int? {
        guard year < currentYear else { return nil }
        return workouts.lazy.map { self.year(of: $0) }.last { $0 > self.year } ?? currentYear
    }

    private func updateYearControls() {
        title = "\(year) in training"
        for (button, target) in [(earlierButton, earlierYear), (laterButton, laterYear)] {
            button.isEnabled = target != nil
            button.accessibilityLabel = target.map { "Show \($0)" } ?? (button === earlierButton ? "Earlier year" : "Later year")
        }
    }

    private func show(_ next: Int) {
        guard next != year else { return }
        year = next
        loadError = nil
        revealed = []
        UISelectionFeedbackGenerator().selectionChanged()
        render()
        UIAccessibility.post(notification: .screenChanged, argument: stack)
        loadHistory()
    }

    // MARK: Loading

    private func load() {
        Task {
            // The summary is one small query, so the page shows before the workouts load.
            summary = try? await store.featureQuery("home:calendarSummary", args: [
                "days": 365,
                "timeZone": TimeZone.current.identifier,
            ])
            if summary != nil { render() }
            loadHistory()
        }
    }

    /// Loads the workouts of the year on screen, then the year before it for
    /// the comparison, then the favorites' progress. One load runs at a time,
    /// and one for a year no longer on screen stops early.
    private func loadHistory() {
        let previous = loadTask
        let target = year
        loadTask = Task { [weak self] in
            await previous?.value
            guard let self, year == target else { return }
            do {
                if !isLoaded(target) {
                    try await loadWorkouts(through: target)
                    guard year == target else { return }
                    render()
                }
                if !isLoaded(target - 1) {
                    try await loadWorkouts(through: target - 1)
                    guard year == target else { return }
                    render()
                }
            } catch {
                guard year == target else { return }
                loadError = error.localizedDescription
                render()
            }
            await loadFavoriteProgress()
        }
    }

    /// Whether every workout of `year` has been loaded.
    private func isLoaded(_ year: Int) -> Bool {
        reachedFirstWorkout || workouts.last.map { self.year(of: $0) < year } == true
    }

    private func loadWorkouts(through target: Int) async throws {
        while !isLoaded(target), year == target || year == target + 1 {
            let options: [String: Any] = ["numItems": 100, "cursor": cursor as Any? ?? NSNull()]
            let page: LibraryPage<WorkoutHistoryItem> = try await store.featureQuery("sessions:listMineSummaries", args: ["paginationOpts": options])
            workouts += page.page
            cursor = page.continueCursor
            reachedFirstWorkout = page.isDone
        }
    }

    /// The year's workouts, newest first, or nil until all of them are loaded.
    private func workouts(in year: Int) -> [WorkoutHistoryItem]? {
        isLoaded(year) ? workouts.filter { self.year(of: $0) == year } : nil
    }

    private var history: [WorkoutHistoryItem]? { workouts(in: year) }

    /// The year's top exercises by sets, matched to the catalog.
    private typealias Favorite = (exercise: CatalogExercise, sets: Int, workouts: Int, icon: String?, type: String?)

    private var favorites: [Favorite] {
        guard let history, store.catalogReady else { return [] }
        var catalog: [String: CatalogExercise] = [:]
        for exercise in store.catalog { catalog[exercise.name.lowercased()] = exercise }
        var sets: [String: Int] = [:], workouts: [String: Int] = [:]
        var icons: [String: (String?, String?)] = [:]
        for session in history {
            for item in session.exercises {
                let key = item.exerciseName.lowercased()
                guard catalog[key] != nil, let count = item.setCount, count > 0 else { continue }
                sets[key, default: 0] += count
                workouts[key, default: 0] += 1
                if icons[key] == nil { icons[key] = (item.icon, item.exerciseType) }
            }
        }
        return sets.keys.sorted { sets[$0]! != sets[$1]! ? sets[$0]! > sets[$1]! : $0 < $1 }
            .prefix(Self.favoriteCount)
            .compactMap { key in
                guard let exercise = catalog[key] else { return nil }
                return (exercise, sets[key]!, workouts[key]!, icons[key]?.0 ?? exercise.icon, icons[key]?.1 ?? exercise.exerciseType)
            }
    }

    private static let favoriteCount = 5

    /// Each favorite's sessions, oldest first, for its progress line. The query
    /// covers every year, so a favorite loads once.
    private func loadFavoriteProgress() async {
        let ids = favorites.map(\.exercise.id).filter { progress[$0] == nil }
        guard !ids.isEmpty else { return }
        await withTaskGroup(of: (String, [HistorySession]?).self) { group in
            for id in ids {
                group.addTask { @MainActor [store] in
                    let response: ProgressResponse? = try? await store.featureQuery("sessions:getExerciseProgress", args: [
                        "exerciseId": id, "includeHistory": true, "historyLimit": 400,
                    ])
                    guard let response else { return (id, nil) }
                    let sessions = response.rep_history.compactMap { row -> HistorySession? in
                        let sets = row.sets.map(\.historySet).filter(\.isMeaningful)
                        guard !sets.isEmpty, let date = GymStore.parseISO(row.date) else { return nil }
                        return HistorySession(date: date, sets: sets)
                    }
                    return (id, sessions.sorted { $0.date < $1.date })
                }
            }
            for await (id, sessions) in group {
                if let sessions { progress[id] = sessions }
            }
        }
        render()
    }

    // MARK: Rendering

    private var isCurrentYear: Bool { year == currentYear }
    private var yearStart: Date { start(of: year) }
    private func start(of year: Int) -> Date { calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date() }
    /// Days of the year so far, today included; all of them for a past year.
    private var daysElapsed: Int { isCurrentYear ? dayIndex(Date()) + 1 : daysInYear }
    private var daysInYear: Int { calendar.range(of: .day, in: .year, for: yearStart)?.count ?? 365 }

    /// 0 for January 1.
    private func dayIndex(_ date: Date) -> Int {
        let start = start(of: calendar.component(.year, from: date))
        return calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0
    }

    private func render() {
        updateYearControls()
        let offset = scroll.contentOffset
        stack.arrangedSubviews.forEach { view in
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        guard let days = self.days(in: year) else {
            showPlaceholder()
            return
        }

        let total = days.values.reduce(0, +)
        let activeDays = days.count

        let dateRange = UILabel()
        let last = isCurrentYear ? Date() : calendar.date(byAdding: .day, value: daysInYear - 1, to: yearStart) ?? yearStart
        dateRange.text = "\(shortDay(yearStart)) – \(shortDay(last)), \(year)"
        dateRange.font = .preferredFont(forTextStyle: .subheadline)
        dateRange.textColor = .secondaryLabel
        dateRange.adjustsFontForContentSizeCategory = true
        stack.addArrangedSubview(dateRange)
        stack.setCustomSpacing(12, after: dateRange)

        var sections: [(key: String, view: UIView)] = [("hero", heroCard(days: days, total: total, activeDays: activeDays))]
        if total > 0 {
            let history = history ?? []
            sections.append(("averages", averagesCard(days: days, total: total)))
            if let bests = bestsSection(history, days: days) { sections.append(("bests", bests)) }
            let favorites = favorites
            if let highlight = highlightSection(favorites) { sections.append(("highlight", highlight)) }
            if let exercises = favoritesSection(favorites) { sections.append(("favorites", exercises)) }
            sections += [
                ("activity", activityCard(days: days, activeDays: activeDays)),
                ("months", monthCard(days: days)),
                ("weekdays", weekdayCard(days: days)),
            ]
            if !history.isEmpty { sections.append(("sessions", sessionsCard(history))) }
            if let muscles = musclesCard(history) { sections.append(("muscles", muscles)) }
        }

        for (index, section) in sections.enumerated() {
            if index > 0 { stack.addArrangedSubview(divider()) }
            stack.addArrangedSubview(section.view)
        }

        let note = UILabel()
        note.text = total > 0 ? "Counts include completed workouts in \(year)." : "Finish a workout to start your \(year)."
        note.font = .preferredFont(forTextStyle: .footnote)
        note.textColor = .tertiaryLabel
        note.numberOfLines = 0
        stack.addArrangedSubview(note)
        view.layoutIfNeeded()
        // Another year keeps the reader's place, unless its page is shorter.
        let bottom = max(-scroll.adjustedContentInset.top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
        scroll.contentOffset = CGPoint(x: offset.x, y: min(offset.y, bottom))

        // Sections blur in one after another the first time they appear. Those
        // above the screen are skipped, so what is on screen never waits for them.
        let fresh = sections.filter { !revealed.contains($0.key) && $0.view.convert($0.view.bounds, to: view).maxY > 0 }
        revealed.formUnion(sections.map(\.key))
        // Lines start empty so the blur-in snapshot doesn't show them fully
        // drawn; each then draws in on its own.
        let lines = fresh.map { $0.view.allSubviews(of: YearLineView.self) }
        lines.joined().forEach { $0.prepareDraw() }
        BlurReveal.stagger(fresh.map(\.view), interval: 0.06)
        for (sectionIndex, sectionLines) in lines.enumerated() {
            for (index, line) in sectionLines.enumerated() {
                line.draw(delay: 0.12 + Double(sectionIndex) * 0.06 + Double(index) * 0.08)
            }
        }
    }

    /// Shown until the year has data: a spinner, or what went wrong and a retry.
    private func showPlaceholder() {
        guard let loadError else {
            loading.startAnimating()
            stack.addArrangedSubview(loading)
            return
        }
        let message = UILabel()
        message.text = loadError
        message.textColor = .secondaryLabel
        message.textAlignment = .center
        message.numberOfLines = 0
        stack.addArrangedSubview(message)
        let retry = UIButton(configuration: .plain(), primaryAction: UIAction(title: "Try again") { [weak self] _ in
            guard let self else { return }
            self.loadError = nil
            render()
            loadHistory()
        })
        stack.addArrangedSubview(retry)
    }

    private func shortDay(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    // MARK: Favorite exercises

    /// One number per month of the year that tracks how strong the lift is:
    /// the month's best estimated 1RM for weighted sets, else its best reps
    /// or duration. Monthly bests keep light days from making the line noisy.
    private func progressValues(_ sessions: [HistorySession]) -> (values: [Double], months: [Int], weighted: Bool, kind: String) {
        let weighted = sessions.contains { $0.sets.contains { $0.kind == "strength" && $0.weight > 0 } }
        let kind = sessions.last?.sets.first?.kind ?? "strength"
        var months: [Int: Double] = [:]
        for session in sessions {
            let best = session.sets.map { weighted ? HistoryChartView.estimatedOneRepMax($0) : $0.reps }.max() ?? 0
            guard best > 0 else { continue }
            let month = calendar.component(.month, from: session.date)
            months[month] = max(months[month] ?? 0, best)
        }
        let ordered = months.keys.sorted()
        return (ordered.map { months[$0]! }, ordered, weighted, kind)
    }

    /// First month's best against the best of the latest two months.
    private func change(_ values: [Double]) -> (start: Double, now: Double, percent: Int)? {
        guard values.count >= 3, let start = values.first, start > 0 else { return nil }
        let now = values.suffix(2).max() ?? start
        return (start, now, Int(((now / start - 1) * 100).rounded()))
    }

    private func valueText(_ value: Double, weighted: Bool, kind: String) -> String {
        if weighted { return "\(Int(WeightUnit.current.display(pounds: value).rounded())) \(WeightUnit.current.rawValue)" }
        switch kind {
        case "holds": return "\(Int(value.rounded()))s"
        case "cardio", "activity": return durationText(value)
        default: return "\(Int(value.rounded())) reps"
        }
    }

    /// Row colors for favorite exercises, in rank order.
    private static let favoriteTints: [UIColor] = [.systemOrange, .systemBlue, .systemPurple, .systemTeal, .systemPink]

    private struct Progress {
        var values: [Double]
        var months: [Int]
        var weighted: Bool
        var kind: String
        var change: (start: Double, now: Double, percent: Int)?
    }

    private func progressSeries(_ id: String) -> Progress? {
        guard let sessions = progress[id]?.filter({ calendar.component(.year, from: $0.date) == year }), !sessions.isEmpty else { return nil }
        let series = progressValues(sessions)
        return Progress(values: series.values, months: series.months, weighted: series.weighted, kind: series.kind, change: change(series.values))
    }

    /// The favorite shown in the big chart: the one picked in the list, else
    /// the one with the biggest gain.
    private func highlighted(_ favorites: [Favorite]) -> (item: Favorite, isMostImproved: Bool)? {
        let improved = favorites.filter { (progressSeries($0.exercise.id)?.change?.percent ?? 0) > 0 }
            .max { (progressSeries($0.exercise.id)?.change?.percent ?? 0) < (progressSeries($1.exercise.id)?.change?.percent ?? 0) }
        if let selectedID, let picked = favorites.first(where: { $0.exercise.id == selectedID }), progressSeries(selectedID) != nil {
            return (picked, picked.exercise.id == improved?.exercise.id)
        }
        return improved.map { ($0, true) }
    }

    private func tint(for item: Favorite, in favorites: [Favorite]) -> UIColor {
        let index = favorites.firstIndex { $0.exercise.id == item.exercise.id } ?? 0
        return Self.favoriteTints[index % Self.favoriteTints.count]
    }

    /// Big progress chart for one favorite. Drag across it to read each month.
    private func highlightSection(_ favorites: [Favorite]) -> UIView? {
        guard let (item, isMostImproved) = highlighted(favorites), let series = progressSeries(item.exercise.id) else { return nil }
        let tint = tint(for: item, in: favorites)
        let section = sectionStack()
        section.spacing = 12
        section.addArrangedSubview(isMostImproved
            ? statHeader("Most improved", symbol: "arrow.up.forward", tint: .systemGreen)
            : statHeader("Progress", symbol: "chart.xyaxis.line", tint: tint))

        let name = UILabel()
        name.text = item.exercise.name
        name.font = .preferredFont(forTextStyle: .title3).withWeight(.bold)
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 0
        let titleRow = UIStackView(arrangedSubviews: [iconBadge(item, tint: tint, size: 34), name])
        titleRow.spacing = 10
        titleRow.alignment = .center
        section.addArrangedSubview(titleRow)

        let unit = series.weighted ? "estimated 1RM" : "best set"
        let headline = UILabel()
        func showSummary() {
            guard let change = series.change else {
                headline.attributedText = valueText(series.values.last.map { valueText($0, weighted: series.weighted, kind: series.kind) } ?? "", unit: unit, size: 34)
                return
            }
            let percent = change.percent == 0 ? "Steady" : "\(change.percent > 0 ? "+" : "−")\(abs(change.percent))%"
            let text = NSMutableAttributedString(attributedString: valueText(percent, unit: unit, size: 34))
            let color: UIColor = change.percent > 0 ? .systemGreen : change.percent < 0 ? .systemRed : .label
            text.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: percent.utf16.count))
            headline.attributedText = text
        }
        showSummary()
        section.addArrangedSubview(headline)
        section.setCustomSpacing(4, after: headline)

        let chart = YearSparklineView(values: series.values, tint: tint, lineWidth: 3, filled: true)
        chart.heightAnchor.constraint(equalToConstant: 110).isActive = true
        let feedback = UISelectionFeedbackGenerator()
        chart.onScrub = { [weak self] index in
            guard let self else { return }
            guard let index else { showSummary(); return }
            feedback.selectionChanged()
            let month = self.calendar.monthSymbols[series.months[index] - 1]
            headline.attributedText = self.valueText(self.valueText(series.values[index], weighted: series.weighted, kind: series.kind),
                                                     unit: "\(month) best", size: 34)
        }
        section.addArrangedSubview(chart)
        section.setCustomSpacing(8, after: chart)

        // Month initials under each point.
        let axis = UIStackView()
        axis.distribution = .equalCentering
        for month in series.months {
            let label = UILabel()
            label.text = calendar.shortMonthSymbols[month - 1]
            label.font = .systemFont(ofSize: 11, weight: .medium)
            label.textColor = .secondaryLabel
            axis.addArrangedSubview(label)
        }
        if series.months.count > 7 {
            // Every other month keeps a full year readable.
            for (index, label) in axis.arrangedSubviews.enumerated() where index % 2 == 1 && index != series.months.count - 1 {
                (label as? UILabel)?.textColor = .clear
            }
        }
        section.addArrangedSubview(axis)

        section.accessibilityElements = [section.arrangedSubviews[0], titleRow, headline, chart]
        chart.isAccessibilityElement = true
        chart.accessibilityLabel = "\(item.exercise.name) monthly bests"
        chart.accessibilityValue = zip(series.months, series.values).map {
            "\(calendar.monthSymbols[$0.0 - 1]) \(valueText($0.1, weighted: series.weighted, kind: series.kind))"
        }.joined(separator: ", ")
        return section
    }

    /// Exercise icon in its color on a soft tinted circle.
    private func iconBadge(_ item: Favorite, tint: UIColor, size: CGFloat) -> UIView {
        let badge = UIView()
        badge.backgroundColor = tint.withAlphaComponent(0.14)
        badge.layer.cornerRadius = size / 2
        badge.layer.cornerCurve = .continuous
        let icon = CoachCardViews.icon(title: item.exercise.name, type: item.type, icon: item.icon, tint: tint, size: size * 0.62)
        badge.addSubview(icon)
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: size),
            badge.heightAnchor.constraint(equalToConstant: size),
            icon.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
        ])
        badge.setContentHuggingPriority(.required, for: .horizontal)
        return badge
    }

    /// Top exercises by sets, each with its progress line and change over
    /// the year. Tapping one shows it in the big chart above.
    private func favoritesSection(_ favorites: [Favorite]) -> UIView? {
        guard !favorites.isEmpty else { return nil }
        let section = sectionStack()
        let distinct = Set(history?.flatMap { $0.exercises.map { $0.exerciseName.lowercased() } } ?? []).count
        section.addArrangedSubview(cardTitle("Favorite exercises", detail: "\(distinct) tried"))
        section.spacing = 4
        section.setCustomSpacing(10, after: section.arrangedSubviews[0])
        let shown = highlighted(favorites)?.item.exercise.id
        for item in favorites {
            section.addArrangedSubview(favoriteRow(item, tint: tint(for: item, in: favorites), selected: item.exercise.id == shown))
        }
        let footnote = UILabel()
        footnote.text = "Tap one to chart it. Change compares the first month's best with the last two."
        footnote.font = .preferredFont(forTextStyle: .caption1)
        footnote.textColor = .tertiaryLabel
        footnote.numberOfLines = 0
        section.setCustomSpacing(12, after: section.arrangedSubviews.last!)
        section.addArrangedSubview(footnote)
        return section
    }

    private func favoriteRow(_ item: Favorite, tint: UIColor, selected: Bool) -> UIView {
        let name = UILabel()
        name.text = item.exercise.name
        name.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 2
        let detail = UILabel()
        detail.text = "\(item.sets) sets · \(item.workouts) workout\(item.workouts == 1 ? "" : "s")"
        detail.font = .preferredFont(forTextStyle: .caption1)
        detail.textColor = .secondaryLabel
        detail.adjustsFontForContentSizeCategory = true
        let text = UIStackView(arrangedSubviews: [name, detail])
        text.axis = .vertical
        text.spacing = 1

        var trailingViews: [UIView] = []
        var spoken = "\(item.exercise.name), \(item.sets) sets in \(item.workouts) workouts"
        if let series = progressSeries(item.exercise.id) {
            if series.values.count >= 2 {
                let line = YearSparklineView(values: series.values, tint: tint, lineWidth: 2, filled: false)
                line.widthAnchor.constraint(equalToConstant: 56).isActive = true
                line.heightAnchor.constraint(equalToConstant: 24).isActive = true
                trailingViews.append(line)
            }
            let value = UILabel()
            if let change = series.change {
                value.text = change.percent == 0 ? "Steady" : "\(change.percent > 0 ? "+" : "−")\(abs(change.percent))%"
                value.textColor = change.percent > 0 ? .systemGreen : change.percent < 0 ? .systemRed : .secondaryLabel
                spoken += change.percent == 0 ? ", steady" : ", \(change.percent > 0 ? "up" : "down") \(abs(change.percent))%"
            } else {
                value.text = series.values.last.map { valueText($0, weighted: series.weighted, kind: series.kind) } ?? ""
                value.textColor = .secondaryLabel
            }
            value.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
            value.textAlignment = .right
            value.adjustsFontSizeToFitWidth = true
            value.minimumScaleFactor = 0.7
            value.widthAnchor.constraint(equalToConstant: 50).isActive = true
            trailingViews.append(value)
        }
        let trailing = UIStackView(arrangedSubviews: trailingViews)
        trailing.spacing = 8
        trailing.alignment = .center
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = FavoriteRowView(arrangedSubviews: [iconBadge(item, tint: tint, size: 30), text, trailing])
        row.spacing = 10
        row.alignment = .center
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
        row.layer.cornerRadius = 16
        row.layer.cornerCurve = .continuous
        row.backgroundColor = selected ? tint.withAlphaComponent(0.12) : .clear
        row.isAccessibilityElement = true
        row.accessibilityLabel = spoken
        row.accessibilityTraits = selected ? [.button, .selected] : .button
        row.accessibilityHint = "Shows its progress chart"
        row.onTap = { [weak self] in self?.select(item.exercise.id) }
        return row
    }

    /// Shows another favorite in the big chart; it blurs in and draws again.
    private func select(_ id: String) {
        guard id != (highlighted(favorites)?.item.exercise.id) else { return }
        selectedID = id
        revealed.remove("highlight")
        UISelectionFeedbackGenerator().selectionChanged()
        render()
    }

    /// The year's workout count and how it built up day by day, against the
    /// year before. Drag across the chart to read any day.
    private func heroCard(days: [Date: Int], total: Int, activeDays: Int) -> UIView {
        let result = card()
        let header = UILabel()
        header.font = .preferredFont(forTextStyle: .footnote).withWeight(.medium)
        header.textColor = .secondaryLabel
        header.adjustsFontForContentSizeCategory = true
        let value = UILabel()
        value.font = .rounded(56, .bold)
        value.adjustsFontForContentSizeCategory = true
        value.setContentHuggingPriority(.required, for: .horizontal)
        value.setContentCompressionResistancePriority(.required, for: .horizontal)
        let comparison = UILabel()
        comparison.numberOfLines = 2
        let numbers = UIStackView(arrangedSubviews: [value, comparison])
        numbers.alignment = .center
        numbers.spacing = 12
        let top = UIStackView(arrangedSubviews: [header, numbers])
        top.axis = .vertical
        top.spacing = 2
        result.addArrangedSubview(top)

        let year = year, isCurrentYear = isCurrentYear
        let current = runningTotal(days, count: daysElapsed)
        var previous: [Int] = []
        if let before = self.days(in: year - 1), !before.isEmpty {
            previous = runningTotal(before, count: calendar.range(of: .day, in: .year, for: start(of: year - 1))?.count ?? 365)
        }
        /// The year before's total by the same calendar day, for each day of this one.
        let sameDay: [Int] = previous.isEmpty ? [] : current.indices.map { index in
            let day = calendar.date(byAdding: .day, value: index, to: yearStart) ?? yearStart
            let same = calendar.date(byAdding: .year, value: -1, to: day) ?? day
            return previous[min(dayIndex(same), previous.count - 1)]
        }
        func showSummary() {
            header.text = total == 1 ? "Workout" : "Workouts"
            value.text = total.formatted()
            guard let before = sameDay.last else { comparison.attributedText = nil; return }
            let change = total - before
            let color: UIColor = change > 0 ? .systemGreen : change < 0 ? .systemRed : .secondaryLabel
            let text = NSMutableAttributedString(string: change == 0 ? "Even" : "\(abs(change).formatted()) \(change > 0 ? "more" : "fewer")", attributes: [
                .font: UIFont.preferredFont(forTextStyle: .headline), .foregroundColor: color,
            ])
            let than = change == 0 ? "with" : "than"
            text.append(NSAttributedString(string: isCurrentYear ? "\n\(than) this time in \(year - 1)" : "\n\(than) in \(year - 1)", attributes: [
                .font: UIFont.preferredFont(forTextStyle: .subheadline), .foregroundColor: UIColor.secondaryLabel,
            ]))
            comparison.attributedText = text
        }
        showSummary()

        if total > 0 {
            let chart = YearRaceView(current: current, previous: previous, days: daysInYear, tint: Theme.accent)
            chart.heightAnchor.constraint(equalToConstant: 120).isActive = true
            let feedback = UISelectionFeedbackGenerator()
            var month: Int?
            chart.onScrub = { [weak self] index in
                guard let self else { return }
                guard let index, let day = calendar.date(byAdding: .day, value: index, to: yearStart) else {
                    month = nil
                    showSummary()
                    return
                }
                let next = calendar.component(.month, from: day)
                if next != month { feedback.selectionChanged() }
                month = next
                header.text = "By \(shortDay(day))"
                value.text = current[index].formatted()
                comparison.attributedText = sameDay.isEmpty ? nil : NSAttributedString(string: "\(sameDay[index].formatted()) in \(year - 1)", attributes: [
                    .font: UIFont.preferredFont(forTextStyle: .subheadline), .foregroundColor: UIColor.secondaryLabel,
                ])
            }
            chart.isAccessibilityElement = true
            chart.accessibilityLabel = "Workouts through \(year)"
            chart.accessibilityValue = "\(total) workouts" + (sameDay.last.map { ", \($0) by the same day in \(year - 1)" } ?? "")
            let axis = UIStackView()
            axis.distribution = .fillEqually
            for symbol in calendar.veryShortStandaloneMonthSymbols {
                let label = UILabel()
                label.text = symbol
                label.font = .systemFont(ofSize: 11, weight: .medium)
                label.textColor = .secondaryLabel
                label.textAlignment = .center
                axis.addArrangedSubview(label)
            }
            axis.accessibilityElementsHidden = true
            result.addArrangedSubview(chart)
            result.setCustomSpacing(6, after: chart)
            result.addArrangedSubview(axis)
        }
        result.addArrangedSubview(divider())

        let streak = isCurrentYear ? summary?.streak : nil
        let best = max(longestStreak(days), streak ?? 0)
        var stats = [
            stat("Active days", value: activeDays.formatted(), unit: nil, symbol: "calendar", tint: .systemGreen),
            stat("Best streak", value: "\(best)", unit: best == 1 ? "day" : "days", symbol: "flame.fill", tint: .systemOrange),
        ]
        if let streak {
            stats.append(stat("Current", value: "\(streak)", unit: streak == 1 ? "day" : "days", symbol: "bolt.fill", tint: .systemYellow))
        } else {
            let weeks = weekTotals(days).count
            stats.append(stat("Active weeks", value: "\(weeks)", unit: nil, symbol: "calendar.day.timeline.left", tint: .systemBlue))
        }
        let row = UIStackView(arrangedSubviews: stats)
        row.axis = .horizontal
        row.alignment = .top
        row.distribution = .fillEqually
        row.spacing = 12
        result.addArrangedSubview(row)
        return result
    }

    /// Workouts completed by the end of each of the year's first `count` days.
    private func runningTotal(_ days: [Date: Int], count: Int) -> [Int] {
        var totals = Array(repeating: 0, count: max(count, 1))
        for (day, workouts) in days { totals[min(dayIndex(day), totals.count - 1)] += workouts }
        for index in totals.indices.dropFirst() { totals[index] += totals[index - 1] }
        return totals
    }

    /// Workouts per calendar week, keyed by the week's first day.
    private func weekTotals(_ days: [Date: Int]) -> [Date: Int] {
        days.reduce(into: [:]) { totals, item in
            totals[calendar.dateInterval(of: .weekOfYear, for: item.key)?.start ?? item.key, default: 0] += item.value
        }
    }

    // MARK: Bests

    /// The year's standout workouts, which open on tap, and its busiest week.
    private func bestsSection(_ history: [WorkoutHistoryItem], days: [Date: Int]) -> UIView? {
        guard !history.isEmpty else { return nil }
        let section = sectionStack()
        section.spacing = 4
        section.addArrangedSubview(cardTitle("Bests"))
        section.setCustomSpacing(10, after: section.arrangedSubviews[0])
        func day(_ item: WorkoutHistoryItem) -> String { shortDay(Date(timeIntervalSince1970: item.startedAt / 1000)) }

        let timed = history.compactMap { item in minutes(item).map { (item: item, minutes: $0) } }
        if let longest = timed.max(by: { $0.minutes < $1.minutes }) {
            section.addArrangedSubview(bestRow("Longest workout", detail: "\(longest.item.displayTitle) · \(day(longest.item))",
                                               value: durationText(longest.minutes), symbol: "timer", tint: .systemPink, workout: longest.item.id))
        }
        if let most = history.max(by: { $0.totalSets < $1.totalSets }), most.totalSets > 0 {
            section.addArrangedSubview(bestRow("Most sets", detail: "\(most.displayTitle) · \(day(most))",
                                               value: "\(most.totalSets)", symbol: "square.stack.3d.up.fill", tint: .systemTeal, workout: most.id))
        }
        // The earliest wins a tie, so the row doesn't change between renders.
        if let week = weekTotals(days).max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }), week.value > 1,
           let end = calendar.date(byAdding: .day, value: 6, to: week.key) {
            section.addArrangedSubview(bestRow("Busiest week", detail: "\(shortDay(week.key)) – \(shortDay(end))",
                                               value: "\(week.value) workouts", symbol: "flame.fill", tint: .systemOrange, workout: nil))
        }
        return section.arrangedSubviews.count > 1 ? section : nil
    }

    private func bestRow(_ title: String, detail: String, value: String, symbol: String, tint: UIColor, workout: String?) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)))
        icon.tintColor = tint
        icon.contentMode = .center
        icon.widthAnchor.constraint(equalToConstant: 28).isActive = true
        let name = UILabel()
        name.text = title
        name.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        let subtitle = UILabel()
        subtitle.text = detail
        subtitle.font = .preferredFont(forTextStyle: .caption1)
        subtitle.textColor = .secondaryLabel
        let text = UIStackView(arrangedSubviews: [name, subtitle])
        text.axis = .vertical
        text.spacing = 1
        let number = UILabel()
        number.text = value
        number.font = .rounded(17, .semibold)
        for label in [name, subtitle] { label.adjustsFontForContentSizeCategory = true }
        number.setContentHuggingPriority(.required, for: .horizontal)
        number.setContentCompressionResistancePriority(.required, for: .horizontal)
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        chevron.tintColor = .tertiaryLabel
        chevron.alpha = workout == nil ? 0 : 1
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = FavoriteRowView(arrangedSubviews: [icon, text, number, chevron])
        row.spacing = 10
        row.alignment = .center
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0)
        row.isUserInteractionEnabled = workout != nil
        row.isAccessibilityElement = true
        row.accessibilityLabel = "\(title): \(value), \(detail)"
        if let workout {
            row.accessibilityTraits = .button
            row.accessibilityHint = "Opens the workout"
            row.onTap = { [weak self] in
                guard let self else { return }
                navigationController?.pushViewController(PastWorkoutViewController(store: store, id: workout), animated: true)
            }
        }
        return row
    }

    /// Workouts left running for hours or ended at once would skew the time
    /// stats, so only lengths between 5 minutes and 5 hours count.
    private func minutes(_ item: WorkoutHistoryItem) -> Double? {
        guard let end = item.endedAt else { return nil }
        let minutes = (end - item.startedAt) / 60_000
        return (5...300).contains(minutes) ? minutes : nil
    }

    private func averagesCard(days: [Date: Int], total: Int) -> UIView {
        let result = card()
        result.addArrangedSubview(cardTitle("Averages"))
        // Early in January a few days must not read as a full week or month.
        let elapsed = Double(daysElapsed)
        let perWeek = Double(total) / max(elapsed / 7, 1)
        let perMonth = Double(total) / max(elapsed / (Double(daysInYear) / 12), 1)
        let row = UIStackView(arrangedSubviews: [
            stat("Per week", value: perWeek.formatted(.number.precision(.fractionLength(1))), unit: "workouts", symbol: "calendar.day.timeline.left", tint: .systemBlue),
            stat("Per month", value: perMonth.formatted(.number.precision(.fractionLength(1))), unit: "workouts", symbol: "calendar", tint: .systemIndigo),
        ])
        row.axis = .horizontal
        row.alignment = .top
        row.distribution = .fillEqually
        row.spacing = 12
        result.addArrangedSubview(row)
        if isCurrentYear, let trend = trendView(days) {
            result.addArrangedSubview(divider())
            result.addArrangedSubview(trend)
        }
        return result
    }

    /// Last four weeks against the four before them.
    private func trendView(_ days: [Date: Int]) -> UIView? {
        let today = calendar.startOfDay(for: Date())
        func count(from start: Int, to end: Int) -> Int {
            days.reduce(0) { sum, item in
                let ago = calendar.dateComponents([.day], from: item.key, to: today).day ?? 0
                return (start...end).contains(ago) ? sum + item.value : sum
            }
        }
        let recent = count(from: 0, to: 27)
        let previous = count(from: 28, to: 55)
        guard previous > 0 else { return nil }
        let change = Double(recent - previous) / Double(previous)
        let rounded = Int((change * 100).rounded())
        let tint: UIColor = rounded > 0 ? .systemGreen : rounded < 0 ? .systemRed : .secondaryLabel
        let symbol = rounded > 0 ? "arrow.up.right" : rounded < 0 ? "arrow.down.right" : "arrow.right"
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: .systemFont(ofSize: 13, weight: .bold))))
        icon.tintColor = tint
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let label = UILabel()
        let text = NSMutableAttributedString(string: rounded == 0 ? "Steady" : "\(abs(rounded))% \(rounded > 0 ? "more" : "fewer")",
                                             attributes: [.font: UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold), .foregroundColor: tint])
        text.append(NSAttributedString(string: "  last 4 weeks · \(recent) vs \(previous)",
                                       attributes: [.font: UIFont.preferredFont(forTextStyle: .subheadline), .foregroundColor: UIColor.secondaryLabel]))
        label.attributedText = text
        label.numberOfLines = 0
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = 6
        row.alignment = .center
        row.isAccessibilityElement = true
        row.accessibilityLabel = "Last 4 weeks: \(recent) workouts, previous 4 weeks: \(previous)"
        return row
    }

    /// GitHub-style contribution grid for the year, with a Less/More legend.
    private func activityCard(days: [Date: Int], activeDays: Int) -> UIView {
        let result = card()
        result.spacing = 14
        result.addArrangedSubview(cardTitle("Workout days", detail: "\(activeDays) of \(daysElapsed)"))

        let grid = YearActivityGridView(year: year, levels: activityLevels(days))
        grid.accessibilityLabel = "Workout days in \(year)"
        grid.accessibilityValue = "\(activeDays) active days"
        result.addArrangedSubview(grid)

        let less = UILabel()
        less.text = "Less"
        let more = UILabel()
        more.text = "More"
        let legend = UIStackView()
        legend.axis = .horizontal
        legend.spacing = 3
        legend.alignment = .center
        legend.addArrangedSubview(UIView())
        legend.addArrangedSubview(less)
        legend.setCustomSpacing(6, after: less)
        for level in 0...3 {
            let swatch = UIView()
            swatch.backgroundColor = YearActivityGridView.color(level: level)
            swatch.layer.cornerRadius = 3
            swatch.layer.cornerCurve = .continuous
            swatch.widthAnchor.constraint(equalToConstant: YearActivityGridView.cell).isActive = true
            swatch.heightAnchor.constraint(equalToConstant: YearActivityGridView.cell).isActive = true
            legend.addArrangedSubview(swatch)
            if level == 3 { legend.setCustomSpacing(6, after: swatch) }
        }
        legend.addArrangedSubview(more)
        for label in [less, more] {
            label.font = .preferredFont(forTextStyle: .caption2)
            label.textColor = .secondaryLabel
        }
        legend.accessibilityElementsHidden = true
        result.addArrangedSubview(legend)
        return result
    }

    private func monthCard(days: [Date: Int]) -> UIView {
        var counts = Array(repeating: 0, count: 12)
        for (day, count) in days { counts[calendar.component(.month, from: day) - 1] += count }
        let best = counts.indices.max { counts[$0] < counts[$1] } ?? 0
        let result = card()
        let detail = counts[best] > 0 ? "Best: \(calendar.shortMonthSymbols[best]) · \(counts[best])" : nil
        result.addArrangedSubview(cardTitle("Monthly workouts", detail: detail))
        let currentMonth = calendar.component(.month, from: Date()) - 1
        result.addArrangedSubview(barChart(
            counts: counts,
            labels: calendar.veryShortMonthSymbols,
            highlight: counts[best] > 0 ? best : nil,
            dimmedAfter: isCurrentYear ? currentMonth : nil,
            names: calendar.monthSymbols,
            height: 92
        ))
        return result
    }

    private func weekdayCard(days: [Date: Int]) -> UIView {
        // Weekday columns in the user's order (e.g. Sun…Sat or Mon…Sun).
        var counts = Array(repeating: 0, count: 7)
        for (day, count) in days {
            let index = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
            counts[index] += count
        }
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 }
        let best = counts.indices.max { counts[$0] < counts[$1] } ?? 0
        let result = card()
        result.addArrangedSubview(cardTitle("Favorite day"))
        let value = UILabel()
        let name = calendar.weekdaySymbols[order[best]]
        let total = max(counts.reduce(0, +), 1)
        let share = Int((Double(counts[best]) / Double(total) * 100).rounded())
        value.attributedText = valueText("\(name)s", unit: "\(share)% of workouts", size: 24)
        result.addArrangedSubview(value)
        result.setCustomSpacing(14, after: value)
        result.addArrangedSubview(barChart(
            counts: counts,
            labels: order.map { calendar.shortWeekdaySymbols[$0] },
            highlight: counts[best] > 0 ? best : nil,
            dimmedAfter: nil,
            names: order.map { calendar.weekdaySymbols[$0] },
            height: 64
        ))
        return result
    }

    private func sessionsCard(_ history: [WorkoutHistoryItem]) -> UIView {
        let result = card()
        result.addArrangedSubview(cardTitle("Sessions"))
        let sets = history.reduce(0) { $0 + $1.totalSets }
        let perWorkout = Double(sets) / Double(history.count)
        var hours = Array(repeating: 0, count: 24)
        for item in history {
            hours[calendar.component(.hour, from: Date(timeIntervalSince1970: item.startedAt / 1000))] += 1
        }
        let hour = hours.indices.max { hours[$0] < hours[$1] } ?? 0
        let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        let lengths = history.compactMap(minutes)
        if !lengths.isEmpty {
            let totalMinutes = lengths.reduce(0, +)
            let average = totalMinutes / Double(lengths.count)
            let perWeek = totalMinutes / 60 / max(Double(daysElapsed) / 7, 1)
            let timeRow = UIStackView(arrangedSubviews: [
                stat("Total time", value: Int((totalMinutes / 60).rounded()).formatted(), unit: "h", symbol: "hourglass", tint: .systemOrange),
                stat("Avg length", value: durationText(average), unit: nil, symbol: "timer", tint: .systemPink),
                stat("Per week", value: perWeek.formatted(.number.precision(.fractionLength(1))), unit: "h", symbol: "calendar", tint: .systemBlue),
            ])
            timeRow.axis = .horizontal
            timeRow.alignment = .top
            timeRow.distribution = .fillEqually
            timeRow.spacing = 12
            result.addArrangedSubview(timeRow)
            result.addArrangedSubview(divider())
        }
        let row = UIStackView(arrangedSubviews: [
            stat("Sets / workout", value: perWorkout.formatted(.number.precision(.fractionLength(1))), unit: nil, symbol: "square.stack.3d.up.fill", tint: .systemTeal),
            stat("Total sets", value: sets.formatted(), unit: nil, symbol: "checkmark.circle.fill", tint: .systemGreen),
            stat("Usual start", value: start.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated))), unit: nil, symbol: "clock.fill", tint: .systemPurple),
        ])
        row.axis = .horizontal
        row.alignment = .top
        row.distribution = .fillEqually
        row.spacing = 12
        result.addArrangedSubview(row)
        return result
    }

    /// "1h 12m" or "48m".
    private func durationText(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        return total >= 60 ? "\(total / 60)h \(total % 60)m" : "\(total)m"
    }

    /// Favorite, neglected and growing muscles from the year's workouts, or
    /// the most and least trained ones for a past year:
    /// each exercise's sets count toward the body-map regions it works,
    /// weighted by the catalog's activation percent.
    private func musclesCard(_ history: [WorkoutHistoryItem]) -> UIView? {
        guard store.catalogReady, !history.isEmpty else { return nil }
        var catalog: [String: CatalogExercise] = [:]
        for exercise in store.catalog { catalog[exercise.name.lowercased()] = exercise }
        let now = Date().timeIntervalSince1970 * 1000
        let week = 7 * 86_400_000.0
        var year: [Int: Double] = [:], recent: [Int: Double] = [:], before: [Int: Double] = [:]
        var lastTrained: [Int: Double] = [:]
        for session in history {
            let age = now - session.startedAt
            for item in session.exercises {
                guard let sets = item.setCount, sets > 0, let exercise = catalog[item.exerciseName.lowercased()] else { continue }
                for activation in exercise.activations where activation.percent > 0 {
                    let weighted = Double(sets) * activation.percent / 100
                    for region in WeeklyProgress.regionIDs(for: activation.muscleName) {
                        year[region, default: 0] += weighted
                        if age < 8 * week { recent[region, default: 0] += weighted }
                        else if age < 16 * week { before[region, default: 0] += weighted }
                        if activation.percent >= 40 { lastTrained[region] = max(lastTrained[region] ?? 0, session.startedAt) }
                    }
                }
            }
        }
        guard !year.isEmpty else { return nil }
        let regions = WeeklyProgress.allRegionIDs
        func name(_ id: Int) -> String { WeeklyProgress.regionName(id) ?? "" }

        let favorites = regions.filter { (year[$0] ?? 0) > 0 }
            .sorted { year[$0, default: 0] > year[$1, default: 0] }.prefix(3)
            .map { (name($0), "\(Int(year[$0, default: 0].rounded()).formatted()) sets") }
        let neglected = regions.sorted { recent[$0, default: 0] < recent[$1, default: 0] }.prefix(3).map { id -> (String, String) in
            guard let last = lastTrained[id] else { return (name(id), "Not this year") }
            let when = Date(timeIntervalSince1970: last / 1000).formatted(.relative(presentation: .named))
            return (name(id), when.prefix(1).uppercased() + when.dropFirst())
        }
        // Growth needs a real base: at least 8 weighted sets in the earlier 8 weeks.
        let growing = regions.filter { before[$0, default: 0] >= 8 && recent[$0, default: 0] > before[$0, default: 0] }
            .sorted { recent[$0, default: 0] / before[$0, default: 0] > recent[$1, default: 0] / before[$1, default: 0] }
            .prefix(3)
            .map { id -> (String, String) in
                let change = Int(((recent[id, default: 0] / before[id, default: 0] - 1) * 100).rounded())
                return (name(id), "+\(change)%")
            }

        let result = card()
        result.addArrangedSubview(cardTitle("Muscles"))
        guard isCurrentYear else {
            let least = regions.sorted { year[$0, default: 0] < year[$1, default: 0] }.prefix(3)
                .map { (name($0), "\(Int(year[$0, default: 0].rounded()).formatted()) sets") }
            result.addArrangedSubview(muscleSection("Favorites", symbol: "heart.fill", tint: .systemPink, rows: favorites, valueTint: .secondaryLabel))
            result.addArrangedSubview(divider())
            result.addArrangedSubview(muscleSection("Least trained", symbol: "zzz", tint: .systemIndigo, rows: least, valueTint: .secondaryLabel))
            return result
        }
        result.addArrangedSubview(muscleSection("Favorites", symbol: "heart.fill", tint: .systemPink, rows: favorites, valueTint: .secondaryLabel))
        result.addArrangedSubview(divider())
        result.addArrangedSubview(muscleSection("Neglected lately", symbol: "zzz", tint: .systemIndigo, rows: neglected, valueTint: .secondaryLabel))
        result.addArrangedSubview(divider())
        let growingSection = growing.isEmpty
            ? muscleSection("Growing", symbol: "chart.line.uptrend.xyaxis", tint: .systemGreen, rows: [("No muscle is up on the 8 weeks before", "")], valueTint: .secondaryLabel)
            : muscleSection("Growing", symbol: "chart.line.uptrend.xyaxis", tint: .systemGreen, rows: growing, valueTint: .systemGreen)
        result.addArrangedSubview(growingSection)
        let footnote = UILabel()
        footnote.text = "Sets weighted by how much each exercise works the muscle. Neglected and growing compare the last 8 weeks with the 8 before."
        footnote.font = .preferredFont(forTextStyle: .caption1)
        footnote.textColor = .tertiaryLabel
        footnote.numberOfLines = 0
        result.addArrangedSubview(footnote)
        return result
    }

    private func muscleSection(_ title: String, symbol: String, tint: UIColor, rows: [(String, String)], valueTint: UIColor) -> UIView {
        let section = UIStackView(arrangedSubviews: [statHeader(title, symbol: symbol, tint: tint)])
        section.axis = .vertical
        section.spacing = 8
        section.setCustomSpacing(10, after: section.arrangedSubviews[0])
        for (index, row) in rows.enumerated() {
            let rank = UILabel()
            rank.text = rows.count > 1 ? "\(index + 1)" : nil
            rank.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            rank.textColor = .tertiaryLabel
            rank.widthAnchor.constraint(equalToConstant: rows.count > 1 ? 16 : 0).isActive = true
            let name = UILabel()
            name.text = row.0
            name.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
            name.adjustsFontForContentSizeCategory = true
            name.numberOfLines = 0
            let value = UILabel()
            value.text = row.1
            value.font = .preferredFont(forTextStyle: .subheadline).withWeight(valueTint == .secondaryLabel ? .regular : .semibold)
            value.textColor = valueTint
            value.adjustsFontForContentSizeCategory = true
            value.textAlignment = .right
            value.setContentCompressionResistancePriority(.required, for: .horizontal)
            value.setContentHuggingPriority(.required, for: .horizontal)
            let line = UIStackView(arrangedSubviews: [rank, name, value])
            line.alignment = .firstBaseline
            line.spacing = 8
            line.isAccessibilityElement = true
            line.accessibilityLabel = "\(title): \(row.0), \(row.1)"
            section.addArrangedSubview(line)
        }
        return section
    }

    // MARK: Building blocks

    /// A section sits directly on the page, with no card behind it;
    /// hairlines between sections separate them.
    private func card() -> UIStackView { sectionStack() }

    private func sectionStack() -> UIStackView {
        let result = UIStackView()
        result.axis = .vertical
        result.spacing = 16
        result.isLayoutMarginsRelativeArrangement = true
        result.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 4, bottom: 10, trailing: 4)
        return result
    }

    /// A card heading with an optional trailing detail, on one baseline.
    private func cardTitle(_ text: String, detail: String? = nil) -> UIView {
        let title = UILabel()
        title.text = text
        title.font = .preferredFont(forTextStyle: .headline)
        title.adjustsFontForContentSizeCategory = true
        title.accessibilityTraits = .header
        guard let detail else { return title }
        let trailing = UILabel()
        trailing.text = detail
        trailing.font = .preferredFont(forTextStyle: .subheadline)
        trailing.textColor = .secondaryLabel
        trailing.adjustsFontForContentSizeCategory = true
        trailing.textAlignment = .right
        let row = UIStackView(arrangedSubviews: [title, trailing])
        row.alignment = .firstBaseline
        row.spacing = 8
        return row
    }

    /// Small tinted symbol and label on one line, leading-aligned.
    private func statHeader(_ title: String, symbol: String, tint: UIColor) -> UIView {
        let config = UIImage.SymbolConfiguration(font: .systemFont(ofSize: 12, weight: .semibold))
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: config))
        icon.tintColor = tint
        icon.contentMode = .center
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .footnote).withWeight(.medium)
        label.textColor = .secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = 5
        row.alignment = .center
        return row
    }

    private func stat(_ title: String, value: String, unit: String?, symbol: String, tint: UIColor) -> UIView {
        let valueLabel = UILabel()
        valueLabel.attributedText = valueText(value, unit: unit, size: 26)
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.7
        let group = UIStackView(arrangedSubviews: [statHeader(title, symbol: symbol, tint: tint), valueLabel])
        group.axis = .vertical
        group.alignment = .leading
        group.spacing = 4
        group.isAccessibilityElement = true
        group.accessibilityLabel = "\(title): \(value) \(unit ?? "")"
        return group
    }

    /// Rounded bold number with a smaller secondary unit after it.
    private func valueText(_ value: String, unit: String?, size: CGFloat) -> NSAttributedString {
        let text = NSMutableAttributedString(string: value, attributes: [
            .font: UIFont.rounded(size, .bold), .foregroundColor: UIColor.label,
        ])
        if let unit {
            text.append(NSAttributedString(string: " \(unit)", attributes: [
                .font: UIFont.preferredFont(forTextStyle: .footnote).withWeight(.medium),
                .foregroundColor: UIColor.secondaryLabel,
            ]))
        }
        return text
    }

    private func divider() -> UIView {
        let line = UIView()
        line.backgroundColor = .separator
        line.hairlineHeight().isActive = true
        return line
    }

    /// Vertical bars with values on top and labels below. The highlighted bar
    /// uses the full accent; the rest a lighter tint; bars after `dimmedAfter`
    /// (future months) are empty.
    private func barChart(counts: [Int], labels: [String], highlight: Int?, dimmedAfter: Int?, names: [String], height: CGFloat) -> UIView {
        let maxCount = max(counts.max() ?? 0, 1)
        let columns = UIStackView()
        columns.axis = .horizontal
        columns.alignment = .bottom
        columns.distribution = .fillEqually
        columns.spacing = 5
        for index in counts.indices {
            let count = counts[index]
            let bar = UIView()
            bar.backgroundColor = count == 0 ? Theme.secondarySurface
                : index == highlight ? Theme.accent : Theme.accent.withAlphaComponent(0.45)
            bar.layer.cornerRadius = 4
            bar.layer.cornerCurve = .continuous
            bar.heightAnchor.constraint(equalToConstant: max(5, height * CGFloat(count) / CGFloat(maxCount))).isActive = true
            let value = UILabel()
            value.text = count > 0 ? "\(count)" : " "
            value.font = .monospacedDigitSystemFont(ofSize: 10, weight: index == highlight ? .bold : .medium)
            value.textColor = index == highlight ? .label : .secondaryLabel
            value.textAlignment = .center
            value.adjustsFontSizeToFitWidth = true
            value.minimumScaleFactor = 0.7
            let label = UILabel()
            label.text = labels[index]
            label.font = .systemFont(ofSize: 11, weight: index == highlight ? .semibold : .regular)
            label.textColor = index == highlight ? .label : (dimmedAfter.map { index > $0 } == true ? .tertiaryLabel : .secondaryLabel)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            let column = UIStackView(arrangedSubviews: [value, bar, label])
            column.axis = .vertical
            column.alignment = .fill
            column.spacing = 6
            columns.addArrangedSubview(column)
            column.isAccessibilityElement = true
            column.accessibilityLabel = "\(names[index]), \(count) workouts"
        }
        return columns
    }

    // MARK: Data

    /// Grid shade per day (1–3). With this year's sessions loaded, days are
    /// shaded by sets logged, split into thirds of all workout days; until
    /// then by the number of workouts.
    private func activityLevels(_ days: [Date: Int]) -> [String: Int] {
        let formatter = DateFormatter.yearDayKey
        var levels: [String: Int] = [:]
        for (day, count) in days { levels[formatter.string(from: day)] = min(count, 3) }
        guard let history, !history.isEmpty else { return levels }
        var sets: [String: Int] = [:]
        for item in history {
            let key = formatter.string(from: Date(timeIntervalSince1970: item.startedAt / 1000))
            sets[key, default: 0] += item.totalSets
        }
        let sorted = sets.values.filter { $0 > 0 }.sorted()
        guard sorted.count >= 3 else { return levels }
        let low = sorted[sorted.count / 3]
        let high = sorted[sorted.count * 2 / 3]
        for key in levels.keys {
            let value = sets[key] ?? 0
            levels[key] = value >= high ? 3 : value >= low ? 2 : 1
        }
        return levels
    }

    /// Workout counts by day (start of day): from the year's workouts once
    /// loaded, until then from the summary, which covers only the current year.
    /// Nil when neither has arrived.
    private func days(in year: Int) -> [Date: Int]? {
        if let workouts = self.workouts(in: year) {
            return workouts.reduce(into: [:]) { days, item in
                days[calendar.startOfDay(for: Date(timeIntervalSince1970: item.startedAt / 1000)), default: 0] += 1
            }
        }
        guard year == currentYear, let summary else { return nil }
        let formatter = DateFormatter.yearDayKey
        return summary.sessions.reduce(into: [:]) { days, day in
            guard day.count > 0, let date = formatter.date(from: day.date), calendar.component(.year, from: date) == year else { return }
            days[calendar.startOfDay(for: date), default: 0] += day.count
        }
    }

    /// Longest streak of the year, by Home's rule (`convex/streak.ts`): one rest
    /// day between two workouts keeps the streak going and counts toward it.
    private func longestStreak(_ days: [Date: Int]) -> Int {
        let sorted = days.keys.sorted()
        guard var previous = sorted.first else { return 0 }
        var run = 1
        var best = 1
        for day in sorted.dropFirst() {
            let gap = calendar.dateComponents([.day], from: previous, to: day).day ?? 0
            run = gap - 1 <= 1 ? run + gap : 1
            best = max(best, run)
            previous = day
        }
        return best
    }
}

private extension DateFormatter {
    /// `yyyy-MM-dd` in the current time zone, matching `home:calendarSummary`.
    static var yearDayKey: DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}

/// A GitHub-style grid of the year: one column per week, one rounded square
/// per day, shaded by the number of workouts that day. It spans the full
/// width; weekday labels sit before January and scroll with the weeks. It
/// opens scrolled to today, or to January for a past year.
final class YearActivityGridView: UIView {
    static let cell: CGFloat = 12
    static let gap: CGFloat = 3
    private static let monthRow: CGFloat = 16
    fileprivate static let weekdayWidth: CGFloat = 30

    static func color(level: Int) -> UIColor {
        switch level {
        case 0: Theme.secondarySurface
        case 1: Theme.accent.withAlphaComponent(0.35)
        case 2: Theme.accent.withAlphaComponent(0.65)
        default: Theme.accent
        }
    }

    private let scroll = UIScrollView()
    private let canvas: Canvas
    private var didScrollToToday = false
    private var scrollLeading: NSLayoutConstraint!
    private var scrollTrailing: NSLayoutConstraint!
    /// How far the scroll area reaches past this view to the screen edges.
    private var bleed: (leading: CGFloat, trailing: CGFloat) = (0, 0)

    /// Touches in the bleed reach the grid too.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.inset(by: UIEdgeInsets(top: 0, left: -bleed.leading, bottom: 0, right: -bleed.trailing)).contains(point)
    }

    /// `levels` maps `yyyy-MM-dd` to a shade from 1 to 3; missing days are empty.
    init(year: Int, levels: [String: Int], calendar: Calendar = .current) {
        canvas = Canvas(year: year, levels: levels, calendar: calendar)
        super.init(frame: .zero)
        isAccessibilityElement = true

        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        canvas.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(canvas)

        scrollLeading = scroll.leadingAnchor.constraint(equalTo: leadingAnchor)
        scrollTrailing = scroll.trailingAnchor.constraint(equalTo: trailingAnchor)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: canvas.size.height),
            scrollLeading,
            scrollTrailing,
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            canvas.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            canvas.widthAnchor.constraint(equalToConstant: canvas.size.width),
            canvas.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The weeks scroll edge to edge on screen; at rest they line up with
        // the page's text through matching content insets.
        if let window {
            let frame = convert(bounds, to: window)
            let next = (max(0, frame.minX), max(0, window.bounds.width - frame.maxX))
            if next != bleed {
                bleed = next
                scrollLeading.constant = -next.0
                scrollTrailing.constant = next.1
                scroll.contentInset = UIEdgeInsets(top: 0, left: next.0, bottom: 0, right: next.1)
                setNeedsLayout()
                return
            }
        }
        guard !didScrollToToday, scroll.bounds.width > 0, window != nil else { return }
        didScrollToToday = true
        // Keep today's week near the trailing edge, with a little of the future after it.
        let visible = scroll.bounds.width - bleed.leading - bleed.trailing
        let target = canvas.todayMaxX + Self.cell * 2 - visible - bleed.leading
        let low = -bleed.leading
        let high = max(low, canvas.size.width + bleed.trailing - scroll.bounds.width)
        scroll.contentOffset.x = min(max(low, target), high)
    }

    private final class Canvas: UIView {
        let size: CGSize
        let todayMaxX: CGFloat
        private let cells: [(rect: CGRect, level: Int, future: Bool, today: Bool)]
        private let months: [(x: CGFloat, title: String)]
        private let weekdays: [(y: CGFloat, title: String)]

        init(year: Int, levels: [String: Int], calendar: Calendar) {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy-MM-dd"
            let first = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
            let last = calendar.date(from: DateComponents(year: year, month: 12, day: 31)) ?? first
            let gridStart = calendar.dateInterval(of: .weekOfYear, for: first)?.start ?? first
            let today = calendar.startOfDay(for: Date())
            let pitch = YearActivityGridView.cell + YearActivityGridView.gap
            let top = YearActivityGridView.monthRow
            // Weekday labels sit before the first week and scroll with the grid.
            let lead = YearActivityGridView.weekdayWidth
            var weekdays: [(y: CGFloat, title: String)] = []
            for row in 0..<7 where row % 2 == 1 {
                // Every other row, like GitHub (Mon, Wed, Fri when weeks start on Sunday).
                weekdays.append((top + CGFloat(row) * pitch, calendar.shortWeekdaySymbols[(calendar.firstWeekday - 1 + row) % 7]))
            }

            var cells: [(CGRect, Int, Bool, Bool)] = []
            var months: [(CGFloat, String)] = []
            var todayMaxX: CGFloat = 0
            var maxColumn = 0
            var day = first
            while day <= last {
                let offset = calendar.dateComponents([.day], from: gridStart, to: day).day ?? 0
                let column = offset / 7
                let row = offset % 7
                maxColumn = max(maxColumn, column)
                let rect = CGRect(x: lead + CGFloat(column) * pitch, y: top + CGFloat(row) * pitch,
                                  width: YearActivityGridView.cell, height: YearActivityGridView.cell)
                let level = levels[formatter.string(from: day)] ?? 0
                let isToday = day == today
                if isToday { todayMaxX = rect.maxX }
                cells.append((rect, level, day > today, isToday))
                if calendar.component(.day, from: day) == 1 {
                    let month = calendar.component(.month, from: day)
                    // Label the first full week of the month, as GitHub does.
                    let x = lead + CGFloat(row == 0 ? column : column + 1) * pitch
                    months.append((x, calendar.shortMonthSymbols[month - 1]))
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
            self.weekdays = weekdays
            self.cells = cells
            self.months = months
            self.todayMaxX = todayMaxX
            size = CGSize(width: lead + CGFloat(maxColumn + 1) * pitch - YearActivityGridView.gap,
                          height: top + 7 * pitch - YearActivityGridView.gap)
            super.init(frame: .zero)
            isOpaque = false
            backgroundColor = .clear
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Canvas, _: UITraitCollection) in
                view.setNeedsDisplay()
            }
        }

        required init?(coder: NSCoder) { nil }

        override func draw(_ rect: CGRect) {
            let labelAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10, weight: .medium),
                .foregroundColor: UIColor.secondaryLabel,
            ]
            for month in months {
                (month.title as NSString).draw(at: CGPoint(x: month.x, y: 0), withAttributes: labelAttributes)
            }
            for day in weekdays {
                let size = (day.title as NSString).size(withAttributes: labelAttributes)
                (day.title as NSString).draw(at: CGPoint(x: 0, y: day.y + (YearActivityGridView.cell - size.height) / 2), withAttributes: labelAttributes)
            }
            for cell in cells where cell.rect.intersects(rect) {
                let path = UIBezierPath(roundedRect: cell.rect, cornerRadius: 3)
                let color = YearActivityGridView.color(level: cell.level)
                (cell.future ? color.withAlphaComponent(0.45) : color).setFill()
                path.fill()
                if cell.today {
                    UIColor.label.withAlphaComponent(0.55).setStroke()
                    let ring = UIBezierPath(roundedRect: cell.rect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 2.5)
                    ring.lineWidth = 1.5
                    ring.stroke()
                }
            }
        }
    }
}

extension YearSparklineView: UIGestureRecognizerDelegate {
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }
}

/// A row that reports taps and dims while pressed.
private final class FavoriteRowView: UIStackView {
    var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func tapped() { onTap?() }

    override func accessibilityActivate() -> Bool {
        onTap?()
        return true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        UIView.animate(withDuration: 0.12) { self.alpha = 0.6 }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        UIView.animate(withDuration: 0.2) { self.alpha = 1 }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        UIView.animate(withDuration: 0.2) { self.alpha = 1 }
    }
}

private extension UIView {
    func allSubviews<T: UIView>(of type: T.Type) -> [T] {
        subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + $0.allSubviews(of: type) }
    }
}

/// A chart whose line draws itself in from the left.
class YearLineView: UIView {
    /// Empties the line before `draw`, without animating.
    func prepareDraw() {}
    func draw(delay: TimeInterval) {}
}

/// Workouts adding up over a year: the year's filled line in front, the year
/// before dashed behind it, both on the same January to December axis.
final class YearRaceView: YearLineView, UIGestureRecognizerDelegate {
    private let current: [Int]
    private let previous: [Int]
    private let days: Int
    private let tint: UIColor
    private let line = CAShapeLayer()
    private let previousLine = CAShapeLayer()
    private let area = CAShapeLayer()
    private let gradient = CAGradientLayer()
    private let dot = CAShapeLayer()
    private let marker = CAShapeLayer()
    private var scrubIndex: Int?
    /// Called with the day under the finger while dragging, nil on release.
    var onScrub: ((Int?) -> Void)?

    /// Running totals by day; `current` may stop at today.
    init(current: [Int], previous: [Int], days: Int, tint: UIColor) {
        self.current = current
        self.previous = previous
        self.days = days
        self.tint = tint
        super.init(frame: .zero)
        gradient.mask = area
        for shape in [line, previousLine] {
            shape.fillColor = nil
            shape.lineCap = .round
            shape.lineJoin = .round
        }
        line.lineWidth = 3
        previousLine.lineWidth = 2
        previousLine.lineDashPattern = [1, 5]
        marker.lineWidth = 1
        marker.opacity = 0
        for sublayer in [gradient, previousLine, marker, line, dot] { layer.addSublayer(sublayer) }
        applyColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: YearRaceView, _: UITraitCollection) in
            view.applyColors()
        }
        // Horizontal drags scrub; vertical ones still scroll the page.
        let pan = UIPanGestureRecognizer(target: self, action: #selector(scrub(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(scrub(_:)))
        press.minimumPressDuration = 0.2
        addGestureRecognizer(press)
    }

    required init?(coder: NSCoder) { nil }

    private func applyColors() {
        let color = tint.resolvedColor(with: traitCollection)
        line.strokeColor = color.cgColor
        dot.fillColor = color.cgColor
        gradient.colors = [color.withAlphaComponent(0.28).cgColor, color.withAlphaComponent(0).cgColor]
        previousLine.strokeColor = UIColor.secondaryLabel.resolvedColor(with: traitCollection).cgColor
        marker.strokeColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    private var plot: CGRect { bounds.insetBy(dx: 5, dy: 5) }

    private func point(_ index: Int, in totals: [Int]) -> CGPoint {
        let top = CGFloat(max(current.last ?? 0, previous.last ?? 0, 1))
        return CGPoint(x: plot.minX + plot.width * CGFloat(index) / CGFloat(max(days - 1, 1)),
                       y: plot.maxY - plot.height * CGFloat(totals[index]) / top)
    }

    private func path(_ totals: [Int]) -> UIBezierPath {
        let path = UIBezierPath()
        for index in totals.indices {
            index == 0 ? path.move(to: point(0, in: totals)) : path.addLine(to: point(index, in: totals))
        }
        return path
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !current.isEmpty, bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = path(current)
        line.path = path.cgPath
        previousLine.path = self.path(previous).cgPath
        path.addLine(to: CGPoint(x: point(current.count - 1, in: current).x, y: bounds.maxY))
        path.addLine(to: CGPoint(x: plot.minX, y: bounds.maxY))
        path.close()
        area.path = path.cgPath
        gradient.frame = bounds
        moveDot(to: scrubIndex ?? current.count - 1)
        CATransaction.commit()
    }

    private func moveDot(to index: Int) {
        let center = point(index, in: current)
        dot.path = UIBezierPath(ovalIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)).cgPath
        let rule = UIBezierPath()
        rule.move(to: CGPoint(x: center.x, y: 0))
        rule.addLine(to: CGPoint(x: center.x, y: bounds.maxY))
        marker.path = rule.cgPath
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }

    @objc private func scrub(_ gesture: UIGestureRecognizer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        switch gesture.state {
        case .began, .changed:
            let share = (gesture.location(in: self).x - plot.minX) / max(plot.width, 1)
            let index = min(max(Int((share * CGFloat(days - 1)).rounded()), 0), current.count - 1)
            guard index != scrubIndex else { return }
            scrubIndex = index
            marker.opacity = 1
            moveDot(to: index)
            onScrub?(index)
        default:
            scrubIndex = nil
            marker.opacity = 0
            moveDot(to: current.count - 1)
            onScrub?(nil)
        }
    }

    override func prepareDraw() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        setDrawn(false)
    }

    private func setDrawn(_ drawn: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.strokeEnd = drawn ? 1 : 0
        for sublayer in [gradient, previousLine, dot] { sublayer.opacity = drawn ? 1 : 0 }
        CATransaction.commit()
    }

    override func draw(delay: TimeInterval) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        setDrawn(true)
        let begin = CACurrentMediaTime() + delay
        func animate(_ layer: CALayer, _ key: String, after start: TimeInterval, for duration: TimeInterval) {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = 0
            animation.toValue = 1
            animation.beginTime = begin + start
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.4, 0.2, 1)
            animation.fillMode = .backwards
            layer.add(animation, forKey: key)
        }
        animate(previousLine, "opacity", after: 0, for: 0.3)
        animate(line, "strokeEnd", after: 0, for: 0.9)
        animate(gradient, "opacity", after: 0.45, for: 0.5)
        animate(dot, "opacity", after: 0.8, for: 0.25)
    }
}

/// A small progress line through one value per session, drawn left to right.
/// `filled` adds a soft gradient under the line and a dot on the last point.
final class YearSparklineView: YearLineView {
    private let values: [Double]
    private let tint: UIColor
    private let line = CAShapeLayer()
    private let area = CAShapeLayer()
    private let gradient = CAGradientLayer()
    /// Holds the fill; its mask grows left to right as the line draws.
    private let fillHost = CALayer()
    private let fillReveal = CALayer()
    private let dot = CAShapeLayer()
    private let filled: Bool
    private var plotted: [CGPoint] = []
    private let marker = CAShapeLayer()
    private let markerDot = CAShapeLayer()
    private var scrubIndex: Int?
    /// Called with the point under the finger while dragging, nil on release.
    /// Setting it makes the chart scrubbable.
    var onScrub: ((Int?) -> Void)? {
        didSet { if onScrub != nil, gestureRecognizers?.isEmpty ?? true { enableScrubbing() } }
    }

    init(values: [Double], tint: UIColor, lineWidth: CGFloat, filled: Bool) {
        self.values = values
        self.tint = tint
        self.filled = filled
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        line.fillColor = nil
        line.lineWidth = lineWidth
        line.lineCap = .round
        line.lineJoin = .round
        if filled {
            gradient.mask = area
            fillHost.addSublayer(gradient)
            fillReveal.backgroundColor = UIColor.black.cgColor
            fillReveal.anchorPoint = CGPoint(x: 0, y: 0.5)
            fillHost.mask = fillReveal
            layer.addSublayer(fillHost)
        }
        layer.addSublayer(line)
        layer.addSublayer(dot)
        applyColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: YearSparklineView, _: UITraitCollection) in
            view.applyColors()
        }
    }

    required init?(coder: NSCoder) { nil }

    private func applyColors() {
        let color = tint.resolvedColor(with: traitCollection)
        line.strokeColor = color.cgColor
        dot.fillColor = color.cgColor
        gradient.colors = [color.withAlphaComponent(0.28).cgColor, color.withAlphaComponent(0).cgColor]
    }

    private func points(in rect: CGRect) -> [CGPoint] {
        guard values.count > 1, let low = values.min(), let high = values.max() else { return [] }
        let span = max(high - low, high * 0.02, 0.0001)
        return values.enumerated().map { index, value in
            CGPoint(x: rect.minX + rect.width * CGFloat(index) / CGFloat(values.count - 1),
                    y: rect.maxY - rect.height * CGFloat((value - low) / span))
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = line.lineWidth / 2 + (filled ? 4 : 1)
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let pts = points(in: rect)
        plotted = pts
        guard let first = pts.first, let last = pts.last else { return }
        let path = UIBezierPath()
        path.move(to: first)
        // Gentle curve through each point (midpoint smoothing).
        for (previous, point) in zip(pts, pts.dropFirst()) {
            let mid = CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2)
            path.addQuadCurve(to: mid, controlPoint: previous)
        }
        path.addLine(to: last)
        line.frame = bounds
        line.path = path.cgPath
        if filled {
            let fill = path.copy() as! UIBezierPath
            fill.addLine(to: CGPoint(x: last.x, y: bounds.maxY))
            fill.addLine(to: CGPoint(x: first.x, y: bounds.maxY))
            fill.close()
            fillHost.frame = bounds
            gradient.frame = bounds
            fillReveal.bounds = bounds
            fillReveal.position = CGPoint(x: 0, y: bounds.midY)
            area.frame = bounds
            area.path = fill.cgPath
            let radius = line.lineWidth + 1.5
            dot.path = UIBezierPath(ovalIn: CGRect(x: last.x - radius, y: last.y - radius, width: radius * 2, height: radius * 2)).cgPath
        }
    }

    private func enableScrubbing() {
        isUserInteractionEnabled = true
        marker.strokeColor = UIColor.separator.cgColor
        marker.lineWidth = 1
        marker.lineDashPattern = [3, 3]
        markerDot.lineWidth = 3
        for layer in [marker, markerDot] {
            layer.opacity = 0
            self.layer.addSublayer(layer)
        }
        // Horizontal drags scrub; vertical ones still scroll the page.
        let pan = UIPanGestureRecognizer(target: self, action: #selector(scrub(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(scrub(_:)))
        press.minimumPressDuration = 0.2
        addGestureRecognizer(press)
    }

    @objc private func scrub(_ gesture: UIGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            let x = gesture.location(in: self).x
            guard let index = plotted.indices.min(by: { abs(plotted[$0].x - x) < abs(plotted[$1].x - x) }) else { return }
            if index != scrubIndex {
                scrubIndex = index
                showMarker(at: plotted[index])
                onScrub?(index)
            }
        default:
            scrubIndex = nil
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.2)
            marker.opacity = 0
            markerDot.opacity = 0
            CATransaction.commit()
            onScrub?(nil)
        }
    }

    private func showMarker(at point: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let line = UIBezierPath()
        line.move(to: CGPoint(x: point.x, y: 0))
        line.addLine(to: CGPoint(x: point.x, y: bounds.maxY))
        marker.path = line.cgPath
        markerDot.path = UIBezierPath(ovalIn: CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12)).cgPath
        markerDot.fillColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
        markerDot.strokeColor = tint.resolvedColor(with: traitCollection).cgColor
        marker.opacity = 1
        markerDot.opacity = 1
        CATransaction.commit()
    }

    override func prepareDraw() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.strokeEnd = 0
        gradient.opacity = 0
        dot.opacity = 0
        CATransaction.commit()
    }

    /// Draws the line in from the left; the fill and end dot follow it.
    override func draw(delay: TimeInterval) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.strokeEnd = 1
        gradient.opacity = 1
        dot.opacity = 1
        CATransaction.commit()
        let begin = CACurrentMediaTime() + delay
        let stroke = CABasicAnimation(keyPath: "strokeEnd")
        stroke.fromValue = 0
        stroke.toValue = 1
        stroke.beginTime = begin
        stroke.duration = filled ? 0.9 : 0.6
        stroke.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.4, 0.2, 1)
        stroke.fillMode = .backwards
        line.add(stroke, forKey: "draw")
        // The fill follows the tip of the line instead of fading in ahead of it.
        let sweep = CABasicAnimation(keyPath: "bounds.size.width")
        sweep.fromValue = 0
        sweep.toValue = bounds.width
        sweep.beginTime = begin
        sweep.duration = stroke.duration
        sweep.timingFunction = stroke.timingFunction
        sweep.fillMode = .backwards
        fillReveal.add(sweep, forKey: "sweep")
        for (target, start) in [(gradient as CALayer, 0.0), (dot as CALayer, 0.85)] {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.beginTime = begin + stroke.duration * start
            fade.duration = 0.3
            fade.fillMode = .backwards
            target.add(fade, forKey: "fade")
        }
    }
}
