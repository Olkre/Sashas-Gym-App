import UIKit

/// Profile > Appearance > Activity color: preset swatches and a custom color, with a live
/// preview of the body map and the activity scale. A pick applies at once,
/// like other settings, so the preview is exactly what the app will show.
final class ActivityColorViewController: UIViewController, UIColorPickerViewControllerDelegate, UITextFieldDelegate {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let canvas = BodyMapCanvasView()
    private let scale = ActivityScaleView()
    private let slider = UISlider()
    private let sliderValue = UILabel()
    private let swatchRow = UIStackView()
    private var swatches: [ActivitySwatchButton] = []
    private let customSwatch = ActivitySwatchButton(name: AppLanguage.text("Custom"), hex: nil)
    private let hexField = UITextField()
    private let colorWell = UIColorWell()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        navigationItem.title = AppLanguage.text("Activity color")
        navigationItem.largeTitleDisplayMode = .never

        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        if #available(iOS 26.0, *) { scroll.topEdgeEffect.style = .soft }
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -32),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
        ])

        stack.addArrangedSubview(sectionTitle(AppLanguage.text("Preview")))
        stack.addArrangedSubview(previewCard())
        stack.setCustomSpacing(24, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(sectionTitle(AppLanguage.text("Colors")))
        stack.addArrangedSubview(swatchCard())
        stack.setCustomSpacing(24, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(sectionTitle(AppLanguage.text("Custom color")))
        stack.addArrangedSubview(customCard())
        stack.addArrangedSubview(footnote("Used for the body map, muscle activation, the calendar, the training widget, and the app\u{2019}s accent color. Light shades mean a little work, deep shades mean a lot."))

        NotificationCenter.default.addObserver(self, selector: #selector(colorChanged), name: WeeklyProgress.activityColorDidChange, object: nil)
        refresh(animated: false)
    }

    // MARK: Building

    private func sectionTitle(_ text: String) -> UIView {
        let label = UILabel()
        label.text = text.uppercased()
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        label.accessibilityTraits = .header
        let wrapper = UIView()
        label.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: wrapper.topAnchor),
            label.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            label.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
        ])
        return wrapper
    }

    private func footnote(_ text: String) -> UIView {
        let label = UILabel()
        label.text = text
        label.numberOfLines = 0
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        let wrapper = UIView()
        label.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: wrapper.topAnchor),
            label.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            label.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -16),
        ])
        return wrapper
    }

    private func card() -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        return card
    }

    private func previewCard() -> UIView {
        let card = card()
        canvas.setUsage(regions: previewRegions(), targets: nil, animated: false)
        canvas.isAccessibilityElement = true
        canvas.accessibilityTraits = .image
        canvas.accessibilityLabel = AppLanguage.text("Sample body map in the selected color")

        let scaleLabels = UIStackView()
        let less = UILabel(), more = UILabel()
        less.text = AppLanguage.text("Less")
        more.text = AppLanguage.text("More")
        for label in [less, more] {
            label.font = .rounded(12, .semibold)
            label.textColor = .secondaryLabel
            scaleLabels.addArrangedSubview(label)
        }
        scaleLabels.distribution = .equalSpacing

        let sliderTitle = UILabel()
        sliderTitle.text = AppLanguage.text("Chest activation")
        sliderTitle.font = .rounded(15, .semibold)
        sliderValue.font = .rounded(15, .bold)
        sliderValue.textAlignment = .right
        let sliderHeader = UIStackView(arrangedSubviews: [sliderTitle, sliderValue])
        slider.minimumValue = 0
        slider.maximumValue = 100
        slider.value = 70
        slider.addAction(UIAction { [weak self] _ in self?.updateSlider() }, for: .valueChanged)

        let content = UIStackView(arrangedSubviews: [canvas, scale, scaleLabels, sliderHeader, slider])
        content.axis = .vertical
        content.spacing = 8
        content.setCustomSpacing(16, after: canvas)
        content.setCustomSpacing(20, after: scaleLabels)
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            canvas.heightAnchor.constraint(equalToConstant: 230),
            scale.heightAnchor.constraint(equalToConstant: 14),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
        ])
        return card
    }

    private func swatchCard() -> UIView {
        let card = card()
        swatches = WeeklyProgress.activityColors.map { ActivitySwatchButton(name: $0.0, hex: $0.1) }
        for swatch in swatches {
            swatch.addAction(UIAction { [weak self, weak swatch] _ in
                guard let hex = swatch?.hex else { return }
                self?.apply(hex: hex)
            }, for: .touchUpInside)
        }
        customSwatch.addAction(UIAction { [weak self] _ in self?.openPicker() }, for: .touchUpInside)
        // Four to a row so the chips keep room to breathe.
        let all: [UIView] = swatches + [customSwatch]
        swatchRow.axis = .vertical
        swatchRow.spacing = 12
        for start in stride(from: 0, to: all.count, by: 4) {
            let row = UIStackView(arrangedSubviews: Array(all[start..<min(start + 4, all.count)]))
            row.distribution = .fillEqually
            while row.arrangedSubviews.count < 4 { row.addArrangedSubview(UIView()) }
            swatchRow.addArrangedSubview(row)
        }
        swatchRow.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(swatchRow)
        NSLayoutConstraint.activate([
            swatchRow.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            swatchRow.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            swatchRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
            swatchRow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
        ])
        return card
    }

    private func customCard() -> UIView {
        let card = card()
        let hash = UILabel()
        hash.text = "#"
        hash.font = .monospacedSystemFont(ofSize: 17, weight: .semibold)
        hash.textColor = .secondaryLabel
        hexField.font = .monospacedSystemFont(ofSize: 17, weight: .semibold)
        hexField.placeholder = "30A32E"
        hexField.autocapitalizationType = .allCharacters
        hexField.autocorrectionType = .no
        hexField.spellCheckingType = .no
        hexField.returnKeyType = .done
        hexField.clearButtonMode = .never
        hexField.delegate = self
        hexField.accessibilityLabel = AppLanguage.text("Hex color")
        hexField.addAction(UIAction { [weak self] _ in self?.hexEdited() }, for: .editingChanged)

        colorWell.supportsAlpha = false
        colorWell.title = AppLanguage.text("Activity color")
        colorWell.addAction(UIAction { [weak self] _ in
            guard let self, let color = self.colorWell.selectedColor, let hex = Self.hex(from: color) else { return }
            self.apply(hex: hex)
        }, for: .valueChanged)
        colorWell.setContentHuggingPriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [hash, hexField, colorWell])
        row.spacing = 4
        row.alignment = .center
        row.setCustomSpacing(12, after: hexField)
        hash.setContentHuggingPriority(.required, for: .horizontal)
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
        ])
        return card
    }

    // MARK: Changes

    private func apply(hex: String) {
        guard WeeklyProgress.setActivityColor(hex: hex) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    @objc private func colorChanged() { refresh(animated: true) }

    private func refresh(animated: Bool) {
        let current = WeeklyProgress.activityColorHex.uppercased()
        let isPreset = WeeklyProgress.activityColors.contains { $0.1 == current }
        for swatch in swatches { swatch.isChosen = swatch.hex == current }
        customSwatch.customColor = isPreset ? nil : WeeklyProgress.activityUIColor
        customSwatch.isChosen = !isPreset
        if !hexField.isFirstResponder { hexField.text = current }
        colorWell.selectedColor = WeeklyProgress.activityUIColor
        let redraw = {
            self.canvas.setNeedsDisplay()
            self.scale.setNeedsDisplay()
            self.updateSlider()
        }
        if animated, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: canvas, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction], animations: redraw)
        } else {
            redraw()
        }
    }

    private func updateSlider() {
        let color = WeeklyProgress.bodyMapColor(level: Double(slider.value) / 100)
        slider.minimumTrackTintColor = color
        sliderValue.text = "\(Int(slider.value.rounded()))%"
        sliderValue.textColor = WeeklyProgress.bodyMapColor(level: 1)
        canvas.setUsage(regions: previewRegions(), targets: nil, animated: false)
    }

    /// The sample body map with both chest regions set to the slider level. Activity is
    /// scaled against the strongest other region, so the chest reads exactly as the slider says.
    private func previewRegions() -> [Int: WeeklyProgress.Region] {
        var regions = Self.sampleRegions
        let ceiling = max(3, regions.filter { $0.key != 1 && $0.key != 2 }.values.map(\.activity).max() ?? 0)
        let fraction = Double(slider.value) / 100
        regions[1]?.activity = ceiling * fraction
        regions[2]?.activity = ceiling * fraction * 5 / 6
        return regions
    }

    private func hexEdited() {
        let text = (hexField.text ?? "").uppercased().filter { "0123456789ABCDEF".contains($0) }
        let trimmed = String(text.prefix(6))
        if hexField.text != trimmed { hexField.text = trimmed }
        if trimmed.count == 6 { apply(hex: trimmed) }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        textField.text = WeeklyProgress.activityColorHex.uppercased()
    }

    private func openPicker() {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.selectedColor = WeeklyProgress.activityUIColor
        picker.delegate = self
        present(picker, animated: true)
    }

    func colorPickerViewControllerDidSelectColor(_ controller: UIColorPickerViewController) {
        guard let hex = Self.hex(from: controller.selectedColor) else { return }
        apply(hex: hex)
    }

    static func hex(from color: UIColor) -> String? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: nil) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    /// A made-up week that touches every shade from light to deep.
    private static let sampleRegions: [Int: WeeklyProgress.Region] = [
        1: .init(sets: 6, activity: 6), 2: .init(sets: 5, activity: 5), 3: .init(sets: 3, activity: 3),
        4: .init(sets: 4, activity: 4), 5: .init(sets: 2, activity: 2), 6: .init(sets: 2, activity: 1.2),
        7: .init(sets: 5, activity: 5.5), 8: .init(sets: 3, activity: 2.5), 9: .init(sets: 1, activity: 0.8),
        10: .init(sets: 2, activity: 1), 12: .init(sets: 3, activity: 3), 13: .init(sets: 4, activity: 4.5),
        14: .init(sets: 2, activity: 2), 15: .init(sets: 2, activity: 1.5), 16: .init(sets: 1, activity: 0.6),
    ]
}

