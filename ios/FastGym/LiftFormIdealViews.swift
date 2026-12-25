import UIKit

/// The ideal-form ghost as a rotatable 3D stick figure, next to the lifter's
/// own joints lifted into 3D from the side-on video. Drag to orbit, double-tap
/// to snap back to the side view the camera saw. Poses are pushed in by the
/// report as the video plays, so the figure moves with each rep.
final class IdealForm3DView: UIView {
    private(set) var orbit = IdealFormOrbit.threeQuarter
    private var lift = LiftKind.squat
    private var body = BodyProportions.typical
    private var ghost: [PoseJoint: Vec3]?
    private var user: [PoseJoint: Vec3]?
    private var deviations: Set<PoseJoint> = []
    private var sceneCenter = Vec3.zero
    private var radius = 1.0
    private var floorY = 0.0
    private var panStart = IdealFormOrbit.side
    private var tween: (link: CADisplayLink, from: IdealFormOrbit, to: IdealFormOrbit, start: CFTimeInterval)?

    private struct Segment {
        let a: CGPoint, b: CGPoint, depth: Double
        let color: UIColor, width: CGFloat
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(snapToSide))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        isAccessibilityElement = true
        accessibilityLabel = AppLanguage.text("3D ideal form")
        accessibilityHint = AppLanguage.text("Drag to rotate. Double-tap for the side view.")
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: AppLanguage.text("Rotate left")) { [weak self] _ in self?.rotate(by: -.pi / 6) ?? false },
            UIAccessibilityCustomAction(name: AppLanguage.text("Rotate right")) { [weak self] _ in self?.rotate(by: .pi / 6) ?? false },
            UIAccessibilityCustomAction(name: AppLanguage.text("Side view")) { [weak self] _ in
                self?.snapToSide()
                return true
            },
        ]
    }

    required init?(coder: NSCoder) { nil }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { stopTween() }
    }

    /// Frames the camera on the whole rep (top to bottom) so the figure doesn't jump as it moves.
    func configure(fit: IdealFormFit) {
        lift = fit.lift
        body = fit.body
        var points: [Vec3] = []
        for depth in [0.0, 0.5, 1] {
            let pose = fit.pose(IdealPhase(depth: depth, ascending: false))
            points += pose.values
            points += barEnds(pose).map(\.0)
        }
        floorY = lift == .bench
            ? (points.map(\.y).min() ?? 0)
            : -IdealForm3DView.ankleHeight * body.shin
        points.append(Vec3(x: 0, y: floorY, z: 0))
        let xs = points.map(\.x), ys = points.map(\.y), zs = points.map(\.z)
        let low = Vec3(x: xs.min() ?? 0, y: ys.min() ?? 0, z: zs.min() ?? 0)
        let high = Vec3(x: xs.max() ?? 0, y: ys.max() ?? 0, z: zs.max() ?? 0)
        sceneCenter = (low + high) * 0.5
        radius = max((high - low).length * 0.5, 1e-3)
        setNeedsDisplay()
    }

    func show(ghost: [PoseJoint: Vec3]?, user: [PoseJoint: Vec3]?, deviations: Set<PoseJoint>) {
        self.ghost = ghost
        self.user = user
        self.deviations = deviations
        setNeedsDisplay()
    }

    func setOrbit(_ orbit: IdealFormOrbit) {
        stopTween()
        self.orbit = orbit
        setNeedsDisplay()
    }

    // MARK: - Interaction

    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            stopTween()
            panStart = orbit
        case .changed:
            let move = gesture.translation(in: self)
            orbit.yaw = panStart.yaw - Double(move.x) * 0.012
            orbit.pitch = min(max(panStart.pitch + Double(move.y) * 0.008, IdealFormOrbit.pitchRange.lowerBound), IdealFormOrbit.pitchRange.upperBound)
            setNeedsDisplay()
        default:
            break
        }
    }

    @objc private func snapToSide() {
        animate(to: IdealFormOrbit(yaw: 0, pitch: 0, distance: orbit.distance))
    }

    private func rotate(by angle: Double) -> Bool {
        animate(to: IdealFormOrbit(yaw: orbit.yaw + angle, pitch: orbit.pitch, distance: orbit.distance))
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
        return true
    }

    private func animate(to target: IdealFormOrbit) {
        stopTween()
        // Take the short way round.
        var from = orbit
        from.yaw = target.yaw + remainder(from.yaw - target.yaw, 2 * .pi)
        guard !UIAccessibility.isReduceMotionEnabled else {
            orbit = target
            setNeedsDisplay()
            return
        }
        let link = CADisplayLink(target: self, selector: #selector(stepTween(_:)))
        tween = (link, from, target, CACurrentMediaTime())
        link.add(to: .main, forMode: .common)
    }

    @objc private func stepTween(_ link: CADisplayLink) {
        guard let tween else { return }
        let t = min(1, (CACurrentMediaTime() - tween.start) / 0.35)
        let eased = 1 - pow(1 - t, 3)
        orbit.yaw = tween.from.yaw + (tween.to.yaw - tween.from.yaw) * eased
        orbit.pitch = tween.from.pitch + (tween.to.pitch - tween.from.pitch) * eased
        setNeedsDisplay()
        if t >= 1 { stopTween() }
    }

    private func stopTween() {
        tween?.link.invalidate()
        tween = nil
    }

    // MARK: - Drawing

    /// Ankle joints sit about this many shin lengths above the floor.
    static let ankleHeight = 0.16
    /// Plate radius in shin lengths (a 45 cm plate on a typical lifter).
    static let plateRadius = 0.52

    /// The bar's two ends, through the hands and out past them, with the depth used to fade it.
    private func barEnds(_ pose: [PoseJoint: Vec3]) -> [(Vec3, Vec3)] {
        guard let left = pose[.leftWrist], let right = pose[.rightWrist] else { return [] }
        let middle = (left + right) * 0.5
        // Deadlift hands hang below the wrists; the bar sits in the palm.
        let drop = lift == .deadlift ? Vec3(x: 0, y: -(IdealMotion.deadliftSetupWrist - 0.36) * body.shin, z: 0) : .zero
        let half = max(abs(left.z - right.z) / 2 + 0.55 * body.torso, 0.9 * body.torso)
        return [(middle + drop + Vec3(x: 0, y: 0, z: -half), middle + drop + Vec3(x: 0, y: 0, z: half))]
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let size = bounds.size
        func project(_ point: Vec3) -> (point: CGPoint, depth: Double) {
            orbit.project(point, center: sceneCenter, radius: radius, size: size)
        }
        /// 1 for the nearest parts of the scene, fading to 0.35 for the farthest.
        func nearness(_ depth: Double) -> CGFloat {
            CGFloat(0.35 + 0.65 * min(max((depth / radius + 1) / 2, 0), 1))
        }
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Floor grid for depth.
        let step = radius / 3
        context.setLineWidth(1)
        for i in -4...4 {
            let offset = Double(i) * step
            for (a, b) in [
                (Vec3(x: sceneCenter.x + offset, y: floorY, z: sceneCenter.z - 4 * step), Vec3(x: sceneCenter.x + offset, y: floorY, z: sceneCenter.z + 4 * step)),
                (Vec3(x: sceneCenter.x - 4 * step, y: floorY, z: sceneCenter.z + offset), Vec3(x: sceneCenter.x + 4 * step, y: floorY, z: sceneCenter.z + offset)),
            ] {
                let pa = project(a), pb = project(b)
                context.setStrokeColor(UIColor.white.withAlphaComponent(0.1 * nearness((pa.depth + pb.depth) / 2)).cgColor)
                context.move(to: pa.point)
                context.addLine(to: pb.point)
                context.strokePath()
            }
        }
        if lift == .bench { drawBench(context, project: project) }

        // Collect every segment, then paint far to near.
        var segments: [Segment] = []
        func add(_ pose: [PoseJoint: Vec3], color: UIColor, width: CGFloat, alpha: CGFloat) {
            for (a, b) in PoseJoint.bones {
                guard let pa = pose[a], let pb = pose[b] else { continue }
                let ea = project(pa), eb = project(pb)
                let depth = (ea.depth + eb.depth) / 2
                segments.append(Segment(a: ea.point, b: eb.point, depth: depth, color: color.withAlphaComponent(alpha * nearness(depth)), width: width))
            }
        }
        if let ghost {
            add(ghost, color: .idealForm, width: 3, alpha: 0.8)
            for (a, b) in barEnds(ghost) {
                let ea = project(a), eb = project(b)
                segments.append(Segment(a: ea.point, b: eb.point, depth: (ea.depth + eb.depth) / 2, color: UIColor.idealForm.withAlphaComponent(0.45), width: 2))
                for end in [a, b] { segments += plate(around: end, project: project) }
            }
        }
        if let user { add(user, color: .white, width: 2.5, alpha: 0.95) }
        for segment in segments.sorted(by: { $0.depth < $1.depth }) {
            context.setStrokeColor(segment.color.cgColor)
            context.setLineWidth(segment.width)
            context.move(to: segment.a)
            context.addLine(to: segment.b)
            context.strokePath()
        }

        // Joints: hollow green dots for the ghost, accent dots for the lifter, orange rings where they differ.
        let accent = Theme.accent.resolvedColor(with: traitCollection)
        if let ghost {
            for (joint, point) in ghost where joint != .root && joint != .neck {
                let p = project(point)
                context.setStrokeColor(UIColor.idealForm.withAlphaComponent(0.9 * nearness(p.depth)).cgColor)
                context.setLineWidth(1.5)
                context.strokeEllipse(in: CGRect(origin: p.point, size: .zero).insetBy(dx: -3.5, dy: -3.5))
            }
        }
        if let user {
            for (joint, point) in user where joint != .root && joint != .neck {
                let p = project(point)
                context.setFillColor(accent.withAlphaComponent(nearness(p.depth)).cgColor)
                context.fillEllipse(in: CGRect(origin: p.point, size: .zero).insetBy(dx: -4, dy: -4))
                if deviations.contains(joint) || deviations.contains(joint.mirrored) {
                    context.setStrokeColor(UIColor.systemOrange.withAlphaComponent(nearness(p.depth)).cgColor)
                    context.setLineWidth(2.5)
                    context.strokeEllipse(in: CGRect(origin: p.point, size: .zero).insetBy(dx: -10, dy: -10))
                }
            }
        }
    }

    /// A plate as a ring of segments in the side (x–y) plane, centered on the bar end.
    private func plate(around end: Vec3, project: (Vec3) -> (point: CGPoint, depth: Double)) -> [Segment] {
        let r = Self.plateRadius * body.shin
        let points = (0...16).map { i -> (point: CGPoint, depth: Double) in
            let angle = Double(i) / 16 * 2 * .pi
            return project(end + Vec3(x: r * cos(angle), y: r * sin(angle), z: 0))
        }
        return zip(points, points.dropFirst()).map { a, b in
            Segment(a: a.point, b: b.point, depth: (a.depth + b.depth) / 2, color: UIColor.idealForm.withAlphaComponent(0.3), width: 1.5)
        }
    }

    private func drawBench(_ context: CGContext, project: (Vec3) -> (point: CGPoint, depth: Double)) {
        // The pad under the back, as an outline at the shoulder blades' height.
        let top = -0.12 * body.torso, half = 0.17 * body.torso
        let corners = [
            Vec3(x: -0.25 * body.torso, y: top, z: -half), Vec3(x: 1.15 * body.torso, y: top, z: -half),
            Vec3(x: 1.15 * body.torso, y: top, z: half), Vec3(x: -0.25 * body.torso, y: top, z: half),
        ].map { project($0).point }
        context.setStrokeColor(UIColor.white.withAlphaComponent(0.22).cgColor)
        context.setFillColor(UIColor.white.withAlphaComponent(0.05).cgColor)
        context.setLineWidth(1.5)
        context.addLines(between: corners)
        context.closePath()
        context.drawPath(using: .fillStroke)
    }
}
