// input_node_test.dart - Lumflux Swift 1.2.0: the TRF-02 Input Node in the app - typed requests (retry,
// matching, read-back), the service (live picture, lost notifications, alerts, polling, cache, backup and
// restore, groups, sensors), the configurator profile and the link session (first PDU, polls, reachability)
// - against FakeMeshRequests + FakeInputNode in fake time.

import 'dart:convert';

import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/input_node_requests.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/mesh_link.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:ble_mesh_app/mesh/sensor_data.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_input_node.dart';
import 'fake_mesh_requests.dart';

const String kInUuid = '00000000-0000-1000-8000-0000000000a1';
const int kIn = 0x0040;
const int kOwn = 0x0001;

Duration sec(int s) => Duration(seconds: s);

class InHarness {
  InHarness(this.async, {bool composition = true}) {
    fake = FakeMeshRequests(elapsed: () => async.elapsed, own: kOwn);
    fake.addNode(inputFakeNode(uuid: kInUuid, unicast: kIn, composition: composition));
    node = FakeInputNode(unicast: kIn)..attach(fake);
    store = NodeConfigStore(MapNodeConfigBackend());
    backend = MapInputNodeBackend();
    input = InputNodeRequests(fake);
    service = InputNodeService(
      requests: fake,
      configStore: store,
      backend: backend,
      now: async.getClock(DateTime(2026, 10, 17, 12)).now,
      linkUp: () => linkUp,
    )..setNodes([(kInUuid, kIn)]);
  }

  final FakeAsync async;
  late final FakeMeshRequests fake;
  late final FakeInputNode node;
  late final NodeConfigStore store;
  late final MapInputNodeBackend backend;
  late final InputNodeRequests input;
  late final InputNodeService service;
  bool linkUp = true;

  /// Runs [f] to its end in fake time.
  T run<T>(Future<T> Function() f, {Duration time = const Duration(minutes: 10)}) {
    T? result;
    var done = false;
    f().then((r) {
      result = r;
      done = true;
    });
    async.elapse(time);
    expect(done, isTrue, reason: 'the future completed');
    return result as T;
  }

  void notify(InputEventNotify n) => fake.emitVendor(kIn, kOpInEventNotify, n.toBytes());
}

InputEventNotify notifyOf(int src, int event, int seq, {int action = 0, int result = kInResultNoAction, int scene = 0}) =>
    InputEventNotify(source: src, event: event, seq: seq, action: action, result: result, scene: scene);

