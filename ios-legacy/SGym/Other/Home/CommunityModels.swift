import Foundation

struct CommunityActivity: Codable, Identifiable, Hashable {
    let id: String
    let userId: String
    let startedAt: Double
    let durationMinutes: Int
    let exercisesCount: Int
    let setsCount: Int
    let streak: Int?
    let isFollowing: Bool
    let isFollowedBy: Bool
    let isFriend: Bool
    let userName: String
    let userEmail: String?
    let userImageUrl: String?

    var startDate: Date { Date(timeIntervalSince1970: startedAt / 1_000) }
}

struct LeaderboardEntry: Codable, Identifiable, Hashable {
    var id: String { userId }
    let userId: String
    let userName: String
    let userEmail: String?
    let userImageUrl: String?
    let sessionsCount: Int
    let setsCount: Int
    let streak: Int?
    let rank: Int?
    let isSelf: Bool
    let isFollowing: Bool
    let isFollowedBy: Bool
    let isFriend: Bool
}

struct WeeklyTargetItem: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let currentSets: Int
    let targetSets: Int
    let lastTrainedAt: Double?

    var lastTrainedDate: Date? {
        lastTrainedAt.map { Date(timeIntervalSince1970: $0 / 1_000) }
    }
}

struct MuscleGoal: Codable, Identifiable, Hashable {
    var id: String { categoryId }
    let categoryId: String
    let name: String
    let description: String
    var targetSets: Int
    let isCustom: Bool
}

struct MuscleGoalUpdate: Encodable {
    let categoryId: String
    let targetSets: Int
}

struct SetMuscleGoalsArgs: Encodable {
    let goals: [MuscleGoalUpdate]
}

struct ConvexUserIDArgs: Encodable { let userId: String }
struct FeedbackArgs: Encodable { let message: String }
struct WeightEntryArgs: Encodable { let weightLb: Double; let recordedAt: Double }
struct FollowResponse: Decodable { let success: Bool; let isFollowing: Bool }
struct BlockResponse: Decodable { let success: Bool }

struct WeightProgress: Decodable {
    let latestWeightLb: Double?
    let previousWeightLb: Double?
    let changeFromStartLb: Double?
    let entries: [WeightEntry]
}

struct WeightEntry: Decodable, Identifiable {
    let id: String
    let weightLb: Double
    let recordedAt: Double
    var date: Date { Date(timeIntervalSince1970: recordedAt / 1_000) }
}

nonisolated struct UserProfileArgs: Encodable {
    let userId: String
    let days: Int
    let recentSessionsLimit: Int
    let timeZone: String
}

struct CommunityUserProfile: Decodable {
    let userId: String
    let isSelf: Bool
    let isPrivate: Bool
    var isBlocked: Bool
    var isFollowing: Bool
    let isFollowedBy: Bool
    let isFriend: Bool
    let name: String
    let email: String?
    let imageUrl: String?
    /// The body-map preference saved on the user's Convex profile.
    let gender: String?
    /// Activity for the current calendar week in the viewer's time zone.
    /// This is returned by `home:userProfileOverview` for community profiles.
    let weeklyMuscleUsage: [MuscleUsageSummaryItem]?
    /// Completed workout days returned by the profile overview, in the viewer's time zone.
    let weeklySummary: CalendarSummary?
    let recentSessions: [RecentSession]

    private enum CodingKeys: String, CodingKey {
        case userId
        case isSelf
        case isPrivate
        case isBlocked
        case isFollowing
        case isFollowedBy
        case isFriend
        case name
        case email
        case imageUrl
        case gender
        case weeklyMuscleUsage
        case weeklySummary
        case muscleUsageSummary
        case recentSessions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        userId = try container.decode(String.self, forKey: .userId)
        isSelf = try container.decode(Bool.self, forKey: .isSelf)
        isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        isBlocked = try container.decodeIfPresent(Bool.self, forKey: .isBlocked) ?? false
        isFollowing = try container.decodeIfPresent(Bool.self, forKey: .isFollowing) ?? false
        isFollowedBy = try container.decodeIfPresent(Bool.self, forKey: .isFollowedBy) ?? false
        isFriend = try container.decodeIfPresent(Bool.self, forKey: .isFriend) ?? false
        name = try container.decode(String.self, forKey: .name)
        email = try container.decodeIfPresent(String.self, forKey: .email)
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl)
        gender = try container.decodeIfPresent(String.self, forKey: .gender)
        weeklyMuscleUsage = try container.decodeIfPresent([MuscleUsageSummaryItem].self, forKey: .weeklyMuscleUsage)
            ?? container.decodeIfPresent([MuscleUsageSummaryItem].self, forKey: .muscleUsageSummary)
        weeklySummary = try container.decodeIfPresent(CalendarSummary.self, forKey: .weeklySummary)
        recentSessions = try container.decodeIfPresent([RecentSession].self, forKey: .recentSessions) ?? []
    }
}

extension CommunityUserProfile {
    /// A display-ready value for the profile header, including missing or unknown data.
    var genderLabel: String {
        switch gender?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "male": "Male"
        case "female": "Female"
        case "nonbinary", "non-binary": "Non-binary"
        case let value? where !value.isEmpty: value.capitalized
        default: "Unknown"
        }
    }
}

struct BlockedUser: Decodable, Identifiable, Hashable {
    var id: String { userId }
    let userId: String
    let name: String
    let email: String?
    let imageUrl: String?
    let blockedAt: Double

    var blockedAtDate: Date {
        Date(timeIntervalSince1970: blockedAt / 1_000)
    }
}
