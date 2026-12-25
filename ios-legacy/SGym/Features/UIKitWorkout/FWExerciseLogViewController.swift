// Reused from ios/FastGym/ExerciseLogViewController.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// One exercise of the live workout, laid out like SGym's `DetailView`:
/// the icon tile and name, the set rows, "Previously" (chart and earlier
/// sessions), then Muscle use and Leaderboard.
final class FWExerciseLogViewController: UIViewController {
    private let store: NativeWorkoutAdapter
    private let exerciseId: String
    let sessionExerciseId: String
    private let exerciseType: String
    private let name: String
    private var observer: UUID?
    /// Shows another exercise of the workout by its session exercise id;
    /// the pager sets it so recommended cards can open their page.
    var onOpenExercise: ((String) -> Void)?

    private let scroll = UIScrollView()
    private let stack = UIStackView()

    // Sets
    private let setsStack = UIStackView()
    private let addSetButton = FWPressableControl()
    private let removeExerciseButton = UIButton(type: .system)
    private lazy var enableSuggestionsButton = FWGlassCircleButton(symbol: "sparkles", label: "Enable set suggestions", pointSize: 13)
    private var draftRow: FWSetRowView?
    private var draftSuggestion: FWSuggestedSet?
    private let timedStack = UIStackView()
    private var timedRows: [String: FWTimedSetEditorView] = [:]
    /// A blank timed set the user asked for with Add, not yet saved.
    private var showsTimedDraft = false
    private var dismissedEmptyTimedDraft = false
    /// The blank timed set was saved; the next new set takes over its view.
    private var timedDraftSaving = false
    private var timedPlannedSuggestion: FWSuggestedSet?

    // Recommendations
    private let recommendButton = FWGlassChipButton(title: "Recommended exercises", symbol: "sparkles")
    private let recommendRow = UIView()
    private var recommendSection: UIStackView?
    private let recommendGrid = UIStackView()

    // Previously
    private let chart = FWHistoryChartView()
    private let chartContainer = UIView()
    private let emptyState = FWProgressEmptyStateView()
    private let entries = FWPreviousEntriesListView()
    private let historyError = UILabel()

    // Overview
    /// Holds Muscle Activation and the leaderboard. They are built and
    /// loaded only once the page scrolls near them.
    private let overviewStack = UIStackView()
    private var overviewScrollObservation: NSKeyValueObservation?
    private let overviewError = UIStackView()
    private let overviewErrorLabel = UILabel()
    private var muscleSection: UIView?
    private var muscleCard: FWMuscleActivationCardView?
    private var leaderboardSection: UIView?
    private var leaderboard: FWLeaderboardView?
    private var overview: FWExerciseOverview?
    private var overviewTask: Task<Void, Never>?

    /// Set after Add set; the next new row opens its rulers.
    private var expandsNextNewRow = false
    /// Logged-set count when a suggestion was accepted; the store change that
    /// raises it plays the coordinated "saved, here is the next one" motion.
    private var pendingAcceptBase: Int?
    /// Set while that motion inserts rows, so they lay out inside its animation.
    private var coordinatingAccept = false
    /// A set row just added by Add set or Copy, waiting for its entrance.
    private var arrivingRow: FWSetRowView?
    private var suggestions: [FWSuggestedSet] = []
    private var suggestionsEnabled = true
    private var rejectingSuggestion = false
    private var contextualSuggestionsRequested = false
    /// Suggestions accepted from the draft row: suggestion index to the
    /// position its set was logged at, so removing that set brings it back.
    private var acceptedSuggestions: [Int: Int] = [:]
    private var nextIndex: Int?
    private var rows: [String: FWSetRowView] = [:]
    private var removingSetIDs: Set<String> = []
    private var collapsingSetIDs: Set<String> = []
    private var history: [FWHistorySession] = []
    /// SGym's personal-record check against earlier sessions.
    private var records: FWPersonalRecords?
    /// The values each set was last checked with, so unchanged sets aren't re-checked.
    private var recordValues: [String: FWHistorySet] = [:]
    private var historyLoaded = false

