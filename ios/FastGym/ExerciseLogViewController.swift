import SwiftUI
import UIKit

/// One exercise of the live workout, laid out like SGym's `DetailView`:
/// the icon tile and name, the set rows, "Previously" (chart and earlier
/// sessions), then Muscle use and Leaderboard.
final class ExerciseLogViewController: UIViewController {
    private let store: GymStore
    private let exerciseId: String
    let sessionExerciseId: String
    private let exerciseType: String
    private let name: String
    private var observer: UUID?
    /// Shows another exercise of the workout by its session exercise id;
    /// the pager sets it so recommended cards can open their page.
    var onOpenExercise: ((String) -> Void)?
    var onRemoveFromWorkout: (() -> Void)?

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    /// Pinned to the keyboard; pushed down by the ruler's shortcut bar so the page runs under its glass buttons.
    private weak var shortcutBar: UIView?

    // Sets
    private let setsStack = UIStackView()
    private lazy var setReordering: SetRowReordering = {
        let reorder = SetRowReordering(stack: setsStack, scroll: scroll, canvas: view)
        reorder.onCommit = { [weak self] ids in
            guard let self else { return false }
            do {
                try self.store.reorderSets(sessionExerciseId: self.sessionExerciseId, orderedIDs: ids)
                return true
            } catch {
                self.showError("Couldn't reorder the sets", error)
                return false
            }
        }
        reorder.onFinish = { [weak self] in self?.renderSets() }
        return reorder
    }()
    private let addSetButton = PressableControl()
    private let removeExerciseButton = UIButton(type: .system)
    /// Beside Recommended next once every set of this exercise is deleted.
    private let emptyRemoveButton = GlassChipButton(title: AppLanguage.text("Remove from session"), symbol: "minus.circle", tint: .systemRed)
    /// This exercise had a logged set while the page was open.
    private var hadLoggedSets = false
    private var draftRow: SetRowView?
    private var draftSuggestion: SuggestedSet?
    private let timedStack = UIStackView()
    private let addTimedSetButton = PressableControl()
    private var timedRows: [String: TimedSetEditorView] = [:]
    /// A blank timed set the user asked for with Add, not yet saved.
    private var showsTimedDraft = false
    private var dismissedEmptyTimedDraft = false
    /// The blank timed set was saved; the next new set takes over its view.
    private var timedDraftSaving = false
    private var timedPlannedSuggestion: SuggestedSet?

    // Recommendations
    private let recommendButton = GlassChipButton(title: AppLanguage.text("Recommended next"), symbol: "sparkles")
    private let recommendContainer = UIView()
    private let recommendRow = UIView()
    private var recommendRowBottom: NSLayoutConstraint?
    private var recommendSectionBottom: NSLayoutConstraint?
    private var recommendationsExpanded = false
    private var recommendSection: UIStackView?
    private let recommendGrid = UIStackView()
    /// The pill's surface: it grows from the chip to the whole section and
    /// shrinks back, so the two states read as one element.
    private let recommendSurface = UIView()
    private var recommendSurfaceCollapsed: [NSLayoutConstraint] = []
    private var recommendSurfaceExpanded: [NSLayoutConstraint] = []
    /// The expanded header's title; it glides to and from the chip's label.
    private var recommendTitle: UILabel?
    private var recommendClose: UIView?
    private var recommendTransitionID = 0
    private var recommendInFlight = false
    private static let recommendationItemOffset = CGAffineTransform(translationX: 0, y: 10).scaledBy(x: 0.97, y: 0.97)
    private static let recommendationCloseHidden = CGAffineTransform(scaleX: 0.6, y: 0.6)
    private static let recommendationSurfaceRadius: CGFloat = 24

    // Previously
    private let chart = HistoryChartView()
    private let chartContainer = UIView()
    private let historySkeleton = UIView()
    private var showingHistorySkeleton = false
    private let emptyState = ProgressEmptyStateView()
    private let entries = PreviousEntriesListView()
    private let historyError = UILabel()

    // Overview
    /// Holds Muscle Activation and the leaderboard. They are built and
    /// loaded only once the page scrolls near them.
    private let overviewStack = UIStackView()
    private var overviewScrollObservation: NSKeyValueObservation?
    private var titleScrollObservation: NSKeyValueObservation?
    private let overviewError = UIStackView()
    private let overviewErrorLabel = UILabel()
    private var muscleSection: UIView?
    private var muscleCard: MuscleActivationCardView?
    private var leaderboardSection: UIView?
    private var leaderboard: LeaderboardView?
    private var overview: ExerciseOverview?
    private var overviewTask: Task<Void, Never>?

    /// Set after Add set; the next new row opens its rulers.
    private var expandsNextNewRow = false
    /// Logged-set count when a suggestion was accepted; the store change that
    /// raises it plays the coordinated "saved, here is the next one" motion.
    private var pendingAcceptBase: Int?
    /// Whether this exercise had its usual number of sets when last checked;
    /// the recommendations open on their own when this turns true.
    private var usualSetsWereDone: Bool?
    /// Logged sets when that was checked, to tell a new set from history arriving.
    private var setCountWhenChecked: Int?
    /// Exercises of this workout whose recommendations were closed, so a page
    /// rebuilt by the pager doesn't open them again.
    private static var dismissedRecommendations: Set<String> = []
    /// Set while that motion inserts rows, so they lay out inside its animation.
    private var coordinatingAccept = false
    /// A set row just added by Add set or Copy, waiting for its entrance.
    private var arrivingRow: SetRowView?
    private var suggestions: [SuggestedSet] = []
    private var suggestionsEnabled = true
    private var rejectingSuggestion = false
    private var contextualSuggestionsRequested = false
    private var historySuggestions: [SuggestedSet] = []

    private var activePlannedSuggestions: [SuggestedSet]? {
        let exercise = store.session?.exercise(sessionExerciseId)
        if let live = exercise?.liveSetSuggestions, !live.isEmpty { return live }
        guard !contextualSuggestionsRequested else { return nil }
        return store.plannedSuggestions[exerciseId] ?? exercise?.liveSetSuggestions
    }
    /// Suggestions accepted from the draft row: suggestion index to the
    /// position its set was logged at, so removing that set brings it back.
    private var acceptedSuggestions: [Int: Int] = [:]
    private var nextIndex: Int?
    private var rows: [String: SetRowView] = [:]
    private var removingSetIDs: Set<String> = []
    private var collapsingSetIDs: Set<String> = []
    private var history: [HistorySession] = []
    /// SGym's personal-record check against earlier sessions.
    private var records: PersonalRecords?
    /// The values each set was last checked with, so unchanged sets aren't re-checked.
    private var recordValues: [String: HistorySet] = [:]
    /// The latest record message per set, replayed from its "New best!" badge.
    private var recordResults: [String: PersonalRecords.Result] = [:]
    private var historyLoaded = false
    /// The Strength percentile chip, which shows the rank once it's known.
    private weak var percentileChip: GlassChipButton?
    private var percentileTask: Task<Void, Never>?
    private var historyTask: Task<Void, Never>?
    /// Workout together: a You / partner switch over the set editor, with
    /// one segment per partner (up to three).
    private var setsView: UIView?
    private var sidePicker: PartnerSidePicker?
    /// One editor per partner, in the switch's order after "You".
    private var partnerEditors: [PartnerSetsEditor] = []
    /// Which partner's sets are showing; nil on your own side.
    private var shownPartnerIndex: Int?
    /// The partner whose tab is selected. Add set, "Previously" quick add and
    /// the chart all follow it.
    private var partnerEditor: PartnerSetsEditor? {
        shownPartnerIndex.flatMap { partnerEditors.indices.contains($0) ? partnerEditors[$0] : nil }
    }
    private var showsPartner: Bool { partnerEditor != nil }
    /// Each partner's earlier sessions, by user id.
    private var partnerHistories: [String: [HistorySession]] = [:]
    private var loadingPartnerHistories: Set<String> = []
    private var partnerHistory: [HistorySession]? { partnerEditor.flatMap { partnerHistories[$0.partner.userId] } }
    private var previouslyTitle: UILabel?
    private let editDiscardToast = UndoToast()
    private var editDiscardHideWork: DispatchWorkItem?
    private var discardedEditSnapshot: CreateExerciseViewController.EditDraftSnapshot?

    init(store: GymStore, exerciseId: String, sessionExerciseId: String, name: String, exerciseType: String) {
        self.store = store
        self.exerciseId = exerciseId
        self.sessionExerciseId = sessionExerciseId
        self.exerciseType = exerciseType
        self.name = name
        isBrowsing = false
        super.init(nibName: nil, bundle: nil)
        self.title = store.catalog.first(where: { $0.id == exerciseId })?.displayName ?? name
    }

    /// The exercise's card outside the live workout (the Exercises tab, a
    /// past session): its history, muscles, leaderboard and details, with
    /// no set editor, recommendations or Remove.
    init(store: GymStore, browsingExerciseId exerciseId: String, name: String, exerciseType: String) {
        self.store = store
        self.exerciseId = exerciseId
        sessionExerciseId = ""
        self.exerciseType = exerciseType
        self.name = name
        isBrowsing = true
        super.init(nibName: nil, bundle: nil)
        title = store.catalog.first(where: { $0.id == exerciseId })?.displayName ?? name
    }

    convenience init(store: GymStore, browsing exercise: CatalogExercise) {
        self.init(store: store, browsingExerciseId: exercise.id, name: exercise.name, exerciseType: exercise.exerciseType)
    }

    /// Opened from outside the live workout; see `init(store:browsingExerciseId:name:exerciseType:)`.
    private let isBrowsing: Bool

    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        if let observer { store.stopObserving(observer) }
        overviewTask?.cancel()
        editDiscardHideWork?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = isBrowsing ? Theme.pageBackground : Theme.exerciseLogBackground
        // Scroll under the page dots and home indicator; content insets keep the end clear.
        view.keyboardLayoutGuide.usesBottomSafeArea = false
        configureLayout()
        configureEditDiscardToast()
        if let cached = store.cachedHistory(exerciseId) {
            apply(history: cached)
        } else {
            chart.isLoading = true
            showHistorySkeleton()
        }
        if let link = store.cachedPartnerLink { attachPartner(link, animated: false) }
        observer = store.observe { [weak self] in self?.storeChanged() }
        renderSets()
        openRecommendationsIfDue()
        refreshHistory()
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

