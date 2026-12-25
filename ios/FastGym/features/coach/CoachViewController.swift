import UIKit
import PhotosUI
import UniformTypeIdentifiers

/// SGym's Coach in UIKit: streamed answers with tool rows and inline cards,
/// a glass composer, and the authenticated `/coach/shared/stream` agent. Chats
/// live in the server's shared history, so web and iOS show the same ones.
/// Nothing here runs until Coach is opened; text updates are coalesced.
final class CoachViewController: UIViewController, UIScrollViewDelegate {
    private let store: GymStore
    private let initialConversation: [CoachChatMessage]?
    /// Set for Ask Coach in settings search: the same chat, limited to settings and never saved.
    private let settingsCoach: ProfileSettingsCoach?
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let emptyState = UIView()
    private let bottomBar = UIStackView()
    private var scrollToViewBottom: NSLayoutConstraint!
    private var scrollToComposer: NSLayoutConstraint!
    private let suggestions = CoachSuggestionStrip()
    private let suggestedLabel = UILabel()
    private let suggestionWrap = UIView()
    private let notice = CoachNoticeView()
    private let composer = CoachComposerView()

    private var threadStore: CoachThreadStore
    private var threads: [CoachThread] = []
    private var threadID = UUID().uuidString
    private var messages: [CoachChatMessage] = []
    /// Cached so the model pill and reply labels have real names before the list loads.
    private var models: [FastCoachModel] = (UserDefaults.standard.data(forKey: "FastGym.coach.models")).flatMap { try? JSONDecoder().decode([FastCoachModel].self, from: $0) } ?? []
    private var model: String? = UserDefaults.standard.string(forKey: "FastGym.coach.model")
    /// Admin accounts may type any OpenRouter model ID; the server enforces the same gate.
    private var canUseCustomModels = false
    /// Typed-in model IDs, newest first. The last 8 are kept.
    private var customModelIDs: [String] = UserDefaults.standard.stringArray(forKey: "FastGym.coach.customModels") ?? []
    private var pickerModels: [FastCoachModel] {
        guard canUseCustomModels else { return models }
        let custom = customModelIDs.filter { id in !models.contains { $0.id == id } }
        return models + custom.map { FastCoachModel(id: $0, label: $0, pricePerMillionUsd: nil) }
    }
    private var nextReadPrewarmAt: TimeInterval = 0
    private var streamTask: Task<Void, Never>?
    private var sendingID: UUID?
    private var trainingPlanRequested = false
    private var renderScheduled = false
    private var lastRender = Date.distantPast
    private var messageViews: [UUID: UIView] = [:]
    private var isFollowing = true
    private var canRetry = false
    /// Edits made on this chat's plan cards, by `CoachPlanBlock.stateKey`.
    private var planStates: [String: CoachPlanState] = [:]
    private var planSyncs: [String: Task<Void, Never>] = [:]
    private var persistScheduled = false
    /// Only the newest messages are built when a chat opens; earlier ones are
    /// added as the person scrolls up, so a long chat opens as fast as a short one.
    private var renderStart = 0
    private static let initialMessages = 12
    private var loadingEarlier = false
    private var resolvedNames: (version: Int, ids: [String: String?]) = (-1, [:])
    private var userProfile: UserProfile?
    private var trainingSetupAnswers: [String: String]?

    /// Keeps chat lines readable on a wide screen.
    private static let maximumChatWidth: CGFloat = 640

    private var isSending: Bool { sendingID != nil }
    private var tabBarHider: TabBarScrollHider?

