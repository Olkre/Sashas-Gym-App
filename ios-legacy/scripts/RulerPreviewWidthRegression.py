"""Check the production demo width during decimal precision edits."""
from pathlib import Path
import json
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.sgym.regression.preview-width"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


devices = json.loads(run("xcrun", "simctl", "list", "devices", "booted", "--json", capture_output=True).stdout)
device = next((d["udid"] for group in devices["devices"].values() for d in group if d["name"].startswith("iPhone")), None)
if device is None:
    raise SystemExit("A booted iPhone simulator is required.")
source = (ROOT / "ios-legacy/SGym/Features/WeightRuler/WeightRulerPage.swift").read_text()
source = source.replace(".onChange(of: set.weight)", ".onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { regressionFrames[set.id] = $0 }\n.onChange(of: set.weight)", 1)
source = source.replace("        .onDisappear { celebrationTask?.cancel() }", r'''
        .task {
            sets[0].reps = 50
            sets[0].weight = 117
            expandedSetID = sets[0].id
            try? await Task.sleep(for: .milliseconds(400))
            let original = regressionFrames[sets[0].id]!
            var failures: [String] = []
            for weight in [117.5, 118, 118.5, 119] {
                sets[0].weight = weight
                try? await Task.sleep(for: .milliseconds(150))
                let frame = regressionFrames[sets[0].id]!
                print("FRAME: \(weight) \(frame)")
                if abs(frame.width - original.width) > 0.1 || abs(frame.minX - original.minX) > 0.1 {
                    failures.append("decimal value changes the set's horizontal frame: \(original) -> \(frame)")
                }
            }
            if failures.isEmpty { print("PASS: detailed values keep the entire set's width and position stable") }
            else { failures.forEach { print("FAIL: \($0)") } }
            fflush(stdout)
            exit(failures.isEmpty ? 0 : 1)
        }
        .onDisappear { celebrationTask?.cancel() }
''')
fixture = source + r'''
private var regressionFrames: [UUID: CGRect] = [:]
enum WorkoutField { enum Kind { case weight, reps, duration, effort } }
@main struct PreviewWidthApp: App {
    var body: some Scene {
        WindowGroup { NavigationStack { WeightRulerPage().frame(width: 370) }.preferredColorScheme(.dark) }
    }
}
'''
with tempfile.TemporaryDirectory(prefix="sgym-preview-width-") as directory:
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
