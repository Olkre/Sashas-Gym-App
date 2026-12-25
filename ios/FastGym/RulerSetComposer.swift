import UIKit
import SwiftUI

/// Weight and reps rulers for strength sets, ported from SGym's
/// `RepsRulerPicker` and `WeightRulerPicker`: a value header over a
/// scrubbing ruler. Tap the value to type it; each card's ellipsis shows
/// common rep counts or quick weight increments.
final class RulerSetComposer: UIView {
    var showsReps = true {
        didSet { repsCard.isHidden = !showsReps }
    }

    var cardBackgroundColor: UIColor = .fitnessRulerBackground {
        didSet {
            repsCard.backgroundColor = cardBackgroundColor
            weightCard.backgroundColor = cardBackgroundColor
        }
    }

    var onChange: (() -> Void)?
    var onTypingBegan: (() -> Void)?
    var onTypingEnded: (() -> Void)?
    var onShortcutBarChanged: ((UIView, Bool) -> Void)?
    /// A finger lifted off a ruler.
    var onScrubEnded: (() -> Void)?
    private(set) var isTyping = false
    /// A finger is on one of the rulers.
    var isScrubbing: Bool { repsCard.ruler.isScrubbing || weightCard.ruler.isScrubbing }
    private var switchingTypedValue = false

    private(set) var weight: Double = 100
    private(set) var reps: Int = 8

    private let repsCard: RulerCard
    private var weightCard: RulerCard
    private let stack = UIStackView()
    private var displayedUnit = WeightUnit.current
    private var recentSessions: [HistorySession] = []
    var setNumber = 1 {
        didSet { if setNumber != oldValue { updateRecentWeight() } }
    }
    /// Completed sets, newest first. Drives the recent and best markers.
    private var history: [(weight: Double, reps: Int)] = []

