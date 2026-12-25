"""Build an isolated SGym simulator fixture with production views and synthetic data.

python3 ios-legacy/scripts/VisualHiccupsRegression.py [--baseline REF] [--keep]
--keep leaves the separate test app for manual scroll/gesture and Instruments checks.
"""
from pathlib import Path
from contextlib import nullcontext
import argparse
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BUNDLE = 'com.sgym.regression.visual-hiccups'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--baseline')
parser.add_argument('--keep', action='store_true')
parser.add_argument('--inspect-scroll', action='store_true')
parser.add_argument('--chart-loading', action='store_true')
parser.add_argument('--workdir', help='Reuse a disposable fixture build directory (outside the repository)')
args = parser.parse_args()
import json
devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'booted', '--json'], text=True))
device = next(d for group in devices['devices'].values() for d in group if d['name'].startswith('iPhone'))
device_name = device['name']
if args.workdir and Path(args.workdir).resolve().is_relative_to(ROOT):
    parser.error('--workdir must be outside the repository')
with (nullcontext(args.workdir) if args.workdir else tempfile.TemporaryDirectory(prefix='sgym-visual-fixture-')) as directory:
    directory = Path(directory)
    checkout = directory / 'ios-legacy'
    checkout.mkdir(parents=True, exist_ok=True)
    for folder in ['SGym', 'SashasGymWidgets', 'SashasGymShared', 'SGym.xcodeproj']:
        shutil.copytree(ROOT / 'ios-legacy' / folder, checkout / folder, dirs_exist_ok=True)
    if args.baseline:
        # Snapshot Swift sources from the selected revision, without touching the checkout.
        paths = subprocess.check_output(['git', 'ls-tree', '-r', '--name-only', args.baseline, 'ios-legacy/SGym'], cwd=ROOT, text=True).splitlines()
        for path in paths:
            if path.endswith('.swift'):
                (directory / path).write_bytes(subprocess.check_output(['git', 'show', f'{args.baseline}:{path}'], cwd=ROOT))
    fixture = (ROOT / 'ios-legacy/scripts/VisualHiccupsFixture.swift').read_text()
    if args.baseline and 'var isLoadingHistory' not in (checkout / 'SGym/Components/ProgressChart/ProgressChartView.swift').read_text():
        if args.chart_loading:
            parser.error('--chart-loading requires a revision with the loading handoff')
        # The session baseline predates this additive chart parameter.
        fixture = fixture.replace('showsControls: false,\n            isLoadingHistory: loading', 'showsControls: false')
    (checkout / 'SGym/SGymApp.swift').write_text(fixture)
    project = checkout / 'SGym.xcodeproj/project.pbxproj'
    project.write_text(project.read_text().replace('com.oleksandrkre.sashasgymconvex', BUNDLE))
    derived = directory / 'build'
    log = directory / 'build.log'
    with log.open('w') as output:
        result = subprocess.run(['xcodebuild', '-project', str(checkout / 'SGym.xcodeproj'), '-scheme', 'SGym', '-configuration', 'Debug', '-sdk', 'iphonesimulator', '-destination', 'platform=iOS Simulator,id=' + device['udid'], '-jobs', '4', '-derivedDataPath', str(derived), 'CODE_SIGNING_ALLOWED=NO', 'build'], stdout=output, stderr=subprocess.STDOUT)
    if result.returncode:
        print('\n'.join(line for line in log.read_text().splitlines() if 'error:' in line))
        raise SystemExit(result.returncode)
    app = derived / 'Build/Products/Debug-iphonesimulator/SGym.app'
    # Widgets and entitlements are not needed by this local fixture.
    shutil.rmtree(app / 'PlugIns', ignore_errors=True)
    subprocess.run(['codesign', '--sign', '-', '--force', str(app)], check=True, capture_output=True)
    subprocess.run(['xcrun', 'simctl', 'install', 'booted', str(app)], check=True)
    try:
        log = directory / 'launch.log'
        with log.open('w') as output:
            flags = ['--auto-start']
            if args.inspect_scroll:
                flags.append('--inspect-scroll')
            if args.chart_loading:
                flags.append('--chart-loading')
            marker = 'PASS:' if args.inspect_scroll or args.chart_loading else 'MEASURE'
            process = subprocess.Popen(['xcrun', 'simctl', 'launch', '--terminate-running-process', '--console', device['udid'], BUNDLE, *flags], stdout=output, stderr=subprocess.STDOUT)
            import time
            try:
                for _ in range(80):
                    time.sleep(0.25)
                    if marker in log.read_text():
                        break
                    if process.poll() is not None:
                        raise RuntimeError(log.read_text())
                else:
                    raise RuntimeError(log.read_text())
                print('\n'.join(line for line in log.read_text().splitlines() if line.startswith(('MEASURE', 'PASS', 'FAIL'))))
            finally:
                if process.poll() is None:
                    process.terminate()
                    process.wait(timeout=5)
        print('PASS: isolated production visual fixture built and validated')
    finally:
        if not args.keep:
            subprocess.run(['xcrun', 'simctl', 'uninstall', 'booted', BUNDLE], check=True)
