"""Run the production Swift decoders without UI-only model dependencies."""
from pathlib import Path
import subprocess
import tempfile
import sys

root = Path(__file__).resolve().parents[2]
source = (root / "ios-legacy/SGym/Other/Workout/RecentSessionModels.swift").read_text()

def section(start, end):
    return source[source.index(start):source.index(end)]

models = "import Foundation\n"
models += section("struct RecentSession:", "    var startedAtDate:") + "}\n"
models += section("struct RecentSessionList:", "struct CalendarSummary:")
models += section("struct MuscleUsageSummaryItem:", "struct RecentSessionExercise:")
models += section("struct RecentSessionExercise:", "    var id: String {\n        sessionExerciseId") + "    var id: String { sessionExerciseId }\n}\n"
models += section("struct RecentSessionSet:", "extension RecentSession {")
# Convex weights per-exercise muscle contributions by activation: 3 sets at 50% = 1.5.
fixture = '[{"id":"session","status":"completed","startedAt":1750000000000,"exercises":[],"topCategoryNames":[],"totalSets":3,"muscleUsageSummary":[{"id":"muscle","name":"Muscle","sets":3,"activationWeightedSets":1.5,"exercises":[{"name":"Exercise","sets":1.5}]}]}]'
checks = r'''
let data = FileHandle.standardInput.readDataToEndOfFile()
do {
    let sessions = try JSONDecoder().decode([RecentSession].self, from: data)
    let list = try JSONDecoder().decode(RecentSessionList.self, from: data)
    guard sessions.count > 0, list.sessions.count == sessions.count else {
        fatalError("Existing completed sessions must not disappear")
    }
    let encoded = try JSONEncoder().encode(sessions)
    let restored = try JSONDecoder().decode([RecentSession].self, from: encoded)
    let contributions = sessions.flatMap { $0.muscleUsageSummary ?? [] }.flatMap { $0.exercises }.map(\.sets)
    let restoredContributions = restored.flatMap { $0.muscleUsageSummary ?? [] }.flatMap { $0.exercises }.map(\.sets)
    precondition(contributions == restoredContributions, "Preserve fractional contributions in cache")
    print("PASS: decoded and round-tripped \(sessions.count) completed sessions")
} catch {
    print("FAIL: existing completed sessions cannot decode: \(error)")
    exit(1)
}
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    path.write_text(models + checks)
    payload = Path(sys.argv[1]).read_text() if len(sys.argv) > 1 else fixture
    sys.exit(subprocess.run(["swift", str(path)], input=payload, text=True).returncode)
