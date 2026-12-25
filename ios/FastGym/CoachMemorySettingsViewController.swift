import UIKit

private struct CoachMemoryEntry: Decodable {
    var id: String
    var kind: String
    var text: String
}

private struct CoachMemorySnapshot: Decodable {
    var revision: Int
    var entries: [CoachMemoryEntry]
}

/// Account-owned facts used across Coach conversations. Nothing is cached on device.
final class CoachMemorySettingsViewController: UITableViewController {
    private let store: GymStore
    private var entries: [CoachMemoryEntry] = []
    private var loaded = false
    private var busy = false
    private var loadError: String?
    private let kinds = ["reason", "preference", "constraint"]
    private lazy var addButton = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.edit(nil) })

    init(store: GymStore) {
        self.store = store
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = AppLanguage.text("Coach memory")
        tableView.backgroundColor = Theme.pageBackground
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 80
        navigationItem.rightBarButtonItem = addButton
        addButton.isEnabled = false
        refreshControl = UIRefreshControl()
        refreshControl?.addAction(UIAction { [weak self] _ in self?.load() }, for: .valueChanged)
        load()
    }

    private func kindTitle(_ kind: String) -> String {
        AppLanguage.text(kind == "reason" ? "Training reason" : kind == "constraint" ? "Training constraint" : "Preference")
    }

    private func load() {
        guard !busy else { return }
        busy = true
        Task {
            do {
                let result: CoachMemorySnapshot = try await store.featureQuery("coachMemory:list")
                entries = result.entries
                loaded = true
                loadError = nil
            } catch { loadError = error.localizedDescription }
            busy = false
            refreshControl?.endRefreshing()
            refreshControls()
        }
    }

    private func refreshControls() {
        addButton.isEnabled = loaded && !busy && entries.count < 30
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? max(1, entries.count) : (loaded && !entries.isEmpty ? 1 : 0)
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? AppLanguage.text("Saved for Coach") : nil
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        return loadError ?? AppLanguage.text("Coach automatically remembers training reasons, preferences, and constraints you share. These private notes help across chats. Tap to edit, swipe to delete, or add your own. Up to 30 notes, 240 characters each. Changes require a connection.")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        content.textProperties.numberOfLines = 0
        if indexPath.section == 1 {
            content.text = AppLanguage.text("Clear all memory")
            content.textProperties.color = .systemRed
        } else if entries.isEmpty {
            content.text = AppLanguage.text(loaded ? "No saved memories" : busy ? "Loading…" : "Pull to retry")
            content.secondaryText = loaded ? AppLanguage.text("Tell Coach what matters to your training, or tap + to add a note.") : nil
            cell.selectionStyle = .none
        } else {
            let entry = entries[indexPath.row]
            content.text = entry.text
            content.secondaryText = kindTitle(entry.kind)
            cell.accessoryType = .disclosureIndicator
        }
        cell.contentConfiguration = content
        cell.isUserInteractionEnabled = !busy
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !busy else { return }
        if indexPath.section == 1 {
            let alert = UIAlertController(title: AppLanguage.text("Clear Coach memory?"), message: AppLanguage.text("This removes all saved notes. Chat history stays available. Coach can remember new things you share in future messages."), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: AppLanguage.text("Clear all memory"), style: .destructive) { [weak self] _ in self?.write("coachMemory:clear", args: [:]) })
            present(alert, animated: true)
        } else if !entries.isEmpty { edit(entries[indexPath.row]) }
    }
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 0, !entries.isEmpty, !busy else { return nil }
        let entry = entries[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: AppLanguage.text("Delete")) { [weak self] _, _, done in
            done(true)
            self?.write("coachMemory:remove", args: ["id": entry.id])
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }

    private func edit(_ entry: CoachMemoryEntry?) {
        guard !busy, loaded else { return }
        let chooser = UIAlertController(title: AppLanguage.text(entry == nil ? "Add memory" : "Edit memory"), message: AppLanguage.text("Choose what this note describes."), preferredStyle: .actionSheet)
        for kind in kinds {
            chooser.addAction(UIAlertAction(title: kindTitle(kind), style: .default) { [weak self] _ in self?.editText(entry, kind: kind) })
        }
        chooser.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        chooser.popoverPresentationController?.barButtonItem = addButton
        if entry != nil {
            chooser.popoverPresentationController?.sourceView = tableView
            chooser.popoverPresentationController?.sourceRect = tableView.bounds
        }
        present(chooser, animated: true)
    }

    private func editText(_ entry: CoachMemoryEntry?, kind: String) {
        let alert = UIAlertController(title: kindTitle(kind), message: AppLanguage.text("Write a short note about your training (1–240 characters)."), preferredStyle: .alert)
        alert.addTextField { field in
            field.text = entry?.text
            field.autocapitalizationType = .sentences
            field.placeholder = AppLanguage.text("What should Coach remember?")
            field.accessibilityLabel = AppLanguage.text("Memory text")
        }
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        let save = UIAlertAction(title: AppLanguage.text("Save"), style: .default) { [weak self, weak alert] _ in
            guard let self, let text = alert?.textFields?.first?.text else { return }
            var args: [String: Any] = ["kind": kind, "text": text]
            if let entry { args["id"] = entry.id }
            self.write("coachMemory:save", args: args)
        }
        save.isEnabled = !(entry?.text.isEmpty ?? true)
        alert.addAction(save)
        alert.textFields?.first?.addAction(UIAction { [weak alert, weak save] _ in
            let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            save?.isEnabled = !text.isEmpty && text.utf16.count <= 240
        }, for: .editingChanged)
        present(alert, animated: true)
    }

    private func write(_ path: String, args: [String: Any]) {
        guard !busy else { return }
        busy = true
        refreshControls()
        Task {
            do {
                let _: Bool = try await store.featureMutation(path, args: args)
                CoachMemoryToast.show(in: view)
                if path == "coachMemory:clear" { entries = [] }
                if path == "coachMemory:remove", let id = args["id"] as? String { entries.removeAll { $0.id == id } }
                do {
                    let result: CoachMemorySnapshot = try await store.featureQuery("coachMemory:list")
                    entries = result.entries
                    loadError = nil
                } catch {
                    loadError = AppLanguage.text("Saved. Pull to refresh the latest memory.")
                }
            } catch {
                let alert = UIAlertController(title: AppLanguage.text("Couldn’t update Coach memory"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: AppLanguage.text("OK"), style: .default))
                present(alert, animated: true)
            }
            busy = false
            refreshControls()
        }
    }
}

@MainActor
enum CoachMemoryToast {
    private static weak var current: UIView?

    static func show(in view: UIView) {
        current?.removeFromSuperview()
        let toast = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        toast.layer.cornerRadius = 18
        toast.clipsToBounds = true
        let label = UILabel()
        label.text = AppLanguage.text("Coach memory updated")
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.numberOfLines = 0
        toast.contentView.pin(label, insets: .init(top: 12, leading: 18, bottom: 12, trailing: 18))
        toast.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toast)
        current = toast
        NSLayoutConstraint.activate([
            toast.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            toast.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toast.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -40),
        ])
        UIAccessibility.post(notification: .announcement, argument: label.text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak toast] in toast?.removeFromSuperview() }
    }
}