    override init(frame: CGRect) {
        // Inner seams match the set header above; the last card closes the
        // editor with the header's outer radius.
        repsCard = RulerCard(unit: .reps, topRadius: SetRowView.innerRadius, bottomRadius: SetRowView.innerRadius)
        weightCard = RulerCard(unit: WeightUnit.current.rulerUnit, topRadius: SetRowView.innerRadius, bottomRadius: SetRowView.outerRadius)
        super.init(frame: frame)
        [repsCard, weightCard].forEach(stack.addArrangedSubview)
        stack.axis = .vertical
        stack.spacing = SetRowView.rulerGap
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        repsCard.onValueChanged = { [weak self] value in
            guard let self else { return }
            let next = max(1, Int(value.rounded()))
            guard next != self.reps else { return }
            self.reps = next
            self.onChange?()
        }
        repsCard.ruler.onScrubEnded = { [weak self] in self?.onScrubEnded?() }
        repsCard.onTypingRequested = { [weak self] in self?.beginTyping(.reps) }
        repsCard.onTypingEnded = { [weak self] in self?.typingEnded() }
        connectWeightCard()
        NotificationCenter.default.addObserver(self, selector: #selector(weightUnitChanged), name: WeightUnit.didChange, object: nil)
        repsCard.setValue(Double(reps), animated: false)
        weightCard.setValue(displayedUnit.display(pounds: weight), animated: false)
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Replaces the orange ruler accent, e.g. blue while a set is only suggested.
    var accent: UIColor? {
        didSet {
            guard accent != oldValue else { return }
            repsCard.setAccent(accent)
            weightCard.setAccent(accent)
        }
    }

    /// Moves both rulers, e.g. to the next suggested set.
    /// `feedback: false` moves the rulers without haptics or clicks.
    func set(weight: Double, reps: Int, animated: Bool = false, notify: Bool = true, feedback: Bool = true) {
        let weight = min(FitnessRulerUnit.pounds.maximum, max(0, weight))
        let reps = min(Int(FitnessRulerUnit.reps.maximum), max(1, reps))
        let changed = weight != self.weight || reps != self.reps
        self.weight = weight
        self.reps = reps
        weightCard.setValue(displayedUnit.display(pounds: weight), animated: animated, feedback: feedback)
        repsCard.setValue(Double(reps), animated: animated, feedback: feedback)
        updateRepsMarkers()
        if changed, notify { onChange?() }
    }

    /// Feeds the clock (recent) and trophy (best) markers from earlier sessions.
    func setHistory(_ sessions: [HistorySession]) {
        let newestFirst = sessions.sorted { $0.date > $1.date }
        recentSessions = newestFirst
        history = newestFirst.flatMap { session in
            session.sets
                .filter { $0.kind == "strength" && $0.reps > 0 }
                .map { (weight: $0.weight, reps: Int($0.reps.rounded())) }
        }
        let recent = Set(history.prefix(3).map { Int(displayedUnit.display(pounds: $0.weight).rounded()) })
        weightCard.ruler.recentValues = recent.sorted()
        if let best = history.map(\.weight).max(), best > 0 {
            weightCard.ruler.bestEverValues = [Int(displayedUnit.display(pounds: best).rounded())]
        } else {
            weightCard.ruler.bestEverValues = []
        }
        updateRepsMarkers()
        updateRecentWeight()
    }

    private func updateRecentWeight() {
        weightCard.recentWeight = SetSuggestions.recentWeight(at: setNumber - 1, sessions: recentSessions)
            .map { displayedUnit.display(pounds: $0) }
    }

    private func connectWeightCard() {
        weightCard.plateButton.addAction(UIAction { [weak self] _ in self?.showPlates() }, for: .touchUpInside)
        weightCard.ruler.onScrubEnded = { [weak self] in self?.onScrubEnded?() }
        weightCard.onTypingRequested = { [weak self] in self?.beginTyping(.weight) }
        weightCard.onTypingEnded = { [weak self] in self?.typingEnded() }
        weightCard.onValueChanged = { [weak self] value in
            guard let self else { return }
            let pounds = self.displayedUnit.pounds(fromDisplayed: value)
            guard pounds != self.weight else { return }
            self.weight = pounds
            self.updateRepsMarkers()
            self.onChange?()
        }
    }

    /// When set, a weight chosen in the plate calculator moves the rulers and
    /// calls this instead of `onChange`. A suggested set uses it so choosing
    /// plates doesn't count as an edit that accepts the suggestion.
    var onPlateChosen: (() -> Void)?

    /// Opens the plate calculator on the current weight; Use updates this set.
    func showPlates() {
        var responder: UIResponder? = self
        while let current = responder, !(current is UIViewController) { responder = current.next }
        guard let presenter = responder as? UIViewController, presenter.presentedViewController == nil else { return }
        endEditing()
        weak var presented: UIViewController?
        let editor = PlateEditor(pounds: weight, unit: displayedUnit, smith: exerciseType == "smith", exerciseId: exerciseId) { [weak self] pounds in
            // Dismiss the plate sheet itself. Asking the presenter would close the
            // exercise sheet under it once the plate sheet is already gone.
            if let sheet = presented, sheet.presentingViewController != nil, !sheet.isBeingDismissed {
                sheet.dismiss(animated: true)
            }
            guard let self, let pounds else { return }
            if let chosen = self.onPlateChosen {
                self.set(weight: pounds, reps: self.reps, animated: true, notify: false)
                chosen()
            } else {
                self.set(weight: pounds, reps: self.reps, animated: true)
            }
        }
        let sheet = UIHostingController(rootView: editor)
        presented = sheet
        sheet.sheetPresentationController?.detents = [.custom { min(595, $0.maximumDetentValue) }, .large()]
        sheet.sheetPresentationController?.prefersGrabberVisible = true
        presenter.present(sheet, animated: true)
    }

    @objc private func weightUnitChanged() {
        endEditing()
        displayedUnit = .current
        stack.removeArrangedSubview(weightCard)
        weightCard.removeFromSuperview()
        weightCard = RulerCard(unit: displayedUnit.rulerUnit, topRadius: SetRowView.innerRadius, bottomRadius: SetRowView.outerRadius)
        weightCard.backgroundColor = cardBackgroundColor
        stack.addArrangedSubview(weightCard)
        weightCard.showsPlates = PlateEditor.supports(exerciseType)
        connectWeightCard()
        weightCard.setAccent(accent)
        updateRecentWeight()
        weightCard.setValue(displayedUnit.display(pounds: weight), animated: false)
        weightCard.ruler.recentValues = Set(history.prefix(3).map { Int(displayedUnit.display(pounds: $0.weight).rounded()) }).sorted()
        weightCard.ruler.bestEverValues = history.map(\.weight).max().map { [Int(displayedUnit.display(pounds: $0).rounded())] } ?? []
        updateRepsMarkers()
    }

    /// Reps markers depend on the selected weight, as in SGym.
    private func updateRepsMarkers() {
        let atWeight = history.filter { abs($0.weight - weight) < (displayedUnit == .kilograms ? 0.02 : 0.001) }
        repsCard.ruler.previousValue = atWeight.first?.reps
        repsCard.ruler.bestEverValues = atWeight.map(\.reps).max().map { [$0] } ?? []
    }


    /// The value pills, which the set row's summary values travel to and from.
    var valueViews: (reps: UIView, weight: UIView) { (repsCard.valueButton, weightCard.valueButton) }
    /// The weight card's "lb", which the summary's "lb" travels with.
    var weightUnitView: UIView { weightCard.unitLabel }

    enum Value { case reps, weight }

    func beginTyping(_ value: Value, replacing pill: UIView? = nil, onDraftChanged: ((String?) -> Void)? = nil) {
        if !isTyping {
            isTyping = true
            onTypingBegan?()
        }
        // Commit the outgoing field into the local draft, but keep the same
        // edit session while moving focus to the other number.
        switchingTypedValue = true
        defer { switchingTypedValue = false }
        switch value {
        case .reps: repsCard.startTyping(replacing: pill, onDraftChanged: onDraftChanged, onShortcutBarChanged: onShortcutBarChanged)
        case .weight: weightCard.startTyping(replacing: pill, onDraftChanged: onDraftChanged, onShortcutBarChanged: onShortcutBarChanged)
        }
    }

    private func typingEnded() {
        guard isTyping, !switchingTypedValue, !repsCard.isTyping, !weightCard.isTyping else { return }
        isTyping = false
        onTypingEnded?()
    }

    func endEditing() {
        repsCard.finishTyping()
        weightCard.finishTyping()
    }

    /// False leaves only the rulers interactive: no typing into the value
    /// pills and no increment chips, e.g. for the onboarding preview.
    /// The exercise's equipment type. Only barbell and Smith machine lifts offer
    /// the plate calculator; a Smith bar starts lighter.
    var exerciseType: String? {
        didSet { weightCard.showsPlates = PlateEditor.supports(exerciseType) }
    }
    var exerciseId: String?

    var allowsTyping = true {
        didSet {
            guard allowsTyping != oldValue else { return }
            if !allowsTyping { endEditing() }
            repsCard.headerEnabled = allowsTyping
            weightCard.headerEnabled = allowsTyping
        }
    }
}

private final class RulerCard: UIView, UITextFieldDelegate {
    var onTypingRequested: (() -> Void)?
    var onTypingEnded: (() -> Void)?
    var onValueChanged: ((Double) -> Void)?

    let ruler: SetRulerTapeView
    private let unit: FitnessRulerUnit
    private var value: Double = 0
    private let recentButton = UIButton()
    private let shortcutScroll = UIScrollView()
    private let shortcutBar = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 52))
    private var onShortcutBarChanged: ((UIView, Bool) -> Void)?
    var recentWeight: Double? {
        didSet {
            recentButton.isHidden = recentWeight == nil
            guard let recentWeight else { return }
            let number = FitnessRulerUnit.numberString(recentWeight)
            recentButton.configuration?.title = number
            recentButton.accessibilityLabel = String(format: AppLanguage.text("Recent weight, %@"), "\(number) \(unit.symbol)")
        }
    }

