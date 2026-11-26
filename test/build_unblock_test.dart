// Lumflux Swift 1.1.0 - build-unblock checks (work package MA-1, V0.6.0 design 4.2 and 5.5 step 1).
//
// These tests only read project files: no plugin, no platform channel, no Hive box. They run
// on any host with `flutter test` and guard the defects that kept Keetronics' 1.0.0 source
// from compiling or from using the vendored plugin:
//  - nordic_nrf_mesh must be a direct *path* dependency on vendor/nordic_nrf_mesh. The old
//    column-0 entry was an ignored top-level key, so pub fetched the hosted 0.13.0 without
//    our additions;
//  - the Gradle root must define :mesh at the vendored library, because the plugin's
//    android/build.gradle depends on project(':mesh');
//  - every import under lib/ must point at an existing file (the missing
//    scene_activation_service.dart stopped compilation);
//  - iOS needs its usage strings, or the system kills the app on first Bluetooth use.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Reads a project file; paths are relative to the package root (the `flutter test` cwd).
String _read(String relativePath) => File(relativePath).readAsStringSync();

/// Removes a trailing YAML comment (a '#' at the line start or after a blank, outside quotes).
String _stripComment(String line) {
  String? quote;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (quote != null) {
      if (c == quote) quote = null;
    } else if (c == '"' || c == "'") {
      quote = c;
    } else if (c == '#' && (i == 0 || line[i - 1] == ' ' || line[i - 1] == '\t')) {
      return line.substring(0, i);
    }
  }
  return line;
}

String _unquote(String s) {
  final doubleQuoted = s.startsWith('"') && s.endsWith('"');
  final singleQuoted = s.startsWith("'") && s.endsWith("'");
  if (s.length >= 2 && (doubleQuoted || singleQuoted)) {
    return s.substring(1, s.length - 1);
  }
  return s;
}

/// A small reader for the block-mapping YAML that pubspec.yaml and pubspec.lock use.
/// Nested mappings become maps, scalars become strings; list items are skipped (not needed
/// here). Deliberately tiny so the test needs no extra dev dependency.
Map<String, Object?> _parseBlockYaml(String text) {
  final root = <String, Object?>{};
  final stack = <(int, Map<String, Object?>)>[(-1, root)];
  for (final raw in const LineSplitter().convert(text)) {
    final line = _stripComment(raw).trimRight();
    if (line.trim().isEmpty) continue;
    final indent = line.length - line.trimLeft().length;
    final body = line.trim();
    while (stack.last.$1 >= indent) {
      stack.removeLast();
    }
    if (body.startsWith('- ')) continue;
    final colon = body.indexOf(':');
    if (colon <= 0) continue;
    final key = _unquote(body.substring(0, colon).trim());
    final value = body.substring(colon + 1).trim();
    final parent = stack.last.$2;
    if (value.isEmpty) {
      final child = <String, Object?>{};
      parent[key] = child;
      stack.add((indent, child));
    } else {
      parent[key] = _unquote(value);
    }
  }
  return root;
}

Map<String, Object?> _map(Object? v, String what) {
  expect(v, isA<Map<String, Object?>>(), reason: '$what must be a mapping');
  return v! as Map<String, Object?>;
}

/// Forward slashes, no doubled separators, so Windows and Linux paths compare equal.
String _slashes(String p) => p.replaceAll(RegExp(r'[\\/]+'), '/');

/// Canonical absolute path (junctions such as D:\K2M resolved) for comparisons.
String _canonical(FileSystemEntity e) {
  final p = e.resolveSymbolicLinksSync();
  return Platform.isWindows ? _slashes(p).toLowerCase() : _slashes(p);
}

const _vendoredPlugin = 'vendor/nordic_nrf_mesh';
const _meshLibrary = 'vendor/nordic_nrf_mesh/Android-nRF-Mesh-Library-1/mesh';

