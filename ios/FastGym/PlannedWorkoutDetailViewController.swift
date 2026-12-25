import UIKit

/// A saved workout plan, laid out like a workout: a control strip
/// (Start · exercises and sets · Edit), the plan's reasoning, its exercises as
/// the live workout's row cards with their icons and planned sets, and the
/// muscles it targets on the body map. The ⋯ menu edits or deletes the plan.
final class PlannedWorkoutDetailViewController: UIViewController {
    private let store: GymStore
    private let id: String
    private let onPlanChange: (() -> Void)?
    private var plan: WorkoutPlan?
    private var busy = false
    private var hasRevealed = false

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let status = UILabel()
    private let retry = UIButton(configuration: .tinted())

    private let startTile = ControlTile()
    private let countTile = ControlTile()
    private let editTile = ControlTile()
    private let strip = UIStackView()
    private let reasoning = UILabel()
    private let unmatched = UILabel()
    private let exerciseList = UIStackView()

    private let mapCard = UIView()
    private let canvas = BodyMapCanvasView()
    private lazy var mapZoom = ZoomableBodyMapView(canvas: canvas)
    private let mapTitle = UILabel()
    private let muscleChips = UIStackView()
    private let footnote = UILabel()

    private static let startTint = UIColor.systemGreen
    private static let editTint = UIColor.systemOrange

