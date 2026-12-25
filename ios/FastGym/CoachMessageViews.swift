import UIKit

// UIKit versions of SGym's Coach message pieces: user bubble, assistant
// answer with tool rows, loading states, actions and follow-ups.

enum CoachStyle {
    static let bodyFont = UIFont.preferredFont(forTextStyle: .body)
    static let caption = UIFont.preferredFont(forTextStyle: .caption1)
    static let cardRadius: CGFloat = 18

    /// SGym's user bubble is black; on a dark page it lifts to a dark gray.
    static let userBubble = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.2, alpha: 1) : .black }
    /// Black send button in light mode, white in dark (SGym's composer).
    static let sendFill = UIColor { $0.userInterfaceStyle == .dark ? .white : .black }
    static let sendGlyph = UIColor { $0.userInterfaceStyle == .dark ? .black : .white }
    static let hairline = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 0, alpha: 0.08) }

    static func label(_ text: String? = nil, font: UIFont, color: UIColor = .label, lines: Int = 1) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.numberOfLines = lines
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    static func stack(_ views: [UIView], axis: NSLayoutConstraint.Axis = .vertical, spacing: CGFloat = 0, alignment: UIStackView.Alignment = .fill) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = axis
        stack.spacing = spacing
        stack.alignment = alignment
        return stack
    }

    /// Ease-out reveal used for new messages and cards (SGym's `CoachStreamingReveal`).
    static func reveal(_ view: UIView) {
        guard !UIAccessibility.isReduceMotionEnabled else {
            view.alpha = 0
            UIView.animate(withDuration: 0.2) { view.alpha = 1 }
            return
        }
        view.alpha = 0
        view.transform = CGAffineTransform(translationX: 0, y: 6)
        UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            view.alpha = 1
            view.transform = .identity
        }
    }
}

// MARK: - Shimmer

/// A highlight that sweeps across the host view's content while work runs.
/// The host calls `layout()` from `layoutSubviews`.
final class CoachShimmer {
    private weak var host: UIView?
    private let gradient = CAGradientLayer()
    var isActive = false { didSet { if oldValue != isActive { update() } } }

    init(host: UIView) {
        self.host = host
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        gradient.colors = [UIColor(white: 0, alpha: 0.4).cgColor, UIColor.black.cgColor, UIColor(white: 0, alpha: 0.4).cgColor]
        gradient.locations = [0, 0.15, 0.3]
    }

    func layout() {
        guard isActive, let host else { return }
        gradient.frame = host.bounds.insetBy(dx: -8, dy: 0)
        if gradient.animation(forKey: "sweep") == nil, host.window != nil { addAnimation() }
    }

    private func update() {
        guard let host else { return }
        if isActive && !UIAccessibility.isReduceMotionEnabled {
            host.layer.mask = gradient
            layout()
        } else {
            gradient.removeAllAnimations()
            host.layer.mask = nil
        }
    }

    private func addAnimation() {
        let sweep = CABasicAnimation(keyPath: "locations")
        sweep.fromValue = [-0.6, -0.4, -0.2]
        sweep.toValue = [1.2, 1.4, 1.6]
        sweep.duration = 1.6
        sweep.repeatCount = .infinity
        gradient.add(sweep, forKey: "sweep")
    }
}

class CoachShimmerView: UIView {
    lazy var shimmer = CoachShimmer(host: self)
    override func layoutSubviews() { super.layoutSubviews(); shimmer.layout() }
    override func didMoveToWindow() { super.didMoveToWindow(); shimmer.layout() }
}

// MARK: - Loading states

/// Stand-in for a card whose JSON is still streaming.
final class CoachCardPlaceholderView: CoachShimmerView {
    init(kind: String) {
        super.init(frame: .zero)
        backgroundColor = Theme.surface
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        shimmer.isActive = true
        func bar(_ width: CGFloat, _ height: CGFloat) -> UIView {
            let bar = UIView()
            bar.backgroundColor = .quaternaryLabel
            bar.layer.cornerRadius = height / 2
            bar.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([bar.widthAnchor.constraint(equalToConstant: width), bar.heightAnchor.constraint(equalToConstant: height)])
            return bar
        }
        var rows: [UIView] = [CoachStyle.stack([bar(108, 12), bar(72, 8)], spacing: 8, alignment: .leading)]
        for _ in 0..<3 {
            let dot = bar(34, 34)
            let row = CoachStyle.stack([dot, CoachStyle.stack([bar(126, 9), bar(88, 7)], spacing: 8, alignment: .leading), UIView()], axis: .horizontal, spacing: 12, alignment: .center)
            row.isLayoutMarginsRelativeArrangement = true
            row.directionalLayoutMargins = .init(top: 10, leading: 10, bottom: 10, trailing: 10)
            row.backgroundColor = Theme.secondarySurface
            row.layer.cornerRadius = 14
            rows.append(row)
        }
        let stack = CoachStyle.stack(rows, spacing: 12)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = .init(top: 16, leading: 16, bottom: 16, trailing: 16)
        pin(stack)
        isAccessibilityElement = true
        accessibilityLabel = "Preparing \(kind.isEmpty ? "training card" : kind.replacingOccurrences(of: "-", with: " "))"
    }
    required init?(coder: NSCoder) { nil }
}

// MARK: - Tool calls

/// "Calling tool · exercise progress ›": tap to see the input and result.
final class CoachToolCallRow: UIView {
    enum Status { case running, completed, failed, interrupted }

    private let header = UIControl()
    private let title = CoachStyle.label(font: .preferredFont(forTextStyle: .footnote))
    private let mark = UIImageView()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    private let details = UIStackView()
    private let detailsBox = UIView()
    private var isExpanded = false
    private(set) var step: CoachActivityStep

