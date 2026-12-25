import UIKit

/// A badge the server awarded since the last congratulation (`badges:pendingCelebrations`).
struct EarnedBadge: Decodable, Equatable {
    var id: String
    var name: String
    var description: String
    var category: String
    var icon: String
    /// Set for plate milestones ("bench", "squat", "deadlift", "overhead_press").
    var lift: String?
    var target: Double
    var earnedAt: Double
}

/// A badge's icon. Plate milestones show the lift's own pictogram (the same
/// figures exercises use); every other badge uses its SF Symbol from the server.
enum BadgeIcon {
    /// `side` sizes the lift pictograms, which are large vector assets; symbols keep their own size.
    static func image(symbol: String, lift: String?, side: CGFloat) -> UIImage? {
        if let name = liftAsset(lift), let asset = UIImage(named: name) {
            let size = CGSize(width: side, height: side)
            return UIGraphicsImageRenderer(size: size).image { _ in asset.draw(in: CGRect(origin: .zero, size: size)) }
                .withRenderingMode(.alwaysTemplate)
        }
        return UIImage(systemName: symbol)
    }

    private static func liftAsset(_ lift: String?) -> String? {
        switch lift {
        case "squat": "ExerciseIcons/squat"
        case "deadlift": "ExerciseIcons/deadlift"
        case "bench": "ExerciseIcons/benchpress"
        case "overhead_press": "ExerciseIcons/overheadpress"
        default: nil
        }
    }
}

/// The congratulation moment: after a workout is saved (or when Badges finds
/// something new), newly earned badges take over the screen once. Plate
/// milestones load a barbell plate by plate; other badges strike a medal.
@MainActor
enum BadgeCelebration {
    private static var presented: BadgeCelebrationView?
    private static var pendingTask: Task<Void, Never>?

    /// Asks the server for uncelebrated badges and shows them over `window`.
    /// Finishing a workout can still be syncing, so it looks a few times.
    static func showPending(store: GymStore, in window: UIWindow?, delay: TimeInterval = 0, attempts: Int = 1) {
        guard let window, presented == nil else { return }
        pendingTask?.cancel()
        pendingTask = Task { [weak window] in
            var wait = delay
            for _ in 0..<max(1, attempts) {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                if Task.isCancelled { return }
                let badges: [EarnedBadge] = (try? await store.featureQuery("badges:pendingCelebrations")) ?? []
                if !badges.isEmpty, let window {
                    present(badges, in: window) {
                        Task {
                            let _: Cleared? = try? await store.featureMutation(
                                "badges:markCelebrated", args: ["badgeIds": badges.map(\.id)])
                        }
                    }
                    return
                }
                wait = 1.6
            }
        }
    }

    private struct Cleared: Decodable { var cleared: Int }

    #if DEBUG
    /// `-FastGymBadgeDemo <bench_225|deadlift_585|ohp_95|streak_7|multi>` plays the
    /// celebration with sample badges, without touching the account.
    static func runLaunchDemoIfRequested(in window: UIWindow) {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-FastGymBadgeDemo") else { return }
        let key = args.indices.contains(index + 1) ? args[index + 1] : "bench_225"
        let now = Date().timeIntervalSince1970 * 1000
        func lift(_ lift: String, _ label: String, _ lb: Double, _ plates: String) -> EarnedBadge {
            EarnedBadge(id: "\(lift)_\(Int(lb))", name: "\(label) \(Int(lb))", description: "\(label) \(Int(lb)) lb (\(plates)) for a rep.",
                        category: "strength", icon: "figure.strengthtraining.traditional", lift: lift, target: lb, earnedAt: now)
        }
        let streak = EarnedBadge(id: "streak_7", name: "Week streak", description: "Reach a 7-day workout streak.",
                                 category: "consistency", icon: "calendar.badge.checkmark", lift: nil, target: 7, earnedAt: now)
        let badges: [EarnedBadge] = switch key {
        case "deadlift_585": [lift("deadlift", "Deadlift", 585, "6 plates")]
        case "ohp_95": [lift("overhead_press", "Overhead press", 95, "bar + 25s")]
        case "streak_7": [streak]
        case "multi": [lift("bench", "Bench", 225, "2 plates"), lift("bench", "Bench", 185, "1 plate + 25s"), streak,
                       EarnedBadge(id: "sets_500", name: "Five hundred sets", description: "", category: "volume", icon: "square.stack.3d.up", lift: nil, target: 500, earnedAt: now)]
        default: [lift("bench", "Bench", 225, "2 plates")]
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { present(badges, in: window) }
    }
    #endif

    /// Shows the celebration for `badges` (newest first). Strength milestones
    /// lead, since a loaded bar is the most fun thing to watch.
    static func present(_ badges: [EarnedBadge], in window: UIWindow, onDismiss: @escaping () -> Void = {}) {
        guard presented == nil, !badges.isEmpty else { return }
        let ordered = badges.sorted { lhs, rhs in
            let l = lhs.lift != nil ? 2 : (lhs.category == "strength" ? 1 : 0)
            let r = rhs.lift != nil ? 2 : (rhs.category == "strength" ? 1 : 0)
            if l != r { return l > r }
            return lhs.target > rhs.target
        }
        let view = BadgeCelebrationView(hero: ordered[0], others: Array(ordered.dropFirst()))
        view.frame = window.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.onDismiss = {
            presented = nil
            onDismiss()
        }
        window.addSubview(view)
        presented = view
        view.play()
    }
}

// MARK: - Overlay

final class BadgeCelebrationView: UIView {
    var onDismiss: (() -> Void)?

