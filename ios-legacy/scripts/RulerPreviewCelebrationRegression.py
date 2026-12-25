"""Exercise production demo record celebrations and their confetti emitters in a simulator."""
from pathlib import Path
import json
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.sgym.regression.preview-celebration"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


devices = json.loads(run("xcrun", "simctl", "list", "devices", "booted", "--json", capture_output=True).stdout)
device = next((d["udid"] for group in devices["devices"].values() for d in group if d["name"].startswith("iPhone")), None)
if device is None:
    raise SystemExit("A booted iPhone simulator is required.")
source = (ROOT / "ios-legacy/SGym/Features/WeightRuler/WeightRulerPage.swift").read_text()
source = source.replace("        .onDisappear { celebrationTask?.cancel() }", r'''
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            sets[0].reps = 16
            try? await Task.sleep(for: .milliseconds(750))
            @MainActor func emitters() -> [CAEmitterLayer] {
                func descendants(_ layer: CALayer) -> [CAEmitterLayer] {
                    ((layer as? CAEmitterLayer).map { [$0] } ?? []) + (layer.sublayers ?? []).flatMap(descendants)
                }
                return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                    .flatMap(\.windows).flatMap { descendants($0.layer) }
            }
            guard showPRToast else { print("FAIL: beating weight-specific reps did not present celebration"); fflush(stdout); exit(1) }
            guard emitters().contains(where: { $0.birthRate > 0 }) else {
                print("FAIL: record toast has no active confetti emitter"); fflush(stdout); exit(1)
            }
            try? await Task.sleep(for: .seconds(2))
            replayCelebration(id: sets[0].id, unit: .reps)
            try? await Task.sleep(for: .milliseconds(500))
            guard emitters().contains(where: { $0.birthRate > 0 }) else {
                print("FAIL: replay did not restart falling confetti"); fflush(stdout); exit(1)
            }
            let firstCelebration = prToast.id
            sets[0].reps = 15
            try? await Task.sleep(for: .milliseconds(500))
            sets[0].reps = 16
            try? await Task.sleep(for: .milliseconds(600))
            guard prToast.id != firstCelebration, emitters().contains(where: { $0.birthRate > 0 }) else {
                print("FAIL: returning below the reps record then crossing it again does not celebrate"); fflush(stdout); exit(1)
            }
            sets[0].reps = 15
            sets[0].weight = bestWeight
            expandedSetID = sets[1].id
            try? await Task.sleep(for: .milliseconds(600))
            let beforeWeightPR = prToast.id
            sets[0].weight = bestWeight + 5
            try? await Task.sleep(for: .milliseconds(100))
            // Collapsing a different row fires its actual interaction-end callback.
            expandedSetID = nil
            try? await Task.sleep(for: .milliseconds(650))
            guard prToast.id != beforeWeightPR, prToast.message.contains("\(WeightRulerPicker.numberString(bestWeight + 5)) lb"),
                  emitters().contains(where: { $0.birthRate > 0 }) else {
                print("FAIL: another row's collapse cancels a pending weight PR"); fflush(stdout); exit(1)
            }
            let activeEmitter = emitters().first { $0.birthRate > 0 }
            sets[0].weight = 160
            try? await Task.sleep(for: .milliseconds(500))
            let weightCelebration = prToast.id
            sets[0].weight = 155.5
            try? await Task.sleep(for: .milliseconds(600))
            let overlay = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).compactMap { $0 as? PassThroughWindow }.first
            guard prToast.id == weightCelebration, prToast.message.contains("155.5 lb"),
                  overlay?.toast?.message == prToast.message,
                  emitters().contains(where: { $0 === activeEmitter }) else {
                print("FAIL: editing an above-PR weight restarts confetti or leaves stale notification text"); fflush(stdout); exit(1)
            }
            sets[0].weight = 165
            try? await Task.sleep(for: .milliseconds(500))
            guard prToast.id == weightCelebration, prToast.message.contains("165 lb"),
                  emitters().contains(where: { $0 === activeEmitter }) else {
                print("FAIL: increasing an already celebrated weight starts another celebration"); fflush(stdout); exit(1)
            }
            sets[0].weight = bestWeight - 5
            try? await Task.sleep(for: .milliseconds(500))
            sets[0].weight = bestWeight + 5
            try? await Task.sleep(for: .milliseconds(600))
            guard prToast.id != weightCelebration else {
                print("FAIL: crossing the weight PR again does not celebrate"); fflush(stdout); exit(1)
            }
            let duplicate = prToast.id
            scheduleCelebration(id: sets[0].id)
            try? await Task.sleep(for: .milliseconds(500))
            guard prToast.id == duplicate else {
                print("FAIL: an unchanged PR repeats on interaction-end callbacks"); fflush(stdout); exit(1)
            }
            print("PASS: PR confetti, replay, repeated crossings, row switching and duplicate suppression")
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
with tempfile.TemporaryDirectory(prefix="sgym-preview-celebration-") as directory:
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
