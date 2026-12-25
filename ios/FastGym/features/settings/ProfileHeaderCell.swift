import CoreMotion
import UIKit

/// The member card at the top of Profile: a clean surface card with your
/// photo, name and three numbers. It leans under your finger and with the
/// phone, and flips over to your latest badges. Both faces share a frame so
/// the card flips without moving the rows below.
final class ProfileHeaderCell: UITableViewCell {
    private let tiltView = UIView()
    private let shadowView = UIView()
    /// The flip rotates `card` inside this plain host, so the turning card is
    /// flattened here instead of slicing through `shadowView` in 3D (that
    /// intersection hid half the card behind the shadow mid-flip).
    private let flipHost = UIView()
    private let card = UIView()
    private let front = UIView()
    private let back = UIView()
    /// A soft light that moves with the tilt, under the text so values stay readable.
    private let frontSheen = ProfileCardSheen()
    private let backSheen = ProfileCardSheen()
    private var sheens: [ProfileCardSheen] { [frontSheen, backSheen] }

    // Front
    private let photo = UIButton(type: .custom)
    private let initials = UILabel()
    private let nameLabel = UILabel()
    private let edit = UIButton(type: .system)
    private let statusLabel = profileCardLabel(.footnote, color: .secondaryLabel)
    private let emailLabel = profileCardLabel(.footnote, weight: .medium, color: .secondaryLabel)
    // Same icon, number and caption as the stat tiles on a community profile.
    private let workoutCount = ProfileCardStat(title: "Workouts", symbol: "dumbbell.fill", tint: .systemGreen)
    private let streak = ProfileCardStat(title: "Day streak", symbol: "flame.fill", tint: .systemOrange)
    private let badgeCount = ProfileCardStat(title: "Badges", symbol: "medal.fill", tint: .systemPurple)
    private var frontPieces: [UIView] = []

    // Back
    private let backTitle = UILabel()
    private let backCount = profileCardLabel(.subheadline, weight: .semibold, color: .secondaryLabel)
    private let allBadges = UIButton(type: .system)
    private let badgeGrid = ProfileBadgeGrid()
    private let badgeMessage = profileCardLabel(.subheadline, weight: .medium, color: .secondaryLabel)

    private let flip = UIButton(type: .system)
    private var photoURL: URL?
    private var showsBadges = false
    private var isFlipping = false

    // Tilt, sheen and motion
    private var isPressing = false
    private let motion = CMMotionManager()
    private var isLive = false
    private var smoothedGravity = CGPoint.zero

    var onPhoto: () -> Void = {}
    var onEditName: () -> Void = {}
    private static let maximumCardWidth: CGFloat = 440
    private static let cornerRadius: CGFloat = 28
    var onFlip: (Bool) -> Void = { _ in }
    var onOpenBadges: () -> Void = {}

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        // The card floats on the page: no grouped-cell panel behind it.
        backgroundConfiguration = .clear()
        isAccessibilityElement = false
        contentView.isAccessibilityElement = false

        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = Self.cornerRadius
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        front.pin(frontSheen)
        back.pin(backSheen)
        card.pin(front)
        card.pin(back)

        shadowView.isUserInteractionEnabled = false
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowRadius = 18
        shadowView.layer.shadowOffset = CGSize(width: 0, height: 8)
        tiltView.pin(shadowView, insets: .init(top: 8, leading: 10, bottom: 2, trailing: 10))
        tiltView.pin(flipHost)
        flipHost.pin(card)

        buildFront()
        buildBack()

