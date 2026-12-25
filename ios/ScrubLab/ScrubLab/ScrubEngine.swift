import Foundation

// MARK: - Units

/// What the pill holds. Steps go from the finest to the coarsest,
/// matching Fast Gym's `SetValueScrub`.
enum ScrubUnit: String, CaseIterable, Identifiable, Codable {
    case pounds, kilograms, reps

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pounds: "lb"
        case .kilograms: "kg"
        case .reps: "reps"
        }
    }

    var steps: [Double] {
        switch self {
        case .pounds: [2.5, 5, 10, 25, 45]
        case .kilograms: [1, 2.5, 5, 10, 20]
        // Reps only ever go one at a time.
        case .reps: [1]
        }
    }

    var minimum: Double { self == .reps ? 1 : 0 }
    var maximum: Double {
        switch self {
        case .pounds: 1000
        case .kilograms: 500
        case .reps: 100
        }
    }

    var start: Double {
        switch self {
        case .pounds: 135
        case .kilograms: 60
        case .reps: 8
        }
    }

    enum Emphasis: Int, Comparable {
        case tick, round, landmark
        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// A tick for every step, firmer at round numbers, strongest at plate
    /// milestones (135, 225, 315 lb) and 10 reps.
    func emphasis(of value: Double) -> Emphasis {
        switch self {
        case .reps:
            if value.isMultiple(of: 10) { return .landmark }
            return value.isMultiple(of: 5) ? .round : .tick
        case .pounds:
            if value >= 135, (value - 45).isMultiple(of: 90) { return .landmark }
            return value.isMultiple(of: 25) ? .round : .tick
        case .kilograms:
            if value >= 60, (value - 20).isMultiple(of: 40) { return .landmark }
            return value.isMultiple(of: 10) ? .round : .tick
        }
    }

    func format(_ value: Double) -> String {
        if self == .reps { return "\(Int(value.rounded()))" }
        if abs(value - value.rounded()) < 0.001 { return "\(Int(value.rounded()))" }
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }

    /// Ruler layout for a step: value per tick, points per tick, taller ticks
    /// and labels (counted from `offset`, so 45 lb steps label 45, 135, 225).
    func ruler(step: Double) -> (unit: Double, spacing: Double, tall: Double, label: Double, offset: Double) {
        switch (self, step) {
        case (.reps, 2): (1, 8, 2, 10, 0)
        case (.reps, 5): (1, 5, 5, 10, 0)
        case (.reps, _): (1, 14, 1, 5, 0)
        case (.pounds, 5): (5, 8, 10, 50, 0)
        case (.pounds, 10): (5, 6, 10, 50, 0)
        case (.pounds, 25): (5, 5, 25, 100, 0)
        case (.pounds, 45): (45, 16, 45, 90, 45)
        case (.pounds, _): (2.5, 8, 5, 25, 0)
        case (.kilograms, 2.5): (2.5, 8, 5, 20, 0)
        case (.kilograms, 5): (2.5, 6, 5, 20, 0)
        case (.kilograms, 10): (5, 6, 10, 50, 0)
        case (.kilograms, 20): (20, 16, 20, 40, 20)
        case (.kilograms, _): (1, 8, 5, 10, 0)
        }
    }
}

extension Double {
    func isMultiple(of step: Double) -> Bool {
        let ratio = self / step
        return abs(ratio - ratio.rounded()) < 1e-6
    }
}

// MARK: - Sensitivity

/// How finger movement turns into steps.
enum SensitivityModel: String, CaseIterable, Identifiable, Codable {
    case fixed, depth, speed, hybrid, acceleration, precision

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fixed: "Fixed"
        case .depth: "Height picks step"
        case .speed: "Speed picks step"
        case .hybrid: "Height or speed"
        case .acceleration: "Speed shortens travel"
        case .precision: "Height slows down"
        }
    }

    var summary: String {
        switch self {
        case .fixed: "One step size. The same finger travel always makes one step."
        case .depth: "Fast Gym today. Move above the pill for the finest weight step or below it for bigger steps."
        case .speed: "Flick faster for bigger steps; slow down to go back to the finest step."
        case .hybrid: "Uses whichever is bigger: the step from finger height or from speed."
        case .acceleration: "Always the finest step, but a fast drag needs less travel per step, like a mouse pointer."
        case .precision: "Always the finest step. Moving the finger away slows it: full, ½, ¼, ⅒ speed, like the iOS media scrubber."
        }
    }

    var usesDepth: Bool { self == .depth || self == .hybrid || self == .precision }
    var usesSpeed: Bool { self == .speed || self == .hybrid || self == .acceleration }
}

