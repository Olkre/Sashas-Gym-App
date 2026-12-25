import SwiftUI
import UIKit

// MARK: - TimerRulerPicker
//
// Recreation of the iOS Control Center timer control:
// a black rounded card with a horizontally scrolling tick ruler
// on top, a fixed triangle pointer, and a bottom row with a "Start Timer"
// pill on the left and a large orange MM:SS readout on the right.
// Fine density supports half-minute values like 58:30.
//
// High-performance UIKit Architecture:
// - Uses a native UIScrollView for 120Hz ProMotion momentum scrubbing.
// - Replaces hundreds of SwiftUI tick cell view nodes with a lightweight
//   CoreGraphics ink view drawing only the visible viewport ticks in draw(_ rect:).
// - Replaces SwiftUI scrollTargetBehavior(.viewAligned) with UIKit target-offset snapping.
// - Replaces SwiftUI onScrollGeometryChange with zero-overhead UIScrollViewDelegate callbacks.
// - Replaces SwiftUI LinearGradient edge mask with a GPU-backed CAGradientLayer mask.

/// Density of the timer ruler.
enum TimerRulerDensity: String, CaseIterable, Identifiable {
    /// 1-minute ticks, labels every 5 minutes. Matches the 5/10/15 region.
    case coarse
    /// 15-second ticks, labels every minute. Matches the 51/52/53 region.
    case fine
    /// Coarse below 50 minutes, fine at/above 50 minutes. Matches the video.
    case adaptive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .coarse: "Coarse"
        case .fine: "Fine"
        case .adaptive: "Adaptive"
        }
    }
}

/// Pure highlight math for the ruler. Kept free of SwiftUI so the
/// `TimerRulerHighlightRegression` script and previews can reason about it.
nonisolated enum TimerRulerHighlight {
    /// Distance where ticks/labels reach minimum brightness.
    static let fadeDistance: CGFloat = 200
    /// Distance where edge blur starts (matches the soft edges in the video).
    static let blurStart: CGFloat = 130

    /// 1.0 at center, falling to 0.22 far away.
    static func opacity(distance: CGFloat) -> Double {
        let t = min(1, abs(distance) / fadeDistance)
        return max(0.22, 1 - 0.78 * Double(t))
    }

    /// 0.0 near center, up to ~2.5pt far away for the edge motion-blur feel.
    static func blur(distance: CGFloat) -> CGFloat {
        guard abs(distance) > blurStart else { return 0 }
        return min(2.5, (abs(distance) - blurStart) / 45)
    }

    /// Whether this tick is the centered (selected) one.
    static func isSelected(distance: CGFloat, tolerance: CGFloat) -> Bool {
        abs(distance) < tolerance
    }
}

/// One tick on the ruler.
struct TimerRulerTick: Hashable {
    /// Duration in seconds this tick represents.
    let seconds: TimeInterval
    /// Labeled ticks render taller; minors render shorter.
    let isMajor: Bool
    /// Number text shown above the tick, if any.
    let label: String?
}

/// Horizontal layout of the ruler: tick offsets in content coordinates.
/// Supports mixed strides (adaptive density) via a per-tick offset table.
struct TimerRulerLayout {
    /// Width of every tick bar.
    let tickWidth: CGFloat
    /// Gap after each tick; the last entry is unused.
    let spacings: [CGFloat]
    let ticks: [TimerRulerTick]

    var count: Int { ticks.count }

    /// Leading-edge x of `index` relative to content start.
    func leadingOffset(of index: Int) -> CGFloat {
        var x: CGFloat = 0
        var i = 0
        while i < index {
            x += tickWidth + spacings[i]
            i += 1
        }
        return x
    }

    /// Center x of `index` in scroll-content coordinates.
    func center(of index: Int, leadingInset: CGFloat) -> CGFloat {
        leadingOffset(of: index) + tickWidth / 2 + leadingInset
    }

    /// Total content width excluding the centering insets.
    var contentWidth: CGFloat {
        guard !ticks.isEmpty else { return 0 }
        return leadingOffset(of: count - 1) + tickWidth
    }

