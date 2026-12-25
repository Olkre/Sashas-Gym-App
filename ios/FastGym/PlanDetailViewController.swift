import UIKit

/// A saved workout plan, laid out like a workout: a control strip
/// (Start · exercises and sets · Edit), the plan's reasoning, its exercises as
/// the live workout's row cards with their icons and planned sets, and the
/// muscles it targets on the body map.
final class WorkoutDetailViewController: UIViewController {
    private let store: GymStore
    private let id: String
    private let onPlanChange: (() -> Void)?
    private var plan: WorkoutPlan?
    private var busy = false
    private var hasRevealed = false

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let status = UILabel()

    private let startTile = ControlTile()
    private let countTile = ControlTile()
    private let editTile = ControlTile()
    private let strip = UIStackView()
    private let reasoning = UILabel()
    private let exerciseList = UIStackView()

    private let mapCard = UIView()
    private let canvas = BodyMapCanvasView()
    private lazy var mapZoom = ZoomableBodyMapView(canvas: canvas)
    private let mapTitle = UILabel()
    private let muscleChips = UIStackView()
    private let footnote = UILabel()

    private static let startTint = UIColor.systemGreen
    private static let editTint = UIColor.systemOrange

    /// `isPlan` is kept for existing callers; this screen only shows plans.
    /// Finished workouts open in `PastWorkoutViewController`.
    init(store: GymStore, id: String, isPlan: Bool = true, onPlanChange: (() -> Void)? = nil) {
        self.store = store
        self.id = id
        self.onPlanChange = onPlanChange
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = AppLanguage.text("Workout plan")
        view.backgroundColor = Theme.pageBackground

        scroll.alwaysBounceVertical = true
        if #available(iOS 26.0, *) {
            scroll.topEdgeEffect.style = .soft
            scroll.bottomEdgeEffect.style = .soft
        }
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])

        configureStrip()

        // The plan's reasoning reads as plain text under the strip, not in a card.
        reasoning.font = .preferredFont(forTextStyle: .subheadline)
        reasoning.adjustsFontForContentSizeCategory = true
        reasoning.textColor = .secondaryLabel
        reasoning.numberOfLines = 0
        let reasoningInset = UIView()
        reasoningInset.pin(reasoning, insets: NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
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
        status.textColor = .secondaryLabel
        status.textAlignment = .center
        status.numberOfLines = 0
        stack.addArrangedSubview(status)

        render()
        load()
    }

    private func load() {
        status.text = AppLanguage.text("Loading…")
        status.isHidden = false
        Task {
            do {
                plan = try await store.featureQuery("plannedWorkouts:getForLink", args: ["plannedWorkoutId": id])
                status.text = plan == nil ? AppLanguage.text("This workout is unavailable for your account.") : nil
            } catch {
                status.text = error.localizedDescription
            }
            status.isHidden = plan != nil
            render()
            revealOnce()
        }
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
        NSLayoutConstraint.activate([
            countTile.widthAnchor.constraint(equalToConstant: 146),
            startTile.widthAnchor.constraint(equalTo: editTile.widthAnchor).withPriority(.defaultHigh),
        ])
        countTile.secondary.font = ControlTile.titleFont
        countTile.primary.font = ControlTile.valueFont
        countTile.isUserInteractionEnabled = false
        countTile.accessibilityTraits = .staticText
        startTile.addAction(UIAction { [weak self] _ in self?.startTapped() }, for: .touchUpInside)
        editTile.addAction(UIAction { [weak self] _ in self?.editPlan() }, for: .touchUpInside)
        stack.addArrangedSubview(strip)
        stack.setCustomSpacing(14, after: strip)
    }

    private var hasExercises: Bool {
        guard let plan else { return false }
        return !plan.exercises.isEmpty && plan.unresolvedCount < plan.exercises.count
    }

    private func renderStrip() {
        let adding = store.session != nil
        let caption = busy ? "Adding…" : !hasExercises && plan != nil ? "No matches" : adding ? "Add to workout" : "Start"
        startTile.showIcon(adding ? "plus.circle.fill" : "play.circle.fill", color: Self.startTint, caption: AppLanguage.text(caption))
        startTile.isEnabled = hasExercises && !busy
        startTile.alpha = plan == nil || !hasExercises ? 0.5 : 1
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
    }

    private func startTapped() {
        guard let plan, !busy, hasExercises else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if plan.unresolvedCount > 0 {
            let alert = UIAlertController(title: AppLanguage.text("Unresolved exercises"), message: AppLanguage.text("Continue with the matched exercises only?"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: AppLanguage.text("Continue"), style: .default) { [weak self] _ in self?.addPlan() })
            present(alert, animated: true)
            return
        }
        addPlan()
    }

    private func addPlan() {
        guard let plan else { return }
        busy = true
        renderStrip()
        Task {
            defer { busy = false; renderStrip() }
            do {
                let missing = try await store.useSavedPlan(plan.usingMatchedExercises())
                if missing.isEmpty { navigationController?.popToRootViewController(animated: true) }
                else {
                    let alert = UIAlertController(title: AppLanguage.text("Plan added"), message: AppLanguage.text("These exercises couldn’t be matched and were skipped: ") + missing.joined(separator: ", "), preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: AppLanguage.text("Open workout"), style: .default) { [weak self] _ in self?.navigationController?.popToRootViewController(animated: true) })
                    present(alert, animated: true)
                }
            } catch { showFeatureError(error) }
        }
    }

    // MARK: Exercises

    /// The catalog entry a plan exercise resolves to: its match, picked id, or name.
    private func catalogEntry(at index: Int) -> CatalogExercise? {
        guard let plan else { return nil }
        let exercise = plan.exercises[index]
        if let id = plan.tracks?[safe: index]??.id ?? exercise.exerciseId,
           let entry = store.catalog.first(where: { $0.id == id }) { return entry }
        if plan.tracks != nil { return nil }
        let name = exercise.exerciseName.lowercased()
        return store.catalog.first { $0.name.lowercased() == name }
    }

    private func renderExercises() {
        exerciseList.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let plan else { return }
        for (index, exercise) in plan.exercises.enumerated() {
            let entry = catalogEntry(at: index)
            let match = plan.tracks?[safe: index] ?? nil
            let unresolved = plan.tracks != nil && match == nil
            let name = entry?.displayName ?? match?.name ?? exercise.exerciseName
            let type = entry?.exerciseType ?? match?.exerciseType ?? "strength"

            let card = ExerciseRowCard()
            card.title.text = name
            card.subtitle.attributedText = Self.subtitle(for: exercise, type: type, unresolved: unresolved)
            card.accessibilityLabel = "\(name), \(card.subtitle.attributedText?.string ?? "")"
            card.setIcon(entry?.icon, title: entry?.name ?? exercise.exerciseName, exerciseType: type, tint: ExerciseIcon.color(for: entry?.name ?? exercise.exerciseName))
            if let exerciseId = entry?.id ?? match?.id {
                card.accessibilityTraits = .button
                card.accessibilityHint = AppLanguage.text("Opens this exercise’s history, muscles, and leaderboard.")
                card.addAction(UIAction { [weak self] _ in
                    guard let self else { return }
                    let page = ExerciseLogViewController(store: self.store, browsingExerciseId: exerciseId, name: entry?.name ?? name, exerciseType: type)
                    self.navigationController?.pushViewController(page, animated: true)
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
    private static func subtitle(for exercise: WorkoutPlan.Exercise, type: String, unresolved: Bool) -> NSAttributedString {
        let font = ExerciseRowCard.subtitleFont
        let note: [NSAttributedString.Key: Any] = [.font: UIFont.preferredFont(forTextStyle: .footnote), .foregroundColor: UIColor.secondaryLabel]
        let text = NSMutableAttributedString()
        if unresolved {
            text.append(NSAttributedString(string: AppLanguage.text("Unresolved in exercise library"), attributes: [.font: font, .foregroundColor: UIColor.systemOrange]))
            text.append(NSAttributedString(string: "\n"))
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
        mapCard.addSubview(mapZoom)

        mapTitle.text = AppLanguage.text("Muscles")
        mapTitle.font = .preferredFont(forTextStyle: .headline)
        mapTitle.translatesAutoresizingMaskIntoConstraints = false
        mapCard.addSubview(mapTitle)

        // Each muscle's direct sets, as small glass capsules over the map's foot.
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
            footnote.text = AppLanguage.text("Direct sets count toward each muscle with at least \(threshold)% activation. Warm-ups are excluded.")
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
        let title = NSMutableAttributedString(string: AppLanguage.displayName(name, category: "muscle") + "  ", attributes: [.font: font.withWeight(.medium), .foregroundColor: UIColor.secondaryLabel])
        title.append(NSAttributedString(string: "\(sets)", attributes: [.font: font.withWeight(.bold), .foregroundColor: UIColor.label]))
        configuration.attributedTitle = AttributedString(title)
        let chip = UIButton(configuration: configuration)
        chip.isUserInteractionEnabled = false
        chip.accessibilityLabel = "\(name), \(sets) " + AppLanguage.text(sets == 1 ? "direct set" : "direct sets")
        return chip
    }

    // MARK: Render

    private func render() {
        if let plan { title = plan.title }
        reasoning.text = plan?.comments
        reasoning.superview?.isHidden = (plan?.comments ?? "").isEmpty
        exerciseList.isHidden = plan == nil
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
        let pieces = [reasoning.superview].compactMap { $0 }.filter { !$0.isHidden }
            + exerciseList.arrangedSubviews
            + [mapCard, footnote.superview].compactMap { $0 }.filter { !$0.isHidden }
        BlurReveal.stagger(pieces)
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
