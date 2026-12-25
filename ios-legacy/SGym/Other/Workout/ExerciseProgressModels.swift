import Foundation

struct ExerciseProgressArgs: Encodable {
    let exerciseId: String
}

struct ExerciseProgressPageArgs: Encodable {
    let exerciseId: String
    let historyOffset: Int
    let historyLimit: Int
}

nonisolated struct ExerciseProgressResponse: Codable, Sendable {
    let exercise: ExerciseProgressExercise
    let highestWeight: ExerciseProgressHighestWeight?
    let stats: ExerciseProgressStats
    let repHistory: [ExerciseProgressSession]
    let hasMoreHistory: Bool?

    private enum CodingKeys: String, CodingKey {
        case exercise
        case highestWeight = "highest_weight"
        case stats
        case repHistory = "rep_history"
        case hasMoreHistory = "has_more_history"
    }
}

nonisolated struct ExerciseProgressExercise: Codable, Sendable {
    let id: String
    let name: String
}

nonisolated struct ExerciseProgressHighestWeight: Codable, Sendable {
    let weight: Double
    let reps: Int
    let date: String
}

extension ExerciseProgressResponse {
    var personalRecordBenchmark: PersonalRecordBenchmark? {
        guard let highestWeight else { return nil }
        return PersonalRecordBenchmark(
            weight: highestWeight.weight,
            reps: highestWeight.reps,
            achievedAt: Self.progressDate(from: highestWeight.date) ?? .now
        )
    }

    private static func progressDate(from value: String) -> Date? {
        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractionalFormatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}

nonisolated struct ExerciseProgressStats: Codable, Sendable {
    let totalSessions: Int
    let totalSets: Int
    let totalReps: Int
    let averageWeight: Double

    private enum CodingKeys: String, CodingKey {
        case totalSessions = "total_sessions"
        case totalSets = "total_sets"
        case totalReps = "total_reps"
        case averageWeight = "average_weight"
    }
}

nonisolated struct ExerciseProgressSession: Codable, Sendable, Identifiable, Equatable {
    let sessionID: String
    let date: String
    let sets: [ExerciseProgressSet]
    let dateValue: Date?

    var id: String {
        sessionID
    }

    init(sessionID: String, date: String, sets: [ExerciseProgressSet]) {
        self.sessionID = sessionID
        self.date = date
        self.sets = sets
        self.dateValue = Self.parseDate(date)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try container.decode(String.self, forKey: .sessionID)
        date = try container.decode(String.self, forKey: .date)
        sets = try container.decode([ExerciseProgressSet].self, forKey: .sets)
        dateValue = Self.parseDate(date)
    }

    private enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case date
        case sets
    }

    private static func parseDate(_ value: String) -> Date? {
        fractionalFormatter.date(from: value)
            ?? formatter.date(from: value)
            ?? dateOnlyFormatter.date(from: value)
    }

    private static let formatter = ISO8601DateFormatter()

    private static let fractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let dateOnlyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()
}

nonisolated struct ExerciseProgressSet: Codable, Sendable, Identifiable, Equatable {
    let id: String
    let reps: Int
    let weight: Double
    let comments: String?
    let startTime: String

    private enum CodingKeys: String, CodingKey {
        case id
        case reps
        case weight
        case comments
        case startTime = "start_time"
    }
}


extension ExerciseProgressResponse {
    /// Offset pages can overlap if a workout is added while history is open.
    nonisolated func appendingHistoryPage(_ page: Self) -> Self {
        guard page.exercise.id == exercise.id else { return self }
        var seen = Set(repHistory.map(\.id))
        let additions = page.repHistory.filter { seen.insert($0.id).inserted }
        return Self(exercise: exercise, highestWeight: highestWeight, stats: stats,
                    repHistory: (repHistory + additions).sorted { ($0.dateValue ?? .distantPast) > ($1.dateValue ?? .distantPast) },
                    hasMoreHistory: page.hasMoreHistory == true && !additions.isEmpty)
    }
}
