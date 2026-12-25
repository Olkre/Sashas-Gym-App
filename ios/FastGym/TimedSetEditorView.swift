import UIKit

/// UIKit port of SGym's `TimedActivitySetRow`, used for holds, cardio and
/// activities. It is laid out like a lifting set (`SetRowView`): a 64 pt
/// summary row with a chevron, the time and intensity values in tinted
/// pills ("45 s @ 100 %"), and Copy and Remove, with a note under the row.
/// The values scrub like a lifting set's reps and weight: drag sideways, or
/// press and hold, with the same bubble, 5 s steps for a hold's time and
/// haptics. The open set leads with a Clock-style stopwatch; Adjust opens
/// the wheel for precise input. Holds use a quality
/// slider, while distance and effort use rulers. A suggested set (from last time or
/// the plan) shows its values in the suggestion blue with Accept and Dismiss
/// instead.
final class TimedSetEditorView: UIView, UIPickerViewDataSource, UIPickerViewDelegate {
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
            case .hold: AppLanguage.text("Quality")
            case .activity: AppLanguage.text("Effort")
            case .cardio: AppLanguage.text("Distance")
            }
        }

        var timeScrubKind: SetValueScrub.Kind { self == .hold ? .seconds : .minutes }
        var loadScrubKind: SetValueScrub.Kind { self == .cardio ? .miles : .percent }

        /// The kind `HistorySet` and `SetSummary` know this set by.
        var historyKind: String {
            switch self {
            case .hold: "holds"
            case .activity: "activity"
            case .cardio: "cardio"
            }
        }
    }

    /// Saves (seconds, load, added weight). Load is a percent, or miles for cardio.
    var onCommit: ((_ seconds: Int, _ load: Double, _ weightLb: Double) -> Void)?
    var onDuplicate: (() -> Void)?
    /// Adds another set. Shown in the open editor when set; a page with its
    /// own Add set button leaves it nil.
    var onAdd: (() -> Void)? {
        didSet {
            addSetButton.isHidden = onAdd == nil
            applyRole()
        }
    }
    var onRemove: (() -> Void)?
    /// Logs a suggested set as it stands.
    var onAccept: (() -> Void)?
    /// Saves this set's note (SGym's set comment), typed right in the open
    /// editor; an empty note removes it. Nil hides the note field.
    var onSaveNote: ((String) -> Void)? {
        didSet {
            noteView.onTap = onSaveNote == nil ? nil : { [weak self] in self?.beginEditingNote() }
            applyRole()
        }
    }
    /// Asks the page to animate a height change.
    var onLayoutChange: (() -> Void)?
    /// Called inside the opening or closing animation, once laid out, so the
    /// page can scroll the open editor into view.
    var onExpansionChanged: ((_ expanded: Bool) -> Void)?

    /// The set's id; a saved draft takes over its new set's id.
    var setId: String
    let mode: Mode
    var seconds: Int { stopwatch.seconds }
    private(set) var load: Double
    private(set) var weightLb: Double
    private var hasLoad: Bool
    private var number: Int
    private(set) var isExpanded = false
    private var stopwatch: TimedSetStopwatch

    /// A blank set that isn't saved yet: it has nothing to copy or annotate.
    var isDraft = false {
        didSet {
            guard isDraft != oldValue else { return }
            applyRole()
            refresh()
        }
    }

    var canRemove = true {
        didSet {
            removeButton.isEnabled = canRemove
            removeButton.alpha = canRemove ? 1 : 0.35
        }
    }

    /// Why the values are suggested ("Last time", "Planned"); nil once real.
    private(set) var suggestionNote: String?
    private var isSuggested: Bool { suggestionNote != nil }
    private var isTiming: Bool { stopwatch.isRunning }
    private var ticker: Timer?
    private var scrubbers: [SetValueScrubber] = []
    private var weightEditPending = false

    private let header = UIControl()
    private let headerBackground = UnevenRoundedView()
    private let beam = SuggestedBeamView()
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let summary = UIStackView()
    private let valueRow = PassthroughStackView()
    private var headerRow: UIStackView!
    private let timeInput = PressableControl()
    private let loadInput = PressableControl()
    private let weightInput = PressableControl()
    private let timeSurface = UIView()
    private let loadSurface = UIView()
    private let weightSurface = UIView()
    private let timePill = PaddedLabel(insets: UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8))
    private let loadPill = PaddedLabel(insets: UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8))
    private let weightPill = PaddedLabel(insets: UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8))
    private let timeUnitLabel = UILabel()
    private let atLabel = UILabel()
    private let loadUnitLabel = UILabel()
    private let weightSeparatorLabel = UILabel()
    private let weightUnitLabel = UILabel()
    private let copyButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)
    private var valueHeights: [NSLayoutConstraint] = []
    private var inputHeights: [NSLayoutConstraint] = []
    private var compactHeaderConstraints: [NSLayoutConstraint] = []
    private var stackedHeaderConstraints: [NSLayoutConstraint] = []

    private let editorClip = UIView()
    private let editorStack = UIStackView()
    private let timeCard = EditorCard(radii: (SetRowView.innerRadius, SetRowView.innerRadius))
    private let loadCard = EditorCard(radii: (SetRowView.innerRadius, SetRowView.innerRadius))
    private let weightRulers = RulerSetComposer()
    /// Hands the typing shortcut bar (+2.5 … Done) to the page so it floats over
    /// the content instead of sitting on the keyboard's black accessory strip.
    var onShortcutBarChanged: ((UIView, Bool) -> Void)? {
        get { weightRulers.onShortcutBarChanged }
        set { weightRulers.onShortcutBarChanged = newValue }
    }
    private let footerCard = EditorCard(radii: (SetRowView.innerRadius, SetRowView.outerRadius))
    private let timeTitle = UILabel()
    private let timeValue = UIButton(type: .system)
    private let quality = UISlider()
    private var qualityChanged = false
    private var editingNote = false
    private let swipeNote = UIButton(type: .system)
    private var swipeOffset: CGFloat = 0
    var onSwipeReveal: (() -> Void)?
    private let loadTitle = UILabel()
    private let loadValue = PaddedLabel(insets: UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10))
    private let loadValueUnit = UILabel()
    private let loadChips = UIStackView()
    private let loadChipsScroll = UIScrollView()
    private let timerButton = UIButton(type: .custom)
    /// The open set's stopwatch: the main way to time a set.
    private let stopwatchView = TimedSetStopwatchView()
    private let picker = UIPickerView()
    private lazy var loadTape = SetRulerTapeView(kind: mode.loadScrubKind, accessibilityName: mode.loadTitle)
    private let noteField = UITextField()
    /// The saved note; the field holds a draft while it's being typed.
    private var savedNote: String?
    private let addSetButton = UIButton(type: .system)
    private let noteView = SetNoteView()
    private var collapsedConstraint: NSLayoutConstraint!
    private var expandedConstraint: NSLayoutConstraint!

    private var valueColor: UIColor { isSuggested ? SetRowView.suggestedTint : .fitnessRulerAccent }

    init(setId: String, mode: Mode, number: Int, seconds: Int, load: Double, hasLoad: Bool, weightLb: Double = 0) {
        self.setId = setId
        self.mode = mode
        self.number = number
        self.stopwatch = TimedSetStopwatch(seconds: seconds)
        self.load = load
        self.hasLoad = hasLoad
        self.weightLb = weightLb
        super.init(frame: .zero)
        clipsToBounds = true
        buildHeader()
        buildEditor()
        layoutParts()
        installScrubbers()
        applyRole()
        updateTypography()
        NotificationCenter.default.addObserver(self, selector: #selector(weightUnitChanged), name: WeightUnit.didChange, object: nil)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: TimedSetEditorView, _) in
            row.updateTypography()
        }
        accessibilityIdentifier = "timed-set-\(number)"
        refresh()
    }

    required init?(coder: NSCoder) {
        nil
    }

    // MARK: - Building

    private func buildHeader() {
        headerBackground.fillColor = Theme.setCardBackground
        headerBackground.radii = (SetRowView.outerRadius, SetRowView.outerRadius)
        headerBackground.isUserInteractionEnabled = false
        headerBackground.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerBackground)
        beam.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(beam)

        icon.contentMode = .center
        titleLabel.textColor = .label
        titleLabel.isHidden = true

        for pill in [timePill, loadPill, weightPill] {
            pill.font = SetRowView.valueFont
            pill.textAlignment = .center
            pill.clipsToBounds = true
        }
        atLabel.text = "@"
        weightSeparatorLabel.text = "·"
        weightUnitLabel.text = WeightUnit.current.rawValue
        for label in [atLabel, timeUnitLabel, loadUnitLabel, weightSeparatorLabel, weightUnitLabel] {
            label.font = SetRowView.textFont
            label.textColor = .secondaryLabel
        }
        for (input, surface, pill, weightValue) in [
            (timeInput, timeSurface, timePill, false),
            (loadInput, loadSurface, loadPill, false),
            (weightInput, weightSurface, weightPill, true),
        ] {
            // The fill stays out of the text's redraw. Touches go to `input`,
            // so scrubbing and tapping still work.
            surface.isUserInteractionEnabled = false
            surface.layer.cornerRadius = 12
            surface.layer.cornerCurve = .continuous
            surface.translatesAutoresizingMaskIntoConstraints = false
            input.addSubview(surface)
            surface.addSubview(pill)
            pill.translatesAutoresizingMaskIntoConstraints = false
            let valueHeight = surface.heightAnchor.constraint(equalToConstant: 34)
            let inputHeight = input.heightAnchor.constraint(equalToConstant: 44)
            valueHeights.append(valueHeight)
            inputHeights.append(inputHeight)
            NSLayoutConstraint.activate([
                surface.leadingAnchor.constraint(equalTo: input.leadingAnchor),
                surface.trailingAnchor.constraint(equalTo: input.trailingAnchor),
                surface.centerYAnchor.constraint(equalTo: input.centerYAnchor),
                valueHeight,
                pill.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
                pill.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
                pill.topAnchor.constraint(equalTo: surface.topAnchor),
                pill.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
                inputHeight,
                input.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            ])
            if weightValue {
                input.accessibilityLabel = AppLanguage.text("Type weight")
                input.accessibilityTraits = .button
                input.addAction(UIAction { [weak self] _ in self?.beginTypingWeight() }, for: .touchUpInside)
                input.isHidden = mode != .hold
                weightUnitLabel.isHidden = mode != .hold
                weightSeparatorLabel.isHidden = mode != .hold
            } else {
                input.addAction(UIAction { [weak self] _ in self?.headerTapped() }, for: .touchUpInside)
            }
            input.isAccessibilityElement = false
        }
        summary.addArrangedSubview(timeInput)
        summary.addArrangedSubview(timeUnitLabel)
        summary.addArrangedSubview(atLabel)
        summary.addArrangedSubview(loadInput)
        summary.addArrangedSubview(loadUnitLabel)
        summary.addArrangedSubview(weightSeparatorLabel)
        summary.addArrangedSubview(weightInput)
        summary.addArrangedSubview(weightUnitLabel)
        summary.axis = .horizontal
        summary.alignment = .center
        summary.spacing = 4
        summary.setCustomSpacing(8, after: timeUnitLabel)
        summary.setCustomSpacing(8, after: atLabel)

        copyButton.addAction(UIAction { [weak self] _ in self?.copyTapped() }, for: .touchUpInside)
        removeButton.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            self?.stopTimer(commit: false)
            self?.onRemove?()
        }, for: .touchUpInside)
        for button in [copyButton, removeButton] {
            button.tintColor = .label
        }

        let row = PassthroughStackView(arrangedSubviews: [icon, titleLabel, summary, UIView(), copyButton, removeButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 0
        row.setCustomSpacing(8, after: icon)
        row.setCustomSpacing(8, after: titleLabel)
        row.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(row)
        headerRow = row
        valueRow.alignment = .center
        valueRow.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(valueRow)
        valueRow.isHidden = true
        // Taps outside the buttons fall through to the header control.
        for view in [icon, titleLabel] { view.isUserInteractionEnabled = false }

        header.addAction(UIAction { [weak self] _ in self?.headerTapped() }, for: .touchUpInside)
        header.addAction(UIAction { [weak self] _ in self?.press(true) }, for: [.touchDown, .touchDragEnter])
        header.addAction(UIAction { [weak self] _ in self?.press(false) }, for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
        header.isAccessibilityElement = true
        header.accessibilityTraits = .button
        header.addInteraction(UIContextMenuInteraction(delegate: self))
    }

    private func buildEditor() {
        timeTitle.text = AppLanguage.text("Time")
        loadTitle.text = mode.loadTitle
        for label in [timeTitle, loadTitle] {
            label.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17, weight: .medium))
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        }
        var duration = UIButton.Configuration.tinted()
        duration.cornerStyle = .medium
        duration.imagePlacement = .trailing
        duration.imagePadding = 6
        duration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont.roundedDigits(17, .semibold))
            return attributes
        }
        timeValue.configuration = duration
        timeValue.accessibilityLabel = AppLanguage.text("Time")
        timeValue.setContentCompressionResistancePriority(.required, for: .horizontal)
        timeValue.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.selectPicker(animated: false)
            self.setPickerVisible(self.picker.isHidden)
            self.layoutNow()
        }, for: .touchUpInside)

        var timer = UIButton.Configuration.filled()
        timer.cornerStyle = .capsule
        timer.baseForegroundColor = .white
        timer.imagePadding = 6
        timer.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        timer.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline).timedSetWeight(.semibold)
            return attributes
        }
        timerButton.configuration = timer
        timerButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.isTiming ? self.stopTimer() : self.startTimer()
        }, for: .touchUpInside)
        timerButton.setContentHuggingPriority(.required, for: .horizontal)
        timerButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        picker.dataSource = self
        picker.delegate = self
        picker.accessibilityLabel = AppLanguage.text("Time")

        setPickerVisible(false)
        if mode == .hold {
            buildQualityCard()
        } else {
            buildLoadCard()
        }

        // The stopwatch leads the card, like the Clock app's: start and stop
        // are one big tap each, and Adjust opens the wheel to fix the time
        // by hand or enter one from scratch.
        stopwatchView.total = { [weak self] in self?.stopwatch.preciseTotal() ?? 0 }
        stopwatchView.onStart = { [weak self] in self?.startTimer() }
        stopwatchView.onStop = { [weak self] in self?.stopTimer() }
        stopwatchView.onReset = { [weak self] in self?.resetTime() }
        stopwatchView.onAdjust = { [weak self] in
            guard let self else { return }
            self.selectPicker(animated: false)
            self.setPickerVisible(self.picker.isHidden)
            self.layoutNow()
        }
        timeCard.content.layoutMargins = UIEdgeInsets(top: 8, left: 18, bottom: 14, right: 18)
        timeCard.content.addArrangedSubview(stopwatchView)
        timeCard.content.addArrangedSubview(picker)


        weightRulers.showsReps = false
        weightRulers.cardBackgroundColor = Theme.setCardBackground
        weightRulers.isHidden = mode != .hold
        weightRulers.set(weight: weightLb, reps: 1, notify: false, feedback: false)
        weightRulers.onChange = { [weak self] in
            guard let self else { return }
            let next = self.weightRulers.weight
            guard next != self.weightLb else { return }
            self.weightLb = next
            self.weightEditPending = true
            self.refresh()
        }
        weightRulers.onTypingEnded = { [weak self] in
            self?.commitWeightIfChanged()
            self?.refresh()
        }
        weightRulers.onScrubEnded = { [weak self] in self?.commitWeightIfChanged() }

        buildNoteField()
        configureFooterButton(addSetButton, symbol: "plus")
        addSetButton.configuration?.title = AppLanguage.text("Add set")
        addSetButton.isHidden = true
        addSetButton.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            self?.stopTimer()
            self?.onAdd?()
        }, for: .touchUpInside)
        let footer = UIStackView(arrangedSubviews: [noteField, addSetButton])
        footer.alignment = .center
        footer.spacing = 8
        footerCard.content.addArrangedSubview(footer)

        editorStack.axis = .vertical
        editorStack.spacing = SetRowView.rulerGap
        for card in [timeCard, loadCard] { editorStack.addArrangedSubview(card) }
        editorStack.addArrangedSubview(weightRulers)
        editorStack.addArrangedSubview(footerCard)
        editorStack.alpha = 0
        editorStack.translatesAutoresizingMaskIntoConstraints = false
        editorClip.clipsToBounds = true
        editorClip.isHidden = true
        editorClip.accessibilityElementsHidden = true
        editorClip.translatesAutoresizingMaskIntoConstraints = false
        editorClip.addSubview(editorStack)
    }

    private func setPickerVisible(_ visible: Bool) {
        picker.isHidden = !visible
        timeValue.configuration?.image = UIImage(systemName: visible ? "chevron.up" : "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))
        timeValue.accessibilityHint = AppLanguage.text(visible ? "Expanded" : "Collapsed")
        stopwatchView.update(running: isTiming, adjusting: visible)
    }

    private func buildQualityCard() {
        quality.maximumValue = 100
        quality.accessibilityLabel = mode.loadTitle
        quality.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let next = Double(self.quality.value.rounded())
            guard next != self.load || !self.hasLoad else { return }
            self.load = next
            self.hasLoad = true
            self.refresh()
            if self.quality.isTracking {
                self.qualityChanged = true
            } else {
                self.commit()
            }
        }, for: .valueChanged)
        quality.addAction(UIAction { [weak self] _ in
            guard let self, self.qualityChanged else { return }
            self.qualityChanged = false
            self.commit()
        }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        loadValue.font = UIFont.roundedDigits(17, .semibold)
        loadValue.textAlignment = .right
        loadValue.isAccessibilityElement = false
        loadValue.widthAnchor.constraint(greaterThanOrEqualToConstant: 68).isActive = true
        let row = UIStackView(arrangedSubviews: [loadTitle, quality, loadValue])
        row.alignment = .center
        row.spacing = 8
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        loadCard.content.layoutMargins = timeCard.content.layoutMargins
        loadCard.content.addArrangedSubview(row)
    }

    /// Laid out like a lifting set's ruler card (`RulerCard`): the title and
    /// value pill with chips on top, the scrub tape across the full width.
    private func buildLoadCard() {
        loadValue.font = Self.loadValueFont
        loadValue.textAlignment = .center
        loadValue.layer.cornerRadius = 12
        loadValue.layer.cornerCurve = .continuous
        loadValue.clipsToBounds = true
        loadValue.isAccessibilityElement = false
        loadValue.setContentCompressionResistancePriority(.required, for: .horizontal)
        loadValue.heightAnchor.constraint(equalToConstant: 34).isActive = true
        loadValueUnit.font = Self.loadValueFont
        loadValueUnit.textColor = .secondaryLabel
        loadValueUnit.isAccessibilityElement = false
        loadValueUnit.setContentCompressionResistancePriority(.required, for: .horizontal)

        loadChips.axis = .horizontal
        loadChips.spacing = 4
        for shortcut in loadShortcuts {
            let number = FitnessRulerUnit.numberString(shortcut)
            var configuration = UIButton.Configuration.filled()
            var title = AttributedString(number)
            title.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
            configuration.attributedTitle = title
            configuration.baseBackgroundColor = .tertiarySystemFill
            configuration.baseForegroundColor = .label
            configuration.cornerStyle = .capsule
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 5, bottom: 0, trailing: 5)
            configuration.titleLineBreakMode = .byClipping
            let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
                self.loadTape.setValue(shortcut)
                self.loadMoved(self.loadTape.value)
            })
            let shown = SetValueScrub.display(shortcut, kind: mode.loadScrubKind)
            button.accessibilityLabel = "\(shown.value) \(shown.unit)"
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.heightAnchor.constraint(equalToConstant: 34).isActive = true
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
            loadChips.addArrangedSubview(button)
        }
        // The chips scroll sideways when the header is tight.
        loadChipsScroll.showsHorizontalScrollIndicator = false
        loadChipsScroll.translatesAutoresizingMaskIntoConstraints = false
        loadChips.translatesAutoresizingMaskIntoConstraints = false
        loadChipsScroll.addSubview(loadChips)
        let fullWidth = loadChipsScroll.widthAnchor.constraint(equalTo: loadChips.widthAnchor)
        fullWidth.priority = UILayoutPriority(740)
        NSLayoutConstraint.activate([
            loadChips.leadingAnchor.constraint(equalTo: loadChipsScroll.contentLayoutGuide.leadingAnchor),
            loadChips.trailingAnchor.constraint(equalTo: loadChipsScroll.contentLayoutGuide.trailingAnchor),
            loadChips.topAnchor.constraint(equalTo: loadChipsScroll.contentLayoutGuide.topAnchor),
            loadChips.bottomAnchor.constraint(equalTo: loadChipsScroll.contentLayoutGuide.bottomAnchor),
            loadChips.heightAnchor.constraint(equalTo: loadChipsScroll.frameLayoutGuide.heightAnchor),
            loadChipsScroll.heightAnchor.constraint(equalToConstant: 34),
            fullWidth,
        ])
        loadChipsScroll.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let loadHeader = UIStackView(arrangedSubviews: [loadTitle, loadValue, loadValueUnit, spacer, loadChipsScroll])
        loadHeader.alignment = .center
        loadHeader.spacing = 4
        loadHeader.setCustomSpacing(10, after: loadTitle)
        loadHeader.setCustomSpacing(6, after: loadValue)
        loadHeader.isLayoutMarginsRelativeArrangement = true
        loadHeader.insetsLayoutMarginsFromSafeArea = false
        loadHeader.layoutMargins = UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 10)
        loadHeader.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        loadTape.onChange = { [weak self] value in self?.loadMoved(value) }
        loadTape.onScrubEnded = { [weak self] in self?.commit() }
        loadTape.onEmphasis = { [weak self] emphasis in self?.popLoadValue(emphasis) }
        loadTape.heightAnchor.constraint(equalToConstant: SetRulerTapeView.height).isActive = true
        loadTape.setValue(load, animated: false, feedback: false)

        loadCard.content.spacing = 0
        loadCard.content.layoutMargins = UIEdgeInsets(top: 6, left: 0, bottom: 12, right: 0)
        loadCard.content.addArrangedSubview(loadHeader)
        loadCard.content.addArrangedSubview(loadTape)
    }

    private static let loadValueFont: UIFont = {
        let base = UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 20) } ?? base
    }()

    /// A round number or landmark pops the value, as on the weight and reps cards.
    private func popLoadValue(_ emphasis: SetValueScrub.Emphasis) {
        guard emphasis > .tick, !UIAccessibility.isReduceMotionEnabled else { return }
        let scale: CGFloat = emphasis == .landmark ? 1.16 : 1.07
        loadValue.transform = CGAffineTransform(scaleX: scale, y: scale)
        UIView.animate(springDuration: 0.4, bounce: 0.45, initialSpringVelocity: 0, delay: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.loadValue.transform = .identity
        }
    }

    // MARK: - Note

    /// The note is typed in place, in the open editor's footer: no alert.
    private func buildNoteField() {
        noteField.placeholder = AppLanguage.text("Add note")
        noteField.font = .preferredFont(forTextStyle: .subheadline)
        noteField.adjustsFontForContentSizeCategory = true
        noteField.textColor = .label
        noteField.tintColor = .label
        noteField.autocapitalizationType = .sentences
        noteField.returnKeyType = .done
        noteField.clearButtonMode = .whileEditing
        noteField.accessibilityLabel = AppLanguage.text("Set note")
        let icon = UIImageView(image: UIImage(systemName: "text.bubble"))
        icon.tintColor = .secondaryLabel
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        icon.contentMode = .center
        icon.frame = CGRect(x: 0, y: 0, width: 28, height: 20)
        noteField.leftView = icon
        noteField.leftViewMode = .always
        noteField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        noteField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        noteField.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        noteField.addAction(UIAction { [weak self] _ in
            guard let self, self.noteField.markedTextRange == nil else { return }
            let text = self.noteField.text ?? ""
            if text.count > SetNoteView.maxLength { self.noteField.text = SetNoteView.clamped(text) }
        }, for: .editingChanged)
        noteField.addAction(UIAction { [weak self] _ in self?.noteField.resignFirstResponder() }, for: .editingDidEndOnExit)
        noteField.addAction(UIAction { [weak self] _ in self?.saveNote() }, for: .editingDidEnd)
    }

    /// Opens the editor and puts the cursor in the note.
    private func beginEditingNote() {
        guard onSaveNote != nil, !isDraft, !isSuggested else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        closeSwipe()
        editingNote = true
        applyRole()
        if !isExpanded { setExpanded(true, animated: true) }
        layoutNow()
        noteField.becomeFirstResponder()
    }

    private func saveNote() {
        let text = (noteField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        noteField.text = text
        let next = text.isEmpty ? nil : text
        editingNote = false
        defer { layoutNow() }
        guard next != savedNote else { applyRole(); return }
        savedNote = next
        showNote()
        refresh()
        onSaveNote?(text)
    }

    /// The note under the row shows while the editor is closed; open, the
    /// footer's field holds it.
    private func showNote() {
        let shown = isExpanded || isSuggested ? nil : savedNote
        guard shown != noteView.note else { return }
        noteView.setNote(shown)
    }

    private func configureFooterButton(_ button: UIButton, symbol: String) {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        configuration.imagePadding = 6
        configuration.baseForegroundColor = .label
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline).timedSetWeight(.medium)
            return attributes
        }
        button.configuration = configuration
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    private func layoutParts() {
        header.translatesAutoresizingMaskIntoConstraints = false
        noteView.translatesAutoresizingMaskIntoConstraints = false
        clipsToBounds = true
        addSubview(editorClip)
        addSubview(header)
        addSubview(noteView)
        swipeNote.configuration = .filled()
        swipeNote.configuration?.cornerStyle = .capsule
        swipeNote.configuration?.image = UIImage(systemName: "text.bubble")
        swipeNote.addAction(UIAction { [weak self] _ in self?.beginEditingNote() }, for: .touchUpInside)
        swipeNote.translatesAutoresizingMaskIntoConstraints = false
        swipeNote.alpha = 0
        insertSubview(swipeNote, belowSubview: header)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(swiped(_:)))
        pan.delegate = self
        header.addGestureRecognizer(pan)
        let pickerHeight = picker.heightAnchor.constraint(equalToConstant: 128)
        pickerHeight.priority = .defaultHigh
        collapsedConstraint = editorClip.heightAnchor.constraint(equalToConstant: 0)
        expandedConstraint = editorClip.bottomAnchor.constraint(equalTo: editorStack.bottomAnchor)
        NSLayoutConstraint.activate([
            swipeNote.trailingAnchor.constraint(equalTo: trailingAnchor),
            swipeNote.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            swipeNote.widthAnchor.constraint(equalToConstant: 56),
            swipeNote.heightAnchor.constraint(equalToConstant: 48),
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(greaterThanOrEqualToConstant: SetRowView.headerHeight),
            editorClip.topAnchor.constraint(equalTo: header.bottomAnchor),
            editorClip.leadingAnchor.constraint(equalTo: leadingAnchor),
            editorClip.trailingAnchor.constraint(equalTo: trailingAnchor),
            collapsedConstraint,
            // Pinned to the top only: the clip grows over cards at full size.
            editorStack.topAnchor.constraint(equalTo: editorClip.topAnchor, constant: SetRowView.rulerGap),
            editorStack.leadingAnchor.constraint(equalTo: editorClip.leadingAnchor),
            editorStack.trailingAnchor.constraint(equalTo: editorClip.trailingAnchor),
            noteView.topAnchor.constraint(equalTo: editorClip.bottomAnchor),
            noteView.leadingAnchor.constraint(equalTo: leadingAnchor),
            noteView.trailingAnchor.constraint(equalTo: trailingAnchor),
            noteView.bottomAnchor.constraint(equalTo: bottomAnchor),
            headerBackground.topAnchor.constraint(equalTo: header.topAnchor),
            headerBackground.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headerBackground.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            headerBackground.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            beam.topAnchor.constraint(equalTo: header.topAnchor),
            beam.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            beam.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            beam.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            headerRow.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
            headerRow.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -8),
            valueRow.leadingAnchor.constraint(equalTo: headerRow.leadingAnchor),
            valueRow.trailingAnchor.constraint(equalTo: headerRow.trailingAnchor),
            icon.widthAnchor.constraint(equalToConstant: 40),
            icon.heightAnchor.constraint(equalToConstant: 40),
            copyButton.widthAnchor.constraint(equalToConstant: 44),
            copyButton.heightAnchor.constraint(equalToConstant: 44),
            removeButton.widthAnchor.constraint(equalToConstant: 44),
            removeButton.heightAnchor.constraint(equalToConstant: 44),
            timerButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
            pickerHeight,
        ])
        compactHeaderConstraints = [
            header.heightAnchor.constraint(equalToConstant: SetRowView.headerHeight),
            headerRow.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ]
        stackedHeaderConstraints = [
            headerRow.topAnchor.constraint(equalTo: header.topAnchor, constant: 10),
            valueRow.topAnchor.constraint(equalTo: headerRow.bottomAnchor),
            valueRow.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -10),
        ]
    }

    /// Dynamic Type: the values scale, and at accessibility sizes they move
    /// under the title instead of squeezing beside it. A hold shows only its
    /// time (and added weight), so it fits on one line like the others.
    private func updateTypography() {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        NSLayoutConstraint.deactivate(stacked ? compactHeaderConstraints : stackedHeaderConstraints)
        if stacked != (summary.superview === valueRow) {
            summary.removeFromSuperview()
            if stacked {
                valueRow.addArrangedSubview(summary)
            } else {
                headerRow.insertArrangedSubview(summary, at: 2)
            }
        }
        NSLayoutConstraint.activate(stacked ? stackedHeaderConstraints : compactHeaderConstraints)
        titleLabel.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: HistoryChartView.rounded(18, .semibold), compatibleWith: traitCollection)
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.8
        let metrics = UIFontMetrics(forTextStyle: .subheadline)
        let valueFont = metrics.scaledFont(for: SetRowView.valueFont, compatibleWith: traitCollection)
        let textFont = metrics.scaledFont(for: SetRowView.textFont, compatibleWith: traitCollection)
        for pill in [timePill, loadPill, weightPill] {
            pill.font = valueFont
            pill.adjustsFontSizeToFitWidth = true
            pill.minimumScaleFactor = 0.8
        }
        for label in [atLabel, timeUnitLabel, loadUnitLabel, weightSeparatorLabel, weightUnitLabel] {
            label.font = textFont
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        valueHeights.forEach { $0.constant = max(34, ceil(valueFont.lineHeight) + 4) }
        inputHeights.forEach { $0.constant = max(44, ceil(valueFont.lineHeight) + 8) }
        refresh()
    }

    /// Just short of a half turn, so the chevron always turns the same way.
    private var iconTransform: CGAffineTransform {
        isExpanded && !isSuggested && !isTiming ? CGAffineTransform(rotationAngle: .pi * 0.999) : .identity
    }

    private func applyRole() {
        let symbolSize = UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)
        icon.image = UIImage(systemName: isSuggested ? "sparkle" : (isTiming ? "stop.fill" : "chevron.down"), withConfiguration: symbolSize)
        icon.tintColor = isSuggested ? SetRowView.suggestedTint : (isTiming ? Theme.sgymAccent : .label)
        let actionSize = UIImage.SymbolConfiguration(pointSize: 16, weight: isSuggested ? .bold : .medium)
        copyButton.setImage(UIImage(systemName: isSuggested ? "checkmark" : "square.fill.on.square"), for: .normal)
        removeButton.setImage(UIImage(systemName: isSuggested ? "xmark" : "delete.left.fill"), for: .normal)
        copyButton.setPreferredSymbolConfiguration(actionSize, forImageIn: .normal)
        removeButton.setPreferredSymbolConfiguration(actionSize, forImageIn: .normal)
        copyButton.isHidden = isDraft && !isSuggested
        beam.isHidden = !isSuggested
        noteField.isHidden = !canEditNote || (!editingNote && savedNote == nil)
        swipeNote.accessibilityLabel = AppLanguage.text(savedNote == nil ? "Add note" : "Edit note")
        if !canEditNote { closeSwipe() }
        footerCard.isHidden = noteField.isHidden && addSetButton.isHidden
        timeSurface.backgroundColor = valueColor.withAlphaComponent(0.1)
        loadSurface.backgroundColor = valueColor.withAlphaComponent(0.1)
        weightSurface.backgroundColor = valueColor.withAlphaComponent(0.1)
        timePill.textColor = isTiming ? Theme.sgymAccent : valueColor
        loadPill.textColor = hasLoad ? valueColor : .secondaryLabel
        weightPill.textColor = valueColor
        loadValue.textColor = hasLoad ? valueColor : .secondaryLabel
        loadValue.backgroundColor = mode == .hold ? .clear : valueColor.withAlphaComponent(0.1)
        quality.minimumTrackTintColor = valueColor
        loadTape.customAccent = isSuggested ? SetRowView.suggestedTint : nil
        timeValue.tintColor = isTiming ? Theme.sgymAccent : valueColor
    }

    // MARK: - State from the page

    /// Shows the values as a suggestion with Accept and Dismiss, or (nil)
    /// as an ordinary set.
    func setSuggestion(_ note: String?) {
        guard note != suggestionNote else { return }
        suggestionNote = note
        if note != nil {
            noteField.resignFirstResponder()
            savedNote = nil
            showNote()
        }
        applyRole()
        if note != nil { beam.flash() }
        refresh()
    }

    /// The set's note, shown under the row. Suggested rows have none.
    func setNote(_ note: String?) {
        let shown = isSuggested ? nil : SetRowView.shownNote(note)
        guard shown != savedNote else { return }
        savedNote = shown
        if !noteField.isFirstResponder { noteField.text = shown }
        showNote()
        refresh()
    }

    var note: String? { savedNote }

    /// Fresh values from the store; ignored while the stopwatch runs or a
    /// value is being scrubbed.
    func update(seconds: Int, load: Double, hasLoad: Bool, number: Int, weightLb: Double = 0) {
        self.number = number
        accessibilityIdentifier = "timed-set-\(number)"
        guard !isTiming, !scrubbers.contains(where: \.isScrubbing), !quality.isTracking, !loadTape.isScrubbing, !weightRulers.isScrubbing, !weightRulers.isTyping else { return }
        stopwatch.set(seconds: seconds)
        self.load = load
        self.hasLoad = hasLoad
        self.weightLb = weightLb
        weightEditPending = false
        if isExpanded {
            selectPicker(animated: false)
            if !loadTape.isScrubbing { loadTape.setValue(load, animated: false, feedback: false) }
            weightRulers.set(weight: weightLb, reps: 1, notify: false, feedback: false)
        }
        refresh()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopTimer() }
    }

    // MARK: - Opening the editor

    private func beginTypingWeight() {
        guard mode == .hold else { return }
        if !weightRulers.isTyping {
            weightRulers.set(weight: weightLb, reps: 1, notify: false, feedback: false)
        }
        // A weightless hold has no weight pill in its row: open the editor
        // and type on its weight card instead.
        if !isExpanded, weightInput.isHidden { setExpanded(true, animated: true) }
        weightRulers.beginTyping(.weight, replacing: isExpanded ? nil : weightPill)
    }

    private func headerTapped() {
        if swipeOffset != 0 { closeSwipe(); return }
        if isTiming {
            stopTimer()
            return
        }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        setExpanded(!isExpanded, animated: true)
    }

    private func copyTapped() {
        if isSuggested {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            stopTimer(commit: false)
            onAccept?()
        } else {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            stopTimer()
            onDuplicate?()
        }
    }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        closeSwipe()
        guard expanded != isExpanded else { return }
        if expanded { setPickerVisible(false) }
        if expanded {
            weightRulers.set(weight: weightLb, reps: 1, notify: false, feedback: false)
        } else {
            weightRulers.endEditing()
        }
        if !expanded { noteField.resignFirstResponder() }
        isExpanded = expanded
        showNote()
        if expanded {
            selectPicker(animated: false)
            loadTape.setValue(load, animated: false, feedback: false)
            editorClip.isHidden = false
            UIView.performWithoutAnimation { layoutIfNeeded() }
        }
        editorClip.accessibilityElementsHidden = !expanded
        let motion = animated && !UIAccessibility.isReduceMotionEnabled && window != nil
        let changes = {
            if expanded {
                self.collapsedConstraint.isActive = false
                self.expandedConstraint.isActive = true
            } else {
                self.expandedConstraint.isActive = false
                self.collapsedConstraint.isActive = true
            }
            self.editorStack.alpha = expanded ? 1 : 0
            let bottom = expanded ? SetRowView.innerRadius : SetRowView.outerRadius
            self.headerBackground.radii = (SetRowView.outerRadius, bottom)
            self.beam.radii = (SetRowView.outerRadius, bottom)
            self.icon.transform = self.iconTransform
            self.layoutNow()
            self.onExpansionChanged?(expanded)
        }
        let finish = { [weak self] in
            guard let self, !self.isExpanded else { return }
            self.editorClip.isHidden = true
        }
        if animated, window != nil {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = motion ? 0.18 : SetRowView.reducedMotionFade
            headerRow.layer.add(fade, forKey: "swap")
        }
        refresh()
        if motion {
            layoutNow()
            SetRowView.animate(changes) { finish() }
        } else {
            changes()
            finish()
            if animated, window != nil {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = SetRowView.reducedMotionFade
                layer.add(fade, forKey: "reducedMotion")
            }
        }
    }

    private func layoutNow() {
        if let onLayoutChange {
            onLayoutChange()
        } else {
            window?.layoutIfNeeded()
        }
        layoutIfNeeded()
    }

    private func press(_ pressed: Bool) {
        let reduce = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: pressed ? 0.08 : 0.24, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            let scale: CGFloat = pressed && !reduce ? 0.98 : 1
            self.header.transform = CGAffineTransform(translationX: -self.swipeOffset, y: 0).scaledBy(x: scale, y: scale)
            self.header.alpha = pressed ? 0.85 : 1
        }
    }

    // MARK: - Scrubbing

    /// Sideways drags on the time and intensity pills step their values,
    /// with the same glass bubble and ruler as a lifting set's reps and weight.
    private func installScrubbers() {
        let time = SetValueScrubber(host: timeInput, lifting: timeSurface, allowsHold: true, kind: { [mode] in
            mode.timeScrubKind
        }, value: { [weak self] in Double(self?.seconds ?? 0) })
        time.onChange = { [weak self] value, _ in
            guard let self else { return }
            self.stopwatch.set(seconds: Int(value.rounded()))
            self.refresh()
        }
        let load = SetValueScrubber(host: loadInput, lifting: loadSurface, allowsHold: true, kind: { [mode] in
            mode.loadScrubKind
        }, value: { [weak self] in self?.load ?? 0 })
        load.onChange = { [weak self] value, _ in
            guard let self else { return }
            self.load = value
            self.hasLoad = true
            self.refresh()
        }
        let weight = SetValueScrubber(host: weightInput, lifting: weightSurface, allowsHold: true, kind: {
            WeightUnit.current == .kilograms ? .kilograms : .pounds
        }, value: { [weak self] in
            guard let self else { return 0 }
            return WeightUnit.current.display(pounds: self.weightLb)
        })
        weight.onChange = { [weak self] value, _ in
            guard let self else { return }
            let next = WeightUnit.current.pounds(fromDisplayed: value)
            guard next != self.weightLb else { return }
            self.weightLb = next
            self.weightEditPending = true
            self.weightRulers.set(weight: self.weightLb, reps: 1, notify: false, feedback: false)
            self.refresh()
        }
        for scrubber in [time, load, weight] {
            scrubber.canBegin = { [weak self] in
                guard let self else { return false }
                return !self.isExpanded && !self.isTiming
            }
            scrubber.accent = { [weak self] in self?.valueColor ?? .fitnessRulerAccent }
            scrubber.onEnd = { [weak self] in
                self?.commit()
                self?.refresh()
            }
        }
        scrubbers = [time, load, weight]
    }

    // MARK: - Time

    private func selectPicker(animated: Bool) {
        let total = stopwatch.total()
        picker.selectRow(total / 3600, inComponent: 0, animated: animated)
        picker.selectRow((total % 3600) / 60, inComponent: 1, animated: animated)
        picker.selectRow(total % 60, inComponent: 2, animated: animated)
    }

    func numberOfComponents(in pickerView: UIPickerView) -> Int { 3 }

    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        component == 0 ? 24 : 60
    }

    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        "\(row) \(AppLanguage.text(["h", "min", "s"][component]))"
    }

    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        let total = pickerView.selectedRow(inComponent: 0) * 3600
            + pickerView.selectedRow(inComponent: 1) * 60
            + pickerView.selectedRow(inComponent: 2)
        guard total != seconds else { return }
        stopwatch.set(seconds: total)
        refresh()
        commit()
    }

    private func startTimer() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        stopwatch.start()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshTime() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        applyRole()
        icon.transform = iconTransform
        // The open set stays open: whoever holds the phone stops it there.
        setPickerVisible(false)
        layoutNow()
        refresh()
    }

    private func stopTimer(commit shouldCommit: Bool = true) {
        guard isTiming else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        ticker?.invalidate()
        ticker = nil
        stopwatch.stop()
        applyRole()
        icon.transform = iconTransform
        selectPicker(animated: false)
        refresh()
        if shouldCommit { commit() }
    }

    /// The stopwatch's Reset: back to zero, saved, ready for the next go.
    private func resetTime() {
        guard !isTiming, seconds != 0 else { return }
        stopwatch.set(seconds: 0)
        selectPicker(animated: false)
        refresh()
        commit()
    }

    // MARK: - Load

    /// The tape moved (drag, tap, chip or VoiceOver). A drag saves when the
    /// finger lifts, like a lifting set's ruler; anything else saves now.
    private func loadMoved(_ value: Double) {
        let changed = value != load || !hasLoad
        load = value
        hasLoad = true
        refresh()
        if changed, !loadTape.isScrubbing { commit() }
    }

    /// One-tap values beside the tape, like the reps chips: effort and
    /// quality in quarters, distance at the common race lengths.
    private var loadShortcuts: [Double] {
        mode == .cardio ? [1, 3.1, 6.2, 13.1] : [25, 50, 75, 100]
    }

    private func commit() {
        weightEditPending = false
        onCommit?(seconds, load, weightLb)
    }

    private func commitWeightIfChanged() {
        guard weightEditPending else { return }
        commit()
    }

    // MARK: - Display

    /// A unit as the row shows it: "s", "min" and "h" follow the app language.
    private func localized(unit: String) -> String {
        ["s", "min", "h"].contains(unit) ? AppLanguage.text(unit) : unit
    }

    /// The running time, once a second while the stopwatch runs.
    private func refreshTime() {
        let time = SetValueScrub.display(Double(stopwatch.total()), kind: mode.timeScrubKind)
        timePill.text = time.value
        timeUnitLabel.text = localized(unit: time.unit)
        let total = stopwatch.total()
        let duration = total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            : "\(time.value) \(localized(unit: time.unit))"
        timeValue.configuration?.title = duration
        timeValue.accessibilityValue = duration
        if !isTiming { stopwatchView.refresh() }
    }

    private func refresh() {
        refreshTime()
        let intensity = SetValueScrub.display(load, kind: mode.loadScrubKind)
        loadPill.text = intensity.value
        loadUnitLabel.text = intensity.unit
        if mode == .hold {
            quality.value = Float(load)
            quality.accessibilityValue = intensity.value + "%"
            loadValue.text = quality.accessibilityValue
        } else {
            loadValue.text = intensity.value
        }
        loadValueUnit.text = intensity.unit
        let weight = SetValueScrub.display(weightLb, kind: WeightUnit.current == .kilograms ? .kilograms : .pounds)
        weightPill.text = weight.value
        weightUnitLabel.text = WeightUnit.current.rawValue
        weightInput.accessibilityValue = "\(weight.value) \(WeightUnit.current.rawValue)"
        // A hold's row reads "45 s · 20 lb": Quality lives only in the open
        // editor, and the weight shows once there is some (it stays while
        // it's being scrubbed or typed, so the pill doesn't vanish mid-edit).
        let showsLoad = mode != .hold
        let showsWeight = mode == .hold
            && (weightLb > 0 || weightRulers.isTyping || scrubbers.last?.isScrubbing == true)
        for view in [atLabel, loadInput, loadUnitLabel] { view.isHidden = !showsLoad }
        for view in [weightSeparatorLabel, weightInput, weightUnitLabel] { view.isHidden = !showsWeight }
        applyRole()

        titleLabel.text = String(format: AppLanguage.text("Set %d"), number)
        titleLabel.isHidden = !isExpanded
        summary.isHidden = isExpanded
        valueRow.isHidden = isExpanded || summary.superview !== valueRow
        stopwatchView.update(running: isTiming, adjusting: !picker.isHidden)
        timerButton.configuration?.title = isTiming ? AppLanguage.text("Stop") : AppLanguage.text("Start")
        timerButton.configuration?.image = UIImage(
            systemName: isTiming ? "stop.fill" : "play.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
        )
        timerButton.configuration?.baseBackgroundColor = Theme.sgymAccent
        timerButton.accessibilityLabel = isTiming ? AppLanguage.text("Stop the timer") : AppLanguage.text("Start timer")
        loadTape.accessibilityValue = spoken(SetSummary.Set(miles: mode == .cardio ? load : nil, percent: mode == .cardio ? nil : load))
        copyButton.accessibilityLabel = isSuggested ? AppLanguage.text("Accept suggested set") : String(format: AppLanguage.text("Copy set %d"), number)
        removeButton.accessibilityLabel = isSuggested ? AppLanguage.text("Dismiss suggested set") : String(format: AppLanguage.text("Remove set %d"), number)

        let spokenSet = spoken(summarySet(seconds: seconds))
        header.accessibilityLabel = isSuggested
            ? String(format: AppLanguage.text("Suggested set, %@"), spokenSet)
            : String(format: AppLanguage.text("Set %d, %@"), number, spokenSet)
        if isTiming {
            header.accessibilityValue = AppLanguage.text("Timer running")
            header.accessibilityHint = AppLanguage.text("Stop the timer")
        } else {
            header.accessibilityValue = isExpanded ? AppLanguage.text("Expanded") : AppLanguage.text("Collapsed")
            header.accessibilityHint = isExpanded ? AppLanguage.text("Collapse the set editor") : AppLanguage.text("Edit this set")
        }
        header.accessibilityCustomActions = accessibilityActions()
    }

    /// The set as `SetSummary` reads it: holds in seconds, the rest in minutes.
    @objc private func weightUnitChanged() {
        refresh()
    }

    private func summarySet(seconds: Int) -> SetSummary.Set {
        HistorySet(kind: mode.historyKind, reps: mode == .hold ? Double(seconds) : Double(seconds) / 60,
                   weight: hasLoad ? load : 0, weightLb: mode == .hold && weightLb > 0 ? weightLb : nil).summarySet
    }

    private func spoken(_ set: SetSummary.Set) -> String {
        SetSummary([set], showsNotes: false).accessibilityLabel
    }

    /// What a sideways drag does, for VoiceOver: step the time or the
    /// intensity without a gesture, add a note, or run the stopwatch.
    private func accessibilityActions() -> [UIAccessibilityCustomAction] {
        func action(_ name: String, _ run: @escaping () -> Void) -> UIAccessibilityCustomAction {
            UIAccessibilityCustomAction(name: name) { _ in
                run()
                return true
            }
        }
        if isSuggested {
            return [
                action(AppLanguage.text("Accept suggested set")) { [weak self] in self?.copyTapped() },
                action(AppLanguage.text("Dismiss suggested set")) { [weak self] in self?.removeButton.sendActions(for: .touchUpInside) },
            ]
        }
        var actions: [UIAccessibilityCustomAction] = []
        if !isDraft { actions.append(action(AppLanguage.text("Copy set")) { [weak self] in self?.copyTapped() }) }
        if !isDraft, onSaveNote != nil {
            actions.append(action(savedNote == nil ? AppLanguage.text("Add note") : AppLanguage.text("Edit note")) { [weak self] in self?.beginEditingNote() })
        }
        actions.append(action(isTiming ? AppLanguage.text("Stop the timer") : AppLanguage.text("Start timer")) { [weak self] in
            guard let self else { return }
            self.isTiming ? self.stopTimer() : self.startTimer()
        })
        if !isTiming {
            actions.append(action(AppLanguage.text("Increase time")) { [weak self] in self?.stepTime(up: true) })
            actions.append(action(AppLanguage.text("Decrease time")) { [weak self] in self?.stepTime(up: false) })
        }
        if mode == .hold {
            actions.append(action(AppLanguage.text("Type weight")) { [weak self] in self?.beginTypingWeight() })
        }
        actions.append(action(AppLanguage.text("Remove set")) { [weak self] in self?.removeButton.sendActions(for: .touchUpInside) })
        return actions
    }

    /// One step of the scrubber's first lane: 5 s for a hold, a minute otherwise.
    private func stepTime(up: Bool) {
        let scrub = SetValueScrub(kind: mode.timeScrubKind, value: Double(seconds))
        stopwatch.set(seconds: Int(scrub.stepped(from: Double(seconds), up: up).rounded()))
        UISelectionFeedbackGenerator().selectionChanged()
        refresh()
        commit()
        UIAccessibility.post(notification: .announcement, argument: header.accessibilityLabel)
    }
}

