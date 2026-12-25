import AVFoundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Form check: pick an exercise, then film it live or upload a video (Photos
/// or Files). Body tracking runs on device; results open in
/// `LiftFormReportViewController`. Reached from an exercise page, the workout's
/// features menu, and Profile.
final class LiftFormViewController: UIViewController {
    /// An exercise Form check can follow, and the lift whose checks it gets.
    struct Exercise: Equatable {
        /// Catalog id; nil for the plain lift when the catalog has no exercise for it.
        let id: String?
        let name: String
        let lift: LiftKind
    }

    private let store: GymStore?
    private var exercise: Exercise
    private var lift: LiftKind { exercise.lift }
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let picker = UIButton(type: .system)
    private let tipsStack = UIStackView()
    private let cameraButton = UIButton(configuration: Theme.filled(AppLanguage.text("Record set")))
    private let videoButton = UIButton(type: .system)
    private let detectLiftSwitch = UISwitch()
    private let progressCard = LiftFormProgressCard()
    private lazy var flow = LiftFormFlow(
        host: self,
        store: store,
        exercise: { [unowned self] in self.exercise },
        usesLiftDecision: { [unowned self] in self.usesLiftDecision }
    )
    // Saved checks of the picked exercise.
    private let historyCard = LiftFormUI.card()
    private let historyRows = UIStackView()
    private let historyTitle = LiftFormUI.sectionTitle(AppLanguage.text("Recent checks"))
    private let seeAllButton = UIButton(type: .system)
    private var historyObserver: NSObjectProtocol?
    private var history: LiftFormHistory { LiftFormHistory.current(store) }
    /// How many of the exercise's checks the card lists before "See all".
    private static let recentLimit = 3

    /// Opens on `exercise`, else the exercise picked last time, else the plainest one for `lift` (squat by default).
    init(store: GymStore? = nil, exercise: Exercise? = nil, lift: LiftKind? = nil) {
        self.store = store
        let choices = Self.choices(catalog: store?.catalog ?? [], including: exercise)
        let remembered = UserDefaults.standard.string(forKey: Self.lastExerciseKey).flatMap { id in
            choices.first { $0.id == id }
        }
        let plainest = choices.filter { $0.lift == (lift ?? .squat) }.min {
            (LiftKind.variationScore(exerciseName: $0.name), $0.name.count) < (LiftKind.variationScore(exerciseName: $1.name), $1.name.count)
        }
        self.exercise = exercise ?? (lift == nil ? remembered : nil) ?? plainest ?? Exercise(id: nil, name: (lift ?? .squat).title, lift: lift ?? .squat)
        super.init(nibName: nil, bundle: nil)
        title = AppLanguage.text("Form check")
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) { nil }

    isolated deinit {
        if let historyObserver { NotificationCenter.default.removeObserver(historyObserver) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        navigationItem.largeTitleDisplayMode = .always
        if #available(iOS 26.0, *) { scroll.topEdgeEffect.style = .soft }
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
        ])

        let intro = LiftFormUI.footnote(AppLanguage.text("Film a set to see your joints tracked, reps counted and common form issues flagged. Tracking runs on this iPhone, and checks are saved here to reopen any time."))
        intro.font = .preferredFont(forTextStyle: .subheadline)
        stack.addArrangedSubview(intro)

        picker.showsMenuAsPrimaryAction = true
        picker.contentHorizontalAlignment = .fill
        picker.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.exerciseMenu() ?? [])
        }])
        stack.addArrangedSubview(picker)
        renderPicker()

        if store != nil, AISettings.enabled {
            stack.addArrangedSubview(makeDecisionControl())
        }

        let tipsCard = LiftFormUI.card()
        tipsCard.addArrangedSubview(LiftFormUI.sectionTitle(AppLanguage.text("Set up the shot")))
        tipsStack.axis = .vertical
        tipsStack.spacing = 12
        tipsCard.addArrangedSubview(tipsStack)
        stack.addArrangedSubview(tipsCard)
        renderTips()

        var cameraConfiguration = Theme.filled(AppLanguage.text("Record set"))
        cameraConfiguration.image = UIImage(systemName: "video.fill")
        cameraConfiguration.imagePadding = 8
        cameraButton.configuration = cameraConfiguration
        cameraButton.accessibilityHint = AppLanguage.text("Records a silent video on this iPhone.")
        cameraButton.addAction(UIAction { [weak self] _ in self?.flow.openCamera() }, for: .touchUpInside)
        stack.addArrangedSubview(cameraButton)

        var videoConfiguration: UIButton.Configuration
        if #available(iOS 26.0, *) { videoConfiguration = .glass() } else { videoConfiguration = .tinted() }
        videoConfiguration.title = AppLanguage.text("Upload a video")
        videoConfiguration.image = UIImage(systemName: "square.and.arrow.up")
        videoConfiguration.imagePadding = 8
        videoConfiguration.cornerStyle = .large
        videoConfiguration.baseForegroundColor = Theme.accent
        videoConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
        videoConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
            return attributes
        }
        videoButton.configuration = videoConfiguration
        videoButton.showsMenuAsPrimaryAction = true
        videoButton.menu = UIMenu(children: [
            UIAction(title: AppLanguage.text("Choose from Photos"), image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in self?.flow.pickFromPhotos() },
            UIAction(title: AppLanguage.text("Choose from Files"), image: UIImage(systemName: "folder")) { [weak self] _ in self?.flow.pickFromFiles() },
        ])
        videoButton.accessibilityHint = AppLanguage.text("Analyzes a video of your set from Photos or Files.")
        stack.addArrangedSubview(videoButton)
        configureHistoryCard()
        stack.addArrangedSubview(historyCard)

        progressCard.onCancel = { [weak self] in self?.flow.cancelAnalysis() }
        stack.addArrangedSubview(progressCard)

        flow.onStateChange = { [weak self] analyzing, progress, statusText in
            self?.setAnalyzing(analyzing, progress: progress, statusText: statusText)
        }

        stack.addArrangedSubview(LiftFormUI.footnote(
            AppLanguage.text("Form check estimates joint positions from flat video. Camera angle, lighting, loose clothing and plates blocking your body all affect it, so treat the feedback as a rough guide, not a coach's verdict."),
            color: .tertiaryLabel
        ))
        Self.clearOldVideos()
        historyObserver = NotificationCenter.default.addObserver(forName: LiftFormHistory.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.renderHistory(animated: true) }
        }
        renderHistory(animated: false)
    }

    private var usesLiftDecision: Bool {
        store != nil && AISettings.enabled &&
            UserDefaults.standard.bool(forKey: FormLiftDecision.enabledKey) &&
            UserDefaults.standard.bool(forKey: FormLiftDecision.automaticConsentKey)
    }

    private func makeDecisionControl() -> UIView {
        let title = AppLanguage.text("Detect lift from video")
        let label = LiftFormUI.footnote(title, color: .label)
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.isAccessibilityElement = false
        detectLiftSwitch.accessibilityLabel = title
        detectLiftSwitch.accessibilityHint = AppLanguage.text("Identifies a squat, bench press, or deadlift from up to six video frames.")
        detectLiftSwitch.isOn = usesLiftDecision
        detectLiftSwitch.addAction(UIAction { [weak self] _ in self?.changeLiftDecision() }, for: .valueChanged)
        let row = UIStackView(arrangedSubviews: [label, detectLiftSwitch])
        row.spacing = 12
        row.alignment = .center
        return row
    }

    private func changeLiftDecision() {
        if !detectLiftSwitch.isOn || UserDefaults.standard.bool(forKey: FormLiftDecision.automaticConsentKey) {
            UserDefaults.standard.set(detectLiftSwitch.isOn, forKey: FormLiftDecision.enabledKey)
            return
        }
        let alert = UIAlertController(
            title: AppLanguage.text("Detect lifts with AI?"),
            message: AppLanguage.text("When this is on, up to six stills from each new recording are sent to an AI model to identify the lift. The video stays on this iPhone. You can turn detection off here at any time."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel) { [weak self] _ in
            self?.detectLiftSwitch.setOn(false, animated: true)
        })
        alert.addAction(UIAlertAction(title: AppLanguage.text("Turn on"), style: .default) { _ in
            UserDefaults.standard.set(true, forKey: FormLiftDecision.consentKey)
            UserDefaults.standard.set(true, forKey: FormLiftDecision.automaticConsentKey)
            UserDefaults.standard.set(true, forKey: FormLiftDecision.enabledKey)
        })
        present(alert, animated: true)
    }

    // MARK: - Exercise

    private static let lastExerciseKey = "FastGymFormCheckExercise"

    /// Strength exercises from the catalog whose name reads as a squat, bench
    /// press or deadlift, plus `exercise` if the catalog lacks it, plus the plain
    /// lift for any lift with no exercise.
    static func choices(catalog: [CatalogExercise], including exercise: Exercise?) -> [Exercise] {
        var result = catalog.compactMap { entry -> Exercise? in
            guard !entry.isArchived, !["cardio", "activity", "holds"].contains(entry.exerciseType),
                  let lift = LiftKind.guess(exerciseName: entry.name) ?? LiftKind.guess(exerciseName: entry.displayName) else { return nil }
            return Exercise(id: entry.id, name: entry.displayName, lift: lift)
        }
        if let exercise, !result.contains(where: { $0.id != nil && $0.id == exercise.id }) { result.append(exercise) }
        for lift in LiftKind.allCases where !result.contains(where: { $0.lift == lift }) {
            result.append(Exercise(id: nil, name: lift.title, lift: lift))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// One section per lift, so the section title says which checks the exercise gets.
    private func exerciseMenu() -> [UIMenuElement] {
        let choices = Self.choices(catalog: store?.catalog ?? [], including: exercise)
        return LiftKind.allCases.map { lift in
            UIMenu(title: lift.title, options: .displayInline, children: choices.filter { $0.lift == lift }.map { choice in
                UIAction(title: choice.name, state: choice == exercise ? .on : .off) { [weak self] _ in self?.select(choice) }
            })
        }
    }

    private func select(_ choice: Exercise) {
        let liftChanged = choice.lift != lift
        exercise = choice
        if let id = choice.id { UserDefaults.standard.set(id, forKey: Self.lastExerciseKey) }
        renderPicker()
        if liftChanged { renderTips() }
        renderHistory(animated: true)
    }

    private func renderPicker() {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = .glass() } else { configuration = .gray() }
        configuration.title = exercise.name
        // The section title in the menu says the same for a plain lift.
        configuration.subtitle = exercise.name == lift.title ? nil : String(format: AppLanguage.text("Checked as: %@"), lift.title)
        configuration.image = UIImage(systemName: "chevron.up.chevron.down")
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .medium)
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 10
        configuration.titleAlignment = .leading
        configuration.cornerStyle = .large
        configuration.baseForegroundColor = .label
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .headline)
            return attributes
        }
        configuration.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline)
            attributes.foregroundColor = .secondaryLabel
            return attributes
        }
        picker.configuration = configuration
        picker.accessibilityLabel = AppLanguage.text("Exercise")
        picker.accessibilityValue = [exercise.name, configuration.subtitle].compactMap { $0 }.joined(separator: ", ")
    }

    private func renderTips() {
        tipsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let tips: [(String, String)]
        switch lift {
        case .squat:
            tips = [
                ("camera.viewfinder", AppLanguage.text("Prop the phone at hip height, 2–4 m away, side on to you.")),
                ("figure.stand", AppLanguage.text("Keep your whole body in frame, head to feet, for the whole set.")),
                ("arrow.left.and.right", AppLanguage.text("Film from the front instead to check whether your knees move in.")),
            ]
        case .bench:
            tips = [
                ("camera.viewfinder", AppLanguage.text("Set the phone at the head or foot of the bench to compare both arms.")),
                ("arrow.left.and.right", AppLanguage.text("Film from the side to compare your joints with the ideal and check how far the bar comes down.")),
                ("figure.stand", AppLanguage.text("Keep both shoulders, elbows and hands in frame.")),
            ]
        case .deadlift:
            tips = [
                ("camera.viewfinder", AppLanguage.text("Prop the phone at hip height, 2–4 m away, side on to you.")),
                ("figure.stand", AppLanguage.text("Keep your whole body in frame, from the floor to above your head.")),
                ("iphone", AppLanguage.text("Keep the phone still. A tripod or a stack of plates works.")),
            ]
        }
        for (symbol, text) in tips {
            let icon = UIImageView(image: UIImage(systemName: symbol))
            icon.tintColor = Theme.accent
            icon.contentMode = .scaleAspectFit
            icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
            icon.widthAnchor.constraint(equalToConstant: 26).isActive = true
            let label = UILabel()
            label.text = text
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            let row = UIStackView(arrangedSubviews: [icon, label])
            row.spacing = 12
            row.alignment = .center
            tipsStack.addArrangedSubview(row)
        }
    }

    // MARK: - Saved checks

    private func configureHistoryCard() {
        historyCard.spacing = 4
        var seeAll = UIButton.Configuration.plain()
        seeAll.contentInsets = .zero
        seeAll.baseForegroundColor = Theme.accent
        seeAll.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
            return attributes
        }
        seeAllButton.configuration = seeAll
        seeAllButton.setContentHuggingPriority(.required, for: .horizontal)
        seeAllButton.addAction(UIAction { [weak self] _ in self?.showAllChecks() }, for: .touchUpInside)
        let header = UIStackView(arrangedSubviews: [historyTitle, seeAllButton])
        header.alignment = .firstBaseline
        header.spacing = 12
        historyCard.addArrangedSubview(header)
        historyCard.setCustomSpacing(6, after: header)
        historyRows.axis = .vertical
        historyRows.spacing = 0
        historyCard.addArrangedSubview(historyRows)
    }

    /// Lists the picked exercise's latest checks, and offers all of them in the bar.
    private func renderHistory(animated: Bool) {
        let all = history.records
        let records = history.records(for: exercise)
        if (navigationItem.rightBarButtonItem == nil) != all.isEmpty {
            navigationItem.setRightBarButton(all.isEmpty ? nil : historyBarButton(), animated: animated)
        }

        let recent = Array(records.prefix(Self.recentLimit))
        let wasHidden = historyCard.isHidden
        historyRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for record in recent {
            let row = FormCheckRowButton(record: record, history: history)
            row.addAction(UIAction { [weak self] _ in
                guard let self, let record = self.history.record(record.id) else { return }
                self.openFormCheck(record, store: self.store)
            }, for: .touchUpInside)
            historyRows.addArrangedSubview(row)
        }
        seeAllButton.configuration?.title = records.count > Self.recentLimit
            ? String(format: AppLanguage.text("See all %d"), records.count)
            : AppLanguage.text("See all")
        seeAllButton.isHidden = all.count <= recent.count
        seeAllButton.accessibilityLabel = AppLanguage.text("All checks")

        let hidden = recent.isEmpty
        guard animated, wasHidden != hidden, view.window != nil, !UIAccessibility.isReduceMotionEnabled else {
            historyCard.isHidden = hidden
            historyCard.alpha = hidden ? 0 : 1
            return
        }
        if !hidden { historyCard.alpha = 0 }
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.historyCard.isHidden = hidden
            self.historyCard.alpha = hidden ? 0 : 1
            self.stack.layoutIfNeeded()
        }
    }

    private func historyBarButton() -> UIBarButtonItem {
        let item = UIBarButtonItem(image: UIImage(systemName: "clock.arrow.circlepath"), primaryAction: UIAction { [weak self] _ in self?.showAllChecks() })
        item.accessibilityLabel = AppLanguage.text("Form check history")
        return item
    }

    private func showAllChecks() {
        navigationController?.pushViewController(LiftFormHistoryViewController(store: store), animated: true)
    }

    private func setAnalyzing(_ analyzing: Bool, progress: Double, statusText: String?) {
        progressCard.update(analyzing: analyzing, progress: progress, statusText: statusText)
        cameraButton.isEnabled = !analyzing
        videoButton.isEnabled = !analyzing
        picker.isEnabled = !analyzing
        detectLiftSwitch.isEnabled = !analyzing
    }

    // MARK: - Temporary videos

    /// Uploaded videos are copied here while their report is open.
    nonisolated static var videoDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("FormCheck", isDirectory: true)
    }

    static func clearOldVideos() {
        let directory = videoDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-3600)
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if modified < cutoff { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// Moves or copies a picked video into `videoDirectory` so it outlives the picker.
    nonisolated static func keepVideo(at source: URL) throws -> URL {
        let directory = videoDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
        let destination = directory.appendingPathComponent("\(UUID().uuidString).\(ext)")
        try FileManager.default.copyItem(at: source, to: destination)
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path)
        return destination
    }
}

