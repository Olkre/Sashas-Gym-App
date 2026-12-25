import UIKit

/// One textbook rep as a timeline: holds and moves between depths
/// (0 = top / lockout, 1 = bottom), so a scrubber can map time to a pose.
struct IdealRepTimeline: Equatable, Sendable {
    struct Segment: Equatable, Sendable {
        let duration: Double
        let from: Double
        let to: Double
        let label: String
    }

    let segments: [Segment]

    var duration: Double { segments.reduce(0) { $0 + $1.duration } }

    /// Squat and bench start standing (bar up) and go down first; a deadlift
    /// starts with the bar on the floor and is pulled up first.
    static func rep(_ lift: LiftKind) -> IdealRepTimeline {
        switch lift {
        case .squat:
            IdealRepTimeline(segments: [
                Segment(duration: 0.5, from: 0, to: 0, label: AppLanguage.text("Brace at the top")),
                Segment(duration: 1.6, from: 0, to: 1, label: AppLanguage.text("Sit down and back")),
                Segment(duration: 0.3, from: 1, to: 1, label: AppLanguage.text("Just below parallel")),
                Segment(duration: 1.2, from: 1, to: 0, label: AppLanguage.text("Drive up")),
                Segment(duration: 0.5, from: 0, to: 0, label: AppLanguage.text("Stand tall")),
            ])
        case .bench:
            IdealRepTimeline(segments: [
                Segment(duration: 0.5, from: 0, to: 0, label: AppLanguage.text("Bar over the shoulders")),
                Segment(duration: 1.5, from: 0, to: 1, label: AppLanguage.text("Lower to the chest")),
                Segment(duration: 0.4, from: 1, to: 1, label: AppLanguage.text("Touch the lower chest")),
                Segment(duration: 1.1, from: 1, to: 0, label: AppLanguage.text("Press up")),
                Segment(duration: 0.5, from: 0, to: 0, label: AppLanguage.text("Lock out")),
            ])
        case .deadlift:
            IdealRepTimeline(segments: [
                Segment(duration: 0.6, from: 1, to: 1, label: AppLanguage.text("Set up over midfoot")),
                Segment(duration: 1.5, from: 1, to: 0, label: AppLanguage.text("Push the floor away")),
                Segment(duration: 0.5, from: 0, to: 0, label: AppLanguage.text("Stand tall")),
                Segment(duration: 1.3, from: 0, to: 1, label: AppLanguage.text("Hinge back down")),
                Segment(duration: 0.3, from: 1, to: 1, label: AppLanguage.text("Set up over midfoot")),
            ])
        }
    }

    /// The pose phase and step label at `time` seconds into the rep (clamped).
    func sample(at time: Double) -> (phase: IdealPhase, label: String) {
        var remaining = min(max(time, 0), duration)
        for (index, segment) in segments.enumerated() {
            if remaining <= segment.duration || index == segments.count - 1 {
                let t = segment.duration > 0 ? min(remaining / segment.duration, 1) : 1
                let eased = t * t * (3 - 2 * t)
                let depth = segment.from + (segment.to - segment.from) * eased
                // A hold keeps the direction of the move into it.
                let ascending = segment.to < segment.from || (segment.to == segment.from && previousAscending(before: index))
                return (IdealPhase(depth: depth, ascending: ascending), segment.label)
            }
            remaining -= segment.duration
        }
        return (.top, segments.first?.label ?? "")
    }

    private func previousAscending(before index: Int) -> Bool {
        for segment in segments[..<index].reversed() where segment.to != segment.from {
            return segment.to < segment.from
        }
        return false
    }
}

/// "Show form" from an exercise page: the textbook rep as a rotatable 3D
/// skeleton on typical proportions, with play/pause and a scrubbable timeline.
final class IdealFormDemoViewController: UIViewController {
    private let lift: LiftKind
    private let exerciseName: String
    private let timeline: IdealRepTimeline
    private let fit: IdealFormFit
    private let figure = IdealForm3DView()
    private let slider = UISlider()
    private let playButton = UIButton(type: .system)
    private let stepLabel = UILabel()
    private let timeLabel = UILabel()
    private var time = 0.0
    private var playing = false
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval?
    private var resumeAfterScrub = false
    /// DEBUG launch demo: start paused at this time instead of playing.
    var pausedTime: Double?

    init(lift: LiftKind, exerciseName: String) {
        self.lift = lift
        self.exerciseName = exerciseName
        timeline = .rep(lift)
        // Typical adult proportions; the scene is framed in body units so the scale doesn't matter.
        fit = IdealFormFit(lift: lift, body: .typical, facing: 1, anchor: .zero)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    /// A page sheet with its own close button.
    static func sheet(lift: LiftKind, exerciseName: String) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: IdealFormDemoViewController(lift: lift, exerciseName: exerciseName))
        navigation.modalPresentationStyle = .pageSheet
        navigation.sheetPresentationController?.detents = [.large()]
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        title = exerciseName
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        let stage = UIView()
        stage.backgroundColor = .black
        stage.layer.cornerRadius = 22
        stage.layer.cornerCurve = .continuous
        stage.clipsToBounds = true
        figure.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(figure)
        figure.configure(fit: fit)

