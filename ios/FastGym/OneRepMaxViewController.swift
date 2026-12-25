import UIKit

/// The app's 1RM math in both directions. Forward is the Epley estimate the
/// exercise chart, 1000 club and set suggestions use
/// (`HistoryChartView.estimatedOneRepMax`); the rep table solves the same
/// formula for weight. Unit-agnostic: pass and get back the same unit.
enum OneRepMax {
    static func estimate(weight: Double, reps: Double) -> Double {
        ThousandClub.estimatedOneRepMax(weight: weight, reps: reps)
    }

    /// The weight a lifter with this 1RM could move for `reps`.
    static func weight(forReps reps: Int, oneRepMax: Double) -> Double {
        guard oneRepMax > 0, reps > 0 else { return 0 }
        return reps == 1 ? oneRepMax : oneRepMax / (1 + Double(reps) / 30)
    }

    /// Nearest loadable weight: 5 lb or 2.5 kg.
    static func roundedToPlates(_ value: Double, unit: WeightUnit) -> Double {
        let step = unit == .pounds ? 5.0 : 2.5
        return (value / step).rounded() * step
    }
}

/// 1RM calculator from Profile, Coach, and the workout menu. Enter a set you've done to see your
/// estimated max and what you could lift for 1–12 reps; with 1 rep the
/// weight is your max.
final class OneRepMaxViewController: UIViewController, UITextFieldDelegate {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let weightField = UITextField()
    private let repsField = UITextField()
    private let resultValue = UILabel()
    private let resultDetail = UILabel()
    private let table = UIStackView()
    private var unit: WeightUnit { WeightUnit.current }

