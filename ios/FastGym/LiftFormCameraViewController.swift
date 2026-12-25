import AVFoundation
import UIKit

/// Live Form check: the camera with the tracked skeleton on top, a rep counter,
/// the lift's main joint angle, and each rep's result as soon as it locks out.
/// Finish hands the analyzer back for the full report.
final class LiftFormCameraViewController: UIViewController {
    private let lift: LiftKind
    private var analyzer: LiftFormAnalyzer
    private let onFinish: (LiftFormAnalyzer, TemporaryVideo?, TimeInterval?) -> Void
    private let camera: LiftFormCamera
    private let preview = CameraPreviewView()
    private let overlay = PoseOverlayView()
    private let statusLabel = PaddedLabel(insets: UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14))
    private let repLabel = UILabel()
    private let repCaption = UILabel()
    private let angleLabel = UILabel()
    private let lastRepStack = UIStackView()
    private let exerciseName: String
    private let repHaptic = UIImpactFeedbackGenerator(style: .medium)
    private var lastSeen = Date.distantPast
    private var shownRepCount = 0
    private let idealButton = UIButton(type: .system)
    private var phaseTracker = IdealPhaseTracker()
    private var finishing = false
    private var switchingCamera = false

    init(lift: LiftKind, exerciseName: String? = nil, onFinish: @escaping (LiftFormAnalyzer, TemporaryVideo?, TimeInterval?) -> Void) {
        self.lift = lift
        camera = LiftFormCamera(lift: lift)
        self.exerciseName = exerciseName ?? lift.title
        analyzer = LiftFormAnalyzer(lift: lift)
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .black
        preview.previewLayer.session = camera.session
        preview.previewLayer.videoGravity = .resizeAspectFill
        overlay.fillsBounds = true
        for layer in [preview, overlay] as [UIView] {
            layer.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(layer)
            NSLayoutConstraint.activate([
                layer.topAnchor.constraint(equalTo: view.topAnchor),
                layer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                layer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                layer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
        }
        configureTopBar()
        configureBottomPanel()
        camera.onFrame = { [weak self] frame, aspect in self?.handle(frame, aspect: aspect) }
        camera.configure(position: .back) { [weak self] ok in
            guard let self else { return }
            if let connection = self.preview.previewLayer.connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
            if ok {
                self.camera.start()
            } else {
                self.setStatus(AppLanguage.text("The camera couldn't start."))
            }
        }
        setStatus(AppLanguage.text("Step back until your whole body is in view."))
        repHaptic.prepare()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        camera.stop()
    }

    // MARK: - Layout

    private func configureTopBar() {
        let close = roundButton(symbol: "xmark", label: AppLanguage.text("Close"))
        close.addAction(UIAction { [weak self] _ in
            guard let self, !self.finishing else { return }
            self.dismiss(animated: true)
        }, for: .touchUpInside)
        let flip = roundButton(symbol: "arrow.triangle.2.circlepath.camera", label: AppLanguage.text("Switch camera"))
        flip.addAction(UIAction { [weak self] _ in self?.flipCamera() }, for: .touchUpInside)
        let title = UILabel()
        title.text = exerciseName
        title.font = .preferredFont(forTextStyle: .headline)
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.75
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.textColor = .white
        title.textAlignment = .center
        idealButton.addAction(UIAction { [weak self] _ in self?.toggleIdealForm() }, for: .touchUpInside)
        idealButton.accessibilityLabel = AppLanguage.text("Ideal form")
        updateIdealButton()
        let trailing = UIStackView(arrangedSubviews: [idealButton, flip])
        trailing.spacing = 8
        let bar = UIStackView(arrangedSubviews: [close, title, trailing])
        bar.alignment = .center
        bar.distribution = .equalCentering
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        statusLabel.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
        statusLabel.textColor = .white
        statusLabel.numberOfLines = 1
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.75
        statusLabel.textAlignment = .center
        statusLabel.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        statusLabel.layer.cornerRadius = 14
        statusLabel.layer.cornerCurve = .continuous
        statusLabel.layer.masksToBounds = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            bar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            bar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            statusLabel.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 12),
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
        ])
    }

    private func configureBottomPanel() {
        let panel = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        panel.layer.cornerRadius = 28
        panel.layer.cornerCurve = .continuous
        panel.clipsToBounds = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)

        repLabel.text = "0"
        repLabel.font = .rounded(64, .bold)
        repLabel.textColor = .white
        repCaption.text = AppLanguage.countUnit(0, english: ("rep", "reps"), ukrainian: ("повторення", "повторення", "повторень"))
        repCaption.font = .preferredFont(forTextStyle: .subheadline).withWeight(.medium)
        repCaption.textColor = UIColor.white.withAlphaComponent(0.7)
        let reps = UIStackView(arrangedSubviews: [repLabel, repCaption])
        reps.axis = .vertical
        reps.spacing = -6
        reps.isAccessibilityElement = true
        reps.accessibilityLabel = AppLanguage.text("Reps counted")
        angleLabel.font = .monospacedDigitSystemFont(ofSize: 22, weight: .semibold)
        angleLabel.textColor = .white
        angleLabel.textAlignment = .right
        angleLabel.numberOfLines = 2
        let header = UIStackView(arrangedSubviews: [reps, UIView(), angleLabel])
        header.alignment = .center

        lastRepStack.axis = .vertical
        lastRepStack.spacing = 8
        lastRepStack.isHidden = true

        var reset = UIButton.Configuration.gray()
        reset.title = AppLanguage.text("Reset")
        reset.cornerStyle = .large
        reset.baseForegroundColor = .white
        reset.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
        let resetButton = UIButton(configuration: reset)
        resetButton.addAction(UIAction { [weak self] _ in self?.reset() }, for: .touchUpInside)
        var finish = Theme.filled(AppLanguage.text("Finish"))
        finish.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
        let finishButton = UIButton(configuration: finish)
        finishButton.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        let buttons = UIStackView(arrangedSubviews: [resetButton, finishButton])
        buttons.spacing = 10
        buttons.distribution = .fillProportionally
        resetButton.widthAnchor.constraint(equalTo: finishButton.widthAnchor, multiplier: 0.5).isActive = true

        let content = UIStackView(arrangedSubviews: [header, lastRepStack, buttons])
        content.axis = .vertical
        content.spacing = 14
        content.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView.addSubview(content)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            panel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            panel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            content.topAnchor.constraint(equalTo: panel.contentView.topAnchor, constant: 14),
            content.leadingAnchor.constraint(equalTo: panel.contentView.leadingAnchor, constant: 18),
            content.trailingAnchor.constraint(equalTo: panel.contentView.trailingAnchor, constant: -18),
            content.bottomAnchor.constraint(equalTo: panel.contentView.bottomAnchor, constant: -16),
        ])
    }

    private func roundButton(symbol: String, label: String) -> UIButton {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = .glass() } else { configuration = .gray() }
        configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        configuration.cornerStyle = .capsule
        configuration.baseForegroundColor = .white
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12)
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = label
        return button
    }

    /// Shows or hides the ideal-form ghost; the choice is remembered for videos too.
    private func toggleIdealForm() {
        IdealFormPreference.isEnabled.toggle()
        updateIdealButton()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func updateIdealButton() {
        let on = IdealFormPreference.isEnabled
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) { configuration = on ? .prominentGlass() : .glass() } else { configuration = on ? .filled() : .gray() }
        configuration.image = UIImage(systemName: "figure.strengthtraining.traditional", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        configuration.cornerStyle = .capsule
        configuration.baseForegroundColor = on ? .black : .white
        configuration.baseBackgroundColor = on ? .idealForm : nil
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12)
        idealButton.configuration = configuration
        idealButton.tintColor = on ? .idealForm : nil
        idealButton.accessibilityTraits = on ? [.button, .selected] : .button
    }

    /// The ghost for this frame, synced to how far through the rep the lifter is.
    /// Side views only: the ghost is drawn side on.
    private func idealOverlay(for frame: PoseFrame) -> IdealFormOverlay? {
        guard let height = analyzer.heights.last ?? nil, analyzer.view.showsSideChecks,
              let fit = IdealFormFit.fit(lift, bodyFrames: analyzer.frames.suffix(150), anchorFrames: analyzer.frames.suffix(20)) else { return nil }
        let phase = phaseTracker.update(height: fit.relativeHeight(height), reference: IdealMotion.heightRange(lift, body: fit.body))
        guard IdealFormPreference.isEnabled else { return nil }
        let ghost = fit.ghostFrame(phase, aspect: frame.aspect, time: frame.time)
        return IdealFormOverlay(frame: ghost, deviations: fit.deviations(user: frame, ghost: ghost))
    }

    // MARK: - Tracking

    private func handle(_ frame: PoseFrame?, aspect: Double) {
        guard !switchingCamera else { return }
        if finishing {
            if let frame { analyzer.add(frame) }
            return
        }
        if overlay.imageAspect != aspect { overlay.imageAspect = aspect }
        guard let frame else {
            overlay.show(nil)
            if Date().timeIntervalSince(lastSeen) > 1 {
                setStatus(AppLanguage.text("Step back until your whole body is in view."))
            }
            return
        }
        lastSeen = Date()
        let scored = analyzer.add(frame)
        let trail = analyzer.frames.suffix(45)
            .filter { frame.time - $0.time <= 1.5 }
            .compactMap(\.rawWrists)
        let angle = lift.mainAngle(in: frame)
        overlay.show(frame, trail: trail, focus: angle.map { (lift.mainJoint, $0) }, ghost: idealOverlay(for: frame))
        angleLabel.text = angle.map { "\(lift.mainAngleName)\n\(Int($0.rounded()))°" } ?? ""

        if lift.barHeight(in: frame) == nil {
            setStatus(lift == .bench
                ? AppLanguage.text("Keep your shoulders and hands in view.")
                : AppLanguage.text("Keep your hips and shoulders in view."))
        } else if analyzer.bodyScale == nil || analyzer.position == nil {
            setStatus(AppLanguage.text("Tracking. Start your set when ready."))
        } else {
            setStatus("\(AppLanguage.text("Tracking")) · \(analyzer.view.title)")
        }

        if analyzer.repCount != shownRepCount {
            shownRepCount = analyzer.repCount
            repLabel.text = "\(shownRepCount)"
            repCaption.text = AppLanguage.countUnit(shownRepCount, english: ("rep", "reps"), ukrainian: ("повторення", "повторення", "повторень"))
            repHaptic.impactOccurred()
            repHaptic.prepare()
            UIAccessibility.post(notification: .announcement, argument: "\(shownRepCount)")
        }
        if let scored { showLastRep(scored) }
    }

    private func showLastRep(_ rep: LiftRep) {
        lastRepStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // The rep's most important result: a caution if there is one, else the first check.
        let items = rep.feedback.sorted { $0.level > $1.level }.prefix(2)
        guard !items.isEmpty else {
            lastRepStack.isHidden = true
            return
        }
        for item in items {
            let icon = UIImageView(image: UIImage(systemName: item.level.symbol))
            icon.tintColor = item.level.color
            icon.setContentHuggingPriority(.required, for: .horizontal)
            let label = UILabel()
            label.text = "\(String(format: AppLanguage.text("Rep %d"), rep.number)): \(item.title)"
            label.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
            label.textColor = .white
            label.numberOfLines = 0
            let row = UIStackView(arrangedSubviews: [icon, label])
            row.spacing = 8
            row.alignment = .center
            lastRepStack.addArrangedSubview(row)
        }
        lastRepStack.isHidden = false
        if let worst = items.first {
            UIAccessibility.post(notification: .announcement, argument: worst.title)
        }
    }

    private func setStatus(_ text: String) {
        guard statusLabel.text != text else { return }
        statusLabel.text = text
    }

    private func flipCamera() {
        guard !finishing, !switchingCamera else { return }
        switchingCamera = true
        let next: AVCaptureDevice.Position = camera.position == .back ? .front : .back
        camera.configure(position: next) { [weak self] ok in
            guard let self else { return }
            if let connection = self.preview.previewLayer.connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
            if ok {
                self.resetCapture()
            } else {
                self.switchingCamera = false
            }
        }
    }

    private func reset() {
        guard !finishing, !switchingCamera else { return }
        switchingCamera = true
        resetCapture()
    }

    private func resetCapture() {
        camera.resetRecording { [weak self] in self?.clearCapture() }
    }

    private func clearCapture() {
        switchingCamera = false
        analyzer = LiftFormAnalyzer(lift: lift)
        phaseTracker.reset()
        shownRepCount = 0
        repLabel.text = "0"
        repCaption.text = AppLanguage.countUnit(0, english: ("rep", "reps"), ukrainian: ("повторення", "повторення", "повторень"))
        lastRepStack.isHidden = true
        overlay.show(nil)
    }

    private func finish() {
        guard !finishing, !switchingCamera else { return }
        finishing = true
        setStatus(AppLanguage.text("Preparing replay…"))
        Task {
            let video = await camera.finishRecording()
            let duration: TimeInterval?
            if let video {
                duration = try? await AVURLAsset(url: video.url).load(.duration).seconds
            } else {
                duration = nil
            }
            let analyzer = analyzer
            let onFinish = onFinish
            dismiss(animated: true) { onFinish(analyzer, video, duration) }
        }
    }
}

extension PoseFrame {
    /// The hands' midpoint in normalized image coordinates, for drawing the bar path.
    var rawWrists: CGPoint? {
        switch (joints[.leftWrist], joints[.rightWrist]) {
        case let (left?, right?): CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)
        case let (left?, nil): left
        case let (nil, right?): right
        default: nil
        }
    }
}
