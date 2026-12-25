import UIKit

/// The open timed set's stopwatch, laid out like the Clock app's: a large
/// readout to the hundredth and two round buttons, Reset on the left and
/// Start/Stop on the right, big enough to hand the phone to a friend who
/// times a farmer's carry. "Adjust" under the readout opens the time wheel
/// for fixing the time by hand or entering one from scratch.
final class TimedSetStopwatchView: UIView {
    var onStart: (() -> Void)?
    var onStop: (() -> Void)?
    var onReset: (() -> Void)?
    var onAdjust: (() -> Void)?
    /// The set's time right now, to the fraction of a second.
    var total: () -> TimeInterval = { 0 }

    private(set) var isRunning = false
    private let readout = UILabel()
    private let adjustButton = UIButton(type: .system)
    private let resetButton = RoundStopwatchButton()
    private let startButton = RoundStopwatchButton()
    private var displayLink: CADisplayLink?

    static let buttonSize: CGFloat = 78

    override init(frame: CGRect) {
        super.init(frame: frame)
        readout.font = Self.readoutFont(size: 56)
        readout.adjustsFontSizeToFitWidth = true
        readout.minimumScaleFactor = 0.5
        readout.textAlignment = .center
        readout.textColor = .label
        readout.accessibilityTraits = .updatesFrequently
        readout.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var adjust = UIButton.Configuration.plain()
        adjust.image = UIImage(systemName: "slider.horizontal.3", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        adjust.imagePadding = 5
        adjust.baseForegroundColor = .secondaryLabel
        adjust.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline)
            return attributes
        }
        adjustButton.configuration = adjust
        adjustButton.addAction(UIAction { [weak self] _ in
            UISelectionFeedbackGenerator().selectionChanged()
            self?.onAdjust?()
        }, for: .touchUpInside)

