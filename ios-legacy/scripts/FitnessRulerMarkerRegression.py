"""Render the production recent-marker selection transition in a booted simulator."""
from pathlib import Path
import json
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE_ID = "com.sgym.regression.ruler-marker"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


devices = json.loads(run("xcrun", "simctl", "list", "devices", "booted", "--json", capture_output=True).stdout)
device = next((d["udid"] for group in devices["devices"].values() for d in group if d["name"].startswith("iPhone")), None)
if device is None:
    raise SystemExit("A booted iPhone simulator is required.")
source = (ROOT / "ios-legacy/SGym/Components/FitnessRuler/FitnessValueRuler.swift").read_text()
unit = source[source.index("enum FitnessRulerUnit"):source.index("struct FitnessValueRuler:")]
ink = source[source.index("private final class FitnessRulerInkView"):]
fixture = "import SwiftUI\nimport UIKit\n" + unit + ink + r'''
@main struct MarkerRegressionApp: App {
    var body: some Scene {
        WindowGroup { Text("Marker regression").onAppear { checks() } }
    }
    private func checks() {
        let ink = FitnessRulerInkView(frame: CGRect(x: 0, y: 0, width: 370, height: 78))
        ink.recentValues = [115]
        ink.value = 115
        ink.selectedValue = 115
        ink.selectionIsSettled = false
        ink.liftsLabelImmediately = true
        func render() -> CGRect {
            _ = UIGraphicsImageRenderer(size: ink.bounds.size).image { _ in ink.draw(ink.bounds) }
            let targets = Mirror(reflecting: ink).children.first { $0.label == "markerTapTargets" }!.value as! [Double: CGRect]
            return targets[115]!
        }
        var failures: [String] = []
        var animationStarts = 0
        ink.onMarkerTransitionStarted = { animationStarts += 1 }
        let dot = render()
        ink.selectionIsSettled = true
        let first = render()
        if animationStarts != 1 || !ink.isAnimatingMarkerTransition {
            failures.append("selection failed to start the redraw loop")
        }
        if abs(first.width - dot.width) > 0.5 {
            failures.append("selection snaps the symbol/number group by \(first.width - dot.width)pt on its first frame")
        }
        Thread.sleep(forTimeInterval: 0.09)
        let middle = render()
        if abs(middle.minX - dot.minX) > 0.1 || abs(middle.width - dot.width) > 0.1 {
            failures.append("dot-to-clock transition moves the number at its midpoint")
        }
        ink.selectionIsSettled = false
        let reversed = render()
        if abs(reversed.width - middle.width) > 0.5 {
            failures.append("interrupted selection jumps by \(reversed.width - middle.width)pt")
        }
        Thread.sleep(forTimeInterval: 0.22)
        let returned = render()
        if abs(returned.width - dot.width) > 0.5 { failures.append("deselection did not return to the dot layout") }
        ink.selectionIsSettled = true
        _ = render()
        Thread.sleep(forTimeInterval: 0.22)
        let clock = render()
        if ink.isAnimatingMarkerTransition { failures.append("settled transition keeps the redraw loop alive") }
        if abs(clock.minX - dot.minX) > 0.1 || abs(clock.width - dot.width) > 0.1 {
            failures.append("dot and clock reserve different label spacing")
        }
        if let marker = ink.subviews.first, marker.subviews.count == 2 {
            if marker.subviews[0].alpha > 0.01 || marker.subviews[1].alpha < 0.99 {
                failures.append("selected marker never reveals the clock")
            }
        } else { failures.append("recent marker is missing") }
        ink.labelsAtBottom = true
        ink.frame.size.height = 104
        let bottom = render()
        ink.selectionIsSettled = false
        let movingBottom = render()
        ink.selectionIsSettled = true
        ink.selectionPulseStarted = CACurrentMediaTime()
        let pulsingBottom = render()
        Thread.sleep(forTimeInterval: 0.22)
        let settledBottom = render()
        if [movingBottom, pulsingBottom, settledBottom].contains(where: { abs($0.minY - bottom.minY) > 0.01 }) {
            failures.append("bottom labels move vertically during selection or settlement")
        }
        if bottom.minY <= 67 || bottom.maxY > ink.bounds.height {
            failures.append("bottom labels overlap the pointer or clip outside the ruler")
        }
        if ink.markedValue(at: CGPoint(x: bottom.midX, y: bottom.midY)) != 115 {
            failures.append("bottom history label is not tappable")
        }
        for alignment in FitnessRulerTickAlignment.allCases {
            let heights: [CGFloat] = [21.75, 14.25, 6.75]
            let anchors = heights.map { height -> CGFloat in
                let top = alignment.top(for: height)
                switch alignment {
                case .top: return top
                case .center: return top + height / 2
                case .bottom: return top + height
                }
            }
            if anchors.contains(where: { abs($0 - anchors[0]) > 0.01 }) {
                failures.append("short and long ticks do not share their selected alignment")
            }
        }
        ink.labelsAtBottom = false
        let top = render()
        if top.maxY >= 38 { failures.append("switching back did not restore top labels") }
        let changingHistory = FitnessRulerInkView()
        changingHistory.frame = CGRect(x: 0, y: 0, width: 360, height: 104)
        changingHistory.labelsAtBottom = true
        changingHistory.value = 115
        changingHistory.selectedValue = 115
        changingHistory.previousValue = 115
        changingHistory.bestEverValues = [120]
        func drawHistory() {
            _ = UIGraphicsImageRenderer(size: changingHistory.bounds.size).image { _ in
                changingHistory.draw(changingHistory.bounds)
            }
        }
        drawHistory()
        let departing = changingHistory.subviews.first!
        changingHistory.previousValue = 118
        changingHistory.bestEverValues = [125]
        drawHistory()
        if departing.superview == nil || departing.alpha < 0.95 {
            failures.append("changing weight removes history immediately instead of fading it out")
        }
        if changingHistory.markedValue(at: departing.center) == 115 {
            failures.append("departing history remains tappable")
        }
        Thread.sleep(forTimeInterval: 0.09)
        drawHistory()
        if departing.alpha <= 0 || departing.alpha >= 0.95 || departing.transform.a >= 1 {
            failures.append("departing history does not fade and shrink")
        }
        var interruptedAppearance = FitnessRulerHistoryAppearance(visible: true)
        _ = interruptedAppearance.update(visible: false, at: 100)
        let midpoint = interruptedAppearance.sample(at: 100.09)
        _ = interruptedAppearance.update(visible: true, at: 100.09)
        let reversal = interruptedAppearance.sample(at: 100.09)
        if abs(reversal.opacity - midpoint.opacity) > 0.001 || abs(reversal.scale - midpoint.scale) > 0.001 {
            failures.append("rapid history reversal jumps opacity or scale")
        }
        changingHistory.previousValue = 115
        drawHistory()
        Thread.sleep(forTimeInterval: 0.55)
        drawHistory()
        if departing.superview == nil || abs(departing.alpha - 1) > 0.01 || abs(departing.transform.a - 1) > 0.01 {
            failures.append("returning history does not settle after its spring")
        }
        if changingHistory.isAnimatingMarkerTransition {
            failures.append("history animation keeps the redraw loop alive after settlement")
        }
        if failures.isEmpty { print("PASS: recent marker morphs without layout jumps and reverses continuously") }
        else { failures.forEach { print("FAIL: \($0)") } }
        fflush(stdout)
        exit(failures.isEmpty ? 0 : 1)
    }
}
'''
with tempfile.TemporaryDirectory(prefix="sgym-marker-regression-") as directory:
    directory = Path(directory)
    swift = directory / "MarkerRegression.swift"
    swift.write_text(fixture)
    app = directory / "MarkerRegression.app"
    app.mkdir()
    with (app / "Info.plist").open("wb") as output:
        plistlib.dump({"CFBundleIdentifier": BUNDLE_ID, "CFBundleExecutable": "MarkerRegression", "CFBundleName": "MarkerRegression", "CFBundleVersion": "1", "CFBundleShortVersionString": "1", "CFBundlePackageType": "APPL", "UILaunchScreen": {}}, output)
    sdk = run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path", capture_output=True).stdout.strip()
    run("xcrun", "--sdk", "iphonesimulator", "swiftc", "-parse-as-library", "-sdk", sdk, "-target", f"{platform.machine()}-apple-ios26.0-simulator", str(swift), "-o", str(app / "MarkerRegression"))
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