    /// The value pill; the set row's summary values travel to and from it.
    let valueButton = UIButton(type: .custom)
    private let field = UITextField()
    var isTyping: Bool { !field.isHidden }
    private weak var valueRow: UIStackView?
    private weak var typingPill: UIView?
    private var onDraftChanged: ((String?) -> Void)?
    private var typingConstraints: [NSLayoutConstraint] = []
    private var fieldMinimumWidth: NSLayoutConstraint!

    let unitLabel = UILabel()
    private let incrementsStack = UIStackView()
    /// Always-visible increments; they scroll sideways when the header is tight.
    private let incrementsScroll = UIScrollView()
    let plateButton = UIButton(type: .system)
    private weak var header: UIView?

    /// False makes the value pill and increments inert, leaving the ruler.
    var headerEnabled = true {
        didSet {
            header?.isUserInteractionEnabled = headerEnabled
            incrementsScroll.isHidden = !headerEnabled
            updatePlateButton()
        }
    }

    var showsPlates = false {
        didSet { updatePlateButton() }
    }

    private func updatePlateButton() {
        plateButton.isHidden = !showsPlates || !headerEnabled
    }

    private static let valueFont: UIFont = {
        let base = UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 20) } ?? base
    }()

    init(unit: FitnessRulerUnit, topRadius: CGFloat, bottomRadius: CGFloat) {
        self.unit = unit
        ruler = SetRulerTapeView(unit: unit)
        super.init(frame: .zero)
        backgroundColor = .fitnessRulerBackground
        cornerRadii = (topRadius, bottomRadius)

        var buttonConfiguration = UIButton.Configuration.plain()
        buttonConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)
        buttonConfiguration.background.backgroundColor = UIColor.fitnessRulerAccent.withAlphaComponent(0.1)
        buttonConfiguration.background.cornerRadius = 12
        valueButton.configuration = buttonConfiguration
        // The value never truncates; the increment chips scroll instead.
        valueButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        valueButton.addAction(UIAction { [weak self] _ in self?.onTypingRequested?() }, for: .touchUpInside)
        valueButton.accessibilityLabel = unit.isWeight ? AppLanguage.text("Edit weight") : AppLanguage.text("Edit reps")

        field.font = Self.valueFont
        field.textColor = .fitnessRulerAccent
        field.tintColor = .fitnessRulerAccent
        field.keyboardType = unit.isWeight ? .decimalPad : .numberPad
        field.backgroundColor = UIColor.fitnessRulerAccent.withAlphaComponent(0.1)
        field.layer.cornerRadius = 12
        field.layer.cornerCurve = .continuous
        field.textAlignment = .center
        field.isHidden = true
        field.delegate = self
        field.addTarget(self, action: #selector(typedTextChanged), for: .editingChanged)
        field.accessibilityLabel = unit.accessibilityName
        // No bar background: the glass buttons float over the page above the keyboard.
        let bar = shortcutBar
        bar.backgroundColor = .clear
        bar.tintColor = .fitnessRulerAccent
        shortcutScroll.showsHorizontalScrollIndicator = false
        let shortcutsRow = UIStackView()
        shortcutsRow.axis = .horizontal
        shortcutsRow.spacing = 4
        shortcutsRow.alignment = .center
        var shortcutStyle = UIButton.Configuration.glassOrGray()
        shortcutStyle.baseForegroundColor = .label
        shortcutStyle.cornerStyle = .capsule
        shortcutStyle.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 9, bottom: 10, trailing: 9)
        shortcutStyle.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
            return attributes
        }
        if unit.isWeight {
            var configuration = shortcutStyle
            configuration.image = UIImage(systemName: "clock", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            configuration.imagePadding = 4
            configuration.contentInsets.leading = 5
            configuration.contentInsets.trailing = 5
            recentButton.configuration = configuration
            recentButton.isHidden = true
            recentButton.setContentCompressionResistancePriority(.required, for: .horizontal)
            recentButton.addAction(UIAction { [weak self] _ in
                guard let self, let recentWeight else { return }
                self.applyShortcut(recentWeight)
            }, for: .touchUpInside)
            shortcutsRow.addArrangedSubview(recentButton)
        }
        let shortcuts: [Double] = unit.isWeight ? (unit == .kilograms ? [1.25, 2.5, 5, 10, 20] : [2.5, 5, 10, 25, 45]) : [6, 8, 10, 12, 15]
        for shortcut in shortcuts {
            let number = FitnessRulerUnit.numberString(shortcut)
            let title = unit.isWeight ? "+\(number)" : number
            let action = UIAction { [weak self] _ in
                guard let self else { return }
                let typed = Double(self.field.text?.replacingOccurrences(of: ",", with: ".") ?? "") ?? self.value
                let next = unit.isWeight ? typed + shortcut : shortcut
                self.applyShortcut(next)
            }
            var configuration = shortcutStyle
            configuration.title = title
            let item = UIButton(configuration: configuration, primaryAction: action)
            item.accessibilityLabel = unit.isWeight ? "Add \(number) \(unit.symbol)" : "Set \(number) reps"
            // One line, never squeezed into "+2.\n5".
            item.setContentCompressionResistancePriority(.required, for: .horizontal)
            item.setContentHuggingPriority(.required, for: .horizontal)
            shortcutsRow.addArrangedSubview(item)
        }
        var doneStyle: UIButton.Configuration
        if #available(iOS 26.0, *) { doneStyle = .prominentGlass() } else { doneStyle = .filled() }
        doneStyle.baseBackgroundColor = .tintColor
        doneStyle.baseForegroundColor = .white
        doneStyle.cornerStyle = .capsule
        doneStyle.contentInsets = shortcutStyle.contentInsets
        doneStyle.titleTextAttributesTransformer = shortcutStyle.titleTextAttributesTransformer
        doneStyle.title = AppLanguage.text("Done")
        let done = UIButton(configuration: doneStyle, primaryAction: UIAction { [weak self] _ in self?.doneTyping() })
        done.setContentCompressionResistancePriority(.required, for: .horizontal)
        done.setContentHuggingPriority(.required, for: .horizontal)
        let accessoryRow = UIStackView(arrangedSubviews: [shortcutScroll, done])
        accessoryRow.spacing = 4
        accessoryRow.alignment = .center
        accessoryRow.translatesAutoresizingMaskIntoConstraints = false
        shortcutsRow.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(accessoryRow)
        shortcutScroll.addSubview(shortcutsRow)
        NSLayoutConstraint.activate([
            accessoryRow.leadingAnchor.constraint(equalTo: bar.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            accessoryRow.trailingAnchor.constraint(equalTo: bar.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            accessoryRow.topAnchor.constraint(equalTo: bar.topAnchor, constant: 4),
            accessoryRow.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -4),
            shortcutScroll.heightAnchor.constraint(equalTo: accessoryRow.heightAnchor),
            shortcutsRow.leadingAnchor.constraint(equalTo: shortcutScroll.contentLayoutGuide.leadingAnchor),
            shortcutsRow.trailingAnchor.constraint(equalTo: shortcutScroll.contentLayoutGuide.trailingAnchor),
            shortcutsRow.topAnchor.constraint(equalTo: shortcutScroll.contentLayoutGuide.topAnchor),
            shortcutsRow.bottomAnchor.constraint(equalTo: shortcutScroll.contentLayoutGuide.bottomAnchor),
            shortcutsRow.heightAnchor.constraint(equalTo: shortcutScroll.frameLayoutGuide.heightAnchor),
        ])
        unitLabel.text = unit.symbol
        unitLabel.font = Self.valueFont
        unitLabel.textColor = .secondaryLabel

        let valueRow = UIStackView(arrangedSubviews: [valueButton, field, unitLabel])
        self.valueRow = valueRow
        valueRow.axis = .horizontal
        valueRow.spacing = 6
        valueRow.alignment = .center

        incrementsStack.axis = .horizontal
        incrementsStack.spacing = 4
        // Keep chips at their label width so "+10" / "+2.5" never wrap into
        // tall circles when the header is tight.
        incrementsStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        incrementsStack.setContentHuggingPriority(.required, for: .horizontal)
        for increment in shortcuts {
            let number = FitnessRulerUnit.numberString(increment)
            let label = unit.isWeight ? "+\(number)" : number
            var configuration = UIButton.Configuration.filled()
            var title = AttributedString(label)
            title.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
            configuration.attributedTitle = title
            configuration.baseBackgroundColor = .tertiarySystemFill
            configuration.baseForegroundColor = .label
            configuration.cornerStyle = .capsule
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 5, bottom: 0, trailing: 5)
            configuration.titleLineBreakMode = .byClipping
            let button = UIButton(configuration: configuration)
            button.accessibilityLabel = unit.isWeight ? "Add \(number) \(unit.symbol)" : "Set \(number) reps"
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.heightAnchor.constraint(equalToConstant: 34).isActive = true
            // Single digits (6, 8, +5) as wide as the two-digit chips.
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.finishTyping()
                let before = self.value
                self.commit(unit.isWeight ? min(unit.maximum, self.value + increment) : increment, animated: true, ticking: true)
                // Already at the limit: a heavy bump, as when a scrub hits the end.
                if self.value == before { UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 0.8) }
            }, for: .touchUpInside)
            incrementsStack.addArrangedSubview(button)
        }

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [valueRow, spacer])
        if unit.isWeight {
            var style = UIButton.Configuration.glassOrGray()
            // Icon only, so the increments always fit beside it.
            style.image = UIImage(named: "SetPlates")
            style.buttonSize = .small
            style.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
            style.cornerStyle = .capsule
            style.baseForegroundColor = .label
            plateButton.configuration = style
            plateButton.accessibilityIdentifier = "set.weight.plates"
            plateButton.accessibilityLabel = AppLanguage.text("Plates")
            plateButton.heightAnchor.constraint(equalToConstant: 34).isActive = true
            plateButton.isHidden = true
            header.addArrangedSubview(plateButton)
        }
        incrementsScroll.showsHorizontalScrollIndicator = false
        incrementsScroll.alwaysBounceHorizontal = false
        incrementsScroll.clipsToBounds = true
        incrementsStack.translatesAutoresizingMaskIntoConstraints = false
        incrementsScroll.addSubview(incrementsStack)
        let fullWidth = incrementsScroll.widthAnchor.constraint(equalTo: incrementsStack.widthAnchor)
        fullWidth.priority = UILayoutPriority(740)
        NSLayoutConstraint.activate([
            incrementsStack.leadingAnchor.constraint(equalTo: incrementsScroll.contentLayoutGuide.leadingAnchor),
            incrementsStack.trailingAnchor.constraint(equalTo: incrementsScroll.contentLayoutGuide.trailingAnchor),
            incrementsStack.topAnchor.constraint(equalTo: incrementsScroll.contentLayoutGuide.topAnchor),
            incrementsStack.bottomAnchor.constraint(equalTo: incrementsScroll.contentLayoutGuide.bottomAnchor),
            incrementsStack.heightAnchor.constraint(equalTo: incrementsScroll.frameLayoutGuide.heightAnchor),
            incrementsScroll.heightAnchor.constraint(equalToConstant: 34),
            fullWidth,
        ])
        incrementsScroll.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        header.addArrangedSubview(incrementsScroll)
        header.axis = .horizontal
        header.spacing = 4
        header.alignment = .center
        header.translatesAutoresizingMaskIntoConstraints = false
        addSubview(header)
        self.header = header

        ruler.translatesAutoresizingMaskIntoConstraints = false
        ruler.onChange = { [weak self] value in
            guard let self else { return }
            self.value = value
            self.refreshLabel()
            self.onValueChanged?(value)
        }
        ruler.onEmphasis = { [weak self] emphasis in self?.pop(emphasis) }
        addSubview(ruler)

        fieldMinimumWidth = field.widthAnchor.constraint(greaterThanOrEqualToConstant: 72)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            header.heightAnchor.constraint(equalToConstant: 44),
            valueButton.heightAnchor.constraint(equalToConstant: 34),
            field.heightAnchor.constraint(equalToConstant: 34),
            fieldMinimumWidth,
            // The scrub tape under the header, its whole strip draggable.
            ruler.topAnchor.constraint(equalTo: header.bottomAnchor),
            ruler.leadingAnchor.constraint(equalTo: leadingAnchor),
            ruler.trailingAnchor.constraint(equalTo: trailingAnchor),
            ruler.heightAnchor.constraint(equalToConstant: SetRulerTapeView.height),
            ruler.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }

    private var cornerRadii: (top: CGFloat, bottom: CGFloat) = (0, 0)

    override func layoutSubviews() {
        super.layoutSubviews()
        // SGym's UnevenRoundedRectangle: one radius on top, another on the bottom.
        let mask = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
        mask.frame = bounds
        mask.path = UnevenRoundedView.path(in: bounds, top: cornerRadii.top, bottom: cornerRadii.bottom)
        layer.mask = mask
    }

    func setValue(_ value: Double, animated: Bool, feedback: Bool = true, ticking: Bool = false) {
        self.value = value
        ruler.setValue(value, animated: animated, feedback: feedback, ticking: ticking)
        refreshLabel()
    }

    /// `ticking`: the tape plays a haptic for each tick it rolls past, as if
    /// it had been dragged there (the +weight and rep chips).
    private func commit(_ value: Double, animated: Bool, ticking: Bool = false) {
        let clamped = min(unit.maximum, max(unit == .reps ? 1 : 0, value))
        setValue(unit == .reps ? clamped.rounded() : clamped, animated: animated, ticking: ticking)
        onValueChanged?(self.value)
    }

    private var accent: UIColor = .fitnessRulerAccent

    func setAccent(_ color: UIColor?) {
        accent = color ?? .fitnessRulerAccent
        ruler.customAccent = color
        valueButton.configuration?.background.backgroundColor = accent.withAlphaComponent(0.1)
        field.textColor = accent
        field.tintColor = accent
        shortcutBar.tintColor = accent
        field.backgroundColor = typingPill == nil ? accent.withAlphaComponent(0.1) : .clear
        refreshLabel()
    }

    /// A round number or landmark gives the value a little pop, as in the
    /// hold-and-drag scrub bubble.
    private func pop(_ emphasis: SetValueScrub.Emphasis) {
        guard emphasis > .tick, !UIAccessibility.isReduceMotionEnabled, !valueButton.isHidden else { return }
        let scale: CGFloat = emphasis == .landmark ? 1.16 : 1.07
        valueButton.transform = CGAffineTransform(scaleX: scale, y: scale)
        UIView.animate(springDuration: 0.4, bounce: 0.45, initialSpringVelocity: 0, delay: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.valueButton.transform = .identity
        }
    }

    private func refreshLabel() {
        var title = AttributedString(FitnessRulerUnit.numberString(value))
        title.font = Self.valueFont
        title.foregroundColor = accent
        valueButton.configuration?.attributedTitle = title
        accessibilityValue = unit.valueString(value)
    }

    func startTyping(replacing pill: UIView? = nil, onDraftChanged: ((String?) -> Void)? = nil,
                     onShortcutBarChanged: ((UIView, Bool) -> Void)? = nil) {
        guard !field.isFirstResponder else { return }
        shortcutScroll.setContentOffset(.zero, animated: false)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
        // The collapsed row hosts the same number editor in its value pill,
        // so opening the keyboard never needs to reveal the ruler cards.
        if let pill, let host = pill.superview {
            valueRow?.removeArrangedSubview(field)
            field.removeFromSuperview()
            fieldMinimumWidth.isActive = false
            field.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(field)
            typingConstraints = [
                field.leadingAnchor.constraint(equalTo: pill.leadingAnchor),
                field.trailingAnchor.constraint(equalTo: pill.trailingAnchor),
                field.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            ]
            NSLayoutConstraint.activate(typingConstraints)
            typingPill = pill
            field.backgroundColor = .clear
            self.onDraftChanged = onDraftChanged
            pill.alpha = 0
        }
        field.text = FitnessRulerUnit.numberString(value)
        // The field takes the pill's own width, so focusing it doesn't
        // grow the pill; it only widens if the typed number needs room.
        if typingPill == nil { fieldMinimumWidth.constant = max(44, valueButton.bounds.width) }
        valueButton.isHidden = true
        field.isHidden = false
        self.onShortcutBarChanged = onShortcutBarChanged
        field.inputAccessoryView = onShortcutBarChanged == nil ? shortcutBar : nil
        field.becomeFirstResponder()
        if field.isFirstResponder { onShortcutBarChanged?(shortcutBar, true) }
        typedTextChanged()
    }

    @objc private func typedTextChanged() {
        onDraftChanged?(field.text ?? "")
    }

    private func applyShortcut(_ value: Double) {
        field.text = FitnessRulerUnit.numberString(min(unit.maximum, max(0, value)))
        typedTextChanged()
        // Keep the edit in the field until Done.
        let end = field.endOfDocument
        field.selectedTextRange = field.textRange(from: end, to: end)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
    }

    @objc private func doneTyping() {
        finishTyping()
    }

    func finishTyping() {
        guard !field.isHidden else { return }
        if field.isFirstResponder { field.resignFirstResponder() }
        applyTyped()
    }

    private func applyTyped() {
        guard !field.isHidden else { return }
        let text = field.text?.replacingOccurrences(of: ",", with: ".") ?? ""
        if let typed = Double(text), typed >= 0 {
            commit(typed, animated: true)
        }
        field.isHidden = true
        valueButton.isHidden = false
        if let typingPill {
            NSLayoutConstraint.deactivate(typingConstraints)
            typingConstraints = []
            field.removeFromSuperview()
            valueRow?.insertArrangedSubview(field, at: 1)
            fieldMinimumWidth.isActive = true
            typingPill.alpha = 1
            self.typingPill = nil
            field.backgroundColor = accent.withAlphaComponent(0.1)
        }
        onDraftChanged?(nil)
        onDraftChanged = nil
        onShortcutBarChanged?(shortcutBar, false)
        onShortcutBarChanged = nil
        onTypingEnded?()
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        textField.selectedTextRange = textField.textRange(from: textField.beginningOfDocument, to: textField.endOfDocument)
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        applyTyped()
    }
}


