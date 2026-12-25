"""Replay the demo's real gestures and record them.

python3 ios-legacy/scripts/RecordRulerInteraction.py [--scenario PATH] [--output PATH]
The throwaway Xcode project stays in /private/tmp; SGym.xcodeproj is unchanged.
"""
from pathlib import Path
from datetime import datetime
from zoneinfo import ZoneInfo
import argparse
import json
import plistlib
import signal
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
WORK = Path('/private/tmp/sgym-ruler-recording')
PROJECT = WORK / 'Recording.xcodeproj'
SOURCES = [
    'Components/FitnessRuler/FitnessValueRuler.swift',
    'Components/FitnessRuler/SetRulerPicker.swift',
    'Other/App/AppTheme.swift',
    'Components/WeightRuler/WeightRulerPicker.swift',
    'Components/RepsRuler/RepsRulerPicker.swift',
    'Components/WorkoutRows/KeyboardAccessory.swift',
    'Components/WorkoutRows/SelectAllTextField.swift',
    'Components/WorkoutRows/WorkoutHaptics.swift',
    'Other/Workout/PersonalRecordPolicy.swift',
    'Features/WeightRuler/WeightRulerPage.swift',
]


def append_verified_ending(output, result_bundle):
    # simctl can retain the last frame when the UI becomes static after deletion.
    # Use XCTest's actual post-removal screenshot for a two-second closing frame.
    attachments = WORK / (result_bundle.stem + '-attachments')
    subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', str(result_bundle),
                    '--output-path', str(attachments)], check=True, stdout=subprocess.DEVNULL)
    manifest = json.loads((attachments / 'manifest.json').read_text())
    ending = next(attachments / a['exportedFileName'] for test in manifest for a in test['attachments']
                  if a['suggestedHumanReadableName'].startswith('After set removal'))
    finalized = output.with_name(output.stem + '-finalized.mp4')
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', str(output), '-loop', '1', '-t', '2',
                    '-i', str(ending), '-filter_complex',
                    '[0:v]fps=60,format=yuv420p,setsar=1[a];[1:v]fps=60,format=yuv420p,setsar=1[b];'
                    '[a][b]concat=n=2:v=1:a=0[v]', '-map', '[v]', '-c:v', 'libx264',
                    '-preset', 'fast', '-crf', '18', '-movflags', '+faststart', str(finalized)], check=True)
    finalized.replace(output)


