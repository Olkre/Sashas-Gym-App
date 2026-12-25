import Foundation

@main struct SessionExerciseRemovalUndoRegression {
    @MainActor static func main() async {
        let removal = SessionExerciseRemovalUndo(duration: .milliseconds(25))
        var deleted: [UUID] = []
        var restored: [UUID] = []
        let a = UUID(), b = UUID()
        removal.schedule(id: a, name: "A", commit: { deleted.append(a) }, restore: { restored.append(a) })
        precondition(deleted.isEmpty && removal.name == "A", "Deletion must be deferred")
        removal.undo()
        try? await Task.sleep(for: .milliseconds(50))
        precondition(deleted.isEmpty && restored == [a] && removal.name == nil, "Undo wrote a deletion")
        removal.schedule(id: a, name: "A", commit: { deleted.append(a) }, restore: { restored.append(a) })
        removal.schedule(id: b, name: "B", commit: { deleted.append(b) }, restore: { restored.append(b) })
        precondition(deleted == [a] && removal.name == "B", "Next removal did not commit its predecessor")
        removal.undo()
        try? await Task.sleep(for: .milliseconds(50))
        precondition(deleted == [a] && restored == [a, b], "An obsolete timer deleted the restored exercise")
        removal.schedule(id: b, name: "B", commit: { deleted.append(b) }, restore: { restored.append(b) })
        removal.commit() // Finish/background/departure use this same boundary.
        removal.commit()
        removal.undo()
        try? await Task.sleep(for: .milliseconds(50))
        precondition(deleted == [a, b] && restored == [a, b], "Commit was duplicated or undo remained active")
        removal.schedule(id: a, name: "A", commit: { deleted.append(a) }, restore: { restored.append(a) })
        try? await Task.sleep(for: .milliseconds(50))
        precondition(deleted == [a, b, a] && removal.name == nil, "Expiry did not commit exactly once")
        print("PASS: deferred exercise deletion, Undo without writes, replacement, expiry and lifecycle commit")
    }
}