struct ScrubTuning: Codable, Equatable {
    /// Finger travel for one step at normal rate.
    var pointsPerStep: Double = 16
    /// Height of the first band below the row, for height-based models.
    var bandSpacing: Double = 56
    /// Each further band is this many times as tall as the one before:
    /// below 1 gives the fine steps more room, above 1 the big ones.
    var bandGrowth: Double = 1
    /// Extra distance needed to go back to a finer band, so it doesn't flicker.
    var bandSlack: Double = 8
    /// Show the bands as labelled lanes while dragging.
    var showLanes: Bool = true
    /// Count moving up from the pill as well as down.
    var bothDirections: Bool = false
    /// Speed (pt/s) that unlocks the first bigger step.
    var speedThreshold: Double = 450
    /// Each further step needs this many times more speed.
    var speedSpread: Double = 1.8
    /// How quickly the measured speed follows the finger (0–1).
    var speedSmoothing: Double = 0.3
    /// Seconds below a threshold before dropping back to a finer step.
    var speedHold: Double = 0.25
    /// Acceleration strength: travel shrinks by 1 + gain × speed / 1000.
    var accelerationGain: Double = 1.5
    /// Haptics on/off and the shortest gap between plain ticks.
    var haptics: Bool = true
    var tickGap: Double = 0.03
    /// Pull past the ends like a rubber band.
    var rubberBand: Bool = true
    /// Holding near a screen edge keeps stepping (left subtracts, right adds).
    var edgeRepeat: Bool = true
    /// How close to the edge (pt) the hold counts.
    var edgeZone: Double = 44
    /// Steps per second when it starts; it speeds up the deeper and longer you hold.
    var edgeRate: Double = 6
    /// Leave out the finest weight step (2.5 lb, 1 kg), so weights stay
    /// on whole 5 lb / 2.5 kg jumps.
    var dropFineStep: Bool = true
}

extension ScrubTuning {
    /// Missing keys (settings saved by an older build) keep their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ScrubTuning()
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        self.init()
        pointsPerStep = v(.pointsPerStep, d.pointsPerStep)
        bandSpacing = v(.bandSpacing, d.bandSpacing)
        bandGrowth = v(.bandGrowth, d.bandGrowth)
        bandSlack = v(.bandSlack, d.bandSlack)
        showLanes = v(.showLanes, d.showLanes)
        bothDirections = v(.bothDirections, d.bothDirections)
        speedThreshold = v(.speedThreshold, d.speedThreshold)
        speedSpread = v(.speedSpread, d.speedSpread)
        speedSmoothing = v(.speedSmoothing, d.speedSmoothing)
        speedHold = v(.speedHold, d.speedHold)
        accelerationGain = v(.accelerationGain, d.accelerationGain)
        haptics = v(.haptics, d.haptics)
        tickGap = v(.tickGap, d.tickGap)
        rubberBand = v(.rubberBand, d.rubberBand)
        edgeRepeat = v(.edgeRepeat, d.edgeRepeat)
        edgeZone = v(.edgeZone, d.edgeZone)
        edgeRate = v(.edgeRate, d.edgeRate)
        dropFineStep = v(.dropFineStep, d.dropFineStep)
    }
}

/// Precision model's rate for each height band.
let precisionRates: [Double] = [1, 0.5, 0.25, 0.1]

// MARK: - Engine

/// One scrub, from touch-down to lift-off.
struct ScrubEngine {
    let unit: ScrubUnit
    let model: SensitivityModel
    let tuning: ScrubTuning

    private(set) var value: Double
    /// Movement that hasn't added up to a whole step yet.
    private(set) var residual: Double = 0
    /// Distance pushed past an end.
    private(set) var overshoot: Double = 0
    /// Index into `steps`.
    private(set) var level = 0
    /// Height band for depth and precision.
    private(set) var band = 0
    /// Smoothed horizontal finger speed, pt/s.
    private(set) var speed: Double = 0
    /// Finger height relative to touch-down, positive downward.
    private(set) var depth: Double = 0
    private var lastTime: TimeInterval?
    private var speedBelowSince: TimeInterval?
    /// The step speed alone asks for, held briefly when slowing down.
    private(set) var speedStep = 0

    struct Change {
        var steps: [(value: Double, emphasis: ScrubUnit.Emphasis)] = []
        var hitLimit = false
        /// +1 when the step got bigger, −1 when finer.
        var levelChange = 0
    }

    init(unit: ScrubUnit, model: SensitivityModel, tuning: ScrubTuning, value: Double) {
        self.unit = unit
        self.model = model
        self.tuning = tuning
        self.value = min(unit.maximum, max(unit.minimum, value))
        level = rowBand
        band = rowBand
    }

    /// The step sizes in play, finest first.
    var steps: [Double] {
        tuning.dropFineStep && unit != .reps && unit.steps.count > 1 ? Array(unit.steps.dropFirst()) : unit.steps
    }

    var step: Double { steps[min(level, steps.count - 1)] }

    /// Precision model's speed multiplier.
    var rate: Double { model == .precision ? precisionRates[min(band, precisionRates.count - 1)] : 1 }

    /// Finger travel per step right now.
    var travelPerStep: Double {
        var points = tuning.pointsPerStep
        if model == .acceleration { points /= 1 + tuning.accelerationGain * speed / 1000 }
        points /= rate
        return max(2, points)
    }

    /// The value under the ruler's needle, following the finger between steps.
    var position: Double { value + residual / travelPerStep * step }

