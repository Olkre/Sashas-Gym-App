import Foundation
import WidgetKit

/// Shares display-only summaries, never credentials or a write queue.
@MainActor
enum TrainingWidgetBridge {
    private static var colorObserver: NSObjectProtocol?
    private static var anatomyObserver: NSObjectProtocol?

    static func start() {
        if colorObserver == nil {
            colorObserver = NotificationCenter.default.addObserver(forName: WeeklyProgress.activityColorDidChange, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { refreshAppearance() }
            }
            anatomyObserver = NotificationCenter.default.addObserver(forName: BodyMapPreference.didChange, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { refreshAppearance() }
            }
        }
        refreshAppearance()
    }
    static func refreshAppearance() {
        _ = WeeklyBodyMapStorage.saveActivityColor(WeeklyProgress.activityColorHex)
        _ = WeeklyBodyMapStorage.saveBodyMapGender(BodyMapPreference.current.rawValue)
        WidgetCenter.shared.reloadAllTimelines()
    }
    static func save(store: GymStore, usage: [MuscleUsage], targets: [WeeklyTarget], streak: Int?, title: String?) {
        guard store.isActive, let owner = store.workoutJournalAccountKey,
              let defaults = UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup) else { return }
        let now = Date()
        let snapshot = WeeklyBodyMapSnapshot(ownerID: "\(store.deployment.absoluteString):\(owner)", generatedAt: now,
            weekStart: WeeklyBodyMapSnapshot.weekStart(for: now),
            muscles: usage.map { .init(name: $0.name, sets: Int($0.sets.rounded())) },
            recommendations: targets.map { .init(name: $0.name, currentSets: $0.currentSets, targetSets: $0.targetSets, lastTrainedAt: $0.lastTrainedAt) })
        if let data = try? JSONEncoder().encode(snapshot) { defaults.set(data, forKey: WeeklyBodyMapStorage.snapshotKey) }
        if let streak { saveInsights(store: store, streak: streak, title: title) }
        refreshAppearance()
    }
    static func saveInsights(store: GymStore, streak: Int, title: String?, workoutDays: [String]? = nil) {
        guard store.isActive, store.workoutJournalAccountKey != nil,
              let defaults = UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup) else { return }
        let insights = TrainingWidgetInsights(streak: streak, lastWorkoutTitle: title,
            leastTrainedMuscles: store.weeklyTargets.sorted { $0.currentSets < $1.currentSets }.prefix(3).map(\.name),
            workoutDays: workoutDays ?? savedWorkoutDays(in: defaults))
        if let data = try? JSONEncoder().encode(insights) { defaults.set(data, forKey: WeeklyBodyMapStorage.trainingInsightsKey) }
        WidgetCenter.shared.reloadAllTimelines()
    }
    /// Keeps the calendar's days when only the streak or targets changed.
    private static func savedWorkoutDays(in defaults: UserDefaults) -> [String]? {
        guard let data = defaults.data(forKey: WeeklyBodyMapStorage.trainingInsightsKey) else { return nil }
        return (try? JSONDecoder().decode(TrainingWidgetInsights.self, from: data))?.workoutDays
    }
    static func clear() {
        let defaults = UserDefaults(suiteName: WeeklyBodyMapStorage.appGroup)
        for key in [WeeklyBodyMapStorage.snapshotKey, WeeklyBodyMapStorage.trainingInsightsKey,
                    WeeklyBodyMapStorage.legacyMuscleKey, WeeklyBodyMapStorage.legacyRecommendationsKey] {
            defaults?.removeObject(forKey: key)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
