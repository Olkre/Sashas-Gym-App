import Foundation

/// Backend metrics and comparisons always use pounds. Convert only at UI edges.
enum WeightUnit: String, CaseIterable, Codable {
    case pounds = "lb"
    case kilograms = "kg"

    static let preferenceKey = "FastGym.weightUnit"
    static let didChange = Notification.Name("FastGym.weightUnitChanged")
    static var current: WeightUnit {
        get { WeightUnit(rawValue: UserDefaults.standard.string(forKey: preferenceKey) ?? "") ?? .pounds }
        set {
            guard current != newValue else { return }
            UserDefaults.standard.set(newValue.rawValue, forKey: preferenceKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }
    var title: String { self == .pounds ? "Pounds (lb)" : "Kilograms (kg)" }
    var rulerUnit: FitnessRulerUnit { self == .pounds ? .pounds : .kilograms }
    func display(pounds: Double) -> Double { self == .pounds ? pounds : pounds * 0.45359237 }
    func pounds(fromDisplayed value: Double) -> Double { self == .pounds ? value : value / 0.45359237 }
    static func value(_ pounds: Double) -> String { Format.load(current.display(pounds: pounds)) }
    static func text(_ pounds: Double) -> String { "\(value(pounds)) \(current.rawValue)" }
}
