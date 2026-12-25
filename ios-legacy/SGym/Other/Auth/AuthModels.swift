import Foundation
import Security

struct AuthStore {
    private let userKey = "SashasGym.authUser"
    private let legacyAuthSessionKey = "SashasGym.authSession"
    private let lastUserIDKey = "SashasGym.lastUserID"
    private let hasSessionKey = "SashasGym.hasAuthSession"
    private let defaults = UserDefaults.standard

    var user: AppUser? {
        guard let data = defaults.data(forKey: userKey) else {
            return nil
        }

        return try? JSONDecoder().decode(AppUser.self, from: data)
    }

    /// Display-only state. Credentials must still be restored before enabling Home.
    var cachedLaunchUser: AppUser? {
        // Older builds have no marker, but clear the cached user on sign-out.
        guard defaults.object(forKey: hasSessionKey) as? Bool != false else { return nil }
        return user
    }

    func loadAuthSession() async -> AuthSession? {
        // Keychain access can block. Keep it off the thread drawing cached Home.
        let data = await Task.detached(priority: .userInitiated) {
            AuthSessionKeychain.load()
        }.value
        if let data {
            let session = try? JSONDecoder().decode(AuthSession.self, from: data)
            defaults.set(session != nil, forKey: hasSessionKey)
            return session
        }

        // Migrate sessions saved by earlier builds without making users sign in
        // again. Display caches stay in UserDefaults; credentials do not.
        guard let legacyData = defaults.data(forKey: legacyAuthSessionKey),
              let session = try? JSONDecoder().decode(AuthSession.self, from: legacyData) else {
            defaults.set(false, forKey: hasSessionKey)
            return nil
        }

        if AuthSessionKeychain.save(legacyData) {
            defaults.removeObject(forKey: legacyAuthSessionKey)
        }
        defaults.set(true, forKey: hasSessionKey)
        return session
    }

    var lastUserID: AppUser.ID? {
        defaults.string(forKey: lastUserIDKey)
    }

    func saveUser(_ user: AppUser) {
        guard let data = try? JSONEncoder().encode(user) else {
            return
        }

        defaults.set(data, forKey: userKey)
    }

    func saveAuthSession(_ authSession: AuthSession) {
        guard let data = try? JSONEncoder().encode(authSession) else {
            return
        }

        if AuthSessionKeychain.save(data) {
            defaults.removeObject(forKey: legacyAuthSessionKey)
            defaults.set(true, forKey: hasSessionKey)
        }
    }

    func saveLastUserID(_ id: AppUser.ID) {
        defaults.set(id, forKey: lastUserIDKey)
    }

    func clearUser() {
        defaults.removeObject(forKey: userKey)
    }

    func clearAuthSession() {
        defaults.set(false, forKey: hasSessionKey)
        AuthSessionKeychain.clear()
        defaults.removeObject(forKey: legacyAuthSessionKey)
    }
}

private nonisolated enum AuthSessionKeychain {
    private static let service = Bundle.main.bundleIdentifier.map { "\($0).auth" } ?? "SashasGym.auth"
    private static let account = "currentSession"

    static func load() -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return nil
        }
        return result as? Data
    }

    @discardableResult
    static func save(_ data: Data) -> Bool {
        let attributes = [kSecValueData as String: data]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)

        if status == errSecSuccess {
            return true
        }
        guard status == errSecItemNotFound else { return false }

        var item = baseQuery
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

struct AppUser: Codable, Identifiable, Equatable {
    let id: String
    let username: String?
    let name: String?
    let email: String
    let image: String?
    /// The anatomy used when rendering this user's body map.
    let isPrivate: Bool?
    let gender: String?

    var bodyMapGender: BodyMapGender {
        // Older `users:me` responses did not include this field. Keep the
        // last explicit account choice in that case rather than resetting the
        // map to male every time the profile is refreshed.
        BodyMapGender(
            profileValue: gender
                ?? UserDefaults.standard.string(forKey: "SashasGym.bodyMapGender")
        )
    }

    var displayName: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }

        if let username, !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return username
        }

        return email.split(separator: "@").first.map(String.init) ?? "User"
    }

    var initials: String {
        let parts = displayName
            .split(whereSeparator: { $0.isWhitespace || $0 == "." || $0 == "_" || $0 == "-" })
            .map(String.init)

        let letters = parts.prefix(2).compactMap(\.first)
        let text = String(letters).uppercased()
        return text.isEmpty ? "U" : text
    }

    private enum CodingKeys: String, CodingKey {
        case convexID = "_id"
        case id
        case username
        case name
        case email
        case image
        case imageUrl
        case profileImageUrl
        case isPrivate
        case gender
        case bodyMapGender
        case profileGender
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .convexID)
            ?? container.decode(String.self, forKey: .id)
        username = try container.decodeIfPresent(String.self, forKey: .username)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        image = try container.decodeIfPresent(String.self, forKey: .profileImageUrl)
            ?? container.decodeIfPresent(String.self, forKey: .imageUrl)
            ?? container.decodeIfPresent(String.self, forKey: .image)
        isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate)
        gender = try container.decodeIfPresent(String.self, forKey: .gender)
            ?? container.decodeIfPresent(String.self, forKey: .bodyMapGender)
            ?? container.decodeIfPresent(String.self, forKey: .profileGender)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(username, forKey: .username)
        try container.encodeIfPresent(name, forKey: .name)
        try container.encode(email, forKey: .email)
        try container.encodeIfPresent(image, forKey: .image)
        try container.encodeIfPresent(isPrivate, forKey: .isPrivate)
        try container.encodeIfPresent(gender, forKey: .gender)
    }
}

