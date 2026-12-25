import Foundation

enum WeeklyBodyMapStorage {
    // Must match the application-group entitlement on both the app and widget
    // targets. Otherwise each process silently reads from a different domain.
    static let appGroup = "group.com.oleksandrkre.sashasgymconvex"
    static let snapshotKey = "weekly_body_map_snapshot_v2"
    static let trainingInsightsKey = "training_widget_insights_v1"
    static let bodyMapGenderKey = "weekly_body_map_gender_v1"
    static let activityColorKey = "weekly_body_map_activity_color_v1"
    static let defaultActivityColorHex = "30A32E"
    static let legacyMuscleKey = "weekly_body_map_v1"
    static let legacyRecommendationsKey = "weekly_body_map_recommendations_v1"

    @discardableResult
    static func saveBodyMapGender(_ gender: String) -> Bool {
        guard let defaults = UserDefaults(suiteName: appGroup) else { return false }
        let normalizedGender = BodyMapGender(profileValue: gender).rawValue
        guard defaults.string(forKey: bodyMapGenderKey) != normalizedGender else {
            return false
        }

        defaults.set(normalizedGender, forKey: bodyMapGenderKey)
        return true
    }

    static func bodyMapGender(in defaults: UserDefaults? = UserDefaults(suiteName: appGroup)) -> BodyMapGender {
        BodyMapGender(profileValue: defaults?.string(forKey: bodyMapGenderKey))
    }

    @discardableResult
    static func saveActivityColor(
        _ hex: String,
        in defaults: UserDefaults? = UserDefaults(suiteName: appGroup)
    ) -> Bool {
        guard let defaults else { return false }
        let normalizedHex = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).uppercased()
        guard normalizedHex.count == 6,
              UInt32(normalizedHex, radix: 16) != nil,
              defaults.string(forKey: activityColorKey) != normalizedHex else {
            return false
        }

        defaults.set(normalizedHex, forKey: activityColorKey)
        return true
    }

    static func activityColorHex(in defaults: UserDefaults? = UserDefaults(suiteName: appGroup)) -> String {
        guard let hex = defaults?.string(forKey: activityColorKey),
              hex.count == 6,
              UInt32(hex, radix: 16) != nil else {
            return defaultActivityColorHex
        }
        return hex
    }
}

struct TrainingWidgetInsights: Codable, Equatable {
    let streak: Int
    let lastWorkoutTitle: String?
    let leastTrainedMuscles: [String]
    /// Workout days as "yyyy-MM-dd" in the user's time zone, for the calendar
    /// widget. Optional so snapshots saved by older builds still decode.
    var workoutDays: [String]? = nil
}

struct WeeklyBodyMapSnapshot: Codable, Equatable {
    struct Muscle: Codable, Equatable {
        let name: String
        let sets: Int
    }

    struct Recommendation: Codable, Equatable {
        let name: String
        let currentSets: Int
        let targetSets: Int
        let lastTrainedAt: Double?
    }

    let ownerID: String
    let generatedAt: Date
    let weekStart: Date
    let muscles: [Muscle]
    let recommendations: [Recommendation]

    func adjustedForCurrentWeek(
        at date: Date,
        calendar: Calendar = .current
    ) -> WeeklyBodyMapSnapshot {
        let currentWeekStart = Self.weekStart(for: date, calendar: calendar)
        guard !calendar.isDate(weekStart, inSameDayAs: currentWeekStart) else {
            return self
        }

        return WeeklyBodyMapSnapshot(
            ownerID: ownerID,
            generatedAt: generatedAt,
            weekStart: currentWeekStart,
            muscles: [],
            recommendations: recommendations.map {
                Recommendation(
                    name: $0.name,
                    currentSets: 0,
                    targetSets: $0.targetSets,
                    lastTrainedAt: $0.lastTrainedAt
                )
            }
        )
    }

    static func weekStart(
        for date: Date,
        calendar: Calendar = .current
    ) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start
            ?? calendar.startOfDay(for: date)
    }
}
