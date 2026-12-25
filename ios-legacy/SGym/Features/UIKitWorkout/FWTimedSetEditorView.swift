// Reused from ios/FastGym/TimedSetEditorView.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// UIKit port of SGym's `TimedActivitySetRow`, used for holds, cardio and
/// activities: a Time card (duration wheel plus a stopwatch), an intensity
/// card (Quality, Effort or Distance) and Duplicate / Add / Delete buttons.
final class FWTimedSetEditorView: UIView, UIPickerViewDataSource, UIPickerViewDelegate {
    enum Mode {
        case hold
        case activity
        case cardio

        init(kind: String) {
            switch kind {
            case "holds": self = .hold
            case "cardio": self = .cardio
            default: self = .activity
            }
        }

        var loadTitle: String {
            switch self {
            case .hold: "Quality"
            case .activity: "Effort"
            case .cardio: "Distance"
            }
        }
    }

    /// Saves (seconds, load). Load is a percent, or miles for cardio.
    var onCommit: ((_ seconds: Int, _ load: Double) -> Void)?
    var onDuplicate: (() -> Void)?
    var onAdd: (() -> Void)?
    var onRemove: (() -> Void)?
    /// Asks the page to animate a height change.
    var onLayoutChange: (() -> Void)?

    /// The set's id; a saved draft takes over its new set's id.
    var setId: String
    let mode: Mode
    private(set) var seconds: Int
    private(set) var load: Double
    private var hasLoad: Bool
    private var number: Int

    private let timeCard = FWCard()
    private let loadCard = FWCard()
    private let timePill = FWPaddedLabel(insets: UIEdgeInsets(top: 7, left: 12, bottom: 7, right: 12))
    private let loadPill = FWPaddedLabel(insets: UIEdgeInsets(top: 7, left: 12, bottom: 7, right: 12))
    private let timeEditor = UIStackView()
    private let picker = UIPickerView()
    private let playButton = UIButton(type: .custom)
    private let slider = UISlider()
    private let deleteButton: FWGlassCircleButton
    private var timerStart: Date?
    private var ticker: Timer?