    private let hero: EarnedBadge
    private let others: [EarnedBadge]
    private let backdrop = UIVisualEffectView(effect: nil)
    private let dim = UIView()
    private let confetti = CAEmitterLayer()
    private let illustration: UIView & CelebrationIllustration
    private let eyebrow = UILabel()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let othersStack = UIStackView()
    private let button = UIButton(type: .system)
    private var dismissing = false
    /// After the intro beat; backdrop taps dismiss even if BlurReveal never lands.
    private var canDismiss = false

    init(hero: EarnedBadge, others: [EarnedBadge]) {
        self.hero = hero
        self.others = others
        if let lift = hero.lift {
            illustration = BarbellLoadView(weightLb: hero.target, lift: lift)
        } else {
            illustration = MedalStrikeView(symbol: hero.icon)
        }
        super.init(frame: .zero)
        build()
    }

    required init?(coder: NSCoder) { nil }

    private func build() {
        accessibilityViewIsModal = true

        backdrop.frame = bounds
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(backdrop)
        dim.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor.black.withAlphaComponent(0.35) : UIColor.white.withAlphaComponent(0.15) }
        dim.alpha = 0
        dim.frame = bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(dim)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(backdropTapped(_:))))

        eyebrow.text = (others.isEmpty ? AppLanguage.text("Badge unlocked") : String(format: AppLanguage.text("%d badges unlocked"), others.count + 1)).uppercased()
        eyebrow.font = UIFont.roundedDigits(13, .bold)
        eyebrow.textColor = Theme.accent
        eyebrow.textAlignment = .center
        eyebrow.adjustsFontForContentSizeCategory = true

        titleLabel.text = hero.name
        titleLabel.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .roundedDigits(36, .bold), maximumPointSize: 46)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7

        detailLabel.text = hero.description
        detailLabel.font = .preferredFont(forTextStyle: .body)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0

        othersStack.axis = .vertical
        othersStack.alignment = .center
        othersStack.spacing = 8
        if !others.isEmpty {
            let shown = others.prefix(4)
            var row = UIStackView()
            for (index, badge) in shown.enumerated() {
                if index % 2 == 0 {
                    row = UIStackView()
                    row.spacing = 8
                    othersStack.addArrangedSubview(row)
                }
                row.addArrangedSubview(BadgeChip(symbol: badge.icon, lift: badge.lift, text: badge.name))
            }
            if others.count > shown.count {
                othersStack.addArrangedSubview(BadgeChip(symbol: "plus", lift: nil, text: String(format: AppLanguage.text("%d more in Badges"), others.count - shown.count)))
            }
        }

        if #available(iOS 26.0, *) {
            var config = UIButton.Configuration.prominentGlass()
            config.title = AppLanguage.text("Nice!")
            config.baseBackgroundColor = Theme.accent
            config.buttonSize = .large
            config.cornerStyle = .capsule
            button.configuration = config
        } else {
            var config = UIButton.Configuration.filled()
            config.title = AppLanguage.text("Nice!")
            config.baseBackgroundColor = Theme.accent
            config.buttonSize = .large
            config.cornerStyle = .capsule
            button.configuration = config
        }
        button.addAction(UIAction { [weak self] _ in self?.dismiss() }, for: .primaryActionTriggered)

        illustration.translatesAutoresizingMaskIntoConstraints = false
        let text = UIStackView(arrangedSubviews: [eyebrow, titleLabel, detailLabel])
        text.axis = .vertical
        text.spacing = 6
        text.setCustomSpacing(4, after: eyebrow)
        let content = UIStackView(arrangedSubviews: [illustration, text, othersStack])
        content.axis = .vertical
        content.alignment = .fill
        content.spacing = 28
        content.setCustomSpacing(22, after: text)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)

        // Prefer keeping the CTA on screen over a rigid vertical center when
        // Dynamic Type / multi-badge stacks run tall.
        let centerY = content.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -36)
        centerY.priority = .defaultHigh
        NSLayoutConstraint.activate([
            illustration.heightAnchor.constraint(equalToConstant: 170),
            content.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 28),
            content.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -28),
            centerY,
            content.topAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.topAnchor, constant: 12),
            button.topAnchor.constraint(greaterThanOrEqualTo: content.bottomAnchor, constant: 20),
            button.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 28),
            button.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -28),
            button.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -16),
        ])

        for view in [eyebrow, titleLabel, detailLabel, othersStack, button] { view.alpha = 0 }
        illustration.alpha = 0
    }

    func play() {
        layoutIfNeeded()
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: 0.35) {
            self.backdrop.effect = UIBlurEffect(style: .systemThinMaterial)
            self.dim.alpha = 1
        }
        UIView.animate(withDuration: 0.25, delay: 0.1) { self.illustration.alpha = 1 }
        illustration.animateIn(reduceMotion: reduceMotion)

        let textDelay = reduceMotion ? 0.15 : illustration.climaxDelay
        BlurReveal.stagger([eyebrow, titleLabel, detailLabel, othersStack, button], delay: textDelay, interval: 0.07)
        DispatchQueue.main.asyncAfter(deadline: .now() + textDelay) { [weak self] in
            guard let self, !self.dismissing else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if !reduceMotion { self.burstConfetti() }
            UIAccessibility.post(notification: .screenChanged, argument: "\(self.eyebrow.text ?? ""). \(self.hero.name). \(self.hero.description)")
        }
        // Dim lands immediately; if the stagger never finishes, don't leave a
        // dead full-window veil that ignores taps forever.
        let readyAfter = max(0.85, textDelay + 0.4)
        DispatchQueue.main.asyncAfter(deadline: .now() + readyAfter) { [weak self] in
            guard let self, !self.dismissing else { return }
            self.canDismiss = true
            self.ensureContentVisible()
        }
    }

    /// Forces labels / CTA on screen if BlurReveal was interrupted.
    private func ensureContentVisible() {
        for view in [eyebrow, titleLabel, detailLabel, othersStack, button, illustration] as [UIView] {
            view.layer.removeAllAnimations()
            view.alpha = 1
            view.transform = .identity
        }
    }

    @objc private func backdropTapped(_ gesture: UITapGestureRecognizer) {
        // Only after the intro beat, so a stray tap doesn't skip the reveal.
        guard canDismiss else { return }
        dismiss()
    }

    private func dismiss() {
        guard !dismissing else { return }
        dismissing = true
        canDismiss = false
        confetti.birthRate = 0
        UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseIn]) {
            self.alpha = 0
            self.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
        } completion: { _ in
            self.removeFromSuperview()
            self.onDismiss?()
        }
    }

    private func burstConfetti() {
        confetti.frame = bounds
        confetti.emitterPosition = CGPoint(x: bounds.midX, y: -12)
        confetti.emitterShape = .line
        confetti.emitterSize = CGSize(width: bounds.width, height: 1)
        confetti.renderMode = .oldestLast
        let colors = (0..<3).map { ThousandClubStyle.liftColor($0).resolvedColor(with: traitCollection) } + [UIColor.systemYellow, UIColor.white]
        confetti.emitterCells = colors.flatMap { color in
            [Self.confettiCell(color: color, image: Self.confettiImage(size: CGSize(width: 9, height: 5))),
             Self.confettiCell(color: color, image: Self.confettiImage(size: CGSize(width: 6, height: 6), round: true))]
        }
        confetti.beginTime = CACurrentMediaTime()
        layer.insertSublayer(confetti, above: dim.layer)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in self?.confetti.birthRate = 0 }
    }

    private static func confettiCell(color: UIColor, image: CGImage?) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = image
        cell.color = color.cgColor
        cell.birthRate = 9
        cell.lifetime = 5
        cell.velocity = 210
        cell.velocityRange = 90
        cell.yAcceleration = 160
        cell.emissionLongitude = .pi
        cell.emissionRange = .pi / 5
        cell.spin = 3
        cell.spinRange = 5
        cell.scale = 1
        cell.scaleRange = 0.4
        cell.alphaSpeed = -0.15
        return cell
    }

    private static func confettiImage(size: CGSize, round: Bool = false) -> CGImage? {
        UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            let rect = CGRect(origin: .zero, size: size)
            (round ? UIBezierPath(ovalIn: rect) : UIBezierPath(roundedRect: rect, cornerRadius: 1.2)).fill()
        }.cgImage
    }
}