    init(store: GymStore, id: String, onPlanChange: (() -> Void)? = nil) {
        self.store = store
        self.id = id
        self.onPlanChange = onPlanChange
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = AppLanguage.text("Workout plan")
        view.backgroundColor = Theme.pageBackground

        scroll.alwaysBounceVertical = true
        if #available(iOS 26.0, *) {
            scroll.topEdgeEffect.style = .soft
            scroll.bottomEdgeEffect.style = .soft
        }
        view.pin(scroll)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])

        configureStrip()

        // The plan's reasoning reads as plain text under the strip, not in a card.
        let reasoningText = UIStackView(arrangedSubviews: [reasoning, unmatched])
        reasoningText.axis = .vertical
        reasoningText.spacing = 6
        for label in [reasoning, unmatched] {
            label.font = .preferredFont(forTextStyle: label === reasoning ? .subheadline : .footnote)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .secondaryLabel
            label.numberOfLines = 0
        }
        let reasoningInset = UIView()
        reasoningInset.pin(reasoningText, insets: NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
        stack.addArrangedSubview(reasoningInset)
        stack.setCustomSpacing(16, after: reasoningInset)

        exerciseList.axis = .vertical
        exerciseList.spacing = 6
        stack.addArrangedSubview(exerciseList)
        stack.setCustomSpacing(16, after: exerciseList)

        configureMapCard()

        footnote.font = .preferredFont(forTextStyle: .footnote)
        footnote.adjustsFontForContentSizeCategory = true
        footnote.textColor = .tertiaryLabel
        footnote.numberOfLines = 0
        let footnoteInset = UIView()
        footnoteInset.pin(footnote, insets: NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
        stack.addArrangedSubview(footnoteInset)

        status.font = .preferredFont(forTextStyle: .subheadline)
        status.adjustsFontForContentSizeCategory = true
        status.textColor = .secondaryLabel
        status.textAlignment = .center
        status.numberOfLines = 0
        stack.addArrangedSubview(status)
        retry.configuration?.title = AppLanguage.text("Retry")
        retry.addAction(UIAction { [weak self] _ in self?.load() }, for: .touchUpInside)
        retry.isHidden = true
        stack.addArrangedSubview(retry)

        render()
        load()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        renderStrip()
    }

    private func load() {
        if plan == nil { showStatus(AppLanguage.text("Loading…")) }
        Task {
            do {
                let loaded: WorkoutPlan? = try await store.featureQuery("plannedWorkouts:getForLink", args: ["plannedWorkoutId": id])
                plan = loaded
                if loaded == nil {
                    showStatus(AppLanguage.text("This workout is unavailable for your account."), canRetry: true)
                } else {
                    showStatus(nil)
                }
            } catch {
                if plan == nil { showStatus(error.localizedDescription, canRetry: true) } else { showFeatureError(error) }
            }
            render()
            revealOnce()
        }
    }

    private func showStatus(_ message: String?, canRetry: Bool = false) {
        status.text = message
        status.isHidden = message == nil
        retry.isHidden = !canRetry
    }

    // MARK: Plan actions

    private func renderMenu() {
        guard let plan else {
            navigationItem.rightBarButtonItem = nil
            return
        }
        var actions: [UIAction] = []
        if plan.editVersion != nil {
            actions.append(UIAction(title: AppLanguage.text("Edit"), image: UIImage(systemName: "pencil")) { [weak self] _ in
                self?.editPlan()
            })
        }
        actions.append(PlanDeletion.action { [weak self] in
            guard let self, !busy else { return }
            PlanDeletion.confirm(id: id, title: plan.title, store: store, from: self, onBusy: { [weak self] busy in
                self?.busy = busy
                self?.renderStrip()
            }, popOnSuccess: true)
        })
        let item = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: UIMenu(children: actions))
        item.accessibilityLabel = AppLanguage.text("Plan actions")
        navigationItem.rightBarButtonItem = item
    }

    private func editPlan() {
        guard let plan, !busy else { return }
        let editor = SavedWorkoutEditorViewController(store: store, plan: plan) { [weak self] _ in
            self?.load()
            self?.onPlanChange?()
        }
        present(UINavigationController(rootViewController: editor), animated: true)
    }

    // MARK: Control strip

    private func configureStrip() {
        strip.addArrangedSubview(startTile)
        strip.addArrangedSubview(countTile)
        strip.addArrangedSubview(editTile)
        strip.axis = .horizontal
        strip.spacing = 4
        let equalSides = startTile.widthAnchor.constraint(equalTo: editTile.widthAnchor)
        equalSides.priority = .defaultHigh
        NSLayoutConstraint.activate([countTile.widthAnchor.constraint(equalToConstant: 146), equalSides])
        countTile.secondary.font = ControlTile.titleFont
        countTile.primary.font = ControlTile.valueFont
        countTile.isUserInteractionEnabled = false
        countTile.accessibilityTraits = .staticText
        startTile.addAction(UIAction { [weak self] _ in self?.confirmImport() }, for: .touchUpInside)
        editTile.addAction(UIAction { [weak self] _ in self?.editPlan() }, for: .touchUpInside)
        stack.addArrangedSubview(strip)
        stack.setCustomSpacing(14, after: strip)
    }

    private var canImport: Bool {
        guard let plan else { return false }
        return !plan.exercises.isEmpty && plan.unresolvedCount < plan.exercises.count
    }

    private func renderStrip() {
        let adding = store.session != nil
        let caption = busy ? "Adding…" : plan != nil && !canImport ? "No matches" : adding ? "Add to workout" : "Start"
        startTile.showIcon(adding ? "plus.circle.fill" : "play.circle.fill", color: Self.startTint, caption: AppLanguage.text(caption))
        startTile.isEnabled = canImport && !busy
        startTile.alpha = canImport ? 1 : 0.5
        startTile.accessibilityLabel = AppLanguage.text(adding ? "Add to current workout" : "Start with this plan")

        let sets = plan?.exercises.reduce(0) { $0 + $1.sets.count } ?? 0
        let exercises = plan?.exercises.count ?? 0
        countTile.primary.text = plan == nil ? "--" : "\(sets) \(AppLanguage.countUnit(sets, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів")))"
        countTile.secondary.text = plan == nil ? " " : "\(exercises) \(AppLanguage.countUnit(exercises, english: ("exercise", "exercises"), ukrainian: ("вправа", "вправи", "вправ")))"
        countTile.secondary.textColor = .secondaryLabel
        countTile.accessibilityLabel = [countTile.secondary.text, countTile.primary.text].compactMap { $0 }.joined(separator: ", ")

        editTile.showIcon("pencil.circle.fill", color: Self.editTint, caption: AppLanguage.text("Edit"))
        editTile.isHidden = plan != nil && plan?.editVersion == nil
        editTile.isEnabled = plan?.editVersion != nil && !busy
        editTile.alpha = plan == nil ? 0.5 : 1
        editTile.accessibilityLabel = AppLanguage.text("Edit plan")
        navigationItem.rightBarButtonItem?.isEnabled = !busy
    }

    private func confirmImport() {
        guard let plan, !busy, canImport else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if plan.unresolvedCount == 0 {
            importPlan(plan)
            return
        }
        let alert = UIAlertController(title: AppLanguage.text("Unresolved exercises"), message: AppLanguage.text("Continue with the matched exercises only?"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: AppLanguage.text("Continue"), style: .default) { [weak self] _ in self?.importPlan(plan) })
        present(alert, animated: true)
    }

    private func importPlan(_ plan: WorkoutPlan) {
        guard !busy else { return }
        busy = true
        renderStrip()
        Task {
            defer { busy = false; renderStrip() }
            do {
                let missing = try await store.useSavedPlan(plan.usingMatchedExercises())
                if missing.isEmpty {
                    navigationController?.popToRootViewController(animated: true)
                } else {
                    let alert = UIAlertController(title: AppLanguage.text("Plan added"), message: AppLanguage.text("These exercises couldn’t be matched and were skipped: ") + missing.joined(separator: ", "), preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: AppLanguage.text("Open workout"), style: .default) { [weak self] _ in self?.navigationController?.popToRootViewController(animated: true) })
                    present(alert, animated: true)
                }
            } catch {
                showFeatureError(error)
            }
        }
    }

    // MARK: Exercises

    /// The catalog entry a plan exercise resolves to: its match, picked id, or name.
    private func catalogEntry(at index: Int) -> CatalogExercise? {
        guard let plan, plan.exercises.indices.contains(index) else { return nil }
        let exercise = plan.exercises[index]
        let match = plan.tracks.flatMap { $0.indices.contains(index) ? $0[index] : nil }
        if let id = match?.id ?? exercise.exerciseId, let entry = store.catalog.first(where: { $0.id == id }) { return entry }
        return PlanExerciseMatcher.resolve(match?.name ?? exercise.exerciseName, catalog: store.catalog)
    }

    private func renderExercises() {
        exerciseList.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let plan else { return }
        for (index, exercise) in plan.exercises.enumerated() {
            let entry = catalogEntry(at: index)
            let match = plan.tracks.flatMap { $0.indices.contains(index) ? $0[index] : nil }
            let unresolved = plan.tracks != nil && match == nil
            let name = entry?.displayName ?? AppLanguage.displayName(match?.name ?? exercise.exerciseName, category: "exercise")
            let type = entry?.exerciseType ?? match?.exerciseType ?? "strength"

            let card = ExerciseRowCard()
            card.title.text = name
            card.subtitle.attributedText = subtitle(for: exercise, unresolved: unresolved)
            let planned = SetSummary(exercise.sets.map(\.summarySet), collapse: true)
            card.accessibilityLabel = [name, planned.entries.isEmpty ? nil : AppLanguage.text("Plan targets") + ": " + planned.accessibilityLabel]
                .compactMap { $0 }.joined(separator: ", ")
            let iconTitle = entry?.name ?? exercise.exerciseName
            card.setIcon(entry?.icon, title: iconTitle, exerciseType: type, tint: ExerciseIcon.color(for: iconTitle))
            if let entry {
                card.accessibilityTraits = .button
                card.accessibilityHint = AppLanguage.text("Opens this exercise’s history, muscles, and leaderboard.")
                card.addAction(UIAction { [weak self] _ in
                    guard let self else { return }
                    navigationController?.pushViewController(ExerciseLogViewController(store: store, browsing: entry), animated: true)
                }, for: .touchUpInside)
            } else {
                card.showsArrow = false
                card.alpha = 0.6
            }
            exerciseList.addArrangedSubview(card)
        }
    }

    /// The live workout's planned-set summary (a sparkle, then each target in
    /// the accent color), with the exercise's note on the line below.
    private func subtitle(for exercise: WorkoutPlan.Exercise, unresolved: Bool) -> NSAttributedString {
        let font = ExerciseRowCard.subtitleFont(for: traitCollection)
        let note: [NSAttributedString.Key: Any] = [.font: UIFont.preferredFont(forTextStyle: .footnote), .foregroundColor: UIColor.secondaryLabel]
        let text = NSMutableAttributedString()
        if unresolved {
            text.append(NSAttributedString(string: AppLanguage.text("Unresolved in exercise library") + "\n", attributes: [.font: font, .foregroundColor: UIColor.systemOrange]))
        }
        let planned = SetSummary(exercise.sets.map(\.summarySet), collapse: true)
        if planned.entries.isEmpty {
            text.append(NSAttributedString(string: AppLanguage.text("No sets planned"), attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel]))
        } else {
            text.append(SessionExerciseCell.summary(SetSummary([]), planned: planned, font: font))
        }
        if let notes = exercise.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            text.append(NSAttributedString(string: "\n" + notes, attributes: note))
        }
        return text
    }

    // MARK: Body map

    private func showMuscle(_ region: Int) {
        MuscleActivityViewController.present(
            region: region, scope: .recent, store: store, canvas: canvas, from: self)
    }

    private func configureMapCard() {
        mapCard.backgroundColor = Theme.surface
        mapCard.layer.cornerRadius = 24
        mapCard.layer.cornerCurve = .continuous
        mapCard.clipsToBounds = true

        canvas.fill = 0.94
        canvas.contentInsets = UIEdgeInsets(top: 40, left: 0, bottom: 52, right: 0)
        canvas.isAccessibilityElement = true
        canvas.accessibilityTraits = .image
        canvas.accessibilityLabel = AppLanguage.text("Planned direct sets by muscle")
        mapZoom.translatesAutoresizingMaskIntoConstraints = false
        mapZoom.onRegionTap = { [weak self] id in self?.showMuscle(id) }
        canvas.setRegionActions { [weak self] id in self?.showMuscle(id) }
        mapCard.addSubview(mapZoom)

        mapTitle.text = AppLanguage.text("Muscles")
        mapTitle.font = .preferredFont(forTextStyle: .headline)
        mapTitle.accessibilityTraits.insert(.header)
        mapTitle.translatesAutoresizingMaskIntoConstraints = false
        mapCard.addSubview(mapTitle)

        // Each muscle's direct sets, as small glass capsules under the figures.
        muscleChips.axis = .horizontal
        muscleChips.spacing = 6
        let chipScroll = UIScrollView()
        chipScroll.showsHorizontalScrollIndicator = false
        chipScroll.clipsToBounds = false
        chipScroll.translatesAutoresizingMaskIntoConstraints = false
        muscleChips.translatesAutoresizingMaskIntoConstraints = false
        chipScroll.addSubview(muscleChips)
        mapCard.addSubview(chipScroll)

        NSLayoutConstraint.activate([
            mapCard.heightAnchor.constraint(equalToConstant: 300),
            mapZoom.topAnchor.constraint(equalTo: mapCard.topAnchor),
            mapZoom.bottomAnchor.constraint(equalTo: mapCard.bottomAnchor),
            mapZoom.leadingAnchor.constraint(equalTo: mapCard.leadingAnchor),
            mapZoom.trailingAnchor.constraint(equalTo: mapCard.trailingAnchor),
            mapTitle.topAnchor.constraint(equalTo: mapCard.topAnchor, constant: 16),
            mapTitle.leadingAnchor.constraint(equalTo: mapCard.leadingAnchor, constant: 20),
            chipScroll.leadingAnchor.constraint(equalTo: mapCard.leadingAnchor),
            chipScroll.trailingAnchor.constraint(equalTo: mapCard.trailingAnchor),
            chipScroll.bottomAnchor.constraint(equalTo: mapCard.bottomAnchor, constant: -12),
            chipScroll.heightAnchor.constraint(equalToConstant: 32),
            muscleChips.topAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.topAnchor),
            muscleChips.bottomAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.bottomAnchor),
            muscleChips.leadingAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.leadingAnchor, constant: 14),
            muscleChips.trailingAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.trailingAnchor, constant: -14),
            muscleChips.heightAnchor.constraint(equalTo: chipScroll.frameLayoutGuide.heightAnchor),
        ])
        stack.addArrangedSubview(mapCard)
        stack.setCustomSpacing(8, after: mapCard)
    }

    /// Each matched exercise's muscles, weighted by activation and planned sets.
    private func plannedUsage() -> [MuscleUsage] {
        guard let plan else { return [] }
        var usage: [String: MuscleUsage] = [:]
        for (index, exercise) in plan.exercises.enumerated() {
            let sets = Double(exercise.sets.filter { $0.role != .warmup }.count)
            guard sets > 0, let entry = catalogEntry(at: index) else { continue }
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
        return Array(usage.values)
    }

    private func renderMap() {
        let regions = WeeklyProgress.regions(from: plannedUsage())
        mapCard.isHidden = plan == nil || regions.isEmpty
        canvas.setUsage(regions: regions, targets: nil, animated: true)
        canvas.setNeedsDisplay()

        muscleChips.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for muscle in plan?.coverage ?? [] where muscle.directSets > 0 {
            muscleChips.addArrangedSubview(Self.chip(name: muscle.name, sets: muscle.directSets))
        }
        if let threshold = plan?.directSetThresholdPercent, !(plan?.coverage ?? []).isEmpty {
            footnote.text = String(format: AppLanguage.text("Strength targets count toward each muscle with at least %d%% activation. Warm-ups are excluded."), threshold)
        } else {
            footnote.text = nil
        }
        footnote.superview?.isHidden = footnote.text == nil || mapCard.isHidden
    }

    /// "Abs 8" on Liquid Glass: the muscle, then its direct sets in bold.
    private static func chip(name: String, sets: Int) -> UIView {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = .glass() } else { configuration = .gray() }
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        let font = UIFont.preferredFont(forTextStyle: .caption1)
        let muscle = AppLanguage.displayName(name, category: "muscle")
        let count = sets.formatted(.number.locale(AppLanguage.locale))
        let title = NSMutableAttributedString(string: muscle + "  ", attributes: [.font: font.withWeight(.medium), .foregroundColor: UIColor.secondaryLabel])
        title.append(NSAttributedString(string: count, attributes: [.font: font.withWeight(.bold), .foregroundColor: UIColor.label]))
        configuration.attributedTitle = AttributedString(title)
        let chip = UIButton(configuration: configuration)
        chip.isUserInteractionEnabled = false
        chip.isAccessibilityElement = true
        chip.accessibilityLabel = muscle
        chip.accessibilityValue = count
        return chip
    }

    // MARK: Render

    private func render() {
        if let plan { title = plan.title }
        let notes = plan?.comments?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        reasoning.text = notes
        reasoning.isHidden = notes.isEmpty
        let unresolved = plan?.unresolvedCount ?? 0
        unmatched.text = unresolved > 0 ? String(format: AppLanguage.text("Unmatched exercises: %d"), unresolved) : nil
        unmatched.isHidden = unresolved == 0
        reasoning.superview?.superview?.isHidden = reasoning.isHidden && unmatched.isHidden
        strip.isHidden = plan == nil && !retry.isHidden
        exerciseList.isHidden = plan == nil
        renderMenu()
        renderStrip()
        renderExercises()
        renderMap()
    }

    /// The screen builds up piece by piece the first time the plan arrives.
    /// The strip is already on screen while loading, so it isn't revealed again.
    private func revealOnce() {
        guard plan != nil, !hasRevealed else { return }
        hasRevealed = true
        view.layoutIfNeeded()
        let pieces = [reasoning.superview?.superview].compactMap { $0 }.filter { !$0.isHidden }
            + exerciseList.arrangedSubviews
            + [mapCard, footnote.superview].compactMap { $0 }.filter { !$0.isHidden }
        BlurReveal.stagger(pieces)
    }
}
