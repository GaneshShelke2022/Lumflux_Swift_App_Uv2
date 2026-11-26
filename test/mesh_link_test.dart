// mesh_link_test.dart - Lumflux Swift 1.1.0 (V0.6.0): MeshLink (proxy choice, connect, watchdog,
// reconnect schedule, PDU send queue) and MeshLinkSession (after-connect sequence, reachability) -
// design 4.7, contract C-10.4 - against a fake BLE backend and FakeMeshRequests, in fake time.

import 'dart:async';

import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/mesh_link.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_mesh_requests.dart';
import 'kipl_test_support.dart';

Duration ms(int n) => Duration(milliseconds: n);
Duration sec(int n) => Duration(seconds: n);

// The fake's identity checks: byte 0 = advertisement type (0 Network ID, 1 Node Identity),
// byte 1 = 0x42 for this network.
const List<int> kOurNetworkId = [0x00, 0x42, 1, 2, 3, 4, 5, 6, 7];
const List<int> kOtherNetworkId = [0x00, 0x13, 1, 2, 3, 4, 5, 6, 7];
const List<int> kOurNodeIdentity = [0x01, 0x42, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15];

ProxyAdvert advert(String id, {int rssi = -60, List<int> serviceData = kOurNetworkId}) =>
    ProxyAdvert(id: id, name: 'KIPL-2M-${id.substring(id.length - 2)}', rssi: rssi, serviceData: serviceData);

/// A scripted MeshLinkBackend.
class FakeLinkBackend implements MeshLinkBackend {
  FakeLinkBackend(this.elapsed);

  final Duration Function() elapsed;

  /// Everything the link asked of the backend, as "what @ms" (e.g. "connect AA:00:00:00:00:01 @4100").
  final List<String> log = [];

  /// What each connect does, in order: null = success, an Object = that error; both after
  /// [connectTime]. Connects beyond the script succeed.
  final List<Object?> connectScript = [];
  Duration connectTime = ms(300);

  /// How long writing one PDU takes.
  Duration writeTime = ms(10);

  bool scanning = false;
  int scans = 0;
  final List<Duration> scanStarts = [];
  StreamController<ProxyAdvert>? _scan;
  final StreamController<LinkDrop> _drops = StreamController<LinkDrop>.broadcast();
  final StreamController<List<int>> _pdus = StreamController<List<int>>.broadcast();
  final StreamController<String> unprovisioned = StreamController<String>.broadcast();

  /// First bytes of the PDUs written, in order; a PDU starting with 0xEE fails to write, one starting
  /// with 0xAB hangs until [unhang] completes.
  final List<int> written = [];
  int writing = 0;
  int maxWriting = 0;
  final Completer<void> unhang = Completer<void>();

  void _log(String text) => log.add('$text @${elapsed().inMilliseconds}');

  /// The texts of [log] without their times.
  List<String> get texts => [for (final l in log) l.substring(0, l.lastIndexOf(' @'))];

  void advertise(ProxyAdvert a) => _scan?.add(a);

  void drop(String reason) => _drops.add(LinkDrop(reason));

  void createPdu(List<int> pdu) => _pdus.add(pdu);

  @override
  Stream<ProxyAdvert> scanProxies() {
    scans++;
    late final StreamController<ProxyAdvert> c;
    c = StreamController<ProxyAdvert>(onListen: () {
      scanning = true;
      scanStarts.add(elapsed());
      _log('scan');
    }, onCancel: () {
      scanning = false;
      if (identical(_scan, c)) _scan = null;
      _log('scan stop');
    });
    _scan = c;
    return c.stream;
  }

  /// 1.2.1: 0x1827 scans the link started (left-the-mesh check, review_lumflux B4) and whether one runs.
  int unprovisionedScans = 0;
  bool unprovisionedScanning = false;

  @override
  Stream<String> scanUnprovisionedUuids() {
    unprovisionedScans++;
    late final StreamSubscription<String> sub;
    late final StreamController<String> c;
    c = StreamController<String>(onListen: () {
      unprovisionedScanning = true;
      sub = unprovisioned.stream.listen(c.add);
    }, onCancel: () {
      unprovisionedScanning = false;
      return sub.cancel();
    });
    return c.stream;
  }

  @override
  Future<bool> networkIdMatches(List<int> serviceData) async =>
      serviceData.length > 1 && serviceData[0] == 0x00 && serviceData[1] == 0x42;

  @override
  Future<bool> nodeIdentityMatches(List<int> serviceData) async =>
      serviceData.length > 1 && serviceData[0] == 0x01 && serviceData[1] == 0x42;

  @override
  Future<void> connect(ProxyAdvert proxy, Duration timeout) async {
    _log('connect ${proxy.id}');
    final outcome = connectScript.isEmpty ? null : connectScript.removeAt(0);
    await Future<void>.delayed(connectTime);
    if (outcome != null) throw outcome;
  }

