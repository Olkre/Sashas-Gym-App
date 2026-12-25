import Foundation

@main
struct LinkedExerciseListMergeRegression {
    static func main() {
        testServerOrderKeepsLocalRows()
        testPendingAddStaysAtTheEnd()
        testMissingRemoteRowDropsSyncedLocalWork()
        testUnsyncedWorkIsKept()
        testRemovedRemoteIDsAreNotReadopted()
        testDuplicateLocalRowWithoutWorkIsDropped()
        testSourceDoesNotResetTheBreakTimerOrSessionClock()
        print("PASS: linked exercise lists merge by server order without dropping unsynced work")
    }

    private static func testServerOrderKeepsLocalRows() {
        let plan = LinkedExerciseListMerge.plan(
            local: [
                local("bench-local", remoteID: "se-bench", exerciseID: "bench", unsynced: false),
                local("squat-local", remoteID: "se-squat", exerciseID: "squat", unsynced: false),
            ],
            remote: [
                remote("se-squat", "squat"),
                remote("se-bench", "bench"),
            ],
            removedRemoteIDs: []
        )
        expect(plan.steps == [
            .keep(key: "squat-local", remoteID: "se-squat"),
            .keep(key: "bench-local", remoteID: "se-bench"),
        ], "Known exercises follow the server order and keep their local identity")
        expect(plan.removedKeys.isEmpty, "A full server list does not drop known exercises")
    }

    private static func testPendingAddStaysAtTheEnd() {
        let plan = LinkedExerciseListMerge.plan(
            local: [
                local("bench-local", remoteID: "se-bench", exerciseID: "bench", unsynced: false),
                local("row-local", remoteID: nil, exerciseID: "row", unsynced: true),
            ],
            remote: [
                remote("se-curl", "curl"),
                remote("se-bench", "bench"),
            ],
            removedRemoteIDs: []
        )
        expect(plan.steps == [
            .adopt(remoteID: "se-curl"),
            .keep(key: "bench-local", remoteID: "se-bench"),
            .keep(key: "row-local", remoteID: nil),
        ], "A partner add is adopted and a not-yet-uploaded exercise stays at the end")
        expect(plan.removedKeys.isEmpty, "Pending adds are not treated as deletions")
    }

    private static func testMissingRemoteRowDropsSyncedLocalWork() {
        let plan = LinkedExerciseListMerge.plan(
            local: [local("curl-local", remoteID: "se-curl", exerciseID: "curl", unsynced: false)],
            remote: [remote("se-bench", "bench")],
            removedRemoteIDs: []
        )
        expect(plan.removedKeys == ["curl-local"], "A synced exercise the server no longer has is removed")
        expect(plan.steps == [.adopt(remoteID: "se-bench")], "The remaining server exercise is adopted")
    }

    private static func testUnsyncedWorkIsKept() {
        let plan = LinkedExerciseListMerge.plan(
            local: [local("curl-local", remoteID: "se-curl", exerciseID: "curl", unsynced: true)],
            remote: [],
            removedRemoteIDs: []
        )
        expect(plan.steps == [.keep(key: "curl-local", remoteID: "se-curl")], "Unsynced sets are not discarded")
        expect(plan.removedKeys.isEmpty, "Unsynced work is not listed as removed")
    }

    private static func testRemovedRemoteIDsAreNotReadopted() {
        let plan = LinkedExerciseListMerge.plan(
            local: [],
            remote: [remote("se-curl", "curl"), remote("se-bench", "bench")],
            removedRemoteIDs: ["se-curl"]
        )
        expect(plan.steps == [.adopt(remoteID: "se-bench")], "A local removal is not undone by a stale server row")
    }

    private static func testDuplicateLocalRowWithoutWorkIsDropped() {
        let plan = LinkedExerciseListMerge.plan(
            local: [
                local("bench-remote", remoteID: "se-bench", exerciseID: "bench", unsynced: false),
                local("bench-dup", remoteID: nil, exerciseID: "bench", unsynced: false),
            ],
            remote: [remote("se-bench", "bench")],
            removedRemoteIDs: []
        )
        expect(plan.steps == [.keep(key: "bench-remote", remoteID: "se-bench")], "The server row keeps the linked local exercise")
        expect(plan.removedKeys == ["bench-dup"], "A second local copy with nothing unsynced is dropped")
    }

    private static func testSourceDoesNotResetTheBreakTimerOrSessionClock() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let home = read("ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift", root: root)
        let homeView = read("ios-legacy/SGym/Other/App/Views/AuthenticatedHomeView.swift", root: root)
        let merge = functionBody("mergeLinkedSessionExercises", in: home)
        let apply = functionBody("applyLinkedExerciseList", in: home)
        expect(!merge.contains("breakEndDate"), "Linking must not reset the local break timer")
        expect(!apply.contains("breakEndDate"), "Refreshing the shared list must not reset the local break timer")
        expect(merge.contains("sessionStartDate == nil"), "An existing session clock is kept on the first link")
        expect(merge.contains("updateActiveSessionStartTime"), "A newer local clock is written back instead of shrinking to the invite time")
        expect(apply.contains("LinkedExerciseListMerge.plan"), "The session list uses the shared merge")
        expect(apply.contains("localByKey"), "Kept exercises stay the same values, including planned suggestions")
        expect(homeView.contains("update.removed"), "Removed linked exercises leave the open session")
        expect(homeView.contains("removeStorage(for: workout.exerciseCardItem)"), "Removed linked exercises drop their row storage")
    }

    private static func local(
        _ key: String,
        remoteID: String?,
        exerciseID: String,
        unsynced: Bool
    ) -> LinkedExerciseListMerge.LocalExercise {
        LinkedExerciseListMerge.LocalExercise(
            key: key,
            remoteID: remoteID,
            exerciseID: exerciseID,
            hasUnsyncedWork: unsynced
        )
    }

    private static func remote(_ remoteID: String, _ exerciseID: String) -> LinkedExerciseListMerge.RemoteExercise {
        LinkedExerciseListMerge.RemoteExercise(remoteID: remoteID, exerciseID: exerciseID)
    }

    private static func read(_ path: String, root: URL) -> String {
        let url = root.appendingPathComponent(path)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            fail("Could not read \(path)")
            return ""
        }
        return text
    }

    private static func functionBody(_ name: String, in source: String) -> String {
        guard let start = source.range(of: "func \(name)") else {
            fail("Missing \(name)")
            return ""
        }
        let rest = source[start.upperBound...]
        let next = ["\n    func ", "\n    private func "].compactMap { rest.range(of: $0) }
            .min { $0.lowerBound < $1.lowerBound }
        guard let next else { return String(rest) }
        return String(rest[..<next.lowerBound])
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else {
            fail(message)
            return
        }
    }

    private static func fail(_ message: String) {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}
