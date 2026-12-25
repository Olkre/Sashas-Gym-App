// Reused from ios/FastGym/RulerSetComposer.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// Weight and reps rulers for strength sets, ported from SGym's
/// `RepsRulerPicker` and `WeightRulerPicker`: a value header over a
/// scrubbing ruler. Tap the value to type it; the weight card's ellipsis
/// shows quick increments.
final class FWRulerSetComposer: UIView {
    var onChange: (() -> Void)?

    private(set) var weight: Double = 100
    private(set) var reps: Int = 8

    private let repsCard: FWRulerCard
    private let weightCard: FWRulerCard
    /// Completed sets, newest first. Drives the recent and best markers.
    private var history: [(weight: Double, reps: Int)] = []

    override init(frame: CGRect) {
        // Inner seams match the set header above; the last card closes the
        // editor with the header's outer radius.
        repsCard = FWRulerCard(unit: .reps, topRadius: FWSetRowView.innerRadius, bottomRadius: FWSetRowView.innerRadius)
        weightCard = FWRulerCard(unit: .pounds, topRadius: FWSetRowView.innerRadius, bottomRadius: FWSetRowView.outerRadius)
        super.init(frame: frame)
        let stack = UIStackView(arrangedSubviews: [repsCard, weightCard])
        stack.axis = .vertical
        stack.spacing = FWSetRowView.rulerGap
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
        weightCard.onValueChanged = { [weak self] value in
            guard let self, value != self.weight else { return }
            self.weight = value
            self.updateRepsMarkers()
            self.onChange?()
        }
        repsCard.setValue(Double(reps), animated: false)
        weightCard.setValue(weight, animated: false)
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
    func set(weight: Double, reps: Int, animated: Bool = false, notify: Bool = true) {
        let weight = min(FWFitnessRulerUnit.pounds.maximum, max(0, weight))
        let reps = min(Int(FWFitnessRulerUnit.reps.maximum), max(1, reps))
        let changed = weight != self.weight || reps != self.reps
        self.weight = weight
        self.reps = reps
        weightCard.setValue(weight, animated: animated)
        repsCard.setValue(Double(reps), animated: animated)
        updateRepsMarkers()
        if changed, notify { onChange?() }
    }

    /// Feeds the clock (recent) and trophy (best) markers from earlier sessions.
    func setHistory(_ sessions: [FWHistorySession]) {
        let newestFirst = sessions.sorted { $0.date > $1.date }
        history = newestFirst.flatMap { session in
            session.sets
                .filter { $0.kind == "strength" && $0.reps > 0 }
                .map { (weight: $0.weight, reps: Int($0.reps.rounded())) }
        }
        let recent = Set(history.prefix(3).map { Int($0.weight.rounded()) })
        weightCard.ruler.recentValues = recent.sorted()
        if let best = history.map(\.weight).max(), best > 0 {
            weightCard.ruler.bestEverValues = [Int(best.rounded())]
        } else {
            weightCard.ruler.bestEverValues = []
        }
        updateRepsMarkers()
    }

    /// Reps markers depend on the selected weight, as in SGym.
    private func updateRepsMarkers() {
        let atWeight = history.filter { abs($0.weight - weight) < 0.001 }
        repsCard.ruler.previousValue = atWeight.first?.reps
        repsCard.ruler.bestEverValues = atWeight.map(\.reps).max().map { [$0] } ?? []
    }


    /// The value pills, which the set row's summary values travel to and from.
    var valueViews: (reps: UIView, weight: UIView) { (repsCard.valueButton, weightCard.valueButton) }
    /// The weight card's "lb", which the summary's "lb" travels with.
    var weightUnitView: UIView { weightCard.unitLabel }

    enum Value { case reps, weight }

    func beginTyping(_ value: Value) {
        switch value {
        case .reps: repsCard.startTyping()
        case .weight: weightCard.startTyping()
        }
    }

    func endEditing() {
        repsCard.finishTyping()
        weightCard.finishTyping()
    }
}

private final class FWRulerCard: UIView, UITextFieldDelegate {
    var onValueChanged: ((Double) -> Void)?

    let ruler: FWFitnessValueRulerView
    private let unit: FWFitnessRulerUnit
    private var value: Double = 0

    /// The value pill; the set row's summary values travel to and from it.
    let valueButton = UIButton(type: .custom)
    private let field = UITextField()
    let unitLabel = UILabel()
    private let incrementsStack = UIStackView()
    private let moreButton = UIButton(type: .system)
    private var showsIncrements = false

