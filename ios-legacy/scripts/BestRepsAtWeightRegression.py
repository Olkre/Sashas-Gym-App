"""Compile and run best-reps-at-weight policy checks against production source.

Falls back to the Node wiring check when `swiftc` is unavailable (Linux CI agents).
"""
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
models = (root / "ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsModels.swift").read_text()
tests = (root / "ios-legacy/scripts/BestRepsAtWeightRegression.swift").read_text()

# Production algorithm lives on HistoricalSet; extract through suggestedReps so
# the regression binary always exercises the shipped implementation.
start = models.index("struct HistoricalSet: Equatable {")
end = models.index("    /// Suggests a small progression at `targetWeight`")
historical = models[start:end] + "}\n"

assert "static func bestReps(at targetWeight: Double, history: [HistoricalSet])" in historical
assert "static func bestReps(" in historical
assert "heavierFloor" in historical

if shutil.which("swiftc") is None:
    subprocess.run(["node", str(root / "ios-legacy/scripts/BestRepsAtWeightRegression.mjs")], check=True)
else:
    body_start = tests.index("@main")
    fixture = "import Foundation\n" + historical + tests[body_start:]
    with tempfile.TemporaryDirectory(prefix="sgym-best-reps-") as directory:
        swift = Path(directory) / "Regression.swift"
        binary = Path(directory) / "Regression"
        swift.write_text(fixture)
        subprocess.run(["swiftc", "-parse-as-library", str(swift), "-o", str(binary)], check=True)
        subprocess.run([str(binary)], check=True)
