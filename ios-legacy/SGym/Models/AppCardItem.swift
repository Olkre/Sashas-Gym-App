import SwiftUI

struct AppCardItem: Identifiable {
    let id: UUID
    let exerciseID: String?
    let icon: String
    let title: String
    /// Mirrors `Exercise.exerciseType` so compact session cards can render the
    /// right metrics without needing to look up the full exercise model.
    let exerciseType: String?
    let sets: [ExerciseSetSummary]
    let previousEntries: [PreviousExerciseEntry]
    let image: ImageResource
    let lastUsed: String?

    init(
        id: UUID = UUID(),
        exerciseID: String? = nil,
        icon: String,
        title: String,
        exerciseType: String? = nil,
        sets: [ExerciseSetSummary],
        previousEntries: [PreviousExerciseEntry],
        image: ImageResource,
        lastUsed: String? = nil
    ) {
        self.id = id
        self.exerciseID = exerciseID
        self.icon = icon
        self.title = title
        self.exerciseType = exerciseType
        self.sets = sets
        self.previousEntries = previousEntries
        self.image = image
        self.lastUsed = lastUsed
    }

    var progressHistory: [ExerciseProgressSession] {
        let visibleEntries = previousEntries.enumerated().map { index, entry in
            return ExerciseProgressSession(
                sessionID: "\(id.uuidString)-history-\(index)",
                date: Self.progressDateString(from: Self.date(from: entry.date)),
                sets: entry.sets.enumerated().map { setIndex, set in
                    ExerciseProgressSet(
                        id: "\(id.uuidString)-history-\(index)-set-\(setIndex)",
                        reps: Int(set.reps) ?? 0,
                        weight: Double(set.weight) ?? 0,
                        comments: nil,
                        startTime: Self.progressDateString(from: Self.date(from: entry.date))
                    )
                }
            )
        }

        guard let oldestEntry = previousEntries.last else {
            return visibleEntries
        }

        let seed = title.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let oldestDate = Self.date(from: oldestEntry.date)
        let sourceSets = oldestEntry.sets.isEmpty ? sets : oldestEntry.sets
        let extraEntries = (1...8).map { offset in
            let entryDate = oldestDate.flatMap {
                Calendar.current.date(byAdding: .day, value: -(offset * 3), to: $0)
            }
            let entryDateString = Self.progressDateString(from: entryDate)

            return ExerciseProgressSession(
                sessionID: "\(id.uuidString)-generated-history-\(offset)",
                date: entryDateString,
                sets: sourceSets.enumerated().map { setIndex, set in
                    let reps = max((Int(set.reps) ?? 0) - ((offset + setIndex + seed) % 3), 1)
                    let weight = max((Double(set.weight) ?? 0) - Double(offset * 5) + Double((seed + setIndex) % 4), 0)

                    return ExerciseProgressSet(
                        id: "\(id.uuidString)-generated-history-\(offset)-set-\(setIndex)",
                        reps: reps,
                        weight: weight,
                        comments: nil,
                        startTime: entryDateString
                    )
                }
            )
        }

        return visibleEntries + extraEntries
    }

    private static func date(from shortDate: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d yyyy"
        return formatter.date(from: "\(shortDate) 2026")
    }

    private static func progressDateString(from date: Date?) -> String {
        ISO8601DateFormatter().string(from: date ?? Date())
    }

    var iconColors: (background: Color, foreground: Color) {
        Self.iconColors(for: title)
    }

