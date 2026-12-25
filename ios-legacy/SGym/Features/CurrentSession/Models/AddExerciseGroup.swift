import SwiftUI

enum ExerciseLibrarySortOrder: String, CaseIterable, Identifiable {
    case weeklyTarget
    case alphabetical
    case recentlyUsed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weeklyTarget: "Weekly Target"
        case .alphabetical: "Alphabetical"
        case .recentlyUsed: "Recently Used"
        }
    }

    var systemImage: String {
        switch self {
        case .weeklyTarget: "target"
        case .alphabetical: "textformat.abc"
        case .recentlyUsed: "clock"
        }
    }
}

enum WeeklyTargetOrdering {
    static func sorted(_ items: [WeeklyTargetItem]) -> [WeeklyTargetItem] {
        let categories = items.filter { $0.id != "all" }.sorted {
            let left = $0.targetSets > 0 ? Double($0.currentSets) / Double($0.targetSets) : 1
            let right = $1.targetSets > 0 ? Double($1.currentSets) / Double($1.targetSets) : 1
            if left != right { return left < right }
            return ($0.lastTrainedAt ?? 0) < ($1.lastTrainedAt ?? 0)
        }

        return categories + items.filter { $0.id == "all" }
    }

    static func sortedProgressItems(
        _ items: [WeeklyTargetSessionProgress.ProgressItem]
    ) -> [WeeklyTargetSessionProgress.ProgressItem] {
        let categories = items.filter { $0.id != "all" }.sorted {
            let left = $0.targetSets > 0 ? Double($0.totalSets) / Double($0.targetSets) : 1
            let right = $1.targetSets > 0 ? Double($1.totalSets) / Double($1.targetSets) : 1
            if left != right { return left < right }
            return ($0.lastTrainedAt ?? 0) < ($1.lastTrainedAt ?? 0)
        }

        return categories + items.filter { $0.id == "all" }
    }
}

struct AddExerciseGroup: Identifiable {
    let title: String
    let cards: [AppCardItem]
    let isUsedInSession: Bool

    var id: String { title }
}

enum AddExerciseMuscleGroup: String, CaseIterable {
    case chest = "Chest"
    case shoulders = "Shoulders"
    case back = "Back"
    case biceps = "Biceps"
    case triceps = "Triceps"
    case forearms = "Forearms"
    case core = "Core"
    case upperLegs = "Upper Legs"
    case calves = "Calves"
    case other = "Other"

    static func group(
        exercises: [Exercise],
        cardByExerciseID: [String: AppCardItem],
        usedGroups: Set<AddExerciseMuscleGroup> = [],
        sortOrder: ExerciseLibrarySortOrder = .alphabetical,
        weeklyTargets: [WeeklyTargetItem] = []
    ) -> [AddExerciseGroup] {
        let groupedCards = Dictionary(grouping: exercises) { muscleGroup(for: $0) }
            .mapValues { exercises in
                exercises
                    .sortedByLastUsedForLibrary()
                    .compactMap { cardByExerciseID[$0.id] }
            }

        return orderedGroups(
            from: groupedCards,
            usedGroups: usedGroups,
            sortOrder: sortOrder,
            weeklyTargets: weeklyTargets
        )
    }

    static func group(
        cards: [AppCardItem],
        usedGroups: Set<AddExerciseMuscleGroup> = [],
        sortOrder: ExerciseLibrarySortOrder = .alphabetical,
        weeklyTargets: [WeeklyTargetItem] = []
    ) -> [AddExerciseGroup] {
        let groupedCards = Dictionary(grouping: cards) { muscleGroup(for: $0.title) }
            .mapValues { cards in
                cards.sortedByLastUsedForLibrary()
            }

        return orderedGroups(
            from: groupedCards,
            usedGroups: usedGroups,
            sortOrder: sortOrder,
            weeklyTargets: weeklyTargets
        )
    }

