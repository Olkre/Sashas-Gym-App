import CoreGraphics
import Foundation

// Ideal form: a textbook rep for each lift, built as a 3D stick figure from
// keyframes, fitted to the lifter's own limb lengths and synced to how far
// through the rep they are. Form check draws it as a translucent "ghost" over
// the side-on video (its side projection) and as a rotatable 3D figure on the
// results screen. Plain math, no UIKit, so it can be unit tested.
//
// Body space: x points the way the lifter faces (for bench, from the shoulders
// toward the hips), y points up, z is sideways (left joints negative). The
// origin is the anchor joint: the ankles' midpoint for squats and deadlifts,
// the shoulders' midpoint for bench. Units are the same "image height" units
// as `PoseFrame.point`, so a fit ghost lands on the lifter.

// MARK: - Vectors

struct Vec3: Equatable, Sendable {
    var x: Double
    var y: Double
    var z: Double

    static let zero = Vec3(x: 0, y: 0, z: 0)

    static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    static func * (a: Vec3, k: Double) -> Vec3 { Vec3(x: a.x * k, y: a.y * k, z: a.z * k) }
    static prefix func - (a: Vec3) -> Vec3 { Vec3(x: -a.x, y: -a.y, z: -a.z) }

    func dot(_ other: Vec3) -> Double { x * other.x + y * other.y + z * other.z }
    var length: Double { dot(self).squareRoot() }
    var normalized: Vec3 { length > 1e-12 ? self * (1 / length) : .zero }

    /// The point in the side-on (sagittal) view, y up.
    var side: CGPoint { CGPoint(x: x, y: y) }
}

// MARK: - Body

/// The lifter's segment lengths, in image-height units. Measured from the video
/// where possible; anything not seen falls back to typical adult proportions
/// scaled to what was measured.
struct BodyProportions: Equatable, Sendable {
    var shin: Double
    var thigh: Double
    /// Shoulders' midpoint to hips' midpoint.
    var torso: Double
    var upperArm: Double
    var forearm: Double
    /// Between the shoulder joints and between the hip joints (side views can't
    /// measure these, so they usually come from `typical`).
    var shoulderWidth: Double
    var hipWidth: Double

    var arm: Double { upperArm + forearm }

    /// Typical adult segment lengths as fractions of standing height (Drillis & Contini style tables).
    static let typical = BodyProportions(shin: 0.246, thigh: 0.245, torso: 0.288, upperArm: 0.186, forearm: 0.146, shoulderWidth: 0.23, hipWidth: 0.12)

    func scaled(_ k: Double) -> BodyProportions {
        BodyProportions(shin: shin * k, thigh: thigh * k, torso: torso * k, upperArm: upperArm * k, forearm: forearm * k, shoulderWidth: shoulderWidth * k, hipWidth: hipWidth * k)
    }

    /// Measures each segment over many frames (75th percentile, since a limb
    /// turned toward the camera only ever looks shorter). Returns nil when no
    /// segment was seen often enough.
    static func measure<C: Collection>(_ frames: C) -> BodyProportions? where C.Element == PoseFrame {
        func length(_ pairs: [(PoseJoint, PoseJoint)]) -> Double? {
            let values = frames.compactMap { frame -> Double? in
                let seen = pairs.compactMap { frame.distance($0.0, $0.1) }
                return seen.isEmpty ? nil : seen.reduce(0, +) / Double(seen.count)
            }
            return values.count >= 3 ? percentile(values, 0.75) : nil
        }
        let torsos = frames.compactMap(\.torsoLength)
        var all: [WritableKeyPath<BodyProportions, Double>: Double] = [:]
        all[\.shin] = length([(.leftKnee, .leftAnkle), (.rightKnee, .rightAnkle)])
        all[\.thigh] = length([(.leftHip, .leftKnee), (.rightHip, .rightKnee)])
        all[\.torso] = torsos.count >= 3 ? percentile(torsos, 0.75) : nil
        all[\.upperArm] = length([(.leftShoulder, .leftElbow), (.rightShoulder, .rightElbow)])
        all[\.forearm] = length([(.leftElbow, .leftWrist), (.rightElbow, .rightWrist)])
        // Widths only show when the lifter faces the camera.
        let facingCamera = frames.filter { ($0.shoulderSpread ?? 0) > 0.6 }
        if facingCamera.count >= 3 {
            all[\.shoulderWidth] = percentile(facingCamera.compactMap { $0.distance(.leftShoulder, .rightShoulder) }, 0.5)
            all[\.hipWidth] = percentile(facingCamera.compactMap { $0.distance(.leftHip, .rightHip) }, 0.5)
        }
        // Overall size from the ratios to typical; the torso counts most.
        var ratios: [Double] = []
        for (path, value) in all where value > 0 {
            ratios.append(value / typical[keyPath: path])
            if path == \.torso { ratios += [value / typical.torso, value / typical.torso] }
        }
        guard let scale = PoseMath.median(ratios), scale > 0 else { return nil }
        var body = typical.scaled(scale)
        for (path, value) in all where value > 0 {
            // Detection glitches can't make a limb wildly off from the others.
            let expected = body[keyPath: path]
            body[keyPath: path] = min(max(value, expected * 0.7), expected * 1.4)
        }
        return body
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let position = p * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down)), upper = Int(position.rounded(.up))
        let t = position - Double(lower)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * t
    }
}

