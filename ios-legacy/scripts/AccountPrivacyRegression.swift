import Foundation

@main
struct AccountPrivacyRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let usersPath = root.appendingPathComponent("convex/users.ts")
        let authPath = root.appendingPathComponent("ios-legacy/SGym/Other/Auth/AuthViewModel.swift")
        guard let users = try? String(contentsOf: usersPath, encoding: .utf8),
              let auth = try? String(contentsOf: authPath, encoding: .utf8) else {
            fputs("FAIL: could not read account sources\n", stderr)
            exit(1)
        }

        let privateFunctions = [
            "list = internalQuery",
            "copyWorkoutDataForTestUser = internalMutation",
            "listSignInProfiles = internalQuery",
            "getByEmail = internalQuery",
            "getSignInGuidanceByEmail = internalQuery",
            "create = internalMutation",
            "upsertByEmail = internalMutation",
        ]
        for requirement in privateFunctions where !users.contains(requirement) {
            fputs("FAIL: account endpoint remains public: \(requirement)\n", stderr)
            exit(1)
        }
        guard !auth.contains("path: \"users:listSignInProfiles\"") &&
                !auth.contains("path: \"users:getSignInGuidanceByEmail\"") else {
            fputs("FAIL: sign-in must not download or enumerate the account directory\n", stderr)
            exit(1)
        }

        print("Account privacy regression passed.")
    }
}
