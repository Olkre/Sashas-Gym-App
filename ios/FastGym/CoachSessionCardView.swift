import UIKit

/// The coach's session card, used for both a finished workout and a plan. A
/// recap lists the exercises and opens the workout. A plan is editable: each
/// row can be swapped for a similar exercise, re-set or removed, and the card
/// adds the rest to the workout. Plan edits are saved with the chat and, for
/// saved plans, with the plan itself.
final class CoachSessionCardView: UIView {
    /// The plan this card edits. A recap uses an empty placeholder that is never read.
    private let block: CoachPlanBlock
    /// Set for a finished workout; nil for a plan.
    private let session: CoachSessionBlock?
    private let actions: CoachCardActions
    private(set) var state: CoachPlanState
    private let summary = CoachStyle.label(font: .systemFont(ofSize: 14, weight: .medium), color: .secondaryLabel)
    private let rows = CoachStyle.stack([], spacing: 6)
    private var mainButton: CoachCapsuleButton!
    private let restore = UIButton(type: .system)
    private let status = CoachStyle.label(font: .preferredFont(forTextStyle: .caption1), color: .systemRed, lines: 0)
    /// Rows the last import could not match to the library.
    private var failed: Set<Int> = []
    private var busy = false

    private var isPlan: Bool { session == nil }

    /// A finished workout: lists its exercises and opens it.
    init(session: CoachSessionBlock, actions: CoachCardActions) {
        self.session = session
        self.actions = actions
        block = CoachPlanBlock(id: nil, title: session.title, plannedBy: session.plannedBy, comments: nil, exercises: [])
        state = CoachPlanState(block: block)
        super.init(frame: .zero)
        buildLayout()
    }

    /// A coach plan: editable rows that can be added to the workout.
    init(plan block: CoachPlanBlock, actions: CoachCardActions) {
        self.session = nil
        self.actions = actions
        self.block = block
        state = actions.planState(block.stateKey) ?? CoachPlanState(block: block)
        super.init(frame: .zero)
        buildLayout()
    }
    required init?(coder: NSCoder) { nil }

    private func buildLayout() {
        var views: [UIView] = []
        var plannerLabel: UIView?
        if let planner = block.plannedBy?.trimmingCharacters(in: .whitespaces), !planner.isEmpty {
            let label = CoachStyle.label(String(format: AppLanguage.text("Planned by %@"), planner), font: .systemFont(ofSize: 13, weight: .medium), color: .secondaryLabel)
            plannerLabel = label
            views.append(label)
        }
        let title = CoachStyle.label(block.title, font: .systemFont(ofSize: 22, weight: .bold), lines: 0)
        views += [title, summary, rows]
        mainButton = CoachCardViews.capsuleButton("", action: { [weak self] in self?.mainTapped() })
        views.append(mainButton)
        var restoreConfig = UIButton.Configuration.plain()
        restoreConfig.contentInsets = .init(top: 6, leading: 0, bottom: 6, trailing: 0)
        restoreConfig.baseForegroundColor = .secondaryLabel
        restore.configuration = restoreConfig
        restore.contentHorizontalAlignment = .leading
        restore.addAction(UIAction { [weak self] _ in self?.restoreRemoved() }, for: .touchUpInside)
        views.append(restore)
        status.isHidden = true
        views.append(status)

        let stack = CoachStyle.stack(views, spacing: 10)
        if let plannerLabel { stack.setCustomSpacing(2, after: plannerLabel) }
        stack.setCustomSpacing(2, after: title)
        stack.setCustomSpacing(12, after: summary)
        stack.setCustomSpacing(12, after: rows)
        stack.setCustomSpacing(2, after: mainButton)
        pin(stack, insets: .init(top: 8, leading: 0, bottom: 8, trailing: 0))
        rebuild(animated: false)
    }

    // MARK: Rows

    private func match(_ item: CoachPlanState.Item) -> CatalogExercise? {
        actions.resolveExercise(item.exercise.exerciseName, item.exerciseId)
    }