// MARK: - Phase

/// Where the ghost is in its rep: `depth` 0 at the top (lockout) and 1 at the
/// bottom (squat hole, deadlift setup on the floor, bar on the chest), measured
/// the same way as the lifter's bar height so both reach the bottom together.
struct IdealPhase: Equatable, Sendable {
    var depth: Double
    var ascending: Bool

    static let top = IdealPhase(depth: 0, ascending: false)
}

/// Turns the live rep position (0 bottom … 1 top of the range seen so far) into
/// an `IdealPhase`, deciding direction with a little hysteresis so jitter at the
/// bottom doesn't flip it.
struct IdealPhaseTracker {
    static let hysteresis = 0.06
    private(set) var ascending = false
    private var extreme: Double?
    private var highest = -Double.infinity
    private var lowest = Double.infinity

    /// Use the fitted reference range while a set is still establishing its own.
    mutating func update(height: Double, reference: ClosedRange<Double>) -> IdealPhase {
        highest = max(highest, height)
        lowest = min(lowest, height)
        let top = max(highest, reference.upperBound)
        let bottom = min(lowest, reference.lowerBound)
        return update(position: (height - bottom) / max(top - bottom, 1e-9))
    }

    mutating func update(position: Double) -> IdealPhase {
        let position = min(max(position, 0), 1)
        let current = extreme ?? position
        if ascending {
            if position < current - Self.hysteresis {
                ascending = false
                extreme = position
            } else {
                extreme = max(current, position)
            }
        } else {
            if position > current + Self.hysteresis {
                ascending = true
                extreme = position
            } else {
                extreme = min(current, position)
            }
        }
        return IdealPhase(depth: 1 - position, ascending: ascending)
    }

    mutating func reset() {
        self = Self()
    }
}

extension PoseFrame {
    /// Binary search over frames sorted by time.
    static func nearestIndex(_ frames: [PoseFrame], to time: Double) -> Int? {
        guard !frames.isEmpty else { return nil }
        var low = 0, high = frames.count - 1
        while low < high {
            let middle = (low + high) / 2
            if frames[middle].time < time { low = middle + 1 } else { high = middle }
        }
        if low > 0, abs(frames[low - 1].time - time) < abs(frames[low].time - time) { return low - 1 }
        return low
    }
}

// MARK: - Ideal motion

/// The textbook rep for each lift, as keyframes over the rep from the top
/// (s = 0) to the bottom (s = 1). Each lift turns its keys into a full 3D pose
/// for a given body, solving for whatever keeps the lift balanced (torso lean
/// over midfoot, hip position for a vertical-arm deadlift, elbows by IK).
enum IdealMotion {
    struct Key: Equatable, Sendable {
        let s: Double
        let a: Double
        let b: Double
    }

    /// Squat: shin lean and thigh angle from vertical, in degrees.
    /// Top → descent → just below parallel (thigh 100°) with the knees over the toes.
    /// The torso angle is solved so the bar stays over midfoot.
    static let squatKeys = [Key(s: 0, a: 0, b: 0), Key(s: 0.5, a: 22, b: 55), Key(s: 1, a: 35, b: 100)]

    /// Deadlift: shin lean (degrees) and how far the shoulders sit in front of the
    /// bar (torso lengths), from lockout (s = 0) to the setup on the floor (s = 1).
    /// The bar rises straight over midfoot with vertical arms; the hips are solved.
    static let deadliftKeys = [Key(s: 0, a: 0, b: 0), Key(s: 0.55, a: 4, b: 0.03), Key(s: 1, a: 20, b: 0.07)]

