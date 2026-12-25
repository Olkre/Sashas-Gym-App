import AVFoundation
import UIKit

/// Exercise selection shared by the report's manual and automatic modes.
final class LiftExercisePicker: UIButton {
    typealias Exercise = LiftFormViewController.Exercise
    private let store: GymStore?
    private(set) var selection: Exercise?
    var detected: Exercise? { didSet { render() } }
    var shownExercise: Exercise? { selection ?? detected }
    var onChange: ((Exercise?) -> Void)?
    var onDetectVideo: (() -> Void)?

    init(store: GymStore?, selection: Exercise?) {
        self.store = store
        self.selection = selection
        super.init(frame: .zero)
        showsMenuAsPrimaryAction = true
        menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.menuItems() ?? [])
        }])
        render()
    }

    required init?(coder: NSCoder) { nil }

    static func plainest(_ lift: LiftKind, catalog: [CatalogExercise]) -> Exercise {
        LiftFormViewController.choices(catalog: catalog, including: nil)
            .filter { $0.lift == lift }
            .min { (LiftKind.variationScore(exerciseName: $0.name), $0.name.count) < (LiftKind.variationScore(exerciseName: $1.name), $1.name.count) }
            ?? Exercise(id: nil, name: lift.title, lift: lift)
    }

    private func menuItems() -> [UIMenuElement] {
        let automatic = UIAction(title: AppLanguage.text("Detect from tracked joints"), state: selection == nil ? .on : .off) { [weak self] _ in
            self?.select(nil)
        }
        var detection: [UIMenuElement] = [automatic]
        if onDetectVideo != nil, AISettings.enabled {
            detection.insert(UIAction(title: AppLanguage.text("Detect lift from video"), image: UIImage(systemName: "sparkles")) { [weak self] _ in
                self?.onDetectVideo?()
            }, at: 0)
        }
        let choices = LiftFormViewController.choices(catalog: store?.catalog ?? [], including: selection)
        return detection + LiftKind.allCases.map { lift in
            UIMenu(title: lift.title, options: .displayInline, children: choices.filter { $0.lift == lift }.map { choice in
                UIAction(title: choice.name, state: choice == selection ? .on : .off) { [weak self] _ in self?.select(choice) }
            })
        }
    }

    func select(_ exercise: Exercise?) {
        selection = exercise
        render()
        onChange?(exercise)
    }

    private func render() {
        var config: UIButton.Configuration
        if #available(iOS 26.0, *) { config = .glass() } else { config = .gray() }
        config.title = shownExercise?.name ?? AppLanguage.text("Detect lift")
        config.subtitle = selection == nil ? AppLanguage.text("Detected lift") : nil
        config.image = UIImage(systemName: "chevron.up.chevron.down")
        config.imagePlacement = .trailing
        config.imagePadding = 10
        config.cornerStyle = .large
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
        configuration = config
        accessibilityLabel = AppLanguage.text("Exercise")
        accessibilityValue = [config.title, config.subtitle].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Form check results for one set: the uploaded video replayed with the
/// skeleton (or, after a live set, the skeleton replayed on its own), the
/// ideal-form ghost and its rotatable 3D view, the exercise (detected or
/// picked, and changeable), the rep count and tempo, each check rolled up
/// across reps, a row per rep, and the bar height over time.
final class LiftFormReportViewController: UIViewController {
    typealias Exercise = LiftFormViewController.Exercise

    /// One pass over the recording for one lift.
    private struct Analysis {
        let analyzer: LiftFormAnalyzer
        let summary: LiftFormSummary
        /// The part holding the set (see `LiftSetTrim`); nil when there was nothing to cut.
        let setRange: ClosedRange<TimeInterval>?
    }

    /// Poses for the whole recording, so the skeleton shows outside the set too.
    private let frames: [PoseFrame]
    private let video: (url: URL, aspect: Double)?
    private var videoDuration: TimeInterval?
    private let savedRange: ClosedRange<TimeInterval>?
    private let originalDuration: TimeInterval?
    private let playsSavedOriginal: Bool
    private let store: GymStore?
    private let exercisePicker: LiftExercisePicker
    private var analysis: Analysis
    private var analyzer: LiftFormAnalyzer { analysis.analyzer }
    private var summary: LiftFormSummary { analysis.summary }
    private var videoURL: URL? { video?.url }
    private var showsWholeVideo = false
    private let trimRow = UIStackView()
    private let trimTrack = UIView()
    private let trimmedStart = UILayoutGuide()
    private let keptTrack = UIView()
    private var trimTrackConstraints: [NSLayoutConstraint] = []
    private let trimLabel = UILabel()
    private let trimButton = UIButton(type: .system)
    private let scrubber = UISlider()
    private let playbackButton = UIButton(type: .system)
    private let playbackTime = UILabel()
    private var playbackIsPlaying = true
    private var pendingSeek: TimeInterval?
    private var seekGeneration = 0
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    /// Everything below the video and the exercise, rebuilt when the exercise changes.
    private let results = UIStackView()
    private let chart = LiftFormChartScrollView()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var timeObserver: Any?
    private let playerView = PlayerLayerView()
    private let overlay = PoseOverlayView()
    private let playIcon = UIImageView(image: UIImage(systemName: "play.fill"))
    // Older checks and failed recordings can replay their tracked joints.
    private var replayLink: CADisplayLink?
    private var replayTime = 0.0
    private var replayLastTick: CFTimeInterval?
    // Ideal form.
    private let idealView = IdealForm3DView()
    private var idealFit: IdealFormFit?
    private var idealPhases: [IdealPhase?] = []
    private var shownTime: Double?

    /// A recording that hasn't been saved yet.
    struct NewRecording {
        var source: FormCheckRecord.Source
        var fingerprint: String?
        /// The uploaded video, kept until both this report and its save are done with it.
        var video: TemporaryVideo?
        /// An earlier check of the same video, deleted once this one is saved.
        var replacing: UUID?
    }

    // Saving (see `LiftFormHistory`).
    private var newRecording: NewRecording?
    private let videoLease: TemporaryVideo?
    /// The saved check this report shows, or saved, if any.
    private(set) var recordID: UUID?
    /// When the check was saved, for checks reopened from history.
    private let savedAt: Date?
    private var history: LiftFormHistory { LiftFormHistory.current(store) }
    private let toast = LiftFormToast()
    /// The saved coach review, and the request in flight or its error.
    private var storedReview: StoredFormReview?
    private var reviewSheet: UIImage?
    private var reviewProgress: FormReviewCardView.State?
    private weak var reviewCard: UIView?
    // Key frames: the review's moments as stills, and the AI actions under them.
    private let keyFrames = LiftFormKeyFramesView()
    private var keyFrameTask: Task<[UIImage], Never>?
    private let aiActions = UIStackView()
    private let analyzeButton = UIButton(type: .system)
    private let modelButton = UIButton(type: .system)
    private let askCoachButton = UIButton(type: .system)
    private var modelCatalog: FormReviewRequest.ModelCatalog?
    private var chosenModel: String?
    private var modelCatalogFailed = false
    var detectionNote: String?
    private lazy var detectionLabel = LiftFormUI.footnote("")
    private var liftDecisionTask: Task<Void, Never>?

    /// `exercise` nil detects the lift from the frames. A `recording` is saved to the history as soon as the report opens.
    convenience init(frames: [PoseFrame], exercise: Exercise?, store: GymStore?, video: (url: URL, aspect: Double)? = nil,
                     duration: TimeInterval? = nil, recording: NewRecording? = nil) {
        self.init(frames: frames, exercise: exercise, store: store, video: video, duration: duration, recording: recording, record: nil)
    }

    /// Reopens a saved check from its stored poses; nothing is tracked again.
    convenience init(record: FormCheckRecord, frames: [PoseFrame], store: GymStore?) {
        let video = LiftFormHistory.current(store).video(for: record)
        let duration = record.originalVideoExtension == nil
            ? record.savedRange.map { $0.upperBound - $0.lowerBound } ?? record.originalDuration
            : record.originalDuration
        self.init(frames: frames, exercise: record.exercise, store: store, video: video, duration: duration, recording: nil, record: record)
    }

    private init(frames: [PoseFrame], exercise: Exercise?, store: GymStore?, video: (url: URL, aspect: Double)?,
                 duration: TimeInterval?, recording: NewRecording?, record: FormCheckRecord?) {
        self.frames = frames
        self.video = video
        videoDuration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        savedRange = record?.savedRange
        originalDuration = record?.originalDuration
        playsSavedOriginal = record?.originalVideoExtension != nil
        self.store = store
        newRecording = recording
        videoLease = recording?.video
        recordID = record?.id
        savedAt = record?.createdAt
        exercisePicker = LiftExercisePicker(store: store, selection: exercise)
        let lift = exercise?.lift ?? LiftKind.detect(in: frames) ?? .squat
        analysis = Self.analyze(frames, lift: lift, duration: videoDuration)
        super.init(nibName: nil, bundle: nil)
        if exercise == nil { exercisePicker.detected = LiftExercisePicker.plainest(lift, catalog: store?.catalog ?? []) }
        title = exercisePicker.shownExercise?.name ?? lift.title
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) { nil }

    private static func analyze(_ frames: [PoseFrame], lift: LiftKind, duration: TimeInterval?) -> Analysis {
        let result = LiftFormAnalyzer.analyze(frames, lift: lift, recording: duration.map { 0...$0 })
        return Analysis(analyzer: result.analyzer, summary: result.analyzer.finish(), setRange: result.setRange)
    }

    isolated deinit {
        replayLink?.invalidate()
        keyFrameTask?.cancel()
        liftDecisionTask?.cancel()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        player?.pause()
        // The uploaded copy is deleted once `videoLease` and its save both let go of it.
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        navigationItem.largeTitleDisplayMode = .never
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
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
        ])

        if let video {
            let card = makeVideoCard(aspect: video.aspect)
            stack.addArrangedSubview(card)
            stack.setCustomSpacing(8, after: card)
            if videoDuration == nil {
                Task { [weak self] in
                    guard let duration = try? await AVURLAsset(url: video.url).load(.duration).seconds,
                          duration.isFinite, duration > 0, let self else { return }
                    self.videoDuration = duration
                    self.updateTimeline(at: self.shownTime ?? 0)
                    self.renderTrimRow()
                }
            }
        } else if let first = frames.first {
            let card = makeReplayCard(aspect: first.aspect)
            stack.addArrangedSubview(card)
            stack.setCustomSpacing(8, after: card)
        }
        if video != nil || !frames.isEmpty {
            stack.addArrangedSubview(makePlaybackControls())
            configureTrimRow()
            stack.addArrangedSubview(trimRow)
            if video == nil, newRecording?.source == .camera {
                stack.addArrangedSubview(LiftFormUI.footnote(AppLanguage.text("Video unavailable. Showing tracked joints.")))
            }
        }
        prepareIdealForm()
        configureKeyFrames()
        stack.addArrangedSubview(keyFrames)
        stack.setCustomSpacing(12, after: keyFrames)
        stack.addArrangedSubview(aiActions)
        stack.setCustomSpacing(20, after: aiActions)
        exercisePicker.onChange = { [weak self] _ in self?.exerciseChanged() }
        if video != nil, store != nil {
            exercisePicker.onDetectVideo = { [weak self] in self?.detectLiftFromVideo() }
        }
        stack.addArrangedSubview(exercisePicker)
        stack.addArrangedSubview(detectionLabel)
        renderDetectionNote()
        results.axis = .vertical
        results.spacing = 14
        stack.addArrangedSubview(results)
        stack.addArrangedSubview(LiftFormUI.footnote(
            AppLanguage.text("These checks are rules of thumb measured from 2D keypoints. Camera angle and tracking errors can make them wrong, so check the video yourself and ask a coach about anything that hurts."),
            color: .tertiaryLabel
        ))
        if let recordID { storedReview = history.review(for: recordID) }
        renderResults()
        loadReviewModels()
        toast.install(in: view)
        renderMenu()
        if newRecording != nil {
            save()
        } else if let recordID {
            // Keeps the list in step when the checks have changed since it was saved.
            history.update(recordID, summary: summary, exercise: exercisePicker.selection)
        }
    }

    /// Redoes the analysis for the newly picked (or re-detected) lift.
    private func exerciseChanged() {
        detectionNote = nil
        renderDetectionNote()
        let lift = exercisePicker.selection?.lift ?? LiftKind.detect(in: frames) ?? .squat
        exercisePicker.detected = exercisePicker.selection == nil ? LiftExercisePicker.plainest(lift, catalog: store?.catalog ?? []) : nil
        title = exercisePicker.shownExercise?.name ?? lift.title
        if lift != summary.lift {
            analysis = Self.analyze(frames, lift: lift, duration: videoDuration)
            prepareIdealForm()
            keyFrameTask?.cancel()
            keyFrameTask = nil
            renderResults()
        } else {
            refreshReviewCard()
        }
        if let recordID {
            history.update(recordID, summary: summary, exercise: exercisePicker.selection)
        } else if newRecording != nil {
            save()
        }
    }

    private func renderDetectionNote() {
        detectionLabel.text = detectionNote
        detectionLabel.isHidden = detectionNote == nil
    }

    private func detectLiftFromVideo() {
        guard let store, AISettings.enabled, let videoURL, liftDecisionTask == nil else { return }
        guard UserDefaults.standard.bool(forKey: FormLiftDecision.consentKey) else {
            let alert = UIAlertController(
                title: AppLanguage.text("Detect this lift with AI?"),
                message: AppLanguage.text("Up to six stills from this recording are sent to an AI model to identify the lift. The video stays on this iPhone."),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: AppLanguage.text("Detect lift"), style: .default) { [weak self] _ in
                UserDefaults.standard.set(true, forKey: FormLiftDecision.consentKey)
                self?.detectLiftFromVideo()
            })
            present(alert, animated: true)
            return
        }
        exercisePicker.isEnabled = false
        exercisePicker.configuration?.showsActivityIndicator = true
        detectionNote = AppLanguage.text("Identifying the lift…")
        renderDetectionNote()
        let videoLease = videoLease
        let reps = summary.reps
        liftDecisionTask = Task { [weak self] in
            defer { withExtendedLifetime(videoLease) {} }
            let decision: LiftKind?
            let failure: Bool
            do {
                decision = try await FormLiftDecision.detect(in: videoURL, reps: reps, store: store)
                failure = false
            } catch {
                decision = nil
                failure = true
            }
            guard let self, !Task.isCancelled else { return }
            self.liftDecisionTask = nil
            self.exercisePicker.isEnabled = true
            self.exercisePicker.configuration?.showsActivityIndicator = false
            guard let decision else {
                self.detectionNote = AppLanguage.text(failure ? "Couldn’t detect the lift right now." : "Lift unclear from video. Using the selected exercise.")
                self.renderDetectionNote()
                return
            }
            self.detectionNote = String(format: AppLanguage.text("Detected from video · %@"), decision.title)
            self.renderDetectionNote()
            guard decision != self.summary.lift, self.view.window != nil, self.presentedViewController == nil else { return }
            let exercise = LiftExercisePicker.plainest(decision, catalog: store.catalog)
            let alert = UIAlertController(
                title: String(format: AppLanguage.text("Use %@ for this check?"), exercise.name),
                message: AppLanguage.text("Recalculate the report using the poses tracked for this recording."),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: AppLanguage.text("Use detected lift"), style: .default) { [weak self] _ in
                self?.exercisePicker.select(exercise)
                self?.detectionNote = AppLanguage.text("Lift identified from video")
                self?.renderDetectionNote()
            })
            self.present(alert, animated: true)
        }
    }

    // MARK: - Saving

    /// Saves the poses and video, plus a thumbnail.
    /// A live set with no reps (the wrong lift, or nobody in frame) waits until
    /// a different exercise finds some, so failed attempts don't fill the history.
    /// An uploaded video is always kept, so it can be found again whatever was counted.
    private func save() {
        guard let recording = newRecording, video != nil || !frames.isEmpty,
              Self.savesRightAway(source: recording.source, reps: summary.reps.count) else { return }
        newRecording = nil
        let new = LiftFormHistory.NewCheck(
            frames: frames,
            summary: summary,
            exercise: exercisePicker.selection,
            source: recording.source,
            fingerprint: recording.fingerprint,
            video: recording.video,
            aspect: video?.aspect ?? frames.first?.aspect ?? 1,
            keep: recording.video == nil ? nil : analysis.setRange,
            originalDuration: videoDuration,
            thumbnailTime: thumbnailTime
        )
        let history = history
        Task { [weak self] in
            do {
                let record = try await history.save(new, replacing: recording.replacing)
                guard let self else { return }
                self.recordID = record.id
                // The exercise may have changed while the poses were being written.
                history.update(record.id, summary: self.summary, exercise: self.exercisePicker.selection)
                if let review = self.storedReview { self.saveReview(review, for: record.id) }
                self.renderMenu()
                guard recording.replacing == nil else {
                    UIAccessibility.post(notification: .announcement, argument: AppLanguage.text("Saved to history"))
                    return
                }
                self.toast.show(
                    AppLanguage.text("Saved to history"),
                    symbol: "checkmark.circle.fill",
                    action: AppLanguage.text("Undo"),
                    actionSymbol: "arrow.uturn.backward",
                    actionLabel: AppLanguage.text("Undo saving this check")
                ) { [weak self] in self?.undoSave() }
            } catch {
                self?.toast.show(
                    AppLanguage.text("Couldn't save this check"),
                    symbol: "exclamationmark.triangle.fill",
                    action: AppLanguage.text("Retry"),
                    actionSymbol: "arrow.clockwise",
                    actionLabel: AppLanguage.text("Try saving again")
                ) { [weak self] in
                    self?.newRecording = recording
                    self?.save()
                }
            }
        }
    }

    static func savesRightAway(source: FormCheckRecord.Source, reps: Int) -> Bool {
        reps > 0 || source != .camera
    }

    /// The bottom of the rep that shows the most: the worst one, else the middle one.
    private var thumbnailTime: TimeInterval? {
        let reps = summary.reps
        guard !reps.isEmpty else { return nil }
        let worst = reps.max { ($0.worstLevel ?? .good) < ($1.worstLevel ?? .good) }
        return (worst?.worstLevel ?? .good) > .good ? worst?.bottomTime : reps[reps.count / 2].bottomTime
    }

    private func undoSave() {
        guard let recordID else { return }
        history.delete(recordID)
        self.recordID = nil
        renderMenu()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Offers to track a video again when it opened a check saved earlier.
    func offerAnalyzeAgain(checkedAt date: Date, perform: @escaping () -> Void) {
        loadViewIfNeeded()
        toast.show(
            String(format: AppLanguage.text("Checked before · %@"), FormCheckRecord.dateTitle(date)),
            symbol: "clock.arrow.circlepath",
            action: AppLanguage.text("Analyze again"),
            actionSymbol: "arrow.clockwise",
            actionLabel: AppLanguage.text("Track this video again")
        ) { perform() }
    }

    private func renderMenu() {
        guard recordID != nil else {
            navigationItem.setRightBarButton(nil, animated: true)
            return
        }
        let all = UIAction(title: AppLanguage.text("All checks"), image: UIImage(systemName: "clock.arrow.circlepath")) { [weak self] _ in
            guard let self else { return }
            self.navigationController?.pushViewController(LiftFormHistoryViewController(store: self.store), animated: true)
        }
        let delete = UIAction(title: AppLanguage.text("Delete check"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            self?.confirmDelete()
        }
        let item = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: [all, UIMenu(options: .displayInline, children: [delete])]))
        item.accessibilityLabel = AppLanguage.text("More")
        navigationItem.setRightBarButton(item, animated: true)
    }

    private func confirmDelete() {
        let alert = UIAlertController(
            title: AppLanguage.text("Delete this check?"),
            message: AppLanguage.text("Its clip and results are removed from this iPhone."),
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: AppLanguage.text("Delete check"), style: .destructive) { [weak self] _ in
            guard let self, let recordID = self.recordID else { return }
            self.history.delete(recordID)
            self.recordID = nil
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self.navigationController?.popViewController(animated: true)
        })
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        alert.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(alert, animated: true)
    }

    private func renderResults() {
        results.arrangedSubviews.forEach { $0.removeFromSuperview() }
        results.addArrangedSubview(makeHeaderCard())
        if let card = makeReviewCard() { results.addArrangedSubview(card) }
        if summary.reps.isEmpty {
            results.addArrangedSubview(makeNoRepsCard())
        } else {
            if !summary.findings.isEmpty { results.addArrangedSubview(makeFindingsCard()) }
            if idealFit != nil { results.addArrangedSubview(makeIdealCard()) }
            results.addArrangedSubview(makeRepsCard())
        }
        if !summary.tips.isEmpty { results.addArrangedSubview(makeTipsCard()) }
        if analyzer.heights.compactMap({ $0 }).count > 4 { results.addArrangedSubview(makeChartCard()) }
        renderTrimRow()
        renderKeyFrames()
        renderAIActions()
        resetPlayback(at: shownTime ?? playbackRange.lowerBound)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if playbackIsPlaying { player?.play() }
        if videoURL == nil, !analyzer.frames.isEmpty, replayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(replayTick(_:)))
            link.add(to: .main, forMode: .common)
            replayLink = link
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        player?.pause()
        // The display link retains this controller, so drop it while off screen.
        replayLink?.invalidate()
        replayLink = nil
        replayLastTick = nil
    }

    // MARK: - Video

    private var playbackRange: ClosedRange<TimeInterval> {
        if let trim = activePlaybackTrim { return trim }
        if video != nil, let videoDuration { return 0...videoDuration }
        return (video == nil ? frames.first?.time ?? 0 : 0)...max(0, frames.last?.time ?? 0)
    }

    private var activePlaybackTrim: ClosedRange<TimeInterval>? {
        if showsWholeVideo { return nil }
        if playsSavedOriginal { return analysis.setRange ?? savedRange }
        return savedRange == nil ? analysis.setRange : nil
    }

    private func resetPlayback(at time: TimeInterval) {
        seekGeneration += 1
        pendingSeek = nil
        if let player, let video {
            looper?.disableLooping()
            player.pause()
            player.removeAllItems()
            var range = CMTimeRange.invalid
            if let set = activePlaybackTrim {
                range = CMTimeRange(start: CMTime(seconds: set.lowerBound, preferredTimescale: 600), end: CMTime(seconds: set.upperBound, preferredTimescale: 600))
            }
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: video.url), timeRange: range)
        }
        movePlayhead(to: time)
        setPlaying(playbackIsPlaying)
    }

    private func makePlaybackControls() -> UIView {
        playbackButton.addTarget(self, action: #selector(togglePlayback), for: .touchUpInside)
        playbackButton.tintColor = Theme.accent
        playbackButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        playbackButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        scrubber.minimumValue = 0
        scrubber.maximumValue = 1
        scrubber.minimumTrackTintColor = Theme.accent
        scrubber.accessibilityLabel = AppLanguage.text("Scrub lift")
        scrubber.addAction(UIAction { [weak self] _ in self?.scrub() }, for: [.touchDown, .valueChanged])
        playbackTime.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        playbackTime.textColor = .secondaryLabel
        playbackTime.setContentCompressionResistancePriority(.required, for: .horizontal)
        playbackTime.isAccessibilityElement = false
        let row = UIStackView(arrangedSubviews: [playbackButton, scrubber, playbackTime])
        row.alignment = .center
        row.spacing = 10
        return row
    }

    private func scrub() {
        let range = playbackRange
        setPlaying(false)
        movePlayhead(to: range.lowerBound + Double(scrubber.value) * (range.upperBound - range.lowerBound))
    }

    private func updateTimeline(at time: TimeInterval) {
        let range = playbackRange
        let duration = range.upperBound - range.lowerBound
        let elapsed = min(duration, max(0, time - range.lowerBound))
        scrubber.isEnabled = duration > 0
        if !scrubber.isTracking { scrubber.value = duration > 0 ? Float(elapsed / duration) : 0 }
        let position = Self.clock(elapsed, fractional: true)
        let length = Self.clock(duration, fractional: true)
        playbackTime.text = "\(position) / \(length)"
        scrubber.accessibilityValue = String(format: AppLanguage.text("%@ of %@"), position, length)
    }

    private func movePlayhead(to time: TimeInterval) {
        let range = playbackRange
        // The exact end of a loop can advance AVQueuePlayer to the next item.
        let lastPlayable = player == nil ? range.upperBound : max(range.lowerBound, range.upperBound - 1.0 / 60)
        let time = min(max(range.lowerBound, time), lastPlayable)
        replayTime = time
        showFrame(at: time)
        guard player != nil else { return }
        let needsSeek = pendingSeek == nil
        pendingSeek = time
        if needsSeek { seekPlayer(to: time) }
    }

    private func seekPlayer(to time: TimeInterval) {
        let generation = seekGeneration
        player?.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.seekGeneration == generation else { return }
                if let target = self.pendingSeek, target != time {
                    self.seekPlayer(to: target)
                } else {
                    self.pendingSeek = nil
                }
            }
        }
    }

    /// "Trimmed to your set" with a button to see the setup and re-rack too.
    private func configureTrimRow() {
        trimLabel.font = .preferredFont(forTextStyle: .footnote)
        trimLabel.adjustsFontForContentSizeCategory = true
        trimLabel.textColor = .secondaryLabel
        trimLabel.numberOfLines = 0
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = .zero
        configuration.baseForegroundColor = Theme.accent
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .footnote).withWeight(.semibold)
            return attributes
        }
        trimButton.configuration = configuration
        trimButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        trimButton.setContentHuggingPriority(.required, for: .horizontal)
        trimButton.addAction(UIAction { [weak self] _ in self?.toggleWholeVideo() }, for: .touchUpInside)
        let details = UIStackView(arrangedSubviews: [trimLabel, trimButton])
        details.spacing = 12
        details.alignment = .center
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            details.axis = .vertical
            details.alignment = .leading
        }
        trimTrack.backgroundColor = .systemFill
        trimTrack.layer.cornerRadius = 2
        trimTrack.heightAnchor.constraint(equalToConstant: 4).isActive = true
        keptTrack.backgroundColor = Theme.accent
        keptTrack.layer.cornerRadius = 2
        keptTrack.translatesAutoresizingMaskIntoConstraints = false
        trimTrack.addSubview(keptTrack)
        trimTrack.addLayoutGuide(trimmedStart)
        NSLayoutConstraint.activate([
            trimmedStart.leftAnchor.constraint(equalTo: trimTrack.leftAnchor),
            trimmedStart.topAnchor.constraint(equalTo: trimTrack.topAnchor),
            trimmedStart.bottomAnchor.constraint(equalTo: trimTrack.bottomAnchor),
            keptTrack.leftAnchor.constraint(equalTo: trimmedStart.rightAnchor),
            keptTrack.topAnchor.constraint(equalTo: trimTrack.topAnchor),
            keptTrack.bottomAnchor.constraint(equalTo: trimTrack.bottomAnchor),
        ])
        trimRow.addArrangedSubview(trimTrack)
        trimRow.addArrangedSubview(details)
        trimRow.axis = .vertical
        trimRow.spacing = 8
        trimRow.isLayoutMarginsRelativeArrangement = true
        trimRow.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
    }

    private func renderTrimRow() {
        let set = savedRange ?? analysis.setRange
        trimRow.isHidden = set == nil
        guard let set else { return }
        trimButton.isHidden = savedRange != nil && !playsSavedOriginal
        let start = video == nil && savedRange == nil ? frames.first?.time ?? 0 : 0
        let end = originalDuration ?? savedRange?.upperBound ?? videoDuration ?? frames.last?.time ?? 0
        trimLabel.text = String(format: AppLanguage.text("Trimmed %@ before · %@ after"),
                                Self.clock(set.lowerBound - start, fractional: true),
                                Self.clock(end - set.upperBound, fractional: true))
        trimButton.configuration?.title = AppLanguage.text(showsWholeVideo ? "Show only the set" : "Show whole video")
        let duration = end - start
        trimTrack.isHidden = duration <= 0
        guard duration > 0 else { return }
        let leading = max(0, set.lowerBound - start) / duration
        let kept = min(1, (set.upperBound - set.lowerBound) / duration)
        NSLayoutConstraint.deactivate(trimTrackConstraints)
        trimTrackConstraints = [
            leading > 0 ? trimmedStart.widthAnchor.constraint(equalTo: trimTrack.widthAnchor, multiplier: leading)
                : trimmedStart.widthAnchor.constraint(equalToConstant: 0),
            keptTrack.widthAnchor.constraint(equalTo: trimTrack.widthAnchor, multiplier: kept),
        ]
        NSLayoutConstraint.activate(trimTrackConstraints)
    }

    private func toggleWholeVideo() {
        showsWholeVideo.toggle()
        renderTrimRow()
        resetPlayback(at: shownTime ?? playbackRange.lowerBound)
    }

    /// "0:07" or "1:12".
    static func clock(_ seconds: TimeInterval, fractional: Bool = false) -> String {
        let tenths = Int((max(0, seconds) * 10).rounded(.down))
        let whole = tenths / 10
        if fractional { return String(format: "%d:%02d.%d", whole / 60, whole % 60, tenths % 10) }
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    /// A black card the size of the video with the skeleton overlay and a play icon on top.
    private func makePlaybackContainer(aspect: Double, layers: [UIView]) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        container.layer.cornerRadius = 20
        container.layer.cornerCurve = .continuous
        container.clipsToBounds = true
        overlay.fillsBounds = false
        overlay.imageAspect = aspect
        playIcon.tintColor = .white
        playIcon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
        playIcon.layer.shadowOpacity = 0.4
        playIcon.layer.shadowRadius = 6
        playIcon.layer.shadowOffset = .zero
        for subview in layers + [overlay, playIcon] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(subview)
        }
        let height = container.heightAnchor.constraint(equalTo: container.widthAnchor, multiplier: CGFloat(1 / max(0.3, aspect)))
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            height,
            container.heightAnchor.constraint(lessThanOrEqualToConstant: 360),
            overlay.topAnchor.constraint(equalTo: container.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            playIcon.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            playIcon.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        for layer in layers {
            NSLayoutConstraint.activate([
                layer.topAnchor.constraint(equalTo: container.topAnchor),
                layer.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                layer.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                layer.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])
        }
        container.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(togglePlayback)))
        container.isAccessibilityElement = true
        container.accessibilityTraits = .startsMediaSession
        container.accessibilityHint = AppLanguage.text("Plays or pauses the video.")
        return container
    }

    private func makeVideoCard(aspect: Double) -> UIView {
        let player = AVQueuePlayer()
        player.isMuted = true
        self.player = player
        playerView.playerLayer.player = player
        playerView.playerLayer.videoGravity = .resizeAspect
        let container = makePlaybackContainer(aspect: aspect, layers: [playerView])
        container.accessibilityLabel = AppLanguage.text("Your video with tracked joints")
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.pendingSeek == nil, !self.scrubber.isTracking else { return }
                self.showFrame(at: time.seconds)
            }
        }
        return container
    }

    /// Replays tracked joints when the recording is unavailable.
    private func makeReplayCard(aspect: Double) -> UIView {
        let container = makePlaybackContainer(aspect: aspect, layers: [])
        container.accessibilityLabel = AppLanguage.text("Replay of your tracked joints")
        replayTime = frames.first?.time ?? 0
        return container
    }

    @objc private func replayTick(_ link: CADisplayLink) {
        defer { replayLastTick = link.timestamp }
        let range = playbackRange
        guard playbackIsPlaying, range.upperBound > range.lowerBound else { return }
        let step = replayLastTick.map { min(0.1, link.timestamp - $0) } ?? 0
        replayTime += step
        // Loop with a short pause on the last frame.
        if replayTime > range.upperBound + 0.6 { replayTime = range.lowerBound }
        showFrame(at: min(replayTime, range.upperBound))
    }

    @objc private func togglePlayback() {
        setPlaying(!playbackIsPlaying)
    }

    private func setPlaying(_ playing: Bool) {
        playbackIsPlaying = playing
        if playing { player?.play() } else { player?.pause() }
        playIcon.isHidden = playing
        playbackButton.setImage(UIImage(systemName: playing ? "pause.fill" : "play.fill"), for: .normal)
        playbackButton.accessibilityLabel = AppLanguage.text(playing ? "Pause" : "Play")
    }

    private func showFrame(at time: Double) {
        guard time.isFinite else { return }
        shownTime = time
        updateTimeline(at: time)
        let frames = frames
        // The full deadlift clip can contain background poses before the
        // lifter arrives and after they leave. Only the set has timed pulls.
        let showsTrackedSet = summary.lift != .deadlift || (analysis.setRange?.contains(time) ?? true)
        guard showsTrackedSet, let index = Self.nearestFrame(frames, to: time), abs(frames[index].time - time) < 0.25 else {
            overlay.show(nil)
            idealView.show(ghost: nil, user: nil, deviations: [])
            chart.setCursor(time)
            return
        }
        var frame = frames[index]
        if frame.movement?.lift != summary.lift { frame.movement = nil }
        let trail = frames[max(0, index - 40)...index].filter { frame.time - $0.time <= 1.5 }
            .compactMap { summary.usesTrackedMovement ? $0.movement?.imagePoint : $0.rawWrists }
        overlay.show(frame, trail: trail, focus: summary.lift.mainAngle(in: frame).map { (summary.lift.mainJoint, $0) }, ghost: showIdealForm(at: frame.time))
        chart.setCursor(time)
    }

    /// Binary search over frames sorted by time.
    static func nearestFrame(_ frames: [PoseFrame], to time: Double) -> Int? {
        PoseFrame.nearestIndex(frames, to: time)
    }

    private func seek(to time: Double) {
        movePlayhead(to: time)
        setPlaying(true)
        scrollToPlayback()
    }

    // MARK: - Ideal form

    /// The ghost is drawn side on, so it only goes over side and angled videos.
    private var idealMatchesVideo: Bool { summary.view.showsSideChecks }

    private func prepareIdealForm() {
        let frames = analyzer.frames
        idealFit = nil
        idealPhases = []
        guard let fit = IdealFormFit.fit(summary.lift, bodyFrames: frames, anchorFrames: frames) else { return }
        idealFit = fit
        idealPhases = fit.phases(frames: frames, heights: analyzer.heights, reps: summary.reps)
        idealView.configure(fit: fit)
    }

    /// Updates the 3D figure for this frame and returns the ghost for the video overlay, when it's on.
    private func showIdealForm(at time: TimeInterval) -> IdealFormOverlay? {
        let frames = analyzer.frames
        guard let base = idealFit, let index = Self.nearestFrame(frames, to: time), abs(frames[index].time - time) < 0.25,
              idealPhases.indices.contains(index), let phase = idealPhases[index] else {
            idealView.show(ghost: nil, user: nil, deviations: [])
            return nil
        }
        // Feet (or shoulders, for bench) stay put; a local median follows small camera nudges.
        let fit = base.anchored(to: frames[max(0, index - 20)...min(frames.count - 1, index + 20)])
        let frame = frames[index]
        let pose = fit.pose(phase)
        let ghost = fit.project(pose, aspect: frame.aspect, time: frame.time)
        let deviations = idealMatchesVideo ? fit.deviations(user: frame, ghost: ghost) : []
        idealView.show(ghost: pose, user: idealMatchesVideo ? fit.bodySpace(frame, depthFrom: pose) : nil, deviations: Set(deviations.map(\.joint)))
        guard IdealFormPreference.isEnabled, idealMatchesVideo else { return nil }
        return IdealFormOverlay(frame: ghost, deviations: deviations)
    }

    private func makeIdealCard() -> UIView {
        let card = LiftFormUI.card()
        card.addArrangedSubview(LiftFormUI.sectionTitle(AppLanguage.text("Ideal form")))

        let stage = UIView()
        stage.backgroundColor = .black
        stage.layer.cornerRadius = 16
        stage.layer.cornerCurve = .continuous
        stage.clipsToBounds = true
        idealView.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(idealView)
        NSLayoutConstraint.activate([
            stage.heightAnchor.constraint(equalToConstant: 300),
            idealView.topAnchor.constraint(equalTo: stage.topAnchor),
            idealView.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
            idealView.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            idealView.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
        ])
        card.addArrangedSubview(stage)

        let legend = NSMutableAttributedString()
        let font = UIFont.preferredFont(forTextStyle: .footnote)
        let comparison = [
            ("●", Theme.accent, AppLanguage.text("You")),
            ("◯", UIColor.systemOrange, AppLanguage.text("Off the ideal")),
        ]
        let entries = [("●", UIColor.idealForm, AppLanguage.text("Ideal"))] + (idealMatchesVideo ? comparison : [])
        for (index, (symbol, color, text)) in entries.enumerated() {
            if index > 0 { legend.append(NSAttributedString(string: "   ")) }
            legend.append(NSAttributedString(string: symbol + " ", attributes: [.font: font, .foregroundColor: color]))
            legend.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel]))
        }
        let legendLabel = LiftFormUI.footnote("")
        legendLabel.attributedText = legend
        card.addArrangedSubview(legendLabel)
        card.addArrangedSubview(LiftFormUI.footnote(AppLanguage.text("Drag to rotate. Double-tap for the side view."), color: .tertiaryLabel))
        card.addArrangedSubview(LiftFormUI.footnote(summary.lift.idealFormSummary, color: .label))
        if idealMatchesVideo {
            card.addArrangedSubview(LiftFormUI.footnote(AppLanguage.text("Your tracked joints use estimated depth in 3D. Orange rings mark where they differ from the reference in the side view.")))
        }

        if idealMatchesVideo {
            let label = UILabel()
            label.text = AppLanguage.text("Show on replay")
            label.font = .preferredFont(forTextStyle: .body)
            label.adjustsFontForContentSizeCategory = true
            let toggle = UISwitch()
            toggle.isOn = IdealFormPreference.isEnabled
            toggle.onTintColor = .idealForm
            toggle.accessibilityLabel = label.text
            toggle.addAction(UIAction { [weak self, weak toggle] _ in
                guard let self, let toggle else { return }
                IdealFormPreference.isEnabled = toggle.isOn
                if let time = self.shownTime { self.showFrame(at: time) }
            }, for: .valueChanged)
            let row = UIStackView(arrangedSubviews: [label, UIView(), toggle])
            row.alignment = .center
            card.addArrangedSubview(row)
        } else {
            card.addArrangedSubview(LiftFormUI.footnote(AppLanguage.text("Film from the side to compare your joints with the ideal."), color: .systemOrange))
        }
        return card
    }

    // MARK: - Cards

    private var showsPressCycles: Bool { summary.usesTrackedMovement && summary.lift == .bench }

    private func makeHeaderCard() -> UIView {
        let card = LiftFormUI.card()
        card.spacing = 4
        let count = summary.reps.count
        let value = NSMutableAttributedString(string: "\(count)", attributes: [.font: UIFont.rounded(48, .bold), .foregroundColor: UIColor.label])
        let unit = showsPressCycles
            ? AppLanguage.countUnit(count, english: ("press cycle", "press cycles"), ukrainian: ("цикл жиму", "цикли жиму", "циклів жиму"))
            : AppLanguage.countUnit(count, english: ("rep", "reps"), ukrainian: ("повторення", "повторення", "повторень"))
        value.append(NSAttributedString(
            string: " " + unit,
            attributes: [.font: UIFont.preferredFont(forTextStyle: .title3).withWeight(.medium), .foregroundColor: UIColor.secondaryLabel]
        ))
        let countLabel = UILabel()
        countLabel.attributedText = value
        card.addArrangedSubview(countLabel)
        var details = summary.usesTrackedMovement ? [] : [summary.view.title]
        if let descent = summary.averageDescent {
            details.append(String(format: AppLanguage.text("Down %@ s"), String(format: "%.1f", descent)))
        }
        if let ascent = summary.averageAscent {
            details.append(String(format: AppLanguage.text("Up %@ s"), String(format: "%.1f", ascent)))
        }
        if !details.isEmpty { card.addArrangedSubview(LiftFormUI.footnote(details.joined(separator: " · "))) }
        if summary.usesTrackedMovement {
            let note = showsPressCycles
                ? AppLanguage.text("Reps estimated from bar movement, including assisted presses. Form checks need a clear view of the lifter.")
                : AppLanguage.text("Rep timing comes from the visible grip. The rack blocks the joints needed to score form.")
            card.addArrangedSubview(LiftFormUI.footnote(note))
        }
        if let savedAt {
            let saved = LiftFormUI.footnote(String(format: AppLanguage.text("Saved · %@"), FormCheckRecord.dateTitle(savedAt)), color: .tertiaryLabel)
            card.setCustomSpacing(2, after: card.arrangedSubviews[card.arrangedSubviews.count - 1])
            card.addArrangedSubview(saved)
        }
        return card
    }

    private func makeNoRepsCard() -> UIView {
        let card = LiftFormUI.card()
        card.addArrangedSubview(LiftFormUI.sectionTitle(AppLanguage.text("No reps found")))
        card.addArrangedSubview(LiftFormUI.footnote(AppLanguage.text("A rep counts when your hips, shoulders or hands (by lift) travel at least a quarter of your torso length and come back up. Keep your whole body in view and the phone still, then try again.")))
        return card
    }

    private func makeFindingsCard() -> UIView {
        let card = LiftFormUI.card()
        card.spacing = 16
        card.addArrangedSubview(LiftFormUI.sectionTitle(AppLanguage.text("Form")))
        for finding in summary.findings {
            card.addArrangedSubview(LiftFormUI.feedbackRow(finding.feedback, lift: summary.lift, note: repsNote(finding)))
        }
        return card
    }

    private func repsNote(_ finding: LiftFormSummary.Finding) -> String? {
        guard summary.reps.count > 1 else { return nil }
        if finding.reps.count == summary.reps.count { return AppLanguage.text("All reps") }
        let numbers = finding.reps.map(String.init).joined(separator: ", ")
        return finding.reps.count == 1
            ? String(format: AppLanguage.text("Rep %@"), numbers)
            : String(format: AppLanguage.text("Reps %@"), numbers)
    }

    private func makeTipsCard() -> UIView {
        let card = LiftFormUI.card()
        card.spacing = 16
        for tip in summary.tips {
            card.addArrangedSubview(LiftFormUI.feedbackRow(tip, lift: summary.lift))
        }
        return card
    }

    private func makeRepsCard() -> UIView {
        let card = LiftFormUI.card()
        card.spacing = 0
        let title = LiftFormUI.sectionTitle(AppLanguage.text(showsPressCycles ? "Press cycles" : "Reps"))
        card.addArrangedSubview(title)
        card.setCustomSpacing(8, after: title)
        for rep in summary.reps {
            card.addArrangedSubview(repRow(rep))
        }
        return card
    }

    private func repRow(_ rep: LiftRep) -> UIView {
        let number = UILabel()
        number.text = String(format: AppLanguage.text(showsPressCycles ? "Press %d" : "Rep %d"), rep.number)
        number.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
        number.setContentHuggingPriority(.required, for: .horizontal)
        let measure = UILabel()
        if let pause = rep.midPressPause {
            measure.text = String(format: AppLanguage.text("Mid-press pause %@ s"), String(format: "%.1f", pause))
            measure.numberOfLines = 0
        } else if let depth = rep.feedback.first(where: { $0.check == .depth }) {
            measure.text = depth.title
        } else if let angle = rep.bottomAngle {
            measure.text = "\(summary.lift.mainAngleName) \(Int(angle.rounded()))°"
        }
        measure.font = .preferredFont(forTextStyle: .subheadline)
        measure.textColor = .secondaryLabel
        let tempo = UILabel()
        tempo.text = String(format: AppLanguage.text("Up %@ s"), String(format: "%.1f", rep.ascentSeconds))
        tempo.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        tempo.textColor = .secondaryLabel
        tempo.setContentHuggingPriority(.required, for: .horizontal)
        let icon = UIImageView()
        if let level = rep.worstLevel {
            icon.image = UIImage(systemName: level.symbol)
            icon.tintColor = level.color
        }
        icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        icon.contentMode = .scaleAspectFit
        let row = UIStackView(arrangedSubviews: [number, measure, tempo, icon])
        row.spacing = 10
        row.alignment = .center
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0)
        let cautions = rep.feedback.filter { $0.level == .caution }.map(\.title)
        row.isAccessibilityElement = true
        row.accessibilityLabel = ([number.text, measure.text, tempo.text] + cautions).compactMap { $0 }.joined(separator: ", ")
        if videoURL != nil {
            let start = rep.startTime ?? rep.bottomTime - 1
            row.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(repTapped(_:))))
            row.tag = Int((start * 1000).rounded())
            row.accessibilityTraits = .button
            row.accessibilityHint = AppLanguage.text("Plays this rep.")
        }
        return row
    }

    @objc private func repTapped(_ gesture: UITapGestureRecognizer) {
        guard let row = gesture.view else { return }
        seek(to: Double(row.tag) / 1000 - 0.3)
    }

    private func makeChartCard() -> UIView {
        let card = LiftFormUI.card()
        card.addArrangedSubview(LiftFormUI.sectionTitle(AppLanguage.text("Movement")))
        chart.set(frames: analyzer.frames, heights: analyzer.heights, reps: summary.reps)
        card.addArrangedSubview(chart)
        card.addArrangedSubview(LiftFormUI.footnote(AppLanguage.text("Dots mark the bottom of each rep. Swipe across to see longer sets.")))
        return card
    }
}

