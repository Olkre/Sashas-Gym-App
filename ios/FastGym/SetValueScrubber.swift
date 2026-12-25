import UIKit

// MARK: - Model

/// Drag-to-adjust maths for a set's reps or weight, kept free of UIKit views
/// so it can be tested. Dragging right raises the value one step for every
/// `pointsPerStep` points. The vertical position picks the step: 5 lb at the
/// row, 2.5 above it, then 10, 25 and 45 below. Reps go one at a time.
struct SetValueScrub {
    enum Kind: Equatable {
        case reps, pounds, kilograms
        /// A hold's time, in seconds: 5 s steps at the row.
        case seconds
        /// An activity's or cardio's time, still counted in seconds, moved a
        /// minute at a time.
        case minutes
        /// An activity's effort or a hold's quality.
        case percent
        /// Cardio distance.
        case miles

        var isDuration: Bool { self == .seconds || self == .minutes }
    }

    /// How much a value deserves to be felt: a tick for every step, a firmer
    /// tap at round numbers, and the strongest one at landmarks such as
    /// 10 reps or a plate milestone (135, 225, 315 lb).
    enum Emphasis: Int, Comparable {
        case tick, round, landmark
        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    struct Change {
        /// Every value crossed by this movement, in order.
        var steps: [(value: Double, emphasis: Emphasis)] = []
        /// The value reached its lowest or highest end on this movement.
        var hitLimit = false
    }

    let kind: Kind
    private(set) var value: Double
    /// Movement that hasn't added up to a whole step yet.
    private(set) var residual: CGFloat = 0
    /// How far the finger has pushed past an end, for a rubber-band pull.
    private(set) var overshoot: CGFloat = 0
    /// Which step is in use: 0 at the row, negative above, positive below.
    private(set) var level = 0
    /// The first step comes after `nudgeShare` of the travel, so a light
    /// scrub moves the value while the finger is still down; every later step
    /// takes the full travel, which leaves room to stop after one. Off for
    /// the inline ruler, whose ticks follow the finger exactly.
    var earlyFirstStep = false
    private(set) var hasStepped = false

    init(kind: Kind, value: Double) {
        self.kind = kind
        self.value = min(Self.maximum(kind), max(Self.minimum(kind), value))
    }

    static func minimum(_ kind: Kind) -> Double { kind == .reps ? 1 : 0 }

    static func maximum(_ kind: Kind) -> Double {
        switch kind {
        case .reps: return FitnessRulerUnit.reps.maximum
        case .pounds: return FitnessRulerUnit.pounds.maximum
        case .kilograms: return FitnessRulerUnit.kilograms.maximum
        // The time wheel's last row: 23 h 59 m 59 s.
        case .seconds, .minutes: return 86_399
        case .percent: return 100
        case .miles: return 100
        }
    }

    /// Step sizes from the uppermost lane to the lowest.
    private var steps: [Double] {
        switch kind {
        case .reps: return [1]
        case .pounds: return [2.5, 5, 10, 25, 45]
        case .kilograms: return [1, 2.5, 5, 10, 20]
        case .seconds: return [5, 15, 60]
        case .minutes: return [60, 300, 900]
        case .percent: return [1, 5, 10]
        case .miles: return [0.1, 0.5, 1]
        }
    }

    private var firstLevel: Int { kind == .pounds || kind == .kilograms ? -1 : 0 }
    var levels: Range<Int> { firstLevel..<(firstLevel + steps.count) }
    var step: Double { steps[level - firstLevel] }

    /// Finger travel for one step. Reps and weights travel the same at every
    /// step; the others give bigger steps a little more room.
    static let pointsPerStepDefault: CGFloat = 19
    var pointsPerStep: CGFloat {
        switch kind {
        case .reps, .pounds, .kilograms: return Self.pointsPerStepDefault
        case .percent: return level == 0 ? 10 : 20
        case .seconds, .minutes, .miles: return level == 0 ? 18 : 20
        }
    }

    /// The value under the ruler's needle, following the finger between steps.
    var position: Double {
        value + Double(residual / pointsPerStep) * step
    }

    static func emphasis(of value: Double, kind: Kind) -> Emphasis {
        func multiple(_ value: Double, of step: Double) -> Bool {
            let ratio = value / step
            return abs(ratio - ratio.rounded()) < 1e-6
        }
        switch kind {
        case .reps:
            if multiple(value, of: 10) { return .landmark }
            return multiple(value, of: 5) ? .round : .tick
        case .pounds:
            // The bar plus pairs of 45s: 135, 225, 315, 405, 495.
            if value >= 135, multiple(value - 45, of: 90) { return .landmark }
            return multiple(value, of: 25) ? .round : .tick
        case .kilograms:
            // The bar plus pairs of 20s: 60, 100, 140, 180.
            if value >= 60, multiple(value - 20, of: 40) { return .landmark }
            return multiple(value, of: 10) ? .round : .tick
        case .seconds:
            if multiple(value, of: 60) { return .landmark }
            return multiple(value, of: 15) ? .round : .tick
        case .minutes:
            if multiple(value, of: 1800) { return .landmark }
            return multiple(value, of: 300) ? .round : .tick
        case .percent:
            if multiple(value, of: 50) { return .landmark }
            return multiple(value, of: 10) ? .round : .tick
        case .miles:
            if multiple(value, of: 5) { return .landmark }
            return multiple(value, of: 1) ? .round : .tick
        }
    }

    /// The bubble's big value and its unit, e.g. ("12:30", "min").
    static func display(_ value: Double, kind: Kind) -> (value: String, unit: String) {
        switch kind {
        case .reps: return ("\(Int(value.rounded()))", AppLanguage.text("reps"))
        case .pounds: return (FitnessRulerUnit.numberString(value), "lb")
        case .kilograms: return (FitnessRulerUnit.numberString(value), "kg")
        case .percent: return ("\(Int(value.rounded()))", "%")
        case .miles: return (String(format: "%.1f", value), "mi")
        case .seconds, .minutes:
            let total = Int(value.rounded())
            let hours = total / 3600, minutes = (total % 3600) / 60, seconds = total % 60
            if hours > 0 { return (String(format: "%d:%02d", hours, minutes), "h") }
            if kind == .seconds, minutes == 0 { return ("\(seconds)", "s") }
            if seconds == 0 { return ("\(minutes)", "min") }
            return (String(format: "%d:%02d", minutes, seconds), "min")
        }
    }

    /// A number on the bubble's tape.
    static func tapeLabel(_ value: Double, kind: Kind) -> String {
        switch kind {
        case .seconds:
            let total = Int(value.rounded())
            return total < 60 ? "\(total)" : String(format: "%d:%02d", total / 60, total % 60)
        case .minutes:
            let total = Int(value.rounded()) / 60
            return total < 60 ? "\(total)" : String(format: "%d:%02d", total / 60, total % 60)
        default:
            return FitnessRulerUnit.numberString(value)
        }
    }

    /// The lane tag for a step, e.g. "10 lb" or "5m".
    static func laneLabel(_ step: Double, kind: Kind) -> String {
        if kind.isDuration { return stepLabel(step, kind: kind) }
        return "\(FitnessRulerUnit.numberString(step)) \(display(step, kind: kind).unit)"
    }

    /// The − and + hints, e.g. "+2.5" or "+5m".
    static func stepLabel(_ step: Double, kind: Kind) -> String {
        switch kind {
        case .seconds, .minutes:
            return step < 60 ? "\(Int(step))s" : "\(Int(step / 60))m"
        default:
            return FitnessRulerUnit.numberString(step)
        }
    }

    /// The next value a step up or down lands on. An off-grid value (say
    /// 61.23 kg) lands on the grid first instead of carrying its fraction.
    func stepped(from value: Double, up: Bool) -> Double {
        let step = self.step
        let ratio = value / step
        let index = up ? (ratio + 1e-6).rounded(.down) + 1 : (ratio - 1e-6).rounded(.up) - 1
        let next = (index * step * 1000).rounded() / 1000
        return min(Self.maximum(kind), max(Self.minimum(kind), next))
    }

