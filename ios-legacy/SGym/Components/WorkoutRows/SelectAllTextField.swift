import SwiftUI

final class KeyboardAccessoryHostView: UIView {
    private var hostingController: UIHostingController<KeyboardAccessory>?

    static let height: CGFloat = 56

    private let actionScrollView = UIScrollView()
    private let actionStackView = UIStackView()
    private let dismissButton = UIButton(type: .system)

    private var currentFocusedKind: WorkoutField.Kind?
    private var currentPRRepsSuggestion: Int?
    private var currentRecentWeightSuggestion: Double?

    private var dismissAction: () -> Void = {}
    private var acceptAction: () -> Void = {}
    private var onValueAppliedAction: () -> Void = {}
    private var weightBinding: Binding<String>?
    private var repsBinding: Binding<String>?

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: Self.height))
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        setupNativeViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupNativeViews() {
        backgroundColor = .clear

        actionScrollView.showsHorizontalScrollIndicator = false
        actionScrollView.showsVerticalScrollIndicator = false
        actionScrollView.alwaysBounceHorizontal = false
        actionScrollView.translatesAutoresizingMaskIntoConstraints = false

        actionStackView.axis = .horizontal
        actionStackView.spacing = 6
        actionStackView.alignment = .center
        actionStackView.distribution = .fill
        actionStackView.translatesAutoresizingMaskIntoConstraints = false

        actionScrollView.addSubview(actionStackView)
        addSubview(actionScrollView)

        var dismissConfig = UIButton.Configuration.filled()
        dismissConfig.cornerStyle = .capsule
        dismissConfig.baseBackgroundColor = .systemYellow
        dismissConfig.baseForegroundColor = .black
        dismissConfig.image = UIImage(
            systemName: "checkmark",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)
        )
        dismissButton.configuration = dismissConfig
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        dismissButton.accessibilityLabel = "Done"
        dismissButton.addTarget(self, action: #selector(handleDismissTap), for: .touchUpInside)
        addSubview(dismissButton)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),

            dismissButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            dismissButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            dismissButton.widthAnchor.constraint(equalToConstant: 38),
            dismissButton.heightAnchor.constraint(equalToConstant: 38),

            actionScrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            actionScrollView.trailingAnchor.constraint(equalTo: dismissButton.leadingAnchor, constant: -12),
            actionScrollView.topAnchor.constraint(equalTo: topAnchor),
            actionScrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            actionStackView.leadingAnchor.constraint(equalTo: actionScrollView.contentLayoutGuide.leadingAnchor),
            actionStackView.trailingAnchor.constraint(equalTo: actionScrollView.contentLayoutGuide.trailingAnchor),
            actionStackView.topAnchor.constraint(equalTo: actionScrollView.contentLayoutGuide.topAnchor),
            actionStackView.bottomAnchor.constraint(equalTo: actionScrollView.contentLayoutGuide.bottomAnchor),
            actionStackView.heightAnchor.constraint(equalTo: actionScrollView.frameLayoutGuide.heightAnchor),
        ])
    }

    func configure(rootView: KeyboardAccessory) {
        if let hostingController {
            hostingController.rootView = rootView
        } else {
            hostingController = UIHostingController(rootView: rootView)
        }

        dismissAction = rootView.dismiss
        acceptAction = rootView.accept
        onValueAppliedAction = rootView.onValueApplied
        weightBinding = rootView.$weight
        repsBinding = rootView.$reps

        let kindChanged = currentFocusedKind != rootView.focusedKind
        let prChanged = currentPRRepsSuggestion != rootView.prRepsSuggestion
        let recentChanged = currentRecentWeightSuggestion != rootView.recentWeightSuggestion

        currentFocusedKind = rootView.focusedKind
        currentPRRepsSuggestion = rootView.prRepsSuggestion
        currentRecentWeightSuggestion = rootView.recentWeightSuggestion

        if kindChanged || prChanged || recentChanged || actionStackView.arrangedSubviews.isEmpty {
            rebuildActionButtons(animated: kindChanged && !actionStackView.arrangedSubviews.isEmpty)
        }
    }

    private func rebuildActionButtons(animated: Bool) {
        let buildButtons = { [weak self] in
            guard let self else { return }
            for subview in self.actionStackView.arrangedSubviews {
                self.actionStackView.removeArrangedSubview(subview)
                subview.removeFromSuperview()
            }

            guard let kind = self.currentFocusedKind else { return }

            if let recentWeight = self.currentRecentWeightSuggestion, kind == .weight {
                let button = self.makeRecentWeightButton(recentWeight)
                self.actionStackView.addArrangedSubview(button)
            }

            if let prReps = self.currentPRRepsSuggestion, kind == .reps {
                let button = self.makePRRepsButton(prReps)
                self.actionStackView.addArrangedSubview(button)
            }

            let actions: [String]
            switch kind {
            case .weight:
                actions = ["+2.5", "+5", "+10", "+25", "+45"]
            case .reps:
                actions = ["6", "8", "10", "12", "15"]
            case .duration:
                actions = ["+15s", "+30s", "+1:00", "+5:00", "+10:00"]
            case .effort:
                actions = ["20", "40", "60", "80", "100"]
            }

            for action in actions {
                let button = self.makeActionButton(action)
                self.actionStackView.addArrangedSubview(button)
            }
        }

        if animated {
            UIView.transition(
                with: actionStackView,
                duration: 0.2,
                options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: buildButtons,
                completion: nil
            )
        } else {
            buildButtons()
        }
    }

    private func makeActionButton(_ title: String) -> UIButton {
        var config = UIButton.Configuration.tinted()
        config.cornerStyle = .capsule
        config.baseForegroundColor = .label
        config.baseBackgroundColor = UIColor.systemGray4.withAlphaComponent(0.5)
        config.title = title
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            return outgoing
        }
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)

        let button = UIButton(configuration: config)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: 34).isActive = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: actionMinWidth(title)).isActive = true
        button.addTarget(self, action: #selector(handleActionTap(_:)), for: .touchUpInside)
        return button
    }

    private func makeRecentWeightButton(_ weight: Double) -> UIButton {
        var config = UIButton.Configuration.tinted()
        config.cornerStyle = .capsule
        config.baseForegroundColor = .systemBlue
        config.baseBackgroundColor = UIColor.systemBlue.withAlphaComponent(0.15)
        config.image = UIImage(
            systemName: "clock.arrow.circlepath",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        )
        config.imagePadding = 3
        config.imagePlacement = .leading

        let formatted = Self.formatWeight(weight)
        config.title = formatted
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
            return outgoing
        }
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)

        let button = UIButton(configuration: config)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: 34).isActive = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
        button.accessibilityLabel = "Use recent next weight \(formatted) pounds"
        button.addTarget(self, action: #selector(handleRecentWeightTap), for: .touchUpInside)
        return button
    }

    private func makePRRepsButton(_ reps: Int) -> UIButton {
        var config = UIButton.Configuration.tinted()
        config.cornerStyle = .capsule
        config.baseForegroundColor = .systemOrange
        config.baseBackgroundColor = UIColor.systemOrange.withAlphaComponent(0.15)
        config.image = UIImage(
            systemName: "trophy.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
        )
        config.imagePadding = 2
        config.imagePlacement = .leading

        config.title = "\(reps)"
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
            return outgoing
        }
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)

        let button = UIButton(configuration: config)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: 34).isActive = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        button.addTarget(self, action: #selector(handlePRRepsTap), for: .touchUpInside)
        return button
    }

    private func actionMinWidth(_ action: String) -> CGFloat {
        if action == "+2.5" { return 34 }
        if action.contains(":") || action.hasSuffix("s") { return 40 }
        return 27
    }

    @objc private func handleDismissTap() {
        WorkoutHaptics.success()
        acceptAction()
        dismissAction()
    }

    @objc private func handleRecentWeightTap() {
        guard let suggestion = currentRecentWeightSuggestion else { return }
        WorkoutHaptics.mediumImpact()
        applyRecentWeightSuggestion(suggestion)
    }

    @objc private func handlePRRepsTap() {
        guard let suggestion = currentPRRepsSuggestion else { return }
        WorkoutHaptics.mediumImpact()
        applyPRSuggestion(suggestion)
    }

    @objc private func handleActionTap(_ sender: UIButton) {
        guard let title = sender.configuration?.title ?? sender.title(for: .normal) else { return }
        WorkoutHaptics.lightImpact()
        apply(title)
    }

    private func apply(_ action: String) {
        guard let kind = currentFocusedKind else { return }
        switch kind {
        case .weight:
            incrementWeight(by: action)
        case .reps:
            repsBinding?.wrappedValue = action
        case .duration:
            incrementDuration(by: action)
        case .effort:
            weightBinding?.wrappedValue = action
        }
        onValueAppliedAction()
    }

    private func incrementDuration(by action: String) {
        let currentText = repsBinding?.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let current = Int(currentText) ?? 0
        repsBinding?.wrappedValue = String(max(0, current + Self.durationIncrement(from: action)))
    }

    static func durationIncrement(from action: String) -> Int {
        switch action {
        case "+15s": 15
        case "+30s": 30
        case "+1:00": 60
        case "+5:00": 300
        case "+10:00": 600
        default: 0
        }
    }

    private func applyPRSuggestion(_ suggestion: Int) {
        repsBinding?.wrappedValue = String(suggestion)
        onValueAppliedAction()
    }

    private func applyRecentWeightSuggestion(_ suggestion: Double) {
        weightBinding?.wrappedValue = Self.formatWeight(suggestion)
        onValueAppliedAction()
    }

    private func incrementWeight(by action: String) {
        let increment = action.replacingOccurrences(of: "+", with: "")
        let current = Double(weightBinding?.wrappedValue ?? "") ?? 0
        let value = Double(increment) ?? 0
        let newValue = current + value

        if newValue.truncatingRemainder(dividingBy: 1) == 0 {
            weightBinding?.wrappedValue = String(Int(newValue))
        } else {
            weightBinding?.wrappedValue = String(newValue)
        }
    }

    static func formatWeight(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.2f", value)
            .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\.$", with: "", options: .regularExpression)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: Self.height)
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.height)
    }
}

