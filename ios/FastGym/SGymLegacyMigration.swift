import Foundation
import Security

/// One-time carryover from the SGym 2.x app (SwiftUI, `ios-legacy/`), which this app
/// replaces under the same bundle ID. Because the bundle ID and team are the
/// same, this app can read the keychain item and preferences SGym 2.x left
/// behind, so people stay signed in after the update.
struct SGymLegacyMigration {
    static let doneKey = "FastGym.sgymLegacyMigration.v1"
    static let legacyService = "com.oleksandrkre.sashasgymconvex.auth"
    static let legacyAccount = "currentSession"
    static let guestEmail = "test@gmail.com"

    enum Outcome: Equatable {
        case alreadyDone
        case nothingToMigrate
        case migratedSession
        case keptExistingSession
        /// The keychain was unavailable (for example, the device is still
        /// locked after a reboot). Try again on the next launch.
        case retryLater
    }

    var defaults: UserDefaults = .standard
    var legacyService: String = Self.legacyService
    var legacyAccount: String = Self.legacyAccount
    var loadCurrent: () throws -> TokenKeychain.SavedSession? = { try TokenKeychain.load() }
    var saveCurrent: (AuthTokens, Bool) throws -> Void = { try TokenKeychain.save($0, isDefault: $1) }

    @discardableResult
    func run() -> Outcome {
        guard !defaults.bool(forKey: Self.doneKey) else { return .alreadyDone }
        migratePreferences()
        let outcome = migrateSession()
        if outcome != .retryLater { defaults.set(true, forKey: Self.doneKey) }
        return outcome
    }

    /// Copies settings whose values mean the same thing in both apps. Values
    /// already set in this app win. Activity color and body-map anatomy live in
    /// the shared app group with the same keys, so they carry over by themselves.
    func migratePreferences() {
        let pairs = [
            ("SashasGym.weightUnit", WeightUnit.preferenceKey),
            ("SashasGym.saveWorkoutsToHealth", "FastGym.saveWorkoutsToHealth"),
        ]
        for (old, new) in pairs where defaults.object(forKey: new) == nil {
            if let value = defaults.object(forKey: old) { defaults.set(value, forKey: new) }
        }
    }

    func migrateSession() -> Outcome {
        // SGym 2.x could point at the test deployment. Its tokens only work there,
        // and this app starts on production, so only production sessions move.
        let oldEnvironment = defaults.string(forKey: "SashasGym.dataEnvironment") ?? "production"
        guard oldEnvironment == "production", Account.environment == .production else {
            return .nothingToMigrate
        }

        let current: TokenKeychain.SavedSession?
        do { current = try loadCurrent() } catch { return .retryLater }
        if current != nil { return .keptExistingSession }

        let read = readLegacy()
        if read.status == errSecInteractionNotAllowed { return .retryLater }
        let data = read.data ?? defaults.data(forKey: "SashasGym.authSession")
        guard let data, let tokens = try? JSONDecoder().decode(AuthTokens.self, from: data),
              !tokens.token.isEmpty, !tokens.refreshToken.isEmpty else {
            return .nothingToMigrate
        }
        // Save as a personal session. A bare token blob would otherwise decode as
        // the shared guest account, which is never restored after expiry.
        do { try saveCurrent(tokens, isLegacyGuest) } catch { return .retryLater }
        deleteLegacy()
        defaults.removeObject(forKey: "SashasGym.authSession")
        return .migratedSession
    }

    /// SGym 2.x cached the signed-in profile for display. Its guest button signs
    /// into the shared test account, which this app treats as the default account.
    private var isLegacyGuest: Bool {
        guard let data = defaults.data(forKey: "SashasGym.authUser"),
              let user = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let email = user["email"] as? String else { return false }
        return email.lowercased() == Self.guestEmail
    }

    private var legacyQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: legacyService,
         kSecAttrAccount as String: legacyAccount]
    }

    private func readLegacy() -> (data: Data?, status: OSStatus) {
        var query = legacyQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status == errSecSuccess ? result as? Data : nil, status)
    }

    private func deleteLegacy() {
        SecItemDelete(legacyQuery as CFDictionary)
    }
}