#if DEBUG
extension LiftFormViewController {
    /// `-FastGymFormCheckDemo [hub|menu|report|trimmed|history|ideal] [squat|bench|deadlift]` opens Form check, its
    /// exercise menu, or a report built from a synthetic side-on set (the simulator has no
    /// camera); `trimmed` adds a minute of setup before the set; `history` fills a separate
    /// demo history with saved checks of the synthetic sets; `ideal` opens Show form (paused at
    /// `-FastGymFormCheckTime` when given). Reads the exercise
    /// catalog and touches no account data. Add `-FastGymFormCheckScroll <points>` to scroll the report down,
    /// `-FastGymFormCheckTime <seconds>` to pause the replay there and
    /// `-FastGymFormCheckYaw <degrees>` to turn the 3D figure (0 is side on).
    /// `-FastGymFormReviewOnLaunch` presses Review my set on the report (it calls the
    /// deployment, so pair it with `-FastGym.dataEnvironment test` to use the test one).
    /// `-FastGymFormReviewSample` shows a saved reply from the app's tmp/form-review-sample.json instead.
    static func runLaunchDemoIfRequested(in window: UIWindow) {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-FastGymFormCheckDemo") else { return }
        let mode = args.indices.contains(index + 1) ? args[index + 1] : "hub"
        let lift = args.indices.contains(index + 2) ? LiftKind(rawValue: args[index + 2]) ?? .squat : .squat
        func number(_ flag: String) -> Double? {
            args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? Double(args[$0 + 1]) : nil }
        }
        let scroll = number("-FastGymFormCheckScroll"), time = number("-FastGymFormCheckTime"), yaw = number("-FastGymFormCheckYaw")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard let navigation = visibleNavigation(from: window.rootViewController) else { return }
            let store = (window.rootViewController as? MainTabBarController)?.store
            if mode == "ideal" {
                let sheet = IdealFormDemoViewController.sheet(lift: lift, exerciseName: lift.title)
                (sheet.viewControllers.first as? IdealFormDemoViewController)?.pausedTime = time
                navigation.present(sheet, animated: false)
                return
            }
            if mode == "history" { LiftFormHistory.demoAccount = "demo" }
            let exercise = LiftExercisePicker.plainest(lift, catalog: store?.catalog ?? [])
            let hub = LiftFormViewController(store: store, exercise: exercise)
            navigation.pushViewController(hub, animated: false)
            if mode == "menu" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if #available(iOS 17.4, *) { hub.picker.performPrimaryAction() } }
            }
            if mode == "history" {
                seedDemoHistory(store: store, lift: lift)
                return
            }
            guard mode == "report" || mode == "trimmed" else { return }
            let analyzer: LiftFormAnalyzer
            if mode == "trimmed" {
                analyzer = demoAnalyzer(setupSeconds: 60)
            } else {
                analyzer = LiftFormAnalyzer(lift: lift)
                let frames = switch lift {
                case .squat: demoSquatFrames()
                case .bench: demoBenchFrames()
                case .deadlift: demoDeadliftFrames()
                }
                frames.forEach { analyzer.add($0) }
            }
            let report = LiftFormReportViewController(
                frames: analyzer.frames,
                exercise: exercise,
                store: store,
                video: mode == "trimmed" ? (URL(fileURLWithPath: "/dev/null"), 9.0 / 16) : nil
            )
            navigation.pushViewController(report, animated: false)
            if args.contains("-FastGymFormReviewOnLaunch") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { report.demoRequestReview() }
            }
            if args.contains("-FastGymFormReviewSample") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { report.demoShowSampleReview() }
            }
            if time != nil || yaw != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { report.freezeDemo(at: time, yaw: yaw) }
            }
            if let scroll {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    guard let scrollView = report.view.subviews.compactMap({ $0 as? UIScrollView }).first else { return }
                    scrollView.setContentOffset(CGPoint(x: 0, y: scroll - scrollView.adjustedContentInset.top), animated: false)
                }
            }
        }
    }

    /// Fills a separate demo history (never the account's own) with three checks
    /// of the synthetic sets, then reopens the hub so its Recent checks card shows them.
    private static func seedDemoHistory(store: GymStore?, lift: LiftKind) {
        LiftFormHistory.demoAccount = "demo"
        let history = LiftFormHistory.current(store)
        Task {
            for record in history.records { history.delete(record.id) }
            let sets: [(LiftKind, [PoseFrame])] = [(.deadlift, demoDeadliftFrames()), (.bench, demoBenchFrames()), (.squat, demoSquatFrames()), (.squat, demoAnalyzer(setupSeconds: 20).frames)]
            for (setLift, frames) in sets {
                let analyzer = LiftFormAnalyzer(lift: setLift)
                frames.forEach { analyzer.add($0) }
                let exercise = LiftExercisePicker.plainest(setLift, catalog: store?.catalog ?? [])
                _ = try? await history.save(.init(frames: frames, summary: analyzer.finish(), exercise: exercise, source: .camera, aspect: 9.0 / 16))
            }
        }
    }

    /// Side-on frames at 30 fps from a body-space pose at keyframe progress `s`, timed by `keys` (time, s).
    private static func demoFrames(_ keys: [(time: Double, s: Double)], anchor: CGPoint, facing: Double, pose: (Double) -> [PoseJoint: Vec3]) -> [PoseFrame] {
        let aspect = 9.0 / 16
        let end = keys.last?.time ?? 0
        return stride(from: 0, through: end, by: 1.0 / 30).map { t in
            let next = keys.firstIndex { $0.time >= t } ?? keys.count - 1
            let a = keys[max(0, next - 1)], b = keys[next]
            let f = b.time > a.time ? (t - a.time) / (b.time - a.time) : 1
            // Ease in and out like a real rep.
            let eased = f * f * (3 - 2 * f)
            let joints = pose(a.s + (b.s - a.s) * eased)
            var points: [PoseJoint: CGPoint] = [:]
            for (joint, p) in joints {
                // Side on, the far side shows just behind the near one.
                let far = joint.mirrored != joint && p.z > 0 ? 0.008 : 0
                points[joint] = CGPoint(x: (Double(anchor.x) + facing * p.x + far) / aspect, y: Double(anchor.y) - p.y)
            }
            return PoseFrame(time: t, aspect: aspect, joints: points)
        }
    }

    /// Three bench reps filmed from the side that stop a few inches above the chest.
    static func demoBenchFrames() -> [PoseFrame] {
        let body = BodyProportions.typical.scaled(0.52)
        var keys: [(time: Double, s: Double)] = [(0, 0), (0.6, 0)]
        var time = 0.6
        for _ in 0..<3 {
            keys += [(time + 1.2, 0.72), (time + 2.2, 0), (time + 2.8, 0)]
            time += 2.8
        }
        return demoFrames(keys, anchor: CGPoint(x: 0.15, y: 0.56), facing: 1) {
            IdealMotion.bench(s: $0, ascending: false, body: body)
        }
    }

    /// Three deadlifts, facing left, pulled with the hips high and the shoulders far in front of the bar.
    static func demoDeadliftFrames() -> [PoseFrame] {
        let body = BodyProportions.typical.scaled(0.78)
        let hipsHigh = [IdealMotion.Key(s: 0, a: 0, b: 0), IdealMotion.Key(s: 0.55, a: 3, b: 0.14), IdealMotion.Key(s: 1, a: 10, b: 0.3)]
        var keys: [(time: Double, s: Double)] = [(0, 1), (0.8, 1)]
        var time = 0.8
        for _ in 0..<3 {
            keys += [(time + 1.3, 0), (time + 2.1, 0), (time + 3.2, 1), (time + 3.8, 1)]
            time += 3.8
        }
        return demoFrames(keys, anchor: CGPoint(x: 0.36, y: 0.86), facing: -1) {
            IdealMotion.deadlift(s: $0, body: body, keys: hipsHigh)
        }
    }

    private static func visibleNavigation(from controller: UIViewController?) -> UINavigationController? {
        guard let controller else { return nil }
        if let presented = controller.presentedViewController, let found = visibleNavigation(from: presented) { return found }
        for child in controller.children where child.viewIfLoaded?.window != nil && child.view.isHidden == false {
            if let found = visibleNavigation(from: child) { return found }
        }
        return controller as? UINavigationController
    }

    private static func demoAnalyzer(setupSeconds: Double) -> LiftFormAnalyzer {
        let analyzer = LiftFormAnalyzer(lift: .squat)
        let set = demoSquatFrames()
        if setupSeconds > 0, let standing = set.first {
            // Standing still, then one stray dip 20 s before the set.
            let dip = demoSquatFrames().prefix(3 * 30).map { PoseFrame(time: $0.time + setupSeconds - 20, aspect: $0.aspect, joints: $0.joints) }
            stride(from: 0, to: setupSeconds - 20, by: 1.0 / 30).forEach { analyzer.add(PoseFrame(time: $0, aspect: standing.aspect, joints: standing.joints)) }
            dip.forEach { analyzer.add($0) }
            stride(from: dip.last!.time + 1.0 / 30, to: setupSeconds, by: 1.0 / 30).forEach { analyzer.add(PoseFrame(time: $0, aspect: standing.aspect, joints: standing.joints)) }
        }
        set.forEach { analyzer.add(PoseFrame(time: $0.time + setupSeconds, aspect: $0.aspect, joints: $0.joints)) }
        return analyzer
    }

    /// Four side-on squats at 30 fps: three below parallel, the last one above parallel and slower.
    static func demoSquatFrames() -> [PoseFrame] {
        let aspect = 9.0 / 16
        func frame(_ time: Double, shin: Double, thigh: Double, torso: Double) -> PoseFrame {
            func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
            let ankle = CGPoint(x: 0.25, y: 0.86)
            let knee = CGPoint(x: ankle.x + 0.2 * sin(rad(shin)), y: ankle.y - 0.2 * cos(rad(shin)))
            let hip = CGPoint(x: knee.x - 0.21 * sin(rad(thigh)), y: knee.y - 0.21 * cos(rad(thigh)))
            let shoulder = CGPoint(x: hip.x + 0.24 * sin(rad(torso)), y: hip.y - 0.24 * cos(rad(torso)))
            let wrist = CGPoint(x: shoulder.x + 0.02, y: shoulder.y + 0.05)
            let elbow = CGPoint(x: shoulder.x - 0.04, y: shoulder.y + 0.09)
            var joints: [PoseJoint: CGPoint] = [.neck: shoulder, .nose: CGPoint(x: shoulder.x + 0.05, y: shoulder.y - 0.08)]
            for (left, right, point) in [
                (PoseJoint.leftAnkle, PoseJoint.rightAnkle, ankle), (.leftKnee, .rightKnee, knee), (.leftHip, .rightHip, hip),
                (.leftShoulder, .rightShoulder, shoulder), (.leftElbow, .rightElbow, elbow), (.leftWrist, .rightWrist, wrist),
            ] {
                joints[left] = point
                joints[right] = CGPoint(x: point.x + 0.01, y: point.y)
            }
            return PoseFrame(time: time, aspect: aspect, joints: joints.mapValues { CGPoint(x: $0.x / aspect, y: $0.y) })
        }
        typealias Key = (time: Double, shin: Double, thigh: Double, torso: Double)
        var keys: [Key] = [(0, 0, 0, 0), (0.6, 0, 0, 0)]
        var time = 0.6
        for (thigh, up) in [(100.0, 1.0), (98, 1.1), (96, 1.2), (80, 1.8)] {
            keys += [(time + 1.1, 35, thigh, 38), (time + 1.1 + up, 0, 0, 0), (time + 1.6 + up, 0, 0, 0)]
            time += 1.6 + up
        }
        return stride(from: 0, through: time, by: 1.0 / 30).map { t in
            let next = keys.firstIndex { $0.time >= t } ?? keys.count - 1
            let a = keys[max(0, next - 1)], b = keys[next]
            let f = b.time > a.time ? (t - a.time) / (b.time - a.time) : 1
            func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * f }
            return frame(t, shin: mix(a.shin, b.shin), thigh: mix(a.thigh, b.thigh), torso: mix(a.torso, b.torso))
        }
    }
}
#endif

