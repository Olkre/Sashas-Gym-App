import UIKit

// MARK: - Wording

extension FormFeedback.Level {
    var symbol: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .info: "info.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        }
    }

    var color: UIColor {
        switch self {
        case .good: .systemGreen
        case .info: .systemBlue
        case .caution: .systemOrange
        }
    }
}

extension FormFeedback {
    private var degrees: Int { Int((value ?? 0).rounded()) }
    private var sideName: String { side?.title ?? "" }

    var title: String {
        switch (check, level) {
        case (.depth, .good): AppLanguage.text("Below parallel")
        case (.depth, .info): AppLanguage.text("About parallel")
        case (.depth, _): AppLanguage.text("Above parallel")
        case (.kneesIn, .good): AppLanguage.text("Knees tracked out")
        case (.kneesIn, _): AppLanguage.text("Knees moved in")
        case (.torsoLean, .good): AppLanguage.text("Chest stayed up")
        case (.torsoLean, _): AppLanguage.text("Chest dropped forward")
        case (.hipsRiseFirst, .good): AppLanguage.text("Hips and chest rose together")
        case (.hipsRiseFirst, _): AppLanguage.text("Hips rose first")
        case (.lockout, .good): AppLanguage.text("Full lockout")
        case (.lockout, _): AppLanguage.text("Soft lockout")
        case (.leanBack, _): AppLanguage.text("Leaning back at the top")
        case (.barDrift, .good): AppLanguage.text("Bar stayed close")
        case (.barDrift, _): AppLanguage.text("Bar drifted forward")
        case (.unevenLockout, .good): AppLanguage.text("Even lockout")
        case (.unevenLockout, _): AppLanguage.text("Uneven lockout")
        case (.unevenPress, _): AppLanguage.text("Bar tilted")
        case (.range, .good): AppLanguage.text("Full range")
        case (.range, .info): AppLanguage.text("Nearly full range")
        case (.range, _): AppLanguage.text("Short range")
        case (.slowdown, _): AppLanguage.text("Reps slowed down")
        case (.filmFromSide, _): AppLanguage.text("Film from the side")
        case (.filmFromFront, _): AppLanguage.text("Film from the front")
        }
    }

    func detail(for lift: LiftKind) -> String {
        switch (check, level) {
        case (.depth, .good):
            return AppLanguage.text("Your hips dropped below your knees at the bottom.")
        case (.depth, .info):
            return AppLanguage.text("Your hips reached about knee height. A little deeper clears parallel.")
        case (.depth, _):
            return AppLanguage.text("Your hips stayed above your knees. Go deeper if you want a full-depth squat.")
        case (.kneesIn, .good):
            return AppLanguage.text("Your knees stayed out over your feet coming up.")
        case (.kneesIn, _):
            return AppLanguage.text("Your knees drifted inward coming out of the bottom. Push them out over your toes.")
        case (.torsoLean, .good):
            return String(format: AppLanguage.text("Your torso was %d° from vertical at the bottom."), degrees)
        case (.torsoLean, _):
            return String(format: AppLanguage.text("Your torso leaned %d° from vertical at the bottom. Low-bar squats lean more, but this much often means your hips are doing the work."), degrees)
        case (.hipsRiseFirst, .good):
            return AppLanguage.text("Your back angle held as you started up.")
        case (.hipsRiseFirst, _):
            return String(format: AppLanguage.text("Your back tipped %d° forward as you started up, so your hips rose before your chest."), degrees)
        case (.lockout, .good):
            return lift == .bench
                ? AppLanguage.text("Your elbows straightened at the top.")
                : AppLanguage.text("Your hips and knees finished straight.")
        case (.lockout, _):
            return lift == .bench
                ? String(format: AppLanguage.text("Your elbows reached %d° at the top. Fine for touch-and-go sets; competition lifts need a full lockout."), degrees)
                : String(format: AppLanguage.text("Your hips finished at %d°. Stand tall and squeeze your glutes at the top."), degrees)
        case (.leanBack, _):
            return String(format: AppLanguage.text("You finished %d° behind vertical. Stand straight instead of leaning back."), abs(degrees))
        case (.barDrift, .good):
            return AppLanguage.text("Your hands stayed over your feet on the way up.")
        case (.barDrift, _):
            return AppLanguage.text("Your hands moved out in front of your feet. Keep the bar against your legs.")
        case (.unevenLockout, .good):
            return AppLanguage.text("Both hands finished at about the same height.")
        case (.unevenLockout, _):
            return String(format: AppLanguage.text("Your %@ hand finished lower than the other."), sideName)
        case (.unevenPress, _):
            return String(format: AppLanguage.text("Your %@ hand fell behind on the way up."), sideName)
        case (.range, .good):
            return String(format: AppLanguage.text("Your elbows bent to %d°, so the bar likely reached your chest."), degrees)
        case (.range, .info):
            return String(format: AppLanguage.text("Your elbows bent to %d°. Touch your chest for a full rep."), degrees)
        case (.range, _):
            return String(format: AppLanguage.text("Your elbows only bent to %d°. The bar probably stopped above your chest."), degrees)
        case (.slowdown, _):
            return String(format: AppLanguage.text("Your last rep took %@× as long to come up as your fastest. You may be close to failure."), String(format: "%.1f", value ?? 1))
        case (.filmFromSide, _):
            return lift == .bench
                ? AppLanguage.text("A side view also checks how far the bar comes down.")
                : AppLanguage.text("A side view checks depth, back angle, lockout and bar path.")
        case (.filmFromFront, _):
            return lift == .bench
                ? AppLanguage.text("Film from your head or feet to compare your left and right arms.")
                : AppLanguage.text("A front view also checks whether your knees move in.")
        }
    }
}