    init(step: CoachActivityStep, isSending: Bool) {
        self.step = step
        super.init(frame: .zero)
        title.numberOfLines = 2
        mark.contentMode = .center
        mark.preferredSymbolConfiguration = .init(textStyle: .caption1)
        chevron.preferredSymbolConfiguration = .init(pointSize: 9, weight: .medium)
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        let row = CoachStyle.stack([mark, title, chevron, UIView()], axis: .horizontal, spacing: 8, alignment: .center)
        row.isUserInteractionEnabled = false
        header.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: 18),
            row.leadingAnchor.constraint(equalTo: header.leadingAnchor), row.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            row.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            header.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            row.topAnchor.constraint(greaterThanOrEqualTo: header.topAnchor, constant: 6),
        ])
        header.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .touchUpInside)
        header.accessibilityTraits = .button
        header.isAccessibilityElement = true
        header.accessibilityHint = "Shows tool input and result"

        details.axis = .vertical
        details.spacing = 6
        detailsBox.backgroundColor = .tertiarySystemFill
        detailsBox.layer.cornerRadius = 12
        detailsBox.layer.cornerCurve = .continuous
        detailsBox.pin(details, insets: .init(top: 12, leading: 12, bottom: 12, trailing: 12))
        let boxWrap = UIView()
        boxWrap.pin(detailsBox, insets: .init(top: 0, leading: 0, bottom: 10, trailing: 0))
        boxWrap.isHidden = true
        boxWrap.alpha = 0

        let divider = UIView()
        divider.backgroundColor = UIColor.separator.withAlphaComponent(0.45)
        divider.hairlineHeight().isActive = true
        pin(CoachStyle.stack([header, boxWrap, divider]))
        update(step: step, isSending: isSending)
    }
    required init?(coder: NSCoder) { nil }

    private var boxWrap: UIView { detailsBox.superview! }

    func update(step: CoachActivityStep, isSending: Bool) {
        self.step = step
        let status: Status = switch step.status {
        case .running: isSending ? .running : .interrupted
        case .done: .completed
        case .error: step.detail == "Interrupted" ? .interrupted : .failed
        }
        let (symbol, label): (String, String) = switch status {
        case .running: ("circle.dotted", AppLanguage.text("In progress"))
        case .completed: ("checkmark", AppLanguage.text("Completed"))
        case .failed: ("exclamationmark.circle", AppLanguage.text("Failed"))
        case .interrupted: ("minus.circle", AppLanguage.text("Interrupted"))
        }
        let tool = CoachActivity.displayToolName(step.tool ?? "Training data")
        title.text = tool
        let color: UIColor = status == .failed ? .systemRed : .secondaryLabel
        title.textColor = color
        chevron.tintColor = color
        mark.image = UIImage(systemName: symbol)
        mark.tintColor = status == .running ? Theme.exerciseAccent : color
        header.accessibilityLabel = "\(tool), \(label)"
        header.accessibilityValue = isExpanded ? "Expanded" : "Collapsed"
        if isExpanded { fillDetails() }
    }

    private func toggle() {
        isExpanded.toggle()
        if isExpanded { fillDetails() }
        header.accessibilityValue = isExpanded ? "Expanded" : "Collapsed"
        let changes = {
            self.boxWrap.isHidden = !self.isExpanded
            self.boxWrap.alpha = self.isExpanded ? 1 : 0
            self.chevron.transform = self.isExpanded ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
            self.window?.layoutIfNeeded()
        }
        if UIAccessibility.isReduceMotionEnabled { changes() } else {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: changes)
        }
    }

    private func fillDetails() {
        details.arrangedSubviews.forEach { $0.removeFromSuperview() }
        func add(_ text: String, font: UIFont, color: UIColor = .secondaryLabel) {
            details.addArrangedSubview(CoachStyle.label(text, font: font, color: color, lines: 0))
        }
        let medium = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.medium)
        let mono = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        add(step.title, font: medium)
        if let detail = step.detail, !detail.isEmpty { add(detail, font: CoachStyle.caption) }
        if let ms = step.milliseconds {
            add(ms < 1_000 ? "\(ms) ms" : String(format: "%.1f s", Double(ms) / 1_000), font: .monospacedDigitSystemFont(ofSize: 12, weight: .regular))
        }
        func meaningful(_ value: String?) -> String? {
            guard let value, !["", "{}", "[]", "null"].contains(value.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
            return value
        }
        if let args = meaningful(step.args) { add("Input", font: medium); add(args, font: mono) }
        if let result = meaningful(step.result) { add("Result", font: medium); add(result, font: mono) }
    }
}

