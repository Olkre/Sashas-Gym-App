import UIKit

/// One of the top three members on the Community podium.
struct PodiumPlace: Equatable {
    var userId: String
    var name: String
    var imageUrl: String?
    var detail: String?
    var isSelf: Bool
    /// A bundled picture shown instead of loading `imageUrl` (the welcome
    /// screen's preview uses memoji).
    var image: UIImage? = nil
}

/// The Community list's top three on pedestals: 2nd, 1st, 3rd from left to
/// right, with gold, silver and bronze. Tapping a place opens that profile.
final class CommunityPodiumView: UIView {
    var onSelect: ((String) -> Void)?

    private var columns: [PodiumColumn] = []
    private var places: [PodiumPlace] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Visual order 2nd, 1st, 3rd; `columns` stays in rank order.
        let first = PodiumColumn(rank: 1), second = PodiumColumn(rank: 2), third = PodiumColumn(rank: 3)
        columns = [first, second, third]
        let row = UIStackView(arrangedSubviews: [second, first, third])
        row.distribution = .fillEqually
        row.alignment = .bottom
        row.spacing = 8
        pin(row, insets: NSDirectionalEdgeInsets(top: 16, leading: 12, bottom: 0, trailing: 12))
        for column in columns {
            column.addAction(UIAction { [weak self, weak column] _ in
                guard let self, let column, column.rank <= self.places.count else { return }
                self.onSelect?(self.places[column.rank - 1].userId)
            }, for: .touchUpInside)
        }
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ places: [PodiumPlace]) {
        self.places = places
        for (index, column) in columns.enumerated() {
            column.configure(index < places.count ? places[index] : nil)
        }
    }

    /// Pedestals rise from the bottom, 3rd then 2nd then 1st, and the people
    /// pop in on top of them.
    func playEntrance() {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        for column in columns {
            let delay = Double(3 - column.rank) * 0.09
            column.playEntrance(delay: delay, reduceMotion: reduceMotion)
        }
    }
}

private final class PodiumColumn: UIControl {
    let rank: Int
    private let avatar = UIImageView()
    private let initials = UILabel()
    private let ring = UIView()
    private let crown = UIImageView(image: UIImage(systemName: "crown.fill"))
    private let name = UILabel()
    private let detail = UILabel()
    private let pedestalClip = UIView()
    private let pedestal = GradientView()
    private let pedestalNumber = UILabel()
    private let person = UIStackView()
    private var photoURL: URL?

    private var avatarSize: CGFloat { rank == 1 ? 72 : 58 }
    private var pedestalHeight: CGFloat { [96, 70, 52][rank - 1] }

    private var tint: UIColor {
        switch rank {
        case 1: UIColor(red: 1.00, green: 0.76, blue: 0.18, alpha: 1)
        case 2: UIColor(red: 0.70, green: 0.74, blue: 0.80, alpha: 1)
        default: UIColor(red: 0.82, green: 0.52, blue: 0.30, alpha: 1)
        }
    }

    init(rank: Int) {
        self.rank = rank
        super.init(frame: .zero)

        ring.layer.borderColor = tint.cgColor
        ring.layer.borderWidth = 3
        ring.layer.cornerRadius = (avatarSize + 8) / 2
        ring.isUserInteractionEnabled = false
        avatar.backgroundColor = Theme.secondarySurface
        avatar.layer.cornerRadius = avatarSize / 2
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        initials.font = .systemFont(ofSize: rank == 1 ? 22 : 18, weight: .semibold)
        initials.textColor = .secondaryLabel
        initials.textAlignment = .center
        avatar.pin(initials)
        ring.pin(avatar, insets: NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))

        crown.tintColor = tint
        crown.contentMode = .scaleAspectFit
        crown.preferredSymbolConfiguration = .init(pointSize: 20, weight: .bold)
        crown.isHidden = rank != 1

        let avatarBox = UIView()
        avatarBox.isUserInteractionEnabled = false
        avatarBox.addSubview(ring)
        ring.translatesAutoresizingMaskIntoConstraints = false

        name.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        name.textAlignment = .center
        name.lineBreakMode = .byTruncatingTail
        detail.font = .preferredFont(forTextStyle: .caption1)
        detail.textColor = .secondaryLabel
        detail.textAlignment = .center

        person.addArrangedSubview(crown)
        person.addArrangedSubview(avatarBox)
        person.addArrangedSubview(name)
        person.addArrangedSubview(detail)
        person.axis = .vertical
        person.alignment = .center
        person.spacing = 4
        person.setCustomSpacing(8, after: avatarBox)
        person.setCustomSpacing(2, after: name)
        person.isUserInteractionEnabled = false