#if DEBUG
extension LiftFormReportViewController {
    /// Demo screenshots: pause the skeleton replay at `time` and turn the 3D figure to `yaw` degrees.
    func freezeDemo(at time: Double?, yaw: Double?) {
        loadViewIfNeeded()
        if let time {
            setPlaying(false)
            movePlayhead(to: time)
        }
        if let yaw { idealView.setOrbit(IdealFormOrbit(yaw: yaw * .pi / 180, pitch: yaw == 0 ? 0 : IdealFormOrbit.threeQuarter.pitch)) }
    }
}
#endif

/// A view whose layer plays video.
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

// MARK: - Coach review

extension LiftFormReportViewController {
    private static let reviewConsentKey = "FastGym.formReviewConsent"

    /// Shown once there are reps to talk about and AI features are on.
    private func makeReviewCard() -> UIView? {
        guard store != nil, !summary.reps.isEmpty, AISettings.enabled else { return nil }
        let state: FormReviewCardView.State
        if let reviewProgress {
            state = reviewProgress
        } else if let storedReview {
            state = .done(storedReview, stale: storedReview.inputHash != reviewInputs().hash)
        } else {
            return nil
        }
        let card = FormReviewCardView(state: state)
        card.onReview = { [weak self] in self?.analyzeWithAI() }
        card.onShowStills = { [weak self] in self?.showReviewStills() }
        card.onSeekRep = { [weak self] number in
            guard let self, let rep = self.summary.reps.first(where: { $0.number == number }) else { return }
            self.seek(to: (rep.startTime ?? rep.bottomTime) - 0.3)
        }
        card.onSeekPanel = { [weak self] number in
            guard let self, let times = self.storedReview?.panelTimes, times.indices.contains(number - 1) else { return }
            self.showStill(at: times[number - 1])
        }
        reviewCard = card
        return card
    }