// MARK: - Skeleton overlay

/// The ideal-form ghost for one frame: its side-on skeleton and the lifter's joints that are off it.
struct IdealFormOverlay {
    let frame: PoseFrame
    let deviations: [IdealFormDeviation]
}

extension UIColor {
    /// The ideal-form ghost: a thin translucent green, the same in light and dark.
    static let idealForm = UIColor(red: 0.2, green: 0.9, blue: 0.45, alpha: 1)
}

/// Draws the detected skeleton over a camera preview or video. Points are
/// normalized to the upright image; `fillsBounds` matches aspect-fill (camera)
/// or aspect-fit (video) so lines land on the body. An optional ideal-form ghost
/// sits underneath in translucent green, with orange rings on joints that are off it.
final class PoseOverlayView: UIView {
    var imageAspect: Double = 9.0 / 16 { didSet { setNeedsLayout() } }
    var fillsBounds = true
    private let ghostBoneLayer = CAShapeLayer()
    private let ghostJointLayer = CAShapeLayer()
    private let deviationLineLayer = CAShapeLayer()
    private let deviationRingLayer = CAShapeLayer()
    private let trailLayer = CAShapeLayer()
    private let boneLayer = CAShapeLayer()
    private let jointLayer = CAShapeLayer()
    private let focusLayer = CAShapeLayer()
    private let angleLabel = UILabel()
    private var frame_: PoseFrame?
    private var trail: [CGPoint] = []
    private var focus: (joint: PoseJoint, degrees: Double)?
    private var ghost: IdealFormOverlay?

    private var allLayers: [CAShapeLayer] {
        [ghostBoneLayer, ghostJointLayer, trailLayer, boneLayer, jointLayer, focusLayer, deviationLineLayer, deviationRingLayer]
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for layer in allLayers {
            layer.fillColor = UIColor.clear.cgColor
            layer.lineCap = .round
            layer.lineJoin = .round
            self.layer.addSublayer(layer)
        }
        trailLayer.strokeColor = UIColor.systemYellow.cgColor
        trailLayer.lineWidth = 3
        trailLayer.lineDashPattern = nil
        boneLayer.strokeColor = UIColor.white.withAlphaComponent(0.9).cgColor
        boneLayer.lineWidth = 3
        boneLayer.shadowColor = UIColor.black.cgColor
        boneLayer.shadowOpacity = 0.45
        boneLayer.shadowRadius = 2
        boneLayer.shadowOffset = .zero
        jointLayer.lineWidth = 2
        jointLayer.strokeColor = UIColor.white.cgColor
        focusLayer.lineWidth = 4
        ghostBoneLayer.strokeColor = UIColor.idealForm.withAlphaComponent(0.75).cgColor
        ghostBoneLayer.lineWidth = 2.5
        ghostBoneLayer.opacity = 0.85
        ghostJointLayer.strokeColor = UIColor.idealForm.withAlphaComponent(0.85).cgColor
        ghostJointLayer.lineWidth = 1.5
        deviationLineLayer.strokeColor = UIColor.systemOrange.withAlphaComponent(0.9).cgColor
        deviationLineLayer.lineWidth = 2
        deviationLineLayer.lineDashPattern = [3, 4]
        deviationRingLayer.strokeColor = UIColor.systemOrange.cgColor
        deviationRingLayer.lineWidth = 2.5
        angleLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        angleLabel.textColor = .white
        angleLabel.textAlignment = .center
        angleLabel.layer.cornerRadius = 9
        angleLabel.layer.masksToBounds = true
        angleLabel.isHidden = true
        addSubview(angleLabel)
    }