struct SignInProfile: Decodable, Identifiable, Equatable {
    let id: String
    let username: String?
    let name: String
    let email: String
    let imageUrl: String?
    let rank: Int?
    let supportsPasswordSignIn: Bool
    let supportsAppleSignIn: Bool
    let supportsGoogleSignIn: Bool

    var displayName: String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            return trimmedName
        }

        return email.split(separator: "@").first.map(String.init) ?? "User"
    }

    var initials: String {
        let parts = displayName
            .split(whereSeparator: { $0.isWhitespace || $0 == "." || $0 == "_" || $0 == "-" })
            .map(String.init)

        let letters = parts.prefix(2).compactMap(\.first)
        let text = String(letters).uppercased()
        return text.isEmpty ? "U" : text
    }

    private enum CodingKeys: String, CodingKey {
        case convexID = "_id"
        case id
        case username
        case name
        case email
        case imageUrl
        case rank
        case supportsPasswordSignIn
        case supportsAppleSignIn
        case supportsGoogleSignIn
    }

    init(cachedUser: AppUser) {
        id = cachedUser.id
        username = cachedUser.username
        name = cachedUser.displayName
        email = cachedUser.email
        imageUrl = cachedUser.image
        rank = nil
        supportsPasswordSignIn = false
        supportsAppleSignIn = false
        supportsGoogleSignIn = false
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .convexID)
            ?? container.decode(String.self, forKey: .id)
        username = try container.decodeIfPresent(String.self, forKey: .username)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        email = try container.decode(String.self, forKey: .email)
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl)
        rank = try container.decodeIfPresent(Int.self, forKey: .rank)
        supportsPasswordSignIn = try container.decodeIfPresent(Bool.self, forKey: .supportsPasswordSignIn) ?? false
        supportsAppleSignIn = try container.decodeIfPresent(Bool.self, forKey: .supportsAppleSignIn) ?? false
        supportsGoogleSignIn = try container.decodeIfPresent(Bool.self, forKey: .supportsGoogleSignIn) ?? false
    }
}

struct SignInGuidance: Decodable {
    let accountExists: Bool
    let supportsPasswordSignIn: Bool
    let supportsAppleSignIn: Bool
    let supportsGoogleSignIn: Bool
}

enum OAuthProvider: String {
    case apple
    case google

    var displayName: String {
        switch self {
        case .apple:
            "Apple"
        case .google:
            "Google"
        }
    }
}

struct AuthSession: Codable {
    let token: String
    let refreshToken: String
}

struct ConvexAuthSignInResponse: Decodable {
    let redirect: URL?
    let verifier: String?
    let tokens: AuthSession?
    let started: Bool?
}

struct ConvexDiscardResponse: Decodable {}

struct OAuthCallback {
    let code: String

    init(url: URL) throws {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if let error = components?.queryItems?.first(where: { $0.name == "error_description" || $0.name == "error" })?.value,
           !error.isEmpty {
            throw AuthError.message(error)
        }

        guard let code = components?.queryItems?.first(where: { $0.name == "code" })?.value,
              !code.isEmpty else {
            throw AuthError.message("The sign-in callback did not include a code.")
        }

        self.code = code
    }
}

enum AuthError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let message):
            message
        }
    }
}

enum DataEnvironment: String, CaseIterable, Identifiable {
    case test
    case production

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .test: "Test"
        case .production: "Production"
        }
    }
}

enum ConvexConfiguration {
    static let dataEnvironmentKey = "SashasGym.dataEnvironment"

    static var defaultEnvironment: DataEnvironment {
        .production
    }

    static var dataEnvironment: DataEnvironment {
        guard let rawValue = UserDefaults.standard.string(forKey: dataEnvironmentKey),
              let environment = DataEnvironment(rawValue: rawValue) else {
            return defaultEnvironment
        }
        return environment
    }

    static var deploymentURL: URL {
        switch dataEnvironment {
        case .test:
            URL(string: "https://giant-bat-945.convex.cloud")!
        case .production:
            URL(string: "https://cheerful-egret-677.convex.cloud")!
        }
    }

    static let oauthCallbackScheme = "sgymapp"
    static let oauthRedirectURL = URL(string: "\(oauthCallbackScheme)://auth")!
}