    private func refreshReviewCard() {
        renderAIActions()
        let old = reviewCard
        guard let card = makeReviewCard() else {
            old?.removeFromSuperview()
            return
        }
        UIView.performWithoutAnimation {
            old?.removeFromSuperview()
            results.insertArrangedSubview(card, at: 1)
            results.layoutIfNeeded()
        }
        card.alpha = 0
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) { card.alpha = 1 }
    }

    /// The stills, the measurements, and a hash of the measurements that ignores
    /// the history list, so a newer check elsewhere doesn't mark this review stale.
    private func reviewInputs() -> (panels: [FormReviewPanel], json: String, hash: String) {
        let panels = FormReviewPanel.choose(lift: summary.lift, reps: summary.reps, frames: frames)
        let name = exercisePicker.shownExercise?.name ?? summary.lift.title
        let own = FormReviewInput.json(summary: summary, frames: frames, panels: panels, exerciseName: name, previous: [])
        let previous = exercisePicker.shownExercise.map { history.records(for: $0) }?.filter { $0.id != recordID } ?? []
        let json = previous.isEmpty ? own : FormReviewInput.json(summary: summary, frames: frames, panels: panels, exerciseName: name, previous: previous)
        return (panels, json, FormReviewInput.hash(own, language: FormReviewInput.language))
    }

    /// `onStart` runs once the request is under way (after the consent alert, if it shows).
    private func requestReview(onStart: (() -> Void)? = nil) {
        guard let store, AISettings.enabled, !reviewIsWorking, !summary.reps.isEmpty else { return }
        guard UserDefaults.standard.bool(forKey: Self.reviewConsentKey) else {
            let alert = UIAlertController(
                title: AppLanguage.text("Review with AI?"),
                message: AppLanguage.text("Up to 15 stills from this set, with your tracked joints drawn on, and the measurements are sent to an AI model for review. The video itself isn't uploaded, and nothing is kept on the server. The review is saved with this check on your iPhone."),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: AppLanguage.text("Review"), style: .default) { [weak self] _ in
                UserDefaults.standard.set(true, forKey: Self.reviewConsentKey)
                self?.requestReview(onStart: onStart)
            })
            present(alert, animated: true)
            return
        }
        let inputs = reviewInputs()
        guard !inputs.panels.isEmpty else { return }
        let stills = inputs.panels.map { panel in
            FormReviewSheet.Still(panel: panel, pose: frames[panel.frameIndex], ghost: idealGhost(at: panel.frameIndex))
        }
        let aspect = video?.aspect ?? frames[0].aspect
        let videoURL = videoURL
        let model = chosenModel
        let videoLease = videoLease
        reviewProgress = .working(sheet: nil, stills: stills.count)
        refreshReviewCard()
        onStart?()
        Task { [weak self] in
            defer { withExtendedLifetime(videoLease) {} }
            guard let (sheet, photographedPanels) = await FormReviewSheet.render(stills, video: videoURL, aspect: aspect) else {
                self?.reviewFailed(AppLanguage.text("Couldn't prepare the stills."))
                return
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-FastGymFormReviewOnLaunch") {
                try? sheet.jpegData(compressionQuality: 0.72)?.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("form-review-stills.jpg"))
                try? inputs.json.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("form-review-analysis.json"), atomically: true, encoding: .utf8)
            }
            #endif
            self?.reviewProgress = .working(sheet: sheet, stills: stills.count)
            self?.refreshReviewCard()
            do {
                let stored = try await FormReviewRequest.run(store: store, analysisJSON: inputs.json, inputHash: inputs.hash, sheet: sheet, panels: inputs.panels, photographedPanels: photographedPanels, model: model)
                guard let self else { return }
                self.storedReview = stored
                self.reviewSheet = sheet
                self.reviewProgress = nil
                if let recordID = self.recordID { self.saveReview(stored, for: recordID) }
                self.refreshReviewCard()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                UIAccessibility.post(notification: .announcement, argument: stored.review.headline)
            } catch {
                self?.reviewFailed(Self.reviewErrorMessage(error))
            }
        }
    }

    /// The server's own messages (sign in, weekly limit, a bad reply) read well;
    /// anything else becomes a plain line instead of a request ID.
    private static func reviewErrorMessage(_ error: Error) -> String {
        guard let error = error as? ConvexError else { return AppLanguage.text("Couldn't review this set right now. Try again.") }
        if error.isNetwork { return AppLanguage.text("You're offline. Connect and try again.") }
        let message = error.message
        if message.contains("Server Error") || message.contains("Could not find") || message.hasPrefix("HTTP ") || message.contains("Request ID") {
            return AppLanguage.text("Couldn't review this set right now. Try again.")
        }
        return message
    }

    private func reviewFailed(_ message: String) {
        reviewProgress = .failed(message)
        refreshReviewCard()
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    private func saveReview(_ review: StoredFormReview, for id: UUID) {
        var saved = review
        if savedAt == nil, let offset = history.record(id)?.clipTimeOffset, offset > 0 {
            saved.panelTimes = saved.panelTimes.map { $0 - offset }
        }
        history.saveReview(saved, sheet: reviewSheet, for: id)
    }

    /// The ideal-form reference at a frame, for side-on videos.
    private func idealGhost(at index: Int) -> PoseFrame? {
        guard idealMatchesVideo, let base = idealFit, idealPhases.indices.contains(index), let phase = idealPhases[index] else { return nil }
        let fit = base.anchored(to: frames[max(0, index - 20)...min(frames.count - 1, index + 20)])
        return fit.project(fit.pose(phase), aspect: frames[index].aspect, time: frames[index].time)
    }

    /// Pauses on one moment, so a still the coach pointed at can be looked at.
    private func showStill(at time: Double) {
        setPlaying(false)
        movePlayhead(to: time)
        UISelectionFeedbackGenerator().selectionChanged()
        scrollToPlayback()
    }

    private func scrollToPlayback() {
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    #if DEBUG
    /// For `-FastGymFormReviewOnLaunch`, which also leaves the stills and measurements in tmp.
    func demoRequestReview() {
        requestReview()
        Task { [weak self] in
            for _ in 0..<240 {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self else { return }
                if let review = self.storedReview {
                    print("FormReviewDemo:", review.model, review.review.headline)
                    return
                }
            }
        }
    }

    /// For `-FastGymFormReviewSample`: shows a saved `formReview:review` reply
    /// (tmp/form-review-sample.json) without calling the server.
    func demoShowSampleReview() {
        let directory = FileManager.default.temporaryDirectory
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("form-review-sample.json")),
              let response = try? JSONDecoder().decode(FormReviewResponse.self, from: data) else { return }
        let inputs = reviewInputs()
        storedReview = StoredFormReview(
            review: response.review, model: response.model, promptVersion: response.promptVersion, language: FormReviewInput.language,
            inputHash: inputs.hash, createdAt: Date(), panelTimes: inputs.panels.map(\.time)
        )
        reviewSheet = UIImage(contentsOfFile: directory.appendingPathComponent("form-review-stills.jpg").path)
        refreshReviewCard()
    }
    #endif

    private func showReviewStills() {
        guard let sheet = reviewSheet ?? recordID.flatMap({ history.reviewSheet(for: $0) }) else { return }
        let navigation = UINavigationController(rootViewController: FormReviewStillsViewController(image: sheet))
        navigation.navigationBar.barStyle = .black
        present(navigation, animated: true)
    }
}

