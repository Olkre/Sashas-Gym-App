"""Replay production session geometry/tap handlers and count SwiftUI root updates.

The surrounding workout is doubled. State declarations, the button geometry
observer, and outside-tap handling are extracted from the production views.
--baseline compiles Git HEAD without changing the checkout.
"""
from pathlib import Path
import json
import platform
import plistlib
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE = "com.sgym.regression.session-interaction"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def source(path):
    if "--baseline" in sys.argv:
        return run("git", "show", f"HEAD:{path}", cwd=ROOT, capture_output=True).stdout
    return (ROOT / path).read_text()


def block(text, opening):
    start = text.index(opening)
    brace = text.index("{", start)
    depth = 1
    end = brace + 1
    while depth:
        depth += (text[end] == "{") - (text[end] == "}")
        end += 1
    return text[start:end]


view = source("ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift")
strip = source("ios-legacy/SGym/Features/CurrentSession/Views/WorkoutSessionControlStrip.swift")
state = "\n".join(line for line in view.splitlines() if re.search(r"@State private var end(ButtonFrame|Confirmation)", line))
geometry = block(strip, ".onGeometryChange(for: CGRect.self)")
geometry_end = strip.index(geometry) + len(geometry)
geometry += " " + block(strip[geometry_end:], "action:")
tap = block(view, ".onEnded { value in")
summary_reset = block(view, ".onChange(of: summary?.id)")
# Use the exact production callback, including whether it writes root @State.
callback = ""
if "onEndButtonFrameChange:" in view:
    callback = block(view, "onEndButtonFrameChange:").split(":", 1)[1]
    geometry = geometry.replace("onEndButtonFrameChange(frame)", "(" + callback + ")(frame)")
    confirmation = "Text(String(endConfirmationResetToken))"
    alias = ""
    confirm_action = ""
else:
    assert "confirmation: endConfirmation" in view
    assert "@ObservationIgnored var buttonFrame" in source("ios-legacy/SGym/Features/CurrentSession/Models/SessionEndConfirmation.swift")
    alias = "let confirmation = endConfirmation"
    confirmation = "ConfirmationLabel(confirmation: endConfirmation)"
    confirm_action = "probe.confirm = { endConfirmation.isConfirming = true }; probe.isConfirming = { endConfirmation.isConfirming }"