/// A reply's live status becomes the disclosure for its tool calls once it settles.
final class CoachToolSummaryView: UIView {
    let rows = CoachStyle.stack([])
    private let header = UIControl()
    private let bodyMap = PlanningBodyMapView()
    private let sparkle = UIImageView(image: UIImage(systemName: "sparkle"))
    private let mark = UIImageView()
    private let title = CoachStyle.label(font: .preferredFont(forTextStyle: .footnote).withWeight(.semibold), lines: 0)
    private let detail = CoachStyle.label(font: .preferredFont(forTextStyle: .caption1), color: .secondaryLabel, lines: 0)
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    private let rowsWrap = UIView()
    private var isExpanded = false
    private var isWorking = false
    private var showsBodyMap = false
    private var hasTools = false
    private var statusSymbol: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let badge = UIView()
        badge.accessibilityElementsHidden = true
        badge.pin(bodyMap)
        badge.pin(sparkle)
        sparkle.contentMode = .center
        sparkle.tintColor = Theme.sgymAccent
        sparkle.preferredSymbolConfiguration = .init(pointSize: 18, weight: .semibold)
        sparkle.backgroundColor = Theme.sgymAccentBackground
        sparkle.layer.cornerRadius = 11
        sparkle.layer.cornerCurve = .continuous
        badge.pin(mark)
        mark.contentMode = .center
        mark.preferredSymbolConfiguration = .init(pointSize: 15, weight: .medium)
        chevron.preferredSymbolConfiguration = .init(pointSize: 10, weight: .semibold)
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let copy = CoachStyle.stack([title, detail], spacing: 2)
        let line = CoachStyle.stack([badge, copy, chevron], axis: .horizontal, spacing: 10, alignment: .center)
        line.isUserInteractionEnabled = false
        header.pin(line, insets: .init(top: 4, leading: 0, bottom: 4, trailing: 2))
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 34),
            badge.heightAnchor.constraint(equalToConstant: 36),
            header.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        header.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .touchUpInside)
        header.isAccessibilityElement = true

        let rule = UIView()
        rule.backgroundColor = CoachStyle.hairline
        rule.widthAnchor.constraint(equalToConstant: 1).isActive = true
        let nested = CoachStyle.stack([rule, rows], axis: .horizontal, spacing: 12)
        rowsWrap.pin(nested, insets: .init(top: 0, leading: 16, bottom: 4, trailing: 0))
        rowsWrap.isHidden = true
        rowsWrap.alpha = 0
        pin(CoachStyle.stack([header, rowsWrap]))
        NotificationCenter.default.addObserver(self, selector: #selector(updateMotion),
                                               name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateMotion()
    }

    func update(_ steps: [CoachActivityStep], isSending: Bool, isWriting: Bool, isPlanning: Bool, usesBodyMap: Bool, animated: Bool) {
        hasTools = !steps.isEmpty
        isWorking = isSending && !isPlanning
        showsBodyMap = isWorking && usesBodyMap
        let showsSparkle = isWorking && !showsBodyMap
        isHidden = !hasTools && !isWorking
        let running = isSending ? steps.last(where: { $0.status == .running }) : nil
        let failed = steps.filter { $0.status == .error && $0.detail != "Interrupted" }.count
        let interrupted = steps.contains { $0.detail == "Interrupted" || (!isSending && $0.status == .running) }
        let summary = steps.count == 1
            ? AppLanguage.text("1 tool used")
            : String.localizedStringWithFormat(AppLanguage.text("%lld tools used"), Int64(steps.count))
        let headline: String
        let subtitle: String?
        if isWorking {
            if let running {
                headline = AppLanguage.text(running.selectionPending == true ? "Preparing tool" : "Using a tool")
                subtitle = CoachActivity.displayToolName(running.tool ?? "Training data")
            } else {
                headline = AppLanguage.text(isWriting ? "Writing response" : "Preparing response")
                subtitle = nil
            }
        } else {
            headline = isPlanning && isSending ? AppLanguage.text("Tool activity") : summary
            if failed > 0 {
                subtitle = String.localizedStringWithFormat(AppLanguage.text("%lld failed"), Int64(failed))
            } else {
                subtitle = interrupted ? AppLanguage.text("Interrupted") : nil
            }
        }

        let symbol: String
        if failed > 0 { symbol = "exclamationmark.circle" }
        else if interrupted { symbol = "minus.circle" }
        else if isPlanning && isSending { symbol = "list.bullet" }
        else { symbol = "checkmark" }
        let changed = title.text != headline || detail.text != subtitle || bodyMap.isHidden == showsBodyMap
            || sparkle.isHidden == showsSparkle || statusSymbol != symbol || chevron.isHidden == hasTools
        statusSymbol = symbol
        let apply = {
            self.title.text = headline
            self.title.textColor = self.isWorking ? .label : .secondaryLabel
            self.detail.text = subtitle
            self.detail.isHidden = subtitle == nil
            self.bodyMap.isHidden = !self.showsBodyMap
            self.sparkle.isHidden = !showsSparkle
            self.mark.isHidden = self.isWorking
            self.mark.image = UIImage(systemName: symbol)
            self.mark.tintColor = failed > 0 ? .systemRed : .secondaryLabel
            self.chevron.isHidden = !self.hasTools
        }
        if changed && animated && window != nil && !isHidden {
            UIView.transition(with: header, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState], animations: apply)
        } else if changed {
            apply()
        }
        header.accessibilityLabel = [headline, subtitle].compactMap { $0 }.joined(separator: ", ")
        header.accessibilityTraits = hasTools ? .button : .staticText
        header.accessibilityHint = hasTools ? AppLanguage.text("Shows each tool call") : nil
        header.accessibilityValue = hasTools ? (isExpanded ? "Expanded" : "Collapsed") : nil
        updateMotion()
    }

    @objc private func updateMotion() {
        let canAnimate = isWorking && window != nil && !UIAccessibility.isReduceMotionEnabled
        bodyMap.animatesWave = canAnimate && showsBodyMap
        if canAnimate && !showsBodyMap {
            guard sparkle.layer.animation(forKey: "pulse") == nil else { return }
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.5
            pulse.duration = 0.9
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            sparkle.layer.add(pulse, forKey: "pulse")
        } else {
            sparkle.layer.removeAnimation(forKey: "pulse")
        }
    }

    private func toggle() {
        guard hasTools else { return }
        isExpanded.toggle()
        header.accessibilityValue = isExpanded ? "Expanded" : "Collapsed"
        let changes = {
            self.rowsWrap.isHidden = !self.isExpanded
            self.rowsWrap.alpha = self.isExpanded ? 1 : 0
            self.chevron.transform = self.isExpanded ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
            self.window?.layoutIfNeeded()
        }
        if UIAccessibility.isReduceMotionEnabled { changes() } else {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: changes)
        }
    }
}

// MARK: - Text

enum CoachMarkdown {
    /// Inline Markdown (bold, italic, code, links) plus simple headings and lists.
    static func attributed(_ source: String, color: UIColor = .label) -> NSAttributedString {
        let body = UIFont.preferredFont(forTextStyle: .body)
        let output = NSMutableAttributedString()
        let lines = source.components(separatedBy: "\n")
        for (index, rawLine) in lines.enumerated() {
            var line = rawLine
            var font = body
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 2
            paragraph.paragraphSpacing = 4
            let trimmed = line.drop { $0 == " " }
            if let hashes = trimmed.firstIndex(where: { $0 != "#" }), trimmed.hasPrefix("#"),
               trimmed.distance(from: trimmed.startIndex, to: hashes) <= 4, trimmed[hashes] == " " {
                line = String(trimmed[trimmed.index(after: hashes)...])
                font = UIFont.preferredFont(forTextStyle: .headline)
                paragraph.paragraphSpacingBefore = index == 0 ? 0 : 6
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
                let depth = CGFloat(line.count - trimmed.count) / 2
                line = "•\t" + trimmed.dropFirst(2)
                paragraph.headIndent = 18 + depth * 16
                paragraph.firstLineHeadIndent = depth * 16
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 18 + depth * 16)]
                paragraph.paragraphSpacing = 2
            } else if let dot = trimmed.firstIndex(of: "."), dot != trimmed.startIndex,
                      trimmed[..<dot].allSatisfy(\.isNumber), trimmed[trimmed.index(after: dot)...].hasPrefix(" ") {
                line = trimmed[...dot] + "\t" + trimmed[trimmed.index(dot, offsetBy: 2)...]
                paragraph.headIndent = 22
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 22)]
                paragraph.paragraphSpacing = 2
            } else if trimmed == "---" || trimmed == "***" {
                line = ""
            }
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                // Blank lines separate paragraphs; keep the gap short.
                font = .systemFont(ofSize: 6)
                paragraph.paragraphSpacing = 0
                paragraph.lineSpacing = 0
            }
            output.append(inline(line, font: font, color: color, paragraph: paragraph))
            if index < lines.count - 1 {
                output.append(NSAttributedString(string: "\n", attributes: [.font: font, .paragraphStyle: paragraph]))
            }
        }
        return output
    }

    private static func inline(_ text: String, font: UIFont, color: UIColor, paragraph: NSParagraphStyle) -> NSAttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        options.failurePolicy = .returnPartiallyParsedIfPossible
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
        }
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            var runFont = font
            let intent = run.inlinePresentationIntent ?? []
            var traits = runFont.fontDescriptor.symbolicTraits
            if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
            if intent.contains(.emphasized) { traits.insert(.traitItalic) }
            if let descriptor = runFont.fontDescriptor.withSymbolicTraits(traits) { runFont = UIFont(descriptor: descriptor, size: 0) }
            if intent.contains(.code) { runFont = .monospacedSystemFont(ofSize: font.pointSize * 0.92, weight: .regular) }
            var attributes: [NSAttributedString.Key: Any] = [.font: runFont, .foregroundColor: color, .paragraphStyle: paragraph]
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if intent.contains(.code) { attributes[.backgroundColor] = UIColor.tertiarySystemFill }
            if let link = run.link {
                attributes[.link] = link
            }
            result.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
        }
        return result
    }
}

