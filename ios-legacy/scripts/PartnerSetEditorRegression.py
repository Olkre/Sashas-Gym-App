"""Run the production partner editor against a delayed, retryable network fixture."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / 'ios-legacy/SGym/Features/CurrentSession/Models/PartnerSetEditor.swift').read_text()
remote = (root / 'ios-legacy/SGym/Other/Workout/WorkoutRemoteModels.swift').read_text()
# Reuse actual metric encoders and remote decoders.
metrics = remote[remote.index('enum ConvexSetMetrics:'):remote.index('struct SavedGymSession:')]
saved = remote[remote.index('struct SavedSessionExercise:'):]
home = (root / 'ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift').read_text()
baseline = home[home.index('struct SyncedSetBaseline {'):home.index('struct PlannedWorkoutApplication {')]
stubs = r'''
import Foundation
import Combine
struct WorkoutSet: Codable, Equatable {
    var id = UUID(); var reps = ""; var weight = ""; var remoteSetID: String?; var comment = ""; var isGhostDraft = false
    static func activityDraft() -> WorkoutSet { WorkoutSet(weight: "50") }
    var repsValue: Int { Int(reps) ?? 0 }; var weightValue: Double { Double(weight) ?? 0 }
    var hasMeaningfulStrengthMetrics: Bool { repsValue > 0 || weightValue > 0 }
    var hasMeaningfulTimedMetrics: Bool { repsValue > 0 }
}
struct AppCardItem {
    var id = UUID(); var exerciseID: String?; var icon: String; var title: String; var exerciseType: String?
    var sets: [String]; var previousEntries: [String]; var image: String; var lastUsed: String?
    var timedActivityMode: String? { ["holds", "activity", "cardio"].contains(exerciseType ?? "") ? exerciseType : nil }
}
struct WorkoutRowsStorage: Equatable {
    var sets: [WorkoutSet] = []
    var persistedWorkoutSets: [WorkoutSet] {
        let real = sets.filter { !$0.isGhostDraft }
        if !real.isEmpty { return real }
        return [WorkoutSet(id: sets.first?.id ?? UUID())]
    }
}
@MainActor final class WorkoutSessionStore {
    var values: [UUID: WorkoutRowsStorage] = [:]
    func storage(for card: AppCardItem) -> WorkoutRowsStorage { values[card.id] ?? WorkoutRowsStorage() }
    func save(_ storage: WorkoutRowsStorage, for card: AppCardItem) { values[card.id] = storage }
}
enum ConvexClientError: Error { case query(String) }
enum ConvexConfiguration { static let deploymentURL = URL(string: "https://example.invalid")! }
@MainActor enum NetworkFixture {
    static var fail = false
    static var delay: UInt64 = 50_000_000
    static var requests: [[String: Any]] = []
    static var remoteByClientID: [String: String] = [:]
}
@MainActor struct ConvexClient {
    let deploymentURL: URL
    func mutation<A: Encodable, V: Decodable>(path: String, args: A, authToken: String, as type: V.Type) async throws -> V {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(args)) as! [String: Any]
        NetworkFixture.requests.append(object)
        try await Task.sleep(nanoseconds: NetworkFixture.delay)
        let refs = (object["sets"] as! [[String: Any]]).map { row -> [String: String] in
            let clientID = row["clientSetId"] as! String
            let remoteID = row["setId"] as? String ?? NetworkFixture.remoteByClientID[clientID] ?? "remote-" + clientID
            NetworkFixture.remoteByClientID[clientID] = remoteID
            return ["clientSetId": clientID, "setId": remoteID]
        }
        // Simulate a server commit whose response is lost, to test idempotent retry.
        if NetworkFixture.fail { throw ConvexClientError.query("Connection lost") }
        return try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: ["sets": refs]))
    }
}
'''
fixture = r'''
@main struct EditorRegression {
    @MainActor static func main() async throws {
        let row = try JSONDecoder().decode(SavedSessionExercise.self, from: Data(#"{"_id":"friend-exercise-test","exerciseId":"bench","exerciseName":"Bench","exerciseType":"barbell","sets":[]}"#.utf8))
        let ownCard = AppCardItem(exerciseID: "bench", icon: "bench", title: "Bench", exerciseType: "barbell", sets: [], previousEntries: [], image: "pic")
        let key = "SashasGym.partnerSets.my-session-test.friend-exercise-test"
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let editor = PartnerSetEditor(card: ownCard, sessionID: "my-session-test", exercise: row)
        editor.refreshAuthToken = { "token" }
        precondition(editor.card.id != ownCard.id, "Partner rows must not share my card storage")
        let localID = UUID()
        var storage = WorkoutRowsStorage(sets: [WorkoutSet(id: localID, reps: "10", weight: "75")])
        editor.save(storage)
        try await Task.sleep(nanoseconds: 10_000_000)
        storage.sets[0].reps = "12"
        editor.save(storage)
        // A poll while editing must not replace this local draft.
        editor.synchronize(exercise: row, canEdit: true)
        try await editor.flush()
        let requests = NetworkFixture.requests
        precondition(requests.count == 2, "Edits during a request must save in sequence")
        let firstRow = (requests[0]["sets"] as! [[String: Any]])[0]
        let lastRow = (requests[1]["sets"] as! [[String: Any]])[0]
        precondition(firstRow["clientSetId"] as! String == lastRow["clientSetId"] as! String)
        precondition(lastRow["setId"] as! String == NetworkFixture.remoteByClientID[localID.uuidString]!)
        precondition((lastRow["metrics"] as! [String: Any])["reps"] as! Int == 12)
        precondition(requests.allSatisfy { $0["sessionId"] as? String == "my-session-test" && $0["sessionExerciseId"] as? String == row.id })
        precondition(UserDefaults.standard.data(forKey: key) == nil, "Successful saves should clear the draft")
        // Removing a set while its creation is in flight must delete its acknowledged ID.
        storage.sets.append(WorkoutSet(reps: "5", weight: "80"))
        editor.save(storage)
        try await Task.sleep(nanoseconds: 10_000_000)
        let removedLocalID = storage.sets.removeLast().id
        editor.save(storage)
        try await editor.flush()
        precondition((NetworkFixture.requests.last!["removedSetIds"] as! [String]).contains(NetworkFixture.remoteByClientID[removedLocalID.uuidString]!))
        NetworkFixture.fail = true
        storage.sets[0].reps = "15"
        editor.save(storage)
        do { try await editor.flush(); preconditionFailure("An unsaved edit must block completion") } catch { }
        precondition(editor.saveError != nil)
        precondition(UserDefaults.standard.data(forKey: key) != nil)
        let restored = PartnerSetEditor(card: ownCard, sessionID: "my-session-test", exercise: row)
        precondition(restored.rowsStore.storage(for: restored.card).sets[0].reps == "15", "Failed edits must survive reopening")
        restored.refreshAuthToken = { "token" }
        NetworkFixture.fail = false
        try await restored.flush()
        precondition(UserDefaults.standard.data(forKey: key) == nil)
        // A visible editor must not lose focus or draft state to polling.
        restored.isVisible = true
        let revision = restored.remoteRevision
        restored.synchronize(exercise: row, canEdit: true)
        precondition(restored.remoteRevision == revision)
        restored.synchronize(exercise: row, canEdit: false)
        precondition(!restored.canEdit, "Revoking the link must lock the editor")
        print("PASS: partner set editor rapid edits, in-flight removal, idempotent retry, draft restoration, participant isolation and revoked access")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='sgym-partner-editor-') as directory:
    file = Path(directory) / 'PartnerEditorRegression.swift'
    binary = Path(directory) / 'PartnerEditorRegression'
    file.write_text(stubs + metrics + saved + baseline + source + fixture)
    subprocess.run(['swiftc', '-parse-as-library', str(file), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