    private static func orderedGroups(
        from groupedCards: [AddExerciseMuscleGroup: [AppCardItem]],
        usedGroups: Set<AddExerciseMuscleGroup>,
        sortOrder: ExerciseLibrarySortOrder,
        weeklyTargets: [WeeklyTargetItem]
    ) -> [AddExerciseGroup] {
        let fixedRank = Dictionary(uniqueKeysWithValues: allCases.enumerated().map { ($1, $0) })
        let targetRank = Dictionary(
            WeeklyTargetOrdering.sorted(weeklyTargets)
                .filter { $0.id != "all" }
                .enumerated()
                .map { (muscleGroup(forCategoryName: $1.name), $0) },
            uniquingKeysWith: min
        )
        // A group comparator runs repeatedly; never parse every card's date
        // again for each comparison while the UI is waiting for this snapshot.
        let mostRecentByGroup: [AddExerciseMuscleGroup: Date] = sortOrder == .recentlyUsed
            ? groupedCards.compactMapValues { $0.compactMap(\.lastUsedDateForLibrary).max() }
            : [:]

        let orderedMuscleGroups = allCases.sorted { lhs, rhs in
            let leftIsUsed = usedGroups.contains(lhs)
            let rightIsUsed = usedGroups.contains(rhs)
            if leftIsUsed != rightIsUsed {
                return leftIsUsed
            }

            switch sortOrder {
            case .weeklyTarget:
                let leftRank = targetRank[lhs] ?? Int.max
                let rightRank = targetRank[rhs] ?? Int.max
                if leftRank != rightRank { return leftRank < rightRank }
            case .alphabetical:
                let comparison = lhs.rawValue.localizedCaseInsensitiveCompare(rhs.rawValue)
                if comparison != .orderedSame { return comparison == .orderedAscending }
            case .recentlyUsed:
                let leftDate = mostRecentByGroup[lhs]
                let rightDate = mostRecentByGroup[rhs]
                switch (leftDate, rightDate) {
                case let (left?, right?) where left != right:
                    return left > right
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    break
                }
            }

            return fixedRank[lhs, default: Int.max] < fixedRank[rhs, default: Int.max]
        }

        return orderedMuscleGroups.compactMap { group in
            guard let cards = groupedCards[group], !cards.isEmpty else { return nil }
            return AddExerciseGroup(
                title: group.rawValue,
                cards: cards,
                isUsedInSession: usedGroups.contains(group)
            )
        }
    }

    static func muscleGroup(for exercise: Exercise) -> AddExerciseMuscleGroup {
        if let primaryCategoryName = exercise.primaryMuscleCategoryName {
            return muscleGroup(forCategoryName: primaryCategoryName)
        }

        let searchableText = (exercise.categories + [exercise.name])
            .joined(separator: " ")
            .lowercased()

        return muscleGroup(for: searchableText)
    }

    static func muscleGroup(forCategoryName categoryName: String) -> AddExerciseMuscleGroup {
        switch categoryName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "biceps", "bicep":
            return .biceps
        case "triceps", "tricep":
            return .triceps
        case "forearms", "forearm":
            return .forearms
        case "core", "abs", "abdominals", "obliques", "oblique":
            return .core
        case "calves":
            return .calves
        case "upper legs", "quadriceps", "quads", "hamstrings", "glutes":
            return .upperLegs
        case "chest", "upper chest", "lower chest", "pecs", "pectorals":
            return .chest
        case "shoulders", "front delts", "side delts", "rear delts", "delts":
            return .shoulders
        case "back", "upper back", "lower back", "lat", "lats", "traps", "trapezius":
            return .back
        default:
            return .other
        }
    }

    static func muscleGroup(for title: String) -> AddExerciseMuscleGroup {
        let text = title.lowercased()

        if text.contains("bicep") || text.contains("curl") {
            return .biceps
        }

        if text.contains("tricep") || text.contains("pushdown") || text.contains("skull crusher") {
            return .triceps
        }

        if text.contains("forearm") || text.contains("wrist curl") || text.contains("wrist extension") {
            return .forearms
        }

        if text.contains("ab ")
            || text.hasPrefix("ab ")
            || text.contains("abs")
            || text.contains("oblique")
            || text.contains("crunch")
            || text.contains("plank")
            || text.contains("core")
            || text.contains("leg raise") {
            return .core
        }

        if text.contains("calf") || text.contains("calves") {
            return .calves
        }

        if text.contains("quad") || text.contains("hamstring") || text.contains("glute") || text.contains("adductor") || text.contains("abductor") || text.contains("upper leg") || text.contains("squat") || text.contains("lunge") {
            return .upperLegs
        }

        if text.contains("shoulder") || text.contains("delt") || text.contains("lateral raise") {
            return .shoulders
        }

        if text.contains("chest") || text.contains("pec") || text.contains("bench") {
            return .chest
        }

        if text.contains("lat ")
            || text.hasSuffix(" lat")
            || text.contains("pulldown")
            || text.contains("pull down")
            || text.contains("pull-up")
            || text.contains("pullup")
            || text.contains("chin-up")
            || text.contains("chinup")
            || text.contains(" row")
            || text.hasPrefix("row")
            || text.contains("deadlift")
            || text.contains("back extension") {
            return .back
        }

        return .other
    }
}

private extension Array where Element == AppCardItem {
    func sortedByLastUsedForLibrary() -> [AppCardItem] {
        map { (card: $0, lastUsed: $0.lastUsedDateForLibrary) }.sorted { lhs, rhs in
            switch (lhs.lastUsed, rhs.lastUsed) {
            case let (left?, right?) where left != right:
                return left > right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return lhs.card.title.localizedCaseInsensitiveCompare(rhs.card.title) == .orderedAscending
            }
        }.map(\.card)
    }
}