/// Selectable, non-scrolling text that sizes to its content.
final class CoachTextView: UITextView, UITextViewDelegate {
    /// Extra actions shown with Copy when text is selected (copy the whole reply, regenerate).
    var extraMenu: (() -> [UIMenuElement])?

    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let extra = extraMenu?(), !extra.isEmpty else { return nil }
        return UIMenu(children: suggestedActions + [UIMenu(options: .displayInline, children: extra)])
    }

    init() {
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        isEditable = false
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        adjustsFontForContentSizeCategory = true
        linkTextAttributes = [.foregroundColor: Theme.sgymAccent]
        setContentCompressionResistancePriority(.required, for: .vertical)
    }
    required init?(coder: NSCoder) { nil }

    private var source: String?
    func setMarkdown(_ markdown: String, color: UIColor = .label) {
        guard markdown != source else { return }
        source = markdown
        attributedText = CoachMarkdown.attributed(markdown, color: color)
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory, let source {
            self.source = nil
            setMarkdown(source)
        }
    }
}

/// Splits GFM pipe tables from prose without interpreting ordinary pipe characters as a table.
enum CoachMarkdownBlocks {
    struct Table: Equatable {
        var header: [String]
        var rows: [[String]]
    }
    enum Block: Equatable {
        case text(String)
        case table(Table)
    }

    static func parse(_ source: String) -> [Block] {
        let lines = source.components(separatedBy: "\n")
        var blocks: [Block] = []
        var prose: [String] = []
        var index = 0
        var inFence = false
        func flush() {
            if !prose.isEmpty { blocks.append(.text(prose.joined(separator: "\n"))); prose.removeAll() }
        }
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { inFence.toggle() }
            if !inFence, index + 1 < lines.count,
               let header = cells(line), let separators = cells(lines[index + 1]),
               header.count == separators.count, separators.allSatisfy(isSeparator) {
                flush()
                index += 2
                var rows: [[String]] = []
                while index < lines.count, let row = cells(lines[index]) {
                    rows.append(Array((row + Array(repeating: "", count: header.count)).prefix(header.count)))
                    index += 1
                }
                blocks.append(.table(Table(header: header, rows: rows)))
                continue
            }
            prose.append(line)
            index += 1
        }
        flush()
        return blocks
    }

    private static func isSeparator(_ value: String) -> Bool {
        let value = value.trimmingCharacters(in: .whitespaces)
        let core = value.dropFirst(value.hasPrefix(":") ? 1 : 0).dropLast(value.hasSuffix(":") ? 1 : 0)
        return core.count >= 3 && core.allSatisfy { $0 == "-" }
    }

    private static func cells(_ line: String) -> [String]? {
        var parts: [String] = []
        var cell = ""
        var escaped = false
        var code = false
        var sawPipe = false
        var endedWithDelimiter = false
        for character in line {
            if escaped {
                if character != "|" { cell.append("\\") }
                cell.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "`" {
                code.toggle()
                cell.append(character)
            } else if character == "|" && !code {
                sawPipe = true
                parts.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
                endedWithDelimiter = true
                continue
            } else { cell.append(character) }
            if !character.isWhitespace { endedWithDelimiter = false }
        }
        if escaped { cell.append("\\") }
        guard sawPipe else { return nil }
        parts.append(cell.trimmingCharacters(in: .whitespaces))
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|"), !parts.isEmpty { parts.removeFirst() }
        if endedWithDelimiter, !parts.isEmpty { parts.removeLast() }
        return parts.isEmpty ? nil : parts
    }
}

/// A response can mix selectable prose and tables; wide tables scroll independently.
final class CoachMarkdownView: UIView {
    var extraMenu: (() -> [UIMenuElement])?
    private let stack = CoachStyle.stack([], spacing: 10)
    private var source: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        pin(stack)
    }
    required init?(coder: NSCoder) { nil }

    func setMarkdown(_ markdown: String) {
        guard source != markdown else { return }
        source = markdown
        let blocks = CoachMarkdownBlocks.parse(markdown)
        // Keep the text view stable during ordinary streaming, as before.
        if blocks.count == 1, case .text(let text) = blocks[0],
           stack.arrangedSubviews.count == 1, let view = stack.arrangedSubviews[0] as? CoachTextView {
            view.setMarkdown(text)
            return
        }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for block in blocks {
            switch block {
            case .text(let text):
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let view = CoachTextView()
                view.setMarkdown(text)
                view.extraMenu = { [weak self] in self?.extraMenu?() ?? [] }
                stack.addArrangedSubview(view)
            case .table(let table):
                stack.addArrangedSubview(CoachMarkdownTableView(table: table))
            }
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory, let source {
            self.source = nil
            setMarkdown(source)
        }
    }
}

final class CoachMarkdownTableView: UIScrollView {
    init(table: CoachMarkdownBlocks.Table) {
        super.init(frame: .zero)
        showsHorizontalScrollIndicator = true
        showsVerticalScrollIndicator = false
        accessibilityLabel = "Table, \(table.header.count) columns, \(table.rows.count) rows"
        let grid = CoachStyle.stack([], spacing: 0)
        grid.layer.borderWidth = 1 / max(1, traitCollection.displayScale)
        registerForTraitChanges([UITraitDisplayScale.self]) { [weak grid] (table: CoachMarkdownTableView, _) in
            grid?.layer.borderWidth = 1 / max(1, table.traitCollection.displayScale)
        }
        grid.layer.borderColor = UIColor.separator.cgColor
        grid.layer.cornerRadius = 8
        grid.clipsToBounds = true
        grid.translatesAutoresizingMaskIntoConstraints = false
        addSubview(grid)
        let preferredWidth = grid.widthAnchor.constraint(equalToConstant: CGFloat(table.header.count) * 140)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            grid.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            grid.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            grid.heightAnchor.constraint(equalTo: frameLayoutGuide.heightAnchor),
            grid.widthAnchor.constraint(greaterThanOrEqualTo: frameLayoutGuide.widthAnchor),
            preferredWidth,
        ])
        for (rowIndex, row) in ([table.header] + table.rows).enumerated() {
            let horizontal = CoachStyle.stack([], axis: .horizontal, spacing: 0, alignment: .fill)
            horizontal.distribution = .fillEqually
            if rowIndex == 0 { horizontal.backgroundColor = .secondarySystemBackground }
            for (column, text) in row.enumerated() {
                let label = UILabel()
                label.numberOfLines = 0
                label.adjustsFontForContentSizeCategory = true
                label.attributedText = CoachMarkdown.attributed(rowIndex == 0 ? "**\(text)**" : text)
                label.accessibilityLabel = rowIndex == 0 ? text : "\(table.header[column]): \(text)"
                let cell = UIView()
                cell.pin(label, insets: .init(top: 10, leading: 12, bottom: 10, trailing: 12))
                cell.widthAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
                horizontal.addArrangedSubview(cell)
            }
            if rowIndex > 0 {
                let separator = UIView()
                separator.backgroundColor = .separator
                separator.hairlineHeight().isActive = true
                grid.addArrangedSubview(separator)
            }
            grid.addArrangedSubview(horizontal)
        }
    }
    required init?(coder: NSCoder) { nil }
}

