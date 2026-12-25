import UIKit

/// Profile → 1000 club: a ring split by squat + bench + deadlift, each lift with
/// its icon, an Estimated toggle, and the total over time.
final class ThousandClubViewController: UITableViewController {
    private enum Section: Int, CaseIterable { case summary, history, leaderboard }

    private let store: GymStore
    private var summary: ThousandClubSummary?
    private var rankings: [ThousandClubRanking] = []
    private var rankingLoading = false
    private var rankingError = false
    private var rankingRequest = UUID()
    private var loadError = false
    private var loading = false
    private var estimated = UserDefaults.standard.bool(forKey: ThousandClub.estimatedPreferenceKey)
    private var weightUnitObserver: NSObjectProtocol?
    /// Session history per lift, in `summary.lifts` order, keyed by the exercise ids it was loaded for.
    private var histories: [[HistorySession]] = []
    private var historyIDs: [String?] = []
    private var historyRequest = UUID()
    private var historyLoading = false
    private var points: [ThousandClubHistoryPoint] = []
    /// The ring fills from empty the first time it has data.
    private var ringShown = false

    init(store: GymStore, summary: ThousandClubSummary? = nil) {
        self.store = store
        self.summary = summary
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { nil }

    isolated deinit {
        if let weightUnitObserver {
            NotificationCenter.default.removeObserver(weightUnitObserver)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "1000 club"
        tableView.backgroundColor = Theme.pageBackground
        tableView.register(ThousandClubCell.self, forCellReuseIdentifier: "thousandClub")
        tableView.register(ThousandClubChartCell.self, forCellReuseIdentifier: "thousandClubChart")
        tableView.register(ThousandClubLeaderboardCell.self, forCellReuseIdentifier: "thousandClubLeaderboard")
        refreshControl = UIRefreshControl()
        refreshControl?.addAction(UIAction { [weak self] _ in self?.load(forceHistory: true) }, for: .valueChanged)
        weightUnitObserver = NotificationCenter.default.addObserver(
            forName: WeightUnit.didChange, object: nil, queue: .main
        ) { [weak self] _ in self?.tableView.reloadData() }
        loadLeaderboard()
        if let summary {
            self.summary = ThousandClub.applyingLiveSession(summary, session: store.session)
            loadHistory()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if summary == nil || refreshControl?.isRefreshing == false {
            load()
        }
    }

    private func loadLeaderboard() {
        let request = UUID()
        rankingRequest = request
        let requestedEstimate = estimated
        rankingLoading = true
        rankingError = false
        Task {
            do {
                let rows: [ThousandClubRanking] = try await store.featureQuery("thousandClub:leaderboard", args: ["estimated": requestedEstimate])
                guard request == rankingRequest else { return }
                var seen = Set<String>()
                rankings = rows.filter { seen.insert($0.userId).inserted }
            } catch {
                guard request == rankingRequest else { return }
                rankings = []
                rankingError = true
            }
            rankingLoading = false
            if isViewLoaded { reconfigure() }
        }
    }

    /// `forceHistory` is pull-to-refresh: sync pending sets, recompute the leaderboard row
    /// on the server, then reload the summary and every lift's history from the database.
    private func load(forceHistory: Bool = false) {
        guard !loading else { return }
        loading = true
        loadError = false
        reconfigure()
        Task {
            defer {
                self.loading = false
                self.refreshControl?.endRefreshing()
                if self.isViewLoaded { self.reconfigure() }
            }
            if forceHistory {
                await store.refreshThousandClubRanking()
                loadLeaderboard()
            }
            do {
                let remote: ThousandClubSummary = try await store.featureQuery("thousandClub:getMine")
                // Ring uses the query first, then folds in live sets so it matches
                // Total over time even when the deployment is still completed-only.
                summary = ThousandClub.applyingLiveSession(remote, session: store.session)
                loadHistory(force: forceHistory)
            } catch is CancellationError {
            } catch {
                self.loadError = true
            }
        }
    }

    /// Full history for each matched lift, so the chart's last step matches the summary.
    /// Completed progress plus sets from the live unfinished workout (same as `thousandClub:getMine`).
    private func loadHistory(force: Bool = false) {
        guard let summary else { return }
        let ids = summary.lifts.map(\.exerciseId)
        guard ids != historyIDs || (force && !historyLoading) else { return }
        let request = UUID()
        historyRequest = request
        if ids != historyIDs {
            histories = []
            historyIDs = ids
            points = []
        }
        let exerciseIDs = ids.compactMap { $0 }
        guard ids.count == 3, Set(exerciseIDs).count == 3,
              let firstID = exerciseIDs.first, let secondID = exerciseIDs.dropFirst().first,
              let thirdID = exerciseIDs.last else {
            historyLoading = false
            return
        }
        historyLoading = true
        reconfigure()
        Task {
            async let first = loadExerciseHistory(firstID)
            async let second = loadExerciseHistory(secondID)
            async let third = loadExerciseHistory(thirdID)
            let loaded = await [first, second, third]
            guard request == historyRequest else { return }
            historyLoading = false
            histories = loaded
            recomputePoints()
            if isViewLoaded { reconfigure() }
        }
    }

    private func loadExerciseHistory(_ id: String) async -> [HistorySession] {
        let response: ProgressResponse? = try? await store.featureQuery(
            "sessions:getExerciseProgress", args: ["exerciseId": id, "includeHistory": true]
        )
        var sessions = (response?.rep_history ?? []).compactMap { row -> HistorySession? in
            guard let date = GymStore.parseISO(row.date) else { return nil }
            return HistorySession(date: date, sets: row.sets.map(\.historySet).filter(\.isMeaningful))
        }
        if let current = Self.currentSessionHistory(exerciseId: id, session: store.session) { sessions.append(current) }
        return sessions
    }

    /// Strength sets from the live workout for one lift, dated today so the chart steps with the summary.
    private static func currentSessionHistory(exerciseId: String, session: WorkoutSession?) -> HistorySession? {
        guard let session, session.status == nil || session.status == "active" else { return nil }
        let matching = session.exercises.filter { exercise in exercise.exerciseId == exerciseId }
        let logged: [SessionSet] = matching.flatMap(\.sets)
        var sets: [HistorySet] = []
        sets.reserveCapacity(logged.count)
        for set in logged {
            let history = set.historySet
            guard history.kind == "strength", history.isMeaningful, history.weight > 0, history.reps > 0 else { continue }
            sets.append(history)
        }
        guard !sets.isEmpty else { return nil }
        let date = Date(timeIntervalSince1970: session.startedAt / 1000)
        guard ThousandClub.isValidDate(date) else { return nil }
        return HistorySession(date: date, sets: sets)
    }

    private func recomputePoints() {
        points = ThousandClub.totalHistory(histories, estimated: estimated)
        if let summary, !histories.isEmpty {
            self.summary = ThousandClub.applyingHistories(summary, histories: histories)
        }
    }

    /// Updates the visible cells in place so the ring animates between values.
    private func reconfigure() {
        guard isViewLoaded else { return }
        guard tableView.window != nil else {
            tableView.reloadData()
            return
        }
        let rows = Section.allCases.map { IndexPath(row: 0, section: $0.rawValue) }
        // Footer copy follows the toggle.
        for section in Section.allCases {
            guard let footer = tableView.footerView(forSection: section.rawValue) else { continue }
            var content = footer.defaultContentConfiguration()
            content.text = self.tableView(tableView, titleForFooterInSection: section.rawValue)
            footer.contentConfiguration = content
        }
        UIView.performWithoutAnimation {
            tableView.reconfigureRows(at: rows)
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 1 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section) {
        case .history: return "Total over time"
        case .leaderboard: return "Leaderboard"
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if Section(rawValue: section) == .leaderboard { return "Rankings refresh hourly and include public profiles with all three lifts." }
        guard Section(rawValue: section) == .summary else {
            return "Each step is a new best for squat, bench, or deadlift. Tap or drag to see a date."
        }
        if loadError { return "Couldn’t refresh your total. Pull to retry." }
        return estimated
            ? "Estimated uses the same Epley 1RM as the exercise chart: the best set across your history and current workout, including true singles. It is never lower than your recorded bar weight."
            : "Recorded values use the heaviest bar weight you lifted for any reps, including sets in your current workout. Turn on Estimated for the chart’s 1RM."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if Section(rawValue: indexPath.section) == .leaderboard {
            // Reconfiguration requires UIKit to return the existing cell for this row.
            let reusable = tableView.dequeueReusableCell(withIdentifier: "thousandClubLeaderboard", for: indexPath)
            guard let cell = reusable as? ThousandClubLeaderboardCell else { return reusable }
            cell.configure(rows: rankings, loading: rankingLoading, error: rankingError)
            cell.onSelect = { [weak self] entry in self?.openProfile(entry) }
            return cell
        }
        if Section(rawValue: indexPath.section) == .history {
            let reusable = tableView.dequeueReusableCell(withIdentifier: "thousandClubChart", for: indexPath)
            guard let cell = reusable as? ThousandClubChartCell else { return reusable }
            cell.chart.configure(
                points: points,
                goalLb: summary?.goalLb ?? 1000,
                liftTitles: summary?.lifts.map(\.title) ?? [],
                loading: historyLoading || (loading && summary == nil)
            )
            return cell
        }
        let reusable = tableView.dequeueReusableCell(withIdentifier: "thousandClub", for: indexPath)
        guard let cell = reusable as? ThousandClubCell else { return reusable }
        cell.configure(
            summary: summary,
            estimated: estimated,
            loading: loading,
            icons: iconInfo(),
            animated: ringShown
        )
        if summary != nil, !ringShown {
            // First data: draw empty, then fill on the next run loop.
            ringShown = true
            cell.emptyRing()
            DispatchQueue.main.async { [weak self] in self?.reconfigure() }
        }
        cell.onEstimatedChange = { [weak self] value in
            guard let self else { return }
            self.estimated = value
            UserDefaults.standard.set(value, forKey: ThousandClub.estimatedPreferenceKey)
            self.recomputePoints()
            self.loadLeaderboard()
            self.reconfigure()
        }
        return cell
    }

    private func openProfile(_ entry: ThousandClubRanking) {
        let profile = CommunityProfileViewController(store: store, userId: entry.userId, name: entry.name, imageUrl: entry.imageUrl)
        navigationController?.pushViewController(profile, animated: true)
    }

    private func iconInfo() -> [String: ThousandClubCell.IconInfo] {
        guard let summary else { return [:] }
        var result: [String: ThousandClubCell.IconInfo] = [:]
        for lift in summary.lifts {
            let entry = lift.exerciseId.flatMap { id in store.catalog.first { $0.id == id } }
            result[lift.lift] = .init(icon: entry?.icon, exerciseType: entry?.exerciseType)
        }
        return result
    }

    override func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool { false }
}

/// One table cell keeps the leaderboard together in the inset grouped card.
private final class ThousandClubLeaderboardCell: UITableViewCell {
    private let stack = UIStackView()
    /// Opens the athlete's profile.
    var onSelect: ((ThousandClubRanking) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = Theme.surface
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(rows: [ThousandClubRanking], loading: Bool, error: Bool) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if loading {
            for _ in 0..<3 { stack.addArrangedSubview(skeleton()) }
            stack.isAccessibilityElement = true
            stack.accessibilityLabel = "Loading leaderboard"
        } else if error || rows.isEmpty {
            stack.isAccessibilityElement = false
            let label = UILabel()
            label.text = error ? "Couldn’t load leaderboard. Pull to refresh." : "No one has qualified yet — be the first"
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .secondaryLabel
            label.numberOfLines = 0
            label.textAlignment = .center
            let holder = UIStackView(arrangedSubviews: [label])
            holder.isLayoutMarginsRelativeArrangement = true
            holder.layoutMargins = UIEdgeInsets(top: 18, left: 8, bottom: 18, right: 8)
            stack.addArrangedSubview(holder)
        } else {
            stack.isAccessibilityElement = false
            for item in ThousandClub.ranked(rows) {
                stack.addArrangedSubview(row(item.row, rank: item.rank))
            }
        }
    }

    private func row(_ entry: ThousandClubRanking, rank: Int) -> UIView {
        let container = UIControl()
        container.backgroundColor = entry.isSelf ? Theme.accent.withAlphaComponent(0.10) : Theme.secondarySurface
        container.layer.cornerRadius = 14
        container.addAction(UIAction { [weak self] _ in self?.onSelect?(entry) }, for: .touchUpInside)
        // Dim while pressed, like a table row highlight.
        container.addAction(UIAction { [weak container] _ in container?.alpha = 0.6 }, for: [.touchDown, .touchDragEnter])
        container.addAction(UIAction { [weak container] _ in
            UIView.animate(withDuration: 0.2) { container?.alpha = 1 }
        }, for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])

        let badge = UILabel()
        badge.text = "\(rank)"
        badge.font = .preferredFont(forTextStyle: .subheadline).withWeight(.bold)
        badge.adjustsFontForContentSizeCategory = true
        badge.textAlignment = .center
        badge.textColor = rank <= 3 ? .white : .secondaryLabel
        switch rank {
        case 1: badge.backgroundColor = UIColor(red: 0.72, green: 0.49, blue: 0.09, alpha: 1)
        case 2: badge.backgroundColor = UIColor(red: 0.49, green: 0.53, blue: 0.57, alpha: 1)
        case 3: badge.backgroundColor = UIColor(red: 0.64, green: 0.36, blue: 0.22, alpha: 1)
        default: badge.backgroundColor = Theme.controlSurface
        }
        badge.layer.cornerRadius = 14
        badge.clipsToBounds = true
        badge.widthAnchor.constraint(equalToConstant: 28).isActive = true
        badge.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let avatar = avatarView(entry)

        let name = UILabel()
        name.text = entry.name + (entry.isSelf ? " (You)" : "")
        name.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 0
        let total = UILabel()
        total.text = WeightUnit.text(entry.totalLb)
        total.font = .preferredFont(forTextStyle: .subheadline).withWeight(.bold)
        total.adjustsFontForContentSizeCategory = true
        total.setContentCompressionResistancePriority(.required, for: .horizontal)
        let heading = UIStackView(arrangedSubviews: [name, total])
        heading.alignment = .firstBaseline
        heading.spacing = 8

        let progress = UIProgressView(progressViewStyle: .default)
        progress.progressTintColor = Theme.accent
        progress.trackTintColor = Theme.accent.withAlphaComponent(0.14)
        progress.progress = Float(min(1, entry.totalLb / 1000))
        let details = UIStackView(arrangedSubviews: [heading])
        details.axis = .vertical
        details.spacing = 8
        var breakdownText: String?
        if let squat = entry.squatLb, let bench = entry.benchLb, let deadlift = entry.deadliftLb {
            let text = "S \(WeightUnit.value(squat)) · B \(WeightUnit.value(bench)) · D \(WeightUnit.value(deadlift)) \(WeightUnit.current.rawValue)"
            breakdownText = text
            let breakdown = UILabel()
            breakdown.text = text
            breakdown.font = .preferredFont(forTextStyle: .caption1)
            breakdown.adjustsFontForContentSizeCategory = true
            breakdown.textColor = .secondaryLabel
            breakdown.numberOfLines = 0
            details.addArrangedSubview(breakdown)
        }
        details.addArrangedSubview(progress)
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right",
            withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small).applying(UIImage.SymbolConfiguration(weight: .semibold))))
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let horizontal = UIStackView(arrangedSubviews: [badge, avatar, details, chevron])
        horizontal.alignment = .center
        horizontal.spacing = 10
        horizontal.isUserInteractionEnabled = false
        horizontal.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(horizontal)
        NSLayoutConstraint.activate([
            horizontal.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            horizontal.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12),
            horizontal.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            horizontal.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
        ])
        container.isAccessibilityElement = true
        container.accessibilityTraits = .button
        container.accessibilityHint = "Opens profile"
        let accessibleLifts = breakdownText.map { ", \($0)" } ?? ""
        container.accessibilityLabel = "Rank \(rank), \(entry.name)\(entry.isSelf ? ", you" : ""), \(WeightUnit.text(entry.totalLb))\(accessibleLifts), \(Int(min(100, entry.totalLb / 10))) percent of the goal"
        return container
    }

    /// Profile photo over initials; the initials stay if there's no photo or it fails to load.
    private func avatarView(_ entry: ThousandClubRanking) -> UIView {
        let size: CGFloat = 40
        let avatar = UIView()
        avatar.backgroundColor = Theme.accent.withAlphaComponent(0.13)
        avatar.layer.cornerRadius = size / 2
        avatar.clipsToBounds = true
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.widthAnchor.constraint(equalToConstant: size).isActive = true
        avatar.heightAnchor.constraint(equalToConstant: size).isActive = true

        let initials = UILabel()
        initials.text = ProfileAvatar.initials(entry.name)
        initials.font = .systemFont(ofSize: 13, weight: .bold)
        initials.textAlignment = .center
        initials.textColor = Theme.accent
        let photo = UIImageView()
        photo.contentMode = .scaleAspectFill
        for view in [initials, photo] {
            view.translatesAutoresizingMaskIntoConstraints = false
            avatar.addSubview(view)
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: avatar.topAnchor),
                view.bottomAnchor.constraint(equalTo: avatar.bottomAnchor),
                view.leadingAnchor.constraint(equalTo: avatar.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: avatar.trailingAnchor),
            ])
        }

        guard let url = entry.imageUrl.flatMap(URL.init(string:)) else { return avatar }
        if let cached = ProfileAvatar.cached(url) {
            photo.image = cached
            initials.isHidden = true
        } else {
            ProfileAvatar.load(url) { [weak photo, weak initials] image in
                guard let photo, let image else { return }
                photo.image = image
                initials?.isHidden = true
            }
        }
        return avatar
    }

    private func skeleton() -> UIView {
        let container = UIView()
        container.backgroundColor = Theme.secondarySurface
        container.layer.cornerRadius = 14
        let circle = UIView()
        circle.backgroundColor = Theme.controlSurface
        circle.layer.cornerRadius = 20
        let line = UIView()
        line.backgroundColor = Theme.controlSurface
        line.layer.cornerRadius = 5
        let track = UIView()
        track.backgroundColor = Theme.controlSurface
        track.layer.cornerRadius = 2
        for view in [circle, line, track] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: 64),
            circle.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 48),
            circle.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            circle.widthAnchor.constraint(equalToConstant: 40),
            circle.heightAnchor.constraint(equalToConstant: 40),
            line.leadingAnchor.constraint(equalTo: circle.trailingAnchor, constant: 10),
            line.topAnchor.constraint(equalTo: container.topAnchor, constant: 17),
            line.widthAnchor.constraint(equalTo: container.widthAnchor, multiplier: 0.35),
            line.heightAnchor.constraint(equalToConstant: 10),
            track.leadingAnchor.constraint(equalTo: line.leadingAnchor),
            track.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            track.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 10),
            track.heightAnchor.constraint(equalToConstant: 4),
        ])
        return container
    }
}
