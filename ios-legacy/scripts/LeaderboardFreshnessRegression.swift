import Foundation

@main
struct LeaderboardFreshnessRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let home = try! String(
            contentsOf: root.appendingPathComponent("convex/home.ts"),
            encoding: .utf8
        )
        let crons = try! String(
            contentsOf: root.appendingPathComponent("convex/crons.ts"),
            encoding: .utf8
        )

        guard home.contains("LEADERBOARD_CACHE_MAX_AGE_MS") &&
                home.contains("cache.generatedAt >=") else {
            fputs("FAIL: leaderboard reads must reject stale cache data\n", stderr)
            exit(1)
        }
        guard home.contains("refreshLeaderboardCache = internalMutation") &&
                crons.contains("internal.home.refreshLeaderboardCache") else {
            fputs("FAIL: leaderboard refresh must be internal and scheduled\n", stderr)
            exit(1)
        }
        print("Leaderboard freshness regression passed.")
    }
}
