import Foundation

enum Account {
    enum Environment: String, CaseIterable {
        case production, test
        var title: String { rawValue.capitalized }
        var deployment: URL {
            let production = Account.requiredURL("SGYM_CONVEX_URL")
            let test = Account.requiredURL("SGYM_CONVEX_TEST_URL")
            guard production.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) != test.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) else {
                fatalError("SGYM_CONVEX_URL and SGYM_CONVEX_TEST_URL must be different deployments.")
            }
            return self == .production ? production : test
        }
    }
    private static func requiredURL(_ key: String) -> URL {
        let raw = ProcessInfo.processInfo.environment[key] ?? Bundle.main.object(forInfoDictionaryKey: key) as? String
        guard let url = configuredURL(raw) else {
            fatalError("Set a valid HTTPS \(key) in the FastGym build settings or launch environment before running the app.")
        }
        return url
    }
    static func configuredURL(_ raw: String?) -> URL? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              let components = URLComponents(string: raw),
              components.scheme?.lowercased() == "https", components.host != nil,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/" else { return nil }
        return components.url
    }
    static var environment: Environment {
        get { Environment(rawValue: UserDefaults.standard.string(forKey: "FastGym.dataEnvironment") ?? "") ?? .production }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "FastGym.dataEnvironment") }
    }
    static var deployment: URL { environment.deployment }
    // Preserve existing production journals and login keys during upgrade.
    static func scoped(_ key: String, deployment: URL) -> String {
        deployment == Environment.test.deployment ? "test:\(key)" : key
    }
}