    private func rebuild(animated: Bool) {
        let changes = {
            self.rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
            if let session = self.session {
                for (position, exercise) in session.exercises.enumerated() {
                    self.rows.addArrangedSubview(self.makeSessionRow(exercise, first: position == 0, last: position == session.exercises.count - 1))
                }
                self.rows.isHidden = session.exercises.isEmpty
                self.refreshChrome()
                return
            }
            let visible = self.state.items.indices.filter { self.state.items[$0].status != .removed }
            for (position, index) in visible.enumerated() {
                self.rows.addArrangedSubview(self.makeRow(index, first: position == 0, last: position == visible.count - 1))
            }
            self.rows.isHidden = visible.isEmpty
            self.refreshChrome()
        }
        guard animated, window != nil, !UIAccessibility.isReduceMotionEnabled else { changes(); return }
        UIView.transition(with: self, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState]) {
            changes()
            self.window?.layoutIfNeeded()
        }
    }

    private func refreshChrome() {
        guard isPlan else { refreshSessionChrome(); return }
        let kept = state.kept
        let sets = kept.reduce(0) { $0 + $1.exercise.sets.count }
        summary.text = "\(kept.count) \(AppLanguage.countUnit(kept.count, english: ("exercise", "exercises"), ukrainian: ("вправа", "вправи", "вправ"))) · \(sets) \(AppLanguage.countUnit(sets, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів")))"

        let pending = state.pending
        if pending.isEmpty {
            mainButton.setTitle(AppLanguage.text("Open workout"), symbol: "arrow.up.right")
            mainButton.isHidden = !state.hasAdded
        } else {
            let title: String
            if busy { title = AppLanguage.text("Adding…") }
            else if !actions.hasActiveWorkout() { title = AppLanguage.text("Start workout with this plan") }
            else if state.hasAdded { title = String(format: AppLanguage.text("Add %d more to workout"), pending.count) }
            else { title = AppLanguage.text("Add to current workout") }
            mainButton.setTitle(title)
            mainButton.isHidden = false
        }
        mainButton.isEnabled = !busy

        let removed = state.removed.count
        restore.isHidden = removed == 0
        var text = AttributedString("\(removed) \(AppLanguage.text("removed")) · ")
        text.font = .preferredFont(forTextStyle: .footnote)
        var action = AttributedString(AppLanguage.text("Restore"))
        action.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
        action.foregroundColor = Theme.exerciseAccent
        restore.configuration?.attributedTitle = text + action
        restore.isEnabled = !busy
    }

    private func refreshSessionChrome() {
        guard let session else { return }
        let showsDuration = !["", "—", "-", "0m"].contains((session.duration ?? "").trimmingCharacters(in: .whitespaces))
        let dateLine = [session.date, showsDuration ? session.duration : nil]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        summary.text = dateLine
        summary.isHidden = dateLine.isEmpty
        mainButton.setTitle(AppLanguage.text("Open workout"), symbol: "arrow.up.right")
        mainButton.isHidden = session.sessionId == nil
        mainButton.isEnabled = true
        restore.isHidden = true
        status.isHidden = true
    }

    /// A finished workout's exercise. Tapping it opens the workout.
    private func makeSessionRow(_ exercise: CoachSessionBlock.Exercise, first: Bool, last: Bool) -> UIView {
        let background = CoachGroupedRowBackground()
        background.isFirst = first
        background.isLast = last
        let name = CoachStyle.label(exercise.name, font: .systemFont(ofSize: 16, weight: .semibold), lines: 2)
        let details = SetSummaryLabel(style: .compact) {
            CoachSetFormat.summary(exercise.details ?? "")
        }
        let text = CoachStyle.stack([name, details], spacing: 1)
        let content = CoachStyle.stack([CoachCardViews.icon(title: exercise.name, type: exercise.exerciseType, icon: exercise.icon), text], axis: .horizontal, spacing: 12, alignment: .center)
        content.isUserInteractionEnabled = false
        background.pin(content, insets: .init(top: 12, leading: 12, bottom: 12, trailing: 14))
        let control = UIButton(type: .custom)
        control.addAction(UIAction { [weak self] _ in self?.openSession() }, for: .touchUpInside)
        control.isEnabled = session?.sessionId != nil
        control.accessibilityLabel = [exercise.name, details.accessibilityLabel].compactMap { $0 }.joined(separator: ", ")
        background.pin(control)
        return background
    }

    private func openSession() {
        guard let id = session?.sessionId else { return }
        actions.openSession(id)
    }

    private func makeRow(_ index: Int, first: Bool, last: Bool) -> UIView {
        let item = state.items[index]
        let exercise = item.exercise
        let entry = match(item)
        let added = item.status == .added
        let background = CoachGroupedRowBackground()
        background.isFirst = first
        background.isLast = last

        let name = CoachStyle.label(entry?.displayName ?? exercise.exerciseName, font: .systemFont(ofSize: 16, weight: .semibold), lines: 2)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let sets = SetSummaryLabel(style: .compact) {
            SetSummary(exercise.sets.map(\.summarySet), collapse: true)
        }
        // Just the exercise and its sets; coaching notes stay in Coach's message.
        var text: [UIView] = [name, sets]
        let unmatched = !added && entry == nil && (failed.contains(index) || actions.hasCatalog())
        if unmatched {
            text.append(CoachStyle.label(AppLanguage.text("Not in your library"), font: .preferredFont(forTextStyle: .caption1).withWeight(.medium), color: .systemOrange, lines: 0))
        }
        let textStack = CoachStyle.stack(text, spacing: 2)
        var views: [UIView] = [CoachCardViews.icon(title: exercise.exerciseName, type: entry?.exerciseType, icon: entry?.icon), textStack]
        if added {
            let done = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
            done.tintColor = Theme.exerciseAccent
            done.setContentHuggingPriority(.required, for: .horizontal)
            done.isAccessibilityElement = true
            done.accessibilityLabel = AppLanguage.text("Added to workout")
            views.append(done)
        }
        let content = CoachStyle.stack(views, axis: .horizontal, spacing: 12, alignment: .center)
        content.isUserInteractionEnabled = false
        background.pin(content, insets: .init(top: 12, leading: 12, bottom: 12, trailing: 14))
        if !added {
            // The whole row is the control: tap it to swap, re-set, add or remove.
            let control = UIButton(type: .custom)
            control.showsMenuAsPrimaryAction = true
            // Built when opened: alternatives are only ranked if the menu is used.
            control.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in completion(self?.menu(for: index) ?? []) }])
            control.isEnabled = !busy
            control.accessibilityLabel = [name.text, sets.accessibilityLabel].compactMap { $0 }.joined(separator: ", ")
            control.accessibilityHint = AppLanguage.text("Shows options to replace or change this exercise")
            background.pin(control)
        }
        return background
    }

    // MARK: Editing

    private var usedIds: Set<String> {
        Set(state.kept.compactMap { match($0)?.id })
    }

    private func menu(for index: Int) -> [UIMenuElement] {
        guard state.items.indices.contains(index) else { return [] }
        let item = state.items[index]
        let entry = match(item)
        let options = entry.map { actions.alternatives($0, item.exercise.sets, usedIds) } ?? []
        var replace: [UIMenuElement] = options.map { option in
            UIAction(title: option.displayName, subtitle: option.subtitle) { [weak self] _ in self?.replace(index, with: option) }
        }
        replace.append(UIAction(title: AppLanguage.text("From library…"), image: UIImage(systemName: "magnifyingglass")) { [weak self] _ in
            guard let self else { return }
            self.actions.pickExercise(String(format: AppLanguage.text("Replace %@"), item.exercise.exerciseName), options) { [weak self] picked in self?.replace(index, with: picked) }
        })
        replace.append(UIAction(title: AppLanguage.text("Ask Coach…"), image: UIImage(systemName: "sparkles")) { [weak self] _ in
            guard let self else { return }
            self.actions.draftMessage("Replace \(item.exercise.exerciseName) in my \"\(self.block.title)\" plan with ")
        })
        var elements: [UIMenuElement] = [UIMenu(title: AppLanguage.text("Replace with"), options: .displayInline, children: replace)]
        if let original = item.original {
            elements.append(UIAction(title: String(format: AppLanguage.text("Back to %@"), original.exerciseName), image: UIImage(systemName: "arrow.uturn.backward")) { [weak self] _ in self?.undoSwap(index) })
        }
        elements.append(UIMenu(options: .displayInline, children: [
            UIAction(title: AppLanguage.text(actions.hasActiveWorkout() ? "Add to workout" : "Start workout with this"), image: UIImage(systemName: "plus.circle")) { [weak self] _ in self?.run([index]) },
            UIAction(title: AppLanguage.text("Add a set"), image: UIImage(systemName: "plus")) { [weak self] _ in self?.changeSets(index, by: 1) },
            UIAction(title: AppLanguage.text("Remove last set"), image: UIImage(systemName: "minus"), attributes: item.exercise.sets.count > 1 ? [] : .disabled) { [weak self] _ in self?.changeSets(index, by: -1) },
        ]))
        elements.append(UIAction(title: AppLanguage.text("Remove from plan"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.remove(index) })
        return elements
    }

    private func commit(sync: Bool) {
        actions.savePlanState(block, state, sync)
        rebuild(animated: true)
    }

    func replace(_ index: Int, with exercise: CatalogExercise) {
        guard !busy, state.items.indices.contains(index), state.items[index].status == .pending else { return }
        var item = state.items[index]
        if item.original == nil { item.original = item.exercise }
        item.exercise = CoachPlanBlock.Exercise(exerciseName: exercise.name, notes: nil, sets: CoachPlanEditing.adapted(item.exercise.sets, to: exercise.exerciseType))
        item.exerciseId = exercise.id
        state.items[index] = item
        failed.remove(index)
        UISelectionFeedbackGenerator().selectionChanged()
        commit(sync: true)
        // Loads come from the last time this exercise was logged, when there is one.
        Task { @MainActor [weak self] in
            guard let history = await self?.actions.exerciseHistory(exercise.id), let self,
                  self.state.items.indices.contains(index), self.state.items[index].exerciseId == exercise.id, self.state.items[index].status == .pending else { return }
            let filled = CoachPlanEditing.fillingWeights(self.state.items[index].exercise.sets, from: history)
            guard filled != self.state.items[index].exercise.sets else { return }
            self.state.items[index].exercise.sets = filled
            self.commit(sync: true)
        }
    }

    private func undoSwap(_ index: Int) {
        guard !busy, let original = state.items[index].original else { return }
        state.items[index].exercise = original
        state.items[index].original = nil
        state.items[index].exerciseId = nil
        commit(sync: true)
    }

    private func changeSets(_ index: Int, by delta: Int) {
        guard !busy, let last = state.items[index].exercise.sets.last else { return }
        if delta > 0 { state.items[index].exercise.sets.append(last) }
        else if state.items[index].exercise.sets.count > 1 { state.items[index].exercise.sets.removeLast() }
        else { return }
        state.setsEdited = true
        commit(sync: true)
    }

    private func remove(_ index: Int) {
        guard !busy else { return }
        state.items[index].status = .removed
        failed.remove(index)
        commit(sync: true)
    }

    private func restoreRemoved() {
        guard !busy else { return }
        for index in state.removed { state.items[index].status = .pending }
        commit(sync: true)
    }

    // MARK: Adding to the workout

    private func mainTapped() {
        guard isPlan else { openSession(); return }
        if state.pending.isEmpty { actions.openWorkout() } else { run(state.pending) }
    }

    private func run(_ indices: [Int]) {
        guard !busy, !indices.isEmpty else { return }
        busy = true
        status.isHidden = true
        rebuild(animated: false)
        let plan = state.workoutPlan(id: block.id, title: block.title, comments: block.comments, indices: indices)
        Task { @MainActor in
            defer { busy = false; rebuild(animated: true) }
            do {
                let missing = Set(try await actions.importPlan(plan))
                for index in indices {
                    if missing.contains(state.items[index].exercise.exerciseName) { failed.insert(index) } else {
                        state.items[index].status = .added
                        failed.remove(index)
                    }
                }
                actions.savePlanState(block, state, false)
                UINotificationFeedbackGenerator().notificationOccurred(missing.isEmpty ? .success : .warning)
            } catch {
                status.text = error.localizedDescription
                status.isHidden = false
            }
        }
    }
}

