import SwiftUI
import UIKit

struct ProgressChartBar: View {
    let model: ProgressChartBarModel
    var metricStyle: ProgressChartMetricStyle = .strength
    let chartHeight: CGFloat
    let barWidth: CGFloat
    let stackColors: [Color]
    let currentColor: Color
    let isSelected: Bool
    let onPress: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onPress) {
            VStack(spacing: 2) {
                ProgressChartColumn(
                    model: model, metricStyle: metricStyle,
                    stackColors: stackColors, currentColor: currentColor
                )
                .frame(width: barWidth, height: chartHeight)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                Text(model.session.label)
                    .font(.system(size: 11, weight: model.session.isCurrent ? .bold : .regular))
                    .foregroundStyle(model.session.isCurrent ? currentColor : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: barWidth)
            }
            .opacity(isSelected ? 1 : 0.78)
            .scaleEffect(isSelected ? 1 : 0.98)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isSelected)
        }
        .buttonStyle(WorkoutExercisePressButtonStyle())
        .accessibilityLabel(model.session.isCurrent ? "Current session" : model.session.label)
        .accessibilityValue(accessibleSets)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibleSets: String {
        let sets = model.session.sets.map {
            WorkoutMetricFormat.setSummary(reps: $0.reps, weight: $0.weight, style: metricStyle)
        }.joined(separator: ", ")
        let value = model.segments.first?.estimatedOneRepMax.map {
            "Estimated one rep max, \(WorkoutMetricFormat.formatWeight($0.rounded())) pounds, from " + sets
        } ?? sets
        return model.segments.contains(where: \.isPersonalRecord) ? value + ", Personal record" : value
    }
}

/// FastGym's layer-backed chart columns, fed by SGym's existing chart layout.
/// Selection/tooltip changes leave segment layers and labels untouched.
struct ProgressChartColumn: UIViewRepresentable {
    let model: ProgressChartBarModel
    let metricStyle: ProgressChartMetricStyle
    let stackColors: [Color]
    let currentColor: Color

    func makeUIView(context: Context) -> ProgressChartColumnView {
        ProgressChartColumnView()
    }

    func updateUIView(_ view: ProgressChartColumnView, context: Context) {
        let colors = stackColors.map { UIColor(cgColor: $0.resolve(in: context.environment).cgColor) }
        view.update(.init(model: model, metricStyle: metricStyle, colors: colors,
                          currentColor: UIColor(cgColor: currentColor.resolve(in: context.environment).cgColor),
                          textColor: UIColor(cgColor: AppTheme.primaryText.resolve(in: context.environment).cgColor)))
    }
}

final class ProgressChartColumnView: UIView {
    struct Configuration: Equatable {
        let model: ProgressChartBarModel
        let metricStyle: ProgressChartMetricStyle
        let colors: [UIColor]
        let currentColor: UIColor
        let textColor: UIColor
    }