/// A small glass capsule naming another badge earned at the same time.
private final class BadgeChip: UIView {
    init(symbol: String, lift: String?, text: String) {
        super.init(frame: .zero)
        let effect: UIVisualEffect
        if #available(iOS 26.0, *) {
            effect = UIGlassEffect(style: .regular)
        } else {
            effect = UIBlurEffect(style: .systemUltraThinMaterial)
        }
        let glass = UIVisualEffectView(effect: effect)
        glass.layer.cornerRadius = 16
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)

        let icon = UIImageView(image: BadgeIcon.image(symbol: symbol, lift: lift, side: 17) ?? UIImage(systemName: "rosette"))
        icon.tintColor = Theme.accent
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        label.adjustsFontForContentSizeCategory = true
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = 6
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        glass.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: 7),
            row.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -7),
            row.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -12),
        ])
        isAccessibilityElement = true
        accessibilityLabel = text
    }

    required init?(coder: NSCoder) { nil }
}

// MARK: - Illustrations

@MainActor
protocol CelebrationIllustration: AnyObject {
    /// Seconds until the illustration's big moment; the text follows it.
    var climaxDelay: TimeInterval { get }
    func animateIn(reduceMotion: Bool)
}

/// A barbell that loads itself: plates slide onto both sleeves in pairs while
/// the weight under it counts up, then the bar pops up off the floor.
final class BarbellLoadView: UIView, CelebrationIllustration {
    /// Standard plate sizes, heaviest first, and their drawn height and thickness.
    private static let plateSpecs: [(lb: Double, height: CGFloat, width: CGFloat, tone: Int)] = [
        (45, 128, 15, 0), (35, 112, 13, 1), (25, 94, 12, 1), (10, 68, 9, 2), (5, 52, 7, 2), (2.5, 40, 6, 2),
    ]
    static let barLb: Double = 45

