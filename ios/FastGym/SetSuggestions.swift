import Foundation

struct HistorySet: Equatable, Codable {
    var kind: String
    var reps: Double
    var weight: Double
    var weightLb: Double? = nil
    var comment: String? = nil

    var isMeaningful: Bool {
        switch kind {
        case "holds", "cardio", "activity":
            reps > 0
        default:
            reps > 0 || weight > 0
        }
    }
}

struct HistorySession: Equatable, Codable {
    var date: Date
    var sets: [HistorySet]
}

struct SuggestedSet: Equatable, Codable {
    enum Role: String, Equatable, Codable {
        case warmup
        case working
    }

    var role: Role
    var kind: String
    var reps: Int
    var weight: Double
    var weightLb: Double? = nil
    /// Exact seconds (holds) or minutes (cardio/activity) for planned targets.
    var duration: Double? = nil
    var suggestionId: String? = nil

    var title: String {
        switch role {
        case .warmup: "Warm-up"
        case .working: "Work"
        }
    }
}

struct ChartBar: Equatable {
    var value: Double
    var isWarmup: Bool
}

struct ChartColumn: Equatable {
    var label: String
    var bars: [ChartBar]
}

enum SetSuggestions {
    private static let recentSessionLimit = 6

    static func suggest(sessions newestFirst: [HistorySession]) -> [SuggestedSet] {
        let prepared = newestFirst.prefix(recentSessionLimit).filter { !$0.sets.isEmpty }
        guard let newest = prepared.first else { return [] }
        let splits = prepared.map { (session: $0, split: split($0.sets)) }
        let keys = splits.map { warmupKey($0.split.warmups, kind: $0.session.sets[0].kind) }
        if let best = repeatedKey(keys),
           let match = splits.first(where: { warmupKey($0.split.warmups, kind: $0.session.sets[0].kind) == best }) {
            return steps(warmups: match.split.warmups, working: match.split.working, kind: match.session.sets[0].kind)
        }
        return steps(warmups: splits[0].split.warmups, working: splits[0].split.working, kind: newest.sets[0].kind)
    }

    /// Average load for the same set position in recent workouts.
    static func recentWeight(at index: Int, sessions newestFirst: [HistorySession]) -> Double? {
        let weights = newestFirst.prefix(recentSessionLimit).compactMap { session -> Double? in
            guard session.sets.indices.contains(index) else { return nil }
            let set = session.sets[index]
            return set.kind == "strength" && set.reps > 0 ? set.weight : nil
        }
        guard !weights.isEmpty else { return nil }
        return weights.reduce(0, +) / Double(weights.count)
    }

    /// How many sets this exercise usually gets: the lower median of its last
    /// five sessions, as in the server's next-exercise ranking. Nil without history.
    static func usualSetCount(sessions newestFirst: [HistorySession]) -> Int? {
        let counts = newestFirst.prefix(5).map(\.sets.count).filter { $0 > 0 }.sorted()
        guard !counts.isEmpty else { return nil }
        return counts[(counts.count - 1) / 2]
    }

    /// Index of the next planned set after `loggedCount` completed sets.
    /// Prefers a matched prefix (or an accepted/edited step), then a later step that
    /// matches the last logged set (skipped warm-ups), then the positional slot so a
    /// heavier warm-up still advances to last time's second set instead of repeating.
    static func nextIndex(
        in suggestions: [SuggestedSet],
        logged: [HistorySet],
        acceptedIndices: Set<Int> = []
    ) -> Int? {
        guard !suggestions.isEmpty else { return nil }

        var index = 0
        for set in logged {
            guard index < suggestions.count,
                  acceptedIndices.contains(index) || matches(set, suggestions[index]) else { break }
            index += 1
        }
        if index == logged.count {
            return index < suggestions.count ? index : nil
        }

        if let last = logged.last,
           let found = suggestions.indices.last(where: { matches(last, suggestions[$0]) }) {
            let next = found + 1
            return next < suggestions.count ? next : nil
        }

        return logged.count < suggestions.count ? logged.count : nil
    }

    static func matches(_ set: HistorySet, _ suggestion: SuggestedSet) -> Bool {
        switch suggestion.kind {
        case "holds":
            return abs(set.reps - Double(suggestion.reps)) < 0.6
                && abs((set.weightLb ?? 0) - (suggestion.weightLb ?? 0)) < 0.26
        case "cardio", "activity":
            return abs(set.reps - Double(suggestion.reps)) < 0.6
        default:
            return abs(set.weight - suggestion.weight) < 0.26 && Int(set.reps.rounded()) == suggestion.reps
        }
    }

