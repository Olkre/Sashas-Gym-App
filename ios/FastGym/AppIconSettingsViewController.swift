import UIKit

/// Profile > Appearance > App icon. The icon is a device setting, independent
/// of the activity color and the account's other preferences.
final class AppIconSettingsViewController: UITableViewController {
    struct IconChoice {
        let name: String?
        let title: String
        let preview: String
    }

    static let choices = [
        IconChoice(name: nil, title: "Default", preview: "IconPreviewBlack"),
        IconChoice(name: "AppIconBlue", title: "Blue", preview: "IconPreviewBlue"),
        IconChoice(name: "AppIconGreen", title: "Green", preview: "IconPreviewGreen"),
        IconChoice(name: "AppIconPink", title: "Pink", preview: "IconPreviewPink"),
        IconChoice(name: "AppIconBarbie", title: "Barbie", preview: "IconPreviewBarbie"),
        IconChoice(name: "AppIconPurple", title: "Purple", preview: "IconPreviewPurple"),
    ]
    private var changing = false
    private var choices: [IconChoice] { Self.choices }

    /// Switches the Home Screen icon by its title (Default, Blue, …); used by Coach's settings card.
    @MainActor static func setIcon(titled title: String) async throws {
        guard let choice = choices.first(where: { $0.title == title }) else { return }
        guard UIApplication.shared.supportsAlternateIcons else {
            throw ConvexError(message: AppLanguage.text("This device can’t change the app icon."))
        }
        guard UIApplication.shared.alternateIconName != choice.name else { return }
        try await UIApplication.shared.setAlternateIconName(choice.name)
    }

    static var currentLabel: String {
        switch UIApplication.shared.alternateIconName {
        case "AppIconBlue": "Blue"
        case "AppIconGreen": "Green"
        case "AppIconPink": "Pink"
        case "AppIconBarbie": "Barbie"
        case "AppIconPurple": "Purple"
        default: "Default"
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = AppLanguage.text("App icon")
        navigationItem.largeTitleDisplayMode = .never
        tableView.backgroundColor = Theme.pageBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "icon")
        tableView.tableFooterView = UIView()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { choices.count }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Choose an app icon independently of your activity color. This setting applies on this device."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "icon", for: indexPath)
        var content = cell.defaultContentConfiguration()
        let choice = choices[indexPath.row]
        content.text = AppLanguage.text(choice.title)
        content.image = UIImage(named: choice.preview)
        content.imageProperties.maximumSize = CGSize(width: 40, height: 40)
        content.imageProperties.reservedLayoutSize = CGSize(width: 40, height: 40)
        content.imageProperties.cornerRadius = 9
        cell.accessoryType = UIApplication.shared.alternateIconName == choice.name ? .checkmark : .none
        cell.selectionStyle = .default
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !changing, UIApplication.shared.supportsAlternateIcons else { return }
        let choice = choices[indexPath.row]
        guard UIApplication.shared.alternateIconName != choice.name else { return }
        changing = true
        UIApplication.shared.setAlternateIconName(choice.name) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.changing = false
                self.tableView.reloadData()
                if let error {
                    let alert = UIAlertController(title: AppLanguage.text("Couldn’t change app icon"), message: error.localizedDescription, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }
}
