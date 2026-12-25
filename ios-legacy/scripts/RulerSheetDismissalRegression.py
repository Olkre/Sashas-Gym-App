"""Run the native sheet/ruler arbitration and reopen fixture on a booted simulator."""
from pathlib import Path
import platform
import plistlib
import subprocess
import tempfile
import time

root = Path(__file__).resolve().parents[2]
bundle = 'com.sgym.regression.ruler-sheet'
with tempfile.TemporaryDirectory(prefix='sgym-ruler-sheet-') as directory:
    app = Path(directory) / 'RulerSheet.app'
    app.mkdir()
    with (app / 'Info.plist').open('wb') as output:
        plistlib.dump({'CFBundleIdentifier': bundle, 'CFBundleExecutable': 'RulerSheet', 'CFBundleName': 'RulerSheet', 'CFBundleVersion': '1', 'CFBundleShortVersionString': '1', 'CFBundlePackageType': 'APPL', 'UILaunchScreen': {}}, output)
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()
    sources = ['ios-legacy/SGym/Components/FitnessRuler/FitnessValueRuler.swift', 'ios-legacy/SGym/Components/WorkoutRows/KeyboardAccessory.swift', 'ios-legacy/SGym/Components/WorkoutRows/SelectAllTextField.swift', 'ios-legacy/SGym/Features/CurrentSession/Views/NativeSessionExerciseSheet.swift', 'ios-legacy/scripts/RulerSheetDismissalRegression.swift']
    subprocess.run(['xcrun', '--sdk', 'iphonesimulator', 'swiftc', '-parse-as-library', '-sdk', sdk, '-target', f'{platform.machine()}-apple-ios26.0-simulator', *[str(root / path) for path in sources], '-o', str(app / 'RulerSheet')], check=True)
    subprocess.run(['codesign', '--sign', '-', str(app)], check=True, capture_output=True)
    subprocess.run(['xcrun', 'simctl', 'install', 'booted', str(app)], check=True)
    try:
        subprocess.run(['xcrun', 'simctl', 'launch', 'booted', bundle], check=True)
        container = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', 'booted', bundle, 'data'], text=True).strip())
        result = container / 'Documents/result.txt'
        for _ in range(100):
            if result.exists():
                break
            time.sleep(0.1)
        verdict = result.read_text()
        print(verdict)
        if verdict != 'PASS':
            raise SystemExit(1)
    finally:
        subprocess.run(['xcrun', 'simctl', 'uninstall', 'booted', bundle], check=True)