        stepLabel.font = .preferredFont(forTextStyle: .headline)
        stepLabel.adjustsFontForContentSizeCategory = true
        stepLabel.textColor = .white
        stepLabel.numberOfLines = 2
        stepLabel.accessibilityTraits = .updatesFrequently
        stepLabel.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(stepLabel)

        var playConfiguration = UIButton.Configuration.filled()
        playConfiguration.cornerStyle = .capsule
        playConfiguration.baseBackgroundColor = .idealForm
        playConfiguration.baseForegroundColor = .black
        playConfiguration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)
        playButton.configuration = playConfiguration
        playButton.addAction(UIAction { [weak self] _ in self?.togglePlay() }, for: .touchUpInside)
        NSLayoutConstraint.activate([
            playButton.widthAnchor.constraint(equalToConstant: 48),
            playButton.heightAnchor.constraint(equalToConstant: 48),
        ])

        slider.minimumValue = 0
        slider.maximumValue = Float(timeline.duration)
        slider.minimumTrackTintColor = .idealForm
        slider.accessibilityLabel = AppLanguage.text("Rep timeline")
        slider.addAction(UIAction { [weak self] _ in self?.scrubbed() }, for: .valueChanged)
        slider.addAction(UIAction { [weak self] _ in self?.beginScrub() }, for: .touchDown)
        slider.addAction(UIAction { [weak self] _ in self?.endScrub() }, for: [.touchUpInside, .touchUpOutside, .touchCancel])

        timeLabel.font = .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: .medium)
        timeLabel.textColor = .secondaryLabel
        timeLabel.textAlignment = .right
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let controls = UIStackView(arrangedSubviews: [playButton, slider, timeLabel])
        controls.spacing = 12
        controls.alignment = .center

        let hint = LiftFormUI.footnote(AppLanguage.text("Drag the figure to rotate. Double-tap for the side view. Drag the timeline to scrub through the rep."), color: .tertiaryLabel)
        let summary = LiftFormUI.footnote(lift.idealFormSummary, color: .label)

        let stack = UIStackView(arrangedSubviews: [stage, controls, summary, hint])
        stack.axis = .vertical
        stack.spacing = 14
        stack.setCustomSpacing(20, after: controls)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let guide = view.safeAreaLayoutGuide
        let stageHeight = stage.heightAnchor.constraint(equalTo: stage.widthAnchor, multiplier: 1.15)
        stageHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: guide.bottomAnchor, constant: -12),
            stageHeight,
            stage.heightAnchor.constraint(lessThanOrEqualTo: guide.heightAnchor, multiplier: 0.62),
            figure.topAnchor.constraint(equalTo: stage.topAnchor),
            figure.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
            figure.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            figure.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            stepLabel.topAnchor.constraint(equalTo: stage.topAnchor, constant: 16),
            stepLabel.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 18),
            stepLabel.trailingAnchor.constraint(lessThanOrEqualTo: stage.trailingAnchor, constant: -18),
        ])

        render()
        setPlaying(false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let pausedTime {
            time = min(max(pausedTime, 0), timeline.duration)
            render()
            setPlaying(false)
            return
        }
        // Reduce Motion: start paused and let the person scrub.
        if !UIAccessibility.isReduceMotionEnabled { setPlaying(true) }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setPlaying(false)
    }

    // MARK: - Playback

    private func togglePlay() {
        UISelectionFeedbackGenerator().selectionChanged()
        if !playing, time >= timeline.duration { time = 0 }
        setPlaying(!playing)
    }

    private func setPlaying(_ value: Bool) {
        playing = value
        link?.invalidate()
        link = nil
        lastTick = nil
        if value {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        var configuration = playButton.configuration
        configuration?.image = UIImage(systemName: value ? "pause.fill" : "play.fill")
        playButton.configuration = configuration
        playButton.accessibilityLabel = value ? AppLanguage.text("Pause") : AppLanguage.text("Play")
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        defer { lastTick = now }
        guard let lastTick else { return }
        // Loop the rep.
        time = (time + (now - lastTick)).truncatingRemainder(dividingBy: timeline.duration)
        render()
    }

    private func beginScrub() {
        resumeAfterScrub = playing
        setPlaying(false)
    }

    private func scrubbed() {
        time = Double(slider.value)
        render(moveSlider: false)
    }

    private func endScrub() {
        if resumeAfterScrub { setPlaying(true) }
        resumeAfterScrub = false
    }

    private func render(moveSlider: Bool = true) {
        let sample = timeline.sample(at: time)
        figure.show(ghost: fit.pose(sample.phase), user: nil, deviations: [])
        if moveSlider { slider.value = Float(time) }
        if stepLabel.text != sample.label { stepLabel.text = sample.label }
        timeLabel.text = String(format: "%.1f / %.1f s", time, timeline.duration)
        slider.accessibilityValue = "\(sample.label), " + String(format: "%.1f s", time)
    }
}
