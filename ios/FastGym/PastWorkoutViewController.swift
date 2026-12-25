import UIKit

/// A finished workout, laid out like the live one: a control strip
/// (Repeat · start time and length · Reopen), the muscles it worked, and its
/// exercises as the live workout's row cards.
final class PastWorkoutViewController: UIViewController {
    private let store: GymStore
    private let id: String
    private var workout: WorkoutSession?
    private var busy = false

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let status = UILabel()

    private let repeatTile = ControlTile()
    private let timeTile = ControlTile()
    private let reopenTile = ControlTile()
    private var timeWidthConstraint: NSLayoutConstraint?
    /// Repeat and Reopen start a live workout, so each asks for a second tap.
    private var confirming: ControlTile?
    private var confirmReset: DispatchWorkItem?

    private let mapCard = UIView()
    private let canvas = BodyMapCanvasView()
    private lazy var mapZoom = ZoomableBodyMapView(canvas: canvas)
    private let mapButtons = UIStackView()
    private let exerciseList = UIStackView()

    private static let reopenTint = UIColor.systemOrange
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return formatter
    }()

    init(store: GymStore, id: String) {
        self.store = store
        self.id = id
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = AppLanguage.text("Workout")
        updateHealthButton()
        view.backgroundColor = Theme.pageBackground

        scroll.alwaysBounceVertical = true
        if #available(iOS 26.0, *) {
            // The live workout's soft fade under the header.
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

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: PastWorkoutViewController, _) in
            controller.renderExercises()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(renderExercises), name: WeightUnit.didChange, object: nil)
        configureStrip()
        configureMapCard()
        exerciseList.axis = .vertical
        exerciseList.spacing = 6
        stack.addArrangedSubview(exerciseList)

        status.font = .preferredFont(forTextStyle: .subheadline)
        status.textColor = .secondaryLabel
        status.textAlignment = .center
        status.numberOfLines = 0
        status.text = AppLanguage.text("Loading…")
        stack.addArrangedSubview(status)
        render()
        load()
    }

    private func load() {
        status.text = AppLanguage.text("Loading…")
        status.isHidden = false
        Task {
            do {
                workout = try await store.loadPastWorkout(id)
                status.text = workout == nil ? AppLanguage.text("This workout is unavailable for your account.") : nil
            } catch {
                status.text = AppLanguage.text("Couldn’t load this workout.") + "\n" + error.localizedDescription
            }
            status.isHidden = workout != nil
            render()
        }
    }

    private func exportToHealth() {
        guard let workout, !busy else { return }
        busy = true
        navigationItem.rightBarButtonItem?.isEnabled = false
        Task {
            defer { busy = false; navigationItem.rightBarButtonItem?.isEnabled = true }
            do {
                try await FastHealthExport.authorize()
                let saved = try await FastHealthExport.save(workout, namespace: store.healthSyncNamespace)
                let alert = UIAlertController(title: AppLanguage.text("Apple Health"), message: saved ? AppLanguage.text("Workout saved.") : AppLanguage.text("This workout has no completed sets or valid duration."), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                present(alert, animated: true)
            } catch {
                let alert = UIAlertController(title: AppLanguage.text("Couldn’t save to Apple Health"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                present(alert, animated: true)
            }
        }
    }

    // MARK: Control strip

    private func configureStrip() {
        let strip = UIStackView(arrangedSubviews: [repeatTile, timeTile, reopenTile])
        strip.axis = .horizontal
        strip.spacing = 4
        let width = timeTile.widthAnchor.constraint(equalToConstant: 146)
        timeWidthConstraint = width
        NSLayoutConstraint.activate([
            width,
            repeatTile.widthAnchor.constraint(equalTo: reopenTile.widthAnchor),
        ])
        timeTile.secondary.font = ControlTile.titleFont
        timeTile.primary.font = ControlTile.valueFont
        timeTile.isUserInteractionEnabled = false
        timeTile.accessibilityTraits = .staticText
        repeatTile.addAction(UIAction { [weak self] _ in self?.tileTapped(self?.repeatTile) }, for: .touchUpInside)
        reopenTile.addAction(UIAction { [weak self] _ in self?.tileTapped(self?.reopenTile) }, for: .touchUpInside)
        stack.addArrangedSubview(strip)
        stack.setCustomSpacing(16, after: strip)
    }

    private func renderStrip() {
        let isOwner = workout?.isOwner ?? true
        repeatTile.isHidden = !isOwner
        reopenTile.isHidden = !isOwner
        timeWidthConstraint?.isActive = isOwner

        let started = workout.map { Date(timeIntervalSince1970: $0.startedAt / 1000) }
        let ended = workout?.endedAt.map { Date(timeIntervalSince1970: $0 / 1000) }
        let startText = String(format: AppLanguage.text("Started %@"), started.map { SessionControlStrip.startFormatter.string(from: $0) } ?? "--")
        timeTile.secondary.text = startText
        timeTile.secondary.textColor = SessionControlStrip.startedTint
        let length = started.flatMap { start in ended.map { $0.timeIntervalSince(start) } }
        // Some saved workouts end when they start; show their size instead.
        let sets = workout?.exercises.reduce(0) { $0 + $1.loggedSets.count } ?? 0
        if let length, length >= 60 {
            timeTile.primary.text = SessionControlStrip.elapsedText(length)
        } else {
            timeTile.primary.text = workout == nil ? "--" : "\(sets) \(AppLanguage.countUnit(sets, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів")))"
        }
        timeTile.accessibilityLabel = "\(startText), \(timeTile.primary.text ?? "")"

        let ready = workout != nil && !busy && isOwner
        for (tile, symbol, caption, tint) in [
            (repeatTile, "arrow.clockwise.circle.fill", "Repeat", SessionControlStrip.breakTint),
            (reopenTile, "pencil.circle.fill", "Reopen", Self.reopenTint),
        ] {
            let isConfirming = confirming === tile
            tile.showIcon(isConfirming ? "checkmark.circle.fill" : symbol, color: tint, caption: AppLanguage.text(busy && isConfirming ? "Starting…" : isConfirming ? "Confirm" : caption))
            tile.backgroundColor = isConfirming ? tint.withAlphaComponent(0.12) : .secondarySystemGroupedBackground
            tile.isEnabled = ready
            tile.alpha = workout == nil ? 0.5 : 1
            let action = AppLanguage.text(caption == "Repeat" ? "Repeat workout" : "Reopen to edit")
            tile.accessibilityLabel = isConfirming ? AppLanguage.text("Confirm") + ": " + action : action
            tile.accessibilityHint = AppLanguage.text(isConfirming ? "Tap again to start" : "Double tap, then confirm")
        }
    }

    private func tileTapped(_ tile: ControlTile?) {
        guard let tile, workout != nil, !busy, workout?.isOwner ?? true else { return }
        if confirming === tile {
            confirmReset?.cancel()
            perform(repeating: tile === repeatTile)
            return
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        confirming = tile
        tile.transitionContent(forward: true, flash: nil) { self.renderStrip() }
        // Back to idle if the confirmation isn't tapped.
        let reset = DispatchWorkItem { [weak self, weak tile] in
            guard let self, let tile, self.confirming === tile, !self.busy else { return }
            self.confirming = nil
            tile.transitionContent(forward: false, flash: nil) { self.renderStrip() }
        }
        confirmReset?.cancel()
        confirmReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: reset)
    }

    private func perform(repeating: Bool) {
        busy = true
        renderStrip()
        Task {
            defer {
                busy = false
                confirming = nil
                renderStrip()
            }
            do {
                if repeating { try await store.restartWorkout(id) } else { try await store.reopenWorkout(id) }
                navigationController?.popToRootViewController(animated: true)
            } catch {
                showFeatureError(error)
            }
        }
    }

    // MARK: Body map

    private func configureMapCard() {
        mapCard.backgroundColor = Theme.surface
        mapCard.layer.cornerRadius = 24
        mapCard.layer.cornerCurve = .continuous
        mapCard.clipsToBounds = true

        canvas.fill = 0.94
        // Keeps the figures below the title laid over the map.
        canvas.contentInsets = UIEdgeInsets(top: 40, left: 0, bottom: 8, right: 0)
        canvas.isAccessibilityElement = true
        canvas.accessibilityTraits = .image
        canvas.accessibilityLabel = AppLanguage.text("Muscles worked")
        mapZoom.translatesAutoresizingMaskIntoConstraints = false
        mapZoom.onRegionTap = { [weak self] id in self?.showMuscle(id) }
        canvas.setRegionActions { [weak self] id in self?.showMuscle(id) }
        mapCard.addSubview(mapZoom)

        let title = UILabel()
        title.text = AppLanguage.text("Muscles worked")
        title.font = .preferredFont(forTextStyle: .headline)
        title.translatesAutoresizingMaskIntoConstraints = false
        mapCard.addSubview(title)

        mapButtons.axis = .horizontal
        mapButtons.spacing = 8
        mapButtons.translatesAutoresizingMaskIntoConstraints = false
        mapCard.addSubview(mapButtons)

        NSLayoutConstraint.activate([
            mapCard.heightAnchor.constraint(equalToConstant: 280),
            // The map fills the card; the title and buttons float over it.
            mapZoom.topAnchor.constraint(equalTo: mapCard.topAnchor),
            mapZoom.bottomAnchor.constraint(equalTo: mapCard.bottomAnchor),
            mapZoom.leadingAnchor.constraint(equalTo: mapCard.leadingAnchor),
            mapZoom.trailingAnchor.constraint(equalTo: mapCard.trailingAnchor),
            title.topAnchor.constraint(equalTo: mapCard.topAnchor, constant: 16),
            title.leadingAnchor.constraint(equalTo: mapCard.leadingAnchor, constant: 20),
            mapButtons.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            mapButtons.trailingAnchor.constraint(equalTo: mapCard.trailingAnchor, constant: -14),
            mapButtons.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 8),
        ])
        stack.addArrangedSubview(mapCard)
        stack.setCustomSpacing(16, after: mapCard)
    }

    private func showMuscle(_ region: Int) {
        MuscleActivityViewController.present(
            region: region, scope: .workout({ [weak self] in self?.workout }, live: false), store: store, canvas: canvas, from: self)
    }

    private func renderMap() {
        let usage = WeeklyProgress.sessionUsage(session: workout, catalog: store.catalog)
        canvas.setUsage(regions: WeeklyProgress.regions(from: usage), targets: nil, animated: true)
        canvas.setNeedsDisplay()

        mapButtons.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let workout else { return }
        mapButtons.addArrangedSubview(Self.glassButton(AppLanguage.text("Summary"), symbol: "chart.bar.doc.horizontal") { [weak self] in self?.showSummary() })
        if let url = workout.imageUrl {
            let photo = Self.glassButton(nil, symbol: "photo") { [weak self] in
                self?.present(SessionPhotoViewController.sheet(url: url), animated: true)
            }
            photo.accessibilityLabel = AppLanguage.text("View photo")
            mapButtons.addArrangedSubview(photo)
        }
    }

    private func showSummary() {
        guard let workout else { return }
        let ended = Date(timeIntervalSince1970: (workout.endedAt ?? workout.startedAt) / 1000)
        let summary = SessionSummary(session: workout, catalog: store.catalog, personalRecordNames: [], endedAt: ended)
        present(SessionSummaryViewController.sheet(summary: summary), animated: true)
    }

    /// The same small glass capsule as Home's map card button.
    private static func glassButton(_ title: String?, symbol: String, action: @escaping () -> Void) -> UIButton {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .gray()
        }
        configuration.cornerStyle = .capsule
        configuration.title = title
        configuration.image = UIImage(systemName: symbol)
        configuration.imagePadding = 6
        configuration.baseForegroundColor = .label
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
            return attributes
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.heightAnchor.constraint(equalToConstant: 30).isActive = true
        return button
    }

    // MARK: Exercises

    @objc private func renderExercises() {
        exerciseList.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for exercise in workout?.historyExercises ?? [] {
            let card = ExerciseRowCard()
            card.title.text = exercise.name
            let summary = SetSummary(exercise.loggedSets.map { $0.historySet.summarySet }, empty: AppLanguage.text("No sets yet"))
            let notes = exercise.loggedSets.compactMap(\.notes).filter { !$0.isEmpty }
            card.subtitle.attributedText = summary.attributedText(
                font: ExerciseRowCard.subtitleFont(for: traitCollection), following: notes
            )
            card.accessibilityTraits = .button
            card.accessibilityLabel = ([exercise.name, summary.accessibilityLabel] + notes).joined(separator: ", ")
            card.accessibilityHint = AppLanguage.text("Opens this exercise’s history, muscles, and leaderboard.")
            // Opens the exercise's card: its history, muscles and leaderboard.
            card.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                let page = ExerciseLogViewController(store: self.store, browsingExerciseId: exercise.exerciseId,
                                                     name: exercise.name, exerciseType: exercise.exerciseType)
                self.navigationController?.pushViewController(page, animated: true)
            }, for: .touchUpInside)
            let icon = store.catalog.first { $0.id == exercise.exerciseId }?.icon
            card.setIcon(icon, title: exercise.name, exerciseType: exercise.exerciseType, tint: ExerciseIcon.color(for: exercise.name))
            exerciseList.addArrangedSubview(card)
        }
    }

    private func updateHealthButton() {
        let isOwner = workout?.isOwner ?? true
        if isOwner {
            let button = UIBarButtonItem(image: UIImage(systemName: "heart"), primaryAction: UIAction { [weak self] _ in self?.exportToHealth() })
            button.accessibilityLabel = AppLanguage.text("Save workout to Apple Health")
            let trash = UIBarButtonItem(image: UIImage(systemName: "trash"), primaryAction: UIAction { [weak self] _ in self?.confirmDelete() })
            trash.accessibilityLabel = AppLanguage.text("Delete workout")
            trash.tintColor = .systemRed
            trash.isEnabled = workout != nil && !busy
            // The heart stays `rightBarButtonItem` for the Health export's busy state.
            navigationItem.rightBarButtonItems = [button, trash]
        } else {
            navigationItem.rightBarButtonItem = nil
        }
    }

    /// Delete asks first, then removes the workout on the server and goes back.
    private func confirmDelete() {
        guard workout?.isOwner ?? true, !busy else { return }
        let sheet = UIAlertController(
            title: AppLanguage.text("Delete this workout?"),
            message: AppLanguage.text("It will be removed from your history, calendar and stats. This can't be undone."),
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: AppLanguage.text("Delete Workout"), style: .destructive) { [weak self] _ in self?.deleteWorkout() })
        sheet.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItems?.last
        present(sheet, animated: true)
    }

    private func deleteWorkout() {
        busy = true
        navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = false }
        Task {
            do {
                let _: Ack = try await store.featureMutation("sessions:deleteSession", args: ["sessionId": id])
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                NotificationCenter.default.post(name: .workoutDeleted, object: id)
                navigationController?.popViewController(animated: true)
            } catch {
                busy = false
                updateHealthButton()
                let alert = UIAlertController(title: AppLanguage.text("Couldn't delete workout"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                present(alert, animated: true)
            }
        }
    }

    private func render() {
        if let workout {
            title = Self.dateFormatter.string(from: Date(timeIntervalSince1970: workout.startedAt / 1000))
        }
        updateHealthButton()
        renderStrip()
        renderMap()
        renderExercises()
    }
}

extension PastWorkoutViewController: LastPlaceScreen {
    var lastPlaceScreen: LastPlace.Screen? { .pastWorkout(id: id) }
}
