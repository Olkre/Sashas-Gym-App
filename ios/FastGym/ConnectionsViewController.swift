import UIKit

struct AccountConnection: Decodable {
    var userId: String
    var name: String
    var imageUrl: String?
    var isFollowing: Bool
    var isFollowedBy: Bool
}

/// The owned relationship list is paginated separately from activity rankings.
final class ConnectionsViewController: UITableViewController {
    private let store: GymStore
    private let direction: String
    private var people: [AccountConnection] = []
    private var cursor: String?
    private var done = false
    private var loading = false
    private var errorText: String?
    private var task: Task<Void, Never>?
    private var generation = 0

    init(store: GymStore, followers: Bool) {
        self.store = store
        direction = followers ? "followers" : "following"
        super.init(style: .insetGrouped)
        title = AppLanguage.text(followers ? "Followers" : "Following")
    }
    required init?(coder: NSCoder) { nil }
    isolated deinit { task?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = Theme.pageBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "person")
        refreshControl = UIRefreshControl()
        refreshControl?.addAction(UIAction { [weak self] _ in self?.reset() }, for: .valueChanged)
        load()
    }
    private func reset() {
        task?.cancel(); generation += 1
        people = []; cursor = nil; done = false; loading = false
        load()
    }
    private func load() {
        guard !loading, !done else { return }
        loading = true; errorText = nil
        let generation = generation
        tableView.reloadData()
        task = Task {
            defer {
                if self.generation == generation {
                    loading = false; refreshControl?.endRefreshing(); tableView.reloadData()
                }
            }
            do {
                let page: LibraryPage<AccountConnection> = try await store.featureQuery("users:listConnections", args: ["direction": direction, "paginationOpts": ["numItems": 30, "cursor": cursor as Any? ?? NSNull()]])
                guard !Task.isCancelled, generation == self.generation else { return }
                people += page.page.filter { entry in !people.contains { $0.userId == entry.userId } }
                cursor = page.continueCursor; done = page.isDone
            } catch {
                if !Task.isCancelled, generation == self.generation { errorText = error.localizedDescription }
            }
        }
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { people.count + 1 }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "person", for: indexPath)
        var content = cell.defaultContentConfiguration()
        if indexPath.row < people.count {
            let person = people[indexPath.row]
            content.text = person.name
            content.secondaryText = person.isFollowing && person.isFollowedBy ? AppLanguage.text("Friends") : person.isFollowedBy ? AppLanguage.text("Follows you") : AppLanguage.text("Following")
            content.image = UIImage(systemName: "person.crop.circle")
            cell.accessoryType = .disclosureIndicator
        } else {
            content.text = loading ? AppLanguage.text("Loading…") : errorText != nil ? AppLanguage.text("Couldn’t load. Tap to retry.") : !done ? AppLanguage.text("Load more") : people.isEmpty ? AppLanguage.text(direction == "followers" ? "No followers yet" : "Not following anyone yet") : AppLanguage.text("You’re all caught up")
            content.secondaryText = errorText
            content.textProperties.color = .secondaryLabel
            cell.accessoryType = .none
        }
        cell.contentConfiguration = content
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < people.count else { load(); return }
        let person = people[indexPath.row]
        let profile = CommunityProfileViewController(store: store, userId: person.userId, name: person.name, imageUrl: person.imageUrl)
        profile.onChange = { [weak self] in self?.reset() }
        navigationController?.pushViewController(profile, animated: true)
    }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard direction == "followers", indexPath.row < people.count else { return nil }
        let person = people[indexPath.row]
        let remove = UIContextualAction(style: .destructive, title: AppLanguage.text("Remove")) { [weak self] _, _, completion in
            guard let self else { completion(false); return }
            let alert = UIAlertController(title: AppLanguage.text("Remove follower?"), message: String(format: AppLanguage.text("%@ will stop following you. Any linked workout will be unlinked."), person.name), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel) { _ in completion(false) })
            alert.addAction(UIAlertAction(title: AppLanguage.text("Remove"), style: .destructive) { _ in
                Task {
                    do {
                        let _: Ack = try await self.store.featureMutation("users:removeFollower", args: ["userId": person.userId])
                        completion(true); self.reset()
                    } catch {
                        completion(false)
                        let failure = UIAlertController(title: AppLanguage.text("Couldn’t remove follower"), message: error.localizedDescription, preferredStyle: .alert)
                        failure.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                        self.present(failure, animated: true)
                    }
                }
            })
            self.present(alert, animated: true)
        }
        let configuration = UISwipeActionsConfiguration(actions: [remove])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }
}