        resetButton.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self?.onReset?()
        }, for: .touchUpInside)
        startButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            // The set editor plays the start and stop haptics.
            self.isRunning ? self.onStop?() : self.onStart?()
        }, for: .touchUpInside)

        let buttons = UIStackView(arrangedSubviews: [resetButton, UIView(), startButton])
        buttons.alignment = .center
        let column = UIStackView(arrangedSubviews: [readout, adjustButton, buttons])
        column.axis = .vertical
        column.alignment = .fill
        column.spacing = 2
        column.setCustomSpacing(10, after: adjustButton)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            readout.heightAnchor.constraint(greaterThanOrEqualToConstant: 64),
            resetButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            resetButton.heightAnchor.constraint(equalToConstant: Self.buttonSize),
            startButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            startButton.heightAnchor.constraint(equalToConstant: Self.buttonSize),
        ])
        update(running: false, adjusting: false)
    }

    required init?(coder: NSCoder) { nil }

    deinit { displayLink?.invalidate() }

    /// Thin, tabular digits like the Clock app's stopwatch.
    private static func readoutFont(size: CGFloat) -> UIFont {
        let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .light)
        return UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: base, maximumPointSize: size * 1.3)
    }

    /// Shows the stopwatch as running or stopped, and whether the wheel is open.
    func update(running: Bool, adjusting: Bool) {
        isRunning = running
        startButton.style(title: AppLanguage.text(running ? "Stop" : "Start"),
                          tint: running ? .systemRed : .systemGreen)
        startButton.accessibilityLabel = running ? AppLanguage.text("Stop the timer") : AppLanguage.text("Start timer")
        resetButton.style(title: AppLanguage.text("Reset"), tint: .systemGray)
        resetButton.accessibilityLabel = AppLanguage.text("Reset")
        adjustButton.configuration?.title = AppLanguage.text(adjusting ? "Done" : "Adjust")
        adjustButton.isHidden = running
        setTicking(running && window != nil)
        refresh()
    }

    /// Redraws the readout; called every frame while running.
    func refresh() {
        let total = total()
        readout.text = TimedSetStopwatch.readout(total)
        readout.textColor = isRunning ? .label : (total > 0 ? .label : .tertiaryLabel)
        readout.accessibilityLabel = AppLanguage.text("Time")
        readout.accessibilityValue = SetValueScrub.display(total.rounded(.down), kind: .seconds).value
        resetButton.isEnabled = !isRunning && total > 0
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setTicking(isRunning && window != nil)
    }

    private func setTicking(_ ticking: Bool) {
        if ticking, displayLink == nil {
            let link = CADisplayLink(target: StopwatchTick(self), selector: #selector(StopwatchTick.tick))
            // A readout to the hundredth needs no more than 30 frames a second.
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else if !ticking {
            displayLink?.invalidate()
            displayLink = nil
        }
        // A friend holding the phone shouldn't see it dim and lock mid-carry.
        StopwatchIdleTimer.shared.set(self, running: ticking)
    }
}

/// Holds the stopwatch weakly so a display link doesn't keep it alive.
private final class StopwatchTick: NSObject {
    weak var view: TimedSetStopwatchView?
    init(_ view: TimedSetStopwatchView) { self.view = view }
    @objc func tick() { view?.refresh() }
}

/// Keeps the screen awake while any stopwatch runs.
@MainActor
private final class StopwatchIdleTimer {
    static let shared = StopwatchIdleTimer()
    private var running = Set<ObjectIdentifier>()

    func set(_ view: TimedSetStopwatchView, running isRunning: Bool) {
        let id = ObjectIdentifier(view)
        let wasEmpty = running.isEmpty
        if isRunning { running.insert(id) } else { running.remove(id) }
        guard wasEmpty != running.isEmpty else { return }
        UIApplication.shared.isIdleTimerDisabled = !running.isEmpty
    }
}

/// The Clock app's round stopwatch button: a tinted disc with a thin ring
/// inset from its edge and the title in the tint.
private final class RoundStopwatchButton: UIControl {
    private let disc = UIView()
    private let ring = CAShapeLayer()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        disc.isUserInteractionEnabled = false
        disc.translatesAutoresizingMaskIntoConstraints = false
        addSubview(disc)
        ring.fillColor = UIColor.clear.cgColor
        ring.lineWidth = 2
        disc.layer.addSublayer(ring)
        label.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17, weight: .medium), maximumPointSize: 22)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        disc.addSubview(label)
        NSLayoutConstraint.activate([
            disc.topAnchor.constraint(equalTo: topAnchor),
            disc.bottomAnchor.constraint(equalTo: bottomAnchor),
            disc.leadingAnchor.constraint(equalTo: leadingAnchor),
            disc.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.centerXAnchor.constraint(equalTo: disc.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: disc.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: disc.leadingAnchor, constant: 8),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (button: RoundStopwatchButton, _) in
            button.applyColors()
        }
    }

    required init?(coder: NSCoder) { nil }

    private var tint: UIColor = .systemGray

    func style(title: String, tint: UIColor) {
        self.tint = tint
        label.text = title
        applyColors()
    }

    private func applyColors() {
        let enabled = isEnabled
        disc.backgroundColor = tint.withAlphaComponent(enabled ? 0.22 : 0.1)
        label.textColor = enabled ? tint : tint.withAlphaComponent(0.4)
        ring.strokeColor = tint.withAlphaComponent(enabled ? 0.35 : 0.15).cgColor
        disc.alpha = isHighlighted ? 0.6 : 1
        accessibilityTraits = enabled ? .button : [.button, .notEnabled]
    }

    override var isEnabled: Bool { didSet { applyColors() } }
    override var isHighlighted: Bool { didSet { applyColors() } }

    override func layoutSubviews() {
        super.layoutSubviews()
        disc.layer.cornerRadius = bounds.width / 2
        ring.frame = disc.bounds
        ring.path = UIBezierPath(ovalIn: disc.bounds.insetBy(dx: 3, dy: 3)).cgPath
    }
}
