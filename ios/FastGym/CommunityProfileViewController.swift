import UIKit

/// `home:userProfileOverview`: another athlete's profile. Blocked and private
/// profiles come back with empty training data.
struct CommunityProfile: Decodable, Equatable {
    struct WeeklySummary: Decodable, Equatable {
        struct Day: Decodable, Equatable {
            /// "yyyy-MM-dd" in the time zone the query was asked with.
            var date: String
            var count: Int
            var sessionIds: [String]?
        }

        /// The days in the shape the Home calendar takes.
        var calendar: CalendarSummary {
            CalendarSummary(
                sessions: sessions.map { .init(date: $0.date, count: $0.count, sessionIds: $0.sessionIds ?? ($0.count > 0 ? [$0.date] : [])) },
                streak: streak,
                totalSessions: totalSessions
            )
        }

        var sessions: [Day]
        var streak: Int
        var totalSessions: Int

        /// Workouts in the current week.
        var thisWeek: Int {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            let week = Calendar.current.fastStartOfWeek(containing: Date())
            return sessions.reduce(0) { total, day in
                guard let date = formatter.date(from: day.date), date >= week else { return total }
                return total + day.count
            }
        }
    }

    var userId: String
    var isSelf: Bool
    var isBlocked: Bool
    var isPrivate: Bool
    var isFollowing: Bool
    var isFollowedBy: Bool
    var isFriend: Bool
    var name: String
    var imageUrl: String?
    /// The owner's body-map anatomy ("male"/"female"); nil on private or blocked profiles.
    var gender: String?
    var weeklySummary: WeeklySummary
    var weeklyMuscleUsage: [MuscleUsage]
    var recentSessions: [RecentSession]

    /// SGym's follow button title.
    var followTitle: String { AppLanguage.text(isFollowing ? "Following" : (isFollowedBy ? "Follow Back" : "Follow")) }

    /// "Friends", "Follows you", or nothing.
    var relation: String? {
        if isFriend { return AppLanguage.text("Friends · You can work out together") }
        if isFollowedBy { return AppLanguage.text("Follows you") }
        if isFollowing { return AppLanguage.text("Once they follow you back, you can work out together") }
        return nil
    }
}

/// `home:leaderboard`: the most active athletes, with follow state.
struct CommunityEntry: Decodable, Equatable {
    var userId: String
    var userName: String
    var userImageUrl: String?
    var sessionsCount: Int
    var setsCount: Int
    var streak: Int?
    var rank: Int?
    var isSelf: Bool?
    var isFollowing: Bool
    var isFollowedBy: Bool
    var isFriend: Bool
}

/// SGym's `CommunityProfileView` in UIKit: photo, name, follow, the
/// athlete's week (sessions, streak, body map), recent workouts, and block.
final class CommunityProfileViewController: UIViewController, UIScrollViewDelegate {
    private let store: GymStore
    private let userId: String
    private var profile: CommunityProfile?
    private var loadError: String?
    private var updatingFollow = false
    private var updatingBlock = false
    private var loadTask: Task<Void, Never>?

    /// Called after a follow or block change, so lists can refresh.
    var onChange: () -> Void = {}

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let photo = UIImageView()
    private let initials = UILabel()
    private let rankBadge = UIStackView()
    private let rankLabel = UILabel()
    private let nameLabel = UILabel()
    private let relationLabel = UILabel()
    private let followButton = UIButton(type: .system)
    private let content = UIStackView()
    private let blockButton = UIButton(type: .system)
    private let loadingSkeleton = UIStackView()
    private var photoURL: URL?

    init(store: GymStore, userId: String, name: String? = nil, imageUrl: String? = nil) {
        self.store = store
        self.userId = userId
        super.init(nibName: nil, bundle: nil)
        nameLabel.text = name
        initials.text = name.map(ProfileAvatar.initials)
        setPhoto(imageUrl)
    }

    required init?(coder: NSCoder) { nil }

    isolated deinit { loadTask?.cancel() }