struct SelectAllTextField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var keyboard: UIKeyboardType = .default
    var fieldKind: WorkoutField.Kind
    var prRepsSuggestion: Int?
    var recentWeightSuggestion: Double?
    var accessoryWeight: Binding<String>
    var accessoryReps: Binding<String>
    var onAccessoryDismiss: () -> Void
    var onAccessoryAccept: () -> Void
    var onValueApplied: () -> Void = {}

    func makeUIView(context: Context) -> UITextField {
        let tf = UITextField()
        tf.borderStyle = .none
        tf.backgroundColor = .clear
        tf.textAlignment = .right
        tf.keyboardType = keyboard
        tf.font = .systemFont(ofSize: 17)
        tf.setContentHuggingPriority(.required, for: .horizontal)
        tf.setContentCompressionResistancePriority(.required, for: .horizontal)
        tf.delegate = context.coordinator
        tf.addTarget(
            context.coordinator,
            action: #selector(Coordinator.textChanged(_:)),
            for: .editingChanged
        )
        tf.text = text
        return tf
    }

    func updateUIView(_ tf: UITextField, context: Context) {
        // SwiftUI can reuse this UIKit field while the row's bindings change.
        context.coordinator.updateBindings(text: $text, isFocused: $isFocused)
        if tf.text != text {
            tf.text = text
        }

        let focusChanged = context.coordinator.wasFocused != isFocused
        context.coordinator.wasFocused = isFocused

        if isFocused {
            // Bindings and Done capture the current draft even when suggestion
            // numbers are unchanged. Reuse the host; only refresh its SwiftUI root.
            updateAccessory(for: tf)
        } else if tf.inputAccessoryView != nil {
            tf.inputAccessoryView = nil
        }

        guard focusChanged else { return }

        if isFocused {
            context.coordinator.focusRequestID = UUID()
            requestFirstResponder(tf, coordinator: context.coordinator)
        } else {
            context.coordinator.focusRequestID = UUID()
            DispatchQueue.main.async {
                if !context.coordinator.isFocused, tf.isFirstResponder {
                    tf.resignFirstResponder()
                }
            }
        }
    }

    private func requestFirstResponder(
        _ textField: UITextField,
        coordinator: Coordinator,
        attempt: Int = 0
    ) {
        let requestID = coordinator.focusRequestID

        // Existing rows are already mounted. Avoid an extra main-queue turn
        // before UIKit starts the keyboard; retain retries for new ghost rows.
        guard coordinator.isFocused, !textField.isFirstResponder else { return }
        if textField.window != nil, textField.becomeFirstResponder() {
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0 : 0.03)) {
            guard coordinator.focusRequestID == requestID,
                  coordinator.isFocused,
                  !textField.isFirstResponder else { return }

            if textField.window != nil, textField.becomeFirstResponder() {
                return
            }

            // A newly materialized row may need one layout pass before UIKit can
            // attach its text field to the window. Retry that short handoff.
            if attempt < 4 {
                requestFirstResponder(textField, coordinator: coordinator, attempt: attempt + 1)
            }
        }
    }

    private func updateAccessory(for textField: UITextField) {
        guard isFocused else { return }

        let host: KeyboardAccessoryHostView
        if let existing = textField.inputAccessoryView as? KeyboardAccessoryHostView {
            host = existing
        } else {
            host = KeyboardAccessoryHostView()
        }

        host.configure(
            rootView: KeyboardAccessory(
                focusedKind: fieldKind,
                prRepsSuggestion: prRepsSuggestion,
                recentWeightSuggestion: recentWeightSuggestion,
                dismiss: onAccessoryDismiss,
                accept: onAccessoryAccept,
                onValueApplied: onValueApplied,
                weight: accessoryWeight,
                reps: accessoryReps
            )
        )

        let width = textField.window?.bounds.width ?? textField.bounds.width
        host.frame = CGRect(x: 0, y: 0, width: width, height: KeyboardAccessoryHostView.height)

        if textField.inputAccessoryView !== host {
            textField.inputAccessoryView = host
            if textField.isFirstResponder {
                textField.reloadInputViews()
            }
        }
    }

    class Coordinator: NSObject, UITextFieldDelegate {
        @Binding var text: String
        @Binding var isFocused: Bool
        var wasFocused = false
        var focusRequestID = UUID()

        init(text: Binding<String>, isFocused: Binding<Bool>) {
            _text = text
            _isFocused = isFocused
        }

        func updateBindings(text: Binding<String>, isFocused: Binding<Bool>) {
            _text = text
            _isFocused = isFocused
        }

        @objc func textChanged(_ textField: UITextField) {
            let newText = textField.text ?? ""
            guard newText != text else { return }
            text = newText
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            DispatchQueue.main.async {
                guard textField.isFirstResponder else { return }
                textField.selectAll(nil)
                if !self.isFocused {
                    self.isFocused = true
                }
            }
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            DispatchQueue.main.async {
                guard !textField.isFirstResponder else { return }
                if self.isFocused {
                    self.isFocused = false
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, isFocused: $isFocused)
    }
}
