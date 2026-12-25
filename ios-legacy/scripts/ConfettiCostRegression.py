"""Measure the production confetti in an isolated, optimized simulator app.

python3 ios-legacy/scripts/ConfettiCostRegression.py [--baseline REF]
CPU is app-process CPU, not render-server/GPU cost or physical-device FPS.
"""
from pathlib import Path
import argparse
import platform
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--baseline', help='Git revision containing the original confetti')
args = parser.parse_args()
bundle = 'com.sgym.regression.confetti-cost'
with tempfile.TemporaryDirectory(prefix='sgym-confetti-cost-') as directory:
    directory = Path(directory)
    source = ROOT / 'ios-legacy/SGym/Components/DynamicToast/DynamicIslandConfetti.swift'
    if args.baseline:
        baseline = subprocess.check_output(['git', 'show', f'{args.baseline}:ios-legacy/SGym/Components/DynamicToast/DynamicIslandConfetti.swift'], cwd=ROOT, text=True)
        source = directory / 'DynamicIslandConfetti.swift'
        source.write_text(baseline)
    app = directory / 'ConfettiCost.app'
    app.mkdir()
    with (app / 'Info.plist').open('wb') as output:
        plistlib.dump({'CFBundleIdentifier': bundle, 'CFBundleExecutable': 'ConfettiCost', 'CFBundleName': 'ConfettiCost', 'CFBundleVersion': '1', 'CFBundleShortVersionString': '1', 'CFBundlePackageType': 'APPL', 'UILaunchScreen': {}}, output)
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()
    subprocess.run(['xcrun', '--sdk', 'iphonesimulator', 'swiftc', '-O', '-parse-as-library', '-sdk', sdk, '-target', f'{platform.machine()}-apple-ios26.0-simulator', *(['-D', 'BASELINE_CONFETTI'] if args.baseline else []), str(source), str(ROOT / 'ios-legacy/scripts/ConfettiCostFixture.swift'), '-o', str(app / 'ConfettiCost')], check=True)
    subprocess.run(['codesign', '--sign', '-', str(app)], check=True, capture_output=True)
    subprocess.run(['xcrun', 'simctl', 'install', 'booted', str(app)], check=True)
    try:
        for _ in range(3):
            result = subprocess.run(['xcrun', 'simctl', 'launch', '--console', 'booted', bundle], capture_output=True, text=True, timeout=30, check=True)
            measurements = [line for line in result.stdout.splitlines() if line.startswith('MEASURE')]
            if not measurements or 'FAIL:' in result.stdout or (not args.baseline and 'PASS:' not in result.stdout):
                raise RuntimeError(result.stdout + result.stderr)
            print('\n'.join(line for line in result.stdout.splitlines() if line.startswith(('MEASURE', 'PASS:'))), flush=True)
    finally:
        subprocess.run(['xcrun', 'simctl', 'uninstall', 'booted', bundle], check=True)
