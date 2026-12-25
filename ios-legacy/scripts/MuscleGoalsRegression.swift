import Foundation

@main
struct MuscleGoalsRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("convex/goals.ts")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read goals.ts\n", stderr)
            exit(1)
        }

        let requirements = [
            "goal.updatedAt > existing.updatedAt",
            "seenCategoryIds.has(categoryKey)",
            "Target sets must be between 0 and 1000",
            "await ctx.db.get(goal.categoryId)",
        ]
        for requirement in requirements where !source.contains(requirement) {
            fputs("FAIL: missing muscle-goal invariant: \(requirement)\n", stderr)
            exit(1)
        }
        print("Muscle goals regression passed.")
    }
}
