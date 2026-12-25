import Foundation

@main
struct ExerciseDetailSetRemovalRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read CurrentSessionView.swift\n", stderr)
            exit(1)
        }

        let requirements = [
            "detailTransitionSetSummaries",
            "captureDetailTransitionSetSummaries()",
            "displayedCurrentSets(for:",
            "clearDetailTransitionState()",
        ]

        for requirement in requirements where !source.contains(requirement) {
            fputs("FAIL: missing exercise detail stability invariant: \(requirement)\n", stderr)
            exit(1)
        }

        print("Exercise detail set removal regression passed.")
    }
}