void main() {
  group('InputNodeRequests', () {
    test('CFG_GET: vendor 0xD0 [ch] to the node, CFG_STATUS of that channel decoded', () {
      fakeAsync((async) {
        final h = InHarness(async);
        final s = h.run(() => h.input.cfgGet(kIn, 4))!;
        expect(h.fake.texts(), ['vendor 0040 d0']);
        expect(h.fake.requests.single.params, [4]);
        expect(s.ok, isTrue);
        expect(s.channel, 4);
        expect(s.config, InputChannelConfig.factoryDefault(4));
      });
    });

    test('no answer to the first attempt: one retry after the 3 s timeout', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.node.dropNext = 1;
        final s = h.run(() => h.input.infoGet(kIn));
        expect(s, isNotNull);
        expect(h.fake.texts(), ['vendor 0040 e4', 'vendor 0040 e4']);
        expect(h.fake.requests[1].at - h.fake.requests[0].at, kInputRequestTimeout);
      });
    });

    test('no answer at all: null after 2 attempts', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.node.silent = true;
        final s = h.run(() => h.input.diagGet(kIn));
        expect(s, isNull);
        expect(h.fake.texts(), ['vendor 0040 de', 'vendor 0040 de']);
      });
    });

    test('a STATUS of another index does not answer the request', () {
      fakeAsync((async) {
        final h = InHarness(async);
        // the node answers CFG_GET 3 with the status of channel 2 (a late answer): no match, timeout, retry
        h.fake.onVendorRequest = (node, opcode, params) =>
            InputCfgStatus(kInStatusOk, params[0] == 3 ? 2 : params[0], InputChannelConfig()).toBytes();
        final s = h.run(() => h.input.cfgGet(kIn, 3));
        expect(s, isNull);
        expect(h.fake.texts(), ['vendor 0040 d0', 'vendor 0040 d0']);
      });
    });

    test('CFG_SET with read-back: equal record = ok; the node stores other values = answered, not ok', () {
      fakeAsync((async) {
        final h = InHarness(async);
        final cfg = InputChannelConfig.factoryDefault(4)..debounceMs = 31;
        final r = h.run(() => h.input.cfgSet(kIn, 4, cfg));
        expect(r.ok, isTrue);
        expect(r.matches, isTrue);
        expect(h.fake.requests.single.params, [4, ...cfg.toBytes()]);
        expect(h.node.channels[4].debounceMs, 31);
        // a firmware that rounds the debounce to 2 ms steps (Holtek): the read-back shows it
        h.node.normaliseConfig = (c) => c.copy()..debounceMs = c.debounceMs & ~1;
        final r2 = h.run(() => h.input.cfgSet(kIn, 4, cfg));
        expect(r2.answered, isTrue);
        expect(r2.status, kInStatusOk);
        expect(r2.matches, isFalse);
        expect(r2.ok, isFalse);
        expect(r2.stored!.debounceMs, 30);
        expect(r2.text, contains('other values'));
      });
    });

    test('CFG_SET refused (BAD_PARAM) and BAD_INDEX', () {
      fakeAsync((async) {
        final h = InHarness(async);
        final r = h.run(() => h.input.cfgSet(kIn, 4, InputChannelConfig.factoryDefault(4)..debounceMs = 5));
        expect(r.status, kInStatusBadParam);
        expect(r.ok, isFalse);
        expect(r.text, 'refused: bad parameter');
        final g = h.run(() => h.input.cfgGet(kIn, 12))!;
        expect(g.status, kInStatusBadIndex);
      });
    });

    test('MAP_SET and delete (event 0), RULE_SET with read-back', () {
      fakeAsync((async) {
        final h = InHarness(async);
        final m = InputMapping(event: kInEventShort, action: kInActionSceneRecall, sceneNumber: 5, dst: 0xC000);
        final r = h.run(() => h.input.mapSet(kIn, 4, 0, m));
        expect(r.ok, isTrue);
        expect(h.node.mappings[4][0], m);
        expect(h.fake.requests.last.params, [4, 0, ...m.toBytes()]);
        final d = h.run(() => h.input.mapSet(kIn, 4, 0, InputMapping.empty()));
        expect(d.ok, isTrue);
        expect(h.node.mappings[4][0].isEmpty, isTrue);
        final rule = InputRule(condition: kInCondAbove, action: kInActionOnOffOn, t1: 30, hysteresis: 1);
        final rr = h.run(() => h.input.ruleSet(kIn, 0, 2, rule));
        expect(rr.ok, isTrue);
        expect(h.node.rules[0][2], rule);
      });
    });

    test('STATE_GET (all channels), TEST (accepted: SIMULATED), CFG_CLEAR with the magic', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.node.states[2] = const InputChannelState(kInStateValid, 1.5);
        final s = h.run(() => h.input.stateGet(kIn))!;
        expect(s.count, kInputChannels);
        expect(s.stateOf(2)!.value, 1.5);
        final t = h.run(() => h.input.test(kIn, 4, kInEventShort))!;
        expect(t.accepted, isTrue);
        expect(t.result, kInResultSimulated);
        expect(h.node.tests, [(4, kInEventShort)]);
        final bad = h.run(() => h.input.test(kIn, 0, kInEventShort))!;
        expect(bad.status, kInStatusBadParam, reason: 'Input 1 is analog: no short press');
        h.node.mappings[1][1] = InputMapping(event: kInEventShort, action: kInActionOnOffOn);
        expect(h.run(() => h.input.cfgClear(kIn)), kInStatusOk);
        expect(h.fake.requests.last.params, [0xA5, 0x5A]);
        expect(h.node.mappings[1][1].isEmpty, isTrue);
      });
    });

    test('the whole log: pages from index 0 (newest) until total', () {
      fakeAsync((async) {
        final h = InHarness(async);
        for (var i = 0; i < 12; i++) {
          h.node.log.add(InputLogEntry(ageS: i * 10, source: i % 18, event: kInEventShort, action: 0, result: 6, scene: 0));
        }
        final pages = h.run(() => h.input.logAll(kIn))!;
        expect([for (final p in h.fake.requests) p.params![0]], [0, 5, 10]);
        expect(pages.expand((p) => p.entries), hasLength(12));
        expect(pages.first.entries.first.ageS, 0, reason: 'index 0 = the newest');
      });
    });

    test('readTables: 12 configurations, 72 mappings, 48 rules; writeTables writes them back', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.node.mappings[5][2] = InputMapping(event: kInEventLong, action: kInActionSceneRecall, sceneNumber: 9);
        h.node.rules[1][0] = InputRule(condition: kInCondBelow, action: kInActionSceneRecall, t1: 2, sceneNumber: 9);
        final t = h.run(() => h.input.readTables(kIn));
        expect(t.complete, isTrue);
        expect(t.readCount, InputNodeTables.totalCount);
        expect(InputNodeTables.totalCount, 12 + 72 + 48);
        expect(t.recalledScenes, {9});
        expect(t.usesOfScene(9), ['Input 6 slot 3 (long press)', 'Input 2 rule 1']);
        // a fresh node gets the tables back, entry by entry with read-back
        final h2 = InHarness(async);
        final failed = h2.run(() => h2.input.writeTables(kIn, t));
        expect(failed, isEmpty);
        expect(h2.node.mappings[5][2], h.node.mappings[5][2]);
        expect(h2.node.rules[1][0], h.node.rules[1][0]);
      });
    });

    test('tables JSON is byte exact and survives jsonEncode / jsonDecode', () {
      final t = InputNodeTables();
      t.channels[0] = InputChannelConfig.factoryDefault(0);
      t.mappings[17][3] = InputMapping(event: kInEventRfOn, action: kInActionOnOffToggle, dst: 0xC002);
      t.rules[11][0] = InputRule(condition: kInCondChanged, t1: 0.25);
      final back = InputNodeTables.fromJson(jsonDecode(jsonEncode(t.toJson())) as Map);
      expect(back.channels[0], t.channels[0]);
      expect(back.channels[1], isNull);
      expect(back.mappings[17][3], t.mappings[17][3]);
      expect(back.rules[11][0], t.rules[11][0]);
      expect(t.toJson()['channels'][0], startsWith('020c0000'));
    });
  });

  group('InputNodeService', () {
    test('EVENT_NOTIFY: last event per source, live log, lost notifications from the seq gap', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.notify(notifyOf(4, kInEventShort, 10));
        h.notify(notifyOf(4, kInEventLong, 11));
        h.notify(notifyOf(12, kInEventRfOn, 15)); // 12, 13, 14 lost
        async.flushMicrotasks();
        final s = h.service.stateOf(kInUuid)!;
        expect(s.live[4].lastEvent!.event, kInEventLong);
        expect(s.live[12].lastEvent!.event, kInEventRfOn);
        expect(s.events, hasLength(3));
        expect(s.lostNotifications, 3);
        // the node restarted: seq starts again near 0 - not 65 000 lost events
        h.notify(notifyOf(4, kInEventShort, 1));
        async.flushMicrotasks();
        expect(s.lostNotifications, 3);
      });
    });

    test('alerts: rule firings and door / motion edges; a button press is no alert', () {
      fakeAsync((async) {
        final h = InHarness(async);
        final alerts = <InputAlert>[];
        h.service.alerts.listen(alerts.add);
        h.service.stateOf(kInUuid)!.tables.channels[2] =
            InputChannelConfig(type: kInTypeAnalog, sensorType: kInSensorDoor, name: 'Front door');
        h.notify(notifyOf(4, kInEventShort, 1));
        h.notify(notifyOf(2, kInEventOnEdge, 2));
        h.notify(notifyOf(0, kInEventRule0 + 1, 3, action: kInActionSceneRecall, scene: 7));
        async.flushMicrotasks();
        expect(alerts.map((a) => a.text), ['Front door: door opened', 'Input 1: rule 2 fired - recall scene']);
        expect(InputNodeService.alertText(notifyOf(3, kInEventOffEdge, 1),
            InputChannelConfig(type: kInTypeAnalog, sensorType: kInSensorPir)), 'Input 4: no motion');
      });
    });

    test('STATE_STATUS and Sensor Status update the live picture; LINK_DOWN is kept', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.fake.emitVendor(kIn, kOpInStateStatus,
            InputStateStatus(0, const [InputChannelState(kInStateValid, 2.5), InputChannelState(kInStateLinkDown, 0)]).toBytes());
        h.fake.emitSig(MeshSigStatus(kIn + 3, 0x52, encodeSensorStatus([MarshalledSensorValue(kPropPreciseTemperature,
            encodeSensorValue(kPropPreciseTemperature, 21.5))])));
        h.fake.emitSig(MeshSigStatus(0x0099, 0x52, const [0xFF, 0x00, 0xFF])); // another node: ignored
        async.flushMicrotasks();
        final s = h.service.stateOf(kInUuid)!;
        expect(s.live[0].state!.value, 2.5);
        expect(s.live[1].state!.linkDown, isTrue);
        expect(s.live[2].sensor!.value, 21.5, reason: 'element 3 = channel 2');
      });
    });

    // 1.9.0 (GWE_V094_site_design.md L-7): every 15 s (was 3 s: polls at 0, 3, 6, 9 s in 9.5 s)
    test('live polling: STATE_GET now and every 15 s while a screen is open; none without a link', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.service.startLive(kInUuid);
        async.elapse(const Duration(milliseconds: 47500));
        h.service.stopLive(kInUuid);
        async.elapse(sec(50));
        final polls = h.fake.requests.where((r) => r.text == 'vendor 0040 d9').toList();
        expect(polls.map((r) => r.at), [Duration.zero, sec(15), sec(30), sec(45)]);
        expect(polls.first.params, [0, 0]);
        expect(h.service.isPolling, isFalse);
        h.linkUp = false;
        h.service.startLive(kInUuid);
        async.elapse(sec(35));
        expect(h.fake.requests.where((r) => r.text == 'vendor 0040 d9'), hasLength(4));
        h.service.stopLive(kInUuid);
      });
    });

    test('every CFG / MAP / RULE STATUS seen updates the persisted cache; scene uses are found', () {
      fakeAsync((async) {
        final h = InHarness(async);
        final m = InputMapping(event: kInEventShort, action: kInActionSceneRecall, sceneNumber: 0x22);
        h.run(() => h.service.saveMapping(kInUuid, 5, 1, m));
        expect(h.service.stateOf(kInUuid)!.tables.mappings[5][1], m);
        expect(h.service.usesOfScene(0x22), {
          normalizeNodeUuid(kInUuid): ['Input 6 slot 2 (short press)'],
        });
        expect(h.service.usesOfScene(0x23), isEmpty);
        final stored = InputNodeTables.fromJson(h.backend.read(normalizeNodeUuid(kInUuid))!['tables'] as Map);
        expect(stored.mappings[5][1], m, reason: 'persisted');
        // a later service on the same backend loads the cache
        final again = InputNodeService(requests: h.fake, configStore: h.store, backend: h.backend)
          ..setNodes([(kInUuid, kIn)]);
        expect(again.stateOf(kInUuid)!.tables.mappings[5][1], m);
      });
    });

    test('backup: export -> import (pending) -> restore writes the tables to a fresh node', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.node.mappings[12][0] = InputMapping(event: kInEventRfOn, action: kInActionSceneRecall, sceneNumber: 3);
        h.node.channels[9] = InputChannelConfig.factoryDefault(9)..type = kInTypeAnalog;
        h.run(() => h.service.readTables(kInUuid));
        final exported = jsonDecode(jsonEncode(h.service.exportTables())) as Map;
        expect(exported.keys, [normalizeNodeUuid(kInUuid)]);

        final h2 = InHarness(async);
        expect(h.run(() => h2.service.importTables(exported)), 1);
        expect(h2.service.stateOf(kInUuid)!.pendingRestore, isNotNull);
        final failed = h.run(() => h2.service.restore(kInUuid));
        expect(failed, isEmpty);
        expect(h2.node.mappings[12][0], h.node.mappings[12][0]);
        expect(h2.node.channels[9], h.node.channels[9]);
        expect(h2.service.stateOf(kInUuid)!.pendingRestore, isNull);
      });
    });

    test('default group: OnOff Client + Scene Client publish to the group; sensor publication to this phone', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.run(() => h.store.ensureGeneration(kInUuid, kIn));
        final failed = h.run(() => h.service.setDefaultGroup(kInUuid, 0xC005));
        expect(failed, isEmpty);
        expect(h.fake.texts({'publish'}), ['publish 0040 1001 -> c005', 'publish 0040 1205 -> c005']);
        expect(h.service.defaultGroupOf(kInUuid), 0xC005);
        final f2 = h.run(() => h.service.setSensorPublication(kInUuid, true));
        expect(f2, isEmpty);
        expect(h.fake.texts({'publish'}).skip(2), [for (var e = 1; e <= 12; e++) 'publish ${h4(kIn + e)} 1100 -> 0001']);
        expect(h.service.sensorPublicationOn(kInUuid), isTrue);
      });
    });

    test('TEST: accepted, then its EVENT_NOTIFY with the real event code and result; no alert for it', () {
      fakeAsync((async) {
        final h = InHarness(async);
        final alerts = <InputAlert>[];
        h.service.alerts.listen(alerts.add);
        h.node.mappings[4][1] = InputMapping(event: kInEventShort, action: kInActionSceneRecall, sceneNumber: 0x31);
        final (status, notify) = h.run(() => h.service.testAndReport(kInUuid, 4, kInEventShort));
        expect(status!.accepted, isTrue);
        expect(status.result, kInResultSimulated);
        expect([notify!.source, notify.event, notify.action, notify.result, notify.scene],
            [4, kInEventShort, kInActionSceneRecall, kInResultOk, 0x31]);
        // a door edge under test raises no alert (a real one does)
        h.node.channels[2] = InputChannelConfig(type: kInTypeAnalog, sensorType: kInSensorDoor);
        h.service.stateOf(kInUuid)!.tables.channels[2] = h.node.channels[2];
        final (s2, n2) = h.run(() => h.service.testAndReport(kInUuid, 2, kInEventOnEdge));
        expect(s2!.accepted, isTrue);
        expect(n2!.result, kInResultNoAction);
        expect(alerts, isEmpty);
        h.notify(notifyOf(2, kInEventOnEdge, 500));
        async.flushMicrotasks();
        expect(alerts, hasLength(1));
        // refused, and accepted without a report reaching this phone
        final (s3, n3) = h.run(() => h.service.testAndReport(kInUuid, 0, kInEventShort));
        expect([s3!.status, n3], [kInStatusBadParam, isNull]);
        h.node.notifyTests = false;
        final (s4, n4) = h.run(() => h.service.testAndReport(kInUuid, 4, kInEventShort));
        expect([s4!.accepted, n4], [true, isNull]);
      });
    });

    test('Sensor Get to a channel element; factory reset clears the cache', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.node.states[4] = const InputChannelState(kInStateValid | kInStateActive, 1);
        final r = h.run(() => h.service.readSensor(kInUuid, 4))!;
        expect(h.fake.texts({'sig'}), ['sig 0045 8231']);
        expect(r.propertyId, kPropInputState);
        expect(r.active, isTrue);
        h.run(() => h.service.readTables(kInUuid));
        expect(h.run(() => h.service.factoryReset(kInUuid)), kInStatusOk);
        expect(h.service.stateOf(kInUuid)!.tablesReadAt, isNull);
        expect(h.node.clears, 1);
      });
    });
  });

  group('configurator: the Input Node profile (2.7)', () {
    test('binds the clients, the vendor model and 12 x Sensor (Setup) Server; only the vendor model publishes', () {
      fakeAsync((async) {
        final h = InHarness(async);
        final configurator = NodeConfigurator(requests: h.fake, store: h.store);
        NodeConfigResult? result;
        configurator.configure(kInUuid).then((r) => result = r);
        async.elapse(const Duration(minutes: 5));
        final texts = h.fake.texts();
        expect(texts.take(4), ['appKeyAdd 0040', 'bind 0040 1001', 'bind 0040 1205', 'bind 0040 02e50002']);
        expect(texts.where((t) => t.startsWith('bind ')), hasLength(3 + 24));
        expect(texts, contains('bind 004c 1100'));
        expect(texts, contains('bind 004c 1101'));
        expect(texts.where((t) => t.startsWith('publish ')), ['publish 0040 02e50002 -> 0001']);
        expect(texts.last, 'vendor 0040 e4', reason: 'step 7 = INFO_GET');
        expect(result!.ok, isTrue);
        expect(result!.isKipl, isFalse);
        expect(result!.models, hasLength(27));
        expect(h.store.record(kInUuid)!.configComplete, isTrue);
      });
    });

    test('a node with Scene Server + Setup Server gets both bound, without a publication', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed, own: kOwn);
        const uuid = '00000000-0000-1000-8000-0000000000b2';
        fake.addNode(sceneFakeNode(uuid: uuid, unicast: 0x0050));
        final store = NodeConfigStore(MapNodeConfigBackend());
        NodeConfigResult? result;
        NodeConfigurator(requests: fake, store: store).configure(uuid).then((r) => result = r);
        async.elapse(const Duration(minutes: 5));
        expect(fake.texts({'bind'}), ['bind 0050 1000', 'bind 0051 1000', 'bind 0050 1203', 'bind 0050 1204']);
        expect(fake.texts({'publish'}), ['publish 0050 1000 -> 0001', 'publish 0051 1000 -> 0001']);
        expect(fake.texts({'onOffGet', 'levelGet'}), ['onOffGet 0050', 'onOffGet 0051'], reason: 'no Get to a Scene Server');
        expect(result!.ok, isTrue);
      });
    });
  });

  group('link session with an Input Node', () {
    test('first PDU after a connect is INFO_GET; polls use STATE_GET; Sensor Status counts as heard', () {
      fakeAsync((async) {
        final h = InHarness(async);
        final configurator = NodeConfigurator(requests: h.fake, store: h.store);
        final session = MeshLinkSession(
          requests: h.fake,
          configurator: configurator,
          nodeUuids: () async => [kInUuid],
          now: async.getClock(DateTime(2026, 10, 17)).now,
        );
        session.onConnected();
        async.elapse(sec(60));
        expect(h.fake.texts().first, 'sendVendor 0040 e4');
        expect(session.reachOf(kInUuid), NodeReach.active, reason: 'the INFO_STATUS answer was heard');
        expect(session.nodes.single.isInput, isTrue);
        // silence, then the reachability poll asks STATE_GET of channel 0
        h.node.silent = true;
        async.elapse(const Duration(minutes: 3));
        final polls = h.fake.requests.where((r) => r.text == 'vendor 0040 d9').toList();
        expect(polls, isNotEmpty);
        expect(polls.first.params, [0, 1]);
        expect(session.reachOf(kInUuid), NodeReach.unreachable);
        h.fake.emitSig(MeshSigStatus(kIn + 5, 0x52, const [0x01, 0x04, 0xFF, 0x01]));
        async.flushMicrotasks();
        expect(session.reachOf(kInUuid), NodeReach.active);
        session.dispose();
      });
    });
  });
}
