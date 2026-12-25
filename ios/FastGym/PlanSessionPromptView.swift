import UIKit

/// Shown under the body map when the workout is empty and no saved plan is
/// waiting. Tapping it asks Coach to plan this session from the user's goals,
/// weekly targets and recent workouts; the result appears in the plan card.
///
/// While the plan is generated the row grows to show estimated progress and
/// the training details Coach is using.
final class PlanSessionPromptView: PressableControl {
    /// Called when the card's content needs a different height.
    var onHeightChange: (() -> Void)?
    /// The idle row's text; Home says "Plan a workout" instead.
    var idleTitle = AppLanguage.text("Plan this session") { didSet { if !isBusy { showIdle() } } }
    var idleSubtitle = AppLanguage.text("Coach picks what you’re behind on this week") { didSet { if !isBusy { showIdle() } } }

    private static let rowHeight: CGFloat = 68
    private static let inset: CGFloat = 16
    private static let barTop: CGFloat = 62
    private static let linesTop: CGFloat = 80
    private static let barHeight: CGFloat = 4
    private static let countdownFont = UIFont.roundedDigits(13, .semibold)

    private let header = UIView()
    private let iconBackground = UIView()
    private let icon = UIImageView(image: UIImage(systemName: "sparkles"))
    private let loadingBody = PlanningBodyMapView()
    private let title = UILabel()
    private let subtitle = UILabel()
    private let remaining = UILabel()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    private let track = UIView()
    private let fill = UIView()
    private var lineViews: [TraceLine] = []
    private var pendingTraces: [NSAttributedString] = []
    private var traceWidth: CGFloat = 0
    private var countdownWidth: CGFloat = 0
    private var progress: CGFloat = 0
    private var link: CADisplayLink?
    private var startedAt: CFTimeInterval = 0
    private var expected: TimeInterval = 14
    private var traceTimer: Timer?
    private var finishing = false
    private(set) var isBusy = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        pressedScale = 0.98
        let glass = GlassBackgroundView(shape: .rounded(22), tint: Theme.exerciseAccent.withAlphaComponent(0.06), interactive: true)
        glass.frame = bounds
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glass.isUserInteractionEnabled = false
        addSubview(glass)
        clipsToBounds = false

        iconBackground.backgroundColor = Theme.exerciseAccent.withAlphaComponent(0.12)
        iconBackground.layer.cornerRadius = 15
        icon.tintColor = Theme.exerciseAccent
        icon.preferredSymbolConfiguration = .init(pointSize: 20, weight: .semibold)
        icon.contentMode = .center
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        title.textColor = .label
        subtitle.font = .systemFont(ofSize: 13, weight: .medium)
        subtitle.textColor = .secondaryLabel
        subtitle.adjustsFontSizeToFitWidth = true
        subtitle.minimumScaleFactor = 0.85
        remaining.font = Self.countdownFont
        remaining.textColor = .secondaryLabel
        remaining.textAlignment = .right
        chevron.tintColor = .secondaryLabel
        chevron.preferredSymbolConfiguration = .init(pointSize: 14, weight: .semibold)
        chevron.contentMode = .center
        track.backgroundColor = Theme.exerciseAccent.withAlphaComponent(0.14)
        track.layer.cornerRadius = 2
        track.clipsToBounds = true
        fill.backgroundColor = Theme.exerciseAccent
        fill.layer.cornerRadius = 2
        track.addSubview(fill)
        addSubview(header)
        addSubview(track)
        header.isUserInteractionEnabled = false
        track.isUserInteractionEnabled = false
        for view in [iconBackground, icon, loadingBody, title, subtitle, remaining, chevron] as [UIView] {
            header.addSubview(view)
        }
        isAccessibilityElement = true
        NotificationCenter.default.addObserver(self, selector: #selector(updateActivityIndicator),
                                               name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        showIdle()
    }

    required init?(coder: NSCoder) { nil }

    deinit { link?.invalidate(); traceTimer?.invalidate() }