// MARK: - Messages

final class CoachUserBubbleView: UIView, UIContextMenuInteractionDelegate {
    private let text = CoachTextView()
    private let attachmentsLabel = CoachStyle.label(font: .preferredFont(forTextStyle: .footnote).withWeight(.medium), color: UIColor.white.withAlphaComponent(0.7), lines: 0)
    private let bubble = UIView()
    private var content = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        bubble.backgroundColor = CoachStyle.userBubble
        bubble.layer.cornerRadius = 18
        bubble.layer.cornerCurve = .continuous
        attachmentsLabel.isHidden = true
        bubble.pin(CoachStyle.stack([attachmentsLabel, text], spacing: 6), insets: .init(top: 10, leading: 14, bottom: 10, trailing: 14))
        bubble.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bubble)
        NSLayoutConstraint.activate([
            bubble.topAnchor.constraint(equalTo: topAnchor), bubble.bottomAnchor.constraint(equalTo: bottomAnchor),
            bubble.trailingAnchor.constraint(equalTo: trailingAnchor),
            bubble.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 44),
        ])
        text.isSelectable = false
        bubble.addInteraction(UIContextMenuInteraction(delegate: self))
    }
    required init?(coder: NSCoder) { nil }

    func configure(_ content: String, attachments: [String] = []) {
        self.content = content
        text.setMarkdown(content, color: .white)
        text.accessibilityLabel = "You: \(content)"
        text.isHidden = content.isEmpty
        let symbol = NSTextAttachment(image: UIImage(systemName: "paperclip", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))!.withTintColor(UIColor.white.withAlphaComponent(0.7), renderingMode: .alwaysOriginal))
        let line = NSMutableAttributedString(attachment: symbol)
        line.append(NSAttributedString(string: " " + attachments.joined(separator: ", ")))
        attachmentsLabel.attributedText = line
        attachmentsLabel.isHidden = attachments.isEmpty
        attachmentsLabel.accessibilityLabel = "Attached: " + attachments.joined(separator: ", ")
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(actionProvider: { [content] _ in
            UIMenu(children: [UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in UIPasteboard.general.string = content }])
        })
    }
}

struct CoachMessageActions {
    var copy: (CoachChatMessage) -> Void
    /// Nil when answers can't be regenerated (server-owned history, like web).
    var regenerate: (() -> Void)?
    var modelName: (String?) -> String?
    var cards: CoachCardActions
    /// Sends a suggested follow-up shown under the latest reply.
    var sendFollowUp: (String) -> Void = { _ in }
    /// Lines for the planning view shown while Coach builds a workout plan.
    var planningTraces: () -> [NSAttributedString] = { [] }
}

/// Assistant answer: tool rows, prose and cards. Updates in place while
/// streaming. Copy, regenerate and the response details sit in the menu shown
/// by holding the answer or selecting its text. Follow-ups live in the chip
/// row above the composer.
final class CoachAssistantMessageView: UIView, UIEditMenuInteractionDelegate {
    private let stack = CoachStyle.stack([], spacing: 6)
    private let toolSummary = CoachToolSummaryView()
    private var toolStack: UIStackView { toolSummary.rows }
    private let partsStack = CoachStyle.stack([], spacing: 10)
    private var toolRows: [UUID: CoachToolCallRow] = [:]
    private var partViews: [(key: String, part: CoachInlinePart, view: UIView)] = []
    /// The "Plan this session" thinking view, while Coach builds a plan.
    private var planning: PlanSessionPromptView?
    private var planningHeight: NSLayoutConstraint?
    private var isDismissingPlan = false
    private var planningStartedAt: Date?
    private let stopped = CoachStyle.label(AppLanguage.text("Stopped"), font: .preferredFont(forTextStyle: .caption1), color: .secondaryLabel)
    private let actions: CoachMessageActions
    private let isMusclePrompt: Bool
    private var message: CoachChatMessage?
    private var isLast = false
    private var isSending = false
    private lazy var editMenu = UIEditMenuInteraction(delegate: self)
    private let followUps = CoachStyle.stack([])
    private var shownFollowUps: [String] = []

