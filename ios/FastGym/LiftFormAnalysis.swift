import CoreGraphics
import Foundation

// Form check: follows a lift from body keypoints (Vision body pose, see
// BodyPoseDetector.swift), counts reps and scores each one with a few
// deliberately simple, explainable checks. Everything here is plain math on
// 2D points so it can be unit tested without a camera.
//
// Coordinates: joints are normalized to the upright image (0...1, origin top
// left, y grows downward). `PoseFrame.point` rescales x by the image aspect so
// distances and angles are measured in true proportions.

// MARK: - Lifts

/// The lifts Form check knows how to follow.
enum LiftKind: String, CaseIterable, Sendable {
    case squat, bench, deadlift

    var title: String {
        switch self {
        case .squat: AppLanguage.text("Squat")
        case .bench: AppLanguage.text("Bench press")
        case .deadlift: AppLanguage.text("Deadlift")
        }
    }

    /// The joint angle shown live: knee for squats, hip for deadlifts, elbow for bench.
    var mainJoint: PoseJoint {
        switch self {
        case .squat: .leftKnee
        case .bench: .leftElbow
        case .deadlift: .leftHip
        }
    }

    var mainAngleName: String {
        switch self {
        case .squat: AppLanguage.text("Knee")
        case .bench: AppLanguage.text("Elbow")
        case .deadlift: AppLanguage.text("Hip")
        }
    }

    func mainAngle(in frame: PoseFrame) -> Double? {
        switch self {
        case .squat: frame.kneeAngle
        case .bench: frame.elbowAngle
        case .deadlift: frame.hipAngle
        }
    }

    /// The camera view that shows most of this lift's checks.
    var preferredView: CameraView {
        self == .bench ? .front : .side
    }

    /// A height that rises and falls with the bar, larger at the top of the
    /// lift: the hips for squats, the shoulders for deadlifts, and the hands
    /// above the shoulders for bench. Assumes a still camera.
    func barHeight(in frame: PoseFrame) -> Double? {
        if let movement = frame.movement, movement.lift == self {
            return -Double(movement.imagePoint.y)
        }
        switch self {
        case .squat:
            return frame.hips.map { -Double($0.y) }
        case .deadlift:
            return frame.shoulders.map { -Double($0.y) }
        case .bench:
            guard let shoulders = frame.shoulders, let wrists = frame.wrists else { return nil }
            return Double(shoulders.y - wrists.y)
        }
    }

    /// The lift an exercise most likely is, from its name (English or Ukrainian).
    /// Variations (front, goblet, Romanian, incline...) count as their parent lift.
    static func guess(exerciseName name: String) -> LiftKind? {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let words = Set(folded.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty })
        if folded.contains("deadlift") || words.contains("rdl") || folded.contains("станова") || folded.contains("мертва тяга") {
            return .deadlift
        }
        // Split squats are single-leg: hip height and depth don't read like a squat's.
        if (folded.contains("squat") || folded.contains("присід")) && !folded.contains("split") && !folded.contains("болгар") { return .squat }
        if folded.contains("bench press") || (words.contains("bench") && words.contains("press")) || folded.contains("жим лежачи") {
            return .bench
        }
        return nil
    }

    /// Lower for the standard barbell version of a lift, higher for machines and
    /// variations, so Form check can open on the classic lift ("Barbell Squat",
    /// not "Hack Squat") when nothing was picked yet.
    static func variationScore(exerciseName name: String) -> Int {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        if ["barbell", "back squat", "штанг"].contains(where: folded.contains) { return 0 }
        let variations = ["hack", "smith", "machine", "goblet", "dumbbell", "kettlebell", "incline", "decline", "front", "romanian", "rdl", "sumo", "trap", "hex", "pause", "box", "close", "stiff", "гантел", "гир", "сміт", "тренажер", "похил", "румун", "сумо"]
        return 1 + variations.filter(folded.contains).count
    }
}

// MARK: - Keypoints

enum PoseJoint: String, CaseIterable, Sendable {
    case nose, neck, root
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
    case leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle

    /// The same joint on the other side of the body.
    var mirrored: PoseJoint {
        switch self {
        case .leftShoulder: .rightShoulder
        case .rightShoulder: .leftShoulder
        case .leftElbow: .rightElbow
        case .rightElbow: .leftElbow
        case .leftWrist: .rightWrist
        case .rightWrist: .leftWrist
        case .leftHip: .rightHip
        case .rightHip: .leftHip
        case .leftKnee: .rightKnee
        case .rightKnee: .leftKnee
        case .leftAnkle: .rightAnkle
        case .rightAnkle: .leftAnkle
        default: self
        }
    }

    /// Skeleton lines drawn over the camera.
    static let bones: [(PoseJoint, PoseJoint)] = [
        (.leftShoulder, .rightShoulder), (.leftHip, .rightHip),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
        (.neck, .nose),
    ]
}

enum BodySide: Sendable {
    case left, right

    var title: String {
        self == .left ? AppLanguage.text("left") : AppLanguage.text("right")
    }
}

/// One video frame's detected body.
struct PoseFrame: Sendable, Equatable {
    struct Movement: Sendable, Equatable {
        let lift: LiftKind
        let imagePoint: CGPoint
    }

    var time: TimeInterval
    /// Width ÷ height of the upright image.
    var aspect: Double
    /// Normalized to the upright image, origin top left. Low-confidence joints are left out.
    var joints: [PoseJoint: CGPoint]
    /// A tracked plate or grip used for timing when joints can't be measured.
    var movement: Movement? = nil

    /// The joint in height units (x scaled by the aspect), so angles are true.
    func point(_ joint: PoseJoint) -> CGPoint? {
        joints[joint].map { CGPoint(x: $0.x * aspect, y: $0.y) }
    }