fixture = r'''
import SwiftUI
import UIKit
import Observation
final class UpdateProbe {
    var bodyCount = 0
    var outsideTap: (() -> Void)?
    var confirm: (() -> Void)?
    var isConfirming: (() -> Bool)?
    var summaryClosed: (() -> Void)?
}
final class ObservationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
struct TapLocation { let location = CGPoint(x: -100, y: -100) }
struct ConfirmationLabel: View {
    let confirmation: SessionEndConfirmation
    var body: some View { Text(confirmation.isConfirming ? "Confirm" : "End Session") }
}
struct SessionScrollFixture: View {
    STATE
    let probe: UpdateProbe
    var body: some View {
        let _ = { probe.bodyCount += 1 }()
        ALIAS
        let _ = { CONFIRM_ACTION }()
        let _ = { probe.summaryClosed = {
            let oldID: Int? = 1
            let newID: Int? = nil
            SUMMARY_RESET
        } }()
        let _ = { probe.outsideTap = {
            let value = TapLocation()
            TAP
        } }()
        ScrollView {
            VStack {
                CONFIRMATION
                    .frame(height: 65)
                    GEOMETRY
                Color.gray.frame(height: 3000)
            }
        }
        .coordinateSpace(name: "session-scroll")
    }
}
@main final class RegressionApp: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Regression", sessionRole: session.role)
        config.delegateClass = RegressionScene.self
        return config
    }
}
final class RegressionScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let probe = UpdateProbe()
        let host = UIHostingController(rootView: SessionScrollFixture(probe: probe))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        self.window = window
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard let scroll = descendants(host.view).compactMap({ $0 as? UIScrollView }).first else {
                finish(["session scroll view did not mount"])
            }
            let beforeScroll = probe.bodyCount
            for step in 1...24 {
                scroll.setContentOffset(CGPoint(x: 0, y: step * 8), animated: false)
                try? await Task.sleep(for: .milliseconds(25))
            }
            let scrollUpdates = probe.bodyCount - beforeScroll
            let beforeTaps = probe.bodyCount
            for _ in 0..<12 {
                probe.outsideTap?()
                try? await Task.sleep(for: .milliseconds(25))
            }
            let tapUpdates = probe.bodyCount - beforeTaps
            var failures: [String] = []
            print("MEASURE: 24 scroll samples = \(scrollUpdates) root rebuilds; 12 ordinary taps = \(tapUpdates) root rebuilds")
            if scrollUpdates > 1 { failures.append("scrolling rebuilt the session root \(scrollUpdates) times") }
            if tapUpdates > 0 { failures.append("ordinary taps rebuilt the session root \(tapUpdates) times") }
            if let confirm = probe.confirm, let isConfirming = probe.isConfirming {
                let beforeConfirmation = probe.bodyCount
                confirm()
                try? await Task.sleep(for: .milliseconds(50))
                if !isConfirming() { failures.append("End Session did not arm confirmation") }
                probe.outsideTap?()
                try? await Task.sleep(for: .milliseconds(50))
                if isConfirming() { failures.append("outside tap did not cancel confirmation") }
                confirm()
                probe.summaryClosed?()
                try? await Task.sleep(for: .milliseconds(50))
                if isConfirming() { failures.append("returning from summary left confirmation armed") }
                if probe.bodyCount != beforeConfirmation { failures.append("confirmation rebuilt the workout root") }
            }
            let confirmation = SessionEndConfirmation()
            let observations = ObservationCounter()
            withObservationTracking { _ = confirmation.isConfirming } onChange: { observations.increment() }
            confirmation.buttonFrame = CGRect(x: 0, y: 0, width: 50, height: 50)
            if observations.value != 0 { failures.append("button geometry invalidated confirmation UI") }
            confirmation.isConfirming = true
            confirmation.cancel()
            if confirmation.isConfirming { failures.append("outside tap failed to cancel confirmation") }
            finish(failures)
        }
    }
    func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
    func finish(_ failures: [String]) -> Never {
        if failures.isEmpty { print("PASS: session scrolling and ordinary taps do not rebuild the workout root") }
        else { failures.forEach { print("FAIL: \($0)") } }
        fflush(stdout)
        exit(failures.isEmpty ? 0 : 1)
    }
}
'''
tap_body = tap[tap.index("\n") + 1:tap.rfind("}")]
summary_body = summary_reset[summary_reset.index("\n") + 1:summary_reset.rfind("}")]
for key, value in {"STATE": state, "ALIAS": alias, "TAP": tap_body,
                   "CONFIRM_ACTION": confirm_action, "SUMMARY_RESET": summary_body,
                   "CONFIRMATION": confirmation, "GEOMETRY": geometry}.items():
    fixture = fixture.replace(key, value)
devices = json.loads(run("xcrun", "simctl", "list", "devices", "booted", "--json", capture_output=True).stdout)
device = next(d["udid"] for group in devices["devices"].values() for d in group if d["name"].startswith("iPhone"))
sdk = run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path", capture_output=True).stdout.strip()
with tempfile.TemporaryDirectory(prefix="sgym-session-interaction-") as directory:
    directory = Path(directory)
    swift = directory / "Regression.swift"
    swift.write_text(fixture)
    app = directory / "SessionInteraction.app"
    app.mkdir()
    with (app / "Info.plist").open("wb") as output:
        plistlib.dump({"CFBundleIdentifier": BUNDLE, "CFBundleExecutable": "SessionInteraction", "CFBundleName": "SessionInteraction", "CFBundleVersion": "1", "CFBundleShortVersionString": "1", "CFBundlePackageType": "APPL", "UILaunchScreen": {}, "UIApplicationSceneManifest": {"UIApplicationSupportsMultipleScenes": False}}, output)
    run("xcrun", "--sdk", "iphonesimulator", "swiftc", "-parse-as-library", "-sdk", sdk,
        "-target", f"{platform.machine()}-apple-ios26.0-simulator", str(swift),
        str(ROOT / "ios-legacy/SGym/Features/CurrentSession/Models/SessionEndConfirmation.swift"),
        "-o", str(app / "SessionInteraction"))
    run("codesign", "--sign", "-", str(app), capture_output=True)
    run("xcrun", "simctl", "install", device, str(app))
    try:
        result = run("xcrun", "simctl", "launch", "--console", device, BUNDLE, capture_output=True, timeout=30)
        verdict = [line for line in result.stdout.splitlines() if line.startswith(("MEASURE:", "PASS:", "FAIL:"))]
        print("\n".join(verdict) if verdict else result.stdout + result.stderr)
        if not verdict or any(line.startswith("FAIL:") for line in verdict):
            raise SystemExit(1)
    finally:
        run("xcrun", "simctl", "uninstall", device, BUNDLE)
