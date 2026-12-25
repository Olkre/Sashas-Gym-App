"""Compile production catalog algorithms and refresh logic with small data fixtures."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
view = (root / 'ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift').read_text()
refresh = view[view.index('    private func refreshCatalog('):view.index('    private var exerciseFilterScopes:')].replace('private func', 'func', 1)
refresh = refresh.replace('let groups = source.groups', 'groupBuildCount += 1\n                let groups = source.groups').replace('recommendations = source.recommendations', 'recommendationBuildCount += 1\n                    recommendations = source.recommendations')
refresh = refresh.replace('catalogDataRevision = request.data', 'readyPagesAtRevision = catalogPages.count\n                catalogDataRevision = request.data')
exercise = (root / 'ios-legacy/SGym/Other/Workout/ExerciseModels.swift').read_text().split('struct ExerciseOverviewResponse', 1)[0]
groups = (root / 'ios-legacy/SGym/Features/CurrentSession/Models/AddExerciseGroup.swift').read_text().split('let otherExerciseCards:', 1)[0]
fixture = r'''
import SwiftUI
struct AppCardItem: Identifiable {
    let id: UUID
    let exerciseID: String?
    let icon: String
    let title: String
    let exerciseType: String?
    let lastUsed: String?
    init(id: UUID = UUID(), exerciseID: String? = nil, icon: String, title: String,
         exerciseType: String? = nil, sets: [Int], previousEntries: [Int], image: FixtureImage, lastUsed: String? = nil) {
        self.id = id; self.exerciseID = exerciseID; self.icon = icon; self.title = title
        self.exerciseType = exerciseType; self.lastUsed = lastUsed
    }
}
enum FixtureImage { case pic }
extension Exercise { var workoutIconName: String { icon ?? "dumbbell" } }
let otherExerciseCards: [AppCardItem] = []
struct WeeklyTargetItem: Hashable {
    let id: String; let name: String; let currentSets: Int; let targetSets: Int; let lastTrainedAt: Double?
}
enum WeeklyTargetSessionProgress {
    struct ProgressItem { let id: String; let name: String; let totalSets: Int; let targetSets: Int; let lastTrainedAt: Double? }
}
struct RecentSession {
    let id: String; let startedAt: Double; let exercises: [RecentSessionExercise]
    var startedAtDate: Date { Date(timeIntervalSince1970: startedAt / 1000) }
}
struct RecentSessionExercise { let exerciseId: String }
'''
# ExerciseFilterScope has no UI dependencies; the picker/progress view is excluded.
scopes = (root / 'ios-legacy/SGym/Features/CurrentSession/Views/CurrentSessionSearchModifier.swift').read_text()
scopes = scopes[scopes.index('enum ExerciseTypeScope:'):scopes.index('/// Only the lightweight')]
request_source = view[view.index('    private var catalogRequest:'):view.index('    /// Tasks own all catalog work.')].replace('private var', 'var', 1)
harness = r'''
@MainActor final class CatalogHarness {
    var exercises: [Exercise] = []
    var sessionCards: [AppCardItem] = []
    var recentExercisesFromOthers: [RecentExerciseFromOther] = []
    var recentSessions: [RecentSession] = []
    var recommendationHistory: [ExerciseRecommendationHistorySession] = []
    var exerciseSortOrder = ExerciseLibrarySortOrder.alphabetical
    var weeklyTargets: [WeeklyTargetItem] = []
    var userID = "owner"
    var allowsAddingExercises = true
    var trimmedExerciseSearchText = ""
    var exerciseSearchScope = ExerciseFilterScope.all
    var exerciseFilterScopes = ExerciseFilterScope.types
    var exerciseSortOrderRaw: String { exerciseSortOrder.rawValue }
    var displayedWeeklyTargets: [WeeklyTargetItem] { weeklyTargets }
    var readyPagesAtRevision = 0
    var groupBuildCount = 0
    var recommendationBuildCount = 0
    var catalogSource: SessionCatalogSource?
    var catalogDataRevision: SessionCatalogDataKey?
    var appliedCatalogQuery = ""
    var catalogPages: [ExerciseFilterScope: SessionCatalogPageSnapshot] = [:]
    var catalogRecommendations: [ExerciseFilterScope: [(recommendation: ExerciseRecommendation, card: AppCardItem)]] = [:]
''' + refresh + request_source + r'''
    func request(query: String = "", userID: String = "owner") -> SessionCatalogRequest {
        trimmedExerciseSearchText = query
        self.userID = userID
        return catalogRequest
    }
}
@main struct CatalogCacheRegression {
    @MainActor static func main() async throws {
        func exercise(_ id: String, _ name: String, type: String = "dumbbell", category: String = "Chest") -> Exercise {
            Exercise(id: id, name: name, exerciseType: type, isArchived: false, categories: [category],
                     primaryMuscleCategoryName: category, hasMuscleActivations: false, activationCount: 0, lastUsed: nil)
        }
        let harness = CatalogHarness()
        let bench = exercise("bench", "Dumbbell Bench Press")
        let curl = exercise("curl", "Dumbbell Curl", category: "Biceps")
        let row = exercise("row", "Barbell Row", type: "barbell", category: "Back")
        harness.exercises = [bench, curl, row]
        await harness.refreshCatalog(harness.request())
        precondition(harness.catalogPages[.all]!.groups.flatMap(\.cards).count == 3)
        precondition(harness.catalogPages[ExerciseFilterScope.types[1]]!.groups.flatMap(\.cards).count == 2)
        precondition(harness.catalogPages[ExerciseFilterScope.types[2]] != nil,
                     "A second consecutive swipe can reach a category with no prepared cards")
        precondition(harness.catalogPages.count == harness.exerciseFilterScopes.count,
                     "Unvisited categories must be warmed before they are selected")
        let initialGroupBuilds = harness.groupBuildCount
        let initialRecommendationBuilds = harness.recommendationBuildCount
        await harness.refreshCatalog(harness.request())
        precondition(harness.groupBuildCount == initialGroupBuilds, "An unchanged request must reuse grouping")
        precondition(harness.recommendationBuildCount == initialRecommendationBuilds)
        harness.exerciseSearchScope = ExerciseFilterScope.types[2]
        await harness.refreshCatalog(harness.request())
        precondition(harness.groupBuildCount == initialGroupBuilds && harness.recommendationBuildCount == initialRecommendationBuilds,
                     "Swiping to an unvisited category must reuse warmed cards and recommendations")
        print("PASS: all \(harness.catalogPages.count) category snapshots are warm; unvisited selection builds no cards or scores")
        harness.exerciseSearchScope = .all
        let recommendations = harness.catalogRecommendations[.all]!.map { ($0.recommendation.id, $0.recommendation.score) }
        let obsolete = Task { await harness.refreshCatalog(harness.request(query: "curl")) }
        try await Task.sleep(for: .milliseconds(20))
        obsolete.cancel()
        await harness.refreshCatalog(harness.request(query: "bench"))
        await obsolete.value
        precondition(harness.catalogPages[.all]!.query == "bench")
        precondition(harness.catalogPages[.all]!.groups.flatMap(\.cards).map(\.exerciseID) == ["bench"])
        precondition(harness.groupBuildCount == initialGroupBuilds + harness.exerciseFilterScopes.count, "Canceled search must not build pages")
        precondition(harness.recommendationBuildCount == initialRecommendationBuilds, "Search must not rerun scoring")
        let afterSearch = harness.catalogRecommendations[.all]!
        precondition(afterSearch.map(\.recommendation.id) == recommendations.map(\.0))
        precondition(afterSearch.map(\.recommendation.score) == recommendations.map(\.1), "Search reran recommendation scoring")
        print("PASS: prepared filtering, canceled search, and unchanged recommendation scores")

        harness.sessionCards = [bench.currentSessionLibraryCard]
        await harness.refreshCatalog(harness.request())
        precondition(harness.readyPagesAtRevision == harness.exerciseFilterScopes.count,
                     "A same-owner refresh must retain cards until fresh snapshots replace them")
        precondition(!harness.catalogPages[.all]!.groups.flatMap(\.cards).contains { $0.exerciseID == "bench" })
        precondition(!harness.catalogRecommendations[.all]!.contains { $0.recommendation.id == "bench" })
        precondition(harness.catalogPages[.all]!.groups.contains { $0.title == "Chest" } == false)
        let renamed = exercise("curl", "Hammer Curl", category: "Biceps")
        precondition(SessionCatalogDataKey.ExerciseKey(curl) != SessionCatalogDataKey.ExerciseKey(renamed), "Same-ID metadata must invalidate cache")
        harness.exercises = [bench, renamed, row]
        await harness.refreshCatalog(harness.request(query: "hammer"))
        precondition(harness.catalogPages[.all]!.groups.flatMap(\.cards).map(\.title) == ["Hammer Curl"])
        await harness.refreshCatalog(harness.request(userID: "other-owner"))
        precondition(harness.readyPagesAtRevision == 0, "Owner changes must discard previous cards")
        precondition(harness.catalogPages.values.allSatisfy { $0.data.userID == "other-owner" })
        print("PASS: session removal, same-ID metadata edits, and owner invalidation")

        let source = SessionCatalogSource(exercises: harness.exercises, sessionCards: harness.sessionCards)
        let prepared = source.recommendations(scope: .all, sessions: [], history: [], targets: [])
        let expected = ExerciseRecommendationEngine.recommendationsForLibrary(
            exercises: [renamed, row], anchor: bench, currentExercises: [bench], recentSessions: [], cachedHistory: [], weeklyTargets: [], limit: 10)
        precondition(prepared.map(\.recommendation.id) == expected.map(\.id), "Recommendation ordering changed")
        print("PASS: cached source preserves production recommendation ordering")
        let beforeTargets = harness.recommendationBuildCount
        harness.weeklyTargets = [.init(id: "chest", name: "Chest", currentSets: 0, targetSets: 12, lastTrainedAt: nil)]
        await harness.refreshCatalog(harness.request())
        precondition(harness.recommendationBuildCount > beforeTargets, "Target updates must invalidate scores")
        let beforeHistory = harness.recommendationBuildCount
        harness.recommendationHistory = [.init(sessionId: "history", startedAt: 1, exerciseIds: ["bench", "row"])]
        await harness.refreshCatalog(harness.request())
        precondition(harness.recommendationBuildCount > beforeHistory, "History updates must invalidate scores")
        print("PASS: unchanged requests reuse grouping; target and history updates invalidate recommendations")

        let dated = [
            Exercise(id: "old", name: "Bench Old", exerciseType: "barbell", isArchived: false,
                     categories: ["Chest"], primaryMuscleCategoryName: "Chest", hasMuscleActivations: false,
                     activationCount: 0, lastUsed: "2026-10-01T12:00:00Z"),
            Exercise(id: "new", name: "Row New", exerciseType: "barbell", isArchived: false,
                     categories: ["Back"], primaryMuscleCategoryName: "Back", hasMuscleActivations: false,
                     activationCount: 0, lastUsed: "2026-10-02T12:00:00.123Z"),
            curl
        ]
        let datedSource = SessionCatalogSource(exercises: dated, sessionCards: [])
        let recentGroups = datedSource.groups(scope: .all, query: ExerciseSearchMatcher.PreparedText(""),
                                             order: .recentlyUsed, targets: [])
        precondition(recentGroups.flatMap(\.cards).map(\.exerciseID) == ["new", "old", "curl"],
                     "Recent group ordering lost fractional dates or placed undated groups first")
        print("PASS: recent group ordering preserves dated and undated categories")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='sgym-catalog-cache-') as directory:
    directory = Path(directory)
    extracted = directory / 'CatalogFixtures.swift'
    extracted.write_text(fixture + '\n' + exercise + '\n' + groups + '\n' + scopes + '\n' + harness)
    binary = directory / 'CatalogRegression'
    subprocess.run(['swiftc', '-parse-as-library', str(extracted),
                    str(root / 'ios-legacy/SGym/Other/Workout/ExerciseSearchMatcher.swift'),
                    str(root / 'ios-legacy/SGym/Features/ExerciseDetail/ExerciseRecommendationEngine.swift'),
                    str(root / 'ios-legacy/SGym/Features/CurrentSession/Models/RecentExerciseFromOther.swift'),
                    str(root / 'ios-legacy/SGym/Features/CurrentSession/Models/SessionExerciseCatalogCache.swift'),
                    '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