    /// The midpoint of a left/right pair, or whichever one was seen.
    func middle(_ a: PoseJoint, _ b: PoseJoint) -> CGPoint? {
        switch (point(a), point(b)) {
        case let (first?, second?): CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2)
        case let (first?, nil): first
        case let (nil, second?): second
        default: nil
        }
    }

    func angle(_ a: PoseJoint, _ vertex: PoseJoint, _ c: PoseJoint) -> Double? {
        guard let a = point(a), let b = point(vertex), let c = point(c) else { return nil }
        return PoseMath.angle(a, vertex: b, c)
    }

    func distance(_ a: PoseJoint, _ b: PoseJoint) -> Double? {
        guard let a = point(a), let b = point(b) else { return nil }
        return PoseMath.distance(a, b)
    }

    var shoulders: CGPoint? { middle(.leftShoulder, .rightShoulder) }
    var hips: CGPoint? { middle(.leftHip, .rightHip) }
    var knees: CGPoint? { middle(.leftKnee, .rightKnee) }
    var ankles: CGPoint? { middle(.leftAnkle, .rightAnkle) }
    var wrists: CGPoint? { middle(.leftWrist, .rightWrist) }

    var kneeAngle: Double? {
        PoseMath.mean(angle(.leftHip, .leftKnee, .leftAnkle), angle(.rightHip, .rightKnee, .rightAnkle))
    }

    var hipAngle: Double? {
        PoseMath.mean(angle(.leftShoulder, .leftHip, .leftKnee), angle(.rightShoulder, .rightHip, .rightKnee))
    }

    var leftElbowAngle: Double? { angle(.leftShoulder, .leftElbow, .leftWrist) }
    var rightElbowAngle: Double? { angle(.rightShoulder, .rightElbow, .rightWrist) }
    var elbowAngle: Double? { PoseMath.mean(leftElbowAngle, rightElbowAngle) }

    var torsoLength: Double? {
        guard let shoulders, let hips else { return nil }
        let length = PoseMath.distance(shoulders, hips)
        return length > 0.01 ? length : nil
    }

    var thighLength: Double? { PoseMath.mean(distance(.leftHip, .leftKnee), distance(.rightHip, .rightKnee)) }
    var shinLength: Double? { PoseMath.mean(distance(.leftKnee, .leftAnkle), distance(.rightKnee, .rightAnkle)) }
    var armLength: Double? {
        PoseMath.mean(
            PoseMath.sum(distance(.leftShoulder, .leftElbow), distance(.leftElbow, .leftWrist)),
            PoseMath.sum(distance(.rightShoulder, .rightElbow), distance(.rightElbow, .rightWrist))
        )
    }

    /// Torso angle from vertical, 0° upright and 90° horizontal, ignoring direction.
    var torsoLean: Double? {
        guard let shoulders, let hips else { return nil }
        return PoseMath.lean(from: hips, to: shoulders, facing: 1).map(abs)
    }

    /// Torso angle from vertical, positive leaning toward `facing` (+1 right, −1 left in the image).
    func forwardLean(facing: Double) -> Double? {
        guard let shoulders, let hips else { return nil }
        return PoseMath.lean(from: hips, to: shoulders, facing: facing)
    }

    /// Shoulder width over torso length: about 0.8 facing the camera, near 0 side on.
    var shoulderSpread: Double? {
        guard let width = distance(.leftShoulder, .rightShoulder), let torso = torsoLength else { return nil }
        return width / torso
    }

    /// Averages each joint over frames (smooths detection jitter around one moment).
    static func averaged<C: Collection>(_ frames: C) -> PoseFrame? where C.Element == PoseFrame {
        guard let first = frames.first else { return nil }
        var sums: [PoseJoint: (x: Double, y: Double, count: Double)] = [:]
        for frame in frames {
            for (joint, point) in frame.joints {
                let sum = sums[joint] ?? (0, 0, 0)
                sums[joint] = (sum.x + point.x, sum.y + point.y, sum.count + 1)
            }
        }
        var joints: [PoseJoint: CGPoint] = [:]
        for (joint, sum) in sums { joints[joint] = CGPoint(x: sum.x / sum.count, y: sum.y / sum.count) }
        let times = frames.map(\.time)
        return PoseFrame(time: times.reduce(0, +) / Double(times.count), aspect: first.aspect, joints: joints)
    }
}

enum PoseMath {
    /// The angle at `vertex` between the two limbs, 0–180°.
    static func angle(_ a: CGPoint, vertex b: CGPoint, _ c: CGPoint) -> Double? {
        let v1 = (x: Double(a.x - b.x), y: Double(a.y - b.y))
        let v2 = (x: Double(c.x - b.x), y: Double(c.y - b.y))
        let m1 = (v1.x * v1.x + v1.y * v1.y).squareRoot()
        let m2 = (v2.x * v2.x + v2.y * v2.y).squareRoot()
        guard m1 > 1e-6, m2 > 1e-6 else { return nil }
        let cosine = max(-1, min(1, (v1.x * v2.x + v1.y * v2.y) / (m1 * m2)))
        return acos(cosine) * 180 / .pi
    }

    /// Angle of the line lower→upper from straight up, in degrees. Positive tips toward `facing`.
    static func lean(from lower: CGPoint, to upper: CGPoint, facing: Double) -> Double? {
        let dx = Double(upper.x - lower.x) * (facing < 0 ? -1 : 1)
        let up = Double(lower.y - upper.y)
        guard abs(dx) > 1e-9 || abs(up) > 1e-9 else { return nil }
        return atan2(dx, up) * 180 / .pi
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        Double(hypot(a.x - b.x, a.y - b.y))
    }

    static func mean(_ values: Double?...) -> Double? {
        let present = values.compactMap { $0 }
        return present.isEmpty ? nil : present.reduce(0, +) / Double(present.count)
    }