extension TimedSetEditorView: UIGestureRecognizerDelegate {
    private var canEditNote: Bool { !isDraft && !isSuggested && onSaveNote != nil }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer, pan.view === header else {
            return super.gestureRecognizerShouldBegin(gesture)
        }
        guard canEditNote, !isTiming, !weightRulers.isTyping else { return false }
        let velocity = pan.velocity(in: self)
        guard abs(velocity.x) > abs(velocity.y), velocity.x < 0 || swipeOffset != 0 else { return false }
        if swipeOffset == 0, !summary.isHidden {
            for input in [timeInput, loadInput, weightInput] where !input.isHidden {
                if input.bounds.contains(pan.location(in: input)) { return false }
            }
        }
        return true
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other.view is UIScrollView && other is UIPanGestureRecognizer
    }

    func closeSwipe() {
        guard swipeOffset != 0 else { return }
        setSwipe(0, animated: true)
    }

    private func setSwipe(_ offset: CGFloat, animated: Bool) {
        swipeOffset = offset
        let changes = {
            self.header.transform = CGAffineTransform(translationX: -offset, y: 0)
            self.swipeNote.alpha = offset / 64
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
        } else {
            changes()
        }
    }

    @objc private func swiped(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began, .changed:
            setSwipe(min(64, max(0, swipeOffset - pan.translation(in: self).x)), animated: false)
            pan.setTranslation(.zero, in: self)
        case .ended:
            let reveal = swipeOffset - pan.velocity(in: self).x * 0.1 > 32
            setSwipe(reveal ? 64 : 0, animated: true)
            if reveal { onSwipeReveal?() }
        default:
            closeSwipe()
        }
    }
}