/// The expanded set's ruler: the hold-and-drag scrubber's tape in place.
/// Drag sideways one step per 16 pt (right raises), move up or down while
/// dragging to change the step, hold at a screen edge to keep stepping,
/// with the scrubber's haptics, lane tag and tick wake.
final class SetRulerTapeView: UIView {
    static let height: CGFloat = 62

    var onChange: ((Double) -> Void)?
    var onEmphasis: ((SetValueScrub.Emphasis) -> Void)?
    var onScrubEnded: (() -> Void)?
    var isScrubbing: Bool { scrubber?.isScrubbing ?? false }
    var customAccent: UIColor? {
        didSet { tape.accent = customAccent ?? .fitnessRulerAccent }
    }
    var previousValue: Int? { didSet { updateMarks() } }
    var recentValues: [Int] = [] { didSet { updateMarks() } }
    var bestEverValues: [Int] = [] { didSet { updateMarks() } }

    private let kind: SetValueScrub.Kind
    private let tape = SetValueScrubRuler()
    private var scrubber: SetValueScrubber?
    private(set) var value: Double = 0
    private var minimum: Double { SetValueScrub.minimum(kind) }
    private var maximum: Double { SetValueScrub.maximum(kind) }

    convenience init(unit: FitnessRulerUnit) {
        self.init(kind: unit == .reps ? .reps : unit == .pounds ? .pounds : .kilograms,
                  accessibilityName: unit.accessibilityName)
    }