/// Searchable library list for swapping a planned exercise: similar exercises
/// first, then everything, with the usual catalog search.
final class CoachExercisePickerViewController: UITableViewController, UISearchResultsUpdating {
    private let catalog: [CatalogExercise]
    private let recent: [String: Int]
    private let suggested: [CatalogExercise]
    private let onPick: (CatalogExercise) -> Void
    private var results: [CatalogExercise] = []
    private var query = ""

    init(title: String, catalog: [CatalogExercise], recent: [String: Int], suggested: [CatalogExercise], onPick: @escaping (CatalogExercise) -> Void) {
        self.catalog = catalog
        self.recent = recent
        self.suggested = suggested
        self.onPick = onPick
        super.init(style: .insetGrouped)
        self.title = title
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = Theme.pageBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        tableView.keyboardDismissMode = .onDrag
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = AppLanguage.text("Search exercises")
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        reload()
    }

    private var showsSuggested: Bool { query.isEmpty && !suggested.isEmpty }

    private func reload() {
        results = ExerciseSearch.rank(catalog, query: ExerciseQuery(text: query, recent: recent))
        tableView.reloadData()
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text?.trimmingCharacters(in: .whitespaces) ?? ""
        guard text != query else { return }
        query = text
        reload()
    }

    private func exercise(at indexPath: IndexPath) -> CatalogExercise {
        showsSuggested && indexPath.section == 0 ? suggested[indexPath.row] : results[indexPath.row]
    }

    override func numberOfSections(in tableView: UITableView) -> Int { showsSuggested ? 2 : 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        showsSuggested && section == 0 ? suggested.count : results.count
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard showsSuggested else { return nil }
        return AppLanguage.text(section == 0 ? "Similar exercises" : "All exercises")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        let exercise = exercise(at: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = exercise.displayName
        content.secondaryText = exercise.subtitle
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = ExerciseIcon.placeholder(for: ExerciseIcon.source(for: exercise))
        content.imageProperties.maximumSize = CGSize(width: 28, height: 28)
        content.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 28)
        content.imageProperties.tintColor = Theme.exerciseAccent
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let picked = exercise(at: indexPath)
        dismiss(animated: true) { [onPick] in onPick(picked) }
    }
}