    /// The profile in its own sheet, for screens that aren't in a navigation stack.
    static func sheet(store: GymStore, userId: String, name: String?, imageUrl: String?, onChange: @escaping () -> Void = {}) -> UINavigationController {
        let controller = CommunityProfileViewController(store: store, userId: userId, name: name, imageUrl: imageUrl)
        controller.onChange = onChange
        controller.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak controller] _ in
            controller?.dismiss(animated: true)
        })
        let navigation = UINavigationController(rootViewController: controller)
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.pageBackground
        navigationItem.largeTitleDisplayMode = .never

        scroll.alwaysBounceVertical = true
        scroll.delegate = self
        if #available(iOS 26.0, *) { scroll.topEdgeEffect.style = .soft }
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in self?.load() }, for: .valueChanged)
        scroll.refreshControl = refresh
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        // Full width on a phone, a narrower centered column on a wide screen.
        let stackWidth = stack.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor, constant: -32)
        stackWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -32),
            stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor, constant: -32),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            stackWidth,
        ])

        stack.addArrangedSubview(makeHeader())
        content.axis = .vertical
        content.spacing = 16
        stack.addArrangedSubview(content)
        loadingSkeleton.axis = .vertical
        loadingSkeleton.spacing = 14
        loadingSkeleton.addArrangedSubview(Self.skeletonBlock(height: 84, radius: 20))
        loadingSkeleton.addArrangedSubview(Self.skeletonBlock(height: 140, radius: 20))
        loadingSkeleton.addArrangedSubview(Self.skeletonBlock(height: 230, radius: 20))
        content.addArrangedSubview(loadingSkeleton)

        var block = UIButton.Configuration.glassOrGray()
        block.cornerStyle = .capsule
        block.baseForegroundColor = .systemRed
        block.contentInsets = NSDirectionalEdgeInsets(top: 15, leading: 20, bottom: 15, trailing: 20)
        block.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .body).withWeight(.semibold)
            return attributes
        }
        blockButton.configuration = block
        blockButton.isHidden = true
        blockButton.addAction(UIAction { [weak self] _ in self?.blockTapped() }, for: .touchUpInside)
        stack.addArrangedSubview(blockButton)
        stack.setCustomSpacing(28, after: content)

        render()
        load()
    }

    // MARK: Header

    private func makeHeader() -> UIView {
        let size: CGFloat = 96
        photo.backgroundColor = Theme.secondarySurface
        photo.layer.cornerRadius = size / 2
        photo.clipsToBounds = true
        photo.contentMode = .scaleAspectFill
        initials.font = .systemFont(ofSize: 32, weight: .semibold)
        initials.textColor = .secondaryLabel
        initials.textAlignment = .center
        photo.pin(initials)
        photo.isAccessibilityElement = false

        let photoBox = UIView()
        photo.translatesAutoresizingMaskIntoConstraints = false
        photoBox.addSubview(photo)
        let trophy = UIImageView(image: UIImage(systemName: "trophy.fill"))
        trophy.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)
        trophy.tintColor = .white
        rankLabel.font = .preferredFont(forTextStyle: .caption2).withWeight(.bold)
        rankLabel.textColor = .white
        rankBadge.axis = .horizontal
        rankBadge.alignment = .center
        rankBadge.spacing = 4
        rankBadge.addArrangedSubview(trophy)
        rankBadge.addArrangedSubview(rankLabel)
        rankBadge.isLayoutMarginsRelativeArrangement = true
        rankBadge.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 5, leading: 7, bottom: 5, trailing: 7)
        rankBadge.backgroundColor = Theme.sgymAccent
        rankBadge.layer.cornerRadius = 11
        rankBadge.isHidden = true
        rankBadge.isAccessibilityElement = true
        rankBadge.translatesAutoresizingMaskIntoConstraints = false
        photoBox.addSubview(rankBadge)

        nameLabel.font = .preferredFont(forTextStyle: .title1).withWeight(.bold)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 2
        nameLabel.accessibilityTraits = .header
        relationLabel.font = .preferredFont(forTextStyle: .subheadline)
        relationLabel.adjustsFontForContentSizeCategory = true
        relationLabel.textColor = .secondaryLabel
        relationLabel.textAlignment = .center
        relationLabel.numberOfLines = 0

        followButton.addAction(UIAction { [weak self] _ in self?.followTapped() }, for: .touchUpInside)
        followButton.isHidden = true

        let header = UIStackView(arrangedSubviews: [photoBox, nameLabel, relationLabel, followButton])
        header.axis = .vertical
        header.alignment = .center
        header.spacing = 8
        header.setCustomSpacing(14, after: photoBox)
        header.setCustomSpacing(16, after: relationLabel)
        NSLayoutConstraint.activate([
            photo.widthAnchor.constraint(equalToConstant: size),
            photo.heightAnchor.constraint(equalToConstant: size),
            photoBox.widthAnchor.constraint(equalToConstant: size),
            photoBox.heightAnchor.constraint(equalToConstant: size),
            photo.centerXAnchor.constraint(equalTo: photoBox.centerXAnchor),
            photo.centerYAnchor.constraint(equalTo: photoBox.centerYAnchor),
            rankBadge.trailingAnchor.constraint(equalTo: photoBox.trailingAnchor, constant: 10),
            rankBadge.bottomAnchor.constraint(equalTo: photoBox.bottomAnchor),
            followButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
        ])
        return header
    }

    private func setPhoto(_ string: String?) {
        let url = string.flatMap(URL.init(string:))
        guard url != photoURL else { return }
        photoURL = url
        photo.image = nil
        initials.isHidden = false
        guard let url else { return }
        ProfileAvatar.load(url) { [weak self] image in
            guard let self, self.photoURL == url, let image else { return }
            self.photo.image = image
            self.initials.isHidden = true
        }
    }

    private func styleFollowButton(_ profile: CommunityProfile) {
        var configuration: UIButton.Configuration
        if profile.isFollowing {
            configuration = .glassOrGray()
            configuration.baseForegroundColor = .label
        } else if #available(iOS 26.0, *) {
            configuration = .prominentGlass()
            configuration.baseForegroundColor = .white
        } else {
            configuration = .filled()
        }
        configuration.title = updatingFollow ? AppLanguage.text("Updating…") : profile.followTitle
        configuration.image = profile.isFollowing ? nil : UIImage(systemName: "person.badge.plus")
        configuration.imagePadding = 6
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 11, leading: 20, bottom: 11, trailing: 20)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .body).withWeight(.semibold)
            return attributes
        }
        followButton.configuration = configuration
        followButton.tintColor = profile.isFollowing ? nil : .systemBlue
        followButton.isEnabled = !updatingFollow && !updatingBlock
    }

    // MARK: Rendering

    private func render() {
        guard let profile else {
            if let loadError {
                content.arrangedSubviews.forEach { $0.removeFromSuperview() }
                content.addArrangedSubview(Self.notice(symbol: "person.slash", title: AppLanguage.text("Profile unavailable"), text: loadError))
            }
            return
        }
        nameLabel.text = profile.name
        updateTitle()
        initials.text = ProfileAvatar.initials(profile.name)
        setPhoto(profile.imageUrl)
        relationLabel.text = profile.isBlocked ? nil : profile.relation
        relationLabel.isHidden = relationLabel.text == nil
        if profile.isBlocked || (profile.isPrivate && !profile.isSelf) { rankBadge.isHidden = true }
        followButton.isHidden = profile.isSelf || profile.isBlocked
        styleFollowButton(profile)

        blockButton.isHidden = profile.isSelf
        blockButton.configuration?.title = updatingBlock ? AppLanguage.text("Updating…") : (profile.isBlocked ? AppLanguage.text("Unblock User") : AppLanguage.text("Block User"))
        blockButton.configuration?.baseForegroundColor = profile.isBlocked ? .label : .systemRed
        blockButton.isEnabled = !updatingBlock && !updatingFollow

        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if profile.isBlocked {
            content.addArrangedSubview(Self.notice(symbol: "person.crop.circle.badge.xmark", title: AppLanguage.text("Blocked"),
                                                   text: AppLanguage.text("You will not see each other in community activity.")))
        } else if profile.isPrivate && !profile.isSelf {
            content.addArrangedSubview(Self.notice(symbol: "lock.fill", title: AppLanguage.text("Private profile"),
                                                   text: AppLanguage.text("This athlete’s training is private.")))
        } else {
            content.addArrangedSubview(statsRow(profile))
            content.addArrangedSubview(calendarCard(profile.weeklySummary))
            content.addArrangedSubview(bodyMap(profile.weeklyMuscleUsage, gender: BodyMapGender(profileValue: profile.gender)))
            content.addArrangedSubview(Self.sectionTitle(AppLanguage.text("Recent sessions")))
            if profile.recentSessions.isEmpty {
                content.addArrangedSubview(Self.notice(symbol: nil, title: nil, text: AppLanguage.text("No sessions recorded yet.")))
            } else {
                let list = UIStackView()
                list.axis = .vertical
                list.spacing = 8
                for session in profile.recentSessions.prefix(5) {
                    let row = RecentSessionRowView(session: session)
                    let sessionId = session.id
                    row.accessibilityHint = AppLanguage.text("Opens this workout.")
                    row.addAction(UIAction { [weak self] _ in
                        self?.openWorkout(sessionId)
                    }, for: .touchUpInside)
                    list.addArrangedSubview(row)
                }
                content.addArrangedSubview(list)
                content.setCustomSpacing(10, after: content.arrangedSubviews[content.arrangedSubviews.count - 2])
            }
        }
    }

    private static func skeletonBlock(height: CGFloat, radius: CGFloat) -> UIView {
        let block = UIView()
        block.backgroundColor = Theme.secondarySurface
        block.layer.cornerRadius = radius
        block.heightAnchor.constraint(equalToConstant: height).isActive = true
        return block
    }

    private func statsRow(_ profile: CommunityProfile) -> UIView {
        let thisWeek = profile.weeklySummary.thisWeek
        let row = UIStackView(arrangedSubviews: [
            Self.stat(value: "\(thisWeek)", label: AppLanguage.text("This week"), symbol: "calendar", tint: .systemBlue),
            Self.stat(value: "\(profile.weeklySummary.streak)", label: AppLanguage.text("Day streak"), symbol: "flame.fill", tint: .systemOrange),
            Self.stat(value: "\(profile.weeklySummary.totalSessions)", label: AppLanguage.text("Workouts"), symbol: "dumbbell.fill", tint: .systemGreen),
        ])
        row.distribution = .fillEqually
        row.spacing = 10
        return row
    }

    private static func stat(value: String, label: String, symbol: String, tint: UIColor) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
        icon.tintColor = tint
        let number = UILabel()
        number.text = value
        number.font = .roundedDigits(24, .bold)
        let caption = UILabel()
        caption.text = label
        caption.font = .preferredFont(forTextStyle: .caption1).withWeight(.medium)
        caption.textColor = .secondaryLabel
        caption.adjustsFontSizeToFitWidth = true
        caption.minimumScaleFactor = 0.8
        let column = UIStackView(arrangedSubviews: [icon, number, caption])
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = 4
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.pin(column, insets: NSDirectionalEdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 10))
        card.isAccessibilityElement = true
        card.accessibilityLabel = "\(label): \(value)"
        return card
    }

    /// Home's week calendar with this athlete's workout days. It can page back
    /// through the 180 days the profile query returns, and opens workouts when tapped.
    private func calendarCard(_ summary: CommunityProfile.WeeklySummary) -> UIView {
        let calendar = HomeWeekCalendarView()
        calendar.opensSessions = true
        calendar.onOpenSession = { [weak self] id in self?.openWorkout(id) }
        calendar.update(summary: summary.calendar)
        return calendar
    }

    private func bodyMap(_ usage: [MuscleUsage], gender: BodyMapGender) -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        let title = UILabel()
        title.text = AppLanguage.text("This week")
        title.font = .preferredFont(forTextStyle: .headline)
        let canvas = BodyMapCanvasView()
        // The athlete's anatomy, not the viewer's.
        canvas.followsAppAnatomy = false
        canvas.gender = gender
        canvas.fill = 0.94
        canvas.contentInsets = UIEdgeInsets(top: 40, left: 0, bottom: 8, right: 0)
        canvas.isAccessibilityElement = true
        canvas.accessibilityTraits = .image
        canvas.accessibilityLabel = usage.isEmpty ? AppLanguage.text("Body map, no training this week") : AppLanguage.text("Body map for this week")
        canvas.accessibilityValue = usage.sorted { $0.sets > $1.sets }.prefix(6).map(\.name).joined(separator: ", ")
        canvas.translatesAutoresizingMaskIntoConstraints = false
        title.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(canvas)
        card.addSubview(title)
        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 280),
            canvas.topAnchor.constraint(equalTo: card.topAnchor),
            canvas.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            title.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            title.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
        ])
        canvas.setUsage(regions: WeeklyProgress.regions(from: usage), targets: nil, animated: false)
        canvas.setNeedsDisplay()
        return card
    }

    private static func sectionTitle(_ text: String) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .headline)
        label.accessibilityTraits = .header
        let holder = UIView()
        holder.pin(label, insets: NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
        return holder
    }

    private static func notice(symbol: String?, title: String?, text: String) -> UIView {
        let column = UIStackView()
        column.axis = .vertical
        column.alignment = .center
        column.spacing = 6
        if let symbol {
            let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .regular)))
            icon.tintColor = .secondaryLabel
            column.addArrangedSubview(icon)
            column.setCustomSpacing(10, after: icon)
        }
        if let title {
            let label = UILabel()
            label.text = title
            label.font = .preferredFont(forTextStyle: .headline)
            column.addArrangedSubview(label)
        }
        let body = UILabel()
        body.text = text
        body.font = .preferredFont(forTextStyle: .subheadline)
        body.textColor = .secondaryLabel
        body.textAlignment = .center
        body.numberOfLines = 0
        column.addArrangedSubview(body)
        let card = UIView()
        card.backgroundColor = Theme.surface
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.pin(column, insets: NSDirectionalEdgeInsets(top: 22, leading: 20, bottom: 22, trailing: 20))
        return card
    }

    /// The bar shows the name only once the big one has scrolled under it.
    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateTitle() }

    private func updateTitle() {
        let nameBottom = nameLabel.convert(nameLabel.bounds, to: view).maxY
        let hidden = nameBottom < view.safeAreaInsets.top
        let title = hidden ? profile?.name : nil
        if navigationItem.title != title { navigationItem.title = title }
    }

    // MARK: Loading

    private func load() {
        loadTask?.cancel()
        loadTask = Task { [weak self, store, userId] in
            async let ranks: [CommunityRank]? = try? store.featureQuery("home:leaderboard")
            do {
                let fresh: CommunityProfile? = try await store.featureQuery("home:userProfileOverview", args: [
                    "userId": userId, "days": 180, "recentSessionsLimit": 10, "timeZone": TimeZone.current.identifier,
                ])
                guard let self, !Task.isCancelled else { return }
                // A user who blocked you, or one who no longer exists, comes back as null.
                self.loadError = fresh == nil ? AppLanguage.text("This profile isn’t available.") : nil
                self.profile = fresh
            } catch is CancellationError {
                return
            } catch {
                guard let self else { return }
                if self.profile == nil { self.loadError = error.localizedDescription }
            }
            guard let self else { return }
            self.scroll.refreshControl?.endRefreshing()
            self.render()
            let rank = await ranks?.first(where: { $0.userId == userId })?.rank
            guard !Task.isCancelled else { return }
            if let rank, let profile = self.profile, !profile.isBlocked, (!profile.isPrivate || profile.isSelf) {
                self.rankLabel.text = "#\(rank)"
                self.rankBadge.accessibilityLabel = "Leaderboard rank \(rank)"
                self.rankBadge.isHidden = false
            } else {
                self.rankBadge.isHidden = true
            }
        }
    }

    // MARK: Actions

    private func openWorkout(_ id: String) {
        guard !id.isEmpty, !id.contains("-") else { return }
        navigationController?.pushViewController(PastWorkoutViewController(store: store, id: id), animated: true)
    }

    private func followTapped() {
        guard let profile, !updatingFollow else { return }
        guard profile.isFollowing else { return setFollowing(true) }
        let sheet = UIAlertController(title: String(format: AppLanguage.text("Unfollow %@?"), profile.name),
                                      message: AppLanguage.text("You won’t be able to work out together until you follow each other again."),
                                      preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: AppLanguage.text("Unfollow"), style: .destructive) { [weak self] _ in self?.setFollowing(false) })
        sheet.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = followButton
        present(sheet, animated: true)
    }

    private func setFollowing(_ follow: Bool) {
        updatingFollow = true
        render()
        Task {
            do {
                let response: FollowResponse = try await store.featureMutation(
                    follow ? "users:followUser" : "users:unfollowUser", args: ["userId": userId])
                profile?.isFollowing = response.isFollowing
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onChange()
            } catch {
                showError(error)
            }
            updatingFollow = false
            render()
            load()
        }
    }

    private func blockTapped() {
        guard let profile, !updatingBlock else { return }
        if profile.isBlocked { return setBlocked(false) }
        let sheet = UIAlertController(title: String(format: AppLanguage.text("Block %@?"), profile.name),
                                      message: AppLanguage.text("You will not see each other in community activity. This also removes follows both ways and unlinks shared workouts."),
                                      preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: AppLanguage.text("Block User"), style: .destructive) { [weak self] _ in self?.setBlocked(true) })
        sheet.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = blockButton
        present(sheet, animated: true)
    }

    private func setBlocked(_ block: Bool) {
        updatingBlock = true
        render()
        Task {
            do {
                let _: Ack = try await store.featureMutation(block ? "users:blockUser" : "users:unblockUser", args: ["userId": userId])
                onChange()
            } catch {
                showError(error)
            }
            updatingBlock = false
            render()
            load()
        }
    }

    private func showError(_ error: Error) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: AppLanguage.text("Couldn’t update"), message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
        present(alert, animated: true)
    }
}