    init(actions: CoachMessageActions, isMusclePrompt: Bool) {
        self.actions = actions
        self.isMusclePrompt = isMusclePrompt
        super.init(frame: .zero)
        stack.addArrangedSubview(toolSummary)
        stack.addArrangedSubview(partsStack)
        stack.addArrangedSubview(stopped)
        stack.addArrangedSubview(followUps)
        stack.setCustomSpacing(10, after: partsStack)
        followUps.isHidden = true
        stopped.isHidden = true
        pin(stack)
        // A small menu at the finger, like the one for selected text; a context
        // menu would lift and shrink the whole answer as its preview.
        addInteraction(editMenu)
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(held(_:))))
    }
    required init?(coder: NSCoder) { nil }

    func configure(_ message: CoachChatMessage, isSending: Bool, isLast: Bool, animated: Bool) {
        self.message = message
        self.isLast = isLast
        self.isSending = isSending
        let isPlanning = updatePlanning(message.activity, isSending: isSending)
        let isWriting = !message.content.isEmpty || message.activity.contains { $0.kind == .response && $0.status == .running }
        let parts = CoachInlineContent.parse(message.content, isStreaming: isSending)
        let usesBodyMap = isSending && !isPlanning &&
            (isMusclePrompt || CoachActivity.showsMuscleActivity(message.activity, parts: parts))
        updateTools(message.activity, isSending: isSending, isWriting: isWriting, isPlanning: isPlanning,
                    usesBodyMap: usesBodyMap, animated: animated)
        updateParts(parts, animated: animated)

        stopped.isHidden = isSending || !message.incomplete
        showFollowUps(isLast && !isSending ? message.followUps : [], animated: animated)
    }

    private static let planTools: Set<String> = ["sgym_plan_workout", "sgym_revise_plan"]

    /// Shows the same planning view as "Plan this session" from the moment
    /// Coach starts planning (workout recommendation or the plan tool) until
    /// the plan is saved; the plan card then takes its place. Returns whether
    /// it is showing, so the status row can defer to the planning animation.
    private func updatePlanning(_ activity: [CoachActivityStep], isSending: Bool) -> Bool {
        if isDismissingPlan { return true }
        let tools = activity.filter { $0.kind == .tool }
        let planStep = tools.last { Self.planTools.contains($0.tool ?? "") }
        let started = tools.contains { $0.tool == "sgym_workout_recommendation" } || planStep != nil
        let saved = planStep.map { $0.status != .running } ?? false

        if let planning {
            guard planning.isBusy, !saved, isSending else {
                if saved, planStep?.status == .done, let startedAt = planningStartedAt {
                    PlanTiming.record(Date().timeIntervalSince(startedAt), .coach)
                }
                dismissPlanning(planning, finished: planStep?.status == .done)
                return true
            }
            return true
        }
        guard isSending, started, !saved else { return false }
        let view = PlanSessionPromptView()
        view.translatesAutoresizingMaskIntoConstraints = false
        let height = view.heightAnchor.constraint(equalToConstant: 68)
        height.isActive = true
        view.onHeightChange = { [weak self, weak view] in
            guard let self, let view else { return }
            self.planningHeight?.constant = view.preferredHeight
            let animate = self.window != nil && !UIAccessibility.isReduceMotionEnabled
            UIView.animate(withDuration: animate ? 0.4 : 0, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.superview?.superview?.layoutIfNeeded()
            }
        }
        let index = (stack.arrangedSubviews.firstIndex(of: partsStack) ?? 1) + 1
        stack.insertArrangedSubview(view, at: index)
        stack.setCustomSpacing(12, after: partsStack)
        planning = view
        planningHeight = height
        planningStartedAt = Date()
        view.start(traces: actions.planningTraces(), expected: PlanTiming.expected(.coach))
        height.constant = view.preferredHeight
        view.blurIn(delay: 0.05)
        return true
    }

    private func dismissPlanning(_ view: PlanSessionPromptView, finished: Bool) {
        isDismissingPlan = true
        planningHeight = nil
        planningStartedAt = nil
        let remove = { [weak self, weak view] in
            guard let view else { return }
            view.blurOut {
                UIView.animate(withDuration: 0.3) {
                    view.isHidden = true
                    self?.superview?.superview?.layoutIfNeeded()
                } completion: { _ in
                    view.removeFromSuperview()
                    guard let self else { return }
                    self.planning = nil
                    self.isDismissingPlan = false
                    if let message = self.message {
                        self.configure(message, isSending: self.isSending, isLast: self.isLast, animated: true)
                    }
                }
            }
        }
        if finished, view.isBusy {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            view.finish(completion: remove)
        } else {
            remove()
        }
    }

    /// Next questions listed under the latest reply, where the eye already is.
    private func showFollowUps(_ prompts: [String], animated: Bool) {
        guard prompts != shownFollowUps else { return }
        shownFollowUps = prompts
        followUps.arrangedSubviews.forEach { $0.removeFromSuperview() }
        followUps.isHidden = prompts.isEmpty
        for prompt in prompts {
            let rule = UIView()
            rule.backgroundColor = UIColor.separator.withAlphaComponent(0.4)
            rule.hairlineHeight().isActive = true
            let row = PressableControl()
            row.pressedScale = 1
            row.pressedAlpha = 0.5
            let arrow = UIImageView(image: UIImage(systemName: "arrow.turn.down.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .medium)))
            arrow.tintColor = .tertiaryLabel
            arrow.setContentHuggingPriority(.required, for: .horizontal)
            let label = CoachStyle.label(prompt, font: .preferredFont(forTextStyle: .subheadline), color: .secondaryLabel, lines: 2)
            let content = CoachStyle.stack([arrow, label], axis: .horizontal, spacing: 10, alignment: .center)
            content.isUserInteractionEnabled = false
            row.pin(content, insets: .init(top: 11, leading: 2, bottom: 11, trailing: 0))
            row.addAction(UIAction { [weak self] _ in self?.actions.sendFollowUp(prompt) }, for: .touchUpInside)
            row.isAccessibilityElement = true
            row.accessibilityTraits = .button
            row.accessibilityLabel = prompt
            followUps.addArrangedSubview(rule)
            followUps.addArrangedSubview(row)
        }
        if animated, !prompts.isEmpty { CoachStyle.reveal(followUps) }
    }

    /// Copy and regenerate, for the hold menu and the text-selection menu.
    private func menuElements() -> [UIMenuElement] {
        guard let message, !isSending, !message.content.isEmpty else { return [] }
        var items: [UIMenuElement] = [UIAction(title: AppLanguage.text("Copy response"), image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.actions.copy(message) }]
        if isLast, let regenerate = actions.regenerate {
            items.append(UIAction(title: AppLanguage.text("Regenerate"), image: UIImage(systemName: "arrow.clockwise")) { _ in regenerate() })
        }
        return items
    }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, !menuElements().isEmpty else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        editMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: gesture.location(in: self)))
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
        UIMenu(children: menuElements())
    }

    private func updateTools(_ activity: [CoachActivityStep], isSending: Bool, isWriting: Bool, isPlanning: Bool,
                             usesBodyMap: Bool, animated: Bool) {
        let steps = activity.filter { $0.kind == .tool }
        for step in steps {
            if let row = toolRows[step.id] {
                if row.step != step || isSending == false { row.update(step: step, isSending: isSending) }
            } else {
                let row = CoachToolCallRow(step: step, isSending: isSending)
                toolRows[step.id] = row
                toolStack.addArrangedSubview(row)
            }
        }
        let ids = Set(steps.map(\.id))
        for (id, row) in toolRows where !ids.contains(id) { row.removeFromSuperview(); toolRows[id] = nil }
        toolSummary.update(steps, isSending: isSending, isWriting: isWriting, isPlanning: isPlanning,
                           usesBodyMap: usesBodyMap, animated: animated)
    }

    private func updateParts(_ parts: [CoachInlinePart], animated: Bool) {
        for (index, part) in parts.enumerated() {
            if index < partViews.count, partViews[index].key == part.kindKey {
                guard partViews[index].part != part else { continue }
                if case .text(let text) = part, let view = partViews[index].view as? CoachMarkdownView {
                    view.setMarkdown(text)
                    partViews[index].part = part
                    continue
                }
            }
            // A different kind (or a finished card) replaces this slot and everything after it.
            while partViews.count > index { partViews.removeLast().view.removeFromSuperview() }
            let view = makeView(for: part)
            partsStack.insertArrangedSubview(view, at: index)
            partViews.append((part.kindKey, part, view))
            if animated {
                if let suggestions = view as? CoachExerciseSuggestionsView { suggestions.reveal() } else { CoachStyle.reveal(view) }
            }
        }
        while partViews.count > parts.count { partViews.removeLast().view.removeFromSuperview() }
    }

    private func makeView(for part: CoachInlinePart) -> UIView {
        switch part {
        case .text(let text):
            let view = CoachMarkdownView()
            view.setMarkdown(text)
            view.extraMenu = { [weak self] in self?.menuElements() ?? [] }
            return view
        case .placeholder(let kind):
            return CoachCardPlaceholderView(kind: kind)
        case .card(let card):
            return CoachCardViews.view(for: card, actions: actions.cards)
        }
    }
}

