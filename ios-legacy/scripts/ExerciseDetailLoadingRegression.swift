import Foundation

@main
struct ExerciseDetailLoadingRegression {
    static var failures: [String] = []

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard !condition() else { return }
        failures.append(message)
    }

    static func source(_ relativePath: String) -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            fputs("FAIL: could not read \(relativePath)\n", stderr)
            exit(1)
        }
        return text
    }

    static func main() {
        let detail = source("ios-legacy/SGym/Features/ExerciseDetail/DetailView.swift")
        let previous = source("ios-legacy/SGym/Features/ExerciseDetail/PreviousEntriesSection.swift")
        let chart = source("ios-legacy/SGym/Components/ProgressChart/ProgressChartView.swift")
        let bar = source("ios-legacy/SGym/Components/ProgressChart/ProgressChartBar.swift")
        let hero = source("ios-legacy/SGym/Other/Workout/WorkoutHeroEffect.swift")
        let store = source("ios-legacy/SGym/Models/WorkoutSessionStore.swift")

        expect(
            detail.contains("RecommendedExercisesEntrance"),
            "recommended exercises need a dedicated, testable entrance animation"
        )
        expect(
            previous.contains("isLoadingHistory: shouldShowProgressSkeleton") && chart.contains("ProgressChartLoadingPlaceholder"),
            "remote progress must show a skeleton instead of an empty chart"
        )
        expect(
            chart.contains("guard !isLoadingHistory, cachedLayoutKey != key") &&
                !chart.contains("ProgressView()") && chart.contains(".frame(minHeight: 320"),
            "remote loading and async layout must share a reserved placeholder without an intermediate spinner"
        )
        expect(
            chart.contains(".defaultScrollAnchor(scrollsToLatestOnAppear ? .trailing : .leading)"),
            "the chart must lay out at the trailing edge on its first frame"
        )
        expect(
            store.contains("progressByExerciseID") &&
                store.contains("func cachedProgress(forExerciseID"),
            "exercise progress must be cached for the workout session"
        )
        expect(
            previous.contains("sessionStore.cachedProgress(forExerciseID:"),
            "the previous section must render cached progress before requesting it again"
        )
        expect(
            chart.contains("accessibilityReduceMotion") &&
                chart.contains("shouldAnimateBars"),
            "chart bar reveal must skip motion when reduce motion is enabled"
        )
        expect(
            !chart.contains("barAnimationSignature"),
            "logging a set must not replay the full bar reveal"
        )
        // UIKit column geometry, layer reuse, and animation-free updates are
        // exercised by ProgressChartColumnRegression.py, not stack-name checks.
        expect(
            !bar.contains("onScrollVisibilityChange") && !bar.contains("isRevealed"),
            "individual columns must not replay reveals when lazily recreated"
        )
        expect(
            hero.contains("Keep the chart entrance independent"),
            "hero detail must keep the chart entrance independent of surrounding effects"
        )
        expect(
            chart.contains("hasRevealedChart") && chart.contains(".easeOut(duration: 0.28)") &&
                !chart.contains(".onChange(of: axisMode)"),
            "chart entrance needs one short reveal and axis switches must preserve scroll position"
        )
        expect(
            chart.contains("Task.sleep(for: .milliseconds(16))") &&
                chart.contains("guard !Task.isCancelled else { return }") &&
                !chart.contains(".onAppear {\n                    if selectedSessionID == nil"),
            "chart reveal must wait for its initial frame and cancel when dismissed"
        )
        expect(
            detail.contains("VStack(alignment: .leading, spacing: 15)") &&
                !detail.contains("var body: some View {\n        LazyVStack"),
            "the bounded detail sections must preserve editor and chart lifetime while scrolling"
        )
        expect(
            !chart.contains("panGestureRecognizer.delegate ="),
            "the chart must not replace UIKit's protected scroll pan delegate"
        )

        guard failures.isEmpty else {
            for failure in failures {
                fputs("FAIL: \(failure)\n", stderr)
            }
            exit(1)
        }

        print("Exercise detail loading regression passed")
    }
}
