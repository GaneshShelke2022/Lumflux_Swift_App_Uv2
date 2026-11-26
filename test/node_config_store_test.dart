// node_config_store_test.dart - Lumflux Swift 1.1.0 (V0.6.0): NodeConfigRecord / NodeConfigStore
// (design 4.4, D6, review P15; design 5.4).
//
// Most tests run on the Map backend. One test runs the Hive backend in build/test_tmp (on D:).

import 'dart:io';

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'kipl_test_support.dart';

const String uuidA = '00000000-0000-1000-8000-24DCC3A1B2C3';
const String uuidAPlain = '0000000000001000800024dcc3a1b2c3';
const int ownAddress = 0x7FFF; // this phone's provisioner unicast
const int otherPhone = 0x7FFE;

const KiplModelRef vendor0 = KiplModelRef(0, kKiplVendorModelId);
const KiplModelRef onOff1 = KiplModelRef(1, kSigGenericOnOffServer);
const KiplModelRef onOff2 = KiplModelRef(2, kSigGenericOnOffServer);
const KiplModelRef level2 = KiplModelRef(2, kSigGenericLevelServer);

final List<int> benchMeshMap = hexBytes('01 00 01 03 03 19 69 f3 0f 4d 69 f3 0f 4d 3b 5a 3a 07 00 06 00 03 '
    '01 00 01 05 00 00 00 01 02 51 01 0f 01 52 00 04 03 81 01 05 00 00 00 01');

