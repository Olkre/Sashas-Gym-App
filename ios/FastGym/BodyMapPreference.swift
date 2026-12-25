import Foundation

/// Anatomy is refreshed from the signed-in profile; no training data is stored here.
@MainActor
enum BodyMapPreference {
    private static var account: String?
    static func activate(account: String?) {
        self.account = account
        current = BodyMapGender(profileValue: account.flatMap { UserDefaults.standard.string(forKey: "FastGym.anatomy.\($0)") })
    }
    static func deactivate() {
        account = nil
        current = .male
    }
    static let didChange = Notification.Name("FastGym.bodyMapAnatomyDidChange")
    static var current: BodyMapGender = .male {
        didSet {
            if let account { UserDefaults.standard.set(current.rawValue, forKey: "FastGym.anatomy.\(account)") }
            guard current != oldValue else { return }
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }
}