/// Card showing live video pose-tracking progress and a cancel button.
final class LiftFormProgressCard: UIStackView {
    var onCancel: (() -> Void)?
    private let progressLabel = UILabel()
    private let progressBar = UIProgressView(progressViewStyle: .default)

    override init(frame: CGRect) {
        super.init(frame: frame)
        let card = LiftFormUI.card()
        axis = card.axis
        spacing = card.spacing
        isLayoutMarginsRelativeArrangement = card.isLayoutMarginsRelativeArrangement
        directionalLayoutMargins = card.directionalLayoutMargins
        backgroundColor = card.backgroundColor
        layer.cornerRadius = card.layer.cornerRadius
        layer.cornerCurve = card.layer.cornerCurve

        progressLabel.font = .preferredFont(forTextStyle: .subheadline).withWeight(.medium)
        progressLabel.adjustsFontForContentSizeCategory = true
        progressBar.progressTintColor = Theme.accent
        var cancel = UIButton.Configuration.plain()
        cancel.title = AppLanguage.text("Cancel")
        cancel.baseForegroundColor = .secondaryLabel
        cancel.contentInsets = .zero
        let cancelButton = UIButton(configuration: cancel)
        cancelButton.addAction(UIAction { [weak self] _ in self?.onCancel?() }, for: .touchUpInside)
        let progressHeader = UIStackView(arrangedSubviews: [progressLabel, UIView(), cancelButton])
        progressHeader.alignment = .center
        addArrangedSubview(progressHeader)
        addArrangedSubview(progressBar)
        isHidden = true
    }