    /// Height for the current state: one row, or the row plus bar and lines.
    var preferredHeight: CGFloat {
        guard isBusy else { return Self.rowHeight }
        return Self.linesTop + lineViews.reduce(0) { $0 + $1.height(for: traceWidth) } + (lineViews.isEmpty ? 0 : 12)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        header.frame = CGRect(x: 0, y: 0, width: width, height: Self.barTop)
        loadingBody.frame = CGRect(x: 12, y: 9, width: 44, height: 48)
        let iconX = isBusy ? loadingBody.frame.midX - 14 : Self.inset
        let iconFrame = CGRect(x: iconX, y: (Self.rowHeight - 28) / 2, width: 28, height: 28)
        iconBackground.frame = iconFrame.insetBy(dx: -1, dy: -1)
        icon.frame = iconFrame
        // Centered on the row by its symbol bounds, so it lines up with the icon and text block.
        let chevronSize = chevron.image?.size ?? CGSize(width: 9, height: 15)
        chevron.frame = CGRect(x: width - 22 - chevronSize.width, y: (Self.rowHeight - chevronSize.height) / 2,
                               width: chevronSize.width, height: chevronSize.height)
        let textX = isBusy ? loadingBody.frame.maxX + 10 : iconFrame.maxX + 12
        let textRight = isBusy ? width - Self.inset : chevron.frame.minX - 14
        let etaWidth = finishing ? 0 : countdownWidth
        remaining.frame = CGRect(x: textRight - etaWidth, y: 35, width: etaWidth, height: 18)
        title.frame = CGRect(x: textX, y: finishing ? 24 : 14, width: max(0, textRight - textX), height: 21)
        let subtitleRight = isBusy && !finishing ? remaining.frame.minX - 8 : textRight
        subtitle.frame = CGRect(x: textX, y: 35, width: max(0, subtitleRight - textX), height: 18)

        let previousHeight = preferredHeight
        traceWidth = max(0, width - 2 * Self.inset)
        track.frame = CGRect(x: Self.inset, y: Self.barTop, width: traceWidth, height: Self.barHeight)
        updateFill()
        var top = Self.linesTop
        for line in lineViews {
            let height = line.height(for: traceWidth)
            // Bounds and center stay valid while a new line is translating in.
            line.bounds.size = CGSize(width: traceWidth, height: height)
            line.center = CGPoint(x: Self.inset + traceWidth / 2, y: top + height / 2)
            top += height
        }
        if preferredHeight != previousHeight {
            // The card's owner may be laying out the containing stack right now.
            DispatchQueue.main.async { [weak self] in self?.onHeightChange?() }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateProgressLink()
        updateActivityIndicator()
    }

    // MARK: States

    private func showIdle() {
        isBusy = false
        isEnabled = true
        finishing = false
        link?.invalidate(); link = nil
        traceTimer?.invalidate(); traceTimer = nil
        lineViews.forEach { $0.removeFromSuperview() }
        lineViews = []
        pendingTraces = []
        progress = 0
        icon.layer.removeAllAnimations()
        icon.image = UIImage(systemName: "sparkles")
        icon.isHidden = false
        loadingBody.isHidden = true
        updateActivityIndicator()
        header.layer.removeAllAnimations()
        iconBackground.layer.removeAllAnimations()
        iconBackground.alpha = 0
        track.layer.removeAllAnimations()
        track.alpha = 1
        chevron.isHidden = false
        remaining.isHidden = true
        track.isHidden = true
        subtitle.adjustsFontSizeToFitWidth = true
        title.text = idleTitle
        subtitle.text = idleSubtitle
        accessibilityTraits = .button
        accessibilityValue = nil
        accessibilityLabel = [title.text, subtitle.text].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }

    /// Grows into the thinking view. `traces` are revealed one by one across
    /// `expected` seconds, the typical time a plan takes.
    func start(traces: [NSAttributedString], expected: TimeInterval) {
        isBusy = true
        isEnabled = false
        finishing = false
        self.expected = max(4, expected)
        pendingTraces = traces
        progress = 0
        startedAt = CACurrentMediaTime()
        let estimate = String(format: AppLanguage.text("~%d s"), Int(self.expected.rounded(.up)))
        let almost = AppLanguage.text("Almost…")
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.countdownFont]
        countdownWidth = ceil(max((estimate as NSString).size(withAttributes: attributes).width,
                                  (almost as NSString).size(withAttributes: attributes).width))
        remaining.text = estimate
        subtitle.adjustsFontSizeToFitWidth = false

        crossfadeHeader {
            self.chevron.isHidden = true
            self.remaining.isHidden = false
            self.icon.isHidden = true
            self.loadingBody.isHidden = false
            self.loadingBody.setNeedsLayout()
            self.title.text = AppLanguage.text("Planning your session…")
            self.subtitle.text = AppLanguage.text("Reading your week")
        }
        accessibilityTraits = .staticText
        accessibilityLabel = [title.text, subtitle.text].compactMap { $0 }.joined(separator: ", ")
        track.isHidden = false
        track.alpha = 0
        UIView.animate(withDuration: 0.2, delay: 0.05, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.track.alpha = 1
        }
        updateActivityIndicator()
        updateProgressLink()
        // First line right away, the rest spread over most of the expected time.
        setNeedsLayout()
        if pendingTraces.isEmpty {
            onHeightChange?()
            return
        }
        revealNextTrace(delay: 0.08)
        guard !pendingTraces.isEmpty else { return }
        let spacing = max(0.7, min(2.4, self.expected * 0.75 / Double(max(1, traces.count))))
        traceTimer = Timer.scheduledTimer(withTimeInterval: spacing, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.revealNextTrace()
                if self.pendingTraces.isEmpty { timer.invalidate() }
            }
        }
    }

    /// Completes the visible steps, then hands off to the generated plan.
    func finish(completion: @escaping () -> Void) {
        guard isBusy, !finishing else { completion(); return }
        finishing = true
        traceTimer?.invalidate()
        pendingTraces.removeAll()
        lineViews.forEach { $0.markDone() }
        link?.invalidate(); link = nil
        crossfadeHeader {
            self.remaining.isHidden = true
            self.title.text = AppLanguage.text("Plan ready")
            self.subtitle.text = nil
            self.loadingBody.isHidden = true
            self.icon.image = UIImage(systemName: "checkmark.circle.fill")
            self.icon.isHidden = false
            self.iconBackground.alpha = 1
        }
        updateActivityIndicator()
        accessibilityLabel = title.text
        accessibilityValue = nil
        progress = 1
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25,
                       delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.updateFill()
        } completion: { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: completion)
        }
    }

    /// Back to the plain button after a failure.
    func reset() {
        showIdle()
        onHeightChange?()
    }

    /// Restores the idle look once the view has been hidden after a finished plan.
    func resetQuietly() { showIdle() }

    // MARK: Progress

    private func updateProgressLink() {
        guard window != nil, isBusy, !finishing else {
            link?.invalidate()
            link = nil
            return
        }
        guard link == nil else { return }
        tick()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func updateActivityIndicator() {
        loadingBody.animatesWave = window != nil && isBusy && !finishing && !UIAccessibility.isReduceMotionEnabled
    }

    private func crossfadeHeader(_ changes: @escaping () -> Void) {
        guard window != nil else { changes(); return }
        // Transition only the header so the bar and traces can animate independently.
        UIView.transition(with: header, duration: 0.2, options: [.transitionCrossDissolve, .beginFromCurrentState]) {
            changes()
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
    }

    private func updateFill() {
        fill.frame = CGRect(x: 0, y: 0, width: track.bounds.width * progress, height: Self.barHeight)
    }

    /// Eases to 90% over the expected time, then creeps toward 97% so a slow
    /// plan never looks finished or stalled.
    @objc private func tick() {
        let t = CACurrentMediaTime() - startedAt
        let x = t / expected
        let value = x <= 1 ? 0.9 * (1 - pow(1 - x, 2)) : 0.9 + 0.07 * (1 - exp(-(x - 1) * 1.5))
        progress = CGFloat(value)
        updateFill()
        let left = Int((expected - t).rounded(.up))
        let countdown = left > 0 ? String(format: AppLanguage.text("~%d s"), left) : AppLanguage.text("Almost…")
        if remaining.text != countdown { remaining.text = countdown }
    }

    private func revealNextTrace(delay: TimeInterval = 0) {
        guard !pendingTraces.isEmpty else { return }
        let text = pendingTraces.removeFirst()
        lineViews.last?.markDone()
        let line = TraceLine(text: text)
        addSubview(line)
        lineViews.append(line)
        setNeedsLayout()
        layoutIfNeeded()
        onHeightChange?()
        line.reveal(delay: delay)
        accessibilityValue = line.plainText
        if window != nil { UIAccessibility.post(notification: .announcement, argument: line.plainText) }
    }
}

/// The front torso from the same vector artwork as saved workout thumbnails.
final class PlanningBodyMapView: UIView {
    private static let torso = CGRect(x: -5, y: 88, width: 230, height: 251)
    private static let waveKey = "planningWave"
    private static let cycle: CFTimeInterval = 2.2
    private var muscles: [(layer: CAShapeLayer, delay: CFTimeInterval)] = []
    private var artworkBounds: CGRect?

    var animatesWave = false {
        didSet { if animatesWave != oldValue { updateWave() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        backgroundColor = Theme.exerciseAccent.withAlphaComponent(0.10)
        layer.cornerRadius = 11
        layer.cornerCurve = .continuous
        clipsToBounds = true
        for name in [BodyMapPreference.didChange, WeeklyProgress.activityColorDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshArtwork), name: name, object: nil)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PlanningBodyMapView, _) in
            view.refreshArtwork()
        }
    }

    required init?(coder: NSCoder) { nil }

    @objc private func refreshArtwork() {
        artworkBounds = nil
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !isHidden, !bounds.isEmpty, artworkBounds != bounds else { return }
        artworkBounds = bounds
        let torso = Self.torso
        let scale = min(bounds.width / torso.width, bounds.height / torso.height)
        let transform = CGAffineTransform(translationX: bounds.midX - torso.midX * scale,
                                          y: bounds.midY - torso.midY * scale).scaledBy(x: scale, y: scale)
        let paths = BodyMapPreference.current == .female ? FemaleMuscleMapSVGRegistry.musclePaths : MuscleMapSVGRegistry.musclePaths
        let neutral = UIColor.secondaryLabel.withAlphaComponent(0.72).resolvedColor(with: traitCollection)
        let accents: [Int: UIColor] = [
            5: WeeklyProgress.bodyMapColor(level: 0.13),
            6: WeeklyProgress.bodyMapColor(level: 0.78),
            10: WeeklyProgress.bodyMapColor(level: 0.44)
        ]

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        muscles.forEach { $0.layer.removeFromSuperlayer() }
        muscles.removeAll(keepingCapacity: true)
        for region in paths.keys.sorted() {
            for path in paths[region] ?? [] {
                let rect = path.boundingRect
                guard torso.intersects(rect) else { continue }
                let fitted = path.cgPath.boundingBoxOfPath.applying(transform)
                var local = transform.concatenating(CGAffineTransform(translationX: -fitted.minX, y: -fitted.minY))
                let shape = CAShapeLayer()
                shape.path = path.cgPath.copy(using: &local)
                shape.bounds = CGRect(origin: .zero, size: fitted.size)
                shape.position = CGPoint(x: fitted.midX, y: fitted.midY)
                shape.fillColor = (accents[region] ?? neutral).cgColor
                layer.addSublayer(shape)
                let delay = Double((rect.midY - torso.minY) / torso.height) * 0.62
                muscles.append((shape, delay))
            }
        }
        CATransaction.commit()
        updateWave()
    }

    private func updateWave() {
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        let warm = WeeklyProgress.bodyMapColor(level: 0.09).cgColor
        let green = WeeklyProgress.bodyMapColor(level: 0.66).cgColor
        for (shape, delay) in muscles {
            shape.removeAnimation(forKey: Self.waveKey)
            guard animatesWave, let base = shape.fillColor else { continue }

            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = [1, 0.92, 1.09, 1, 1]
            let color = CAKeyframeAnimation(keyPath: "fillColor")
            color.values = [base, warm, green, base, base]
            for animation in [scale, color] {
                animation.keyTimes = [0, 0.07, 0.17, 0.36, 1]
                animation.duration = Self.cycle
                animation.calculationMode = .linear
            }
            let wave = CAAnimationGroup()
            wave.animations = [scale, color]
            wave.duration = Self.cycle
            wave.beginTime = now + delay
            wave.repeatCount = .infinity
            shape.add(wave, forKey: Self.waveKey)
        }
    }
}

