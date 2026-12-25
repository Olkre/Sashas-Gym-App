import Foundation

/// How this device last signed in. Kept after sign-out so the welcome can point back to it.
enum LastSignIn {
    enum Method: String { case google, apple, email }

    static var defaults = UserDefaults.standard
    private static let methodKey = "FastGym.lastSignIn.method"
    private static let emailKey = "FastGym.lastSignIn.email"

    static var method: Method? { defaults.string(forKey: methodKey).flatMap(Method.init(rawValue:)) }
    /// The address last used with a password, to prefill the sign-in form.
    static var email: String? { defaults.string(forKey: emailKey) }

    static func record(_ method: Method, email: String? = nil) {
        defaults.set(method.rawValue, forKey: methodKey)
        if let email { defaults.set(email, forKey: emailKey) }
    }
}
