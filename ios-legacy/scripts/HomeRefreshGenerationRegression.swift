import Foundation

@main
struct HomeRefreshGenerationRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read ExerciseHomeViewModel.swift\n", stderr)
            exit(1)
        }

        guard source.contains("private var homeRefreshGeneration = UUID()") &&
                source.contains("generation: refreshGeneration") else {
            fputs("FAIL: overlapping home refreshes need a shared generation\n", stderr)
            exit(1)
        }
        let guards = source.components(separatedBy: "homeRefreshGeneration == refreshGeneration").count - 1
        guard guards >= 5 else {
            fputs("FAIL: stale refreshes must not commit results or loading state\n", stderr)
            exit(1)
        }
        print("Home refresh generation regression passed.")
    }
}
