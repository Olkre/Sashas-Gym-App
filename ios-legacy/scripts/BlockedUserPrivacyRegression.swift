import Foundation

@main
struct BlockedUserPrivacyRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("convex/sessions.ts")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read sessions.ts\n", stderr)
            exit(1)
        }

        guard source.contains("async function getHiddenUserIdsForUser") else {
            fputs("FAIL: sessions must share a block-relationship filter\n", stderr)
            exit(1)
        }
        let checks = source.components(separatedBy: "hiddenUserIds.has(String(session.userId))").count - 1
        guard checks >= 3 else {
            fputs("FAIL: exercise overview, session detail, and live activity must honor blocks\n", stderr)
            exit(1)
        }
        guard source.contains("if (session.status !== \"completed\") return null") else {
            fputs("FAIL: another user's active session details must remain private\n", stderr)
            exit(1)
        }

        print("Blocked user privacy regression passed.")
    }
}