    required init(coder: NSCoder) { fatalError() }

    func update(analyzing: Bool, progress: Double, statusText: String? = nil) {
        isHidden = !analyzing
        progressBar.setProgress(Float(progress), animated: progress > 0)
        progressLabel.text = statusText ?? String(format: AppLanguage.text("Analyzing video… %d%%"), Int((progress * 100).rounded()))
    }
}

/// Shared Form check capture, upload, pose-tracking, and report presentation
/// flow used by both `LiftFormViewController` and `FormCheckRecordingsSection`.
@MainActor
final class LiftFormFlow {
    var onStateChange: ((_ analyzing: Bool, _ progress: Double, _ statusText: String?) -> Void)?

    private weak var host: UIViewController?
    private let store: GymStore?
    private let currentExercise: () -> LiftFormViewController.Exercise
    private let usesLiftDecision: () -> Bool
    private var analysisTask: Task<Void, Never>?
    private var analysisID: UUID?
    private var photoPickerDelegate: VideoPickerDelegate?
    private var history: LiftFormHistory { LiftFormHistory.current(store) }

    init(host: UIViewController, store: GymStore?, exercise: @escaping () -> LiftFormViewController.Exercise, usesLiftDecision: @escaping () -> Bool = { false }) {
        self.host = host
        self.store = store
        self.currentExercise = exercise
        self.usesLiftDecision = usesLiftDecision
        LiftFormViewController.clearOldVideos()
    }