    private let weightLb: Double
    private let plan: [Double]
    private let barLayer = CAGradientLayer()
    private let sleeves = [CAGradientLayer(), CAGradientLayer()]
    private let collars = [CALayer(), CALayer()]
    private let shadow = CALayer()
    private var plates: [(left: UIView, right: UIView, lb: Double)] = []
    private let weightLabel = UILabel()
    private let rig = UIView()

    var climaxDelay: TimeInterval { 0.35 + Double(plan.count) * 0.17 + 0.25 }

    init(weightLb: Double, lift: String) {
        self.weightLb = weightLb
        self.plan = Self.platesPerSide(for: weightLb)
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = "\(Int(weightLb)) lb on the bar"

        addSubview(rig)
        shadow.backgroundColor = UIColor.label.withAlphaComponent(0.12).cgColor
        layer.insertSublayer(shadow, at: 0)
        barLayer.colors = [UIColor.systemGray3.cgColor, UIColor.systemGray.cgColor, UIColor.systemGray3.cgColor]
        rig.layer.addSublayer(barLayer)
        for sleeve in sleeves {
            sleeve.colors = [UIColor.systemGray2.cgColor, UIColor.systemGray4.cgColor, UIColor.systemGray2.cgColor]
            sleeve.cornerRadius = 2
            rig.layer.addSublayer(sleeve)
        }
        for collar in collars {
            collar.backgroundColor = UIColor.systemGray.cgColor
            collar.cornerRadius = 2
            rig.layer.addSublayer(collar)
        }
        for lb in plan {
            plates.append((makePlate(lb), makePlate(lb), lb))
        }

        weightLabel.font = .roundedDigits(17, .bold)
        weightLabel.textColor = .secondaryLabel
        weightLabel.textAlignment = .center
        weightLabel.text = "\(Int(Self.barLb)) lb"
        addSubview(weightLabel)
    }

