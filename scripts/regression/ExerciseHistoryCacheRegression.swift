import Foundation

nonisolated private struct History: Codable, Sendable, Equatable { let sets: [Int] }

@main
struct ExerciseHistoryCacheRegression {
    @MainActor
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var now = Date()
        var calls = 0
        let fetch: ExerciseHistoryCache<History>.Fetch = { _ in
            calls += 1
            try await Task.sleep(for: .milliseconds(80))
            return History(sets: [8, 10])
        }
        let cache = ExerciseHistoryCache<History>(directory: root, now: { now })
        let first = Task { try await cache.load("curl", background: true, fetch: fetch) }
        try await Task.sleep(for: .milliseconds(20))
        let second = Task { try await cache.load("curl", fetch: fetch) }
        try await Task.sleep(for: .milliseconds(20))
        cache.stopPreloading()
        _ = try await first.value
        _ = try await second.value
        precondition(calls == 1, "A tap must share and protect the preload request")
        _ = try await cache.load("curl", fetch: fetch)
        precondition(calls == 1, "Fresh opens must not issue a network request")
        await cache.flush()
        let reopened = ExerciseHistoryCache<History>(directory: root, now: { now })
        await reopened.restore()
        precondition(reopened.cached("curl") == History(sets: [8, 10]), "History must survive relaunch")
        _ = try await reopened.load("curl", fetch: fetch)
        precondition(calls == 1)
        now = now.addingTimeInterval(16 * 60)
        precondition(reopened.cached("curl") != nil, "Stale history must remain immediately visible")
        do {
            _ = try await reopened.load("curl") { _ in throw URLError(.notConnectedToInternet) }
            preconditionFailure("Offline fetch should fail")
        } catch { }
        precondition(reopened.cached("curl") != nil, "Offline errors must preserve history")
        let pending = Task { try await reopened.load("curl", fetch: fetch) }
        try await Task.sleep(for: .milliseconds(20))
        reopened.invalidate(["curl"])
        _ = try? await pending.value
        precondition(reopened.cached("curl") == nil, "Invalidated requests must not resurrect old sets")
        await reopened.flush()
        let invalidated = ExerciseHistoryCache<History>(directory: root)
        await invalidated.restore()
        precondition(invalidated.cached("curl") == nil, "Invalidation must persist")
        let anotherAccount = ExerciseHistoryCache<History>(directory: root.appendingPathComponent("other-user"))
        await anotherAccount.restore()
        precondition(anotherAccount.cached("curl") == nil, "Accounts must be isolated")
        var emptyCalls = 0
        for _ in 0..<2 {
            _ = try await cache.load("empty") { _ in emptyCalls += 1; return nil }
        }
        precondition(emptyCalls == 1, "Empty responses should not repeatedly fetch")
        let bounded = ExerciseHistoryCache<History>(directory: root.appendingPathComponent("bounded"), maxEntries: 2)
        for id in ["a", "b", "c"] { _ = try await bounded.load(id, fetch: fetch) }
        precondition(bounded.cached("a") == nil && bounded.cached("c") != nil, "Memory must be bounded")
        let candidates = (0..<4).flatMap { category in
            (0..<5).map { index in
                ExerciseHistoryPreloadPlanner.Candidate(id: "\(category)-\(index)", category: "\(category)",
                    recentSessionCount: 5 - index, lastUsed: now)
            }
        }
        let ranked = ExerciseHistoryPreloadPlanner.rankedIDs(candidates: candidates, currentExerciseIDs: ["current", "current"])
        precondition(ranked.first == "current" && ranked.count == 13, "Prioritize current exercises and at most three per muscle")
        precondition(Set(ranked.dropFirst().prefix(4)) == Set(["0-0", "1-0", "2-0", "3-0"]), "Cover each muscle before loading its second exercise")
        let queue = ExerciseHistoryCache<History>(directory: root.appendingPathComponent("queue"))
        var queuedCalls = 0
        var concurrent = 0
        var maxConcurrent = 0
        queue.preload(["a", "a", "b", "c"]) { _ in
            queuedCalls += 1
            concurrent += 1
            maxConcurrent = max(maxConcurrent, concurrent)
            defer { concurrent -= 1 }
            try await Task.sleep(for: .milliseconds(30))
            return History(sets: [])
        }
        precondition(queuedCalls == 0, "Scheduling preload must not block startup")
        try await Task.sleep(for: .milliseconds(1_750))
        precondition(queuedCalls == 3 && maxConcurrent == 1, "Preload must deduplicate and remain serial")
        queue.preload(["d", "e"], fetch: fetch)
        queue.stopPreloading()
        try await Task.sleep(for: .milliseconds(1_100))
        precondition(queue.cached("d") == nil, "Cancelled startup preloads must not run")
        let raceDirectory = root.appendingPathComponent("restore-race")
        let seed = ExerciseHistoryCache<History>(directory: raceDirectory)
        _ = try await seed.load("deleted", fetch: fetch)
        await seed.flush()
        let beforeRestore = ExerciseHistoryCache<History>(directory: raceDirectory)
        beforeRestore.invalidate(["deleted"])
        await beforeRestore.restore()
        precondition(beforeRestore.cached("deleted") == nil, "An in-progress disk restore must not resurrect invalidated history")
        print("Exercise history cache regression passed: deduplication, persistence, freshness, offline, invalidation, isolation, empty results, eviction, ranking and preload scheduling.")
    }
}
