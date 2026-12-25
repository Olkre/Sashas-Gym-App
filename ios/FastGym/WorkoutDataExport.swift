import Foundation

/// Profile's "Export data": every completed workout as JSON (full detail) and
/// CSV (one row per set) for spreadsheets or other apps.
enum WorkoutDataExport {
    struct Metrics: Codable {
        var kind: String?
        var reps: Double?
        var weightLb: Double?
        var durationMinutes: Double?
        var durationSeconds: Double?
        var distanceMiles: Double?
        var effort: Double?
        var quality: Double?
    }

    struct SetRow: Codable {
        var order: Double?
        var metrics: Metrics?
        var restSeconds: Double?
        var notes: String?
    }

    struct Exercise: Codable {
        var exerciseName: String?
        var exerciseType: String?
        var order: Double?
        var notes: String?
        var sets: [SetRow]?
    }

    struct Session: Codable {
        var _id: String
        var title: String?
        var notes: String?
        var startedAt: Double
        var endedAt: Double?
        var totalSets: Double?
        var totalVolumeLb: Double?
        var exercises: [Exercise]?
    }

    private struct Summary: Decodable { var id: String }

    struct Output: Encodable {
        struct Workout: Encodable {
            struct Exercise: Encodable {
                var name: String
                var type: String?
                var notes: String?
                var sets: [SetExtras]
            }
            var id: String
            var title: String?
            var notes: String?
            var startedAt: Date
            var endedAt: Date?
            var exercises: [Exercise]
        }
        var app = "SGym"
        var version = 1
        var exportedAt: Date
        var weightUnit = "lb"
        var workouts: [Workout]
    }

    /// Exports the signed-in account's workouts. `progress` gets the count fetched so far.
    @MainActor static func export(store: GymStore, progress: @escaping @MainActor (Int) -> Void = { _ in }) async throws -> [URL] {
        var ids: [String] = []
        var cursor: String?
        repeat {
            let options: [String: Any] = ["numItems": 100, "cursor": cursor as Any? ?? NSNull()]
            let page: LibraryPage<Summary> = try await store.featureQuery("sessions:listMineSummaries", args: ["paginationOpts": options])
            ids += page.page.map(\.id)
            if page.isDone || page.page.isEmpty { break }
            cursor = page.continueCursor
        } while true
        guard !ids.isEmpty else { throw ConvexError(message: "There are no completed workouts to export yet.") }

        var sessions: [Session] = []
        // A few requests at a time keeps long histories quick without flooding the server.
        for batch in stride(from: 0, to: ids.count, by: 6).map({ Array(ids[$0..<min($0 + 6, ids.count)]) }) {
            try Task.checkCancellation()
            let fetched = try await withThrowingTaskGroup(of: Session?.self) { group in
                for id in batch {
                    group.addTask { @MainActor in try? await store.featureQuery("sessions:getMineByIdWithSets", args: ["sessionId": id]) as Session? }
                }
                var result: [Session] = []
                for try await session in group { if let session { result.append(session) } }
                return result
            }
            sessions += fetched
            progress(sessions.count)
        }
        sessions.sort { $0.startedAt > $1.startedAt }
        return try write(sessions)
    }

    static func write(_ sessions: [Session], now: Date = Date()) throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SGym export", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = now.formatted(.iso8601.year().month().day())
        let jsonURL = folder.appendingPathComponent("sgym-workouts-\(stamp).json")
        let csvURL = folder.appendingPathComponent("sgym-workouts-\(stamp).csv")
        try json(sessions, now: now).write(to: jsonURL)
        try Data(csv(sessions).utf8).write(to: csvURL)
        return [csvURL, jsonURL]
    }

    static func json(_ sessions: [Session], now: Date = Date()) throws -> Data {
        let workouts = sessions.map { session in
            Output.Workout(
                id: session._id,
                title: session.title,
                notes: session.notes,
                startedAt: Date(timeIntervalSince1970: session.startedAt / 1000),
                endedAt: session.endedAt.map { Date(timeIntervalSince1970: $0 / 1000) },
                exercises: orderedExercises(session).map { exercise in
                    .init(name: exercise.exerciseName ?? "Unknown exercise", type: exercise.exerciseType, notes: exercise.notes,
                          sets: orderedSets(exercise).map { SetExtras(metrics: $0.metrics, restSeconds: $0.restSeconds, notes: $0.notes) })
                }
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Output(exportedAt: now, workouts: workouts))
    }

    static let csvHeader = ["date", "workout", "workout_notes", "duration_minutes", "exercise", "exercise_type", "set", "reps", "weight_lb", "weight_kg", "duration_seconds", "distance_miles", "effort", "rest_seconds", "exercise_notes", "set_notes"]

    static func csv(_ sessions: [Session]) -> String {
        let dateFormat = Date.ISO8601FormatStyle(timeZone: .current).year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).dateTimeSeparator(.space)
        var lines = [csvHeader.joined(separator: ",")]
        for session in sessions {
            let date = Date(timeIntervalSince1970: session.startedAt / 1000).formatted(dateFormat)
            let duration = session.endedAt.map { number(max(0, ($0 - session.startedAt) / 60_000).rounded()) } ?? ""
            for exercise in orderedExercises(session) {
                for (index, set) in orderedSets(exercise).enumerated() {
                    let m = set.metrics
                    // Holds store seconds; cardio and activity store minutes.
                    let seconds = (m?.durationSeconds).flatMap { $0 > 0 ? $0 : nil } ?? (m?.durationMinutes).flatMap { $0 > 0 ? $0 * 60 : nil }
                    let fields: [String] = [
                        date, session.title ?? "", session.notes ?? "", duration,
                        exercise.exerciseName ?? "", exercise.exerciseType ?? "", String(index + 1),
                        positive(m?.reps), positive(m?.weightLb), positive(m?.weightLb.map { $0 * 0.45359237 }, digits: 2),
                        positive(seconds), positive(m?.distanceMiles, digits: 2), positive(m?.effort),
                        positive(set.restSeconds), exercise.notes ?? "", set.notes ?? "",
                    ]
                    lines.append(fields.map(escape).joined(separator: ","))
                }
            }
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func orderedExercises(_ session: Session) -> [Exercise] {
        (session.exercises ?? []).sorted { ($0.order ?? 0) < ($1.order ?? 0) }
    }

    private static func orderedSets(_ exercise: Exercise) -> [SetRow] {
        (exercise.sets ?? []).sorted { ($0.order ?? 0) < ($1.order ?? 0) }
    }

    private static func positive(_ value: Double?, digits: Int = 1) -> String {
        guard let value, value > 0 else { return "" }
        return number(value, digits: digits)
    }

    private static func number(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// One exported set: its metrics plus rest and notes, flattened into one object.
struct SetExtras: Encodable {
    var metrics: WorkoutDataExport.Metrics?
    var restSeconds: Double?
    var notes: String?

    func encode(to encoder: Encoder) throws {
        try metrics?.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(restSeconds, forKey: .restSeconds)
        try container.encodeIfPresent(notes, forKey: .notes)
    }
    private enum CodingKeys: String, CodingKey { case restSeconds, notes }
}
