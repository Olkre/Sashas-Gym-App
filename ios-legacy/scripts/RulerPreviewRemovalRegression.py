"""Exercise production demo row removal and its disappearance callbacks in a simulator."""
from pathlib import Path
import json
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.sgym.regression.preview-removal"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


devices = json.loads(run("xcrun", "simctl", "list", "devices", "booted", "--json", capture_output=True).stdout)
device = next((d["udid"] for group in devices["devices"].values() for d in group if d["name"].startswith("iPhone")), None)
if device is None:
    raise SystemExit("A booted iPhone simulator is required.")
source = (ROOT / "ios-legacy/SGym/Features/WeightRuler/WeightRulerPage.swift").read_text()
source = source.replace("        .onDisappear { celebrationTask?.cancel() }", r'''
        .task {
            expandedSetID = sets.last?.id
            try? await Task.sleep(for: .milliseconds(300))
            if let id = sets.last?.id { removeSet(id: id) }
            try? await Task.sleep(for: .milliseconds(450))
            if let id = sets.first?.id { removeSet(id: id) }
            try? await Task.sleep(for: .milliseconds(450))
            addSet()
            try? await Task.sleep(for: .milliseconds(300))
            guard sets.count == 1 else { print("FAIL: demo removal/addition changed the wrong set"); fflush(stdout); exit(1) }
            sets.append(RulerPreviewSet(weight: 250, reps: 15, isSuggested: true))
            expandedSetID = sets.last?.id
            try? await Task.sleep(for: .milliseconds(250))
            addSet()
            try? await Task.sleep(for: .milliseconds(450))
            guard sets.count == 2, !sets.contains(where: { $0.isSuggested }), expandedSetID == sets.last?.id,
                  sets.last?.weight == sets.first?.weight else {
                print("FAIL: adding did not reject the suggestion and copy the last recorded set"); fflush(stdout); exit(1)
            }
            // Put the suggestion before the copied row to catch index shifts.
            sets.insert(RulerPreviewSet(weight: 250, reps: 15, isSuggested: true), at: 0)
            expandedSetID = sets.first?.id
            let original = sets[1]
            try? await Task.sleep(for: .milliseconds(250))
            copySet(id: original.id)
            try? await Task.sleep(for: .milliseconds(450))
            guard sets.count == 3, !sets.contains(where: { $0.isSuggested }), expandedSetID == nil,
                  sets[0].id == original.id, sets[1].id != original.id,
                  sets[1].weight == original.weight, sets[1].reps == original.reps else {
                print("FAIL: duplication did not reject the suggestion or duplicated the wrong row"); fflush(stdout); exit(1)
            }
            print("PASS: removal is safe; adding and duplicating reject the suggestion without accepting its values")
            fflush(stdout)
            exit(0)
        }
        .onDisappear { celebrationTask?.cancel() }
''')
fixture = source + r'''
enum WorkoutField { enum Kind { case weight, reps, duration, effort } }
@main struct PreviewRemovalApp: App {
    var body: some Scene {
        WindowGroup { NavigationStack { WeightRulerPage() }.preferredColorScheme(.dark) }
    }
}
'''
with tempfile.TemporaryDirectory(prefix="sgym-preview-removal-") as directory:
    directory = Path(directory)
    swift = directory / "MarkerRegression.swift"
    swift.write_text(fixture)
    app = directory / "MarkerRegression.app"
    app.mkdir()
    with (app / "Info.plist").open("wb") as output:
        plistlib.dump({"CFBundleIdentifier": BUNDLE_ID, "CFBundleExecutable": "MarkerRegression", "CFBundleName": "MarkerRegression", "CFBundleVersion": "1", "CFBundleShortVersionString": "1", "CFBundlePackageType": "APPL", "UILaunchScreen": {}}, output)
    sdk = run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path", capture_output=True).stdout.strip()
    run("xcrun", "--sdk", "iphonesimulator", "swiftc", "-parse-as-library", "-sdk", sdk, "-target", f"{platform.machine()}-apple-ios26.0-simulator", str(swift),
        *[str(ROOT / path) for path in [
            "ios-legacy/SGym/Components/FitnessRuler/FitnessValueRuler.swift",
            "ios-legacy/SGym/Components/FitnessRuler/SetRulerPicker.swift",
            "ios-legacy/SGym/Other/App/AppTheme.swift",
            "ios-legacy/SGym/Components/WeightRuler/WeightRulerPicker.swift",
            "ios-legacy/SGym/Components/RepsRuler/RepsRulerPicker.swift",
            "ios-legacy/SGym/Components/WorkoutRows/KeyboardAccessory.swift",
            "ios-legacy/SGym/Components/WorkoutRows/SelectAllTextField.swift",
            "ios-legacy/SGym/Components/WorkoutRows/WorkoutHaptics.swift",
            "ios-legacy/SGym/Other/Workout/PersonalRecordPolicy.swift",
        ]], *[str(path) for path in (ROOT / "ios-legacy/SGym/Components/DynamicToast").glob("*.swift")],
        "-o", str(app / "MarkerRegression"))
    run("codesign", "--sign", "-", str(app), capture_output=True)
    run("xcrun", "simctl", "install", device, str(app))
    try:
        result = subprocess.run(["xcrun", "simctl", "launch", "--console", device, BUNDLE_ID], text=True, capture_output=True, timeout=30)
        verdict = [line for line in result.stdout.splitlines() if line.startswith(("PASS:", "FAIL:"))]
        print("\n".join(verdict) if verdict else result.stdout + result.stderr)
        if not verdict or any(line.startswith("FAIL:") for line in verdict):
            raise SystemExit(1)
    finally:
        run("xcrun", "simctl", "uninstall", device, BUNDLE_ID)