        var flipConfig: UIButton.Configuration
        if #available(iOS 26.0, *) { flipConfig = .glass() } else { flipConfig = .gray() }
        flipConfig.cornerStyle = .capsule
        flipConfig.baseForegroundColor = .label
        flipConfig.imagePadding = 6
        flipConfig.titleLineBreakMode = .byWordWrapping
        flipConfig.contentInsets = .init(top: 8, leading: 14, bottom: 8, trailing: 16)
        flip.configuration = flipConfig
        flip.addAction(UIAction { [weak self] _ in self?.flipCard() }, for: .touchUpInside)
        var editConfig = UIButton.Configuration.filled()
        editConfig.title = AppLanguage.text("Edit profile")
        editConfig.image = UIImage(systemName: "pencil", withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote))
        editConfig.cornerStyle = .capsule
        editConfig.baseBackgroundColor = .label
        editConfig.baseForegroundColor = .systemBackground
        editConfig.imagePadding = 6
        editConfig.titleLineBreakMode = .byWordWrapping
        editConfig.contentInsets = .init(top: 10, leading: 14, bottom: 10, trailing: 14)
        editConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
            return attributes
        }
        edit.configuration = editConfig
        edit.menu = UIMenu(children: [
            UIAction(title: AppLanguage.text("Edit display name"), image: UIImage(systemName: "pencil")) { [weak self] _ in self?.onEditName() },
            UIAction(title: AppLanguage.text("Change profile photo"), image: UIImage(systemName: "photo")) { [weak self] _ in self?.onPhoto() },
        ])
        edit.showsMenuAsPrimaryAction = true

        let actions = UIStackView(arrangedSubviews: [edit, flip])
        actions.alignment = .center
        actions.spacing = 8
        let updateActions: (ProfileHeaderCell) -> Void = { cell in
            actions.axis = cell.traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        }
        updateActions(self)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: ProfileHeaderCell, _) in
            updateActions(cell)
        }
        let footer = UIView()
        footer.addSubview(actions)
        actions.translatesAutoresizingMaskIntoConstraints = false
        let cardRatio = card.heightAnchor.constraint(equalTo: card.widthAnchor, multiplier: 1 / 1.9)
        cardRatio.priority = .defaultHigh
        NSLayoutConstraint.activate([
            edit.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            edit.widthAnchor.constraint(lessThanOrEqualTo: footer.widthAnchor),
            flip.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            flip.widthAnchor.constraint(lessThanOrEqualTo: footer.widthAnchor),
            actions.topAnchor.constraint(equalTo: footer.topAnchor, constant: 14),
            actions.bottomAnchor.constraint(equalTo: footer.bottomAnchor),
            actions.centerXAnchor.constraint(equalTo: footer.centerXAnchor),
            actions.leadingAnchor.constraint(greaterThanOrEqualTo: footer.leadingAnchor),
            actions.trailingAnchor.constraint(lessThanOrEqualTo: footer.trailingAnchor),
            card.heightAnchor.constraint(greaterThanOrEqualTo: card.widthAnchor, multiplier: 1 / 1.9),
            cardRatio
        ])
        // Full width on a phone; on a wide screen it stays card sized.
        let column = verticalStack([tiltView, footer], spacing: 0)
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        let fill = column.widthAnchor.constraint(equalTo: contentView.widthAnchor)
        fill.priority = .defaultHigh
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            column.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            column.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumCardWidth),
            fill,
        ])

        let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        press.minimumPressDuration = 0.12
        press.allowableMovement = 10
        press.delegate = self
        card.addGestureRecognizer(press)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.delegate = self
        card.addGestureRecognizer(tap)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: ProfileHeaderCell, _) in
            cell.applyColors()
        }
        applyColors()
        showFace()
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Faces

    private func buildFront() {
        photo.backgroundColor = Theme.secondarySurface
        photo.layer.cornerRadius = 32
        photo.layer.cornerCurve = .circular
        photo.clipsToBounds = true
        photo.imageView?.contentMode = .scaleAspectFill
        photo.contentHorizontalAlignment = .fill
        photo.contentVerticalAlignment = .fill
        photo.widthAnchor.constraint(equalToConstant: 64).isActive = true
        photo.heightAnchor.constraint(equalToConstant: 64).isActive = true
        photo.accessibilityLabel = AppLanguage.text("Change profile photo")
        photo.addAction(UIAction { [weak self] _ in self?.onPhoto() }, for: .touchUpInside)
        initials.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .rounded(22, .semibold), maximumPointSize: 26)
        initials.textColor = .secondaryLabel
        initials.textAlignment = .center
        initials.isUserInteractionEnabled = false
        initials.isAccessibilityElement = false
        photo.pin(initials)

        nameLabel.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .rounded(24, .bold), maximumPointSize: 34)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textColor = .label
        nameLabel.numberOfLines = 2
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.75
        nameLabel.accessibilityTraits.insert(.header)
        statusLabel.isHidden = true
        let names = verticalStack([nameLabel, emailLabel, statusLabel], spacing: 2)
        let identity = UIStackView(arrangedSubviews: [photo, names])
        identity.alignment = .center
        identity.spacing = 14

        let stats = UIStackView(arrangedSubviews: [workoutCount, streak, badgeCount])
        stats.distribution = .fillEqually
        stats.spacing = 12

        let spacer = UIView()
        spacer.heightAnchor.constraint(greaterThanOrEqualToConstant: 16).isActive = true
        let content = verticalStack([identity, spacer, stats], spacing: 0)
        front.pin(content, insets: .init(top: 22, leading: 22, bottom: 20, trailing: 22))
        frontPieces = [photo, names, stats]

        let updateLayout: (ProfileHeaderCell) -> Void = { cell in
            let large = cell.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            identity.axis = large ? .vertical : .horizontal
            identity.alignment = large ? .leading : .center
            stats.axis = large ? .vertical : .horizontal
            stats.distribution = large ? .fill : .fillEqually
        }
        updateLayout(self)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: ProfileHeaderCell, _) in
            updateLayout(cell)
        }
    }

    private func buildBack() {
        backTitle.text = AppLanguage.text("Earned badges")
        backTitle.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .rounded(17, .bold), maximumPointSize: 24)
        backTitle.adjustsFontForContentSizeCategory = true
        backTitle.textColor = .label
        backTitle.accessibilityTraits.insert(.header)
        backTitle.numberOfLines = 1
        backTitle.adjustsFontSizeToFitWidth = true
        backTitle.minimumScaleFactor = 0.75
        backCount.numberOfLines = 1
        let title = UIStackView(arrangedSubviews: [backTitle, backCount])
        title.spacing = 6
        title.alignment = .firstBaseline

        var config: UIButton.Configuration
        if #available(iOS 26.0, *) { config = .glass() } else { config = .gray() }
        config.title = AppLanguage.text("All badges")
        config.image = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption1, scale: .small))
        config.imagePlacement = .trailing
        config.imagePadding = 4
        config.cornerStyle = .capsule
        config.baseForegroundColor = .label
        config.contentInsets = .init(top: 7, leading: 12, bottom: 7, trailing: 11)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
            return attributes
        }
        allBadges.configuration = config
        allBadges.addAction(UIAction { [weak self] _ in self?.onOpenBadges() }, for: .touchUpInside)
        allBadges.setContentHuggingPriority(.required, for: .horizontal)
        allBadges.setContentCompressionResistancePriority(.required, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [title, allBadges])
        header.alignment = .center
        header.distribution = .equalSpacing

        badgeMessage.textAlignment = .center
        badgeGrid.pin(badgeMessage, insets: .init(top: 8, leading: 12, bottom: 8, trailing: 12))
        back.pin(verticalStack([header, badgeGrid], spacing: 12), insets: .init(top: 20, leading: 22, bottom: 20, trailing: 22))
    }

    func configure(user: UserProfile?, status: String?, highlights: BadgesResponse?, loading: Bool, showsBadges: Bool) {
        nameLabel.text = user?.displayName ?? AppLanguage.text("Loading…")
        statusLabel.text = status
        statusLabel.isHidden = status == nil
        let canEdit = user != nil && status == nil
        photo.isEnabled = canEdit
        edit.isEnabled = canEdit
        edit.isHidden = user == nil
        flip.isEnabled = canEdit
        allBadges.isEnabled = canEdit
        self.showsBadges = user != nil && showsBadges

        let stats = highlights?.stats
        workoutCount.value = stats?.completedSessions.formatted()
        streak.value = stats?.currentStreakDays.formatted()
        badgeCount.value = highlights.map { "\($0.earnedCount)/\($0.totalCount)" }
        backCount.text = highlights.map { "\($0.earnedCount)/\($0.totalCount)" }

        emailLabel.text = user?.email
        emailLabel.isHidden = (user?.email ?? "").isEmpty
        emailLabel.lineBreakMode = .byTruncatingMiddle
        emailLabel.isAccessibilityElement = false
        nameLabel.accessibilityLabel = [user?.displayName, user?.email].compactMap { $0 }.joined(separator: ", ")

        let earned = (highlights?.badges ?? []).filter(\.earned)
            .sorted { ($0.earnedAt ?? 0) > ($1.earnedAt ?? 0) }
        badgeGrid.badges = Array(earned.prefix(4))
        if !earned.isEmpty {
            badgeMessage.isHidden = true
        } else {
            badgeMessage.isHidden = false
            if highlights != nil {
                badgeMessage.text = AppLanguage.text("No badges earned yet")
            } else {
                badgeMessage.text = AppLanguage.text(loading ? "Loading…" : "Couldn’t load badges")
            }
        }

        showFace()
        initials.text = user.map { ProfileAvatar.initials($0.displayName) }
        let url = user?.photoURL
        guard url != photoURL || photo.image(for: .normal) == nil else { return }
        photoURL = url
        photo.setImage(nil, for: .normal)
        initials.isHidden = false
        guard let url else { return }
        ProfileAvatar.load(url) { [weak self] image in
            guard let self, self.photoURL == url, let image else { return }
            self.photo.setImage(image, for: .normal)
            self.initials.isHidden = true
        }
    }

    /// The card focuses in, then its printed fields build up one by one.
    func playEntrance() {
        guard window != nil else { return }
        let pieces = showsBadges ? [] : frontPieces
        BlurReveal.hide(pieces + [flip])
        dealCard()
        if showsBadges { badgeGrid.popIn(delay: 0.2) }
        sheens.forEach { $0.sweep(delay: 0.2) }
        // Snapshotting the pieces for their blur takes a moment, so it starts
        // once the card is already on its way in rather than holding it back.
        DispatchQueue.main.async {
            BlurReveal.stagger(pieces, delay: 0.1, interval: 0.06)
            self.flip.blurIn(delay: 0.1 + Double(pieces.count) * 0.06)
        }
    }

    /// The blank card lands on the page, tipping flat from a slight lean as it comes into focus.
    private func dealCard() {
        guard !UIAccessibility.isReduceMotionEnabled else {
            tiltView.alpha = 0
            UIView.animate(withDuration: 0.25) { self.tiltView.alpha = 1 }
            return
        }
        var start = CATransform3DIdentity
        start.m34 = -1 / 800
        start = CATransform3DTranslate(start, 0, 18, 0)
        start = CATransform3DRotate(start, 16 * .pi / 180, 1, 0, 0)
        start = CATransform3DScale(start, 0.94, 0.94, 1)
        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: start)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.damping = 16
        spring.stiffness = 170
        spring.mass = 1
        spring.duration = spring.settlingDuration
        spring.fillMode = .backwards
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.3
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.fillMode = .backwards
        tiltView.layer.add(spring, forKey: "deal")
        tiltView.layer.add(fade, forKey: "dealFade")
    }

    // MARK: Flip

    private func flipCard() {
        guard !isFlipping else { return }
        showsBadges.toggle()
        onFlip(showsBadges)
        isFlipping = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7)
        if UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: card, duration: 0.18, options: [.transitionCrossDissolve]) {
                self.showFace()
            } completion: { _ in self.isFlipping = false }
            return
        }
        let direction: CGFloat = showsBadges ? 1 : -1
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / 900
        // First half turns the card edge-on, the faces swap, the second half lands with a little settle.
        UIView.animate(withDuration: 0.17, delay: 0, options: [.curveEaseIn]) {
            self.card.layer.transform = CATransform3DRotate(perspective, direction * .pi / 2, 0, 1, 0)
            self.shadowView.alpha = 0.4
        } completion: { _ in
            self.showFace()
            self.card.layer.transform = CATransform3DRotate(perspective, -direction * .pi / 2, 0, 1, 0)
            if self.showsBadges { self.badgeGrid.popIn(delay: 0.1) }
            self.sheens.forEach { $0.sweep(delay: 0) }
            UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.4,
                           options: [.allowUserInteraction]) {
                self.card.layer.transform = CATransform3DIdentity
                self.shadowView.alpha = 1
            } completion: { _ in self.isFlipping = false }
        }
    }

    private func showFace() {
        front.isHidden = showsBadges
        back.isHidden = !showsBadges
        if showsBadges {
            accessibilityElements = [backTitle, backCount, badgeGrid, badgeMessage, allBadges, edit, flip].filter { !$0.isHidden }
        } else {
            let fields: [UIView] = [nameLabel, statusLabel, photo, workoutCount, streak, badgeCount, edit, flip]
            accessibilityElements = fields.filter { !$0.isHidden }
        }
        var config = flip.configuration ?? .plain()
        config.title = AppLanguage.text(showsBadges ? "Flip to profile" : "Flip to badges")
        config.image = UIImage(systemName: "arrow.trianglehead.2.clockwise.rotate.90",
                               withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote))
            ?? UIImage(systemName: "arrow.trianglehead.clockwise.rotate.90")
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
            return attributes
        }
        flip.configuration = config
    }

    private func applyColors() {
        let dark = traitCollection.userInterfaceStyle == .dark
        shadowView.backgroundColor = .clear
        // A soft lift in Light Mode; Dark Mode cards sit flat on the page.
        shadowView.layer.shadowOpacity = dark ? 0 : 0.07
        sheens.forEach { $0.applyStyle(dark: dark) }
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        backgroundConfiguration = .clear()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        shadowView.layer.shadowPath = UIBezierPath(roundedRect: shadowView.bounds, cornerRadius: Self.cornerRadius).cgPath
    }

    // MARK: Tilt

    override func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Buttons on the card keep their own taps.
        var view = touch.view
        while let current = view, current !== card {
            if current is UIControl { return false }
            view = current.superview
        }
        return true
    }

    @objc private func handleTap() {
        flipCard()
    }

    @objc private func handlePress(_ press: UILongPressGestureRecognizer) {
        let point = press.location(in: card)
        switch press.state {
        case .began:
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            isPressing = true
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            sheens.forEach { $0.showGlare(true) }
            tilt(toward: point, animated: true)
        case .changed:
            tilt(toward: point, animated: false)
        default:
            guard isPressing else { return }
            isPressing = false
            sheens.forEach { $0.showGlare(false) }
            settle()
        }
    }

    /// Leans the card toward the finger, as if pressing one corner of a real card.
    private func tilt(toward point: CGPoint, animated: Bool) {
        guard !isFlipping, card.bounds.width > 0, !UIAccessibility.isReduceMotionEnabled else { return }
        let x = max(-1, min(1, (point.x / card.bounds.width) * 2 - 1))
        let y = max(-1, min(1, (point.y / card.bounds.height) * 2 - 1))
        let transform = Self.tiltTransform(x: x, y: y, degrees: 8)
        let apply = {
            self.tiltView.layer.transform = transform
            self.sheens.forEach { $0.move(x: x, y: y, glare: point) }
            self.badgeGrid.catchLight(x: x, y: y)
        }
        if animated {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction], animations: apply)
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            apply()
            CATransaction.commit()
        }
    }

    private func settle() {
        UIView.animate(withDuration: 0.6, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 0.3,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.tiltView.layer.transform = CATransform3DIdentity
        }
        // Back to wherever the phone's tilt puts the shine (implicit layer animation).
        sheens.forEach { $0.lean(x: smoothedGravity.x, y: smoothedGravity.y) }
        badgeGrid.catchLight(x: smoothedGravity.x, y: smoothedGravity.y)
    }

    private static func tiltTransform(x: CGFloat, y: CGFloat, degrees: CGFloat) -> CATransform3D {
        var transform = CATransform3DIdentity
        transform.m34 = -1 / 800
        let radians = degrees * .pi / 180
        transform = CATransform3DRotate(transform, -y * radians, 1, 0, 0)
        transform = CATransform3DRotate(transform, x * radians, 0, 1, 0)
        return CATransform3DScale(transform, 0.985, 0.985, 1)
    }

    // MARK: Device motion

    /// Profile turns the phone's tilt on while the card is on screen.
    func setLive(_ live: Bool) {
        guard live != isLive else { return }
        isLive = live
        if live, !UIAccessibility.isReduceMotionEnabled {
            guard motion.isDeviceMotionAvailable else { return }
            motion.deviceMotionUpdateInterval = 1 / 30
            motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let data else { return }
                MainActor.assumeIsolated { self?.followMotion(data.gravity) }
            }
        } else {
            motion.stopDeviceMotionUpdates()
        }
    }

    private func followMotion(_ gravity: CMAcceleration) {
        guard !isPressing, !isFlipping else { return }
        // Relative to holding the phone at a comfortable reading angle.
        let target = CGPoint(x: max(-1, min(1, gravity.x * 1.6)), y: max(-1, min(1, (gravity.y + 0.6) * 1.6)))
        smoothedGravity.x += (target.x - smoothedGravity.x) * 0.12
        smoothedGravity.y += (target.y - smoothedGravity.y) * 0.12
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tiltView.layer.transform = Self.tiltTransform(x: smoothedGravity.x, y: -smoothedGravity.y, degrees: 4)
        sheens.forEach { $0.lean(x: smoothedGravity.x, y: smoothedGravity.y) }
        badgeGrid.catchLight(x: smoothedGravity.x, y: smoothedGravity.y)
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { setLive(false) }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        tiltView.layer.transform = CATransform3DIdentity
        card.layer.transform = CATransform3DIdentity
        isFlipping = false
    }

    // MARK: Helpers

    private func verticalStack(_ views: [UIView], spacing: CGFloat) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical
        stack.spacing = spacing
        return stack
    }
}

