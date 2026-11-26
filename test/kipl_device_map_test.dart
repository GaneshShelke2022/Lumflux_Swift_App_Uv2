// kipl_device_map_test.dart - Lumflux Swift 1.1.0 (V0.6.0): MAP / STATES / DP STATUS decoding,
// page assembly + map CRC, layout hash from the composition (C-6.3, C-8, C-9; design 5.4).

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_crc32.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kipl_test_support.dart';

// ---- goldens of section 2 (V060_design.md)
// They are what a V0.6.0 panel sends (firmware 0.6.0 in the MAP, element 0 = Config + Health Server + the
// vendor DP model) and stay as they are: V0.6.x panels are still in the field. The contract fixtures are V0.8.0
// panels (element 0 as since V0.7.0: + Scene Server + Scene Setup Server; MAP firmware 0.8.0 with the module bits
// of C-80.4 - Lumflux Swift 1.4.0): see the group "contract fixtures" at the end.

/// C-8.2: MAP STATUS page 0 of bench_mesh, unprovisioned (46 B), V0.6.0 panel.
final List<int> benchMeshMap = hexBytes('01 00 01 03 03 18 69 f3 0f 4d 69 f3 0f 4d 3b 5a 3a 07 00 06 00 03 | '
    '01 00 01 05 00 00 00 01 | 02 51 01 0f 01 52 00 04 | 03 81 01 05 00 00 00 01');

/// C-8.2: MAP STATUS page 0 of bench_mesh4, unprovisioned, V0.6.0 panel.
final List<int> benchMesh4Map = hexBytes('01 00 01 04 04 18 37 a2 64 aa 37 a2 64 aa 6e 14 7d 47 00 06 00 04 | '
    '01 00 01 05 00 00 00 01 | 02 00 02 05 00 00 00 01 | 03 00 03 05 00 00 00 01 | 04 00 04 05 00 00 00 01');

/// C-6.4: Composition Data page 0 of bench_mesh4 (46 B, CRC DEBB54B1), V0.6.x panel (V0.7.0: 50 B).
final List<int> benchMesh4Comp = hexBytes('e5 02 01 02 01 00 20 00 03 00 | 00 00 02 01 00 00 02 00 e5 02 01 00 | '
    '01 00 01 00 00 10 | 02 00 01 00 00 10 | 03 00 01 00 00 10 | 04 00 01 00 00 10');

/// C-6.4: Composition Data page 0 of bench_mesh (42 B, CRC 6B768DB9), V0.6.x panel (V0.7.0: 46 B).
final List<int> benchMeshComp = hexBytes('e5 02 01 02 01 00 20 00 03 00 | 00 00 02 01 00 00 02 00 e5 02 01 00 | '
    '01 00 01 00 00 10 | 2c 00 02 00 00 10 02 10 | 44 00 01 00 00 10');

/// The bench_mesh entries of C-8.2.
const List<KiplMapEntry> benchMeshEntries = [
  KiplMapEntry(element: 1, type: kDevSwitch, number: 1, flags: 0x05),
  KiplMapEntry(element: 2, type: kDevFan, number: 1, flags: 0x0F, dpWord: 0x5201, min: 0, max: 4),
  KiplMapEntry(element: 3, type: kDevScene, number: 1, flags: 0x05),
];

/// 24 devices, all with Level: 4 fans, 16 dimmers, 4 thermostats (the worst case of C-6.3).
List<TestDeviceElement> devices24() => [
      for (var n = 1; n <= 4; n++) TestDeviceElement(locationOf(kDevFan, n), level: true),
      for (var n = 1; n <= 16; n++) TestDeviceElement(locationOf(kDevDimmer, n), level: true),
      for (var n = 1; n <= 4; n++) TestDeviceElement(locationOf(kDevThermostat, n), level: true),
    ];

