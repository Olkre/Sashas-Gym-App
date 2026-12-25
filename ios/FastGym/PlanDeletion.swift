import UIKit

extension Notification.Name {
    static let workoutPlanDeleted = Self("workoutPlanDeleted")
    static let workoutPlanRestored = Self("workoutPlanRestored")
    /// A saved plan was added to a workout and archived; it leaves Home's planned workouts.
    static let workoutPlanArchived = Self("workoutPlanArchived")
}

/// Shared confirmation and Undo for Home, the Plans library, and plan detail.
@MainActor
enum PlanDeletion {
    private static weak var activeToast: UndoToast?

    static func action(_ handler: @escaping () -> Void) -> UIAction {
        UIAction(title: AppLanguage.text("Delete plan"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
            handler()
        }
    }

    static func accessibilityAction(title: String, handler: @escaping () -> Void) -> UIAccessibilityCustomAction {
        UIAccessibilityCustomAction(name: String(format: AppLanguage.text("Delete plan: %@"), title)) { _ in
            handler()
            return true
        }
    }

    static func confirm(
        id: String, title: String, store: GymStore, from source: UIViewController,
        onBusy: ((Bool) -> Void)? = nil, popOnSuccess: Bool = false
    ) {
        guard source.presentedViewController == nil, let navigation = source.navigationController else { return }
        let alert = UIAlertController(
            title: AppLanguage.text("Delete plan?"),
            message: String(format: AppLanguage.text("“%@” will be removed from your plans."), title),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: AppLanguage.text("Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: AppLanguage.text("Delete plan"), style: .destructive) { [weak navigation] _ in
            onBusy?(true)
            Task { [weak navigation, weak source] in
                defer { onBusy?(false) }
                let args = ["plannedWorkoutId": id, "deletionToken": UUID().uuidString]
                do {
                    try await store.coachMutation("plannedWorkouts:deleteMine", args: args)
                    NotificationCenter.default.post(name: .workoutPlanDeleted, object: store, userInfo: ["id": id])
                    guard let navigation else { return }
                    if popOnSuccess, let source, navigation.topViewController === source {
                        navigation.popViewController(animated: true)
                        if let transition = navigation.transitionCoordinator,
                           transition.animate(alongsideTransition: nil, completion: { [weak navigation] _ in
                               if let navigation { showUndo(title: title, store: store, args: args, in: navigation) }
                           }) {
                            return
                        }
                    }
                    showUndo(title: title, store: store, args: args, in: navigation)
                } catch {
                    navigation?.topViewController?.showFeatureError(error)
                }
            }
        })
        source.present(alert, animated: true)
    }

    private static func showUndo(title: String, store: GymStore, args: [String: String], in navigation: UINavigationController) {
        guard let visible = navigation.topViewController, let host = navigation.view, host.window != nil else { return }
        activeToast?.removeFromSuperview()
        let toast = UndoToast()
        activeToast = toast
        toast.configure(symbol: "trash.fill", action: AppLanguage.text("Undo"), actionSymbol: "arrow.uturn.backward")
        toast.show(message: AppLanguage.text("Plan deleted"), undoLabel: String(format: AppLanguage.text("Undo deleting plan: %@"), title))
        toast.translatesAutoresizingMaskIntoConstraints = false
        toast.alpha = 0
        let home = visible as? HomeViewController
        let container = home?.view ?? host
        container.addSubview(toast)
        let bottom = home?.planUndoBottomAnchor ?? host.safeAreaLayoutGuide.bottomAnchor
        NSLayoutConstraint.activate([
            toast.leadingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            toast.trailingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            toast.bottomAnchor.constraint(equalTo: bottom, constant: home != nil ? -8 : -(visible.additionalSafeAreaInsets.bottom + 12)),
        ])
        toast.onDismiss = { [weak toast] in toast?.removeFromSuperview() }
        toast.onUndo = { [weak navigation, weak toast] in
            toast?.removeFromSuperview()
            Task {
                do {
                    try await store.coachMutation("plannedWorkouts:restoreMine", args: args)
                    NotificationCenter.default.post(name: .workoutPlanRestored, object: store)
                    UIAccessibility.post(notification: .announcement, argument: AppLanguage.text("Plan restored."))
                } catch {
                    navigation?.topViewController?.showFeatureError(error)
                }
            }
        }
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.22) { toast.alpha = 1 }
        UIAccessibility.post(notification: .announcement, argument: AppLanguage.text("Plan deleted. Undo available."))
        let timeout: Duration = UIAccessibility.isVoiceOverRunning ? .seconds(15) : .seconds(6)
        Task { [weak toast] in
            try? await Task.sleep(for: timeout)
            guard let toast, toast.superview != nil else { return }
            toast.isUserInteractionEnabled = false
            UIView.animate(withDuration: 0.18) { toast.alpha = 0 } completion: { _ in toast.removeFromSuperview() }
        }
    }
}