    init(store: GymStore, initialConversation: [CoachChatMessage]? = nil, settingsCoach: ProfileSettingsCoach? = nil) {
        self.store = store
        self.initialConversation = initialConversation
        self.settingsCoach = settingsCoach
        threadStore = CoachThreadStore(key: settingsCoach == nil ? store.accountCacheKey.map { "FastGym.coach.\($0)" } : nil)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }
    isolated deinit { streamTask?.cancel() }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(weightUnitChanged), name: WeightUnit.didChange, object: nil)
        Task { await loadSettingsContext() }
        title = settingsCoach == nil ? "" : AppLanguage.text("Ask Coach")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.pageBackground

        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.delegate = self
        if settingsCoach == nil { tabBarHider = TabBarScrollHider(scrollView: scrollView, owner: self) }
        if #available(iOS 26.0, *) {
            scrollView.topEdgeEffect.style = .soft
            scrollView.bottomEdgeEffect.style = .soft
        }
        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.isLayoutMarginsRelativeArrangement = true
        contentStack.directionalLayoutMargins = .init(top: 12, leading: 16, bottom: 16, trailing: 16)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.addSubview(contentStack)
        buildEmptyState()

        suggestions.onSelect = { [weak self] prompt in self?.send(prompt) }
        notice.onRetry = { [weak self] in self?.regenerate() }
        notice.onDismiss = { [weak self] in self?.setNotice(nil) }
        composer.onTextChange = { [weak self] in
            guard let self, composer.textView.isFirstResponder,
                  !composer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            prewarmCoachReads()
        }
        composer.onSend = { [weak self] in self?.send() }
        composer.onRemoveAttachment = { [weak self] id in self?.composer.attachments.removeAll { $0.id == id } }
        composer.attachButton.menu = attachMenu()
        if settingsCoach != nil {
            composer.attachButton.isHidden = true
            suggestions.setPrompts(ProfileSettingsCoach.suggestions.map(AppLanguage.text))
        }
        let noticeWrap = UIView()
        noticeWrap.pin(notice, insets: .init(top: 0, leading: 14, bottom: 6, trailing: 14))
        noticeWrap.isHidden = true
        let composerWrap = UIView()
        composerWrap.pin(composer, insets: .init(top: 0, leading: 14, bottom: 6, trailing: 14))
        suggestedLabel.font = .preferredFont(forTextStyle: .caption1).withWeight(.medium)
        suggestedLabel.adjustsFontForContentSizeCategory = true
        suggestedLabel.textColor = .secondaryLabel
        suggestedLabel.text = "Suggested"
        let suggestionContent = CoachStyle.stack([suggestedLabel, suggestions], spacing: 7)
        suggestionWrap.pin(suggestionContent, insets: .init(top: 0, leading: 14, bottom: 10, trailing: 14))
        [suggestionWrap, noticeWrap, composerWrap].forEach(bottomBar.addArrangedSubview)
        bottomBar.axis = .vertical
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)
        if #available(iOS 26.0, *) {
            let interaction = UIScrollEdgeElementContainerInteraction()
            interaction.scrollView = scrollView
            interaction.edge = .bottom
            bottomBar.addInteraction(interaction)
        }

        let chatWidth = contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        chatWidth.priority = .defaultHigh
        scrollToViewBottom = scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        scrollToComposer = scrollView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentStack.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            contentStack.widthAnchor.constraint(lessThanOrEqualTo: scrollView.frameLayoutGuide.widthAnchor),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumChatWidth),
            chatWidth,
            bottomBar.centerXAnchor.constraint(equalTo: contentStack.centerXAnchor),
            bottomBar.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])

        updateScrollBoundary()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (screen: CoachViewController, _) in
            screen.updateScrollBoundary()
        }

        if settingsCoach == nil { threads = threadStore.loadMigratingLegacySessions() }
        #if DEBUG
        let demo = settingsCoach == nil ? Self.settingsDemo : nil
        #else
        let demo: [CoachChatMessage]? = nil
        #endif
        if let demo {
            messages = demo
        } else if let initialConversation {
            messages = initialConversation
            persist()
        } else if let latest = threads.max(by: { $0.updatedAt < $1.updatedAt }) {
            threadID = latest.id
            messages = latest.messages
            planStates = latest.planStates ?? [:]
        }
        renderStart = max(0, messages.count - Self.initialMessages)
        updateNavigation()
        render(animated: false)
        Task { await loadModels() }
        if demo == nil, settingsCoach == nil { Task { await syncThreads(refreshCurrent: initialConversation == nil) } }
        if let request = settingsCoach?.request.trimmingCharacters(in: .whitespacesAndNewlines), !request.isEmpty { send(request) }
    }

    #if DEBUG
    /// `-FastGymCoachSettingsDemo` opens Coach on a local chat (never saved) with one
    /// of each Coach settings card, for checking their layout.
    private static let settingsDemo: [CoachChatMessage]? = {
        guard ProcessInfo.processInfo.arguments.contains("-FastGymCoachSettingsDemo") else { return nil }
        func card(_ json: String) -> String { "\n\n:::sgym-ui app-setting\n\(json)\n:::\n\n" }
        let reply = "Switched you over. You can flip it back here any time."
            + card(#"{"setting":"weightUnit","value":"kg"}"#)
            + "And the rest reminder:"
            + card(#"{"setting":"restReminder","value":"on"}"#)
            + card(#"{"setting":"appearance","value":"light"}"#)
            + card(#"{"setting":"gymCheckIn","value":"off"}"#)
            + card(#"{"setting":"gymCheckInLink","value":"shortcuts://run-shortcut?name=Gym%20pass"}"#)
            + card(#"{"setting":"gymCheckInLink","value":"https://checkin.example-gym.com/app/open"}"#)
            + card(#"{"setting":"activityColor","value":"Blue"}"#)
            + card(#"{"setting":"appIcon","value":"Blue"}"#)
            + card(#"{"setting":"appleHealth","value":"on"}"#)
            + card(#"{"setting":"aiFeatures","value":"off"}"#)
            + card(#"{"setting":"settingAction","value":"exportData"}"#)
            + card(#"{"setting":"settingAction","value":"profilePhoto"}"#)
            + card(#"{"setting":"bodyMapAnatomy","value":"female"}"#)
            + card(#"{"setting":"displayName","value":"Sasha"}"#)
            + card(#"{"setting":"trainingSetup","value":"","updates":{"goal":"Strength","days":"4"}}"#)
            + card(#"{"setting":"coachMemory","value":""}"#)
        return [
            CoachChatMessage(role: .user, content: "switch me to kilos and turn on the rest reminder"),
            CoachChatMessage(role: .assistant, content: reply),
        ]
    }()
    #endif

    private func updateScrollBoundary() {
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        if largeText {
            scrollToViewBottom.isActive = false
            scrollToComposer.isActive = true
        } else {
            scrollToComposer.isActive = false
            scrollToViewBottom.isActive = true
        }
        updateStarterPrompts()
    }

    private func updateStarterPrompts() {
        let destination = scrollToComposer.isActive ? contentStack : bottomBar
        if suggestionWrap.superview !== destination {
            suggestionWrap.removeFromSuperview()
            if destination === contentStack {
                contentStack.addArrangedSubview(suggestionWrap)
            } else {
                bottomBar.insertArrangedSubview(suggestionWrap, at: 0)
            }
        }
        suggestionWrap.isHidden = !messages.isEmpty
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // At accessibility sizes, keep the scroll viewport above the composer so large text stays clear of its controls.
        let overlap = scrollToComposer.isActive ? 0 : max(0, view.bounds.maxY - bottomBar.frame.minY - view.safeAreaInsets.bottom)
        if abs(scrollView.contentInset.bottom - overlap) > 0.5 {
            let wasAtBottom = isNearBottom
            scrollView.contentInset.bottom = overlap
            scrollView.verticalScrollIndicatorInsets.bottom = overlap
            if wasAtBottom || isFollowing { scrollToBottom(animated: false) }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        prewarmCoachReads()
        tabBarHider?.reveal(animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !messages.isEmpty { scrollToBottom(animated: false) }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || navigationController?.isBeingDismissed == true { streamTask?.cancel() }
    }

    private func prewarmCoachReads() {
        guard AISettings.enabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= nextReadPrewarmAt else { return }
        nextReadPrewarmAt = now + 30
        Task { [weak self] in
            guard let self else { return }
            let _: Bool? = try? await store.featureAction("coach:prewarm")
        }
    }

    private func buildEmptyState() {
        let icon = UIImageView(image: UIImage(systemName: "sparkle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)))
        icon.tintColor = Theme.sgymAccent
        icon.contentMode = .center
        icon.backgroundColor = Theme.sgymAccentBackground
        icon.layer.cornerRadius = 22
        icon.clipsToBounds = true
        icon.widthAnchor.constraint(equalToConstant: 44).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 44).isActive = true
        icon.accessibilityElementsHidden = true
        let title = CoachStyle.label(settingsCoach == nil ? "SGym" : AppLanguage.text("Ask Coach"), font: .preferredFont(forTextStyle: .title3).withWeight(.semibold))
        let detail = CoachStyle.label(settingsCoach == nil ? "Ask about your training, progress, or next workout." : AppLanguage.text("Tell Coach what to change or ask where a setting lives. You review every change before it applies."), font: .preferredFont(forTextStyle: .subheadline), color: .secondaryLabel, lines: 0)
        detail.textAlignment = .center
        let stack = CoachStyle.stack([icon, title, detail], spacing: 8, alignment: .center)
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyState.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: emptyState.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: emptyState.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: emptyState.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: emptyState.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(greaterThanOrEqualTo: emptyState.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: emptyState.bottomAnchor, constant: -24),
        ])
    }

    // MARK: Import

    static let importPrompt = """
    I want to import workouts I logged somewhere else. I've attached screenshots or pasted my data below. Read every workout, with its date, exercises, sets, reps and weights, and show me a short summary of what you found. Once I confirm, log each one as a past workout on its original date.

    My data:

    """

    /// Profile's "Import data": a fresh chat with the import prompt ready to edit,
    /// so the person can add screenshots or paste data before sending.
    func startImport() {
        loadViewIfNeeded()
        guard !isSending else { return }
        if !messages.isEmpty { startNewThread() }
        composer.text = Self.importPrompt
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.composer.textView.becomeFirstResponder()
            self.composer.textView.selectedRange = NSRange(location: (self.composer.text as NSString).length, length: 0)
        }
    }

    /// Form check's "Ask Coach": a fresh chat with the set's key frames attached
    /// and a question ready to edit. Nothing is sent until the person sends it.
    func startDraft(_ text: String, attachments: [CoachAttachment]) {
        loadViewIfNeeded()
        guard !isSending else { return }
        if !messages.isEmpty { startNewThread() }
        composer.text = text
        composer.attachments = attachments
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.composer.textView.becomeFirstResponder()
            self.composer.textView.selectedRange = NSRange(location: (self.composer.text as NSString).length, length: 0)
        }
    }

    func startTrainingPlan() {
        loadViewIfNeeded()
        trainingPlanRequested = true
        sendTrainingPlanIfReady()
    }

    private func sendTrainingPlanIfReady(allowDraft: Bool = false) {
        guard trainingPlanRequested, !isSending, model != nil || allowDraft else { return }
        trainingPlanRequested = false
        startNewThread()
        let prompt = AppLanguage.text("Build me a starter training plan using my saved training setup. Outline a realistic first week and give me the exercises, sets, reps or durations, and rest for my first workout. Preview the plan so I can review it before saving.")
        if model == nil {
            composer.text = prompt
            setNotice(AppLanguage.text("Coach is unavailable. Try sending the starter plan request again in a moment."))
        } else {
            send(prompt)
        }
    }

    // MARK: Attachments

    private func attachMenu() -> UIMenu {
        UIMenu(children: [
            UIAction(title: AppLanguage.text("Form check"), image: UIImage(systemName: "figure.strengthtraining.traditional")) { [weak self] _ in
                guard let self else { return }
                self.view.endEditing(true)
                self.navigationController?.pushViewController(LiftFormViewController(store: self.store), animated: true)
            },
            UIAction(title: "Screenshots", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in self?.pickScreenshots() },
            UIAction(title: "Data file (CSV, text)", image: UIImage(systemName: "doc.text")) { [weak self] _ in self?.pickFiles() },
            UIAction(title: "Paste image", image: UIImage(systemName: "doc.on.clipboard")) { [weak self] _ in self?.pasteImages() },
        ])
    }

    private func pickScreenshots() {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 10
        config.selection = .ordered
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    private func pickFiles() {
        let types: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .json, .text]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        present(picker, animated: true)
    }

    private func pasteImages() {
        let images = UIPasteboard.general.images ?? []
        guard !images.isEmpty else {
            canRetry = false
            setNotice(UIPasteboard.general.hasStrings ? "Paste text straight into the message." : "There's no image to paste.")
            return
        }
        images.forEach(addImage)
    }

    private func nextScreenshotName() -> String {
        "Screenshot \(composer.attachments.filter { $0.kind == .image }.count + 1)"
    }

    private func addImage(_ image: UIImage) {
        let attachment = CoachAttachment(kind: .image, name: nextScreenshotName(), thumbnail: CoachAttachmentReader.thumbnail(image))
        composer.attachments.append(attachment)
        Task { [weak self] in
            let text = await CoachAttachmentReader.recognizeText(in: image)
            guard let self, let index = self.composer.attachments.firstIndex(where: { $0.id == attachment.id }) else { return }
            self.composer.attachments[index].text = text
            self.composer.attachments[index].failed = text == nil
        }
    }

    private func addFile(_ url: URL) {
        var attachment = CoachAttachment(kind: .file, name: url.lastPathComponent)
        attachment.text = CoachAttachmentReader.readFile(url)
        attachment.failed = attachment.text?.isEmpty != false
        if attachment.failed { attachment.text = nil }
        composer.attachments.append(attachment)
    }

    // MARK: Navigation

    private func updateNavigation() {
        composer.setModelTitle(modelName(model) ?? "Model")
        composer.modelButton.menu = UIMenu(title: "Model", children: modelActions())
        composer.modelButton.isEnabled = !models.isEmpty && !isSending
        if settingsCoach != nil {
            guard navigationItem.rightBarButtonItem == nil else { return }
            let close = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
            navigationItem.rightBarButtonItem = close
            return
        }
        let newChat = UIBarButtonItem(image: UIImage(systemName: "plus.message"), primaryAction: UIAction { [weak self] _ in self?.startNewThread() })
        newChat.accessibilityLabel = "New chat"
        newChat.isEnabled = !isSending
        var items: [UIMenuElement] = []
        if !models.isEmpty { items.append(UIMenu(title: "Model", image: UIImage(systemName: "brain.head.profile"), children: modelActions())) }
        items.append(UIAction(title: "Workout plans", image: UIImage(systemName: "list.bullet.clipboard")) { [weak self] _ in
            guard let self else { return }
            self.navigationController?.pushViewController(WorkoutLibraryViewController(store: self.store, plans: true), animated: true)
        })
        items.append(UIAction(title: "1RM calculator", image: UIImage(systemName: "function")) { [weak self] _ in
            self?.navigationController?.pushViewController(OneRepMaxViewController(), animated: true)
        })
        items.append(UIAction(title: "Show workout components", image: UIImage(systemName: "sparkles"), attributes: isSending ? .disabled : []) { [weak self] _ in self?.send(CoachDemo.prompt) })
        items.append(UIAction(title: "Previous chats", image: UIImage(systemName: "clock.arrow.circlepath")) { [weak self] _ in self?.showThreads() })
        items.append(UIMenu(options: .displayInline, children: [
            UIAction(title: "Clear current chat", image: UIImage(systemName: "trash"), attributes: messages.isEmpty || isSending ? [.destructive, .disabled] : .destructive) { [weak self] _ in self?.clearThread() },
        ]))
        let options = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: items))
        options.accessibilityLabel = "Chat options"
        navigationItem.rightBarButtonItems = [options, newChat]
    }

    private func modelActions() -> [UIMenuElement] {
        var actions: [UIMenuElement] = pickerModels.map { option in
            let action = UIAction(title: option.label, state: option.id == model ? .on : .off) { [weak self] _ in
                guard let self, !self.isSending else { return }
                self.model = option.id
                UserDefaults.standard.set(option.id, forKey: "FastGym.coach.model")
                self.updateNavigation()
            }
            if let price = option.pricePerMillionUsd {
                let usd = FloatingPointFormatStyle<Double>.Currency(code: "USD").locale(Locale(identifier: "en_US"))
                action.subtitle = "Est. \(price.input.formatted(usd)) in / \(price.output.formatted(usd)) out per 1M tokens"
            } else if !models.contains(where: { $0.id == option.id }) {
                action.subtitle = "Custom"
            }
            return action
        }
        if canUseCustomModels {
            actions.append(UIMenu(options: .displayInline, children: [
                UIAction(title: "Other model ID…", image: UIImage(systemName: "keyboard")) { [weak self] _ in self?.promptCustomModel() },
            ]))
        }
        return actions
    }

    /// Same shape the server accepts, e.g. `openai/gpt-oss-120b:nitro`.
    private static func isCustomModelID(_ id: String) -> Bool {
        id.count <= 128 && id.range(of: #"^[\w.-]+/[\w.:@+-]+$"#, options: .regularExpression) != nil
    }

    private func promptCustomModel() {
        let alert = UIAlertController(title: "Other model ID", message: "Any OpenRouter model ID, e.g. openai/gpt-5", preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "provider/model"
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.keyboardType = .URL
        }
        let use = UIAlertAction(title: "Use", style: .default) { [weak self, weak alert] _ in
            guard let self, !self.isSending,
                  let id = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  Self.isCustomModelID(id) else { return }
            if !self.models.contains(where: { $0.id == id }) {
                self.customModelIDs = Array(([id] + self.customModelIDs.filter { $0 != id }).prefix(8))
                UserDefaults.standard.set(self.customModelIDs, forKey: "FastGym.coach.customModels")
            }
            self.model = id
            UserDefaults.standard.set(id, forKey: "FastGym.coach.model")
            self.updateNavigation()
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(use)
        present(alert, animated: true)
    }

    private func modelName(_ id: String?) -> String? {
        guard let id, !id.isEmpty else { return nil }
        if let match = pickerModels.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) { return match.label }
        // Older replies name models the server no longer offers; tidy the id.
        let last = id.components(separatedBy: "/").last ?? id
        return last.replacingOccurrences(of: ":free", with: "").split(separator: "-").map { part in
            part.first?.isNumber == true ? String(part) : part.prefix(1).uppercased() + part.dropFirst()
        }.joined(separator: " ")
    }

    private func loadModels() async {
        do {
            models = try await store.featureQuery("coachModels:listAllowed")
            let customAllowed: Bool? = try? await store.featureQuery("coachModels:customModelAccess")
            canUseCustomModels = customAllowed ?? false
            if let data = try? JSONEncoder().encode(models) { UserDefaults.standard.set(data, forKey: "FastGym.coach.models") }
            // Replies saved before the list loaded show the real model names now;
            // only their footers change, so nothing is rebuilt.
            if !isSending, !messages.isEmpty { render(animated: false) }
            if model == nil || !pickerModels.contains(where: { $0.id == model }) { model = models.first?.id }
            if models.isEmpty { setNotice("No Coach models are enabled.", cancelled: false) }
        } catch {
            setNotice(error.localizedDescription, cancelled: false)
        }
        updateNavigation()
        sendTrainingPlanIfReady(allowDraft: true)
    }

    // MARK: Threads

    private func persist() {
        guard settingsCoach == nil else { return }
        #if DEBUG
        if Self.settingsDemo != nil { return }
        #endif
        let title = CoachThreadStore.title(for: messages)
        if let index = threads.firstIndex(where: { $0.id == threadID }) {
            threads[index].messages = messages
            threads[index].title = title
            threads[index].updatedAt = Date()
            threads[index].planStates = planStates.isEmpty ? nil : planStates
        } else if !messages.isEmpty {
            threads.append(CoachThread(id: threadID, title: title, messages: messages, updatedAt: Date(), planStates: planStates.isEmpty ? nil : planStates))
        }
        threadStore.save(threads)
        threads = threadStore.load()
    }

    private func startNewThread() {
        guard !isSending else { return }
        persist()
        threadID = UUID().uuidString
        messages = []
        planStates = [:]
        setNotice(nil)
        resetTranscript()
    }

    private func clearThread() {
        guard !isSending else { return }
        deleteRemote(threadID)
        threads.removeAll { $0.id == threadID }
        threadStore.save(threads)
        threadID = UUID().uuidString
        messages = []
        planStates = [:]
        setNotice(nil)
        resetTranscript()
    }

    private func showThreads() {
        persist()
        let list = CoachThreadListViewController(threads: threads, selectedID: threadID)
        list.onSelect = { [weak self] thread in
            guard let self, !self.isSending else { return }
            self.threadID = thread.id
            self.messages = thread.messages
            self.planStates = thread.planStates ?? [:]
            self.setNotice(nil)
            self.resetTranscript()
            if thread.synced == true { Task { await self.loadRemoteMessages(thread.id) } }
        }
        list.onNew = { [weak self] in self?.startNewThread() }
        list.onDelete = { [weak self] id in
            guard let self else { return }
            self.deleteRemote(id)
            self.threads.removeAll { $0.id == id }
            self.threadStore.save(self.threads)
            if id == self.threadID, !self.isSending {
                self.threadID = UUID().uuidString
                self.messages = []
                self.planStates = [:]
                self.resetTranscript()
            }
        }
        let navigation = UINavigationController(rootViewController: list)
        navigation.sheetPresentationController?.detents = [.medium(), .large()]
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        present(navigation, animated: true)
    }

    // MARK: Shared history

    /// Loads the account's chats from the server, the same list web shows.
    /// Chats saved only on this iPhone before shared history stay listed.
    private func syncThreads(refreshCurrent: Bool) async {
        let args: [String: Any] = ["paginationOpts": ["numItems": 50, "cursor": NSNull()]]
        guard let page: SharedCoachThreadPage = try? await store.featureQuery("sharedCoach:list", args: args) else { return }
        let remote = Set(page.page.map(\.id))
        // A synced chat missing from the list was deleted on another device.
        threads.removeAll { $0.synced == true && !remote.contains($0.id) && $0.id != threadID }
        for row in page.page {
            let updated = Date(timeIntervalSince1970: row.updatedAt / 1000)
            if let index = threads.firstIndex(where: { $0.id == row.id }) {
                threads[index].title = row.title
                threads[index].updatedAt = max(threads[index].updatedAt, updated)
                threads[index].synced = true
            } else {
                threads.append(CoachThread(id: row.id, title: row.title, messages: [], updatedAt: updated, synced: true))
            }
        }
        threadStore.save(threads)
        threads = threadStore.load()
        if refreshCurrent, remote.contains(threadID) { await loadRemoteMessages(threadID) }
    }

    /// Replaces the open chat with the server's copy, which may include turns
    /// sent from web. Attachment names and text stay from this device's copy.
    private func loadRemoteMessages(_ id: String) async {
        let args: [String: Any] = ["clientId": id, "paginationOpts": ["numItems": 50, "cursor": NSNull()]]
        guard let page: SharedCoachMessagePage = try? await store.featureQuery("sharedCoach:messages", args: args),
              id == threadID, !isSending else { return }
        let local = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var loaded = page.page.reversed().map { remote -> CoachChatMessage in
            let message = remote.chatMessage
            guard message.role == .user, let saved = local[message.id] else { return message }
            return saved
        }
        if page.running, let pending = page.pending, !pending.content.isEmpty || !(pending.tools ?? []).isEmpty {
            var reply = pending.chatMessage
            reply.incomplete = true
            loaded.append(reply)
            setNotice("Coach is still answering this chat. Reopen it to see the rest.")
        }
        guard !loaded.isEmpty, loaded.map(\.content) != messages.map(\.content) else { return }
        messages = loaded
        persist()
        resetTranscript()
    }

    private func markSynced() {
        guard let index = threads.firstIndex(where: { $0.id == threadID }), threads[index].synced != true else { return }
        threads[index].synced = true
        threadStore.save(threads)
    }

    /// Deleting a chat removes it from the shared history too, as on web.
    private func deleteRemote(_ id: String) {
        Task { try? await store.coachMutation("sharedCoach:remove", args: ["clientId": id]) }
    }

    private func resetTranscript() {
        messageViews.values.forEach { $0.removeFromSuperview() }
        messageViews = [:]
        isFollowing = true
        renderStart = max(0, messages.count - Self.initialMessages)
        render(animated: false)
        updateNavigation()
        scrollToBottom(animated: false)
    }

    // MARK: Rendering

    /// Coalesces streamed chunks to at most ~12 layout passes a second.
    private func scheduleRender() {
        guard !renderScheduled else { return }
        renderScheduled = true
        let delay = max(0, 0.08 - Date().timeIntervalSince(lastRender))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.renderScheduled = false
            self.render(animated: true)
        }
    }

    @objc private func weightUnitChanged() {
        messageViews.values.forEach { $0.removeFromSuperview() }
        messageViews.removeAll()
        render(animated: false)
    }

    private func render(animated: Bool, follow: Bool? = nil) {
        lastRender = Date()
        let follow = follow ?? isFollowing
        renderStart = min(renderStart, max(0, messages.count - 1))
        if messages.isEmpty {
            if emptyState.superview == nil {
                contentStack.insertArrangedSubview(emptyState, at: 0)
                emptyState.heightAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor, constant: -300).isActive = true
            }
        } else {
            emptyState.removeFromSuperview()
        }
        let ids = Set(messages.map(\.id))
        for (id, view) in messageViews where !ids.contains(id) {
            view.removeFromSuperview()
            messageViews[id] = nil
        }
        let offset = emptyState.superview == nil ? 0 : 1
        for (index, message) in messages[renderStart...].enumerated() {
            let messageIndex = renderStart + index
            let isNew = messageViews[message.id] == nil
            let view = messageViews[message.id] ?? makeView(for: message, at: messageIndex)
            messageViews[message.id] = view
            if contentStack.arrangedSubviews.count <= offset + index || contentStack.arrangedSubviews[offset + index] !== view {
                contentStack.insertArrangedSubview(view, at: offset + index)
            }
            if let assistant = view as? CoachAssistantMessageView {
                assistant.configure(message, isSending: message.id == sendingID, isLast: messageIndex == messages.count - 1, animated: animated)
            }
            if isNew && animated { CoachStyle.reveal(view) }
        }
        // Starter prompts float above the composer on an empty chat only;
        // follow-ups are listed under the reply they belong to.
        updateStarterPrompts()
        suggestions.isEnabled = !isSending
        composer.isSending = isSending
        if follow {
            view.layoutIfNeeded()
            scrollToBottom(animated: animated && !UIAccessibility.isReduceMotionEnabled)
        }
    }

    /// Builds the next batch of earlier messages above the ones on screen and
    /// keeps the visible content where it was.
    private func loadEarlierMessages() {
        guard renderStart > 0, !loadingEarlier else { return }
        loadingEarlier = true
        let before = scrollView.contentSize.height
        renderStart = max(0, renderStart - 10)
        render(animated: false, follow: false)
        view.layoutIfNeeded()
        scrollView.contentOffset.y += scrollView.contentSize.height - before
        loadingEarlier = false
    }

    private func makeView(for message: CoachChatMessage, at index: Int) -> UIView {
        guard message.role == .assistant else {
            let bubble = CoachUserBubbleView()
            bubble.configure(message.content, attachments: message.attachmentNames)
            return bubble
        }
        let prompt = index > 0 && messages[index - 1].role == .user ? messages[index - 1].content : ""
        return CoachAssistantMessageView(actions: messageActions, isMusclePrompt: CoachActivity.isMuscleFocused(prompt))
    }

    private lazy var messageActions = CoachMessageActions(
        copy: { message in UIPasteboard.general.string = CoachInlineContent.plainText(message.content) },
        regenerate: nil,
        modelName: { [weak self] id in self?.modelName(id ?? self?.model) },
        cards: CoachCardActions(
            openSession: { [weak self] id in
                guard let self, !id.hasPrefix("demo") else { return }
                self.navigationController?.pushViewController(PastWorkoutViewController(store: self.store, id: id), animated: true)
            },
            addableExercise: { [weak self] name, id in
                // Demo cards are samples; they never touch the live workout.
                guard let self, let session = self.store.session, id?.hasPrefix("demo") != true else { return nil }
                let match = self.store.catalog.first { $0.id == id } ?? PlanExerciseMatcher.resolve(name, catalog: self.store.catalog)
                guard let match, !session.exercises.contains(where: { $0.exerciseId == match.id }) else { return nil }
                return match.id
            },
            addExercise: { [weak self] id in (try? self?.store.addExercise(id)) != nil },
            hasActiveWorkout: { [weak self] in self?.store.session != nil },
            importPlan: { [weak self] plan in
                guard let self else { return [] }
                guard !plan.id.hasPrefix("demo") else { throw ConvexError(message: "This is a sample plan. Ask Coach for a plan to add it to your workout.") }
                return try await self.store.importPlan(plan)
            },
            openWorkout: { [weak self] in self?.navigationController?.popToRootViewController(animated: true) },
            hasCatalog: { [weak self] in self?.store.catalogReady == true },
            planState: { [weak self] key in self?.planStates[key] },
            savePlanState: { [weak self] block, state, sync in self?.savePlanState(block, state, sync: sync) },
            resolveExercise: { [weak self] name, id in self?.resolveExercise(name, id: id) },
            alternatives: { [weak self] current, sets, used in
                guard let self else { return [] }
                return CoachPlanEditing.alternatives(to: current, sets: sets, excluding: used, catalog: self.store.catalog, recent: self.store.recent)
            },
            exerciseHistory: { [weak self] id in
                guard let self else { return [] }
                if let cached = self.store.cachedHistory(id) { return cached }
                return (try? await self.store.loadHistory(id)) ?? []
            },
            pickExercise: { [weak self] title, suggested, onPick in
                guard let self else { return }
                let picker = CoachExercisePickerViewController(title: title, catalog: self.store.catalog, recent: self.store.recent, suggested: suggested, onPick: onPick)
                let navigation = UINavigationController(rootViewController: picker)
                navigation.sheetPresentationController?.detents = [.large()]
                self.present(navigation, animated: true)
            },
            draftMessage: { [weak self] text in
                guard let self else { return }
                self.composer.text = text
                self.composer.textView.becomeFirstResponder()
                self.composer.textView.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            },
            openExercise: { [weak self] exercise in
                guard let self else { return }
                self.navigationController?.pushViewController(ExerciseLogViewController(store: self.store, browsing: exercise), animated: true)
            },
            sendMessage: { [weak self] text in
                // send() stops a reply in progress; a card tap must never do that.
                guard let self, !self.isSending else { return }
                self.send(text)
            },
            appSettings: CoachAppSettingActions(
                store: { [weak self] in self?.store },
                userProfile: { [weak self] in self?.userProfile },
                updateUserProfile: { [weak self] mutate in
                    guard let self else { return }
                    var profile = self.userProfile ?? UserProfile()
                    mutate(&profile)
                    self.userProfile = profile
                },
                trainingSetup: { [weak self] in self?.trainingSetupAnswers },
                updateTrainingSetup: { [weak self] updated in
                    self?.trainingSetupAnswers = updated
                },
                openSetting: { [weak self] row in self?.openProfileSetting(row, run: false) },
                runSetting: { [weak self] row in self?.openProfileSetting(row, run: true) },
                settingApplied: { [weak self] key in self?.settingsCoach?.onApplied(key) }
            )
        ),
        sendFollowUp: { [weak self] prompt in self?.send(prompt) },
        planningTraces: { [weak self] in self.map { PlanningTraces.make(store: $0.store, sessionLength: false) } ?? [] }
    )

    // MARK: Plans

    /// Name matching scans the whole library, so each name is resolved once per catalog version.
    private func resolveExercise(_ name: String, id: String?) -> CatalogExercise? {
        if let id, let exact = store.catalog.first(where: { $0.id == id }) { return exact }
        if resolvedNames.version != store.catalogVersion { resolvedNames = (store.catalogVersion, [:]) }
        if let cached = resolvedNames.ids[name] { return cached.flatMap { id in store.catalog.first { $0.id == id } } }
        let match = PlanExerciseMatcher.resolve(name, catalog: store.catalog)
        if store.catalogReady { resolvedNames.ids[name] = .some(match?.id) }
        return match
    }

    private func savePlanState(_ block: CoachPlanBlock, _ state: CoachPlanState, sync: Bool) {
        planStates[block.stateKey] = state
        if !persistScheduled {
            persistScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                self.persistScheduled = false
                if !self.isSending { self.persist() }
            }
        }
        guard sync, block.isSaved, let id = block.id, !state.kept.isEmpty else { return }
        // The saved plan follows the card, so Workout plans shows it as edited.
        // Best effort: an older server or a dropped connection keeps the local edit.
        let exercises: [[String: Any]] = state.kept.map { item in
            var exercise: [String: Any] = ["exerciseName": item.exercise.exerciseName, "sets": item.exercise.sets.map { set -> [String: Any] in
                var fields: [String: Any] = [:]
                if let reps = set.reps { fields["reps"] = reps }
                if let weight = set.weightLb { fields["weightLb"] = weight }
                if let minutes = set.durationMinutes { fields["durationMinutes"] = minutes }
                if let miles = set.distanceMiles { fields["distanceMiles"] = miles }
                if let seconds = set.durationSeconds { fields["durationSeconds"] = seconds }
                if let notes = set.notes { fields["notes"] = notes }
                return fields
            }]
            if let notes = item.exercise.notes { exercise["notes"] = notes }
            return exercise
        }
        planSyncs[id]?.cancel()
        planSyncs[id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1_200))
            guard !Task.isCancelled, let self else { return }
            let _: Ack? = try? await self.store.featureMutation("plannedWorkouts:updateMine", args: ["plannedWorkoutId": id, "exercises": exercises])
        }
    }

    /// What Coach should know without a tool call: the live workout and any
    /// plan the person changed on its card.
    private func loadSettingsContext() async {
        if userProfile == nil, let me: UserProfile = try? await store.featureQuery("users:me") {
            userProfile = me
        }
        if trainingSetupAnswers == nil, let setup: TrainingSetupSnapshot = try? await store.featureQuery("coachMemory:trainingSetup") {
            trainingSetupAnswers = setup.answers
        }
    }

    private func requestContext() -> String {
        var lines: [String] = []
        if let session = store.session {
            let started = Date(timeIntervalSince1970: session.startedAt / 1000).formatted(date: .omitted, time: .shortened)
            lines.append("A workout is in progress (started \(started)) with \(session.exercises.count) exercises:")
            for exercise in session.exercises.sorted(by: { $0.order < $1.order }) {
                let sets = exercise.loggedSets.map { set -> String in
                    let metrics = set.metrics
                    switch metrics.kind {
                    case "holds": return "\(Format.load(metrics.durationSeconds)) sec"
                    case "cardio", "activity": return "\(Format.load(metrics.durationMinutes)) min" + (metrics.distanceMiles > 0 ? " \(Format.load(metrics.distanceMiles)) mi" : "")
                    default: return "\(Format.load(metrics.reps))@\(Format.load(metrics.weightLb))lb"
                    }
                }
                lines.append("- \(exercise.name): \(sets.isEmpty ? "no sets logged yet" : sets.joined(separator: ", "))")
            }
        } else {
            lines.append("No workout is in progress.")
        }
        let edited = planStates.values.filter(\.isEdited).sorted { $0.title < $1.title }
        if !edited.isEmpty {
            lines.append("Plan edits the user made in the app (latest version of each plan):")
            lines.append(contentsOf: edited.prefix(5).map { "- " + $0.summary })
        }
        let workoutSummary = String(lines.joined(separator: "\n").prefix(9_000))
        let payload: [String: Any] = [
            "workout": workoutSummary,
            "appSettings": AppSettingsSnapshot.dictionary(user: userProfile, trainingSetup: trainingSetupAnswers),
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload),
           let encoded = String(data: data, encoding: .utf8) {
            return String(encoded.prefix(12_000))
        }
        return workoutSummary
    }

    // MARK: Scrolling

    private var isNearBottom: Bool {
        let visibleBottom = scrollView.contentOffset.y + scrollView.bounds.height - scrollView.adjustedContentInset.bottom
        return scrollView.contentSize.height - visibleBottom < 56
    }

    private func scrollToBottom(animated: Bool) {
        let top = -scrollView.adjustedContentInset.top
        let target = messages.isEmpty ? top : max(top, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
        guard abs(scrollView.contentOffset.y - target) > 0.5 else { return }
        if animated {
            UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
                self.scrollView.contentOffset.y = target
            }
        } else {
            scrollView.contentOffset.y = target
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.isTracking || scrollView.isDecelerating else { return }
        isFollowing = isNearBottom
        if renderStart > 0, scrollView.contentOffset.y + scrollView.adjustedContentInset.top < 400 { loadEarlierMessages() }
    }

    // MARK: Notice

    private func setNotice(_ message: String?, cancelled: Bool = false) {
        if let message {
            notice.configure(message: message, cancelled: cancelled, canRetry: canRetry && !cancelled)
        }
        // Hide the wrapper: a hidden banner inside it would still hold its height.
        guard let wrap = notice.superview else { return }
        let hidden = message == nil
        guard wrap.isHidden != hidden else { return }
        let changes = {
            wrap.isHidden = hidden
            wrap.alpha = hidden ? 0 : 1
            self.view.layoutIfNeeded()
        }
        if UIAccessibility.isReduceMotionEnabled { changes() } else {
            UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseOut, animations: changes)
        }
    }

    // MARK: Sending

    /// Resends a turn that failed. A finished answer can't be regenerated: the
    /// server's history already holds it, as on web.
    private func regenerate() {
        guard !isSending, let last = messages.last, last.role == .user else { return }
        messages.removeLast()
        send(last.content, resending: last)
    }

    /// Sends typed text (or a suggestion) with the composer's attachments.
    /// A regenerated message keeps the attachment text it was first sent with.
    /// Shows a Settings row from a Coach card (and runs it, for Export data and the like).
    private func openProfileSetting(_ row: ProfileSettingRow, run: Bool) {
        if let settingsCoach { return settingsCoach.onOpen(row, run) }
        // MainTabBarController is a plain container, not a UITabBarController,
        // so `tabBarController` is always nil; walk up to it instead.
        let tabs = sequence(first: self as UIViewController, next: { $0.parent ?? $0.presentingViewController })
            .lazy.compactMap { $0 as? MainTabBarController }.first
            ?? (view.window?.rootViewController as? MainTabBarController)
        guard let tabs else { return }
        if tabs.presentedViewController != nil {
            tabs.dismiss(animated: true) { tabs.openProfileSetting(row, run: run) }
        } else {
            tabs.openProfileSetting(row, run: run)
        }
    }

    private func send(_ override: String? = nil, resending previous: CoachChatMessage? = nil) {
        if isSending {
            streamTask?.cancel()
            // The server keeps running a reply nobody is watching; stop it there too.
            let id = threadID
            if settingsCoach == nil { Task { try? await store.coachMutation("sharedCoach:cancel", args: ["clientId": id]) } }
            return
        }
        let usesComposer = override == nil
        if usesComposer, !composer.canSend { return }
        var userMessage = CoachChatMessage(role: .user, content: (override ?? composer.text).trimmingCharacters(in: .whitespacesAndNewlines))
        var truncated = false
        if let previous {
            userMessage.attachmentNames = previous.attachmentNames
            userMessage.attachedText = previous.attachedText
        } else if usesComposer, !composer.attachments.isEmpty {
            let combined = CoachAttachmentReader.combinedText(composer.attachments, typed: userMessage.content.isEmpty ? "Here is my workout data." : userMessage.content)
            userMessage.attachmentNames = composer.attachments.map(\.name)
            userMessage.attachedText = combined.text.isEmpty ? nil : combined.text
            truncated = combined.truncated
            if userMessage.content.isEmpty { userMessage.content = "Here is my workout data." }
        }
        let text = userMessage.requestContent
        guard !text.isEmpty else { return }
        let isDemo = settingsCoach == nil && text.caseInsensitiveCompare(CoachDemo.prompt) == .orderedSame
        if settingsCoach != nil, let answer = ProfileSettingsCoach.localAnswer(to: text) {
            if usesComposer { composer.text = "" }
            setNotice(nil)
            messages += [userMessage, CoachChatMessage(role: .assistant, content: answer)]
            isFollowing = true
            render(animated: true)
            return
        }
        // Settings opens with a question already asked, so it waits for the model list instead.
        guard isDemo || settingsCoach != nil || model != nil else {
            canRetry = false
            setNotice("Coach models are still loading. Try again in a moment.")
            Task { await loadModels() }
            return
        }
        let history = messages.filter { !$0.incomplete && !$0.content.isEmpty }.suffix(30).map { ["role": $0.role.rawValue, "content": $0.requestContent] }
        if usesComposer { composer.text = ""; composer.attachments = [] }
        setNotice(truncated ? "Only part of the attached data fit in one message. Send the rest in another message." : nil)
        messages.append(userMessage)
        let reply = CoachChatMessage(role: .assistant, content: "")
        messages.append(reply)
        sendingID = reply.id
        isFollowing = true
        persist()
        updateNavigation()
        render(animated: true)

        streamTask = Task { [weak self] in
            guard let self else { return }
            let started = Date()
            do {
                let completion = isDemo ? try await self.playDemo(reply.id)
                    : self.settingsCoach != nil ? try await self.answerSettings(text, history: history, replyID: reply.id)
                    : try await self.stream(text: text, history: history, requestID: userMessage.id.uuidString, replyID: reply.id)
                if !isDemo, self.settingsCoach == nil { self.markSynced() }
                self.update(reply.id) { message in
                    message.responseDuration = Date().timeIntervalSince(started)
                    message.model = completion.model ?? (isDemo ? nil : self.model)
                    message.followUps = completion.followUps
                    message.tokenUsage = completion.usage
                    CoachActivity.settle(&message.activity)
                }
            } catch {
                let cancelled = Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
                if cancelled, let index = self.messages.firstIndex(where: { $0.id == reply.id }), !self.messages[index].content.isEmpty || !self.messages[index].activity.isEmpty {
                    self.messages[index].incomplete = true
                    self.messages[index].responseDuration = Date().timeIntervalSince(started)
                    CoachActivity.settle(&self.messages[index].activity)
                } else {
                    // A partial answer after a failure would read as complete.
                    self.messages.removeAll { $0.id == reply.id }
                }
                self.canRetry = !cancelled
                self.setNotice(cancelled ? (self.settingsCoach == nil ? "Changes Coach already saved stay saved." : AppLanguage.text("No setting was changed.")) : error.localizedDescription, cancelled: cancelled)
            }
            self.sendingID = nil
            self.streamTask = nil
            self.persist()
            self.updateNavigation()
            self.render(animated: true)
            self.sendTrainingPlanIfReady()
            if !isDemo, self.settingsCoach == nil { await self.store.refreshSession() }
        }
    }

    private func update(_ id: UUID, _ change: (inout CoachChatMessage) -> Void) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        change(&messages[index])
    }

    private struct Completion {
        var model: String?
        var followUps: [String] = []
        var usage: CoachTokenUsage?
    }

    /// Settings mode answers in one piece, usually within a few seconds; nothing is saved to the chat history.
    private func answerSettings(_ text: String, history: [[String: String]], replyID: UUID) async throws -> Completion {
        async let settings: Void = loadSettingsContext()
        if model == nil {
            if models.isEmpty { await loadModels() }
            model = model ?? models.first?.id
            updateNavigation()
        }
        guard let model else { throw ConvexError(message: AppLanguage.text("No Coach models are enabled.")) }
        await settings
        let plain = history.suffix(8).map { ["role": $0["role"] ?? "user", "content": CoachInlineContent.plainText($0["content"] ?? "")] }
        let reply = try await ProfileSettingsCoach.ask(
            store: store, question: text, model: model, history: plain,
            appSettings: AppSettingsSnapshot.dictionary(user: userProfile, trainingSetup: trainingSetupAnswers)
        )
        try Task.checkCancellation()
        update(replyID) {
            $0.content = reply.message
            $0.activity = reply.activity
        }
        return Completion(model: reply.model, followUps: reply.followUps)
    }

    private struct CoachOIDCTokenFailure: LocalizedError {
        var message: String
        var canRetry: Bool
        var errorDescription: String? { message }
    }

    private func stream(text: String, history: [[String: String]], requestID: String, replyID: UUID) async throws -> Completion {
        try AISettings.requireEnabled()
        guard let model else { throw ConvexError(message: "Choose a Coach model first.") }
        await loadSettingsContext()
        let token = try await store.coachToken()
        // Built once: the server rejects a reused request ID whose context changed.
        let context = requestContext()
        do {
            return try await streamAttempt(text: text, history: history, requestID: requestID, context: context, replyID: replyID, model: model, token: token)
        } catch let error as CoachOIDCTokenFailure where error.canRetry {
            // Retry only when the server rejected auth before sending any
            // response or tool activity. Replaying after progress could repeat a write.
            let refreshedToken = try await store.refreshCoachToken()
            return try await streamAttempt(text: text, history: history, requestID: requestID, context: context, replyID: replyID, model: model, token: refreshedToken)
        } catch let error as CoachOIDCTokenFailure {
            throw ConvexError(message: error.message)
        }
    }

    private func streamAttempt(
        text: String,
        history: [[String: String]],
        requestID: String,
        context: String,
        replyID: UUID,
        model: String,
        token: String
    ) async throws -> Completion {
        var endpoint = URLComponents(url: store.deployment, resolvingAgainstBaseURL: false)!
        endpoint.host = endpoint.host?.replacingOccurrences(of: ".convex.cloud", with: ".convex.site")
        try AISettings.requireEnabled()
        endpoint.path = "/coach/shared/stream"
        var request = URLRequest(url: endpoint.url!)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        // The shared route accepts exactly these fields, the same ones web sends.
        // The request ID makes a retried POST attach to the same server run.
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "message": text, "model": model, "history": history,
            "conversationId": threadID, "requestId": requestID,
            "timeZone": TimeZone.autoupdatingCurrent.identifier,
            "context": context,
        ])
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(statusCode) else {
            var body = ""
            for try await line in bytes.lines { body += line }
            let message = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["error"] as? String
            let resolvedMessage = message ?? "Coach couldn’t connect. Try again, or sign in again if your session expired."
            if Self.isOIDCTokenVerificationFailure(resolvedMessage) {
                throw CoachOIDCTokenFailure(message: resolvedMessage, canRetry: statusCode == 401 || statusCode == 403)
            }
            throw ConvexError(message: resolvedMessage)
        }
        var parser = CoachEventStreamParser()
        var receivedProgress = false
        for try await byte in bytes {
            try Task.checkCancellation()
            if let event = parser.append(byte) {
                if event.name == "error",
                   let payload = try? JSONSerialization.jsonObject(with: Data(event.data.utf8)) as? [String: Any],
                   let message = payload["message"] as? String,
                   Self.isOIDCTokenVerificationFailure(message) {
                    throw CoachOIDCTokenFailure(message: message, canRetry: !receivedProgress)
                }
                receivedProgress = true
                if let done = try consume(event, replyID: replyID) { return done }
            }
        }
        if let event = parser.finish() {
            if event.name == "error",
               let payload = try? JSONSerialization.jsonObject(with: Data(event.data.utf8)) as? [String: Any],
               let message = payload["message"] as? String,
               Self.isOIDCTokenVerificationFailure(message) {
                throw CoachOIDCTokenFailure(message: message, canRetry: !receivedProgress)
            }
            if let done = try consume(event, replyID: replyID) { return done }
        }
        throw ConvexError(message: "The response was interrupted. Ask Coach to continue.")
    }

    private static func isOIDCTokenVerificationFailure(_ message: String) -> Bool {
        message.localizedCaseInsensitiveContains("Could not verify OIDC token")
    }

    private func consume(_ event: CoachEventStreamParser.Event, replyID: UUID) throws -> Completion? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(event.data.utf8)) as? [String: Any] else { return nil }
        switch event.name {
        case "chunk":
            guard let content = json["content"] as? String, !content.isEmpty else { return nil }
            update(replyID) { $0.content += content }
            scheduleRender()
        case "activity":
            if json["type"] as? String == "memory_updated" {
                CoachMemoryToast.show(in: view)
                return nil
            }
            if json["type"] as? String == "ui" {
                // Charts built from the real tool data arrive here, not in the text.
                guard let block = CoachChartEvent.block(from: json) else { return nil }
                update(replyID) { $0.content += block }
            } else {
                update(replyID) { CoachActivity.apply(json, to: &$0.activity) }
            }
            scheduleRender()
        case "error":
            throw ConvexError(message: json["message"] as? String ?? "Coach couldn’t respond.")
        case "done":
            let usage = json["usage"] as? [String: Any]
            return Completion(
                model: json["model"] as? String,
                followUps: json["followUps"] as? [String] ?? [],
                usage: (usage?["input"] as? NSNumber).flatMap { input in (usage?["output"] as? NSNumber).map { CoachTokenUsage(input: input.intValue, output: $0.intValue) } }
            )
        default:
            break
        }
        return nil
    }

    /// SGym's offline UI demo: every card from sample data, no request sent.
    private func playDemo(_ replyID: UUID) async throws -> Completion {
        try await Task.sleep(for: .milliseconds(650))
        var tool = CoachActivityStep(kind: .tool, title: "Offline UI preview", detail: "Simulated tool call; no request is sent.", tool: "Demo training data")
        update(replyID) { $0.activity = [tool] }
        scheduleRender()
        try await Task.sleep(for: .milliseconds(900))
        tool.status = .done
        tool.milliseconds = 900
        tool.result = "Sample training data for the offline UI demo."
        update(replyID) { $0.activity = [tool] }
        scheduleRender()
        try await Task.sleep(for: .milliseconds(500))
        var rest = Substring(CoachDemo.response)
        while !rest.isEmpty {
            try Task.checkCancellation()
            let end = rest.index(rest.startIndex, offsetBy: min(48, rest.count))
            let chunk = String(rest[..<end])
            update(replyID) { $0.content += chunk }
            scheduleRender()
            rest = rest[end...]
            try await Task.sleep(for: .milliseconds(30))
        }
        return Completion(followUps: ["How do I add a plan to my workout?", "What should I train today?"])
    }
}

extension CoachViewController: PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        Task { [weak self] in
            // Load in the picked order so "Screenshot 1" is the first one chosen.
            for result in results where result.itemProvider.canLoadObject(ofClass: UIImage.self) {
                let image: UIImage? = await withCheckedContinuation { continuation in
                    result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in continuation.resume(returning: object as? UIImage) }
                }
                if let image { self?.addImage(image) }
            }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        urls.forEach(addFile)
    }
}

/// Saved chats, newest first. Swipe to delete.
final class CoachThreadListViewController: UITableViewController {
    var onSelect: ((CoachThread) -> Void)?
    var onNew: (() -> Void)?
    var onDelete: ((String) -> Void)?
    private var threads: [CoachThread]
    private let selectedID: String

    init(threads: [CoachThread], selectedID: String) {
        self.threads = threads.sorted { $0.updatedAt > $1.updatedAt }
        self.selectedID = selectedID
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = Theme.pageBackground
        title = "Chats"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 1 : max(threads.count, 1) }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { section == 1 ? "Previous chats" : nil }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var content = cell.defaultContentConfiguration()
        if indexPath.section == 0 {
            content.text = "New chat"
            content.image = UIImage(systemName: "plus.message")
            content.textProperties.font = .preferredFont(forTextStyle: .headline)
        } else if threads.isEmpty {
            content.text = "No saved chats yet"
            content.textProperties.color = .secondaryLabel
        } else {
            let thread = threads[indexPath.row]
            let selected = thread.id == selectedID
            content.text = thread.title
            content.textProperties.numberOfLines = 1
            content.secondaryText = thread.updatedAt.formatted(.relative(presentation: .named))
            content.secondaryTextProperties.color = .secondaryLabel
            content.image = UIImage(systemName: selected ? "checkmark.circle.fill" : "bubble.left.and.bubble.right")
            content.imageProperties.tintColor = selected ? .tintColor : .secondaryLabel
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 { onNew?() }
        else if threads.indices.contains(indexPath.row) { onSelect?(threads[indexPath.row]) }
        else { return }
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool { indexPath.section == 1 && !threads.isEmpty }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, threads.indices.contains(indexPath.row) else { return }
        let removed = threads.remove(at: indexPath.row)
        onDelete?(removed.id)
        if threads.isEmpty { tableView.reloadRows(at: [indexPath], with: .fade) } else { tableView.deleteRows(at: [indexPath], with: .automatic) }
    }
}

enum CoachDemo {
    static let prompt = "Show me a full SGym UI demo"
    static let response = """
    Here is a sample Coach response with every inline component:

    :::sgym-ui session-overview
    {"sessionId":"demo_session","title":"Chest & Triceps","date":"Yesterday, 5:45 PM","duration":"48m","totalSets":7,"exercises":[{"name":"Flat Bench Press (Barbell)","exerciseType":"barbell","icon":"ExerciseIcons/benchpress","sets":5,"details":"4@135lb, 3@185lb, 1@245lb, 1@270lb, 5@235lb"},{"name":"Tricep Overhead Extensions (Cable)","exerciseType":"cable","icon":"ExerciseIcons/tricepoverheadextension","sets":2,"details":"10@70lb, 8@100lb"}]}
    :::
    This press emphasizes the **upper chest**, with the triceps assisting the movement. Keep the movement controlled and stop if you feel sharp pain.
    :::sgym-ui body-map
    {"muscles":[{"name":"Upper Chest","activation":100},{"name":"Triceps","activation":70}]}
    :::
    :::sgym-ui progress-chart
    {"title":"Demo bench press progress","metric":"Estimated 1RM","unit":"lb","points":[{"label":"Week 1","value":145},{"label":"Week 2","value":155},{"label":"Week 3","value":165}]}
    :::
    :::sgym-ui exercise-list
    {"title":"Top Upper Chest exercises","muscle":"Upper Chest","items":[{"id":"demo_incline_db","name":"Incline Dumbbell Press","exerciseType":"strength","icon":"ExerciseIcons/benchpress","activationPercent":85,"usageInfo":"3 days ago · Best: 8@80lb"},{"id":"demo_incline_bb","name":"Incline Barbell Bench Press","exerciseType":"strength","icon":"ExerciseIcons/benchpress","activationPercent":80,"usageInfo":"2 weeks ago · Best: 5@185lb"},{"id":"demo_cable_fly","name":"Low-to-High Cable Fly","exerciseType":"strength","icon":"ExerciseIcons/cable","activationPercent":75,"usageInfo":"Nov 8, 2025 · Best: 12@30lb"}]}
    :::
    For posture, these work the upper back and hips that long sitting weakens:
    :::sgym-ui exercise-list
    {"title":"Exercises for better posture","items":[{"name":"Face Pull","exerciseType":"cable","why":"Strengthens the rear delts and rotator cuff that pull rounded shoulders back.","usageInfo":"3 × 15"},{"name":"Dumbbell Row","exerciseType":"dumbbell","why":"Builds the mid-back muscles that hold your shoulder blades in place.","usageInfo":"3 × 10"},{"name":"Plank","exerciseType":"holds","why":"Trains the core to keep your spine neutral while standing and sitting.","usageInfo":"3 × 45s"},{"name":"Glute Bridge","exerciseType":"calisthenics","why":"Wakes up glutes that switch off from sitting and tilt the pelvis forward.","usageInfo":"2 × 12"}]}
    :::
    :::sgym-ui muscle-usage
    {"title":"This week","period":"Mon–Sun","items":[{"name":"Chest","sets":12},{"name":"Back","sets":9},{"name":"Shoulders","sets":6},{"name":"Legs","sets":4}]}
    :::
    :::sgym-ui weekly-targets
    {"title":"Demo weekly targets","items":[{"name":"Chest","currentSets":10,"targetSets":12},{"name":"Back","currentSets":8,"targetSets":10},{"name":"Legs","currentSets":6,"targetSets":10}]}
    :::
    :::sgym-ui planned-workout
    {"id":"demo_planned_workout","title":"Demo Upper Body Strength Plan","plannedBy":"SGym Coach","scheduledFor":"Next workout","comments":"Increase weight only when all reps feel strong and controlled.","exercises":[{"exerciseName":"Flat Bench Press","notes":"Rest 2–3 minutes between sets.","sets":[{"reps":8,"weightLb":135},{"reps":6,"weightLb":155},{"reps":5,"weightLb":165}]},{"exerciseName":"Lat Pulldown","notes":"Keep the torso steady.","sets":[{"reps":10,"weightLb":100},{"reps":8,"weightLb":110}]},{"exerciseName":"Dumbbell Shoulder Press","sets":[{"reps":10,"weightLb":30},{"reps":8,"weightLb":35}]}]}
    :::
    """
}

/// Structured agent blocks as readable text, for places that can't show cards.
enum CoachReadableContent {
    static func text(_ content: String) -> String { CoachInlineContent.plainText(content) }
}