    /// Points between levels as the finger moves down from the row.
    static let levelSpacing: CGFloat = 46
    /// Points up from the row to the finer lane (2.5 lb / 1 kg): closer than
    /// the lower lanes so the fine step is quick to reach.
    static let fineLevelSpacing: CGFloat = 32

    /// How far below the row (negative: above) `level` begins.
    static func offset(forLevel level: Int) -> CGFloat {
        CGFloat(level) * (level < 0 ? fineLevelSpacing : levelSpacing)
    }

    /// The level for a finger `depth` points below where the drag started.
    /// Each boundary has a little slack so it doesn't flicker.
    private func level(forDepth depth: CGFloat) -> Int {
        let slack: CGFloat = 8
        let spacing = depth < 0 ? Self.fineLevelSpacing : Self.levelSpacing
        let next = Int((depth / spacing).rounded(.towardZero))
        let boundary = Self.offset(forLevel: level)
        // Moving back toward the row has to clear the boundary by the slack.
        if level > 0, next < level, depth >= boundary - slack { return level }
        if level < 0, next > level, depth <= boundary + slack { return level }
        return min(levels.upperBound - 1, max(levels.lowerBound, next))
    }

    /// Moves the finger to `depth` points below where it started.
    /// True when the step size changed.
    mutating func setDepth(_ depth: CGFloat) -> Bool {
        let next = level(forDepth: depth)
        guard next != level else { return false }
        let points = pointsPerStep
        level = next
        residual = residual / points * pointsPerStep
        return true
    }

    /// One step from holding at a screen edge. No finger travel, so the
    /// tape's in-between position is untouched.
    mutating func repeatStep(up: Bool) -> Change {
        var change = Change()
        let next = stepped(from: value, up: up)
        guard next != value else {
            change.hitLimit = true
            return change
        }
        value = next
        hasStepped = true
        change.steps.append((next, Self.emphasis(of: next, kind: kind)))
        return change
    }

    /// Share of a step a released drag must lean to count as one step.
    static let nudgeShare: CGFloat = 0.4

    /// On release: a light scrub that never made a whole step still moves
    /// the value one step its way, so the start-and-end haptics never come
    /// without a change. A drag that already stepped keeps its value.
    mutating func finishNudge(afterSteps stepsTaken: Int) -> Change {
        guard stepsTaken == 0, overshoot == 0,
              abs(residual) >= pointsPerStep * Self.nudgeShare else { return Change() }
        let up = residual > 0
        residual = 0
        return repeatStep(up: up)
    }

    mutating func drag(by dx: CGFloat) -> Change {
        var change = Change()
        var dx = dx
        // Coming back from an overshoot first unwinds the pull.
        if overshoot != 0, dx != 0, (overshoot > 0) != (dx > 0) {
            let take = min(abs(overshoot), abs(dx))
            let sign: CGFloat = overshoot > 0 ? 1 : -1
            overshoot -= sign * take
            dx += sign * take
            if abs(overshoot) < 0.01 { overshoot = 0 }
        }
        residual += dx
        while abs(residual) >= (earlyFirstStep && !hasStepped ? pointsPerStep * Self.nudgeShare : pointsPerStep) {
            let up = residual > 0
            let next = stepped(from: value, up: up)
            if next == value {
                // At an end: the rest becomes a rubber-band pull.
                if overshoot == 0 { change.hitLimit = true }
                overshoot += residual
                residual = 0
                break
            }
            value = next
            if earlyFirstStep && !hasStepped {
                // The next step takes a full travel from here.
                residual = 0
            } else {
                residual -= up ? pointsPerStep : -pointsPerStep
            }
            hasStepped = true
            change.steps.append((next, Self.emphasis(of: next, kind: kind)))
        }
        // Resting on an end, the needle can't lean past it.
        if (residual > 0 && value >= Self.maximum(kind)) || (residual < 0 && value <= Self.minimum(kind)) {
            if overshoot == 0 { change.hitLimit = true }
            overshoot += residual
            residual = 0
        }
        return change
    }
}

/// When a finger resting in a screen-edge zone may keep stepping.
///
/// Time spent moving through the zone does not count. The finger has to
/// stay nearly still for `pause` before stepping begins, so a scroll or a
/// drag that only reaches the edge does not run the value. Leaving the zone
/// starts the pause over. Once stepping has started, it continues until the
/// finger leaves the zone.
struct SetValueEdgeHold {
    static let zone: CGFloat = 44
    /// Rest required in the zone. Long enough that a scroll which only
    /// hesitates at the edge does not arm, short enough that a deliberate
    /// hold still starts promptly.
    static let pause: TimeInterval = 0.5
    /// Drift that still counts as holding still. Past this, the pause restarts.
    static let stillDistance: CGFloat = 10

    private var anchor: CGPoint?
    private var restedSince: TimeInterval?
    private(set) var steppingSince: TimeInterval?

    var isStepping: Bool { steppingSince != nil }

    mutating func reset() {
        anchor = nil
        restedSince = nil
        steppingSince = nil
    }

    /// −1 to step down at the left edge, 1 to step up at the right, nil while
    /// the pause is running or the finger is outside the zone.
    mutating func update(finger: CGPoint, width: CGFloat, now: TimeInterval) -> CGFloat? {
        let direction = Self.direction(x: finger.x, width: width)
        guard direction != 0 else {
            reset()
            return nil
        }
        if steppingSince != nil { return direction }
        if let anchor {
            let dx = finger.x - anchor.x
            let dy = finger.y - anchor.y
            if (dx * dx + dy * dy).squareRoot() > Self.stillDistance {
                self.anchor = finger
                restedSince = now
                return nil
            }
        } else {
            anchor = finger
            restedSince = now
            return nil
        }
        guard let restedSince, now - restedSince >= Self.pause else { return nil }
        steppingSince = now
        return direction
    }

    /// −1 inside the left zone, 1 inside the right, 0 in between. The boundary
    /// itself is outside, so brushing it does not count.
    static func direction(x: CGFloat, width: CGFloat) -> CGFloat {
        if x < zone { return -1 }
        if width - x < zone { return 1 }
        return 0
    }
}

// MARK: - Ruler

/// The bubble's tape, after the iPhone's Camera Control zoom strip: one tick
/// per step at a fixed spacing, laid out from the current value, whose tick
/// is the accent one. Each tick the value passes lights up tall, then fades.
/// Changing the step zooms around the current tick, which stays put: the old
/// ticks squeeze in (or spread out) and fade while the new ones settle.
final class SetValueScrubRuler: UIView {
    var kind: SetValueScrub.Kind = .reps {
        didSet { setNeedsDisplay() }
    }
    var accent: UIColor = .fitnessRulerAccent {
        didSet { setNeedsDisplay() }
    }
    /// Values from earlier sets marked above the tape: a dot for a recent
    /// value, a trophy for the best.
    enum Mark { case recent, best }
    var marks: [Double: Mark] = [:] {
        didSet { if marks != oldValue { setNeedsDisplay() } }
    }
    /// Numbers under the round ticks and the current value, for the inline
    /// ruler; the bubble shows its value above the tape instead.
    var showsLabels = false {
        didSet { setNeedsDisplay() }
    }
    private static let labelFont: UIFont = {
        let base = UIFont.systemFont(ofSize: 13, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 13) } ?? base
    }()
    private(set) var step: Double = 1
    /// The snapped value the tape is laid out from.
    private(set) var value: Double = 0
    /// Where the finger is, between steps.
    private(set) var position: Double = 0

    /// Points between ticks once a zoom settles, the same for every step.
    static let spacing: CGFloat = 12
    static let tickWidth: CGFloat = 2
    static let litHeight: CGFloat = 20
    /// The accent tick is a touch bolder, since orange reads lighter than grey.
    static let currentWidth: CGFloat = 2.4
    static let zoomDuration: CFTimeInterval = 0.34
    /// How long a passed tick stays lit, then how long it takes to fade.
    static let wakeHold: CFTimeInterval = 0.1
    static let wakeFade: CFTimeInterval = 0.5

    /// How long the tape takes to scroll to a tapped or added value.
    /// A nearby tick is quick; a longer jump gets a little more time, then stops growing.
    static func scrollDuration(from start: Double, to end: Double, step: Double) -> CFTimeInterval {
        let steps = abs(end - start) / max(step, 0.0001)
        return min(0.72, 0.26 + 0.035 * min(steps, 12))
    }