    static func iconColors(for title: String) -> (background: Color, foreground: Color) {
        let pairs: [(Color, Color)] = [
            (Color(red: 0.851, green: 0.980, blue: 0.831), Color(red: 0.039, green: 0.588, blue: 0.039)), // Green
            (Color(red: 0.82, green: 0.95, blue: 0.96), Color(red: 0.07, green: 0.55, blue: 0.59)),     // Teal
            (Color(red: 0.92, green: 0.88, blue: 0.98), Color(red: 0.47, green: 0.32, blue: 0.77)),     // Purple
            (Color(red: 0.98, green: 0.88, blue: 0.82), Color(red: 0.85, green: 0.44, blue: 0.16)),     // Orange
            (Color(red: 0.85, green: 0.91, blue: 0.99), Color(red: 0.20, green: 0.46, blue: 0.85)),     // Blue
            (Color(red: 0.98, green: 0.86, blue: 0.90), Color(red: 0.80, green: 0.26, blue: 0.46))      // Pink
        ]
        
        let darkPairs: [(Color, Color)] = [
            (Color(red: 0.46, green: 0.84, blue: 0.46).opacity(0.18), Color(red: 0.46, green: 0.84, blue: 0.46)), // Green
            (Color(red: 0.35, green: 0.80, blue: 0.85).opacity(0.18), Color(red: 0.35, green: 0.80, blue: 0.85)), // Teal
            (Color(red: 0.70, green: 0.55, blue: 0.95).opacity(0.18), Color(red: 0.70, green: 0.55, blue: 0.95)), // Purple
            (Color(red: 0.95, green: 0.65, blue: 0.40).opacity(0.18), Color(red: 0.95, green: 0.65, blue: 0.40)), // Orange
            (Color(red: 0.50, green: 0.70, blue: 0.98).opacity(0.18), Color(red: 0.50, green: 0.70, blue: 0.98)), // Blue
            (Color(red: 0.95, green: 0.55, blue: 0.70).opacity(0.18), Color(red: 0.95, green: 0.55, blue: 0.70))  // Pink
        ]
        
        let seed = title.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let index = seed % pairs.count
        
        let lightColors = pairs[index]
        let darkColors = darkPairs[index]
        
        let background = Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(darkColors.0)
                : UIColor(lightColors.0)
        })
        
        let foreground = Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(darkColors.1)
                : UIColor(lightColors.1)
        })
        
        return (background, foreground)
    }

    var lastUsedDisplayString: String {
        if let lastUsed {
            let formatter = ISO8601DateFormatter()
            let fractionalFormatter = ISO8601DateFormatter()
            fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            
            if let date = fractionalFormatter.date(from: lastUsed) ?? formatter.date(from: lastUsed) {
                let calendar = Calendar.current
                let startOfDate = calendar.startOfDay(for: date)
                let startOfNow = calendar.startOfDay(for: Date())
                let components = calendar.dateComponents([.day], from: startOfDate, to: startOfNow)
                
                if let days = components.day {
                    if days == 0 {
                        return "today"
                    } else if days < 7 {
                        return "\(days)d"
                    } else if days < 30 {
                        return "\(days / 7)wk"
                    } else {
                        return "\(days / 30)mo"
                    }
                }
            }
        }
        
        if let firstEntry = previousEntries.first {
            return Self.abbreviateDaysAgo(firstEntry.daysAgo)
        }
        
        return "never"
    }

    private static func abbreviateDaysAgo(_ daysAgo: String) -> String {
        let lower = daysAgo.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if lower.contains("day") {
            if let number = lower.components(separatedBy: CharacterSet.decimalDigits.inverted).first(where: { !$0.isEmpty }) {
                return "\(number)d"
            }
            return "1d"
        }
        if lower.contains("yesterday") {
            return "1d"
        }
        if lower.contains("week") {
            if let number = lower.components(separatedBy: CharacterSet.decimalDigits.inverted).first(where: { !$0.isEmpty }) {
                return "\(number)wk"
            }
            return "1wk"
        }
        if lower.contains("month") {
            if let number = lower.components(separatedBy: CharacterSet.decimalDigits.inverted).first(where: { !$0.isEmpty }) {
                return "\(number)mo"
            }
            return "1mo"
        }
        if lower.contains("year") {
            if let number = lower.components(separatedBy: CharacterSet.decimalDigits.inverted).first(where: { !$0.isEmpty }) {
                if let numVal = Int(number) {
                    return "\(numVal * 12)mo"
                }
                return "\(number)y"
            }
            return "1y"
        }
        return lower
    }
}

struct ExerciseSetSummary: Identifiable, Equatable {
    var id: String { "\(reps)-\(weight)" }
    let reps: String
    let weight: String
    var comment: String? = nil
}

struct PreviousExerciseEntry: Identifiable, Equatable {
    let id: String
    let date: String
    let daysAgo: String
    let sets: [ExerciseSetSummary]

    init(id: String? = nil, date: String, daysAgo: String, sets: [ExerciseSetSummary]) {
        self.id = id ?? date
        self.date = date
        self.daysAgo = daysAgo
        self.sets = sets
    }
}

extension WorkoutExercise {
    var zoomTransitionID: String {
        "session-exercise-card-\(id.uuidString)"
    }

    var exerciseCardItem: AppCardItem {
        AppCardItem(
            id: id,
            exerciseID: exercise.id,
            icon: exercise.workoutIconName,
            title: exercise.name,
            exerciseType: exercise.exerciseType,
            sets: exerciseSetSummaries,
            previousEntries: [],
            image: .pic,
            lastUsed: exercise.lastUsed
        )
    }

    var exerciseSetSummaries: [ExerciseSetSummary] {
        meaningfulSets.map {
            ExerciseSetSummary(reps: $0.reps, weight: $0.weight)
        }
    }
}