private extension AppCardItem {
    var lastUsedDateForLibrary: Date? {
        guard let lastUsed else { return nil }
        return Self.libraryFractionalDateFormatter.date(from: lastUsed)
            ?? Self.libraryDateFormatter.date(from: lastUsed)
    }

    private static let libraryDateFormatter = ISO8601DateFormatter()
    private static let libraryFractionalDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

private extension Array where Element == Exercise {
    func sortedByLastUsedForLibrary() -> [Exercise] {
        map { (exercise: $0, lastUsed: $0.lastUsedDate) }.sorted { lhs, rhs in
            switch (lhs.lastUsed, rhs.lastUsed) {
            case let (left?, right?) where left != right:
                return left > right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return lhs.exercise.name.localizedCaseInsensitiveCompare(rhs.exercise.name) == .orderedAscending
            }
        }.map(\.exercise)
    }
}

extension AppCardItem {
    var zoomTransitionID: String {
        "current-session-card-\(id.uuidString)"
    }
}

extension Exercise {
    var currentSessionLibraryCard: AppCardItem {
        AppCardItem(
            id: currentSessionLibraryCardID,
            exerciseID: id,
            icon: workoutIconName,
            title: name,
            exerciseType: exerciseType,
            sets: [],
            previousEntries: [],
            image: .pic,
            lastUsed: lastUsed
        )
    }

    var currentSessionLibraryCardID: UUID {
        let bytes = Array(id.utf8)
        let firstHash = Self.fnv1aHash(bytes, seed: 0xcbf29ce484222325)
        let secondHash = Self.fnv1aHash(bytes.reversed(), seed: 0x9e3779b97f4a7c15)

        return UUID(uuid: (
            UInt8((firstHash >> 56) & 0xff),
            UInt8((firstHash >> 48) & 0xff),
            UInt8((firstHash >> 40) & 0xff),
            UInt8((firstHash >> 32) & 0xff),
            UInt8((firstHash >> 24) & 0xff),
            UInt8((firstHash >> 16) & 0xff),
            UInt8((firstHash >> 8) & 0xff),
            UInt8(firstHash & 0xff),
            UInt8((secondHash >> 56) & 0xff),
            UInt8((secondHash >> 48) & 0xff),
            UInt8((secondHash >> 40) & 0xff),
            UInt8((secondHash >> 32) & 0xff),
            UInt8((secondHash >> 24) & 0xff),
            UInt8((secondHash >> 16) & 0xff),
            UInt8((secondHash >> 8) & 0xff),
            UInt8(secondHash & 0xff)
        ))
    }

    static func fnv1aHash<Bytes: Sequence>(_ bytes: Bytes, seed: UInt64) -> UInt64 where Bytes.Element == UInt8 {
        bytes.reduce(seed) { hash, byte in
            (hash ^ UInt64(byte)) &* 0x100000001b3
        }
    }
}

let otherExerciseCards: [AppCardItem] = [
    .init(
        icon: "figure.squat",
        title: "Back Squat",
        sets: [],
        previousEntries: [
            .init(date: "Jun 20", daysAgo: "2 days ago", sets: [.init(reps: "5", weight: "225"), .init(reps: "5", weight: "235")])
        ],
        image: .pic
    ),
    .init(
        icon: "figure.strengthtraining.functional",
        title: "Incline Dumbbell Press",
        sets: [],
        previousEntries: [
            .init(date: "Jun 18", daysAgo: "4 days ago", sets: [.init(reps: "10", weight: "60"), .init(reps: "8", weight: "65")])
        ],
        image: .pic
    ),
    .init(
        icon: "figure.rower",
        title: "Lat Pulldown",
        sets: [],
        previousEntries: [
            .init(date: "Jun 17", daysAgo: "5 days ago", sets: [.init(reps: "12", weight: "140"), .init(reps: "10", weight: "150")])
        ],
        image: .pic
    ),
    .init(
        icon: "figure.core.training",
        title: "Romanian Deadlift",
        sets: [],
        previousEntries: [
            .init(date: "Jun 16", daysAgo: "6 days ago", sets: [.init(reps: "8", weight: "185"), .init(reps: "8", weight: "195")])
        ],
        image: .pic
    ),
    .init(
        icon: "figure.strengthtraining.traditional",
        title: "Cable Triceps Pushdown",
        sets: [],
        previousEntries: [
            .init(date: "Jun 15", daysAgo: "7 days ago", sets: [.init(reps: "14", weight: "55"), .init(reps: "12", weight: "60")])
        ],
        image: .pic
    ),
    .init(
        icon: "figure.run",
        title: "Walking Lunges",
        sets: [],
        previousEntries: [
            .init(date: "Jun 14", daysAgo: "8 days ago", sets: [.init(reps: "20", weight: "35")])
        ],
        image: .pic
    )
]
