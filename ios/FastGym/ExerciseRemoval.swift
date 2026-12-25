import Foundation

/// Keeps the original exercise on the server during Undo, and tracks writes
/// until they finish so ending a workout can wait for them.
@MainActor
final class ExerciseRemoval {
    private(set) var pending: SessionExercise?
    private(set) var committingIDs: Set<String> = []
    var onCommit: (() -> Void)?
    var onCompletion: ((Error?) -> Void)?

    var hiddenIDs: Set<String> {
        committingIDs.union(pending.map { [$0.id] } ?? [])
    }

    private let delay: TimeInterval
    private let remove: (String) async throws -> Void
    private var deadline: Task<Void, Never>?
    private var writes: [String: Task<Bool, Never>] = [:]

    init(delay: TimeInterval = 5, remove: @escaping (String) async throws -> Void) {
        self.delay = delay
        self.remove = remove
    }

    func schedule(_ exercise: SessionExercise) {
        commit()
        pending = exercise
        deadline = Task { [weak self, delay] in
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            self?.commit()
        }
    }

    @discardableResult
    func undo() -> SessionExercise? {
        deadline?.cancel()
        deadline = nil
        defer { pending = nil }
        return pending
    }

    func commit() {
        guard let exercise = pending else { return }
        deadline?.cancel()
        deadline = nil
        pending = nil
        let id = exercise.id
        committingIDs.insert(id)
        onCommit?()
        writes[id] = Task {
            let error: Error?
            do {
                try await remove(id)
                error = nil
            } catch let failure {
                error = failure
            }
            committingIDs.remove(id)
            writes[id] = nil
            onCompletion?(error)
            return error == nil
        }
    }

    /// A failed deletion keeps the workout open so the user can retry.
    func flush() async -> Bool {
        commit()
        let active = Array(writes.values)
        var succeeded = true
        for task in active {
            if !(await task.value) { succeeded = false }
        }
        return succeeded
    }
}