def generate_project(scenario):
    WORK.mkdir(parents=True, exist_ok=True)
    PROJECT.mkdir(exist_ok=True)
    preview = WORK / 'PreviewApp.swift'
    preview.write_text('import SwiftUI\nenum WorkoutField { enum Kind { case weight, reps, duration, effort } }\n'
                       '@main struct TimerPreviewApp: App { var body: some Scene { '
                       'WindowGroup { NavigationStack { WeightRulerPage() }.preferredColorScheme(.dark) } } }\n')
    settings = WORK / 'Scenario.swift'
    settings.write_text('enum RulerRecordingScenario {\n' + ''.join(
        f'    static let {key}: Double = {float(value)}\n' for key, value in scenario.items()) + '}\n')
    objects = {}

    def obj(isa, **values):
        key = f'{len(objects) + 1:024X}'
        objects[key] = {'isa': isa, **values}
        return key

    def source(path):
        return obj('PBXFileReference', lastKnownFileType='sourcecode.swift', path=str(path), sourceTree='<absolute>')

    app_files = [source(ROOT / 'ios-legacy/SGym' / path) for path in SOURCES]
    app_files += [source(path) for path in sorted((ROOT / 'ios-legacy/SGym/Components/DynamicToast').glob('*.swift'))]
    app_files += [source(preview)]
    test_files = [source(ROOT / 'ios-legacy/scripts/RulerRecordingUITests.swift'), source(settings)]
    app_product = obj('PBXFileReference', explicitFileType='wrapper.application', path='TimerPreview.app', sourceTree='BUILT_PRODUCTS_DIR')
    test_product = obj('PBXFileReference', explicitFileType='wrapper.cfbundle', path='RulerRecordingUITests.xctest', sourceTree='BUILT_PRODUCTS_DIR')
    products = obj('PBXGroup', children=[app_product, test_product], name='Products', sourceTree='<group>')
    group = obj('PBXGroup', children=app_files + test_files + [products], sourceTree='<group>')
    common = {'SDKROOT': 'iphoneos', 'IPHONEOS_DEPLOYMENT_TARGET': '26.0', 'SWIFT_VERSION': '5.0',
              'TARGETED_DEVICE_FAMILY': '1', 'CODE_SIGNING_ALLOWED': 'NO', 'GENERATE_INFOPLIST_FILE': 'YES',
              'SWIFT_OPTIMIZATION_LEVEL': '-Onone', 'ENABLE_TESTABILITY': 'YES'}

    def configurations(values):
        config = obj('XCBuildConfiguration', buildSettings={**common, **values}, name='Debug')
        return obj('XCConfigurationList', buildConfigurations=[config], defaultConfigurationIsVisible='0', defaultConfigurationName='Debug')

    def phases(files):
        return [obj('PBXSourcesBuildPhase', buildActionMask='2147483647', files=[obj('PBXBuildFile', fileRef=f) for f in files], runOnlyForDeploymentPostprocessing='0'),
                obj('PBXFrameworksBuildPhase', buildActionMask='2147483647', files=[], runOnlyForDeploymentPostprocessing='0'),
                obj('PBXResourcesBuildPhase', buildActionMask='2147483647', files=[], runOnlyForDeploymentPostprocessing='0')]

    app = obj('PBXNativeTarget', name='TimerPreview', productName='TimerPreview', productReference=app_product,
              productType='com.apple.product-type.application', buildPhases=phases(app_files), buildRules=[], dependencies=[],
              buildConfigurationList=configurations({'PRODUCT_BUNDLE_IDENTIFIER': 'com.sgym.timer-reference-preview',
                  'PRODUCT_NAME': '$(TARGET_NAME)', 'INFOPLIST_KEY_UILaunchScreen_Generation': 'YES',
                  'INFOPLIST_KEY_UIApplicationSceneManifest_Generation': 'YES'}))
    test = obj('PBXNativeTarget', name='RulerRecordingUITests', productName='RulerRecordingUITests', productReference=test_product,
               productType='com.apple.product-type.bundle.ui-testing', buildPhases=phases(test_files), buildRules=[], dependencies=[],
               buildConfigurationList=configurations({'PRODUCT_BUNDLE_IDENTIFIER': 'com.sgym.ruler-recording.uitests',
                   'PRODUCT_NAME': '$(TARGET_NAME)', 'TEST_TARGET_NAME': 'TimerPreview'}))
    project = obj('PBXProject', attributes={'LastUpgradeCheck': '2700', 'TargetAttributes': {test: {'TestTargetID': app}}},
                  buildConfigurationList=configurations({}), compatibilityVersion='Xcode 14.0', developmentRegion='en',
                  hasScannedForEncodings='0', knownRegions=['en', 'Base'], mainGroup=group, productRefGroup=products,
                  projectDirPath='', projectRoot='', targets=[app, test])
    proxy = obj('PBXContainerItemProxy', containerPortal=project, proxyType='1', remoteGlobalIDString=app, remoteInfo='TimerPreview')
    objects[test]['dependencies'] = [obj('PBXTargetDependency', target=app, targetProxy=proxy)]
    (PROJECT / 'project.pbxproj').write_bytes(plistlib.dumps(
        {'archiveVersion': '1', 'classes': {}, 'objectVersion': '56', 'objects': objects, 'rootObject': project}))

    def reference(key, name, product):
        return (f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{key}" '
                f'BuildableName="{product}" BlueprintName="{name}" ReferencedContainer="container:Recording.xcodeproj"/>')

    app_ref = reference(app, 'TimerPreview', 'TimerPreview.app')
    test_ref = reference(test, 'RulerRecordingUITests', 'RulerRecordingUITests.xctest')
    scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.7">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries>
<BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{app_ref}</BuildActionEntry>
<BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">{test_ref}</BuildActionEntry>
</BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
<Testables><TestableReference skipped="NO" parallelizable="NO">{test_ref}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Debug" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Debug" revealArchiveInOrganizer="YES"/>
</Scheme>'''
    schemes = PROJECT / 'xcshareddata/xcschemes'
    schemes.mkdir(parents=True, exist_ok=True)
    (schemes / 'Recording.xcscheme').write_text(scheme)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--scenario', type=Path, default=ROOT / 'ios-legacy/scripts/ruler-recording-scenario.json')
    parser.add_argument('--output', type=Path)
    parser.add_argument('--device')
    parser.add_argument('--build-only', action='store_true')
    args = parser.parse_args()
    if not args.build_only and not shutil.which('ffmpeg'):
        parser.error('Install ffmpeg to add the verified post-removal closing frame.')
    scenario = json.loads(args.scenario.read_text())
    if not (1 <= scenario['reps'] <= 50 and scenario['reps'] == int(scenario['reps'])
            and 0 <= scenario['coarseWeight'] <= 600 and scenario['coarseWeight'] == int(scenario['coarseWeight'])
            and 0 <= scenario['finalWeight'] <= 600 and scenario['finalWeight'] * 2 == int(scenario['finalWeight'] * 2)
            and scenario['precisionHoldSeconds'] >= 0.6):
        parser.error('Use whole reps/coarse weight, a half-pound final weight, and a hold of at least 0.6 seconds.')
    devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'booted', '--json'], text=True))
    device = args.device or next((d['udid'] for group in devices['devices'].values() for d in group if d['name'].startswith('iPhone')), None)
    if not device:
        parser.error('Boot an iPhone simulator first.')
    generate_project(scenario)
    build = ['xcodebuild', '-project', str(PROJECT), '-scheme', 'Recording', '-configuration', 'Debug',
             '-destination', f'platform=iOS Simulator,id={device}', '-derivedDataPath', str(WORK / 'Build'),
             '-jobs', '2', 'CODE_SIGNING_ALLOWED=NO']
    build_log = WORK / 'build.log'
    print(f'Building replay runner. Log: {build_log}', flush=True)
    with build_log.open('w') as log:
        result = subprocess.run(build + ['build-for-testing'], stdout=log, stderr=subprocess.STDOUT)
    if result.returncode:
        print(build_log.read_text()[-8000:], file=sys.stderr)
        return result.returncode
    if args.build_only:
        print('Replay runner built successfully.')
        return 0
    stamp = datetime.now(ZoneInfo('America/New_York')).strftime('%Y%m%d-%H%M%S')
    output = (args.output or Path.home() / 'Desktop' / f'SGym-ruler-scripted-{stamp}.mp4').resolve()
    if output.exists():
        parser.error(f'Output already exists: {output}; choose a new filename.')
    output.parent.mkdir(parents=True, exist_ok=True)
    recording = None
    recorder_log = WORK / 'recorder.log'
    ready = False
    completed = False
    result_bundle = WORK / f'Replay-{stamp}.xcresult'
    test = subprocess.Popen(build + ['test-without-building', '-parallel-testing-enabled', 'NO',
                            '-resultBundlePath', str(result_bundle)],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    try:
        with (WORK / 'replay.log').open('w') as log, recorder_log.open('w') as capture_log:
            for line in test.stdout:
                log.write(line)
                log.flush()
                if 'SGYM_RECORDING_READY' in line and not ready:
                    ready = True
                    recording = subprocess.Popen(['xcrun', 'simctl', 'io', device, 'recordVideo', '--codec=h264', str(output)],
                                                 stdout=capture_log, stderr=subprocess.STDOUT)
                    deadline = time.monotonic() + 5.5
                    while time.monotonic() < deadline:
                        if 'Recording started' in recorder_log.read_text():
                            print('Recording real gestures…', flush=True)
                            break
                        if recording.poll() is not None:
                            raise RuntimeError(recorder_log.read_text())
                        time.sleep(0.05)
                    else:
                        raise RuntimeError('Recorder did not start before the gesture sequence.')
                if 'SGYM_RECORDING_DONE' in line:
                    completed = True
                    if recording is not None and recording.poll() is None:
                        recording.send_signal(signal.SIGINT)
                        recording.wait(timeout=30)
                if 'error:' in line or 'failed' in line.lower():
                    print(line.rstrip(), flush=True)
                if "Test Case '-[RulerRecordingUITests." in line and 'failed' in line:
                    raise RuntimeError(f'Gesture replay failed. See {WORK / "replay.log"}')
            returncode = test.wait()
        if returncode or not ready or not completed:
            raise RuntimeError(f'Replay did not complete successfully. See {WORK / "replay.log"}')
    finally:
        if recording is not None and recording.poll() is None:
            recording.send_signal(signal.SIGINT)
            recording.wait(timeout=30)
        if test.poll() is None:
            test.terminate()
            try:
                test.wait(timeout=10)
            except subprocess.TimeoutExpired:
                test.kill()
                test.wait()
    append_verified_ending(output, result_bundle)
    print(f'Saved recording: {output}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
