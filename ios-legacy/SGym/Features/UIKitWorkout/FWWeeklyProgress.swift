// Reused from ios/FastGym/WeeklyProgress.swift; native state/auth are supplied by NativeWorkoutAdapter.
import UIKit

/// Weekly target and body-map numbers, ported from the main app's
/// `WeeklyTargetSessionProgress`, `WeeklyTargetOrdering`, `MuscleMapResolver`
/// and `MuscleMapTargetResolver`. Convex counts completed workouts; the live
/// session's logged sets are added on top here.
enum FWWeeklyProgress {
    struct Item: Equatable {
        var target: FWWeeklyTarget
        var sessionSets: Int

        var id: String { target.id }
        var name: String { target.name }
        var isAll: Bool { target.id == "all" }
        var completedSets: Int { target.currentSets }
        var targetSets: Int { target.targetSets }
        var totalSets: Int { target.currentSets + sessionSets }
    }

    /// Logged sets in the live session per target category (lowercased name).
    /// Each exercise credits only its main muscle group, like the home screen.
    static func sessionSetCounts(session: FWWorkoutSession?, catalog: [FWCatalogExercise]) -> [String: Int] {
        guard let session else { return [:] }
        let byId = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var counts: [String: Int] = [:]
        for exercise in session.exercises {
            let sets = exercise.loggedSets.count
            guard sets > 0, let entry = byId[exercise.exerciseId] else { continue }
            let group = FWMuscleGroup.of(entry)
            guard group != .other else { continue }
            counts[group.rawValue.lowercased(), default: 0] += sets
        }
        return counts
    }

    /// Category items plus "All", with the live session's sets added.
    static func items(targets: [FWWeeklyTarget], sessionCounts: [String: Int]) -> [Item] {
        var sessionTotal = 0
        let categories = targets.filter { $0.id != "all" }.map { target -> Item in
            let sets = sessionCounts[normalize(target.name)] ?? 0
            sessionTotal += sets
            return Item(target: target, sessionSets: sets)
        }
        let all = targets.first { $0.id == "all" }.map { Item(target: $0, sessionSets: sessionTotal) }
        return categories + (all.map { [$0] } ?? [])
    }

    /// Least-complete categories first, then the longest since trained; "All" last.
    static func sorted(_ items: [Item]) -> [Item] {
        let categories = items.filter { !$0.isAll }.sorted { lhs, rhs in
            let left = lhs.targetSets > 0 ? Double(lhs.totalSets) / Double(lhs.targetSets) : 1
            let right = rhs.targetSets > 0 ? Double(rhs.totalSets) / Double(rhs.targetSets) : 1
            if left != right { return left < right }
            return (lhs.target.lastTrainedAt ?? 0) < (rhs.target.lastTrainedAt ?? 0)
        }
        return categories + items.filter(\.isAll)
    }

    /// "Today", "Yesterday", "6d ago", or nil when never trained.
    static func lastTrainedText(_ item: Item, now: Date = Date(), calendar: Calendar = .current) -> String? {
        if item.sessionSets > 0 { return "Today" }
        guard let milliseconds = item.target.lastTrainedAt else { return nil }
        let date = Date(timeIntervalSince1970: milliseconds / 1000)
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let days = max(1, calendar.dateComponents([.day], from: date, to: now).day ?? 1)
        return "\(days)d ago"
    }

    // MARK: Body map

    /// Sets and activation for one region on the anatomy (1...17).
    struct Region: Equatable {
        var sets: Int
        var activity: Double
    }

    /// Per-muscle usage from the live session's logged sets.
    static func sessionUsage(session: FWWorkoutSession?, catalog: [FWCatalogExercise]) -> [FWMuscleUsage] {
        guard let session else { return [] }
        let byId = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var usage: [String: FWMuscleUsage] = [:]
        func add(_ name: String, sets: Double, weighted: Double) {
            let key = normalize(name)
            var entry = usage[key] ?? FWMuscleUsage(name: name, sets: 0, activationWeightedSets: 0)
            entry.sets += sets
            entry.activationWeightedSets = (entry.activationWeightedSets ?? 0) + weighted
            usage[key] = entry
        }
        for exercise in session.exercises {
            let sets = Double(exercise.loggedSets.count)
            guard sets > 0, let entry = byId[exercise.exerciseId] else { continue }
            if entry.activations.isEmpty {
                for category in entry.categories { add(category, sets: sets, weighted: sets) }
            } else {
                for activation in entry.activations {
                    add(activation.muscleName, sets: sets, weighted: sets * max(0, min(activation.percent, 100)) / 100)
                }
            }
        }
        return Array(usage.values)
    }

    /// Spreads named muscles and broad categories across the anatomy's regions.
    static func regions(from usage: [FWMuscleUsage]) -> [Int: Region] {
        var regions: [Int: Region] = [:]
        for item in usage {
            let ids = regionIDs(for: item.name)
            guard !ids.isEmpty else { continue }
            let setsPerRegion = max(1, Int(ceil(item.sets / Double(ids.count))))
            let activityPerRegion = (item.activationWeightedSets ?? item.sets) / Double(ids.count)
            for id in ids {
                regions[id, default: Region(sets: 0, activity: 0)].sets += setsPerRegion
                regions[id, default: Region(sets: 0, activity: 0)].activity += activityPerRegion
            }
        }
        return regions
    }