// MARK: - Key frames

extension LiftFormReportViewController {
    fileprivate func configureKeyFrames() {
        keyFrames.isHidden = true
        keyFrames.onSelect = { [weak self] index in
            guard let self, self.keyFrames.panels.indices.contains(index) else { return }
            self.showStill(at: self.keyFrames.panels[index].time)
        }
        keyFrames.onExpand = { [weak self] index in self?.showKeyFramesFullScreen(from: index) }

        analyzeButton.addAction(UIAction { [weak self] _ in self?.analyzeWithAI() }, for: .touchUpInside)
        modelButton.showsMenuAsPrimaryAction = true
        modelButton.accessibilityLabel = AppLanguage.text("Coach model")
        askCoachButton.configuration = Self.actionConfiguration(AppLanguage.text("Ask Coach"), symbol: "bubble.left.and.text.bubble.right", prominent: false)
        askCoachButton.accessibilityHint = AppLanguage.text("Opens Coach with these key frames and your measurements attached, ready to edit before sending.")
        askCoachButton.addAction(UIAction { [weak self] _ in self?.askCoach() }, for: .touchUpInside)
        let buttonRow = UIStackView(arrangedSubviews: [modelButton, askCoachButton])
        buttonRow.spacing = 10
        askCoachButton.setContentHuggingPriority(.required, for: .horizontal)
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory { buttonRow.axis = .vertical }
        aiActions.addArrangedSubview(buttonRow)
        aiActions.addArrangedSubview(analyzeButton)
        aiActions.axis = .vertical
        aiActions.spacing = 10
        aiActions.isHidden = true
    }

