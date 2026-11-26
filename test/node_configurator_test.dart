// node_configurator_test.dart - Lumflux Swift 1.1.0 (V0.6.0): the resumable NodeConfigurator
// (design 4.6, contract C-10.1, test plan 5.4) against FakeMeshRequests, in fake time.
// 1.2.1: the contract fixtures are V0.7.0 panels (V070_design.md C-70.5: Scene Server 0x1203 + Scene Setup
// Server 0x1204 on element 0), so bench_mesh4 now has 2 more binds (15 requests, 16 steps).

import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_crc32.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_mesh_requests.dart';
import 'kipl_test_support.dart';

const String kUuid = '00000000-0000-1000-8000-a1b2c3d4e5f6';
const int kNode = 0x0010;
const int kOwn = 0x0001;

/// bench_mesh4 from the contract fixture (C-6.4 page 0, C-8.2 MAP with state 0x19). A V0.7.0 panel: element 0
/// has Config Server, Health Server, Scene Server, Scene Setup Server and the vendor DP model (page 0 = 50 B).
FakeNode benchMesh4() {
  final fixture = loadContractFixtures().firstWhere((f) => f.name == 'bench_mesh4');
  return FakeNode.fromFixture(fixture, uuid: kUuid, unicast: kNode);
}

/// The bench_mesh4 page 0 of a V0.6.x panel (the Keetronics boards in the field): the fixture's page 0 without
/// the Scene Server 0x1203 and the Scene Setup Server 0x1204 of element 0 (NumS 4 -> 2).
List<int> benchMesh4Page0V06x() {
  final page0 = loadContractFixtures().firstWhere((f) => f.name == 'bench_mesh4').bytes('comp_page0');
  // element 0 follows the 10-byte header: Location (2), NumS, NumV, NumS SIG ids (2 B each), NumV vendor ids
  const e0 = 10;
  final numS = page0[e0 + 2];
  final sigIds = [for (var i = 0; i < numS; i++) page0[e0 + 4 + 2 * i] | page0[e0 + 5 + 2 * i] << 8];
  final kept = [
    for (final id in sigIds)
      if (id != kSigSceneServer && id != kSigSceneSetupServer) id,
  ];
  return [
    ...page0.sublist(0, e0 + 2),
    kept.length,
    page0[e0 + 3],
    for (final id in kept) ...[id & 0xFF, id >> 8],
    ...page0.sublist(e0 + 4 + 2 * numS),
  ];
}

/// bench_mesh4 as a V0.6.x panel: [benchMesh4Page0V06x] with the fixture's MAP and STATES pages; the MAP header
/// says firmware 0.6.2, as that of a V0.6.x panel does (final-1: a MAP of 0.7.0 or later over a page 0 without
/// Scene Server makes the configurator read the composition again - that is a V0.6.x board flashed to V0.7.0).
FakeNode benchMesh4V06x() {
  final fixture = loadContractFixtures().firstWhere((f) => f.name == 'bench_mesh4');
  final page0 = [for (final b in benchMesh4Page0V06x()) b.toRadixString(16).padLeft(2, '0')].join(' ');
  return FakeNode.fromFixture(ContractFixture('bench_mesh4_v06x', {...fixture.items, 'comp_page0': page0}),
      uuid: kUuid, unicast: kNode)
    ..setMapFirmware(const [0, 6, 2]);
}

/// The 15 requests of the bench_mesh4 happy path (design 5.4). V0.7.0: the Scene Server and the Scene Setup
/// Server of element 0 are bound after the device binds; they get no publication.
const List<String> kBench4HappyPath = [
  'appKeyAdd 0010',
  'bind 0010 02e50001',
  'mapGet 0010 p0',
  'bind 0011 1000',
  'bind 0012 1000',
  'bind 0013 1000',
  'bind 0014 1000',
  'bind 0010 1203',
  'bind 0010 1204',
  'publish 0010 02e50001 -> 0001',
  'publish 0011 1000 -> 0001',
  'publish 0012 1000 -> 0001',
  'publish 0013 1000 -> 0001',
  'publish 0014 1000 -> 0001',
  'statesGet 0010 p0',
];

class Harness {
  Harness(this.async, {FakeNode? node}) {
    fake = FakeMeshRequests(elapsed: () => async.elapsed, own: kOwn);
    fake.addNode(node ?? benchMesh4());
    store = NodeConfigStore(MapNodeConfigBackend());
    configurator = NodeConfigurator(requests: fake, store: store, log: (tag, msg) => log.add('[$tag] $msg'));
  }

  final FakeAsync async;
  late final FakeMeshRequests fake;
  late final NodeConfigStore store;
  late final NodeConfigurator configurator;
  final List<String> log = [];
  final List<String> progress = [];

