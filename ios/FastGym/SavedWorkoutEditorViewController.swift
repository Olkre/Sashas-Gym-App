import UIKit

final class SavedWorkoutEditorViewController: UITableViewController {
    private let store: GymStore
    private let original: WorkoutPlan?
    private let onSave: (String) -> Void
    private var workoutTitle: String
    private var comments: String
    private var exercises: [WorkoutPlan.Exercise]
    private var saving = false
    private let coachButton = UIButton(type: .system)
    private let coachStatus = UILabel()
    private var coachTask: Task<Void, Never>?
    private var coachHistory: [CoachChatMessage] = []
    /// What Coach last wrote, so a revision replaces Coach's title but never one the person typed.
    private var coachTitle: String?
    private var coachComments: String?

    init(store: GymStore, plan: WorkoutPlan?, onSave: @escaping (String) -> Void) {
        self.store = store
        original = plan
        self.onSave = onSave
        workoutTitle = plan?.title ?? ""
        comments = plan?.comments ?? ""
        exercises = plan?.exercises ?? []
        if let plan, let matches = plan.tracks {
            for index in exercises.indices {
                if let match = matches[index] {
                    exercises[index].exerciseId = match.id
                    exercises[index].exerciseName = match.name
                }
            }
        }
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { nil }
    isolated deinit { coachTask?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: SavedWorkoutEditorViewController, _) in
            controller.tableView.reloadData()
        }
        title = AppLanguage.text(original == nil ? "New saved workout" : "Edit saved workout")
        tableView.backgroundColor = Theme.pageBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .save, primaryAction: UIAction { [weak self] _ in self?.save() })
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        if AISettings.enabled { setUpCoach() }
        updateSaveButton()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let header = tableView.tableHeaderView else { return }
        let height = header.systemLayoutSizeFitting(CGSize(width: tableView.bounds.width, height: 0),
                                                    withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        guard abs(header.frame.height - height) > 0.5 else { return }
        header.frame.size = CGSize(width: tableView.bounds.width, height: height)
        tableView.tableHeaderView = header
    }

    private func updateSaveButton() {
        navigationItem.rightBarButtonItem?.isEnabled = !saving && coachTask == nil && !workoutTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !exercises.isEmpty && exercises.allSatisfy { !$0.sets.isEmpty }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 2 : exercises.count + 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 1 ? AppLanguage.text("Exercises") : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.secondaryTextProperties.numberOfLines = 0
        cell.accessibilityLabel = nil
        if indexPath.section == 0 {
            content.text = AppLanguage.text(indexPath.row == 0 ? "Workout title" : "Workout notes")
            content.secondaryText = indexPath.row == 0 ? workoutTitle : comments
        } else if indexPath.row < exercises.count {
            let exercise = exercises[indexPath.row]
            content.text = exercise.exerciseName
            let summary = SetSummary(exercise.sets.map(\.summarySet), collapse: true)
            content.secondaryAttributedText = summary.attributedText(font: SetSummary.Style.detail.font(for: traitCollection))
            cell.accessibilityLabel = "\(exercise.exerciseName), \(summary.accessibilityLabel)"
        } else {
            content.text = AppLanguage.text("Add exercise")
            content.textProperties.color = .tintColor
        }
        cell.accessoryType = indexPath.section == 1 && indexPath.row < exercises.count ? .disclosureIndicator : .none
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !saving, coachTask == nil else { return }
        if indexPath.section == 0 {
            let editingTitle = indexPath.row == 0
            editPlanText(editingTitle ? "Workout title" : "Workout notes", value: editingTitle ? workoutTitle : comments) { [weak self] value in
                guard let self else { return }
                if editingTitle { workoutTitle = value } else { comments = value }
                tableView.reloadRows(at: [indexPath], with: .none)
                updateSaveButton()
            }
        } else if indexPath.row == exercises.count {
            pickExercise { [weak self] picked in
                guard let self else { return }
                exercises.append(.init(exerciseName: picked.name, sets: [defaultTarget(for: picked.exerciseType)], exerciseId: picked.id, planExerciseId: UUID().uuidString))
                tableView.reloadData()
                updateSaveButton()
            }
        } else {
            editExercise(at: indexPath)
        }
    }

    private func editExercise(at path: IndexPath) {
        let index = path.row
        let exercise = exercises[index]
        let menu = UIAlertController(title: exercise.exerciseName, message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: AppLanguage.text("Edit targets"), style: .default) { [weak self] _ in
            guard let self else { return }
            let type = store.catalog.first { $0.id == exercise.exerciseId }?.exerciseType ?? planType(for: exercise)
            let editor = SavedWorkoutTargetsViewController(exercise: exercise, exerciseType: type) { [weak self] edited in
                self?.exercises[index] = edited
                self?.tableView.reloadData()
                self?.updateSaveButton()
            }
            navigationController?.pushViewController(editor, animated: true)
        })
        menu.addAction(UIAlertAction(title: AppLanguage.text("Swap exercise"), style: .default) { [weak self] _ in
            self?.pickExercise { [weak self] picked in self?.swapExercise(at: index, with: picked) }
        })
        if index > 0 {
            menu.addAction(UIAlertAction(title: AppLanguage.text("Move up"), style: .default) { [weak self] _ in self?.moveExercise(from: index, to: index - 1) })
        }
        if index + 1 < exercises.count {
            menu.addAction(UIAlertAction(title: AppLanguage.text("Move down"), style: .default) { [weak self] _ in self?.moveExercise(from: index, to: index + 1) })
        }
        menu.addAction(UIAlertAction(title: AppLanguage.text("Remove exercise"), style: .destructive) { [weak self] _ in
            self?.exercises.remove(at: index)
            self?.tableView.reloadData()
            self?.updateSaveButton()
        })
        menu.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        menu.popoverPresentationController?.sourceView = tableView
        menu.popoverPresentationController?.sourceRect = tableView.rectForRow(at: path)
        present(menu, animated: true)
    }

    private func moveExercise(from: Int, to: Int) {
        exercises.swapAt(from, to)
        tableView.moveRow(at: IndexPath(row: from, section: 1), to: IndexPath(row: to, section: 1))
    }

    private func pickExercise(_ onPick: @escaping (CatalogExercise) -> Void) {
        guard store.catalogReady else {
            showFeatureError(ConvexError(message: AppLanguage.text("Wait for the exercise library to load, then try again.")))
            return
        }
        let picker = CoachExercisePickerViewController(title: AppLanguage.text("Choose exercise"), catalog: store.catalog.filter { !$0.isArchived }, recent: [:], suggested: [], onPick: onPick)
        present(UINavigationController(rootViewController: picker), animated: true)
    }

    private func swapExercise(at index: Int, with picked: CatalogExercise) {
        let before = exercises[index]
        guard before.exerciseId != picked.id else { return }
        var edited = before
        edited.exerciseId = picked.id
        edited.exerciseName = picked.name
        edited.notes = nil
        let kind = CoachPlanEditing.kind(picked.exerciseType)
        let originalKind = CoachPlanEditing.kind(store.catalog.first { $0.id == before.exerciseId }?.exerciseType ?? planType(for: before))
        edited.sets = before.sets.map { set in
            if kind != originalKind { return defaultTarget(for: picked.exerciseType) }
            var target = set
            target.targetId = UUID().uuidString
            target.weightLb = nil
            target.notes = nil
            return target
        }
        exercises[index] = edited
        tableView.reloadData()
    }

    private func save() {
        guard !saving, coachTask == nil else { return }
        saving = true
        navigationController?.isModalInPresentation = true
        updateSaveButton()
        navigationItem.leftBarButtonItem?.isEnabled = false
        Task {
            defer {
                saving = false
                navigationController?.isModalInPresentation = false
                updateSaveButton()
                navigationItem.leftBarButtonItem?.isEnabled = true
            }
            do {
                let data = try JSONEncoder().encode(exercises)
                var args: [String: Any] = ["title": workoutTitle, "comments": comments, "exercises": try JSONSerialization.jsonObject(with: data)]
                if let original {
                    args["plannedWorkoutId"] = original.id
                    args["expectedVersion"] = original.editVersion ?? 0
                }
                let id: String = try await store.featureMutation("plannedWorkouts:saveFromLibrary", args: args)
                dismiss(animated: true) { [onSave] in onSave(id) }
            } catch { showFeatureError(error) }
        }
    }
}