/// A training detail with a dot for the current step and a check once done.
private final class TraceLine: UIView {
    private static let textInset: CGFloat = 40
    private static let minimumHeight: CGFloat = 24

    private let mark = UIImageView()
    private let label = UILabel()
    private var done = false
    var plainText: String { label.attributedText?.string ?? "" }

    init(text: NSAttributedString) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        label.attributedText = text
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        mark.image = UIImage(systemName: "circle.fill")
        mark.preferredSymbolConfiguration = .init(pointSize: 6, weight: .bold)
        mark.tintColor = Theme.exerciseAccent
        mark.contentMode = .center
        addSubview(mark)
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    func height(for width: CGFloat) -> CGFloat {
        let textWidth = width - Self.textInset
        guard textWidth > 0 else { return Self.minimumHeight }
        let size = label.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude))
        return max(Self.minimumHeight, ceil(size.height) + 6)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        mark.frame = CGRect(x: 6, y: 0, width: 16, height: Self.minimumHeight)
        label.frame = CGRect(x: Self.textInset, y: 0, width: max(0, bounds.width - Self.textInset), height: bounds.height)
    }

    func reveal(delay: TimeInterval) {
        guard window != nil else { return }
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        alpha = 0
        transform = reduceMotion ? .identity : CGAffineTransform(translationX: 0, y: 5)
        let timing = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.23, y: 1),
                                             controlPoint2: CGPoint(x: 0.32, y: 1))
        let animator = UIViewPropertyAnimator(duration: 0.22, timingParameters: timing)
        animator.addAnimations {
            self.alpha = 1
            self.transform = .identity
        }
        animator.startAnimation(afterDelay: reduceMotion ? 0 : delay)
    }

    func markDone() {
        guard !done else { return }
        done = true
        UIView.transition(with: mark, duration: 0.2, options: .transitionCrossDissolve) {
            self.mark.preferredSymbolConfiguration = .init(pointSize: 11, weight: .bold)
            self.mark.image = UIImage(systemName: "checkmark")
            self.mark.tintColor = .secondaryLabel
        }
    }
}