    /// Critically damped, matching the step-size zoom. 0 at the start, 1 once settled.
    static func scrollMix(elapsed: TimeInterval, duration: TimeInterval) -> Double {
        guard duration > 0 else { return 1 }
        if elapsed <= 0 { return 0 }
        if elapsed >= duration * 1.3 { return 1 }
        let t = elapsed * (2 * Double.pi / duration)
        return min(1, max(0, 1 - (1 + t) * exp(-t)))
    }

    static func scrolled(from start: Double, to end: Double, elapsed: TimeInterval, duration: TimeInterval) -> Double {
        start + (end - start) * scrollMix(elapsed: elapsed, duration: duration)
    }

    /// Round numbers for a step: every five steps, on the absolute grid.
    /// Anchoring them to the current value drops every label when that value
    /// is not a multiple of the new step, which is what cleared the tape at 405.
    static func scaleLabelValues(around value: Double, step: Double, reach: Double, minimum: Double, maximum: Double) -> [Double] {
        let interval = step * 5
        guard interval > 0, reach >= 0 else { return [] }
        let low = max(minimum, value - reach)
        let high = min(maximum, value + reach)
        guard high >= low else { return [] }
        var index = Int((low / interval).rounded(.down))
        if Double(index) * interval < low - interval * 1e-6 { index += 1 }
        var labels: [Double] = []
        var count = 0
        while count < 64 {
            let mark = (Double(index) * interval * 1000).rounded() / 1000
            if mark > high + interval * 1e-4 { break }
            if mark >= low - 1e-6 { labels.append(mark) }
            index += 1
            count += 1
        }
        return labels
    }

    /// A number on both scales stays put. One that only fits the new scale
    /// fades in, and one the new scale leaves behind fades out.
    static func scaleLabelAlpha(onOld: Bool, onNew: Bool, mix: Double) -> Double {
        if onOld && onNew { return 1 }
        if onNew { return min(1, max(0, mix)) }
        if onOld {
            let fade = 1 - min(1, max(0, mix))
            return fade * fade
        }
        return 0
    }

