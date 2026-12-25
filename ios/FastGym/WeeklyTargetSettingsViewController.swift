import UIKit

struct MuscleGoal: Decodable, Equatable, Identifiable {
    var categoryId: String
    var name: String
    var description: String
    var targetSets: Int
    var id: String { categoryId }
}

/// Uses the same goal endpoints and 0–40 range as SGym's target editor.
final class WeeklyTargetSettingsViewController: UITableViewController {
    private let store: GymStore
    var presentAsSheet = false
    private var goals: [MuscleGoal] = []
    private var loaded = false
    private var saving = false
    private lazy var saveButton = UIBarButtonItem(title: AppLanguage.text("Save"), style: .done, target: self, action: #selector(save))

    init(store: GymStore) {
        self.store = store
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = AppLanguage.text("Weekly targets")
        tableView.backgroundColor = Theme.pageBackground
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 88
        navigationItem.rightBarButtonItem = saveButton
        if presentAsSheet {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
                self?.dismiss(animated: true)
            })
        }
        saveButton.isEnabled = false
        refreshControl = UIRefreshControl()
        refreshControl?.addAction(UIAction { [weak self] _ in self?.load() }, for: .valueChanged)
        load()
    }

    private func load() {
        guard !saving else { return }
        Task {
            do {
                let result: [MuscleGoal] = try await store.featureQuery("goals:muscleGoals")
                goals = result
                loaded = true
                saveButton.isEnabled = !goals.isEmpty
                tableView.reloadData()
            } catch { showError(error) }
            refreshControl?.endRefreshing()
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { goals.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { AppLanguage.text("Sets per muscle group each week") }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        AppLanguage.text("Choose 0–40 sets for each muscle group. Changes appear on Home and in your workout after saving.")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let goal = goals[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        let displayName = AppLanguage.displayName(goal.name, category: "muscle")
        func summary(_ count: Int) -> String {
            let unit = AppLanguage.countUnit(count, english: ("set", "sets"), ukrainian: ("підхід", "підходи", "підходів"))
            return "\(displayName) · \(count) \(unit)"
        }
        cell.textLabel?.text = summary(goal.targetSets)
        cell.detailTextLabel?.text = goal.description
        cell.detailTextLabel?.numberOfLines = 0
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        cell.selectionStyle = .none
        let stepper = UIStepper()
        stepper.minimumValue = 0
        stepper.maximumValue = 40
        stepper.stepValue = 1
        stepper.value = Double(goal.targetSets)
        stepper.isEnabled = !saving
        stepper.accessibilityLabel = displayName + ", " + AppLanguage.text("Sets per week")
        stepper.accessibilityValue = "\(goal.targetSets)"
        stepper.addAction(UIAction { [weak self, weak cell, weak stepper] _ in
            guard let self, let stepper, let index = self.goals.firstIndex(where: { $0.id == goal.id }) else { return }
            self.goals[index].targetSets = Int(stepper.value)
            cell?.textLabel?.text = summary(Int(stepper.value))
            stepper.accessibilityValue = "\(Int(stepper.value))"
        }, for: .valueChanged)
        cell.accessoryView = stepper
        return cell
    }

    @objc private func save() {
        guard loaded, !saving else { return }
        saving = true
        isModalInPresentation = true
        saveButton.isEnabled = false
        tableView.reloadData()
        Task {
            do {
                try await store.saveMuscleGoals(goals)
                if presentAsSheet { dismiss(animated: true) }
                else { navigationController?.popViewController(animated: true) }
            } catch { showError(error) }
            saving = false
            isModalInPresentation = false
            saveButton.isEnabled = true
            tableView.reloadData()
        }
    }

    private func showError(_ error: Error) {
        let alert = UIAlertController(title: AppLanguage.text("Couldn’t save weekly targets"), message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
