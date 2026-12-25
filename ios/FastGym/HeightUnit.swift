import Foundation

/// Height is stored in centimeters on the backend; convert only at UI edges.
enum HeightUnit: String, CaseIterable, Codable {
    case inches = "in"
    case centimeters = "cm"

    static let preferenceKey = "FastGym.heightUnit"
    static let didChange = Notification.Name("FastGym.heightUnitChanged")

    static var current: HeightUnit {
        get { HeightUnit(rawValue: UserDefaults.standard.string(forKey: preferenceKey) ?? "") ?? .centimeters }
        set {
            guard current != newValue else { return }
            UserDefaults.standard.set(newValue.rawValue, forKey: preferenceKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    var title: String { self == .inches ? "Inches (in)" : "Centimeters (cm)" }
    func display(centimeters: Double) -> Double { self == .inches ? centimeters / 2.54 : centimeters }
    func centimeters(fromDisplayed value: Double) -> Double { self == .inches ? value * 2.54 : value }
}
