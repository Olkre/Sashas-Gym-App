import SwiftUI
import UIKit

/// A horizontal ruler for body weight: one tick per tenth, the value under the
/// center mark. It opens on the last weigh-in, so logging is a short scroll.
final class BodyWeightDialView: UIView, UIScrollViewDelegate {
    static let spacing: CGFloat = 12

    var onChange: ((Double) -> Void)?
    private let minimum: Int
    private let maximum: Int
    private(set) var tenths: Int
    var value: Double { Double(tenths) / 10 }

    private let scrollView = UIScrollView()
    private let ticks = TickView()
    private let marker = UIView()
    private let fade = CAGradientLayer()
    private let feedback = UISelectionFeedbackGenerator()
    private var settingOffset = false
    private var lastWidth: CGFloat = 0

    init(range: ClosedRange<Double>, value: Double) {
        minimum = Int((range.lowerBound * 10).rounded())
        maximum = Int((range.upperBound * 10).rounded())
        tenths = min(maximum, max(minimum, Int((value * 10).rounded())))
        super.init(frame: .zero)
        scrollView.delegate = self
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast
        addSubview(scrollView)
        ticks.isUserInteractionEnabled = false
        ticks.backgroundColor = .clear
        ticks.minimum = minimum
        ticks.maximum = maximum
        addSubview(ticks)
        marker.backgroundColor = Theme.accent
        marker.layer.cornerRadius = 1.5
        marker.isUserInteractionEnabled = false
        addSubview(marker)
        fade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        fade.locations = [0, 0.18, 0.82, 1]
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        ticks.layer.mask = fade
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = AppLanguage.text("Weight")
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        settingOffset = true
        scrollView.frame = bounds
        ticks.frame = bounds
        fade.frame = ticks.bounds
        marker.frame = CGRect(x: bounds.midX - 1.5, y: 0, width: 3, height: 44)
        scrollView.contentSize = CGSize(width: bounds.width + CGFloat(maximum - minimum) * Self.spacing, height: bounds.height)
        if bounds.width != lastWidth {
            lastWidth = bounds.width
            scrollView.contentOffset.x = offset(for: tenths)
        }
        settingOffset = false
        refresh()
    }

    func setValue(_ value: Double, animated: Bool) {
        let target = min(maximum, max(minimum, Int((value * 10).rounded())))
        guard target != tenths else { return }
        tenths = target
        accessibilityValue = String(format: "%.1f", self.value)
        guard bounds.width > 0 else { return }
        settingOffset = true
        scrollView.setContentOffset(CGPoint(x: offset(for: target), y: 0), animated: animated && !UIAccessibility.isReduceMotionEnabled)
        settingOffset = false
        refresh()
    }

    private func offset(for tenths: Int) -> CGFloat { CGFloat(tenths - minimum) * Self.spacing }

    private func refresh() {
        ticks.position = CGFloat(minimum) + scrollView.contentOffset.x / Self.spacing
        ticks.setNeedsDisplay()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        refresh()
        // Only a finger (or its momentum) changes the value; programmatic moves already set it.
        guard !settingOffset, scrollView.isTracking || scrollView.isDecelerating else { return }
        let current = min(maximum, max(minimum, Int(ticks.position.rounded())))
        guard current != tenths else { return }
        tenths = current
        accessibilityValue = String(format: "%.1f", value)
        feedback.selectionChanged()
        onChange?(value)
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        targetContentOffset.pointee.x = (targetContentOffset.pointee.x / Self.spacing).rounded() * Self.spacing
    }

    override func accessibilityIncrement() { step(1) }
    override func accessibilityDecrement() { step(-1) }
    private func step(_ change: Int) {
        setValue(Double(tenths + change) / 10, animated: false)
        onChange?(value)
    }

    private final class TickView: UIView {
        var minimum = 0
        var maximum = 0
        /// The tenth under the center mark, fractional while scrolling.
        var position: CGFloat = 0

        override func draw(_ rect: CGRect) {
            let spacing = BodyWeightDialView.spacing
            let reach = Int(bounds.width / 2 / spacing) + 2
            let center = Int(position.rounded())
            let font = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            for index in max(minimum, center - reach)...max(minimum, min(maximum, center + reach)) {
                let x = bounds.midX + (CGFloat(index) - position) * spacing
                let whole = index % 10 == 0
                let height: CGFloat = whole ? 30 : index % 5 == 0 ? 20 : 12
                (whole ? UIColor.label : UIColor.tertiaryLabel).setFill()
                UIBezierPath(roundedRect: CGRect(x: x - 1, y: 0, width: 2, height: height), cornerRadius: 1).fill()
                if whole {
                    let text = NSAttributedString(string: "\(index / 10)", attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel])
                    let size = text.size()
                    text.draw(at: CGPoint(x: x - size.width / 2, y: 38))
                }
            }
        }

        override func traitCollectionDidChange(_ previous: UITraitCollection?) {
            super.traitCollectionDidChange(previous)
            setNeedsDisplay()
        }
    }
}

struct BodyWeightDial: UIViewRepresentable {
    @Binding var value: Double
    let range: ClosedRange<Double>

    func makeUIView(context: Context) -> BodyWeightDialView {
        let view = BodyWeightDialView(range: range, value: value)
        view.onChange = { value = $0 }
        return view
    }

    func updateUIView(_ view: BodyWeightDialView, context: Context) {
        view.onChange = { value = $0 }
        view.setValue(value, animated: true)
    }
}
