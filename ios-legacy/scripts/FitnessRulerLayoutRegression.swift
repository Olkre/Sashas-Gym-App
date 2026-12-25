import SwiftUI
import UIKit

// Only surrounding domain/haptics are doubled; the ruler and input bridge are real.
enum WorkoutField { enum Kind { case weight, reps, duration, effort } }
enum WorkoutHaptics {
    static func mediumImpact() {}
    static func lightImpact() {}
    static func success() {}
}

@main
struct RulerRegressionApp: App {
    var body: some Scene {
        WindowGroup {
            Text("Ruler regression")
                .onAppear { runChecks() }
        }
    }

    private func runChecks() {
        var failures: [String] = []
        for (unit, value) in [(FitnessRulerUnit.pounds, 16.0), (.reps, 12.0)] {
            let ruler = FitnessValueRulerView(unit: unit)
            ruler.setValue(value)
            var changes: [Double] = []
            ruler.onChange = { changes.append($0) }
            ruler.frame = CGRect(x: 0, y: 0, width: 370, height: 90)
            ruler.layoutIfNeeded()
            if !changes.isEmpty || ruler.accessibilityValue != unit.valueString(value) {
                failures.append("\(unit) initial layout reset \(value): changes=\(changes), value=\(ruler.accessibilityValue ?? "nil")")
            }
            // UIKit can deliver idle scroll callbacks as insertion resizes content.
            let idleRuler = FitnessValueRulerView(unit: unit)
            idleRuler.setValue(value)
            var idleChanges: [Double] = []
            idleRuler.onChange = { idleChanges.append($0) }
            idleRuler.scrollViewDidScroll(UIScrollView())
            if !idleChanges.isEmpty {
                failures.append("\(unit) idle callback reset \(value): \(idleChanges)")
            }
        }
        let repsRuler = FitnessValueRulerView(unit: .reps)
        repsRuler.setValue(0)
        repsRuler.frame = CGRect(x: 0, y: 0, width: 370, height: 90)
        repsRuler.layoutIfNeeded()
        repsRuler.accessibilityDecrement()
        if repsRuler.accessibilityValue != "1 reps" {
            failures.append("Reps lower bound must remain 1: \(repsRuler.accessibilityValue ?? "nil")")
        }
        let result = failures.isEmpty ? "PASS" : "FAIL\n" + failures.joined(separator: "\n")
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("result.txt")
        try! result.write(to: url, atomically: true, encoding: .utf8)
    }
}
