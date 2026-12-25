import Foundation

/// How to combine one phone's exercise list with the server list.
/// Kept rows stay the same values, so planned suggestions and unsynced sets survive.
enum LinkedExerciseListMerge {
    struct LocalExercise: Equatable {
        var key: String
        var remoteID: String?
        var exerciseID: String
        var hasUnsyncedWork: Bool
    }

    struct RemoteExercise: Equatable {
        var remoteID: String
        var exerciseID: String
    }

    enum Step: Equatable {
        /// Keep the local row. `remoteID` is assigned when this phone had not stored one yet.
        case keep(key: String, remoteID: String?)
        case adopt(remoteID: String)
    }

    struct Plan: Equatable {
        var steps: [Step]
        var removedKeys: [String]
    }

    /// Remote array order is the shared order. Exercises this phone has not seen stay out of
    /// `remote` only when the caller omitted them; pass the full server list here.
    static func plan(
        local: [LocalExercise],
        remote: [RemoteExercise],
        removedRemoteIDs: Set<String>
    ) -> Plan {
        var consumed = Set<String>()
        var steps: [Step] = []
        let remoteExerciseIDs = Set(remote.map(\.exerciseID))

        for row in remote {
            if removedRemoteIDs.contains(row.remoteID) { continue }
            if let match = local.first(where: { !consumed.contains($0.key) && $0.remoteID == row.remoteID }) {
                consumed.insert(match.key)
                steps.append(.keep(key: match.key, remoteID: row.remoteID))
                continue
            }
            if let match = local.first(where: {
                !consumed.contains($0.key) && $0.remoteID == nil && $0.exerciseID == row.exerciseID
            }) {
                consumed.insert(match.key)
                steps.append(.keep(key: match.key, remoteID: row.remoteID))
                continue
            }
            steps.append(.adopt(remoteID: row.remoteID))
        }

        var removedKeys: [String] = []
        for item in local where !consumed.contains(item.key) {
            let pendingAdd = item.remoteID == nil && !remoteExerciseIDs.contains(item.exerciseID)
            if pendingAdd || item.hasUnsyncedWork {
                steps.append(.keep(key: item.key, remoteID: item.remoteID))
            } else {
                removedKeys.append(item.key)
            }
        }
        return Plan(steps: steps, removedKeys: removedKeys)
    }
}