    /// 0...1 fill level for a region. With weekly targets it's sets against the
    /// region's share of its category goal; otherwise relative activation.
    static func level(for id: Int, regions: [Int: Region], targets: [FWWeeklyTarget]?) -> Double? {
        guard let region = regions[id], region.sets > 0 else { return nil }
        let ratio: Double
        if let targets {
            if let target = regionTarget(for: id, targets: targets) {
                ratio = Double(region.sets) / target
            } else {
                ratio = 0
            }
        } else {
            ratio = region.activity / max(3, regions.values.map(\.activity).max() ?? 0)
        }
        return min(max(ratio, 0), 1)
    }

    private static let regionNames: [Int: String] = [
        1: "Lower Chest", 2: "Upper Chest", 3: "Triceps", 4: "Front Delts", 5: "Side Delts",
        6: "Biceps", 7: "Lats", 8: "Rear Delts", 9: "Forearms", 10: "Abs", 11: "Obliques",
        12: "Hamstrings", 13: "Quadriceps", 14: "Glutes", 15: "Traps", 16: "Calves", 17: "Lower Back",
    ]

    private static let aliases: [String: String] = [
        "back": "lats", "lat": "lats", "latissimus dorsi": "lats",
        "quad": "quadriceps", "quads": "quadriceps",
        "glute": "glutes", "gluteus": "glutes",
        "calf": "calves", "calfs": "calves", "gastrocnemius": "calves", "soleus": "calves",
        "abdominals": "abs", "oblique": "obliques",
        "erector spinae": "lower back",
        "front deltoids": "front delts", "anterior deltoids": "front delts", "anterior delts": "front delts",
        "side deltoids": "side delts", "lateral deltoids": "side delts", "lateral delts": "side delts",
        "rear deltoids": "rear delts", "posterior deltoids": "rear delts", "posterior delts": "rear delts",
    ]

    private static let categoryRegions: [String: [Int]] = [
        "chest": [1, 2], "shoulder": [4, 5, 8], "shoulders": [4, 5, 8], "back": [7, 15, 17],
        "core": [10, 11], "abs core": [10, 11], "upper legs": [12, 13, 14],
        "legs": [12, 13, 14, 16], "arms": [3, 6, 9],
    ]

    private static let regionByName: [String: Int] = Dictionary(
        uniqueKeysWithValues: regionNames.map { (normalize($0.value), $0.key) }
    )

    static func regionIDs(for name: String) -> [Int] {
        let key = normalize(name)
        if let ids = categoryRegions[key] { return ids }
        return regionByName[aliases[key] ?? key].map { [$0] } ?? []
    }

    /// The category each region counts toward for weekly targets.
    private static let categoryByRegion: [Int: String] = [
        1: "chest", 2: "chest", 3: "triceps", 4: "shoulders", 5: "shoulders", 6: "biceps",
        7: "back", 8: "shoulders", 9: "forearms", 10: "core", 11: "core", 12: "upper legs",
        13: "upper legs", 14: "upper legs", 15: "back", 16: "calves", 17: "back",
    ]

    private static let regionCountByCategory: [String: Int] =
        Dictionary(grouping: categoryByRegion.values, by: { $0 }).mapValues(\.count)

    /// A category's goal is shared evenly by its regions on the map.
    private static func regionTarget(for id: Int, targets: [FWWeeklyTarget]) -> Double? {
        guard let category = categoryByRegion[id],
              let count = regionCountByCategory[category],
              let target = targets.first(where: {
                  normalize($0.id) != "all" && (normalize($0.id) == category || normalize($0.name) == category)
              }),
              target.targetSets > 0 else { return nil }
        return Double(target.targetSets) / Double(count)
    }

    static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ").joined(separator: " ")
    }

    // MARK: Colors

    /// The main app's default activity palette: pale yellow through deep green.
    static func bodyMapColor(level: Double) -> UIColor {
        let higher = UIColor(red: 0x30 / 255, green: 0xA3 / 255, blue: 0x2E / 255, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        higher.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        let highest = UIColor(hue: hue, saturation: min(1, saturation + 0.08), brightness: min(1, brightness + 0.22), alpha: 1)
        let palette: [UIColor] = [
            UIColor(red: 1.00, green: 0.98, blue: 0.44, alpha: 1),
            UIColor(red: 1.00, green: 0.85, blue: 0.11, alpha: 1),
            UIColor(red: 0.78, green: 0.89, blue: 0.00, alpha: 1),
            UIColor(red: 0.49, green: 0.84, blue: 0.25, alpha: 1),
            higher,
            highest,
        ]
        let ratio = level.isFinite ? min(max(level, 0), 1) : 0
        let position = ratio * Double(palette.count - 1)
        let lowerIndex = min(Int(position.rounded(.down)), palette.count - 2)
        let fraction = CGFloat(position - Double(lowerIndex))
        var l = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0))
        var u = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0))
        palette[lowerIndex].getRed(&l.r, green: &l.g, blue: &l.b, alpha: nil)
        palette[lowerIndex + 1].getRed(&u.r, green: &u.g, blue: &u.b, alpha: nil)
        return UIColor(red: l.r + (u.r - l.r) * fraction, green: l.g + (u.g - l.g) * fraction, blue: l.b + (u.b - l.b) * fraction, alpha: 1)
    }

    /// Weekly target bar color by completion.
    static func progressColor(_ item: Item) -> UIColor {
        let ratio = item.targetSets > 0 ? Double(item.totalSets) / Double(item.targetSets) : 0
        if ratio >= 1 { return .systemGreen }
        if ratio < 0.33 { return .systemOrange }
        if ratio < 0.55 { return .systemPurple }
        if ratio < 0.8 { return .systemBlue }
        return .systemCyan
    }
}
