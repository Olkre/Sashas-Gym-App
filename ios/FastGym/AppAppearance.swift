import UIKit

/// Keeps the app light or dark whatever the device uses, or follows the device (the default).
enum AppAppearance: String, CaseIterable {
    case system, light, dark

    static let preferenceKey = "FastGym.appearance"
    static let didChange = Notification.Name("FastGym.appearanceDidChange")

    static var current: AppAppearance {
        get { UserDefaults.standard.string(forKey: preferenceKey).flatMap(AppAppearance.init(rawValue:)) ?? .system }
        set {
            guard newValue != current else { return }
            UserDefaults.standard.set(newValue.rawValue, forKey: preferenceKey)
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { apply(to: scene) }
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    /// English title; show it through `AppLanguage.text`.
    var title: String {
        switch self {
        case .system: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// A scene-wide override reaches every window, including sheets and overlays added later.
    static func apply(to scene: UIWindowScene) {
        if current == .system {
            scene.traitOverrides.remove(UITraitUserInterfaceStyle.self)
        } else {
            scene.traitOverrides.userInterfaceStyle = current.style
        }
    }
}
