"""Run the production UIKit set row, ruler and keyboard accessory in a simulator.

Checks native gesture settlement, keyboard values, callback ordering, read-only
editing and reuse across expansion. Uses no backend or product account.
"""
from pathlib import Path
import argparse
import json
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--screenshot', type=Path)
args = parser.parse_args()


def run(*command, **kwargs):
    return subprocess.run(command, check=True, text=True, **kwargs)


def declaration(source, marker):
    start = source.index(marker)
    opening = source.index('{', start)
    depth = 1
    for index in range(opening + 1, len(source)):
        depth += (source[index] == '{') - (source[index] == '}')
        if depth == 0:
            return source[start:index + 1]
    raise ValueError(marker)


devices = json.loads(run('xcrun', 'simctl', 'list', 'devices', 'booted', '--json', capture_output=True).stdout)
device = next((d['udid'] for group in devices['devices'].values() for d in group if d['name'].startswith('iPhone')), None)
if not device:
    raise SystemExit('A booted iPhone simulator is required.')
sdk = run('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path', capture_output=True).stdout.strip()
with tempfile.TemporaryDirectory(prefix='sgym-native-set-row-') as directory:
    directory = Path(directory)
    app = directory / 'Chart.app'
    app.mkdir()
    bundle = 'com.sgym.regression.native-set-row'
    with (app / 'Info.plist').open('wb') as output:
        plistlib.dump({'CFBundleIdentifier': bundle, 'CFBundleExecutable': 'Chart', 'CFBundleName': 'Chart',
                      'CFBundleVersion': '1', 'CFBundleShortVersionString': '1', 'CFBundlePackageType': 'APPL',
                      'UILaunchScreen': {}, 'UIApplicationSceneManifest': {'UIApplicationSupportsMultipleScenes': False}}, output)
    rows = (ROOT / 'ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsModels.swift').read_text()
    support = directory / 'Support.swift'
    support.write_text('import SwiftUI\nstruct WorkoutSet { var weight: String; var reps: String }\nenum WorkoutField { enum Kind { case weight, reps, duration, effort } }\n'
                       + declaration(rows, 'struct HistoricalSet:'))
    sources = [support] + [ROOT / path for path in [
        'ios-legacy/SGym/Components/FitnessRuler/FitnessValueRuler.swift',
        'ios-legacy/SGym/Components/FitnessRuler/NativeWorkoutRulerCard.swift',
        'ios-legacy/SGym/Components/FitnessRuler/NativeWorkoutSetRow.swift',
        'ios-legacy/SGym/Components/WorkoutRows/KeyboardAccessory.swift',
        'ios-legacy/SGym/Components/WorkoutRows/SelectAllTextField.swift',
        'ios-legacy/SGym/Components/WorkoutRows/WorkoutHaptics.swift',
        'ios-legacy/scripts/NativeWorkoutSetRowFixture.swift']]
    run('xcrun', '--sdk', 'iphonesimulator', 'swiftc', '-parse-as-library', '-sdk', sdk,
        '-target', f'{platform.machine()}-apple-ios26.0-simulator', *map(str, sources), '-o', str(app / 'Chart'))
    run('codesign', '--sign', '-', str(app), capture_output=True)
    run('xcrun', 'simctl', 'install', device, str(app))
    try:
        result = run('xcrun', 'simctl', 'launch', '--console', device, bundle, capture_output=True, timeout=30)
        verdict = [line for line in result.stdout.splitlines() if line.startswith(('PASS:', 'FAIL:'))]
        print('\n'.join(verdict) if verdict else result.stdout + result.stderr)
        if not verdict or any(line.startswith('FAIL:') for line in verdict):
            raise SystemExit(1)
        if args.screenshot:
            # Fixture exports its own rendered window before exiting.
            container = run('xcrun', 'simctl', 'get_app_container', device, bundle, 'data', capture_output=True).stdout.strip()
            args.screenshot.parent.mkdir(parents=True, exist_ok=True)
            args.screenshot.write_bytes((Path(container) / 'Documents/rows.png').read_bytes())
    finally:
        run('xcrun', 'simctl', 'uninstall', device, bundle)
