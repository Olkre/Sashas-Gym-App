import SwiftUI

class CustomHostingView: UIHostingController<ToastView> {
    var isStatusBarHidden = false {
        didSet { setNeedsStatusBarAppearanceUpdate() }
    }

    override var prefersStatusBarHidden: Bool {
        isStatusBarHidden
    }
}
