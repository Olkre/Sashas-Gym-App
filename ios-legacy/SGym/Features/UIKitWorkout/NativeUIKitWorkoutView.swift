import SwiftUI
import UIKit

/// The native session container retains lifecycle, summary, authentication,
/// partner refresh, and persistence; this representable supplies its UIKit UI.
struct NativeUIKitWorkoutView: UIViewControllerRepresentable {
    let viewModel: ExerciseHomeViewModel
    let sessionStore: WorkoutSessionStore
    let refreshAuthToken: () async -> String?
    let bodyMapGender: BodyMapGender
    let settings: [SessionToolbarAction]
    let persistAddedExercise: (AppCardItem) -> AppCardItem?
    let persistRemovedExercise: (AppCardItem) -> Void
    let persistStorage: (AppCardItem, WorkoutRowsStorage) -> Void
    let finish: () async -> Void
    let dismiss: () -> Void

    final class Coordinator {
        let adapter: NativeWorkoutAdapter
        init(_ view: NativeUIKitWorkoutView) {
            adapter = NativeWorkoutAdapter(viewModel: view.viewModel, sessionStore: view.sessionStore, refreshToken: view.refreshAuthToken)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UINavigationController {
        configure(context.coordinator.adapter)
        let controller = FWSessionViewController(store: context.coordinator.adapter)
        let navigation = UINavigationController(rootViewController: controller)
        navigation.view.backgroundColor = FWTheme.exerciseBackground
        return navigation
    }
    func updateUIViewController(_ controller: UINavigationController, context: Context) {
        configure(context.coordinator.adapter)
        context.coordinator.adapter.notify()
        controller.viewControllers.first?.navigationItem.rightBarButtonItems?.first?.menu = context.coordinator.adapter.settingsMenu
    }
    static func dismantleUIViewController(_ controller: UINavigationController, coordinator: Coordinator) {
        controller.view.endEditing(true)
        coordinator.adapter.sessionStore.exerciseRemoval.commit()
    }
    private func configure(_ adapter: NativeWorkoutAdapter) {
        adapter.bodyMapGender = bodyMapGender
        adapter.persistStorage = persistStorage
        adapter.persistAddedExercise = persistAddedExercise
        adapter.persistRemovedExercise = persistRemovedExercise
        adapter.finishWorkout = finish
        adapter.dismissWorkout = dismiss
        adapter.settingsMenu = UIMenu(children: settings.flatMap { action -> [UIMenuElement] in
            if !action.menuItems.isEmpty { return action.menuItems.map(Self.menuItem) }
            return [UIAction(title: action.accessibilityLabel, image: UIImage(systemName: action.systemImage), attributes: action.isDisabled ? .disabled : []) { _ in action.action() }]
        })
    }
    private static func menuItem(_ item: SessionToolbarMenuItem) -> UIMenuElement {
        if !item.submenuItems.isEmpty {
            return UIMenu(title: item.title, image: UIImage(systemName: item.systemImage), children: item.submenuItems.map(menuItem))
        }
        return UIAction(title: item.title, image: UIImage(systemName: item.systemImage), attributes: item.role == .destructive ? .destructive : []) { _ in item.action() }
    }
}