    init(setId: String, mode: Mode, number: Int, seconds: Int, load: Double, hasLoad: Bool) {
        self.setId = setId
        self.mode = mode
        self.number = number
        self.seconds = seconds
        self.load = load
        self.hasLoad = hasLoad
        deleteButton = FWGlassCircleButton(symbol: "delete.left.fill", label: "Delete", pointSize: 16)
        super.init(frame: .zero)

        timeCard.configure(title: "Time", pill: timePill)
        timeCard.header.addAction(UIAction { [weak self] _ in self?.timeTapped() }, for: .touchUpInside)
        loadCard.configure(title: mode.loadTitle, pill: loadPill)
        loadCard.header.addAction(UIAction { [weak self] _ in self?.toggle(self?.loadCard) }, for: .touchUpInside)
        for pill in [timePill, loadPill] {
            pill.backgroundColor = FWTheme.controlSurface
            pill.layer.cornerCurve = .continuous
            pill.clipsToBounds = true
        }

        picker.dataSource = self
        picker.delegate = self
        var play = UIButton.Configuration.filled()
        play.image = UIImage(systemName: "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold))
        play.baseBackgroundColor = FWTheme.sgymAccent
        play.baseForegroundColor = .white
        play.cornerStyle = .capsule
        play.contentInsets = .zero
        playButton.configuration = play
        playButton.accessibilityLabel = "Start timer"
        playButton.addAction(UIAction { [weak self] _ in self?.startTimer() }, for: .touchUpInside)
        timeEditor.addArrangedSubview(playButton)
        timeEditor.addArrangedSubview(picker)
        timeEditor.axis = .horizontal
        timeEditor.alignment = .center
        timeEditor.spacing = 4
        timeCard.setEditor(timeEditor)

        switch mode {
        case .cardio:
            slider.minimumValue = 0
            slider.maximumValue = 26.2
        case .hold, .activity:
            slider.minimumValue = 0
            slider.maximumValue = 100
        }
        slider.minimumTrackTintColor = .label
        slider.addAction(UIAction { [weak self] _ in self?.sliderMoved() }, for: .valueChanged)
        slider.addAction(UIAction { [weak self] _ in self?.sliderCommitted() }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        slider.isAccessibilityElement = false
        loadCard.setEditor(slider)

        let duplicate = FWGlassCircleButton(symbol: "square.on.square.fill", label: "Duplicate", pointSize: 16)
        duplicate.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            self?.stopTimer()
            self?.onDuplicate?()
        }, for: .touchUpInside)
        let add = FWGlassCircleButton(symbol: "plus", label: "Add", pointSize: 16)
        add.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            self?.stopTimer()
            self?.onAdd?()
        }, for: .touchUpInside)
        deleteButton.addAction(UIAction { [weak self] _ in
            self?.stopTimer(commit: false)
            self?.onRemove?()
        }, for: .touchUpInside)
        let actions = UIStackView(arrangedSubviews: [UIView(), duplicate, add, deleteButton])
        actions.axis = .horizontal
        actions.spacing = 10
        actions.isLayoutMarginsRelativeArrangement = true
        actions.layoutMargins = UIEdgeInsets(top: 4, left: 0, bottom: 0, right: 2)

        let stack = UIStackView(arrangedSubviews: [timeCard, loadCard, actions])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            playButton.widthAnchor.constraint(equalToConstant: 28),
            playButton.heightAnchor.constraint(equalToConstant: 28),
            picker.heightAnchor.constraint(equalToConstant: 128),
        ])
        accessibilityIdentifier = "timed-set-\(number)"
        refresh()
    }

    required init?(coder: NSCoder) {
        nil
    }

    var canRemove = true {
        didSet {
            deleteButton.isEnabled = canRemove
            deleteButton.alpha = canRemove ? 1 : 0.35
        }
    }

    /// Fresh values from the store; ignored while the stopwatch runs.
    func update(seconds: Int, load: Double, hasLoad: Bool, number: Int) {
        self.number = number
        accessibilityIdentifier = "timed-set-\(number)"
        guard timerStart == nil else { return }
        self.seconds = seconds
        self.load = load
        self.hasLoad = hasLoad
        refresh()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopTimer() }
    }

    // MARK: - Time

    private func timeTapped() {
        if timerStart != nil {
            stopTimer()
            return
        }
        if !timeCard.isExpanded { selectPicker(animated: false) }
        toggle(timeCard)
    }

    private func toggle(_ card: FWCard?) {
        guard let card else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        let expand = !card.isExpanded
        if card === loadCard, expand {
            slider.value = Float(load)
        }
        let cards: [FWCard] = [timeCard, loadCard]
        let others = cards.filter { $0 !== card && $0.isExpanded }
        animate {
            others.forEach { $0.setExpanded(false) }
            card.setExpanded(expand)
        }
    }

    private func animate(_ changes: @escaping () -> Void) {
        if UIAccessibility.isReduceMotionEnabled {
            changes()
            onLayoutChange?()
        } else {
            UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                changes()
                self.onLayoutChange?()
            }
        }
    }

    private func selectPicker(animated: Bool) {
        picker.selectRow(seconds / 3600, inComponent: 0, animated: animated)
        picker.selectRow((seconds % 3600) / 60, inComponent: 1, animated: animated)
        picker.selectRow(seconds % 60, inComponent: 2, animated: animated)
    }

    func numberOfComponents(in pickerView: UIPickerView) -> Int { 3 }

    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        component == 0 ? 24 : 60
    }

    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        "\(row) \(["h", "m", "s"][component])"
    }

    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        let total = pickerView.selectedRow(inComponent: 0) * 3600
            + pickerView.selectedRow(inComponent: 1) * 60
            + pickerView.selectedRow(inComponent: 2)
        guard total != seconds else { return }
        seconds = total
        refresh()
        commit()
    }

    private func startTimer() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        timerStart = Date()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        animate { self.timeCard.setExpanded(false) }
        refresh()
    }

    private func stopTimer(commit shouldCommit: Bool = true) {
        guard let timerStart else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        ticker?.invalidate()
        ticker = nil
        seconds += max(0, Int(Date().timeIntervalSince(timerStart)))
        self.timerStart = nil
        refresh()
        if shouldCommit { commit() }
    }

    // MARK: - Load

    private func sliderMoved() {
        let step: Float = mode == .cardio ? 0.1 : 1
        let snapped = (slider.value / step).rounded() * step
        let changed = Double(snapped) != load
        load = Double(snapped)
        hasLoad = true
        refresh()
        if changed, mode != .cardio, Int(snapped) % 5 == 0 {
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private func sliderCommitted() {
        commit()
    }

    private func commit() {
        onCommit?(seconds, load)
    }

    // MARK: - Display

    private func refresh() {
        let live = timerStart.map { max(0, Int(Date().timeIntervalSince($0))) }
        timePill.attributedText = Self.duration((live ?? 0) + seconds, live: live != nil)
        timeCard.header.accessibilityValue = Self.spokenDuration(seconds)
        timeCard.header.accessibilityHint = timerStart == nil ? "Edit the time" : "Stop the timer"
        switch mode {
        case .cardio:
            loadPill.attributedText = Self.unitText(FWFormat.load(load), unit: " mi", dim: !hasLoad || load == 0)
            loadCard.header.accessibilityValue = "\(FWFormat.load(load)) miles"
        case .hold, .activity:
            loadPill.attributedText = Self.unitText("\(Int(load.rounded()))", unit: "%", dim: !hasLoad)
            loadCard.header.accessibilityValue = hasLoad ? "\(Int(load.rounded())) percent" : "unset"
        }
        for pill in [timePill, loadPill] {
            pill.layer.cornerRadius = pill.intrinsicContentSize.height / 2
        }
    }

    private static func duration(_ total: Int, live: Bool) -> NSAttributedString {
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        var parts: [(Int, String)] = []
        if hours > 0 { parts.append((hours, "h")) }
        if hours > 0 || minutes > 0 { parts.append((minutes, "m")) }
        parts.append((seconds, "s"))
        let text = NSMutableAttributedString()
        let color = live ? FWTheme.sgymAccent : UIColor.label
        for (index, part) in parts.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: " ", attributes: [.font: UIFont.systemFont(ofSize: 6)])) }
            text.append(NSAttributedString(string: "\(part.0)", attributes: [.font: UIFont.fwRoundedDigits(17, .semibold), .foregroundColor: color]))
            text.append(NSAttributedString(string: part.1, attributes: [.font: FWHistoryChartView.fwRounded(13, .semibold), .foregroundColor: UIColor.secondaryLabel]))
        }
        return text
    }

    private static func unitText(_ value: String, unit: String, dim: Bool) -> NSAttributedString {
        let text = NSMutableAttributedString(string: value, attributes: [
            .font: UIFont.fwRoundedDigits(17, .semibold),
            .foregroundColor: dim ? UIColor.secondaryLabel : UIColor.label,
        ])
        text.append(NSAttributedString(string: unit, attributes: [
            .font: FWHistoryChartView.fwRounded(13, .semibold), .foregroundColor: UIColor.secondaryLabel,
        ]))
        return text
    }

    private static func spokenDuration(_ total: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute, .second]
        return formatter.string(from: TimeInterval(total)) ?? "\(total) seconds"
    }
}

