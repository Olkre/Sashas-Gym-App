"""Replay UIKit's pan-offset callbacks while a moving ruler enters precision mode."""
from pathlib import Path
import json
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE = "com.sgym.regression.ruler-hold"

def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)

devices = json.loads(run('xcrun', 'simctl', 'list', 'devices', 'booted', '--json', capture_output=True).stdout)
device = next(d['udid'] for group in devices['devices'].values() for d in group if d['name'].startswith('iPhone'))
source = (ROOT / 'ios-legacy/SGym/Components/FitnessRuler/FitnessValueRuler.swift').read_text()
unit = source[source.index('enum FitnessRulerUnit'):source.index('struct FitnessValueRuler:')]
native = source[source.index('final class FitnessValueRulerView:'):]
native = native.replace('private let scrollView = UIScrollView()', 'private let scrollView = ReplayScrollView()')
fixture = 'import SwiftUI\nimport UIKit\nimport Symbols\nimport AudioToolbox\n' + unit + native + r'''
private final class ReplayPan: UIPanGestureRecognizer {
    private var replayTranslation = CGPoint.zero
    override func translation(in view: UIView?) -> CGPoint { replayTranslation }
    override func setTranslation(_ translation: CGPoint, in view: UIView?) { replayTranslation = translation }
}
private final class ReplayScrollView: UIScrollView {
    private let replayPan = ReplayPan()
    override var panGestureRecognizer: UIPanGestureRecognizer { replayPan }
    var replayTracking = false
    override var isTracking: Bool { replayTracking }
}
private final class ReplayHold: UILongPressGestureRecognizer {
    var replayState: UIGestureRecognizer.State = .began
    override var state: UIGestureRecognizer.State {
        get { replayState }
        set { replayState = newValue }
    }
}
extension FitnessValueRulerView {
    func checkHold() -> [String] {
        var failures: [String] = []
        frame = CGRect(x: 0, y: 0, width: 370, height: 78)
        layoutIfNeeded()
        setValue(unit == .pounds ? 100 : 10)
        scrollView.replayTracking = true
        scrollViewWillBeginDragging(scrollView)
        let heldValue: CGFloat = unit == .pounds ? 135 : 18
        scrollView.contentOffset.x = offset(for: heldValue)
        scrollView.panGestureRecognizer.setTranslation(CGPoint(x: -35, y: 0), in: scrollView)
        holdChanged(ReplayHold())
        // Finish the actual scale animation deterministically.
        scaleStart = CACurrentMediaTime() - 1
        animateInk()
        if abs(liveValue - heldValue) > 0.01 {
            failures.append("hold expanded at \(liveValue), instead of current value \(heldValue)")
        }
        // UIKit's existing pan continues from its pre-zoom coordinate system.
        // With an unmoved finger, this callback must not rewind the selection.
        scrollView.contentOffset.x = (heldValue - CGFloat(minimum)) * unit.defaultSpacing
        if abs(liveValue - heldValue) > 0.01 {
            failures.append("ongoing pan rewound detailed ruler from \(heldValue) to \(liveValue)")
        }
        // A further 40pt drag should now move half a unit at the detailed scale.
        scrollView.panGestureRecognizer.setTranslation(CGPoint(x: -75, y: 0), in: scrollView)
        scrollView.contentOffset.x += 40
        if abs(liveValue - (heldValue + 0.5)) > 0.01 {
            failures.append("detailed drag landed at \(liveValue), expected \(heldValue + 0.5)")
        }
        var momentumTarget = CGPoint(x: 400, y: 0)
        scrollViewWillEndDragging(scrollView, withVelocity: CGPoint(x: 2, y: 0), targetContentOffset: &momentumTarget)
        let snapped = ((heldValue + 0.5) / CGFloat(unit.step(expanded: true))).rounded()
            * CGFloat(unit.step(expanded: true))
        if abs(momentumTarget.x - offset(for: snapped)) > 0.1 {
            failures.append("release uses a momentum target from before zooming")
        }
        scrollView.replayTracking = false
        finishInteraction()
        scaleStart = CACurrentMediaTime() - 1
        animateInk()
        if abs(liveValue - (heldValue + 0.5)) > 0.025 {
            failures.append("release lost precise value: \(liveValue)")
        }
        return failures
    }
}
@main struct HoldRegression: App {
    var body: some Scene {
        WindowGroup { Text("Hold regression").onAppear {
            let failures = [FitnessRulerUnit.pounds, .reps].flatMap { FitnessValueRulerView(unit: $0).checkHold() }
            if failures.isEmpty { print("PASS: hold preserves current ruler position and subsequent precise dragging") }
            else { failures.forEach { print("FAIL: \($0)") } }
            fflush(stdout)
            exit(failures.isEmpty ? 0 : 1)
        } }
    }
}
'''
with tempfile.TemporaryDirectory(prefix='sgym-ruler-hold-') as directory:
    directory = Path(directory)
    swift = directory / 'Hold.swift'
    swift.write_text(fixture)
    app = directory / 'Hold.app'
    app.mkdir()
    with (app / 'Info.plist').open('wb') as output:
        plistlib.dump({'CFBundleIdentifier': BUNDLE, 'CFBundleExecutable': 'Hold', 'CFBundleName': 'Hold', 'CFBundleVersion': '1', 'CFBundleShortVersionString': '1', 'CFBundlePackageType': 'APPL', 'UILaunchScreen': {}}, output)
    sdk = run('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path', capture_output=True).stdout.strip()
    run('xcrun', '--sdk', 'iphonesimulator', 'swiftc', '-parse-as-library', '-sdk', sdk, '-target', f'{platform.machine()}-apple-ios26.0-simulator', str(swift), '-o', str(app / 'Hold'))
    run('codesign', '--sign', '-', str(app), capture_output=True)
    run('xcrun', 'simctl', 'install', device, str(app))
    try:
        result = subprocess.run(['xcrun', 'simctl', 'launch', '--console', device, BUNDLE], text=True, capture_output=True, timeout=30)
        verdict = [line for line in result.stdout.splitlines() if line.startswith(('PASS:', 'FAIL:'))]
        print('\n'.join(verdict) if verdict else result.stdout + result.stderr)
        if not verdict or any(line.startswith('FAIL:') for line in verdict):
            raise SystemExit(1)
    finally:
        run('xcrun', 'simctl', 'uninstall', device, BUNDLE)