    /// Any scrub kind: a timed set's effort, quality (`.percent`) or distance
    /// (`.miles`) scrubs on the same tape as reps and weight.
    init(kind: SetValueScrub.Kind, accessibilityName: String) {
        self.kind = kind
        super.init(frame: .zero)
        tape.kind = kind
        tape.showsLabels = true
        addSubview(tape)
        let scrubber = SetValueScrubber(host: self, lifting: nil, allowsHold: true,
                                        kind: { [kind] in kind }, value: { [weak self] in self?.value ?? 0 })
        scrubber.recordsLessonUsage = false
        scrubber.inlineRuler = tape
        scrubber.onChange = { [weak self] value, _ in
            guard let self else { return }
            self.value = value
            self.onChange?(value)
        }
        scrubber.onEmphasis = { [weak self] in self?.onEmphasis?($0) }
        tape.onGlideTick = { [weak self] tick in self?.glideTick(tick) }
        scrubber.onEnd = { [weak self] in self?.onScrubEnded?() }
        self.scrubber = scrubber
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        isAccessibilityElement = true
        accessibilityLabel = accessibilityName
        accessibilityHint = AppLanguage.text("Drag sideways to adjust. Move up or down while dragging to change the step.")
        accessibilityTraits = .adjustable
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The same tape as the scrub bubble, inset like it.
        tape.frame = bounds.insetBy(dx: 12, dy: 0)
    }