    init() {
        super.init(nibName: nil, bundle: nil)
        title = AppLanguage.text("1RM calculator")
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        navigationItem.largeTitleDisplayMode = .always
        if #available(iOS 26.0, *) { scroll.topEdgeEffect.style = .soft }
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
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
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
        ])

        let intro = UILabel()
        intro.text = AppLanguage.text("Enter a set you've done. Use 1 rep to start from your max.")
        intro.font = .preferredFont(forTextStyle: .subheadline)
        intro.textColor = .secondaryLabel
        intro.numberOfLines = 0
        intro.adjustsFontForContentSizeCategory = true
        stack.addArrangedSubview(intro)
        stack.setCustomSpacing(12, after: intro)

        let inputs = card()
        let fields = UIStackView(arrangedSubviews: [
            input(weightField, title: AppLanguage.text("Weight"), unit: unit.rawValue, placeholder: unit == .pounds ? "225" : "100", keyboard: .decimalPad),
            input(repsField, title: AppLanguage.text("Reps"), unit: nil, placeholder: "5", keyboard: .numberPad),
        ])
        fields.axis = .horizontal
        fields.distribution = .fillEqually
        fields.spacing = 12
        inputs.addArrangedSubview(fields)
        stack.addArrangedSubview(inputs)

        let result = card()
        let resultTitle = UILabel()
        resultTitle.text = AppLanguage.text("Estimated 1RM")
        resultTitle.font = .preferredFont(forTextStyle: .footnote).withWeight(.medium)
        resultTitle.textColor = .secondaryLabel
        resultValue.font = .rounded(48, .bold)
        resultValue.adjustsFontSizeToFitWidth = true
        resultValue.minimumScaleFactor = 0.6
        resultDetail.font = .preferredFont(forTextStyle: .footnote)
        resultDetail.textColor = .secondaryLabel
        resultDetail.numberOfLines = 0
        let resultStack = UIStackView(arrangedSubviews: [resultTitle, resultValue, resultDetail])
        resultStack.axis = .vertical
        resultStack.spacing = 2
        result.addArrangedSubview(resultStack)
        stack.addArrangedSubview(result)

        let repCard = card()
        repCard.spacing = 10
        let tableTitle = UILabel()
        tableTitle.text = AppLanguage.text("Rep maxes")
        tableTitle.font = .preferredFont(forTextStyle: .headline)
        tableTitle.accessibilityTraits = .header
        repCard.addArrangedSubview(tableTitle)
        table.axis = .vertical
        table.spacing = 0
        repCard.addArrangedSubview(table)
        stack.addArrangedSubview(repCard)

        let note = UILabel()
        note.text = String(format: AppLanguage.text("Uses the Epley formula, the same estimate as your exercise charts and the 1000 club. Rep weights are rounded to the nearest %@. Estimates are less reliable above 10 reps."), unit == .pounds ? "5 lb" : "2.5 kg")
        note.font = .preferredFont(forTextStyle: .footnote)
        note.textColor = .tertiaryLabel
        note.numberOfLines = 0
        stack.addArrangedSubview(note)

        for field in [weightField, repsField] {
            field.addAction(UIAction { [weak self] _ in self?.update() }, for: .editingChanged)
        }
        update()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if weightField.text?.isEmpty ?? true { weightField.becomeFirstResponder() }
    }

    private func update() {
        let weight = Self.number(weightField.text)
        let reps = Int(repsField.text ?? "") ?? 0
        table.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard weight > 0, reps > 0 else {
            resultValue.text = "–"
            resultValue.textColor = .tertiaryLabel
            resultDetail.text = AppLanguage.text("Add a weight and reps.")
            resultDetail.accessibilityLabel = nil
            for count in 1...12 { table.addArrangedSubview(repRow(reps: count, weight: nil, percent: nil, highlighted: false)) }
            return
        }
        let max = OneRepMax.estimate(weight: weight, reps: Double(reps))
        resultValue.textColor = .label
        resultValue.attributedText = valueText(Format.load(max.rounded()), unit: unit.rawValue)
        if reps == 1 {
            resultDetail.text = AppLanguage.text("That's your max.")
            resultDetail.accessibilityLabel = nil
        } else {
            let summary = SetSummary([.init(reps: Double(reps), weightLb: unit.pounds(fromDisplayed: weight))], unit: unit)
            let prefix = AppLanguage.text("Based on") + " "
            let caution = reps > 12 ? AppLanguage.text(". Above 12 reps this is a rough guess.") : ""
            let font = UIFont.preferredFont(forTextStyle: .footnote)
            let muted: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.secondaryLabel]
            let text = NSMutableAttributedString(string: prefix, attributes: muted)
            text.append(summary.attributedText(font: font.withWeight(.medium)))
            text.append(NSAttributedString(string: caution, attributes: muted))
            resultDetail.attributedText = text
            resultDetail.accessibilityLabel = prefix + summary.accessibilityLabel + caution
        }
        for count in 1...12 {
            let raw = OneRepMax.weight(forReps: count, oneRepMax: max)
            let percent = Int((raw / max * 100).rounded())
            table.addArrangedSubview(repRow(reps: count, weight: OneRepMax.roundedToPlates(raw, unit: unit), percent: percent, highlighted: count == reps))
        }
    }

    private func repRow(reps: Int, weight: Double?, percent: Int?, highlighted: Bool) -> UIView {
        let repsLabel = UILabel()
        repsLabel.text = reps == 1 ? "1 rep" : "\(reps) reps"
        repsLabel.font = .preferredFont(forTextStyle: .body).withWeight(highlighted ? .semibold : .regular)
        repsLabel.textColor = highlighted ? Theme.accent : .label
        let weightLabel = UILabel()
        if let weight {
            weightLabel.text = "\(Format.load(weight)) \(unit.rawValue)"
        } else {
            weightLabel.text = "–"
        }
        weightLabel.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
        weightLabel.textColor = weight == nil ? .tertiaryLabel : (highlighted ? Theme.accent : .label)
        weightLabel.textAlignment = .right
        let percentLabel = UILabel()
        percentLabel.text = percent.map { "\($0)%" } ?? ""
        percentLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        percentLabel.textColor = .secondaryLabel
        percentLabel.textAlignment = .right
        percentLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let row = UIStackView(arrangedSubviews: [repsLabel, weightLabel, percentLabel])
        row.alignment = .firstBaseline
        row.spacing = 8
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 9, leading: 10, bottom: 9, trailing: 10)
        if highlighted {
            row.backgroundColor = Theme.accent.withAlphaComponent(0.1)
            row.layer.cornerRadius = 10
            row.layer.cornerCurve = .continuous
        }
        row.isAccessibilityElement = true
        row.accessibilityLabel = weight.map { "\(reps) reps: \(Format.load($0)) \(unit.rawValue), \(percent ?? 0) percent" } ?? "\(reps) reps"
        return row
    }

    private func input(_ field: UITextField, title: String, unit: String?, placeholder: String, keyboard: UIKeyboardType) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .footnote).withWeight(.medium)
        label.textColor = .secondaryLabel
        field.placeholder = placeholder
        field.keyboardType = keyboard
        field.font = .rounded(28, .bold)
        field.delegate = self
        field.accessibilityLabel = unit.map { "\(title) in \($0)" } ?? title
        let suffix = UILabel()
        suffix.text = unit
        suffix.font = .preferredFont(forTextStyle: .body)
        suffix.textColor = .secondaryLabel
        suffix.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [field, suffix])
        row.alignment = .firstBaseline
        row.spacing = 4
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        row.backgroundColor = Theme.secondarySurface
        row.layer.cornerRadius = 12
        row.layer.cornerCurve = .continuous
        row.addGestureRecognizer(UITapGestureRecognizer(target: field, action: #selector(UIResponder.becomeFirstResponder)))
        let group = UIStackView(arrangedSubviews: [label, row])
        group.axis = .vertical
        group.spacing = 6
        return group
    }

    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        let current = (textField.text ?? "") as NSString
        let next = current.replacingCharacters(in: range, with: string)
        if textField === repsField { return next.count <= 3 && next.allSatisfy(\.isNumber) }
        let separator = Locale.current.decimalSeparator ?? "."
        return next.count <= 7 && next.components(separatedBy: separator).count <= 2
            && next.allSatisfy { $0.isNumber || String($0) == separator }
    }

    private static func number(_ text: String?) -> Double {
        let separator = Locale.current.decimalSeparator ?? "."
        return Double((text ?? "").replacingOccurrences(of: separator, with: ".")) ?? 0
    }

    private func valueText(_ value: String, unit: String) -> NSAttributedString {
        let text = NSMutableAttributedString(string: value, attributes: [.font: UIFont.rounded(48, .bold), .foregroundColor: UIColor.label])
        text.append(NSAttributedString(string: " \(unit)", attributes: [
            .font: UIFont.preferredFont(forTextStyle: .title3).withWeight(.medium), .foregroundColor: UIColor.secondaryLabel,
        ]))
        return text
    }

    private func card() -> UIStackView {
        let result = UIStackView()
        result.axis = .vertical
        result.spacing = 16
        result.isLayoutMarginsRelativeArrangement = true
        result.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18)
        result.backgroundColor = Theme.surface
        result.layer.cornerRadius = 22
        result.layer.cornerCurve = .continuous
        return result
    }
}
