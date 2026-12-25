"""Exercise session ruler record decisions and real toast update ownership without a backend."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
records = (root / 'ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsRulerRecords.swift').read_text().replace('import SwiftUI', 'import Foundation')
policy = (root / 'ios-legacy/SGym/Other/Workout/PersonalRecordPolicy.swift').read_text()
picker = (root / 'ios-legacy/SGym/Components/WeightRuler/WeightRulerPicker.swift').read_text()
formatting = picker[picker.index('    static func numberString'):picker.index('    static func weightString')]
card = (root / 'ios-legacy/SGym/Features/ExerciseDetail/CardRowDesignPreview.swift').read_text()
update = card[card.index('    private func updatePersonalRecordToast'):card.index('    private func showEditModeRequiredToast')].replace('private func', 'func')
models = (root / 'ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsModels.swift').read_text()
history_start = models.index('struct HistoricalSet: Equatable {')
history_end = models.index('    /// Suggests a small progression at `targetWeight`')
historical = models[history_start:history_end] + '}\n'
fixture = policy + '\nenum WeightRulerPicker {\n' + formatting + '}\n' + historical + r'''
struct WorkoutSet { typealias ID = UUID; var id = UUID(); var isGhostDraft = false }
struct WorkoutRowsStorage { var historicalSets: [HistoricalSet] = []; var sets: [WorkoutSet] = []; var isSuggestionVisible = false; var suggestedSet = WorkoutSet() }
enum FitnessRulerUnit { case pounds, reps }
enum WorkoutHaptics { static var successes = 0; static func success() { successes += 1 } }
struct Toast {
    var id = UUID().uuidString
    var title: String
    var message: String
    static func personalRecord(value: String, previousBest: String) -> Toast {
        Toast(title: "You beat your PR!", message: "\(value) · Previous best: \(previousBest)")
    }
}
final class ToastHost {
    var showPRToast = false
    var prToast = Toast(title: "", message: "")
    var presentations = 0
    func present(_ toast: Toast) { presentations += 1; prToast = toast; showPRToast = true }
UPDATE
}
final class WorkoutRowsContainer {
    var isSessionActive = true
    var personalRecordBenchmark: PersonalRecordBenchmark?
    var storage = WorkoutRowsStorage()
    var expandedRulerSetID: UUID?
    var pendingPRRowIDs = Set<UUID>()
    var rulerRecordStates: [UUID: RulerPersonalRecordState] = [:]
    var rulerRecordToasts: [UUID: Toast] = [:]
    let host = ToastHost()
    func showPersonalRecordToast(_ toast: Toast) { host.present(toast) }
    func updatePersonalRecordToast(_ toast: Toast) { host.updatePersonalRecordToast(toast) }
}
'''.replace('UPDATE', update) + records + r'''
@main struct Regression {
    static func main() {
        let editor = WorkoutRowsContainer()
        editor.personalRecordBenchmark = PersonalRecordBenchmark(weight: 150, reps: 4, achievedAt: Date())
        editor.storage.historicalSets = [HistoricalSet(weight: 100, reps: 8), HistoricalSet(weight: 135, reps: 3), HistoricalSet(weight: 100, reps: 15)]
        let first = UUID(), second = UUID()
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "160", reps: "10")
        let initial = editor.host.prToast.id
        precondition(editor.host.presentations == 1 && editor.host.prToast.message.contains("160 lb"))
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "155.5", reps: "10")
        precondition(editor.host.prToast.id == initial && editor.host.prToast.message.contains("155.5 lb"))
        precondition(editor.host.presentations == 1 && WorkoutHaptics.successes == 1)
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "165", reps: "10")
        precondition(editor.host.prToast.id == initial && editor.host.presentations == 1)
        editor.host.showPRToast = false
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "170", reps: "10")
        precondition(!editor.host.showPRToast && editor.host.presentations == 1, "A dismissed banner reopened")
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "145", reps: "10")
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "160", reps: "10")
        precondition(editor.host.presentations == 2 && editor.host.prToast.id != initial)
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: second, weight: "175", reps: "10")
        let otherRowToast = editor.host.prToast.id
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "165", reps: "10")
        precondition(editor.host.prToast.id == otherRowToast && editor.host.prToast.message.contains("175 lb"), "Another row's banner was overwritten")
        editor.replayRulerPersonalRecord(rowID: first, weight: 165, reps: 10, unit: .pounds)
        precondition(editor.host.prToast.id != otherRowToast && editor.host.presentations == 4)
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "166", reps: "10")
        precondition(editor.host.presentations == 4 && editor.host.prToast.message.contains("166 lb"))
        let repRow = UUID()
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: repRow, weight: "100", reps: "16")
        precondition(editor.host.prToast.message.contains("16 reps") && editor.host.prToast.message.contains("15 reps"))
        let repToast = editor.host.prToast.id
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: repRow, weight: "100", reps: "17")
        precondition(editor.host.prToast.id == repToast && editor.host.prToast.message.contains("17 reps"))
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: repRow, weight: "135", reps: "4")
        precondition(editor.host.prToast.id != repToast && editor.host.prToast.message.contains("3 reps"))
        // 125 sits between 100×15 and 135×3 → interpolated best ≈ 6; beating it celebrates.
        let beforeInterpolated = editor.host.presentations
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: repRow, weight: "125", reps: "50")
        precondition(editor.host.presentations == beforeInterpolated + 1 && editor.host.prToast.message.contains("50 reps"))
        // Heavier set with more reps raises the best at a lighter exact weight.
        editor.storage.historicalSets = [HistoricalSet(weight: 250, reps: 2), HistoricalSet(weight: 260, reps: 5)]
        editor.rulerRecordStates.removeAll()
        editor.rulerRecordToasts.removeAll()
        let heavierFloorRow = UUID()
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: heavierFloorRow, weight: "250", reps: "6")
        precondition(editor.host.prToast.message.contains("6 reps") && editor.host.prToast.message.contains("5 reps"),
                     "Heavier higher-rep set must set the previous best")
        let beforeReadonly = editor.host.presentations
        editor.isSessionActive = false
        editor.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "200", reps: "10")
        precondition(editor.host.presentations == beforeReadonly, "Read-only session celebrated")
        let empty = WorkoutRowsContainer()
        empty.celebrateRulerPersonalRecordIfNeeded(rowID: first, weight: "160", reps: "10")
        precondition(empty.host.presentations == 0 && empty.pendingPRRowIDs.contains(first))
        print("PASS: session PR crossing, silent edits, toast ownership, dismissal, replay and weight-specific rep history")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='sgym-session-records-') as directory:
    swift = Path(directory) / 'Regression.swift'
    binary = Path(directory) / 'Regression'
    swift.write_text(fixture)
    subprocess.run(['swiftc', '-parse-as-library', str(swift), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