  /// Runs one configuration to its end in fake time.
  NodeConfigResult run({bool readStates = true, String uuid = kUuid}) {
    NodeConfigResult? result;
    configurator
        .configure(uuid, readStates: readStates, progress: (step, done, total) => progress.add('$done/$total'))
        .then((r) => result = r);
    async.elapse(const Duration(minutes: 5));
    expect(result, isNotNull, reason: 'configure() finished');
    return result!;
  }

  NodeConfigRecord get record => store.record(kUuid)!;
}

void main() {
  group('bench_mesh4', () {
    test('happy path = exactly appKeyAdd, bind(0, vendor), MAP p0, bind(1..4), bind(0, Scene + Scene Setup), '
        'publish(0, vendor), publish(1..4), STATES (15 requests); 16 progress steps', () {
      fakeAsync((async) {
        final h = Harness(async);
        final result = h.run();

        expect(h.fake.texts(), kBench4HappyPath);
        expect(result.requests, 15);
        expect(result.ok, isTrue);
        expect(result.complete, isTrue);
        expect(result.isKipl, isTrue);
        expect(result.health, NodeHealth.ok);
        expect(result.stop, ConfigStop.none);
        expect(result.stepsTotal, 16);
        expect(result.stepsDone, 16);
        expect(h.progress.last, '16/16');
        expect(result.map!.header.runningHash, 0xAA64A237);
        expect(result.map!.devices, hasLength(4));
        expect(result.states, isNotNull);
        for (var e = 1; e <= 4; e++) {
          expect(result.elementReady(e), isTrue);
        }

        final rec = h.record;
        expect(rec.configComplete, isTrue);
        expect(rec.unicast, kNode);
        expect(rec.isBound(0, kKiplVendorModelId), isTrue);
        for (var e = 1; e <= 4; e++) {
          expect(rec.isBound(e, kSigGenericOnOffServer), isTrue);
          expect(rec.publicationState(e, kSigGenericOnOffServer, kOwn), KiplPublicationState.ours);
        }
        expect(rec.publicationState(0, kKiplVendorModelId, kOwn), KiplPublicationState.ours);
        expect(rec.mapPages, hasLength(1));
        expect(rec.notes[kNoteHealth], 'ok');
        expect(rec.notes[kNoteStepsDone], 16);
        expect(rec.notes[kNoteKipl], true);
      });
    });

    test('V0.7.0: the Scene Server + Scene Setup Server of element 0 are bound to the app key after the device '
        'binds, with no publication; a V0.6.x page 0 (no Scene models) gets no scene bind', () {
      const sceneModels = [KiplModelRef(0, kSigSceneServer), KiplModelRef(0, kSigSceneSetupServer)];
      const devicePublications = [
        'publish 0010 02e50001 -> 0001',
        'publish 0011 1000 -> 0001',
        'publish 0012 1000 -> 0001',
        'publish 0013 1000 -> 0001',
        'publish 0014 1000 -> 0001',
      ];

      // V0.7.0 (the fixture): element 0 = Config, Health, Scene, Scene Setup Server + the vendor DP model
      fakeAsync((async) {
        final h = Harness(async);
        final comp = h.fake.nodeAt(kNode)!.composition;
        expect(comp.elements[0].sigModels,
            [kSigConfigurationServer, kSigHealthServer, kSigSceneServer, kSigSceneSetupServer]);
        expect(comp.elements[0].vendorModels, [kKiplVendorModelId]);
        expect(modelsToConfigure(comp), [
          const KiplModelRef(0, kKiplVendorModelId),
          for (var e = 1; e <= 4; e++) KiplModelRef(e, kSigGenericOnOffServer),
          ...sceneModels,
        ]);
        expect(modelsToPublish(comp), [
          const KiplModelRef(0, kKiplVendorModelId),
          for (var e = 1; e <= 4; e++) KiplModelRef(e, kSigGenericOnOffServer),
        ]);

        final result = h.run();
        final texts = h.fake.texts();
        final lastDeviceBind = texts.indexOf('bind 0014 1000');
        expect(texts.sublist(lastDeviceBind + 1, lastDeviceBind + 4),
            ['bind 0010 1203', 'bind 0010 1204', 'publish 0010 02e50001 -> 0001'],
            reason: 'the scene binds come after the device binds, before the publications');
        expect(texts.where((t) => t == 'bind 0010 1203' || t == 'bind 0010 1204'), hasLength(2),
            reason: 'each sent once');
        expect(h.fake.texts({'publish'}), devicePublications, reason: 'no Publication Set for the scene models');
        expect(result.complete, isTrue);
        expect(result.health, NodeHealth.ok);
        expect(result.models, containsAll(sceneModels));
        expect(result.boundModels, containsAll(sceneModels));
        expect(result.failedBinds, isEmpty);
        expect(result.elementReady(0), isTrue);
        final rec = h.record;
        for (final m in sceneModels) {
          expect(rec.isBound(0, m.modelId), isTrue, reason: '$m bound to the app key');
          expect(rec.bind(0, m.modelId)!.status, kStatusSuccess);
          expect(rec.publication(0, m.modelId)!.status, isNull, reason: '$m: no Publication Status, none was set');
          expect(rec.publicationState(0, m.modelId, kOwn), KiplPublicationState.none);
        }
      });

      // V0.6.x: the same page 0 without the two Scene models = the V0.6.0 golden of C-6.4 (46 B, CRC DEBB54B1)
      fakeAsync((async) {
        final page0 = benchMesh4Page0V06x();
        expect(page0, hasLength(46));
        expect(kiplCrc32(page0), 0xDEBB54B1);
        final h = Harness(async, node: benchMesh4V06x());
        final comp = h.fake.nodeAt(kNode)!.composition;
        expect(comp.elements[0].sigModels, [kSigConfigurationServer, kSigHealthServer]);
        expect(comp.layoutHash(), 0xAA64A237, reason: 'the same device layout');

        final result = h.run();
        expect(h.fake.texts(), [
          for (final t in kBench4HappyPath)
            if (t != 'bind 0010 1203' && t != 'bind 0010 1204') t,
        ]);
        expect(h.fake.texts().where((t) => t.contains(' 1203') || t.contains(' 1204')), isEmpty,
            reason: 'no scene bind (nor publication) on a node without Scene models');
        expect(h.fake.texts({'publish'}), devicePublications);
        expect(result.requests, 13);
        expect(result.stepsTotal, 14);
        expect(result.stepsDone, 14);
        expect(result.models, hasLength(5));
        expect(result.complete, isTrue);
        expect(result.health, NodeHealth.ok);
        for (final m in sceneModels) {
          expect(h.record.bind(0, m.modelId), isNull);
        }
      });
    });

    test('a bind with 3 timeouts: not bound, no trace, 1.5 s quiet gap observed, tile failed', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.fake.script('bind 0012 1000', [null, null, null]);
        final result = h.run();

        final binds = h.fake.requests.where((r) => r.text == 'bind 0012 1000').toList();
        expect(binds, hasLength(3));
        // each timed-out attempt waits 4 s, then the quiet gap of 1.5 s before the next request
        final timeout = kPolicyModelAppBind.timeout;
        for (var i = 1; i < binds.length; i++) {
          expect(binds[i].at - binds[i - 1].at, greaterThanOrEqualTo(timeout + kQuietGapAfterTimeout));
        }
        final after = h.fake.requests[h.fake.requests.indexOf(binds.last) + 1];
        expect(after.text, 'bind 0013 1000');
        expect(after.at - binds.last.at, greaterThanOrEqualTo(timeout + kQuietGapAfterTimeout));

        final rec = h.record;
        expect(rec.isBound(2, kSigGenericOnOffServer), isFalse);
        expect(rec.bind(2, kSigGenericOnOffServer), isNull, reason: 'no answer is never recorded');
        expect(result.failedBinds, [const KiplModelRef(2, kSigGenericOnOffServer)]);
        expect(result.elementReady(2), isFalse);
        expect(result.elementReady(3), isTrue);
        expect(h.fake.texts(), isNot(contains('publish 0012 1000 -> 0001')), reason: 'only bound models publish');
        expect(result.complete, isFalse);
        expect(rec.configComplete, isFalse);
        expect(result.health, NodeHealth.incomplete);
        expect(result.stepsDone, 14, reason: 'bind and publication of element 2 not done');
        expect(result.stepsTotal, 16);
      });
    });

    test('bind status 0x03 -> AppKey Add again, then the bind again', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.fake.script('bind 0011 1000', [kStatusInvalidAppKeyIndex, kStatusSuccess]);
        final result = h.run();

        expect(h.fake.texts().take(7).toList(), [
          'appKeyAdd 0010',
          'bind 0010 02e50001',
          'mapGet 0010 p0',
          'bind 0011 1000',
          'appKeyAdd 0010',
          'bind 0011 1000',
          'bind 0012 1000',
        ]);
        expect(result.complete, isTrue);
        expect(h.record.isBound(1, kSigGenericOnOffServer), isTrue);
      });
    });

    test('bind status 0x02 -> composition mismatch: stop, no publications', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.fake.script('bind 0013 1000', [kStatusInvalidModel]);
        final result = h.run();

        expect(result.stop, ConfigStop.compositionMismatch);
        expect(result.health, NodeHealth.mismatch);
        expect(result.complete, isFalse);
        expect(h.fake.texts({'publish'}), isEmpty);
        expect(h.fake.texts().last, 'bind 0013 1000');
        final bind = h.record.bind(3, kSigGenericOnOffServer)!;
        expect(bind.bound, isFalse);
        expect(bind.status, kStatusInvalidModel, reason: 'kept for the diagnostics page');
        expect(h.record.notes[kNoteHealth], 'mismatch');
      });
    });

    test('a second run over a complete store -> 0 bind / publish / AppKey requests (MAP page 0 + STATES)', () {
      fakeAsync((async) {
        final h = Harness(async);
        expect(h.run().complete, isTrue);
        final first = h.fake.requests.length;
        // V0.7.0: the scene binds of element 0 are recorded as done too, so they are not sent again
        expect(h.record.isBound(0, kSigSceneServer), isTrue);
        expect(h.record.isBound(0, kSigSceneSetupServer), isTrue);

        final second = h.run();
        expect(h.fake.textsFrom(first), ['mapGet 0010 p0', 'statesGet 0010 p0']);
        expect(second.requests, 2);
        expect(second.complete, isTrue);
        expect(second.health, NodeHealth.ok);
        expect(second.stepsDone, 16);
        expect(second.stepsTotal, 16);

        // the link session's after-connect run (STATES already asked): MAP page 0 only (C-8.4)
        final third = h.fake.requests.length;
        expect(h.run(readStates: false).complete, isTrue);
        expect(h.fake.textsFrom(third), ['mapGet 0010 p0']);
      });
    });

    test('a model that publishes to another address: no Publication Set, foreignPublication', () {
      fakeAsync((async) {
        final node = benchMesh4()..setPublishAddress(2, kSigGenericOnOffServer, 0x0042);
        final h = Harness(async, node: node);
        final result = h.run();

        expect(h.fake.texts({'publish'}), isNot(contains('publish 0012 1000 -> 0001')));
        expect(h.fake.texts({'publish'}), hasLength(4));
        expect(result.foreignPublications, [const KiplModelRef(2, kSigGenericOnOffServer)]);
        expect(h.record.publicationState(2, kSigGenericOnOffServer, kOwn), KiplPublicationState.foreign);
        expect(result.complete, isTrue, reason: 'ours-or-foreign counts as configured');
        expect(result.health, NodeHealth.foreignPublication);
      });
    });

    test('MAP state 0x1B (program changed the device list) -> stale', () {
      fakeAsync((async) {
        final node = FakeNode.kipl(
          uuid: kUuid,
          unicast: kNode,
          devices: const [TestDeviceElement(0x0001), TestDeviceElement(0x0002)],
          state: 0x1B,
          programHash: 0x4D0FF369,
        );
        final h = Harness(async, node: node);
        final result = h.run();

        expect(result.map!.header.stale, isTrue);
        expect(result.health, NodeHealth.stale);
        expect(result.complete, isTrue, reason: 'the old layout still works until the re-add');
        expect(h.record.notes[kNoteHealth], 'stale');
      });
    });

    test('layout hash of the composition != MAP running hash -> mismatch, nothing after the MAP', () {
      fakeAsync((async) {
        final node = FakeNode.kipl(
          uuid: kUuid,
          unicast: kNode,
          devices: const [TestDeviceElement(0x0001), TestDeviceElement(0x0002)],
          runningHash: 0xDEADBEEF,
        );
        final h = Harness(async, node: node);
        final result = h.run();

        expect(result.stop, ConfigStop.layoutMismatch);
        expect(result.health, NodeHealth.mismatch);
        expect(result.complete, isFalse);
        expect(h.fake.texts(), ['appKeyAdd 0010', 'bind 0010 02e50001', 'mapGet 0010 p0']);
      });
    });
  });

  group('more C-10.1 rules', () {
    test('no composition on the phone -> Composition Data Get first, then the normal sequence', () {
      fakeAsync((async) {
        final node = benchMesh4()..compositionKnown = false;
        final h = Harness(async, node: node);
        final result = h.run();

        expect(h.fake.texts().first, 'compositionGet 0010');
        expect(h.fake.texts().skip(1).toList(), kBench4HappyPath);
        expect(result.complete, isTrue);
        expect(result.stepsTotal, 16);
      });
    });

    test('no composition after 2 Composition Data Gets -> noComposition', () {
      fakeAsync((async) {
        final node = benchMesh4()..compositionKnown = false;
        final h = Harness(async, node: node);
        h.fake.script('compositionGet 0010', [null, null]);
        final result = h.run();

        expect(h.fake.texts(), ['compositionGet 0010', 'compositionGet 0010']);
        final gets = h.fake.requests;
        expect(gets[1].at - gets[0].at, kPolicyCompositionGet.timeout + kQuietGapAfterTimeout);
        expect(result.stop, ConfigStop.noComposition);
        expect(result.health, NodeHealth.incomplete);
      });
    });

    test('AppKey Add answered 0x06 -> keyConflict, no binds', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.fake.script('appKeyAdd 0010', [kStatusKeyIndexAlreadyStored]);
        final result = h.run();

        expect(h.fake.texts(), ['appKeyAdd 0010']);
        expect(result.stop, ConfigStop.keyConflict);
        expect(result.complete, isFalse);
      });
    });

    test('bind 0x05 (insufficient resources) -> 500 ms, then the bind again', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.fake.script('bind 0014 1000', [kStatusInsufficientResources, kStatusSuccess]);
        final result = h.run();

        final binds = h.fake.requests.where((r) => r.text == 'bind 0014 1000').toList();
        expect(binds, hasLength(2));
        expect(binds[1].at - binds[0].at, h.fake.answerDelay + kBindRetryWait);
        expect(result.complete, isTrue);
      });
    });

    test('a Publication Status that does not echo this phone is not a success', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.fake.script('publish 0013 1000 -> 0001', [
          const MeshPublicationReply(kStatusSuccess, 0x0042),
          const MeshPublicationReply(kStatusSuccess, 0x0042),
          const MeshPublicationReply(kStatusSuccess, 0x0042),
        ]);
        final result = h.run();

        expect(h.fake.texts().where((t) => t == 'publish 0013 1000 -> 0001'), hasLength(3));
        expect(result.failedPublications, [const KiplModelRef(3, kSigGenericOnOffServer)]);
        expect(result.complete, isFalse);
        expect(h.record.publicationState(3, kSigGenericOnOffServer, kOwn), isNot(KiplPublicationState.ours));
      });
    });

    test('a 20-device node: 3 MAP pages, read once; a later run reads page 0 only (map CRC cached)', () {
      fakeAsync((async) {
        final node = FakeNode.kipl(
          uuid: kUuid,
          unicast: kNode,
          devices: [for (var n = 1; n <= 20; n++) TestDeviceElement(n)],
        );
        final h = Harness(async, node: node);
        final first = h.run();
        expect(h.fake.texts({'mapGet'}), ['mapGet 0010 p0', 'mapGet 0010 p1', 'mapGet 0010 p2']);
        expect(first.map!.devices, hasLength(20));
        expect(first.stepsTotal, 1 + 1 + 21 + 3 + 21 + 1);
        expect(first.stepsDone, first.stepsTotal);
        expect(h.record.mapPages, hasLength(3));

        final from = h.fake.requests.length;
        final second = h.run();
        expect(h.fake.textsFrom(from), ['mapGet 0010 p0', 'statesGet 0010 p0']);
        expect(second.map!.devices, hasLength(20));
        expect(second.stepsDone, second.stepsTotal);
      });
    });

    test('a generic node: every OnOff (+ Level) server bound and published, no MAP, Gets for the states', () {
      fakeAsync((async) {
        final node = FakeNode(
          uuid: kUuid,
          unicast: 0x0020,
          header: {'cid': 0x0059, 'pid': 0x0001, 'vid': 0x0001, 'crpl': 10, 'elementCount': 2},
          elements: [
            {
              'address': 0x0020,
              'locationDescriptor': 0,
              'models': [
                {'modelId': kSigConfigurationServer, 'publishAddress': 0},
                {'modelId': kSigGenericOnOffServer, 'publishAddress': 0},
              ],
            },
            {
              'address': 0x0021,
              'locationDescriptor': 0,
              'models': [
                {'modelId': kSigGenericOnOffServer, 'publishAddress': 0},
                {'modelId': kSigGenericLevelServer, 'publishAddress': 0},
              ],
            },
          ],
        );
        final h = Harness(async, node: node);
        final result = h.run();

        expect(h.fake.texts(), [
          'appKeyAdd 0020',
          'bind 0020 1000',
          'bind 0021 1000',
          'bind 0021 1002',
          'publish 0020 1000 -> 0001',
          'publish 0021 1000 -> 0001',
          'publish 0021 1002 -> 0001',
          'onOffGet 0020',
          'onOffGet 0021',
          'levelGet 0021',
        ]);
        expect(result.isKipl, isFalse);
        expect(result.map, isNull);
        expect(result.complete, isTrue);
        expect(result.health, NodeHealth.ok);
      });
    });

    test('configure() of a node being configured joins the running configuration', () {
      fakeAsync((async) {
        final h = Harness(async);
        NodeConfigResult? a;
        NodeConfigResult? b;
        h.configurator.configure(kUuid).then((r) => a = r);
        async.elapse(const Duration(milliseconds: 100));
        expect(h.configurator.isConfiguring(kUuid), isTrue);
        h.configurator.configure(kUuid.toUpperCase()).then((r) => b = r);
        async.elapse(const Duration(minutes: 1));

        expect(a, isNotNull);
        expect(identical(a, b), isTrue);
        expect(h.fake.texts(), kBench4HappyPath);
        expect(h.configurator.isConfiguring(kUuid), isFalse);
        expect(identical(h.configurator.lastResult(kUuid), a), isTrue);
      });
    });

    test('cancel() stops the run before its next request; a later run resumes where it stopped', () {
      fakeAsync((async) {
        final h = Harness(async);
        NodeConfigResult? result;
        h.configurator.configure(kUuid).then((r) => result = r);
        async.elapse(const Duration(milliseconds: 100)); // AppKey Add + the vendor bind answered
        h.configurator.cancel(kUuid);
        async.elapse(const Duration(minutes: 1));
        expect(result!.stop, ConfigStop.cancelled);
        expect(result!.complete, isFalse);
        final sent = h.fake.requests.length;
        expect(sent, lessThan(15));

        final resumed = h.run();
        expect(resumed.complete, isTrue);
        // V0.7.0: element 0 (0x0010) also has the Scene models, bound after the device binds - not reached
        // before the cancel, so the resumed run binds them (once); the vendor model is not bound again
        expect(h.fake.textsFrom(sent).where((t) => t.startsWith('bind 0010')), ['bind 0010 1203', 'bind 0010 1204'],
            reason: 'the vendor model was already bound');
      });
    });

    test('the link goes down -> noLink, incomplete', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.fake.linkUp = false;
        final result = h.run();
        expect(result.stop, ConfigStop.noLink);
        expect(result.health, NodeHealth.incomplete);
        expect(h.fake.requests, isEmpty);
      });
    });

    test('a node the network does not know -> noNode, no request', () {
      fakeAsync((async) {
        final h = Harness(async);
        final result = h.run(uuid: '11111111-2222-3333-4444-555555555555');
        expect(result.stop, ConfigStop.noNode);
        expect(h.fake.requests, isEmpty);
      });
    });

    test('a changed unicast (provisioned again) forgets binds and publications, keeps labels', () {
      fakeAsync((async) {
        final h = Harness(async);
        expect(h.run().complete, isTrue);
        h.store.setLabel(kUuid, const KiplDeviceId(kDevSwitch, 1), 'Hall');
        // the same board, provisioned again at another address
        final moved = FakeNode.fromFixture(loadContractFixtures().firstWhere((f) => f.name == 'bench_mesh4'),
            uuid: kUuid, unicast: 0x0030);
        h.fake.nodes.clear();
        h.fake.addNode(moved);
        final from = h.fake.requests.length;
        final result = h.run();
        expect(result.complete, isTrue);
        expect(h.fake.textsFrom(from), hasLength(15));
        expect(h.fake.textsFrom(from).first, 'appKeyAdd 0030');
        expect(h.record.unicast, 0x0030);
        expect(h.record.labelOf(const KiplDeviceId(kDevSwitch, 1)), 'Hall');
      });
    });

    test('a node removed while it is being configured does not come back with the last save', () {
      fakeAsync((async) {
        final h = Harness(async);
        NodeConfigResult? result;
        h.configurator.configure(kUuid).then((r) => result = r);
        async.elapse(const Duration(milliseconds: 100));
        expect(h.store.record(kUuid), isNotNull);
        h.store.forget(kUuid); // the user removed the panel meanwhile
        h.configurator.cancel(kUuid);
        async.elapse(const Duration(minutes: 1));
        expect(result, isNotNull);
        expect(h.store.record(kUuid), isNull);
        expect(h.store.backend.keys, isEmpty);
      });
    });

    test('progress: every report counts up to the total; the steps are reported in order', () {
      fakeAsync((async) {
        final h = Harness(async);
        final steps = <ConfigStep>[];
        h.configurator.configure(kUuid, progress: (step, done, total) => steps.add(step));
        async.elapse(const Duration(minutes: 1));
        expect(h.progress, isEmpty, reason: 'only the listener passed to configure() is called');
        expect(steps.first, ConfigStep.composition);
        expect(steps.last, ConfigStep.states);
        // binds: vendor, OnOff 1..4, Scene + Scene Setup Server (V0.7.0); publications: all but the scene models
        expect(steps.where((s) => s == ConfigStep.bind), hasLength(7));
        expect(steps.where((s) => s == ConfigStep.publication), hasLength(5));
        expect(steps.where((s) => s == ConfigStep.map), hasLength(1));
      });
    });

    test('modelsToConfigure: KIPL vendor model first, then OnOff / Level per device element', () {
      final node = FakeNode.kipl(
        uuid: kUuid,
        unicast: kNode,
        devices: const [TestDeviceElement(0x0001), TestDeviceElement(0x002C, level: true)],
      );
      expect(modelsToConfigure(node.composition), const [
        KiplModelRef(0, kKiplVendorModelId),
        KiplModelRef(1, kSigGenericOnOffServer),
        KiplModelRef(2, kSigGenericOnOffServer),
        KiplModelRef(2, kSigGenericLevelServer),
      ]);
    });

    test('configHealth: mismatch > stale > incomplete > dropped > foreign > ok', () {
      expect(configHealth(stop: ConfigStop.layoutMismatch, map: null, complete: true, foreign: true),
          NodeHealth.mismatch);
      expect(configHealth(stop: ConfigStop.none, map: null, complete: false, foreign: true), NodeHealth.incomplete);
      expect(configHealth(stop: ConfigStop.none, map: null, complete: true, foreign: true),
          NodeHealth.foreignPublication);
      expect(configHealth(stop: ConfigStop.none, map: null, complete: true, foreign: false), NodeHealth.ok);
    });
  });

  group('fix_lumflux (review_lumflux R1, R3, R9)', () {
    test('R1: the Nordic library placeholders after PB-GATT provisioning (N+1 elements, no models, header '
        'ids null) are no composition: Composition Data Get first, then the 15 requests (16 in all)', () {
      fakeAsync((async) {
        final node = benchMesh4()..compositionKnown = false;
        final h = Harness(async, node: node);
        expect(h.fake.placeholdersBeforeComposition, isTrue, reason: 'the fake plays the library');
        List<Map>? elements;
        Object? composition = 'not loaded';
        h.fake.rawElements(kUuid).then((e) => elements = e);
        h.configurator.loadComposition(kUuid).then((c) => composition = c);
        async.flushMicrotasks();
        expect(elements, hasLength(5), reason: 'the library reports 5 placeholder elements');
        expect(elements!.every((e) => (e['models'] as List).isEmpty), isTrue);
        expect(composition, isNull, reason: 'placeholders are no composition');

        final result = h.run();
        expect(h.fake.texts(), ['compositionGet 0010', ...kBench4HappyPath]);
        expect(result.requests, 16);
        expect(result.complete, isTrue);
        expect(result.isKipl, isTrue);
        expect(result.models, hasLength(7), reason: 'vendor, OnOff 1..4, Scene + Scene Setup Server');
      });
    });

    test('R1: placeholders and no answer to the Composition Data Gets -> noComposition, NOT complete '
        '(it was "complete" with zero models before the fix)', () {
      fakeAsync((async) {
        final node = benchMesh4()..compositionKnown = false;
        final h = Harness(async, node: node);
        h.fake.script('compositionGet 0010', [null, null]);
        final result = h.run();
        expect(h.fake.texts(), ['compositionGet 0010', 'compositionGet 0010']);
        expect(result.stop, ConfigStop.noComposition);
        expect(result.complete, isFalse);
        expect(h.record.configComplete, isFalse);
        expect(result.health, NodeHealth.incomplete);
      });
    });

    test('R3: the after-connect re-check of a complete node that does not answer (powered off) keeps it '
        'complete, with its cached MAP and its last health and progress', () {
      fakeAsync((async) {
        final h = Harness(async);
        final first = h.run();
        expect(first.complete, isTrue);
        h.fake.nodeAt(kNode)!.silent = true;
        final from = h.fake.requests.length;
        final again = h.run(readStates: false); // as MeshLinkSession.onConnected re-checks it

        expect(h.fake.textsFrom(from), ['mapGet 0010 p0', 'mapGet 0010 p0', 'mapGet 0010 p0']);
        expect(again.complete, isTrue);
        expect(again.health, NodeHealth.ok);
        expect(again.map, isNotNull, reason: 'the cached MAP');
        expect(again.map!.header.runningHash, 0xAA64A237);
        final rec = h.record;
        expect(rec.configComplete, isTrue);
        expect(rec.notes[kNoteHealth], 'ok');
        expect(rec.notes[kNoteStepsDone], 16);
        expect(rec.notes[kNoteStepsTotal], 16);
      });
    });

    test('R3: a re-check cut by a link loss (noLink) or a cancel keeps the node complete', () {
      fakeAsync((async) {
        final h = Harness(async);
        expect(h.run().complete, isTrue);
        h.fake.linkUp = false;
        final down = h.run(readStates: false);
        expect(down.stop, ConfigStop.noLink);
        expect(down.complete, isTrue);
        expect(h.record.configComplete, isTrue);

        h.fake.linkUp = true;
        h.fake.nodeAt(kNode)!.silent = true;
        NodeConfigResult? cut;
        h.configurator.configure(kUuid, readStates: false).then((r) => cut = r);
        async.elapse(const Duration(seconds: 1)); // MAP GET page 0 in flight
        h.configurator.cancel(kUuid);
        async.elapse(const Duration(minutes: 1));
        expect(cut!.stop, ConfigStop.cancelled);
        expect(cut!.complete, isTrue);
        expect(h.record.configComplete, isTrue);
      });
    });

    test('R3 control: a re-check that DID get an answer still counts (another layout -> mismatch)', () {
      fakeAsync((async) {
        final h = Harness(async);
        expect(h.run().complete, isTrue);
        // the panel now runs another layout: the MAP answers with another running hash
        final other = FakeNode.kipl(
            uuid: kUuid, unicast: kNode, devices: const [TestDeviceElement(0x0001)], runningHash: 0x12345678);
        h.fake.nodeAt(kNode)!.mapPages = other.mapPages;
        final again = h.run(readStates: false);
        expect(again.stop, ConfigStop.layoutMismatch);
        expect(again.complete, isFalse);
        expect(again.health, NodeHealth.mismatch);
        expect(h.record.configComplete, isFalse);
        expect(h.record.notes[kNoteHealth], 'mismatch');
      });
    });

    test('R9: configure() right after a cancel (link lost, fast reconnect) does not join the cancelled run: '
        'it waits for it to end, then configures the node', () {
      fakeAsync((async) {
        final h = Harness(async);
        NodeConfigResult? old;
        NodeConfigResult? fresh;
        h.configurator.configure(kUuid).then((r) => old = r);
        async.elapse(const Duration(milliseconds: 10)); // AppKey Add in flight
        h.configurator.cancel(kUuid); // MeshLinkSession.onDisconnected
        h.configurator.configure(kUuid).then((r) => fresh = r); // the next onConnected
        expect(h.configurator.isConfiguring(kUuid), isTrue);
        async.elapse(const Duration(minutes: 1));

        expect(old!.stop, ConfigStop.cancelled);
        expect(fresh, isNotNull);
        expect(identical(old, fresh), isFalse);
        expect(fresh!.stop, ConfigStop.none);
        expect(fresh!.complete, isTrue);
        expect(h.record.configComplete, isTrue);
        expect(identical(h.configurator.lastResult(kUuid), fresh), isTrue);
        expect(h.configurator.isConfiguring(kUuid), isFalse);
      });
    });

    test('R9: a cancel while a new run waits behind a cancelled one cancels that run too; a configure() '
        'after that queues a fresh run', () {
      fakeAsync((async) {
        final h = Harness(async);
        NodeConfigResult? waiting;
        NodeConfigResult? last;
        h.configurator.configure(kUuid);
        async.elapse(const Duration(milliseconds: 10));
        h.configurator.cancel(kUuid);
        h.configurator.configure(kUuid).then((r) => waiting = r);
        h.configurator.cancel(kUuid); // e.g. the link drops again, or the user cancels the setup
        async.elapse(const Duration(milliseconds: 10));
        expect(h.fake.requests, hasLength(1), reason: 'only the AppKey Add that was in flight');
        h.configurator.configure(kUuid).then((r) => last = r); // the next connect
        async.elapse(const Duration(minutes: 1));
        expect(waiting!.stop, ConfigStop.cancelled);
        expect(last!.stop, ConfigStop.none);
        expect(last!.complete, isTrue);
      });
    });

    test('a run that skips the states, joined by a caller that wants them, reads them', () {
      fakeAsync((async) {
        final h = Harness(async);
        expect(h.run().complete, isTrue);
        final from = h.fake.requests.length;
        NodeConfigResult? a;
        NodeConfigResult? b;
        h.configurator.configure(kUuid, readStates: false).then((r) => a = r);
        async.elapse(const Duration(milliseconds: 10));
        h.configurator.configure(kUuid).then((r) => b = r);
        async.elapse(const Duration(minutes: 1));
        expect(identical(a, b), isTrue);
        expect(h.fake.textsFrom(from), ['mapGet 0010 p0', 'statesGet 0010 p0']);
        expect(a!.states, isNotNull);
      });
    });
  });
}
