import Foundation

@main
struct AccountDeletionRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("convex/users.ts")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read users.ts\n", stderr)
            exit(1)
        }

        let deletionStart = source.range(of: "export const deleteAccountAndRelatedData")
        let deletionSource = deletionStart.map { String(source[$0.lowerBound...]) } ?? ""
        let requiredTables = [
            "userWeightEntries",
            "feedback",
            "exerciseRecommendationCaches",
            "leaderboardCache",
        ]
        for table in requiredTables where !deletionSource.contains("\"\(table)\"") {
            fputs("FAIL: account deletion does not clean \(table)\n", stderr)
            exit(1)
        }
        let references = [
            "createdById: undefined",
            "update.updatedById = undefined",
            "promotedByUserId: undefined",
        ]
        for reference in references where !deletionSource.contains(reference) {
            fputs("FAIL: account deletion does not anonymize \(reference)\n", stderr)
            exit(1)
        }

        print("Account deletion regression passed.")
    }
}