    /// Bench: the bar's distance from the shoulders toward the hips (torso
    /// lengths), from lockout over the shoulders (s = 0) to the touch point on the
    /// lower chest (s = 1). Coming up the bar drifts back over the shoulders sooner (a J curve).
    static let benchDescentKeys = [Key(s: 0, a: 0, b: 0), Key(s: 0.5, a: 0.18, b: 0), Key(s: 1, a: 0.3, b: 0)]
    static let benchAscentKeys = [Key(s: 0, a: 0, b: 0), Key(s: 0.5, a: 0.1, b: 0), Key(s: 1, a: 0.3, b: 0)]

    // Fixed parts of the model.
    static let squatToeOut = 20.0
    static let squatMaxLean = 50.0
    static let deadliftToeOut = 10.0
    /// Midfoot sits this many shin lengths in front of the ankle joint.
    static let midfoot = 0.12
    /// At the deadlift setup the wrists sit this many shin lengths above the ankle
    /// joints: the bar at plate radius, plus the hand between the bar and the wrist.
    static let deadliftSetupWrist = 0.55
    /// Bench touch point height above the shoulder joints, in torso lengths.
    static let benchTouchHeight = 0.3
    static let benchGrip = 1.7

    static func interpolate(_ keys: [Key], at s: Double) -> (a: Double, b: Double) {
        let s = min(max(s, 0), 1)
        guard let next = keys.firstIndex(where: { $0.s >= s }) else { return (keys.last!.a, keys.last!.b) }
        guard next > 0 else { return (keys[0].a, keys[0].b) }
        let k0 = keys[next - 1], k1 = keys[next]
        let t = k1.s > k0.s ? (s - k0.s) / (k1.s - k0.s) : 1
        return (k0.a + (k1.a - k0.a) * t, k0.b + (k1.b - k0.b) * t)
    }

    /// The ideal pose `s` of the way from the top to the bottom.
    static func pose(_ lift: LiftKind, s: Double, ascending: Bool, body: BodyProportions) -> [PoseJoint: Vec3] {
        switch lift {
        case .squat: squat(s: s, body: body)
        case .deadlift: deadlift(s: s, body: body)
        case .bench: bench(s: s, ascending: ascending, body: body)
        }
    }

    /// The ideal pose whose bar height is `phase.depth` of the way from its top to its bottom.
    static func pose(_ lift: LiftKind, phase: IdealPhase, body: BodyProportions) -> [PoseJoint: Vec3] {
        pose(lift, s: progress(lift, depth: phase.depth, ascending: phase.ascending, body: body), ascending: phase.ascending, body: body)
    }

    /// The bar height Form check tracks for this lift, measured on the ghost's side view.
    static func barHeight(_ lift: LiftKind, _ joints: [PoseJoint: Vec3]) -> Double? {
        let frame = PoseFrame(time: 0, aspect: 1, joints: joints.mapValues { CGPoint(x: $0.x, y: -$0.y) })
        return lift.barHeight(in: frame)
    }

    /// How far down the ghost's bar is at `s`, 0 at the top and 1 at the bottom.
    static func depth(_ lift: LiftKind, s: Double, ascending: Bool, body: BodyProportions) -> Double {
        guard let top = barHeight(lift, pose(lift, s: 0, ascending: ascending, body: body)),
              let bottom = barHeight(lift, pose(lift, s: 1, ascending: ascending, body: body)),
              let here = barHeight(lift, pose(lift, s: s, ascending: ascending, body: body)),
              top - bottom > 1e-9 else { return s }
        return (top - here) / (top - bottom)
    }

