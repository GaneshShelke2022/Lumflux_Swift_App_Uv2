// lumflux_180_test.dart - Lumflux Swift 1.8.0 (29-Oct-2026): the GreatWhite release, GWE_V093_design.md L-93.1 ..
// L-93.6 (the version, L-93.7, is pinned by app_version_test.dart):
//   1 L-93.2 the AD IO room codes - event 9, actions 5..8, the firmware gate 0.4.0, the recipes byte exact;
//   2 L-93.2 / L-93.4 / L-93.5 the fake IO (0.4.0 takes the codes, 0.3.0 refuses them) and setUpRoomInput;
//   3 L-93.2 the AD IO in the room link (Subscription Overwrite of 0x02E5/0x0002 on element 0);
//   4 L-93.1 the scene toggle - the state rule, "Turn off", the Scenes tab, Board scenes, the 2M page's scene icon;
//   5 L-93.3 one lamp from keys on several boards - owner truth, commands to the owner, All ON / OFF, the orphan line;
//   6 L-93.6 the room's services line, the Master tile (DP 0x0205), occupancy 2, the refused service.

import 'dart:async';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/kipl_hotel.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:ble_mesh_app/mesh/room_link.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/hotel_status.dart';
import 'package:ble_mesh_app/views/input/input_node_screen.dart';
import 'package:ble_mesh_app/views/input/room_input_setup_screen.dart';
import 'package:ble_mesh_app/views/rooms/room_detail_screen.dart';
import 'package:ble_mesh_app/views/scenes/scenes_screen.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show BleMeshManager, ProvisionedMeshNode;

import 'fake_input_node.dart';
import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show addRoom, appOf, closeApp;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show HotelRig, dpRequests, dpSets, hotelController, kD, kK, kP, kUK, kUP;
import 'lumflux_160_test.dart' show IoHarness, hex, ioApp, ioController, kIo, kUIo;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;
import 'segoe_font.dart';

const List<int> kIoRoomFw = [0, 4, 0];
const List<int> kIoOldFw = [0, 3, 0];

/// Input 1 as the two-way recipe sets it up (digital, latching, NOTIFY, 30 ms, "Input 1"). 1.9.0 (GWE_V094_site_design.md
/// L-7): no SENSOR_PUB (was flags 0x0C) and the two-way switch's 30 ms (was 50 ms: '01 0c 01 00 32 00 ...').
const String kCfgRoomInput1 = '01 04 01 00 1e 00 e8 03 90 01 e8 03 04 00 00 00 80 3f 00 00 00 00 00 00 00 00 1e 00 '
    '00 00 00 00 00 00 00 00 49 6e 70 75 74 20 31 00 00 00 00 00';
const String kEmptyMap = '00 00 00 00 00 00 00 00 00 00 00 00';
const String kEmptyRule = '00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00';