// MARK: - Stats

/// A tinted symbol over a number and its caption, like the stat tiles on a community profile.
private final class ProfileCardStat: UIView {
    private let valueLabel = UILabel()

    var value: String? {
        didSet {
            valueLabel.text = value ?? "–"
            accessibilityValue = value ?? AppLanguage.text("Unavailable")
        }
    }

    init(title: String, symbol: String, tint: UIColor) {
        super.init(frame: .zero)
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
        icon.tintColor = tint
        icon.contentMode = .left
        valueLabel.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .roundedDigits(24, .bold), maximumPointSize: 32)
        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.textColor = .label
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.7
        valueLabel.text = "–"
        let titleLabel = UILabel()
        titleLabel.font = .preferredFont(forTextStyle: .caption1).withWeight(.medium)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .secondaryLabel
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.8
        titleLabel.text = AppLanguage.text(title)
        let stack = UIStackView(arrangedSubviews: [icon, valueLabel, titleLabel])
        stack.axis = .vertical
        stack.spacing = 4
        stack.alignment = .leading
        pin(stack)
        isAccessibilityElement = true
        accessibilityLabel = AppLanguage.text(title)
    }

    required init?(coder: NSCoder) { nil }
}

// MARK: - Surface

/// A faint band of light that follows the tilt, and a soft glare under the finger.
private final class ProfileCardSheen: UIView {
    private let band = CAGradientLayer()
    private let glare = CAGradientLayer()
    private static let restingOpacity: Float = 0.35

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        band.startPoint = CGPoint(x: -1, y: 0.2)
        band.endPoint = CGPoint(x: 2, y: 0.8)
        band.opacity = Self.restingOpacity
        band.locations = [0.36, 0.5, 0.64]
        layer.addSublayer(band)
        glare.type = .radial
        glare.startPoint = CGPoint(x: 0.5, y: 0.5)
        glare.endPoint = CGPoint(x: 1, y: 1)
        glare.opacity = 0
        glare.bounds = CGRect(x: 0, y: 0, width: 260, height: 260)
        layer.addSublayer(glare)
    }

    required init?(coder: NSCoder) { nil }

    func applyStyle(dark: Bool) {
        let light = UIColor.white.withAlphaComponent(dark ? 0.07 : 0.5)
        band.colors = [UIColor.white.withAlphaComponent(0).cgColor, light.cgColor, UIColor.white.withAlphaComponent(0).cgColor]
        glare.colors = [UIColor.white.withAlphaComponent(dark ? 0.12 : 0.4).cgColor, UIColor.white.withAlphaComponent(0).cgColor]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The band stays exactly the card's size and slides by moving its
        // gradient points. An oversized layer inside the 3D-tilted, clipped
        // card gets rendered in tiles and showed a seam down the middle.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        band.frame = bounds
        CATransaction.commit()
    }

    /// `shift` is in card widths; the gradient spans three card widths.
    private static func points(shift: CGFloat, lift: CGFloat = 0) -> (CGPoint, CGPoint) {
        (CGPoint(x: -1 + shift, y: 0.2 + lift), CGPoint(x: 2 + shift, y: 0.8 + lift))
    }

    private func setShift(_ shift: CGFloat, lift: CGFloat = 0) {
        let (start, end) = Self.points(shift: shift, lift: lift)
        band.startPoint = start
        band.endPoint = end
    }

    private func slide(from: CGFloat, to: CGFloat, lift: CGFloat, duration: TimeInterval) -> CAAnimationGroup {
        let (fromStart, fromEnd) = Self.points(shift: from, lift: lift)
        let (toStart, toEnd) = Self.points(shift: to, lift: lift)
        let start = CABasicAnimation(keyPath: "startPoint")
        start.fromValue = NSValue(cgPoint: fromStart)
        start.toValue = NSValue(cgPoint: toStart)
        let end = CABasicAnimation(keyPath: "endPoint")
        end.fromValue = NSValue(cgPoint: fromEnd)
        end.toValue = NSValue(cgPoint: toEnd)
        let group = CAAnimationGroup()
        group.animations = [start, end]
        group.duration = duration
        return group
    }

    /// x and y run from -1 to 1 across the card.
    func move(x: CGFloat, y: CGFloat, glare point: CGPoint) {
        band.removeAnimation(forKey: "sweep")
        setShift(-x * 0.55, lift: -y * 0.2)
        setIntensity(min(1, hypot(x, y)))
        glare.position = point
    }

    /// Follows the phone's tilt only: a phone held still keeps the light still.
    func lean(x: CGFloat, y: CGFloat) {
        guard band.animation(forKey: "sweep") == nil else { return }
        setShift(-x * 0.9, lift: -y * 0.25)
        setIntensity(max(0, min(1, (hypot(x, y) - 0.3) / 0.7)))
    }

    private func setIntensity(_ intensity: CGFloat) {
        band.opacity = Self.restingOpacity + Float(intensity) * (1 - Self.restingOpacity)
    }

    func showGlare(_ visible: Bool) {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = glare.presentation()?.opacity ?? glare.opacity
        animation.duration = visible ? 0.15 : 0.4
        glare.opacity = visible ? 1 : 0
        glare.add(animation, forKey: "fade")
    }

    /// One quick pass of light across the card.
    func sweep(delay: TimeInterval) {
        guard !UIAccessibility.isReduceMotionEnabled, bounds.width > 0 else { return }
        // Sweeps in from one side and lands where the phone's tilt has the light now.
        let shift = band.startPoint.x + 1, lift = band.startPoint.y - 0.2
        let animation = slide(from: shift + 1.4, to: shift, lift: lift, duration: 0.9)
        animation.beginTime = CACurrentMediaTime() + delay
        animation.fillMode = .backwards
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        band.add(animation, forKey: "sweep")
    }
}

