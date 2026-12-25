// Reused from ios/FastGym/CreateExerciseViewController.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// UIKit counterpart of SGym's CreateExerciseSheet: Basics → Type → Muscles,
/// with an inline icon picker, one anchored primary action, and fitted detents.
final class FWCreateExerciseViewController: UIViewController, UITextFieldDelegate, UITextViewDelegate, UIPickerViewDataSource, UIPickerViewDelegate, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    enum Step { case basics, type, icons, muscles }
    static let types = FWExerciseFormOptions.types.map { (value: $0.value, label: $0.label) }
    private let store: NativeWorkoutAdapter
    private let onCreated: (String) -> Void
    private let editingExercise: FWCatalogExercise?
    private(set) var draft: FWExerciseFormDraft
    private(set) var step: Step = .basics
    private var categories: [FWMuscleCategory] = []
    private var initialLoaded = false
    private var loading = false
    private var saving = false
    private var estimating = false
    private var attemptedAutomaticEstimate = false
    private var nameTouched = false
    private var descriptionTouched = false
    private var enrichmentTask: Task<Void, Never>?
    private var draftIconTask: Task<Void, Never>?
    private var enrichmentToken = UUID()
    private var lastSuggestedName: String?
    private var enrichmentName = ""
    private var manualIconTouched = false
    private var touchedMuscles: Set<String> = []
    private var descriptionTask: Task<Void, Never>?
    private var descriptionLoading = false
    private var shouldGenerateDescriptionForInitialName = false
    private var typeTouched = false
    private var muscleRevision = 0
    private var generatedHistory: [String] = []
    private var lastGeneratedIcon: String?
    private var generating = false
    private var generationStarted: Date?
    private var generationError: String?
    private var observer: UUID?
    private var loadingTask: Task<Void, Never>?
    private var estimateTask: Task<Void, Never>?
    private var iconTask: Task<Void, Never>?

    private let header = UIView()
    private let heading = UILabel()
    private let illustration = FWExerciseFormIllustrationView()
    private let back = FWGlassCircleButton(symbol: "chevron.left", label: "Back")
    private let close = FWGlassCircleButton(symbol: "xmark", label: "Close")
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private let action = FWPressableControl()
    private let actionTitle = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var headerHeight: NSLayoutConstraint!
    private var headingLeading: NSLayoutConstraint!
    private var actionWidth: NSLayoutConstraint!
    private var actionHeight: NSLayoutConstraint!
    private var contentLeading: NSLayoutConstraint!
    private var contentTrailing: NSLayoutConstraint!
    private var detentHeight: CGFloat = 414
    private let basics = UIStackView()
    private let nameField = UITextField()
    private let inputToolbar = UIToolbar()
    private let descriptionField = UITextView()
    private let descriptionPlaceholder = UILabel()
    private let loadStatus = UIButton(type: .system)
    private let wheel = UIPickerView()
    private let typeStep = UIStackView()
    private let iconPreview = FWExerciseFormIconView()
    private let iconStep = UIStackView()
    private let generationButton = UIButton(type: .system)
    private let generationCaption = UILabel()
    private let generationReferences = UIStackView()
    private lazy var icons = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
    private var iconHeight: NSLayoutConstraint!
    private let muscleStep = UIStackView()
    private let map = FWBodyMapCanvasView()
    private let mapSpinner = UIActivityIndicatorView(style: .medium)
    private let chips = FWExerciseFormFlowView()
    private let sliders = UIStackView()
    private let estimateStatus = UILabel()
    private var estimateButton: UIButton?

    init(store: NativeWorkoutAdapter, name: String, onCreated: @escaping (String) -> Void) {
        self.store = store; self.onCreated = onCreated; editingExercise = nil
        draft = FWExerciseFormDraft(name: name)
        shouldGenerateDescriptionForInitialName = !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        super.init(nibName: nil, bundle: nil)
    }
    init(store: NativeWorkoutAdapter, editing exercise: FWCatalogExercise, onSaved: @escaping (String) -> Void) {
        self.store = store; self.onCreated = onSaved; editingExercise = exercise
        draft = FWExerciseFormDraft(name: exercise.name)
        draft.type = exercise.exerciseType
        draft.icon = exercise.icon ?? FWExerciseFormOptions.defaultIcon(for: exercise.exerciseType)
        super.init(nibName: nil, bundle: nil)
        rememberGenerated(draft.icon)
    }
    required init?(coder: NSCoder) { nil }
    isolated deinit {
        loadingTask?.cancel(); estimateTask?.cancel(); iconTask?.cancel(); descriptionTask?.cancel(); enrichmentTask?.cancel(); draftIconTask?.cancel()
        if let observer { store.stopObserving(observer) }
    }

    static func sheet(store: NativeWorkoutAdapter, name: String, onCreated: @escaping (String) -> Void) -> UIViewController {
        presentation(FWCreateExerciseViewController(store: store, name: name, onCreated: onCreated))
    }
    static func sheet(store: NativeWorkoutAdapter, editing exercise: FWCatalogExercise, onSaved: @escaping (String) -> Void) -> UIViewController {
        presentation(FWCreateExerciseViewController(store: store, editing: exercise, onSaved: onSaved))
    }
    private static func presentation(_ controller: FWCreateExerciseViewController) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: controller)
        navigation.setNavigationBarHidden(true, animated: false)
        navigation.modalPresentationStyle = .pageSheet
        return navigation
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        map.gender = store.bodyMapGender
        view.backgroundColor = .systemBackground
        view.keyboardLayoutGuide.usesBottomSafeArea = false
        buildChrome(); buildBasics(); buildType(); buildIcons(); buildMuscles()
        show(.basics, animated: false)
        observer = store.observe { [weak self] in self?.receiveGeneratedIcon() }
        loadInitialData()
        if shouldGenerateDescriptionForInitialName { scheduleEnrichment(immediate: true) }
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        configureSheet()
    }
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // Focus here, not in viewDidAppear, so the keyboard rises with the sheet.
        if editingExercise == nil, step == .basics, !nameField.isFirstResponder { nameField.becomeFirstResponder() }
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || navigationController?.isBeingDismissed == true { loadingTask?.cancel(); estimateTask?.cancel(); iconTask?.cancel(); descriptionTask?.cancel(); enrichmentTask?.cancel(); draftIconTask?.cancel() }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let rowHeight = floor(max(1, scroll.bounds.width - 40) / 6)
        let rows = ceil(Double(iconOptions.count) / 6)
        let height = CGFloat(rows) * (rowHeight + 14)
        if abs(iconHeight.constant - height) > 1 { iconHeight.constant = height; icons.collectionViewLayout.invalidateLayout() }
    }
    private func configureSheet() {
        guard let sheet = navigationController?.sheetPresentationController else { return }
        sheet.prefersGrabberVisible = false
        sheet.prefersScrollingExpandsWhenScrolledToEdge = false
        // Let UIKit adapt the sheet corners to the device and presentation inset.
        sheet.preferredCornerRadius = nil
        sheet.detents = [.custom(identifier: .init("exerciseForm")) { [weak self] context in min(self?.detentHeight ?? 414, context.maximumDetentValue) }]
    }
    private func fitSheet(animated: Bool) {
        // Use the presenting window, never the live sheet bounds, to avoid a
        // resize feeding back into a progressively smaller sheet.
        let windowHeight = view.window?.bounds.height ?? 844
        let previousHeight = detentHeight
        switch step {
        case .basics: detentHeight = 418
        case .type: detentHeight = 404
        case .icons: detentHeight = min(windowHeight - 110, 760)
        case .muscles: detentHeight = windowHeight - 110
        }
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory { detentHeight = windowHeight - 110 }
        guard abs(detentHeight - previousHeight) > 0.5,
              let sheet = navigationController?.sheetPresentationController else { return }
        if animated && !UIAccessibility.isReduceMotionEnabled { sheet.animateChanges { sheet.invalidateDetents() } }
        else { sheet.invalidateDetents() }
    }

    // MARK: Sheet chrome

    private func buildChrome() {
        for v in [header, scroll, action] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        for v in [illustration, heading, back, close] { v.translatesAutoresizingMaskIntoConstraints = false; header.addSubview(v) }
        heading.font = .fwRounded(30, .bold)
        heading.adjustsFontSizeToFitWidth = true; heading.minimumScaleFactor = 0.7
        heading.accessibilityTraits = .header
        back.addAction(UIAction { [weak self] _ in self?.goBack() }, for: .touchUpInside)
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        scroll.keyboardDismissMode = .interactive
        scroll.showsVerticalScrollIndicator = false
        content.axis = .vertical; content.spacing = 16; content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        action.accessibilityIdentifier = "exercise.primary"
        action.isAccessibilityElement = true; action.accessibilityTraits = .button
        let glass = FWGlassBackgroundView(shape: .capsule, tint: UIColor { $0.userInterfaceStyle == .dark ? .white : .black })
        glass.translatesAutoresizingMaskIntoConstraints = false
        action.addSubview(glass)
        actionTitle.font = .preferredFont(forTextStyle: .headline)
        actionTitle.textColor = UIColor { $0.userInterfaceStyle == .dark ? .black : .white }
        actionTitle.translatesAutoresizingMaskIntoConstraints = false
        action.addSubview(actionTitle)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = actionTitle.textColor
        action.addSubview(spinner)
        action.addAction(UIAction { [weak self] _ in self?.advance() }, for: .touchUpInside)
        headerHeight = header.heightAnchor.constraint(equalToConstant: 116)
        headingLeading = heading.leadingAnchor.constraint(equalTo: header.leadingAnchor)
        actionWidth = action.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -48)
        actionHeight = action.heightAnchor.constraint(equalToConstant: 62)
        contentLeading = content.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 24)
        contentTrailing = content.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -24)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 24), header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24), header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24), headerHeight,
            illustration.topAnchor.constraint(equalTo: header.topAnchor), illustration.leadingAnchor.constraint(equalTo: header.leadingAnchor), illustration.widthAnchor.constraint(equalToConstant: 205), illustration.heightAnchor.constraint(equalToConstant: 64),
            heading.bottomAnchor.constraint(equalTo: header.bottomAnchor), headingLeading, heading.trailingAnchor.constraint(lessThanOrEqualTo: close.leadingAnchor, constant: -8), heading.heightAnchor.constraint(equalToConstant: 40),
            back.topAnchor.constraint(equalTo: header.topAnchor), back.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            close.topAnchor.constraint(equalTo: header.topAnchor), close.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 16), scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor), scroll.bottomAnchor.constraint(equalTo: action.topAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor), content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -12), contentLeading, contentTrailing,
            action.centerXAnchor.constraint(equalTo: view.centerXAnchor), actionWidth, actionHeight, action.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -20),
            glass.topAnchor.constraint(equalTo: action.topAnchor), glass.bottomAnchor.constraint(equalTo: action.bottomAnchor), glass.leadingAnchor.constraint(equalTo: action.leadingAnchor), glass.trailingAnchor.constraint(equalTo: action.trailingAnchor),
            actionTitle.centerXAnchor.constraint(equalTo: action.centerXAnchor), actionTitle.centerYAnchor.constraint(equalTo: action.centerYAnchor),
            spinner.centerXAnchor.constraint(equalTo: action.centerXAnchor), spinner.centerYAnchor.constraint(equalTo: action.centerYAnchor),
        ])
    }
    func show(_ destination: Step, animated: Bool = true) {
        if step == .basics { view.endEditing(true) }
        iconTask?.cancel()
        step = destination
        let changes = {
            self.content.arrangedSubviews.forEach { $0.removeFromSuperview() }
            let stage: UIView
            switch destination {
            case .basics: stage = self.basics
            case .type: stage = self.typeStep
            case .icons: stage = self.iconStep
            case .muscles: stage = self.muscleStep
            }
            self.content.addArrangedSubview(stage)
            self.content.addArrangedSubview(self.loadStatus)
            self.illustration.isHidden = destination != .basics
            self.back.isHidden = destination == .basics
            self.heading.text = destination == .basics ? (self.editingExercise == nil ? "New Exercise" : "Edit Exercise") : destination == .type ? "Exercise Type" : destination == .icons ? "Icon" : "Muscle Activation"
            self.heading.font = .fwRounded(destination == .basics ? 30 : 22, .bold)
            self.headingLeading.constant = destination == .basics ? 0 : 52
            self.headerHeight.constant = destination == .basics ? 116 : 44
            self.actionWidth.isActive = false
            self.actionWidth = destination == .icons ? self.action.widthAnchor.constraint(equalToConstant: 180) : self.action.widthAnchor.constraint(equalTo: self.view.widthAnchor, constant: -48)
            self.actionWidth.isActive = true
            self.actionHeight.constant = destination == .icons ? 48 : 62
            self.contentLeading.constant = destination == .muscles ? 16 : 24
            self.contentTrailing.constant = destination == .muscles ? -16 : -24
            self.updateAction()
            self.view.layoutIfNeeded()
        }
        if animated { UIView.transition(with: content, duration: UIAccessibility.isReduceMotionEnabled ? 0.15 : 0.25, options: [.transitionCrossDissolve, .allowUserInteraction], animations: changes) }
        else { changes() }
        scroll.setContentOffset(.zero, animated: false)
        fitSheet(animated: animated)
        if destination == .icons { updateGeneration(); pollIconGeneration() }
        if destination == .muscles, !attemptedAutomaticEstimate, draft.activations.isEmpty {
            attemptedAutomaticEstimate = true
            estimate()
        }
        if animated { UIAccessibility.post(notification: .screenChanged, argument: heading) }
    }
    private func updateAction() {
        let final = step == .muscles || (step == .type && categories.isEmpty && !loading)
        let title = saving ? "Saving…" : step == .icons ? "Confirm" : final ? (editingExercise == nil ? "Create Exercise" : "Save Changes") : "Continue"
        actionTitle.text = title; action.accessibilityLabel = title
        action.isEnabled = !saving && !(final && (loading || (editingExercise != nil && !initialLoaded)))
        actionTitle.isHidden = saving
        saving ? spinner.startAnimating() : spinner.stopAnimating()
        navigationController?.isModalInPresentation = saving
        close.isEnabled = !saving; back.isEnabled = !saving
    }
    func advance() {
        guard !saving else { return }
        if step == .icons { show(.type); return }
        if step == .basics {
            guard !draft.trimmedName.isEmpty else { nameField.becomeFirstResponder(); return }
            show(.type)
        } else if step == .type, !categories.isEmpty { show(.muscles) }
        else if !loading { save() }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    private func goBack() {
        guard !saving else { return }
        show(step == .icons || step == .muscles ? .type : .basics)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: Basics

    private func buildBasics() {
        basics.axis = .vertical; basics.spacing = 16
        let field = UIView(); field.backgroundColor = .secondarySystemBackground; field.layer.cornerRadius = 14
        nameField.text = draft.name; nameField.placeholder = "Exercise name"
        nameField.font = .systemFont(ofSize: 18); nameField.autocapitalizationType = .words; nameField.autocorrectionType = .no
        nameField.clearButtonMode = .whileEditing; nameField.returnKeyType = .continue
        nameField.delegate = self; nameField.accessibilityLabel = "Exercise name"; nameField.accessibilityIdentifier = "exercise.name"
        nameField.translatesAutoresizingMaskIntoConstraints = false; field.addSubview(nameField)
        NSLayoutConstraint.activate([field.heightAnchor.constraint(equalToConstant: 52), nameField.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: 12), nameField.trailingAnchor.constraint(equalTo: field.trailingAnchor, constant: -12), nameField.topAnchor.constraint(equalTo: field.topAnchor), nameField.bottomAnchor.constraint(equalTo: field.bottomAnchor)])
        nameField.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.draft.name = self.nameField.text ?? ""; self.nameTouched = true
            self.updateCompletions(); self.updateAction(); self.scheduleEnrichment()
        }, for: .editingChanged)
        descriptionField.backgroundColor = .secondarySystemBackground; descriptionField.layer.cornerRadius = 14
        descriptionField.font = .preferredFont(forTextStyle: .body); descriptionField.adjustsFontForContentSizeCategory = true
        descriptionField.textContainerInset = .init(top: 14, left: 10, bottom: 14, right: 10)
        descriptionField.delegate = self
        descriptionField.isScrollEnabled = true
        descriptionField.accessibilityLabel = "Description"
        let descriptionHeight = descriptionField.heightAnchor.constraint(equalToConstant: 116)
        descriptionHeight.isActive = true
        descriptionPlaceholder.text = "Add notes like equipment setup or cues"; descriptionPlaceholder.font = .preferredFont(forTextStyle: .body)
        descriptionPlaceholder.textColor = .placeholderText; descriptionPlaceholder.numberOfLines = 2
        descriptionPlaceholder.translatesAutoresizingMaskIntoConstraints = false; descriptionField.addSubview(descriptionPlaceholder)
        NSLayoutConstraint.activate([descriptionPlaceholder.topAnchor.constraint(equalTo: descriptionField.topAnchor, constant: 14), descriptionPlaceholder.leadingAnchor.constraint(equalTo: descriptionField.leadingAnchor, constant: 14), descriptionPlaceholder.widthAnchor.constraint(equalTo: descriptionField.widthAnchor, constant: -28)])
        basics.addArrangedSubview(field); basics.addArrangedSubview(descriptionField)
        loadStatus.titleLabel?.font = .preferredFont(forTextStyle: .footnote); loadStatus.titleLabel?.numberOfLines = 0
        loadStatus.isHidden = true
        loadStatus.addAction(UIAction { [weak self] _ in self?.loadInitialData() }, for: .touchUpInside)
        inputToolbar.sizeToFit()
        updateCompletions()
    }
    /// Debounce typing, then let the independent responses populate only
    /// untouched fields. A token protects against A → B → A name changes.
    private func scheduleEnrichment(immediate: Bool = false) {
        guard editingExercise == nil, !saving else { return }
        let name = draft.trimmedName
        if name == enrichmentName, name == lastSuggestedName { return }
        enrichmentTask?.cancel(); draftIconTask?.cancel(); descriptionTask?.cancel()
        enrichmentToken = UUID()
        let token = enrichmentToken
        if name != enrichmentName {
            enrichmentName = name; lastSuggestedName = nil
            if !descriptionTouched {
                draft.description = ""; descriptionField.text = ""; descriptionPlaceholder.isHidden = false
            }
            if !manualIconTouched { draft.icon = FWExerciseFormOptions.defaultIcon(for: draft.type); iconPreview.setIcon(draft.icon) }
        }
        guard !name.isEmpty, name.count <= 160, !categories.isEmpty, name != lastSuggestedName else { return }
        enrichmentTask = Task {
            if !immediate { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            guard !Task.isCancelled, token == enrichmentToken else { return }
            lastSuggestedName = name
            attemptedAutomaticEstimate = true
            requestDescription()
            do {
                let values = try await store.suggestExerciseDraft(name: name, muscles: categories.flatMap(\.muscles))
                guard !Task.isCancelled, !saving, token == enrichmentToken, draft.trimmedName == name else { return }
                if !typeTouched {
                    draft.type = values.exerciseType
                    if !manualIconTouched { draft.icon = FWExerciseFormOptions.defaultIcon(for: values.exerciseType) }
                    updateType()
                }
                draft.mergeSuggestedActivations(Dictionary(values.activations.map { ($0.muscleGroupId, $0.activationPercent) }, uniquingKeysWith: { _, last in last }), categories: categories, protectedIds: touchedMuscles)
                rebuildMuscles()
                if !manualIconTouched && (!typeTouched || draft.type == values.exerciseType) {
                    if let icon = values.icon {
                        draft.icon = icon; draft.iconDirty = true
                        iconPreview.setIcon(icon); icons.reloadData()
                    } else { startSuggestedDraftIcon(name: name, token: token) }
                }
            } catch {
                if !Task.isCancelled { lastSuggestedName = nil }
                // Manual fields and the existing retry controls remain usable.
            }
        }
    }

    private func startSuggestedDraftIcon(name: String, token: UUID) {
        let type = draft.type
        draftIconTask = Task {
            do {
                let jobId: String = try await store.featureMutation("exerciseIcons:startDraft", args: ["name": name, "exerciseType": type, "description": draft.description])
                guard !Task.isCancelled, token == enrichmentToken, !manualIconTouched, draft.trimmedName == name, draft.type == type else { return }
                // Saving now adopts the pending job; it can finish after closing.
                draft.icon = "generated:\(jobId)"; draft.iconDirty = true
                while !Task.isCancelled {
                    guard !saving, token == enrichmentToken, !manualIconTouched, draft.trimmedName == name, draft.type == type else { return }
                    struct State: Decodable { var status: String; var icon: String?; var error: String? }
                    let state: State? = try await store.featureQuery("exerciseIcons:draftState", args: ["jobId": jobId])
                    guard !Task.isCancelled, token == enrichmentToken, !manualIconTouched, draft.trimmedName == name, draft.type == type else { return }
                    if let icon = state?.icon {
                        draft.icon = icon; draft.iconDirty = true
                        rememberGenerated(icon); iconPreview.setIcon(icon); icons.reloadData()
                        return
                    }
                    if state == nil || ["failed", "superseded"].contains(state!.status) { return }
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                }
            } catch { /* Icon defaults and the manual generator remain usable. */ }
        }
    }

    private func requestDescription() {
        guard !descriptionLoading, !descriptionTouched, draft.description.isEmpty, !draft.trimmedName.isEmpty else { return }
        descriptionLoading = true
        descriptionPlaceholder.text = "Writing a short description… You can type your own."
        let requestedName = draft.trimmedName
        let requestedType = typeTouched ? draft.type : "general"
        descriptionTask = Task {
            defer {
                descriptionLoading = false
            }
            do {
                let generated = try await store.generateDescription(name: requestedName, type: requestedType)
                guard !Task.isCancelled, !saving,
                      (!typeTouched || draft.type == requestedType),
                      draft.applyDescriptionSuggestion(generated, requestedName: requestedName, requestedType: draft.type, manuallyEdited: descriptionTouched) else { return }
                descriptionField.text = generated
                descriptionPlaceholder.isHidden = true
            } catch {
                if !Task.isCancelled, !descriptionTouched, draft.description.isEmpty {
                    descriptionPlaceholder.text = "Couldn’t generate. You can write your own description."
                }
            }
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { advance(); return false }
    func textViewDidChange(_ textView: UITextView) {
        draft.description = textView.text; descriptionTouched = true
        descriptionPlaceholder.isHidden = !textView.text.isEmpty
    }
    private func updateCompletions() {
        let terms = FWExerciseFormOptions.nameTerms + categories.flatMap(\.muscles).map(\.name)
        let choices = FWExerciseFormDraft.completions(for: draft.name, candidates: terms)
        // An empty suggestion toolbar leaves an unnecessary band between the
        // primary action and keyboard. Mount it only when it has completions.
        let hadToolbar = nameField.inputAccessoryView != nil
        nameField.inputAccessoryView = choices.isEmpty ? nil : inputToolbar
        if hadToolbar != !choices.isEmpty, nameField.isFirstResponder { nameField.reloadInputViews() }
        inputToolbar.items = choices.map { term in
            UIBarButtonItem(title: term, primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                let range = self.draft.name.range(of: #"[^\s]+$"#, options: .regularExpression)
                if let range { self.draft.name.replaceSubrange(range, with: term + " ") }
                else { self.draft.name += term + " " }
                self.nameField.text = self.draft.name; self.nameTouched = true; self.updateCompletions(); self.scheduleEnrichment()
            })
        } + [.flexibleSpace(), UIBarButtonItem(image: UIImage(systemName: "keyboard.chevron.compact.down"), primaryAction: UIAction { [weak self] _ in self?.view.endEditing(true) })]
        inputToolbar.items?.last?.accessibilityLabel = "Dismiss keyboard"
    }

    // MARK: FWEquipment and icons

    private var wheelTypes: [(value: String, label: String, icon: String, color: UIColor)] {
        FWExerciseFormOptions.types + (draft.type == "general" ? [("general", "General", "dumbbell.fill", .systemGreen)] : [])
    }
    private func buildType() {
        typeStep.axis = .vertical; typeStep.spacing = 8
        wheel.dataSource = self; wheel.delegate = self; wheel.accessibilityLabel = "Exercise type"
        wheel.heightAnchor.constraint(equalToConstant: 168).isActive = true
        typeStep.addArrangedSubview(wheel)
        let divider = UIView(); divider.backgroundColor = .separator; divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        typeStep.addArrangedSubview(divider)
        let change = UIButton(type: .system)
        let row = UIStackView(); row.spacing = 12; row.alignment = .center; row.isUserInteractionEnabled = false
        iconPreview.tintColor = .systemBlue
        iconPreview.widthAnchor.constraint(equalToConstant: 44).isActive = true; iconPreview.heightAnchor.constraint(equalToConstant: 44).isActive = true
        iconPreview.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.08); iconPreview.layer.cornerRadius = 22
        let label = UILabel(); label.text = "Icon"; label.font = .preferredFont(forTextStyle: .headline); label.textColor = .label
        // A real button so it gets the interactive Liquid Glass press response.
        var pillConfig: UIButton.Configuration
        if #available(iOS 26.0, *) { pillConfig = .glass() } else { pillConfig = .tinted(); pillConfig.cornerStyle = .capsule }
        pillConfig.title = "Change"; pillConfig.baseForegroundColor = .systemBlue
        pillConfig.contentInsets = .init(top: 7, leading: 16, bottom: 7, trailing: 16)
        pillConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes; attributes.font = .preferredFont(forTextStyle: .subheadline); return attributes
        }
        let changePill = UIButton(configuration: pillConfig)
        changePill.accessibilityLabel = "Change exercise icon"
        changePill.addAction(UIAction { [weak self] _ in self?.show(.icons) }, for: .touchUpInside)
        [iconPreview, label, UIView()].forEach(row.addArrangedSubview)
        row.translatesAutoresizingMaskIntoConstraints = false; change.addSubview(row)
        changePill.translatesAutoresizingMaskIntoConstraints = false; change.addSubview(changePill)
        NSLayoutConstraint.activate([change.heightAnchor.constraint(equalToConstant: 60), row.leadingAnchor.constraint(equalTo: change.leadingAnchor), row.trailingAnchor.constraint(equalTo: changePill.leadingAnchor, constant: -12), row.centerYAnchor.constraint(equalTo: change.centerYAnchor), changePill.trailingAnchor.constraint(equalTo: change.trailingAnchor), changePill.centerYAnchor.constraint(equalTo: change.centerYAnchor)])
        change.accessibilityLabel = "Change exercise icon"; change.accessibilityIdentifier = "exercise.changeIcon"
        change.addAction(UIAction { [weak self] _ in self?.show(.icons) }, for: .touchUpInside)
        typeStep.addArrangedSubview(change)
        updateType()
    }
    func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int { wheelTypes.count }
    func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 52 }
    func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
        let option = wheelTypes[row]
        let image = FWExerciseFormIconView(); image.setPadding(0); image.setIcon(option.icon); image.tintColor = option.color
        image.widthAnchor.constraint(equalToConstant: 27).isActive = true; image.heightAnchor.constraint(equalToConstant: 27).isActive = true
        let label = UILabel(); label.text = option.label; label.font = .preferredFont(forTextStyle: .title2); label.adjustsFontSizeToFitWidth = true
        let line = UIStackView(arrangedSubviews: [image, label]); line.spacing = 10; line.alignment = .center
        let container = UIView(); line.translatesAutoresizingMaskIntoConstraints = false; container.addSubview(line)
        NSLayoutConstraint.activate([line.centerXAnchor.constraint(equalTo: container.centerXAnchor), line.centerYAnchor.constraint(equalTo: container.centerYAnchor)])
        return container
    }
    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        draft.selectType(wheelTypes[row].value); typeTouched = true
        iconPreview.setIcon(draft.icon); UISelectionFeedbackGenerator().selectionChanged()
    }
    private func updateType() {
        wheel.reloadAllComponents()
        wheel.selectRow(wheelTypes.firstIndex { $0.value == draft.type } ?? 0, inComponent: 0, animated: false)
        iconPreview.setIcon(draft.icon)
    }
    private var iconOptions: [FWExerciseFormIcon] { generatedHistory.map { .init(name: $0, label: "Generated") } + FWExerciseFormOptions.icons }
    private func buildIcons() {
        iconStep.axis = .vertical; iconStep.spacing = 12
        generationButton.contentHorizontalAlignment = .leading
        generationButton.addAction(UIAction { [weak self] _ in self?.generateIcon() }, for: .touchUpInside)
        generationCaption.font = .preferredFont(forTextStyle: .caption1); generationCaption.textColor = .secondaryLabel; generationCaption.numberOfLines = 0
        generationReferences.spacing = -8; generationReferences.isUserInteractionEnabled = false
        for icon in ["ExerciseIcons/benchpress", "ExerciseIcons/barbellrow", "ExerciseIcons/squat"] {
            let image = FWExerciseFormIconView(); image.setIcon(icon); image.tintColor = .secondaryLabel
            image.widthAnchor.constraint(equalToConstant: 28).isActive = true; image.heightAnchor.constraint(equalToConstant: 28).isActive = true
            generationReferences.addArrangedSubview(image)
        }
        generationReferences.translatesAutoresizingMaskIntoConstraints = false; generationButton.addSubview(generationReferences)
        NSLayoutConstraint.activate([generationReferences.trailingAnchor.constraint(equalTo: generationButton.trailingAnchor, constant: -14), generationReferences.centerYAnchor.constraint(equalTo: generationButton.centerYAnchor), generationButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 56)])
        icons.backgroundColor = .clear; icons.isScrollEnabled = false
        icons.dataSource = self; icons.delegate = self
        icons.register(FWExerciseFormIconCell.self, forCellWithReuseIdentifier: "icon")
        iconHeight = icons.heightAnchor.constraint(equalToConstant: 560); iconHeight.isActive = true
        [generationButton, generationCaption, icons].forEach(iconStep.addArrangedSubview)
        updateGeneration()
    }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { iconOptions.count }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "icon", for: indexPath) as! FWExerciseFormIconCell
        cell.configure(iconOptions[indexPath.item], selected: iconOptions[indexPath.item].name == draft.icon)
        return cell
    }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = floor(max(1, collectionView.bounds.width - 40) / 6)
        return CGSize(width: width, height: width)
    }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat { 8 }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat { 14 }
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        manualIconTouched = true
        draft.selectIcon(iconOptions[indexPath.item].name)
        iconPreview.setIcon(draft.icon); icons.reloadData(); updateGeneration()
        UISelectionFeedbackGenerator().selectionChanged()
    }
    private func rememberGenerated(_ icon: String) {
        if icon.hasPrefix("generated:"), !generatedHistory.contains(icon) { generatedHistory.insert(icon, at: 0) }
    }
    private func updateGeneration() {
        var config = UIButton.Configuration.tinted()
        config.title = editingExercise == nil ? (draft.generateAfterSave ? "Icon will be generated" : "Generate an icon") : generating ? "Generating icon…" : lastGeneratedIcon == nil ? "Generate an icon" : "Generate again"
        config.image = UIImage(systemName: draft.generateAfterSave ? "checkmark.circle.fill" : "sparkles")
        config.imagePadding = 8; config.baseForegroundColor = .systemBlue; config.baseBackgroundColor = UIColor.systemBlue.withAlphaComponent(0.08)
        config.cornerStyle = .capsule; config.contentInsets = .init(top: 14, leading: 14, bottom: 14, trailing: generating ? 14 : 80)
        config.titleTextAttributesTransformer = .init { values in var values = values; values.font = .systemFont(ofSize: 14, weight: .semibold); return values }
        generationButton.configuration = config; generationButton.isEnabled = !generating && !saving
        generationReferences.isHidden = generating
        generationCaption.text = generationError ?? (editingExercise == nil ? "Made after you save. You can close this sheet." : generating ? "\(Int(Date().timeIntervalSince(generationStarted ?? Date())))s elapsed · You can close this sheet." : lastGeneratedIcon == nil ? "Applied automatically when ready." : "New icon applied. Pick another below anytime.")
    }
    private func generateIcon() {
        guard !generating else { return }
        manualIconTouched = true
        guard let editingExercise else { draft.generateAfterSave.toggle(); updateGeneration(); return }
        generating = true; generationError = nil; generationStarted = Date(); updateGeneration()
        Task {
            do {
                let _: String = try await store.featureMutation("exerciseIcons:start", args: ["exerciseId": editingExercise.id, "description": draft.description])
                if step == .icons { pollIconGeneration() }
            } catch { generating = false; updateGeneration(); fwShowFeatureError(error) }
        }
    }
    private func receiveGeneratedIcon() {
        guard let editingExercise, let icon = store.catalog.first(where: { $0.id == editingExercise.id })?.icon,
              icon.hasPrefix("generated:"), icon != lastGeneratedIcon, icon != editingExercise.icon else { return }
        lastGeneratedIcon = icon; generating = false
        draft.icon = icon // Already applied by the server; preserve it on Save.
        draft.iconDirty = false
        rememberGenerated(icon); iconPreview.setIcon(icon); icons.reloadData(); updateGeneration()
    }
    private func pollIconGeneration() {
        iconTask?.cancel()
        guard let editingExercise else { return }
        iconTask = Task {
            repeat {
                do {
                    let jobs: [FWExerciseFormIconJob] = try await store.featureQuery("exerciseIcons:list")
                    guard !Task.isCancelled else { return }
                    let job = jobs.filter { $0.exerciseId == editingExercise.id }.max { $0.createdAt < $1.createdAt }
                    generating = job.map { ["queued", "generating"].contains($0.status) } ?? false
                    generationStarted = job.map { Date(timeIntervalSince1970: $0.createdAt / 1000) }
                    if job?.status == "failed" || job?.status == "superseded" { generationError = job?.error }
                    receiveGeneratedIcon(); updateGeneration()
                } catch { if !Task.isCancelled { generationCaption.text = error.localizedDescription } }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            } while !Task.isCancelled && step == .icons
        }
    }

    // MARK: Muscle map and activation controls

    private func buildMuscles() {
        muscleStep.axis = .vertical; muscleStep.spacing = 12
        let mapCard = UIView()
        map.inactiveColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 0.62, alpha: 1)
                : UIColor(white: 0.74, alpha: 1)
        }
        mapCard.heightAnchor.constraint(equalToConstant: 326).isActive = true
        map.translatesAutoresizingMaskIntoConstraints = false; mapCard.addSubview(map)
        mapSpinner.translatesAutoresizingMaskIntoConstraints = false; mapCard.addSubview(mapSpinner)
        NSLayoutConstraint.activate([map.leadingAnchor.constraint(equalTo: mapCard.leadingAnchor), map.trailingAnchor.constraint(equalTo: mapCard.trailingAnchor), map.topAnchor.constraint(equalTo: mapCard.topAnchor), map.bottomAnchor.constraint(equalTo: mapCard.bottomAnchor), mapSpinner.centerXAnchor.constraint(equalTo: mapCard.centerXAnchor), mapSpinner.centerYAnchor.constraint(equalTo: mapCard.centerYAnchor)])
        map.isAccessibilityElement = true; map.accessibilityLabel = "Muscle activation map"
        sliders.axis = .vertical; sliders.spacing = 12
        estimateStatus.font = .preferredFont(forTextStyle: .footnote); estimateStatus.textColor = .secondaryLabel; estimateStatus.numberOfLines = 0; estimateStatus.isHidden = true
        [mapCard, chips, estimateStatus, sliders].forEach(muscleStep.addArrangedSubview)
    }
    private func rebuildMuscles() {
        var views: [UIView] = []
        let estimate = chip("Estimate", image: "sparkles", selected: false) { [weak self] in
            guard let self else { return }
            self.touchedMuscles.formUnion(self.categories.flatMap(\.muscles).map(\.id))
            self.estimate()
        }
        estimate.isEnabled = !estimating; estimateButton = estimate; views.append(estimate)
        for category in categories {
            views.append(chip(category.name, selected: draft.selectedCategories.contains(category.id)) { [weak self] in
                guard let self else { return }
                self.touchedMuscles.formUnion(category.muscles.map(\.id))
                self.draft.toggle(category); self.muscleRevision += 1
                self.rebuildMuscles(); UISelectionFeedbackGenerator().selectionChanged()
            })
        }
        chips.setViews(views)
        sliders.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for category in categories where draft.selectedCategories.contains(category.id) {
            if category.muscles.count > 2 {
                let label = UILabel(); label.text = category.name; label.font = .preferredFont(forTextStyle: .subheadline).fwWithWeight(.semibold)
                sliders.addArrangedSubview(label)
            }
            for muscle in category.muscles {
                let row = FWExerciseFormActivationRow(name: muscle.name, value: draft.activations[muscle.id] ?? 80)
                row.onChange = { [weak self] value in
                    guard let self else { return }
                    self.touchedMuscles.insert(muscle.id)
                    self.draft.activations[muscle.id] = value; self.muscleRevision += 1; self.updateMap()
                }
                sliders.addArrangedSubview(row)
            }
        }
        updateMap()
    }
    private func chip(_ title: String, image: String? = nil, selected: Bool, action: @escaping () -> Void) -> UIButton {
        var config = selected ? UIButton.Configuration.filled() : UIButton.Configuration.tinted()
        config.title = title; config.image = image.flatMap(UIImage.init(systemName:)); config.imagePadding = 6
        config.baseForegroundColor = selected ? .white : image == nil ? .label : .systemBlue
        config.baseBackgroundColor = selected ? .systemBlue : image == nil ? .tertiarySystemFill : UIColor.systemBlue.withAlphaComponent(0.08)
        config.cornerStyle = .capsule; config.contentInsets = .init(top: 9, leading: 13, bottom: 9, trailing: 13)
        config.titleTextAttributesTransformer = .init { values in var values = values; values.font = .fwRounded(15, .medium); return values }
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
        button.accessibilityTraits = selected ? [.button, .selected] : .button
        return button
    }
    private func updateMap() {
        let activations = categories.flatMap(\.muscles).compactMap { muscle -> (String, Int)? in
            guard let percent = draft.activations[muscle.id], percent > 0 else { return nil }
            return (muscle.name, percent)
        }
        map.regions = FWWeeklyProgress.regions(from: activations.map { FWMuscleUsage(name: $0.0, sets: 1, activationWeightedSets: 3 * Double($0.1) / 100) })
        map.setNeedsDisplay()
        map.accessibilityValue = activations.map { "\($0.0) \($0.1) percent" }.joined(separator: ", ")
        estimating ? mapSpinner.startAnimating() : mapSpinner.stopAnimating()
    }
    private func estimate() {
        guard !estimating, !draft.trimmedName.isEmpty, !categories.isEmpty else { return }
        estimating = true; estimateStatus.isHidden = true; estimateButton?.isEnabled = false; updateMap()
        let requestedName = draft.trimmedName
        let revision = muscleRevision
        estimateTask = Task {
            defer { estimating = false; estimateButton?.isEnabled = true; updateMap() }
            do {
                let values = try await store.estimateMuscles(name: requestedName, muscles: categories.flatMap(\.muscles))
                guard !Task.isCancelled, draft.trimmedName == requestedName, revision == muscleRevision else { return }
                draft.applyEstimate(values, categories: categories)
                rebuildMuscles()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                if !Task.isCancelled { estimateStatus.text = error.localizedDescription; estimateStatus.isHidden = false }
            }
        }
    }

    // MARK: Loading and saving

    private func loadInitialData() {
        guard !loading else { return }
        loading = true; loadStatus.isHidden = true; updateAction()
        loadingTask = Task {
            defer { loading = false; updateAction() }
            do {
                categories = try await store.loadMuscleCategories()
                if let editingExercise {
                    let overview: FWExerciseFormOverview? = try await store.featureQuery("sessions:getExerciseOverview", args: ["exerciseId": editingExercise.id])
                    guard let overview else { throw NativeWorkoutBridgeError(message: "This exercise is unavailable.") }
                    guard !Task.isCancelled else { return }
                    if !nameTouched { draft.name = overview.exercise.name; nameField.text = draft.name }
                    if !descriptionTouched {
                        draft.description = overview.exercise.description ?? ""; descriptionField.text = draft.description
                        descriptionPlaceholder.isHidden = !draft.description.isEmpty
                    }
                    if !typeTouched { draft.type = overview.exercise.exerciseType }
                    if !draft.iconDirty { draft.icon = overview.exercise.icon ?? FWExerciseFormOptions.defaultIcon(for: draft.type); rememberGenerated(draft.icon) }
                    if muscleRevision == 0 {
                        draft.applyEstimate(Dictionary(overview.activations.map { ($0.muscleGroupId, Int($0.activationPercent.rounded())) }, uniquingKeysWith: { _, last in last }), categories: categories)
                    }
                }
                initialLoaded = true; updateType(); rebuildMuscles(); icons.reloadData(); updateCompletions(); fitSheet(animated: true)
                if editingExercise == nil { scheduleEnrichment(immediate: shouldGenerateDescriptionForInitialName) }
            } catch {
                guard !Task.isCancelled else { return }
                loadStatus.setTitle(editingExercise == nil ? "Muscles couldn’t load. Tap to retry, or continue without them." : "Exercise details couldn’t load. Tap to retry before saving.", for: .normal)
                loadStatus.isHidden = false
            }
        }
    }
    private func save() {
        guard !saving, !draft.trimmedName.isEmpty, editingExercise == nil || initialLoaded else { return }
        descriptionTask?.cancel(); enrichmentTask?.cancel(); draftIconTask?.cancel()
        saving = true; view.endEditing(true); updateAction()
        Task {
            defer { saving = false; updateAction() }
            do {
                let id: String
                if let editingExercise {
                    try await store.updateExercise(editingExercise.id, name: draft.trimmedName, type: draft.type, activations: draft.activations, description: draft.description, icon: draft.savedIcon, preserveIcon: !draft.iconDirty)
                    id = editingExercise.id
                } else {
                    id = try await store.createExercise(name: draft.trimmedName, type: draft.type, activations: draft.activations, description: draft.description, icon: draft.savedIcon)
                }
                if draft.generateAfterSave, editingExercise == nil {
                    do { let _: String = try await store.featureMutation("exerciseIcons:start", args: ["exerciseId": id]) }
                    catch { store.featureNotice = "Exercise saved; icon couldn’t start: " + error.localizedDescription }
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                let callback = onCreated
                dismiss(animated: true) { callback(id) }
            } catch { fwShowFeatureError(error) }
        }
    }

    /// Kept for existing search suggestions and callers using the same naming heuristic.
    static func guessType(for name: String) -> String {
        let text = name.lowercased()
        if text.contains("smith") { return "smith" }
        for (value, _) in types where value != "smith" && text.contains(value) { return value }
        if text.contains("plank") || text.contains("hold") || text.contains("stretch") { return "holds" }
        if text.contains("run") || text.contains("bike") || text.contains("row machine") { return "cardio" }
        if text.contains("push-up") || text.contains("pull-up") || text.contains("dip") { return "calisthenics" }
        return "dumbbell"
    }
}

private struct FWExerciseFormOverview: Decodable {
    struct Exercise: Decodable { var name: String; var description: String?; var exerciseType: String; var icon: String? }
    struct Activation: Decodable { var muscleGroupId: String; var activationPercent: Double }
    var exercise: Exercise
    var activations: [Activation]
}
private struct FWExerciseFormIconJob: Decodable {
    var exerciseId: String?; var status: String; var createdAt: Double; var error: String?
}
