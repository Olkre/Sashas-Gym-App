import Foundation

nonisolated enum ProgressChartMetricStyle: Equatable, Sendable {
    case strength
    case timed(intensityTitle: String)

    var usesTimedMetrics: Bool {
        if case .timed = self { return true }
        return false
    }

    @MainActor init(exercise: Exercise?) {
        if let mode = exercise?.timedActivityMode {
            self = .timed(intensityTitle: mode.intensityLabel)
        } else {
            self = .strength
        }
    }
}

enum WorkoutMetricFormat {
    static func durationPhrase(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours)h") }
        if hours > 0 || minutes > 0 { parts.append("\(minutes)m") }
        parts.append("\(secs)s")
        return parts.joined(separator: " ")
    }

    static func durationBarLabel(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        if minutes > 0 {
            return String(format: "%d:%02d", minutes, secs)
        }
        return "\(secs)s"
    }

    static func percentLabel(_ value: Double) -> String {
        String(min(max(Int(value.rounded()), 0), 100))
    }

    static func timedSetSummary(seconds: Int, percent: Double) -> String {
        "\(durationPhrase(seconds: seconds))@\(percentLabel(percent))%"
    }

    static func strengthSetSummary(reps: Int, weight: Double) -> String {
        "\(max(reps, 0))@\(formatWeight(weight))lbs"
    }

    static func formatWeight(_ weight: Double) -> String {
        weight.rounded() == weight ? String(Int(weight)) : String(format: "%.1f", weight)
    }

    static func setSummary(reps: Int, weight: Double, style: ProgressChartMetricStyle) -> String {
        switch style {
        case .strength:
            return strengthSetSummary(reps: reps, weight: weight)
        case .timed:
            return timedSetSummary(seconds: reps, percent: weight)
        }
    }
}