    isolated deinit {
        analysisTask?.cancel()
    }

    func openCamera() {
        guard LiftFormCamera.isAvailable else {
            showMessage(AppLanguage.text("Camera unavailable"), AppLanguage.text("This device has no camera. Upload a video instead."))
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            presentCamera()
        case .notDetermined:
            Task { [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted { self?.presentCamera() } else { self?.showCameraDenied() }
            }
        default:
            showCameraDenied()
        }
    }

    private func presentCamera() {
        guard let host else { return }
        let exercise = currentExercise()
        let camera = LiftFormCameraViewController(lift: exercise.lift, exerciseName: exercise.name) { [weak self] analyzer, file, duration in
            guard let self else { return }
            if let file, self.usesLiftDecision() || (analyzer.lift == .bench && analyzer.finish().reps.isEmpty)
                || (analyzer.lift == .squat && Self.trackingHasGaps(analyzer.frames)) {
                self.analyzeVideo(file, source: .camera, fingerprint: nil, replacing: nil, captured: analyzer, capturedDuration: duration)
                return
            }
            guard let aspect = analyzer.frames.first?.aspect else {
                self.showMessage(AppLanguage.text("No one found"), AppLanguage.text("Keep your whole body in view while recording."))
                return
            }
            self.showReport(analyzer, video: file.map { ($0.url, aspect) }, duration: duration, recording: .init(source: .camera, video: file))
        }
        camera.modalPresentationStyle = .fullScreen
        host.present(camera, animated: true)
    }

    private func showCameraDenied() {
        let alert = UIAlertController(
            title: AppLanguage.text("Camera access is off"),
            message: AppLanguage.text("Allow camera access for SGym in Settings to use live Form check, or upload a video instead."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: AppLanguage.text("Open Settings"), style: .default) { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        })
        host?.present(alert, animated: true)
    }

    func pickFromPhotos() {
        guard let host else { return }
        var configuration = PHPickerConfiguration()
        configuration.filter = .videos
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        let delegate = VideoPickerDelegate { [weak self] url, error in
            guard let self else { return }
            self.photoPickerDelegate = nil
            if let url { self.openVideo(TemporaryVideo(url: url), source: .photos) } else if let error { self.showError(error) }
        }
        photoPickerDelegate = delegate
        picker.delegate = delegate
        host.present(picker, animated: true)
    }

    func pickFromFiles() {
        guard let host else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.movie], asCopy: true)
        picker.allowsMultipleSelection = false
        let delegate = VideoPickerDelegate { [weak self] url, error in
            guard let self else { return }
            self.photoPickerDelegate = nil
            if let url { self.openVideo(TemporaryVideo(url: url), source: .files) } else if let error { self.showError(error) }
        }
        photoPickerDelegate = delegate
        picker.delegate = delegate
        host.present(picker, animated: true)
    }

    func cancelAnalysis() {
        analysisID = nil
        analysisTask?.cancel()
        analysisTask = nil
        onStateChange?(false, 0, nil)
    }

    /// Opens the saved check when this video was checked before; otherwise tracks it.
    private func openVideo(_ video: TemporaryVideo, source: FormCheckRecord.Source) {
        analysisTask?.cancel()
        onStateChange?(true, 0, nil)
        let history = history
        analysisTask = Task { [weak self] in
            let url = video.url
            let fingerprint = await Task.detached(priority: .userInitiated) { LiftFormHistory.fingerprint(of: url) }.value
            guard let self, !Task.isCancelled else { return }
            guard let fingerprint, let saved = history.record(fingerprint: fingerprint) else {
                self.analyzeVideo(video, source: source, fingerprint: fingerprint, replacing: nil)
                return
            }
            self.onStateChange?(false, 0, nil)
            self.host?.openFormCheck(saved, store: self.store) { [weak self] report in
                report.offerAnalyzeAgain(checkedAt: saved.createdAt) {
                    guard let self else { return }
                    self.popToHost()
                    self.analyzeVideo(video, source: source, fingerprint: fingerprint, replacing: saved.id)
                }
            }
        }
    }

    private func popToHost() {
        guard let host, let navigation = host.navigationController else { return }
        var current: UIViewController? = host
        while let candidate = current, !navigation.viewControllers.contains(candidate) {
            current = candidate.parent
        }
        if let current {
            navigation.popToViewController(current, animated: true)
        } else {
            navigation.popViewController(animated: true)
        }
    }

    private func analyzeVideo(_ video: TemporaryVideo, source: FormCheckRecord.Source, fingerprint: String?, replacing: UUID?,
                              captured: LiftFormAnalyzer? = nil, capturedDuration: TimeInterval? = nil) {
        analysisTask?.cancel()
        let initialExercise = currentExercise()
        let decisionStore = usesLiftDecision() ? store : nil
        let url = video.url
        let analysisID = UUID()
        self.analysisID = analysisID
        onStateChange?(true, 0, nil)
        analysisTask = Task { [weak self] in
            let progress: @Sendable (Double) -> Void = { [weak self] value in
                Task { @MainActor [weak self] in
                    guard let self, self.analysisID == analysisID else { return }
                    self.onStateChange?(true, value, nil)
                }
            }
            do {
                let first: LiftFormVideo.Result
                if let captured, let firstFrame = captured.frames.first, let lastFrame = captured.frames.last,
                   captured.lift == initialExercise.lift, !captured.finish().reps.isEmpty,
                   captured.lift != .squat || !Self.trackingHasGaps(captured.frames) {
                    first = .init(frames: captured.frames, aspect: firstFrame.aspect, duration: capturedDuration ?? lastFrame.time)
                } else {
                    first = try await Self.trackVideo(url, lift: initialExercise.lift, progress: progress)
                }
                try Task.checkCancellation()
                guard self?.analysisID == analysisID else { return }

                let decision: LiftKind?
                let firstReps: [LiftRep]
                if let decisionStore {
                    let recording = first.duration.isFinite && first.duration > 0 ? 0...first.duration : nil
                    let checked = LiftFormAnalyzer.analyze(first.frames, lift: initialExercise.lift, recording: recording)
                    firstReps = checked.analyzer.finish().reps
                    self?.onStateChange?(true, 1, AppLanguage.text("Identifying the lift…"))
                    decision = try? await FormLiftDecision.detect(in: url, reps: firstReps, store: decisionStore)
                } else {
                    firstReps = []
                    decision = nil
                }
                try Task.checkCancellation()
                guard self?.analysisID == analysisID else { return }

                var selected = decision.flatMap { lift in
                    lift == initialExercise.lift ? nil : LiftExercisePicker.plainest(lift, catalog: self?.store?.catalog ?? [])
                } ?? initialExercise
                var acceptedDecision = decision != nil
                let result: LiftFormVideo.Result
                if selected.lift == initialExercise.lift {
                    result = first
                } else {
                    let alternate = try await Self.trackVideo(url, lift: selected.lift, progress: progress)
                    let alternateReps = LiftFormAnalyzer.analyze(alternate.frames, lift: selected.lift).analyzer.finish().reps
                    if firstReps.count >= 2, alternateReps.isEmpty {
                        selected = initialExercise
                        acceptedDecision = false
                        result = first
                    } else {
                        result = alternate
                    }
                }
                try Task.checkCancellation()
                guard let self, self.analysisID == analysisID else { return }
                self.analysisID = nil
                self.onStateChange?(false, 1, nil)
                guard source != .camera || !result.frames.isEmpty else {
                    self.showMessage(AppLanguage.text("No one found"), AppLanguage.text("Form check couldn't find a person in this video. Try one where your whole body is in view."))
                    return
                }
                let analyzer = LiftFormAnalyzer(lift: selected.lift)
                result.frames.forEach { analyzer.add($0) }
                let detectionNote = decisionStore.map { _ in
                    acceptedDecision
                        ? AppLanguage.text("Lift identified from video")
                        : AppLanguage.text("Lift unclear from video. Using the selected exercise.")
                }
                self.showReport(analyzer, video: (url, result.aspect), duration: result.duration,
                                recording: .init(source: source, fingerprint: fingerprint, video: video, replacing: replacing),
                                exercise: selected, detectionNote: detectionNote)
            } catch is CancellationError {
                guard self?.analysisID == analysisID else { return }
                self?.analysisID = nil
                self?.onStateChange?(false, 0, nil)
            } catch {
                guard self?.analysisID == analysisID else { return }
                self?.analysisID = nil
                self?.onStateChange?(false, 0, nil)
                self?.showError(error)
            }
        }
    }

    private static func trackVideo(_ url: URL, lift: LiftKind, progress: @escaping @Sendable (Double) -> Void) async throws -> LiftFormVideo.Result {
        let tracking = Task.detached(priority: .userInitiated) {
            try await LiftFormVideo.detectPoses(in: url, lift: lift, progress: progress)
        }
        return try await withTaskCancellationHandler {
            try await tracking.value
        } onCancel: {
            tracking.cancel()
        }
    }

    private static func trackingHasGaps(_ frames: [PoseFrame]) -> Bool {
        zip(frames, frames.dropFirst()).contains { $1.time - $0.time > 0.45 }
    }

    /// Cuts the recording down to the set (see `LiftSetTrim`), opens the report and saves the check.
    private func showReport(_ analyzer: LiftFormAnalyzer, video: (url: URL, aspect: Double)?, duration: TimeInterval?,
                            recording: LiftFormReportViewController.NewRecording, exercise: LiftFormViewController.Exercise? = nil, detectionNote: String? = nil) {
        let report = LiftFormReportViewController(
            frames: analyzer.frames,
            exercise: exercise ?? currentExercise(),
            store: store,
            video: video,
            duration: duration,
            recording: recording
        )
        report.detectionNote = detectionNote
        host?.navigationController?.pushViewController(report, animated: true)
    }

    private func showError(_ error: Error) {
        showMessage(AppLanguage.text("Couldn't analyze the video"), error.localizedDescription)
    }

    private func showMessage(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
        host?.present(alert, animated: true)
    }
}