    /// The step the current zoom started from, and how far along it is (0–1).
    private var from: Double?
    private var mix: Double = 1
    private var zoomStart: CFTimeInterval?
    /// When the value last passed each tick, by tick key.
    private var passed: [Double: CFTimeInterval] = [:]
    /// A tap or chip scrolls the tape from here to `position`. Nil once it has settled.
    private var glideFrom: Double?
    private var glideStart: CFTimeInterval?
    private var glideDuration: CFTimeInterval = 0
    private var glideMark = false
    private var glideMarked: Double?
    /// Ticks a ticking scroll has already reported to `onGlideTick`.
    private var glideTicked: Double?
    /// Each tick a ticking scroll rolls past, as it passes under the center,
    /// so a +25 chip feels like dragging the tape there.
    var onGlideTick: ((Double) -> Void)?
    private var link: CADisplayLink?
    private let fade = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
        fade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        fade.locations = [0, 0.3, 0.7, 1]
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        layer.mask = fade
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fade.frame = bounds
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            // Nothing will draw the rest of the scroll; land on the value.
            glideStart = nil
            glideFrom = nil
            glideMarked = nil
            glideMark = false
            glideTicked = nil
            stopLink()
        }
    }

    private static func key(_ value: Double) -> Double { (value * 1000).rounded() / 1000 }

    /// A new step size: zooms to it around the current tick.
    func setStep(_ step: Double, animated: Bool) {
        guard step != self.step else { return }
        let old = self.step
        self.step = step
        // The grid moves with the step, so the wake starts over.
        passed = [:]
        if animated, !UIAccessibility.isReduceMotionEnabled {
            // Start from wherever the last zoom had got to.
            from = mix < 0.5 ? (from ?? old) : old
            mix = 0
            zoomStart = CACurrentMediaTime()
            startLink()
        } else {
            from = nil
            mix = 1
            zoomStart = nil
        }
        setNeedsDisplay()
    }

    /// Follows the finger; ticks crossed since the last call light up.
    /// `animated` scrolls the tape to the new value instead of jumping. Drags
    /// and flicks leave it false so the ticks stay under the finger.
    /// `ticking` reports each tick the scroll passes to `onGlideTick`; with
    /// no scroll (reduce motion, off screen) only the landing value is.
    func move(to position: Double, value: Double, marking: Bool = true, animated: Bool = false, ticking: Bool = false) {
        let shown = renderedPosition
        let unchanged = position == self.position && value == self.value
        if unchanged && (animated || glideStart == nil) { return }
        let distance = abs(position - shown)
        let glide = animated && !UIAccessibility.isReduceMotionEnabled && window != nil
            && distance > max(step, 0.0001) * 0.05
        self.position = position
        self.value = value
        if glide {
            glideFrom = shown
            glideStart = CACurrentMediaTime()
            glideDuration = Self.scrollDuration(from: shown, to: position, step: step)
            glideMark = marking
            glideMarked = shown
            glideTicked = ticking ? shown : nil
            startLink()
        } else {
            glideFrom = nil
            glideStart = nil
            glideMarked = nil
            glideMark = false
            glideTicked = nil
            if marking, distance > 1e-9 { markPassed(from: shown, to: position) }
            if ticking, distance > 1e-9 { onGlideTick?(value) }
        }
        setNeedsDisplay()
    }

    /// Where the tape is drawn. During a scroll this eases from the old value
    /// to `position`, so the selected tick travels to the center.
    private var renderedPosition: Double {
        guard let glideStart, let glideFrom else { return position }
        return Self.scrolled(from: glideFrom, to: position, elapsed: CACurrentMediaTime() - glideStart, duration: glideDuration)
    }

    /// Ticks on `anchor`'s grid passed moving from `old` to `new`, in order,
    /// leaving out `old` itself and including `new`.
    static func ticksCrossed(from old: Double, to new: Double, anchor: Double, step: Double) -> [Double] {
        guard step > 0, old != new else { return [] }
        let up = new > old
        let offset = (old - anchor) / step
        var k = up ? (offset + 1e-6).rounded(.down) + 1 : (offset - 1e-6).rounded(.up) - 1
        let limit = (new - anchor) / step
        var ticks: [Double] = []
        while ticks.count < 400, up ? k <= limit + 1e-6 : k >= limit - 1e-6 {
            ticks.append(((anchor + k * step) * 1000).rounded() / 1000)
            k += up ? 1 : -1
        }
        return ticks
    }

    private func markPassed(from old: Double, to new: Double) {
        let low = min(old, new), high = max(old, new)
        // Every tick between the two positions, including the one just left.
        var tick = value + ((low - value) / step).rounded(.up) * step
        let now = CACurrentMediaTime()
        var count = 0
        while tick <= high + 1e-9, count < 400 {
            passed[Self.key(tick)] = now
            tick += step
            count += 1
        }
        if count > 0 { startLink() }
    }

    // MARK: Frames

    private func startLink() {
        guard link == nil, window != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    @objc private func frame(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if let zoomStart {
            // A critically damped spring, like SwiftUI's `.smooth`.
            let omega = 2 * Double.pi / Self.zoomDuration
            let t = (now - zoomStart) * omega
            mix = 1 - (1 + t) * exp(-t)
            if now - zoomStart >= Self.zoomDuration * 1.3 {
                mix = 1
                self.zoomStart = nil
                from = nil
            }
        }
        if glideStart != nil {
            let shown = renderedPosition
            if glideMark, let previous = glideMarked, abs(shown - previous) > 1e-9 {
                markPassed(from: previous, to: shown)
                glideMarked = shown
            }
            if let previous = glideTicked, abs(shown - previous) > 1e-9 {
                for tick in Self.ticksCrossed(from: previous, to: shown, anchor: value, step: step) {
                    onGlideTick?(tick)
                }
                glideTicked = shown
            }
            if let glideStart, now - glideStart >= glideDuration * 1.3 {
                // The spring may stop a hair short; the landing tick still counts.
                if let previous = glideTicked, abs(position - previous) > 1e-9 {
                    for tick in Self.ticksCrossed(from: previous, to: position, anchor: value, step: step) {
                        onGlideTick?(tick)
                    }
                }
                self.glideStart = nil
                self.glideFrom = nil
                glideMarked = nil
                glideMark = false
                glideTicked = nil
            }
        }
        passed = passed.filter { now - $0.value < Self.wakeHold + Self.wakeFade }
        if zoomStart == nil, self.glideStart == nil, passed.isEmpty { stopLink() }
        setNeedsDisplay()
    }

    private func wake(_ key: Double, now: CFTimeInterval) -> CGFloat {
        guard let time = passed[key] else { return 0 }
        let age = now - time - Self.wakeHold
        if age <= 0 { return 1 }
        let fade = 1 - age / Self.wakeFade
        return fade > 0 ? CGFloat(fade * fade) : 0
    }

    // MARK: Drawing

    private struct Tick {
        var rest: CGFloat
        var strong: Bool
        var alpha: CGFloat
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), step > 0 else { return }
        let from = self.from ?? step
        let t = min(max(mix, 0), 1)
        let center = bounds.midX
        // Labels sit under the ticks, so the ticks stand on a raised baseline.
        let baseline = bounds.height - 2 - (showsLabels ? 22 : 0)
        // Points per unit of value, eased in log space so the zoom feels even.
        let oldScale = Double(Self.spacing) / from
        let newScale = Double(Self.spacing) / step
        let scale = exp(log(oldScale) + (log(newScale) - log(oldScale)) * t)
        // Where the finger is between steps, kept as the same share of a tick
        // through the zoom so the tape doesn't slide. A tap or chip uses the
        // same shift while `renderedPosition` eases, so the tape scrolls.
        let shift = CGFloat((renderedPosition - value) / step) * Self.spacing
        let minimum = SetValueScrub.minimum(kind), maximum = SetValueScrub.maximum(kind)
        func multiple(_ value: Double, of step: Double) -> Bool {
            let ratio = value / step
            return abs(ratio - ratio.rounded()) < 1e-6
        }
        func grid(_ step: Double) -> [Double: (rest: CGFloat, strong: Bool)] {
            var result: [Double: (rest: CGFloat, strong: Bool)] = [:]
            let reach = min(300, Int((Double(center) + abs(Double(shift))) / (step * scale)) + 2)
            for index in -reach...reach {
                let tick = (value / step).rounded(.down) * step + Double(index) * step
                guard tick >= minimum - 1e-6, tick <= maximum + 1e-6 else { continue }
                // Round multiples of the step stand out when the tape lands on them.
                let major = multiple(tick, of: step * 10)
                result[Self.key(tick)] = (major ? 16 : 12, major || multiple(tick, of: step * 5))
            }
            // Keep the selected value marked even when it is between grid ticks.
            result[Self.key(value)] = result[Self.key(value)] ?? (12, false)
            return result
        }

        let before = from == step ? [:] : grid(from)
        let after = grid(step)
        var ticks: [Double: Tick] = [:]
        for (key, tick) in after {
            if let old = before[key] {
                // On both grids: the line stays and eases to its new look.
                ticks[key] = Tick(rest: old.rest + (tick.rest - old.rest) * CGFloat(t), strong: tick.strong || old.strong, alpha: 1)
            } else {
                ticks[key] = Tick(rest: tick.rest, strong: tick.strong, alpha: CGFloat(t))
            }
        }
        for (key, tick) in before where after[key] == nil {
            // Leaving ticks fade a little faster than new ones arrive.
            ticks[key] = Tick(rest: tick.rest, strong: tick.strong, alpha: CGFloat((1 - t) * (1 - t)))
        }

        let current = Self.key(value)
        let now = CACurrentMediaTime()
        let ink = UIColor.label.resolvedColor(with: traitCollection)
        let accent = self.accent.resolvedColor(with: traitCollection)
        if showsLabels {
            let currentX = center - shift
            let currentText = SetValueScrub.tapeLabel(value, kind: kind) as NSString
            let currentSize = currentText.size(withAttributes: [.font: Self.labelFont])
            // Labels follow the scale, not whichever ticks happen to be near
            // the value. During a zoom the old and new rounds share the live
            // scale, so a number that stays slides and the rest crossfade.
            let reach = (Double(bounds.width) / 2 + 48) / max(scale, 0.0001)
            let around = renderedPosition
            let newLabels = Self.scaleLabelValues(around: around, step: step, reach: reach, minimum: minimum, maximum: maximum)
            let oldLabels = from == step ? [] : Self.scaleLabelValues(around: around, step: from, reach: reach, minimum: minimum, maximum: maximum)
            let newKeys = Set(newLabels.map(Self.key))
            let oldKeys = Set(oldLabels.map(Self.key))
            var marks: [(number: Double, alpha: CGFloat)] = []
            for number in newLabels where Self.key(number) != current {
                let alpha = from == step ? 1 : Self.scaleLabelAlpha(onOld: oldKeys.contains(Self.key(number)), onNew: true, mix: t)
                marks.append((number, CGFloat(alpha)))
            }
            if from != step {
                for number in oldLabels where Self.key(number) != current && !newKeys.contains(Self.key(number)) {
                    marks.append((number, CGFloat(Self.scaleLabelAlpha(onOld: true, onNew: false, mix: t))))
                }
            }
            marks.sort { $0.alpha > $1.alpha }
            var occupied = [CGRect(x: currentX - currentSize.width / 2 - 4, y: 0,
                                   width: currentSize.width + 8, height: 1)]
            for mark in marks where mark.alpha > 0.02 {
                let x = center + CGFloat((mark.number - value) * scale) - shift
                let text = SetValueScrub.tapeLabel(mark.number, kind: kind) as NSString
                let size = text.size(withAttributes: [.font: Self.labelFont])
                let frame = CGRect(x: x - size.width / 2 - 4, y: 0, width: size.width + 8, height: 1)
                guard frame.minX >= 0, frame.maxX <= bounds.width,
                      !occupied.contains(where: { $0.intersects(frame) }) else { continue }
                occupied.append(frame)
                text.draw(at: CGPoint(x: x - size.width / 2, y: baseline + 7),
                          withAttributes: [.font: Self.labelFont,
                                           .foregroundColor: ink.withAlphaComponent(0.45 * mark.alpha)])
            }
            currentText.draw(at: CGPoint(x: currentX - currentSize.width / 2, y: baseline + 7),
                             withAttributes: [.font: Self.labelFont, .foregroundColor: accent])
        }
        for (key, tick) in ticks where tick.alpha > 0.01 {
            let x = center + CGFloat((key - value) * scale) - shift
            guard x > -4, x < bounds.width + 4 else { continue }
            let isCurrent = key == current
            let lit = isCurrent ? 1 : wake(key, now: now)
            let height = tick.rest + (Self.litHeight - tick.rest) * lit
            let width = isCurrent ? Self.currentWidth : Self.tickWidth
            let path = UIBezierPath(roundedRect: CGRect(x: x - width / 2, y: baseline - height, width: width, height: height),
                                    cornerRadius: width / 2)
            if isCurrent {
                context.setFillColor(accent.cgColor)
            } else {
                let base: CGFloat = tick.strong ? 0.55 : 0.22
                context.setFillColor(ink.withAlphaComponent((base + (0.9 - base) * lit) * tick.alpha).cgColor)
            }
            context.addPath(path.cgPath)
            context.fillPath()
        }
        // History marks ride above their values, clear of a lit tick.
        let markY = baseline - Self.litHeight - 8
        for (mark, kind) in marks {
            let x = center + CGFloat((mark - value) * scale) - shift
            guard x > 6, x < bounds.width - 6, markY > 3 else { continue }
            switch kind {
            case .best:
                Self.trophy.withTintColor(accent, renderingMode: .alwaysOriginal)
                    .draw(in: CGRect(x: x - 5.5, y: markY - 5.5, width: 11, height: 11))
            case .recent:
                context.setFillColor(ink.withAlphaComponent(0.5).cgColor)
                context.fillEllipse(in: CGRect(x: x - 2.5, y: markY - 2.5, width: 5, height: 5))
            }
        }
    }

    private static let trophy = UIImage(systemName: "trophy.fill",
                                        withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))!
}

// MARK: - Edge glow