    /// `feedback: false` moves without lighting the passed ticks.
    /// An animated change scrolls the tape to the value; a drag still follows the finger.
    func setValue(_ value: Double, animated: Bool = true, feedback: Bool = true, ticking: Bool = false) {
        let value = min(maximum, max(minimum, value))
        self.value = value
        tape.move(to: value, value: value, marking: animated && feedback && window != nil, animated: animated, ticking: ticking)
        let shown = SetValueScrub.display(value, kind: kind)
        accessibilityValue = "\(shown.value) \(shown.unit)"
    }

    private let tickFeedback = UISelectionFeedbackGenerator()
    private let roundFeedback = UIImpactFeedbackGenerator(style: .medium)
    private let landmarkFeedback = UIImpactFeedbackGenerator(style: .rigid)
    private var lastGlideTick: CFTimeInterval = 0

    /// A chip's scroll passing a tick: the same haptics as scrubbing past it.
    private func glideTick(_ tick: Double) {
        let now = CACurrentMediaTime()
        let emphasis = SetValueScrub.emphasis(of: tick, kind: kind)
        switch emphasis {
        case .landmark:
            landmarkFeedback.impactOccurred(intensity: 1)
            landmarkFeedback.prepare()
        case .round:
            roundFeedback.impactOccurred(intensity: 0.75)
            roundFeedback.prepare()
        case .tick:
            // Rapid ticks blur into a buzz; space them a little.
            guard now - lastGlideTick > 0.03 else { return }
            tickFeedback.selectionChanged()
            tickFeedback.prepare()
        }
        lastGlideTick = now
        if emphasis > .tick { onEmphasis?(emphasis) }
    }

