import Foundation

@main
struct ToastLifecycleRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("ios-legacy/SGym/Components/DynamicToast/ToastView.swift")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read ToastView.swift\n", stderr)
            exit(1)
        }

        let requirements = [
            ".onDisappear(perform: releaseOverlayIfOwned)",
            "dismissTask?.cancel()",
            "overlayWindow.toast = nil",
            "overlayController?.isStatusBarHidden = false",
            "overlayWindow.isHidden = true",
        ]
        for requirement in requirements where !source.contains(requirement) {
            fputs("FAIL: missing toast teardown: \(requirement)\n", stderr)
            exit(1)
        }
        print("Toast lifecycle regression passed.")
    }
}
