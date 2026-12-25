import Foundation

enum AppLanguage: String, CaseIterable {
    case system, english, ukrainian

    private static let preferenceKey = "FastGymAppLanguage"

    static var current: AppLanguage {
        get { AppLanguage(rawValue: UserDefaults.standard.string(forKey: preferenceKey) ?? "") ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: preferenceKey) }
    }

    var title: String {
        switch self {
        case .system: AppLanguage.text("System default")
        case .english: "English"
        case .ukrainian: "Українська"
        }
    }

    static var locale: Locale {
        switch current {
        case .system: .autoupdatingCurrent
        case .english: Locale(identifier: "en")
        case .ukrainian: Locale(identifier: "uk")
        }
    }

    static var usesUkrainian: Bool {
        switch current {
        case .ukrainian: true
        case .english: false
        case .system: Bundle.main.preferredLocalizations.first?.hasPrefix("uk") == true
        }
    }

    static func countUnit(_ count: Int, english: (String, String), ukrainian: (String, String, String),
                          usesUkrainian: Bool = Self.usesUkrainian) -> String {
        guard usesUkrainian else { return count == 1 ? english.0 : english.1 }
        let lastTwo = abs(count % 100)
        if (11...14).contains(lastTwo) { return ukrainian.2 }
        switch abs(count % 10) {
        case 1: return ukrainian.0
        case 2...4: return ukrainian.1
        default: return ukrainian.2
        }
    }

    static func text(_ key: String) -> String {
        let bundle: Bundle
        switch current {
        case .system: bundle = .main
        case .english, .ukrainian:
            let code = current == .english ? "en" : "uk"
            bundle = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }

    static func displayName(_ name: String, category: String) -> String {
        let key = "\(category).\(name)"
        let translated = text(key)
        return translated == key ? name : translated
    }
}
