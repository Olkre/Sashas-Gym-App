import Foundation

@main
struct MuscleMapAccessibilityRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let path = root.appendingPathComponent("ios-legacy/SGym/Other/Home/MuscleMapCardView.swift")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            fputs("FAIL: could not read MuscleMapCardView.swift\n", stderr)
            exit(1)
        }

        let requirements = [
            ".accessibilityElement(children: .contain)",
            ".accessibilityLabel(MuscleMapResolver.name(for: muscleID))",
            ".accessibilityValue(",
            ".isSelected",
            ".accessibilityAction",
        ]
        for requirement in requirements where !source.contains(requirement) {
            fputs("FAIL: muscle map is missing accessible interaction: \(requirement)\n", stderr)
            exit(1)
        }
        print("Muscle map accessibility regression passed.")
    }
}