    init(store: NativeWorkoutAdapter, exerciseId: String, sessionExerciseId: String, name: String, exerciseType: String) {
        self.store = store
        self.exerciseId = exerciseId
        self.sessionExerciseId = sessionExerciseId
        self.exerciseType = exerciseType
        self.name = name
        super.init(nibName: nil, bundle: nil)
        self.title = name
    }

    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        NotificationCenter.default.removeObserver(self)
        if let observer { store.stopObserving(observer) }
        overviewTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(flushNativeRulerEdits), name: UIApplication.willResignActiveNotification, object: nil)
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = FWTheme.exerciseBackground
        // Scroll under the page dots and home indicator; content insets keep the end clear.
        view.keyboardLayoutGuide.usesBottomSafeArea = false
        configureLayout()
        if let cached = store.cachedHistory(exerciseId) {
            apply(history: cached)
        } else {
            chart.isLoading = true
        }
        observer = store.observe { [weak self] in self?.storeChanged() }
        renderSets()
        Task { await self.loadHistory() }
    }

    /// Strength sets use SGym's weight and reps rulers; timed kinds use the
    /// time and intensity cards.
    private var usesRulers: Bool { kind == "strength" }

    private var kind: String {
        switch exerciseType {
        case "cardio", "activity", "holds": exerciseType
        default: "strength"
        }
    }

    private var catalogEntry: FWCatalogExercise? {
        store.catalog.first { $0.id == exerciseId }
    }

    // MARK: - Layout

    private func configureLayout() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.keyboardDismissMode = .interactive
        scroll.isDirectionalLockEnabled = true
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        stack.axis = .vertical
        stack.spacing = 15
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isLayoutMarginsRelativeArrangement = true
        // SGym: 15 pt page padding; the icon sits 20 pt from the top, like its
        // 20 pt leading inset. The bottom clears the page dots.
        stack.layoutMargins = UIEdgeInsets(top: 20, left: 15, bottom: 88, right: 15)
        view.addSubview(scroll)
        scroll.addSubview(stack)

        let icon = FWExerciseIcon.source(icon: catalogEntry?.icon, title: name, exerciseType: exerciseType)
        let header = FWExerciseHeaderView(name: name, icon: icon, accent: FWTheme.exerciseAccent)
        stack.addArrangedSubview(header)

        let sets = usesRulers ? makeStrengthRows() : makeTimedRows()
        stack.addArrangedSubview(sets)
        // SGym pads the set editor 12 pt above and below.
        stack.setCustomSpacing(15 + 12, after: header)
        stack.setCustomSpacing(15 + 12, after: sets)

        stack.addArrangedSubview(makeRecommendRow())
        let previously = makePreviouslySection()
        stack.addArrangedSubview(previously)
        let overview = makeOverviewActions()
        stack.addArrangedSubview(overview)
        stack.addArrangedSubview(makeExerciseDetailsSection())
        var editConfiguration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            editConfiguration = .prominentGlass()
        } else {
            editConfiguration = .tinted()
            editConfiguration.baseBackgroundColor = UIColor.systemBlue.withAlphaComponent(0.16)
        }
        editConfiguration.title = "Edit Exercise Properties"
        editConfiguration.image = UIImage(systemName: "square.and.pencil")
        editConfiguration.imagePadding = 8
        editConfiguration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
            .applying(UIImage.SymbolConfiguration(weight: .semibold))
        editConfiguration.baseForegroundColor = .systemBlue
        editConfiguration.cornerStyle = .capsule
        editConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 18, leading: 20, bottom: 18, trailing: 20)
        editConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .body).fwWithWeight(.semibold)
            return attributes
        }
        let editButton = UIButton(configuration: editConfiguration)
        editButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        editButton.tintColor = UIColor.systemBlue.withAlphaComponent(0.16)
        editButton.accessibilityHint = "Edit this exercise’s name, type, description, icon, and muscle activation."
        editButton.addAction(UIAction { [weak self] _ in
            guard let self, let exercise = self.catalogEntry else { return }
            self.present(FWCreateExerciseViewController.sheet(store: self.store, editing: exercise) { _ in }, animated: true)
        }, for: .touchUpInside)
        stack.addArrangedSubview(editButton)
        var removeConfiguration: UIButton.Configuration
        if #available(iOS 26.0, *) { removeConfiguration = .glass() }
        else { removeConfiguration = .tinted() }
        removeConfiguration.title = "Remove Exercise"
        removeConfiguration.image = UIImage(systemName: "trash")
        removeConfiguration.imagePadding = 8
        removeConfiguration.baseForegroundColor = .systemRed
        removeConfiguration.cornerStyle = .capsule
        removeConfiguration.contentInsets = .init(top: 18, leading: 20, bottom: 18, trailing: 20)
        removeExerciseButton.configuration = removeConfiguration
        removeExerciseButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        removeExerciseButton.accessibilityHint = "Remove this exercise and its sets from the current workout."
        removeExerciseButton.addAction(UIAction { [weak self] _ in self?.confirmRemoveExercise() }, for: .touchUpInside)
        stack.addArrangedSubview(removeExerciseButton)
        // Titled sections sit the same distance apart all the way down.
        stack.setCustomSpacing(Self.sectionGap, after: previously)
        stack.setCustomSpacing(Self.sectionGap, after: overview)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
    }

    private func makeExerciseDetailsSection() -> UIView {
        let exercise = catalogEntry
        let section = UIStackView()
        section.axis = .vertical
        section.spacing = 10

        let title = UILabel()
        title.text = "Exercise details"
        title.font = FWHistoryChartView.fwRounded(20, .bold)
        title.textColor = .label
        title.accessibilityTraits = .header
        section.addArrangedSubview(title)

        let card = UIView()
        card.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.72)
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        let glass = FWGlassBackgroundView(shape: .rounded(20), tint: FWTheme.exerciseBackground.withAlphaComponent(0.35))
        glass.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(glass)

        let description = UILabel()
        let savedDescription = exercise?.description?.trimmingCharacters(in: .whitespacesAndNewlines)
        description.text = (savedDescription?.isEmpty == false) ? savedDescription : "No description available."
        description.font = .preferredFont(forTextStyle: .body)
        description.adjustsFontForContentSizeCategory = true
        description.textColor = (savedDescription?.isEmpty == false) ? .label : .secondaryLabel
        description.numberOfLines = 0

        let categoryNames = exercise?.categories.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []
        let category = makeDetailRow(icon: "tag", title: "Category", value: categoryNames.isEmpty ? "Uncategorized" : categoryNames.joined(separator: ", "))
        let typeName = FWEquipment.title(for: exercise?.exerciseType ?? exerciseType)
        let typeIconName = FWExerciseFormOptions.defaultIcon(for: exercise?.exerciseType ?? exerciseType)
        let typeIcon = FWExerciseIcon.placeholder(for: FWExerciseIcon.source(icon: typeIconName, title: typeName, exerciseType: exercise?.exerciseType ?? exerciseType))
        let type = makeDetailRow(icon: typeIcon, title: "Exercise type", value: typeName)

        let content = UIStackView(arrangedSubviews: [description, detailDivider(), category, detailDivider(), type])
        content.axis = .vertical
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: card.topAnchor), glass.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: card.leadingAnchor), glass.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 16), content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16), content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
        ])
        section.addArrangedSubview(card)
        return section
    }

    private func makeDetailRow(icon: String, title: String, value: String) -> UIView {
        makeDetailRow(icon: UIImage(systemName: icon), title: title, value: value)
    }

    private func makeDetailRow(icon: UIImage?, title: String, value: String) -> UIView {
        let image = UIImageView(image: icon)
        image.tintColor = FWTheme.exerciseAccent
        image.contentMode = .scaleAspectFit
        image.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        image.setContentHuggingPriority(.required, for: .horizontal)
        image.widthAnchor.constraint(equalToConstant: 22).isActive = true
        let heading = UILabel()
        heading.text = title
        heading.font = .preferredFont(forTextStyle: .subheadline).fwWithWeight(.semibold)
        heading.textColor = .secondaryLabel
        let valueLabel = UILabel()
        valueLabel.text = value
        valueLabel.font = .preferredFont(forTextStyle: .body)
        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.textColor = .label
        valueLabel.numberOfLines = 0
        let labels = UIStackView(arrangedSubviews: [heading, valueLabel])
        labels.axis = .vertical
        labels.spacing = 2
        let row = UIStackView(arrangedSubviews: [image, labels])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 10
        return row
    }

    private func detailDivider() -> UIView {
        let divider = UIView()
        divider.backgroundColor = .separator.withAlphaComponent(0.5)
        divider.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale).isActive = true
        return divider
    }

    private func makeStrengthRows() -> UIView {
        setsStack.axis = .vertical
        setsStack.spacing = 8
        configureAddSetButton()
        let rowsBlock = UIStackView(arrangedSubviews: [setsStack, addSetButton])
        rowsBlock.axis = .vertical
        rowsBlock.spacing = 8

        // SGym's sparkle to bring suggestions back after dismissing them.
        enableSuggestionsButton.isHidden = true
        enableSuggestionsButton.transform = CGAffineTransform(scaleX: 30 / 44, y: 30 / 44)
        enableSuggestionsButton.translatesAutoresizingMaskIntoConstraints = false
        enableSuggestionsButton.addAction(UIAction { [weak self] _ in self?.enableSuggestions() }, for: .touchUpInside)
        let container = UIView()
        rowsBlock.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(rowsBlock)
        container.addSubview(enableSuggestionsButton)
        NSLayoutConstraint.activate([
            rowsBlock.topAnchor.constraint(equalTo: container.topAnchor),
            rowsBlock.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            rowsBlock.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            rowsBlock.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            enableSuggestionsButton.centerXAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            enableSuggestionsButton.centerYAnchor.constraint(equalTo: container.topAnchor, constant: -4),
        ])
        return container
    }

    private func makeTimedRows() -> UIView {
        timedStack.axis = .vertical
        timedStack.spacing = 22
        return timedStack
    }

    /// SGym's `RulerAddSetButton`: a glass row that adds a set and opens it.
    private func configureAddSetButton() {
        addSetButton.pressedScale = 0.98
        addSetButton.isAccessibilityElement = true
        addSetButton.accessibilityTraits = .button
        addSetButton.accessibilityLabel = "Add set"
        let tint = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor.black.withAlphaComponent(0.7) : FWTheme.exerciseBackground.resolvedColor(with: traits)
        }
        let glass = FWGlassBackgroundView(shape: .rounded(24), tint: tint, interactive: true)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSetButton.addSubview(glass)
        let icon = UIImageView(image: UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)))
        icon.tintColor = .label
        icon.contentMode = .center
        let title = UILabel()
        title.text = "Add set"
        title.font = FWHistoryChartView.fwRounded(18, .semibold)
        let content = UIStackView(arrangedSubviews: [icon, title, UIView()])
        content.axis = .horizontal
        content.spacing = 8
        content.alignment = .center
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSetButton.addSubview(content)
        NSLayoutConstraint.activate([
            addSetButton.heightAnchor.constraint(equalToConstant: 64),
            glass.topAnchor.constraint(equalTo: addSetButton.topAnchor),
            glass.bottomAnchor.constraint(equalTo: addSetButton.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: addSetButton.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: addSetButton.trailingAnchor),
            content.leadingAnchor.constraint(equalTo: addSetButton.leadingAnchor, constant: 10),
            content.trailingAnchor.constraint(equalTo: addSetButton.trailingAnchor, constant: -8),
            content.centerYAnchor.constraint(equalTo: addSetButton.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 40),
            icon.heightAnchor.constraint(equalToConstant: 40),
        ])
        addSetButton.addAction(UIAction { [weak self] _ in self?.addSet() }, for: .touchUpInside)
    }

    // MARK: - Recommended exercises

    /// SGym's compact capsule under the set rows; recommendations are only
    /// ranked when it is tapped.
    private func makeRecommendRow() -> UIView {
        recommendButton.translatesAutoresizingMaskIntoConstraints = false
        recommendButton.accessibilityLabel = "Show recommended exercises"
        recommendButton.accessibilityHint = "Suggests strong next exercises for this workout"
        recommendButton.addAction(UIAction { [weak self] _ in self?.showRecommendations() }, for: .touchUpInside)
        recommendRow.addSubview(recommendButton)
        NSLayoutConstraint.activate([
            recommendButton.topAnchor.constraint(equalTo: recommendRow.topAnchor),
            recommendButton.bottomAnchor.constraint(equalTo: recommendRow.bottomAnchor),
            recommendButton.leadingAnchor.constraint(equalTo: recommendRow.leadingAnchor, constant: 2),
            recommendButton.trailingAnchor.constraint(lessThanOrEqualTo: recommendRow.trailingAnchor),
        ])
        return recommendRow
    }

    private func showRecommendations() {
        UISelectionFeedbackGenerator().selectionChanged()
        let section = recommendSection ?? makeRecommendSection()
        view.layoutIfNeeded()
        // Build the cards at their final width first, so they arrive whole,
        // then rise a little into place from where the capsule was.
        UIView.performWithoutAnimation {
            renderRecommendations()
            let width = stack.bounds.width
            let height = section.systemLayoutSizeFitting(
                CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
            section.frame = CGRect(x: recommendRow.frame.minX, y: recommendRow.frame.minY + 12, width: width, height: height)
            section.layoutIfNeeded()
        }
        animateLayout {
            self.recommendRow.isHidden = true
            self.recommendRow.alpha = 0
            section.isHidden = false
            section.alpha = 1
        }
    }

    private func hideRecommendations() {
        UISelectionFeedbackGenerator().selectionChanged()
        animateLayout {
            self.recommendSection?.isHidden = true
            self.recommendSection?.alpha = 0
            self.recommendRow.isHidden = false
            self.recommendRow.alpha = 1
        }
    }

    private func makeRecommendSection() -> UIStackView {
        let title = UILabel()
        title.text = "Recommended next"
        title.font = FWHistoryChartView.fwRounded(17, .semibold)
        title.accessibilityTraits = .header
        let close = FWGlassCircleButton(symbol: "xmark", label: "Dismiss recommendations", pointSize: 13)
        close.transform = CGAffineTransform(scaleX: 30 / 44, y: 30 / 44)
        close.addAction(UIAction { [weak self] _ in self?.hideRecommendations() }, for: .touchUpInside)
        let header = UIStackView(arrangedSubviews: [title, UIView(), close])
        header.alignment = .center
        header.heightAnchor.constraint(equalToConstant: 30).isActive = true
        recommendGrid.axis = .vertical
        recommendGrid.spacing = 6
        let section = UIStackView(arrangedSubviews: [header, recommendGrid])
        section.axis = .vertical
        section.spacing = 6
        section.isHidden = true
        section.alpha = 0
        if let index = stack.arrangedSubviews.firstIndex(of: recommendRow) {
            stack.insertArrangedSubview(section, at: index + 1)
        }
        recommendSection = section
        return section
    }

    private func renderRecommendations() {
        let current = Set(store.session?.exercises.map(\.exerciseId) ?? [])
        let picks = FWExerciseRecommendations.recommend(
            for: exerciseId,
            catalog: store.catalog,
            currentIds: current,
            recentRanks: store.recent,
            lastUsed: store.lastUsed,
            weeklyTargets: store.weeklyTargets
        )
        recommendGrid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard !picks.isEmpty else {
            let label = UILabel()
            label.text = "No recommendations right now."
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.textColor = .secondaryLabel
            recommendGrid.addArrangedSubview(label)
            return
        }
        for start in stride(from: 0, to: picks.count, by: 3) {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = 6
            row.distribution = .fillEqually
            for exercise in picks[start..<min(start + 3, picks.count)] {
                row.addArrangedSubview(recommendationTile(exercise))
            }
            // Keep a short last row's tiles the same width.
            while row.arrangedSubviews.count < 3 { row.addArrangedSubview(UIView()) }
            recommendGrid.addArrangedSubview(row)
        }
    }

    /// SGym's `AddExerciseTile`: the icon over the name on a white card.
    private func recommendationTile(_ exercise: FWCatalogExercise) -> UIView {
        let tile = FWPressableControl()
        tile.pressedScale = 0.97
        tile.backgroundColor = FWTheme.surface
        tile.layer.cornerRadius = 18
        tile.layer.cornerCurve = .continuous
        let source = FWExerciseIcon.source(for: exercise)
        let icon = UIImageView(image: FWExerciseIcon.placeholder(for: source))
        icon.tintColor = FWExerciseIcon.color(for: exercise.name)
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        if case .remote(let url) = source {
            FWExerciseIcon.load(url) { [weak icon] image in
                if let image { icon?.image = image }
            }
        }
        let name = UILabel()
        name.text = exercise.name
        name.font = FWHistoryChartView.fwRounded(14, .semibold)
        name.numberOfLines = 2
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.8
        for view in [icon, name] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.isUserInteractionEnabled = false
            tile.addSubview(view)
        }
        NSLayoutConstraint.activate([
            tile.heightAnchor.constraint(equalToConstant: 96),
            icon.topAnchor.constraint(equalTo: tile.topAnchor, constant: 12),
            icon.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 12),
            icon.widthAnchor.constraint(equalToConstant: 30),
            icon.heightAnchor.constraint(equalToConstant: 30),
            name.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 12),
            name.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -8),
            name.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -10),
        ])
        tile.isAccessibilityElement = true
        tile.accessibilityTraits = .button
        tile.accessibilityLabel = "Add \(exercise.name)"
        let id = exercise.id
        tile.addAction(UIAction { [weak self] _ in self?.addRecommended(id) }, for: .touchUpInside)
        return tile
    }

    private func addRecommended(_ exerciseId: String) {
        do {
            // Like picking it on the home screen: add it (or reuse it) and open its page.
            let sessionExerciseId = try store.addExercise(exerciseId)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            // Refresh the cards in place, so this page is current when swiped back to.
            UIView.performWithoutAnimation {
                renderRecommendations()
                recommendSection?.layoutIfNeeded()
            }
            if let onOpenExercise {
                onOpenExercise(sessionExerciseId)
            } else {
                animateLayout {}
            }
        } catch {
            showError("Couldn't add the exercise", error)
        }
    }

    private func makePreviouslySection() -> UIView {
        let title = UILabel()
        title.text = "Previously"
        title.font = FWHistoryChartView.fwRounded(17, .semibold)
        title.accessibilityTraits = .header
        let header = UIStackView(arrangedSubviews: [title, UIView(), chart.axisControl])
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 12
        header.isLayoutMarginsRelativeArrangement = true
        header.layoutMargins = UIEdgeInsets(top: 0, left: 9, bottom: 0, right: 9)

        // The chart runs edge to edge, past the page padding, as in SGym.
        chart.translatesAutoresizingMaskIntoConstraints = false
        chartContainer.addSubview(chart)
        NSLayoutConstraint.activate([
            chart.topAnchor.constraint(equalTo: chartContainer.topAnchor),
            chart.bottomAnchor.constraint(equalTo: chartContainer.bottomAnchor),
            chart.leadingAnchor.constraint(equalTo: chartContainer.leadingAnchor, constant: -15),
            chart.trailingAnchor.constraint(equalTo: chartContainer.trailingAnchor, constant: 15),
        ])
        emptyState.translatesAutoresizingMaskIntoConstraints = false
        chartContainer.addSubview(emptyState)
        NSLayoutConstraint.activate([
            emptyState.topAnchor.constraint(equalTo: chartContainer.topAnchor),
            emptyState.bottomAnchor.constraint(equalTo: chartContainer.bottomAnchor),
            emptyState.leadingAnchor.constraint(equalTo: chartContainer.leadingAnchor),
            emptyState.trailingAnchor.constraint(equalTo: chartContainer.trailingAnchor),
        ])
        emptyState.isHidden = true
        entries.isHidden = true
        historyError.font = .systemFont(ofSize: 14, weight: .medium)
        historyError.textColor = .secondaryLabel
        historyError.numberOfLines = 0
        historyError.isHidden = true

        let section = UIStackView(arrangedSubviews: [header, chartContainer, historyError, entries])
        section.axis = .vertical
        section.spacing = 10
        // Room between the chart's caption and the history card.
        section.setCustomSpacing(18, after: chartContainer)
        return section
    }

    /// Space between the titled sections at the bottom of the page.
    private static let sectionGap: CGFloat = 32

    private func makeOverviewActions() -> UIView {
        overviewStack.axis = .vertical
        overviewStack.spacing = Self.sectionGap
        overviewErrorLabel.font = .preferredFont(forTextStyle: .caption1)
        overviewErrorLabel.textColor = .secondaryLabel
        var retry = UIButton.Configuration.plain()
        retry.title = "Retry"
        retry.image = UIImage(systemName: "arrow.clockwise")
        retry.imagePadding = 4
        retry.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption1)
        retry.baseForegroundColor = FWTheme.sgymAccent
        retry.contentInsets = .zero
        retry.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).fwWithWeight(.semibold)
            return attributes
        }
        let retryButton = UIButton(configuration: retry)
        retryButton.addAction(UIAction { [weak self] _ in self?.loadOverview() }, for: .touchUpInside)
        overviewError.addArrangedSubview(overviewErrorLabel)
        overviewError.addArrangedSubview(UIView())
        overviewError.addArrangedSubview(retryButton)
        overviewError.spacing = 10
        overviewError.isHidden = true

        let section = UIStackView(arrangedSubviews: [overviewStack, overviewError])
        section.axis = .vertical
        section.spacing = 10
        overviewScrollObservation = scroll.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.revealOverviewIfNeeded() }
        }
        return section
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Short pages show the overview without any scrolling. The page has
        // to be laid out first, or the overview looks like it is at the top.
        guard muscleSection == nil else { return }
        scroll.layoutIfNeeded()
        revealOverviewIfNeeded()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Try again after a failed load, e.g. when the connection was down.
        if !historyLoaded, !historyError.isHidden {
            Task { await self.loadHistory() }
        }
        (parent as? FWExercisePagerViewController)?.attach(contentScroll: scroll)
    }

    // MARK: - History

    private func loadHistory() async {
        do {
            let history = try await store.loadHistory(exerciseId)
            apply(history: history)
        } catch {
            if !historyLoaded, history.isEmpty {
                chart.isLoading = false
                historyError.text = "Could not load previous sets."
                historyError.isHidden = false
                chartContainer.isHidden = chart.isEmpty
                chart.axisControl.isHidden = chart.isEmpty
            }
        }
    }

    /// The first history to land on a page already on screen eases in. The
    /// page is laid out in its final shape at once; rows that were already
    /// there slide from their old spot, and new ones fade up into place.
    /// Nothing grows from a corner.
    private func apply(history: [FWHistorySession]) {
        let eases = !historyLoaded && view.window != nil
        guard eases else {
            applyNow(history: history)
            return
        }
        view.layoutIfNeeded()
        let before = Dictionary(slidingViews().compactMap { view in
            visibleFrame(of: view).map { (ObjectIdentifier(view), $0.minY) }
        }, uniquingKeysWith: { first, _ in first })
        applyNow(history: history)
        chart.isLoading = false
        if UIAccessibility.isReduceMotionEnabled {
            crossfadeSets()
            return
        }
        UIView.performWithoutAnimation { view.layoutIfNeeded() }
        var moved: [UIView] = []
        var arrived: [UIView] = []
        for view in slidingViews() {
            guard let frame = visibleFrame(of: view) else { continue }
            if let old = before[ObjectIdentifier(view)] {
                guard abs(old - frame.minY) > 0.5 else { continue }
                view.transform = CGAffineTransform(translationX: 0, y: old - frame.minY)
                moved.append(view)
            } else {
                view.alpha = 0
                view.transform = CGAffineTransform(translationX: 0, y: 12)
                arrived.append(view)
            }
        }
        UIView.animate(withDuration: 0.34, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            moved.forEach { $0.transform = .identity }
        }
        UIView.animate(withDuration: 0.36, delay: 0.05, options: [.curveEaseOut, .allowUserInteraction]) {
            arrived.forEach {
                $0.alpha = 1
                $0.transform = .identity
            }
        }
    }

    /// The page's moving pieces, none inside another, so each slides on its own.
    private func slidingViews() -> [UIView] {
        var views = setsStack.arrangedSubviews + [addSetButton, recommendRow]
        if let previously = chartContainer.superview as? UIStackView { views += previously.arrangedSubviews }
        views += overviewStack.arrangedSubviews + [overviewError]
        return views
    }

    /// Where a shown view sits on the page; nil while it, or a parent, is hidden.
    private func visibleFrame(of view: UIView) -> CGRect? {
        var current: UIView? = view
        while let candidate = current, candidate !== scroll {
            if candidate.isHidden || candidate.alpha < 0.01 { return nil }
            current = candidate.superview
        }
        guard current === scroll, view.bounds.height > 0 else { return nil }
        return view.convert(view.bounds, to: scroll)
    }

    private func applyNow(history: [FWHistorySession]) {
        self.history = history
        historyLoaded = true
        historyError.isHidden = true
        chart.setHistory(history, kind: kind)
        entries.setSessions(history, kind: kind)
        suggestions = FWSetSuggestions.suggest(sessions: history)
        rows.values.forEach { $0.setHistory(history) }
        draftRow?.setHistory(history)
        resetRecords()
        renderSets()
    }

    /// New earlier-session benchmark. Sets already logged count as seen, so
    /// opening a page never celebrates an old record.
    private func resetRecords() {
        records = FWPersonalRecords(history: history)
        recordValues = [:]
        checkRecords(store.session?.exercise(sessionExerciseId)?.loggedSets ?? [], celebrates: false)
    }

    /// Celebrates a logged or edited set that beats earlier sessions.
    private func checkRecords(_ logged: [FWSessionSet], celebrates: Bool = true) {
        guard var records, records.hasBenchmark else { return }
        let ids = Set(logged.map(\.id))
        for id in recordValues.keys where !ids.contains(id) {
            recordValues[id] = nil
            records.forget(id)
        }
        var shown: FWPersonalRecords.Result?
        for set in logged where set.metrics.kind == "strength" {
            let values = set.historySet
            guard recordValues[set.id] != values else { continue }
            recordValues[set.id] = values
            guard let result = records.evaluate(setId: set.id, weight: values.weight, reps: Int(values.reps.rounded())),
                  result.feedback != .none else { continue }
            if shown?.feedback != .celebrate { shown = result }
        }
        self.records = records
        guard celebrates, let shown, view.window != nil else { return }
        if shown.feedback == .celebrate {
            store.notePersonalRecord(name)
            FWPersonalRecordToast.show(title: shown.title, message: shown.message, in: view.window)
        } else {
            FWPersonalRecordToast.update(title: shown.title, message: shown.message)
        }
    }

    private func updateEmptyState(currentSets: Int) {
        let empty = historyLoaded && history.isEmpty && currentSets == 0
        let failed = !historyLoaded && !historyError.isHidden && chart.isEmpty
        let changed = chart.isHidden != empty
        chartContainer.isHidden = failed
        // Both states share one layout footprint. Swapping them must not snap
        // the muscle map up or down while the set editor is also animating.
        emptyState.isHidden = !empty
        chart.isHidden = empty
        emptyState.accessibilityElementsHidden = !empty
        chart.accessibilityElementsHidden = empty
        chart.isUserInteractionEnabled = !empty
        if changed, view.window != nil, !UIAccessibility.isReduceMotionEnabled {
            let incoming: UIView = empty ? emptyState : chart
            let layer = incoming.layer
            let slide = CABasicAnimation(keyPath: "transform.translation.x")
            slide.fromValue = layer.animation(forKey: "chartStateSlide") != nil
                ? layer.presentation()?.value(forKeyPath: "transform.translation.x") ?? 0
                : (empty ? -18 : 18)
            slide.toValue = 0
            slide.duration = 0.24
            slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
            layer.add(slide, forKey: "chartStateSlide")
        }
        chart.axisControl.isHidden = empty || failed || chart.axisControl.numberOfSegments == 0
    }

    // MARK: - Sets

    private func storeChanged() {
        let count = store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0
        if let base = pendingAcceptBase, count > base {
            pendingAcceptBase = nil
            insertAcceptedSet()
        } else {
            renderSets()
        }
    }

    /// One transition for logging the suggested set: the accepted row stays
    /// where it is and turns into a logged set (its controls and color
    /// crossfade), its editor folds away, and the next suggestion slides
    /// into the space below while Add set and the history move with it.
    private func insertAcceptedSet() {
        guard let draft = draftRow, !draft.isHidden, draft.superview === setsStack, draft.bounds.width > 0,
              !UIAccessibility.isReduceMotionEnabled else {
            if !expandsNextNewRow { draftRow?.setExpanded(false, animated: false) }
            renderSets()
            crossfadeSets()
            return
        }
        view.layoutIfNeeded()
        let start = draft.frame
        let headerHeight: CGFloat = 64
        let headerSnapshot = draft.resizableSnapshotView(
            from: CGRect(x: 0, y: 0, width: start.width, height: headerHeight),
            afterScreenUpdates: false, withCapInsets: .zero)
        coordinatingAccept = true
        renderSets()
        coordinatingAccept = false
        guard let id = store.session?.exercise(sessionExerciseId)?.loggedSets.last?.id, let added = rows[id] else {
            UIView.performWithoutAnimation { view.layoutIfNeeded() }
            return
        }
        UIView.performWithoutAnimation {
            // The logged row starts exactly where the suggestion was.
            added.frame = CGRect(x: start.minX, y: start.minY, width: start.width,
                                 height: added.isExpanded ? start.height : headerHeight)
            added.layoutIfNeeded()
            draft.alpha = 0
            if let headerSnapshot {
                headerSnapshot.frame = CGRect(x: start.minX, y: start.minY, width: start.width, height: headerHeight)
                setsStack.addSubview(headerSnapshot)
            }
        }
        FWSetRowView.animate {
            draft.setExpanded(false, animated: false)
            draft.alpha = 1
            headerSnapshot?.alpha = 0
            self.view.layoutIfNeeded()
            if added.isExpanded { self.revealEditor(added) } else { self.setScrollOffset(self.scroll.contentOffset.y) }
        } completion: {
            headerSnapshot?.removeFromSuperview()
        }
    }

    /// Reduce Motion: a short crossfade over the set list instead of movement.
    private func crossfadeSets() {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = FWSetRowView.reducedMotionFade
        stack.layer.add(fade, forKey: "reducedMotion")
    }

    private func renderSets() {
        guard let exercise = store.session?.exercise(sessionExerciseId) else { return }
        let logged = exercise.loggedSets
        if !contextualSuggestionsRequested, let planned = store.plannedSuggestions[exerciseId] {
            suggestions = planned
        }
        chart.setCurrent(logged.map(\.historySet))
        updateEmptyState(currentSets: logged.count)
        checkRecords(logged)
        if usesRulers {
            syncRows(logged)
            nextIndex = nextSuggestion(logged: logged)
            syncDraft(loggedCount: logged.filter { !removingSetIDs.contains($0.id) }.count)
            if let row = arrivingRow {
                arrivingRow = nil
                animateArrival(of: row)
            }
        } else {
            syncTimed(logged)
        }
    }

    /// A new set slides out from under the set above it (or from under Add
    /// set for the first one) with a little bounce, opening its editor as it
    /// lands. Add set and the history ride the same spring.
    private func animateArrival(of row: FWSetRowView) {
        let arranged = setsStack.arrangedSubviews
        guard let index = arranged.firstIndex(of: row) else { return }
        let above = arranged[..<index].last(where: { !$0.isHidden })
        let width = setsStack.bounds.width
        let height = row.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        let start: CGFloat
        if let above {
            start = above.frame.minY
            setsStack.insertSubview(row, belowSubview: above)
        } else {
            start = addSetButton.convert(addSetButton.bounds, to: setsStack).minY
            addSetButton.superview?.bringSubviewToFront(addSetButton)
        }
        UIView.performWithoutAnimation {
            // Lay the row out whole, then show only its header strip; the
            // row clips, so the editor unrolls as the frame grows.
            row.frame = CGRect(x: 0, y: start, width: width, height: height)
            row.layoutIfNeeded()
            row.frame.size.height = min(64, height)
        }
        UIView.animate(springDuration: 0.4, bounce: 0.08, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.view.layoutIfNeeded()
            if row.isExpanded { self.revealEditor(row) }
        }
    }

    private func nextSuggestion(logged: [FWSessionSet]) -> Int? {
        if !contextualSuggestionsRequested, store.plannedSuggestions[exerciseId] != nil {
            return suggestions.isEmpty ? nil : 0
        }
        var index = 0
        // An accepted suggestion counts as done even when its values were edited.
        acceptedSuggestions = acceptedSuggestions.filter { $0.value < logged.count }
        for set in logged {
            guard index < suggestions.count,
                  acceptedSuggestions[index] != nil || matches(set, suggestions[index]) else { break }
            index += 1
        }
        return index < suggestions.count ? index : nil
    }

    private func matches(_ set: FWSessionSet, _ suggestion: FWSuggestedSet) -> Bool {
        let history = set.historySet
        switch suggestion.kind {
        case "holds", "cardio", "activity":
            return abs(history.reps - Double(suggestion.reps)) < 0.6
        default:
            return abs(history.weight - suggestion.weight) < 0.26 && Int(history.reps.rounded()) == suggestion.reps
        }
    }

    /// SGym's draft row: the next suggested set, ready to accept.
    private func syncDraft(loggedCount: Int) {
        let suggestion = suggestionsEnabled && !rejectingSuggestion
            ? nextIndex.flatMap { suggestions.indices.contains($0) ? suggestions[$0] : nil }
            : nil
        enableSuggestionsButton.isHidden = suggestionsEnabled && !(store.plannedSuggestions[exerciseId]?.isEmpty == true && !contextualSuggestionsRequested)
        guard let suggestion, suggestion.kind == "strength" else {
            if let draftRow, !draftRow.isHidden {
                draftRow.setExpanded(false, animated: false)
                draftRow.isHidden = true
            }
            draftSuggestion = nil
            return
        }
        let row: FWSetRowView
        if let draftRow {
            row = draftRow
        } else {
            row = makeDraftRow()
            draftRow = row
        }
        // Keep the user's ruler edits until the suggestion itself changes.
        if suggestion != draftSuggestion || !row.isExpanded {
            row.update(set: FWHistorySet(kind: "strength", reps: Double(max(1, suggestion.reps)), weight: suggestion.weight), number: loggedCount + 1)
        } else {
            row.update(set: row.set, number: loggedCount + 1)
        }
        // A new suggestion, or one coming back, gets the light once.
        if suggestion != draftSuggestion || row.isHidden { row.flashSuggestion() }
        draftSuggestion = suggestion
        row.isHidden = false
        row.alpha = 1
        if setsStack.arrangedSubviews.last !== row {
            setsStack.addArrangedSubview(row)
        }
        setsStack.isHidden = false
    }

    private func makeDraftRow() -> FWSetRowView {
        let row = FWSetRowView(setId: "draft", set: FWHistorySet(kind: "strength", reps: 8, weight: 0), number: 1, suggested: true)
        row.setHistory(history)
        row.onDuplicate = { [weak self, weak row] in
            guard let self, let row else { return }
            self.acceptDraft(row.set)
        }
        // Editing the suggestion's reps or weight accepts it. The new set's
        // editor stays open so the edit carries on there.
        row.onSave = { [weak self, weak row] reps, weight in
            guard let self, let row else { return }
            self.acceptDraft(FWHistorySet(kind: "strength", reps: reps, weight: weight), edited: true, keepsEditorOpen: row.isExpanded)
        }
        row.onRemove = { [weak self] in self?.dismissDraft() }
        row.onExpansionRequested = { [weak self, weak row] expanded in
            guard let self, let row else { return }
            self.view.endEditing(true)
            self.changeExpansion(of: row, expanded: expanded)
        }
        return row
    }

    private func acceptDraft(_ set: FWHistorySet, edited: Bool = false, keepsEditorOpen: Bool = false) {
        if !edited { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        if let nextIndex {
            acceptedSuggestions[nextIndex] = store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0
        }
        expandsNextNewRow = keepsEditorOpen
        // The draft's editor folds away inside the insert transition.
        pendingAcceptBase = store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0
        store.startBreak()
        Task { await self.save(kind: "strength", reps: set.reps, load: set.weight) }
    }

    /// Reject only the suggested set. Exercise removal has its own bottom action.
    private func dismissDraft() {
        guard !rejectingSuggestion else { return }
        beginSuggestionDissolve(draftRow)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        if !contextualSuggestionsRequested, store.plannedSuggestions[exerciseId] != nil {
            store.consumePlannedSuggestion(exerciseId)
        } else {
            suggestionsEnabled = false
            store.setContextualSuggestionsEnabled(false, exerciseID: exerciseId)
        }
        animateLayout { self.renderSets() }
    }

    private func beginSuggestionDissolve(_ row: UIView?) {
        view.layoutIfNeeded()
        guard let row, !row.isHidden, FWParticleDissolve.run(view: row) else { return }
        rejectingSuggestion = true
        // Keep the next planned suggestion from appearing beneath the outgoing
        // particles. The exercise and its logged sets are left untouched.
        DispatchQueue.main.asyncAfter(deadline: .now() + FWParticleDissolve.duration) { [weak self] in
            guard let self else { return }
            self.rejectingSuggestion = false
            self.animateLayout { self.renderSets() }
        }
    }

    private func enableSuggestions() {
        contextualSuggestionsRequested = true
        store.setContextualSuggestionsEnabled(true, exerciseID: exerciseId)
        acceptedSuggestions = [:]
        suggestions = FWSetSuggestions.suggest(sessions: history)
        UISelectionFeedbackGenerator().selectionChanged()
        suggestionsEnabled = true
        animateLayout { self.renderSets() }
    }

    private func confirmRemoveExercise() {
        guard let exercise = store.session?.exercise(sessionExerciseId) else { return }
        let alert = UIAlertController(
            title: "Remove exercise?",
            message: exercise.loggedSets.isEmpty
                ? "Remove this exercise from the current workout?"
                : "Remove this exercise and its logged sets from the current workout?",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Remove Exercise", style: .destructive) { [weak self] _ in
            self?.removeExercise()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.popoverPresentationController?.sourceView = removeExerciseButton
        alert.popoverPresentationController?.sourceRect = removeExerciseButton.bounds
        present(alert, animated: true)
    }

    private func removeExercise() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        Task {
            do {
                try await store.removeExercise(sessionExerciseId)
            } catch {
                showError("Couldn't remove the exercise", error)
            }
        }
    }

    /// Everything on the page moves together, on the set editor's timing.
    private func animateLayout(_ changes: @escaping () -> Void) {
        view.layoutIfNeeded()
        if UIAccessibility.isReduceMotionEnabled {
            UIView.performWithoutAnimation {
                changes()
                view.layoutIfNeeded()
            }
            crossfadeSets()
        } else {
            FWSetRowView.animate {
                changes()
                self.view.layoutIfNeeded()
            }
        }
    }

    /// Logs a new set and opens its rulers. Starts from the next suggested set,
    /// else copies the last set, else last session's first set (as SGym does).
    private func addSet() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        rows.values.forEach { $0.flushSave() }
        let logged = store.session?.exercise(sessionExerciseId)?.loggedSets ?? []
        var reps = 8.0
        var load = 0.0
        if let draftRow, !draftRow.isHidden {
            reps = max(1, draftRow.set.reps)
            load = draftRow.set.weight
        } else if let last = logged.last?.historySet {
            reps = max(1, last.reps)
            load = last.weight
        } else if let first = history.first?.sets.first {
            reps = max(1, first.reps)
            load = first.weight
        }
        expandsNextNewRow = true
        store.startBreak()
        Task { await self.save(kind: self.kind, reps: reps, load: load) }
    }

    /// Keeps one `FWSetRowView` per logged set so an open editor survives store refreshes.
    func syncRows(_ logged: [FWSessionSet], opensNewRow: Bool = false) {
        let visible = logged.filter { !removingSetIDs.contains($0.id) }
        let ids = Set(visible.map(\.id))
        for (id, row) in rows where !ids.contains(id) && !collapsingSetIDs.contains(id) {
            row.removeFromSuperview()
            rows[id] = nil
        }
        if visible.isEmpty {
            // Add set is already the empty-state action. A replacement label
            // would change its position again as the last row disappears.
            if collapsingSetIDs.isEmpty, draftRow?.isHidden ?? true { setsStack.isHidden = true }
            return
        }
        setsStack.isHidden = false
        let opensNew = expandsNextNewRow || opensNewRow
        var added: FWSetRowView?
        var newCount = 0
        for (index, set) in visible.enumerated() {
            let isNew = rows[set.id] == nil
            if isNew { newCount += 1 }
            let row = rows[set.id] ?? makeRow(set, number: index + 1)
            row.update(set: set.historySet, number: index + 1)
            updateNote(of: row, to: set.notes)
            if isNew {
                added = row
                // Prepare the final editor before its first layout. Existing
                // rows collapse in this same update rather than a second spring.
                if opensNew {
                    rows.values.filter { $0 !== row }.forEach { $0.setExpanded(false, animated: false) }
                    draftRow?.setExpanded(false, animated: false)
                    row.setExpanded(true, animated: false)
                }
            }
            if setsStack.arrangedSubviews.firstIndex(of: row) != index {
                setsStack.insertArrangedSubview(row, at: index)
            }
        }
        // One new row on a page already on screen gets the bouncy entrance
        // once the rest of the set list has updated.
        if let added, newCount == 1, !coordinatingAccept, view.window != nil,
           setsStack.bounds.width > 0, !UIAccessibility.isReduceMotionEnabled {
            if opensNew { expandsNextNewRow = false }
            arrivingRow = added
            return
        }
        if opensNew, let added {
            expandsNextNewRow = false
            // The accept transition lays this editor out in its own animation.
            if coordinatingAccept { return }
            UIView.performWithoutAnimation {
                self.view.layoutIfNeeded()
                self.revealEditor(added)
            }
        }
    }

    /// Only scroll when the final editor is outside the viewport, with a
    /// clamped destination so short content never pulls down from the top.
    private func revealEditor(_ row: UIView) {
        let frame = row.convert(row.bounds, to: scroll)
        let top = scroll.contentOffset.y + scroll.adjustedContentInset.top
        let bottom = scroll.contentOffset.y + scroll.bounds.height - scroll.adjustedContentInset.bottom
        let height = bottom - top
        var target = scroll.contentOffset.y
        if frame.height > height || frame.minY < top {
            target = frame.minY - scroll.adjustedContentInset.top - 12
        } else if frame.maxY > bottom {
            target += frame.maxY - bottom + 12
        }
        setScrollOffset(target)
    }

    private func setScrollOffset(_ target: CGFloat) {
        let minimum = -scroll.adjustedContentInset.top
        let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        scroll.contentOffset.y = min(maximum, max(minimum, target))
    }

    private func changeExpansion(of row: FWSetRowView, expanded: Bool) {
        view.layoutIfNeeded()
        let changes = {
            if expanded {
                self.rows.values.filter { $0 !== row }.forEach { $0.setExpanded(false, animated: false) }
                if let draft = self.draftRow, draft !== row { draft.setExpanded(false, animated: false) }
            }
            row.setExpanded(expanded, animated: false)
            self.view.layoutIfNeeded()
            if expanded { self.revealEditor(row) }
            else { self.setScrollOffset(self.scroll.contentOffset.y) }
        }
        if UIAccessibility.isReduceMotionEnabled {
            UIView.performWithoutAnimation(changes)
            crossfadeSets()
        } else {
            FWSetRowView.animate(changes)
        }
    }

    private func makeRow(_ set: FWSessionSet, number: Int) -> FWSetRowView {
        let row = FWSetRowView(setId: set.id, set: set.historySet, number: number)
        row.setHistory(history)
        let setId = set.id
        row.onSave = { [weak self] reps, weight in self?.update(setId, reps: reps, load: weight) }
        row.onDuplicate = { [weak self] in self?.duplicate(setId) }
        row.onRemove = { [weak self] in self?.remove(setId) }
        row.onEditNote = { [weak self] in self?.editNote(setId) }
        row.setNote(set.notes)
        row.onExpansionRequested = { [weak self, weak row] expanded in
            guard let self, let row else { return }
            self.view.endEditing(true)
            self.changeExpansion(of: row, expanded: expanded)
        }
        rows[set.id] = row
        return row
    }

    private func update(_ setId: String, reps: Double, load: Double) {
        do { try store.updateSet(setId, sessionExerciseId: sessionExerciseId, kind: kind, reps: reps, load: load) }
        catch { showError("Couldn't update the set", error) }
    }

    @objc private func flushNativeRulerEdits() { rows.values.forEach { $0.flushSave() } }

    override func viewWillDisappear(_ animated: Bool) {
        flushNativeRulerEdits()
        super.viewWillDisappear(animated)
    }

    /// Shows a changed note; the rows below slide to make room.
    private func updateNote(of row: FWSetRowView, to note: String?) {
        guard row.note != FWSetRowView.shownNote(note) else { return }
        guard row.window != nil, !UIAccessibility.isReduceMotionEnabled else {
            row.setNote(note)
            return
        }
        view.layoutIfNeeded()
        row.setNote(note)
        FWSetRowView.animate { self.view.layoutIfNeeded() }
    }

    private func editNote(_ setId: String) {
        let current = store.session?.exercise(sessionExerciseId)?.sets.first { $0.id == setId }?.notes
        let editor = FWSetNoteView.editor(note: current) { [weak self] text in
            guard let self else { return }
            Task {
                do {
                    try await self.store.updateNotes(setId, sessionExerciseId: self.sessionExerciseId, notes: text)
                } catch {
                    self.showError("Couldn't save the note", error)
                }
            }
        }
        present(editor, animated: true)
    }

    private func duplicate(_ setId: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        store.startBreak()
        Task {
            do {
                try await store.duplicateSet(setId)
            } catch {
                showError("Couldn't copy the set", error)
            }
        }
    }

    private func showError(_ title: String, _ error: Error) {
        let alert = UIAlertController(title: title, message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    private func save(kind: String, reps: Double, load: Double) async {
        // The set shows up at once; the save runs in the background, in order.
        view.endEditing(true)
        do {
            try await store.log(sessionExerciseId: sessionExerciseId, kind: kind, reps: reps, load: load)
            if !contextualSuggestionsRequested {
                store.consumePlannedSuggestion(exerciseId)
                renderSets()
            }
        } catch {
            expandsNextNewRow = false
            if pendingAcceptBase != nil {
                pendingAcceptBase = nil
                draftRow?.setExpanded(false, animated: false)
            }
            timedDraftSaving = false
            showError("Couldn't log the set", error)
        }
    }

    /// Fade in place before closing the gap. Nothing from the deleted editor
    /// remains floating above the following rows or the empty-state action.
    /// The reverse of a set's arrival, in one motion: the row tucks back
    /// under the set above it (or under Add set for the first one) as it
    /// fades, while the rows below close the gap on the same soft spring.
    func animateRemoval(_ setId: String, completion: @escaping () -> Void) {
        guard let row: UIView = rows[setId] ?? timedRows[setId], removingSetIDs.insert(setId).inserted else { return }
        collapsingSetIDs.insert(setId)
        row.isUserInteractionEnabled = false
        view.layoutIfNeeded()
        let dissolving = FWParticleDissolve.run(view: row)
        if dissolving { row.alpha = 0 }
        let finish = {
            row.removeFromSuperview()
            self.rows[setId] = nil
            self.timedRows[setId] = nil
            self.collapsingSetIDs.remove(setId)
            completion()
        }
        let hidesSetsStack = { () -> Bool in
            self.usesRulers && self.setsStack.arrangedSubviews.allSatisfy { $0.isHidden || $0 === row }
        }
        guard let stackView = row.superview as? UIStackView, !UIAccessibility.isReduceMotionEnabled else {
            UIView.performWithoutAnimation {
                if hidesSetsStack() { self.setsStack.isHidden = true }
                row.isHidden = true
                self.view.layoutIfNeeded()
                self.setScrollOffset(self.scroll.contentOffset.y)
            }
            crossfadeSets()
            finish()
            return
        }
        let arranged = stackView.arrangedSubviews
        let index = arranged.firstIndex(of: row) ?? 0
        let above = arranged[..<index].last(where: { !$0.isHidden })
        let start = row.frame
        let targetY: CGFloat
        if let above {
            targetY = above.frame.minY
            stackView.insertSubview(row, belowSubview: above)
        } else {
            // The first set slips back under Add set, which moves up over it.
            targetY = start.minY
            addSetButton.superview?.bringSubviewToFront(addSetButton)
        }
        // Out of the stack's layout, the row keeps its size while the gap closes.
        stackView.removeArrangedSubview(row)
        row.frame = start
        let emptied = hidesSetsStack()
        UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseIn, .allowUserInteraction]) {
            row.alpha = 0
        }
        UIView.animate(springDuration: 0.4, bounce: 0.08, options: [.beginFromCurrentState, .allowUserInteraction]) {
            if emptied { self.setsStack.isHidden = true }
            row.frame = CGRect(x: start.minX, y: targetY, width: start.width, height: min(64, start.height))
            self.view.layoutIfNeeded()
            self.setScrollOffset(self.scroll.contentOffset.y)
        } completion: { _ in finish() }
    }

    private func remove(_ setId: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        animateRemoval(setId) { [weak self] in
            guard let self else { return }
            Task {
                do {
                    try await self.store.removeSet(setId)
                    self.removingSetIDs.remove(setId)
                    self.renderSets()
                } catch {
                    self.removingSetIDs.remove(setId)
                    self.renderSets()
                    self.showError("Couldn't delete the set", error)
                }
            }
        }
    }

    // MARK: - Timed sets

    private static let timedDraftID = "timed-draft"

    /// One editor per logged set, plus a blank one when there are none
    /// (or after Add), like SGym's `TimedActivityRowsEditor`.
    private func syncTimed(_ logged: [FWSessionSet]) {
        let mode = FWTimedSetEditorView.Mode(kind: kind)
        let visible = logged.filter { !removingSetIDs.contains($0.id) }
        let ids = Set(visible.map(\.id))
        // A saved draft keeps its view: it becomes the first new set.
        if timedDraftSaving, let draft = timedRows[Self.timedDraftID],
           let newID = visible.map(\.id).first(where: { timedRows[$0] == nil }) {
            timedRows[Self.timedDraftID] = nil
            draft.setId = newID
            timedRows[newID] = draft
            timedDraftSaving = false
            showsTimedDraft = false
        }
        for (id, row) in timedRows where id != Self.timedDraftID && !ids.contains(id) && !collapsingSetIDs.contains(id) {
            row.removeFromSuperview()
            timedRows[id] = nil
        }
        for (index, set) in visible.enumerated() {
            let values = Self.timedValues(set.metrics, mode: mode)
            let row = timedRows[set.id] ?? makeTimedRow(id: set.id, mode: mode, number: index + 1, values: values)
            row.update(seconds: values.seconds, load: values.load, hasLoad: values.hasLoad, number: index + 1)
            row.canRemove = true
            if timedStack.arrangedSubviews.firstIndex(of: row) != index {
                timedStack.insertArrangedSubview(row, at: min(index, timedStack.arrangedSubviews.count))
            }
        }
        let planned = contextualSuggestionsRequested ? nil : store.plannedSuggestions[exerciseId]?.first
        let needsDraft = !rejectingSuggestion && ((visible.isEmpty && !dismissedEmptyTimedDraft) || showsTimedDraft || timedDraftSaving || planned != nil)
        if needsDraft {
            let draft = timedRows[Self.timedDraftID] ?? makeTimedRow(
                id: Self.timedDraftID, mode: mode, number: visible.count + 1,
                values: planned.map { (Int((($0.duration ?? Double($0.reps)) * (kind == "holds" ? 1 : 60)).rounded()), kind == "holds" ? 100 : $0.weight, kind == "holds" || $0.weight > 0) } ?? (0, mode == .hold ? 100 : 0, false)
            )
            if planned != timedPlannedSuggestion, let planned {
                draft.update(seconds: Int(((planned.duration ?? Double(planned.reps)) * (kind == "holds" ? 1 : 60)).rounded()), load: kind == "holds" ? 100 : planned.weight, hasLoad: kind == "holds" || planned.weight > 0, number: visible.count + 1)
            }
            timedPlannedSuggestion = planned
            draft.canRemove = true
            if timedStack.arrangedSubviews.last !== draft {
                timedStack.addArrangedSubview(draft)
            }
        } else if let draft = timedRows[Self.timedDraftID] {
            draft.removeFromSuperview()
            timedRows[Self.timedDraftID] = nil
            timedPlannedSuggestion = nil
        }
    }

    private static func timedValues(_ metrics: FWSetMetrics, mode: FWTimedSetEditorView.Mode) -> (seconds: Int, load: Double, hasLoad: Bool) {
        switch mode {
        case .hold:
            (Int(metrics.durationSeconds.rounded()), metrics.quality > 0 ? metrics.quality : 100, true)
        case .cardio:
            (Int((metrics.durationMinutes * 60).rounded()), metrics.distanceMiles, metrics.distanceMiles > 0)
        case .activity:
            (Int((metrics.durationMinutes * 60).rounded()), metrics.effort, metrics.effort > 0)
        }
    }

    private func makeTimedRow(id: String, mode: FWTimedSetEditorView.Mode, number: Int, values: (seconds: Int, load: Double, hasLoad: Bool)) -> FWTimedSetEditorView {
        let row = FWTimedSetEditorView(setId: id, mode: mode, number: number, seconds: values.seconds, load: values.load, hasLoad: values.hasLoad)
        row.onCommit = { [weak self, weak row] seconds, load in
            guard let self, let row else { return }
            self.commitTimed(row, seconds: seconds, load: load)
        }
        row.onDuplicate = { [weak self, weak row] in
            guard let self, let row, row.setId != Self.timedDraftID else { return }
            self.duplicate(row.setId)
        }
        row.onAdd = { [weak self] in self?.addTimedDraft() }
        row.onRemove = { [weak self, weak row] in
            guard let self, let row else { return }
            self.removeTimed(row)
        }
        row.onLayoutChange = { [weak self] in self?.view.layoutIfNeeded() }
        timedRows[id] = row
        return row
    }

    private func commitTimed(_ row: FWTimedSetEditorView, seconds: Int, load: Double) {
        let reps = row.mode == .hold ? Double(seconds) : Double(seconds) / 60
        if row.setId == Self.timedDraftID {
            guard !rejectingSuggestion else { return }
            guard seconds > 0, !timedDraftSaving else { return }
            timedDraftSaving = true
            store.startBreak()
            Task { await self.save(kind: self.kind, reps: reps, load: load) }
        } else {
            update(row.setId, reps: reps, load: load)
        }
    }

    private func addTimedDraft() {
        dismissedEmptyTimedDraft = false
        guard timedRows[Self.timedDraftID] == nil else {
            if let draft = timedRows[Self.timedDraftID] { revealEditor(draft) }
            return
        }
        showsTimedDraft = true
        animateLayout { self.renderSets() }
        if let draft = timedRows[Self.timedDraftID] { revealEditor(draft) }
    }

    private func removeTimed(_ row: FWTimedSetEditorView) {
        if row.setId == Self.timedDraftID {
            guard !rejectingSuggestion else { return }
            beginSuggestionDissolve(row)
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            dismissedEmptyTimedDraft = true
            showsTimedDraft = false
            if !contextualSuggestionsRequested, store.plannedSuggestions[exerciseId]?.isEmpty == false {
                store.consumePlannedSuggestion(exerciseId)
            }
            animateLayout { self.renderSets() }
            return
        }
        remove(row.setId)
    }

    // MARK: - Overview

    /// Builds Muscle Activation and the leaderboard, and starts loading
    /// them, once the page is scrolled to within 200 pt of them.
    private func revealOverviewIfNeeded() {
        guard muscleSection == nil, scroll.bounds.height > 0, overviewStack.window != nil,
              // Before layout every view is still at the top of the page.
              let section = overviewStack.superview, section.frame.minY > 0 else { return }
        let top = overviewStack.convert(overviewStack.bounds, to: scroll).minY
        guard top < scroll.contentOffset.y + scroll.bounds.height + 200 else { return }
        overviewScrollObservation = nil

        let card = FWMuscleActivationCardView()
        card.gender = store.bodyMapGender
        // The catalog already has this exercise's activations: no wait.
        if let overview {
            card.setActivations(overview.activations.map { ($0.muscleName, $0.activationPercent) })
        } else if let entry = catalogEntry, !entry.activations.isEmpty {
            card.setActivations(entry.activations.map { ($0.muscleName, $0.percent) })
        }
        let muscle = FWOverviewSectionView(title: "Muscle Activation", subtitle: nil, content: card)
        let board = FWLeaderboardView()
        if let overview { board.setPerformers(overview.topPerformers) } else { board.addArrangedSubview(Self.loadingRow()) }
        let ranking = FWOverviewSectionView(title: "Exercise Leaderboard", subtitle: nil, content: board)
        muscleCard = card
        muscleSection = muscle
        leaderboard = board
        leaderboardSection = ranking
        for section in [muscle, ranking] {
            section.alpha = 0
            overviewStack.addArrangedSubview(section)
        }
        // Size them right away, even mid-animation, so they never stretch from
        // a zero frame; then fade them up into place.
        UIView.performWithoutAnimation {
            overviewStack.superview?.layoutIfNeeded()
            if !UIAccessibility.isReduceMotionEnabled {
                [muscle, ranking].forEach { $0.transform = CGAffineTransform(translationX: 0, y: 12) }
            }
        }
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            [muscle, ranking].forEach {
                $0.alpha = 1
                $0.transform = .identity
            }
        }
        if overview == nil { loadOverview() }
    }

    private static func loadingRow() -> UIView {
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        spinner.heightAnchor.constraint(equalToConstant: 72).isActive = true
        spinner.accessibilityLabel = "Loading exercise leaderboard"
        return spinner
    }

    private func loadOverview() {
        guard overviewTask == nil else { return }
        overviewError.isHidden = true
        overviewTask = Task { [weak self, store, exerciseId] in
            do {
                let overview = try await store.loadOverview(exerciseId)
                guard let self else { return }
                self.overviewTask = nil
                self.overview = overview
                self.muscleCard?.setActivations(overview.activations.map { ($0.muscleName, $0.activationPercent) })
                self.leaderboard?.setPerformers(overview.topPerformers)
            } catch {
                guard let self, !(error is CancellationError) else { return }
                self.overviewTask = nil
                self.overviewErrorLabel.text = "Could not load exercise details."
                self.animateLayout { self.overviewError.isHidden = false }
            }
        }
    }
}
