import SwiftUI
import UIKit

/// Give UIKit ownership of the modal transition. Keep the hosted view stable
/// while it moves so selection changes cannot rebuild it halfway offscreen.
struct NativeSessionExerciseSheet<Detail: View>: UIViewControllerRepresentable {
    var isEnabled: Bool
    var isPresented: Bool
    var onDismiss: () -> Void
    @ViewBuilder var detail: () -> Detail

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.wantsPresentation = isPresented
        controller.isEnabled = isEnabled
        controller.makeDetail = detail
        controller.onDismiss = onDismiss
        controller.schedulePresentationUpdate()
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.isDismantled = true
        controller.wantsPresentation = false
        controller.dismiss(animated: false)
    }

    final class Controller: UIViewController, UISheetPresentationControllerDelegate {
        var wantsPresentation = false
        var isEnabled = false
        var makeDetail: (() -> Detail)?
        var onDismiss: () -> Void = {}
        private var hostedDetail: UIHostingController<Detail>?
        private var preparedDetail: UIHostingController<Detail>?
        private var isPresenting = false
        private var isDismissing = false
        var isDismantled = false
        private var updateScheduled = false

        override func loadView() {
            view = UIView()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            updatePresentation()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isEnabled, !self.wantsPresentation else { return }
                self.prepareDetail()
            }
        }

        private func prepareDetail() {
            guard preparedDetail == nil, let makeDetail, let window = view.window else { return }
            let host = UIHostingController(rootView: makeDetail())
            addChild(host)
            host.view.isHidden = true
            host.view.frame = window.bounds
            view.addSubview(host.view)
            host.didMove(toParent: self)
            host.view.layoutIfNeeded()
            preparedDetail = host
        }

        func schedulePresentationUpdate() {
            guard !updateScheduled, !isDismantled else { return }
            updateScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.updateScheduled = false
                guard !self.isDismantled else { return }
                self.updatePresentation()
            }
        }

        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
            // A ruler flick is an edit, even if its pan has a vertical component.
            func hasActiveRuler(in view: UIView) -> Bool {
                if let ruler = view as? FitnessValueRulerView, ruler.isInteracting { return true }
                return view.subviews.contains { hasActiveRuler(in: $0) }
            }
            return !hasActiveRuler(in: presentationController.presentedViewController.view)
        }

        func updatePresentation() {
            guard viewIfLoaded?.window != nil else { return }
            // UIKit can dismiss a sheet indirectly (for example when its presenter
            // shows an alert). Drop that detached host so the next tap can open again.
            if let hostedDetail, !isPresenting,
               hostedDetail.presentingViewController == nil {
                self.hostedDetail = nil
                isDismissing = false
                onDismiss()
                return
            }
            if wantsPresentation {
                guard !isDismissing, let makeDetail else { return }
                if let hostedDetail {
                    guard !isPresenting else { return }
                    hostedDetail.rootView = makeDetail()
                    return
                }
                let host = preparedDetail ?? UIHostingController(rootView: makeDetail())
                preparedDetail = nil
                if host.parent != nil {
                    host.willMove(toParent: nil)
                    host.view.removeFromSuperview()
                    host.removeFromParent()
                }
                host.view.isHidden = false
                host.rootView = makeDetail()
                host.modalPresentationStyle = .pageSheet
                host.view.backgroundColor = UIColor(AppTheme.exerciseBackground)
                if let sheet = host.sheetPresentationController {
                    sheet.detents = [.large()]
                    // No grabber: the close button and the native top-of-content
                    // pull dismiss; the icon takes the grabber's space.
                    sheet.prefersGrabberVisible = false
                    sheet.delegate = self
                }
                hostedDetail = host
                isPresenting = true
                present(host, animated: true) { [weak self] in
                    guard let self else { return }
                    self.isPresenting = false
                    if !self.wantsPresentation {
                        self.updatePresentation()
                    }
                }
            } else {
                guard let host = hostedDetail, !isPresenting, !isDismissing else { return }
                isDismissing = true
                host.dismiss(animated: true) { [weak self, weak host] in
                    guard let self, self.hostedDetail === host else { return }
                    self.hostedDetail = nil
                    self.isDismissing = false
                    self.onDismiss()
                    // A new request can arrive while the outgoing sheet finishes.
                    self.updatePresentation()
                }
            }
        }

        func presentationControllerWillDismiss(_ presentationController: UIPresentationController) {
            isDismissing = true
            presentationController.presentedViewController.transitionCoordinator?
                .notifyWhenInteractionChanges { [weak self] context in
                    if context.isCancelled {
                        self?.isDismissing = false
                    }
                }
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            guard presentationController.presentedViewController === hostedDetail else { return }
            hostedDetail = nil
            isDismissing = false
            onDismiss()
        }
    }
}