    required init?(coder: NSCoder) { nil }

    /// Plates for one side, heaviest first, e.g. 225 → [45, 45]; 185 → [45, 25].
    static func platesPerSide(for total: Double) -> [Double] {
        BarbellPlates.perSide(total: total, bar: barLb, sizes: plateSpecs.map(\.lb))
    }

    private func makePlate(_ lb: Double) -> UIView {
        let spec = Self.plateSpecs.first { $0.lb == lb } ?? Self.plateSpecs[0]
        let plate = UIView()
        plate.bounds = CGRect(x: 0, y: 0, width: spec.width, height: spec.height)
        plate.backgroundColor = ThousandClubStyle.liftColor(spec.tone)
        plate.layer.cornerRadius = min(5, spec.width / 2.4)
        plate.layer.cornerCurve = .continuous
        // A lighter rim along the face reads as a rubber bumper edge.
        let rim = CAGradientLayer()
        rim.colors = [UIColor.white.withAlphaComponent(0.32).cgColor, UIColor.white.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.18).cgColor]
        rim.startPoint = CGPoint(x: 0, y: 0.5)
        rim.endPoint = CGPoint(x: 1, y: 0.5)
        rim.frame = plate.bounds
        rim.cornerRadius = plate.layer.cornerRadius
        plate.layer.addSublayer(rim)
        rig.addSubview(plate)
        return plate
    }

    private var plateSlots: [(left: CGPoint, right: CGPoint)] = []

    override func layoutSubviews() {
        super.layoutSubviews()
        let barY = bounds.midY - 22
        let width = min(bounds.width, 340)
        let left = bounds.midX - width / 2
        rig.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        barLayer.frame = CGRect(x: left + 46, y: barY - 3, width: width - 92, height: 6)
        barLayer.cornerRadius = 3
        let grip: CGFloat = 70
        let sleeveLength = width / 2 - grip - 8
        sleeves[0].frame = CGRect(x: bounds.midX - grip - sleeveLength, y: barY - 5, width: sleeveLength, height: 10)
        sleeves[1].frame = CGRect(x: bounds.midX + grip, y: barY - 5, width: sleeveLength, height: 10)
        collars[0].frame = CGRect(x: bounds.midX - grip - 6, y: barY - 9, width: 6, height: 18)
        collars[1].frame = CGRect(x: bounds.midX + grip, y: barY - 9, width: 6, height: 18)
        shadow.frame = CGRect(x: bounds.midX - width * 0.38, y: barY + 68, width: width * 0.76, height: 5)
        shadow.cornerRadius = 2.5
        CATransaction.commit()

        var leftEdge = bounds.midX - grip - 6 - 2
        var rightEdge = bounds.midX + grip + 6 + 2
        plateSlots = []
        for pair in plates {
            let w = pair.left.bounds.width
            let leftCenter = CGPoint(x: leftEdge - w / 2, y: barY)
            let rightCenter = CGPoint(x: rightEdge + w / 2, y: barY)
            plateSlots.append((leftCenter, rightCenter))
            if !animating {
                pair.left.center = leftCenter
                pair.right.center = rightCenter
            }
            leftEdge -= w + 2
            rightEdge += w + 2
        }
        weightLabel.frame = CGRect(x: 0, y: bounds.maxY - 20, width: bounds.width, height: 22)
    }

    private var animating = false

    func animateIn(reduceMotion: Bool) {
        layoutIfNeeded()
        guard !reduceMotion else {
            weightLabel.text = "\(Int(weightLb)) lb"
            return
        }
        animating = true
        let tick = UIImpactFeedbackGenerator(style: .rigid)
        tick.prepare()
        for pair in plates {
            pair.left.alpha = 0
            pair.right.alpha = 0
            pair.left.transform = CGAffineTransform(translationX: -70, y: 0)
            pair.right.transform = CGAffineTransform(translationX: 70, y: 0)
        }
        var loaded = Self.barLb
        for (index, pair) in plates.enumerated() {
            let delay = 0.35 + Double(index) * 0.17
            UIView.animate(withDuration: 0.42, delay: delay, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.4) {
                pair.left.alpha = 1
                pair.right.alpha = 1
                pair.left.transform = .identity
                pair.right.transform = .identity
            }
            loaded += pair.lb * 2
            let shown = loaded
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.16) { [weak self] in
                guard let self else { return }
                tick.impactOccurred(intensity: 0.7)
                UIView.transition(with: self.weightLabel, duration: 0.18, options: .transitionCrossDissolve) {
                    self.weightLabel.text = "\(Int(shown)) lb"
                }
            }
        }
        // The lift: the loaded bar pops up and settles, its shadow shrinking under it.
        DispatchQueue.main.asyncAfter(deadline: .now() + climaxDelay - 0.1) { [weak self] in
            guard let self else { return }
            self.animating = false
            self.weightLabel.textColor = Theme.accent
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
                self.rig.transform = CGAffineTransform(translationX: 0, y: -16)
            } completion: { _ in
                UIView.animate(withDuration: 0.6, delay: 0, usingSpringWithDamping: 0.45, initialSpringVelocity: 0) {
                    self.rig.transform = CGAffineTransform(translationX: 0, y: -6)
                }
            }
            let squash = CABasicAnimation(keyPath: "transform.scale.x")
            squash.fromValue = 1
            squash.toValue = 0.82
            squash.duration = 0.22
            squash.fillMode = .forwards
            squash.isRemovedOnCompletion = false
            self.shadow.add(squash, forKey: "lift")
        }
    }
}