  /// 1.2.1 (review_lumflux B2): what refreshDeviceCache answers (false = the link was already down).
  bool refreshClears = true;

  @override
  Future<bool> refreshDeviceCache() async {
    _log('refresh');
    return refreshClears;
  }

  @override
  Future<void> disconnect() async => _log('disconnect');

  @override
  Future<void> release() async => _log('release');

  @override
  Stream<LinkDrop> get drops => _drops.stream;

  @override
  Stream<List<int>> get pdusCreated => _pdus.stream;

  /// 1.9.0 (L-4): the proxies a high-priority connection was asked for (kept apart from [log]); [priorityError] makes
  /// the request throw.
  final List<String> priorityRequests = [];
  Object? priorityError;

  @override
  Future<void> requestHighPriority(ProxyAdvert proxy) async {
    priorityRequests.add(proxy.id);
    final error = priorityError;
    if (error != null) throw error;
  }

  @override
  Future<void> sendPdu(List<int> pdu) async {
    writing++;
    if (writing > maxWriting) maxWriting = writing;
    await Future<void>.delayed(writeTime);
    if (pdu.first == 0xAB) await unhang.future;
    writing--;
    if (pdu.first == 0xEE) throw StateError('write failed');
    written.add(pdu.first);
  }
}

class LinkHarness {
  LinkHarness(this.async) {
    backend = FakeLinkBackend(() => async.elapsed);
    link = MeshLink(
      backend: backend,
      now: async.getClock(DateTime(2026, 10, 16)).now,
      log: (tag, message) => logLines.add('[$tag] $message'),
    );
    link.onEvent = (e) => events.add(e.type);
  }

  final FakeAsync async;
  late final FakeLinkBackend backend;
  late final MeshLink link;
  final List<String> logLines = [];
  final List<MeshLinkEventType> events = [];

  /// Connects to one advertised proxy (1.9.0: 1 s choice window + 300 ms connect; was 4 s).
  void connect({String id = 'AA:00:00:00:00:01'}) {
    link.connectTo();
    async.elapse(ms(100));
    backend.advertise(advert(id));
    async.elapse(sec(5));
    expect(link.isConnected, isTrue, reason: 'connected to $id');
  }
}

// --------------------------------------------------------------------------------------------------
// MeshLinkSession harness: FakeMeshRequests + a real NodeConfigurator and store
// --------------------------------------------------------------------------------------------------

const String kUuid = '00000000-0000-1000-8000-a1b2c3d4e5f6';
const String kGenericUuid = '11111111-2222-3333-4444-555555555555';
const int kNode = 0x0010;

FakeNode benchMesh4() => FakeNode.fromFixture(loadContractFixtures().firstWhere((f) => f.name == 'bench_mesh4'),
    uuid: kUuid, unicast: kNode);

FakeNode genericNode() => FakeNode(
      uuid: kGenericUuid,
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
          ],
        },
      ],
    );

class SessionHarness {
  SessionHarness(this.async, {List<FakeNode>? nodes, Duration checkEvery = kReachabilityCheckEvery}) {
    fake = FakeMeshRequests(elapsed: () => async.elapsed);
    for (final n in nodes ?? [benchMesh4()]) {
      fake.addNode(n);
    }
    store = NodeConfigStore(MapNodeConfigBackend());
    configurator = NodeConfigurator(requests: fake, store: store);
    session = MeshLinkSession(
      requests: fake,
      configurator: configurator,
      nodeUuids: () async => [for (final n in fake.nodes.values) n.uuid],
      now: async.getClock(DateTime(2026, 10, 16)).now,
      checkEvery: checkEvery,
      scanUnprovisioned: (time) async {
        scans.add(async.elapsed);
        await Future<void>.delayed(time);
        return unprovisionedSeen;
      },
    );
    session.onReachChanged = (uuid, reach) => reaches.add((reach, async.elapsed));
  }

  final FakeAsync async;
  late final FakeMeshRequests fake;
  late final NodeConfigStore store;
  late final NodeConfigurator configurator;
  late final MeshLinkSession session;
  final List<(NodeReach, Duration)> reaches = [];
  final List<Duration> scans = [];
  Set<String> unprovisionedSeen = {};
}

/// A second KIPL panel (two lamps) at 0x0030; its UUID ends in the BT MAC 0A:0B:0C:0D:0E:0F.
const String kUuidB = '00000000-0000-1000-8000-0a0b0c0d0e0f';

FakeNode kiplB() => FakeNode.kipl(
    uuid: kUuidB, unicast: 0x0030, devices: const [TestDeviceElement(0x0001), TestDeviceElement(0x0002)]);

/// The Android device id of node kUuid as a proxy (bytes 10..15 of its UUID, C-6.1).
const String kProxyA = 'A1:B2:C3:D4:E5:F6';

