import Foundation

/// Shared by the account's screens. Values remain visible while stale data refreshes.
/// The injected fetch keeps scheduling/persistence testable without a live server.
@MainActor
final class ExerciseHistoryCache<Value: Codable & Sendable> {
    typealias Fetch = @MainActor (String) async throws -> Value?
    private typealias Entry = ExerciseHistoryCacheEntry<Value>
    private struct Request {
        let id: UUID
        let task: Task<Value?, Error>
        var isBackground: Bool
    }

    private var entries: [String: Entry] = [:]
    private var requests: [String: Request] = [:]
    private var invalidated = Set<String>()
    private var restoreTask: Task<[String: Entry], Never>?
    private var preloadTask: Task<Void, Never>?
    private var persistenceTask: Task<Void, Never>?
    private let disk: ExerciseHistoryDisk<Value>
    private let now: () -> Date
    private let freshFor: TimeInterval
    private let maxEntries: Int
    private var revision = 0

    init(directory: URL, freshFor: TimeInterval = 15 * 60, maxEntries: Int = 48,
         now: @escaping () -> Date = Date.init) {
        self.disk = ExerciseHistoryDisk(directory: directory)
        self.now = now
        self.freshFor = freshFor
        self.maxEntries = maxEntries
        let disk = self.disk
        restoreTask = Task { await disk.read() }
    }

    deinit {
        preloadTask?.cancel()
        persistenceTask?.cancel()
        requests.values.forEach { $0.task.cancel() }
    }

    func cached(_ exerciseID: String) -> Value? {
        guard var entry = entries[exerciseID], now().timeIntervalSince(entry.fetchedAt) < 30 * 86_400 else {
            return nil
        }
        entry.accessedAt = now()
        entries[exerciseID] = entry
        return entry.value
    }

    func restore() async {
        guard let task = restoreTask else { return }
        let saved = await task.value
        guard restoreTask != nil else { return }
        restoreTask = nil
        for (id, entry) in saved where entries[id] == nil && !invalidated.contains(id) {
            if now().timeIntervalSince(entry.fetchedAt) < 30 * 86_400 {
                entries[id] = entry
            }
        }
        invalidated.removeAll()
        trim()
    }

    func load(_ exerciseID: String, background: Bool = false, fetch: @escaping Fetch) async throws -> Value? {
        await restore()
        try Task.checkCancellation()
        if let entry = entries[exerciseID], now().timeIntervalSince(entry.fetchedAt) < freshFor {
            return cached(exerciseID)
        }
        if var request = requests[exerciseID] {
            // A tap adopts the speculative request; cancelling the queue must not cancel this tap.
            if !background { request.isBackground = false; requests[exerciseID] = request }
            let value = try await request.task.value
            try Task.checkCancellation()
            return value
        }

        let requestID = UUID()
        let task = Task<Value?, Error>(priority: background ? .utility : .userInitiated) { [weak self] in
            let value = try await fetch(exerciseID)
            try Task.checkCancellation()
            guard let self, self.requests[exerciseID]?.id == requestID else { throw CancellationError() }
            self.entries[exerciseID] = Entry(value: value, fetchedAt: self.now(), accessedAt: self.now())
            self.trim()
            self.schedulePersistence()
            return value
        }
        requests[exerciseID] = Request(id: requestID, task: task, isBackground: background)
        defer {
            if requests[exerciseID]?.id == requestID { requests.removeValue(forKey: exerciseID) }
        }
        let result = try await task.value
        try Task.checkCancellation()
        return result
    }

    /// At most one speculative request. Foreground work never waits for this queue.
    func preload(_ exerciseIDs: [String], fetch: @escaping Fetch) {
        stopPreloading()
        var seen = Set<String>()
        let candidates = exerciseIDs.filter { seen.insert($0).inserted }.prefix(20)
        preloadTask = Task(priority: .utility) { [weak self] in
            do {
                try await Task.sleep(for: .seconds(1))
                for id in candidates {
                    try Task.checkCancellation()
                    while self?.requests.values.contains(where: { !$0.isBackground }) == true {
                        try await Task.sleep(for: .milliseconds(150))
                    }
                    guard let self else { return }
                    // Stop this pass on failure; offline preloading must not retry every candidate.
                    _ = try await self.load(id, background: true, fetch: fetch)
                    // Yield between reads to keep interactive work ahead of speculative loading.
                    try await Task.sleep(for: .milliseconds(150))
                }
            } catch { /* Cancellation is expected on startup, backgrounding and account changes. */ }
        }
    }

    func stopPreloading() {
        preloadTask?.cancel()
        preloadTask = nil
        for (id, request) in requests where request.isBackground {
            request.task.cancel()
            requests.removeValue(forKey: id)
        }
    }

    func invalidate(_ exerciseIDs: [String]) {
        for id in exerciseIDs {
            if restoreTask != nil { invalidated.insert(id) }
            entries.removeValue(forKey: id)
            requests.removeValue(forKey: id)?.task.cancel()
        }
        schedulePersistence()
    }

    /// Also used by tests to verify the same persisted snapshot a subsequent launch restores.
    func flush() async {
        await restore()
        revision += 1
        await disk.write(entries, revision: revision)
    }

    private func schedulePersistence() {
        persistenceTask?.cancel()
        persistenceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(300))
                guard let self else { return }
                await self.flush()
            } catch { }
        }
    }

    private func trim() {
        let keep = Set(entries.sorted { $0.value.accessedAt > $1.value.accessedAt }
            .prefix(maxEntries).map(\.key))
        entries = entries.filter { keep.contains($0.key) }
    }
}

nonisolated private struct ExerciseHistoryCacheEntry<Value: Codable & Sendable>: Codable, Sendable {
    let value: Value?
    let fetchedAt: Date
    var accessedAt: Date
}

/// File I/O and JSON encoding/decoding are isolated from the UI actor.
private actor ExerciseHistoryDisk<Value: Codable & Sendable> {
    private let file: URL
    private var lastRevision = 0
    private let byteLimit = 4 * 1_024 * 1_024

    init(directory: URL) { file = directory.appendingPathComponent("history-v1.json") }

    func read() -> [String: ExerciseHistoryCacheEntry<Value>] {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= byteLimit,
              let data = try? Data(contentsOf: file),
              let entries = try? JSONDecoder().decode([String: ExerciseHistoryCacheEntry<Value>].self, from: data) else { return [:] }
        return entries
    }

    func write(_ entries: [String: ExerciseHistoryCacheEntry<Value>], revision: Int) {
        guard revision > lastRevision else { return }
        lastRevision = revision
        var bounded = entries
        // Keep the most recently used records if unusually large histories exceed the byte budget.
        while let data = try? JSONEncoder().encode(bounded) {
            if data.count <= byteLimit {
                do {
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: file, options: .atomic)
                } catch { /* A cache write must never fail the workout. */ }
                return
            }
            guard let oldest = bounded.min(by: { $0.value.accessedAt < $1.value.accessedAt })?.key else { return }
            bounded.removeValue(forKey: oldest)
        }
    }
}
