import Foundation

struct WorkoutRowsRowItem: Identifiable {
    /// Suggested rows share the underlying set UUID after accept unless the
    /// ForEach identity is distinct from real rows.
    var id: String { isSuggested ? "suggestion-\(setID.uuidString)" : setID.uuidString }
    /// Ruler acceptance keeps the editor and its gesture/keyboard state alive.
    var rulerID: String { setID.uuidString }
    let setID: WorkoutSet.ID
    var isSuggested: Bool
    let set: WorkoutSet
    let previousWeight: Double?
}