void main() {
  group('binds (D6, P15)', () {
    test('noteBind(..., null) leaves no entry', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010);
      rec.noteBind(1, kSigGenericOnOffServer, null);
      expect(rec.binds, isEmpty);
      expect(rec.isBound(1, kSigGenericOnOffServer), isFalse);
    });

    test('0x02 -> error kept, not bound', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010)..noteBind(1, kSigGenericOnOffServer, 0x02);
      final entry = rec.bind(1, kSigGenericOnOffServer)!;
      expect(entry.bound, isFalse);
      expect(entry.status, 0x02);
      expect(rec.isBound(1, kSigGenericOnOffServer), isFalse);
    });

    test('0x00 -> bound (also after an earlier error)', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010)
        ..noteBind(1, kSigGenericOnOffServer, 0x05)
        ..noteBind(1, kSigGenericOnOffServer, 0x00);
      expect(rec.isBound(1, kSigGenericOnOffServer), isTrue);
      expect(rec.bind(1, kSigGenericOnOffServer)!.status, 0x00);
    });

    test('a later non-zero status never demotes a bound model', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010)..noteBind(0, kKiplVendorModelId, 0x00);
      for (final late in [0x02, 0x03, 0x05, 0x10]) {
        rec.noteBind(0, kKiplVendorModelId, late);
        expect(rec.isBound(0, kKiplVendorModelId), isTrue, reason: 'after status 0x${late.toRadixString(16)}');
      }
      rec.noteBind(0, kKiplVendorModelId, null);
      expect(rec.isBound(0, kKiplVendorModelId), isTrue);
      expect(rec.bind(0, kKiplVendorModelId)!.status, 0x10, reason: 'the last status is kept for diagnostics');
    });

    test('keys are element index + model id, not addresses', () {
      expect(NodeConfigRecord.modelKey(0, kKiplVendorModelId), '0/02e50001');
      expect(NodeConfigRecord.modelKey(3, kSigGenericOnOffServer), '3/1000');
      expect(NodeConfigRecord.modelKey(12, kSigGenericLevelServer), '12/1002');
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010)..noteBind(2, kSigGenericLevelServer, 0);
      expect(rec.isBound(2, kSigGenericLevelServer), isTrue);
      expect(rec.isBound(2, kSigGenericOnOffServer), isFalse);
      expect(rec.isBound(1, kSigGenericLevelServer), isFalse);
    });

    test('allBound over a model list', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010)
        ..noteBind(0, kKiplVendorModelId, 0)
        ..noteBind(1, kSigGenericOnOffServer, 0);
      expect(rec.allBound(const [vendor0, onOff1]), isTrue);
      expect(rec.allBound(const [vendor0, onOff1, onOff2]), isFalse);
      expect(rec.allBound(const []), isTrue);
    });
  });

  group('publications (C-10.1, D7)', () {
    test('no answer leaves no trace; 0x00 with our address -> ours', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010);
      rec.notePublicationStatus(1, kSigGenericOnOffServer, null, publishAddress: ownAddress);
      expect(rec.publications, isEmpty);
      expect(rec.publicationState(1, kSigGenericOnOffServer, ownAddress), KiplPublicationState.unknown);
      rec.notePublicationStatus(1, kSigGenericOnOffServer, 0x00, publishAddress: ownAddress);
      expect(rec.publicationState(1, kSigGenericOnOffServer, ownAddress), KiplPublicationState.ours);
      expect(rec.publication(1, kSigGenericOnOffServer)!.confirmed, isTrue);
    });

    test('an error status -> failed; it does not undo a confirmed publication', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010)
        ..notePublicationStatus(1, kSigGenericOnOffServer, 0x07);
      expect(rec.publicationState(1, kSigGenericOnOffServer, ownAddress), KiplPublicationState.failed);
      rec
        ..notePublicationStatus(1, kSigGenericOnOffServer, 0x00, publishAddress: ownAddress)
        ..notePublicationStatus(1, kSigGenericOnOffServer, 0x07);
      expect(rec.publicationState(1, kSigGenericOnOffServer, ownAddress), KiplPublicationState.ours);
    });

    test('the composition shows another phone -> foreign (left alone)', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010)
        ..notePublicationSeen(1, kSigGenericOnOffServer, otherPhone)
        ..notePublicationSeen(2, kSigGenericOnOffServer, 0)
        ..notePublicationSeen(2, kSigGenericLevelServer, ownAddress);
      expect(rec.publicationState(1, kSigGenericOnOffServer, ownAddress), KiplPublicationState.foreign);
      expect(rec.publicationState(2, kSigGenericOnOffServer, ownAddress), KiplPublicationState.none);
      expect(rec.publicationState(2, kSigGenericLevelServer, ownAddress), KiplPublicationState.ours);
      expect(rec.anyForeignPublication(const [onOff1, onOff2], ownAddress), isTrue);
      expect(rec.allPublishedOursOrForeign(const [onOff1, level2], ownAddress), isTrue);
      expect(rec.allPublishedOursOrForeign(const [onOff1, onOff2, level2], ownAddress), isFalse);
    });

    test('a composition without a publication does not erase a confirmed one', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010)
        ..notePublicationStatus(1, kSigGenericOnOffServer, 0x00, publishAddress: ownAddress)
        ..notePublicationSeen(1, kSigGenericOnOffServer, 0);
      expect(rec.publicationState(1, kSigGenericOnOffServer, ownAddress), KiplPublicationState.ours);
      rec.notePublicationSeen(1, kSigGenericOnOffServer, otherPhone);
      expect(rec.publicationState(1, kSigGenericOnOffServer, ownAddress), KiplPublicationState.foreign);
      expect(rec.publication(1, kSigGenericOnOffServer)!.confirmed, isFalse);
    });
  });

  group('store: generations, labels, reset', () {
    test('ensureGeneration creates a record; the same unicast keeps everything', () async {
      final store = NodeConfigStore(MapNodeConfigBackend());
      final rec = await store.ensureGeneration(uuidA, 0x0010);
      expect(rec.uuid, uuidAPlain);
      expect(rec.generation, 1);
      expect(await store.noteBind(uuidA, 1, kSigGenericOnOffServer, 0), isTrue);
      await store.setConfigComplete(uuidA, true);
      final again = await store.ensureGeneration(uuidAPlain.toUpperCase(), 0x0010);
      expect(identical(again, rec), isTrue);
      expect(again.isBound(1, kSigGenericOnOffServer), isTrue);
      expect(again.configComplete, isTrue);
    });

    test('a changed unicast clears binds, publications, MAP and notes, and keeps labels', () async {
      final store = NodeConfigStore(MapNodeConfigBackend());
      await store.ensureGeneration(uuidA, 0x0010);
      await store.noteBind(uuidA, 0, kKiplVendorModelId, 0);
      await store.notePublicationStatus(uuidA, 0, kKiplVendorModelId, 0, publishAddress: ownAddress);
      await store.noteMap(uuidA, KiplDeviceMap.fromPages([benchMeshMap])!);
      await store.setConfigComplete(uuidA, true);
      await store.setNote(uuidA, 'health', 'stale');
      await store.setLabel(uuidA, const KiplDeviceId(kDevFan, 1), 'Ceiling fan');

      final rec = await store.ensureGeneration(uuidA, 0x0020);
      expect(rec.unicast, 0x0020);
      expect(rec.generation, 2);
      expect(rec.binds, isEmpty);
      expect(rec.publications, isEmpty);
      expect(rec.mapPages, isEmpty);
      expect(rec.map, isNull);
      expect(rec.configComplete, isFalse);
      expect(rec.notes, isEmpty);
      expect(store.labelOf(uuidA, const KiplDeviceId(kDevFan, 1)), 'Ceiling fan');
    });

    test('resetForProvisioning (same board provisioned again) keeps labels and bumps the generation', () async {
      final store = NodeConfigStore(MapNodeConfigBackend());
      await store.setLabel(uuidA, const KiplDeviceId(kDevSwitch, 1), 'Bedside');
      expect(store.record(uuidA)!.generation, 0, reason: 'a label alone makes a record without a configuration');
      var rec = await store.ensureGeneration(uuidA, 0x0010);
      expect(rec.generation, 1);
      await store.noteBind(uuidA, 1, kSigGenericOnOffServer, 0);
      rec = await store.resetForProvisioning(uuidA, 0x0010);
      expect(rec.generation, 2);
      expect(rec.binds, isEmpty);
      expect(rec.labelOf(const KiplDeviceId(kDevSwitch, 1)), 'Bedside');
    });

    test('labels: set, trim, clear', () async {
      final store = NodeConfigStore(MapNodeConfigBackend());
      await store.ensureGeneration(uuidA, 0x0010);
      await store.setLabel(uuidA, const KiplDeviceId(kDevScene, 1), '  Movie  ');
      expect(store.record(uuidA)!.labels, {'129:1': 'Movie'});
      await store.setLabel(uuidA, const KiplDeviceId(kDevScene, 1), ' ');
      expect(store.labelOf(uuidA, const KiplDeviceId(kDevScene, 1)), isNull);
    });

    test('notes about a node that has no record are refused', () async {
      final store = NodeConfigStore(MapNodeConfigBackend());
      expect(await store.noteBind(uuidA, 1, kSigGenericOnOffServer, 0), isFalse);
      expect(await store.notePublicationStatus(uuidA, 1, kSigGenericOnOffServer, 0), isFalse);
      expect(await store.setConfigComplete(uuidA, true), isFalse);
      expect(store.records, isEmpty);
    });

    test('the MAP cache decodes and gives the map CRC', () async {
      final store = NodeConfigStore(MapNodeConfigBackend());
      await store.ensureGeneration(uuidA, 0x0010);
      await store.noteMap(uuidA, KiplDeviceMap.fromPages([benchMeshMap])!);
      final rec = store.record(uuidA)!;
      expect(rec.mapCrc, 0x073A5A3B);
      expect(rec.map!.devices.map((e) => e.device), const [
        KiplDeviceId(kDevSwitch, 1),
        KiplDeviceId(kDevFan, 1),
        KiplDeviceId(kDevScene, 1),
      ]);
    });

    test('clearConfiguration keeps labels; forget removes everything', () async {
      final backend = MapNodeConfigBackend();
      final store = NodeConfigStore(backend);
      await store.ensureGeneration(uuidA, 0x0010);
      await store.noteBind(uuidA, 1, kSigGenericOnOffServer, 0);
      await store.setLabel(uuidA, const KiplDeviceId(kDevSwitch, 1), 'Desk');
      expect(await store.clearConfiguration(uuidA), isTrue);
      expect(store.record(uuidA)!.binds, isEmpty);
      expect(store.labelOf(uuidA, const KiplDeviceId(kDevSwitch, 1)), 'Desk');
      await store.forget(uuidA);
      expect(store.record(uuidA), isNull);
      expect(backend.data, isEmpty);
    });
  });

  group('persistence', () {
    NodeConfigRecord fullRecord() {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: 0x0010, generation: 3)
        ..noteBind(0, kKiplVendorModelId, 0)
        ..noteBind(1, kSigGenericOnOffServer, 0x02)
        ..notePublicationStatus(0, kKiplVendorModelId, 0, publishAddress: ownAddress)
        ..notePublicationSeen(1, kSigGenericOnOffServer, otherPhone)
        ..mapPages = [benchMeshMap]
        ..configComplete = true
        ..setLabel(const KiplDeviceId(kDevFan, 1), 'Fan');
      rec.notes['health'] = 'ok';
      rec.notes['progress'] = [9, 14];
      return rec;
    }

    test('toMap / fromMap round trip', () {
      final rec = fullRecord();
      final copy = NodeConfigRecord.fromMap(rec.toMap())!;
      expect(copy.toMap(), rec.toMap());
      expect(copy.uuid, uuidAPlain);
      expect(copy.generation, 3);
      expect(copy.isBound(0, kKiplVendorModelId), isTrue);
      expect(copy.bind(1, kSigGenericOnOffServer)!.status, 0x02);
      expect(copy.publicationState(0, kKiplVendorModelId, ownAddress), KiplPublicationState.ours);
      expect(copy.publicationState(1, kSigGenericOnOffServer, ownAddress), KiplPublicationState.foreign);
      expect(copy.mapCrc, 0x073A5A3B);
      expect(copy.labelOf(const KiplDeviceId(kDevFan, 1)), 'Fan');
      expect(copy.notes['progress'], [9, 14]);
    });

    test('fromMap accepts the loose types Hive returns, refuses other formats', () {
      final loose = _loosen(fullRecord().toMap()) as Map<dynamic, dynamic>;
      expect(NodeConfigRecord.fromMap(loose)!.toMap(), fullRecord().toMap());
      expect(NodeConfigRecord.fromMap({'uuid': uuidAPlain, 'v': 2}), isNull);
      expect(NodeConfigRecord.fromMap({'unicast': 1}), isNull);
      final minimal = NodeConfigRecord.fromMap({'uuid': uuidAPlain})!;
      expect(minimal.unicast, 0);
      expect(minimal.binds, isEmpty);
    });

    test('a store reloads its records from the backend', () async {
      final backend = MapNodeConfigBackend();
      final store = NodeConfigStore(backend);
      await store.save(fullRecord());
      backend.data['junk'] = {'no': 'uuid'};
      final reloaded = NodeConfigStore(backend);
      expect(reloaded.records, hasLength(1));
      expect(reloaded.record(uuidA)!.toMap(), fullRecord().toMap());
    });

    test('Hive backend (box kipl_node_cfg_v1 in build/test_tmp)', () async {
      final dir = Directory('build/test_tmp/node_config_store_${DateTime.now().microsecondsSinceEpoch}');
      dir.createSync(recursive: true);
      Hive.init(dir.path);
      try {
        final store = await NodeConfigStore.openHive();
        await store.save(fullRecord());
        await store.ensureGeneration('11111111-2222-3333-4444-555555555555', 0x0030);
        await Hive.close();

        final reopened = await NodeConfigStore.openHive();
        expect(reopened.records, hasLength(2));
        expect(reopened.record(uuidA)!.toMap(), fullRecord().toMap());
        expect(reopened.record('11111111222233334444555555555555')!.unicast, 0x0030);
        expect(kNodeConfigBoxName, 'kipl_node_cfg_v1');
        expect(File('${dir.path}/kipl_node_cfg_v1.hive').existsSync(), isTrue);
      } finally {
        await Hive.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    });
  });
}

/// The record map with every `Map<String, ...>` turned into `Map<dynamic, dynamic>` and every typed
/// list into `List<dynamic>`, as Hive hands them back.
Object? _loosen(Object? v) {
  if (v is Map) return <dynamic, dynamic>{for (final e in v.entries) e.key: _loosen(e.value)};
  if (v is List) return <dynamic>[for (final e in v) _loosen(e)];
  return v;
}