    /// Speeds at which each bigger step unlocks.
    var speedThresholds: [Double] {
        (1..<steps.count).map { tuning.speedThreshold * pow(tuning.speedSpread, Double($0 - 1)) }
    }

    mutating func move(dx: Double, depth: Double, time: TimeInterval) -> Change {
        var change = Change()
        if let lastTime, time > lastTime {
            let instant = abs(dx) / max(time - lastTime, 1.0 / 240)
            speed += tuning.speedSmoothing * (instant - speed)
        }
        lastTime = time
        self.depth = depth
        band = nextBand()

        let before = level
        let travelBefore = travelPerStep
        let target = nextLevel(time: time)
        if target != level {
            level = target
            change.levelChange = target > before ? 1 : -1
        }
        // Keep the needle where it was when the step or travel changes.
        residual = residual / travelBefore * travelPerStep

        var dx = dx
        if overshoot != 0, dx != 0, (overshoot > 0) != (dx > 0) {
            let take = min(abs(overshoot), abs(dx))
            let sign: Double = overshoot > 0 ? 1 : -1
            overshoot -= sign * take
            dx += sign * take
            if abs(overshoot) < 0.01 { overshoot = 0 }
        }
        residual += dx
        while abs(residual) >= travelPerStep {
            let up = residual > 0
            let next = stepped(up: up)
            if next == value {
                if overshoot == 0 { change.hitLimit = true }
                overshoot += residual
                residual = 0
                break
            }
            value = next
            residual -= up ? travelPerStep : -travelPerStep
            change.steps.append((next, unit.emphasis(of: next)))
        }
        if (residual > 0 && value >= unit.maximum) || (residual < 0 && value <= unit.minimum) {
            if overshoot == 0 { change.hitLimit = true }
            overshoot += residual
            residual = 0
        }
        if !tuning.rubberBand { overshoot = 0 }
        return change
    }

    /// One step from holding at a screen edge. No finger travel, so the
    /// measured speed and the needle's in-between position are untouched.
    mutating func repeatStep(up: Bool) -> Change {
        var change = Change()
        let next = stepped(up: up)
        if next == value {
            change.hitLimit = true
            return change
        }
        value = next
        change.steps.append((next, unit.emphasis(of: next)))
        return change
    }

    /// The next grid value; an off-grid value lands on the grid first.
    private func stepped(up: Bool) -> Double {
        let ratio = value / step
        let index = up ? (ratio + 1e-6).rounded(.down) + 1 : (ratio - 1e-6).rounded(.up) - 1
        let next = (index * step * 1000).rounded() / 1000
        return min(unit.maximum, max(unit.minimum, next))
    }

    /// How many height bands this model has.
    var bandCount: Int { model == .precision ? precisionRates.count : steps.count }

    /// The finest weight band sits above the row when using directional height lanes.
    var rowBand: Int {
        (model == .depth || model == .hybrid) && unit != .reps && !tuning.dropFineStep && !tuning.bothDirections ? 1 : 0
    }

    /// The distance from the row to the band's threshold. The finer band is above the row.
    func bandStart(_ index: Int) -> Double {
        let offset = index - rowBand
        if offset < 0 { return -tuning.bandSpacing }
        return (0..<offset).reduce(0) { $0 + tuning.bandSpacing * pow(tuning.bandGrowth, Double($1)) }
    }

    /// What each band does, e.g. "5 lb" or "×½".
    var bandLabels: [String] {
        if model == .precision { return ["×1", "×½", "×¼", "×⅒"] }
        return steps.map { "\(unit.format($0)) \(unit.label)" }
    }

    private func nextBand() -> Int {
        if rowBand > 0 {
            let fineBoundary = bandStart(0) + (band == 0 ? tuning.bandSlack : 0)
            if depth <= fineBoundary { return 0 }
        }
        let distance = tuning.bothDirections ? abs(depth) : max(0, depth)
        var next = rowBand
        for index in (rowBand + 1)..<bandCount where distance >= bandStart(index) { next = index }
        // Going back up has to clear the boundary by the slack.
        if next < band, distance >= bandStart(band) - tuning.bandSlack { next = band }
        return next
    }

    private mutating func nextLevel(time: TimeInterval) -> Int {
        switch model {
        case .fixed, .acceleration, .precision:
            return 0
        case .depth:
            return band
        case .speed:
            return speedLevel(time: time)
        case .hybrid:
            return max(band, speedLevel(time: time))
        }
    }

    /// Going up is immediate; going back down waits `speedHold`.
    private mutating func speedLevel(time: TimeInterval) -> Int {
        let wanted = speedThresholds.filter { speed >= $0 }.count
        if wanted >= speedStep {
            speedBelowSince = nil
            speedStep = wanted
        } else if let since = speedBelowSince {
            if time - since >= tuning.speedHold {
                speedBelowSince = time
                speedStep = max(wanted, speedStep - 1)
            }
        } else {
            speedBelowSince = time
        }
        return speedStep
    }
}