// MARK: - Badges

/// The back of the card: the four latest earned badges in one calm row.
private final class ProfileBadgeGrid: UIView {
    private static let columns = 4
    private static let rows = 1
    private var tiles: [ProfileBadgeTile] = []

    var badges: [BadgeStatus] = [] {
        didSet {
            guard badges.map(\.id) != oldValue.map(\.id) else { return }
            tiles.forEach { $0.removeFromSuperview() }
            tiles = badges.prefix(Self.columns * Self.rows).map { badge in
                let tile = ProfileBadgeTile(badge: badge)
                addSubview(tile)
                return tile
            }
            isAccessibilityElement = !badges.isEmpty
            accessibilityLabel = badges.map { AppLanguage.text($0.name) }.joined(separator: ", ")
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        heightAnchor.constraint(greaterThanOrEqualToConstant: 104).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Equal columns; the row sits in the middle of whatever height the card leaves.
        let width = bounds.width / CGFloat(Self.columns)
        let height = min(bounds.height, ProfileBadgeTile.preferredHeight)
        let top = (bounds.height - height) / 2
        for (index, tile) in tiles.enumerated() {
            tile.frame = CGRect(x: CGFloat(index) * width, y: top, width: width, height: height)
        }
    }

    /// Turns the metal's reflections with the tilt; x and y run from -1 to 1.
    func catchLight(x: CGFloat, y: CGFloat) {
        tiles.forEach { $0.catchLight(x: x, y: y) }
    }

    /// Badges rise in one after another.
    func popIn(delay: TimeInterval) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        for (index, tile) in tiles.enumerated() {
            tile.alpha = 0
            tile.transform = CGAffineTransform(translationX: 0, y: 8).scaledBy(x: 0.9, y: 0.9)
            UIView.animate(withDuration: 0.5, delay: delay + Double(index) * 0.04, usingSpringWithDamping: 0.8,
                           initialSpringVelocity: 0, options: [.allowUserInteraction]) {
                tile.alpha = 1
                tile.transform = .identity
            }
        }
    }
}

