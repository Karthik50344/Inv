# POS billing: platform setup

The `android/` and `ios/` folders were not part of the uploaded project, so
these changes could not be applied. Add them to your platform folders.

## Android

`android/app/src/main/AndroidManifest.xml`, inside `<manifest>`:

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-feature android:name="android.hardware.camera" android:required="false" />
<uses-feature android:name="android.hardware.camera.autofocus" android:required="false" />

<!-- Bluetooth thermal printers -->
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<uses-permission android:name="android.permission.BLUETOOTH_SCAN"
    android:usesPermissionFlags="neverForLocation" />

<!-- Network (Wi-Fi / LAN) printers -->
<uses-permission android:name="android.permission.INTERNET" />
```

`android:required="false"` keeps the app installable on devices without a
camera; the POS screen then offers manual / keyboard-scanner entry.

`BLUETOOTH_CONNECT` is a runtime permission on Android 12+. The Bluetooth
plugin asks for it; if it was refused, "Choose a paired printer" says so.

`minSdk` must be 24 or higher (already required by `flutter_secure_storage`).

## iOS

`ios/Runner/Info.plist`:

```xml
<key>NSCameraUsageDescription</key>
<string>The camera scans product barcodes and QR codes at the till.</string>
<key>NSBluetoothAlwaysUsageDescription</key>
<string>Bluetooth connects to your receipt printer.</string>
<key>NSLocalNetworkUsageDescription</key>
<string>Local network access sends receipts to your network printer.</string>
```

`ios/Podfile`: `platform :ios, '15.5'` (or newer; check the
`mobile_scanner` README for the exact minimum of the version `pub get`
picks).

## Printers: what works where

| Printer | Android | iOS |
|---|---|---|
| Network thermal (ESC/POS, port 9100) | yes | yes (needs the local-network permission) |
| Bluetooth thermal (paired, Bluetooth Classic) | yes | limited: only printers the plugin can reach on iOS (BLE) |
| System print dialog (PDF) | yes | yes (AirPrint) |
| Share receipt as PDF | yes | yes |

Direct USB thermal printing is not implemented; a USB printer works through
the system print dialog where Android / the OS supports it.