/// A glow on one side of the bubble while holding at that screen edge keeps
/// stepping. Each side grows in from its edge and fades out in place.
final class SetValueScrubEdgeGlow: UIView {
    private let left = CAGradientLayer()
    private let right = CAGradientLayer()
    private var edge: CGFloat = 0
    private let width: CGFloat

    init(width: CGFloat) {
        self.width = width
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        layer.cornerCurve = .continuous
        for (side, isLeft) in [(left, true), (right, false)] {
            side.startPoint = CGPoint(x: isLeft ? 0 : 1, y: 0.5)
            side.endPoint = CGPoint(x: isLeft ? 1 : 0, y: 0.5)
            side.anchorPoint = CGPoint(x: isLeft ? 0 : 1, y: 0.5)
            side.opacity = 0
            side.transform = CATransform3DMakeScale(0.2, 1, 1)
            layer.addSublayer(side)
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    func setColor(_ color: UIColor) {
        let resolved = color.resolvedColor(with: traitCollection)
        for side in [left, right] {
            side.colors = [resolved.withAlphaComponent(0.32).cgColor, resolved.withAlphaComponent(0).cgColor]
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        left.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        left.position = CGPoint(x: 0, y: bounds.midY)
        right.bounds = left.bounds
        right.position = CGPoint(x: bounds.width, y: bounds.midY)
        CATransaction.commit()
    }

    /// −1 lights the left side, 1 the right, 0 neither.
    func show(_ edge: CGFloat) {
        guard edge != self.edge else { return }
        self.edge = edge
        for (side, on) in [(left, edge < 0), (right, edge > 0)] {
            let wasOff = (side.presentation()?.opacity ?? side.opacity) < 0.05
            if on, wasOff {
                // Grows in from its edge each time it comes back.
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                side.transform = CATransform3DMakeScale(0.2, 1, 1)
                CATransaction.commit()
            }
            CATransaction.begin()
            CATransaction.setAnimationDuration(on ? 0.28 : 0.22)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: on ? .easeInEaseOut : .easeOut))
            side.opacity = on ? 1 : 0
            if on { side.transform = CATransform3DIdentity }
            CATransaction.commit()
        }
    }
}

// MARK: - Bubble

/// The floating Liquid Glass bubble above the finger: the live value with its
/// unit over the camera-style tape.
final class SetValueScrubBubble: UIView {
    static let size = CGSize(width: 256, height: 112)
    static let cornerRadius: CGFloat = 28

    /// Plain, untinted Liquid Glass so the screen behind (the exercise title)
    /// stays visible through the bubble while scrubbing.
    private let glass = GlassBackgroundView(shape: .rounded(SetValueScrubBubble.cornerRadius))
    let content = UIView()
    private let valueRow = UIStackView()
    private let valueLabel = UILabel()
    private let unitLabel = UILabel()
    let ruler = SetValueScrubRuler()
    private let glow = SetValueScrubEdgeGlow(width: 64)
    private let kind: SetValueScrub.Kind
    private var accent: UIColor

    init(kind: SetValueScrub.Kind, accent: UIColor) {
        self.kind = kind
        self.accent = accent
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        isUserInteractionEnabled = false
        addSubview(glass)
        addSubview(content)

        valueLabel.font = .roundedDigits(36, .bold)
        valueLabel.textColor = accent
        unitLabel.font = HistoryChartView.rounded(17, .semibold)
        unitLabel.textColor = .secondaryLabel
        unitLabel.text = SetValueScrub.display(0, kind: kind).unit
        valueRow.addArrangedSubview(valueLabel)
        valueRow.addArrangedSubview(unitLabel)
        valueRow.axis = .horizontal
        valueRow.alignment = .lastBaseline
        valueRow.spacing = 4
        content.addSubview(valueRow)

        ruler.kind = kind
        ruler.accent = accent
        content.addSubview(ruler)

        glow.layer.cornerRadius = Self.cornerRadius
        glow.setColor(accent)
        addSubview(glow)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        content.frame = bounds
        glow.frame = bounds
        let rowSize = valueRow.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        valueRow.frame = CGRect(x: (bounds.width - rowSize.width) / 2, y: 12, width: rowSize.width, height: rowSize.height)
        ruler.frame = CGRect(x: 12, y: bounds.height - 12 - 36, width: bounds.width - 24, height: 36)
    }

    /// Shows a new value: a plain swap; the pop carries the motion.
    func show(_ value: Double) {
        let display = SetValueScrub.display(value, kind: kind)
        valueLabel.text = display.value
        unitLabel.text = display.unit
        if valueRow.frame.width != valueRow.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width {
            setNeedsLayout()
        }
    }

    /// The tape zooms to a new step size.
    func setStep(_ step: Double, animated: Bool) {
        ruler.setStep(step, animated: animated)
    }

    /// −1 while holding at the left screen edge keeps stepping, 1 at the right.
    func glowEdge(_ edge: CGFloat) {
        glow.show(edge)
    }

    /// The tape opens out from the middle as the bubble grows in.
    func openRuler() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        ruler.alpha = 0
        ruler.transform = CGAffineTransform(scaleX: 0.3, y: 1)
        UIView.animate(springDuration: 0.42, bounce: 0.22, initialSpringVelocity: 0, delay: 0, options: [.allowUserInteraction]) {
            self.ruler.alpha = 1
            self.ruler.transform = .identity
        }
    }

    /// A round number or landmark gives the value a little pop.
    func pop(_ emphasis: SetValueScrub.Emphasis) {
        guard emphasis > .tick, !UIAccessibility.isReduceMotionEnabled else { return }
        let scale: CGFloat = emphasis == .landmark ? 1.16 : 1.07
        valueRow.transform = CGAffineTransform(scaleX: scale, y: scale)
        UIView.animate(springDuration: 0.4, bounce: 0.45, initialSpringVelocity: 0, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.valueRow.transform = .identity
        }
    }
}

// MARK: - Dim

/// While scrubbing, a black fade over the rest of the screen so the value
/// being dragged and its bubble stand out. The dragged pill shows through a
/// cut-out that follows the pill as its width changes (135 → 162.5).
///
/// The cut-out has the pill's own corners: a `UIBezierPath` rounded rect
/// clamps its corners differently from a layer's continuous corners at this
/// radius/height, which left light slivers at the corners. So the dim is a
/// black layer masked by (a) a sharp-edged frame around the hole and (b) an
/// image, opaque except for the pill shape rendered from a real `CALayer`.
final class SetValueScrubDim: UIView {
    static let opacity: CGFloat = 0.45
    /// The corner image overlaps the frame by this much, so the two mask
    /// pieces never meet on an antialiased seam.
    private static let overlap: CGFloat = 2

    private let fill = CALayer()
    private let maskLayer = CALayer()
    private let frameMask = CAShapeLayer()
    private let cornerMask = CALayer()
    private var hole: CGRect = .null
    private var cornerRadius: CGFloat = 0
    private var cornerCurve: CALayerCornerCurve = .continuous
    private var renderedKey: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        fill.backgroundColor = UIColor.black.withAlphaComponent(Self.opacity).cgColor
        frameMask.fillRule = .evenOdd
        frameMask.fillColor = UIColor.black.cgColor
        maskLayer.addSublayer(frameMask)
        maskLayer.addSublayer(cornerMask)
        fill.mask = maskLayer
        layer.addSublayer(fill)
        withoutActions { layout(bounds: bounds) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        withoutActions { layout(bounds: bounds) }
    }

    /// Cuts the clear area at `hole` (window coordinates), shaped like a
    /// layer with this corner radius and curve.
    func setHole(_ hole: CGRect, cornerRadius: CGFloat, cornerCurve: CALayerCornerCurve) {
        guard hole != self.hole || cornerRadius != self.cornerRadius || cornerCurve != self.cornerCurve else { return }
        self.hole = hole
        self.cornerRadius = cornerRadius
        self.cornerCurve = cornerCurve
        withoutActions { layout(bounds: bounds) }
    }

