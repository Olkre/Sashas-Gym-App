"""Exercise shared set creation against interleaved edits and deletion."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[2]
s = (root / 'ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift').read_text()
a = s.index('    private func ensureRemoteSetID(')
b = s.index('    private func insertEmptyRemoteSet', a)
method = s[a:b].replace('private func', 'func')
fixture = '''
import Foundation
struct WorkoutSet { typealias ID = UUID; var id: UUID; var remoteSetID: String? }
struct WorkoutExercise { typealias ID = UUID; var id: UUID; var sets: [WorkoutSet] }
struct RemoteSetReference { var id: String }
enum ConvexClientError: Error { case query(String) }
@MainActor final class Harness {
    var remoteSetCreationTasks: [UUID: Task<String, Error>] = [:]
    var workoutExercises: [WorkoutExercise] = []
    var removedSetIDs: Set<UUID> = []
    var removedWorkoutExerciseIDs: Set<UUID> = []
    var inserts = 0
    var deletes: [String] = []
    func ensureRemoteSessionExerciseIDForSaving(workoutExerciseID: UUID, authToken: String) async throws -> String { "exercise" }
    func insertEmptyRemoteSet(sessionExerciseID: String, authToken: String, clientSetID: String) async throws -> RemoteSetReference? {
        inserts += 1
        try await Task.sleep(for: .milliseconds(100))
        return RemoteSetReference(id: clientSetID)
    }
    func removeRemoteSet(_ id: String) async { deletes.append(id) }
    func saveWorkoutDraft() {}
METHOD
}
@main struct Regression {
    @MainActor static func main() async throws {
        let model = Harness()
        let exerciseID = UUID(), setID = UUID()
        model.workoutExercises = [WorkoutExercise(id: exerciseID, sets: [WorkoutSet(id: setID)])]
        let first = Task { try await model.ensureRemoteSetID(workoutExerciseID: exerciseID, setID: setID, authToken: "fixture") }
        let second = Task { try await model.ensureRemoteSetID(workoutExerciseID: exerciseID, setID: setID, authToken: "fixture") }
        try await Task.sleep(for: .milliseconds(20))
        model.workoutExercises[0].sets.insert(WorkoutSet(id: UUID()), at: 0)
        let firstID = try await first.value, secondID = try await second.value
        precondition(firstID == secondID && model.inserts == 1, "Concurrent saves created multiple remote rows")
        precondition(model.workoutExercises[0].sets[1].remoteSetID == setID.uuidString, "Reordering attached the ID to the wrong local row")
        let deletedID = UUID()
        model.workoutExercises[0].sets.append(WorkoutSet(id: deletedID))
        let deleted = Task { try await model.ensureRemoteSetID(workoutExerciseID: exerciseID, setID: deletedID, authToken: "fixture") }
        try await Task.sleep(for: .milliseconds(20))
        model.removedSetIDs.insert(deletedID)
        model.workoutExercises[0].sets.removeAll { $0.id == deletedID }
        do { _ = try await deleted.value; fatalError("Deleted set survived its in-flight creation") }
        catch is CancellationError {} catch { throw error }
        precondition(model.deletes == [deletedID.uuidString], "In-flight deleted set left a remote orphan")
        precondition(model.remoteSetCreationTasks.isEmpty)
        print("PASS: concurrent creation shares one ID, reordering preserves identity, and deletion cleans up")
    }
}
'''.replace('METHOD', method)
with tempfile.TemporaryDirectory(prefix='remote-set-creation-') as d:
    path = Path(d) / 'main.swift'; path.write_text(fixture)
    binary = Path(d) / 'regression'
    subprocess.run(['swiftc', '-parse-as-library', str(path), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