    /// Inverts `depth`: the keyframe progress where the ghost's bar is `depth` of the way down.
    static func progress(_ lift: LiftKind, depth target: Double, ascending: Bool, body: BodyProportions) -> Double {
        let target = min(max(target, 0), 1)
        guard target > 0, target < 1 else { return target }
        if lift == .bench { return target }
        let range = heightRange(lift, body: body)
        let targetHeight = range.upperBound - (range.upperBound - range.lowerBound) * target
        var low = 0.0, high = 1.0
        for _ in 0..<16 {
            let middle = (low + high) / 2
            guard let height = barHeight(lift, pose(lift, s: middle, ascending: ascending, body: body)) else { return target }
            if height > targetHeight { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    static func heightRange(_ lift: LiftKind, body: BodyProportions) -> ClosedRange<Double> {
        let top = barHeight(lift, pose(lift, s: 0, ascending: false, body: body)) ?? 0
        let bottom = barHeight(lift, pose(lift, s: 1, ascending: false, body: body)) ?? top
        return min(bottom, top)...top
    }

    // MARK: Lifts

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    /// A unit vector in the side view, `degrees` from straight up toward the front.
    private static func direction(_ degrees: Double) -> Vec3 {
        Vec3(x: sin(radians(degrees)), y: cos(radians(degrees)), z: 0)
    }

    /// −1 for the left side, +1 for the right.
    private static let sides: [Double] = [-1, 1]

    /// The left joint's name on side `sign`.
    private static func named(_ left: PoseJoint, _ sign: Double) -> PoseJoint { sign < 0 ? left : left.mirrored }

    /// Ankles at the origin, feet turned out, knees pushed out over the toes.
    private static func legs(stanceHalf: Double, hipHalf: Double, toeOut: Double, shin: Double, thigh: Double, body: BodyProportions, into joints: inout [PoseJoint: Vec3]) -> Vec3 {
        var hipMiddle = Vec3.zero
        for sign in sides {
            let ankle = Vec3(x: 0, y: 0, z: sign * stanceHalf)
            let lean = radians(shin), turn = radians(toeOut)
            let knee = ankle + Vec3(x: sin(lean) * cos(turn), y: cos(lean), z: sign * sin(lean) * sin(turn)) * body.shin
            // The thigh runs from the knee back to a hip joint narrower than the knees.
            let dz = knee.z - sign * hipHalf
            let inPlane = max(0, body.thigh * body.thigh - dz * dz).squareRoot()
            let hip = Vec3(x: knee.x - inPlane * sin(radians(thigh)), y: knee.y + inPlane * cos(radians(thigh)), z: sign * hipHalf)
            joints[named(.leftAnkle, sign)] = ankle
            joints[named(.leftKnee, sign)] = knee
            joints[named(.leftHip, sign)] = hip
            hipMiddle = Vec3(x: hip.x, y: hip.y, z: 0)
        }
        return hipMiddle
    }

    private static func head(shoulders: Vec3, torsoUp: Vec3, body: BodyProportions, into joints: inout [PoseJoint: Vec3]) {
        // Neutral neck: the head continues the line of the torso, face forward.
        let forward = Vec3(x: torsoUp.y, y: -torsoUp.x, z: 0)
        joints[.neck] = shoulders
        joints[.nose] = shoulders + torsoUp * (0.33 * body.torso) + forward * (0.12 * body.torso)
    }

    static func squat(s: Double, body: BodyProportions) -> [PoseJoint: Vec3] {
        let (shin, thigh) = interpolate(squatKeys, at: s)
        var joints: [PoseJoint: Vec3] = [:]
        let stanceHalf = body.shoulderWidth / 2, hipHalf = body.hipWidth / 2
        let hips = legs(stanceHalf: stanceHalf, hipHalf: hipHalf, toeOut: squatToeOut, shin: shin, thigh: thigh, body: body, into: &joints)
        // Lean just enough to keep the bar (on the shoulders) over midfoot.
        let target = midfoot * body.shin * min(1, thigh / 100)
        let sine = (target - hips.x) / body.torso
        let lean = min(max(asin(min(max(sine, -1), 1)) * 180 / .pi, 0), squatMaxLean)
        let up = direction(lean)
        let shoulders = hips + up * body.torso
        let back = Vec3(x: -up.y, y: up.x, z: 0)
        // High bar: just above and behind the shoulder joints, hands a bit wider than the shoulders.
        let bar = shoulders + back * (0.08 * body.torso) + up * (0.05 * body.torso)
        let gripHalf = body.shoulderWidth * 0.8
        for sign in sides {
            let shoulder = shoulders + Vec3(x: 0, y: 0, z: sign * body.shoulderWidth / 2)
            let wrist = bar + Vec3(x: 0, y: 0, z: sign * gripHalf)
            joints[named(.leftShoulder, sign)] = shoulder
            joints[named(.leftWrist, sign)] = wrist
            joints[named(.leftElbow, sign)] = elbow(shoulder: shoulder, wrist: wrist, body: body, pole: -up + back * 0.4 + Vec3(x: 0, y: 0, z: sign * 0.3))
        }
        joints[.root] = hips
        head(shoulders: shoulders, torsoUp: up, body: body, into: &joints)
        return joints
    }

    static func deadlift(s: Double, body: BodyProportions, keys: [Key] = deadliftKeys) -> [PoseJoint: Vec3] {
        let (shin, ahead) = interpolate(keys, at: s)
        var joints: [PoseJoint: Vec3] = [:]
        let stanceHalf = body.hipWidth / 2
        // Legs first (the thigh angle is solved below, so place knees with a placeholder).
        _ = legs(stanceHalf: stanceHalf, hipHalf: body.hipWidth / 2, toeOut: deadliftToeOut, shin: shin, thigh: 0, body: body, into: &joints)
        let knee = joints[.leftKnee]!
        let dz = knee.z + body.hipWidth / 2
        let thighInPlane = max(0, body.thigh * body.thigh - dz * dz).squareRoot()
        let barX = midfoot * body.shin
        let shift = ahead * body.torso
        let hang = max(0, body.arm * body.arm - shift * shift).squareRoot()
        // Locked out: knee, hip and shoulder in one line, shoulders over the bar.
        let topShoulderY = body.shin + max(0, pow(body.thigh + body.torso, 2) - barX * barX).squareRoot()
        let topBar = topShoulderY - body.arm
        let floorBar = deadliftSetupWrist * body.shin
        let targetBarY = topBar + (floorBar - topBar) * min(max(s, 0), 1)
        let shoulderX = barX + shift
        let dx = shoulderX - knee.x
        // Keep the shoulder within reach of the thigh and torso. With unusually
        // long or short arms the fitted bar may sit higher or lower at setup.
        let minY = knee.y + max(0, pow(thighInPlane - body.torso, 2) - dx * dx).squareRoot()
        let maxY = knee.y + max(0, pow(thighInPlane + body.torso, 2) - dx * dx).squareRoot()
        let shoulderY = min(max(targetBarY + hang, minY), maxY)
        let barY = shoulderY - hang
        let shoulders = Vec3(x: shoulderX, y: shoulderY, z: 0)
        // Hips: thigh-length from the knee and torso-length from the shoulders, behind the bar.
        let hip2D = circleIntersection(knee.side, thighInPlane, shoulders.side, body.torso)
        let hips = Vec3(x: hip2D.x, y: hip2D.y, z: 0)
        for sign in sides {
            joints[named(.leftHip, sign)] = Vec3(x: hips.x, y: hips.y, z: sign * body.hipWidth / 2)
            let shoulder = shoulders + Vec3(x: 0, y: 0, z: sign * body.shoulderWidth / 2)
            // Grip about shoulder width so the arms hang straight down.
            let wrist = Vec3(x: barX, y: barY, z: sign * body.shoulderWidth / 2)
            joints[named(.leftShoulder, sign)] = shoulder
            joints[named(.leftWrist, sign)] = wrist
            joints[named(.leftElbow, sign)] = shoulder + (wrist - shoulder) * (body.upperArm / body.arm)
        }
        joints[.root] = hips
        head(shoulders: shoulders, torsoUp: (shoulders - hips).normalized, body: body, into: &joints)
        return joints
    }

    static func bench(s: Double, ascending: Bool, body: BodyProportions) -> [PoseJoint: Vec3] {
        let (along, _) = interpolate(ascending ? benchAscentKeys : benchDescentKeys, at: s)
        var joints: [PoseJoint: Vec3] = [:]
        let shoulderHalf = body.shoulderWidth / 2, hipHalf = body.hipWidth / 2
        let gripHalf = shoulderHalf * benchGrip
        let spread = gripHalf - shoulderHalf
        // Locked out straight over the shoulders; down to the lower chest.
        let topY = max(0, body.arm * body.arm - spread * spread).squareRoot()
        let touchY = benchTouchHeight * body.torso
        let barY = topY + (touchY - topY) * min(max(s, 0), 1)
        let barX = along * body.torso
        for sign in sides {
            let shoulder = Vec3(x: 0, y: 0, z: sign * shoulderHalf)
            let wrist = Vec3(x: barX, y: barY, z: sign * gripHalf)
            joints[named(.leftShoulder, sign)] = shoulder
            joints[named(.leftWrist, sign)] = wrist
            // Elbows down and out at about 45–60° from the torso, tucked slightly toward the hips.
            joints[named(.leftElbow, sign)] = elbow(shoulder: shoulder, wrist: wrist, body: body, pole: Vec3(x: 0.35, y: -1, z: sign * 1.0))
            // Lying flat, feet planted: thighs slope down to the knees, shins down to the floor.
            let hip = Vec3(x: body.torso, y: 0, z: sign * hipHalf)
            let kneeZ = sign * (hipHalf + 0.25 * body.torso)
            let thighInPlane = max(0, body.thigh * body.thigh - pow(kneeZ - hip.z, 2)).squareRoot()
            let knee = hip + Vec3(x: thighInPlane * cos(radians(20)), y: -thighInPlane * sin(radians(20)), z: kneeZ - hip.z)
            let ankleZ = sign * (hipHalf + 0.35 * body.torso)
            let shinInPlane = max(0, body.shin * body.shin - pow(ankleZ - kneeZ, 2)).squareRoot()
            joints[named(.leftHip, sign)] = hip
            joints[named(.leftKnee, sign)] = knee
            joints[named(.leftAnkle, sign)] = knee + Vec3(x: -shinInPlane * sin(radians(15)), y: -shinInPlane * cos(radians(15)), z: ankleZ - kneeZ)
        }
        joints[.root] = Vec3(x: body.torso, y: 0, z: 0)
        joints[.neck] = .zero
        joints[.nose] = Vec3(x: -0.3 * body.torso, y: 0.15 * body.torso, z: 0)
        return joints
    }

    // MARK: Solvers

    /// Two-bone IK: the elbow that keeps both arm segments at full length, bent toward `pole`.
    static func elbow(shoulder: Vec3, wrist: Vec3, body: BodyProportions, pole: Vec3) -> Vec3 {
        let upper = body.upperArm, fore = body.forearm
        let reach = wrist - shoulder
        let distance = reach.length
        guard distance > 1e-9 else { return shoulder + pole.normalized * upper }
        let axis = reach * (1 / distance)
        if distance >= upper + fore { return shoulder + axis * upper }
        let d = max(distance, abs(upper - fore) + 1e-9)
        let along = (upper * upper - fore * fore + d * d) / (2 * d)
        let out = max(0, upper * upper - along * along).squareRoot()
        var bend = pole - axis * pole.dot(axis)
        if bend.length < 1e-9 {
            // Pole along the arm: bend downward, or forward if the arm is vertical.
            let fallback = abs(axis.y) < 0.9 ? Vec3(x: 0, y: -1, z: 0) : Vec3(x: 1, y: 0, z: 0)
            bend = fallback - axis * fallback.dot(axis)
        }
        return shoulder + axis * along + bend.normalized * out
    }

    /// The point `r0` from `c0` and `r1` from `c1` with the smaller x (behind, for hips).
    /// Out of reach, it falls back to the point on the line between the centers.
    static func circleIntersection(_ c0: CGPoint, _ r0: Double, _ c1: CGPoint, _ r1: Double) -> CGPoint {
        let dx = Double(c1.x - c0.x), dy = Double(c1.y - c0.y)
        let d = (dx * dx + dy * dy).squareRoot()
        guard d > 1e-9 else { return CGPoint(x: Double(c0.x) - r0, y: Double(c0.y)) }
        let ux = dx / d, uy = dy / d
        let reach = min(max(d, abs(r0 - r1)), r0 + r1)
        let a = (r0 * r0 - r1 * r1 + reach * reach) / (2 * reach)
        let h = max(0, r0 * r0 - a * a).squareRoot()
        let px = Double(c0.x) + ux * a, py = Double(c0.y) + uy * a
        let first = CGPoint(x: px - uy * h, y: py + ux * h)
        let second = CGPoint(x: px + uy * h, y: py - ux * h)
        return first.x <= second.x ? first : second
    }
}

// MARK: - Fitting

/// A joint where the lifter is further from the ghost than the tolerance.
struct IdealFormDeviation: Equatable, Sendable {
    /// The left joint names the pair (both sides overlap side on).
    let joint: PoseJoint
    /// Normalized image points, like `PoseFrame.joints`.
    let user: CGPoint
    let ideal: CGPoint
}

/// The ideal motion fitted to one lifter on one video: their limb lengths, the
/// direction they face, and where the anchor joint sits in the image.
struct IdealFormFit: Equatable, Sendable {
    let lift: LiftKind
    var body: BodyProportions
    /// +1 when the lifter faces right in the image (bench: hips to the right of the shoulders), −1 left.
    var facing: Double
    /// The anchor joint in true-proportion image coordinates (`PoseFrame.point` units).
    var anchor: CGPoint

    /// Joints further than this from the ghost, in torso lengths, are highlighted.
    static let deviationTolerance = 0.25

    static func fit<B: Collection, A: Collection>(_ lift: LiftKind, bodyFrames: B, anchorFrames: A) -> IdealFormFit?
    where B.Element == PoseFrame, A.Element == PoseFrame {
        guard let body = BodyProportions.measure(bodyFrames),
              let anchor = anchor(lift, anchorFrames) ?? anchor(lift, bodyFrames) else { return nil }
        return IdealFormFit(lift: lift, body: body, facing: facing(lift, bodyFrames), anchor: anchor)
    }

    /// The same fit with the anchor re-measured from nearby frames.
    func anchored<C: Collection>(to frames: C) -> IdealFormFit where C.Element == PoseFrame {
        var copy = self
        if let anchor = Self.anchor(lift, frames) { copy.anchor = anchor }
        return copy
    }

    /// The median anchor joint: ankles for squats and deadlifts (feet stay put), shoulders for bench.
    static func anchor<C: Collection>(_ lift: LiftKind, _ frames: C) -> CGPoint? where C.Element == PoseFrame {
        let points = frames.compactMap { lift == .bench ? $0.shoulders : $0.ankles }
        guard points.count >= 2, let x = PoseMath.median(points.map { Double($0.x) }), let y = PoseMath.median(points.map { Double($0.y) }) else { return nil }
        return CGPoint(x: x, y: y)
    }

    /// Which way the lifter faces. Bench: toward the hips. Squat and deadlift: the
    /// nose sits ahead of the shoulders and bent knees push ahead of the hip–ankle line.
    static func facing<C: Collection>(_ lift: LiftKind, _ frames: C) -> Double where C.Element == PoseFrame {
        var vote = 0.0
        for frame in frames {
            if lift == .bench {
                if let hips = frame.hips, let shoulders = frame.shoulders { vote += Double(hips.x - shoulders.x) }
                continue
            }
            if let nose = frame.point(.nose), let shoulders = frame.shoulders { vote += Double(nose.x - shoulders.x) }
            if let knees = frame.knees, let hips = frame.hips, let ankles = frame.ankles {
                vote += 2 * Double(knees.x - (hips.x + ankles.x) / 2)
            }
        }
        return vote < 0 ? -1 : 1
    }

    /// The ghost's 3D pose for a phase, in body space.
    func pose(_ phase: IdealPhase) -> [PoseJoint: Vec3] {
        IdealMotion.pose(lift, phase: phase, body: body)
    }

    /// The tracked height is measured from the image origin for standing lifts.
    /// Convert it to anchor-relative units, like the reference height.
    func relativeHeight(_ height: Double) -> Double {
        lift == .bench ? height : height + Double(anchor.y)
    }

    /// Body space → normalized image point, seen from the side like the video.
    func imagePoint(_ point: Vec3, aspect: Double) -> CGPoint {
        CGPoint(x: (Double(anchor.x) + facing * point.x) / aspect, y: Double(anchor.y) - point.y)
    }

    /// The ghost as a frame the skeleton overlay can draw (the side projection of its 3D pose).
    func ghostFrame(_ phase: IdealPhase, aspect: Double, time: TimeInterval) -> PoseFrame {
        project(pose(phase), aspect: aspect, time: time)
    }

    func project(_ joints: [PoseJoint: Vec3], aspect: Double, time: TimeInterval) -> PoseFrame {
        PoseFrame(time: time, aspect: aspect, joints: joints.mapValues { imagePoint($0, aspect: aspect) })
    }

    /// The lifter's side-on joints in body space. Depth can't be seen from the
    /// side, so each joint borrows the ghost's sideways offset.
    func bodySpace(_ frame: PoseFrame, depthFrom ghost: [PoseJoint: Vec3]) -> [PoseJoint: Vec3] {
        var joints: [PoseJoint: Vec3] = [:]
        for joint in frame.joints.keys {
            guard let point = frame.point(joint) else { continue }
            joints[joint] = Vec3(x: Double(point.x - anchor.x) * facing, y: Double(anchor.y - point.y), z: ghost[joint]?.z ?? 0)
        }
        return joints
    }

    /// The joints this lift's ghost judges, side on.
    var comparedJoints: [PoseJoint] {
        switch lift {
        case .squat: [.leftKnee, .leftHip, .leftShoulder]
        case .deadlift: [.leftKnee, .leftHip, .leftShoulder, .leftWrist]
        case .bench: [.leftElbow, .leftWrist]
        }
    }

    /// Joints (left/right averaged) further from the ghost than `deviationTolerance` torso lengths.
    /// Squatting deeper than the ghost isn't a fault, so a hip below it only counts its sideways miss.
    func deviations(user: PoseFrame, ghost: PoseFrame) -> [IdealFormDeviation] {
        comparedJoints.compactMap { joint in
            guard let mine = user.middle(joint, joint.mirrored), let ideal = ghost.middle(joint, joint.mirrored) else { return nil }
            let dx = Double(mine.x - ideal.x)
            var dy = Double(mine.y - ideal.y)
            if lift == .squat, joint == .leftHip { dy = min(0, dy) }
            guard (dx * dx + dy * dy).squareRoot() > Self.deviationTolerance * body.torso else { return nil }
            return IdealFormDeviation(
                joint: joint,
                user: CGPoint(x: Double(mine.x) / user.aspect, y: mine.y),
                ideal: CGPoint(x: Double(ideal.x) / ghost.aspect, y: ideal.y)
            )
        }
    }

    // MARK: Phases for a recorded set

    /// The ghost's phase for every frame of a recorded set, from each rep's
    /// descent, bottom and lockout and the bar height in between. Use the same
    /// fitted range as live tracking for movement outside completed reps.
    func phases(frames: [PoseFrame], heights: [Double?], reps: [LiftRep]) -> [IdealPhase?] {
        let reference = IdealMotion.heightRange(lift, body: body)
        var tracker = IdealPhaseTracker()
        var phases = heights.map { height in
            height.map { tracker.update(height: relativeHeight($0), reference: reference) }
        }
        var previousEnd = -1
        for rep in reps {
            guard let bottom = PoseFrame.nearestIndex(frames, to: rep.bottomTime),
                  let lockout = PoseFrame.nearestIndex(frames, to: rep.lockoutTime) else { continue }
            let start = rep.startTime.flatMap { PoseFrame.nearestIndex(frames, to: $0) } ?? (previousEnd + 1)
            guard let low = heights[bottom] else { continue }
            func depth(_ index: Int, top: Double?) -> Double? {
                guard let height = heights[index], let top, top - low > 1e-9 else { return nil }
                return min(max((top - height) / (top - low), 0), 1)
            }
            let descentTop = rep.startTime == nil ? heights[lockout] : heights[start]
            if start <= bottom {
                for index in max(0, start)...bottom {
                    phases[index] = depth(index, top: descentTop).map { IdealPhase(depth: $0, ascending: false) } ?? phases[index]
                }
            }
            if bottom < lockout {
                for index in (bottom + 1)...lockout {
                    phases[index] = depth(index, top: heights[lockout]).map { IdealPhase(depth: $0, ascending: true) } ?? phases[index]
                }
            }
            previousEnd = lockout
        }
        return phases
    }
}

// MARK: - 3D view math

/// An orbiting camera for the rotatable 3D figure: yaw turns around the
/// vertical axis (0 = side view, the lifter facing right), pitch tilts down
/// from above. Mild perspective so near limbs read as near.
struct IdealFormOrbit: Equatable, Sendable {
    var yaw: Double
    var pitch: Double
    /// Distance from the target in multiples of the scene radius.
    var distance = 4.0

    static let side = IdealFormOrbit(yaw: 0, pitch: 0)
    static let threeQuarter = IdealFormOrbit(yaw: -0.6, pitch: 0.28)
    static let pitchRange = -0.15...1.35

    /// Rotates into camera space: x right, y up, z toward the viewer.
    func view(_ point: Vec3, around center: Vec3) -> Vec3 {
        let p = point - center
        let cy = cos(yaw), sy = sin(yaw)
        let x1 = p.x * cy + p.z * sy
        let z1 = -p.x * sy + p.z * cy
        let cp = cos(pitch), sp = sin(pitch)
        return Vec3(x: x1, y: p.y * cp - z1 * sp, z: p.y * sp + z1 * cp)
    }

    /// Screen point (y down) and depth (larger is nearer) for a scene of `radius` around `center`, fitted to `size`.
    func project(_ point: Vec3, center: Vec3, radius: Double, size: CGSize) -> (point: CGPoint, depth: Double) {
        let v = view(point, around: center)
        let eye = distance * radius
        let perspective = eye / max(eye - v.z, radius * 0.2)
        let scale = Double(min(size.width, size.height)) * 0.46 / max(radius, 1e-9)
        return (CGPoint(x: Double(size.width) / 2 + v.x * perspective * scale, y: Double(size.height) / 2 - v.y * perspective * scale), v.z)
    }
}

// MARK: - Preference and wording

enum IdealFormPreference {
    private static let key = "FastGym.formCheckIdealForm"

    /// Draw the ghost over the camera and video. On by default.
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

extension LiftKind {
    /// What the ghost demonstrates.
    var idealFormSummary: String {
        switch self {
        case .squat: AppLanguage.text("Hips just below the knees, knees out over the toes, bar over midfoot and a neutral back.")
        case .bench: AppLanguage.text("Bar from straight over the shoulders down to the lower chest, forearms vertical and elbows about 45–60° from the body.")
        case .deadlift: AppLanguage.text("Bar over midfoot with straight arms, hips between knees and shoulders at the start, and a tall lockout without leaning back.")
        }
    }
}