    /// Tapping the tape picks the value there: a history mark or number
    /// when the tap is close to one, otherwise the nearest tick.
    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard tap.state == .ended, scrubber?.isScrubbing != true else { return }
        let x = tap.location(in: tape).x
        let step = tape.step
        let perPoint = step / Double(SetValueScrubRuler.spacing)
        let tapped = value + Double(x - tape.bounds.midX) * perPoint
        func distance(_ candidate: Double) -> CGFloat { CGFloat(abs(candidate - tapped) / perPoint) }
        var next = (tapped / step).rounded() * step
        if let mark = tape.marks.keys.min(by: { distance($0) < distance($1) }), distance(mark) <= 12 {
            next = mark
        } else {
            // Labeled ticks are every five steps; prefer one near the tap.
            let labeled = (tapped / (step * 5)).rounded() * step * 5
            if distance(labeled) <= 14 { next = labeled }
        }
        next = min(maximum, max(minimum, (next * 1000).rounded() / 1000))
        guard next != value else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        setValue(next)
        onChange?(next)
    }

    private func updateMarks() {
        var marks: [Double: SetValueScrubRuler.Mark] = [:]
        for recent in recentValues + [previousValue].compactMap({ $0 }) { marks[Double(recent)] = .recent }
        for best in bestEverValues { marks[Double(best)] = .best }
        tape.marks = marks
    }

    override func accessibilityIncrement() { adjust(up: true) }
    override func accessibilityDecrement() { adjust(up: false) }

    private func adjust(up: Bool) {
        let next = SetValueScrub(kind: kind, value: value).stepped(from: value, up: up)
        setValue(next)
        onChange?(next)
    }
}
