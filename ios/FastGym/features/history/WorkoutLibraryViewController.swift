import UIKit

/// History and plans fetch one bounded page at a time, only while opened.
final class WorkoutLibraryViewController: UITableViewController {
    private let store: GymStore
    private let picker = UISegmentedControl(items: [AppLanguage.text("History"), AppLanguage.text("Plans")])
    private var workouts: [WorkoutHistoryItem] = []
    private var plans: [UpcomingPlan] = []
    private var cursor: String?
    private var done = false
    private var loading = false
    private var generation = 0
    private var loadTask: Task<Void, Never>?
    private var errorText: String?

    init(store: GymStore, plans: Bool = false) {
        self.store = store
        super.init(style: .plain)
        picker.selectedSegmentIndex = plans ? 1 : 0
    }
    required init?(coder: NSCoder) { nil }
    isolated deinit { loadTask?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = AppLanguage.text("Your training")
        navigationItem.titleView = picker
        picker.addAction(UIAction { [weak self] _ in self?.reset() }, for: .valueChanged)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        tableView.register(LibraryCardCell.self, forCellReuseIdentifier: LibraryCardCell.reuseID)
        // Home's previous-sessions look: cards on the workout background.
        tableView.backgroundColor = Theme.pageBackground
        tableView.separatorStyle = .none
        tableView.contentInset.top = 8
        refreshControl = UIRefreshControl()
        refreshControl?.addAction(UIAction { [weak self] _ in self?.reset() }, for: .valueChanged)
        NotificationCenter.default.addObserver(forName: .workoutDeleted, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let id = note.object as? String, let index = self.workouts.firstIndex(where: { $0.id == id }) else { return }
                self.workouts.remove(at: index)
                self.tableView.reloadData()
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(planDeleted(_:)), name: .workoutPlanDeleted, object: store)
        NotificationCenter.default.addObserver(self, selector: #selector(planRestored), name: .workoutPlanRestored, object: store)
        updatePlanAction()
        load()
    }

    private func updatePlanAction() {
        navigationItem.rightBarButtonItem = picker.selectedSegmentIndex == 1 ? UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            let editor = SavedWorkoutEditorViewController(store: store, plan: nil) { [weak self] id in
                guard let self else { return }
                reset()
                navigationController?.pushViewController(PlannedWorkoutDetailViewController(store: store, id: id), animated: true)
            }
            present(UINavigationController(rootViewController: editor), animated: true)
        }) : nil
        navigationItem.rightBarButtonItem?.accessibilityLabel = AppLanguage.text("New saved workout")
    }

    private func reset() {
        generation += 1
        loadTask?.cancel()
        workouts = []; plans = []; cursor = nil; done = false; loading = false; errorText = nil
        updatePlanAction()
        tableView.reloadData()
        load()
    }

    @objc private func planDeleted(_ notification: Notification) {
        guard picker.selectedSegmentIndex == 1, let id = notification.userInfo?["id"] as? String else { return }
        let resumeLoading = loading
        if resumeLoading {
            generation += 1
            loadTask?.cancel()
            loading = false
        }
        guard let index = plans.firstIndex(where: { $0.id == id }) else {
            if resumeLoading { load() }
            return
        }
        plans.remove(at: index)
        let generation = generation
        tableView.performBatchUpdates {
            tableView.deleteRows(at: [IndexPath(row: index, section: 0)], with: UIAccessibility.isReduceMotionEnabled ? .none : .automatic)
        } completion: { [weak self] _ in
            guard let self, self.generation == generation else { return }
            if resumeLoading { load() } else { tableView.reloadData() }
        }
    }

    @objc private func planRestored() {
        if picker.selectedSegmentIndex == 1 { reset() }
    }

    private func plan(at indexPath: IndexPath) -> UpcomingPlan? {
        guard picker.selectedSegmentIndex == 1, plans.indices.contains(indexPath.row) else { return nil }
        return plans[indexPath.row]
    }

    private func confirmDeletion(_ plan: UpcomingPlan) {
        PlanDeletion.confirm(id: plan.id, title: plan.title, store: store, from: self)
    }

    private func load() {
        guard !loading, !done else { return }
        loading = true
        errorText = nil
        let generation = generation
        let isPlan = picker.selectedSegmentIndex == 1
        let args: [String: Any] = ["paginationOpts": ["numItems": 20, "cursor": cursor as Any? ?? NSNull()]]
        tableView.reloadData()
        loadTask = Task {
            defer {
                if generation == self.generation {
                    loading = false
                    refreshControl?.endRefreshing()
                    tableView.reloadData()
                }
            }
            do {
                if isPlan {
                    let result: LibraryPage<UpcomingPlan> = try await store.featureQuery("plannedWorkouts:listMine", args: args)
                    let page = await withExercises(result.page)
                    guard !Task.isCancelled, generation == self.generation else { return }
                    plans += page.filter { item in !plans.contains { $0.id == item.id } }
                    cursor = result.continueCursor; done = result.isDone
                } else {
                    let result: LibraryPage<WorkoutHistoryItem> = try await store.featureQuery("sessions:listMineSummaries", args: args)
                    guard !Task.isCancelled, generation == self.generation else { return }
                    workouts += result.page.filter { item in !workouts.contains { $0.id == item.id } }
                    cursor = result.continueCursor; done = result.isDone
                }
            } catch {
                if !Task.isCancelled, generation == self.generation { errorText = error.localizedDescription }
            }
        }
    }

    /// Servers before `listMine` sent each plan's exercises are asked plan by
    /// plan, so every row can still show the muscles it trains.
    private func withExercises(_ page: [UpcomingPlan]) async -> [UpcomingPlan] {
        guard page.contains(where: { $0.exercises == nil }) else { return page }
        let store = store
        let fetched = await withTaskGroup(of: (String, [UpcomingPlan.Exercise]?).self) { group in
            for plan in page where plan.exercises == nil {
                group.addTask {
                    let full: WorkoutPlan? = try? await store.featureQuery("plannedWorkouts:getForLink", args: ["plannedWorkoutId": plan.id])
                    return (plan.id, full?.exercises.map {
                        UpcomingPlan.Exercise(exerciseId: $0.exerciseId, exerciseName: $0.exerciseName, sets: $0.sets)
                    })
                }
            }
            var result: [String: [UpcomingPlan.Exercise]] = [:]
            for await (id, exercises) in group { result[id] = exercises }
            return result
        }
        return page.map { plan in
            var plan = plan
            if plan.exercises == nil { plan.exercises = fetched[plan.id] }
            return plan
        }
    }

    private func catalogEntry(id: String?, name: String) -> CatalogExercise? {
        let catalog = store.catalog
        if let id, let match = catalog.first(where: { $0.id == id }) { return match }
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        return catalog.first { $0.name.lowercased() == key }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        (picker.selectedSegmentIndex == 1 ? plans.count : workouts.count) + 1
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let isPlan = picker.selectedSegmentIndex == 1
        let count = isPlan ? plans.count : workouts.count
        guard indexPath.row < count else {
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
            var content = cell.defaultContentConfiguration()
            content.text = loading ? AppLanguage.text("Loading…") : errorText != nil ? AppLanguage.text("Couldn’t load. Tap to retry.") : count == 0 ? AppLanguage.text(isPlan ? "No saved plans yet" : "No completed workouts yet") : done ? AppLanguage.text("You’re all caught up") : AppLanguage.text("Load more")
            content.secondaryText = errorText
            content.textProperties.color = .secondaryLabel
            content.textProperties.alignment = .center
            content.secondaryTextProperties.alignment = .center
            cell.contentConfiguration = content
            cell.backgroundColor = .clear
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: LibraryCardCell.reuseID, for: indexPath) as! LibraryCardCell
        let card: ExerciseRowCard
        if isPlan {
            let plan = plans[indexPath.row]
            // Home's planned-workout row on a card: the muscles, names and counts.
            card = ExerciseRowCard()
            card.setLeadingView(PlanThumbnail.make(for: plan, catalogEntry: { [weak self] id, name in
                self?.catalogEntry(id: id, name: name)
            }, size: CGSize(width: 46, height: 56)))
            card.title.text = plan.title
            card.title.numberOfLines = 2
            if let names = plan.exerciseSummary {
                card.subtitle.text = names
                card.caption.text = plan.countsLine
                card.caption.isHidden = false
            } else {
                card.subtitle.text = plan.countsLine
            }
            card.subtitle.numberOfLines = 1
            card.subtitle.lineBreakMode = .byTruncatingTail
            card.accessibilityLabel = [plan.title, card.subtitle.text, card.caption.text].compactMap { $0 }.joined(separator: ", ")
            card.accessibilityCustomActions = [PlanDeletion.accessibilityAction(title: plan.title) { [weak self] in
                self?.confirmDeletion(plan)
            }]
        } else {
            card = RecentSessionRowView(session: workouts[indexPath.row].recentSession)
        }
        card.addAction(UIAction { [weak self, weak tableView, weak cell] _ in
            guard let self, let tableView, let cell, let indexPath = tableView.indexPath(for: cell) else { return }
            self.tableView(tableView, didSelectRowAt: indexPath)
        }, for: .touchUpInside)
        cell.show(card)
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if picker.selectedSegmentIndex == 1, plans.indices.contains(indexPath.row) {
            let detail = PlannedWorkoutDetailViewController(store: store, id: plans[indexPath.row].id) { [weak self] in self?.reset() }
            navigationController?.pushViewController(detail, animated: true)
        } else if picker.selectedSegmentIndex == 0, workouts.indices.contains(indexPath.row) {
            navigationController?.pushViewController(PastWorkoutViewController(store: store, id: workouts[indexPath.row].id), animated: true)
        } else { load() }
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let plan = plan(at: indexPath) else { return nil }
        let action = UIContextualAction(style: .destructive, title: AppLanguage.text("Delete plan")) { [weak self] _, _, completion in
            completion(true)
            self?.confirmDeletion(plan)
        }
        action.image = UIImage(systemName: "trash")
        let configuration = UISwipeActionsConfiguration(actions: [action])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard let plan = plan(at: indexPath) else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(children: [PlanDeletion.action { self?.confirmDeletion(plan) }])
        })
    }
}

/// A table row holding one Home-style row card.
private final class LibraryCardCell: UITableViewCell {
    static let reuseID = "card"
    private var card: UIView?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
    }
    required init?(coder: NSCoder) { nil }

    func show(_ card: UIView) {
        self.card?.removeFromSuperview()
        self.card = card
        // Home's 6pt gap between cards and 20pt side margins.
        contentView.pin(card, insets: NSDirectionalEdgeInsets(top: 3, leading: 20, bottom: 3, trailing: 20))
    }
}

extension UIViewController {
    func showFeatureError(_ error: Error) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: AppLanguage.text("Couldn’t finish"), message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
