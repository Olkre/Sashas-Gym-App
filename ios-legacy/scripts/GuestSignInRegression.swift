import Foundation

@main
struct GuestSignInRegression {
    static func main() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let view = try String(contentsOf: root.appendingPathComponent("ios-legacy/SGym/Other/Auth/AuthFlowViews.swift"), encoding: .utf8)
        let model = try String(contentsOf: root.appendingPathComponent("ios-legacy/SGym/Other/Auth/AuthViewModel.swift"), encoding: .utf8)
        guard let start = view.range(of: "title: viewModel.isSubmitting ? \"Signing in…\" : \"Sign in as guest\""),
              let end = view.range(of: ".accessibilityIdentifier(\"auth.signInAsGuest\")", range: start.upperBound..<view.endIndex) else {
            fatalError("Guest action must be accessible on the welcome screen")
        }
        let action = view[start.lowerBound..<end.upperBound]
        precondition(action.contains("await viewModel.signInWithPassword("), "Guest must use normal password authentication")
        precondition(action.contains("isDisabled: viewModel.isSubmitting || viewModel.isAppleSubmitting || viewModel.isGoogleSubmitting"), "Guest must prevent concurrent sign-in attempts")
        precondition(!action.contains("viewModel.user =") && !action.contains("authToken ="), "Guest must not manufacture a local authenticated session")
        let passwordFlow = model.components(separatedBy: "func signInWithPassword")[1].components(separatedBy: "func signUpWithPassword")[0]
        precondition(passwordFlow.contains("path: \"auth:signIn\"") && passwordFlow.contains("provider: \"password\""))
        precondition(passwordFlow.contains("try await finishSignIn(with: tokens)"), "Guest must require server-issued tokens")
        print("PASS: guest action uses server password auth, requires tokens, and prevents concurrent sign-in")
    }
}
