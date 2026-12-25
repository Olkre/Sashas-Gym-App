import UIKit

struct BadgeStatus: Codable {
    var id: String
    var name: String
    var description: String
    var category: String
    var icon: String
    var lift: String?
    var earned: Bool
    var earnedAt: Double?
    var progress: Progress

    struct Progress: Codable {
        var current: Double
        var target: Double
        var met: Bool
    }
}

struct BadgesResponse: Codable {
    var badges: [BadgeStatus]
    var earnedCount: Int
    var totalCount: Int
    // Older cached responses predate the native stats fields.
    var stats: Stats?

    struct Stats: Codable {
        var completedSessions: Int
        var currentStreakDays: Int
    }

    var featuredBadges: [BadgeStatus] {
        let earned = badges.filter(\.earned)
        let categories = ["milestones", "consistency", "strength", "volume", "exploration"]
        return Array(categories.compactMap { category in
            earned.filter { $0.category == category }.max { $0.progress.target < $1.progress.target }
        }.prefix(3))
    }
}

struct BadgesCache: Codable {
    var account: String
    var response: BadgesResponse
    static var url: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "fastgym-badges-v1.json")
    }
    static func load(account: String?) -> BadgesResponse? {
        guard let account, let url, let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode(Self.self, from: data),
              cache.account == account else { return nil }
        return cache.response
    }
    static func save(_ response: BadgesResponse, account: String?) {
        guard let account, let url, let data = try? JSONEncoder().encode(Self(account: account, response: response)) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Achievements earned from completed workouts, streaks, volume, and variety.
final class BadgesViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private enum Section: Int, CaseIterable {
        case milestones, strength, consistency, volume, exploration
        var title: String {
            switch self {
            case .milestones: AppLanguage.text("Milestones")
            case .strength: AppLanguage.text("Strength")
            case .consistency: AppLanguage.text("Consistency")
            case .volume: AppLanguage.text("Volume")
            case .exploration: AppLanguage.text("Exploration")
            }
        }
        var categoryKey: String {
            switch self {
            case .milestones: "milestones"
            case .strength: "strength"
            case .consistency: "consistency"
            case .volume: "volume"
            case .exploration: "exploration"
            }
        }
    }

    private let store: GymStore
    private var response: BadgesResponse?
    private var loadError: String?
    private var isLoading = false
    private let loading = UIActivityIndicatorView(style: .medium)
    private let refresh = UIRefreshControl()
    private var collectionView: UICollectionView!
    private let errorView = UIStackView()

    init(store: GymStore) {
        self.store = store
        self.response = BadgesCache.load(account: store.workoutJournalAccountKey)
        super.init(nibName: nil, bundle: nil)
        title = AppLanguage.text("Badges")
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        let layout = UICollectionViewCompositionalLayout { sectionIndex, _ in
            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0 / 3.0), heightDimension: .fractionalHeight(1)))
            item.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 5, bottom: 10, trailing: 5)
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(164)), subitems: [item])
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 11, bottom: 14, trailing: 11)
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(sectionIndex == 0 ? 78 : 42)), elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
            section.boundarySupplementaryItems = [header]
            return section
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(BadgeCell.self, forCellWithReuseIdentifier: "badge")
        collectionView.register(BadgeHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "header")
        collectionView.refreshControl = refresh
        refresh.addAction(UIAction { [weak self] _ in self?.load() }, for: .valueChanged)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        loading.hidesWhenStopped = true
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: loading)
        setupErrorView()
        load()
    }

    private func setupErrorView() {
        errorView.axis = .vertical
        errorView.spacing = 12
        errorView.alignment = .center
        let label = UILabel()
        label.text = AppLanguage.text("Couldn’t load badges")
        label.font = .preferredFont(forTextStyle: .headline)
        let retry = UIButton(type: .system)
        retry.setTitle(AppLanguage.text("Retry"), for: .normal)
        retry.tintColor = Theme.accent
        retry.addAction(UIAction { [weak self] _ in self?.load() }, for: .touchUpInside)
        errorView.addArrangedSubview(label)
        errorView.addArrangedSubview(retry)
        errorView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(errorView)
        NSLayoutConstraint.activate([
            errorView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            errorView.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        errorView.isHidden = true
    }

    private func load() {
        guard !isLoading else { return }
        isLoading = true
        loadError = nil
        errorView.isHidden = true
        collectionView.isHidden = false
        collectionView.reloadData()
        loading.startAnimating()
        let account = store.workoutJournalAccountKey
        Task {
            defer { isLoading = false; loading.stopAnimating(); refresh.endRefreshing() }
            do {
                let _: EvaluateResult? = try? await store.featureMutation("badges:evaluateMine", args: ["timeZone": TimeZone.current.identifier])
                let result: BadgesResponse = try await store.featureQuery("badges:listMine", args: ["timeZone": TimeZone.current.identifier])
                guard account == store.workoutJournalAccountKey else { return }
                response = result
                BadgesCache.save(result, account: account)
                BadgeCelebration.showPending(store: store, in: view.window, delay: 0.3)
            } catch is CancellationError {
                return
            } catch {
                guard account == store.workoutJournalAccountKey else { return }
                loadError = error.localizedDescription
            }
            let failed = loadError != nil && response == nil
            errorView.isHidden = !failed
            collectionView.isHidden = failed
            collectionView.reloadData()
        }
    }

    private struct EvaluateResult: Decodable { var awarded: [String]; var earnedCount: Int }
    private func badges(in section: Int) -> [BadgeStatus] {
        guard let section = Section(rawValue: section) else { return [] }
        return response?.badges.filter { $0.category == section.categoryKey } ?? []
    }
    func numberOfSections(in collectionView: UICollectionView) -> Int { response == nil ? 1 : Section.allCases.count }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        response == nil ? 12 : badges(in: section).count
    }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "badge", for: indexPath) as! BadgeCell
        if response == nil { cell.configurePlaceholder() }
        else {
            let badge = badges(in: indexPath.section)[indexPath.item]
            cell.configure(name: badge.name, category: badge.category, icon: badge.icon, lift: badge.lift, earned: badge.earned,
                           progress: progressLabel(badge), fraction: fraction(badge.progress.current, badge.progress.target),
                           current: badge.progress.current, target: badge.progress.target)
        }
        return cell
    }
    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "header", for: indexPath) as! BadgeHeader
        if indexPath.section == 0 {
            if let response {
                header.configureSummary(String(format: AppLanguage.text("%d of %d badges earned"), response.earnedCount, response.totalCount), fraction: fraction(Double(response.earnedCount), Double(response.totalCount)))
            } else { header.configureSummary(nil, fraction: 0) }
        } else { header.configureTitle(Section(rawValue: indexPath.section)?.title ?? "") }
        return header
    }
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard response != nil else { return }
        let badge = badges(in: indexPath.section)[indexPath.item]
        let status = badge.earned ? "\(AppLanguage.text("Earned")) · \(progressLabel(badge))" : progressLabel(badge)
        let alert = UIAlertController(title: badge.name, message: "\(badge.description)\n\n\(status)", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppLanguage.text("Close"), style: .default))
        present(alert, animated: true)
    }
    private func fraction(_ current: Double, _ target: Double) -> Float {
        guard current.isFinite, target.isFinite, target > 0 else { return 0 }
        return Float(max(0, min(1, current / target)))
    }
    private func progressLabel(_ badge: BadgeStatus) -> String {
        let current = Int(badge.progress.current.rounded(.down))
        let target = Int(badge.progress.target.rounded(.down))
        if badge.id.hasPrefix("volume_") || badge.category == "strength" {
            return "\(current.formatted()) / \(target.formatted()) lb"
        }
        return "\(min(current, target).formatted()) / \(target.formatted())"
    }
}