List<KiplMapEntry> entries24() {
  final result = <KiplMapEntry>[];
  var element = 1;
  for (var n = 1; n <= 4; n++) {
    result.add(KiplMapEntry(element: element++, type: kDevFan, number: n, flags: 0x0F, dpWord: 0x5200 | n, max: 4));
  }
  for (var n = 1; n <= 16; n++) {
    result.add(KiplMapEntry(element: element++, type: kDevDimmer, number: n, flags: 0x0F, dpWord: 0x6200 | n, max: 10));
  }
  for (var n = 1; n <= 4; n++) {
    result.add(KiplMapEntry(
        element: element++, type: kDevThermostat, number: n, flags: 0x0F, dpWord: 0x7300 | n, min: 16, max: 32));
  }
  return result;
}

void main() {
  group('CRC-32 (zlib)', () {
    test("crc32('123456789') == CBF43926", () {
      expect(kiplCrc32('123456789'.codeUnits), 0xCBF43926);
      expect(kiplCrcHex(kiplCrc32('123456789'.codeUnits)), 'CBF43926');
    });

    test('empty input and continuation', () {
      expect(kiplCrc32(const []), 0);
      expect(kiplCrc32('6789'.codeUnits, kiplCrc32('12345'.codeUnits)), 0xCBF43926);
    });

    test('golden page-0 CRCs of C-6.4', () {
      expect(benchMesh4Comp.length, 46);
      expect(kiplCrc32(benchMesh4Comp), 0xDEBB54B1);
      expect(benchMeshComp.length, 42);
      expect(kiplCrc32(benchMeshComp), 0x6B768DB9);
    });
  });

  group('MAP STATUS page decoding (C-8.2)', () {
    test('the bench_mesh golden decodes to the header and entries of C-8.2', () {
      expect(benchMeshMap.length, 46);
      final page = KiplMapPage.decode(benchMeshMap)!;
      final h = page.header;
      expect(h.format, 1);
      expect(h.page, 0);
      expect(h.pages, 1);
      expect(h.entries, 3);
      expect(h.elementCount, 3);
      expect(h.state, 0x18);
      expect(h.provisioned, isFalse);
      expect(h.stale, isFalse);
      expect(h.dropped, isFalse);
      expect(h.fromGuiDpMap, isTrue);
      expect(h.programLoaded, isTrue);
      expect(h.runningHash, 0x4D0FF369);
      expect(h.programHash, 0x4D0FF369);
      expect(h.mapCrc, 0x073A5A3B);
      expect(h.firmware, [0, 6, 0]);
      expect(h.firmwareVersion, '0.6.0');
      expect(h.firmwareAtLeastMin, isTrue);
      expect(h.pageEntries, 3);
      expect(page.entries, benchMeshEntries);
      expect(kiplCrc32(page.entryBytes), 0x073A5A3B);
      expect(h.toBytes(), benchMeshMap.sublist(0, kMapHeaderBytes));
    });

    test('entry flags of the bench_mesh fan: OnOff + Level, both accepted, DP 0x5201 0..4', () {
      final fan = KiplMapPage.decode(benchMeshMap)!.entries[1];
      expect(fan.device, const KiplDeviceId(kDevFan, 1));
      expect(fan.hasOnOff, isTrue);
      expect(fan.hasLevel, isTrue);
      expect(fan.onOffOnOk, isTrue);
      expect(fan.levelSetOk, isTrue);
      expect(fan.dpWord, 0x5201);
      expect([fan.min, fan.max], [0, 4]);
      final lamp = KiplMapPage.decode(benchMeshMap)!.entries[0];
      expect(lamp.hasLevel, isFalse);
      expect(lamp.levelSetOk, isFalse);
      expect([lamp.dpWord, lamp.min, lamp.max], [0, 0, 1]);
    });

    test('the bench_mesh4 golden: hash AA64A237, map CRC 477D146E', () {
      final map = KiplDeviceMap.fromPages([benchMesh4Map])!;
      expect(map.header.runningHash, 0xAA64A237);
      expect(map.header.mapCrc, 0x477D146E);
      expect(map.devices.map((e) => e.device), [
        for (var n = 1; n <= 4; n++) KiplDeviceId(kDevSwitch, n),
      ]);
    });

    test('provisioned: state byte 0x19', () {
      final prov = List<int>.of(benchMeshMap)..[5] = 0x19;
      final h = KiplMapPage.decode(prov)!.header;
      expect(h.provisioned, isTrue);
      expect(h.state, 0x19);
    });

    test('malformed input -> null', () {
      expect(KiplMapPage.decode(benchMeshMap.sublist(0, 21)), isNull, reason: 'length 21');
      expect(KiplMapPage.decode(const []), isNull, reason: 'empty');
      // k = 9 with a length that would fit 9 entries
      final k9 = [...benchMeshMap.sublist(0, 21), 9, for (var i = 0; i < 9 * 8; i++) 0];
      expect(KiplMapPage.decode(k9), isNull, reason: 'k = 9');
      expect(KiplMapPage.decode([...benchMeshMap, 0]), isNull, reason: 'length 22 + 8k + 1');
      expect(KiplMapPage.decode(benchMeshMap.sublist(0, benchMeshMap.length - 1)), isNull, reason: 'length 22 + 8k - 1');
      expect(KiplMapPage.decode(List<int>.of(benchMeshMap)..[0] = 2), isNull, reason: 'format 2');
      expect(KiplMapPage.decode(List<int>.of(benchMeshMap)..[2] = 0), isNull, reason: 'pages 0');
    });

    test('a k = 0 page is valid: a node without devices', () {
      final pages = encodeMapPages(entries: const [], runningHash: kiplCrc32(const [1, 0]));
      expect(pages, hasLength(1));
      expect(pages[0], hasLength(kMapHeaderBytes));
      final page = KiplMapPage.decode(pages[0])!;
      expect(page.header.pages, 1);
      expect(page.header.entries, 0);
      expect(page.header.pageEntries, 0);
      expect(page.entries, isEmpty);
      final map = KiplDeviceMap.fromPages(pages)!;
      expect(map.devices, isEmpty);
      expect(map.header.mapCrc, kiplCrc32(const []));
    });

    test('a page asked beyond the map answers k = 0 and is not part of the map', () {
      final beyond = encodeMapPage(1, entries: benchMeshEntries, runningHash: 0x4D0FF369);
      final page = KiplMapPage.decode(beyond)!;
      expect(page.header.page, 1);
      expect(page.header.pageEntries, 0);
      final assembler = KiplMapAssembler()..add(KiplMapPage.decode(benchMeshMap)!);
      expect(assembler.add(page), isFalse);
      expect(assembler.build(), isNotNull);
    });

    test('element-0 entries (reserved for DP-only entries) are skipped but count for the CRC', () {
      const entries = [
        KiplMapEntry(element: 0, type: 0x53, number: 1, flags: 0, dpWord: 0x5301, max: 1),
        KiplMapEntry(element: 1, type: kDevSwitch, number: 1, flags: 0x05),
        KiplMapEntry(element: 2, type: kDevSwitch, number: 2, flags: 0x05),
      ];
      final pages = encodeMapPages(entries: entries, elementCount: 2, runningHash: 0x12345678);
      final map = KiplDeviceMap.fromPages(pages)!;
      expect(map.entries, hasLength(3));
      expect(map.header.entries, 3);
      expect(map.devices.map((e) => e.element), [1, 2]);
      expect(map.entryForElement(0), isNull);
      expect(map.entryForElement(2)!.device, const KiplDeviceId(kDevSwitch, 2));
      expect(map.header.mapCrc, kiplCrc32([for (final e in entries) ...e.toBytes()]));
    });

    test('the encoder reproduces the C-8.2 goldens byte for byte', () {
      expect(encodeMapPages(entries: benchMeshEntries, state: 0x18, runningHash: 0x4D0FF369), [benchMeshMap]);
      final mesh4 = [
        for (var n = 1; n <= 4; n++) KiplMapEntry(element: n, type: kDevSwitch, number: n, flags: 0x05),
      ];
      expect(encodeMapPages(entries: mesh4, state: 0x18, runningHash: 0xAA64A237), [benchMesh4Map]);
    });
  });

  group('MAP page assembly + map CRC', () {
    final entries = entries24();
    final pages = encodeMapPages(entries: entries, state: 0x19, runningHash: 0xCAFEF00D);

    test('24 entries = 3 pages of 8', () {
      expect(pages, hasLength(3));
      for (var p = 0; p < 3; p++) {
        final page = KiplMapPage.decode(pages[p])!;
        expect(page.header.page, p);
        expect(page.header.pages, 3);
        expect(page.header.entries, 24);
        expect(page.header.pageEntries, 8);
        expect(pages[p], hasLength(kMapHeaderBytes + 8 * kMapEntryBytes)); // 86 B, 89 B with the opcode
      }
    });

    test('3-page assembly in any order', () {
      final assembler = KiplMapAssembler();
      expect(assembler.missingPages, [0]);
      expect(assembler.addRaw(pages[2]), isTrue);
      expect(assembler.missingPages, [0, 1]);
      expect(assembler.build(), isNull, reason: 'incomplete');
      expect(assembler.addRaw(pages[0]), isTrue);
      expect(assembler.addRaw(pages[1]), isTrue);
      expect(assembler.isComplete, isTrue);
      final map = assembler.build()!;
      expect(assembler.problem, KiplMapProblem.none);
      expect(map.entries, entries);
      expect(map.devices, hasLength(24));
      expect(map.header.page, 0);
      expect(map.rawPages, pages);
      expect(map.entryForElement(24)!.device, const KiplDeviceId(kDevThermostat, 4));
    });

    test('a corrupted entry fails the CRC check', () {
      final bad = [pages[0], List<int>.of(pages[1])..[kMapHeaderBytes + 3] ^= 0x08, pages[2]];
      final assembler = KiplMapAssembler();
      for (final raw in bad) {
        expect(assembler.addRaw(raw), isTrue);
      }
      expect(assembler.build(), isNull);
      expect(assembler.problem, KiplMapProblem.crcMismatch);
      expect(KiplDeviceMap.fromPages(bad), isNull);
    });

    test('a page of another map (changed between reads) is refused', () {
      final other = encodeMapPages(entries: entries, state: 0x1B, runningHash: 0xCAFEF00D, programHash: 0x1);
      final assembler = KiplMapAssembler()..addRaw(pages[0]);
      expect(assembler.addRaw(other[1]), isFalse);
      expect(assembler.problem, KiplMapProblem.inconsistentHeader);
      expect(assembler.missingPages, [1, 2]);
    });

    test('a page with the wrong number of entries is refused at build', () {
      // page 2 claims 7 entries (re-encoded with the same header CRC)
      final short = List<int>.of(pages[2].sublist(0, pages[2].length - kMapEntryBytes))..[21] = 7;
      final assembler = KiplMapAssembler()
        ..addRaw(pages[0])
        ..addRaw(pages[1]);
      expect(assembler.addRaw(short), isTrue);
      expect(assembler.build(), isNull);
      expect(assembler.problem, KiplMapProblem.wrongEntryCount);
    });

    test('page 0 + cached pages: reused while the map CRC is the same', () {
      final page0 = KiplMapPage.decode(pages[0])!;
      expect(KiplMapAssembler.withCachedPages(page0, pages)!.entries, entries);
      final changed = encodeMapPages(entries: [...entries.sublist(0, 23)], state: 0x19, runningHash: 0xCAFEF00D);
      expect(KiplMapAssembler.withCachedPages(KiplMapPage.decode(changed[0])!, pages), isNull);
    });
  });

  group('STATES STATUS (C-8.3)', () {
    test('the C-8.3 example', () {
      final page = KiplStatesPage.decode(hexBytes('00 01 01 03 | 03 00 00 | 06 ff ff | 00 00 00'))!;
      expect([page.page, page.pages, page.firstElement, page.count], [0, 1, 1, 3]);
      final e1 = page.states[0];
      final e2 = page.states[1];
      final e3 = page.states[2];
      expect([e1.element, e2.element, e3.element], [1, 2, 3]);
      expect(e1.onOff, isTrue);
      expect(e1.level, isNull);
      expect(e2.onOff, isFalse);
      expect(e2.level, -1);
      expect(e3.onOff, isNull);
      expect(e3.level, isNull);
      expect(page.toBytes(), hexBytes('00 01 01 03 03 00 00 06 ff ff 00 00 00'));
    });

    test('24 elements in one page (76 B)', () {
      final states = [for (var e = 1; e <= 24; e++) KiplElementState(e, 0x06, -32768 + e)];
      final bytes = KiplStatesPage(0, 1, 1, states).toBytes();
      expect(bytes, hasLength(76));
      expect(KiplStatesPage.decode(bytes)!.states, states);
    });

    test('malformed -> null', () {
      expect(KiplStatesPage.decode(hexBytes('00 01 01')), isNull);
      expect(KiplStatesPage.decode(hexBytes('00 01 01 03 03 00 00 06 ff ff 00 00')), isNull);
      expect(KiplStatesPage.decode(hexBytes('00 01 01 02 03 00 00 06 ff ff 00 00 00')), isNull);
      expect(KiplStatesPage.decode([0, 1, 1, 25, for (var i = 0; i < 75; i++) 0]), isNull);
      expect(KiplStatesPage.decode(hexBytes('00 00 01 00')), isNull, reason: 'pages 0');
      expect(KiplStatesPage.decode(hexBytes('00 01 01 00'))!.states, isEmpty);
    });
  });

  group('DP STATUS (C-8.1)', () {
    test('01 52 02 00 00 00 01 = fan 1 speed 2, known', () {
      final s = KiplDpStatus.decode(hexBytes('01 52 02 00 00 00 01'))!;
      expect(s.dpWord, 0x5201);
      expect(s.dpType, kDpFanSpeed);
      expect(s.number, 1);
      expect(s.value, 2);
      expect(s.known, isTrue);
      expect(s.toBytes(), hexBytes('01 52 02 00 00 00 01'));
    });

    test('unknown value and a 32-bit value', () {
      expect(KiplDpStatus.decode(hexBytes('01 00 00 00 00 00 00'))!.known, isFalse);
      expect(KiplDpStatus.decode(hexBytes('01 91 ff ff ff ff 01'))!.value, 0xFFFFFFFF);
    });

    test('malformed -> null', () {
      expect(KiplDpStatus.decode(hexBytes('01 52 02 00 00 00')), isNull);
      expect(KiplDpStatus.decode(hexBytes('01 52 02 00 00 00 01 00')), isNull);
    });
  });

  group('request parameters', () {
    test('MAP GET, STATES GET, DP GET, DP SET', () {
      expect(mapGetParams(0), [0x00]);
      expect(mapGetParams(2), [0x02]);
      expect(statesGetParams(0), [0x00]);
      expect(dpGetParams(0x5201), [0x01, 0x52]);
      expect(dpSetParams(0x5201, 3), [0x01, 0x52, 0x03, 0x00, 0x00, 0x00]);
      expect(dpSetParams(0x7301, 0x01020304), [0x01, 0x73, 0x04, 0x03, 0x02, 0x01]);
    });
  });

  group('composition -> layout hash (C-9.2 via the Location table)', () {
    test('bench_mesh4 page 0 -> AA64A237', () {
      final comp = KiplComposition.decodePage0(benchMesh4Comp)!;
      expect([comp.cid, comp.pid, comp.vid, comp.crpl, comp.features], [0x02E5, 0x0201, 0x0001, 32, 3]);
      expect(comp.isKiplLayout1, isTrue);
      expect(comp.elements, hasLength(5));
      expect(comp.deviceElementCount, 4);
      expect(comp.elements[0].sigModels, [kSigConfigurationServer, kSigHealthServer]);
      expect(comp.elements[0].vendorModels, [kKiplVendorModelId]);
      expect(comp.layoutBlob(), hexBytes('01 04 00 01 01 00 02 01 00 03 01 00 04 01'));
      expect(comp.layoutHash(), 0xAA64A237);
    });

    test('bench_mesh page 0 -> 4D0FF369', () {
      final comp = KiplComposition.decodePage0(benchMeshComp)!;
      expect(comp.elements[2].hasLevel, isTrue);
      expect(comp.elements[2].device, const KiplDeviceId(kDevFan, 1));
      expect(comp.layoutBlob(), hexBytes('01 03 00 01 01 51 01 03 81 01 01'));
      expect(comp.layoutHash(), 0x4D0FF369);
      expect(comp.matchesMap(KiplDeviceMap.fromPages([benchMeshMap])!), isTrue);
      expect(comp.matchesMap(KiplDeviceMap.fromPages([benchMesh4Map])!), isFalse);
    });

    test('the plugin element list (any order, vendor id 0x02E50001) gives the same hash', () {
      final elements = [
        {
          'address': 0x0011, 'locationDescriptor': 0x0044, 'name': 'Element: 0x0011',
          'models': [{'modelId': 0x1000, 'publishAddress': 0}],
        },
        {
          'address': 0x000E, 'locationDescriptor': 0x0000,
          'models': [{'modelId': 0x0000}, {'modelId': 0x0002}, {'modelId': 0x02E50001, 'publishAddress': 0x7FFF}],
        },
        {
          'address': 0x0010, 'locationDescriptor': 0x002C,
          'models': [{'modelId': 0x1000}, {'modelId': 0x1002}],
        },
        {
          'address': 0x000F, 'locationDescriptor': 0x0001,
          'models': [{'modelId': 0x1000}],
        },
      ];
      // the node is 0x000E..0x0011: element 0 is the lowest address
      final comp = KiplComposition.fromPlugin(
          header: {'cid': 0x02E5, 'pid': 0x0201, 'vid': 0x0001, 'crpl': 32, 'elementCount': 4}, elements: elements);
      expect(comp.isKiplLayout1, isTrue);
      expect(comp.elements.map((e) => e.address), [0x000E, 0x000F, 0x0010, 0x0011]);
      expect(comp.elements[0].vendorModels, [kKiplVendorModelId]);
      expect(comp.elements[0].publishAddresses[kKiplVendorModelId], 0x7FFF);
      expect(comp.layoutHash(), 0x4D0FF369);
    });

    test('unknown header (plugin answered null) is not KIPL layout 1', () {
      final comp = KiplComposition.fromPlugin(header: {'cid': null, 'pid': null}, elements: const []);
      expect(comp.isKiplLayout1, isFalse);
      expect(comp.elements, isEmpty);
      expect(comp.layoutBlob(), [1, 0]);
    });

    test('fix_lumflux R1: the library placeholders of a node just provisioned are no composition (isKnown)', () {
      // ProvisionedMeshNode(UnprovisionedMeshNode): N+1 elements, Location 0, empty model maps, ids null
      final placeholders = [
        for (var i = 0; i < 5; i++) {'address': 0x0010 + i, 'locationDescriptor': 0, 'models': const []},
      ];
      final unknown = KiplComposition.fromPlugin(
          header: {'cid': null, 'pid': null, 'vid': null, 'crpl': null, 'elementCount': 5}, elements: placeholders);
      expect(unknown.elements, hasLength(5));
      expect(unknown.isKnown, isFalse);
      // models but no header ids: still unknown (the library sets both from one Composition Data Status)
      final noHeader = KiplComposition.fromPlugin(header: const {}, elements: [
        {'address': 0x0010, 'locationDescriptor': 0, 'models': [{'modelId': kSigConfigurationServer}]},
      ]);
      expect(noHeader.isKnown, isFalse);
      // a real page 0 (bench_mesh4) and a generic node with its own company id are known
      expect(KiplComposition.decodePage0(benchMesh4Comp)!.isKnown, isTrue);
      final generic = KiplComposition.fromPlugin(header: {'cid': 0x0059}, elements: [
        {'address': 0x0020, 'locationDescriptor': 0, 'models': [{'modelId': kSigGenericOnOffServer}]},
      ]);
      expect(generic.isKnown, isTrue);
      expect(generic.isKiplLayout1, isFalse);
    });

    test('an unknown Location means MISMATCH (no hash)', () {
      final bytes = encodeCompositionPage0(const [TestDeviceElement(0x0001), TestDeviceElement(0x0054)]);
      final comp = KiplComposition.decodePage0(bytes)!;
      expect(comp.layoutBlob(), isNull);
      expect(comp.layoutHash(), isNull);
      expect(comp.matchesMap(KiplDeviceMap.fromPages([benchMesh4Map])!), isFalse);
    });

    test('24 devices all with Level: page 0 = 214 B, 3-page MAP, hashes agree', () {
      final bytes = encodeCompositionPage0(devices24());
      expect(bytes, hasLength(214));
      final comp = KiplComposition.decodePage0(bytes)!;
      expect(comp.deviceElementCount, 24);
      final hash = comp.layoutHash()!;
      expect(comp.layoutBlob(), hasLength(2 + 3 * 24));
      final map = KiplDeviceMap.fromPages(encodeMapPages(entries: entries24(), runningHash: hash))!;
      expect(comp.matchesMap(map), isTrue);
    });

    test('truncated page 0 -> null', () {
      expect(KiplComposition.decodePage0(benchMesh4Comp.sublist(0, 9)), isNull);
      expect(KiplComposition.decodePage0(benchMesh4Comp.sublist(0, benchMesh4Comp.length - 1)), isNull);
      expect(KiplComposition.decodePage0(benchMesh4Comp.sublist(0, 10)), isNull, reason: 'no element');
    });

    test('a blob whose format byte is not 1 is not rebuildable', () {
      expect(layoutHashOfBlob(hexBytes('01 04 00 01 01 00 02 01 00 03 01 00 04 01')), 0xAA64A237);
      expect(layoutHashOfBlob(hexBytes('02 04 00 01 01 00 02 01 00 03 01 00 04 01')), isNull);
      expect(layoutHashOfBlob(hexBytes('01 05 00 01 01')), isNull);
    });
  });

  group('tiles from composition + MAP (design 4.4)', () {
    test('bench_mesh with its MAP', () {
      final comp = KiplComposition.decodePage0(benchMeshComp)!;
      final infos = describeElements(comp, map: KiplDeviceMap.fromPages([benchMeshMap]));
      expect(infos.map((i) => i.elementIndex), [1, 2, 3]);
      expect(infos.map((i) => i.defaultTileLabel), ['Lamp 1', 'Fan 1', 'Scene 1']);
      expect(infos[0].hasLevel, isFalse);
      expect(infos[1].hasLevel, isTrue);
      expect(infos[1].levelSetOk, isTrue);
      expect([infos[1].levelDp, infos[1].levelMin, infos[1].levelMax], [0x5201, 0, 4]);
      expect(infos.every((i) => i.onOffOnOk && !i.isLoneValue), isTrue);
    });

    test('without a MAP: C-7 defaults, every Set allowed', () {
      final comp = KiplComposition.decodePage0(benchMeshComp)!;
      final fan = describeElements(comp)[1];
      expect([fan.levelDp, fan.levelMin, fan.levelMax], [0x5201, 0, 4]);
      expect(fan.onOffOnOk, isTrue);
      expect(fan.levelSetOk, isTrue);
    });

    test('a lone-value device (MAP b2 = 0) gets an off-only switch', () {
      final comp = KiplComposition.decodePage0(
          encodeCompositionPage0([TestDeviceElement(locationOf(kDevDimmer, 2), level: true)]))!;
      final map = KiplDeviceMap.fromPages(encodeMapPages(entries: const [
        KiplMapEntry(element: 1, type: kDevDimmer, number: 2, flags: 0x0B, dpWord: 0x6202, max: 10),
      ], runningHash: comp.layoutHash()!))!;
      final info = describeElements(comp, map: map).single;
      expect(info.isLoneValue, isTrue);
      expect(info.defaultTileLabel, 'Dimmer 2');
      expect([info.levelDp, info.levelMax], [0x6202, 10]);
    });

    test('a generic node: one OnOff tile per Generic OnOff Server, no Level', () {
      final comp = KiplComposition.decodePage0(encodeCompositionPage0(
          const [TestDeviceElement(0x0105, level: true), TestDeviceElement(0x0001)],
          cid: 0x0059, pid: 1, vid: 1))!;
      expect(comp.isKiplLayout1, isFalse);
      final infos = describeElements(comp);
      expect(infos.map((i) => i.elementIndex), [1, 2]);
      expect(infos.every((i) => i.device == null && !i.hasLevel), isTrue);
      expect(infos[0].defaultTileLabel, 'Device 0x0105');
    });
  });

  group('contract fixtures (test/fixtures/contract_fixtures)', () {
    final fixtures = loadContractFixtures();

    test('the twin-written fixtures bench_mesh, bench_mesh4 and bench_mesh24 are present (TW-B)', () {
      expect(fixtures.map((f) => f.name), containsAll(['bench_mesh', 'bench_mesh4', 'bench_mesh24']));
      final mesh24 = fixtures.firstWhere((f) => f.name == 'bench_mesh24');
      expect(mesh24.mapPageLabels('prov'), hasLength(3), reason: '24 devices = 3 MAP pages');
      expect(mesh24.bytes('comp_page0'), hasLength(174), reason: 'TW-B: page 0 174 B (V0.7.0: + Scene + Scene Setup Server on element 0)');
      // V0.7.0 (V070_design.md C-70.5): 4 B more than the V0.6.x page 0 of the goldens above (46 / 42 B)
      final mesh4 = fixtures.firstWhere((f) => f.name == 'bench_mesh4');
      final mesh = fixtures.firstWhere((f) => f.name == 'bench_mesh');
      expect(mesh4.bytes('comp_page0'), hasLength(50));
      expect(mesh.bytes('comp_page0'), hasLength(46));
      for (final fx in [mesh, mesh4, mesh24]) {
        final element0 = KiplComposition.decodePage0(fx.bytes('comp_page0'))!.elements[0];
        expect(element0.sigModels, [kSigConfigurationServer, kSigHealthServer, 0x1203, 0x1204],
            reason: '${fx.name}: element 0 = Config, Health, Scene, Scene Setup Server (NumS 4)');
        expect(element0.vendorModels, [kKiplVendorModelId], reason: fx.name);
        for (final label in [...fx.mapPageLabels('unprov'), ...fx.mapPageLabels('prov')]) {
          final page = KiplMapPage.decode(fx.bytes(label))!;
          final header = page.header;
          expect(header.firmware, [0, 8, 0], reason: '${fx.name} $label: firmware 0.8.0 (1.4.0: was 0.7.0)');
          expect(header.firmwareAtLeastMin, isTrue);
          // V0.8.0 (C-80.4): every device entry says its module (b7 = 1)
          for (final e in page.entries.where((e) => e.element > 0)) {
            expect(e.module, isNotNull, reason: '${fx.name} $label element ${e.element}: module bits');
          }
        }
      }
    });

    for (final fx in fixtures) {
      test('${fx.name} decodes: entries == header.entries, composition hash = MAP hash', () {
        final comp = KiplComposition.decodePage0(fx.bytes('comp_page0'))!;
        expect(comp.isKiplLayout1, isTrue);
        final hash = comp.layoutHash();
        expect(hash, isNotNull, reason: 'every Location in the table');
        if (fx.has('layout_blob')) expect(comp.layoutBlob(), fx.bytes('layout_blob'));
        if (fx.has('layout_hash')) expect(hash, fx.value('layout_hash'));
        for (final suffix in ['unprov', 'prov']) {
          final labels = fx.mapPageLabels(suffix);
          if (labels.isEmpty) continue;
          final map = KiplDeviceMap.fromPages([for (final l in labels) fx.bytes(l)]);
          expect(map, isNotNull, reason: '${fx.name} map_page*_$suffix assembles');
          expect(map!.entries.length, map.header.entries);
          expect(map.header.elementCount, comp.deviceElementCount);
          expect(map.header.runningHash, hash);
          expect(map.header.provisioned, suffix == 'prov');
          for (final entry in map.devices) {
            final element = comp.elements[entry.element];
            expect(entry.device, element.device, reason: 'element ${entry.element}');
            expect(entry.hasOnOff, element.hasOnOff, reason: 'element ${entry.element} OnOff');
            expect(entry.hasLevel, element.hasLevel, reason: 'element ${entry.element} Level');
          }
        }
        if (fx.has('states_page0')) {
          final states = KiplStatesPage.decode(fx.bytes('states_page0'))!;
          expect(states.page, 0);
          expect(states.firstElement, 1);
          expect(states.count, comp.deviceElementCount.clamp(0, kStatesPerPage));
        }
      });
    }
  });
}
