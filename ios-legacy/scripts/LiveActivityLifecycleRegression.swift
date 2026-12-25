import Foundation

@main
struct LiveActivityLifecycleRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let controller = try! String(
            contentsOf: root.appendingPathComponent("ios-legacy/SGym/Other/Workout/WorkoutLiveActivityController.swift"),
            encoding: .utf8
        )
        let intent = try! String(
            contentsOf: root.appendingPathComponent("ios-legacy/SashasGymWidgets/WorkoutBreakIntent.swift"),
            encoding: .utf8
        )

        guard controller.contains("endingActivityIDs") &&
                controller.contains("updateTask = Task { [weak self] in") else {
            fputs("FAIL: Live Activity endings must be tracked and serialized\n", stderr)
            exit(1)
        }
        guard intent.contains("ActivityContent(state: state, staleDate: breakEndDate)") else {
            fputs("FAIL: widget-started breaks must invalidate at their deadline\n", stderr)
            exit(1)
        }
        print("Live Activity lifecycle regression passed.")
    }
}