private final class BadgeHeader: UICollectionReusableView {
    private let label = UILabel()
    private let bar = UIProgressView(progressViewStyle: .default)
    private let sectionLabel = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        bar.progressTintColor = Theme.accent
        bar.trackTintColor = .tertiarySystemFill
        sectionLabel.font = .preferredFont(forTextStyle: .headline)
        sectionLabel.adjustsFontForContentSizeCategory = true
        let stack = UIStackView(arrangedSubviews: [label, bar, sectionLabel])
        stack.axis = .vertical
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4), stack.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    required init?(coder: NSCoder) { nil }
    func configureSummary(_ text: String?, fraction: Float) {
        label.text = text ?? " "
        label.backgroundColor = text == nil ? .tertiarySystemFill : .clear
        label.layer.cornerRadius = 4
        label.clipsToBounds = true
        bar.isHidden = false
        bar.progress = fraction
        sectionLabel.text = AppLanguage.text("Milestones")
        sectionLabel.isHidden = false
    }
    func configureTitle(_ text: String) {
        label.text = text
        label.backgroundColor = .clear
        bar.isHidden = true
        sectionLabel.isHidden = true
    }
}

/// One badge on the Badges screen: a metal medallion (gray when locked), its name,
/// and either "Earned" or a slim progress bar with the count.
private final class BadgeCell: UICollectionViewCell {
    private static let medalSide: CGFloat = 60
    private let medal = BadgeMedallion()
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let bar = UIProgressView(progressViewStyle: .default)
    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = Theme.surface
        contentView.layer.cornerRadius = 20
        contentView.layer.cornerCurve = .continuous
        titleLabel.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .rounded(14, .semibold), maximumPointSize: 19)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 2
        titleLabel.textAlignment = .center
        statusLabel.font = .preferredFont(forTextStyle: .caption2).withWeight(.medium)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textAlignment = .center
        statusLabel.textColor = .secondaryLabel
        statusLabel.adjustsFontSizeToFitWidth = true
        bar.progressTintColor = Theme.accent
        bar.trackTintColor = .tertiarySystemFill
        bar.layer.cornerRadius = 2
        bar.clipsToBounds = true
        let barRow = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        barRow.addSubview(bar)
        medal.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView(arrangedSubviews: [medal, titleLabel, barRow, statusLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.setCustomSpacing(10, after: medal)
        stack.setCustomSpacing(4, after: titleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            medal.widthAnchor.constraint(equalToConstant: Self.medalSide),
            medal.heightAnchor.constraint(equalToConstant: Self.medalSide),
            titleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            statusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            barRow.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.7),
            barRow.heightAnchor.constraint(equalToConstant: 4),
            bar.leadingAnchor.constraint(equalTo: barRow.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: barRow.trailingAnchor),
            bar.centerYAnchor.constraint(equalTo: barRow.centerYAnchor),
            bar.heightAnchor.constraint(equalToConstant: 4),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -12),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { nil }
    func configure(name: String, category: String, icon symbol: String, lift: String?, earned: Bool, progress: String,
                   fraction: Float, current: Double, target: Double) {
        medal.configure(category: category, symbol: symbol, lift: lift, earned: earned)
        medal.alpha = 1
        titleLabel.text = name
        titleLabel.textColor = earned ? .label : .secondaryLabel
        titleLabel.backgroundColor = .clear
        statusLabel.text = earned ? AppLanguage.text("Earned") : progress
        bar.superview?.isHidden = earned
        bar.progress = fraction
        let plates = StrengthBadgeArt.plateSummary(lift: lift, targetLb: target).map { ", \($0)" } ?? ""
        accessibilityLabel = "\(name)\(plates), \(earned ? AppLanguage.text("Earned") : progress)"
        accessibilityTraits = .button
    }
    func configurePlaceholder() {
        medal.configure(category: "", symbol: "circle", lift: nil, earned: false)
        medal.alpha = 0.6
        titleLabel.text = " "
        titleLabel.backgroundColor = .tertiarySystemFill
        titleLabel.layer.cornerRadius = 4
        titleLabel.clipsToBounds = true
        statusLabel.text = " "
        bar.superview?.isHidden = false
        bar.progress = 0
        accessibilityLabel = nil
        accessibilityTraits = []
        isAccessibilityElement = false
    }
    override func prepareForReuse() { super.prepareForReuse(); isAccessibilityElement = true }
}