    /// Index of the tick nearest to a scroll-center offset (binary search).
    func nearestIndex(to centerX: CGFloat, leadingInset: CGFloat) -> Int {
        guard count > 0 else { return 0 }
        var low = 0
        var high = count - 1
        while low < high {
            let mid = (low + high) / 2
            if center(of: mid, leadingInset: leadingInset) < centerX {
                low = mid + 1
            } else {
                high = mid
            }
        }
        let candidate = min(max(0, low), count - 1)
        if candidate > 0,
           abs(center(of: candidate - 1, leadingInset: leadingInset) - centerX)
           < abs(center(of: candidate, leadingInset: leadingInset) - centerX) {
            return candidate - 1
        }
        return candidate
    }

    /// Snap tolerance for `index` (half the local stride).
    func selectionTolerance(at index: Int) -> CGFloat {
        let after = index < count - 1 ? tickWidth + spacings[index] : tickWidth + (spacings.last ?? 8)
        let before = index > 0 ? tickWidth + spacings[index - 1] : after
        return min(after, before) / 2
    }
}

nonisolated enum TimerRulerTicks {
    static let coarseStep: TimeInterval = 60
    static let fineStep: TimeInterval = 15
    static let adaptiveSwitchMinutes: Int = 50
    static let maxMinutes: Int = 65

    static let tickWidth: CGFloat = 4
    static let coarseSpacing: CGFloat = 8
    static let fineSpacing: CGFloat = 3

    static func makeLayout(density: TimerRulerDensity) -> TimerRulerLayout {
        switch density {
        case .coarse:
            let ticks = strideTicks(step: coarseStep, labelEveryMinutes: 5, majors: false)
            return TimerRulerLayout(
                tickWidth: tickWidth,
                spacings: Array(repeating: coarseSpacing, count: ticks.count),
                ticks: ticks
            )
        case .fine:
            let ticks = strideTicks(step: fineStep, labelEveryMinutes: 1, majors: true)
            return TimerRulerLayout(
                tickWidth: tickWidth,
                spacings: Array(repeating: fineSpacing, count: ticks.count),
                ticks: ticks
            )
        case .adaptive:
            var ticks: [TimerRulerTick] = []
            var spacings: [CGFloat] = []
            var seconds: TimeInterval = 0
            while seconds <= TimeInterval(maxMinutes * 60) {
                let minutes = Int(seconds) / 60
                let isWholeMinute = Int(seconds) % 60 == 0
                let isFineZone = minutes >= adaptiveSwitchMinutes
                let step: TimeInterval = isFineZone ? fineStep : coarseStep
                let label: String?
                if isWholeMinute, seconds > 0 {
                    if isFineZone {
                        label = "\(minutes)"
                    } else {
                        label = minutes % 5 == 0 ? "\(minutes)" : nil
                    }
                } else {
                    label = nil
                }
                // Coarse zone: uniform-height ticks like the recording.
                // Fine zone: tall majors with short 15-second minors.
                let isMajor = isFineZone ? label != nil : true
                ticks.append(TimerRulerTick(seconds: seconds, isMajor: isMajor, label: label))
                spacings.append(isFineZone ? fineSpacing : coarseSpacing)
                seconds += step
            }
            return TimerRulerLayout(tickWidth: tickWidth, spacings: spacings, ticks: ticks)
        }
    }

    private static func strideTicks(step: TimeInterval, labelEveryMinutes: Int, majors: Bool) -> [TimerRulerTick] {
        var ticks: [TimerRulerTick] = []
        var seconds: TimeInterval = 0
        while seconds <= TimeInterval(maxMinutes * 60) {
            let minutes = Int(seconds) / 60
            let isWholeMinute = Int(seconds) % 60 == 0
            let label: String?
            if isWholeMinute, minutes > 0, minutes % labelEveryMinutes == 0 {
                label = "\(minutes)"
            } else {
                label = nil
            }
            ticks.append(TimerRulerTick(seconds: seconds, isMajor: majors ? label != nil : true, label: label))
            seconds += step
        }
        return ticks
    }
}

// MARK: - TimerRulerPicker

struct TimerRulerPicker: View {
    @Binding var selectionSeconds: TimeInterval
    var density: TimerRulerDensity = .adaptive
    var isRunning: Bool = false
    var runningSecondsRemaining: TimeInterval = 0
    var onStart: () -> Void = {}
    var onCancel: () -> Void = {}