/// A V0.9.3 board (its MAP says 0.9.3: the master lights DP 0x0205).
FakeNode v093Board(String uuid, int unicast, [List<(int, int, int)> devices = const [(kDevSwitch, 1, 0)]]) =>
    v080Board(uuid, unicast, devices)..setMapFirmware(kKiplFirmwareMasterLights);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // the BLE singletons start here, outside every test zone (their start-up timer must not belong to a widget test)
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(loadSegoeUi);
  setUp(() {
    answers.clear();
    mockPluginChannels(messenger);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });
  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  // ===============================================================================================================
  group('1 L-93.2 the AD IO room codes (I-93.2, I-93.5)', () {
    test('the firmware gate is 0.4.0: older, unknown and malformed versions get no room codes', () {
      expect(isRoomFirmware(const [0, 4, 0]), isTrue);
      expect(isRoomFirmware(const [0, 4, 7]), isTrue);
      expect(isRoomFirmware(const [0, 10, 0]), isTrue);
      expect(isRoomFirmware(const [1, 0, 0]), isTrue);
      expect(isRoomFirmware(const [0, 3, 9]), isFalse);
      expect(isRoomFirmware(const [0, 2, 0]), isFalse);
      expect(isRoomFirmware(null), isFalse);
      expect(isRoomFirmware(const [0, 4]), isFalse, reason: 'malformed');
    });

    test('event 9 and the actions 5..8 have their names; the room targets are V3 param words', () {
      expect(kInEventChange, 9);
      expect(inputEventName(kInEventChange), 'any change (two-way switch)');
      expect([for (var a = 5; a <= 8; a++) inputActionName(a)],
          ['room: switch on', 'room: switch off', 'room: toggle', 'door opened (tell the KTH)']);
      expect(roomParamOf(kDevSwitch, 3), 0x0003);
      expect(roomParamOf(kDevDimmer, 1), 0x6101);
      expect(roomParamOf(kDevFan, 2), 0x5102);
      expect([for (final p in [0x0003, 0x6101, 0x5102, 0x00FF]) isRoomDeviceParam(p)], everyElement(isTrue));
      expect([for (final p in [0x0000, 0x8101, 0x0401, 0x4101, 0x7101, 0x0100, 0x5001, 0x6201]) isRoomDeviceParam(p)],
          everyElement(isFalse),
          reason: 'no number, a scene, a service, a curtain, a thermostat, a bell, the fan / dimmer value DPs: what '
              'TRF02-ESP-IO 0.4.0 refuses (in_device_param_ok)');
      expect(roomParamText(0x6101), 'dimmer 0x6101');
      expect(roomParamText(0), 'no light');
    });

    test('validate: an older module refuses event 9 and actions 5..8 (as its firmware does), 0.4.0 takes them', () {
      final twoWay = InputMapping(event: kInEventChange, action: kInActionRoomToggle, sceneNumber: 0x0003, repeat: 0);
      expect(twoWay.validate().map((p) => p.field), containsAll(['event', 'action']));
      expect(twoWay.validate(room: true), isEmpty);
      final on = InputRule(condition: kInCondEqual, action: kInActionRoomOn, t1: 1, sceneNumber: 0x0005, repeat: 0);
      expect(on.validate().map((p) => p.field), ['action']);
      expect(on.validate(room: true), isEmpty);
      expect(InputMapping(event: kInEventOnEdge, action: kInActionRoomOn, sceneNumber: 0, repeat: 0).validate(room: true)
          .map((p) => p.field), ['device'], reason: 'ROOM_ON needs a lamp, fan or dimmer');
      expect(InputMapping(event: kInEventOnEdge, action: kInActionRoomDoor, sceneNumber: 0, repeat: 0).validate(room: true),
          isEmpty, reason: 'the door takes any light - 0 = none');
      expect(InputMapping(event: kInEventOnEdge, action: 9, repeat: 0).validate(room: true).map((p) => p.message),
          ['must be 0..8']);
    });

    test('the events and actions offered: event 9 on latching inputs only, the door only on the ON edge', () {
      final latching = InputChannelConfig(type: kInTypeDigital, switchType: kInSwitchLatching);
      final momentary = InputChannelConfig(type: kInTypeDigital, switchType: kInSwitchMomentary);
      expect(mappingEventsFor(0, latching), [kInEventOnEdge, kInEventOffEdge], reason: 'older firmware: as 1.7.0');
      expect(mappingEventsFor(0, latching, room: true), [kInEventOnEdge, kInEventOffEdge, kInEventChange]);
      expect(mappingEventsFor(0, momentary, room: true), isNot(contains(kInEventChange)));
      expect(mappingActionsFor(kInEventOnEdge), [1, 2, 3, 4]);
      expect(mappingActionsFor(kInEventOnEdge, room: true), [1, 2, 3, 4, 5, 6, 7, 8]);
      expect(mappingActionsFor(kInEventOffEdge, room: true), [1, 2, 3, 4, 5, 6, 7], reason: 'no door on a closing edge');
      expect(ruleActionsFor(room: true), [0, 1, 2, 3, 4, 5, 6, 7]);
    });

    test('the two-way recipe (I-93.3): Input 1 digital latching, slot 1 = {event 9, ROOM_TOGGLE, lamp 0x0003}, the '
        'other slots and rules empty', () {
      final r = twoWayRecipe(channel: 0, lamp: 0x0003);
      expect(hex(r.config.toBytes()), kCfgRoomInput1);
      expect(hex(r.mappings[0].toBytes()), '09 07 03 00 00 00 00 00 00 00 00 00');
      expect([for (final m in r.mappings.skip(1)) hex(m.toBytes())], List.filled(3, kEmptyMap));
      expect([for (final x in r.rules) hex(x.toBytes())], List.filled(4, kEmptyRule));
      expect(r.validate(), isEmpty);
      expect(roomInputSetupOf(r.config, r.mappings, r.rules)!.kind, RoomInputKind.twoWay);
    });

    test('the door recipe (I-93.4): NC = inverted (active = open), slot 1 = {ON edge, ROOM_DOOR, entrance light}', () {
      final nc = doorRecipe(channel: 0, normallyClosed: true, light: 0x0001);
      // 1.9.0 (L-7): no SENSOR_PUB (was '01 0d' / '01 0c'); the door keeps 50 ms
      expect(hex(nc.config.toBytes()).substring(0, 5), '01 05', reason: 'NOTIFY | INVERT');
      expect(nc.config.debounceMs, 50);
      expect(hex(nc.mappings[0].toBytes()), '04 08 01 00 00 00 00 00 00 00 00 00');
      final no = doorRecipe(channel: 0, normallyClosed: false);
      expect(hex(no.config.toBytes()).substring(0, 5), '01 04');
      expect(hex(no.mappings[0].toBytes()), '04 08 00 00 00 00 00 00 00 00 00 00', reason: 'no entrance light');
      final s = roomInputSetupOf(nc.config, nc.mappings, nc.rules)!;
      expect((s.kind, s.normallyClosed), (RoomInputKind.door, true));
      expect(s.targets, [0x0001]);
    });

    test('the balcony recipe (L-93.5): {ON edge, ROOM_ON, first} + rules EQUAL 1 -> ROOM_ON for the others; "off when '
        'it closes" adds {OFF edge, ROOM_OFF, first} and EQUAL 0 -> ROOM_OFF rules (3 lights at most then)', () {
      final r = balconyRecipe(channel: 1, lights: const [0x0005, 0x0006, 0x6101], offWhenClosed: true);
      expect(hex(r.mappings[0].toBytes()), '04 05 05 00 00 00 00 00 00 00 00 00');
      expect(hex(r.mappings[1].toBytes()), '05 06 05 00 00 00 00 00 00 00 00 00');
      expect([for (final x in r.rules) hex(x.toBytes())], [
        '05 05 00 00 80 3f 00 00 00 00 00 00 00 00 00 00 06 00 00 00 00 00 04 00',
        '05 05 00 00 80 3f 00 00 00 00 00 00 00 00 00 00 01 61 00 00 00 00 04 00',
        '05 06 00 00 00 00 00 00 00 00 00 00 00 00 00 00 06 00 00 00 00 00 04 00',
        '05 06 00 00 00 00 00 00 00 00 00 00 00 00 00 00 01 61 00 00 00 00 04 00',
      ]);
      expect(r.validate(), isEmpty);
      final s = roomInputSetupOf(r.config, r.mappings, r.rules)!;
      expect((s.kind, s.offWhenClosed), (RoomInputKind.balcony, true));
      expect(s.targets, [0x0005, 0x0006, 0x6101]);
      expect(balconyRecipe(channel: 1, lights: const [1, 2, 3, 4]).rules.where((x) => !x.isEmpty).length, 3);
      expect(() => balconyRecipe(channel: 1, lights: const [1, 2, 3, 4], offWhenClosed: true), throwsRangeError);
      expect(() => balconyRecipe(channel: 1, lights: const []), throwsRangeError);
    });
  });

  // ===============================================================================================================
  group('2 L-93.2 / L-93.4 / L-93.5 the IO takes the codes from 0.4.0 - setUpRoomInput', () {
    test('the fake IO 0.3.0 refuses event 9 / action 7 / a rule with action 5 (BAD_PARAM); 0.4.0 stores them', () {
      for (final (fw, status) in [(kIoOldFw, kInStatusBadParam), (kIoRoomFw, kInStatusOk)]) {
        // review fix L180-8: the fake checks event 9 against the input as the firmware does - a latching one here (the
        // factory set-up of 0.2.0 is momentary)
        final node = FakeInputNode(unicast: kUIo, firmware: fw)
          ..channels[0] = InputChannelConfig(type: kInTypeDigital, switchType: kInSwitchLatching);
        final map = InputMapping(event: kInEventChange, action: kInActionRoomToggle, sceneNumber: 3, repeat: 0);
        expect(node.handle(kOpInMapSet, [0, 0, ...map.toBytes()])![0], status, reason: 'firmware $fw');
        final rule = InputRule(condition: kInCondEqual, action: kInActionRoomOn, t1: 1, sceneNumber: 5, repeat: 0);
        expect(node.handle(kOpInRuleSet, [0, 0, ...rule.toBytes()])![0], status, reason: 'firmware $fw');
      }
    });

    test('on firmware 0.3.0 nothing is written: the firmware is asked, the set-up says why', () {
      fakeAsync((async) {
        final h = IoHarness(async, fw: kIoOldFw);
        final r = h.run(() => h.service.setUpRoomInput(kIo, 0, (name) => twoWayRecipe(channel: 0, lamp: 3, name: name)));
        expect(r.ok, isFalse);
        expect(r.problem,
            'This module runs firmware 0.3.0: the room set-ups need TRF02-ESP-IO 0.4.0 or later. Nothing was written.');
        expect(h.vendor(), ['e4'], reason: 'INFO_GET only');
        h.service.dispose();
      });
    });

    test('two-way on 0.4.0: INFO, the name, CFG_SET + CFG_GET first, then every slot and rule, each read back; TEST of '
        'event 9 runs ROOM_TOGGLE', () {
      fakeAsync((async) {
        final h = IoHarness(async, fw: kIoRoomFw);
        final lines = <String>[];
        final r = h.run(() => h.service.setUpRoomInput(kIo, 0, (name) => twoWayRecipe(channel: 0, lamp: 3, name: name),
            progress: lines.add));
        expect(r.ok, isTrue, reason: r.steps.map((s) => '${s.what}: ${s.text}').join('\n'));
        final sent = h.vendor();
        expect(sent.take(6), [
          'e4',
          'd0 00',
          'd1 00 $kCfgRoomInput1',
          'd0 00',
          'd4 00 00 09 07 03 00 00 00 00 00 00 00 00 00',
          'd3 00 00',
        ]);
        expect(sent.where((s) => s.startsWith('d4')).length, 4, reason: 'all 4 slots (none was known)');
        expect(sent.where((s) => s.startsWith('d7')).length, 4, reason: 'all 4 rules');
        expect(r.steps.first.what, 'Input set-up (digital, latching)');
        expect(r.steps[1].what, 'Slot 1: any change (two-way switch) -> room: toggle lamp 0x0003');
        expect(r.steps[2].what, 'Slot 2: cleared');
        expect(r.steps.every((s) => s.text == 'saved and read back'), isTrue);
        expect(hex(h.node.mappings[0][0].toBytes()), '09 07 03 00 00 00 00 00 00 00 00 00');
        expect(lines, contains('Input set-up (digital, latching)...'));

        (InputTestStatus?, InputEventNotify?)? test;
        h.service.testAndReport(kIo, 0, kInEventChange).then((t) => test = t);
        async.elapse(const Duration(seconds: 10));
        expect(test!.$1!.accepted, isTrue, reason: '0.4.0 TESTs event 9 on a latching input');
        expect(test!.$2!.action, kInActionRoomToggle);
        expect(test!.$2!.scene, 3);

        // written again: only the set-up is written, the slots and rules are held already
        final again = h.run(() => h.service.setUpRoomInput(kIo, 0, (name) => twoWayRecipe(channel: 0, lamp: 3, name: name)));
        expect(again.ok, isTrue);
        expect(again.steps.length, 1);
        h.service.dispose();
      });
    });

    test('door NC on Input 1 and balcony with "off" on Input 2: the module holds the recipes byte for byte', () {
      fakeAsync((async) {
        final h = IoHarness(async, fw: kIoRoomFw);
        final door =
            h.run(() => h.service.setUpRoomInput(kIo, 0, (n) => doorRecipe(channel: 0, normallyClosed: true, light: 1, name: n)));
        expect(door.ok, isTrue);
        expect(h.node.channels[0].hasFlag(kInFlagInvert), isTrue);
        expect(hex(h.node.mappings[0][0].toBytes()), '04 08 01 00 00 00 00 00 00 00 00 00');
        final balcony = h.run(() => h.service.setUpRoomInput(
            kIo, 1, (n) => balconyRecipe(channel: 1, lights: const [5, 6], offWhenClosed: true, name: n)));
        expect(balcony.ok, isTrue);
        final want = balconyRecipe(channel: 1, lights: const [5, 6], offWhenClosed: true, name: 'Input 2');
        expect([for (final m in h.node.mappings[1]) hex(m.toBytes())], [for (final m in want.mappings) hex(m.toBytes())]);
        expect([for (final x in h.node.rules[1]) hex(x.toBytes())], [for (final x in want.rules) hex(x.toBytes())]);
        expect(roomInputSetupOf(h.state.configOf(1), h.state.tables.mappings[1], h.state.tables.rules[1])!.kind,
            RoomInputKind.balcony, reason: 'the cache follows');
        h.service.dispose();
      });
    });

    test('a step that fails stops the rest: a refused slot leaves the following ones "not written"', () {
      fakeAsync((async) {
        final h = IoHarness(async, fw: kIoRoomFw);
        h.node.firmware = kIoOldFw; // the module was downgraded after the phone learnt 0.4.0
        h.state.firmware = kIoRoomFw;
        final r = h.run(() => h.service.setUpRoomInput(kIo, 0, (n) => twoWayRecipe(channel: 0, lamp: 3, name: n)));
        expect(r.ok, isFalse);
        expect(r.steps[1].text, 'refused: bad parameter');
        expect(r.steps.skip(2).every((s) => s.text == 'not written (an earlier step failed)'), isTrue);
        h.service.dispose();
      });
    });
  });

  // ===============================================================================================================
  group('3 L-93.2 the AD IO Module in the room link (I-93.1)', () {
    RoomLinkService ioLink(FakeAsync async, FakeMeshRequests fake, NodeConfigStore store, List<int>? fw, int? group,
            {bool withCallback = true}) =>
        RoomLinkService(
          requests: fake,
          store: store,
          loadComposition: (uuid) => loadNodeComposition(fake, uuid),
          wantedGroupOf: (uuid) async => group,
          roomGroups: () => {?group},
          inputFirmwareOf: withCallback ? (uuid) async => fw : null,
        );

    RoomLinkStatus run(FakeAsync async, RoomLinkService s) {
      RoomLinkStatus? status;
      s.reconcile(kIo).then((r) => status = r);
      async.elapse(const Duration(minutes: 1));
      return status!;
    }

    List<String> subs(FakeMeshRequests fake) => [
          for (final r in fake.requests)
            if ({'subscribe', 'unsubscribe', 'overwrite', 'unsubscribeAll'}.contains(r.kind)) r.text,
        ];

    test('0.4.0 in a room: one Subscription Overwrite of the vendor model 0x02E50002 on element 0 = the room group; '
        '"Room link: on"', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed)..addNode(inputFakeNode(uuid: kIo, unicast: kUIo));
        final store = NodeConfigStore(MapNodeConfigBackend());
        store.ensureGeneration(kIo, kUIo);
        async.flushMicrotasks();
        final status = run(async, ioLink(async, fake, store, kIoRoomFw, 0xC005));
        expect(subs(fake), ['overwrite ${h4(kUIo)} ${modelHex(kInputVendorModelId)} = c005']);
        expect(status.text, 'Room link: on (group 0xC005)');
        expect(inputRoomLinkStatus(inRoom: true, wanted: 0xC005, record: store.record(kIo)!.roomLink, firmware: kIoRoomFw)
            .isOn, isTrue);
        // again: nothing more to send
        expect(run(async, ioLink(async, fake, store, kIoRoomFw, 0xC005)).isOn, isTrue);
        expect(subs(fake).length, 1);
      });
    });

    test('0.3.0: nothing is sent, "Room link: needs AD IO firmware 0.4.0"; no callback: no room link (as 1.7.0); in no '
        'room and never linked: nothing sent', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed)..addNode(inputFakeNode(uuid: kIo, unicast: kUIo));
        final store = NodeConfigStore(MapNodeConfigBackend());
        store.ensureGeneration(kIo, kUIo);
        async.flushMicrotasks();
        expect(run(async, ioLink(async, fake, store, kIoOldFw, 0xC005)).text, 'Room link: needs AD IO firmware 0.4.0');
        expect(run(async, ioLink(async, fake, store, kIoRoomFw, 0xC005, withCallback: false)).phase,
            RoomLinkPhase.notApplicable);
        expect(run(async, ioLink(async, fake, store, kIoRoomFw, null)).phase, RoomLinkPhase.off);
        expect(subs(fake), isEmpty);
        expect(roomLinkModels(loadCompositionNow(async, fake)), isEmpty, reason: 'still no KIPL board');
        expect(inputRoomLinkModels(loadCompositionNow(async, fake)), [kInputVendorModelId]);
      });
    });
  });

  // ===============================================================================================================
  group('4 L-93.1 the scene toggle', () {
    SceneTile st(int element, {bool? on, int type = kDevSwitch}) => SceneTile(
        nodeUuid: kA,
        tile: BasicCommandTile(
            nodeUnicastAddress: kUA, elementAddress: kUA + element, deviceType: type, deviceNumber: element, onOff: on,
            hasLevel: type == kDevCurtain),
        label: 'Tile $element');

    SceneTargets targets(List<(SceneTile, bool)> pairs) {
      final scene = SceneModel(id: 's', name: 'S', nodes: [
        SceneNode(nodeId: kA, lamps: [
          for (final p in pairs)
            SceneLamp(elementIndex: 0, deviceType: p.$1.deviceType, deviceNumber: p.$1.deviceNumber, isOn: p.$2),
        ]),
      ]);
      return SceneTargets.resolve(scene, [for (final p in pairs) p.$1]);
    }

    test('the state (V3 scene_scan): on when every tile shows its entry, off when one differs, unknown until the '
        'statuses came; curtains do not count', () {
      expect(sceneStateOf(targets([(st(1, on: true), true), (st(2, on: false), false)])), SceneState.on);
      expect(sceneStateOf(targets([(st(1, on: true), true), (st(2, on: true), false)])), SceneState.off);
      expect(sceneStateOf(targets([(st(1, on: true), true), (st(2), false)])), SceneState.unknown);
      expect(sceneStateOf(targets([(st(1, on: false), true), (st(2), false)])), SceneState.off, reason: 'one differs');
      expect(sceneStateOf(targets([(st(1, on: true), true), (st(3, type: kDevCurtain), true)])), SceneState.on);
      expect(sceneStateOf(targets([(st(3, type: kDevCurtain, on: true), true)])), SceneState.unknown);
    });

    test('"Turn off" = V3 SCENE OFF: every entry off, curtains left alone; a scene of OFF entries cannot be turned off',
        () {
      final t = targets([(st(1, on: true), true), (st(2, on: false), false), (st(3, type: kDevCurtain), true)]);
      expect([for (final p in sceneOffTargets(t).targets) (p.$1.label, p.$2)], [('Tile 1', false), ('Tile 2', false)]);
      expect(sceneCanTurnOff(t), isTrue);
      expect(sceneCanTurnOff(targets([(st(1, on: false), false), (st(2, on: false), false)])), isFalse);
    });

    testWidgets('a phone scene reads "Activate"; on (its tiles match) "Turn off", which switches its tiles off', (tester) async {
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 0)]), 'Living left');
      c.setTiles([tile(kA, kUA, 1, module: 0, on: false), tile(kA, kUA, 2, module: 0, on: false)]);
      c.answerOnOff();
      await c.sceneRepository.saveScene(SceneModel(id: 'scene_eve', name: 'Evening', order: -5, nodes: [
        SceneNode(nodeId: kA, lamps: [
          SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1),
          SceneLamp(elementIndex: 1, deviceType: kDevSwitch, deviceNumber: 2, isOn: false),
        ]),
      ]));
      await tester.pumpWidget(appOf(c, const ScenesScreen()));
      await tester.pump(const Duration(milliseconds: 900));
      Finder inCard(String text) => find.descendant(of: find.byKey(const ValueKey('scene_eve')), matching: find.text(text));
      expect(inCard('Activate'), findsOneWidget);
      await tester.tap(inCard('Activate'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUA + 1)} on']);
      expect(inCard('Turn off'), findsOneWidget, reason: 'every entry matches: the scene is on');
      await tester.tap(inCard('Turn off'));
      await tester.pump();
      expect(inCard('Turning off'), findsOneWidget);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(c.fake.texts({'onOffSet'}).last, 'onOffSet ${h4(kUA + 1)} off');
      expect(inCard('Activate'), findsOneWidget);
      await closeApp(tester, c);
    });

    testWidgets('a mesh scene whose members show its states reads "Turn off" and switches them off through the phone',
        (tester) async {
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      c.setTiles([tile(kA, kUA, 1, module: 0, on: true)]);
      c.answerOnOff();
      await c.meshScenes.save(MeshSceneModel(id: 'mesh_tv', number: 2, name: 'TV', members: [
        SceneNode(nodeId: kA, lamps: [SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1)])
      ]));
      await tester.pumpWidget(appOf(c, const ScenesScreen()));
      await tester.pump(const Duration(milliseconds: 900));
      final turnOff = find.descendant(of: find.byKey(const ValueKey('mesh_tv')), matching: find.text('Turn off'));
      expect(turnOff, findsOneWidget);
      await tester.tap(turnOff);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUA + 1)} off']);
      expect(find.descendant(of: find.byKey(const ValueKey('mesh_tv')), matching: find.text('Activate')), findsOneWidget);
      await closeApp(tester, c);
    });

    testWidgets('"Board scenes" lists the boards\' scene tiles: a tap toggles (Set !state); the welcome scene only '
        'activates', (tester) async {
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevScene, 1, 7), (kDevScene, 3, 7)]), 'Living left');
      final welcome = tile(kA, kUA, 1, type: kDevScene, number: 1, module: kMapModuleNoRelay, on: true);
      final movie = tile(kA, kUA, 2, type: kDevScene, number: 3, module: kMapModuleNoRelay, on: true, label: 'Movie');
      c.setTiles([welcome, movie]);
      c.answerOnOff();
      await tester.pumpWidget(appOf(c, const ScenesScreen()));
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('Board scenes'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Movie'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Living left • On'), findsOneWidget);
      expect(find.text('Living left • Welcome scene - activate only'), findsOneWidget);
      final movieCard = find.byKey(ValueKey('board-scene-${kUA + 2}'));
      await tester.tap(find.descendant(of: movieCard, matching: find.text('Turn off')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUA + 2)} off']);
      final welcomeCard = find.byKey(ValueKey('board-scene-${kUA + 1}'));
      await tester.tap(find.descendant(of: welcomeCard, matching: find.text('Activate')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(c.fake.texts({'onOffSet'}).last, 'onOffSet ${h4(kUA + 1)} on', reason: 'on even though it is on');
      await closeApp(tester, c);
    });

    testWidgets('the 2M page draws a board scene cell with the scene icon, a lamp with the lamp icon', (tester) async {
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevScene, 3, 7)]), 'Living left');
      c.setTiles([
        tile(kA, kUA, 1, module: 0, on: false),
        tile(kA, kUA, 2, type: kDevScene, number: 3, module: kMapModuleNoRelay, on: false),
      ]);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.descendant(of: find.byKey(ValueKey('lamp-cell-${kUA + 2}')), matching: find.byIcon(Icons.auto_awesome)),
          findsOneWidget);
      expect(find.descendant(of: find.byKey(ValueKey('lamp-cell-${kUA + 1}')), matching: find.byIcon(Icons.auto_awesome)),
          findsNothing);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('5 L-93.3 one lamp from keys on several boards', () {
    Future<RoomTestController> room(WidgetTester tester, {bool together = true}) async {
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 0), (kDevSwitch, 3, 1), (kDevSwitch, 4, 1),
        (kDevSwitch, 9, kMapModuleNoRelay)]), 'Living left');
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 9, 0), (kDevScene, 1, 7)]), 'Living right');
      await addRoom(c, 'room_g1', 'Guest 101', boards: together ? [kA, kB] : [kA]);
      c.setTiles([...tilesA(), ...tilesB()]);
      // the app's engine hook (the tests' engine has its own)
      c.engine.onTileChanged = (t) {
        c.followOwner(t);
        c.notifyAppListeners();
      };
      c.answerOnOff();
      return c;
    }

    LampElement keyOnly(MeshController c) => c.lamps.firstWhere((t) => t.nodeUuid == kA && t.deviceNumber == 9);
    LampElement owner(MeshController c) => c.lamps.firstWhere((t) => t.nodeUuid == kB && t.deviceNumber == 9);

    testWidgets('the owner of a key-only tile is the board of the same room with its relay; none in Favorites, none '
        'when two boards hold it', (tester) async {
      final c = await room(tester);
      expect(c.ownerTileOf(keyOnly(c)), same(owner(c)));
      expect(c.ownerTileOf(owner(c)), isNull, reason: 'an owner has no owner');
      c.setTiles([...c.lamps, tile(kC, kUC, 1, number: 9, module: 0)]);
      await addRoom(c, 'room_g2', 'Guest 102', boards: [kA, kB, kC]);
      c.rooms.removeWhere((r) => r.id == 'room_g1');
      expect(c.ownerTileOf(keyOnly(c)), isNull, reason: 'two owners: no single owner');
      await closeApp(tester, c, wait: Duration.zero);
      final alone = await room(tester, together: false);
      expect(alone.ownerTileOf(keyOnly(alone)), isNull, reason: 'its relay board is not in the room');
      await closeApp(tester, alone, wait: Duration.zero);
    });

    testWidgets('a tap on the key-only tile goes to the owner; the key-only tile shows the owner\'s truth, also over its '
        'own stale status', (tester) async {
      final c = await room(tester);
      final mirror = keyOnly(c);
      unawaited(c.setLampOnOff(mirror, true));
      await tester.pump(const Duration(milliseconds: 80));
      expect(mirror.displayOn, isTrue, reason: 'pending follows the owner');
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUB + 1)} on'], reason: 'to the owner\'s element');
      expect(owner(c).onOff, isTrue);
      expect(mirror.onOff, isTrue);
      c.fake.emitOnOff(kUA + 5, false); // the key-only element publishes a stale mirror
      await tester.pump();
      expect(mirror.onOff, isTrue, reason: 'the owner\'s truth wins');
      c.fake.emitOnOff(kUB + 1, false); // the owner switched off (a key, the master)
      await tester.pump();
      expect(mirror.onOff, isFalse);
      await closeApp(tester, c);
    });

    testWidgets('All ON / OFF leave out a key-only tile whose owner is known (the lamp once); an orphan stays in',
        (tester) async {
      final c = await room(tester);
      expect(c.switchableLamps.contains(keyOnly(c)), isFalse);
      expect(c.switchableLamps.contains(owner(c)), isTrue);
      await closeApp(tester, c, wait: Duration.zero);
      final alone = await room(tester, together: false);
      expect(alone.switchableLamps.contains(keyOnly(alone)), isTrue, reason: 'no owner known: as 1.7.0');
      await closeApp(tester, alone, wait: Duration.zero);
    });

    testWidgets('an attention line names a key-only device with no owner in the room', (tester) async {
      final c = await room(tester);
      expect(c.orphanKeyOnlyTiles(kA), isEmpty);
      await closeApp(tester, c, wait: Duration.zero);
      final alone = await room(tester, together: false);
      expect([for (final t in alone.orphanKeyOnlyTiles(kA)) t.deviceNumber], [9]);
      expect(keyOnlyOrphanText('Lamp 9'), 'Lamp 9: no board in this room has its relay - its key switches nothing.');
      await tester.pumpWidget(appOf(alone, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byKey(ValueKey('board-key-orphan-${kUA + 5}')), findsOneWidget);
      await closeApp(tester, alone);
    });
  });

  // ===============================================================================================================
  group('6 L-93.6 the room\'s services and master, occupancy 2, the refused service', () {
    test('DP 0x0205: a publication is kept apart from the hotel DPs; DP GET reads it; a press is DP SET 0x0205 = 1 '
        '(C2 E5 02 | 05 02 01 00 00 00)', () {
      fakeAsync((async) {
        final rig = HotelRig(async);
        rig.heard(kUK, '05 02 01 00 00 00 01');
        expect(rig.hotel.masterOf(kK).value, 1);
        expect(rig.hotel.dpOf(kK, kDpMasterLights), HotelDp.unknown, reason: 'not a hotel DP');
        expect(masterLightsText(rig.hotel.masterOf(kK)), 'Lights: on');
        rig.fw.shows[kUP] = {kDpMasterLights: 0};
        unawaited(rig.hotel.readMaster(kP, kUP));
        async.elapse(const Duration(seconds: 10));
        expect(rig.dp(), ['GET ${h4(kUP)} 0x0205']);
        expect(masterLightsText(rig.hotel.masterOf(kP)), 'Lights: off');
        MasterPressOutcome? outcome;
        rig.hotel.pressMaster(kP, kUP).then((o) => outcome = o);
        async.elapse(const Duration(seconds: 10));
        expect(outcome, MasterPressOutcome.pressed);
        expect(dpSets(rig.fake), [(kDpMasterLights, 1)]);
        expect(dpSetParams(kDpMasterLights, 1), [0x05, 0x02, 0x01, 0x00, 0x00, 0x00]);
        rig.hotel.pressMaster(kD, 0x0050).then((o) => outcome = o);
        async.elapse(const Duration(seconds: 10));
        expect(outcome, MasterPressOutcome.notShown, reason: 'a board without the DP answers known = 0');
      });
    });

    test('occupancy 2 = the door wait: "Main power: on (door - waiting for a card)"; the KTH tile "On" / "Door - '
        'waiting for a card"', () {
      const view = HotelBoardView(
          kind: KiplBoardKind.kth, mainPower: HotelDp(exposed: true, value: kOccupancyDoorWait, epoch: 0));
      expect(view.mainPowerText, 'Main power: on (door - waiting for a card)');
      final t = hotelMainPowerTile(view, online: true);
      expect((t.value, t.caption, t.active), ('On', 'Door - waiting for a card', true));
      const on = HotelBoardView(kind: KiplBoardKind.kth, mainPower: HotelDp(exposed: true, value: 1, epoch: 0));
      expect(on.mainPowerText, 'Main power: on', reason: 'unchanged');
    });

    test('the Master tile: "Lights: on" / "Lights: off" and what a tap does', () {
      final lit = hotelMasterTile(const HotelDp(exposed: true, value: 1, epoch: 0), online: true);
      expect((lit.value, lit.caption, lit.active), ('Lights: on', 'Tap: every light off', true));
      final dark = hotelMasterTile(const HotelDp(exposed: true, value: 0, epoch: 0), online: true);
      expect((dark.value, dark.caption), ('Lights: off', 'Tap: every light on'));
      expect(hotelMasterTile(const HotelDp(exposed: false, epoch: 0), online: true).value, 'Not reported');
    });

    test('a DND / MMR / laundry tap the board did not carry out: "refused - no key card in the room"', () {
      final dnd = tile(kK, kUK, 1, type: kDevDoNotDisturb, number: 1);
      expect(commandProblemText(CommandResult(dnd, CommandOutcome.notApplied), 'Do not disturb'),
          'Do not disturb: refused - no key card in the room.');
      final lamp = tile(kK, kUK, 2);
      expect(commandProblemText(CommandResult(lamp, CommandOutcome.notApplied), 'Lamp 2'),
          'Lamp 2 did not switch (the panel refused or the load did not change).', reason: 'unchanged for a load');
    });

    testWidgets('the room\'s services line: "Do not disturb: on - Make my room: off - Laundry: off" from its tiles',
        (tester) async {
      final c = await roomController();
      c.provisionedNodes = [ProvisionedMeshNode(kK), ProvisionedMeshNode(kP)];
      await addRoom(c, 'room_g1', 'Guest 101', boards: [kK, kP]);
      c.setTiles([
        tile(kK, kUK, 1, type: kDevDoNotDisturb, number: 1, module: 7, on: true),
        tile(kK, kUK, 2, type: kDevMakeMyRoom, number: 1, module: 7, on: false),
        tile(kP, kUP, 1, type: kDevLaundry, number: 1, module: 7, on: false),
      ]);
      expect(c.roomServicesText('room_g1'), 'Do not disturb: on - Make my room: off - Laundry: off');
      c.setTiles([tile(kK, kUK, 1, type: kDevDoNotDisturb, number: 1, module: 7, on: false)]);
      expect(c.roomServicesText('room_g1'), 'Do not disturb: off');
      c.setTiles([tile(kK, kUK, 1)]);
      expect(c.roomServicesText('room_g1'), isNull);
      await closeApp(tester, c, wait: Duration.zero);
    });

    testWidgets('the room page: services line and Master tile; a tap presses the KTH (DP SET 0x0205 = 1), the toast says '
        'what goes', (tester) async {
      final (c, fw) = await hotelController();
      await c.addBoard(v093Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      await c.addBoard(v093Board(kP, kUP), 'KIPL-2M-0000F6');
      final room = await addRoom(c, 'room_g1', 'Guest 101', boards: [kP, kK]);
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1, kDpMasterLights: 1};
      fw.shows[kUP] = {kDpMasterLights: 1};
      c.setTiles([tile(kK, kUK, 1, type: kDevDoNotDisturb, number: 1, module: 7, on: true)]);
      expect(c.roomHasMasterLights(room.id), isTrue);
      expect(c.masterBoardOfRoom(room.id), kK, reason: 'the KTH first');
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: room)));
      await settle(tester, seconds: 3);
      expect(find.text('Do not disturb: on'), findsOneWidget);
      expect(dpRequests(c.fake).where((r) => r.endsWith('0x0205')).first, 'GET ${h4(kUK)} 0x0205');
      expect(find.text('Lights: on · Tap: every light off'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('room-master-tile')));
      await settle(tester, seconds: 2);
      expect(dpSets(c.fake), [(kDpMasterLights, 1)]);
      expect(dpRequests(c.fake).last, 'SET ${h4(kUK)} 0x0205 = 1');
      expect(find.text(kMasterAllOffText), findsOneWidget);
      await closeApp(tester, c);
    });

    testWidgets('a press while the KTH reports a vacant room says "Master refused - no key card in the room"; boards of '
        '0.9.2 show no Master', (tester) async {
      final (c, fw) = await hotelController();
      await c.addBoard(v093Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      await addRoom(c, 'room_g1', 'Guest 101', boards: [kK]);
      fw.shows[kUK] = {kDpKeyCard: kKeyCardNone, kDpOccupancy: 0, kDpMasterLights: 0};
      unawaited(c.readHotelStates(kK));
      await settle(tester, seconds: 2);
      (String, bool)? result;
      unawaited(c.pressRoomMaster('room_g1').then((r) => result = r));
      await settle(tester, seconds: 2);
      expect(result, (kMasterRefusedText, false));
      await closeApp(tester, c, wait: Duration.zero);
      final (old, _) = await hotelController();
      await old.addBoard(v080Board(kK, kUK, const [(kDevSwitch, 1, 0)])..setMapFirmware(const [0, 9, 2]), 'KIPL-KTH-A1B2C3');
      await addRoom(old, 'room_g1', 'Guest 101', boards: [kK]);
      expect(old.roomHasMasterLights('room_g1'), isFalse);
      expect(old.hasMasterLights(kK), isFalse);
      await closeApp(tester, old, wait: Duration.zero);
    });

    testWidgets('the KTH page shows the Master tile of a 0.9.3 KTH; its tap presses that KTH', (tester) async {
      final (c, fw) = await hotelController();
      await c.addBoard(v093Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1, kDpMasterLights: 0};
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester, seconds: 3);
      expect(find.byKey(const ValueKey('kth-master-tile')), findsOneWidget);
      expect(find.text('Lights: off'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('kth-master-tile')));
      await settle(tester, seconds: 2);
      expect(dpRequests(c.fake).last, 'SET ${h4(kUK)} 0x0205 = 1');
      expect(find.text(kMasterAllOnText), findsOneWidget);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('7 L-93.2 / L-93.4 / L-93.5 the IO pages', () {
    testWidgets('the module page offers the three room set-ups on 0.4.0 only', (tester) async {
      final (c, service, _) = await ioController(tester, fw: kIoRoomFw, nodeFw: kIoRoomFw);
      await tester.pumpWidget(ioApp(c, service, const InputNodeScreen(nodeUuid: kIo)));
      await tester.pump(const Duration(milliseconds: 900));
      for (final k in RoomInputKind.values) {
        await tester.scrollUntilVisible(find.byKey(ValueKey('room-input-entry-${k.name}')), 200,
            scrollable: find.byType(Scrollable).first);
        expect(find.byKey(ValueKey('room-input-entry-${k.name}')), findsOneWidget);
      }
      await closeApp(tester, c);
      final (old, oldService, _) = await ioController(tester, fw: kIoOldFw, nodeFw: kIoOldFw);
      await tester.pumpWidget(ioApp(old, oldService, const InputNodeScreen(nodeUuid: kIo)));
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byKey(const ValueKey('room-input-entry-door')), findsNothing, reason: 'an older module: as 1.7.0');
      await closeApp(tester, old);
    });

    testWidgets('the door set-up page says where the wait is set and writes {ON edge, ROOM_DOOR, entrance light}',
        (tester) async {
      final (c, service, node) = await ioController(tester, fw: kIoRoomFw, nodeFw: kIoRoomFw);
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 1, 0)]), 'Room panel');
      c.setTiles([tile(kB, kUB, 1, module: 0, label: 'Entrance')]);
      await addRoom(c, 'room_g1', 'Guest 101', boards: [kB, kIo]);
      await tester.pumpWidget(ioApp(c, service, const RoomInputSetupScreen(nodeUuid: kIo, kind: RoomInputKind.door)));
      await settle(tester, seconds: 2);
      expect(find.text(kDoorWaitGlideNote), findsOneWidget);
      expect(kDoorWaitGlideNote, contains('the 15-minute wait is set in Glide (KTH hotel settings)'));
      expect(c.roomDeviceChoices(kIo), [(0x0001, 'Entrance (Room panel)')]);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('room-input-device-0')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('room-input-device-0')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Entrance (Room panel)').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(find.byKey(const ValueKey('room-input-save')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('room-input-save')));
      await tester.pump(const Duration(milliseconds: 300));
      if (find.text('Replace').evaluate().isNotEmpty) await tester.tap(find.text('Replace'));
      await settle(tester, seconds: 4);
      expect(hex(node.mappings[0][0].toBytes()), '04 08 01 00 00 00 00 00 00 00 00 00');
      expect(node.channels[0].hasFlag(kInFlagInvert), isTrue, reason: 'NC is the default');
      await closeApp(tester, c);
    });
  });
}

/// The composition of input node [kIo] as the phone loads it (for the pure room-link model functions).
KiplComposition loadCompositionNow(FakeAsync async, FakeMeshRequests fake) {
  KiplComposition? comp;
  loadNodeComposition(fake, kIo).then((c) => comp = c);
  async.flushMicrotasks();
  return comp!;
}