    static func sum(_ a: Double?, _ b: Double?) -> Double? {
        guard let a, let b else { return nil }
        return a + b
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

/// Where the camera stood relative to the lifter, judged from how wide the shoulders look.
enum CameraView: Sendable, Equatable {
    case side, front, angled, unknown

    var title: String {
        switch self {
        case .side: AppLanguage.text("Side view")
        case .front: AppLanguage.text("Front view")
        case .angled: AppLanguage.text("Angled view")
        case .unknown: AppLanguage.text("View unclear")
        }
    }

    var showsSideChecks: Bool { self == .side || self == .angled }
    var showsFrontChecks: Bool { self == .front || self == .angled }

    static func classify<C: Collection>(_ frames: C) -> CameraView where C.Element == PoseFrame {
        guard let spread = PoseMath.median(frames.compactMap(\.shoulderSpread)),
              frames.lazy.compactMap(\.shoulderSpread).count >= 3 else { return .unknown }
        if spread < 0.35 { return .side }
        if spread > 0.6 { return .front }
        return .angled
    }
}

// MARK: - Rep counting

/// Counts reps from a height that rises and falls with the bar. The height is
/// rescaled to the range seen so far, so it works at any camera distance: a rep
/// needs to go below halfway of the deepest rep and come back above 80%.
struct RepCounter {
    struct Rep: Equatable, Sendable {
        /// Last sample at the top before the descent; nil when the set started at the bottom (deadlifts).
        let start: Int?
        let bottom: Int
        /// First sample back above the top threshold.
        let top: Int
    }

    var bottomFraction = 0.5
    var topFraction = 0.8
    /// Movement smaller than this (in the height's units) isn't a rep yet.
    var minimumRange: Double
    var requiresDescent = false

    private enum State: Equatable {
        case unknown
        case top(lastTop: Int)
        case bottom(descentStart: Int?)
    }

    private(set) var samples: [(index: Int, value: Double)] = []
    private var low = Double.infinity
    private var high = -Double.infinity
    private var state = State.unknown
    private(set) var count = 0

    init(minimumRange: Double = 0) {
        self.minimumRange = minimumRange
    }

    /// The latest height within the range seen so far, 0 at the deepest point and 1 at the top.
    var position: Double? {
        guard let last = samples.last, high - low > max(minimumRange, 1e-9) else { return nil }
        return (last.value - low) / (high - low)
    }

    var isAtBottom: Bool {
        if case .bottom = state { return true }
        return false
    }

    mutating func add(_ value: Double, at index: Int) -> Rep? {
        guard value.isFinite else { return nil }
        samples.append((index, value))
        low = min(low, value)
        high = max(high, value)
        let range = high - low
        guard range > max(minimumRange, 1e-9) else { return nil }
        let position = (value - low) / range

        if state == .unknown {
            // Decide where the set began now that there is enough movement to tell.
            let lastHigh = samples.last { ($0.value - low) / range >= topFraction }?.index ?? samples[0].index
            if requiresDescent {
                // The rack can sit below the first lockout. Use the observed
                // high before the first descent, not the height at video start.
                state = lastHigh < index ? .top(lastTop: lastHigh) : .bottom(descentStart: nil)
            } else {
                let opening = samples.prefix(5).map(\.value)
                let start = (opening.reduce(0, +) / Double(opening.count) - low) / range
                state = start < bottomFraction ? .bottom(descentStart: nil) : .top(lastTop: lastHigh)
            }
        }

        switch state {
        case .unknown:
            return nil
        case .top(let lastTop):
            if position >= topFraction {
                state = .top(lastTop: index)
            } else if position <= bottomFraction {
                state = .bottom(descentStart: lastTop)
            }
            return nil
        case .bottom(let descentStart):
            guard position >= topFraction else { return nil }
            state = .top(lastTop: index)
            if requiresDescent, descentStart == nil { return nil }
            let from = descentStart ?? samples[0].index
            let deepest = samples.lazy.filter { $0.index >= from && $0.index <= index }.min { $0.value < $1.value }
            count += 1
            return Rep(start: descentStart, bottom: deepest?.index ?? index, top: index)
        }
    }

    mutating func resetMovement() {
        state = .unknown
        low = .infinity
        high = -.infinity
        samples.removeAll(keepingCapacity: true)
    }
}

// MARK: - Feedback

/// One form check on one rep. Thresholds are rough rules of thumb on 2D
/// keypoints, so the wording says "looks like" rather than measuring exactly.
struct FormFeedback: Sendable, Equatable {
    enum Check: String, Sendable, CaseIterable {
        case depth, kneesIn, torsoLean, hipsRiseFirst, lockout, leanBack, barDrift
        case unevenLockout, unevenPress, range, slowdown, filmFromSide, filmFromFront
    }

    enum Level: Int, Sendable, Comparable {
        case good, info, caution

        static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let check: Check
    let level: Level
    /// The measurement behind the message (degrees, ratios, seconds), when there is one.
    var value: Double?
    /// The lagging side for uneven bench checks.
    var side: BodySide?
}

/// One counted rep and how it looked.
struct LiftRep: Sendable, Equatable {
    let number: Int
    let startTime: TimeInterval?
    let bottomTime: TimeInterval
    let lockoutTime: TimeInterval
    /// Knee, elbow or hip angle at the bottom, by lift.
    let bottomAngle: Double?
    /// Squats: hip height below the knee at the bottom, in thigh lengths (≥ 0 is below parallel).
    let depth: Double?
    let feedback: [FormFeedback]
    var midPressPause: TimeInterval? = nil

    var descentSeconds: Double? { startTime.map { max(0, bottomTime - $0) } }
    var ascentSeconds: Double { max(0, lockoutTime - bottomTime) }
    var worstLevel: FormFeedback.Level? { feedback.map(\.level).max() }
}

/// The checks for one rep, from the frames between its descent and lockout.
enum LiftFormEvaluator {
    // Thresholds, in one place so they are easy to review.
    static let parallelTolerance = 0.15
    static let kneesInDrop = 0.88
    static let squatLeanCaution = 55.0
    static let squatHipsRiseFirst = 15.0
    static let deadliftHipsRiseFirst = 12.0
    static let deadliftHipLockout = 165.0
    static let deadliftKneeLockout = 160.0
    static let leanBackCaution = -12.0
    static let barDriftCaution = 0.5
    static let unevenLockoutCaution = 0.12
    static let unevenPressCaution = 0.2
    static let benchLockout = 155.0
    static let benchFullRange = 95.0
    static let benchShortRange = 115.0

    struct Window {
        let frames: [PoseFrame]
        let heights: [Double?]
        let start: Int?
        let bottom: Int
        let lockout: Int
        /// Last frame scored with this rep (the pause at the top, up to the lockout window).
        let end: Int

        func averaged(at index: Int, radius: Int = 2) -> PoseFrame? {
            let lower = max(0, index - radius), upper = min(frames.count - 1, index + radius)
            guard lower <= upper else { return nil }
            return PoseFrame.averaged(frames[lower...upper])
        }

        /// The top of the rep: from lockout through the pause, smoothed.
        var topFrames: [PoseFrame] {
            (lockout...max(lockout, end)).compactMap { averaged(at: $0, radius: 1) }
        }

        /// From the bottom to where the bar is halfway back up: where hips shoot up and knees cave.
        var firstHalfOfAscent: ClosedRange<Int> {
            guard bottom < lockout, let low = heights[bottom], let high = heights[lockout], high > low else {
                return bottom...max(bottom, lockout)
            }
            let halfway = low + (high - low) / 2
            let end = (bottom...lockout).first { (heights[$0] ?? low) >= halfway } ?? lockout
            return bottom...max(bottom, end)
        }

        /// +1 when the lifter faces right in the image, −1 when left; knees sit in front of the hips at the bottom.
        var facing: Double {
            if let frame = averaged(at: bottom), let knees = frame.knees, let hips = frame.hips, abs(knees.x - hips.x) > 0.01 {
                return knees.x > hips.x ? 1 : -1
            }
            if let frame = averaged(at: bottom), let nose = frame.point(.nose), let neck = frame.point(.neck), abs(nose.x - neck.x) > 0.005 {
                return nose.x > neck.x ? 1 : -1
            }
            return 1
        }
    }

    static func evaluate(_ lift: LiftKind, window: Window, view: CameraView, number: Int) -> LiftRep {
        let bottomFrame = window.averaged(at: window.bottom)
        var feedback: [FormFeedback] = []
        var depth: Double?
        switch lift {
        case .squat:
            if view.showsSideChecks, let bottomFrame {
                if let hips = bottomFrame.hips, let knees = bottomFrame.knees, let thigh = bottomFrame.thighLength, thigh > 0 {
                    let value = Double(hips.y - knees.y) / thigh
                    depth = value
                    let level: FormFeedback.Level = value >= 0 ? .good : (value >= -parallelTolerance ? .info : .caution)
                    feedback.append(FormFeedback(check: .depth, level: level, value: value))
                }
                if let lean = bottomFrame.torsoLean {
                    feedback.append(FormFeedback(check: .torsoLean, level: lean > squatLeanCaution ? .caution : .good, value: lean))
                }
                if let rise = hipsRiseFirst(window) {
                    feedback.append(FormFeedback(check: .hipsRiseFirst, level: rise > squatHipsRiseFirst ? .caution : .good, value: rise))
                }
            }
            if view.showsFrontChecks, let drop = kneeWidthDrop(window) {
                feedback.append(FormFeedback(check: .kneesIn, level: drop < kneesInDrop ? .caution : .good, value: drop))
            }
        case .deadlift:
            guard view.showsSideChecks else { break }
            if let rise = hipsRiseFirst(window) {
                feedback.append(FormFeedback(check: .hipsRiseFirst, level: rise > deadliftHipsRiseFirst ? .caution : .good, value: rise))
            }
            // Judge the whole top position: the most backward lean and the straightest hips and knees.
            let top = window.topFrames
            let facing = window.facing
            if let lean = top.compactMap({ $0.forwardLean(facing: facing) }).min(), lean < leanBackCaution {
                feedback.append(FormFeedback(check: .leanBack, level: .caution, value: lean))
            } else if let hip = top.compactMap(\.hipAngle).max() {
                let locked = hip >= deadliftHipLockout && (top.compactMap(\.kneeAngle).max() ?? 180) >= deadliftKneeLockout
                feedback.append(FormFeedback(check: .lockout, level: locked ? .good : .caution, value: hip))
            }
            if let drift = barDrift(window) {
                feedback.append(FormFeedback(check: .barDrift, level: drift > barDriftCaution ? .caution : .good, value: drift))
            }
        case .bench:
            if view.showsFrontChecks, let top = window.averaged(at: window.lockout) {
                if let lockoutDifference = wristDifference(top) {
                    if abs(lockoutDifference) > unevenLockoutCaution {
                        feedback.append(FormFeedback(check: .unevenLockout, level: .caution, value: abs(lockoutDifference), side: lockoutDifference > 0 ? .left : .right))
                    } else if let press = worstPressDifference(window), abs(press) > unevenPressCaution {
                        feedback.append(FormFeedback(check: .unevenPress, level: .caution, value: abs(press), side: press > 0 ? .left : .right))
                    } else {
                        feedback.append(FormFeedback(check: .unevenLockout, level: .good, value: abs(lockoutDifference)))
                    }
                }
            }
            if view.showsSideChecks, let bottom = bottomFrame?.elbowAngle {
                let level: FormFeedback.Level = bottom <= benchFullRange ? .good : (bottom <= benchShortRange ? .info : .caution)
                feedback.append(FormFeedback(check: .range, level: level, value: bottom))
            }
            if view != .unknown, let elbow = window.topFrames.compactMap(\.elbowAngle).max() {
                feedback.append(FormFeedback(check: .lockout, level: elbow >= benchLockout ? .good : .info, value: elbow))
            }
        }
        let start = window.start.map { window.frames[$0].time }
        return LiftRep(
            number: number,
            startTime: start,
            bottomTime: window.frames[window.bottom].time,
            lockoutTime: window.frames[window.lockout].time,
            bottomAngle: bottomFrame.flatMap { lift.mainAngle(in: $0) },
            depth: depth,
            feedback: feedback
        )
    }

    /// How many degrees the torso tipped forward from the bottom during the first half of the
    /// ascent. Big numbers mean the hips rose while the chest stayed down.
    static func hipsRiseFirst(_ window: Window) -> Double? {
        let facing = window.facing
        guard let start = window.averaged(at: window.bottom)?.forwardLean(facing: facing) else { return nil }
        let leans = window.firstHalfOfAscent.compactMap { window.averaged(at: $0, radius: 1)?.forwardLean(facing: facing) }
        guard let most = leans.max() else { return nil }
        return max(0, most - start)
    }

    /// Narrowest knee width relative to ankle width while coming out of the hole, compared with
    /// standing. 1 means unchanged; below ~0.9 the knees moved in.
    static func kneeWidthDrop(_ window: Window) -> Double? {
        func ratio(_ frame: PoseFrame?) -> Double? {
            guard let frame, let lk = frame.point(.leftKnee), let rk = frame.point(.rightKnee),
                  let la = frame.point(.leftAnkle), let ra = frame.point(.rightAnkle) else { return nil }
            let ankles = abs(Double(la.x - ra.x))
            guard ankles > 0.02 else { return nil }
            return abs(Double(lk.x - rk.x)) / ankles
        }
        guard let standing = ratio(window.averaged(at: window.start ?? window.lockout)), standing > 0 else { return nil }
        let narrowest = window.firstHalfOfAscent.compactMap { ratio(window.averaged(at: $0, radius: 1)) }.min()
        guard let narrowest else { return nil }
        // Knees still wider than the feet are fine however the ratio changed.
        if narrowest >= 1 { return max(1, narrowest / standing) }
        return narrowest / standing
    }

    /// Furthest the hands got in front of the ankles on the way up, in shin lengths.
    static func barDrift(_ window: Window) -> Double? {
        let facing = window.facing
        var furthest: Double?
        for index in window.bottom...window.lockout {
            guard let frame = window.averaged(at: index, radius: 1), let wrists = frame.wrists, let ankles = frame.ankles,
                  let shin = frame.shinLength, shin > 0 else { continue }
            let ahead = Double(wrists.x - ankles.x) * facing / shin
            furthest = max(furthest ?? ahead, ahead)
        }
        return furthest
    }

    /// Left wrist minus right wrist height in arm lengths; positive when the left hand is lower.
    static func wristDifference(_ frame: PoseFrame) -> Double? {
        guard let left = frame.point(.leftWrist), let right = frame.point(.rightWrist), let arm = frame.armLength, arm > 0 else { return nil }
        return Double(left.y - right.y) / arm
    }

    /// The biggest left/right hand difference on the way up (same units and sign as `wristDifference`).
    static func worstPressDifference(_ window: Window) -> Double? {
        (window.bottom...max(window.bottom, window.lockout))
            .compactMap { window.averaged(at: $0, radius: 1).flatMap(wristDifference) }
            .max { abs($0) < abs($1) }
    }
}

// MARK: - Analyzer

/// Feeds frames in time order, counts reps and scores each one shortly after lockout.
final class LiftFormAnalyzer {
    let lift: LiftKind
    private(set) var frames: [PoseFrame] = []
    /// Smoothed bar height per frame (nil when the needed joints weren't seen).
    private(set) var heights: [Double?] = []
    private(set) var reps: [LiftRep] = []
    private var counter = RepCounter(minimumRange: .infinity)
    private var pending: RepCounter.Rep?
    private var smoothed: Double?
    private var torsoTotal = 0.0
    private var torsoCount = 0

    /// How long after crossing the top a rep waits for its lockout before it's scored.
    static let lockoutWindow: TimeInterval = 0.5
    /// Reps need the bar to travel at least this many torso lengths.
    static let minimumTravel = 0.25

    init(lift: LiftKind) {
        self.lift = lift
        counter.requiresDescent = lift == .bench
    }

    /// Counted reps, including one waiting for its lockout.
    var repCount: Int { lift == .deadlift ? reps.count : counter.count }
    var isAtBottom: Bool { counter.isAtBottom }
    var position: Double? { counter.position }

    /// Average torso length so far, the yardstick for movement.
    var bodyScale: Double? {
        torsoCount >= 3 ? torsoTotal / Double(torsoCount) : nil
    }

    var view: CameraView {
        CameraView.classify(frames.suffix(300))
    }

    /// Adds the next frame and returns a rep when one has just been scored.
    @discardableResult
    func add(_ frame: PoseFrame) -> LiftRep? {
        let index = frames.count
        var scored: LiftRep?
        if let previous = frames.last, frame.time - previous.time > 0.45,
           lift == .bench || lift == .deadlift || frame.movement != nil {
            if let pending { scored = finalize(pending, through: index - 1) }
            counter.resetMovement()
            smoothed = nil
        }
        frames.append(frame)
        if let torso = frame.torsoLength {
            torsoTotal += torso
            torsoCount += 1
        }
        var height: Double?
        if let raw = lift.barHeight(in: frame) {
            let value = smoothed.map { $0 * 0.4 + raw * 0.6 } ?? raw
            smoothed = value
            height = value
        }
        heights.append(height)

        if let waiting = pending, frame.time - frames[waiting.top].time >= Self.lockoutWindow {
            scored = finalize(waiting, through: index)
        }
        if let height {
            if let movement = frame.movement, movement.lift == lift {
                counter.minimumRange = 0.065
                counter.requiresDescent = true
                // An assisted press can finish at the rack below the peak of
                // the unassisted presses. Still require a full down/up cycle.
                counter.topFraction = lift == .bench ? 0.72 : 0.8
            } else {
                counter.minimumRange = bodyScale.map { $0 * Self.minimumTravel } ?? .infinity
            }
            if let rep = counter.add(height, at: index) {
                if let waiting = pending { scored = finalize(waiting, through: index - 1) }
                pending = rep
            }
        }
        return scored
    }

    /// The first frame at (almost) the rep's highest point, so a pause at the top doesn't count as lifting time.
    static func lockout(_ heights: [Double?], bottom: Int, top: Int, last: Int) -> Int {
        let range = top...max(top, last)
        guard let highest = range.compactMap({ heights[$0] }).max() else { return top }
        let low = heights[bottom] ?? highest
        let nearTop = highest - 0.03 * max(0, highest - low)
        return range.first { (heights[$0] ?? -.infinity) >= nearTop } ?? top
    }

    /// Walks back from the last frame above the top threshold to where the bar actually started down.
    static func descentStart(_ heights: [Double?], lastTop: Int) -> Int {
        var index = lastTop
        while index > 0, let previous = heights[index - 1], let current = heights[index], previous > current {
            index -= 1
        }
        return index
    }

    /// Scores a rep still waiting for its lockout and returns the whole set.
    func finish() -> LiftFormSummary {
        if let waiting = pending { finalize(waiting, through: frames.count - 1) }
        return LiftFormSummary(lift: lift, view: view, reps: reps,
                               usesTrackedMovement: frames.first?.movement?.lift == lift)
    }

    @discardableResult
    private func finalize(_ rep: RepCounter.Rep, through end: Int) -> LiftRep? {
        pending = nil
        let last = max(rep.top, min(end, frames.count - 1))
        let lockout = Self.lockout(heights, bottom: rep.bottom, top: rep.top, last: last)
        var start = rep.start.map { Self.descentStart(heights, lastTop: $0) }
        var bottom = rep.bottom
        if lift == .deadlift {
            guard deadliftStaysOnBarLine(at: lockout) else { return nil }
            let pullStart = deadliftPullStart(from: bottom, to: lockout)
            // Correct a separate setup bend. For a continuous pull, keep
            // the original bottom so early hip movement remains measurable.
            if frames[pullStart].time - frames[bottom].time > 1 { bottom = pullStart }
            if let setDown = start, frames[bottom].time - frames[setDown].time > LiftSetTrim.longestPause / 2 {
                start = nil
            }
        }
        let window = LiftFormEvaluator.Window(frames: frames, heights: heights, start: start, bottom: bottom, lockout: lockout, end: last)
        var scored = LiftFormEvaluator.evaluate(lift, window: window, view: view, number: reps.count + 1)
        if lift == .bench, frames[rep.bottom].movement?.lift == .bench {
            scored.midPressPause = midPressPause(bottom: rep.bottom, lockout: lockout)
        }
        reps.append(scored)
        return scored
    }

    /// Once a set has a bar line, a person standing up and stepping away
    /// shouldn't count as another pull just because their shoulders rose.
    private func deadliftStaysOnBarLine(at lockout: Int) -> Bool {
        let frame = frames[lockout]
        guard let wrist = midpointOfBothWrists(near: lockout), let torso = frame.torsoLength else { return true }
        let recent = reps.suffix(3).compactMap { rep -> Double? in
            guard frame.time - rep.lockoutTime <= LiftSetTrim.longestPause,
                  let index = PoseFrame.nearestIndex(frames, to: rep.lockoutTime) else { return nil }
            return midpointOfBothWrists(near: index)
        }
        guard recent.count >= 2, let line = PoseMath.median(recent) else { return true }
        return abs(wrist - line) <= torso * 0.24
    }

    private func midpointOfBothWrists(near index: Int) -> Double? {
        let candidates = frames[max(0, index - 2)...min(index + 2, frames.count - 1)]
        return PoseMath.median(candidates.compactMap { pose -> Double? in
            guard let left = pose.point(.leftWrist), let right = pose.point(.rightWrist) else { return nil }
            return (left.x + right.x) / 2
        })
    }

    /// Use the last low hand position before the pull. The shoulders can
    /// reach their lowest point seconds earlier while the lifter sets up.
    private func deadliftPullStart(from bottom: Int, to lockout: Int) -> Int {
        guard bottom < lockout, let top = frames[lockout].wrists?.y else { return bottom }
        let handHeights = frames[bottom...lockout].compactMap { $0.wrists?.y }.sorted()
        guard handHeights.count >= 5 else { return bottom }
        let floor = handHeights[handHeights.count * 4 / 5]
        guard floor - top > 0.06 else { return bottom }
        let threshold = top + (floor - top) * 0.90
        return (bottom..<lockout).last { (frames[$0].wrists?.y ?? -.infinity) >= threshold } ?? bottom
    }

    private func deadliftSetDown(after rep: LiftRep) -> TimeInterval? {
        guard let bottom = PoseFrame.nearestIndex(frames, to: rep.bottomTime),
              let top = PoseFrame.nearestIndex(frames, to: rep.lockoutTime),
              let floor = frames[bottom].wrists?.y, let highest = frames[top].wrists?.y,
              floor - highest > 0.06 else { return nil }
        let threshold = highest + (floor - highest) * 0.92
        return frames[(top + 1)...].prefix { $0.time - rep.lockoutTime <= 4 }
            .first { ($0.wrists?.y ?? -.infinity) >= threshold }
            .map { max(rep.lockoutTime + LiftSetTrim.padding, $0.time + 0.35) }
    }

    private func midPressPause(bottom: Int, lockout: Int) -> TimeInterval? {
        guard let low = heights[bottom], let high = heights[lockout], high > low else { return nil }
        let travel = high - low
        let middle = (low + travel * 0.18)...(high - travel * 0.16)
        var longest = 0.0
        for start in bottom..<lockout where frames[lockout].time - frames[start].time >= 1.5 {
            guard let height = heights[start], middle.contains(height) else { continue }
            var minHeight = height, maxHeight = height
            for index in (start + 1)...lockout {
                guard let next = heights[index], middle.contains(next) else { break }
                minHeight = min(minHeight, next)
                maxHeight = max(maxHeight, next)
                guard maxHeight - minHeight <= travel * 0.21 else { break }
                longest = max(longest, frames[index].time - frames[start].time)
            }
        }
        return longest >= 1.5 ? longest : nil
    }
}

// MARK: - Trimming to the set

/// Finds the part of a recording that holds the set, so the walk-up, setup,
/// re-rack and walk-away are cut. A clip usually has one set; movement long
/// before or after it (picking up chalk, bending to load plates) can look like
/// a lone rep, so only the biggest run of reps without a long pause counts.
enum LiftSetTrim {
    /// Kept before the first rep starts down and after the last lockout.
    static let padding: TimeInterval = 1.0
    /// A pause between reps longer than this (or 3× the median rep) splits them into separate runs.
    static let longestPause: TimeInterval = 6
    /// Cuts shorter than this at either end aren't worth making.
    static let smallestCut: TimeInterval = 0.75
    /// Sparse detections can connect unrelated poses across a long occlusion.
    static let minimumPoseRate = 5.0

    /// When a rep began moving: its descent, or its bottom when it started there (deadlifts).
    static func startTime(_ rep: LiftRep) -> TimeInterval {
        rep.startTime ?? rep.bottomTime
    }

    /// The reps of the biggest run; the earliest one wins a tie.
    static func mainSet(_ reps: [LiftRep]) -> ArraySlice<LiftRep> {
        guard reps.count > 1 else { return reps[...] }
        let durations = reps.map { $0.lockoutTime - startTime($0) }.sorted()
        let splitAfter = max(longestPause, 3 * durations[durations.count / 2])
        var best = 0..<1
        var runStart = 0
        for index in 1...reps.count {
            let ends = index == reps.count || startTime(reps[index]) - reps[index - 1].lockoutTime > splitAfter
            guard ends else { continue }
            if index - runStart > best.count { best = runStart..<index }
            runStart = index
        }
        return reps[best]
    }

    /// The times to keep, inside `recording`, or nil when no reps were found or
    /// there's nothing worth cutting.
    static func range(for reps: [LiftRep], recording: ClosedRange<TimeInterval>,
                      endTime: TimeInterval? = nil) -> ClosedRange<TimeInterval>? {
        let set = mainSet(reps)
        guard let first = set.first, let last = set.last else { return nil }
        let start = max(recording.lowerBound, startTime(first) - padding)
        let end = min(recording.upperBound, max(start, endTime ?? last.lockoutTime + padding))
        guard start - recording.lowerBound >= smallestCut || recording.upperBound - end >= smallestCut else { return nil }
        return start...end
    }
}

// MARK: - Detecting the lift

extension LiftKind {
    /// Torso this far from vertical (median) means lying down: bench. Deadlifts
    /// reach about 60–70° at the floor but spend most of the rep more upright.
    static let lyingLean = 72.0
    /// Hands this far above the shoulders, in torso lengths, means pressing up: bench filmed from the head or feet.
    static let handsUp = 0.3
    /// Hands this far below the shoulders, in torso lengths, means a bar held in the hands: deadlift.
    /// Squats hold the bar at the shoulders (back, front or goblet), about 0–0.3.
    static let handsHanging = 0.6

    /// The lift these frames look like from posture alone, or nil with too little to go on.
    static func posture<C: Collection>(of frames: C) -> LiftKind? where C.Element == PoseFrame {
        var leans: [Double] = []
        var handsBelow: [Double] = []
        var headOnPresses = 0
        for frame in frames {
            guard let torso = frame.torsoLength, let shoulders = frame.shoulders else { continue }
            if let lean = frame.torsoLean { leans.append(lean) }
            if let wrists = frame.wrists {
                let height = Double(wrists.y - shoulders.y) / torso
                handsBelow.append(height)
                if height < -handsUp, (frame.shoulderSpread ?? 0) >= 0.9 { headOnPresses += 1 }
            }
        }
        guard leans.count >= 10, let lean = PoseMath.median(leans) else { return nil }
        let hands = PoseMath.median(handsBelow)
        if lean > lyingLean || headOnPresses * 2 > leans.count { return .bench }
        guard let hands else { return nil }
        return hands > handsHanging ? .deadlift : .squat
    }

    /// The lift in a recording. Each lift's posture is checked over that lift's
    /// own reps (see `LiftSetTrim`), so walking up to the bar with hands hanging
    /// doesn't read as a deadlift; the match with the most reps wins. Without
    /// any reps, falls back to the posture over the whole recording.
    static func detect(in frames: [PoseFrame]) -> LiftKind? {
        if let trackedLift = frames.first?.movement?.lift { return trackedLift }
        var best: (lift: LiftKind, reps: Int)?
        for lift in allCases {
            let analyzer = LiftFormAnalyzer(lift: lift)
            frames.forEach { analyzer.add($0) }
            let set = analyzer.trimmedToSet()?.analyzer ?? analyzer
            let reps = set.finish().reps.count
            guard reps > 0, posture(of: set.frames) == lift, reps > (best?.reps ?? 0) else { continue }
            best = (lift, reps)
        }
        return best?.lift ?? posture(of: frames)
    }
}

extension LiftFormAnalyzer {
    /// Runs `frames` through a new analyzer for `lift`, trimmed to the set when there's anything to cut.
    static func analyze(_ frames: [PoseFrame], lift: LiftKind, recording: ClosedRange<TimeInterval>? = nil) -> (analyzer: LiftFormAnalyzer, setRange: ClosedRange<TimeInterval>?) {
        let full = LiftFormAnalyzer(lift: lift)
        frames.forEach { full.add($0) }
        guard let trimmed = full.trimmedToSet(recording: recording) else { return (full, nil) }
        return (trimmed.analyzer, trimmed.range)
    }

    /// The analysis redone on just the set (see `LiftSetTrim`), so movement
    /// before it can't skew rep detection, or nil when there's nothing to cut.
    /// Scores any rep still waiting for its lockout first.
    func trimmedToSet(recording: ClosedRange<TimeInterval>? = nil) -> (analyzer: LiftFormAnalyzer, range: ClosedRange<TimeInterval>)? {
        _ = finish()
        let endTime = lift == .deadlift ? LiftSetTrim.mainSet(reps).last.flatMap { deadliftSetDown(after: $0) } : nil
        guard let first = frames.first, let last = frames.last,
              let range = LiftSetTrim.range(for: reps, recording: recording ?? first.time...last.time, endTime: endTime) else { return nil }
        let kept = frames.filter { range.contains($0.time) }
        guard Double(kept.count) >= (range.upperBound - range.lowerBound) * LiftSetTrim.minimumPoseRate else { return nil }
        let trimmed = LiftFormAnalyzer(lift: lift)
        kept.forEach { trimmed.add($0) }
        _ = trimmed.finish()
        // Keep the full analysis if trimming somehow loses every rep.
        return trimmed.reps.isEmpty ? nil : (trimmed, range)
    }
}

// MARK: - Summary

/// A whole set: every rep plus the checks rolled up across reps.
struct LiftFormSummary: Sendable, Equatable {
    struct Finding: Sendable, Equatable {
        /// The worst result this check had in any rep.
        let feedback: FormFeedback
        /// The reps that had that result.
        let reps: [Int]
        /// Reps where this check could be measured.
        let measured: Int
    }

    let lift: LiftKind
    let view: CameraView
    let reps: [LiftRep]
    let findings: [Finding]
    let usesTrackedMovement: Bool
    /// Set-level notes: slowing down, and camera angles that would show more.
    let tips: [FormFeedback]

    init(lift: LiftKind, view: CameraView, reps: [LiftRep], usesTrackedMovement: Bool = false) {
        self.lift = lift
        self.view = view
        self.reps = reps
        self.usesTrackedMovement = usesTrackedMovement
        findings = Self.rollUp(reps)
        tips = usesTrackedMovement ? [] : Self.setTips(lift: lift, view: view, reps: reps)
    }

    var averageDescent: Double? {
        let values = reps.compactMap(\.descentSeconds)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    var averageAscent: Double? {
        reps.isEmpty ? nil : reps.map(\.ascentSeconds).reduce(0, +) / Double(reps.count)
    }

    static func rollUp(_ reps: [LiftRep]) -> [Finding] {
        var order: [FormFeedback.Check] = []
        var byCheck: [FormFeedback.Check: [(rep: Int, feedback: FormFeedback)]] = [:]
        for rep in reps {
            for item in rep.feedback {
                if byCheck[item.check] == nil { order.append(item.check) }
                byCheck[item.check, default: []].append((rep.number, item))
            }
        }
        let findings = order.compactMap { check -> Finding? in
            guard let items = byCheck[check], let worst = items.map(\.feedback.level).max() else { return nil }
            let matching = items.filter { $0.feedback.level == worst }
            // Show the most extreme measurement among the reps with the worst result.
            let representative = matching.max { abs($0.feedback.value ?? 0) < abs($1.feedback.value ?? 0) }?.feedback ?? matching[0].feedback
            return Finding(feedback: representative, reps: matching.map(\.rep), measured: items.count)
        }
        return findings.enumerated()
            .sorted { $0.element.feedback.level == $1.element.feedback.level ? $0.offset < $1.offset : $0.element.feedback.level > $1.element.feedback.level }
            .map(\.element)
    }

    static func setTips(lift: LiftKind, view: CameraView, reps: [LiftRep]) -> [FormFeedback] {
        var tips: [FormFeedback] = []
        if reps.count >= 3 {
            let fastest = reps.prefix(2).map(\.ascentSeconds).min() ?? 0
            let last = reps[reps.count - 1].ascentSeconds
            if fastest > 0, last >= fastest * 1.5, last - fastest >= 0.3 {
                tips.append(FormFeedback(check: .slowdown, level: .info, value: last / fastest))
            }
        }
        switch (lift, view) {
        case (.squat, .side): tips.append(FormFeedback(check: .filmFromFront, level: .info))
        case (.squat, .front), (.deadlift, .front), (.bench, .front): tips.append(FormFeedback(check: .filmFromSide, level: .info))
        case (.bench, .side): tips.append(FormFeedback(check: .filmFromFront, level: .info))
        case (_, .unknown) where !reps.isEmpty: tips.append(FormFeedback(check: lift.preferredView == .side ? .filmFromSide : .filmFromFront, level: .info))
        default: break
        }
        return tips
    }
}