    private var catalogEntry: CatalogExercise? {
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

        let icon = ExerciseIcon.source(icon: catalogEntry?.icon, title: name, exerciseType: exerciseType)
        let header = ExerciseHeaderView(name: catalogEntry?.displayName ?? name, icon: icon, accent: Theme.exerciseAccent)
        stack.addArrangedSubview(header)

        if isBrowsing {
            stack.setCustomSpacing(15 + 12, after: header)
            configureScrollingTitle(below: header)
            let chips = [makeFormCheckChip(), makePercentileChip()].compactMap { $0 }
            if !chips.isEmpty {
                let row = makeChipRow(chips)
                stack.addArrangedSubview(row)
                stack.setCustomSpacing(15 + 12, after: row)
            }
        } else {
            let sets = usesRulers ? makeStrengthRows() : makeTimedRows()
            setsView = sets
            stack.addArrangedSubview(sets)
            // SGym pads the set editor 12 pt above and below.
            stack.setCustomSpacing(15 + 12, after: header)
            stack.setCustomSpacing(15 + 12, after: sets)
            stack.addArrangedSubview(makeRecommendationControl())
        }
        let previously = makePreviouslySection()
        stack.addArrangedSubview(previously)
        // Saved Form checks sit by the history, where they're easy to find.
        if let recordings = makeRecordingsSection() {
            stack.addArrangedSubview(recordings)
            stack.setCustomSpacing(Self.sectionGap, after: recordings)
        }
        let overview = makeOverviewActions()
        stack.addArrangedSubview(overview)
        stack.addArrangedSubview(makeExerciseDetailsSection())
        if let showForm = makeShowFormButton() { stack.addArrangedSubview(showForm) }
        var editConfiguration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            editConfiguration = .prominentGlass()
        } else {
            editConfiguration = .tinted()
            editConfiguration.baseBackgroundColor = UIColor.systemBlue.withAlphaComponent(0.16)
        }
        editConfiguration.title = AppLanguage.text("Edit Exercise Properties")
        editConfiguration.image = UIImage(systemName: "square.and.pencil")
        editConfiguration.imagePadding = 8
        editConfiguration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
            .applying(UIImage.SymbolConfiguration(weight: .semibold))
        editConfiguration.baseForegroundColor = .systemBlue
        editConfiguration.cornerStyle = .capsule
        editConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 18, leading: 20, bottom: 18, trailing: 20)
        editConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .body).withWeight(.semibold)
            return attributes
        }
        let editButton = UIButton(configuration: editConfiguration)
        editButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        editButton.tintColor = UIColor.systemBlue.withAlphaComponent(0.16)
        editButton.accessibilityIdentifier = "exercise.editProperties"
        editButton.accessibilityHint = AppLanguage.text("Edit this exercise’s name, type, description, icon, and muscle activation.")
        editButton.addAction(UIAction { [weak self] _ in
            self?.openExerciseEditor()
        }, for: .touchUpInside)
        stack.addArrangedSubview(editButton)
        var removeConfiguration: UIButton.Configuration
        if #available(iOS 26.0, *) { removeConfiguration = .glass() }
        else { removeConfiguration = .tinted() }
        removeConfiguration.title = AppLanguage.text("Remove from session")
        removeConfiguration.image = UIImage(systemName: "minus.circle")
        removeConfiguration.imagePadding = 8
        removeConfiguration.baseForegroundColor = .systemRed
        removeConfiguration.imageColorTransformer = UIConfigurationColorTransformer { _ in .systemRed }
        removeConfiguration.cornerStyle = .capsule
        removeConfiguration.contentInsets = .init(top: 18, leading: 20, bottom: 18, trailing: 20)
        removeExerciseButton.configuration = removeConfiguration
        removeExerciseButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        removeExerciseButton.accessibilityHint = AppLanguage.text("Removes this exercise and its sets only from this workout. It stays in your library and past workouts.")
        removeExerciseButton.addAction(UIAction { [weak self] _ in self?.removeExercise() }, for: .touchUpInside)
        if !isBrowsing {
            stack.addArrangedSubview(removeExerciseButton)
            let scope = UILabel()
            scope.text = AppLanguage.text("The exercise stays in your library and past workouts.")
            scope.font = .preferredFont(forTextStyle: .footnote)
            scope.adjustsFontForContentSizeCategory = true
            scope.textColor = .secondaryLabel
            scope.textAlignment = .center
            scope.numberOfLines = 0
            stack.addArrangedSubview(scope)
        }
        // Titled sections sit the same distance apart all the way down.
        stack.setCustomSpacing(Self.sectionGap, after: previously)
        stack.setCustomSpacing(Self.sectionGap, after: overview)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
    }

    private func configureEditDiscardToast() {
        editDiscardToast.configure(symbol: "square.and.pencil", action: AppLanguage.text("Undo"), actionSymbol: "arrow.uturn.backward")
        editDiscardToast.translatesAutoresizingMaskIntoConstraints = false
        editDiscardToast.alpha = 0
        editDiscardToast.isHidden = true
        editDiscardToast.onUndo = { [weak self] in self?.undoDiscardedExerciseEdit() }
        editDiscardToast.onDismiss = { [weak self] in
            self?.editDiscardHideWork?.cancel()
            self?.editDiscardHideWork = nil
            self?.discardedEditSnapshot = nil
        }
        view.addSubview(editDiscardToast)
        NSLayoutConstraint.activate([
            editDiscardToast.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            editDiscardToast.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            editDiscardToast.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
        ])
    }

    private func openExerciseEditor(restoring snapshot: CreateExerciseViewController.EditDraftSnapshot? = nil) {
        hideEditDiscardToast()
        guard presentedViewController == nil else { return }
        let sheet: UIViewController
        if let snapshot {
            sheet = CreateExerciseViewController.sheet(
                store: store,
                restoring: snapshot,
                onDiscard: { [weak self] discarded in self?.showEditDiscardToast(for: discarded) },
                onSaved: { _ in }
            )
        } else if let exercise = catalogEntry {
            sheet = CreateExerciseViewController.sheet(
                store: store,
                editing: exercise,
                onDiscard: { [weak self] discarded in self?.showEditDiscardToast(for: discarded) },
                onSaved: { _ in }
            )
        } else {
            return
        }
        present(sheet, animated: true)
    }

    private func showEditDiscardToast(for snapshot: CreateExerciseViewController.EditDraftSnapshot) {
        editDiscardHideWork?.cancel()
        discardedEditSnapshot = snapshot
        editDiscardToast.show(
            message: AppLanguage.text("Changes discarded"),
            undoLabel: AppLanguage.text("Undo discarding exercise edits")
        )
        editDiscardToast.layer.removeAllAnimations()
        let reduce = UIAccessibility.isReduceMotionEnabled
        if editDiscardToast.isHidden {
            editDiscardToast.isHidden = false
            editDiscardToast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.9, y: 0.9)
        }
        view.bringSubviewToFront(editDiscardToast)
        UIView.animate(withDuration: reduce ? 0.2 : 0.38, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.editDiscardToast.alpha = 1
            self.editDiscardToast.transform = .identity
        }
        UIAccessibility.post(notification: .announcement, argument: AppLanguage.text("Changes discarded. Undo available."))
        let work = DispatchWorkItem { [weak self] in
            self?.hideEditDiscardToast()
        }
        editDiscardHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (UIAccessibility.isVoiceOverRunning ? 15 : 6), execute: work)
    }

    private func undoDiscardedExerciseEdit() {
        guard let snapshot = discardedEditSnapshot else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        openExerciseEditor(restoring: snapshot)
    }

    private func hideEditDiscardToast() {
        editDiscardHideWork?.cancel()
        editDiscardHideWork = nil
        discardedEditSnapshot = nil
        guard !editDiscardToast.isHidden else { return }
        let reduce = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: reduce ? 0.15 : 0.25, delay: 0, options: [.beginFromCurrentState, .curveEaseIn]) {
            self.editDiscardToast.alpha = 0
            self.editDiscardToast.transform = reduce ? .identity : CGAffineTransform(translationX: 0, y: 16).scaledBy(x: 0.95, y: 0.95)
        } completion: { finished in
            if finished, self.discardedEditSnapshot == nil, self.editDiscardToast.alpha == 0 {
                self.editDiscardToast.isHidden = true
                self.editDiscardToast.transform = .identity
            }
        }
    }

    private func makeExerciseDetailsSection() -> UIView {
        let exercise = catalogEntry
        let section = UIStackView()
        section.axis = .vertical
        section.spacing = 10

        let title = UILabel()
        title.text = AppLanguage.text("Exercise details")
        title.font = HistoryChartView.rounded(20, .bold)
        title.textColor = .label
        title.accessibilityTraits = .header
        section.addArrangedSubview(title)

        let card = UIView()
        card.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.72)
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        let glass = GlassBackgroundView(shape: .rounded(20), tint: Theme.pageBackground.withAlphaComponent(0.35))
        glass.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(glass)

        let description = UILabel()
        let savedDescription = exercise?.displayDescription?.trimmingCharacters(in: .whitespacesAndNewlines)
        description.text = (savedDescription?.isEmpty == false) ? savedDescription : AppLanguage.text("No description available.")
        description.font = .preferredFont(forTextStyle: .body)
        description.adjustsFontForContentSizeCategory = true
        description.textColor = (savedDescription?.isEmpty == false) ? .label : .secondaryLabel
        description.numberOfLines = 0

        let categoryNames = exercise?.categories.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []
        let category = makeDetailRow(icon: "tag", title: AppLanguage.text("Category"), value: categoryNames.isEmpty ? AppLanguage.text("Uncategorized") : categoryNames.joined(separator: ", "))
        let typeName = Equipment.title(for: exercise?.exerciseType ?? exerciseType)
        let typeIconName = ExerciseFormOptions.defaultIcon(for: exercise?.exerciseType ?? exerciseType)
        let typeIcon = ExerciseIcon.placeholder(for: ExerciseIcon.source(icon: typeIconName, title: typeName, exerciseType: exercise?.exerciseType ?? exerciseType))
        let type = makeDetailRow(icon: typeIcon, title: AppLanguage.text("Exercise type"), value: typeName)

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
        image.tintColor = Theme.exerciseAccent
        image.contentMode = .scaleAspectFit
        image.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        image.setContentHuggingPriority(.required, for: .horizontal)
        // Fixed square so bitmap type icons don't stretch the row to their pixel height.
        NSLayoutConstraint.activate([
            image.widthAnchor.constraint(equalToConstant: 22),
            image.heightAnchor.constraint(equalToConstant: 22),
        ])
        let heading = UILabel()
        heading.text = title
        heading.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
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
        divider.hairlineHeight().isActive = true
        return divider
    }

    private func makeStrengthRows() -> UIView {
        setsStack.axis = .vertical
        setsStack.spacing = 8
        configureAddSetButton()
        let rowsBlock = UIStackView(arrangedSubviews: [setsStack, addSetButton])
        rowsBlock.axis = .vertical
        rowsBlock.spacing = 8

        return rowsBlock
    }

    /// Shows Remove beside Recommended next after the last set is
    /// deleted; logging a set hides it again.
    private func syncEmptyRemove(visibleCount: Int) {
        if visibleCount > 0 { hadLoggedSets = true }
        let shows = hadLoggedSets && visibleCount == 0 && !isBrowsing && !showsPartner
        guard emptyRemoveButton.isHidden == shows else { return }
        guard shows, view.window != nil, !UIAccessibility.isReduceMotionEnabled else {
            emptyRemoveButton.isHidden = !shows
            emptyRemoveButton.alpha = shows ? 1 : 0
            return
        }
        // Open its space smoothly, then bring it into focus.
        emptyRemoveButton.prepareBlurIn()
        if UIView.inheritedAnimationDuration > 0 {
            emptyRemoveButton.isHidden = false
        } else {
            UIView.animate(springDuration: 0.45, bounce: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.emptyRemoveButton.isHidden = false
                self.view.layoutIfNeeded()
            }
        }
        DispatchQueue.main.async { [weak self] in self?.emptyRemoveButton.blurIn(delay: 0.1) }
    }

    /// Timed sets sit in the same stack as lifting sets, with the same Add
    /// set row beneath them.
    private func makeTimedRows() -> UIView {
        timedStack.axis = .vertical
        timedStack.spacing = 8
        Self.styleAddSetButton(addTimedSetButton, title: AppLanguage.text("Add set"))
        addTimedSetButton.addAction(UIAction { [weak self] _ in self?.addTimedSet() }, for: .touchUpInside)
        let rowsBlock = UIStackView(arrangedSubviews: [timedStack, addTimedSetButton])
        rowsBlock.axis = .vertical
        rowsBlock.spacing = 8
        return rowsBlock
    }

    /// SGym's `RulerAddSetButton`: a glass row that adds a set and opens it.
    private func configureAddSetButton() {
        Self.styleAddSetButton(addSetButton, title: AppLanguage.text("Add set"))
        addSetButton.addAction(UIAction { [weak self] _ in self?.addSet() }, for: .touchUpInside)
    }

    /// Also used for the partner's "Add set for …" row.
    static func styleAddSetButton(_ addSetButton: PressableControl, title text: String) {
        addSetButton.pressedScale = 0.98
        addSetButton.isAccessibilityElement = true
        addSetButton.accessibilityTraits = .button
        addSetButton.accessibilityLabel = text
        let tint = UIColor { traits in
            traits.userInterfaceStyle == .dark ? Theme.setCardBackground.resolvedColor(with: traits) : Theme.pageBackground.resolvedColor(with: traits)
        }
        let glass = GlassBackgroundView(shape: .rounded(24), tint: tint, interactive: true)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSetButton.addSubview(glass)
        let icon = UIImageView(image: UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)))
        icon.tintColor = .label
        icon.contentMode = .center
        let title = UILabel()
        title.text = text
        title.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: HistoryChartView.rounded(18, .semibold))
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        let content = UIStackView(arrangedSubviews: [icon, title, UIView()])
        content.axis = .horizontal
        content.spacing = 8
        content.alignment = .center
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSetButton.addSubview(content)
        NSLayoutConstraint.activate([
            addSetButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 64),
            glass.topAnchor.constraint(equalTo: addSetButton.topAnchor),
            glass.bottomAnchor.constraint(equalTo: addSetButton.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: addSetButton.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: addSetButton.trailingAnchor),
            content.leadingAnchor.constraint(equalTo: addSetButton.leadingAnchor, constant: 10),
            content.trailingAnchor.constraint(equalTo: addSetButton.trailingAnchor, constant: -8),
            content.centerYAnchor.constraint(equalTo: addSetButton.centerYAnchor),
            content.topAnchor.constraint(greaterThanOrEqualTo: addSetButton.topAnchor, constant: 10),
            content.bottomAnchor.constraint(lessThanOrEqualTo: addSetButton.bottomAnchor, constant: -10),
            icon.widthAnchor.constraint(equalToConstant: 40),
            icon.heightAnchor.constraint(equalToConstant: 40),
        ])
    }

    // MARK: - Recommended exercises

    /// SGym's compact capsule under the set rows; recommendations are only
    /// ranked when it is tapped.
    private func makeRecommendationControl() -> UIView {
        recommendButton.translatesAutoresizingMaskIntoConstraints = false
        recommendButton.accessibilityLabel = AppLanguage.text("Show recommended exercises")
        recommendButton.accessibilityHint = AppLanguage.text("Suggests strong next exercises for this workout")
        recommendButton.addAction(UIAction { [weak self] _ in self?.showRecommendations() }, for: .touchUpInside)
        emptyRemoveButton.accessibilityHint = AppLanguage.text("Removes this exercise and its sets only from this workout. It stays in your library and past workouts.")
        emptyRemoveButton.addAction(UIAction { [weak self] _ in self?.removeExercise() }, for: .touchUpInside)
        emptyRemoveButton.isHidden = true
        emptyRemoveButton.alpha = 0
        emptyRemoveButton.titleLabel.adjustsFontSizeToFitWidth = true
        emptyRemoveButton.titleLabel.minimumScaleFactor = 0.8
        let chips = WrappingChipStack(arrangedSubviews: [recommendButton, emptyRemoveButton])
        if let formChip = makeFormCheckChip() { chips.insertArrangedSubview(formChip, at: 1) }
        // Strength percentile shares the row with Recommended next; the stack
        // falls back to one chip per line when they don't fit side by side.
        if let percentileChip = makePercentileChip() {
            chips.insertArrangedSubview(percentileChip, at: chips.arrangedSubviews.count - 1)
        }
        chips.spacing = 8
        chips.alignment = .center
        chips.translatesAutoresizingMaskIntoConstraints = false
        recommendRow.addSubview(chips)
        NSLayoutConstraint.activate([
            chips.topAnchor.constraint(equalTo: recommendRow.topAnchor),
            chips.bottomAnchor.constraint(equalTo: recommendRow.bottomAnchor),
            chips.leadingAnchor.constraint(equalTo: recommendRow.leadingAnchor, constant: 2),
            chips.trailingAnchor.constraint(lessThanOrEqualTo: recommendRow.trailingAnchor),
        ])
        recommendContainer.clipsToBounds = true
        recommendRowBottom = pinRecommendationContent(recommendRow)
        recommendRowBottom?.isActive = true
        configureRecommendSurface()
        return recommendContainer
    }

    /// Sits behind both states. Collapsed it hugs the chip; expanded it fills
    /// the container. Swapping the two constraint sets inside an animation
    /// block resizes it in step with the container and the content below.
    private func configureRecommendSurface() {
        recommendSurface.isUserInteractionEnabled = false
        recommendSurface.backgroundColor = Theme.setCardBackground
        recommendSurface.layer.cornerCurve = .continuous
        recommendSurface.alpha = 0
        recommendSurface.translatesAutoresizingMaskIntoConstraints = false
        recommendContainer.insertSubview(recommendSurface, at: 0)
        func edges(of anchor: UIView) -> [NSLayoutConstraint] {
            [
                recommendSurface.topAnchor.constraint(equalTo: anchor.topAnchor),
                recommendSurface.bottomAnchor.constraint(equalTo: anchor.bottomAnchor),
                recommendSurface.leadingAnchor.constraint(equalTo: anchor.leadingAnchor),
                recommendSurface.trailingAnchor.constraint(equalTo: anchor.trailingAnchor),
            ]
        }
        recommendSurfaceCollapsed = edges(of: recommendButton)
        recommendSurfaceExpanded = edges(of: recommendContainer)
        NSLayoutConstraint.activate(recommendSurfaceCollapsed)
    }

    /// Chips side by side under the exercise's name.
    private func makeChipRow(_ buttons: [GlassChipButton]) -> UIView {
        let row = UIView()
        let chips = UIStackView(arrangedSubviews: buttons)
        chips.spacing = 8
        chips.alignment = .center
        chips.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(chips)
        NSLayoutConstraint.activate([
            chips.topAnchor.constraint(equalTo: row.topAnchor),
            chips.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            chips.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 2),
            chips.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor),
        ])
        return row
    }

    /// The page already shows the name under its icon, so the bar's title
    /// appears only once that has scrolled away.
    private func configureScrollingTitle(below header: UIView) {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.alpha = 0
        label.isAccessibilityElement = false
        // The bar animates its title view's alpha during a push, so the label fades inside a wrapper.
        let wrapper = UIStackView(arrangedSubviews: [label])
        navigationItem.titleView = wrapper
        titleScrollObservation = scroll.observe(\.contentOffset) { [weak self, weak label, weak header] _, _ in
            MainActor.assumeIsolated {
                guard let self, let label, let header, header.bounds.height > 0 else { return }
                let top = self.scroll.contentOffset.y + self.scroll.adjustedContentInset.top
                let alpha: CGFloat = top > header.frame.maxY ? 1 : 0
                guard label.alpha != alpha else { return }
                UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { label.alpha = alpha }
            }
        }
    }

    /// "Strength percentile" for lifts with strength standards.
    private func makePercentileChip() -> GlassChipButton? {
        guard let lift = LiftPercentile(name: name, equipment: exerciseType) else { return nil }
        let chip = GlassChipButton(title: AppLanguage.text("Strength percentile"), symbol: "chart.bar.xaxis")
        chip.titleLabel.adjustsFontSizeToFitWidth = true
        chip.titleLabel.minimumScaleFactor = 0.8
        chip.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let comparison = LiftPercentileView(
                lift: lift,
                exerciseName: self.title ?? self.name,
                unit: .current,
                account: self.store.accountCacheKey,
                exerciseID: self.exerciseId,
                history: self.history,
                loadProfile: { [weak self] in await self?.loadPercentileProfile() ?? LiftPercentileProfile() }
            ) { [weak self] in
                guard let self else { return nil }
                await self.refreshHistory().value
                return self.historyLoaded ? self.history : nil
            } onClose: { [weak self] in
                self?.updatePercentileChip()
            }
            self.present(UIHostingController(rootView: comparison), animated: true)
        }, for: .touchUpInside)
        percentileChip = chip
        updatePercentileChip()
        return chip
    }

    /// Shows "Percentile 72" on the chip once sex category, body weight and a
    /// one-rep max are all known, from the sheet's saved answers, the profile,
    /// the latest weigh-in and this exercise's history. A result already
    /// cached for the same inputs is reused; otherwise FitnessVolt is asked
    /// once and the answer is cached for the sheet too.
    private func updatePercentileChip() {
        guard let chip = percentileChip, historyLoaded,
              let lift = LiftPercentile(name: name, equipment: exerciseType) else { return }
        percentileTask?.cancel()
        let account = store.accountCacheKey
        let exerciseID = exerciseId
        let history = history
        percentileTask = Task { [weak self, weak chip] in
            guard let self else { return }
            let profile = await self.loadPercentileProfile()
            let saved = LiftPercentilePreferences.load(account: account)
            guard !Task.isCancelled, let input = lift.automaticInput(
                unit: .current, saved: saved, exerciseID: exerciseID, profile: profile, history: history
            ) else { return }
            if let cached = saved.exercises[exerciseID]?.comparison, cached.input == input, cached.result.isValid {
                chip?.showPercentile(cached.result.percentile)
                return
            }
            guard let rank = try? await lift.compare(input), rank.isValid, !Task.isCancelled else { return }
            var latest = LiftPercentilePreferences.load(account: account)
            var exercise = latest.exercises[exerciseID] ?? .init()
            exercise.comparison = .init(input: input, result: rank)
            latest.exercises[exerciseID] = exercise
            latest.save(account: account)
            chip?.showPercentile(rank.percentile)
        }
    }

    /// Sex category and body weight for Strength percentile, from the profile and the latest weigh-in.
    /// Either is left out when it can't be read, and the sheet's fields stay empty.
    private func loadPercentileProfile() async -> LiftPercentileProfile {
        struct Weight: Decodable { let latestWeightLb: Double? }
        let me: UserProfile? = try? await store.featureQuery("users:me")
        let latest: Weight? = try? await store.featureQuery("home:weightProgress", args: ["limit": 1])
        return LiftPercentileProfile(gender: me?.gender, latestWeightLb: latest?.latestWeightLb)
    }

    /// "Check form" for squats, bench presses and deadlifts: opens Form check with this exercise picked.
    /// Hidden for now (Alexander, 2026-12-15). Flip to true to bring the "Check form" chip back.
    private static let showsFormCheckChip = false

    private func makeFormCheckChip() -> GlassChipButton? {
        guard Self.showsFormCheckChip, usesRulers, let lift = LiftKind.guess(exerciseName: name) ?? catalogEntry.flatMap({ LiftKind.guess(exerciseName: $0.displayName) }) else { return nil }
        let chip = GlassChipButton(title: AppLanguage.text("Check form"), symbol: "camera.viewfinder")
        chip.titleLabel.adjustsFontSizeToFitWidth = true
        chip.titleLabel.minimumScaleFactor = 0.8
        chip.accessibilityHint = AppLanguage.text("Films your set and checks your form with the camera.")
        chip.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let exercise = LiftFormViewController.Exercise(id: self.exerciseId, name: self.catalogEntry?.displayName ?? self.name, lift: lift)
            self.navigationController?.pushViewController(LiftFormViewController(store: self.store, exercise: exercise), animated: true)
        }, for: .touchUpInside)
        return chip
    }

    /// Saved Form checks of this exercise, for squats, bench presses and deadlifts.
    private func makeRecordingsSection() -> UIView? {
        guard let lift = LiftKind.guess(exerciseName: name) ?? catalogEntry.flatMap({ LiftKind.guess(exerciseName: $0.displayName) }) else { return nil }
        return FormCheckRecordingsSection(
            store: store,
            exerciseId: exerciseId,
            exerciseName: catalogEntry?.displayName ?? name,
            lift: lift,
            host: self
        )
    }

    /// "Show form" for squats, bench presses and deadlifts: the textbook rep as a 3D skeleton with a timeline.
    private func makeShowFormButton() -> UIButton? {
        let displayName = catalogEntry?.displayName ?? name
        guard let lift = LiftKind.guess(exerciseName: name) ?? LiftKind.guess(exerciseName: displayName) else { return nil }
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = .glass() }
        else { configuration = .tinted() }
        configuration.title = AppLanguage.text("Show form")
        configuration.image = UIImage(systemName: "figure.strengthtraining.traditional")
        configuration.imagePadding = 8
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
            .applying(UIImage.SymbolConfiguration(weight: .semibold))
        configuration.baseForegroundColor = .label
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 18, leading: 20, bottom: 18, trailing: 20)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .body).withWeight(.semibold)
            return attributes
        }
        let button = UIButton(configuration: configuration)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        button.accessibilityHint = AppLanguage.text("Shows the correct movement as a 3D skeleton.")
        button.addAction(UIAction { [weak self] _ in
            self?.present(IdealFormDemoViewController.sheet(lift: lift, exerciseName: displayName), animated: true)
        }, for: .touchUpInside)
        return button
    }

    /// Both states share a top edge and keep their natural height while the container resizes.
    private func pinRecommendationContent(_ content: UIView) -> NSLayoutConstraint {
        content.translatesAutoresizingMaskIntoConstraints = false
        recommendContainer.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: recommendContainer.topAnchor),
            content.leadingAnchor.constraint(equalTo: recommendContainer.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: recommendContainer.trailingAnchor),
        ])
        return content.bottomAnchor.constraint(equalTo: recommendContainer.bottomAnchor)
    }

    private func showRecommendations() {
        guard !recommendationsExpanded else { return }
        let section = recommendSection ?? makeRecommendSection()
        UIView.performWithoutAnimation { renderRecommendations() }
        transitionRecommendations(section, expanded: true)
    }

    private func hideRecommendations() {
        guard recommendationsExpanded, let section = recommendSection else { return }
        if usualSetsDone { Self.dismissedRecommendations.insert(sessionExerciseId) }
        transitionRecommendations(section, expanded: false)
    }

    /// Opens and closes Recommended next as one continuous morph. The surface
    /// behind the chip grows into the section (frame and corner radius), the
    /// header title glides between the chip's label and its header spot, and the
    /// container resizes in the same spring as the content below it. The cards
    /// and the close button arrive inside the growing bounds, slightly staggered.
    private func transitionRecommendations(_ section: UIStackView, expanded: Bool) {
        UISelectionFeedbackGenerator().selectionChanged()
        view.layoutIfNeeded()
        recommendationsExpanded = expanded
        recommendTransitionID += 1
        let transition = recommendTransitionID

        let incoming: UIView = expanded ? section : recommendRow
        let outgoing: UIView = expanded ? recommendRow : section
        incoming.isUserInteractionEnabled = true
        incoming.accessibilityElementsHidden = false
        outgoing.isUserInteractionEnabled = false
        outgoing.accessibilityElementsHidden = true

        let collapsedTitle = recommendTitle.map { collapsedRecommendationTitleTransform(for: $0) } ?? CGAffineTransform.identity
        let chipRadius = recommendButton.bounds.height / 2
        if expanded {
            recommendRowBottom?.isActive = false
            recommendSectionBottom?.isActive = true
            NSLayoutConstraint.deactivate(recommendSurfaceCollapsed)
            NSLayoutConstraint.activate(recommendSurfaceExpanded)
        } else {
            recommendSectionBottom?.isActive = false
            recommendRowBottom?.isActive = true
            NSLayoutConstraint.deactivate(recommendSurfaceExpanded)
            NSLayoutConstraint.activate(recommendSurfaceCollapsed)
        }

        guard view.window != nil else {
            UIView.performWithoutAnimation {
                self.view.layoutIfNeeded()
                self.applyRecommendationRestState(expanded: expanded)
            }
            return
        }
        guard !UIAccessibility.isReduceMotionEnabled else {
            UIView.performWithoutAnimation {
                self.applyRecommendationRestState(expanded: !expanded)
                self.view.layoutIfNeeded()
            }
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
                incoming.alpha = 1
                outgoing.alpha = 0
            } completion: { _ in
                guard transition == self.recommendTransitionID else { return }
                self.applyRecommendationRestState(expanded: expanded)
            }
            return
        }

        let items = recommendGrid.arrangedSubviews
        if !recommendInFlight {
            UIView.performWithoutAnimation {
                section.alpha = 1
                self.recommendButton.titleLabel.alpha = 0
                if expanded {
                    self.recommendTitle?.transform = collapsedTitle
                    self.recommendClose?.alpha = 0
                    self.recommendClose?.transform = Self.recommendationCloseHidden
                    items.forEach {
                        $0.alpha = 0
                        $0.transform = Self.recommendationItemOffset
                    }
                    self.recommendSurface.alpha = 1
                    self.recommendSurface.layer.cornerRadius = chipRadius
                } else {
                    self.recommendSurface.alpha = 0
                    self.recommendSurface.layer.cornerRadius = Self.recommendationSurfaceRadius
                    self.recommendButton.glassView.alpha = 0
                }
            }
        }
        recommendInFlight = true

        let settle: UIView.AnimationOptions = [.beginFromCurrentState, .allowUserInteraction]
        UIView.animate(springDuration: expanded ? 0.5 : 0.42, bounce: 0, options: settle) {
            self.recommendSurface.layer.cornerRadius = expanded ? Self.recommendationSurfaceRadius : chipRadius
            self.recommendTitle?.transform = expanded ? .identity : collapsedTitle
            self.view.layoutIfNeeded()
        } completion: { _ in
            guard transition == self.recommendTransitionID else { return }
            self.applyRecommendationRestState(expanded: expanded)
        }

        if expanded {
            UIView.animate(withDuration: 0.14, delay: 0, options: settle.union(.curveEaseOut)) {
                self.recommendRow.alpha = 0
            }
            UIView.animate(withDuration: 0.3, delay: 0.18, options: settle.union(.curveEaseInOut)) {
                self.recommendSurface.alpha = 0
            }
            UIView.animate(withDuration: 0.28, delay: 0.1, options: settle.union(.curveEaseOut)) {
                self.recommendClose?.alpha = 1
                self.recommendClose?.transform = .identity
            }
            for (index, item) in items.enumerated() {
                UIView.animate(springDuration: 0.45, bounce: 0, delay: 0.07 + 0.05 * Double(index), options: settle) {
                    item.alpha = 1
                    item.transform = .identity
                }
            }
        } else {
            UIView.animateKeyframes(withDuration: 0.42, delay: 0, options: [.calculationModeLinear, .beginFromCurrentState, .allowUserInteraction]) {
                UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.3) { self.recommendSurface.alpha = 1 }
                UIView.addKeyframe(withRelativeStartTime: 0.6, relativeDuration: 0.4) { self.recommendSurface.alpha = 0 }
            }
            UIView.animate(withDuration: 0.12, delay: 0, options: settle.union(.curveEaseIn)) {
                self.recommendClose?.alpha = 0
                self.recommendClose?.transform = Self.recommendationCloseHidden
                items.forEach {
                    $0.alpha = 0
                    $0.transform = Self.recommendationItemOffset
                }
            }
            UIView.animate(withDuration: 0.18, delay: 0.1, options: settle.union(.curveEaseOut)) {
                self.recommendRow.alpha = 1
            }
            UIView.animate(withDuration: 0.16, delay: 0.24, options: settle.union(.curveEaseOut)) {
                self.recommendButton.glassView.alpha = 1
            }
        }
    }

    /// Where the header title sits when it is the chip's label: same center,
    /// scaled to the chip's type size.
    private func collapsedRecommendationTitleTransform(for title: UILabel) -> CGAffineTransform {
        let chipLabel = recommendButton.titleLabel
        guard let titleParent = title.superview, let chipParent = chipLabel.superview,
              title.bounds.width > 0, chipLabel.bounds.width > 0 else { return .identity }
        let from = recommendContainer.convert(title.center, from: titleParent)
        let to = recommendContainer.convert(chipLabel.center, from: chipParent)
        let scale = chipLabel.bounds.width / title.bounds.width
        return CGAffineTransform(translationX: to.x - from.x, y: to.y - from.y).scaledBy(x: scale, y: scale)
    }

    /// The resting look of each state, with every transition-only piece put away.
    private func applyRecommendationRestState(expanded: Bool) {
        recommendInFlight = false
        guard let section = recommendSection else { return }
        UIView.performWithoutAnimation {
            recommendRow.alpha = expanded ? 0 : 1
            section.alpha = expanded ? 1 : 0
            recommendTitle?.transform = .identity
            recommendClose?.alpha = 1
            recommendClose?.transform = .identity
            recommendGrid.arrangedSubviews.forEach {
                $0.alpha = 1
                $0.transform = .identity
            }
            recommendSurface.alpha = 0
            recommendButton.glassView.alpha = 1
            recommendButton.titleLabel.alpha = 1
        }
    }

    private func makeRecommendSection() -> UIStackView {
        let title = UILabel()
        title.text = AppLanguage.text("Recommended next")
        title.font = HistoryChartView.rounded(17, .semibold)
        title.accessibilityTraits = .header
        let close = GlassCircleButton(symbol: "xmark", label: AppLanguage.text("Dismiss recommendations"), pointSize: 12, diameter: GlassCircleButton.compactDiameter)
        title.setContentHuggingPriority(.required, for: .horizontal)
        close.setContentHuggingPriority(.required, for: .horizontal)
        close.addAction(UIAction { [weak self] _ in self?.hideRecommendations() }, for: .touchUpInside)
        recommendTitle = title
        recommendClose = close
        let header = UIStackView(arrangedSubviews: [title, UIView(), close])
        header.alignment = .center
        header.heightAnchor.constraint(equalToConstant: 44).isActive = true
        recommendGrid.axis = .vertical
        recommendGrid.spacing = 6
        let section = UIStackView(arrangedSubviews: [header, recommendGrid])
        section.axis = .vertical
        section.spacing = 6
        section.alpha = 0
        recommendSectionBottom = pinRecommendationContent(section)
        recommendSection = section
        return section
    }

    private func renderRecommendations() {
        let current = Set(store.session?.exercises.map(\.exerciseId) ?? [])
        let byID = Dictionary(store.catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Smart suggestions lead, with their reason; the local ranking fills the rest.
        var picks: [(exercise: CatalogExercise, reason: String?, symbol: String?)] = []
        for item in smartItems() {
            guard let exercise = byID[item.exerciseId], picks.count < 3 else { continue }
            let after = item.afterExerciseId.flatMap { byID[$0]?.displayName }
            picks.append((exercise, item.reason(afterName: after), item.symbolName))
        }
        let local = ExerciseRecommendations.recommend(
            for: exerciseId,
            catalog: store.catalog,
            currentIds: current.union(picks.map(\.exercise.id)),
            recentRanks: store.recent,
            lastUsed: store.lastUsed,
            weeklyTargets: store.weeklyTargets,
            limit: 6 - picks.count
        )
        picks += local.map { ($0, nil, nil) }
        recommendGrid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard !picks.isEmpty else {
            let label = UILabel()
            label.text = AppLanguage.text("No recommendations right now.")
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
            for pick in picks[start..<min(start + 3, picks.count)] {
                row.addArrangedSubview(recommendationTile(pick.exercise, reason: pick.reason, symbol: pick.symbol))
            }
            // Keep a short last row's tiles the same width.
            while row.arrangedSubviews.count < 3 { row.addArrangedSubview(UIView()) }
            recommendGrid.addArrangedSubview(row)
        }
    }

    /// The smart suggestions for after this exercise, whether or not its usual sets are done yet.
    private func smartItems() -> [NextExercises.Item] {
        guard let session = store.session, session.exercises.last?.exerciseId == exerciseId,
              let next = store.nextExercises, next.anchorExerciseId == exerciseId else { return [] }
        let current = Set(session.exercises.map(\.exerciseId))
        let hidden = NextExerciseMemory().hidden(after: exerciseId)
        return next.items.filter { !current.contains($0.exerciseId) && !hidden.contains($0.exerciseId) }
    }

    /// SGym's `AddExerciseTile`: the icon over the name on a white card, with
    /// a smart suggestion's reason under the name. Its height follows the
    /// text, so a row is only as tall as its longest name.
    private func recommendationTile(_ exercise: CatalogExercise, reason: String? = nil, symbol: String? = nil) -> UIView {
        let tile = PressableControl()
        tile.pressedScale = 0.97
        tile.backgroundColor = Theme.surface
        tile.layer.cornerRadius = 16
        tile.layer.cornerCurve = .continuous
        let source = ExerciseIcon.source(for: exercise)
        let icon = UIImageView(image: ExerciseIcon.placeholder(for: source))
        icon.tintColor = ExerciseIcon.color(for: exercise.name)
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        if case .remote(let url) = source {
            ExerciseIcon.load(url) { [weak icon] image in
                if let image { icon?.image = image }
            }
        }
        let name = UILabel()
        name.text = exercise.name
        name.font = HistoryChartView.rounded(14, .semibold)
        name.numberOfLines = 2
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.8
        let reasonLabel = UILabel()
        reasonLabel.font = .systemFont(ofSize: 12, weight: .medium)
        reasonLabel.textColor = .secondaryLabel
        reasonLabel.adjustsFontSizeToFitWidth = true
        reasonLabel.minimumScaleFactor = 0.75
        let reasonSymbol = UIImageView()
        reasonSymbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        reasonSymbol.tintColor = Theme.accent
        reasonSymbol.setContentHuggingPriority(.required, for: .horizontal)
        reasonSymbol.setContentCompressionResistancePriority(.required, for: .horizontal)
        let reasonRow = UIStackView(arrangedSubviews: [reasonSymbol, reasonLabel])
        reasonRow.spacing = 3
        reasonRow.alignment = .center
        reasonRow.isHidden = reason == nil
        reasonLabel.text = reason
        reasonSymbol.image = symbol.flatMap { UIImage(systemName: $0) }
        for label in [name, reasonLabel] { label.setContentCompressionResistancePriority(.required, for: .vertical) }
        let text = UIStackView(arrangedSubviews: [name, reasonRow])
        text.axis = .vertical
        text.spacing = 2
        text.alignment = .leading
        for view in [icon, text] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.isUserInteractionEnabled = false
            tile.addSubview(view)
        }
        NSLayoutConstraint.activate([
            tile.heightAnchor.constraint(greaterThanOrEqualToConstant: 64),
            icon.topAnchor.constraint(equalTo: tile.topAnchor, constant: 10),
            icon.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 10),
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),
            text.topAnchor.constraint(greaterThanOrEqualTo: icon.bottomAnchor, constant: 6),
            { let tight = text.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 6); tight.priority = .defaultHigh - 1; return tight }(),
            text.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 10),
            text.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -8),
            text.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -9),
        ])
        tile.isAccessibilityElement = true
        tile.accessibilityTraits = .button
        tile.accessibilityLabel = "Add \(exercise.name)"
        tile.accessibilityValue = reason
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
        previouslyTitle = title
        title.text = AppLanguage.text("Previously")
        title.font = HistoryChartView.rounded(17, .semibold)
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
        configureHistorySkeleton()
        entries.isHidden = true
        if !isBrowsing {
            let canCopy: () -> Bool = { [weak self] in
                guard let self else { return false }
                return self.showsPartner ? (self.partnerEditor?.canAdd ?? false) : self.store.session?.exercise(self.sessionExerciseId) != nil
            }
            let copy: (HistorySet, UIView?, @escaping () -> Void) -> Void = { [weak self] set, chip, restore in
                guard let self else {
                    chip?.removeFromSuperview()
                    restore()
                    return
                }
                self.copyPrevious(set, chip: chip, restore: restore)
            }
            let pick: PickSetHandler = { [weak self] set, chip, press, restore in
                guard let self else {
                    chip.removeFromSuperview()
                    restore()
                    return
                }
                self.beginCopyDrag(set, chip: chip, press: press, restore: restore)
            }
            entries.canCopySet = canCopy
            entries.onPickSet = pick
            entries.onCopySet = copy
            chart.canCopySet = canCopy
            chart.onPickSet = pick
            chart.onCopySet = copy
        }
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

    /// A neutral chart-shaped placeholder occupies the same space as either
    /// the chart or its empty state, so neither outcome shifts the page.
    private func configureHistorySkeleton() {
        historySkeleton.backgroundColor = view.backgroundColor
        historySkeleton.isUserInteractionEnabled = false
        historySkeleton.isAccessibilityElement = true
        historySkeleton.accessibilityLabel = AppLanguage.text("Loading")
        historySkeleton.translatesAutoresizingMaskIntoConstraints = false
        historySkeleton.isHidden = true
        chartContainer.addSubview(historySkeleton)
        NSLayoutConstraint.activate([
            historySkeleton.topAnchor.constraint(equalTo: chartContainer.topAnchor),
            historySkeleton.bottomAnchor.constraint(equalTo: chartContainer.bottomAnchor),
            historySkeleton.leadingAnchor.constraint(equalTo: chartContainer.leadingAnchor, constant: -15),
            historySkeleton.trailingAnchor.constraint(equalTo: chartContainer.trailingAnchor, constant: 15),
        ])
        let bars = UIStackView()
        bars.axis = .horizontal
        bars.alignment = .bottom
        bars.distribution = .fillEqually
        bars.spacing = 10
        bars.translatesAutoresizingMaskIntoConstraints = false
        historySkeleton.addSubview(bars)
        for height: CGFloat in [112, 154, 130, 176, 146, 162] {
            let bar = UIView()
            bar.backgroundColor = .tertiarySystemFill
            bar.layer.cornerRadius = 9
            bar.heightAnchor.constraint(equalToConstant: height).isActive = true
            bars.addArrangedSubview(bar)
        }
        let caption = UIStackView()
        caption.axis = .vertical
        caption.alignment = .leading
        caption.spacing = 8
        caption.translatesAutoresizingMaskIntoConstraints = false
        historySkeleton.addSubview(caption)
        for width: CGFloat in [100, 170] {
            let line = UIView()
            line.backgroundColor = .tertiarySystemFill
            line.layer.cornerRadius = 5
            line.widthAnchor.constraint(equalToConstant: width).isActive = true
            line.heightAnchor.constraint(equalToConstant: 10).isActive = true
            caption.addArrangedSubview(line)
        }
        NSLayoutConstraint.activate([
            bars.leadingAnchor.constraint(equalTo: historySkeleton.leadingAnchor, constant: HistoryChartView.sideInset),
            bars.trailingAnchor.constraint(equalTo: historySkeleton.trailingAnchor, constant: -HistoryChartView.sideInset),
            bars.topAnchor.constraint(equalTo: historySkeleton.topAnchor, constant: 24),
            bars.heightAnchor.constraint(equalToConstant: HistoryChartView.chartHeight),
            caption.leadingAnchor.constraint(equalTo: bars.leadingAnchor),
            caption.topAnchor.constraint(equalTo: bars.bottomAnchor, constant: 28),
        ])
    }

    private func showHistorySkeleton() {
        showingHistorySkeleton = true
        historySkeleton.layer.removeAllAnimations()
        historySkeleton.alpha = 1
        historySkeleton.isHidden = false
        chart.accessibilityElementsHidden = true
    }

    private func hideHistorySkeleton() {
        guard showingHistorySkeleton else { return }
        showingHistorySkeleton = false
        historySkeleton.accessibilityElementsHidden = true
        let finish = { [weak self] in
            guard let self, !self.showingHistorySkeleton else { return }
            self.historySkeleton.isHidden = true
            self.historySkeleton.alpha = 1
            self.historySkeleton.accessibilityElementsHidden = false
            self.chart.accessibilityElementsHidden = self.chart.isHidden
            self.emptyState.accessibilityElementsHidden = self.emptyState.isHidden
        }
        guard view.window != nil else { finish(); return }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
            self.historySkeleton.alpha = 0
        } completion: { _ in finish() }
    }

    /// Space between the titled sections at the bottom of the page.
    private static let sectionGap: CGFloat = 32

    private func makeOverviewActions() -> UIView {
        overviewStack.axis = .vertical
        overviewStack.spacing = Self.sectionGap
        overviewErrorLabel.font = .preferredFont(forTextStyle: .caption1)
        overviewErrorLabel.textColor = .secondaryLabel
        var retry = UIButton.Configuration.plain()
        retry.title = AppLanguage.text("Retry")
        retry.image = UIImage(systemName: "arrow.clockwise")
        retry.imagePadding = 4
        retry.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption1)
        retry.baseForegroundColor = Theme.sgymAccent
        retry.contentInsets = .zero
        retry.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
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
        (parent as? ExercisePagerViewController)?.attach(contentScroll: scroll)
        pollingPartner?.startPolling()
        Task { await self.attachPartnerIfLinked() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setReordering.cancel()
        partnerEditors.forEach { $0.stopPolling() }
    }

    // MARK: - Workout together

    /// Shows "You | Sasha | Max" above the sets when this workout is linked.
    /// Usually the link is already cached and the switch is laid out before
    /// the page appears; a link found later fades in. When someone joins or
    /// leaves, the switch is rebuilt with the new people.
    private func attachPartnerIfLinked() async {
        guard let link = await store.checkPartnerLink(), link.sessionId == store.session?.id else {
            partnerEditors.forEach(loadPartnerHistory)
            return
        }
        if !partnerEditors.isEmpty {
            let shown = partnerEditors.map(\.partner.userId)
            if shown == link.partnerIds || partnerEditors.contains(where: { $0.endedText == nil }) && Set(link.partnerIds).isSubset(of: shown) {
                partnerEditors.forEach(loadPartnerHistory)
                return
            }
            detachPartners()
        }
        attachPartner(link, animated: view.window != nil)
        partnerEditors.forEach(loadPartnerHistory)
    }

    private func attachPartner(_ link: GymStore.PartnerLink, animated: Bool) {
        guard partnerEditors.isEmpty, !link.partners.isEmpty, let setsView,
              let headerIndex = stack.arrangedSubviews.firstIndex(of: setsView).map({ $0 - 1 }), headerIndex >= 0 else { return }
        let header = stack.arrangedSubviews[headerIndex]
        let editors = link.partners.map { partner in
            PartnerSetsEditor(store: store, ownSessionId: link.sessionId, partner: partner.person, exerciseId: exerciseId, kind: kind,
                              friend: partner.exercises.first { $0.exerciseId == exerciseId }, addTitle: "Add set for \(partner.person.firstName)")
        }
        for editor in editors {
            editor.host = self
            editor.onChange = { [weak self] in self?.updatePartnerUI() }
            editor.column.onShortcutBarChanged = { [weak self] bar, visible in self?.setShortcutBar(bar, visible: visible) }
            // The polling editor's state refreshes every partner's sets and count.
            editor.onFetched = { [weak self, weak editor] state, fetchedAt in
                self?.partnerEditors.forEach { if $0 !== editor { $0.apply(state, fetchedAt: fetchedAt) } }
            }
            editor.render()
            editor.column.stack.isHidden = true
        }
        let picker = PartnerSidePicker(me: link.me, partners: link.partners.map(\.person))
        picker.addAction(UIAction { [weak self] _ in self?.switchPartnerSide() }, for: .valueChanged)
        partnerEditors = editors
        shownPartnerIndex = nil
        sidePicker = picker
        UIView.performWithoutAnimation {
            stack.insertArrangedSubview(picker, at: headerIndex + 1)
            var after: UIView = setsView
            for editor in editors {
                let index = (stack.arrangedSubviews.firstIndex(of: after) ?? headerIndex + 2) + 1
                stack.insertArrangedSubview(editor.column.stack, at: index)
                stack.setCustomSpacing(15 + 12, after: editor.column.stack)
                after = editor.column.stack
            }
            stack.setCustomSpacing(15 + 4, after: header)
            stack.setCustomSpacing(15 + 12, after: picker)
        }
        updatePartnerUI()
        if view.window != nil { pollingPartner?.startPolling() }
        guard animated else { return }
        // Found after the page appeared: the page makes room, then the
        // switch fades in. Nothing slides in from elsewhere.
        picker.alpha = 0
        UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.stack.layoutIfNeeded()
        } completion: { _ in
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { picker.alpha = 1 }
        }
    }

    /// Removes the switch and partners' columns, back to your own sets, so
    /// a changed group can be laid out again.
    private func detachPartners() {
        if showsPartner, let picker = sidePicker {
            picker.select(0, animated: false)
            switchPartnerSide()
        }
        partnerEditors.forEach { $0.stopPolling(); $0.column.stack.removeFromSuperview() }
        sidePicker?.removeFromSuperview()
        partnerEditors = []
        shownPartnerIndex = nil
        sidePicker = nil
        if let setsView { setsView.isHidden = false }
        (parent as? ExercisePagerViewController)?.updateRefreshButton()
    }

    /// The editor that polls while the page is shown: the selected partner,
    /// as with one partner. Its state also refreshes the other partners' counts.
    private var pollingPartner: PartnerSetsEditor? { partnerEditor }

    /// Fetched when the page appears, so switching sides never waits.
    private func loadPartnerHistory(_ editor: PartnerSetsEditor) {
        let userId = editor.partner.userId
        guard partnerHistories[userId] == nil, !loadingPartnerHistories.contains(userId) else { return }
        loadingPartnerHistories.insert(userId)
        Task {
            let loaded = (try? await store.loadHistory(exerciseId, linkedSessionId: editor.ownSessionId, linkedUserId: userId)) ?? []
            partnerHistories[userId] = loaded
            loadingPartnerHistories.remove(userId)
            if partnerEditor === editor { swapPage { self.setShownHistory(loaded) } }
        }
    }

    /// Whether this page shows a linked partner, for the header's refresh button.
    var isLinked: Bool { partnerEditors.contains { $0.endedText == nil } }

    /// The header's refresh: everyone's sets, straight from SGym.
    func refreshLinkedWorkout() async {
        rows.values.forEach { $0.flushSave() }
        async let own: Void = store.refreshSession()
        for editor in partnerEditors { await editor.reload() }
        await own
    }

    private func updatePartnerUI() {
        (parent as? ExercisePagerViewController)?.updateRefreshButton()
        guard let picker = sidePicker, !partnerEditors.isEmpty else { return }
        if partnerEditors.allSatisfy({ $0.endedText != nil }) {
            // The link ended: back to your own sets only.
            if showsPartner { picker.select(0, animated: false); switchPartnerSide() }
            picker.isHidden = true
            return
        }
        // Someone finished or left: their tab can't be chosen any more.
        for (index, editor) in partnerEditors.enumerated() {
            picker.setEnabled(editor.endedText == nil, forSegmentAt: index + 1)
        }
        if let editor = partnerEditor, editor.endedText != nil {
            picker.select(0, animated: false)
            switchPartnerSide()
        }
        let own = store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0
        picker.setCounts([own] + partnerEditors.map(\.sets.count))
        if showsPartner {
            syncChartCurrent()
            updateEmptyState(currentSets: own)
        }
    }

    private func switchPartnerSide() {
        guard let picker = sidePicker, !partnerEditors.isEmpty else { return }
        let segment = picker.selectedSegmentIndex
        let next: Int? = segment > 0 && partnerEditors.indices.contains(segment - 1) ? segment - 1 : nil
        guard next != shownPartnerIndex else { return }
        let outgoingEditor = partnerEditor
        view.endEditing(true)
        rows.values.forEach { $0.flushSave() }
        partnerEditors.forEach { $0.column.flush() }
        shownPartnerIndex = next
        UISelectionFeedbackGenerator().selectionChanged()
        partnerEditors.forEach { $0.stopPolling() }
        if view.window != nil { pollingPartner?.startPolling() }
        let incomingEditor = partnerEditor
        guard let incoming = incomingEditor?.column.stack ?? setsView,
              let outgoing = outgoingEditor?.column.stack ?? setsView else { return }
        let shown: [HistorySession]? = incomingEditor != nil ? partnerHistory : (historyLoaded ? history : nil)
        if let incomingEditor, partnerHistory == nil { loadPartnerHistory(incomingEditor) }
        swapPage {
            outgoing.isHidden = true
            incoming.isHidden = false
            self.setPreviouslyTitle(partner: incomingEditor != nil)
            self.syncChartCurrent()
            if let shown { self.setShownHistory(shown) }
            else { self.chart.isLoading = true; self.showHistorySkeleton() }
        }
    }

    /// Switching sides crossfades everything below the switch in place:
    /// the old page is snapshotted, the changes land in one settled layout
    /// pass, and the snapshot fades out while the new content fades in. The
    /// title and switch never move. 240 ms ease-out; 150 ms with Reduce Motion.
    private func swapPage(_ changes: () -> Void) {
        let reduce = UIAccessibility.isReduceMotionEnabled
        UIView.performWithoutAnimation { view.layoutIfNeeded() }
        guard let picker = sidePicker, let pickerIndex = stack.arrangedSubviews.firstIndex(of: picker), view.window != nil else {
            UIView.performWithoutAnimation { changes(); view.layoutIfNeeded() }
            return
        }
        let top = max(picker.convert(picker.bounds, to: scroll).maxY + 1, scroll.contentOffset.y)
        let bottom = scroll.contentOffset.y + scroll.bounds.height
        var snapshot: UIView?
        if bottom > top {
            let rect = CGRect(x: 0, y: top, width: scroll.bounds.width, height: bottom - top)
            snapshot = scroll.resizableSnapshotView(from: rect, afterScreenUpdates: false, withCapInsets: .zero)
            snapshot?.frame = rect
            snapshot.map(scroll.addSubview)
        }
        let below = stack.arrangedSubviews.suffix(from: pickerIndex + 1)
        UIView.performWithoutAnimation {
            changes()
            below.forEach { $0.alpha = 0 }
            view.layoutIfNeeded()
        }
        UIView.animate(withDuration: reduce ? 0.15 : 0.24, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            below.forEach { $0.alpha = 1 }
            snapshot?.alpha = 0
        } completion: { _ in
            snapshot?.removeFromSuperview()
        }
    }

    private func setPreviouslyTitle(partner: Bool) {
        previouslyTitle?.text = partner ? partnerEditor.map { "\($0.partner.firstName)’s previous" } ?? AppLanguage.text("Previously") : AppLanguage.text("Previously")
    }

    /// The chart's "today" bar belongs to whoever's side is showing: their
    /// sets this workout, after their own history.
    private func syncChartCurrent() {
        let shown = showsPartner ? partnerEditor?.sets : store.session?.exercise(sessionExerciseId)?.loggedSets
        chart.setCurrent((shown ?? []).map(\.historySet))
    }

    private func setShownHistory(_ sessions: [HistorySession]) {
        chart.isLoading = false
        syncChartCurrent()
        chart.setHistory(sessions, kind: kind)
        entries.setSessions(sessions, kind: kind)
        updateEmptyState(currentSets: store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0, slides: false)
        hideHistorySkeleton()
    }

    // MARK: - History

    @discardableResult
    private func refreshHistory() -> Task<Void, Never> {
        if let historyTask { return historyTask }
        let task = Task { [weak self] in
            await self?.loadHistory()
            self?.historyTask = nil
        }
        historyTask = task
        return task
    }

    private func loadHistory() async {
        do {
            let history = try await store.loadHistory(exerciseId)
            apply(history: history)
        } catch {
            if !historyLoaded, history.isEmpty {
                chart.isLoading = false
                historyError.text = AppLanguage.text("Could not load previous sets.")
                historyError.isHidden = false
                chartContainer.isHidden = chart.isEmpty
                chart.axisControl.isHidden = chart.isEmpty
                hideHistorySkeleton()
            }
        }
    }

    /// The first history to land on a page already on screen eases in. The
    /// page is laid out in its final shape at once; rows that were already
    /// there slide from their old spot, and new ones fade up into place.
    /// Nothing grows from a corner.
    private func apply(history: [HistorySession]) {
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
        var views = setsStack.arrangedSubviews + [addSetButton, recommendContainer]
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

    private func applyNow(history: [HistorySession]) {
        self.history = history
        historyLoaded = true
        historyError.isHidden = true
        if !showsPartner {
            chart.isLoading = false
            chart.setHistory(history, kind: kind)
            entries.setSessions(history, kind: kind)
        }
        historySuggestions = SetSuggestions.suggest(sessions: history)
        rows.values.forEach { $0.setHistory(history) }
        draftRow?.setHistory(history)
        updatePercentileChip()
        resetRecords()
        renderSets()
        if !showsPartner { hideHistorySkeleton() }
        openRecommendationsIfDue()
    }

    /// New earlier-session benchmark. Sets already logged count as seen, so
    /// opening a page never celebrates an old record.
    private func resetRecords() {
        records = PersonalRecords(history: history)
        recordValues = [:]
        recordResults = [:]
        checkRecords(store.session?.exercise(sessionExerciseId)?.loggedSets ?? [], celebrates: false)
    }

    /// Celebrates a logged or edited set that beats earlier sessions.
    private func checkRecords(_ logged: [SessionSet], celebrates: Bool = true) {
        guard var records, records.hasBenchmark else { return }
        let ids = Set(logged.map(\.id))
        for id in recordValues.keys where !ids.contains(id) {
            recordValues[id] = nil
            recordResults[id] = nil
            records.forget(id)
        }
        var shown: PersonalRecords.Result?
        for set in logged where set.metrics.kind == "strength" {
            let values = set.historySet
            guard recordValues[set.id] != values else { continue }
            recordValues[set.id] = values
            guard let result = records.evaluate(setId: set.id, weight: values.weight, reps: Int(values.reps.rounded())),
                  result.feedback != .none else {
                recordResults[set.id] = nil
                continue
            }
            recordResults[set.id] = result
            if shown?.feedback != .celebrate { shown = result }
        }
        self.records = records
        guard celebrates, let shown, view.window != nil else { return }
        if shown.feedback == .celebrate {
            store.notePersonalRecord(name)
            PersonalRecordToast.show(title: shown.title, message: shown.message, in: view.window)
        } else {
            PersonalRecordToast.update(title: shown.title, message: shown.message)
        }
    }

    private func updateEmptyState(currentSets: Int, slides: Bool = true) {
        let empty: Bool
        if showsPartner, let editor = partnerEditor {
            // The partner's side: their history and sets.
            empty = (partnerHistory?.isEmpty ?? false) && editor.sets.isEmpty
        } else {
            empty = historyLoaded && history.isEmpty && currentSets == 0
        }
        let failed = !showsPartner && !historyLoaded && !historyError.isHidden && chart.isEmpty
        let changed = chart.isHidden != empty
        chartContainer.isHidden = failed
        // Both states share one layout footprint. Swapping them must not snap
        // the muscle map up or down while the set editor is also animating.
        emptyState.isHidden = !empty
        chart.isHidden = empty
        emptyState.accessibilityElementsHidden = !empty || showingHistorySkeleton
        chart.accessibilityElementsHidden = empty || showingHistorySkeleton
        chart.isUserInteractionEnabled = !empty
        if changed, slides, !showingHistorySkeleton, view.window != nil, !UIAccessibility.isReduceMotionEnabled {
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
        updatePartnerUI()
        let count = store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0
        if let base = pendingAcceptBase, count > base {
            pendingAcceptBase = nil
            insertAcceptedSet()
        } else {
            renderSets()
        }
        openRecommendationsIfDue()
    }

    /// Sets after which this exercise counts as done: the server's count when
    /// its suggestions are for this exercise, else the usual count from this
    /// exercise's own history (so it works offline and before the server answers).
    private var usualSetCount: Int? {
        if let next = store.nextExercises, next.anchorExerciseId == exerciseId { return next.anchorUsualSets }
        return SetSuggestions.usualSetCount(sessions: history)
    }

    private var loggedSetCount: Int {
        store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0
    }

    /// This exercise has its usual number of logged sets.
    private var usualSetsDone: Bool {
        guard store.session != nil, let usual = usualSetCount, usual > 0 else { return false }
        return loggedSetCount >= usual
    }

    /// Opens "Recommended next" when the set that reaches the usual count is
    /// logged (on any exercise), or when the page opens on the workout's last
    /// exercise and it already has them.
    private func openRecommendationsIfDue() {
        let done = usualSetsDone
        let wasDone = usualSetsWereDone
        let count = loggedSetCount
        let addedSet = setCountWhenChecked.map { count > $0 } ?? false
        usualSetsWereDone = done
        setCountWhenChecked = count
        if !done {
            // Below the usual count again: reaching it later opens them once more.
            Self.dismissedRecommendations.remove(sessionExerciseId)
            return
        }
        let isLast = store.session?.exercises.last?.exerciseId == exerciseId
        guard wasDone != true, addedSet || isLast, !isBrowsing, recommendContainer.superview != nil,
              !Self.dismissedRecommendations.contains(sessionExerciseId),
              !NextExerciseSettings.isOff, !NextExerciseSettings.isHidden(forSession: store.session?.id) else { return }
        if recommendationsExpanded { return }
        // After the logged set's own transition settles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, !self.recommendationsExpanded, self.usualSetsDone,
                  !Self.dismissedRecommendations.contains(self.sessionExerciseId) else { return }
            self.showRecommendations()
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
        SetRowView.animate {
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
        fade.duration = SetRowView.reducedMotionFade
        stack.layer.add(fade, forKey: "reducedMotion")
    }

    private func renderSets() {
        guard let exercise = store.session?.exercise(sessionExerciseId) else { return }
        let logged = exercise.loggedSets
        suggestions = activePlannedSuggestions ?? historySuggestions
        syncChartCurrent()
        updateEmptyState(currentSets: logged.count)
        checkRecords(logged)
        if usesRulers {
            syncRows(logged)
            nextIndex = nextSuggestion(logged: logged)
            let visibleCount = logged.filter { !removingSetIDs.contains($0.id) }.count
            syncDraft(loggedCount: visibleCount)
            syncEmptyRemove(visibleCount: visibleCount)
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
    private func animateArrival(of row: SetRowView) {
        if let chip = pendingCopyChip {
            pendingCopyChip = nil
            morphCopyChip(chip, into: row)
            return
        }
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

    private func nextSuggestion(logged: [SessionSet]) -> Int? {
        if activePlannedSuggestions != nil {
            return suggestions.isEmpty ? nil : 0
        }
        // An accepted suggestion counts as done even when its values were edited.
        acceptedSuggestions = acceptedSuggestions.filter { $0.value < logged.count }
        return SetSuggestions.nextIndex(
            in: suggestions,
            logged: logged.map(\.historySet),
            acceptedIndices: Set(acceptedSuggestions.keys)
        )
    }

    /// SGym's draft row: the next suggested set, ready to accept.
    private func syncDraft(loggedCount: Int) {
        let suggestion = (suggestionsEnabled || activePlannedSuggestions?.first?.suggestionId != nil) && !rejectingSuggestion
            ? nextIndex.flatMap { suggestions.indices.contains($0) ? suggestions[$0] : nil }
            : nil
        guard let suggestion, suggestion.kind == "strength" else {
            if let draftRow, !draftRow.isHidden {
                draftRow.setExpanded(false, animated: false)
                draftRow.isHidden = true
            }
            draftSuggestion = nil
            return
        }
        let row: SetRowView
        if let draftRow {
            row = draftRow
        } else {
            row = makeDraftRow()
            draftRow = row
        }
        // Coming back on an open page (e.g. after the last set is deleted):
        // it eases in instead of popping into place.
        let eases = (row.isHidden || row.superview == nil) && view.window != nil
            && !UIAccessibility.isReduceMotionEnabled && pendingAcceptBase == nil
        // Keep the user's ruler edits until the suggestion itself changes.
        if suggestion != draftSuggestion || (!row.isExpanded && !row.hasUnacceptedEdit) {
            row.update(set: HistorySet(kind: "strength", reps: Double(max(1, suggestion.reps)), weight: suggestion.weight), number: loggedCount + 1)
        } else {
            row.update(set: row.set, number: loggedCount + 1)
        }
        // A new suggestion, or one coming back, gets the light once.
        if suggestion != draftSuggestion || row.isHidden { row.flashSuggestion() }
        draftSuggestion = suggestion
        guard eases else {
            row.isHidden = false
            row.alpha = 1
            if setsStack.arrangedSubviews.last !== row {
                setsStack.addArrangedSubview(row)
            }
            setsStack.isHidden = false
            return
        }
        easeInDraft(row)
    }

    /// Opens the draft row's space smoothly, then blurs the row into focus.
    private func easeInDraft(_ row: SetRowView) {
        UIView.performWithoutAnimation {
            if setsStack.arrangedSubviews.last !== row {
                setsStack.addArrangedSubview(row)
            }
            row.prepareBlurIn()
            if setsStack.isHidden {
                // Start the reappearing stack from no height at Add set.
                setsStack.frame = CGRect(x: setsStack.frame.minX, y: addSetButton.frame.minY,
                                         width: setsStack.superview?.bounds.width ?? setsStack.frame.width, height: 0)
            }
        }
        let open = {
            row.isHidden = false
            self.setsStack.isHidden = false
            self.view.layoutIfNeeded()
        }
        if pendingCopyChip != nil && arrivingRow != nil {
            // The copy arrival lays out both new rows together.
            row.isHidden = false
            setsStack.isHidden = false
        } else if UIView.inheritedAnimationDuration > 0 {
            open()
        } else {
            view.layoutIfNeeded()
            UIView.animate(springDuration: 0.45, bounce: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: open)
        }
        DispatchQueue.main.async { [weak self, weak row] in
            guard let self, let row, !row.isHidden, self.draftRow === row else { return }
            row.blurIn(delay: 0.08)
        }
    }

    private func makeDraftRow() -> SetRowView {
        let row = SetRowView(setId: "draft", set: HistorySet(kind: "strength", reps: 8, weight: 0), number: 1, suggested: true)
        row.exerciseType = exerciseType
        row.exerciseId = exerciseId
        row.onShortcutBarChanged = { [weak self] bar, visible in self?.setShortcutBar(bar, visible: visible) }
        row.setHistory(history)
        row.onDuplicate = { [weak self, weak row] in
            guard let self, let row else { return }
            self.acceptDraft(row.set)
        }
        // Editing the suggestion's reps or weight accepts it. The new set's
        // editor stays open so the edit carries on there.
        row.onSave = { [weak self, weak row] reps, weight in
            guard let self, let row else { return }
            self.acceptDraft(HistorySet(kind: "strength", reps: reps, weight: weight), edited: true, keepsEditorOpen: row.isExpanded)
        }
        row.onRemove = { [weak self] in self?.dismissDraft() }
        row.onExpansionRequested = { [weak self, weak row] expanded in
            guard let self, let row else { return }
            self.view.endEditing(true)
            self.changeExpansion(of: row, expanded: expanded)
        }
        return row
    }

    private func acceptDraft(_ set: HistorySet, edited: Bool = false, keepsEditorOpen: Bool = false) {
        if !edited { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        if let nextIndex {
            acceptedSuggestions[nextIndex] = store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0
        }
        expandsNextNewRow = keepsEditorOpen
        // The draft's editor folds away inside the insert transition.
        pendingAcceptBase = store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0
        store.startBreak()
        let suggestionId = draftSuggestion?.suggestionId
        draftRow?.prepareForNextSuggestion()
        draftSuggestion = nil
        if suggestionId == nil {
            let source = !contextualSuggestionsRequested && store.plannedSuggestions[exerciseId] != nil ? "planned" : "history"
            Analytics.track(.setSuggestionAccepted, properties: ["source": source, "kind": kind, "edited": edited])
        }
        Task { await self.save(kind: "strength", reps: set.reps, load: set.weight, suggestionId: suggestionId) }
    }

    /// Reject only the suggested set. Exercise removal has its own bottom action.
    private func dismissDraft() {
        guard !rejectingSuggestion else { return }
        beginSuggestionDissolve(draftRow)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        if let suggestionId = draftSuggestion?.suggestionId {
            dismissLiveSetSuggestion(suggestionId)
        } else if !contextualSuggestionsRequested, store.plannedSuggestions[exerciseId] != nil {
            store.consumePlannedSuggestion(exerciseId)
        } else { suggestionsEnabled = false }
        animateLayout { self.renderSets() }
    }

    private func dismissLiveSetSuggestion(_ suggestionId: String) {
        Task {
            do {
                try await store.resolveLiveSetSuggestion(suggestionId, sessionExerciseId: sessionExerciseId)
            } catch {
                showError("Couldn't dismiss the set suggestion", error)
            }
        }
    }

    private func beginSuggestionDissolve(_ row: UIView?) {
        view.layoutIfNeeded()
        guard let row, !row.isHidden, ParticleDissolve.run(view: row) else { return }
        rejectingSuggestion = true
        // Keep the next planned suggestion from appearing beneath the outgoing
        // particles. The exercise and its logged sets are left untouched.
        DispatchQueue.main.asyncAfter(deadline: .now() + ParticleDissolve.duration) { [weak self] in
            guard let self else { return }
            self.rejectingSuggestion = false
            self.animateLayout { self.renderSets() }
        }
    }

    private func removeExercise() {
        guard store.session?.exercise(sessionExerciseId) != nil else { return }
        if let onRemoveFromWorkout {
            onRemoveFromWorkout()
            return
        }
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
            SetRowView.animate {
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
        var suggestionId: String?
        if let draftRow, !draftRow.isHidden {
            draftRow.prepareForNextSuggestion()
            reps = max(1, draftRow.set.reps)
            load = draftRow.set.weight
            suggestionId = draftSuggestion?.suggestionId
            if let nextIndex, activePlannedSuggestions == nil {
                acceptedSuggestions[nextIndex] = logged.count
            }
            draftSuggestion = nil
            if suggestionId == nil {
                let source = !contextualSuggestionsRequested && store.plannedSuggestions[exerciseId] != nil ? "planned" : "history"
                Analytics.track(.setSuggestionAccepted, properties: ["source": source, "kind": kind, "edited": false])
            }
        } else if let last = logged.last?.historySet {
            reps = max(1, last.reps)
            load = last.weight
        } else if let first = history.first?.sets.first {
            reps = max(1, first.reps)
            load = first.weight
        }
        expandsNextNewRow = true
        store.startBreak()
        Task { await self.save(kind: self.kind, reps: reps, load: load, suggestionId: suggestionId) }
    }

    /// A set held in "Previously" and lifted out as a chip. Holding alone
    /// adds nothing: a round glass + appears beside the chip, and sliding
    /// sideways toward it fills a ring around it. A full ring adds the set;
    /// letting go before that drops the chip back.
    private struct CopyDrag {
        let set: HistorySet
        let chip: UIView
        let plus: CopyPlusView
        let restore: () -> Void
        /// Where the chip was lifted, in window coordinates.
        let origin: CGPoint
        /// Where the finger was when the chip lifted.
        let start: CGPoint
        /// How far right the finger slides to fill the ring.
        let distance: CGFloat
        var done = false
    }
    private var copyDrag: CopyDrag?
    /// How far the finger slides to fill the ring.
    private static let copySlideDistance: CGFloat = 90

    private func beginCopyDrag(_ set: HistorySet, chip: UIView, press: UILongPressGestureRecognizer, restore: @escaping () -> Void) {
        guard let window = chip.window else {
            chip.removeFromSuperview()
            restore()
            return
        }
        if let old = copyDrag { cancelCopyDrag(old) }
        let size = CopyPlusView.size
        let gap: CGFloat = 8
        let half = chip.bounds.width * PreviousEntriesListView.liftedChipTransform.a / 2
        // The + is always to the right, so the slide is always rightward.
        // Near the right edge the chip shifts left on lift to make room.
        let maxX = window.bounds.width - 12 - size - gap - half
        let lifted = chip.center
        if chip.center.x > maxX {
            let shifted = CGPoint(x: max(maxX, half + 12), y: chip.center.y)
            if UIAccessibility.isReduceMotionEnabled {
                chip.center = shifted
            } else {
                UIView.animate(springDuration: 0.3, bounce: 0.15, options: [.allowUserInteraction, .beginFromCurrentState]) {
                    chip.center = shifted
                }
            }
        }
        let plus = CopyPlusView()
        plus.center = CGPoint(x: chip.center.x + half + gap + size / 2, y: chip.center.y)
        window.addSubview(plus)
        plus.appear()
        let start = press.location(in: window)
        // Fill over the usual distance, or over the room left for the finger.
        let distance = min(Self.copySlideDistance, max(44, window.bounds.width - 12 - start.x))
        copyDrag = CopyDrag(set: set, chip: chip, plus: plus, restore: restore, origin: lifted,
                            start: start, distance: distance)
        press.addTarget(self, action: #selector(copyDragMoved(_:)))
    }

    @objc private func copyDragMoved(_ press: UILongPressGestureRecognizer) {
        guard var drag = copyDrag, let window = drag.chip.window else {
            press.removeTarget(self, action: #selector(copyDragMoved(_:)))
            return
        }
        switch press.state {
        case .changed:
            guard !drag.done else { return }
            let slide = press.location(in: window).x - drag.start.x
            let progress = min(max(slide / drag.distance, 0), 1)
            drag.plus.setProgress(progress)
            if progress >= 1 {
                drag.done = true
                copyDrag = drag
                completeCopyDrag(drag)
                return
            }
            copyDrag = drag
        case .ended, .cancelled, .failed:
            press.removeTarget(self, action: #selector(copyDragMoved(_:)))
            if !drag.done { cancelCopyDrag(drag) }
            copyDrag = nil
        default:
            break
        }
    }

    /// The ring filled: a check and a firm tap, the + folds into the chip,
    /// and the chip travels into the sets and grows into the new set's row
    /// (see `morphCopyChip`).
    private func completeCopyDrag(_ drag: CopyDrag) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        drag.plus.confirm()
        let chip = UIAccessibility.isReduceMotionEnabled ? nil : drag.chip as? CopyChipView
        pendingCopyChip = chip
        logCopied(drag.set)
        let plus = drag.plus
        UIView.animate(withDuration: 0.24, delay: 0.16, options: [.curveEaseIn]) {
            plus.center = drag.chip.center
            plus.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
            plus.alpha = 0
        } completion: { _ in plus.removeFromSuperview() }
        drag.restore()
        // If the new row never shows up here (the save failed, or the page
        // went away), don't leave the chip floating.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, let chip, self.pendingCopyChip === chip else { return }
            self.pendingCopyChip = nil
            chip.blurOut(duration: 0.24) { chip.removeFromSuperview() }
        }
        if chip == nil {
            drag.chip.blurOut(duration: 0.24) { drag.chip.removeFromSuperview() }
        }
    }

    /// A chip on its way into the sets, waiting for its new row.
    private var pendingCopyChip: CopyChipView?

    /// Carry the actual row artwork into place so revealing the controls at
    /// the end doesn't change the card, its typography, or the button positions.
    func morphCopyChip(_ chip: CopyChipView, into row: SetRowView) {
        guard let window = chip.window else {
            chip.removeFromSuperview()
            return
        }
        let presented = chip.layer.presentation() ?? chip.layer
        let center = window.convert(presented.position, to: scroll)
        let transform = presented.affineTransform()
        let opacity = CGFloat(presented.opacity)
        chip.layer.removeAllAnimations()
        scroll.addSubview(chip)
        chip.transform = transform
        chip.center = center
        chip.alpha = opacity

        // Start opening the space right away, then let Add set and the
        // sections below ease into place as the copied row lands.
        UIView.animate(withDuration: 0.34, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
            self.view.layoutIfNeeded()
            self.revealEditor(row)
        }

        guard let arrival = row.copyArrivalArtwork() else {
            chip.removeFromSuperview()
            return
        }
        row.alpha = 0
        let target = row.convert(row.bounds, to: scroll)
        let artwork = UIImageView(image: arrival.image)
        artwork.isAccessibilityElement = false
        artwork.isUserInteractionEnabled = false
        artwork.frame = target
        let sourceValues = chip.content.convert(chip.content.bounds, to: scroll)
        let scale = transform.a / CopyChipView.rowScale
        // Align the values before fading between them. The artwork gets its
        // final spacing and shape while the chip is still moving.
        artwork.transform = CGAffineTransform(scaleX: scale, y: scale)
        artwork.center = CGPoint(
            x: sourceValues.midX + (row.bounds.midX - arrival.values.midX) * scale,
            y: sourceValues.midY + (row.bounds.midY - arrival.values.midY) * scale
        )
        artwork.alpha = 0
        scroll.addSubview(artwork)
        let destination = CGPoint(x: target.midX, y: target.midY)
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]) {
            chip.center = CGPoint(x: target.minX + arrival.values.midX, y: target.minY + arrival.values.midY)
            chip.transform = CGAffineTransform(scaleX: CopyChipView.rowScale, y: CopyChipView.rowScale)
            artwork.center = destination
            artwork.transform = .identity
        } completion: { _ in
            UIView.performWithoutAnimation {
                row.alpha = 1
                artwork.removeFromSuperview()
                chip.removeFromSuperview()
            }
        }
        UIView.animate(withDuration: 0.18, delay: 0.02, options: [.curveEaseInOut, .allowUserInteraction]) {
            artwork.alpha = 1
            chip.alpha = 0
        }
    }

    /// Let go before the ring filled: the ring drains, the chip settles back
    /// into its row and both fade.
    private func cancelCopyDrag(_ drag: CopyDrag) {
        let chip = drag.chip
        let plus = drag.plus
        guard !UIAccessibility.isReduceMotionEnabled else {
            chip.removeFromSuperview()
            plus.removeFromSuperview()
            drag.restore()
            return
        }
        plus.setProgress(0, animated: true)
        UIView.animate(withDuration: 0.18, delay: 0.05, options: [.curveEaseIn]) {
            plus.alpha = 0
            plus.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        } completion: { _ in plus.removeFromSuperview() }
        UIView.animate(springDuration: 0.32, bounce: 0.15, options: [.beginFromCurrentState]) {
            chip.center = drag.origin
            chip.transform = .identity
        } completion: { _ in
            drag.restore()
            UIView.animate(withDuration: 0.15) { chip.alpha = 0 } completion: { _ in chip.removeFromSuperview() }
        }
    }

    /// VoiceOver's "Add … to this workout" action: logs the set straight away.
    private func copyPrevious(_ set: HistorySet, chip: UIView?, restore: @escaping () -> Void) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        chip?.removeFromSuperview()
        restore()
        logCopied(set)
    }

    /// Logs a set from "Previously" as a new set. Its rulers stay closed.
    private func logCopied(_ set: HistorySet) {
        if showsPartner {
            partnerEditor?.add(previous: set)
            return
        }
        rows.values.forEach { $0.flushSave() }
        store.startBreak()
        let reps = usesRulers ? max(1, set.reps) : set.reps
        Task { await self.save(kind: self.kind, reps: reps, load: set.weight) }
    }

    /// Keeps one `SetRowView` per logged set so an open editor survives store refreshes.
    func syncRows(_ logged: [SessionSet], opensNewRow: Bool = false) {
        guard !setReordering.isDragging else { return }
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
        var added: SetRowView?
        var newCount = 0
        for (index, set) in visible.enumerated() {
            let isNew = rows[set.id] == nil
            if isNew { newCount += 1 }
            let row = rows[set.id] ?? makeRow(set, number: index + 1)
            row.allowsReordering = visible.count > 1 && !isBrowsing && !showsPartner && removingSetIDs.isEmpty && collapsingSetIDs.isEmpty
            let id = set.id
            row.setMoveActions(
                up: row.allowsReordering && index > 0 ? { [weak self] in self?.moveSet(id, by: -1) ?? false } : nil,
                down: row.allowsReordering && index < visible.count - 1 ? { [weak self] in self?.moveSet(id, by: 1) ?? false } : nil
            )
            row.update(set: set.historySet, number: index + 1)
            row.setRecord(records?.isRecord(set.id) ?? false, animated: !isNew)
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

    private func changeExpansion(of row: SetRowView, expanded: Bool) {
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
            SetRowView.animate(changes)
        }
    }

    private func moveSet(_ id: String, by offset: Int) -> Bool {
        guard rows[id]?.allowsReordering == true, !setReordering.isDragging, !isBrowsing, !showsPartner,
              removingSetIDs.isEmpty, collapsingSetIDs.isEmpty,
              let exercise = store.session?.exercise(sessionExerciseId) else { return false }
        var ids = exercise.loggedSets.map(\.id)
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return false }
        let destination = index + offset
        view.endEditing(true)
        ids.swapAt(index, destination)
        guard setReordering.onCommit?(ids) == true else { return false }
        renderSets()
        view.layoutIfNeeded()
        if let row = rows[id] {
            revealEditor(row)
            row.focusAfterMove(to: destination + 1)
        }
        return true
    }

    private func makeRow(_ set: SessionSet, number: Int) -> SetRowView {
        let row = SetRowView(setId: set.id, set: set.historySet, number: number)
        row.exerciseType = exerciseType
        row.exerciseId = exerciseId
        row.onShortcutBarChanged = { [weak self] bar, visible in self?.setShortcutBar(bar, visible: visible) }
        row.setHistory(history)
        let setId = set.id
        row.onSave = { [weak self] reps, weight in self?.update(setId, reps: reps, load: weight) }
        row.onDuplicate = { [weak self] in self?.duplicate(setId) }
        row.onRemove = { [weak self] in self?.remove(setId) }
        row.onReorder = { [weak self, weak row] phase, session in
            guard let self, let row else { return }
            self.setReordering.handle(phase, session: session, row: row)
        }
        row.onEditNote = { [weak self] in self?.editNote(setId) }
        row.onSwipeReveal = { [weak self, weak row] in
            self?.rows.values.filter { $0 !== row }.forEach { $0.closeSwipe() }
        }
        row.onReplayRecord = { [weak self] in
            guard let self, let result = self.recordResults[setId] else { return }
            PersonalRecordToast.show(title: result.title, message: result.message, in: self.view.window)
        }
        row.setNote(set.notes)
        row.onExpansionRequested = { [weak self, weak row] expanded in
            guard let self, let row else { return }
            self.view.endEditing(true)
            self.changeExpansion(of: row, expanded: expanded)
        }
        rows[set.id] = row
        return row
    }

    private func update(_ setId: String, reps: Double, load: Double, weightLb: Double = 0) {
        Task {
            do {
                try await store.updateSet(setId, sessionExerciseId: sessionExerciseId, kind: kind, reps: reps, load: load, weightLb: weightLb)
            } catch {
                showError("Couldn't update the set", error)
            }
        }
    }

    /// Shows a changed note; the rows below slide to make room.
    private func updateNote(of row: SetRowView, to note: String?) {
        guard row.note != SetRowView.shownNote(note) else { return }
        guard row.window != nil, !UIAccessibility.isReduceMotionEnabled else {
            row.setNote(note)
            return
        }
        view.layoutIfNeeded()
        row.setNote(note)
        SetRowView.animate { self.view.layoutIfNeeded() }
    }

    /// The timed row's counterpart of the lifting row's note update.
    private func updateNote(of row: TimedSetEditorView, to note: String?) {
        guard row.note != SetRowView.shownNote(note) else { return }
        guard row.window != nil, !UIAccessibility.isReduceMotionEnabled else {
            row.setNote(note)
            return
        }
        view.layoutIfNeeded()
        row.setNote(note)
        SetRowView.animate { self.view.layoutIfNeeded() }
    }

    private func editNote(_ setId: String) {
        let current = store.session?.exercise(sessionExerciseId)?.sets.first { $0.id == setId }?.notes
        let editor = SetNoteView.editor(note: current) { [weak self] text in
            self?.saveNote(setId, text)
        }
        present(editor, animated: true)
    }

    private func saveNote(_ setId: String, _ text: String) {
        Task {
            do {
                try await store.updateNotes(setId, sessionExerciseId: sessionExerciseId, notes: text)
            } catch {
                showError("Couldn't save the note", error)
            }
        }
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

    private func save(kind: String, reps: Double, load: Double, weightLb: Double = 0, suggestionId: String? = nil) async {
        // The set shows up at once; the save runs in the background, in order.
        view.endEditing(true)
        do {
            // The planned target is used up in the same local edit as the
            // set, not after the server answers: until then the next target
            // row would still show the one just logged.
            if let suggestionId {
                try await store.resolveLiveSetSuggestion(suggestionId, sessionExerciseId: sessionExerciseId, accepting: (kind, reps, load, weightLb))
            } else {
                try await store.log(sessionExerciseId: sessionExerciseId, kind: kind, reps: reps, load: load,
                                    weightLb: weightLb,
                                    consumingPlannedSuggestionOf: contextualSuggestionsRequested ? nil : exerciseId)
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
        let dissolving = ParticleDissolve.run(view: row)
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
            let addButton = usesRulers ? addSetButton : addTimedSetButton
            addButton.superview?.bringSubviewToFront(addButton)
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
    private func syncTimed(_ logged: [SessionSet]) {
        let mode = TimedSetEditorView.Mode(kind: kind)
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
            row.update(seconds: values.seconds, load: values.load, hasLoad: values.hasLoad, number: index + 1, weightLb: values.weightLb)
            row.setSuggestion(nil)
            row.isDraft = false
            row.canRemove = true
            updateNote(of: row, to: set.notes)
            if timedStack.arrangedSubviews.firstIndex(of: row) != index {
                timedStack.insertArrangedSubview(row, at: min(index, timedStack.arrangedSubviews.count))
            }
        }
        let suggestion = timedSuggestion(logged: visible)
        let needsDraft = !rejectingSuggestion && ((visible.isEmpty && !dismissedEmptyTimedDraft) || showsTimedDraft || timedDraftSaving || suggestion != nil)
        if needsDraft {
            let draft = timedRows[Self.timedDraftID] ?? makeTimedRow(
                id: Self.timedDraftID, mode: mode, number: visible.count + 1,
                values: suggestion.map { timedValues($0.set, planned: $0.planned) } ?? (0, mode == .hold ? 100 : 0, false, 0)
            )
            if suggestion?.set != timedPlannedSuggestion, let suggestion, !timedDraftSaving {
                let values = timedValues(suggestion.set, planned: suggestion.planned)
                draft.update(seconds: values.seconds, load: values.load, hasLoad: values.hasLoad, number: visible.count + 1, weightLb: values.weightLb)
            }
            timedPlannedSuggestion = suggestion?.set
            if !timedDraftSaving {
                draft.setSuggestion(suggestion.map { AppLanguage.text($0.planned ? "Planned" : "Suggested from last time") })
            }
            draft.isDraft = true
            draft.canRemove = true
            if timedStack.arrangedSubviews.last !== draft {
                timedStack.addArrangedSubview(draft)
            }
        } else if let draft = timedRows[Self.timedDraftID] {
            draft.removeFromSuperview()
            timedRows[Self.timedDraftID] = nil
            timedPlannedSuggestion = nil
        }
        timedStack.isHidden = timedStack.arrangedSubviews.isEmpty
    }

    /// The next timed set to suggest: the plan's next target, else the next
    /// set from recent workouts, like a lifting exercise's draft row.
    private func timedSuggestion(logged: [SessionSet]) -> (set: SuggestedSet, planned: Bool)? {
        if let planned = activePlannedSuggestions {
            nextIndex = nil
            return planned.first.map { ($0, true) }
        }
        guard suggestionsEnabled else {
            nextIndex = nil
            return nil
        }
        nextIndex = nextSuggestion(logged: logged)
        guard let nextIndex, suggestions.indices.contains(nextIndex), suggestions[nextIndex].kind == kind else { return nil }
        return (suggestions[nextIndex], false)
    }

    /// A suggested timed set as editor values. Planned holds have no quality,
    /// so they start at 100%.
    private func timedValues(_ suggestion: SuggestedSet, planned: Bool) -> (seconds: Int, load: Double, hasLoad: Bool, weightLb: Double) {
        let seconds = Int(((suggestion.duration ?? Double(suggestion.reps)) * (kind == "holds" ? 1 : 60)).rounded())
        if kind == "holds" {
            return (seconds, !planned && suggestion.weight > 0 ? suggestion.weight : 100, true, suggestion.weightLb ?? 0)
        }
        return (seconds, suggestion.weight, suggestion.weight > 0, 0)
    }

    private static func timedValues(_ metrics: SetMetrics, mode: TimedSetEditorView.Mode) -> (seconds: Int, load: Double, hasLoad: Bool, weightLb: Double) {
        switch mode {
        case .hold:
            (Int(metrics.durationSeconds.rounded()), metrics.quality > 0 ? metrics.quality : 100, true, metrics.weightLb)
        case .cardio:
            (Int((metrics.durationMinutes * 60).rounded()), metrics.distanceMiles, metrics.distanceMiles > 0, 0)
        case .activity:
            (Int((metrics.durationMinutes * 60).rounded()), metrics.effort, metrics.effort > 0, 0)
        }
    }

    private func makeTimedRow(id: String, mode: TimedSetEditorView.Mode, number: Int, values: (seconds: Int, load: Double, hasLoad: Bool, weightLb: Double)) -> TimedSetEditorView {
        let row = TimedSetEditorView(setId: id, mode: mode, number: number, seconds: values.seconds, load: values.load, hasLoad: values.hasLoad, weightLb: values.weightLb)
        row.onShortcutBarChanged = { [weak self] bar, visible in self?.setShortcutBar(bar, visible: visible) }
        row.onCommit = { [weak self, weak row] seconds, load, weightLb in
            guard let self, let row else { return }
            self.commitTimed(row, seconds: seconds, load: load, weightLb: weightLb)
        }
        row.onDuplicate = { [weak self, weak row] in
            guard let self, let row, row.setId != Self.timedDraftID else { return }
            self.duplicate(row.setId)
        }
        row.onSwipeReveal = { [weak self, weak row] in
            self?.timedRows.values.filter { $0 !== row }.forEach { $0.closeSwipe() }
        }
        row.onSaveNote = { [weak self, weak row] text in
            guard let self, let row, row.setId != Self.timedDraftID else { return }
            self.saveNote(row.setId, text)
        }
        row.onExpansionChanged = { [weak self, weak row] expanded in
            guard let self, let row else { return }
            if expanded {
                self.timedRows.values.filter { $0 !== row }.forEach { $0.setExpanded(false, animated: false) }
                self.view.layoutIfNeeded()
                self.revealEditor(row)
            } else {
                self.setScrollOffset(self.scroll.contentOffset.y)
            }
        }
        row.onAccept = { [weak self, weak row] in
            guard let self, let row else { return }
            self.commitTimed(row, seconds: row.seconds, load: row.load, weightLb: row.weightLb)
        }
        row.onRemove = { [weak self, weak row] in
            guard let self, let row else { return }
            self.removeTimed(row)
        }
        row.onLayoutChange = { [weak self] in self?.view.layoutIfNeeded() }
        timedRows[id] = row
        return row
    }

    private func commitTimed(_ row: TimedSetEditorView, seconds: Int, load: Double, weightLb: Double) {
        let reps = row.mode == .hold ? Double(seconds) : Double(seconds) / 60
        if row.setId == Self.timedDraftID {
            guard !rejectingSuggestion else { return }
            guard seconds > 0, !timedDraftSaving else { return }
            timedDraftSaving = true
            // Logging or editing a suggestion from history uses it up, as on
            // a lifting exercise's draft row.
            if row.suggestionNote != nil, let nextIndex {
                acceptedSuggestions[nextIndex] = store.session?.exercise(sessionExerciseId)?.loggedSets.count ?? 0
            }
            store.startBreak()
            let suggestionId = timedPlannedSuggestion?.suggestionId
            if suggestionId == nil && row.suggestionNote != nil {
                let source = !contextualSuggestionsRequested && store.plannedSuggestions[exerciseId] != nil ? "planned" : "history"
                Analytics.track(.setSuggestionAccepted, properties: ["source": source, "kind": kind, "edited": true])
            }
            Task { await self.save(kind: self.kind, reps: reps, load: load, weightLb: weightLb, suggestionId: suggestionId) }
        } else {
            update(row.setId, reps: reps, load: load, weightLb: weightLb)
        }
    }

    /// Add set under timed sets: a suggested set is logged as it stands,
    /// like a lifting exercise's draft row; otherwise a blank one opens.
    private func addTimedSet() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if let draft = timedRows[Self.timedDraftID], draft.suggestionNote != nil {
            commitTimed(draft, seconds: draft.seconds, load: draft.load, weightLb: draft.weightLb)
            return
        }
        addTimedDraft()
    }

    private func addTimedDraft() {
        dismissedEmptyTimedDraft = false
        if timedRows[Self.timedDraftID] == nil {
            showsTimedDraft = true
            animateLayout { self.renderSets() }
        }
        guard let draft = timedRows[Self.timedDraftID] else { return }
        if draft.isExpanded { revealEditor(draft) }
        else { draft.setExpanded(true, animated: true) }
    }

    private func removeTimed(_ row: TimedSetEditorView) {
        if row.setId == Self.timedDraftID {
            guard !rejectingSuggestion else { return }
            beginSuggestionDissolve(row)
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            dismissedEmptyTimedDraft = true
            showsTimedDraft = false
            if let suggestionId = timedPlannedSuggestion?.suggestionId {
                dismissLiveSetSuggestion(suggestionId)
            } else if !contextualSuggestionsRequested, store.plannedSuggestions[exerciseId]?.isEmpty == false {
                store.consumePlannedSuggestion(exerciseId)
            } else if row.suggestionNote != nil {
                suggestionsEnabled = false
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

        overview = store.cachedOverview(exerciseId)
        let card = MuscleActivationCardView()
        // The catalog already has this exercise's activations: no wait.
        if let overview {
            card.setActivations(overview.activations.map { ($0.muscleName, $0.activationPercent) })
        } else if let entry = catalogEntry, !entry.activations.isEmpty {
            card.setActivations(entry.activations.map { ($0.muscleName, $0.percent) })
        }
        let muscle = OverviewSectionView(title: AppLanguage.text("Muscle Activation"), subtitle: nil, content: card)
        let board = LeaderboardView()
        board.onSelect = { [weak self] performer in self?.openProfile(performer) }
        if let overview { board.setPerformers(overview.topPerformers) } else { board.addArrangedSubview(Self.loadingRow()) }
        let ranking = OverviewSectionView(title: AppLanguage.text("Exercise Leaderboard"), subtitle: nil, content: board)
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
        loadOverview()
    }

    private func openProfile(_ performer: ExerciseOverview.Performer) {
        guard presentedViewController == nil else { return }
        present(CommunityProfileViewController.sheet(store: store, userId: performer.userId, name: performer.userName, imageUrl: performer.userImageUrl), animated: true)
    }

    private static func loadingRow() -> UIView {
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        spinner.heightAnchor.constraint(equalToConstant: 72).isActive = true
        spinner.accessibilityLabel = AppLanguage.text("Loading exercise leaderboard")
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
                self.overviewErrorLabel.text = AppLanguage.text("Could not load exercise details.")
                self.animateLayout { self.overviewError.isHidden = false }
            }
        }
    }
}

// MARK: - Keyboard shortcut bar

extension ExerciseLogViewController {
    /// Place the controls over the scrolling page, outside the system keyboard's background.
    private func setShortcutBar(_ bar: UIView, visible: Bool) {
        if visible {
            guard shortcutBar !== bar else { return }
            shortcutBar?.removeFromSuperview()
            shortcutBar = bar
            bar.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
                bar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
                bar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
                bar.heightAnchor.constraint(equalToConstant: bar.bounds.height),
            ])
        } else {
            guard shortcutBar === bar else { return }
            bar.removeFromSuperview()
            shortcutBar = nil
        }
        let inset = visible ? bar.bounds.height : 0
        scroll.contentInset.bottom = inset
        scroll.verticalScrollIndicatorInsets.bottom = inset
    }
}

extension ExerciseLogViewController: LastPlaceScreen {
    /// Only the view-only card stands alone; a workout page belongs to its pager.
    var lastPlaceScreen: LastPlace.Screen? { isBrowsing ? .exercise(id: exerciseId) : nil }
}
