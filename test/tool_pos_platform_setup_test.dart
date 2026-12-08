import 'package:flutter_test/flutter_test.dart';

import '../tool/apply_pos_platform_setup.dart';

void main() {
  const manifest = '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="x"></application>
</manifest>''';
  const plist = '''
<plist version="1.0">
<dict>
\t<key>CFBundleName</key>
\t<string>x</string>
</dict>
</plist>''';

  test('adds every Android entry once, before <application>', () {
    final once = patchAndroidManifest(manifest);
    expect(once, contains('android.permission.CAMERA'));
    expect(once, contains('BLUETOOTH_CONNECT'));
    expect(once.indexOf('CAMERA'), lessThan(once.indexOf('<application')));
    expect(patchAndroidManifest(once), once);
  });

  test('leaves an existing permission alone', () {
    final has = manifest.replaceFirst(
      '<application',
      '<uses-permission android:name="android.permission.INTERNET" />\n<application',
    );
    final out = patchAndroidManifest(has);
    expect('android.permission.INTERNET'.allMatches(out).length, 1);
  });

  test('adds the iOS usage descriptions once', () {
    final once = patchInfoPlist(plist);
    expect(once, contains('NSCameraUsageDescription'));
    expect(once, contains('NSLocalNetworkUsageDescription'));
    expect(patchInfoPlist(once), once);
    expect(once.trimRight(), endsWith('</plist>'));
  });
}