/// Handles both the Photos and Files pickers and hands back a local copy of the video.
@MainActor
private final class VideoPickerDelegate: NSObject, PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    private let completion: @MainActor (URL?, Error?) -> Void

    init(completion: @escaping @MainActor (URL?, Error?) -> Void) {
        self.completion = completion
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else {
            completion(nil, nil)
            return
        }
        let type = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .movie) == true } ?? UTType.movie.identifier
        Self.copyVideo(from: provider, type: type) { [completion] url, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { completion(url, error) }
            }
        }
    }

    /// Off the main actor: the provider calls back on a background queue.
    nonisolated private static func copyVideo(from provider: NSItemProvider, type: String, completion: @escaping @Sendable (URL?, Error?) -> Void) {
        provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
            // The provided file is deleted when this block returns, so copy it first.
            let result: (URL?, Error?)
            if let url {
                do { result = (try LiftFormViewController.keepVideo(at: url), nil) } catch { result = (nil, error) }
            } else {
                result = (nil, error ?? LiftFormVideoError.unreadable)
            }
            completion(result.0, result.1)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else {
            completion(nil, nil)
            return
        }
        do {
            let kept = try LiftFormViewController.keepVideo(at: url)
            try? FileManager.default.removeItem(at: url)
            completion(kept, nil)
        } catch {
            completion(nil, error)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        completion(nil, nil)
    }
}