    private func layout(bounds: CGRect) {
        fill.frame = bounds
        maskLayer.frame = bounds
        guard !hole.isNull, !hole.isEmpty else {
            frameMask.path = UIBezierPath(rect: bounds).cgPath
            cornerMask.contents = nil
            renderedKey = nil
            return
        }
        let scale = window?.screen.scale ?? traitCollection.displayScale
        // The image sits on whole pixels so its contents aren't resampled;
        // the pill is drawn at its fractional offset inside it.
        let outer = hole.insetBy(dx: -Self.overlap, dy: -Self.overlap)
        let origin = CGPoint(x: (outer.minX * scale).rounded(.down) / scale,
                             y: (outer.minY * scale).rounded(.down) / scale)
        let size = CGSize(width: ((outer.maxX - origin.x) * scale).rounded(.up) / scale,
                          height: ((outer.maxY - origin.y) * scale).rounded(.up) / scale)
        cornerMask.frame = CGRect(origin: origin, size: size)
        cornerMask.contentsScale = scale

        let sharp = hole.insetBy(dx: -Self.overlap / 2, dy: -Self.overlap / 2)
        let path = UIBezierPath(rect: bounds.insetBy(dx: -bounds.width, dy: -bounds.height))
        path.append(UIBezierPath(rect: sharp))
        frameMask.path = path.cgPath

        let offset = CGPoint(x: hole.minX - origin.x, y: hole.minY - origin.y)
        let key = "\(size)|\(hole.size)|\(offset)|\(cornerRadius)|\(cornerCurve.rawValue)|\(scale)"
        guard key != renderedKey else { return }
        renderedKey = key
        cornerMask.contents = Self.cornerImage(size: size, pill: CGRect(origin: offset, size: hole.size),
                                               radius: cornerRadius, curve: cornerCurve, scale: scale)?.cgImage
    }

    /// Opaque everywhere except the pill, which is drawn by a `CALayer` so
    /// its corners match the pill's exactly; kept a hair (0.5 pt) inside the
    /// pill so antialiasing can't show what's behind it.
    private static func cornerImage(size: CGSize, pill: CGRect, radius: CGFloat,
                                    curve: CALayerCornerCurve, scale: CGFloat) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let shape = CALayer()
        let inner = pill.insetBy(dx: 0.5, dy: 0.5)
        shape.bounds = CGRect(origin: .zero, size: inner.size)
        shape.cornerRadius = max(0, radius - 0.5)
        shape.cornerCurve = curve
        shape.backgroundColor = UIColor.black.cgColor
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            cg.setBlendMode(.destinationOut)
            cg.translateBy(x: inner.minX, y: inner.minY)
            shape.render(in: cg)
        }
    }

    private func withoutActions(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    required init?(coder: NSCoder) {
        nil
    }
}

// MARK: - Lane tag

/// While dragging a value with more than one step size: a glass tag beside
/// the finger with the current step, riding up and down with it, and a tiny
/// tick at the left edge where each other lane begins.
final class SetValueScrubLanes: UIView {
    static let tagInset: CGFloat = 32

    private let chip = UIView()
    private let chipGlass = GlassBackgroundView(shape: .capsule)
    private let label = UILabel()
    private let originY: CGFloat
    private var step: Double?

    /// `originY` is the height where the scrub began in this view's space.
    init(frame: CGRect, originY: CGFloat, levels: Range<Int>, accent: UIColor) {
        self.originY = originY
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let tickX = max(4, Self.tagInset - 14)
        for level in levels where level != 0 {
            let tickY = originY + SetValueScrub.offset(forLevel: level)
            let tick = UIView(frame: CGRect(x: tickX, y: tickY - 1, width: 8, height: 2))
            tick.backgroundColor = UIColor.label.withAlphaComponent(0.25)
            tick.layer.cornerRadius = 1
            addSubview(tick)
        }
        label.font = .roundedDigits(14, .semibold)
        label.textColor = accent
        chip.addSubview(chipGlass)
        chip.addSubview(label)
        addSubview(chip)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func update(_ scrub: SetValueScrub, depth: CGFloat, animated: Bool) {
        let step = scrub.step
        if step != self.step {
            self.step = step
            if animated, !UIAccessibility.isReduceMotionEnabled {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.18
                label.layer.add(fade, forKey: "lane")
            }
            label.text = SetValueScrub.laneLabel(step, kind: scrub.kind)
            label.sizeToFit()
        }
        let size = CGSize(width: label.bounds.width + 24, height: 32)
        chip.frame = CGRect(x: Self.tagInset, y: originY + depth - size.height / 2, width: size.width, height: size.height)
        chipGlass.frame = chip.bounds
        label.center = CGPoint(x: size.width / 2, y: size.height / 2)
    }
}

// MARK: - Gesture

/// Drag sideways to change the value. A small nudge stays in the pill. A hold
/// or a longer drag reveals the ruler and its step tag. Move vertically while
/// scrubbing to choose the step size and sideways to adjust the value. A quick
/// vertical drag can still scroll the page, and a plain tap still types.
@MainActor
final class SetValueScrubber: NSObject, UIGestureRecognizerDelegate {
    var canBegin: () -> Bool = { true }
    var accent: () -> UIColor = { .fitnessRulerAccent }
    /// The lifted view's color once let go; nil keeps a light accent tint.
    var restingBackground: (() -> UIColor)?
    var onBegin: (() -> Void)?
    var onChange: ((_ value: Double, _ isQuietNudge: Bool) -> Void)?
    var onReveal: (() -> Void)?
    var onEnd: (() -> Void)?
    /// A round number or landmark was crossed (the strongest one wins).
    var onEmphasis: ((SetValueScrub.Emphasis) -> Void)?
    var recordsLessonUsage = true
    /// When set, the scrub drives this tape in place (the expanded set's
    /// ruler) instead of opening the floating bubble and dimming the screen.
    /// The step lanes, edge repeat and haptics stay the same.
    weak var inlineRuler: SetValueScrubRuler? {
        didSet { inlineRuler?.setStep(SetValueScrub(kind: kind(), value: 0).step, animated: false) }
    }
    /// The tape that follows the finger: the inline one or the bubble's.
    private var tape: SetValueScrubRuler? { inlineRuler ?? bubble?.ruler }
    var activeLevel: Int { scrub?.level ?? 0 }

    private let kind: () -> SetValueScrub.Kind
    private let value: () -> Double
    private weak var host: UIView?
    /// The view that lifts while scrubbing (the pill inside the host).
    private weak var lifted: UIView?
    private let pan = UIPanGestureRecognizer()
    private var scrub: SetValueScrub?
    private var bubble: SetValueScrubBubble?
    private var dim: SetValueScrubDim?
    private var lastTick: CFTimeInterval = 0
    private var lanes: SetValueScrubLanes?
    /// Where the scrub began and where the finger is now, in the window.
    private var originInWindow: CGPoint = .zero
    private var fingerInWindow: CGPoint = .zero
    /// Where the finger first landed. The pan only begins after the finger
    /// has moved a little, and that travel counts toward the scrub.
    private var touchDownInWindow: CGPoint?
    private var depth: CGFloat { fingerInWindow.y - originInWindow.y }
    /// Frames while scrubbing, for the edge repeat and the reveal delay.
    private var ticker: CADisplayLink?
    /// The inline ruler's coast after a flick, in drag points per second.
    private var momentum: CGFloat = 0
    private var coast: CADisplayLink?
    private var lastCoastTime: CFTimeInterval = 0

    // Quiet nudges: the bubble and lanes wait until the drag is a real scrub.
    static let revealSteps = 8
    static let revealDelay: CFTimeInterval = 0.3
    private var revealed = false
    private var scrubStart: CFTimeInterval = 0
    private var stepsTaken = 0

    /// Steps per second when edge stepping starts; it speeds up the closer and longer it's held.
    static let edgeRate: Double = 6
    private var edgeHold = SetValueEdgeHold()
    private var edgeCarry: Double = 0
    private var edgeStalled = false
    private var edgeDirection: CGFloat = 0
    private let selection = UISelectionFeedbackGenerator()
    private let roundTap = UIImpactFeedbackGenerator(style: .medium)
    private let landmarkTap = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let wall = UIImpactFeedbackGenerator(style: .heavy)

    private(set) var isScrubbing = false

