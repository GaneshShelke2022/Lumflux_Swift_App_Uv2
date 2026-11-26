// kipl_test_support.dart - Lumflux Swift 1.1.0 (V0.6.0): helpers shared by the kipl_* tests.
//
// - hexBytes(): "e5 02 | 01 02" -> [0xE5, 0x02, 0x01, 0x02];
// - ContractFixture: one test/fixtures/contract_fixtures/<program>.txt (design C-14), lines
//   "<label> <hex bytes or value>", '#' comments and blank lines ignored. Labels ending in "_hash"
//   are values (8 hex digits, optional 0x); every other label is a byte string.
// - encodeCompositionPage0(): the Composition Data page 0 bytes a KIPL node sends (C-6.3), for
//   synthetic layouts the design has no golden for.

import 'dart:io';

import 'package:ble_mesh_app/mesh/kipl_contract.dart';

/// Bytes of a hex string; spaces, '|' and ',' separate nothing and are skipped.
List<int> hexBytes(String text) {
  final clean = text.replaceAll(RegExp(r'[\s|,]'), '');
  if (clean.length.isOdd) throw FormatException('odd number of hex digits', text);
  return [for (var i = 0; i < clean.length; i += 2) int.parse(clean.substring(i, i + 2), radix: 16)];
}

/// One contract-fixture file.
class ContractFixture {
  ContractFixture(this.name, this.items);

  /// File name without ".txt", e.g. "bench_mesh4".
  final String name;

  /// label -> the text after the label.
  final Map<String, String> items;

  bool has(String label) => items.containsKey(label);

  List<int> bytes(String label) {
    final text = items[label];
    if (text == null) throw StateError('$name: no "$label"');
    return hexBytes(text);
  }

  int value(String label) {
    final text = items[label];
    if (text == null) throw StateError('$name: no "$label"');
    final t = text.trim().toLowerCase();
    return int.parse(t.startsWith('0x') ? t.substring(2) : t, radix: 16);
  }

  /// Labels `map_page<k>_<suffix>` in page order.
  List<String> mapPageLabels(String suffix) {
    final re = RegExp('^map_page(\\d+)_$suffix\$');
    final found = <int, String>{};
    for (final label in items.keys) {
      final m = re.firstMatch(label);
      if (m != null) found[int.parse(m.group(1)!)] = label;
    }
    final pages = found.keys.toList()..sort();
    return [for (final p in pages) found[p]!];
  }

  static ContractFixture parse(String name, String text) {
    final items = <String, String>{};
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final space = line.indexOf(RegExp(r'\s'));
      if (space < 0) {
        items[line] = '';
      } else {
        items[line.substring(0, space)] = line.substring(space + 1).trim();
      }
    }
    return ContractFixture(name, items);
  }
}

/// Folder of the contract-fixture copies (relative to the package root, where flutter test runs).
const String kContractFixtureDir = 'test/fixtures/contract_fixtures';

/// Every contract fixture, sorted by name.
List<ContractFixture> loadContractFixtures() {
  final dir = Directory(kContractFixtureDir);
  final files = dir.listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.txt')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return [
    for (final f in files)
      ContractFixture.parse(f.uri.pathSegments.last.replaceAll(RegExp(r'\.txt$', caseSensitive: false), ''),
          f.readAsStringSync()),
  ];
}

/// One device element for [encodeCompositionPage0]: its Location and whether it has a Level server.
class TestDeviceElement {
  const TestDeviceElement(this.location, {this.level = false});
  final int location;
  final bool level;
}

/// Composition Data page 0 of a KIPL layout-1 node (C-6.3): header, element 0 (Config, Health,
/// vendor DP model), then one element per device with Generic OnOff [+ Level]. Element 0 is that of a V0.6.x
/// panel: a V0.7.0 panel also has the Scene Server + Scene Setup Server there (see the contract fixtures).
List<int> encodeCompositionPage0(List<TestDeviceElement> devices,
    {int cid = kKiplCompanyId, int pid = kKiplProductId, int vid = kKiplVersionId}) {
  List<int> le16(int v) => [v & 0xFF, (v >> 8) & 0xFF];
  return [
    ...le16(cid), ...le16(pid), ...le16(vid), ...le16(kNodeCrpl), ...le16(0x0003),
    // element 0: Location 0, 2 SIG (Config Server, Health Server), 1 vendor {0x02E5, 0x0001}
    ...le16(0), 2, 1, ...le16(kSigConfigurationServer), ...le16(kSigHealthServer),
    ...le16(kKiplCompanyId), ...le16(kKiplVendorModelNumber),
    for (final d in devices) ...[
      ...le16(d.location), d.level ? 2 : 1, 0,
      ...le16(kSigGenericOnOffServer),
      if (d.level) ...le16(kSigGenericLevelServer),
    ],
  ];
}
