// Reused from ios/FastGym/SetSuggestions.swift; native state/auth are supplied by NativeWorkoutAdapter.
import Foundation

struct FWHistorySet: Equatable {
    var kind: String
    var reps: Double
    var weight: Double

    var isMeaningful: Bool {
        switch kind {
        case "holds", "cardio", "activity":
            reps > 0
        default:
            reps > 0 || weight > 0
        }
    }
}

struct FWHistorySession: Equatable {
    var date: Date
    var sets: [FWHistorySet]
}

struct FWSuggestedSet: Equatable, Codable {
    enum Role: String, Equatable, Codable {
        case warmup
        case working
    }

    var role: Role
    var kind: String
    var reps: Int
    var weight: Double
    /// Exact seconds (holds) or minutes (cardio/activity) for planned targets.
    var duration: Double? = nil

    var title: String {
        switch role {
        case .warmup: "Warm-up"
        case .working: "Work"
        }
    }

    var detail: String {
        switch kind {
        case "holds":
            return "\(reps)s"
        case "cardio", "activity":
            return "\(reps) min"
        default:
            if weight > 0 {
                return "\(FWFormat.load(weight)) × \(reps)"
            }
            return "\(reps) reps"
        }
    }
}

struct FWChartBar: Equatable {
    var value: Double
    var isWarmup: Bool
}

struct FWChartColumn: Equatable {
    var label: String
    var bars: [FWChartBar]
}

enum FWSetSuggestions {
    static func suggest(sessions newestFirst: [FWHistorySession]) -> [FWSuggestedSet] {
        let prepared = newestFirst.prefix(6).filter { !$0.sets.isEmpty }
        guard let newest = prepared.first else { return [] }
        let splits = prepared.map { (session: $0, split: split($0.sets)) }
        let keys = splits.map { warmupKey($0.split.warmups, kind: $0.session.sets[0].kind) }
        if let best = repeatedKey(keys),
           let match = splits.first(where: { warmupKey($0.split.warmups, kind: $0.session.sets[0].kind) == best }) {
            return steps(warmups: match.split.warmups, working: match.split.working, kind: match.session.sets[0].kind)
        }
        return steps(warmups: splits[0].split.warmups, working: splits[0].split.working, kind: newest.sets[0].kind)
    }

    static func chart(sessions newestFirst: [FWHistorySession], now: Date = Date()) -> (columns: [FWChartColumn], unit: String, lastSummary: String) {
        let prepared = Array(newestFirst.prefix(6).filter { !$0.sets.isEmpty })
        guard let newest = prepared.first else {
            return ([], "lb", "")
        }
        let kind = newest.sets[0].kind
        let columns = prepared.reversed().map { session in
            let parts = split(session.sets)
            let bars = parts.warmups.map { FWChartBar(value: plotValue($0), isWarmup: true) }
                + parts.working.map { FWChartBar(value: plotValue($0), isWarmup: false) }
            return FWChartColumn(label: dayLabel(session.date, now: now), bars: bars)
        }
        return (columns, unit(for: kind, sets: newest.sets), summary(newest))
    }

    static func summary(_ session: FWHistorySession) -> String {
        let parts = split(session.sets)
        let warmup = parts.warmups.map(label).joined(separator: ", ")
        let working = parts.working.map(label).joined(separator: ", ")
        if warmup.isEmpty { return working }
        if working.isEmpty { return warmup }
        return "\(warmup), then \(working)"
    }

    static func label(_ set: FWHistorySet) -> String {
        switch set.kind {
        case "holds":
            return "\(Int(set.reps.rounded()))s"
        case "cardio", "activity":
            return "\(Int(set.reps.rounded())) min"
        default:
            if set.weight > 0 {
                return "\(FWFormat.load(set.weight)) × \(Int(set.reps.rounded()))"
            }
            return "\(Int(set.reps.rounded())) reps"
        }
    }

    static func split(_ sets: [FWHistorySet]) -> (warmups: [FWHistorySet], working: [FWHistorySet]) {
        guard let kind = sets.first?.kind else { return ([], []) }
        if kind != "strength" {
            return ([], sets)
        }
        let peak = sets.map(\.weight).max() ?? 0
        guard peak > 0, let index = sets.firstIndex(where: { $0.weight >= peak * 0.98 }) else {
            return ([], sets)
        }
        return (Array(sets[..<index]), Array(sets[index...]))
    }

    private static func steps(warmups: [FWHistorySet], working: [FWHistorySet], kind: String) -> [FWSuggestedSet] {
        let warmupSteps = warmups.prefix(8).map {
            FWSuggestedSet(role: .warmup, kind: kind, reps: Int($0.reps.rounded()), weight: $0.weight)
        }
        let workSteps = working.prefix(6).map {
            FWSuggestedSet(role: .working, kind: kind, reps: Int($0.reps.rounded()), weight: $0.weight)
        }
        return warmupSteps + workSteps
    }

    private static func warmupKey(_ sets: [FWHistorySet], kind: String) -> [Int] {
        sets.map { set in
            let value = kind == "strength" ? set.weight : set.reps
            return Int((value * 2).rounded())
        }
    }

    private static func repeatedKey(_ keys: [[Int]]) -> [Int]? {
        var counts: [[Int]: Int] = [:]
        var first: [[Int]: Int] = [:]
        for (index, key) in keys.enumerated() {
            counts[key, default: 0] += 1
            if first[key] == nil { first[key] = index }
        }
        let best = counts.values.max() ?? 0
        guard best >= 2 else { return nil }
        return counts
            .filter { $0.value == best }
            .min { (first[$0.key] ?? 0) < (first[$1.key] ?? 0) }?
            .key
    }

    private static func plotValue(_ set: FWHistorySet) -> Double {
        if set.kind == "strength", set.weight > 0 { return set.weight }
        return set.reps
    }

    private static func unit(for kind: String, sets: [FWHistorySet]) -> String {
        switch kind {
        case "holds": "sec"
        case "cardio", "activity": "min"
        default: sets.contains(where: { $0.weight > 0 }) ? "lb" : "reps"
        }
    }

    private static func dayLabel(_ date: Date, now: Date) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) { return "Today" }
        return dayFormatter.string(from: date)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("Md")
        return formatter
    }()
}

extension FWSessionSet {
    var historySet: FWHistorySet {
        switch metrics.kind {
        case "holds":
            FWHistorySet(kind: metrics.kind, reps: metrics.durationSeconds, weight: metrics.quality)
        case "activity":
            FWHistorySet(kind: metrics.kind, reps: metrics.durationMinutes, weight: metrics.effort)
        case "cardio":
            FWHistorySet(kind: metrics.kind, reps: metrics.durationMinutes, weight: metrics.distanceMiles)
        default:
            FWHistorySet(kind: "strength", reps: metrics.reps, weight: metrics.weightLb)
        }
    }
}

extension FWProgressResponse.ProgressSet {
    var historySet: FWHistorySet {
        let kind = metrics?.kind ?? "strength"
        switch kind {
        case "holds":
            return FWHistorySet(
                kind: kind,
                reps: metrics?.durationSeconds ?? reps,
                weight: metrics?.quality ?? weight
            )
        case "cardio", "activity":
            let minutes = metrics?.durationMinutes ?? (reps > 0 ? reps / 60 : 0)
            let load = kind == "activity" ? metrics?.effort ?? 0 : metrics?.distanceMiles ?? 0
            return FWHistorySet(kind: kind, reps: minutes, weight: load)
        default:
            return FWHistorySet(
                kind: "strength",
                reps: metrics?.reps ?? reps,
                weight: metrics?.weightLb ?? weight
            )
        }
    }
}
