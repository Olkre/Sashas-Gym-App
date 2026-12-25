"""Render the production session category row inside its real pager on iOS."""
from pathlib import Path
import json
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.sgym.regression.session-exercise-catalog"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


devices = json.loads(run("xcrun", "simctl", "list", "devices", "booted", "--json", capture_output=True).stdout)
device = next((d["udid"] for group in devices["devices"].values() for d in group if d["name"].startswith("iPhone")), None)
if device is None:
    raise SystemExit("A booted iPhone simulator running iOS 26 or later is required.")
sdk = run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path", capture_output=True).stdout.strip()
source = (ROOT / "ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift").read_text()
row = source.split("if scope == .all {", 1)[1].split("} else {", 1)[0]
placement = source[source.index("            .scrollEdgeEffectHidden(allowsAddingExercises"):source.index('            .simultaneousGesture(\n                SpatialTapGesture')]

with tempfile.TemporaryDirectory(prefix="sgym-catalog-regression-") as directory:
    directory = Path(directory)
    fixture = directory / "ProductionCategoryRow.swift"
    fixture.write_text("import SwiftUI\nextension CatalogFixture {\nfunc categoryRow(group: AddExerciseGroup) -> some View {\n" + row + "\n}\n}\n")
    dock = directory / "ProductionDockPlacement.swift"
    dock.write_text("import SwiftUI\nstruct ProductionDockPlacement: ViewModifier {\nlet allowsAddingExercises = true\nlet exerciseBarClearance: CGFloat = 8\nlet exerciseBlurViewportHeight: CGFloat\nfunc body(content: Content) -> some View { content\n" + placement + "\n}\n}\n")
    app = directory / "CatalogRegression.app"
    app.mkdir()
    (app / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": BUNDLE_ID, "CFBundleExecutable": "CatalogRegression",
        "CFBundleName": "CatalogRegression", "CFBundleVersion": "1",
        "CFBundleShortVersionString": "1", "CFBundlePackageType": "APPL",
        "UILaunchScreen": {}, "UIApplicationSceneManifest": {"UIApplicationSupportsMultipleScenes": False},
    }))
    run("xcrun", "--sdk", "iphonesimulator", "swiftc", "-parse-as-library", "-sdk", sdk,
        "-target", f"{platform.machine()}-apple-ios26.0-simulator",
        str(ROOT / "ios-legacy/SGym/Components/MusclePills/GlassPillBar.swift"),
        str(ROOT / "ios-legacy/SGym/Components/MusclePills/MusclePillTabsView.swift"),
        str(ROOT / "ios-legacy/SGym/Other/App/AppTheme.swift"),
        str(ROOT / "ios-legacy/SGym/Features/CurrentSession/Views/CurrentSessionSearchModifier.swift"),
        str(ROOT / "ios-legacy/SGym/Features/CurrentSession/Views/ExerciseTypeResultsPager.swift"),
        str(ROOT / "ios-legacy/SGym/Features/CurrentSession/Views/SessionExerciseBottomBlur.swift"),
        str(ROOT / "ios-legacy/scripts/SessionExerciseCatalogRegression.swift"), str(fixture), str(dock),
        "-o", str(app / "CatalogRegression"))
    run("codesign", "--sign", "-", str(app), capture_output=True)
    run("xcrun", "simctl", "install", device, str(app))
    try:
        result = subprocess.run(["xcrun", "simctl", "launch", "--console", device, BUNDLE_ID],
                                capture_output=True, text=True, timeout=30)
        if "PASS: every visible" not in result.stdout:
            print(result.stdout + result.stderr)
            raise SystemExit(1)
        print("\n".join(line for line in result.stdout.splitlines() if line.startswith(("PASS:", "MEASURE:"))))
    finally:
        run("xcrun", "simctl", "uninstall", device, BUNDLE_ID)
