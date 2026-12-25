"""Exercise the production saver with deterministic rapid-edit sequences."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / "ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift").read_text()
saver = source[source.index("@MainActor\nprivate final class WorkoutRowsSaver"):source.index("struct WorkoutRowsContainer: View")]
fixture = """
import Foundation
struct WorkoutRowsStorage: Equatable { let value: Int }
""" + saver + """
@main struct SaverRegression {
    @MainActor static func main() async {
        let a = WorkoutRowsStorage(value: 1)
        let b = WorkoutRowsStorage(value: 2)
        let c = WorkoutRowsStorage(value: 3)
        let saver = WorkoutRowsSaver(initialStorage: a)
        var saves: [WorkoutRowsStorage] = []
        saver.schedule(b, after: .milliseconds(20)) { saves.append($0) }
        saver.schedule(a, after: .milliseconds(20)) { saves.append($0) }
        try? await Task.sleep(for: .milliseconds(60))
        guard saves.isEmpty else {
            print("FAIL: reverted draft was overwritten by obsolete pending save")
            exit(1)
        }
        saver.schedule(b, after: .milliseconds(20)) { saves.append($0) }
        saver.schedule(c, after: .milliseconds(20)) { saves.append($0) }
        try? await Task.sleep(for: .milliseconds(60))
        guard saves == [c] else { print("FAIL: latest draft did not win"); exit(1) }
        saver.schedule(b, after: .milliseconds(20)) { saves.append($0) }
        saver.flush(a) { saves.append($0) }
        try? await Task.sleep(for: .milliseconds(60))
        guard saves == [c, a] else { print("FAIL: flush left an obsolete save pending"); exit(1) }
        saver.schedule(b, after: .milliseconds(20)) { saves.append($0) }
        saver.reset(to: a)
        try? await Task.sleep(for: .milliseconds(60))
        guard saves == [c, a] else { print("FAIL: reset left an obsolete save pending"); exit(1) }
        print("PASS: workout rows saver regression")
    }
}
"""
with tempfile.TemporaryDirectory(prefix="sgym-saver-regression-") as directory:
    swift = Path(directory) / "SaverRegression.swift"
    binary = Path(directory) / "SaverRegression"
    swift.write_text(fixture)
    subprocess.run(["swiftc", "-parse-as-library", str(swift), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
