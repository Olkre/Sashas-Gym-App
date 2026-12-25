import Foundation

@main
struct ActivityMetricsRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("convex/sessions.ts")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read sessions.ts\n", stderr)
            exit(1)
        }

        let requirements = [
            "kind: v.literal(\"activity\")",
            "{ kind: \"activity\" as const, durationMinutes: 0, effort: 0 }",
            "args.metrics.kind !== \"activity\"",
        ]
        for requirement in requirements where !source.contains(requirement) {
            fputs("FAIL: missing activity metrics contract: \(requirement)\n", stderr)
            exit(1)
        }

        print("Activity metrics regression passed.")
    }
}
