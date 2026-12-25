"""Bound timestamp parsing in the production catalog sort to once per item."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
groups = (ROOT / 'ios-legacy/SGym/Features/CurrentSession/Models/AddExerciseGroup.swift').read_text()
start = groups.index('private extension Array where Element == AppCardItem')
end = groups.index('\nextension AppCardItem {', start)
sorting = groups[start:end]
# Count visits to the actual date getter without changing its implementation.
sorting = sorting.replace('var lastUsedDateForLibrary: Date? {', 'var lastUsedDateForLibrary: Date? {\n        cardDateReads += 1')
exercise = (ROOT / 'ios-legacy/SGym/Other/Workout/ExerciseModels.swift').read_text().split('struct ExerciseOverviewResponse', 1)[0]
exercise = exercise.replace('var lastUsedDate: Date? {', 'var lastUsedDate: Date? {\n        exerciseDateReads += 1')
fixture = r'''
import Foundation
var cardDateReads = 0
var exerciseDateReads = 0
struct AppCardItem {
    let id: String
    let title: String
    let lastUsed: String?
}
''' + exercise + '\n' + sorting + r'''
@main struct Regression {
    static func main() {
        let stamps: [String?] = [nil, "invalid", "2026-10-01T12:00:00Z", "2026-10-02T12:00:00.123Z", "2026-10-03T12:00:00Z"]
        let cards = (0..<200).map { index in
            AppCardItem(id: String(index), title: String(format: "Bench %03d", index), lastUsed: stamps[(index * 7) % stamps.count])
        }.reversed().map { $0 }
        let exercises = cards.map {
            Exercise(id: $0.id, name: $0.title, exerciseType: "barbell", isArchived: false,
                     categories: ["Chest"], primaryMuscleCategoryName: "Chest", hasMuscleActivations: false,
                     activationCount: 0, lastUsed: $0.lastUsed)
        }
        // Independent expected order, including missing/malformed and fractional timestamps.
        let dated = exercises.map { (item: $0, date: $0.lastUsedDate) }
        let expected = dated.sorted { left, right in
            if left.date != right.date { return (left.date ?? .distantPast) > (right.date ?? .distantPast) }
            return left.item.name.localizedCaseInsensitiveCompare(right.item.name) == .orderedAscending
        }.map { $0.item.id }
        cardDateReads = 0
        exerciseDateReads = 0
        let start = ContinuousClock.now
        let sortedCards = cards.sortedByLastUsedForLibrary()
        let sortedExercises = exercises.sortedByLastUsedForLibrary()
        let elapsed = start.duration(to: .now)
        precondition(sortedCards.map(\.id) == expected && sortedExercises.map(\.id) == expected,
                     "Catalog ordering changed for missing, invalid, equal or fractional timestamps")
        print("MEASURE: 200 cards + 200 exercises: \(cardDateReads) + \(exerciseDateReads) date reads in \(elapsed)")
        fflush(stdout)
        guard cardDateReads <= cards.count && exerciseDateReads <= exercises.count else {
            print("FAIL: catalog sorting reparses timestamps inside its comparator")
            exit(1)
        }
        print("PASS: catalog ordering is preserved with at most one date parse per item")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='sgym-catalog-sorting-') as directory:
    swift = Path(directory) / 'Regression.swift'
    binary = Path(directory) / 'Regression'
    swift.write_text(fixture)
    subprocess.run(['swiftc', '-parse-as-library', str(swift), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
