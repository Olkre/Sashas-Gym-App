import UIKit

/// `home:activityFeed`: other people's recent completed workouts.
struct CommunityActivity: Codable, Equatable {
    var id: String
    var userId: String
    var startedAt: Double
    var exercisesCount: Int
    var setsCount: Int
    var streak: Int?
    var userName: String
    var userImageUrl: String?

    var startedAtDate: Date { Date(timeIntervalSince1970: startedAt / 1000) }
}

/// The ranks Home needs from `home:leaderboard` (the badge on the top five).
struct CommunityRank: Decodable {
    var userId: String
    var rank: Int?
}

/// SGym's `CommunityActivitySection`: a "Community Activity" title with a
/// feed button over a sideways row of recent workouts from others.
/// Tapping a card opens that person's profile.
final class HomeCommunitySectionView: UIView {
    var onOpenProfile: ((CommunityActivity) -> Void)?
    var onOpenFeed: (() -> Void)?

    private let rowHolder = UIView()
    private let row = UIScrollView()
    private var rowLeading: NSLayoutConstraint!
    private var rowTrailing: NSLayoutConstraint!
    private let cards = UIStackView()
    private let empty = UILabel()
    private let emptyCard = UIView()
    private var shown: [CommunityActivity]?
    private var shownRanks: [String: Int] = [:]

    /// In a column, two whole cards fill the width and the row turns a page at a time,
    /// instead of running to the screen edges.
    var fitsColumn = false {
        didSet {
            guard fitsColumn != oldValue else { return }
            let overhang = fitsColumn ? 0 : HomeSpacing.pageInset
            rowLeading.constant = -overhang
            // One extra gap makes a page as wide as two cards and their gaps.
            rowTrailing.constant = fitsColumn ? HomeSpacing.itemGap : overhang
            row.contentInset = UIEdgeInsets(top: 0, left: overhang, bottom: 0, right: fitsColumn ? HomeSpacing.itemGap : overhang)
            row.isPagingEnabled = fitsColumn
            row.clipsToBounds = fitsColumn
            row.contentOffset.x = -overhang
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        let title = UILabel()
        title.text = AppLanguage.text("Community Activity")
        title.font = .preferredFont(forTextStyle: .headline)
        title.accessibilityTraits = .header

        var configuration = UIButton.Configuration.glassOrGray()
        configuration.cornerStyle = .capsule
        configuration.title = AppLanguage.text("View feed")
        configuration.baseForegroundColor = .label
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
            return attributes
        }
        let feed = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onOpenFeed?() })
        feed.setContentHuggingPriority(.required, for: .horizontal)

        let header = HomeSectionHeader(title: title, actions: feed)

        row.showsHorizontalScrollIndicator = false
        row.alwaysBounceHorizontal = true
        row.clipsToBounds = false
        row.decelerationRate = .fast
        row.contentInset = UIEdgeInsets(top: 0, left: HomeSpacing.pageInset, bottom: 0, right: HomeSpacing.pageInset)
        cards.spacing = HomeSpacing.itemGap
        // Every card takes the tallest card's height.
        cards.alignment = .fill
        cards.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(cards)

        empty.text = AppLanguage.text("Recent workouts from the community will appear here.")
        empty.font = .preferredFont(forTextStyle: .subheadline)
        empty.adjustsFontForContentSizeCategory = true
        empty.textColor = .secondaryLabel
        empty.numberOfLines = 0
        emptyCard.backgroundColor = Theme.surface
        emptyCard.layer.cornerRadius = 18
        emptyCard.layer.cornerCurve = .continuous
        emptyCard.pin(empty, insets: NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
        emptyCard.isHidden = true

        // The row overhangs its holder to reach the screen edges; its cards
        // still start at the margin.
        rowHolder.addSubview(row)
        let content = UIStackView(arrangedSubviews: [header, rowHolder, emptyCard])
        content.axis = .vertical
        content.spacing = HomeSpacing.itemGap
        pin(content)

        row.translatesAutoresizingMaskIntoConstraints = false
        rowLeading = row.leadingAnchor.constraint(equalTo: rowHolder.leadingAnchor, constant: -HomeSpacing.pageInset)
        rowTrailing = row.trailingAnchor.constraint(equalTo: rowHolder.trailingAnchor, constant: HomeSpacing.pageInset)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: rowHolder.topAnchor),
            row.bottomAnchor.constraint(equalTo: rowHolder.bottomAnchor),
            rowLeading,
            rowTrailing,
            row.heightAnchor.constraint(equalTo: cards.heightAnchor),
            cards.topAnchor.constraint(equalTo: row.contentLayoutGuide.topAnchor),
            cards.leadingAnchor.constraint(equalTo: row.contentLayoutGuide.leadingAnchor),
            cards.trailingAnchor.constraint(equalTo: row.contentLayoutGuide.trailingAnchor),
            cards.bottomAnchor.constraint(equalTo: row.contentLayoutGuide.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        for card in cards.arrangedSubviews.compactMap({ $0 as? CommunityActivityCard }) {
            card.useWidth(largeText ? max(154, bounds.width) : fitsColumn ? max(154, (bounds.width - HomeSpacing.itemGap) / 2) : 154)
        }
        super.layoutSubviews()
    }

    /// Pass nil while loading; an empty list shows the placeholder.
    func update(activity: [CommunityActivity]?, ranks: [String: Int]) {
        guard activity != shown || ranks != shownRanks else { return }
        let firstFill = shown == nil
        shown = activity
        shownRanks = ranks
        cards.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let activity else {
            emptyCard.isHidden = true
            rowHolder.isHidden = true
            return
        }
        emptyCard.isHidden = !activity.isEmpty
        rowHolder.isHidden = activity.isEmpty
        for item in activity {
            let card = CommunityActivityCard(item: item, rank: ranks[item.userId])
            card.addAction(UIAction { [weak self] _ in self?.onOpenProfile?(item) }, for: .touchUpInside)
            cards.addArrangedSubview(card)
        }
        if firstFill { row.contentOffset.x = -row.contentInset.left }
        setNeedsLayout()
    }
}

