import Combine
import Foundation

/// Keep the saved workout intact until its Undo window has elapsed.
@MainActor
final class SessionDeletionUndo: ObservableObject {
    @Published private(set) var hiddenSessionIDs: Set<String> = []
    @Published private(set) var pendingSessionIDs: [String] = []
    @Published var errorMessage: String?
    private var tasks: [String: Task<Void, Never>] = [:]
    private let undoDuration: Duration

    init(undoDuration: Duration = .seconds(5)) {
        self.undoDuration = undoDuration
    }

    func schedule(sessionID: String, delete: @escaping @MainActor () async throws -> Void) {
        guard !hiddenSessionIDs.contains(sessionID) else { return }
        hiddenSessionIDs.insert(sessionID)
        pendingSessionIDs.append(sessionID)
        tasks[sessionID] = Task {
            do {
                try await Task.sleep(for: undoDuration)
            } catch {
                return
            }
            // Remove the Undo action before starting the permanent deletion.
            pendingSessionIDs.removeAll { $0 == sessionID }
            do {
                try await delete()
            } catch {
                hiddenSessionIDs.remove(sessionID)
                errorMessage = error.localizedDescription
            }
            tasks[sessionID] = nil
        }
    }

    func undo() {
        guard let sessionID = pendingSessionIDs.last else { return }
        tasks.removeValue(forKey: sessionID)?.cancel()
        pendingSessionIDs.removeAll { $0 == sessionID }
        hiddenSessionIDs.remove(sessionID)
    }
}