    init(host: UIView, lifting lifted: UIView?, allowsHold: Bool = false,
         kind: @escaping () -> SetValueScrub.Kind, value: @escaping () -> Double) {
        self.host = host
        self.lifted = lifted
        self.kind = kind
        self.value = value
        super.init()
        pan.addTarget(self, action: #selector(handle(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        host.addGestureRecognizer(pan)
        if allowsHold {
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
            hold.minimumPressDuration = Self.revealDelay
            hold.allowableMovement = 8
            hold.delegate = self
            host.addGestureRecognizer(hold)
        }
    }

    // MARK: Gesture rules

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard canBegin() else { return false }
        guard gestureRecognizer === pan else { return true }
        let velocity = pan.velocity(in: host)
        // Sideways only, so the page keeps scrolling under a vertical drag.
        return abs(velocity.x) > abs(velocity.y) * 1.2
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        // Scrolling and paging wait to see if this is a scrub first.
        other.view is UIScrollView
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        stopCoast()
        if let window = host?.window { touchDownInWindow = touch.location(in: window) }
        selection.prepare()
        soft.prepare()
        return true
    }

    // MARK: Phases

    @objc private func handle(_ gesture: UIGestureRecognizer) {
        switch gesture.state {
        case .began: begin(gesture)
        case .changed: move(gesture)
        case .ended, .cancelled, .failed: end()
        default: break
        }
    }

    private func begin(_ gesture: UIGestureRecognizer) {
        guard let window = host?.window else { return }
        var scrub = SetValueScrub(kind: kind(), value: value())
        scrub.earlyFirstStep = inlineRuler == nil
        self.scrub = scrub
        isScrubbing = true
        let finger = gesture.location(in: window)
        // A pan starts from where the finger landed, so its first few points count.
        originInWindow = gesture === pan ? (touchDownInWindow ?? finger) : finger
        fingerInWindow = originInWindow
        soft.impactOccurred(intensity: 0.7)
        roundTap.prepare()
        landmarkTap.prepare()
        onBegin?()
        lift(true)
        revealed = false
        stepsTaken = 0
        scrubStart = CACurrentMediaTime()
        stopEdgeRepeat()
        if gesture !== pan { reveal(scrub) }
        let ticker = CADisplayLink(target: self, selector: #selector(tick))
        ticker.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
        ticker.add(to: .main, forMode: .common)
        self.ticker = ticker
        if fingerInWindow != finger { move(gesture) }
    }

    private func move(_ gesture: UIGestureRecognizer) {
        guard let window = host?.window, var scrub else { return }
        let finger = gesture.location(in: window)
        let dx = (finger.x - fingerInWindow.x) * inlineDirection
        fingerInWindow = finger
        let levelBefore = scrub.level
        let stepChanged = scrub.setDepth(depth)
        let change = scrub.drag(by: dx)
        self.scrub = scrub
        if stepChanged {
            if scrub.level > levelBefore {
                landmarkTap.impactOccurred(intensity: 0.7)
                landmarkTap.prepare()
            } else {
                soft.impactOccurred(intensity: 0.7)
                soft.prepare()
            }
            tape?.setStep(scrub.step, animated: true)
            // The inline ruler shows the step tag only off the row's lane.
            if inlineRuler != nil, revealed {
                if scrub.level != 0 { showLanes(scrub) } else { hideLanes() }
            }
        }
        lanes?.update(scrub, depth: depth, animated: true)
        show(change, scrub: scrub)
    }

    /// The inline ruler is a tape under the finger: dragging right pulls
    /// lower values in from the left, and the ticks keep pace with the
    /// finger. The hold-to-adjust bubble works like a slider instead.
    private var inlineDirection: CGFloat {
        inlineRuler == nil ? 1 : -SetValueScrub.pointsPerStepDefault / SetValueScrubRuler.spacing
    }

    private func show(_ change: SetValueScrub.Change, scrub: SetValueScrub) {
        apply(change, scrub: scrub)
        tape?.move(to: scrub.position, value: scrub.value)
        // Past an end the bubble stretches a little that way, like a rubber band.
        let pull = scrub.overshoot
        let stretch = 10 * tanh(pull / 60)
        bubble?.layer.sublayerTransform = CATransform3DMakeTranslation(stretch, 0, 0)
        inlineRuler?.layer.sublayerTransform = CATransform3DMakeTranslation(stretch, 0, 0)
    }

    /// Haptics, the bubble and the value for the steps one movement made.
    private func apply(_ change: SetValueScrub.Change, scrub: SetValueScrub) {
        let now = CACurrentMediaTime()
        // One haptic per frame, the strongest step crossed wins.
        if let strongest = change.steps.map(\.emphasis).max() {
            if stepsTaken == 0, recordsLessonUsage {
                InputScrubLesson.markFamiliar()
            }
            switch strongest {
            case .landmark:
                landmarkTap.impactOccurred(intensity: 1)
                landmarkTap.prepare()
            case .round:
                roundTap.impactOccurred(intensity: 0.75)
                roundTap.prepare()
            case .tick:
                // Rapid ticks blur into a buzz; space them a little.
                if now - lastTick > 0.03 {
                    selection.selectionChanged()
                    selection.prepare()
                }
            }
            lastTick = now
            bubble?.show(scrub.value)
            bubble?.pop(strongest)
            if strongest > .tick { onEmphasis?(strongest) }
        }
        if change.hitLimit {
            wall.impactOccurred(intensity: 0.8)
        }
        stepsTaken += change.steps.count
        revealIfNeeded(scrub)
        if !change.steps.isEmpty {
            onChange?(scrub.value, !revealed)
        }
    }

    @objc private func tick() {
        guard isScrubbing, let scrub else { return }
        revealIfNeeded(scrub)
        edgeRepeat()
        updateDimHole()
    }

    /// Opens the bubble and lanes once the drag is more than a nudge: enough
    /// steps, long enough, or into another step lane.
    private func revealIfNeeded(_ scrub: SetValueScrub) {
        guard !revealed else { return }
        guard stepsTaken >= Self.revealSteps || CACurrentMediaTime() - scrubStart >= Self.revealDelay || scrub.level != 0 else { return }
        reveal(scrub)
    }

    private func reveal(_ scrub: SetValueScrub) {
        revealed = true
        onReveal?()
        if inlineRuler == nil {
            showDim()
            showBubble(scrub)
        }
        // A plain sideways drag on the inline ruler keeps the tag hidden.
        if inlineRuler == nil || scrub.level != 0 { showLanes(scrub) }
    }

    /// Holding still near a screen edge keeps stepping at the current step
    /// size: left subtracts, right adds. The finger has to rest in the zone
    /// before the first step, so a scroll or a drag that only reaches the
    /// edge does not start it. Once it is going, it speeds up the closer to
    /// the edge and the longer it is held.
    private func edgeRepeat() {
        guard inlineRuler == nil, var scrub, let width = host?.window?.bounds.width else { return stopEdgeRepeat() }
        let now = CACurrentMediaTime()
        guard let direction = edgeHold.update(finger: fingerInWindow, width: width, now: now) else {
            clearEdgeRepeat()
            return
        }
        let held = now - (edgeHold.steppingSince ?? now)
        if edgeDirection != direction {
            edgeDirection = direction
            bubble?.glowEdge(direction)
        }
        // 0 at the inner end of the zone, 1 at the screen edge.
        let fromEdge = min(fingerInWindow.x, width - fingerInWindow.x)
        let closeness = Double(1 - max(0, fromEdge) / SetValueEdgeHold.zone)
        let rate = Self.edgeRate * (0.5 + closeness) * min(3, 1 + held / 0.8)
        edgeCarry += rate / 30
        while edgeCarry >= 1 {
            edgeCarry -= 1
            let change = scrub.repeatStep(up: direction > 0)
            if change.hitLimit {
                if !edgeStalled { wall.impactOccurred(intensity: 0.8) }
                edgeStalled = true
                edgeCarry = 0
                break
            }
            edgeStalled = false
            self.scrub = scrub
            apply(change, scrub: scrub)
            tape?.move(to: scrub.position, value: scrub.value)
        }
        self.scrub = scrub
    }

    private func clearEdgeRepeat() {
        edgeCarry = 0
        edgeStalled = false
        if edgeDirection != 0 {
            edgeDirection = 0
            bubble?.glowEdge(0)
        }
    }

    private func stopEdgeRepeat() {
        edgeHold.reset()
        clearEdgeRepeat()
    }

    private func end() {
        guard isScrubbing, coast == nil else { return }
        // A flick on the inline ruler keeps it rolling, then slows to a stop.
        if inlineRuler != nil, let scrub, scrub.overshoot == 0 {
            let velocity = pan.velocity(in: host).x * inlineDirection
            if abs(velocity) > 260 {
                momentum = max(-6000, min(6000, velocity))
                lastCoastTime = CACurrentMediaTime()
                let link = CADisplayLink(target: self, selector: #selector(coastStep))
                link.add(to: .main, forMode: .common)
                coast = link
                return
            }
        }
        if var scrub {
            let change = scrub.finishNudge(afterSteps: stepsTaken)
            self.scrub = scrub
            if !change.steps.isEmpty { apply(change, scrub: scrub) }
        }
        settle()
    }

    /// Like a scroll view's normal deceleration.
    @objc private func coastStep(_ link: CADisplayLink) {
        guard var scrub else { return stopCoast() }
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(1.0 / 30, now - lastCoastTime))
        lastCoastTime = now
        let change = scrub.drag(by: momentum * dt)
        self.scrub = scrub
        show(change, scrub: scrub)
        momentum *= pow(0.994, dt * 1000)
        if abs(momentum) < 40 || scrub.overshoot != 0 { stopCoast() }
    }

    /// A touch catches the rolling tape where it is.
    private func stopCoast() {
        guard let coast else { return }
        coast.invalidate()
        self.coast = nil
        momentum = 0
        if var scrub, scrub.overshoot != 0 {
            _ = scrub.drag(by: -scrub.overshoot)
            self.scrub = scrub
        }
        settle()
    }

    private func settle() {
        guard isScrubbing else { return }
        isScrubbing = false
        scrub = nil
        touchDownInWindow = nil
        ticker?.invalidate()
        ticker = nil
        stopEdgeRepeat()
        soft.impactOccurred(intensity: 0.4)
        if let inlineRuler {
            // The tape settles on the value and zooms back to the row's step.
            let value = self.value()
            inlineRuler.move(to: value, value: value, marking: false)
            inlineRuler.setStep(SetValueScrub(kind: kind(), value: value).step, animated: true)
            inlineRuler.layer.sublayerTransform = CATransform3DIdentity
        }
        lift(false)
        hideBubble()
        hideLanes()
        hideDim()
        onEnd?()
    }

    // MARK: Motion

    /// The pill stays put; only its tint deepens a little while held.
    private func lift(_ up: Bool) {
        guard let lifted else { return }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            lifted.transform = .identity
            lifted.backgroundColor = up || self.restingBackground == nil
                ? self.accent().withAlphaComponent(up ? 0.16 : 0.1)
                : self.restingBackground?()
        }
    }

