import Foundation
import UIKit

/// FastGym's list-facing Undo interface, backed by SGym's existing coordinator.
/// Native completion/settings/dismissal therefore commit the same pending removal.
@MainActor
final class FWExerciseRemoval {
    private(set) var pending: FWSessionExercise?
    var onCommit: (() -> Void)?
    var onCompletion: ((Error?) -> Void)?
    var hiddenIDs: Set<String> { Set(pending.map { [$0.id] } ?? []) }
    private let native: SessionExerciseRemovalUndo
    private let remove: (String) throws -> Void
    init(native: SessionExerciseRemovalUndo, remove: @escaping (String) throws -> Void) {
        self.native = native; self.remove = remove
    }
    func schedule(_ exercise: FWSessionExercise) {
        commit()
        guard let id = UUID(uuidString: exercise.id) else { return }
        pending = exercise
        native.schedule(id: id, name: exercise.name, commit: { [self] in
            self.pending = nil
            self.onCommit?()
            do { try self.remove(exercise.id); self.onCompletion?(nil) }
            catch { self.onCompletion?(error) }
        }, restore: { [self] in pending = nil })
    }
    func undo() -> FWSessionExercise? {
        let exercise = pending
        native.undo()
        return exercise
    }
    func commit() { native.commit() }
    func flush() async -> Bool { commit(); return true }
}

extension UIViewController {
    func fwShowFeatureError(_ error: Error) {
        let alert = UIAlertController(title: "Could not complete that action", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
