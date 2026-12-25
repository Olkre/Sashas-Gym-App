import Foundation

@main
struct SessionLifecycleRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("convex/home.ts")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read home.ts\n", stderr)
            exit(1)
        }

        let requirements = [
            "async function listCompletedUserSessions",
            "session.status === \"completed\"",
            "if (existing) return existing",
            "if (session.status === \"completed\")",
            "Only active sessions can be completed",
        ]
        for requirement in requirements where !source.contains(requirement) {
            fputs("FAIL: missing session lifecycle invariant: \(requirement)\n", stderr)
            exit(1)
        }

        print("Session lifecycle regression passed.")
    }
}