    private var configuration: Configuration?
    private var renderedSize: CGSize = .zero
    private var needsRender = true
    private let personalRecordColor = UIColor(red: 1, green: 0.68, blue: 0.18, alpha: 1)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
        clipsToBounds = false
    }

    required init?(coder: NSCoder) { nil }

    func update(_ configuration: Configuration) {
        guard self.configuration != configuration else { return }
        self.configuration = configuration
        needsRender = true
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0,
              needsRender || renderedSize != bounds.size, let configuration else { return }
        needsRender = false
        renderedSize = bounds.size
        // No implicit Core Animation interpolation when a set changes a column.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        subviews.forEach { $0.removeFromSuperview() }
        layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        render(configuration)
        CATransaction.commit()
    }

    private func render(_ config: Configuration) {
        let model = config.model
        let blue = config.colors.first ?? config.currentColor
        var bottom = bounds.height
        var hasOutsideRecord = false
        for segment in model.segments {
            let frame = CGRect(x: 0, y: bottom - segment.height, width: bounds.width, height: segment.height)
            bottom = frame.minY
            let fill = model.session.isCurrent ? UIColor.clear
                : segment.isPersonalRecord ? personalRecordColor
                : config.colors.isEmpty ? config.currentColor
                : config.colors[min(max(segment.colorIndex, 0), config.colors.count - 1)]
            addShape(frame: frame, top: segment.isTopSegment ? 10 : 0,
                     bottom: segment.isBottomSegment ? 8 : 0, fill: fill)
            if model.session.isCurrent && !segment.isBottomSegment {
                let divider = CALayer()
                divider.backgroundColor = blue.cgColor
                divider.frame = CGRect(x: 0, y: frame.maxY - 1.5, width: bounds.width, height: 1.5)
                layer.addSublayer(divider)
            }

            let fits = segment.height >= CGFloat(segment.labelItems.count) * 14 + 8
            if fits {
                let label = makeLabel(items: segment.labelItems, config: config, outside: false, estimate: segment.estimatedOneRepMax)
                let height = min(label.sizeThatFits(CGSize(width: bounds.width - 4, height: .greatestFiniteMagnitude)).height,
                                 segment.height)
                label.frame = CGRect(x: 2, y: segment.height >= 33 ? frame.minY + 8 : frame.midY - height / 2,
                                     width: bounds.width - 4, height: height)
                addSubview(label)
            } else if segment.height > 0, let item = outsideItem(segment) {
                hasOutsideRecord = hasOutsideRecord || item.isPersonalRecord
                let label = makeLabel(items: [item], config: config, outside: true, estimate: segment.estimatedOneRepMax)
                let size = label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 16))
                label.frame = CGRect(x: (bounds.width - size.width) / 2,
                                     y: frame.minY - 13 - size.height / 2, width: size.width, height: size.height)
                addSubview(label)
            }
        }
        if model.session.isCurrent && model.totalHeight > 0 {
            addShape(frame: CGRect(x: 0, y: bounds.height - model.totalHeight,
                                   width: bounds.width, height: model.totalHeight),
                     top: 10, bottom: 10, fill: .clear, stroke: blue)
        }
        if model.totalHeight > 0 && model.segments.contains(where: \.isPersonalRecord) && !hasOutsideRecord {
            let trophy = UIImageView(image: UIImage(systemName: "trophy.fill",
                                                     withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
            trophy.tintColor = personalRecordColor
            trophy.contentMode = .scaleAspectFit
            trophy.frame = CGRect(x: (bounds.width - 11) / 2,
                                  y: bounds.height - model.totalHeight - 11 * 0.32 - 11, width: 11, height: 11)
            addSubview(trophy)
        }
    }

    private func outsideItem(_ segment: ProgressChartSegment) -> ProgressChartSegmentLabel? {
        segment.labelItems.filter { $0.exerciseSet.reps > 0 }.max { lhs, rhs in
            if lhs.exerciseSet.weight != rhs.exerciseSet.weight { return lhs.exerciseSet.weight < rhs.exerciseSet.weight }
            if lhs.exerciseSet.reps != rhs.exerciseSet.reps { return lhs.exerciseSet.reps < rhs.exerciseSet.reps }
            return lhs.exerciseSet.id < rhs.exerciseSet.id
        }
    }

    private func makeLabel(items: [ProgressChartSegmentLabel], config: Configuration, outside: Bool, estimate: Double? = nil) -> UILabel {
        let label = UILabel()
        label.numberOfLines = items.count
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.62
        let text = NSMutableAttributedString()
        let blue = config.colors.first ?? config.currentColor
        for (index, item) in items.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "\n")) }
            let color = outside ? blue : item.isPersonalRecord ? config.textColor.withAlphaComponent(0.82)
                : config.model.session.isCurrent ? blue : UIColor.white.withAlphaComponent(0.94)
            if outside && item.isPersonalRecord {
                let trophy = NSTextAttachment()
                trophy.image = UIImage(systemName: "trophy.fill")?.withTintColor(personalRecordColor, renderingMode: .alwaysOriginal)
                trophy.bounds = CGRect(x: 0, y: -1, width: 11, height: 11)
                text.append(NSAttributedString(attachment: trophy))
                text.append(NSAttributedString(string: " "))
            }
            let set = item.exerciseSet
            let primary = config.metricStyle.usesTimedMetrics ? WorkoutMetricFormat.durationBarLabel(seconds: set.reps) : "\(set.reps)"
            let secondary = config.metricStyle.usesTimedMetrics ? WorkoutMetricFormat.percentLabel(set.weight) : WorkoutMetricFormat.formatWeight(set.weight)
            let unit = config.metricStyle.usesTimedMetrics ? "%" : "lb"
            let parts: [(String, CGFloat, CGFloat)] = if let estimate {
                [(WorkoutMetricFormat.formatWeight(estimate.rounded()), 11, 1), ("lb", 10, 0.64)]
            } else {
                [(primary, 11, 1), ("@", 11, 0.72), (secondary, 11, 1), (unit, 10, 0.64)]
            }
            for (part, size, alpha) in parts {
                text.append(NSAttributedString(string: part, attributes: [
                    .font: UIFont.systemFont(ofSize: size, weight: .semibold),
                    .foregroundColor: color.withAlphaComponent(color.cgColor.alpha * alpha)
                ]))
            }
        }
        label.attributedText = text
        return label
    }

    private func addShape(frame: CGRect, top: CGFloat, bottom: CGFloat, fill: UIColor, stroke: UIColor? = nil) {
        // Independent radii preserve SGym's rounded top/bottom segment edges.
        let top = min(top, frame.width / 2, frame.height / 2)
        let bottom = min(bottom, frame.width / 2, frame.height / 2)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: frame.minX + top, y: frame.minY))
        path.addLine(to: CGPoint(x: frame.maxX - top, y: frame.minY))
        path.addQuadCurve(to: CGPoint(x: frame.maxX, y: frame.minY + top), controlPoint: CGPoint(x: frame.maxX, y: frame.minY))
        path.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY - bottom))
        path.addQuadCurve(to: CGPoint(x: frame.maxX - bottom, y: frame.maxY), controlPoint: CGPoint(x: frame.maxX, y: frame.maxY))
        path.addLine(to: CGPoint(x: frame.minX + bottom, y: frame.maxY))
        path.addQuadCurve(to: CGPoint(x: frame.minX, y: frame.maxY - bottom), controlPoint: CGPoint(x: frame.minX, y: frame.maxY))
        path.addLine(to: CGPoint(x: frame.minX, y: frame.minY + top))
        path.addQuadCurve(to: CGPoint(x: frame.minX + top, y: frame.minY), controlPoint: CGPoint(x: frame.minX, y: frame.minY))
        path.close()
        let shape = CAShapeLayer()
        shape.path = path.cgPath
        shape.fillColor = fill.cgColor
        shape.strokeColor = stroke?.cgColor
        shape.lineWidth = stroke == nil ? 0 : 1.5
        layer.addSublayer(shape)
    }
}
