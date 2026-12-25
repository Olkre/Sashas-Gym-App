import Foundation

struct Exercise: Codable, Identifiable {
    let id: String
    let name: String
    let exerciseType: String
    let icon: String?
    let description: String?
    let isArchived: Bool
    let categories: [String]
    let primaryMuscleCategoryName: String?
    let hasMuscleActivations: Bool
    let activationCount: Double
    /// Per-muscle activation data used to weight live body-map intensity.
    /// This remains optional so locally cached exercise libraries from older
    /// app versions continue to decode normally.
    let muscleActivations: [ExerciseMuscleActivation]?
    let lastUsed: String?
    let recentSessionCount: Int?

    init(
        id: String,
        name: String,
        exerciseType: String,
        isArchived: Bool,
        categories: [String],
        primaryMuscleCategoryName: String?,
        hasMuscleActivations: Bool,
        activationCount: Double,
        muscleActivations: [ExerciseMuscleActivation]? = nil,
        lastUsed: String?,
        icon: String? = nil,
        recentSessionCount: Int? = nil,
        description: String? = nil
    ) {
        self.id = id
        self.name = name
        self.exerciseType = exerciseType
        self.icon = icon
        self.description = description
        self.isArchived = isArchived
        self.categories = categories
        self.primaryMuscleCategoryName = primaryMuscleCategoryName
        self.hasMuscleActivations = hasMuscleActivations
        self.activationCount = activationCount
        self.muscleActivations = muscleActivations
        self.lastUsed = lastUsed
        self.recentSessionCount = recentSessionCount
    }

    var lastUsedDate: Date? {
        guard let lastUsed else {
            return nil
        }

        return Self.fractionalISO8601Formatter.date(from: lastUsed) ?? Self.iso8601Formatter.date(from: lastUsed)
    }

    var exerciseTypeDisplay: String {
        switch exerciseType {
        case "machine":
            "Machine"
        case "dumbbell":
            "Dumbbell"
        case "barbell":
            "Barbell"
        case "smith":
            "Smith"
        case "cable":
            "Cable"
        case "calisthenics":
            "Calisthenics"
        case "holds":
            "Holds"
        case "cardio":
            "Cardio"
        case "activity":
            "Activity"
        default:
            "General"
        }
    }

    private static let iso8601Formatter = ISO8601DateFormatter()

    private static let fractionalISO8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case exerciseType
        case icon
        case isArchived
        case categories
        case primaryMuscleCategoryName
        case hasMuscleActivations
        case activationCount
        case muscleActivations
        case lastUsed = "last_used"
        case recentSessionCount = "recent_session_count"
    }
}

struct ExerciseMuscleActivation: Codable, Identifiable {
    let muscleGroupId: String
    let muscleName: String
    let activationPercent: Double

    var id: String { muscleGroupId }
}

struct ExerciseOverviewResponse: Decodable {
    let exercise: ExerciseOverviewExercise
    let activations: [ExerciseActivation]
    let topPerformers: [ExerciseTopPerformer]
    let totalPerformers: Int?

    private enum CodingKeys: String, CodingKey {
        case exercise
        case activations
        case topPerformers
        case totalPerformers
    }
}

struct ExerciseOverviewExercise: Decodable {
    let id: String
    let name: String
    let description: String?
    let icon: String?
    let exerciseType: String
    let exerciseTypeDisplay: String

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case icon
        case exerciseType
        case exerciseTypeDisplay
    }
}

struct ExerciseActivation: Decodable, Identifiable {
    var id: String { muscleGroupId }
    let muscleGroupId: String
    let muscleName: String
    let categoryId: String?
    let categoryName: String?
    let activationPercent: Double
}

struct ExerciseTopPerformer: Decodable, Identifiable {
    var id: String { userId }
    let rank: Int?
    let userId: String
    let sessionId: String
    let userName: String
    let userImageUrl: String?
    let label: String
    let kind: String?
    let weightLb: Double?
    let reps: Double?
    let performedAt: Double
    let sessionsCount: Int?
    let setsCount: Int?
    let isSelf: Bool?
}

extension Array where Element == Exercise {
    func sortedByLastUsed() -> [Exercise] {
        // Parse each timestamp once, rather than twice per sort comparison.
        map { (exercise: $0, lastUsed: $0.lastUsedDate) }
            .sorted { first, second in
                switch (first.lastUsed, second.lastUsed) {
                case let (firstDate?, secondDate?) where firstDate != secondDate:
                    return firstDate > secondDate
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return first.exercise.name.localizedCaseInsensitiveCompare(second.exercise.name) == .orderedAscending
                }
            }
            .map(\.exercise)
    }
}

struct ExerciseCategoryResponse: Decodable {
    let exercises: [CategoryExerciseResponse]
}

struct CategoryExerciseResponse: Decodable {
    let id: String
    let name: String
    let exerciseType: String
    let icon: String?
    let lastUsed: String?
    let recentSessionCount: Int?
    let neverDone: Bool
    let activations: [CategoryExerciseActivationResponse]

    var exercise: Exercise {
        Exercise(
            id: id,
            name: name,
            exerciseType: exerciseType,
            isArchived: false,
            categories: activationCategories,
            primaryMuscleCategoryName: activations.first?.muscle.category?.name,
            hasMuscleActivations: !activations.isEmpty,
            activationCount: Double(activations.count),
            lastUsed: lastUsed,
            icon: icon,
            recentSessionCount: recentSessionCount
        )
    }

    var lastUsedDate: Date? {
        guard let lastUsed else {
            return nil
        }

        return Self.fractionalISO8601Formatter.date(from: lastUsed) ?? Self.iso8601Formatter.date(from: lastUsed)
    }

    private var activationCategories: [String] {
        var seenCategories = Set<String>()
        return activations.compactMap { activation in
            guard let categoryName = activation.muscle.category?.name,
                  seenCategories.insert(categoryName).inserted else {
                return nil
            }

            return categoryName
        }
    }

    private static let iso8601Formatter = ISO8601DateFormatter()

    private static let fractionalISO8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case exerciseType = "exercise_type"
        case icon
        case lastUsed = "last_used"
        case recentSessionCount = "recent_session_count"
        case neverDone = "never_done"
        case activations
    }
}

struct CategoryExerciseActivationResponse: Decodable {
    let muscle: CategoryExerciseMuscleResponse
}

struct CategoryExerciseMuscleResponse: Decodable {
    let category: CategoryExerciseMuscleCategoryResponse?
}

struct CategoryExerciseMuscleCategoryResponse: Decodable {
    let name: String
}

extension Exercise: Hashable {
    static func == (lhs: Exercise, rhs: Exercise) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
