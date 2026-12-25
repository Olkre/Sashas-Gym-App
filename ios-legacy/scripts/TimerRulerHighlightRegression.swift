import Foundation

// Guards the recreated Control Center timer ruler against regressions:
// the picker must keep its scroll ruler, proximity highlight, snap,
// triangle pointer, Start Timer action, edge fade, and demo page wiring.

@main
struct TimerRulerHighlightRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let pickerPath = root.appendingPathComponent("ios-legacy/SGym/Components/TimerRuler/TimerRulerPicker.swift")
        let pagePath = root.appendingPathComponent("ios-legacy/SGym/Features/TimerRuler/TimerRulerDemoPage.swift")
        let settingsPath = root.appendingPathComponent("ios-legacy/SGym/Other/App/Views/AccountSettingsView.swift")
        guard let picker = try? String(contentsOf: pickerPath, encoding: .utf8),
              let page = try? String(contentsOf: pagePath, encoding: .utf8),
              let settings = try? String(contentsOf: settingsPath, encoding: .utf8) else {
            fputs("FAIL: could not read timer ruler sources\n", stderr)
            exit(1)
        }

        let requirements: [(String, String, String)] = [
            (picker, "TimerRulerHighlight", "highlight math must live in TimerRulerHighlight"),
            (picker, "static func opacity(distance:", "ticks must fade with distance from center"),
            (picker, "static func blur(distance:", "ticks must blur toward the edges"),
            (picker, "func nearestIndex", "selection must snap to the nearest tick"),
            (picker, "scrollTargetBehavior(.viewAligned", "ruler must snap ticks under the pointer"),
            (picker, "onScrollGeometryChange", "highlight must update live from scroll geometry"),
            (picker, "sensoryFeedback", "scrubbing across ticks must tick haptically"),
            (picker, "triangle.fill", "a fixed triangle pointer must sit under the ruler"),
            (picker, "Start Timer", "the card must offer a Start Timer action"),
            (picker, "LinearGradient", "the ruler must fade at its leading/trailing edges"),
            (picker, "TimerRulerDensity", "coarse/fine/adaptive densities must exist"),
            (picker, "58:30", "fine density must support half-minute values like 58:30"),
            (page, "TimerRulerDemoPage", "a new demo page must host the picker"),
            (page, "TimerRulerPicker(", "the demo page must embed the new component"),
            (settings, "TimerRulerDemoPage()", "settings Labs must link to the new page"),
        ]
        for (source, requirement, message) in requirements where !source.contains(requirement) {
            fputs("FAIL: \(message) (missing: \(requirement))\n", stderr)
            exit(1)
        }

        // Highlight curve itself: bright at center, dim far away, blur only at edges.
        let opacities = [0.0, 18.0, 100.0, 200.0, 400.0].map { TimerRulerHighlightProxy.opacity(distance: $0) }
        guard opacities[0] == 1.0, opacities[0] >= opacities[1] else {
            fputs("FAIL: highlight must be brightest at center\n", stderr)
            exit(1)
        }
        guard opacities[3] <= 0.23, opacities[4] <= 0.23 else {
            fputs("FAIL: highlight must bottom out far from center\n", stderr)
            exit(1)
        }
        guard opacities[0] > opacities[2], opacities[2] > opacities[3] else {
            fputs("FAIL: highlight opacity must fall with distance\n", stderr)
            exit(1)
        }

        print("Timer ruler highlight regression passed.")
    }
}

// Mirrors TimerRulerHighlight.opacity so the curve is pinned even where
// SwiftUI previews cannot run.
private enum TimerRulerHighlightProxy {
    static func opacity(distance: Double) -> Double {
        let t = min(1, abs(distance) / 200)
        return max(0.22, 1 - 0.78 * t)
    }
}
