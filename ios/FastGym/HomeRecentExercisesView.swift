import UIKit

/// SGym's `RecentExercisesSection`: a "Recent Exercises" title with View all
/// and a create button over a sideways row of the twelve most recently used
/// exercises. Tapping a card opens its view-only exercise card.
final class HomeRecentExercisesView: UIView {
    var onOpen: ((CatalogExercise) -> Void)?
    var onViewAll: (() -> Void)?
    var onCreate: (() -> Void)?

    private let rowHolder = UIView()
    private let row = UIScrollView()
    private var rowLeading: NSLayoutConstraint!
    private var rowTrailing: NSLayoutConstraint!
    private let cards = UIStackView()
    private var shownIDs: [String]?
    private var shownLabels: [String] = []
    private var widths: [NSLayoutConstraint] = []
    /// Matches Community Activity's cards so the two rows line up.
    private static let cardWidth: CGFloat = 154
    private static let limit = 12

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
        title.text = AppLanguage.text("Recent Exercises")
        title.font = .preferredFont(forTextStyle: .headline)
        title.accessibilityTraits = .header

        var viewAllConfiguration = UIButton.Configuration.glassOrGray()
        viewAllConfiguration.cornerStyle = .capsule
        viewAllConfiguration.title = AppLanguage.text("View all")
        viewAllConfiguration.baseForegroundColor = .label
        viewAllConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        viewAllConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .caption1).withWeight(.semibold)
            return attributes
        }
        let viewAll = UIButton(configuration: viewAllConfiguration, primaryAction: UIAction { [weak self] _ in self?.onViewAll?() })
        viewAll.setContentHuggingPriority(.required, for: .horizontal)

        var createConfiguration = UIButton.Configuration.glassOrGray()
        createConfiguration.cornerStyle = .capsule
        createConfiguration.image = UIImage(systemName: "plus")
        createConfiguration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption1)
            .applying(UIImage.SymbolConfiguration(weight: .bold))
        createConfiguration.baseForegroundColor = .label
        let create = UIButton(configuration: createConfiguration, primaryAction: UIAction { [weak self] _ in self?.onCreate?() })
        create.accessibilityLabel = AppLanguage.text("Create exercise")
        NSLayoutConstraint.activate([
            create.widthAnchor.constraint(equalToConstant: 34),
            create.heightAnchor.constraint(equalToConstant: 34),
        ])

        let buttons = UIStackView(arrangedSubviews: [viewAll, create])
        buttons.spacing = HomeSpacing.itemGap
        buttons.alignment = .center
        let header = HomeSectionHeader(title: title, actions: buttons)

        row.showsHorizontalScrollIndicator = false
        row.alwaysBounceHorizontal = true
        row.clipsToBounds = false
        row.decelerationRate = .fast
        row.contentInset = UIEdgeInsets(top: 0, left: HomeSpacing.pageInset, bottom: 0, right: HomeSpacing.pageInset)
        cards.spacing = HomeSpacing.itemGap
        // Every card takes the tallest card's height, so one- and two-line names line up.
        cards.alignment = .fill
        cards.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(cards)

        // The row overhangs its holder to reach the screen edges; its cards
        // still start at the margin.
        rowHolder.addSubview(row)
        let content = UIStackView(arrangedSubviews: [header, rowHolder])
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
        isHidden = true
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let width = largeText ? max(Self.cardWidth, bounds.width)
            : fitsColumn ? max(Self.cardWidth, (bounds.width - HomeSpacing.itemGap) / 2) : Self.cardWidth
        widths.forEach { if $0.constant != width { $0.constant = width } }
        super.layoutSubviews()
    }

    /// Shows the most recently used exercises; hidden until there are any, like SGym.
    func update(catalog: [CatalogExercise], lastUsed: [String: Double]) {
        let byID = Dictionary(catalog.filter { !$0.isArchived }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recent = lastUsed
            .filter { byID[$0.key] != nil }
            .sorted { $0.value > $1.value }
            .prefix(Self.limit)
            .compactMap { byID[$0.key] }
        let labels = recent.map { lastUsed[$0.id].map { Recency.label(sinceMilliseconds: $0) } ?? "" }
        let ids = recent.map(\.id)
        guard ids != shownIDs || labels != shownLabels else { return }
        let firstFill = shownIDs == nil || shownIDs?.isEmpty == true
        shownIDs = ids
        shownLabels = labels
        isHidden = recent.isEmpty
        cards.arrangedSubviews.forEach { $0.removeFromSuperview() }
        widths.removeAll()
        for (exercise, label) in zip(recent, labels) {
            let name = exercise.ukrainian == nil ? AppLanguage.displayName(exercise.name, category: "exercise") : exercise.displayName
            let card = RecentExerciseCard(exercise: exercise, name: name, recency: label)
            card.addAction(UIAction { [weak self] _ in self?.onOpen?(exercise) }, for: .touchUpInside)
            card.translatesAutoresizingMaskIntoConstraints = false
            let width = card.widthAnchor.constraint(equalToConstant: Self.cardWidth)
            width.isActive = true
            widths.append(width)
            cards.addArrangedSubview(card)
        }
        if firstFill { row.contentOffset.x = -row.contentInset.left }
        setNeedsLayout()
    }
}

/// One recent exercise, drawn like the live workout's exercise cards: the icon
/// on top with when it was last done beside it, and the name underneath.
private final class RecentExerciseCard: PressableControl {
    private static let iconSize: CGFloat = 32
    private let icon = UIImageView()
    private var iconURL: URL?

    init(exercise: CatalogExercise, name: String, recency: String) {
        super.init(frame: .zero)
        backgroundColor = Theme.surface
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous

        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: Self.iconSize),
            icon.heightAnchor.constraint(equalToConstant: Self.iconSize),
        ])
        let source = ExerciseIcon.source(for: exercise)
        icon.tintColor = ExerciseIcon.color(for: exercise.name)
        icon.image = ExerciseIcon.placeholder(for: source)
        if case .remote(let url) = source {
            iconURL = url
            ExerciseIcon.load(url) { [weak self] image in
                DispatchQueue.main.async {
                    guard let self, let image, self.iconURL == url else { return }
                    self.icon.image = image
                }
            }
        }

        let ago = UILabel()
        ago.text = recency
        ago.font = .preferredFont(forTextStyle: .caption2)
        ago.textColor = .secondaryLabel
        ago.textAlignment = .right
        ago.adjustsFontForContentSizeCategory = true
        ago.numberOfLines = 0
        ago.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let top = UIStackView(arrangedSubviews: [icon, ago])
        top.alignment = .top
        top.spacing = 8

        let title = UILabel()
        title.text = name
        title.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .bold))
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 2
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // A flexible gap keeps names on the bottom edge when a neighbour is taller.
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .vertical)
        let content = UIStackView(arrangedSubviews: [top, spacer, title])
        content.axis = .vertical
        content.spacing = 0
        content.setCustomSpacing(10, after: top)
        content.isUserInteractionEnabled = false
        pin(content, insets: NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = [name, recency].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    required init?(coder: NSCoder) {
        nil
    }
}