    private static let valueFont: UIFont = {
        let base = UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 20) } ?? base
    }()

    init(unit: FWFitnessRulerUnit, topRadius: CGFloat, bottomRadius: CGFloat) {
        self.unit = unit
        ruler = FWFitnessValueRulerView(unit: unit)
        super.init(frame: .zero)
        backgroundColor = .fwFitnessRulerBackground
        cornerRadii = (topRadius, bottomRadius)

        var buttonConfiguration = UIButton.Configuration.plain()
        buttonConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)
        buttonConfiguration.background.backgroundColor = UIColor.fwFitnessRulerAccent.withAlphaComponent(0.1)
        buttonConfiguration.background.cornerRadius = 12
        valueButton.configuration = buttonConfiguration
        // Prefer shrinking the value pill over the increment chips when the
        // header is narrow (otherwise "+10" wraps inside a circle).
        valueButton.setContentCompressionResistancePriority(UILayoutPriority(749), for: .horizontal)
        valueButton.addAction(UIAction { [weak self] _ in self?.startTyping() }, for: .touchUpInside)
        valueButton.accessibilityLabel = unit == .pounds ? "Edit weight" : "Edit reps"

        field.font = Self.valueFont
        field.textColor = .fwFitnessRulerAccent
        field.tintColor = .fwFitnessRulerAccent
        field.keyboardType = unit == .pounds ? .decimalPad : .numberPad
        field.backgroundColor = UIColor.fwFitnessRulerAccent.withAlphaComponent(0.1)
        field.layer.cornerRadius = 12
        field.layer.cornerCurve = .continuous
        field.textAlignment = .center
        field.isHidden = true
        field.delegate = self
        field.accessibilityLabel = unit == .pounds ? "Weight in pounds" : "Repetitions"
        let bar = UIInputView(frame: CGRect(x: 0, y: 0, width: 0, height: 44), inputViewStyle: .keyboard)
        let shortcutsRow = UIStackView()
        shortcutsRow.axis = .horizontal
        shortcutsRow.spacing = 4
        shortcutsRow.distribution = .fillEqually
        shortcutsRow.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(shortcutsRow)
        NSLayoutConstraint.activate([
            shortcutsRow.leadingAnchor.constraint(equalTo: bar.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            shortcutsRow.trailingAnchor.constraint(equalTo: bar.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            shortcutsRow.topAnchor.constraint(equalTo: bar.topAnchor),
            shortcutsRow.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
        ])
        var shortcutStyle = UIButton.Configuration.filled()
        shortcutStyle.baseBackgroundColor = .tertiarySystemFill
        shortcutStyle.baseForegroundColor = .label
        shortcutStyle.cornerStyle = .capsule
        shortcutStyle.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
        shortcutStyle.background.backgroundInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)
        shortcutStyle.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
            return attributes
        }
        let shortcuts: [Double] = unit == .pounds ? ([2.5, 5, 10, 25, 45]) : [6, 8, 10, 12, 15]
        for shortcut in shortcuts {
            let number = FWFitnessRulerUnit.numberString(shortcut)
            let title = unit == .pounds ? "+\(number)" : number
            let action = UIAction { [weak self] _ in
                guard let self else { return }
                let typed = Double(self.field.text?.replacingOccurrences(of: ",", with: ".") ?? "") ?? self.value
                let next = unit == .pounds ? typed + shortcut : shortcut
                self.field.text = FWFitnessRulerUnit.numberString(min(unit.maximum, max(0, next)))
                // Keep editing until Done, including when this is a suggested set.
                let end = self.field.endOfDocument
                self.field.selectedTextRange = self.field.textRange(from: end, to: end)
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
            }
            var configuration = shortcutStyle
            configuration.title = title
            let item = UIButton(configuration: configuration, primaryAction: action)
            item.accessibilityLabel = unit == .pounds ? "Add \(number) pounds" : "Set \(number) reps"
            shortcutsRow.addArrangedSubview(item)
        }
        var doneStyle = shortcutStyle
        doneStyle.title = "Done"
        doneStyle.baseForegroundColor = .tintColor
        let done = UIButton(configuration: doneStyle, primaryAction: UIAction { [weak self] _ in self?.doneTyping() })
        shortcutsRow.addArrangedSubview(done)
        field.inputAccessoryView = bar

        unitLabel.text = unit == .pounds ? "lb" : "reps"
        unitLabel.font = Self.valueFont
        unitLabel.textColor = .secondaryLabel

        let valueRow = UIStackView(arrangedSubviews: [valueButton, field, unitLabel])
        valueRow.axis = .horizontal
        valueRow.spacing = 6
        valueRow.alignment = .center

        incrementsStack.axis = .horizontal
        incrementsStack.spacing = 4
        incrementsStack.isHidden = true
        // Keep chips at their label width so "+10" / "+2.5" never wrap into
        // tall circles when the header is tight.
        incrementsStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        incrementsStack.setContentHuggingPriority(.required, for: .horizontal)
        if unit == .pounds {
            for increment in [2.5, 5, 10, 25, 45] {
                let label = "+\(FWFitnessRulerUnit.numberString(increment))"
                var configuration = UIButton.Configuration.filled()
                var title = AttributedString(label)
                title.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
                configuration.attributedTitle = title
                configuration.baseBackgroundColor = .tertiarySystemFill
                configuration.baseForegroundColor = .label
                configuration.cornerStyle = .capsule
                configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)
                configuration.titleLineBreakMode = .byClipping
                let button = UIButton(configuration: configuration)
                button.accessibilityLabel = "Add \(FWFitnessRulerUnit.numberString(increment)) pounds"
                button.setContentCompressionResistancePriority(.required, for: .horizontal)
                button.setContentHuggingPriority(.required, for: .horizontal)
                button.heightAnchor.constraint(equalToConstant: 34).isActive = true
                button.addAction(UIAction { [weak self] _ in
                    guard let self else { return }
                    self.finishTyping()
                    self.commit(min(unit.maximum, self.value + increment), animated: true)
                }, for: .touchUpInside)
                incrementsStack.addArrangedSubview(button)
            }

            moreButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
            moreButton.tintColor = .label
            moreButton.accessibilityLabel = "Show weight increments"
            moreButton.addAction(UIAction { [weak self] _ in self?.toggleIncrements() }, for: .touchUpInside)
        } else {
            moreButton.isHidden = true
        }

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [valueRow, spacer, incrementsStack, moreButton])
        header.axis = .horizontal
        header.spacing = 4
        header.alignment = .center
        header.translatesAutoresizingMaskIntoConstraints = false
        addSubview(header)

        ruler.translatesAutoresizingMaskIntoConstraints = false
        ruler.onChange = { [weak self] value in
            guard let self else { return }
            self.value = value
            self.refreshLabel()
            self.onValueChanged?(value)
        }
        addSubview(ruler)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            header.heightAnchor.constraint(equalToConstant: 44),
            valueButton.heightAnchor.constraint(equalToConstant: 34),
            field.heightAnchor.constraint(equalToConstant: 34),
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 72),
            moreButton.widthAnchor.constraint(equalToConstant: 44),
            moreButton.heightAnchor.constraint(equalToConstant: 44),
            // SGym tucks the ruler 8 pt under the header.
            ruler.topAnchor.constraint(equalTo: header.bottomAnchor, constant: -8),
            ruler.leadingAnchor.constraint(equalTo: leadingAnchor),
            ruler.trailingAnchor.constraint(equalTo: trailingAnchor),
            ruler.heightAnchor.constraint(equalToConstant: 78),
            ruler.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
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
        mask.path = FWUnevenRoundedView.path(in: bounds, top: cornerRadii.top, bottom: cornerRadii.bottom)
        layer.mask = mask
    }

    func setValue(_ value: Double, animated: Bool) {
        self.value = value
        ruler.setValue(value, animated: animated)
        refreshLabel()
    }

    private func commit(_ value: Double, animated: Bool) {
        let clamped = min(unit.maximum, max(unit == .reps ? 1 : 0, value))
        setValue(unit == .reps ? clamped.rounded() : clamped, animated: animated)
        onValueChanged?(self.value)
    }

    private var accent: UIColor = .fwFitnessRulerAccent

    func setAccent(_ color: UIColor?) {
        accent = color ?? .fwFitnessRulerAccent
        ruler.customAccent = color
        valueButton.configuration?.background.backgroundColor = accent.withAlphaComponent(0.1)
        field.textColor = accent
        field.tintColor = accent
        field.backgroundColor = accent.withAlphaComponent(0.1)
        refreshLabel()
    }

    private func refreshLabel() {
        var title = AttributedString(FWFitnessRulerUnit.numberString(value))
        title.font = Self.valueFont
        title.foregroundColor = accent
        valueButton.configuration?.attributedTitle = title
        accessibilityValue = unit.valueString(value)
    }

    private func toggleIncrements() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
        showsIncrements.toggle()
        moreButton.setImage(UIImage(systemName: showsIncrements ? "xmark" : "ellipsis"), for: .normal)
        moreButton.accessibilityLabel = showsIncrements ? "Hide weight increments" : "Show weight increments"
        let animations = {
            self.incrementsStack.isHidden = !self.showsIncrements
            self.incrementsStack.alpha = self.showsIncrements ? 1 : 0
            self.unitLabel.isHidden = self.showsIncrements
            self.layoutIfNeeded()
        }
        if UIAccessibility.isReduceMotionEnabled {
            animations()
        } else {
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.95, initialSpringVelocity: 0, animations: animations)
        }
    }

    func startTyping() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
        field.text = FWFitnessRulerUnit.numberString(value)
        valueButton.isHidden = true
        field.isHidden = false
        field.becomeFirstResponder()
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
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        textField.selectedTextRange = textField.textRange(from: textField.beginningOfDocument, to: textField.endOfDocument)
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        applyTyped()
    }
}
