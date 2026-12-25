import Foundation

@main
struct ConvexMaintenanceBoundaryRegression {
    private static var failures: [String] = []

    private static func source(_ relativePath: String) -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            fputs("FAIL: could not read \(relativePath)\n", stderr)
            exit(1)
        }
        return text
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard !condition() else { return }
        failures.append(message)
    }

    static func main() {
        let migration = source("convex/djangoMigration.ts")
        let iconMigration = source("convex/exerciseIconMigration.ts")
        let exercises = source("convex/exercises.ts")

        expect(
            !migration.contains(" = mutation({") && !migration.contains(" = query({"),
            "migration and destructive maintenance functions must not be public"
        )
        expect(
            !iconMigration.contains(" = mutation({") && !iconMigration.contains(" = query({"),
            "exercise icon migrations must not be public"
        )
        expect(
            exercises.contains("setExerciseTypeByName = internalMutation({") &&
                exercises.contains("setActivationsByNames = internalMutation({"),
            "one-off exercise maintenance mutations must remain internal"
        )

        guard failures.isEmpty else {
            failures.forEach { fputs("FAIL: \($0)\n", stderr) }
            exit(1)
        }

        print("Convex maintenance boundary regression passed.")
    }
}