// MARK: - Bottom bar

/// One-tap prompts above the composer (SGym's suggested prompts): glass
/// capsules matching the composer below them.
final class CoachSuggestionStrip: UIScrollView {
    static let prompts = [
        "What should I train today?",
        "How am I progressing?",
        "Show my weekly targets",
        "Which muscles need more work?",
        "Give me a recovery plan",
    ]
    var onSelect: ((String) -> Void)?
    private let row = CoachStyle.stack([], axis: .horizontal, spacing: 8)
    private var current: [String]?
    var isEnabled = true { didSet { row.arrangedSubviews.forEach { ($0 as? UIControl)?.isEnabled = isEnabled; $0.alpha = isEnabled ? 1 : 0.55 } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsHorizontalScrollIndicator = false
        // Glass shadows need room; the row is inset so nothing clips.
        clipsToBounds = false
        contentInset = .zero
        addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor), row.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor), row.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            row.heightAnchor.constraint(equalTo: frameLayoutGuide.heightAnchor),
            heightAnchor.constraint(equalToConstant: 44),
        ])
        setPrompts(Self.prompts)
    }

    /// Swaps the chips (starter prompts, or the latest reply's follow-ups).
    func setPrompts(_ prompts: [String]) {
        guard prompts != current else { return }
        current = prompts
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for prompt in prompts {
            var config: UIButton.Configuration
            if #available(iOS 26.0, *) {
                config = .glass()
            } else {
                config = .filled()
                config.baseBackgroundColor = Theme.surface
                config.background.strokeColor = CoachStyle.hairline
                config.background.strokeWidth = 0.7
            }
            config.cornerStyle = .capsule
            config.attributedTitle = AttributedString(prompt, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 14, weight: .medium)]))
            config.baseForegroundColor = .label
            config.titleLineBreakMode = .byTruncatingTail
            config.contentInsets = .init(top: 8, leading: 14, bottom: 8, trailing: 14)
            let button = UIButton(configuration: config)
            button.isEnabled = isEnabled
            button.alpha = isEnabled ? 1 : 0.55
            button.addAction(UIAction { [weak self] _ in self?.onSelect?(prompt) }, for: .touchUpInside)
            row.addArrangedSubview(button)
        }
        setContentOffset(CGPoint(x: -contentInset.left, y: 0), animated: false)
    }
    required init?(coder: NSCoder) { nil }
}

/// "Coach unavailable · Retry ✕" banner above the composer.
final class CoachNoticeView: UIView {
    var onRetry: (() -> Void)?
    var onDismiss: (() -> Void)?
    private let icon = UIImageView()
    private let title = CoachStyle.label(font: .systemFont(ofSize: 13, weight: .semibold))
    private let detail = CoachStyle.label(font: .systemFont(ofSize: 12), color: .secondaryLabel, lines: 2)
    private let retry = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        let background = GlassBackgroundView(shape: .rounded(16))
        background.frame = bounds
        background.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(background)
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.8
        layer.borderColor = CoachStyle.hairline.cgColor
        icon.preferredSymbolConfiguration = .init(pointSize: 16, weight: .semibold)
        icon.setContentHuggingPriority(.required, for: .horizontal)

        var retryConfig = UIButton.Configuration.filled()
        retryConfig.image = UIImage(systemName: "arrow.clockwise", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        retryConfig.imagePadding = 4
        retryConfig.attributedTitle = AttributedString("Retry", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 12, weight: .semibold)]))
        retryConfig.baseForegroundColor = .label
        retryConfig.baseBackgroundColor = UIColor.label.withAlphaComponent(0.1)
        retryConfig.cornerStyle = .capsule
        retryConfig.contentInsets = .init(top: 5, leading: 10, bottom: 5, trailing: 10)
        retry.configuration = retryConfig
        retry.addAction(UIAction { [weak self] _ in self?.onRetry?() }, for: .touchUpInside)

        var closeConfig = UIButton.Configuration.filled()
        closeConfig.image = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))
        closeConfig.baseForegroundColor = .secondaryLabel
        closeConfig.baseBackgroundColor = UIColor.label.withAlphaComponent(0.06)
        closeConfig.cornerStyle = .capsule
        closeConfig.contentInsets = .init(top: 7, leading: 7, bottom: 7, trailing: 7)
        let close = UIButton(configuration: closeConfig)
        close.accessibilityLabel = "Dismiss notification"
        close.addAction(UIAction { [weak self] _ in self?.onDismiss?() }, for: .touchUpInside)

        let texts = CoachStyle.stack([title, detail], spacing: 2)
        let row = CoachStyle.stack([icon, texts, retry, close], axis: .horizontal, spacing: 10, alignment: .center)
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = .init(top: 10, leading: 14, bottom: 10, trailing: 12)
        pin(row)
    }
    required init?(coder: NSCoder) { nil }

    func configure(message: String, cancelled: Bool, canRetry: Bool) {
        icon.image = UIImage(systemName: cancelled ? "info.circle.fill" : "exclamationmark.circle.fill")
        icon.tintColor = cancelled ? .secondaryLabel : .systemOrange
        title.text = cancelled ? "Response stopped" : "Coach unavailable"
        detail.text = message
        retry.isHidden = !canRetry
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        layer.borderColor = CoachStyle.hairline.resolvedColor(with: traitCollection).cgColor
    }
}