/// A medal that strikes in: the disc springs up, its ring draws itself, the
/// symbol pops, and a highlight sweeps across the face.
final class MedalStrikeView: UIView, CelebrationIllustration {
    private let disc = UIView()
    private let fill = CAGradientLayer()
    private let ring = CAShapeLayer()
    private let shine = CAGradientLayer()
    private let symbolView = UIImageView()
    private let rays = CAReplicatorLayer()

    var climaxDelay: TimeInterval { 0.55 }

    init(symbol: String) {
        super.init(frame: .zero)
        isAccessibilityElement = false

        let ray = CALayer()
        ray.backgroundColor = Theme.accent.withAlphaComponent(0.35).cgColor
        ray.bounds = CGRect(x: 0, y: 0, width: 3, height: 14)
        ray.cornerRadius = 1.5
        rays.addSublayer(ray)
        rays.instanceCount = 16
        rays.instanceTransform = CATransform3DMakeRotation(.pi * 2 / 16, 0, 0, 1)
        layer.addSublayer(rays)

        fill.colors = [ThousandClubStyle.liftColor(1).cgColor, ThousandClubStyle.liftColor(0).cgColor]
        fill.startPoint = CGPoint(x: 0.2, y: 0)
        fill.endPoint = CGPoint(x: 0.8, y: 1)
        disc.layer.addSublayer(fill)
        ring.fillColor = UIColor.clear.cgColor
        ring.strokeColor = UIColor.white.withAlphaComponent(0.85).cgColor
        ring.lineWidth = 3
        ring.lineCap = .round
        disc.layer.addSublayer(ring)
        shine.colors = [UIColor.white.withAlphaComponent(0).cgColor, UIColor.white.withAlphaComponent(0.45).cgColor, UIColor.white.withAlphaComponent(0).cgColor]
        shine.startPoint = CGPoint(x: 0, y: 0.3)
        shine.endPoint = CGPoint(x: 1, y: 0.7)
        shine.locations = [0.35, 0.5, 0.65]
        disc.layer.addSublayer(shine)
        disc.clipsToBounds = true
        addSubview(disc)

        symbolView.image = UIImage(systemName: symbol) ?? UIImage(systemName: "rosette")
        symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 50, weight: .bold)
        symbolView.tintColor = .white
        symbolView.contentMode = .center
        addSubview(symbolView)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size: CGFloat = min(140, bounds.height - 16)
        disc.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        disc.center = CGPoint(x: bounds.midX, y: bounds.midY)
        disc.layer.cornerRadius = size / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.frame = disc.bounds
        shine.frame = disc.bounds.insetBy(dx: -size * 0.5, dy: 0)
        ring.path = UIBezierPath(ovalIn: disc.bounds.insetBy(dx: 9, dy: 9)).cgPath
        rays.frame = bounds
        rays.instanceTransform = CATransform3DMakeRotation(.pi * 2 / 16, 0, 0, 1)
        if let ray = rays.sublayers?.first {
            ray.position = CGPoint(x: bounds.midX, y: bounds.midY - size / 2 - 16)
        }
        // Rotate instances around the disc centre.
        rays.bounds = bounds
        rays.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
        symbolView.frame = disc.frame
    }

    func animateIn(reduceMotion: Bool) {
        layoutIfNeeded()
        guard !reduceMotion else { return }
        disc.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
        symbolView.transform = CGAffineTransform(scaleX: 0.2, y: 0.2)
        symbolView.alpha = 0
        rays.opacity = 0
        UIView.animate(withDuration: 0.6, delay: 0.1, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.6) {
            self.disc.transform = .identity
        }
        UIView.animate(withDuration: 0.5, delay: 0.4, usingSpringWithDamping: 0.5, initialSpringVelocity: 0.8) {
            self.symbolView.transform = .identity
            self.symbolView.alpha = 1
        }

        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.duration = 0.6
        draw.beginTime = CACurrentMediaTime() + 0.2
        draw.fillMode = .backwards
        draw.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(draw, forKey: "draw")

        let sweep = CABasicAnimation(keyPath: "transform.translation.x")
        sweep.fromValue = -disc.bounds.width * 1.2
        sweep.toValue = disc.bounds.width * 1.2
        sweep.duration = 0.9
        sweep.beginTime = CACurrentMediaTime() + 0.75
        sweep.fillMode = .both
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sweep.isRemovedOnCompletion = false
        shine.add(sweep, forKey: "sweep")

        let flare = CAKeyframeAnimation(keyPath: "opacity")
        flare.values = [0, 1, 0.6]
        flare.keyTimes = [0, 0.3, 1]
        flare.duration = 0.9
        flare.beginTime = CACurrentMediaTime() + 0.5
        flare.fillMode = .both
        flare.isRemovedOnCompletion = false
        rays.add(flare, forKey: "flare")
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = Double.pi / 8
        spin.duration = 2.4
        spin.beginTime = CACurrentMediaTime() + 0.5
        spin.fillMode = .both
        spin.isRemovedOnCompletion = false
        rays.add(spin, forKey: "spin")
    }
}