/// The activity palette from lightest to deepest as one rounded bar.
private final class ActivityScaleView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ rect: CGRect) {
        let path = UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2)
        path.addClip()
        let steps = max(2, Int(bounds.width / 2))
        let width = bounds.width / CGFloat(steps)
        for index in 0..<steps {
            WeeklyProgress.bodyMapColor(level: Double(index) / Double(steps - 1)).setFill()
            UIRectFill(CGRect(x: CGFloat(index) * width, y: 0, width: width + 1, height: bounds.height))
        }
    }
}

/// A round color chip with its name; a ring marks the chosen one.
private final class ActivitySwatchButton: UIControl {
    let hex: String?
    var customColor: UIColor? { didSet { updateFill() } }
    var isChosen = false { didSet { updateChosen() } }

    private let ring = UIView()
    private let dot = UIView()
    private let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)))
    private let label = UILabel()
    private let rainbow = CAGradientLayer()
    private static let size: CGFloat = 44

    init(name: String, hex: String?) {
        self.hex = hex
        super.init(frame: .zero)
        ring.isUserInteractionEnabled = false
        ring.layer.cornerRadius = (Self.size + 8) / 2
        ring.layer.borderWidth = 2.5
        ring.layer.borderColor = UIColor.clear.cgColor
        dot.isUserInteractionEnabled = false
        dot.layer.cornerRadius = Self.size / 2
        dot.clipsToBounds = true
        rainbow.type = .conic
        rainbow.startPoint = CGPoint(x: 0.5, y: 0.5)
        rainbow.endPoint = CGPoint(x: 0.5, y: 0)
        rainbow.colors = [UIColor.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemTeal, .systemBlue, .systemPurple, .systemPink, .systemRed].map(\.cgColor)
        dot.layer.addSublayer(rainbow)
        check.tintColor = .white
        check.isUserInteractionEnabled = false
        check.layer.shadowColor = UIColor.black.cgColor
        check.layer.shadowOpacity = 0.25
        check.layer.shadowRadius = 2
        check.layer.shadowOffset = .zero
        label.text = name
        label.font = .rounded(12, .semibold)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        [ring, dot, check, label].forEach(addSubview)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = hex == nil ? AppLanguage.text("Custom color") : name
        updateFill()
        updateChosen()
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize { CGSize(width: Self.size + 8, height: Self.size + 8 + 22) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let ringSize = Self.size + 8
        ring.frame = CGRect(x: (bounds.width - ringSize) / 2, y: 0, width: ringSize, height: ringSize)
        dot.frame = ring.frame.insetBy(dx: 4, dy: 4)
        rainbow.frame = dot.bounds
        check.sizeToFit()
        check.center = dot.center
        label.frame = CGRect(x: 0, y: ring.frame.maxY + 4, width: bounds.width, height: 16)
    }

    private func updateFill() {
        if hex == WeeklyBodyMapStorage.defaultActivityColorHex {
            // The default isn't one color: show its yellow-to-green steps as slices.
            let colors = Self.defaultPalette
            var stops: [CGColor] = [], locations: [NSNumber] = []
            for (index, color) in colors.enumerated() {
                stops += [color.cgColor, color.cgColor]
                locations += [NSNumber(value: Double(index) / Double(colors.count)), NSNumber(value: Double(index + 1) / Double(colors.count))]
            }
            rainbow.colors = stops
            rainbow.locations = locations
            rainbow.isHidden = false
            dot.backgroundColor = nil
        } else if let hex {
            dot.backgroundColor = Self.color(hex)
            rainbow.isHidden = true
        } else {
            dot.backgroundColor = customColor
            rainbow.isHidden = customColor != nil
        }
    }

    private func updateChosen() {
        let color = hex.map(Self.color) ?? customColor ?? .label
        ring.layer.borderColor = isChosen ? color.cgColor : UIColor.clear.cgColor
        check.isHidden = !isChosen
        label.textColor = isChosen ? .label : .secondaryLabel
        accessibilityTraits = isChosen ? [.button, .selected] : .button
    }

    override var isHighlighted: Bool {
        didSet { dot.alpha = isHighlighted ? 0.6 : 1 }
    }

    /// Same steps as `WeeklyProgress.bodyMapColor` uses for the default color.
    private static let defaultPalette: [UIColor] = {
        let higher = color(WeeklyBodyMapStorage.defaultActivityColorHex)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        higher.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return [
            UIColor(red: 1.00, green: 0.98, blue: 0.44, alpha: 1),
            UIColor(red: 1.00, green: 0.85, blue: 0.11, alpha: 1),
            UIColor(red: 0.78, green: 0.89, blue: 0.00, alpha: 1),
            UIColor(red: 0.49, green: 0.84, blue: 0.25, alpha: 1),
            higher,
            UIColor(hue: hue, saturation: min(1, saturation + 0.08), brightness: min(1, brightness + 0.22), alpha: 1),
        ]
    }()

    private static func color(_ hex: String) -> UIColor {
        let value = UInt32(hex, radix: 16) ?? 0
        return UIColor(red: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}