/// One rounded card: a tappable "Title … value pill" header with an editor
/// that slides open beneath it.
private final class FWCard: UIView {
    let header = UIControl()
    private let titleLabel = UILabel()
    private let stack = UIStackView()
    private var editor: UIView?
    private(set) var isExpanded = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = FWTheme.surface
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
        clipsToBounds = true
        stack.axis = .vertical
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 14, left: 18, bottom: 14, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        header.addAction(UIAction { [weak self] _ in self?.press(false) }, for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        header.addAction(UIAction { [weak self] _ in self?.press(true) }, for: [.touchDown, .touchDragEnter])
    }

    required init?(coder: NSCoder) {
        nil
    }

    func configure(title: String, pill: UILabel) {
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 17, weight: .medium)
        let row = UIStackView(arrangedSubviews: [titleLabel, UIView(), pill])
        row.alignment = .center
        row.spacing = 12
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: header.topAnchor),
            row.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            header.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
        ])
        header.isAccessibilityElement = true
        header.accessibilityTraits = .button
        header.accessibilityLabel = title
        stack.addArrangedSubview(header)
    }

    func setEditor(_ view: UIView) {
        editor = view
        view.isHidden = true
        view.alpha = 0
        stack.addArrangedSubview(view)
        stack.setCustomSpacing(8, after: header)
    }

    func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        editor?.isHidden = !expanded
        editor?.alpha = expanded ? 1 : 0
    }

    private func press(_ pressed: Bool) {
        UIView.animate(withDuration: pressed ? 0.08 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.transform = pressed && !UIAccessibility.isReduceMotionEnabled ? CGAffineTransform(scaleX: 0.985, y: 0.985) : .identity
        }
    }
}