// MARK: - Coach drafts

private extension SavedWorkoutEditorViewController {
    static let draftFormat = """
        Saved workout format: this is a reusable template for the person's workout library, not today's live workout. Return exactly one :::sgym-ui workout-plan block with a short title, an optional one-sentence comments field, and exercises, each with an exact SGym catalog exerciseName and a sets array containing one object per set (reps with optional weightLb, or durationSeconds for holds, or durationMinutes for cardio). Close the block with :::. Outside the block write at most one short sentence. Avoid Markdown tables.
        """

    func setUpCoach() {
        coachButton.accessibilityIdentifier = "savedWorkout.coach"
        coachButton.addAction(UIAction { [weak self] _ in self?.coachTapped() }, for: .primaryActionTriggered)
        coachStatus.font = .preferredFont(forTextStyle: .footnote)
        coachStatus.adjustsFontForContentSizeCategory = true
        coachStatus.textColor = .secondaryLabel
        coachStatus.numberOfLines = 0
        coachStatus.isHidden = true
        let stack = UIStackView(arrangedSubviews: [coachButton, coachStatus])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = .init(top: 8, leading: 20, bottom: 4, trailing: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let header = UIView(frame: CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 60))
        header.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: header.topAnchor),
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: header.bottomAnchor),
        ])
        tableView.tableHeaderView = header
        showCoachButton()
    }

    func showCoachButton() {
        var config: UIButton.Configuration
        if #available(iOS 26.0, *) { config = .glass() } else { config = .gray(); config.cornerStyle = .capsule }
        config.title = AppLanguage.text(exercises.isEmpty ? "Draft with Coach" : "Revise with Coach")
        config.image = UIImage(systemName: "sparkles")
        config.baseForegroundColor = .label
        config.imagePadding = 8
        config.contentInsets = .init(top: 10, leading: 16, bottom: 10, trailing: 18)
        config.showsActivityIndicator = coachTask != nil
        if coachTask != nil {
            config.title = AppLanguage.text("Stop")
            config.image = nil
        }
        coachButton.configuration = config
    }

    func setCoachStatus(_ text: String?) {
        coachStatus.text = text
        coachStatus.isHidden = text == nil
        viewIfLoaded?.setNeedsLayout()
    }

    func coachTapped() {
        if coachTask != nil {
            coachTask?.cancel()
            return
        }
        guard store.catalogReady else {
            setCoachStatus(AppLanguage.text("Wait for the exercise library to load, then try again."))
            return
        }
        let revising = !exercises.isEmpty
        let alert = UIAlertController(
            title: AppLanguage.text(revising ? "Revise with Coach" : "Draft with Coach"),
            message: AppLanguage.text(revising
                ? "Tell Coach what to change. You can still edit everything before saving."
                : "Describe the workout. Coach fills in the title and exercises, and you can edit everything before saving."),
            preferredStyle: .alert)
        alert.addTextField { [workoutTitle] field in
            field.placeholder = AppLanguage.text(revising ? "Make it shorter, swap squats…" : "Push day, 45 min, dumbbells only")
            field.autocapitalizationType = .sentences
            if !revising { field.text = workoutTitle.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        let ask = UIAlertAction(title: AppLanguage.text("Ask Coach"), style: .default) { [weak self, weak alert] _ in
            let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !text.isEmpty { self?.askCoach(text) }
        }
        alert.addAction(ask)
        alert.preferredAction = ask
        present(alert, animated: true)
    }

    func askCoach(_ request: String) {
        var question = "Plan a workout to save in my library: \(request)"
        if !exercises.isEmpty {
            let draft = exercises.map { "\($0.exerciseName) [\(SetSummary($0.sets.map(\.summarySet), unit: .pounds, locale: Locale(identifier: "en"), ukrainian: false).text)]" }.joined(separator: "; ")
            question = "Revise my saved workout draft \"\(workoutTitle)\": \(request)\nCurrent draft: \(draft)\nReturn the full updated plan."
        }
        let previous = coachHistory
        setCoachStatus(AppLanguage.text("Coach is drafting your workout…"))
        coachTask = Task { [weak self] in
            guard let self else { return }
            var content = ""
            defer {
                coachTask = nil
                showCoachButton()
                updateSaveButton()
            }
            do {
                _ = try await WorkoutCoachSearch.stream(
                    store: store, question: question, history: previous, format: Self.draftFormat,
                    context: "The person is building a saved workout in their library. Nothing is added to a live workout."
                ) { content += $0 }
                try Task.checkCancellation()
                guard let block = WorkoutCoachSearch.workoutPlan(in: content) else {
                    throw ConvexError(message: AppLanguage.text("Coach didn’t return a workout. Try describing it differently."))
                }
                coachHistory = Array((previous + [CoachChatMessage(role: .user, content: question), CoachChatMessage(role: .assistant, content: content)]).suffix(4))
                apply(block)
            } catch is CancellationError {
                setCoachStatus(AppLanguage.text("Coach stopped."))
            } catch let error as URLError where error.code == .cancelled {
                setCoachStatus(AppLanguage.text("Coach stopped."))
            } catch {
                setCoachStatus(error.localizedDescription)
            }
        }
        showCoachButton()
        updateSaveButton()
    }

    func apply(_ block: CoachPlanBlock) {
        var drafted: [WorkoutPlan.Exercise] = []
        var missing: [String] = []
        for entry in block.exercises {
            let sets = entry.sets.compactMap { set -> WorkoutPlan.PlannedSet? in
                let valid = (set.reps.map { (1...999).contains($0) && $0.rounded() == $0 } ?? true)
                    && (set.durationSeconds.map { (1...86_400).contains($0) } ?? true)
                    && (set.durationMinutes.map { (0.001...1_440).contains($0) } ?? true)
                    && (set.weightLb.map { (0...5_000).contains($0) } ?? true)
                    && (set.distanceMiles.map { (0...1_000).contains($0) } ?? true)
                    && (set.reps ?? set.durationSeconds ?? set.durationMinutes ?? set.distanceMiles) != nil
                guard valid else { return nil }
                return .init(reps: set.reps, weightLb: set.weightLb, durationMinutes: set.durationMinutes, distanceMiles: set.distanceMiles,
                             durationSeconds: set.durationSeconds, notes: set.notes, targetId: UUID().uuidString,
                             role: set.reps != nil ? .working : nil)
            }
            guard let match = PlanExerciseMatcher.resolve(entry.exerciseName, catalog: store.catalog), !sets.isEmpty else {
                missing.append(entry.exerciseName)
                continue
            }
            let notes = entry.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
            drafted.append(.init(exerciseName: match.name, notes: notes?.isEmpty == false ? notes : nil, sets: sets,
                                 exerciseId: match.id, planExerciseId: UUID().uuidString))
        }
        guard !drafted.isEmpty else {
            setCoachStatus(AppLanguage.text("None of Coach’s exercises match your library. Try again."))
            return
        }
        let typedTitle = workoutTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if typedTitle.isEmpty || workoutTitle == coachTitle {
            workoutTitle = block.title
            coachTitle = block.title
        }
        if let draftedComments = block.comments?.trimmingCharacters(in: .whitespacesAndNewlines), !draftedComments.isEmpty,
           comments.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || comments == coachComments {
            comments = draftedComments
            coachComments = draftedComments
        }
        exercises = drafted
        tableView.reloadData()
        tableView.layoutIfNeeded()
        let rows = tableView.visibleCells.sorted {
            (tableView.indexPath(for: $0) ?? IndexPath()) < (tableView.indexPath(for: $1) ?? IndexPath())
        }
        BlurReveal.stagger(rows)
        UINotificationFeedbackGenerator().notificationOccurred(missing.isEmpty ? .success : .warning)
        setCoachStatus(missing.isEmpty
            ? AppLanguage.text("Drafted by Coach. Tap anything to change it.")
            : String(format: AppLanguage.text("Not in your library: %@"), missing.joined(separator: ", ")))
        updateSaveButton()
    }
}

private final class SavedWorkoutTargetsViewController: UITableViewController {
    private var exercise: WorkoutPlan.Exercise
    private let type: String
    private let onChange: (WorkoutPlan.Exercise) -> Void

    init(exercise: WorkoutPlan.Exercise, exerciseType: String, onChange: @escaping (WorkoutPlan.Exercise) -> Void) {
        self.exercise = exercise
        type = exerciseType
        self.onChange = onChange
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = exercise.exerciseName
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: SavedWorkoutTargetsViewController, _) in
            controller.tableView.reloadData()
        }
        tableView.backgroundColor = Theme.pageBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : exercise.sets.count + 1
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var content = cell.defaultContentConfiguration()
        cell.accessibilityLabel = nil
        if indexPath.section == 0 {
            content.text = AppLanguage.text("Exercise notes")
            content.secondaryText = exercise.notes
        } else if indexPath.row < exercise.sets.count {
            let set = exercise.sets[indexPath.row]
            let summary = SetSummary([set.summarySet], showsNotes: false)
            content.attributedText = summary.attributedText(font: SetSummary.Style.detail.font(for: traitCollection))
            content.secondaryText = set.notes
            cell.accessibilityLabel = [summary.accessibilityLabel, set.notes].compactMap { $0 }.joined(separator: ", ")
        } else {
            content.text = AppLanguage.text("Add target")
            content.textProperties.color = .tintColor
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            editPlanText("Exercise notes", value: exercise.notes ?? "") { [weak self] value in
                self?.exercise.notes = value
                self?.commitChanges()
            }
        } else {
            editTarget(at: indexPath.row)
        }
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 1, exercise.sets.indices.contains(indexPath.row) else { return nil }
        let index = indexPath.row
        let remove = UIContextualAction(style: .destructive, title: AppLanguage.text("Remove")) { [weak self] _, _, complete in
            self?.exercise.sets.remove(at: index)
            self?.commitChanges()
            complete(true)
        }
        let duplicate = UIContextualAction(style: .normal, title: AppLanguage.text("Duplicate")) { [weak self] _, _, complete in
            guard let self else { complete(false); return }
            var duplicate = exercise.sets[index]
            duplicate.targetId = UUID().uuidString
            exercise.sets.insert(duplicate, at: index + 1)
            commitChanges()
            complete(true)
        }
        var actions = [remove, duplicate]
        if CoachPlanEditing.kind(type) == "strength" {
            let isWarmup = exercise.sets[index].role == .warmup
            actions.append(UIContextualAction(style: .normal, title: AppLanguage.text(isWarmup ? "Working" : "Warm-up")) { [weak self] _, _, complete in
                self?.exercise.sets[index].role = isWarmup ? .working : .warmup
                self?.commitChanges()
                complete(true)
            })
        }
        let configuration = UISwipeActionsConfiguration(actions: actions)
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    private func commitChanges() {
        onChange(exercise)
        tableView.reloadData()
    }

    private func editTarget(at index: Int) {
        let adding = index == exercise.sets.count
        let set = adding ? (exercise.sets.last ?? defaultTarget(for: type)) : exercise.sets[index]
        let type = type
        let kind = CoachPlanEditing.kind(type)
        let unit = WeightUnit.current
        let alert = UIAlertController(title: AppLanguage.text(adding ? "Add target" : "Edit target"), message: nil, preferredStyle: .alert)
        func number(_ label: String, _ value: Double?, whole: Bool = false) {
            alert.addTextField { field in
                field.keyboardType = whole ? .numberPad : .decimalPad
                field.placeholder = AppLanguage.text(label)
                field.accessibilityLabel = AppLanguage.text(label)
                field.text = value.map { String($0).replacingOccurrences(of: "\\.0$", with: "", options: .regularExpression) }
            }
        }
        switch kind {
        case "holds":
            number("Seconds", set.durationSeconds, whole: true)
            number("Load (\(unit.rawValue))", set.weightLb.map { unit.display(pounds: $0) })
        case "cardio":
            number("Minutes", set.durationMinutes)
            if type == "cardio" { number("Distance (mi)", set.distanceMiles) }
        default:
            number("Reps", set.reps, whole: true)
            number("Top of rep range (optional)", set.repsMax, whole: true)
            number("Load (\(unit.rawValue))", set.weightLb.map { unit.display(pounds: $0) })
        }
        alert.addTextField { field in
            field.placeholder = AppLanguage.text("Set notes")
            field.text = set.notes
        }
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        func target(from fields: [UITextField]) -> WorkoutPlan.PlannedSet? {
            let numbers = fields.dropLast().map { ($0.text ?? "").trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".") }
            let values = numbers.map { Double($0) }
            guard zip(numbers, values).allSatisfy({ text, value in
                text.isEmpty || (value.map { $0.isFinite && $0 >= 0 } ?? false)
            }) else { return nil }
            var updated = WorkoutPlan.PlannedSet(notes: fields.last?.text, targetId: set.targetId, role: set.role)
            switch kind {
            case "holds":
                guard let seconds = values[0], seconds > 0, seconds.rounded() == seconds else { return nil }
                updated.durationSeconds = seconds
                updated.weightLb = values[1].map { unit.pounds(fromDisplayed: $0) }
            case "cardio":
                updated.durationMinutes = values[0]
                if type == "cardio" { updated.distanceMiles = values[1] }
                guard (updated.durationMinutes ?? 0) > 0 || (updated.distanceMiles ?? 0) > 0 else { return nil }
            default:
                guard let reps = values[0], reps > 0, reps.rounded() == reps else { return nil }
                if let maximum = values[1], maximum < reps || maximum.rounded() != maximum { return nil }
                updated.reps = reps
                updated.repsMax = values[1]
                updated.weightLb = values[2].map { unit.pounds(fromDisplayed: $0) }
            }
            return updated
        }
        let done = UIAlertAction(title: AppLanguage.text("Done"), style: .default) { [weak self, weak alert] _ in
            guard let self, let fields = alert?.textFields, var updated = target(from: fields) else { return }
            if adding {
                updated.targetId = UUID().uuidString
                exercise.sets.append(updated)
            } else {
                exercise.sets[index] = updated
            }
            commitChanges()
        }
        if let fields = alert.textFields {
            done.isEnabled = target(from: fields) != nil
            for field in fields.dropLast() {
                field.addAction(UIAction { [weak alert, weak done] _ in
                    guard let fields = alert?.textFields else { return }
                    done?.isEnabled = target(from: fields) != nil
                }, for: .editingChanged)
            }
        }
        alert.addAction(done)
        present(alert, animated: true)
    }
}

private func planType(for exercise: WorkoutPlan.Exercise) -> String {
    if exercise.sets.contains(where: { $0.durationSeconds != nil }) { return "holds" }
    if exercise.sets.contains(where: { $0.durationMinutes != nil || $0.distanceMiles != nil }) { return "cardio" }
    return "strength"
}

private func defaultTarget(for type: String) -> WorkoutPlan.PlannedSet {
    switch type {
    case "holds": .init(durationSeconds: 30, targetId: UUID().uuidString)
    case "cardio", "activity": .init(durationMinutes: 10, targetId: UUID().uuidString)
    default: .init(reps: 8, targetId: UUID().uuidString, role: .working)
    }
}

private extension UIViewController {
    func editPlanText(_ label: String, value: String, onChange: @escaping (String) -> Void) {
        let alert = UIAlertController(title: AppLanguage.text(label), message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = value }
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: AppLanguage.text("Done"), style: .default) { [weak alert] _ in
            onChange(alert?.textFields?.first?.text ?? "")
        })
        present(alert, animated: true)
    }
}