    required init?(coder: NSCoder) { nil }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        updateColors()
    }

    private func updateColors() {
        jointLayer.fillColor = Theme.accent.resolvedColor(with: traitCollection).cgColor
        focusLayer.strokeColor = Theme.accent.resolvedColor(with: traitCollection).cgColor
        angleLabel.backgroundColor = Theme.accent.resolvedColor(with: traitCollection).withAlphaComponent(0.92)
    }

    /// Shows a body (nil clears it), the hands' recent path, one highlighted angle, and the ideal-form ghost.
    func show(_ frame: PoseFrame?, trail: [CGPoint] = [], focus: (joint: PoseJoint, degrees: Double)? = nil, ghost: IdealFormOverlay? = nil) {
        frame_ = frame
        self.trail = trail
        self.focus = focus
        self.ghost = frame == nil ? nil : ghost
        redraw()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        redraw()
    }

    /// Normalized image point → view point.
    func viewPoint(_ point: CGPoint) -> CGPoint {
        let bounds = bounds
        guard bounds.width > 0, bounds.height > 0, imageAspect > 0 else { return .zero }
        let viewAspect = Double(bounds.width / bounds.height)
        let widerImage = imageAspect > viewAspect
        let width: CGFloat, height: CGFloat
        if widerImage == fillsBounds {
            height = bounds.height
            width = bounds.height * imageAspect
        } else {
            width = bounds.width
            height = bounds.width / imageAspect
        }
        return CGPoint(x: (bounds.width - width) / 2 + point.x * width, y: (bounds.height - height) / 2 + point.y * height)
    }

    private func redraw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        updateColors()
        for layer in allLayers { layer.frame = bounds }
        drawGhost()
        guard let frame = frame_ else {
            boneLayer.path = nil
            jointLayer.path = nil
            focusLayer.path = nil
            trailLayer.path = nil
            angleLabel.isHidden = true
            return
        }
        let bones = UIBezierPath()
        for (a, b) in PoseJoint.bones {
            guard let pa = frame.joints[a], let pb = frame.joints[b] else { continue }
            bones.move(to: viewPoint(pa))
            bones.addLine(to: viewPoint(pb))
        }
        boneLayer.path = bones.cgPath
        let joints = UIBezierPath()
        for (joint, point) in frame.joints where joint != .root && joint != .neck {
            joints.append(UIBezierPath(ovalIn: CGRect(origin: viewPoint(point), size: .zero).insetBy(dx: -5, dy: -5)))
        }
        if let point = frame.movement?.imagePoint {
            joints.append(UIBezierPath(ovalIn: CGRect(origin: viewPoint(point), size: .zero).insetBy(dx: -5, dy: -5)))
        }
        jointLayer.path = joints.cgPath

        let trailPath = UIBezierPath()
        for (index, point) in trail.enumerated() {
            index == 0 ? trailPath.move(to: viewPoint(point)) : trailPath.addLine(to: viewPoint(point))
        }
        trailLayer.path = trail.count > 1 ? trailPath.cgPath : nil

        // Highlight the lift's main angle on whichever side was seen.
        if let focus, let (vertex, a, c) = focusJoints(focus.joint, in: frame) {
            let arc = UIBezierPath()
            arc.move(to: viewPoint(a))
            arc.addLine(to: viewPoint(vertex))
            arc.addLine(to: viewPoint(c))
            focusLayer.path = arc.cgPath
            angleLabel.text = " \(Int(focus.degrees.rounded()))° "
            angleLabel.sizeToFit()
            angleLabel.bounds.size.height = 22
            angleLabel.bounds.size.width += 6
            let anchor = viewPoint(vertex)
            angleLabel.center = CGPoint(x: anchor.x + 34, y: anchor.y - 18)
            angleLabel.isHidden = false
        } else {
            focusLayer.path = nil
            angleLabel.isHidden = true
        }
    }

    private func drawGhost() {
        guard let ghost else {
            for layer in [ghostBoneLayer, ghostJointLayer, deviationLineLayer, deviationRingLayer] { layer.path = nil }
            return
        }
        let bones = UIBezierPath()
        for (a, b) in PoseJoint.bones {
            guard let pa = ghost.frame.joints[a], let pb = ghost.frame.joints[b], pa != pb else { continue }
            bones.move(to: viewPoint(pa))
            bones.addLine(to: viewPoint(pb))
        }
        ghostBoneLayer.path = bones.cgPath
        let joints = UIBezierPath()
        var drawn: [CGPoint] = []
        for (joint, point) in ghost.frame.joints where joint != .root && joint != .neck {
            // Left and right overlap side on; draw each spot once.
            let p = viewPoint(point)
            guard !drawn.contains(where: { hypot($0.x - p.x, $0.y - p.y) < 2 }) else { continue }
            drawn.append(p)
            joints.append(UIBezierPath(ovalIn: CGRect(origin: p, size: .zero).insetBy(dx: -3.5, dy: -3.5)))
        }
        ghostJointLayer.path = joints.cgPath
        let lines = UIBezierPath(), rings = UIBezierPath()
        for deviation in ghost.deviations {
            let user = viewPoint(deviation.user), ideal = viewPoint(deviation.ideal)
            lines.move(to: user)
            lines.addLine(to: ideal)
            rings.append(UIBezierPath(ovalIn: CGRect(origin: user, size: .zero).insetBy(dx: -11, dy: -11)))
        }
        deviationLineLayer.path = lines.cgPath
        deviationRingLayer.path = rings.cgPath
    }

    private func focusJoints(_ joint: PoseJoint, in frame: PoseFrame) -> (CGPoint, CGPoint, CGPoint)? {
        func triple(_ vertex: PoseJoint) -> (PoseJoint, PoseJoint, PoseJoint) {
            switch vertex {
            case .leftKnee: (.leftKnee, .leftHip, .leftAnkle)
            case .rightKnee: (.rightKnee, .rightHip, .rightAnkle)
            case .leftHip: (.leftHip, .leftShoulder, .leftKnee)
            case .rightHip: (.rightHip, .rightShoulder, .rightKnee)
            case .leftElbow: (.leftElbow, .leftShoulder, .leftWrist)
            default: (.rightElbow, .rightShoulder, .rightWrist)
            }
        }
        for candidate in [joint, joint.mirrored] {
            let (v, a, c) = triple(candidate)
            if let pv = frame.joints[v], let pa = frame.joints[a], let pc = frame.joints[c] { return (pv, pa, pc) }
        }
        return nil
    }
}