    static func chart(sessions newestFirst: [HistorySession], now: Date = Date()) -> (columns: [ChartColumn], unit: String, lastSummary: String) {
        let prepared = Array(newestFirst.prefix(6).filter { !$0.sets.isEmpty })
        guard let newest = prepared.first else {
            return ([], WeightUnit.current.rawValue, "")
        }
        let kind = newest.sets[0].kind
        let columns = prepared.reversed().map { session in
            let parts = split(session.sets)
            let bars = parts.warmups.map { ChartBar(value: plotValue($0), isWarmup: true) }
                + parts.working.map { ChartBar(value: plotValue($0), isWarmup: false) }
            return ChartColumn(label: dayLabel(session.date, now: now), bars: bars)
        }
        return (columns, unit(for: kind, sets: newest.sets), summary(newest))
    }

    static func summary(_ session: HistorySession) -> String {
        let parts = split(session.sets)
        let warmup = SetSummary(parts.warmups.map(\.summarySet)).text
        let working = SetSummary(parts.working.map(\.summarySet)).text
        if warmup.isEmpty { return working }
        if working.isEmpty { return warmup }
        return "\(warmup), then \(working)"
    }

    static func split(_ sets: [HistorySet]) -> (warmups: [HistorySet], working: [HistorySet]) {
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

    private static func steps(warmups: [HistorySet], working: [HistorySet], kind: String) -> [SuggestedSet] {
        let warmupSteps = warmups.prefix(8).map {
            SuggestedSet(role: .warmup, kind: kind, reps: Int($0.reps.rounded()), weight: $0.weight, weightLb: $0.weightLb)
        }
        // Timed kinds keep their exact time, e.g. 12.5 min.
        let workSteps = working.prefix(6).map {
            SuggestedSet(role: .working, kind: kind, reps: Int($0.reps.rounded()), weight: $0.weight,
                         weightLb: $0.weightLb,
                         duration: kind == "strength" ? nil : $0.reps)
        }
        return warmupSteps + workSteps
    }

    private static func warmupKey(_ sets: [HistorySet], kind: String) -> [Int] {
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

    private static func plotValue(_ set: HistorySet) -> Double {
        if set.kind == "strength", set.weight > 0 { return WeightUnit.current.display(pounds: set.weight) }
        return set.reps
    }

    private static func unit(for kind: String, sets: [HistorySet]) -> String {
        switch kind {
        case "holds": "sec"
        case "cardio", "activity": "min"
        default: sets.contains(where: { $0.weight > 0 }) ? WeightUnit.current.rawValue : "reps"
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

extension SessionSet {
    var historySet: HistorySet {
        switch metrics.kind {
        case "holds":
            HistorySet(kind: metrics.kind, reps: metrics.durationSeconds, weight: metrics.quality, weightLb: metrics.weightLb > 0 ? metrics.weightLb : nil)
        case "activity":
            HistorySet(kind: metrics.kind, reps: metrics.durationMinutes, weight: metrics.effort)
        case "cardio":
            HistorySet(kind: metrics.kind, reps: metrics.durationMinutes, weight: metrics.distanceMiles)
        default:
            HistorySet(kind: "strength", reps: metrics.reps, weight: metrics.weightLb)
        }
    }
}

extension ProgressResponse.ProgressSet {
    var historySet: HistorySet {
        let kind = metrics?.kind ?? "strength"
        switch kind {
        case "holds":
            return HistorySet(
                kind: kind,
                reps: metrics?.durationSeconds ?? reps,
                weight: metrics?.quality ?? weight,
                weightLb: metrics?.weightLb,
                comment: comments
            )
        case "cardio", "activity":
            let minutes = metrics?.durationMinutes ?? (reps > 0 ? reps / 60 : 0)
            let load = kind == "activity" ? metrics?.effort ?? 0 : metrics?.distanceMiles ?? 0
            return HistorySet(kind: kind, reps: minutes, weight: load, comment: comments)
        default:
            return HistorySet(
                kind: "strength",
                reps: metrics?.reps ?? reps,
                weight: metrics?.weightLb ?? weight,
                comment: comments
            )
        }
    }
}
