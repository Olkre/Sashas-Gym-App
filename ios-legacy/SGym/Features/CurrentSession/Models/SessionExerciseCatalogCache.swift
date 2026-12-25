import SwiftUI

/// Explicit inputs keep cached results fresh after edits, history loads, account
/// changes, target progress, and peer updates, without including UI-only state.
struct SessionCatalogDataKey: Hashable {
    struct ExerciseKey: Hashable {
        let id: String
        let name: String
        let type: String
        let icon: String?
        let archived: Bool
        let categories: [String]
        let primaryMuscle: String?
        let lastUsed: String?
        init(_ exercise: Exercise) {
            id = exercise.id
            name = exercise.name
            type = exercise.exerciseType
            icon = exercise.icon
            archived = exercise.isArchived
            categories = exercise.categories
            primaryMuscle = exercise.primaryMuscleCategoryName
            lastUsed = exercise.lastUsed
        }
    }
    struct CardKey: Hashable {
        let id: UUID
        let exerciseID: String?
        let title: String
        let icon: String
        let type: String?
        let lastUsed: String?
        init(_ card: AppCardItem) {
            id = card.id
            exerciseID = card.exerciseID
            title = card.title
            icon = card.icon
            type = card.exerciseType
            lastUsed = card.lastUsed
        }
    }
    struct HistoryKey: Hashable {
        let id: String
        let startedAt: Double
        let exerciseIDs: [String]
    }
    struct PeerKey: Hashable {
        struct UserKey: Hashable {
            let id: String
            let name: String?
            let email: String?
            let image: String?
        }
        let id: String
        let name: String
        let type: String?
        let startedAt: Double
        let count: Int
        let users: [UserKey]
        let representativeName: String?
        let representativeEmail: String?
        let representativeImage: String?
        init(_ peer: RecentExerciseFromOther) {
            id = peer.id
            name = peer.name
            type = peer.exerciseType
            startedAt = peer.lastStartedAt
            count = peer.activeUserCount
            users = peer.activeUsers.map { UserKey(id: $0.userId, name: $0.name, email: $0.email, image: $0.imageUrl) }
            representativeName = peer.representativeUserName
            representativeEmail = peer.representativeUserEmail
            representativeImage = peer.representativeUserImageUrl
        }
    }
    let userID: String?
    let exercises: [ExerciseKey]
    let cards: [CardKey]
    let history: [HistoryKey]
    let targets: [WeeklyTargetItem]
    let peers: [PeerKey]
    let sortOrder: String
}

struct SessionCatalogRequest: Hashable {
    let data: SessionCatalogDataKey
    let isEnabled: Bool
    let query: String
    let scopes: [ExerciseFilterScope]
}

struct SessionCatalogPageSnapshot {
    let data: SessionCatalogDataKey
    let query: String
    let groups: [AddExerciseGroup]
    let recentCards: [(exercise: RecentExerciseFromOther, card: AppCardItem)]
    let recommendations: [(recommendation: ExerciseRecommendation, card: AppCardItem)]
}

/// Prepared once per input revision. Search reuses normalized names and the
/// existing grouping and recommendation algorithms, preserving their ordering.
struct SessionCatalogSource {
    struct Entry {
        let card: AppCardItem
        let exercise: Exercise?
        let muscle: String
        let search: ExerciseSearchMatcher.PreparedText
    }
    let exercises: [Exercise]
    let currentExercises: [Exercise]
    let entries: [Entry]
    let cardsByExerciseID: [String: AppCardItem]
    let exercisesByID: [String: Exercise]
    let currentIDs: Set<String>
    let usedGroups: Set<AddExerciseMuscleGroup>

