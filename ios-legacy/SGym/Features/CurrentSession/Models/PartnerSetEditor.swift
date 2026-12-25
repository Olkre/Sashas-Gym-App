import Combine
import Foundation

private struct SavePartnerSetsArgs: Encodable {
    struct SetValue: Encodable {
        let clientSetId: String
        let setId: String?
        let metrics: ConvexSetMetrics
        let notes: String
        var baseMetrics: ConvexSetMetrics? = nil
        var baseNotes: String? = nil

        private enum CodingKeys: String, CodingKey {
            case clientSetId, setId, metrics, notes, baseMetrics, baseNotes
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(clientSetId, forKey: .clientSetId)
            try container.encodeIfPresent(setId, forKey: .setId)
            try container.encode(metrics, forKey: .metrics)
            try container.encode(notes, forKey: .notes)
            try container.encodeIfPresent(baseMetrics, forKey: .baseMetrics)
            try container.encodeIfPresent(baseNotes, forKey: .baseNotes)
        }
    }
    let sessionId: String
    let sessionExerciseId: String
    let sets: [SetValue]
    let removedSetIds: [String]
}

private struct SavePartnerSetsResponse: Decodable {
    struct SetReference: Decodable {
        let clientSetId: String
        let setId: String
        let metrics: SavedExerciseSetMetrics?
        let notes: String?
    }
    let sets: [SetReference]
}

/// Lives with the session store, so switching participants or pages never drops an edit.
@MainActor
final class PartnerSetEditor: ObservableObject {
    let card: AppCardItem
    let rowsStore = WorkoutSessionStore()
    let sessionID: String
    let sessionExerciseID: String
    @Published private(set) var canEdit = true
    @Published private(set) var isSaving = false
    @Published private(set) var saveError: String?
    @Published private(set) var remoteRevision = 0
    var isVisible = false
    var refreshAuthToken: (() async -> String?)?

