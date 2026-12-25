import SwiftUI
import UIKit

extension SetSummary {
    enum Style {
        case compact, detail

        var textStyle: UIFont.TextStyle { self == .compact ? .footnote : .subheadline }
        var pointSize: CGFloat { self == .compact ? 13 : 15 }

        func font(for traits: UITraitCollection) -> UIFont {
            UIFontMetrics(forTextStyle: textStyle).scaledFont(
                for: .rounded(pointSize, .medium), compatibleWith: traits
            )
        }
    }

    static let mutedColor = UIColor { traits in
        UIColor.label.resolvedColor(with: traits).withAlphaComponent(0.50)
    }

    /// The ranges cover complete set entries. Interactive lists use them to
    /// hit-test the displayed text without deriving offsets from another format.
    func rendered(
        font: UIFont, color: UIColor = .label, muted: UIColor = SetSummary.mutedColor,
        separator: String = ", "
    ) -> (text: NSAttributedString, ranges: [NSRange]) {
        let result = NSMutableAttributedString()
        let roundedFont = font.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
        let secondary: [NSAttributedString.Key: Any] = [.font: UIFont.rounded(font.pointSize, .regular), .foregroundColor: muted]
        let primary: [NSAttributedString.Key: Any] = [.font: roundedFont, .foregroundColor: color]
        var ranges: [NSRange] = []
        for entry in entries {
            if !ranges.isEmpty { result.append(NSAttributedString(string: separator, attributes: secondary)) }
            let start = result.length
            for run in entry.runs {
                result.append(NSAttributedString(string: run.text, attributes: run.isValue ? primary : secondary))
            }
            ranges.append(NSRange(location: start, length: result.length - start))
        }
        return (result, ranges)
    }

    func attributedText(
        font: UIFont, color: UIColor = .label, muted: UIColor = SetSummary.mutedColor,
        separator: String = ", ", following: [String] = []
    ) -> NSAttributedString {
        let text = rendered(font: font, color: color, muted: muted, separator: separator).text
        guard !following.isEmpty else { return text }
        let result = NSMutableAttributedString(attributedString: text)
        let annotations = [.font: font.withWeight(.regular), .foregroundColor: UIColor.secondaryLabel] as [NSAttributedString.Key: Any]
        for line in following {
            result.append(NSAttributedString(string: "\n" + line, attributes: annotations))
        }
        return result
    }
}

/// Retains the set values so the view can refresh units and Dynamic Type.
final class SetSummaryLabel: UILabel {
    private let makeSummary: () -> SetSummary
    private let style: SetSummary.Style

    init(style: SetSummary.Style = .detail, summary: @escaping () -> SetSummary) {
        self.style = style
        makeSummary = summary
        super.init(frame: .zero)
        numberOfLines = 0
        lineBreakMode = .byWordWrapping
        lineBreakStrategy = []
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (label: SetSummaryLabel, _) in
            label.render()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(render), name: WeightUnit.didChange, object: nil)
        render()
    }

    required init?(coder: NSCoder) { nil }

    @objc private func render() {
        let summary = makeSummary()
        attributedText = summary.attributedText(font: style.font(for: traitCollection))
        accessibilityLabel = summary.accessibilityLabel
        accessibilityLanguage = AppLanguage.usesUkrainian ? "uk" : "en"
        isHidden = summary.entries.isEmpty
    }
}

struct SetSummaryText: View {
    var sets: [SetSummary.Set]
    var collapse = false
    var style: SetSummary.Style = .detail
    @AppStorage(WeightUnit.preferenceKey) private var unit: WeightUnit = .pounds

    private var summary: SetSummary {
        SetSummary(sets, collapse: collapse, unit: unit)
    }

    var body: some View {
        let summary = summary
        Text(attributedText(summary))
            .font(style == .compact ? .footnote : .subheadline)
            .accessibilityLabel(Text(verbatim: summary.accessibilityLabel))
    }

    private func attributedText(_ summary: SetSummary) -> AttributedString {
        var result = AttributedString()
        for (index, entry) in summary.entries.enumerated() {
            if index > 0 {
                var separator = AttributedString(", ")
                separator.foregroundColor = Color(uiColor: SetSummary.mutedColor)
                result += separator
            }
            for run in entry.runs {
                var text = AttributedString(run.text)
                text.foregroundColor = run.isValue ? .primary : Color(uiColor: SetSummary.mutedColor)
                text.font = Font.system(style == .compact ? .footnote : .subheadline, design: .rounded, weight: run.isValue ? .medium : .regular)
                result += text
            }
        }
        return result
    }
}