    // MARK: - Theme (sampled from the recording)

    private static let cardFill = Color.black
    private static let accentOrange = Color(red: 1.0, green: 0.62, blue: 0.04)
    private static let startPillFill = Color(red: 0.19, green: 0.11, blue: 0.05)

    var body: some View {
        VStack(spacing: 6) {
            TimerRulerNativeViewRepresentable(
                selectionSeconds: $selectionSeconds,
                density: density,
                isRunning: isRunning
            )
            .frame(height: 96)

            pointer
            bottomRow
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .background(Self.cardFill, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .sensoryFeedback(.selection, trigger: selectionSeconds)
    }

    // MARK: - Pointer + bottom row

    private var pointer: some View {
        Image(systemName: "triangle.fill")
            .font(.system(size: 13))
            .foregroundStyle(Self.accentOrange)
            .accessibilityHidden(true)
    }

    private var displayedSeconds: TimeInterval {
        isRunning ? max(0, runningSecondsRemaining) : selectionSeconds
    }

    private var bottomRow: some View {
        HStack {
            Button(isRunning ? "Cancel" : "Start Timer") {
                isRunning ? onCancel() : onStart()
            }
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .foregroundStyle(Self.accentOrange)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Self.startPillFill, in: Capsule())
            .accessibilityLabel(isRunning ? "Cancel timer" : "Start timer")

            Spacer(minLength: 0)

            Text(TimerRulerPicker.format(seconds: displayedSeconds))
                .font(.system(size: 46, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Self.accentOrange)
                .contentTransition(.numericText())
                .animation(.smooth(duration: 0.2), value: displayedSeconds)
                .accessibilityLabel("Timer duration \(TimerRulerPicker.format(seconds: displayedSeconds))")
        }
    }

    static func format(seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}

// MARK: - UIKit Native Ruler Representable

private struct TimerRulerNativeViewRepresentable: UIViewRepresentable {
    @Binding var selectionSeconds: TimeInterval
    let density: TimerRulerDensity
    let isRunning: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> TimerRulerNativeView {
        let view = TimerRulerNativeView(density: density, selectionSeconds: selectionSeconds)
        view.onSelectionChanged = { [weak coordinator = context.coordinator] newSeconds in
            coordinator?.handleSelectionChange(newSeconds)
        }
        return view
    }

    func updateUIView(_ view: TimerRulerNativeView, context: Context) {
        context.coordinator.parent = self
        view.setDensity(density)
        view.setSelectionSeconds(selectionSeconds)
        view.setRunning(isRunning)
    }

    final class Coordinator {
        var parent: TimerRulerNativeViewRepresentable

        init(_ parent: TimerRulerNativeViewRepresentable) {
            self.parent = parent
        }

        func handleSelectionChange(_ newSeconds: TimeInterval) {
            if abs(parent.selectionSeconds - newSeconds) > 0.01 {
                parent.selectionSeconds = newSeconds
            }
        }
    }
}

// MARK: - UIKit Native Ruler Container

final class TimerRulerNativeView: UIView, UIScrollViewDelegate {
    var onSelectionChanged: ((TimeInterval) -> Void)?

    private let scrollView = UIScrollView()
    private let inkView = TimerRulerInkView()
    private let gradientMask = CAGradientLayer()

    private var layout: TimerRulerLayout
    private var density: TimerRulerDensity = .adaptive
    private var selectionSeconds: TimeInterval = 15 * 60
    private var lastSelectedSeconds: TimeInterval = 15 * 60
    private var feedback = UISelectionFeedbackGenerator()
    private var lastWidth: CGFloat = 0
    private var isProgrammaticScroll = false

    init(density: TimerRulerDensity, selectionSeconds: TimeInterval) {
        self.density = density
        self.selectionSeconds = selectionSeconds
        self.lastSelectedSeconds = selectionSeconds
        self.layout = TimerRulerTicks.makeLayout(density: density)
        super.init(frame: .zero)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        backgroundColor = .clear

        scrollView.delegate = self
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.decelerationRate = .normal
        scrollView.contentInsetAdjustmentBehavior = .never
        addSubview(scrollView)

        inkView.isUserInteractionEnabled = false
        inkView.backgroundColor = .clear
        addSubview(inkView)

        // Native hardware-accelerated LinearGradient edge mask equivalent
        gradientMask.colors = [
            UIColor.clear.cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.clear.cgColor
        ]
        gradientMask.locations = [0.0, 0.12, 0.88, 1.0]
        gradientMask.startPoint = CGPoint(x: 0, y: 0.5)
        gradientMask.endPoint = CGPoint(x: 1, y: 0.5)
        layer.mask = gradientMask
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        inkView.frame = bounds
        gradientMask.frame = bounds

        if bounds.width > 0 && abs(bounds.width - lastWidth) > 0.5 {
            lastWidth = bounds.width
            updateContentSize()
            scrollTo(seconds: selectionSeconds, animated: false)
        }
    }

    private func updateContentSize() {
        guard bounds.width > 0 else { return }
        let totalWidth = layout.contentWidth + bounds.width
        scrollView.contentSize = CGSize(width: totalWidth, height: bounds.height)
        inkView.update(layout: layout, scrollView: scrollView)
        inkView.setNeedsDisplay()
    }

    func setDensity(_ newDensity: TimerRulerDensity) {
        guard density != newDensity else { return }
        density = newDensity
        layout = TimerRulerTicks.makeLayout(density: newDensity)
        updateContentSize()
        scrollTo(seconds: selectionSeconds, animated: true)
    }

    func setSelectionSeconds(_ newSeconds: TimeInterval) {
        guard abs(selectionSeconds - newSeconds) > 0.01 else { return }
        selectionSeconds = newSeconds
        if !scrollView.isTracking && !scrollView.isDecelerating {
            scrollTo(seconds: newSeconds, animated: true)
        } else {
            inkView.setNeedsDisplay()
        }
    }

    func setRunning(_ isRunning: Bool) {
        scrollView.isScrollEnabled = !isRunning
        alpha = isRunning ? 0.55 : 1.0
    }

    private func scrollTo(seconds: TimeInterval, animated: Bool) {
        guard bounds.width > 0, layout.count > 0 else { return }
        let index = nearestIndex(to: seconds)
        let targetX = layout.leadingOffset(of: index)
        if abs(scrollView.contentOffset.x - targetX) > 0.5 {
            isProgrammaticScroll = true
            scrollView.setContentOffset(CGPoint(x: targetX, y: 0), animated: animated)
            if !animated {
                isProgrammaticScroll = false
            }
        }
        inkView.setNeedsDisplay()
    }

    private func nearestIndex(to value: TimeInterval) -> Int {
        var best = 0
        var bestDist = TimeInterval.greatestFiniteMagnitude
        for (i, tick) in layout.ticks.enumerated() {
            let dist = abs(tick.seconds - value)
            if dist < bestDist {
                bestDist = dist
                best = i
            }
        }
        return best
    }

    // MARK: - UIScrollViewDelegate (replaces onScrollGeometryChange & scrollTargetBehavior)

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard bounds.width > 0, layout.count > 0 else { return }
        inkView.setNeedsDisplay()

        if isProgrammaticScroll {
            return
        }

        let centerX = scrollView.contentOffset.x + bounds.width / 2
        let index = layout.nearestIndex(to: centerX, leadingInset: bounds.width / 2)
        guard index >= 0 && index < layout.count else { return }
        let seconds = layout.ticks[index].seconds

        if abs(seconds - lastSelectedSeconds) > 0.01 {
            lastSelectedSeconds = seconds
            selectionSeconds = seconds
            feedback.selectionChanged()
            onSelectionChanged?(seconds)
        }
    }

    // Snaps ticks under the triangle at rest (native replacement for scrollTargetBehavior(.viewAligned)):
    func scrollViewWillEndTargetContentOffset(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        guard bounds.width > 0, layout.count > 0 else { return }
        let projectedCenterX = targetContentOffset.pointee.x + bounds.width / 2
        let targetIndex = layout.nearestIndex(to: projectedCenterX, leadingInset: bounds.width / 2)
        let snapX = layout.leadingOffset(of: targetIndex)
        targetContentOffset.pointee.x = snapX
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        isProgrammaticScroll = false
        inkView.setNeedsDisplay()
    }
}

// MARK: - High-performance CoreGraphics Ink View

private final class TimerRulerInkView: UIView {
    private var layout: TimerRulerLayout?
    private weak var scrollView: UIScrollView?

    private static let orange = UIColor(red: 1.0, green: 0.62, blue: 0.04, alpha: 1.0)
    private static let selectedGlow = UIColor(red: 1.0, green: 0.95, blue: 0.62, alpha: 1.0)
    private static let dimBrown = UIColor(red: 0.48, green: 0.29, blue: 0.12, alpha: 1.0)
    private static let glowShadow = UIColor(red: 1.0, green: 0.9, blue: 0.5, alpha: 0.9)

    private static let labelFont: UIFont = {
        let base = UIFont.systemFont(ofSize: 17, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 17) } ?? base
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(layout: TimerRulerLayout, scrollView: UIScrollView) {
        self.layout = layout
        self.scrollView = scrollView
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(),
              let layout = layout,
              let scrollView = scrollView,
              bounds.width > 0 else { return }

        let viewportWidth = bounds.width
        let leadingInset = viewportWidth / 2
        let centerX = scrollView.contentOffset.x + leadingInset

        // Draw only visible ticks within the current viewport bounds
        let minX = centerX - leadingInset - 30
        let maxX = centerX + leadingInset + 30
        let firstIndex = max(0, layout.nearestIndex(to: minX, leadingInset: leadingInset) - 1)
        let lastIndex = min(layout.count - 1, layout.nearestIndex(to: maxX, leadingInset: leadingInset) + 1)
        guard firstIndex <= lastIndex else { return }

        let tickWidth = layout.tickWidth
        let bottomY: CGFloat = bounds.height - 6

        for index in firstIndex...lastIndex {
            let tick = layout.ticks[index]
            let tickCenterX = layout.center(of: index, leadingInset: leadingInset)
            let distance = tickCenterX - centerX

            let screenTickX = tickCenterX - scrollView.contentOffset.x - tickWidth / 2
            let tolerance = layout.selectionTolerance(at: index)
            let selected = TimerRulerHighlight.isSelected(distance: distance, tolerance: tolerance)
            let opacity = TimerRulerHighlight.opacity(distance: distance)

            // 1. Draw label if present
            if let labelText = tick.label {
                let label = labelText as NSString
                let labelAttributes: [NSAttributedString.Key: Any] = [
                    .font: Self.labelFont,
                    .foregroundColor: Self.orange.withAlphaComponent(CGFloat(opacity))
                ]
                let labelSize = label.size(withAttributes: labelAttributes)
                let labelRect = CGRect(
                    x: screenTickX + (tickWidth - labelSize.width) / 2,
                    y: 4,
                    width: labelSize.width,
                    height: labelSize.height
                )
                label.draw(in: labelRect, withAttributes: labelAttributes)
            }

            // 2. Draw tick bar
            let tickHeight: CGFloat = tick.isMajor ? 44 : 28
            let tickY = bottomY - tickHeight
            let tickRect = CGRect(x: screenTickX, y: tickY, width: tickWidth, height: tickHeight)
            let tickPath = UIBezierPath(roundedRect: tickRect, cornerRadius: tickWidth / 2)

            context.saveGState()

            let tickColor: UIColor
            if selected {
                tickColor = Self.selectedGlow
                context.setShadow(offset: .zero, blur: 8, color: Self.glowShadow.cgColor)
            } else {
                let t = min(1, abs(distance) / TimerRulerHighlight.fadeDistance)
                let baseColor = t < 0.45 ? Self.orange : Self.dimBrown
                tickColor = baseColor.withAlphaComponent(CGFloat(opacity))
            }

            tickColor.setFill()
            tickPath.fill()

            context.restoreGState()
        }
    }
}

#Preview("Timer ruler — idle") {
    @Previewable @State var seconds: TimeInterval = 15 * 60
    TimerRulerPicker(selectionSeconds: $seconds)
        .padding()
        .background(Color(white: 0.12))
}

#Preview("Timer ruler — running") {
    @Previewable @State var seconds: TimeInterval = 58 * 60 + 30
    TimerRulerPicker(
        selectionSeconds: $seconds,
        density: .fine,
        isRunning: true,
        runningSecondsRemaining: 42 * 60 + 7
    )
    .padding()
    .background(Color(white: 0.12))
}