    private func showBubble(_ scrub: SetValueScrub) {
        guard let host, let lifted, let window = host.window else { return }
        let bubble = SetValueScrubBubble(kind: scrub.kind, accent: accent())
        bubble.show(scrub.value)
        bubble.setStep(scrub.step, animated: false)
        bubble.ruler.move(to: scrub.position, value: scrub.value, marking: false)
        let pill = lifted.convert(lifted.bounds, to: window)
        let size = SetValueScrubBubble.size
        let margin: CGFloat = 12
        // Prefer above the pill so the finger does not cover the value.
        // Near the top edge, keep it above and clamp into the safe area
        // instead of flipping under the finger.
        var origin = CGPoint(x: pill.midX - size.width / 2, y: pill.minY - size.height - 14)
        origin.x = min(window.bounds.width - size.width - margin, max(margin, origin.x))
        let minY = window.safeAreaInsets.top + 4
        if origin.y < minY {
            origin.y = minY
        }
        bubble.frame = CGRect(origin: origin, size: size)
        window.addSubview(bubble)
        bubble.layoutIfNeeded()
        self.bubble = bubble

        guard !UIAccessibility.isReduceMotionEnabled else {
            bubble.alpha = 0
            UIView.animate(withDuration: 0.15) { bubble.alpha = 1 }
            return
        }
        // Grows out of the pill on a spring while its content comes into focus.
        let from = CGPoint(x: pill.midX - bubble.center.x, y: pill.midY - bubble.center.y)
        bubble.transform = CGAffineTransform(translationX: from.x * 0.85, y: from.y * 0.85).scaledBy(x: 0.3, y: 0.3)
        bubble.alpha = 0
        UIView.animate(springDuration: 0.42, bounce: 0.32, initialSpringVelocity: 0, delay: 0, options: [.allowUserInteraction]) {
            bubble.transform = .identity
        }
        UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            bubble.alpha = 1
        }
        // The content rises and fades in. A blur-in here rendered the bubble
        // and blurred it on the main thread at every reveal, which hitched
        // the drag just as it got going.
        let content = bubble.content
        content.alpha = 0
        content.transform = CGAffineTransform(translationX: 0, y: 4)
        UIView.animate(withDuration: 0.28, delay: 0.03, options: [.curveEaseOut, .allowUserInteraction]) {
            content.alpha = 1
            content.transform = .identity
        }
        bubble.openRuler()
    }

    /// Fades the rest of the screen to black, leaving the dragged pill clear.
    private func showDim() {
        guard dim == nil, let window = host?.window else { return }
        let dim = SetValueScrubDim(frame: window.bounds)
        dim.alpha = 0
        window.addSubview(dim)
        self.dim = dim
        updateDimHole()
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { dim.alpha = 1 }
    }

    /// Keeps the cut-out on the pill, which widens or narrows as the value
    /// gains or loses digits; it follows the on-screen (animating) frame.
    private func updateDimHole() {
        guard let dim, let lifted, let parent = lifted.superview, let window = dim.window else { return }
        let layer = lifted.layer.presentation() ?? lifted.layer
        let pill = parent.convert(layer.frame, to: window)
        let radius = layer.cornerRadius > 0 ? layer.cornerRadius : min(pill.height / 2, 14)
        // The hole takes the pill's own frame, radius and corner curve (the
        // dim keeps it a hair inside). A larger or differently curved hole
        // showed the undimmed white card around the translucent pill.
        dim.setHole(pill, cornerRadius: radius, cornerCurve: layer.cornerCurve)
    }

    private func hideDim() {
        guard let dim else { return }
        self.dim = nil
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            dim.alpha = 0
        } completion: { _ in
            dim.removeFromSuperview()
        }
    }

    /// The step tag beside the finger, when there is more than one step.
    private func showLanes(_ scrub: SetValueScrub) {
        guard lanes == nil, scrub.levels.count > 1, let window = host?.window else { return }
        let lanes = SetValueScrubLanes(frame: window.bounds, originY: originInWindow.y,
                                       levels: scrub.levels, accent: accent())
        lanes.update(scrub, depth: depth, animated: false)
        lanes.alpha = 0
        window.addSubview(lanes)
        self.lanes = lanes
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction]) { lanes.alpha = 1 }
    }

    private func hideLanes() {
        guard let lanes else { return }
        self.lanes = nil
        UIView.animate(withDuration: 0.2, animations: { lanes.alpha = 0 }) { _ in lanes.removeFromSuperview() }
    }

    private func hideBubble() {
        guard let bubble else { return }
        self.bubble = nil
        guard !UIAccessibility.isReduceMotionEnabled, let lifted, let window = bubble.window else {
            UIView.animate(withDuration: 0.15, animations: { bubble.alpha = 0 }) { _ in bubble.removeFromSuperview() }
            return
        }
        // Shrinks back into the pill, softening as it goes.
        let pill = lifted.convert(lifted.bounds, to: window)
        let to = CGPoint(x: pill.midX - bubble.center.x, y: pill.midY - bubble.center.y)
        UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            bubble.transform = CGAffineTransform(translationX: to.x * 0.8, y: to.y * 0.8).scaledBy(x: 0.35, y: 0.35)
        }
        UIView.animate(withDuration: 0.2, delay: 0.04, options: [.curveEaseIn, .beginFromCurrentState]) {
            bubble.alpha = 0
        } completion: { _ in
            bubble.removeFromSuperview()
        }
    }
}