/// Glass composer: a growing text field, the model pill and a round send/stop button.
final class CoachComposerView: UIView, UITextViewDelegate {
    let textView = UITextView()
    let modelButton = UIButton(type: .system)
    let sendButton = UIButton(type: .custom)
    /// Adds screenshots or data files; its menu is set by Coach.
    let attachButton = UIButton(type: .system)
    var onSend: (() -> Void)?
    var onTextChange: (() -> Void)?
    var onRemoveAttachment: ((UUID) -> Void)? {
        get { attachmentStrip.onRemove }
        set { attachmentStrip.onRemove = newValue }
    }
    private let placeholder = CoachStyle.label("Ask SGym…", font: .preferredFont(forTextStyle: .body), color: .placeholderText, lines: 0)
    private let attachmentStrip = CoachAttachmentStrip()
    private var heightConstraint: NSLayoutConstraint!
    private var textTopToEdge: NSLayoutConstraint!
    private var textTopToStrip: NSLayoutConstraint!
    var isSending = false { didSet { updateSend() } }
    var attachments: [CoachAttachment] = [] {
        didSet {
            attachmentStrip.configure(attachments)
            let show = !attachments.isEmpty
            attachmentStrip.isHidden = !show
            textTopToEdge.isActive = !show
            textTopToStrip.isActive = show
            updateSend()
            onTextChange?()
        }
    }
    /// Text or ready attachments to send, and nothing still being read.
    var canSend: Bool { (!trimmedText.isEmpty || !attachments.isEmpty) && attachments.allSatisfy(\.isReady) }

    var text: String {
        get { textView.text ?? "" }
        set { textView.text = newValue; textDidChange() }
    }
    var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let glass = GlassBackgroundView(shape: .rounded(24))
        glass.frame = bounds
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(glass)
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.8
        layer.borderColor = CoachStyle.hairline.cgColor

        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.isScrollEnabled = false
        textView.delegate = self
        textView.returnKeyType = .send
        textView.accessibilityLabel = "Message to Coach"
        placeholder.isUserInteractionEnabled = false

        var modelConfig = UIButton.Configuration.filled()
        modelConfig.baseBackgroundColor = UIColor.label.withAlphaComponent(0.06)
        modelConfig.baseForegroundColor = .secondaryLabel
        modelConfig.cornerStyle = .capsule
        modelConfig.image = UIImage(systemName: "sparkles", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        modelConfig.imagePadding = 5
        modelConfig.contentInsets = .init(top: 6, leading: 10, bottom: 6, trailing: 10)
        modelButton.configuration = modelConfig
        modelButton.showsMenuAsPrimaryAction = true
        modelButton.accessibilityLabel = "Model"
        setModelTitle("Model")

        sendButton.backgroundColor = CoachStyle.sendFill
        sendButton.tintColor = CoachStyle.sendGlyph
        sendButton.layer.cornerRadius = 22
        sendButton.addAction(UIAction { [weak self] _ in self?.onSend?() }, for: .touchUpInside)

        var attachConfig = UIButton.Configuration.filled()
        attachConfig.baseBackgroundColor = UIColor.label.withAlphaComponent(0.06)
        attachConfig.baseForegroundColor = .secondaryLabel
        attachConfig.cornerStyle = .capsule
        attachConfig.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        attachConfig.contentInsets = .init(top: 7, leading: 8, bottom: 7, trailing: 8)
        attachButton.configuration = attachConfig
        attachButton.showsMenuAsPrimaryAction = true
        attachButton.accessibilityLabel = "Add screenshots or data"
        attachmentStrip.isHidden = true

        let bottom = CoachStyle.stack([attachButton, modelButton, UIView(), sendButton], axis: .horizontal, spacing: 8, alignment: .center)
        for view in [attachmentStrip, textView, placeholder, bottom] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        heightConstraint = textView.heightAnchor.constraint(equalToConstant: 22)
        textTopToEdge = textView.topAnchor.constraint(equalTo: topAnchor, constant: 13)
        textTopToStrip = textView.topAnchor.constraint(equalTo: attachmentStrip.bottomAnchor, constant: 10)
        NSLayoutConstraint.activate([
            textTopToEdge,
            attachmentStrip.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            attachmentStrip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            attachmentStrip.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            textView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            textView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            heightConstraint,
            placeholder.leadingAnchor.constraint(equalTo: textView.leadingAnchor),
            placeholder.trailingAnchor.constraint(equalTo: textView.trailingAnchor),
            placeholder.topAnchor.constraint(equalTo: textView.topAnchor),
            bottom.topAnchor.constraint(equalTo: textView.bottomAnchor, constant: 8),
            bottom.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            bottom.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            bottom.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            sendButton.widthAnchor.constraint(equalToConstant: 44),
            sendButton.heightAnchor.constraint(equalToConstant: 44),
        ])
        updateSend()
    }
    required init?(coder: NSCoder) { nil }

    func setModelTitle(_ title: String) {
        var config = modelButton.configuration
        var attributed = AttributedString(title)
        attributed.font = .systemFont(ofSize: 12, weight: .medium)
        config?.attributedTitle = attributed
        config?.indicator = .popup
        modelButton.configuration = config
        modelButton.accessibilityValue = title
    }

    func textViewDidChange(_ textView: UITextView) { textDidChange() }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        // Return sends; Shift-Return from a hardware keyboard still adds a line.
        guard text == "\n" else { return true }
        if isSending { return false }
        onSend?()
        return false
    }

    private func textDidChange() {
        placeholder.isHidden = !text.isEmpty
        updateTextHeight()
        updateSend()
        onTextChange?()
    }

    private func updateTextHeight() {
        let lineHeight = textView.font?.lineHeight ?? 22
        let width = textView.bounds.width > 0 ? textView.bounds.width : 300
        let size = CGSize(width: width, height: .greatestFiniteMagnitude)
        let lines: CGFloat = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 3 : 5
        let limit = ceil(lineHeight * lines)
        let fitting = text.isEmpty ? placeholder.sizeThatFits(size).height : textView.sizeThatFits(size).height
        textView.isScrollEnabled = fitting > limit
        let height = max(ceil(lineHeight), min(ceil(fitting), limit))
        if heightConstraint.constant != height { heightConstraint.constant = height }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateTextHeight()
    }

    private func updateSend() {
        let symbol = isSending ? "stop.fill" : "arrow.up"
        sendButton.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)), for: .normal)
        let enabled = isSending || canSend
        attachButton.isEnabled = !isSending
        sendButton.isEnabled = enabled
        sendButton.alpha = enabled ? 1 : 0.35
        sendButton.accessibilityLabel = isSending ? "Stop response" : "Send message"
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        layer.borderColor = CoachStyle.hairline.resolvedColor(with: traitCollection).cgColor
    }
}

extension UIView {
    /// Adds `view` edge to edge (with insets) using Auto Layout.
    func pin(_ view: UIView, insets: NSDirectionalEdgeInsets = .zero) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor, constant: insets.top),
            view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: insets.leading),
            view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -insets.trailing),
            view.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -insets.bottom),
        ])
    }
}
