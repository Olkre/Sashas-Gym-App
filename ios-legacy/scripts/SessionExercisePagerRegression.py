"""Compile the production UIKit pager; --simulator also runs its live harness.

The simulator harness checks native controller transitions, page identity,
environment forwarding, effect pausing and bounded preparation without a backend.
"""
from pathlib import Path
import argparse
import json
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'ios-legacy/SGym/Features/CurrentSession/Views/SessionExercisePager.swift'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--simulator', action='store_true')
args = parser.parse_args()


def run(*command, **kwargs):
    return subprocess.run(command, check=True, text=True, **kwargs)


sdk = run('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path', capture_output=True).stdout.strip()
compiler = ['xcrun', '--sdk', 'iphonesimulator', 'swiftc', '-parse-as-library', '-sdk', sdk,
            '-target', f'{platform.machine()}-apple-ios26.0-simulator']
if not args.simulator:
    run(*compiler, '-typecheck', str(SOURCE))
    print('PASS: production UIKit pager compiles (use --simulator for live interaction checks)')
    raise SystemExit(0)

devices = json.loads(run('xcrun', 'simctl', 'list', 'devices', 'booted', '--json', capture_output=True).stdout)
device = next((d['udid'] for group in devices['devices'].values() for d in group if d['name'].startswith('iPhone')), None)
if not device:
    raise SystemExit('A booted iPhone simulator is required.')
with tempfile.TemporaryDirectory(prefix='sgym-exercise-pager-') as directory:
    app = Path(directory) / 'Pager.app'
    app.mkdir()
    bundle = 'com.sgym.regression.exercise-pager'
    with (app / 'Info.plist').open('wb') as output:
        plistlib.dump({'CFBundleIdentifier': bundle, 'CFBundleExecutable': 'Pager', 'CFBundleName': 'Pager',
                      'CFBundleVersion': '1', 'CFBundleShortVersionString': '1', 'CFBundlePackageType': 'APPL',
                      'UILaunchScreen': {}, 'UIApplicationSceneManifest': {'UIApplicationSupportsMultipleScenes': False}}, output)
    run(*compiler, str(SOURCE), str(ROOT / 'ios-legacy/scripts/SessionExercisePagerFixture.swift'), '-o', str(app / 'Pager'))
    run('codesign', '--sign', '-', str(app), capture_output=True)
    run('xcrun', 'simctl', 'install', device, str(app))
    try:
        result = run('xcrun', 'simctl', 'launch', '--console', device, bundle, capture_output=True, timeout=30)
        verdict = [line for line in result.stdout.splitlines() if line.startswith(('PASS:', 'FAIL:'))]
        print('\n'.join(verdict) if verdict else result.stdout + result.stderr)
        if not verdict or any(line.startswith('FAIL:') for line in verdict):
            raise SystemExit(1)
    finally:
        run('xcrun', 'simctl', 'uninstall', device, bundle)