// MARK: - Long-press menu

extension TimedSetEditorView: UIContextMenuInteractionDelegate {
    /// SGym's per-set comment button lives here: Add Note, Start Timer, Copy
    /// and Remove. A press on a value pill belongs to its scrub instead.
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isSuggested else { return nil }
        for input in [timeInput, loadInput, weightInput] where !summary.isHidden && input.window != nil {
            if input.bounds.insetBy(dx: -8, dy: 0).contains(input.convert(location, from: interaction.view)) { return nil }
        }
        let hasNote = savedNote != nil
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            var children: [UIMenuElement] = []
            if !self.isDraft, self.onSaveNote != nil {
                children.append(UIAction(
                    title: hasNote ? AppLanguage.text("Edit Note") : AppLanguage.text("Add Note"),
                    image: UIImage(systemName: hasNote ? "square.and.pencil" : "text.bubble")
                ) { _ in self.beginEditingNote() })
            }
            children.append(UIAction(
                title: self.isTiming ? AppLanguage.text("Stop Timer") : AppLanguage.text("Start Timer"),
                image: UIImage(systemName: self.isTiming ? "stop.fill" : "play.fill")
            ) { _ in self.isTiming ? self.stopTimer() : self.startTimer() })
            if !self.isDraft {
                children.append(UIAction(title: AppLanguage.text("Copy Set"), image: UIImage(systemName: "square.fill.on.square")) { _ in
                    self.copyTapped()
                })
            }
            children.append(UIAction(title: AppLanguage.text("Remove Set"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                self.removeButton.sendActions(for: .touchUpInside)
            })
            return UIMenu(children: children)
        }
    }
}

/// One rounded card of the open editor, in the shape `SetRowView` gives its
/// ruler cards: tight corners at the seams and the row's outer corners at the end.
private final class EditorCard: UIView {
    let content = UIStackView()
    private let background = UnevenRoundedView()

    init(radii: (top: CGFloat, bottom: CGFloat)) {
        super.init(frame: .zero)
        background.fillColor = Theme.setCardBackground
        background.radii = radii
        background.isUserInteractionEnabled = false
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)
        content.axis = .vertical
        content.spacing = 8
        content.isLayoutMarginsRelativeArrangement = true
        content.layoutMargins = UIEdgeInsets(top: 14, left: 18, bottom: 14, right: 18)
        // A card's padding is its own; near a rounded or folding screen
        // edge the safe area would otherwise squeeze its contents.
        content.insetsLayoutMarginsFromSafeArea = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo: topAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }
}

private extension UIFont {
    func timedSetWeight(_ weight: UIFont.Weight) -> UIFont {
        UIFont.systemFont(ofSize: pointSize, weight: weight)
    }
}
