import SwiftUI
import UIKit

/// Run heavier detail work after UIKit has finished presenting the sheet.
struct ExerciseSheetPresentationCompletion: UIViewControllerRepresentable {
    var onPresented: () -> Void

    func makeUIViewController(context: Context) -> Controller {
        Controller(onPresented: onPresented)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onPresented = onPresented
    }

    final class Controller: UIViewController {
        var onPresented: () -> Void
        private var didNotify = false

        init(onPresented: @escaping () -> Void) {
            self.onPresented = onPresented
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func loadView() {
            view = UIView()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !didNotify else { return }
            didNotify = true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.view.window != nil else { return }
                self.onPresented()
            }
        }
    }
}