    /// Liquid Glass on iOS 26, tinted before it.
    private static func actionConfiguration(_ title: String, symbol: String, prominent: Bool) -> UIButton.Configuration {
        let iconColor: UIColor = prominent ? .white : Theme.accent
        var config: UIButton.Configuration
        if #available(iOS 26.0, *) {
            config = prominent ? .prominentGlass() : .glass()
        } else {
            config = prominent ? .filled() : .tinted()
        }
        config.baseBackgroundColor = Theme.accent
        config.baseForegroundColor = prominent ? .white : Theme.accent
        config.cornerStyle = .capsule
        // Drawn in its color up front: glass buttons ignore the foreground color for some symbols.
        config.image = UIImage(systemName: symbol)?.withTintColor(iconColor, renderingMode: .alwaysOriginal)
        config.imagePadding = 6
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .subheadline).applying(UIImage.SymbolConfiguration(weight: .semibold))
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 12, bottom: 14, trailing: 12)
        config.titleLineBreakMode = .byTruncatingTail
        config.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)]))
        return config
    }

    /// Shows the moments the review would look at, rendering them again when the reps change.
    fileprivate func renderKeyFrames() {
        let panels = FormReviewPanel.choose(lift: summary.lift, reps: summary.reps, frames: frames)
        guard panels != keyFrames.panels || keyFrameTask == nil else { return }
        keyFrameTask?.cancel()
        keyFrameTask = nil
        let wasHidden = keyFrames.isHidden
        keyFrames.show(panels)
        guard !panels.isEmpty else { return }
        if wasHidden, view.window != nil { keyFrames.blurIn() }
        let stills = panels.map { FormReviewSheet.Still(panel: $0, pose: frames[$0.frameIndex], ghost: idealGhost(at: $0.frameIndex)) }
        let videoURL = videoURL
        let videoLease = videoLease
        let aspect = video?.aspect ?? frames[0].aspect
        let task = Task.detached(priority: .userInitiated) {
            defer { withExtendedLifetime(videoLease) {} }
            return await FormReviewSheet.renderStills(stills, video: videoURL, aspect: aspect)
        }
        keyFrameTask = task
        Task { [weak self] in
            let images = await task.value
            guard let self, self.keyFrames.panels == panels, !task.isCancelled else { return }
            self.keyFrames.setImages(images)
        }
    }

    /// The rendered stills, waiting for them if they're still on the way.
    private func keyFrameImages() async -> [UIImage] {
        if !keyFrames.images.isEmpty { return keyFrames.images }
        return await keyFrameTask?.value ?? []
    }

    fileprivate func renderAIActions() {
        let hidden = store == nil || summary.reps.isEmpty || !AISettings.enabled
        if aiActions.isHidden != hidden { aiActions.isHidden = hidden }
        guard !hidden else { return }
        let title = AppLanguage.text(reviewIsWorking ? "Analyzing…" : "Analyze with Coach")
        var config = Self.actionConfiguration(title, symbol: "sparkles", prominent: true)
        config.showsActivityIndicator = reviewIsWorking
        analyzeButton.configuration = config
        analyzeButton.isEnabled = !reviewIsWorking
        analyzeButton.accessibilityHint = AppLanguage.text("Sends these key frames and your measurements to the selected model.")
        renderModelPicker()
    }

    private func analyzeWithAI() {
        requestReview { [weak self] in self?.scrollToReview() }
    }

    private var reviewIsWorking: Bool {
        if case .working = reviewProgress { return true }
        return false
    }

    private func loadReviewModels() {
        guard let store, AISettings.enabled else { return }
        modelCatalogFailed = false
        renderModelPicker()
        Task { [weak self] in
            do {
                let catalog: FormReviewRequest.ModelCatalog = try await store.featureQuery("formReview:listModels")
                self?.modelCatalog = catalog
            } catch {
                self?.modelCatalogFailed = true
            }
            self?.renderModelPicker()
        }
    }

    private func renderModelPicker() {
        let model = chosenModel ?? modelCatalog?.defaultModel
        let label = modelCatalog?.models.first { $0.id == model }?.label
            ?? model.map(FormReviewRequest.modelName) ?? AppLanguage.text("Default model")
        let title = String(format: AppLanguage.text("Model · %@"), label)
        modelButton.configuration = Self.actionConfiguration(title, symbol: "chevron.up.chevron.down", prominent: false)
        modelButton.accessibilityValue = label
        modelButton.isEnabled = !reviewIsWorking && (modelCatalog != nil || modelCatalogFailed)
        let defaultItem = UIAction(title: AppLanguage.text("Default model"), state: chosenModel == nil ? .on : .off) { [weak self] _ in
            self?.chosenModel = nil
            self?.renderModelPicker()
        }
        var actions = [defaultItem]
        if let modelCatalog {
            actions += modelCatalog.models.filter { $0.id != modelCatalog.defaultModel }.map { model in
                UIAction(title: model.label, state: chosenModel == model.id ? .on : .off) { [weak self] _ in
                    self?.chosenModel = model.id
                    self?.renderModelPicker()
                }
            }
        } else if modelCatalogFailed {
            actions.append(UIAction(title: AppLanguage.text("Retry loading models"), image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in
                self?.loadReviewModels()
            })
        }
        modelButton.menu = UIMenu(title: AppLanguage.text("Coach model"), children: actions)
    }

    private func scrollToReview() {
        guard let card = reviewCard else { return }
        view.layoutIfNeeded()
        let top = card.convert(card.bounds, to: scroll).minY - scroll.adjustedContentInset.top - 12
        let maximum = max(-scroll.adjustedContentInset.top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(max(-scroll.adjustedContentInset.top, top), maximum)), animated: true)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.18, delay: 0.35, options: [.allowUserInteraction, .curveEaseOut]) {
            card.transform = CGAffineTransform(scaleX: 1.015, y: 1.015)
        } completion: { _ in
            UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
                card.transform = .identity
            }
        }
    }

    /// Opens Coach with the most telling stills and the measurements attached and
    /// a question drafted. Coach reads text, so each still goes with what it shows.
    private func askCoach() {
        guard let store, !summary.reps.isEmpty else { return }
        askCoachButton.configuration?.showsActivityIndicator = true
        Task { [weak self] in
            guard let self else { return }
            let images = await self.keyFrameImages()
            self.askCoachButton.configuration?.showsActivityIndicator = false
            let panels = self.keyFrames.panels
            guard !panels.isEmpty, images.count == panels.count else { return }
            let picks = LiftFormKeyFrames.coachPicks(panels)
            let name = self.exercisePicker.shownExercise?.name ?? self.summary.lift.title
            let previous = self.exercisePicker.shownExercise.map { self.history.records(for: $0) }?.filter { $0.id != self.recordID } ?? []
            let json = FormReviewInput.json(summary: self.summary, frames: self.frames, panels: picks, exerciseName: name, previous: previous)
            var attachments = picks.compactMap { pick -> CoachAttachment? in
                guard let index = panels.firstIndex(of: pick) else { return nil }
                return CoachAttachment(
                    kind: .file,
                    name: pick.label,
                    thumbnail: CoachAttachmentReader.thumbnail(images[index]),
                    text: LiftFormKeyFrames.stillDescription(pick, frame: self.summary.usesTrackedMovement ? nil : self.frames[pick.frameIndex])
                )
            }
            let currentReview = self.storedReview.flatMap { $0.inputHash == self.reviewInputs().hash ? $0 : nil }
            attachments.append(CoachAttachment(
                kind: .file,
                name: AppLanguage.text("Form check measurements"),
                text: LiftFormKeyFrames.coachMeasurements(json: json, review: currentReview)
            ))
            let coach = CoachViewController(store: store)
            self.navigationController?.pushViewController(coach, animated: true)
            coach.startDraft(LiftFormKeyFrames.coachDraft(exercise: name, date: self.savedAt ?? Date(), summary: self.summary), attachments: attachments)
        }
    }

    private func showKeyFramesFullScreen(from index: Int) {
        Task { [weak self] in
            guard let self else { return }
            let images = await self.keyFrameImages()
            let panels = self.keyFrames.panels
            guard !images.isEmpty, images.count == panels.count, self.presentedViewController == nil else { return }
            self.present(LiftFormKeyFramesViewController.sheet(images: images, captions: panels.map(\.label), start: index), animated: true)
        }
    }
}