// MARK: - Movement chart

/// A horizontal viewport inside the vertically scrolling report.
final class LiftFormChartScrollView: UIScrollView {
    private let plot = LiftFormChartView()
    private lazy var minimumPlotWidth = plot.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentInsetAdjustmentBehavior = .never
        isDirectionalLockEnabled = true
        showsVerticalScrollIndicator = false
        delaysContentTouches = false
        plot.isAccessibilityElement = true
        plot.accessibilityLabel = AppLanguage.text("Bar height over the set")
        plot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(plot)
        let fitViewport = plot.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor)
        fitViewport.priority = .defaultHigh
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 140),
            plot.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            plot.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            plot.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            plot.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            plot.heightAnchor.constraint(equalTo: frameLayoutGuide.heightAnchor),
            plot.widthAnchor.constraint(greaterThanOrEqualTo: frameLayoutGuide.widthAnchor),
            minimumPlotWidth,
            fitViewport,
        ])
    }

    required init?(coder: NSCoder) { nil }

    func set(frames: [PoseFrame], heights: [Double?], reps: [LiftRep]) {
        let duration = (frames.last?.time ?? 0) - (frames.first?.time ?? 0)
        // Keep short sets fitted and reserve room for rep labels in longer sets.
        minimumPlotWidth.constant = min(3_200, max(CGFloat(duration) * 32, CGFloat(reps.count) * 44))
        plot.set(frames: frames, heights: heights, reps: reps)
        setContentOffset(.zero, animated: false)
    }

    func setCursor(_ time: Double?) {
        plot.setCursor(time)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer {
            let velocity = panGestureRecognizer.velocity(in: self)
            guard contentSize.width > bounds.width, abs(velocity.x) > abs(velocity.y) else { return false }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}

/// The bar height over the set with each rep's bottom marked, so you can see
/// depth and rhythm at a glance.
private final class LiftFormChartView: UIView {
    private var points: [(time: Double, value: Double)] = []
    private var bottoms: [Double] = []
    private var cursor: Double?
    private let cursorLayer = CALayer()
    private var plotBounds: CGRect { bounds.insetBy(dx: 9, dy: 6) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        cursorLayer.isHidden = true
        layer.addSublayer(cursorLayer)
    }

    required init?(coder: NSCoder) { nil }

    func set(frames: [PoseFrame], heights: [Double?], reps: [LiftRep]) {
        points = zip(frames, heights).compactMap { frame, height in height.map { (frame.time, $0) } }
        bottoms = reps.map(\.bottomTime)
        setNeedsDisplay()
        updateCursor()
    }

    /// Marks the current playback time.
    func setCursor(_ time: Double?) {
        cursor = time
        updateCursor()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateCursor()
    }

    /// The cursor moves independently, so playback doesn't redraw the wide plot.
    private func updateCursor() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let inset = plotBounds
        guard let cursor, let first = points.first?.time, let last = points.last?.time,
              last > first, cursor >= first, cursor <= last, inset.width > 0, inset.height > 0 else {
            cursorLayer.isHidden = true
            return
        }
        let x = inset.minX + CGFloat((cursor - first) / (last - first)) * inset.width
        cursorLayer.backgroundColor = UIColor.label.resolvedColor(with: traitCollection).withAlphaComponent(0.5).cgColor
        cursorLayer.frame = CGRect(x: x - 0.75, y: inset.minY, width: 1.5, height: inset.height)
        cursorLayer.isHidden = false
    }

    override func draw(_ rect: CGRect) {
        guard let first = points.first, let last = points.last, last.time > first.time,
              let low = points.map(\.value).min(), let high = points.map(\.value).max(), high > low else { return }
        let inset = plotBounds
        func x(_ time: Double) -> CGFloat { inset.minX + CGFloat((time - first.time) / (last.time - first.time)) * inset.width }
        func y(_ value: Double) -> CGFloat { inset.maxY - CGFloat((value - low) / (high - low)) * inset.height }

        let grid = UIBezierPath()
        for fraction in [0.0, 0.5, 1.0] {
            let gy = inset.minY + CGFloat(fraction) * inset.height
            grid.move(to: CGPoint(x: inset.minX, y: gy))
            grid.addLine(to: CGPoint(x: inset.maxX, y: gy))
        }
        UIColor.separator.setStroke()
        grid.lineWidth = 1 / max(1, traitCollection.displayScale)
        grid.stroke()

        let line = UIBezierPath()
        for (index, point) in points.enumerated() {
            let p = CGPoint(x: x(point.time), y: y(point.value))
            index == 0 ? line.move(to: p) : line.addLine(to: p)
        }
        Theme.accent.setStroke()
        line.lineWidth = 2.5
        line.lineJoinStyle = .round
        line.stroke()

        for (index, time) in bottoms.enumerated() {
            guard let nearest = points.min(by: { abs($0.time - time) < abs($1.time - time) }) else { continue }
            let center = CGPoint(x: x(nearest.time), y: y(nearest.value))
            Theme.accent.setFill()
            UIBezierPath(ovalIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)).fill()
            let label = "\(index + 1)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: UIColor.secondaryLabel,
            ]
            let size = label.size(withAttributes: attributes)
            label.draw(at: CGPoint(x: center.x - size.width / 2, y: min(bounds.maxY - size.height, center.y + 6)), withAttributes: attributes)
        }
    }
}

