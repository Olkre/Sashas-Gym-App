// Reused from ios/FastGym/StartTimePickerViewController.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// SGym's start-time sheet: a wheel of hours and minutes with Cancel and Save.
final class FWStartTimePickerViewController: UIViewController {
    private let picker = UIDatePicker()
    private let onSave: (Date) -> Void

    init(start: Date, onSave: @escaping (Date) -> Void) {
        self.onSave = onSave
        super.init(nibName: nil, bundle: nil)
        picker.date = start
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Wrapped in a navigation controller for the bar buttons, sized like SGym's sheet.
    static func sheet(start: Date, onSave: @escaping (Date) -> Void) -> UIViewController {
        let navigation = UINavigationController(rootViewController: FWStartTimePickerViewController(start: start, onSave: onSave))
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.custom(identifier: .init("startTime")) { _ in 320 }]
            sheet.prefersGrabberVisible = true
        }
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        title = "Start time"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .save, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            let date = self.picker.date
            self.dismiss(animated: true)
            self.onSave(date)
        })

        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .wheels
        // A start in the future would show negative elapsed time.
        picker.maximumDate = Date()
        picker.accessibilityLabel = "Start time"
        picker.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(picker)
        NSLayoutConstraint.activate([
            picker.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            picker.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
        ])
    }
}
