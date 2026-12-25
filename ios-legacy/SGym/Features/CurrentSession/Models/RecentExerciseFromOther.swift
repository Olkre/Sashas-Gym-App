import Foundation

struct RecentExerciseFromOther: Decodable, Identifiable {
    let id: String
    let name: String
    let exerciseType: String?
    let exerciseTypeDisplay: String?
    let lastStartedAt: Double
    let activeUserCount: Int
    let activeUsers: [RecentExerciseUser]
    let representativeUserName: String?
    let representativeUserEmail: String?
    let representativeUserImageUrl: String?

    var relativeStartedAtText: String {
        let date = Date(timeIntervalSince1970: lastStartedAt / 1_000)
        let seconds = max(Int(Date().timeIntervalSince(date)), 0)

        if seconds < 60 {
            return "now"
        }

        let minutes = seconds / 60
        if minutes < 60 {
            return "\(minutes)m ago"
        }

        let hours = minutes / 60
        if hours < 24 {
            return "\(hours)h ago"
        }

        return "\(hours / 24)d ago"
    }

    var fallbackCard: AppCardItem {
        AppCardItem(
            exerciseID: id,
            icon: Self.iconName(for: exerciseType),
            title: name,
            exerciseType: exerciseType,
            sets: [],
            previousEntries: [],
            image: .pic
        )
    }

    private static func iconName(for exerciseType: String?) -> String {
        switch exerciseType {
        case "machine":
            "figure.strengthtraining.traditional"
        case "barbell", "dumbbell", "cable", "smith":
            "dumbbell.fill"
        case "cardio":
            "figure.run"
        case "calisthenics":
            "figure.core.training"
        default:
            "figure.strengthtraining.functional"
        }
    }
}

struct RecentExerciseUser: Decodable, Identifiable {
    let userId: String
    let name: String?
    let email: String?
    let imageUrl: String?

    var id: String { userId }

    var displayInitial: String {
        let source = name?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? email?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? "?"
        return String(source.prefix(1)).uppercased()
    }
}

struct RecentExercisesFromOthersArgs: Encodable {
    let hours: Int
    let limit: Int
}