    init(exercises: [Exercise], sessionCards: [AppCardItem]) {
        self.exercises = exercises
        let byID = Dictionary(uniqueKeysWithValues: exercises.map { ($0.id, $0) })
        exercisesByID = byID
        currentIDs = Set(sessionCards.compactMap(\.exerciseID))
        currentExercises = sessionCards.compactMap { card in card.exerciseID.flatMap { byID[$0] } }
        usedGroups = Set(sessionCards.map { card in
            card.exerciseID.flatMap { byID[$0] }.map { AddExerciseMuscleGroup.muscleGroup(for: $0) }
                ?? AddExerciseMuscleGroup.muscleGroup(for: card.title)
        })
        let sessionTitles = Set(sessionCards.map(\.title))
        let library = exercises.isEmpty ? otherExerciseCards : exercises.map(\.currentSessionLibraryCard)
        entries = library.filter { !sessionTitles.contains($0.title) }.map { card in
            let exercise = card.exerciseID.flatMap { byID[$0] }
            let muscle = exercise.map { AddExerciseMuscleGroup.muscleGroup(for: $0) }
                ?? AddExerciseMuscleGroup.muscleGroup(for: card.title)
            return Entry(card: card, exercise: exercise, muscle: muscle.rawValue,
                         search: ExerciseSearchMatcher.PreparedText(card.title))
        }
        cardsByExerciseID = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            entry.card.exerciseID.map { ($0, entry.card) }
        })
    }

    static func matches(_ type: String?, muscle: String, scope: ExerciseFilterScope) -> Bool {
        (scope.typeValue == nil || type == scope.typeValue)
            && (scope.muscleName == nil || muscle == scope.muscleName)
    }

    func groups(scope: ExerciseFilterScope, query: ExerciseSearchMatcher.PreparedText,
                order: ExerciseLibrarySortOrder, targets: [WeeklyTargetItem]) -> [AddExerciseGroup] {
        let matches = entries.filter {
            Self.matches($0.card.exerciseType, muscle: $0.muscle, scope: scope)
                && ExerciseSearchMatcher.matches($0.search, query: query)
        }
        if exercises.isEmpty {
            return AddExerciseMuscleGroup.group(cards: matches.map(\.card), usedGroups: usedGroups,
                                               sortOrder: order, weeklyTargets: targets)
        }
        return AddExerciseMuscleGroup.group(exercises: matches.compactMap(\.exercise),
                                           cardByExerciseID: cardsByExerciseID, usedGroups: usedGroups,
                                           sortOrder: order, weeklyTargets: targets)
    }

    func recentCards(scope: ExerciseFilterScope, query: ExerciseSearchMatcher.PreparedText,
                     peers: [RecentExerciseFromOther]) -> [(exercise: RecentExerciseFromOther, card: AppCardItem)] {
        peers.compactMap { peer in
            guard !currentIDs.contains(peer.id) else { return nil }
            let muscle = exercisesByID[peer.id].map { AddExerciseMuscleGroup.muscleGroup(for: $0).rawValue }
                ?? AddExerciseMuscleGroup.muscleGroup(for: peer.name).rawValue
            guard Self.matches(peer.exerciseType, muscle: muscle, scope: scope),
                  ExerciseSearchMatcher.matches(ExerciseSearchMatcher.PreparedText(peer.name), query: query) else { return nil }
            let entry = entries.first { $0.card.exerciseID == peer.id }
            let card = entry.flatMap { entry in
                Self.matches(entry.card.exerciseType, muscle: entry.muscle, scope: scope)
                    && ExerciseSearchMatcher.matches(entry.search, query: query) ? entry.card : nil
            }
            return (peer, card ?? peer.fallbackCard)
        }
    }

    func recommendations(scope: ExerciseFilterScope, sessions: [RecentSession],
                         history: [ExerciseRecommendationHistorySession], targets: [WeeklyTargetItem])
        -> [(recommendation: ExerciseRecommendation, card: AppCardItem)] {
        let candidates = exercises.filter {
            !$0.isArchived && !currentIDs.contains($0.id)
                && Self.matches($0.exerciseType, muscle: AddExerciseMuscleGroup.muscleGroup(for: $0).rawValue, scope: scope)
        }
        return ExerciseRecommendationEngine.recommendationsForLibrary(
            exercises: candidates, anchor: currentExercises.last, currentExercises: currentExercises,
            recentSessions: sessions, cachedHistory: history, weeklyTargets: targets, limit: 10
        ).map { ($0, cardsByExerciseID[$0.exercise.id] ?? $0.exercise.currentSessionLibraryCard) }
    }
}
