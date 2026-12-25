import Foundation

/// Home's own data (calendar, streak, recent sessions, community and this
/// week's body map), kept so Home opens complete without a connection.
/// The workout, catalog and weekly targets live in `DiskCache`.
enum HomeCache {
    struct Snapshot: Codable {
        var account: String
        var summary: CalendarSummary?
        var recent: [RecentSession]?
        var community: [CommunityActivity]?
        var ranks: [String: Int]
        var week: Date?
        var weekUsage: [MuscleUsage]?
        var startWith: StarterRecommendations? = nil
    }

    struct StarterRecommendations: Codable {
        var day: String
        var answer: NextExercises
    }

    private static var url: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "fastgym-home-v1.json")
    }

    /// The saved snapshot, only when it belongs to `account`.
    static func load(account: String?) -> Snapshot? {
        guard let account, let url, let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              snapshot.account == account else { return nil }
        return snapshot
    }

    static func save(_ snapshot: Snapshot) {
        Task.detached(priority: .utility) {
            guard let url, let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    static func clear() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