void main() {
  setUpAll(() {
    expect(File('pubspec.yaml').existsSync(), isTrue,
        reason: 'flutter test must run from the Mesh_Control_App package root');
  });

  group('pubspec.yaml (design 4.2)', () {
    late Map<String, Object?> pubspec;
    setUp(() => pubspec = _parseBlockYaml(_read('pubspec.yaml')));

    // 1.8.0 (L-93.7): the GreatWhite release; 1.9.0 (L-10): the site fixes; 1.10.0: Keetronics' 1.7.0+9 changes
    test('package name and version 1.10.0+12 (C-0)', () {
      expect(pubspec['name'], 'ble_mesh_app');
      expect(pubspec['version'], '1.10.0+12');
    });

    test('nordic_nrf_mesh is a direct path dependency on the vendored fork', () {
      final deps = _map(pubspec['dependencies'], 'dependencies');
      final plugin = _map(deps['nordic_nrf_mesh'], 'dependencies.nordic_nrf_mesh');
      expect(_slashes(plugin['path']! as String), './$_vendoredPlugin');

      // The 1.0.0 bug: a column-0 key is a top-level key, not a dependency.
      expect(pubspec.containsKey('nordic_nrf_mesh'), isFalse,
          reason: 'nordic_nrf_mesh at column 0 is ignored by pub');
      final overrides = _map(pubspec['dependency_overrides'], 'dependency_overrides');
      expect(overrides.containsKey('nordic_nrf_mesh'), isFalse,
          reason: 'the plugin is a direct dependency, not an override');

      // The path really holds the plugin.
      final pluginPubspec = _parseBlockYaml(_read('$_vendoredPlugin/pubspec.yaml'));
      expect(pluginPubspec['name'], 'nordic_nrf_mesh');
    });

    test('the check above catches the 1.0.0 layout (column-0 key, hosted constraint)', () {
      const v100 = 'dependencies:\n'
          '  nordic_nrf_mesh: ^0.13.0\n'
          'dependency_overrides:\n'
          '  reactive_ble_mobile:\n'
          '    path: ./vendor/reactive_ble_mobile\n'
          'nordic_nrf_mesh:\n'
          '    path: ./vendor/nordic_nrf_mesh\n';
      final old = _parseBlockYaml(v100);
      expect(_map(old['dependencies'], 'dependencies')['nordic_nrf_mesh'], '^0.13.0');
      expect(old.containsKey('nordic_nrf_mesh'), isTrue);
      expect(_map(old['dependency_overrides'], 'dependency_overrides').containsKey('nordic_nrf_mesh'), isFalse);
    });

    test('reactive_ble_mobile stays a vendored override', () {
      final overrides = _map(pubspec['dependency_overrides'], 'dependency_overrides');
      final ble = _map(overrides['reactive_ble_mobile'], 'dependency_overrides.reactive_ble_mobile');
      expect(_slashes(ble['path']! as String), './vendor/reactive_ble_mobile');
      expect(File('vendor/reactive_ble_mobile/pubspec.yaml').existsSync(), isTrue);
    });

    test('fake_async is a dev dependency and the stale nrf_mesh_flutter note is gone', () {
      final dev = _map(pubspec['dev_dependencies'], 'dev_dependencies');
      expect(dev.containsKey('fake_async'), isTrue);
      expect(_read('pubspec.yaml').contains('nrf_mesh_flutter'), isFalse);
    });
  });

  group('resolution (design 5.5 step 1)', () {
    test('pubspec.lock resolves nordic_nrf_mesh from path, as a direct dependency', () {
      final lock = _parseBlockYaml(_read('pubspec.lock'));
      final packages = _map(lock['packages'], 'packages');
      final plugin = _map(packages['nordic_nrf_mesh'], 'packages.nordic_nrf_mesh');
      expect(plugin['source'], 'path');
      expect(plugin['dependency'], 'direct main');
      final description = _map(plugin['description'], 'packages.nordic_nrf_mesh.description');
      expect(_slashes(description['path']! as String), endsWith(_vendoredPlugin));
    });

    test('package:nordic_nrf_mesh points at the vendored copy', () {
      final configFile = File('.dart_tool/package_config.json');
      expect(configFile.existsSync(), isTrue, reason: 'run flutter pub get first');
      final config = jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
      final entry = (config['packages'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .singleWhere((p) => p['name'] == 'nordic_nrf_mesh');
      final rootUri = configFile.absolute.uri.resolve(entry['rootUri'] as String);
      expect(_canonical(Directory.fromUri(rootUri)), _canonical(Directory(_vendoredPlugin)));
    });
  });

  group('Android Gradle root (design 4.2 item 3)', () {
    test('settings.gradle.kts includes :mesh from the vendored library', () {
      final settings = _read('android/settings.gradle.kts');
      expect(settings, contains('include(":mesh")'));
      final dir = RegExp(r'project\(":mesh"\)\.projectDir\s*=\s*file\("([^"]+)"\)').firstMatch(settings);
      expect(dir, isNotNull, reason: ':mesh needs a fixed projectDir');
      expect(_slashes(dir!.group(1)!), '../$_meshLibrary');

      // The path is relative to android/; it must hold the library's Gradle module.
      final module = File('android/${dir.group(1)}/build.gradle');
      expect(module.existsSync(), isTrue, reason: '${module.path} is missing');
      expect(module.readAsStringSync(), contains("namespace 'no.nordicsemi.android.mesh'"));

      // The 1.0.0 lookup through .flutter-plugins-dependencies found the hosted copy.
      expect(settings.contains('.flutter-plugins-dependencies'), isFalse);
    });

    test("the plugin's Android module depends on project(':mesh')", () {
      expect(_read('$_vendoredPlugin/android/build.gradle'), contains("project(':mesh')"));
    });
  });

  group('Dart sources', () {
    test('scene_activation_service.dart is present (imported by the controller and scenes)', () {
      final f = File('lib/services/scene_activation_service.dart');
      expect(f.existsSync(), isTrue);
      expect(f.readAsStringSync(), contains('class SceneActivationService'));
    });

    test('every import, export and part under lib/ names an existing file', () {
      final directive = RegExp(r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''', multiLine: true);
      final missing = <String>[];
      final libDir = Directory('lib');
      for (final f in libDir.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        for (final m in directive.allMatches(f.readAsStringSync())) {
          final uri = m.group(1)!;
          File? target;
          if (uri.startsWith('package:ble_mesh_app/')) {
            target = File('lib/${uri.substring('package:ble_mesh_app/'.length)}');
          } else if (!uri.contains(':')) {
            target = File.fromUri(f.absolute.uri.resolve(uri));
          }
          if (target != null && !target.existsSync()) missing.add('${_slashes(f.path)} -> $uri');
        }
      }
      expect(missing, isEmpty, reason: 'unresolved imports would stop compilation');
    });
  });

  group('other build inputs', () {
    test('iOS Info.plist has the Bluetooth, location and photo usage strings', () {
      final plist = _read('ios/Runner/Info.plist');
      for (final key in const [
        'NSBluetoothAlwaysUsageDescription',
        'NSBluetoothPeripheralUsageDescription',
        'NSLocationWhenInUseUsageDescription',
        'NSPhotoLibraryUsageDescription',
      ]) {
        final m = RegExp('<key>$key</key>\\s*<string>([^<]*)</string>').firstMatch(plist);
        expect(m, isNotNull, reason: '$key missing');
        expect(m!.group(1)!.trim(), isNotEmpty, reason: '$key is empty');
      }
    });

    test('flutter analyze skips the vendored packages', () {
      // Their example app has no pub get and would fail `flutter analyze` in the app root.
      expect(_read('analysis_options.yaml'), matches(RegExp(r'^\s+- vendor/\*\*\s*$', multiLine: true)));
    });
  });
}