/// fix_lumflux R2: the link and the session wired as the app wires them - the configurator and the
/// command engine report every request to the link's watchdog, and the link asks the session to
/// probe it before a rebuild.
class LinkedHarness {
  LinkedHarness(this.async, List<FakeNode> nodes)
      : l = LinkHarness(async),
        s = SessionHarness(async, nodes: nodes) {
    s.configurator.onRequestOutcome = l.link.noteRequestOutcome;
    engine = CommandEngine(requests: s.fake, tapDebounce: Duration.zero)..onRequestOutcome = l.link.noteRequestOutcome;
  }

  final FakeAsync async;
  final LinkHarness l;
  final SessionHarness s;
  late final CommandEngine engine;

  /// An earlier visit: every node answers and gets configured; then that link went away.
  void configureAll() {
    s.session.onConnected();
    async.elapse(sec(30));
    s.session.onDisconnected();
    for (final n in s.fake.nodes.values) {
      expect(s.store.record(n.uuid)?.configComplete, isTrue, reason: '${n.uuid} configured');
    }
  }

  /// Connects the link (proxy = node kUuid) with the session attached.
  void connect() {
    l.link.session = s.session;
    l.connect(id: kProxyA);
  }
}

/// The 15 requests of the bench_mesh4 happy path (as in node_configurator_test.dart). The fixture is a V0.7.0
/// panel: the Scene Server and the Scene Setup Server of element 0 are bound after the device binds, without a
/// publication.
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

