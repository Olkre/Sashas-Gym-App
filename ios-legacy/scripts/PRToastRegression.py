"""Verify production PR toast/confetti on an iOS 26+ simulator.

python3 ios-legacy/scripts/PRToastRegression.py [--device SIMULATOR_UUID]
"""
from pathlib import Path
import argparse
import platform
import plistlib
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--device', default='booted')
args = parser.parse_args()
bundle = 'com.sgym.regression.pr-toast'
with tempfile.TemporaryDirectory(prefix='sgym-pr-toast-') as directory:
    app = Path(directory) / 'PRToastRegression.app'
    app.mkdir()
    with (app / 'Info.plist').open('wb') as output:
        plistlib.dump({'CFBundleIdentifier': bundle, 'CFBundleExecutable': 'PRToastRegression',
                      'CFBundleName': 'PRToastRegression', 'CFBundleVersion': '1',
                      'CFBundleShortVersionString': '1', 'CFBundlePackageType': 'APPL',
                      'UILaunchScreen': {}}, output)
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()
    sources = sorted((root / 'ios-legacy/SGym/Components/DynamicToast').glob('*.swift'))
    sources += [root / 'ios-legacy/SGym/Other/Workout/PersonalRecordPolicy.swift',
                root / 'ios-legacy/scripts/PRToastRegression.swift']
    subprocess.run(['xcrun', '--sdk', 'iphonesimulator', 'swiftc', '-parse-as-library',
                    '-sdk', sdk, '-target', f'{platform.machine()}-apple-ios26.0-simulator',
                    *map(str, sources), '-o', str(app / 'PRToastRegression')], check=True)
    subprocess.run(['codesign', '--sign', '-', str(app)], check=True, capture_output=True)
    subprocess.run(['xcrun', 'simctl', 'install', args.device, str(app)], check=True)
    try:
        result = subprocess.run(['xcrun', 'simctl', 'launch', '--console', args.device, bundle],
                                capture_output=True, text=True, timeout=30, check=True)
        if 'PASS:' not in result.stdout or 'FAIL:' in result.stdout:
            raise RuntimeError(result.stdout + result.stderr)
        print('\n'.join(line for line in result.stdout.splitlines() if line.startswith('PASS:')))
    finally:
        subprocess.run(['xcrun', 'simctl', 'uninstall', args.device, bundle], check=True)