        pedestal.gradient.colors = [tint.withAlphaComponent(0.95).cgColor, tint.withAlphaComponent(0.5).cgColor]
        pedestal.layer.cornerRadius = 14
        pedestal.layer.cornerCurve = .continuous
        pedestal.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        pedestal.clipsToBounds = true
        pedestalNumber.text = "\(rank)"
        pedestalNumber.font = .systemFont(ofSize: rank == 1 ? 40 : 30, weight: .black).podiumRounded
        pedestalNumber.textColor = UIColor.white.withAlphaComponent(0.92)
        pedestalNumber.textAlignment = .center
        pedestal.addSubview(pedestalNumber)
        pedestalNumber.translatesAutoresizingMaskIntoConstraints = false
        pedestalClip.clipsToBounds = true
        pedestalClip.isUserInteractionEnabled = false
        pedestalClip.pin(pedestal)

        let stack = UIStackView(arrangedSubviews: [person, pedestalClip])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 10
        stack.isUserInteractionEnabled = false
        pin(stack)

        NSLayoutConstraint.activate([
            ring.widthAnchor.constraint(equalToConstant: avatarSize + 8),
            ring.heightAnchor.constraint(equalToConstant: avatarSize + 8),
            ring.topAnchor.constraint(equalTo: avatarBox.topAnchor),
            ring.bottomAnchor.constraint(equalTo: avatarBox.bottomAnchor),
            ring.leadingAnchor.constraint(equalTo: avatarBox.leadingAnchor),
            ring.trailingAnchor.constraint(equalTo: avatarBox.trailingAnchor),
            name.widthAnchor.constraint(lessThanOrEqualTo: person.widthAnchor),
            pedestalClip.heightAnchor.constraint(equalToConstant: pedestalHeight),
            pedestalNumber.centerXAnchor.constraint(equalTo: pedestal.centerXAnchor),
            pedestalNumber.topAnchor.constraint(equalTo: pedestal.topAnchor, constant: rank == 1 ? 12 : 8),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { nil }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: isHighlighted ? 0.1 : 0.25) {
                self.person.alpha = self.isHighlighted ? 0.6 : 1
            }
        }
    }

    func configure(_ place: PodiumPlace?) {
        person.isHidden = place == nil
        isEnabled = place != nil
        guard let place else { return }
        name.text = place.isSelf ? AppLanguage.text("You") : place.name
        detail.text = place.detail
        detail.isHidden = place.detail == nil
        initials.text = ProfileAvatar.initials(place.name)
        accessibilityLabel = [String(format: AppLanguage.text("Place %d"), rank), place.isSelf ? AppLanguage.text("You") : place.name, place.detail].compactMap { $0 }.joined(separator: ", ")

        if let image = place.image {
            photoURL = nil
            avatar.image = image
            initials.isHidden = true
            return
        }
        let url = place.imageUrl.flatMap(URL.init(string:))
        guard url != photoURL || avatar.image == nil else { return }
        photoURL = url
        avatar.image = nil
        initials.isHidden = false
        guard let url else { return }
        ProfileAvatar.load(url) { [weak self] image in
            guard let self, self.photoURL == url, let image else { return }
            self.avatar.image = image
            self.initials.isHidden = true
        }
    }

    func playEntrance(delay: Double, reduceMotion: Bool) {
        if reduceMotion {
            alpha = 0
            UIView.animate(withDuration: 0.25, delay: delay) { self.alpha = 1 }
            return
        }
        pedestal.transform = CGAffineTransform(translationX: 0, y: pedestalHeight)
        person.alpha = 0
        person.transform = CGAffineTransform(translationX: 0, y: pedestalHeight * 0.6).scaledBy(x: 0.7, y: 0.7)
        UIView.animate(withDuration: 0.55, delay: delay, usingSpringWithDamping: 0.82, initialSpringVelocity: 0) {
            self.pedestal.transform = .identity
        }
        UIView.animate(withDuration: 0.6, delay: delay + 0.12, usingSpringWithDamping: 0.7, initialSpringVelocity: 0) {
            self.person.alpha = 1
            self.person.transform = .identity
        }
    }
}

private final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}

/// Table cell that holds the podium in the Community list.
final class CommunityPodiumCell: UITableViewCell {
    let podium = CommunityPodiumView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundConfiguration = .clear()
        selectionStyle = .none
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        contentView.pin(card, insets: NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
        card.pin(podium)
    }

    required init?(coder: NSCoder) { nil }
}

private extension UIFont {
    var podiumRounded: UIFont {
        guard let descriptor = fontDescriptor.withDesign(.rounded) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
