import Foundation

/// How the glass filter chips group exercises: by equipment type or by muscle group.
/// Shared by the add-exercise search and the Exercises tab, so both remember one choice.
enum FilterMode: String {
    case types, muscles

    static let defaultsKey = "FastGym.filterMode"
    static var saved: FilterMode {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(FilterMode.init(rawValue:)) ?? .types
    }
}

/// One glass filter chip: "All", an equipment type, or a muscle group.
struct FilterScope {
    let id: String
    let title: String
    var type: String?
    var muscle: MuscleGroup?

    static var all: FilterScope { FilterScope(id: "all", title: AppLanguage.text("All")) }

    /// The chips for a filter mode, starting at "All".
    static func scopes(for mode: FilterMode, catalog: [CatalogExercise], selectedTypes: Set<String>) -> [FilterScope] {
        if mode == .types {
            return [.all] + Equipment.types(in: catalog, keeping: selectedTypes).map {
                FilterScope(id: "type-\($0)", title: Equipment.title(for: $0), type: $0)
            }
        }
        return [.all] + MuscleGroup.allCases.map {
            FilterScope(id: "muscle-\($0.rawValue)", title: AppLanguage.displayName($0.rawValue, category: "muscle"), muscle: $0)
        }
    }

    /// Whether this chip is the active filter for `query`.
    func matches(_ query: ExerciseQuery) -> Bool {
        type.map { query.equipment == [$0] } ?? muscle.map { query.muscleGroup == $0 } ?? false
    }
}