/// A badge drawn as a small spun-metal medallion in its category's color.
/// Locked badges are a flat gray disc. Used on the Profile card and the Badges screen.
final class BadgeMedallion: UIView {
    private let face = UIView()
    /// Brushed metal: a conic sweep of light and dark bands, which turns with the tilt.
    private let brushed = CAGradientLayer()
    /// The dome: a soft highlight up top, shade at the bottom.
    private let dome = CAGradientLayer()
    private let rim = CAShapeLayer()
    private let icon = UIImageView()
    private var category = ""
    private var earned = true
    private var lightAngle: CGFloat = -.pi / 4

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 2)
        layer.shadowRadius = 3
        face.clipsToBounds = true
        face.layer.cornerCurve = .circular
        brushed.type = .conic
        brushed.startPoint = CGPoint(x: 0.5, y: 0.5)
        dome.startPoint = CGPoint(x: 0.5, y: 0)
        dome.endPoint = CGPoint(x: 0.5, y: 1)
        dome.locations = [0, 0.45, 1]
        rim.fillColor = nil
        rim.lineWidth = 1.5
        face.layer.addSublayer(brushed)
        face.layer.addSublayer(dome)
        face.layer.addSublayer(rim)
        icon.contentMode = .scaleAspectFit
        // Stamped into the metal: a thin highlight on the lower edge of each line.
        icon.layer.shadowColor = UIColor.white.cgColor
        icon.layer.shadowOffset = CGSize(width: 0, height: 0.8)
        icon.layer.shadowRadius = 0
        addSubview(face)
        face.addSubview(icon)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: BadgeMedallion, _) in
            view.applyColor()
        }
    }

    required init?(coder: NSCoder) { nil }

    func configure(category: String, symbol: String, lift: String?, earned: Bool) {
        self.category = category
        self.earned = earned
        icon.image = BadgeIcon.image(symbol: symbol, lift: lift, side: 48) ?? UIImage(systemName: "star.fill")
        applyColor()
        setNeedsLayout()
    }

    static func tint(for category: String) -> UIColor {
        switch category {
        case "milestones": return .systemPink
        case "strength": return .systemIndigo
        case "consistency": return .systemTeal
        case "volume": return .systemOrange
        default: return .systemPurple
        }
    }

    private func applyColor() {
        let traits = traitCollection
        let dark = traits.userInterfaceStyle == .dark
        brushed.isHidden = !earned
        dome.isHidden = !earned
        rim.isHidden = !earned
        icon.layer.shadowOpacity = earned ? (dark ? 0.35 : 0.7) : 0
        layer.shadowOpacity = earned ? (dark ? 0.4 : 0.18) : 0
        guard earned else {
            face.backgroundColor = .tertiarySystemFill
            icon.tintColor = .tertiaryLabel
            return
        }
        face.backgroundColor = nil
        let base = Self.tint(for: category).resolvedColor(with: traits)
        let shine = base.blended(with: .white, amount: 0.72)
        let mid = base.blended(with: .white, amount: dark ? 0.18 : 0.32)
        let shadow = base.blended(with: .black, amount: dark ? 0.45 : 0.28)
        // Two bright and two dark bands around the dial, like light on spun metal.
        brushed.colors = [mid, shine, mid, shadow, mid, shine, mid, shadow, mid].map(\.cgColor)
        brushed.locations = [0, 0.1, 0.22, 0.36, 0.5, 0.6, 0.72, 0.86, 1]
        dome.colors = [UIColor.white.withAlphaComponent(dark ? 0.18 : 0.35).cgColor,
                       UIColor.white.withAlphaComponent(0).cgColor,
                       UIColor.black.withAlphaComponent(dark ? 0.25 : 0.12).cgColor]
        rim.strokeColor = UIColor.white.withAlphaComponent(dark ? 0.35 : 0.6).cgColor
        icon.tintColor = base.blended(with: .black, amount: dark ? 0.55 : 0.45)
    }

    /// Turns the reflections with the tilt; x and y run from -1 to 1.
    func catchLight(x: CGFloat, y: CGFloat) {
        lightAngle = -.pi / 4 + x * .pi * 0.5 + y * .pi * 0.2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        brushed.endPoint = CGPoint(x: 0.5 + cos(lightAngle) * 0.5, y: 0.5 + sin(lightAngle) * 0.5)
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        face.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        face.layer.cornerRadius = side / 2
        layer.shadowPath = UIBezierPath(ovalIn: face.frame).cgPath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        brushed.frame = face.bounds
        dome.frame = face.bounds
        rim.frame = face.bounds
        rim.path = UIBezierPath(ovalIn: face.bounds.insetBy(dx: 0.75, dy: 0.75)).cgPath
        brushed.endPoint = CGPoint(x: 0.5 + cos(lightAngle) * 0.5, y: 0.5 + sin(lightAngle) * 0.5)
        CATransaction.commit()
        let iconSide = (side * 0.5).rounded()
        icon.frame = CGRect(x: (side - iconSide) / 2, y: (side - iconSide) / 2, width: iconSide, height: iconSide)
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: side * 0.38, weight: .bold)
    }
}

private extension UIColor {
    /// Blends toward `other` by `amount` (0 keeps this color, 1 is `other`).
    func blended(with other: UIColor, amount: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount,
                       blue: b1 + (b2 - b1) * amount, alpha: a1 + (a2 - a1) * amount)
    }
}