private struct FollowResponse: Decodable {
    var isFollowing: Bool
}

extension UIButton.Configuration {
    /// Liquid Glass on iOS 26, a gray button before it.
    static func glassOrGray() -> UIButton.Configuration {
        if #available(iOS 26.0, *) { return .glass() }
        return .gray()
    }
}

// MARK: - Community list

/// One person in the community list, from the leaderboard or a follow list.
private struct CommunityPerson {
    var userId: String
    var name: String
    var imageUrl: String?
    var rank: Int?
    var stats: String?
    var sessionsCount: Int?
    var isSelf: Bool
    var isFollowing: Bool
    var isFollowedBy: Bool

    init(_ entry: CommunityEntry) {
        userId = entry.userId
        name = entry.userName
        imageUrl = entry.userImageUrl
        rank = entry.rank
        sessionsCount = entry.sessionsCount
        let sessionUnit = AppLanguage.countUnit(entry.sessionsCount, english: ("session", "sessions"), ukrainian: ("тренування", "тренування", "тренувань"))
        let setUnit = AppLanguage.countUnit(entry.setsCount, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів"))
        stats = "\(entry.sessionsCount) \(sessionUnit) · \(entry.setsCount) \(setUnit)"
        isSelf = entry.isSelf == true
        isFollowing = entry.isFollowing
        isFollowedBy = entry.isFollowedBy
    }

    init(_ connection: AccountConnection) {
        userId = connection.userId
        name = connection.name
        imageUrl = connection.imageUrl
        isSelf = false
        isFollowing = connection.isFollowing
        isFollowedBy = connection.isFollowedBy
    }

    var relationship: String? {
        if isSelf { return AppLanguage.text("You") }
        if isFollowing && isFollowedBy { return AppLanguage.text("Friends") }
        return isFollowedBy ? AppLanguage.text("Follows you") : nil
    }
}

/// SGym's community leaderboard plus your followers and following. Each
/// person is a separate card with a quick follow button; tapping the card
/// opens their profile. Mutual follows can work out together.
final class CommunityViewController: UITableViewController {
    private enum Filter: Int { case all, followers, following }