// MARK: - Rows

enum LiftFormUI {
    static func card() -> UIStackView {
        let card = UIStackView()
        card.axis = .vertical
        card.spacing = 12
        card.isLayoutMarginsRelativeArrangement = true
        card.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18)
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        return card
    }

    static func sectionTitle(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.accessibilityTraits = .header
        return label
    }

    static func footnote(_ text: String, color: UIColor = .secondaryLabel) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .footnote)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    /// Icon, title and explanation for one check, with an optional trailing note ("Reps 2, 4").
    static func feedbackRow(_ feedback: FormFeedback, lift: LiftKind, note: String? = nil) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: feedback.level.symbol))
        icon.tintColor = feedback.level.color
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        let title = UILabel()
        title.text = feedback.title
        title.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        let titleRow = UIStackView(arrangedSubviews: [title])
        titleRow.spacing = 8
        titleRow.alignment = .firstBaseline
        if let note {
            let badge = UILabel()
            badge.text = note
            badge.font = .preferredFont(forTextStyle: .caption1).withWeight(.medium)
            badge.textColor = .secondaryLabel
            badge.setContentHuggingPriority(.required, for: .horizontal)
            badge.setContentCompressionResistancePriority(.required, for: .horizontal)
            titleRow.addArrangedSubview(badge)
        }
        let detail = footnote(feedback.detail(for: lift))
        let text = UIStackView(arrangedSubviews: [titleRow, detail])
        text.axis = .vertical
        text.spacing = 2
        let row = UIStackView(arrangedSubviews: [icon, text])
        row.spacing = 12
        row.alignment = .firstBaseline
        row.isAccessibilityElement = true
        row.accessibilityLabel = [feedback.title, note, feedback.detail(for: lift)].compactMap { $0 }.joined(separator: ". ")
        return row
    }
}