void main() {
  group('pure parts', () {
    test('ProxyCandidateSelector: the preferred device wins, else the highest RSSI; ids ignore case', () {
      final s = ProxyCandidateSelector(preferId: 'aa:00:00:00:00:09');
      expect(s.best, isNull);
      s.offer(advert('AA:00:00:00:00:01', rssi: -70), true);
      s.offer(advert('AA:00:00:00:00:02', rssi: -40), false); // rejected: never chosen
      s.offer(advert('AA:00:00:00:00:03', rssi: -65), true);
      expect(s.best!.id, 'AA:00:00:00:00:03');
      s.updateRssi(advert('aa:00:00:00:00:01', rssi: -50));
      expect(s.best!.id, 'AA:00:00:00:00:01');
      expect(s.known('aa:00:00:00:00:02'), isTrue);
      expect(s.preferredFound, isFalse);
      s.offer(advert('AA:00:00:00:00:09', rssi: -95), true);
      expect(s.preferredFound, isTrue);
      expect(s.best!.id, 'AA:00:00:00:00:09');
    });

    test('ReconnectPolicy: 1 s, then every 6 s, every 30 s after 5 failures', () {
      const p = ReconnectPolicy();
      expect([for (var f = 0; f <= 7; f++) p.delayAfter(f).inSeconds], [1, 6, 6, 6, 6, 30, 30, 30]);
    });

    test('PduSendQueue: one write at a time in order; a failed write is logged and the queue goes on', () {
      fakeAsync((async) {
        final backend = FakeLinkBackend(() => async.elapsed);
        final lines = <String>[];
        final q = PduSendQueue(backend.sendPdu, log: (tag, m) => lines.add(m));
        for (final first in [1, 2, 0xEE, 3]) {
          q.add([first, 0, 0]);
        }
        expect(q.pending, 4);
        async.elapse(ms(100));
        expect(backend.written, [1, 2, 3]);
        expect(backend.maxWriting, 1, reason: 'writes never overlap');
        expect(q.sent, 3);
        expect(q.failed, 1);
        expect(q.pending, 0);
        expect(lines.single, contains('not written'));
      });
    });

    test('PduSendQueue.reset drops the PDUs still waiting (link down)', () {
      fakeAsync((async) {
        final backend = FakeLinkBackend(() => async.elapsed);
        final q = PduSendQueue(backend.sendPdu);
        q.add([1]);
        async.flushMicrotasks(); // the first write has started
        q.add([2]);
        q.add([3]);
        q.reset();
        async.elapse(ms(100));
        expect(backend.written, [1]);
      });
    });

    test('nodeUuidOfProxy: Android device id = bytes 10..15 of the node UUID (C-6.1)', () {
      const uuids = ['00000000-0000-1000-8000-A1B2C3D4E5F6', '00000000-0000-1000-8000-010203040506'];
      expect(nodeUuidOfProxy('01:02:03:04:05:06', uuids), uuids[1]);
      expect(nodeUuidOfProxy('a1:b2:c3:d4:e5:f6', uuids), uuids[0]);
      expect(nodeUuidOfProxy('6F1C2B4A-0000-4000-8000-000000000000', uuids), isNull, reason: 'iOS id');
      expect(nodeUuidOfProxy('11:22:33:44:55:66', uuids), isNull);
      expect(uuidFromBytes([0, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6]),
          '00000000000010008000a1b2c3d4e5f6');
    });
  });

  group('MeshLink: proxy choice and connect (C-10.4, design 4.7)', () {
    // 1.9.0 (L-4): the window is 1 s (was 4 s: the second candidate at 3 s, the end at 5 s)
    test('only adverts of this network are candidates; 1 s after the first one the strongest wins', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        bool? ok;
        h.link.connectTo().then((v) => ok = v);
        async.elapse(ms(100));
        expect(h.link.state, MeshLinkState.scanning);
        h.backend.advertise(advert('AA:00:00:00:00:01', rssi: -30, serviceData: kOtherNetworkId));
        h.backend.advertise(advert('AA:00:00:00:00:04', rssi: -20, serviceData: const [])); // no service data
        async.elapse(ms(900)); // t = 1 s
        h.backend.advertise(advert('AA:00:00:00:00:02', rssi: -80)); // first accepted: the window starts
        async.elapse(ms(500)); // t = 1.5 s
        h.backend.advertise(advert('AA:00:00:00:00:03', rssi: -60, serviceData: kOurNodeIdentity));
        h.backend.advertise(advert('AA:00:00:00:00:02', rssi: -50)); // a newer RSSI of a known candidate
        async.elapse(ms(499)); // t = 1.999 s
        expect(h.backend.scanning, isTrue, reason: 'the choice window is still open');
        async.elapse(ms(1)); // t = 2 s
        expect(h.backend.scanning, isFalse);
        async.elapse(sec(1));
        expect(ok, isTrue);
        expect(h.link.isConnected, isTrue);
        expect(h.link.proxy!.id, 'AA:00:00:00:00:02');
        expect(h.backend.texts, ['scan', 'scan stop', 'connect AA:00:00:00:00:02']);
        expect(h.logLines.where((l) => l.contains('rejected: network ID mismatch')), hasLength(2));
        expect(h.events, [MeshLinkEventType.connected]);
      });
    });

    test('the preferred device (just provisioned) ends the scan at once and wins over a stronger one', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.link.connectTo(preferDeviceId: 'aa:00:00:00:00:09', maxScan: sec(30));
        async.elapse(ms(200));
        h.backend.advertise(advert('AA:00:00:00:00:01', rssi: -30));
        async.elapse(ms(300)); // t = 0.5 s
        h.backend.advertise(advert('AA:00:00:00:00:09', rssi: -90, serviceData: kOurNodeIdentity));
        async.elapse(ms(1));
        expect(h.backend.scanning, isFalse);
        async.elapse(sec(1));
        expect(h.link.proxy!.id, 'AA:00:00:00:00:09');
      });
    });

    // 1.2.1 (review_lumflux B2): the cache is cleared BEFORE each disconnect (Android clears it only on a live
    // link); 1.1.0 disconnected first, so this test used to expect 'disconnect', 'refresh'
    test('connect 3 tries, the GATT cache cleared before each disconnect; then connectFailed, next try in 6 s', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.backend.connectScript.addAll([StateError('GATT 133'), StateError('service not found'), StateError('x')]);
        bool? ok;
        h.link.connectTo().then((v) => ok = v);
        async.elapse(ms(100));
        h.backend.advertise(advert('AA:00:00:00:00:01'));
        async.elapse(sec(5)); // 1.9.0: the window ends at 1.1 s (was 4.1 s), three connects of 300 ms
        expect(ok, isFalse);
        expect(h.backend.texts, [
          'scan',
          'scan stop',
          'connect AA:00:00:00:00:01',
          'refresh',
          'disconnect',
          'connect AA:00:00:00:00:01',
          'refresh',
          'disconnect',
          'connect AA:00:00:00:00:01',
          'refresh',
          'disconnect',
        ]);
        expect(h.events, [MeshLinkEventType.connectFailed]);
        expect(h.link.failures, 1);
        expect(h.link.reconnectPending, isTrue);
        // the last attempt ended at 2.0 s (now 5.1 s): the next scan starts 6 s later, at 8.0 s (1.9.0: was 5.0 / 11.0 s)
        async.elapse(ms(2899));
        expect(h.backend.scans, 1);
        async.elapse(ms(1));
        expect(h.backend.scans, 2);
      });
    });

    test('no proxy of this network: 16 s scan, then connectFailed', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        bool? ok;
        h.link.connectTo().then((v) => ok = v);
        h.backend.advertise(advert('AA:00:00:00:00:01', serviceData: kOtherNetworkId));
        async.elapse(ms(15999));
        expect(ok, isNull);
        async.elapse(ms(1));
        expect(ok, isFalse);
        expect(h.events, [MeshLinkEventType.connectFailed]);
      });
    });

    test('connectTo while connected returns true at once; a second call during a connect joins it', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        final results = <bool>[];
        h.link.connectTo().then(results.add);
        h.link.connectTo().then(results.add);
        async.elapse(ms(100));
        h.backend.advertise(advert('AA:00:00:00:00:01'));
        async.elapse(sec(5));
        h.link.connectTo().then(results.add);
        async.flushMicrotasks();
        expect(results, [true, true, true]);
        expect(h.backend.scans, 1);
      });
    });
  });

  group('MeshLink: watchdog, reconnect, release (design 4.7, D4)', () {
    test('a drop while connected = lost: the backend is released, reconnects at 1 s, then 6 s, then 30 s', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.connect();
        final t0 = async.elapsed;
        h.backend.drop('BLE error: GATT 8');
        async.flushMicrotasks();
        expect(h.link.isConnected, isFalse);
        expect(h.events.last, MeshLinkEventType.lost);
        expect(h.backend.texts.last, 'release');
        // nobody advertises any more: every attempt scans 16 s and fails
        async.elapse(sec(200));
        final starts = [for (final s in h.backend.scanStarts.skip(1)) (s - t0).inSeconds];
        expect(starts, [1, 23, 45, 67, 89, 135, 181]);
      });
    });

    test('a drop announced with expectDrop (own node reset) is expectedDrop, not lost', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.connect();
        h.link.expectDrop();
        async.elapse(sec(2));
        h.backend.drop('disconnected');
        async.flushMicrotasks();
        expect(h.events.last, MeshLinkEventType.expectedDrop);
        // the next drop is not expected any more
        h.backend.advertise(advert('AA:00:00:00:00:01'));
        async.elapse(sec(1));
        h.backend.advertise(advert('AA:00:00:00:00:01'));
        async.elapse(sec(5));
        expect(h.link.isConnected, isTrue);
        h.backend.drop('disconnected');
        async.flushMicrotasks();
        expect(h.events.last, MeshLinkEventType.lost);
      });
    });

    test('watchdog: 3 requests in a row without an answer rebuild the link; an answer resets the count', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.connect();
        h.link.noteRequestOutcome(false);
        h.link.noteRequestOutcome(false);
        h.link.noteRequestOutcome(true);
        h.link.noteRequestOutcome(false);
        h.link.noteRequestOutcome(false);
        async.flushMicrotasks();
        expect(h.link.isConnected, isTrue);
        h.link.noteRequestOutcome(false);
        async.flushMicrotasks();
        expect(h.link.isConnected, isFalse);
        expect(h.events.last, MeshLinkEventType.watchdog);
        expect(h.backend.texts.last, 'release');
        async.elapse(sec(1));
        expect(h.backend.scans, 2, reason: 'reconnect after 1 s');
      });
    });

    test('PDUs the library creates while connected are written in order; none after the link is down', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.connect();
        for (final first in [1, 2, 3]) {
          h.backend.createPdu([first, 0]);
        }
        async.elapse(ms(100));
        expect(h.backend.written, [1, 2, 3]);
        expect(h.backend.maxWriting, 1);
        h.link.disconnect();
        async.flushMicrotasks();
        h.backend.createPdu([4]);
        async.elapse(ms(100));
        expect(h.backend.written, [1, 2, 3]);
        expect(h.link.pduQueue.sent, 3);
      });
    });

    test('release() (provisioning): no automatic reconnect until resume(); then 1 s', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.connect();
        h.link.release();
        async.flushMicrotasks();
        expect(h.link.isConnected, isFalse);
        expect(h.backend.texts.last, 'release');
        async.elapse(sec(120));
        expect(h.backend.scans, 1);
        h.link.resume();
        async.elapse(sec(1));
        expect(h.backend.scans, 2);
      });
    });

    test('release() during a connect waits for the attempt to end; no failure event, no reconnect', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.backend.connectTime = sec(3);
        bool? ok;
        h.link.connectTo(preferDeviceId: 'AA:00:00:00:00:01').then((v) => ok = v);
        async.elapse(ms(100));
        h.backend.advertise(advert('AA:00:00:00:00:01')); // preferred: connect starts at once
        async.elapse(ms(900)); // t = 1 s, the connect runs until 3.1 s
        var released = false;
        h.link.release().then((_) => released = true);
        async.elapse(ms(2099));
        expect(released, isFalse, reason: 'the BLE connect of the link is still running');
        async.elapse(ms(1));
        expect(released, isTrue);
        expect(ok, isFalse);
        expect(h.link.isConnected, isFalse);
        expect(h.events, isEmpty);
        expect(h.backend.texts.last, 'release');
        async.elapse(sec(60));
        expect(h.backend.scans, 1);
      });
    });

    test('a user disconnect stops automatic reconnects', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.connect();
        h.link.disconnect();
        async.elapse(sec(60));
        expect(h.link.isConnected, isFalse);
        expect(h.backend.scans, 1);
        expect(h.events, [MeshLinkEventType.connected]);
      });
    });

    test('the session hears of every connect and disconnect', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        final s = SessionHarness(async);
        h.link.session = s.session;
        h.connect();
        async.elapse(sec(2));
        expect(s.fake.texts().first, 'sendStatesGet 0010 p0', reason: 'first PDU after the connect (C-10.4)');
        expect(s.session.isActive(kUuid), isTrue);
        h.backend.drop('disconnected');
        async.flushMicrotasks();
        expect(s.session.isActive(kUuid), isFalse);
      });
    });
  });

  group('MeshLinkSession (design 4.7)', () {
    test('after a connect: STATES GET to every KIPL node and OnOff Gets to generic servers first, '
        'then the configurator node by node', () {
      fakeAsync((async) {
        final h = SessionHarness(async, nodes: [benchMesh4(), genericNode()]);
        final configured = <String>[];
        h.session.onConfigured = (uuid, result) => configured.add('$uuid ${result.health.name}');
        h.session.onConnected();
        async.elapse(sec(30));
        final texts = h.fake.texts();
        expect(texts.take(3).toList(), ['sendStatesGet 0010 p0', 'sendOnOffGet 0020', 'sendOnOffGet 0021']);
        expect(texts.skip(3).take(15).toList(), kBench4HappyPath);
        expect(texts.skip(18).first, 'appKeyAdd 0020');
        expect(configured, ['$kUuid ok', '$kGenericUuid ok']);
        expect(h.session.nodes.map((n) => n.isKipl), [true, false]);
      });
    });

    test('the next connect: STATES GET, then MAP page 0 of the complete KIPL node; nothing for the '
        'complete generic node', () {
      fakeAsync((async) {
        final h = SessionHarness(async, nodes: [benchMesh4(), genericNode()]);
        h.session.onConnected();
        async.elapse(sec(30));
        h.session.onDisconnected();
        final from = h.fake.requests.length;
        h.session.onConnected();
        async.elapse(sec(30));
        expect(h.fake.textsFrom(from),
            ['sendStatesGet 0010 p0', 'sendOnOffGet 0020', 'sendOnOffGet 0021', 'mapGet 0010 p0']);
      });
    });

    // fix_lumflux R2: the reachability timer starts right after the STATES GETs of a connect (before
    // the configuration), so its 15 s checks run on a grid from the connect, not from the last answer
    test('reachability: active -> silent after 75 s -> polled every 30 s after 60 s of silence -> '
        'unreachable after 2 misses -> left the mesh when its UUID advertises unprovisioned', () {
      fakeAsync((async) {
        final h = SessionHarness(async);
        h.unprovisionedSeen = {normalizeNodeUuid(kUuid)};
        h.session.onConnected();
        async.elapse(sec(1)); // configured; its last answer (STATES) was heard at 0.60 s (15 requests x 40 ms)
        expect(h.session.isActive(kUuid), isTrue);
        final lastHeard = h.fake.requests.last.at + h.fake.answerDelay;
        h.fake.nodes.values.single.silent = true; // the node goes quiet
        async.elapse(sec(240));

        expect(h.reaches.map((r) => r.$1),
            [NodeReach.active, NodeReach.silent, NodeReach.unreachable, NodeReach.leftMesh]);
        // checked every 15 s: silent at the first check 75 s or more after the last answer
        final silentAfter = h.reaches[1].$2 - lastHeard;
        expect(silentAfter, greaterThanOrEqualTo(kReachableWithin));
        expect(silentAfter, lessThan(kReachableWithin + kReachabilityCheckEvery));
        final polls = [
          for (final r in h.fake.requests)
            if (r.text == 'statesGet 0010 p0' && r.at > sec(1)) r.at,
        ];
        expect(polls.first - lastHeard, greaterThanOrEqualTo(kSilentAfter));
        expect(polls.first - lastHeard, lessThan(kSilentAfter + kReachabilityCheckEvery));
        expect(polls[1] - polls[0], kSilentPollEvery);
        expect(h.reaches[2].$2 - polls[1], sec(3), reason: 'unreachable when the 2nd poll times out');
        expect(h.scans, hasLength(1));
        expect(h.scans.single - h.reaches[2].$2, greaterThanOrEqualTo(kUnreachableScanAfter));
        expect(h.reaches[3].$2 - h.scans.single, kUnreachableScanTime);
        expect(h.session.isActive(kUuid), isFalse);
      });
    });

    test('an unreachable node that is heard again is active again; no left-the-mesh scan', () {
      fakeAsync((async) {
        final h = SessionHarness(async);
        h.session.onConnected();
        async.elapse(sec(1));
        h.fake.nodes.values.single.silent = true;
        async.elapse(sec(120));
        expect(h.session.reachOf(kUuid), NodeReach.unreachable);
        h.fake.emitOnOff(0x0012, true); // a key press published by element 2
        async.flushMicrotasks();
        expect(h.session.reachOf(kUuid), NodeReach.active);
        async.elapse(sec(60));
        expect(h.scans, isEmpty);
      });
    });

    test('a node whose key presses go to another phone gets STATES every 30 s in the foreground only', () {
      fakeAsync((async) {
        final node = benchMesh4()..setPublishAddress(1, kSigGenericOnOffServer, 0x0042);
        final h = SessionHarness(async, nodes: [node]);
        h.session.onConnected();
        async.elapse(sec(1));
        expect(h.configurator.lastResult(kUuid)!.health, NodeHealth.foreignPublication);
        bool polled(Duration from, Duration to) =>
            h.fake.requests.any((r) => r.text == 'statesGet 0010 p0' && r.at > from && r.at <= to);
        async.elapse(sec(30));
        expect(polled(sec(1), sec(31)), isTrue, reason: 'the first poll does not wait for silence');
        h.session.setForeground(false);
        final from = async.elapsed;
        // the node keeps answering, so it never becomes silent: no polls in the background
        async.elapse(sec(50));
        expect(polled(from, async.elapsed), isFalse);
      });
    });

    test('a disconnect stops the timers and cancels a running configuration', () {
      fakeAsync((async) {
        final h = SessionHarness(async);
        NodeConfigResult? result;
        h.session.onConfigured = (uuid, r) => result = r;
        h.session.onConnected();
        async.elapse(ms(100));
        h.session.onDisconnected();
        async.elapse(sec(1));
        expect(result!.stop, ConfigStop.cancelled);
        final sent = h.fake.requests.length;
        async.elapse(const Duration(minutes: 5));
        expect(h.fake.requests.length, sent, reason: 'no polls while the link is down');
        expect(h.session.isActive(kUuid), isFalse);
      });
    });

    test('foreground resume: STATES GET to every KIPL node', () {
      fakeAsync((async) {
        final h = SessionHarness(async);
        h.session.onConnected();
        async.elapse(sec(1));
        final from = h.fake.requests.length;
        h.session.onResume();
        async.flushMicrotasks();
        expect(h.fake.textsFrom(from), ['sendStatesGet 0010 p0']);
      });
    });
  });

  group('fix_lumflux (review_lumflux R1, R2, R3, R4)', () {
    test('R1: the library placeholders of a node just provisioned are no composition; such a node is '
        'configured after a connect even when an old record calls it complete', () {
      fakeAsync((async) {
        final node = benchMesh4()..compositionKnown = false;
        final h = SessionHarness(async, nodes: [node]);
        // a record marked complete by the R1 bug (no models, no Composition Get)
        h.store.ensureGeneration(kUuid, kNode).then((rec) => h.store.save(rec..configComplete = true));
        h.session.refreshNodes();
        async.flushMicrotasks();
        expect(h.session.nodes.single.elementCount, 0, reason: '5 placeholder elements are no composition');
        expect(h.session.nodes.single.isKipl, isFalse);

        h.session.onConnected();
        async.elapse(sec(30));
        expect(h.fake.texts(), [
          'compositionGet 0010',
          ...kBench4HappyPath.where((t) => !t.startsWith('statesGet')), // STATES: the record said complete
        ]);
        expect(h.store.record(kUuid)!.configComplete, isTrue);
        expect(h.session.nodes.single.isKipl, isTrue);
        expect(h.session.nodes.single.elementCount, 5);
      });
    });

    test('R2: one silent panel among answering ones - the link stays up, the panel becomes unreachable, '
        'then left the mesh; it stays configured (R3)', () {
      fakeAsync((async) {
        final h = LinkedHarness(async, [benchMesh4(), kiplB()]);
        h.s.unprovisionedSeen = {normalizeNodeUuid(kUuidB)};
        h.configureAll();
        h.s.fake.nodeAt(0x0030)!.silent = true; // panel B is switched off
        h.connect();
        async.elapse(sec(300));

        expect(h.l.link.isConnected, isTrue);
        expect(h.l.events, [MeshLinkEventType.connected], reason: 'no watchdog rebuild, no loss');
        expect(h.l.backend.scans, 1);
        expect(h.l.logLines.where((l) => l.contains('probing the link')), isNotEmpty,
            reason: "B's 3 unanswered MAP GETs made the link suspect");
        expect(h.s.fake.texts().where((t) => t == 'mapGet 0030 p0').length, greaterThanOrEqualTo(3));
        expect(h.s.session.reachOf(kUuidB), NodeReach.leftMesh);
        expect(h.s.session.reachOf(kUuid), NodeReach.active);
        expect(h.s.store.record(kUuidB)!.configComplete, isTrue);
        expect(h.s.configurator.lastResult(kUuidB)!.health, NodeHealth.ok);
      });
    });

    test('R2: two taps on a tile of a silent panel do not rebuild the link while another node answers', () {
      fakeAsync((async) {
        final h = LinkedHarness(async, [benchMesh4(), kiplB()]);
        h.configureAll();
        h.connect();
        async.elapse(sec(5)); // the after-connect re-checks are done, both panels answered
        h.s.fake.nodeAt(0x0030)!.silent = true;
        final tile = BasicCommandTile(nodeUnicastAddress: 0x0030, elementAddress: 0x0031);
        h.engine.setTiles([tile]);
        final from = h.s.fake.requests.length;
        final outcomes = <CommandOutcome>[];
        h.engine.setOnOff(tile, true).then((r) => outcomes.add(r.outcome));
        async.elapse(sec(5));
        h.engine.setOnOff(tile, false).then((r) => outcomes.add(r.outcome));
        async.elapse(sec(10));

        expect(outcomes, [CommandOutcome.noAnswer, CommandOutcome.noAnswer], reason: '4 attempts unanswered');
        expect(h.l.link.isConnected, isTrue);
        expect(h.l.events, [MeshLinkEventType.connected]);
        expect(h.s.fake.textsFrom(from).where((t) => t == 'statesGet 0010 p0'), hasLength(1),
            reason: 'the probe asked the proxy node A once, and it answered');
      });
    });

    test('R2: a link over which no node answers any more is still rebuilt', () {
      fakeAsync((async) {
        final h = LinkedHarness(async, [benchMesh4(), kiplB()]);
        h.configureAll();
        h.connect();
        async.elapse(sec(5));
        for (final n in h.s.fake.nodes.values) {
          n.silent = true;
        }
        final from = h.s.fake.requests.length;
        for (var i = 0; i < 3; i++) {
          h.l.link.noteRequestOutcome(false);
        }
        async.elapse(sec(5));
        expect(h.l.link.isConnected, isTrue, reason: 'the probe still waits for B');
        async.elapse(sec(2));
        expect(h.l.link.isConnected, isFalse);
        expect(h.l.events.last, MeshLinkEventType.watchdog);
        expect(h.s.fake.textsFrom(from), ['statesGet 0010 p0', 'statesGet 0030 p0'],
            reason: 'the proxy node first, then the node heard last');
      });
    });

    test('R2: probeLink - the proxy node first (Composition Data Get while it was never heard), then the '
        'nodes heard last; false when none answers or nothing is known', () {
      fakeAsync((async) {
        final h = SessionHarness(async, nodes: [benchMesh4(), kiplB()], checkEvery: const Duration(hours: 1));
        for (final n in h.fake.nodes.values) {
          n.silent = true;
        }
        h.session.onConnected();
        async.elapse(sec(60)); // nobody answers: both configurations give up, nobody was heard

        bool? alive;
        var from = h.fake.requests.length;
        h.session.probeLink().then((v) => alive = v);
        async.flushMicrotasks();
        expect(alive, isFalse, reason: 'no proxy node known and nobody heard');
        expect(h.fake.textsFrom(from), isEmpty);

        h.fake.nodeAt(kNode)!.silent = false;
        from = h.fake.requests.length;
        alive = null;
        h.session.probeLink(proxyId: kProxyA).then((v) => alive = v);
        async.elapse(sec(15));
        expect(alive, isTrue);
        expect(h.fake.textsFrom(from), ['compositionGet 0010'], reason: 'device key: no AppKey needed');

        h.fake.nodeAt(kNode)!.silent = true;
        h.fake.nodeAt(0x0030)!.silent = false;
        h.fake.emitOnOff(0x0031, true); // B is heard
        async.flushMicrotasks();
        from = h.fake.requests.length;
        alive = null;
        h.session.probeLink(proxyId: kProxyA).then((v) => alive = v);
        async.elapse(sec(15));
        expect(alive, isTrue);
        expect(h.fake.textsFrom(from), ['compositionGet 0010', 'statesGet 0030 p0']);

        h.fake.nodeAt(0x0030)!.silent = true;
        alive = null;
        h.session.probeLink(proxyId: kProxyA).then((v) => alive = v);
        async.elapse(sec(15));
        expect(alive, isFalse);
      });
    });

    test('R4: PduSendQueue.reset after a hung write - the next PDUs do not wait behind it', () {
      fakeAsync((async) {
        final backend = FakeLinkBackend(() => async.elapsed);
        final q = PduSendQueue(backend.sendPdu);
        q.add([0xAB]); // hangs
        q.add([1]); // waits behind it, then is dropped by the reset
        async.elapse(ms(100));
        q.reset(); // the link went down
        q.add([2]);
        async.elapse(ms(100));
        expect(backend.written, [2]);
      });
    });

    test('R4: a PDU write that hangs for 5 s counts as failed and the link as lost; the PDUs behind it '
        'are dropped and the link reconnects', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.connect();
        h.backend.createPdu([0xAB]);
        h.backend.createPdu([2]);
        async.elapse(ms(4900));
        expect(h.link.isConnected, isTrue);
        async.elapse(ms(200));
        expect(h.link.isConnected, isFalse);
        expect(h.events.last, MeshLinkEventType.lost);
        expect(h.link.pduQueue.failed, 1);
        expect(h.backend.written, isEmpty);
        expect(h.backend.texts.last, 'release');
        expect(h.link.reconnectPending, isTrue);
      });
    });
  });
}
