import SwiftUI

nonisolated enum ProgressChartAxisMode: String, CaseIterable, Identifiable, Sendable {
    case reps
    case weight
    case oneRepMax

    var id: String { rawValue }

    func title(for style: ProgressChartMetricStyle) -> String {
        switch (self, style) {
        case (.reps, .strength): "Reps"
        case (.weight, .strength): "Weight"
        case (.reps, .timed): "Time"
        case (.weight, .timed(let intensityTitle)): intensityTitle
        case (.oneRepMax, _): "1RM"
        }
    }

    static func available(for style: ProgressChartMetricStyle) -> [Self] {
        style.usesTimedMetrics ? [.reps, .weight] : [.reps, .weight, .oneRepMax]
    }

    /// Picks a sensible default chart axis from logged sets.
    /// If the last 5 sets were mostly reps-based workouts with zero weight (like pull-ups),
    /// defaults to reps. Timed activities default to reps (time).
    static func preferredDefault(
        repHistory: [ExerciseProgressSession],
        currentSessionSets: [ExerciseProgressSet] = [],
        metricStyle: ProgressChartMetricStyle = .strength
    ) -> ProgressChartAxisMode {
        if metricStyle.usesTimedMetrics {
            return .reps
        }

        // Collect all logged sets in reverse chronological order (newest first).
        var recentSets: [ExerciseProgressSet] = []
        recentSets.append(contentsOf: currentSessionSets.reversed())

        let sortedSessions = repHistory.sorted { s1, s2 in
            guard let d1 = s1.dateValue, let d2 = s2.dateValue, d1 != d2 else {
                return false
            }
            return d1 > d2
        }
        for session in sortedSessions {
            recentSets.append(contentsOf: session.sets.reversed())
        }

        let validSets = recentSets.filter { $0.reps > 0 || $0.weight > 0 }
        let sampleSets = Array(validSets.prefix(5))
        guard !sampleSets.isEmpty else {
            return .weight
        }

        let zeroWeightRepsCount = sampleSets.filter { $0.weight <= 0 && $0.reps > 0 }.count
        let isMostlyZeroWeightReps = zeroWeightRepsCount * 2 > sampleSets.count
        return isMostlyZeroWeightReps ? .reps : .weight
    }
}

struct ProgressChartAxisPicker: View {
    @Binding var axisMode: ProgressChartAxisMode
    var metricStyle: ProgressChartMetricStyle = .strength
    var onUserSelect: ((ProgressChartAxisMode) -> Void)? = nil

    var body: some View {
        Picker("Axis", selection: Binding(
            get: { axisMode },
            set: { newValue in
                onUserSelect?(newValue)
                withAnimation(.snappy(duration: 0.38, extraBounce: 0.05)) {
                    axisMode = newValue
                }
            }
        )) {
            ForEach(ProgressChartAxisMode.available(for: metricStyle)) { mode in
                Text(mode.title(for: metricStyle)).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .frame(width: metricStyle.usesTimedMetrics ? 150 : 200)
        .onChange(of: metricStyle, initial: true) { _, style in
            if !ProgressChartAxisMode.available(for: style).contains(axisMode) { axisMode = .reps }
        }
    }
}
