"""Run the real SwiftUI/UIKit input bridge in a booted iPhone simulator."""
from pathlib import Path
import json
import plistlib
import subprocess
import tempfile
import sys
import platform

ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.sgym.regression.input-accessory"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


devices = json.loads(run("xcrun", "simctl", "list", "devices", "booted", "--json", capture_output=True).stdout)
device = next((d["udid"] for group in devices["devices"].values() for d in group if d["name"].startswith("iPhone")), None)
if device is None:
    raise SystemExit("A booted iPhone simulator is required.")
sdk = run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path", capture_output=True).stdout.strip()
with tempfile.TemporaryDirectory(prefix="sgym-input-regression-") as directory:
    pager_source = ROOT / "ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift"
    # Optional comparison against the original pager, without mutating the checkout.
    source = run("git", "show", "HEAD:ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift", capture_output=True, cwd=ROOT).stdout if "--baseline-pager" in sys.argv else pager_source.read_text()
    section = source[source.index("private struct SessionMuscleMapSection"):source.index("private struct SessionWeeklyGoalsCard")]
    if "--reduce-motion-pager" in sys.argv:
        # The system environment value is read-only. Substitute only this input
        # to exercise the production Reduce Motion branch without changing the Mac.
        section = section.replace('@Environment(\\.accessibilityReduceMotion) private var reduceMotion', 'private let reduceMotion = true')
    # Capture the production indicator action while retaining a real SwiftUI Button.
    if '--pagination-button' in sys.argv:
        section = section.replace('return Button {', 'return PagerIndicatorButton {')
    pager = Path(directory) / "SessionMuscleMapSection.swift"
    pager.write_text("import SwiftUI\n" + section.replace("private struct SessionMuscleMapSection", "struct SessionMuscleMapSection", 1))
    app = Path(directory) / "InputRegression.app"
    app.mkdir()
    with (app / "Info.plist").open("wb") as output:
        plistlib.dump({"CFBundleIdentifier": BUNDLE_ID, "CFBundleExecutable": "InputRegression", "CFBundleName": "InputRegression", "CFBundleVersion": "1", "CFBundleShortVersionString": "1", "CFBundlePackageType": "APPL", "UILaunchScreen": {}, "UIApplicationSceneManifest": {"UIApplicationSupportsMultipleScenes": False}}, output)
    run("xcrun", "--sdk", "iphonesimulator", "swiftc", "-parse-as-library", "-sdk", sdk, "-target", f"{platform.machine()}-apple-ios26.0-simulator",
        str(ROOT / "ios-legacy/SGym/Components/WorkoutRows/SelectAllTextField.swift"),
        str(ROOT / "ios-legacy/SGym/Components/WorkoutRows/KeyboardAccessory.swift"),
        str(pager), str(ROOT / "ios-legacy/scripts/WorkoutPagerLayoutFixture.swift"),
        str(ROOT / "ios-legacy/scripts/WorkoutInputAccessoryRegression.swift"), "-o", str(app / "InputRegression"))
    run("codesign", "--sign", "-", str(app), capture_output=True)
    run("xcrun", "simctl", "install", device, str(app))
    try:
        arguments = [flag for flag in ["--reduce-motion-pager", "--pagination-button"] if flag in sys.argv]
        result = subprocess.run(["xcrun", "simctl", "launch", "--console", device, BUNDLE_ID, *arguments], text=True, capture_output=True, timeout=30)
        verdict = [line for line in result.stdout.splitlines() if line.startswith(("PASS:", "FAIL:"))]
        print("\n".join(verdict) if verdict else result.stdout + result.stderr)
        if not verdict or any(line.startswith("FAIL:") for line in verdict):
            raise SystemExit(1)
    finally:
        run("xcrun", "simctl", "uninstall", device, BUNDLE_ID)
