import UIKit

/// All presentations host the same pager and durable workout store.
enum ExercisePresentationStyle: String, CaseIterable {
    case sheet, push, fullScreen, fade
    static let preferenceKey = "FastGym.exercisePresentation"
    static var current: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: preferenceKey) ?? "") ?? .sheet
    }
    var title: String {
        switch self {
        case .sheet: "Sheet"
        case .push: "Push"
        case .fullScreen: "Full screen"
        case .fade: "Fade"
        }
    }
    @MainActor func present(_ controller: UIViewController, from owner: UIViewController, animated: Bool = true) {
        let animated = animated && !UIAccessibility.isReduceMotionEnabled
        if self == .push, let navigation = owner as? UINavigationController ?? owner.navigationController {
            controller.hidesBottomBarWhenPushed = true
            navigation.pushViewController(controller, animated: animated)
            return
        }
        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = self == .sheet ? .pageSheet : .fullScreen
        if self == .fade { navigation.modalTransitionStyle = .crossDissolve }
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = false
        }
        owner.present(navigation, animated: animated)
    }
}