    private struct Draft: Codable { let sets: [WorkoutSet]; let knownRemoteIDs: [String] }
    private var revision = 0
    private var savedRevision = 0
    private var knownRemoteIDs: Set<String> = []
    private var remoteIDByLocalID: [UUID: String] = [:]
    private var baselines: [String: SyncedSetBaseline] = [:]
    private var remoteSignature = ""
    private var saveTask: Task<Void, Never>?
    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)
    private var draftKey: String { "SashasGym.partnerSets.\(sessionID).\(sessionExerciseID)" }

    init(card source: AppCardItem, sessionID: String, exercise: SavedSessionExercise) {
        self.sessionID = sessionID
        sessionExerciseID = exercise.id
        card = AppCardItem(exerciseID: source.exerciseID, icon: source.icon, title: source.title,
            exerciseType: source.exerciseType, sets: [], previousEntries: [], image: source.image, lastUsed: nil)
        synchronize(exercise: exercise, canEdit: true)
        if let data = UserDefaults.standard.data(forKey: draftKey), let draft = try? JSONDecoder().decode(Draft.self, from: data) {
            var storage = rowsStore.storage(for: card)
            storage.sets = draft.sets
            rowsStore.save(storage, for: card)
            knownRemoteIDs.formUnion(draft.knownRemoteIDs)
            for set in draft.sets { if let id = set.remoteSetID { remoteIDByLocalID[set.id] = id } }
            revision = 1
        }
    }

    func synchronize(exercise: SavedSessionExercise?, canEdit: Bool) {
        self.canEdit = canEdit && exercise != nil
        guard let exercise, revision == savedRevision, !isSaving, !isVisible else { return }
        let signature = exercise.sets.map { "\($0.id):\($0.order):\($0.metrics.kind):\($0.metrics.repsText):\($0.metrics.weightText):\($0.metrics.durationSecondsText):\($0.metrics.activityDurationSecondsText):\($0.metrics.effortText):\($0.metrics.qualityText):\($0.notes ?? "")" }.joined(separator: "|")
        guard signature != remoteSignature || knownRemoteIDs.isEmpty else { return }
        remoteSignature = signature
        baselines = Dictionary(uniqueKeysWithValues: exercise.sets.map { set in
            (set.id, SyncedSetBaseline(metrics: set.metrics.convexMetrics, notes: set.notes ?? ""))
        })
        let sets = exercise.sets.sorted { $0.order < $1.order }.map { $0.workoutSet(for: exercise.exerciseType) }
        remoteIDByLocalID = Dictionary(uniqueKeysWithValues: sets.compactMap { set in set.remoteSetID.map { (set.id, $0) } })
        knownRemoteIDs = Set(exercise.sets.map(\.id))
        var storage = rowsStore.storage(for: card)
        storage.sets = sets.filter { set in
            card.timedActivityMode != nil ? set.hasMeaningfulTimedMetrics : set.hasMeaningfulStrengthMetrics
        }
        if card.exerciseType == "activity" {
            if storage.sets.isEmpty { storage.sets = [.activityDraft()] }
        } else {
            storage.sets.append(WorkoutSet(isGhostDraft: true))
        }
        rowsStore.save(storage, for: card)
        remoteRevision += 1
    }

    func save(_ storage: WorkoutRowsStorage) {
        guard canEdit else { return }
        rowsStore.save(storage, for: card)
        revision += 1
        persistDraft()
        scheduleSave()
    }

    func resumePendingSave() { if canEdit && saveError == nil { scheduleSave() } }

    func retry() { saveError = nil; scheduleSave() }

    func flush() async throws {
        if let saveTask { await saveTask.value }
        if revision != savedRevision {
            scheduleSave()
            if let saveTask { await saveTask.value }
        }
        if revision != savedRevision { throw ConvexClientError.query(saveError ?? "Couldn’t save your partner’s sets. Please try again.") }
    }

    private func scheduleSave() {
        guard saveTask == nil, revision != savedRevision else { return }
        saveTask = Task { @MainActor in
            isSaving = true
            defer { isSaving = false; saveTask = nil }
            do {
                while savedRevision != revision {
                    guard canEdit else { throw ConvexClientError.query("This workout is no longer linked or your partner’s session has finished.") }
                    guard let token = await refreshAuthToken?() else { throw ConvexClientError.query("Sign in to save your partner’s sets.") }
                    let snapshotRevision = revision
                    let sets = rowsStore.storage(for: card).persistedWorkoutSets
                    let keptIDs = Set(sets.compactMap { remoteIDByLocalID[$0.id] ?? $0.remoteSetID })
                    let args = SavePartnerSetsArgs(sessionId: sessionID, sessionExerciseId: sessionExerciseID,
                        sets: sets.map { set in
                            let remoteID = remoteIDByLocalID[set.id] ?? set.remoteSetID
                            let baseline = remoteID.flatMap { baselines[$0] }
                            return SavePartnerSetsArgs.SetValue(clientSetId: set.id.uuidString,
                                setId: remoteID,
                                metrics: metrics(for: set), notes: set.comment,
                                baseMetrics: baseline?.metrics, baseNotes: baseline?.notes)
                        }, removedSetIds: Array(knownRemoteIDs.subtracting(keptIDs)))
                    let response = try await client.mutation(path: "sessionInvites:savePartnerSets", args: args, authToken: token, as: SavePartnerSetsResponse.self)
                    knownRemoteIDs.subtract(args.removedSetIds)
                    for reference in response.sets {
                        if let localID = UUID(uuidString: reference.clientSetId) { remoteIDByLocalID[localID] = reference.setId }
                        knownRemoteIDs.insert(reference.setId)
                        if let metrics = reference.metrics {
                            baselines[reference.setId] = SyncedSetBaseline(metrics: metrics.convexMetrics, notes: reference.notes ?? "")
                        }
                    }
                    var latest = rowsStore.storage(for: card)
                    for index in latest.sets.indices {
                        latest.sets[index].remoteSetID = remoteIDByLocalID[latest.sets[index].id]
                        guard revision == snapshotRevision,
                              let remoteID = latest.sets[index].remoteSetID,
                              let reference = response.sets.first(where: { $0.setId == remoteID || $0.clientSetId == latest.sets[index].id.uuidString }),
                              let metrics = reference.metrics else { continue }
                        let adopted = SavedExerciseSet(id: remoteID, order: 0, metrics: metrics, notes: reference.notes)
                            .workoutSet(for: card.exerciseType)
                        latest.sets[index].reps = adopted.reps
                        latest.sets[index].weight = adopted.weight
                        latest.sets[index].comment = reference.notes ?? latest.sets[index].comment
                    }
                    rowsStore.save(latest, for: card)
                    savedRevision = snapshotRevision
                    saveError = nil
                    if savedRevision == revision { UserDefaults.standard.removeObject(forKey: draftKey) }
                    else { persistDraft() }
                }
            } catch {
                saveError = error.localizedDescription
                persistDraft()
            }
        }
    }

    private func persistDraft() {
        let storage = rowsStore.storage(for: card)
        if let data = try? JSONEncoder().encode(Draft(sets: storage.sets, knownRemoteIDs: Array(knownRemoteIDs))) {
            UserDefaults.standard.set(data, forKey: draftKey)
        }
    }

    private func metrics(for set: WorkoutSet) -> ConvexSetMetrics {
        switch card.exerciseType {
        case "holds": return .holds(durationSeconds: set.repsValue, quality: min(max(set.weightValue, 0), 100))
        case "activity": return .activity(durationMinutes: Double(set.repsValue) / 60, effort: min(max(set.weightValue, 0), 100))
        case "cardio": return .cardio(durationMinutes: Double(set.repsValue) / 60, effort: min(max(set.weightValue, 0), 100))
        default: return .strength(reps: set.repsValue, weightLb: set.weightValue)
        }
    }
}