    private let store: GymStore
    private var people: [CommunityPerson] = []
    private var pending: Set<String> = []
    private var filter = Filter.all
    private var message: String? = AppLanguage.text("Loading…")
    private var generation = 0
    private var podiumNeedsEntrance = true
    private let filterControl = UISegmentedControl(items: [AppLanguage.text("All"), AppLanguage.text("Followers"), AppLanguage.text("Following filter")])

    init(store: GymStore) {
        self.store = store
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = Theme.pageBackground
        title = AppLanguage.text("Community")
        navigationItem.largeTitleDisplayMode = .never
        tableView.register(CommunityPersonCell.self, forCellReuseIdentifier: "person")
        tableView.register(CommunityPodiumCell.self, forCellReuseIdentifier: "podium")
        tableView.separatorStyle = .none
        filterControl.selectedSegmentIndex = 0
        filterControl.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.filter = Filter(rawValue: self.filterControl.selectedSegmentIndex) ?? .all
            self.people = []
            self.podiumNeedsEntrance = true
            self.load()
        }, for: .valueChanged)
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 48))
        filterControl.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(filterControl)
        NSLayoutConstraint.activate([
            filterControl.leadingAnchor.constraint(equalTo: header.layoutMarginsGuide.leadingAnchor),
            filterControl.trailingAnchor.constraint(equalTo: header.layoutMarginsGuide.trailingAnchor),
            filterControl.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])
        tableView.tableHeaderView = header
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in self?.load() }, for: .valueChanged)
        refreshControl = refresh
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        load()
    }

    private func load() {
        generation += 1
        let generation = generation
        let filter = filter
        if people.isEmpty { message = AppLanguage.text("Loading…") }
        tableView.reloadData()
        Task {
            do {
                let fresh: [CommunityPerson]
                if filter == .all {
                    let entries: [CommunityEntry] = try await store.featureQuery("home:leaderboard")
                    fresh = entries.map(CommunityPerson.init)
                } else {
                    let direction = filter == .followers ? "followers" : "following"
                    let page: LibraryPage<AccountConnection> = try await store.featureQuery("users:listConnections", args: ["direction": direction, "paginationOpts": ["numItems": 50, "cursor": NSNull()]])
                    fresh = page.page.map(CommunityPerson.init)
                }
                guard generation == self.generation else { return }
                people = fresh
                message = !fresh.isEmpty ? nil
                    : filter == .all ? AppLanguage.text("No community activity yet.")
                    : filter == .followers ? AppLanguage.text("No followers yet.") : AppLanguage.text("You don’t follow anyone yet.")
            } catch is CancellationError {
                return
            } catch {
                guard generation == self.generation else { return }
                message = error.localizedDescription
            }
            refreshControl?.endRefreshing()
            tableView.reloadData()
        }
    }

    // MARK: Following

    private func followTapped(_ userId: String, sourceView: UIView) {
        guard !pending.contains(userId), let person = people.first(where: { $0.userId == userId }) else { return }
        guard person.isFollowing else { return setFollowing(true, userId: userId) }
        let sheet = UIAlertController(title: String(format: AppLanguage.text("Unfollow %@?"), person.name),
                                      message: AppLanguage.text("You won’t be able to work out together until you follow each other again."),
                                      preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: AppLanguage.text("Unfollow"), style: .destructive) { [weak self] _ in self?.setFollowing(false, userId: userId) })
        sheet.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = sourceView
        present(sheet, animated: true)
    }

    private func setFollowing(_ follow: Bool, userId: String) {
        pending.insert(userId)
        reconfigure(userId)
        Task {
            do {
                let response: FollowResponse = try await store.featureMutation(
                    follow ? "users:followUser" : "users:unfollowUser", args: ["userId": userId])
                if let index = people.firstIndex(where: { $0.userId == userId }) {
                    people[index].isFollowing = response.isFollowing
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } catch {
                if presentedViewController == nil {
                    let alert = UIAlertController(title: AppLanguage.text("Couldn’t update"), message: error.localizedDescription, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                    present(alert, animated: true)
                }
            }
            pending.remove(userId)
            reconfigure(userId)
        }
    }

    private func reconfigure(_ userId: String) {
        guard let index = people.firstIndex(where: { $0.userId == userId }) else { return }
        guard index >= podiumCount else { return }
        let path = IndexPath(row: index - podiumCount, section: listSection)
        guard let cell = tableView.cellForRow(at: path) as? CommunityPersonCell else { return }
        configure(cell, at: path)
    }

    // MARK: Table

    /// The top three of the All list stand on a podium above everyone else.
    private var podiumCount: Int { filter == .all && people.count >= 3 ? 3 : 0 }
    private var listSection: Int { podiumCount > 0 ? 1 : 0 }

    override func numberOfSections(in tableView: UITableView) -> Int { listSection + 1 }

    // Each row draws its own card, so people are separate cards.
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section < listSection ? 1 : people.count - podiumCount
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section < listSection { return AppLanguage.text("Top members") }
        if podiumCount > 0 && people.count > podiumCount { return AppLanguage.text("Everyone else") }
        if podiumCount > 0 { return nil }
        switch filter {
        case .all: return AppLanguage.text("Members with completed workouts")
        case .followers: return AppLanguage.text("People who follow you")
        case .following: return AppLanguage.text("People you follow")
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == listSection else { return nil }
        return message ?? AppLanguage.text("Follow each other to work out together.")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section < listSection {
            let cell = tableView.dequeueReusableCell(withIdentifier: "podium", for: indexPath) as! CommunityPodiumCell
            cell.podium.configure(people.prefix(podiumCount).map { person in
                PodiumPlace(userId: person.userId, name: person.name, imageUrl: person.imageUrl,
                            detail: person.sessionsCount.map { "\($0) \(AppLanguage.countUnit($0, english: ("session", "sessions"), ukrainian: ("тренування", "тренування", "тренувань")))" },
                            isSelf: person.isSelf)
            })
            cell.podium.onSelect = { [weak self] userId in
                guard let self, let person = self.people.first(where: { $0.userId == userId }) else { return }
                self.openProfile(person)
            }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "person", for: indexPath) as! CommunityPersonCell
        configure(cell, at: indexPath)
        return cell
    }

    private func configure(_ cell: CommunityPersonCell, at indexPath: IndexPath) {
        let person = people[indexPath.row + podiumCount]
        cell.configure(person, updating: pending.contains(person.userId))
        cell.onFollow = { [weak self, weak cell] in
            guard let self, let cell else { return }
            self.followTapped(person.userId, sourceView: cell.followButton)
        }
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard let cell = cell as? CommunityPodiumCell, podiumNeedsEntrance else { return }
        podiumNeedsEntrance = false
        cell.podium.playEntrance()
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == listSection else { return }
        openProfile(people[indexPath.row + podiumCount])
    }

    private func openProfile(_ person: CommunityPerson) {
        let profile = CommunityProfileViewController(store: store, userId: person.userId, name: person.name, imageUrl: person.imageUrl)
        navigationController?.pushViewController(profile, animated: true)
    }
}

private final class CommunityPersonCell: UITableViewCell {
    private static let avatarSize: CGFloat = 44
    private let card = UIView()
    private let avatar = UIImageView()
    private let initials = UILabel()
    private let name = UILabel()
    private let detail = UILabel()
    let followButton = UIButton(type: .system)
    var onFollow: (() -> Void)?
    private var photoURL: URL?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundConfiguration = .clear()
        selectionStyle = .none
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        contentView.pin(card, insets: NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
        avatar.backgroundColor = Theme.secondarySurface
        avatar.layer.cornerRadius = Self.avatarSize / 2
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        initials.font = .systemFont(ofSize: 15, weight: .semibold)
        initials.textColor = .secondaryLabel
        initials.textAlignment = .center
        avatar.pin(initials)
        name.font = .preferredFont(forTextStyle: .body).withWeight(.semibold)
        detail.font = .preferredFont(forTextStyle: .footnote)
        detail.textColor = .secondaryLabel
        detail.numberOfLines = 2
        followButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        followButton.setContentHuggingPriority(.required, for: .horizontal)
        followButton.addAction(UIAction { [weak self] _ in self?.onFollow?() }, for: .touchUpInside)
        let text = UIStackView(arrangedSubviews: [name, detail])
        text.axis = .vertical
        text.spacing = 2
        let row = UIStackView(arrangedSubviews: [avatar, text, followButton])
        row.spacing = 12
        row.alignment = .center
        card.pin(row, insets: NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 14))
        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: Self.avatarSize),
            avatar.heightAnchor.constraint(equalToConstant: Self.avatarSize),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        UIView.animate(withDuration: highlighted ? 0.1 : 0.25) {
            self.card.backgroundColor = highlighted ? .tertiarySystemGroupedBackground : .secondarySystemGroupedBackground
        }
    }

    func configure(_ person: CommunityPerson, updating: Bool) {
        name.text = person.rank.map { "\($0). \(person.name)" } ?? person.name
        detail.text = [person.relationship, person.stats].compactMap { $0 }.joined(separator: " · ")
        detail.isHidden = detail.text?.isEmpty != false
        initials.text = ProfileAvatar.initials(person.name)

        followButton.isHidden = person.isSelf
        let title = AppLanguage.text(person.isFollowing ? "Following" : person.isFollowedBy ? "Follow Back" : "Follow")
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = person.isFollowing ? .glass() : .prominentGlass()
        } else {
            configuration = person.isFollowing ? .gray() : .filled()
        }
        configuration.title = title
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .small
        configuration.showsActivityIndicator = updating
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
            return attributes
        }
        followButton.configuration = configuration
        followButton.tintColor = person.isFollowing ? nil : .systemBlue
        followButton.isEnabled = !updating
        followButton.accessibilityLabel = "\(title): \(person.name)"
        accessibilityLabel = [name.text, detail.text].compactMap { $0 }.joined(separator: ", ")
        accessibilityCustomActions = person.isSelf ? nil : [UIAccessibilityCustomAction(name: person.isFollowing ? AppLanguage.text("Unfollow") : title) { [weak self] _ in
            self?.onFollow?(); return true
        }]

        let url = person.imageUrl.flatMap(URL.init(string:))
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
}
