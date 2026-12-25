"""Run the production history paging action with delayed authenticated-read fixtures."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
source = (ROOT / 'ios-legacy/SGym/Features/ExerciseDetail/PreviousEntriesSection.swift').read_text()
models = (ROOT / 'ios-legacy/SGym/Other/Workout/ExerciseProgressModels.swift').read_text()


def declaration(text, marker):
    start = text.index(marker)
    opening = text.index('{', start)
    depth = 1
    for index in range(opening + 1, len(text)):
        depth += (text[index] == '{') - (text[index] == '}')
        if depth == 0:
            return text[start:index + 1]
    raise ValueError(marker)


fixture = 'import Foundation\n' + '\n'.join(declaration(models, 'nonisolated struct ' + name) for name in [
    'ExerciseProgressSession', 'ExerciseProgressSet', 'ExerciseProgressResponse',
    'ExerciseProgressExercise', 'ExerciseProgressHighestWeight', 'ExerciseProgressStats'])
fixture += '\n' + declaration(models, 'extension ExerciseProgressResponse {\n    /// Offset')
fixture += '\n' + declaration(source, 'private struct LinkedExerciseProgressArgs').replace('private struct', 'struct')
fixture += r'''
enum ConvexConfiguration { static let deploymentURL = "fixture" }
@MainActor final class ConvexClient {
    static var page: ExerciseProgressResponse?
    static var shouldFail = false
    static var calls: [(offset: Int, participant: String?)] = []
    init(deploymentURL: String) {}
    func exerciseProgress(exerciseID: String, authToken: String, offset: Int) async throws -> ExerciseProgressResponse? {
        try await fetch(offset, nil)
    }
    func query(path: String, args: LinkedExerciseProgressArgs, authToken: String,
               as: ExerciseProgressResponse?.Type) async throws -> ExerciseProgressResponse? {
        try await fetch(args.historyOffset, args.linkedSessionId)
    }
    func fetch(_ offset: Int, _ participant: String?) async throws -> ExerciseProgressResponse? {
        Self.calls.append((offset, participant))
        try await Task.sleep(for: .milliseconds(40))
        if Self.shouldFail { throw URLError(.notConnectedToInternet) }
        return Self.page
    }
}
struct Card { var exerciseID: String? = "bench"; var progressHistory: [Int] = []; var previousEntries: [Int] = [] }
@MainActor final class Paging {
    var progress: ExerciseProgressResponse?
    var card = Card()
    var authToken: String? = "fixture-token"
    var linkedSessionID: String?
    var visibleEntryLimit = 10
    var isLoadingMore = false
    var loadMoreError: String?
    var historyRequestID = UUID()
    enum HistoryPageError: Error { case unavailable }
'''
fixture += declaration(source, '    private var availableHistoryCount:').replace('private var', 'var')
fixture += '\n' + declaration(source, '    private func showMoreHistory()').replace('private func', 'func') + '\n}\n'
fixture += r'''
@main struct HistoryPagingRegression {
    @MainActor static func main() async {
        func history(_ range: Range<Int>, more: Bool, id: String = "bench") -> ExerciseProgressResponse {
            ExerciseProgressResponse(exercise: .init(id: id, name: id), highestWeight: nil,
                stats: .init(totalSessions: 80, totalSets: 80, totalReps: 800, averageWeight: 100),
                repHistory: range.map { .init(sessionID: String($0), date: "2026-11-01", sets: []) }, hasMoreHistory: more)
        }
        let view = Paging()
        view.progress = history(0..<20, more: true)
        await view.showMoreHistory()
        precondition(view.visibleEntryLimit == 20 && ConvexClient.calls.isEmpty, "Loaded rows should expand without a request")
        ConvexClient.page = history(19..<30, more: true)
        await view.showMoreHistory()
        precondition(view.progress?.repHistory.count == 30 && ConvexClient.calls.last?.offset == 20,
                     "Paging did not deduplicate overlapping sessions or use the loaded offset")
        let before = view.progress!.repHistory
        ConvexClient.page = history(30..<40, more: true)
        let stale = Task { await view.showMoreHistory() }
        try? await Task.sleep(for: .milliseconds(10))
        view.historyRequestID = UUID()
        view.isLoadingMore = false // Departure/auth change clears the current loading state.
        await stale.value
        precondition(view.progress!.repHistory == before, "A stale departure response replaced history")
        let cancelled = Task { await view.showMoreHistory() }
        try? await Task.sleep(for: .milliseconds(10))
        cancelled.cancel()
        await cancelled.value
        precondition(!view.isLoadingMore && view.progress!.repHistory == before, "Cancellation changed history or left loading active")
        view.linkedSessionID = "partner-a"
        let participant = Task { await view.showMoreHistory() }
        try? await Task.sleep(for: .milliseconds(10))
        view.linkedSessionID = "partner-b"
        await participant.value
        precondition(ConvexClient.calls.last?.participant == "partner-a" && view.progress!.repHistory == before,
                     "Participant routing/isolation failed")
        ConvexClient.shouldFail = true
        await view.showMoreHistory()
        precondition(!view.isLoadingMore && view.loadMoreError != nil && view.progress!.repHistory == before,
                     "Failure discarded rows or blocked retry")
        ConvexClient.shouldFail = false
        ConvexClient.page = history(30..<40, more: false, id: "other-exercise")
        await view.showMoreHistory()
        precondition(view.progress!.repHistory == before && view.loadMoreError != nil, "Mismatched exercise history was accepted")
        ConvexClient.page = history(30..<40, more: false)
        await view.showMoreHistory()
        precondition(view.progress?.repHistory.count == 40 && view.progress?.hasMoreHistory == false && view.loadMoreError == nil,
                     "Retry or exhaustion handling failed")
        print("PASS: loaded-row expansion, authenticated offsets/participants, overlap, stale responses, failures, mismatched exercises and retry")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='sgym-history-paging-') as directory:
    path = Path(directory) / 'Regression.swift'
    binary = Path(directory) / 'Regression'
    path.write_text(fixture)
    subprocess.run(['swiftc', '-parse-as-library', str(path), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
