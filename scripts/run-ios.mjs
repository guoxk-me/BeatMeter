import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const project = fileURLToPath(new URL('../ios/BeatMeter.xcodeproj', import.meta.url));
const derived = fileURLToPath(new URL('../ios/build', import.meta.url));
const run = (tool, args) => execFileSync(tool, args, { stdio: 'inherit' });

// AI modified: use the selected Xcode's simulator and run the Swift target directly.
const devices = JSON.parse(execFileSync('xcrun', ['simctl', 'list', 'devices', 'available', '--json']));
const simulators = Object.entries(devices.devices)
  .filter(([runtime]) => Number(runtime.match(/\.iOS-(\d+)/)?.[1]) >= 16)
  .sort(([left], [right]) => right.localeCompare(left, 'en', { numeric: true }))
  .flatMap(([, available]) => available);
const simulator = simulators.find(device => device.state === 'Booted')
  ?? simulators.find(device => device.deviceTypeIdentifier.includes('iPhone'))
  ?? simulators[0];
if (!simulator) throw new Error('Create an iOS 16 or later simulator in Xcode.');
const udid = simulator.udid;
run('xcrun', ['simctl', 'bootstatus', udid, '-b']);
run('xcodebuild', ['-project', project, '-scheme', 'BeatMeter', '-configuration', 'Debug',
  '-destination', 'id=' + udid, '-derivedDataPath', derived, 'build']);
run('xcrun', ['simctl', 'install', udid, derived + '/Build/Products/Debug-iphonesimulator/BeatMeter.app']);
run('open', ['-a', 'Simulator']);
run('xcrun', ['simctl', 'launch', udid, 'com.beatmeter.app']);
