import SwiftUI
import UIKit

// UIKit card layout adapted from FastGym; reuses SGym's ruler mechanics.
final class NativeWorkoutRulerCard: UIView, UITextFieldDelegate {
    var onValueChanged: ((Double) -> Void)?
    var onInteractionChanged: ((Bool) -> Void)?
    var onReplayRecord: (() -> Void)?
    private let recordButton = UIButton(type: .system)
    private var rulerActive = false
    var isInteracting: Bool { rulerActive || field.isFirstResponder }

    let ruler: FitnessValueRulerView
    private let unit: FitnessRulerUnit
    private var value: Double = 0

    /// The value pill; the set row's summary values travel to and from it.
    let valueButton = UIButton(type: .custom)
    private let field = UITextField()
    let unitLabel = UILabel()
    private let incrementsStack = UIStackView()
    private let moreButton = UIButton(type: .system)
    private var showsIncrements = false
    private var hasRecord = false

    private static let valueFont: UIFont = {
        let base = UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 20) } ?? base
    }()

    init(unit: FitnessRulerUnit, topRadius: CGFloat, bottomRadius: CGFloat) {
        self.unit = unit
        ruler = FitnessValueRulerView(unit: unit)
        super.init(frame: .zero)
        backgroundColor = .fitnessRulerBackground
        cornerRadii = (topRadius, bottomRadius)

        var buttonConfiguration = UIButton.Configuration.plain()
        buttonConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)
        buttonConfiguration.background.backgroundColor = UIColor.fitnessRulerAccent.withAlphaComponent(0.1)
        buttonConfiguration.background.cornerRadius = 12
        valueButton.configuration = buttonConfiguration
        // Prefer shrinking the value pill over the increment chips when the
        // header is narrow (otherwise "+10" wraps inside a circle).
        valueButton.setContentCompressionResistancePriority(UILayoutPriority(749), for: .horizontal)
        valueButton.addAction(UIAction { [weak self] _ in self?.startTyping() }, for: .touchUpInside)
        valueButton.accessibilityLabel = unit == .pounds ? "Edit weight" : "Edit reps"

        field.font = Self.valueFont
        field.textColor = .fitnessRulerAccent
        field.tintColor = .fitnessRulerAccent
        field.keyboardType = unit == .pounds ? .decimalPad : .numberPad
        field.backgroundColor = UIColor.fitnessRulerAccent.withAlphaComponent(0.1)
        field.layer.cornerRadius = 12
        field.layer.cornerCurve = .continuous
        field.textAlignment = .center
        field.isHidden = true
        field.delegate = self
        field.accessibilityLabel = unit == .pounds ? "Weight in pounds" : "Repetitions"
        let accessory = KeyboardAccessoryHostView()
        let input = Binding<String>(get: { [weak self] in self?.field.text ?? "" },
                                    set: { [weak self] in self?.field.text = $0 })
        accessory.configure(rootView: KeyboardAccessory(
            focusedKind: unit == .pounds ? .weight : .reps,
            prRepsSuggestion: nil, recentWeightSuggestion: nil,
            dismiss: { [weak self] in self?.finishTyping() },
            onValueApplied: { [weak self] in
                guard let field = self?.field else { return }
                field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
            }, weight: unit == .pounds ? input : .constant(""), reps: unit == .reps ? input : .constant("")))
        accessory.frame.size.height = KeyboardAccessoryHostView.height
        field.inputAccessoryView = accessory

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
                let label = "+\(FitnessRulerUnit.numberString(increment))"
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
                button.accessibilityLabel = "Add \(FitnessRulerUnit.numberString(increment)) pounds"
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
        recordButton.setImage(UIImage(systemName: "trophy.fill"), for: .normal)
        recordButton.tintColor = .systemIndigo
        recordButton.accessibilityLabel = "Replay personal record"
        recordButton.isHidden = true
        recordButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        recordButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        recordButton.addAction(UIAction { [weak self] _ in self?.onReplayRecord?() }, for: .touchUpInside)
        let header = UIStackView(arrangedSubviews: [valueRow, spacer, recordButton, incrementsStack, moreButton])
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
        ruler.onInteractionChanged = { [weak self] active in
            self?.rulerActive = active
            self?.onInteractionChanged?(active)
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
        mask.path = NativeWorkoutSetRow.roundedPath(in: bounds, top: cornerRadii.top, bottom: cornerRadii.bottom)
        layer.mask = mask
    }

    func setRecordVisible(_ visible: Bool) {
        hasRecord = visible
        recordButton.isHidden = !visible || showsIncrements
    }

    func setValue(_ value: Double, animated: Bool) {
        guard field.isHidden else { return }
        self.value = value
        ruler.setValue(value)
        refreshLabel()
    }

    private func commit(_ value: Double, animated: Bool) {
        let clamped = min(unit.maximum, max(unit == .reps ? 1 : 0, value))
        setValue(unit == .reps ? clamped.rounded() : clamped, animated: animated)
        onValueChanged?(self.value)
    }

    private var accent: UIColor = .fitnessRulerAccent

    func setAccent(_ color: UIColor?) {
        accent = color ?? .fitnessRulerAccent
        ruler.customAccent = color
        valueButton.configuration?.background.backgroundColor = accent.withAlphaComponent(0.1)
        field.textColor = accent
        field.tintColor = accent
        field.backgroundColor = accent.withAlphaComponent(0.1)
        refreshLabel()
    }

    private func refreshLabel() {
        var title = AttributedString(FitnessRulerUnit.numberString(value))
        title.font = Self.valueFont
        title.foregroundColor = accent
        valueButton.configuration?.attributedTitle = title
        accessibilityValue = unit.valueString(value)
    }

    private func toggleIncrements() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
        showsIncrements.toggle()
        recordButton.isHidden = !hasRecord || showsIncrements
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
        field.text = FitnessRulerUnit.numberString(value)
        valueButton.isHidden = true
        field.isHidden = false
        field.becomeFirstResponder()
        onInteractionChanged?(true)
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
        field.isHidden = true
        valueButton.isHidden = false
        if let typed = Double(text), typed.isFinite {
            commit(typed, animated: false)
        }
        onInteractionChanged?(false)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        textField.selectedTextRange = textField.textRange(from: textField.beginningOfDocument, to: textField.endOfDocument)
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        applyTyped()
    }
}
