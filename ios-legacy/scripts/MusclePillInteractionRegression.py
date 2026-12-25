"""Check native glass drag, snap, press, and interruption in a booted iPhone simulator."""
from pathlib import Path
import json
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.sgym.regression.muscle-pill-interaction"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


devices = json.loads(run("xcrun", "simctl", "list", "devices", "booted", "--json", capture_output=True).stdout)
device = next((d["udid"] for group in devices["devices"].values() for d in group if d["name"].startswith("iPhone")), None)
if device is None:
    raise SystemExit("A booted iPhone simulator running iOS 26 or later is required.")
sdk = run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path", capture_output=True).stdout.strip()
with tempfile.TemporaryDirectory(prefix="sgym-muscle-pill-regression-") as directory:
    app = Path(directory) / "MusclePillRegression.app"
    app.mkdir()
    (app / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": BUNDLE_ID,
        "CFBundleExecutable": "MusclePillRegression",
        "CFBundleName": "MusclePillRegression",
        "CFBundleVersion": "1",
        "CFBundleShortVersionString": "1",
        "CFBundlePackageType": "APPL",
        "UILaunchScreen": {},
        "UIApplicationSceneManifest": {"UIApplicationSupportsMultipleScenes": False},
    }))
    run("xcrun", "--sdk", "iphonesimulator", "swiftc", "-parse-as-library", "-sdk", sdk,
        "-target", f"{platform.machine()}-apple-ios26.0-simulator",
        str(ROOT / "ios-legacy/SGym/Components/MusclePills/GlassPillBar.swift"),
        str(ROOT / "ios-legacy/SGym/Components/MusclePills/MusclePillTabsView.swift"),
        str(ROOT / "ios-legacy/SGym/Other/App/AppTheme.swift"),
        str(ROOT / "ios-legacy/SGym/Features/CurrentSession/Views/CurrentSessionSearchModifier.swift"),
        str(ROOT / "ios-legacy/SGym/Features/CurrentSession/Views/ExerciseTypeResultsPager.swift"),
        str(ROOT / "ios-legacy/scripts/MusclePillInteractionRegression.swift"),
        "-o", str(app / "MusclePillRegression"))
    run("codesign", "--sign", "-", str(app), capture_output=True)
    run("xcrun", "simctl", "install", device, str(app))
    try:
        result = subprocess.run(["xcrun", "simctl", "launch", "--console", device, BUNDLE_ID],
                                capture_output=True, text=True, timeout=30)
        verdict = [line for line in result.stdout.splitlines() if line.startswith("PASS:")]
        if len(verdict) != 8 or "Precondition failed" in result.stderr or "Fatal error" in result.stderr:
            print(result.stdout + result.stderr)
            raise SystemExit(1)
        print("\n".join(line for line in result.stdout.splitlines() if line.startswith(("PASS:", "MEASURE:"))))
    finally:
        run("xcrun", "simctl", "uninstall", device, BUNDLE_ID)
