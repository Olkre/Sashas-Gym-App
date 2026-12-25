import XCTest
import Security
@testable import FastGym

/// Covers the one-time carryover from SGym 2.x. Uses a private defaults suite
/// and a unique keychain service, so it never touches real sessions.
final class SGymLegacyMigrationTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var service: String!
    private var saved: (tokens: AuthTokens, isDefault: Bool)?
    private var current: TokenKeychain.SavedSession?

    override func setUp() {
        suite = "SGymLegacyMigrationTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        service = "space.sgym.fastgym.tests.legacy.\(UUID().uuidString)"
        saved = nil
        current = nil
    }

    override func tearDown() {
        SecItemDelete(legacyQuery as CFDictionary)
        defaults.removePersistentDomain(forName: suite)
    }

    private var legacyQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service!,
         kSecAttrAccount as String: SGymLegacyMigration.legacyAccount]
    }

    private func migration() -> SGymLegacyMigration {
        var m = SGymLegacyMigration()
        m.defaults = defaults
        m.legacyService = service
        m.loadCurrent = { [unowned self] in current }
        m.saveCurrent = { [unowned self] tokens, isDefault in saved = (tokens, isDefault) }
        return m
    }

    private func storeLegacy(_ json: String) throws {
        var item = legacyQuery
        item[kSecValueData as String] = Data(json.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        try XCTSkipIf(status == errSecMissingEntitlement, "Keychain needs a signed test host")
        XCTAssertEqual(status, errSecSuccess)
    }

    private func legacyExists() -> Bool {
        SecItemCopyMatching(legacyQuery as CFDictionary, nil) == errSecSuccess
    }

    func testMovesSGymSessionAsPersonalAccountAndDeletesOldItem() throws {
        try storeLegacy(#"{"token":"jwt","refreshToken":"refresh"}"#)
        XCTAssertEqual(migration().run(), .migratedSession)
        XCTAssertEqual(saved?.tokens, AuthTokens(token: "jwt", refreshToken: "refresh"))
        XCTAssertEqual(saved?.isDefault, false, "A migrated personal account must be restorable")
        XCTAssertFalse(legacyExists())
        XCTAssertTrue(defaults.bool(forKey: SGymLegacyMigration.doneKey))
        XCTAssertEqual(migration().run(), .alreadyDone)
    }

    func testSGymGuestSessionStaysTheSharedAccount() throws {
        try storeLegacy(#"{"token":"jwt","refreshToken":"refresh"}"#)
        defaults.set(Data(#"{"id":"u1","email":"Test@gmail.com"}"#.utf8), forKey: "SashasGym.authUser")
        XCTAssertEqual(migration().run(), .migratedSession)
        XCTAssertEqual(saved?.isDefault, true)
    }

    func testExistingSessionWinsAndOldItemIsKept() throws {
        try storeLegacy(#"{"token":"old","refreshToken":"old"}"#)
        current = .init(tokens: .init(token: "new", refreshToken: "new"), isDefault: false)
        XCTAssertEqual(migration().run(), .keptExistingSession)
        XCTAssertNil(saved)
    }

    func testTestDeploymentSessionIsNotMoved() throws {
        try storeLegacy(#"{"token":"jwt","refreshToken":"refresh"}"#)
        defaults.set("test", forKey: "SashasGym.dataEnvironment")
        XCTAssertEqual(migration().run(), .nothingToMigrate)
        XCTAssertNil(saved)
    }

    func testOlderUserDefaultsSessionIsMoved() {
        defaults.set(Data(#"{"token":"jwt","refreshToken":"refresh"}"#.utf8), forKey: "SashasGym.authSession")
        XCTAssertEqual(migration().run(), .migratedSession)
        XCTAssertEqual(saved?.tokens.token, "jwt")
        XCTAssertNil(defaults.data(forKey: "SashasGym.authSession"))
    }

    func testFailedSaveRetriesNextLaunch() throws {
        try storeLegacy(#"{"token":"jwt","refreshToken":"refresh"}"#)
        var m = migration()
        m.saveCurrent = { _, _ in throw ConvexError(message: "locked") }
        XCTAssertEqual(m.run(), .retryLater)
        XCTAssertFalse(defaults.bool(forKey: SGymLegacyMigration.doneKey))
        XCTAssertTrue(legacyExists())
    }

    func testPreferencesCarryOverWithoutOverwriting() {
        defaults.set("kg", forKey: "SashasGym.weightUnit")
        defaults.set(true, forKey: "SashasGym.saveWorkoutsToHealth")
        defaults.set(false, forKey: "FastGym.saveWorkoutsToHealth")
        migration().migratePreferences()
        XCTAssertEqual(defaults.string(forKey: WeightUnit.preferenceKey), "kg")
        XCTAssertEqual(defaults.bool(forKey: "FastGym.saveWorkoutsToHealth"), false)
    }

    func testProductionHealthExportsUseSGymSyncIdentifier() {
        let host = Account.Environment.production.deployment.host!
        XCTAssertEqual(FastHealthExport.syncIdentifier(sessionID: "abc", namespace: "\(host):user:1"), "abc",
                       "Production must match SGym 2.x so earlier exports are updated, not duplicated")
        let testHost = Account.Environment.test.deployment.host!
        XCTAssertEqual(FastHealthExport.syncIdentifier(sessionID: "abc", namespace: "\(testHost):test:user:1"), "\(testHost):test:user:1:abc")
    }
}
