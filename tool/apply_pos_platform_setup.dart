// Adds the Android and iOS entries POS billing needs (camera, Bluetooth
// printers, local-network printers) to the platform folders.
//
//   dart run tool/apply_pos_platform_setup.dart [projectRoot]
//
// Safe to run again: an entry that is already there is not added twice.
// Files that do not exist (for example when `android/` was never generated)
// are skipped with a note; run `flutter create .` first in that case.
import 'dart:io';

const List<(String, String)> _androidEntries = [
  (
    'android.permission.CAMERA',
    '<uses-permission android:name="android.permission.CAMERA" />',
  ),
  (
    'android.hardware.camera"',
    '<uses-feature android:name="android.hardware.camera" android:required="false" />',
  ),
  (
    'android.hardware.camera.autofocus',
    '<uses-feature android:name="android.hardware.camera.autofocus" android:required="false" />',
  ),
  (
    'android.permission.BLUETOOTH"',
    '<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />',
  ),
  (
    'android.permission.BLUETOOTH_ADMIN',
    '<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />',
  ),
  (
    'android.permission.BLUETOOTH_CONNECT',
    '<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />',
  ),
  (
    'android.permission.BLUETOOTH_SCAN',
    '<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />',
  ),
  (
    'android.permission.INTERNET',
    '<uses-permission android:name="android.permission.INTERNET" />',
  ),
];

const List<(String, String)> _iosEntries = [
  (
    'NSCameraUsageDescription',
    'The camera scans product barcodes and QR codes at the till.',
  ),
  (
    'NSBluetoothAlwaysUsageDescription',
    'Bluetooth connects to your receipt printer.',
  ),
  (
    'NSLocalNetworkUsageDescription',
    'Local network access sends receipts to your network printer.',
  ),
];

/// [manifest] with every missing entry added before `<application`.
String patchAndroidManifest(String manifest) {
  final missing = [
    for (final (marker, line) in _androidEntries)
      if (!manifest.contains(marker)) line,
  ];
  if (missing.isEmpty) {
    return manifest;
  }
  final at = manifest.indexOf('<application');
  if (at < 0) {
    throw const FormatException('AndroidManifest.xml has no <application>.');
  }
  final block = '${missing.map((l) => '    $l').join('\n')}\n\n    ';
  return manifest.replaceRange(at, at, block);
}

/// [plist] with every missing usage description added before the last
/// `</dict>`.
String patchInfoPlist(String plist) {
  final missing = [
    for (final (key, text) in _iosEntries)
      if (!plist.contains('<key>$key</key>'))
        '\t<key>$key</key>\n\t<string>$text</string>\n',
  ];
  if (missing.isEmpty) {
    return plist;
  }
  final at = plist.lastIndexOf('</dict>');
  if (at < 0) {
    throw const FormatException('Info.plist has no closing </dict>.');
  }
  return plist.replaceRange(at, at, missing.join());
}

void main(List<String> args) {
  final root = args.isEmpty ? '.' : args.first;
  void patch(String path, String Function(String) change) {
    final file = File('$root/$path');
    if (!file.existsSync()) {
      stdout.writeln('skipped  $path (not found)');
      return;
    }
    final before = file.readAsStringSync();
    final after = change(before);
    if (after == before) {
      stdout.writeln('ok       $path (already set up)');
    } else {
      file.writeAsStringSync(after);
      stdout.writeln('updated  $path');
    }
  }

  patch('android/app/src/main/AndroidManifest.xml', patchAndroidManifest);
  patch('ios/Runner/Info.plist', patchInfoPlist);
  stdout.writeln(
    'Also check ios/Podfile: platform :ios, \'15.5\' (or newer) for the camera '
    'scanner, and android minSdk 24 or higher.',
  );
}
