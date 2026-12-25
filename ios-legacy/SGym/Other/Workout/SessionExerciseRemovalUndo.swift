import Combine
import Foundation

/// A local Undo window: the exercise and its saved sets remain intact until commit.
@MainActor
final class SessionExerciseRemovalUndo: ObservableObject {
    @Published private(set) var name: String?
    private var pendingID: UUID?
    private var commitAction: (() -> Void)?
    private var restoreAction: (() -> Void)?
    private var task: Task<Void, Never>?
    private let duration: Duration

    init(duration: Duration = .seconds(5)) { self.duration = duration }

    func schedule(id: UUID, name: String, commit: @escaping () -> Void, restore: @escaping () -> Void) {
        self.commit()
        pendingID = id
        self.name = name
        commitAction = commit
        restoreAction = restore
        task = Task { [weak self, duration] in
            do { try await Task.sleep(for: duration) } catch { return }
            guard !Task.isCancelled, self?.pendingID == id else { return }
            self?.commit()
        }
    }

    func undo() {
        let restore = restoreAction
        clear()
        restore?()
    }

    func commit() {
        let commit = commitAction
        clear()
        commit?()
    }

    private func clear() {
        task?.cancel(); task = nil
        pendingID = nil; name = nil
        commitAction = nil; restoreAction = nil
    }
}