/// One workout: photo (with a #rank badge for the top five), how long ago,
/// the name, then exercises and streak.
private final class CommunityActivityCard: PressableControl {
    private static let width: CGFloat = 154
    private static let avatarSize: CGFloat = 44

    private let avatar = UIImageView()
    private let initials = UILabel()
    private var photoURL: URL?
    private lazy var cardWidth = widthAnchor.constraint(equalToConstant: Self.width)

    func useWidth(_ width: CGFloat) {
        if cardWidth.constant != width { cardWidth.constant = width }
    }

    init(item: CommunityActivity, rank: Int?) {
        super.init(frame: .zero)
        backgroundColor = Theme.surface
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous

        avatar.backgroundColor = Theme.secondarySurface
        avatar.layer.cornerRadius = Self.avatarSize / 2
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        initials.text = ProfileAvatar.initials(item.userName)
        initials.font = .systemFont(ofSize: 15, weight: .semibold)
        initials.textColor = .secondaryLabel
        initials.textAlignment = .center
        avatar.pin(initials)

        let avatarBox = UIView()
        avatarBox.addSubview(avatar)
        avatar.translatesAutoresizingMaskIntoConstraints = false
        var constraints = [
            avatar.widthAnchor.constraint(equalToConstant: Self.avatarSize),
            avatar.heightAnchor.constraint(equalToConstant: Self.avatarSize),
            avatar.topAnchor.constraint(equalTo: avatarBox.topAnchor),
            avatar.leadingAnchor.constraint(equalTo: avatarBox.leadingAnchor),
            avatar.trailingAnchor.constraint(equalTo: avatarBox.trailingAnchor),
            avatar.bottomAnchor.constraint(equalTo: avatarBox.bottomAnchor),
        ]
        if let rank {
            let badge = PaddedLabel(insets: UIEdgeInsets(top: 3, left: 5, bottom: 3, right: 5))
            badge.text = "#\(rank)"
            badge.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .systemFont(ofSize: 11, weight: .bold))
            badge.adjustsFontForContentSizeCategory = true
            badge.textColor = .white
            badge.backgroundColor = Theme.sgymAccent
            badge.layer.cornerRadius = 9
            badge.layer.cornerCurve = .continuous
            badge.clipsToBounds = true
            badge.translatesAutoresizingMaskIntoConstraints = false
            avatarBox.addSubview(badge)
            constraints += [
                badge.topAnchor.constraint(equalTo: avatar.topAnchor, constant: -6),
                badge.trailingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 6),
            ]
        }
        NSLayoutConstraint.activate(constraints)

        let ago = UILabel()
        ago.text = item.startedAtDate.formatted(.relative(presentation: .named, unitsStyle: .abbreviated).locale(AppLanguage.locale)).replacingOccurrences(of: ".", with: "")
        ago.font = .preferredFont(forTextStyle: .caption2)
        ago.textColor = .secondaryLabel
        ago.textAlignment = .right
        ago.adjustsFontForContentSizeCategory = true
        ago.numberOfLines = 1
        ago.lineBreakMode = .byTruncatingTail

        let top = UIStackView(arrangedSubviews: [avatarBox, ago])
        top.alignment = .top
        top.spacing = 8

        let name = UILabel()
        name.text = item.userName
        name.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .bold))
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 1
        name.lineBreakMode = .byTruncatingTail

        let streak = max(item.streak ?? 1, 1)
        let detail = UILabel()
        let exercisesUnit = AppLanguage.countUnit(item.exercisesCount, english: ("exercise", "exercises"), ukrainian: ("вправа", "вправи", "вправ"))
        let daysUnit = AppLanguage.countUnit(streak, english: ("day", "days"), ukrainian: ("день", "дні", "днів"))
        // Short units keep the line to one row: "5 ex · 🔥 84d".
        let shortExercises = AppLanguage.usesUkrainian ? "впр" : "ex"
        let detailText = NSMutableAttributedString(string: "\(item.exercisesCount) \(shortExercises)  ·  ")
        let flame = NSTextAttachment(image: UIImage(systemName: "flame.fill", withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption2))!
            .withTintColor(.systemOrange, renderingMode: .alwaysOriginal))
        detailText.append(NSAttributedString(attachment: flame))
        detailText.append(NSAttributedString(string: AppLanguage.usesUkrainian ? " \(streak) дн" : " \(streak)d"))
        detail.attributedText = detailText
        detail.font = .preferredFont(forTextStyle: .caption2)
        detail.textColor = .secondaryLabel
        detail.adjustsFontForContentSizeCategory = true
        detail.numberOfLines = 1
        detail.lineBreakMode = .byTruncatingTail

        // A flexible gap keeps the name and detail on the bottom edge when a neighbour is taller.
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .vertical)
        let content = UIStackView(arrangedSubviews: [top, spacer, name, detail])
        content.axis = .vertical
        content.spacing = 6
        content.setCustomSpacing(8, after: top)
        content.setCustomSpacing(0, after: spacer)
        content.isUserInteractionEnabled = false
        pin(content, insets: NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
        cardWidth.isActive = true
        // Long names and times give way inside the fixed width.
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        ago.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = [item.userName, rank.map { "rank \($0)" }, ago.text,
                              "\(item.exercisesCount) \(exercisesUnit)", "\(streak) \(daysUnit)"].compactMap { $0 }.joined(separator: ", ")
        accessibilityHint = AppLanguage.text("Opens their profile")

        let url = item.userImageUrl.flatMap(URL.init(string:))
        photoURL = url
        if let url {
            ProfileAvatar.load(url) { [weak self] image in
                guard let self, self.photoURL == url, let image else { return }
                self.avatar.image = image
                self.initials.isHidden = true
            }
        }
    }

    required init?(coder: NSCoder) {
        nil
    }
}