/// One badge: a small metal medallion with the name underneath.
private final class ProfileBadgeTile: UIView {
    static let circleSide: CGFloat = 52
    static let gap: CGFloat = 8
    private static let nameFont = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .rounded(12, .semibold), maximumPointSize: 15)
    /// Medallion, gap and two lines of name.
    static var preferredHeight: CGFloat { circleSide + gap + ceil(nameFont.lineHeight * 2) }

    private let medal = BadgeMedallion()
    private let name = UILabel()

    init(badge: BadgeStatus) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        medal.configure(category: badge.category, symbol: badge.icon, lift: badge.lift, earned: true)
        name.text = AppLanguage.text(badge.name)
        name.font = Self.nameFont
        name.textColor = .secondaryLabel
        name.textAlignment = .center
        name.numberOfLines = 2
        name.lineBreakMode = .byTruncatingTail
        addSubview(medal)
        addSubview(name)
    }

    required init?(coder: NSCoder) { nil }

    func catchLight(x: CGFloat, y: CGFloat) { medal.catchLight(x: x, y: y) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Self.circleSide
        medal.frame = CGRect(x: (bounds.width - side) / 2, y: 0, width: side, height: side)
        let nameWidth = bounds.width - 8
        let fitted = name.sizeThatFits(CGSize(width: nameWidth, height: .greatestFiniteMagnitude))
        name.frame = CGRect(x: 4, y: medal.frame.maxY + Self.gap, width: nameWidth,
                            height: min(fitted.height, bounds.height - medal.frame.maxY - Self.gap))
    }
}

// MARK: - Shared

private func profileCardLabel(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular,
                              color: UIColor = .label, monospaced: Bool = false) -> UILabel {
    let label = UILabel()
    let preferred = UIFont.preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
    label.font = UIFontMetrics(forTextStyle: style).scaledFont(for: monospaced
        ? .monospacedSystemFont(ofSize: preferred.pointSize, weight: weight)
        : preferred.withWeight(weight))
    label.adjustsFontForContentSizeCategory = true
    label.textColor = color
    label.numberOfLines = 0
    return label
}
