// app_version_test.dart - Lumflux Swift 1.2.0 (1.1.0 MA-5): the version in pubspec.yaml (which
// becomes the Android versionName / versionCode) and the one written in code (lib/app_version.dart,
// shown in Settings -> About and at the top of every shared log) must agree; the About line is the
// text of contract C-0.

import 'dart:io';

import 'package:ble_mesh_app/app_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pubspec version = kAppVersion + kAppBuild', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$', multiLine: true).firstMatch(pubspec);
    expect(m, isNotNull, reason: 'pubspec.yaml has no "version: x.y.z+n" line');
    expect(m!.group(1), kAppVersion);
    expect(int.parse(m.group(2)!), kAppBuild);
  });

  test('version 1.10.0 build 12 (contract C-0; Keetronics\' 1.7.0+9 changes + 1.9.0)', () {
    expect(kAppName, 'Lumflux Swift');
    expect(kAppVersion, '1.10.0');
    expect(kAppBuild, 12);
  });

  test('About line is the C-0 text and names this version', () {
    expect(kAppAbout,
        'Lumflux Swift 1.10.0 (build 12) - mesh layout 1 - for TPF01-ESP-PANEL 0.6.0 and later (room link and identify: '
        '0.8.0; KTH key card and corridor lock: 0.9.0; master lights and door wait: 0.9.3; the master\'s hold and the '
        'site fixes: 0.9.4), TRF02-ESP-INPUT 0.1.0 (input node protocol 1) and TRF02-ESP-IO 0.2.0 and later (AD IO '
        'Module: identify, rules on digital inputs; room link, two-way switch, door and balcony: 0.4.0)');
    expect(kAppAbout, startsWith('$kAppName $kAppVersion (build $kAppBuild)'));
  });

  test('the Android launcher label is the app name', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:label="$kAppName"'));
  });
}
