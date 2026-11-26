// lumflux_160_test.dart - Lumflux Swift 1.6.0: the AD IO Module (ADIO_V020_design.md, TRF02-ESP-IO 0.2.0) in the
// app - the identity rule (C-IO.1), the presence recipe byte for byte on 0.2.0 and 0.1.0 and its guided set-up
// (C-IO.3), rules on digital channels, IDENTIFY 0xE6 / 0xE7 (C-IO.4), the power-cycle reset texts (C-IO.5) and DIAG
// radio 0xFE (C-IO.6). The service runs on FakeMeshRequests + FakeInputNode (its firmware chosen) in fake time; the
// screens run a RoomTestController (test/lumflux_140_support.dart: its link connected) with an InputNodeService on
// the same fake. The tile buttons of section 3 are in test/lumflux_160_tiles_test.dart.

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/input_node_requests.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/services/scene_repository.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/node_actions.dart';
import 'package:ble_mesh_app/views/input/channel_editor_screen.dart';
import 'package:ble_mesh_app/views/input/input_channel_screen.dart';
import 'package:ble_mesh_app/views/input/input_diagnostics_screen.dart';
import 'package:ble_mesh_app/views/input/input_node_screen.dart';
import 'package:ble_mesh_app/views/input/presence_setup_screen.dart';
import 'package:ble_mesh_app/views/input/rule_editor_screen.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show ProvisionedMeshNode;
import 'package:provider/provider.dart';

import 'fake_input_node.dart';
import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show appOf, closeApp, openMemoryBoxes, phone;
import 'lumflux_140_support.dart';

const String kIo = '00000000-0000-1000-8000-0000000000a6';
const int kUIo = 0x0070;

String hex(List<int> b) => b.map((x) => (x & 0xFF).toRadixString(16).padLeft(2, '0')).join(' ');

/// The bytes of the presence recipe (C-IO.3), written out by hand from Input_Node_Design.md 2.3 / 2.6.
const String kCfgAdioLow = '01 0c 01 00 32 00 e8 03 90 01 e8 03 04 00 00 00 80 3f 00 00 00 00 00 00 00 00 1e 00 '
    '00 00 00 00 00 00 00 00 49 6e 70 75 74 20 33 00 00 00 00 00';
const String kCfgPir010Low = '02 0c 00 03 32 00 e8 03 90 01 e8 03 04 00 00 00 80 3f 00 00 00 00 00 00 00 00 1e 00 '
    '00 00 00 00 00 00 00 00 49 6e 70 75 74 20 33 00 00 00 00 00';
const String kRuleOn0011 = '05 02 00 00 80 3f 00 00 00 00 00 00 00 00 00 00 00 00 11 00 00 00 04 02';
const String kRuleOff0011s300 = '07 03 00 00 00 3f 00 00 96 43 00 00 00 00 00 00 00 00 11 00 00 00 04 02';

/// FakeMeshRequests that keeps the vendor model id of every vendor request (the fake itself does not).
class ModelRecordingRequests extends FakeMeshRequests {
  ModelRecordingRequests({required super.elapsed, super.own});

  final List<(int, int)> models = [];

  @override
  Future<List<int>?> vendorRequest(int node, int opcode, List<int> params,
      {required int answerOpcode, bool Function(List<int> params)? match, required Duration timeout, int modelId = 0}) {
    models.add((opcode, modelId));
    return super.vendorRequest(node, opcode, params,
        answerOpcode: answerOpcode, match: match, timeout: timeout, modelId: modelId);
  }
}

/// The input node service on a fake node with firmware [fw], in fake time.
class IoHarness {
  IoHarness(this.async, {List<int> fw = kAdioFirmware, MapInputNodeBackend? backend}) {
    fake = ModelRecordingRequests(elapsed: () => async.elapsed);
    fake.addNode(inputFakeNode(uuid: kIo, unicast: kUIo));
    node = FakeInputNode(unicast: kUIo, firmware: fw)..attach(fake);
    this.backend = backend ?? MapInputNodeBackend();
    service = InputNodeService(
      requests: fake,
      configStore: NodeConfigStore(MapNodeConfigBackend()),
      backend: this.backend,
      now: async.getClock(DateTime(2026, 10, 23, 12)).now,
      linkUp: () => true,
    )..setNodes([(kIo, kUIo)]);
  }

  final FakeAsync async;
  late final ModelRecordingRequests fake;
  late final FakeInputNode node;
  late final MapInputNodeBackend backend;
  late final InputNodeService service;

  T run<T>(Future<T> Function() f, {Duration time = const Duration(minutes: 2)}) {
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

  InputNodeState get state => service.stateOf(kIo)!;

  /// The vendor requests sent, as "d1 02 ..." (opcode, then the parameters).
  List<String> vendor({int from = 0}) => [
        for (final r in fake.requests.skip(from))
          if (r.opcode != null) '${r.opcode!.toRadixString(16)} ${hex(r.params ?? const [])}'.trim(),
      ];
}

/// A controller on fakes (link connected) and an input node service on its fake, with node [kIo] of firmware [fw].
Future<(RoomTestController, InputNodeService, FakeInputNode)> ioController(WidgetTester tester,
    {List<int>? fw = kAdioFirmware, List<int> nodeFw = kAdioFirmware, String name = 'KIPL-IO-A1B2C3'}) async {
  final c = await roomController();
  c.fake.addNode(inputFakeNode(uuid: kIo, unicast: kUIo));
  final node = FakeInputNode(unicast: kUIo, firmware: nodeFw)..attach(c.fake);
  await c.updateNodeName(kIo, name);
  final service = InputNodeService(
    requests: c.fake,
    configStore: c.store,
    backend: MapInputNodeBackend(),
    linkUp: () => c.proxyState == ProxyConnectionState.connected,
  )..setNodes([(kIo, kUIo)]);
  if (fw != null) service.stateOf(kIo)!.firmware = fw;
  // the channel set-up as the node holds it (the screens read it when it is missing)
  for (var ch = 0; ch < kInputChannels; ch++) {
    service.stateOf(kIo)!.tables.channels[ch] = node.channels[ch];
  }
  addTearDown(service.dispose);
  return (c, service, node);
}

Widget ioApp(RoomTestController c, InputNodeService service, Widget home) => MultiProvider(
      providers: [
        ChangeNotifierProvider<MeshController>.value(value: c),
        ChangeNotifierProvider<SceneRepository>.value(value: c.sceneRepository),
        ChangeNotifierProvider<InputNodeService>.value(value: service),
        ChangeNotifierProvider<MeshSceneRepository>.value(value: c.meshScenes),
      ],
      child: MaterialApp(theme: AppTheme.theme, home: home),
    );

/// The screen goes first (its live poll stops, a request on its way gets its answer), then closeApp.
Future<void> closeIo(WidgetTester tester, MeshController c) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 7));
  await closeApp(tester, c);
}

Future<void> pumpMs(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();

  // ===============================================================================================
  group('1 contract (C-IO.1, C-IO.2, C-IO.4, C-IO.6)', () {
    test('IDENTIFY 0xE6 {seconds} -> IDENTIFY_STATUS 0xE7 {status, seconds}: encode, decode, the answer table; a time '
        'out of 0..255 is refused before anything is sent', () {
      expect(kOpInIdentify, 0xE6);
      expect(kOpInIdentifyStatus, 0xE7);
      expect(inputAnswerOpcode(kOpInIdentify), kOpInIdentifyStatus);
      expect(inIdentifyParams(10), [0x0A]);
      expect(inIdentifyParams(0), [0x00], reason: '0 = stop');
      expect(inIdentifyParams(255), [0xFF]);
      expect(() => inIdentifyParams(256), throwsRangeError);
      expect(() => inIdentifyParams(-1), throwsRangeError);
      final s = InputIdentifyStatus.decode([0x00, 0x0A])!;
      expect((s.status, s.seconds, s.ok), (kInStatusOk, 10, true));
      expect(s.toBytes(), [0x00, 0x0A]);
      expect(InputIdentifyStatus.decode([0x05, 0x0A])!.ok, isFalse);
      expect(InputIdentifyStatus.decode([0x00]), isNull);
      expect(InputIdentifyStatus.decode([0x00, 0x0A, 0x00]), isNull);
      expect(kInIdentifySeconds, 10);
    });

    test('firmware gating: 0.2.0 and later (fw[0] > 0 || fw[1] >= 2); the name KIPL-IO- until the firmware is known; '
        'a known 0.1.x wins over the name', () {
      expect(isAdioFirmware(const [0, 1, 0]), isFalse);
      expect(isAdioFirmware(const [0, 1, 9]), isFalse);
      expect(isAdioFirmware(const [0, 2, 0]), isTrue);
      expect(isAdioFirmware(const [0, 3, 1]), isTrue);
      expect(isAdioFirmware(const [1, 0, 0]), isTrue);
      expect(isAdioFirmware(null), isFalse);
      expect(isAdioFirmware(const []), isFalse);
      expect(isAdioName('KIPL-IO-A1B2C3'), isTrue);
      expect(isAdioName('  kipl-io-a1b2c3 '), isTrue);
      expect(isAdioName('KIPL-IN-A1B2C3'), isFalse, reason: 'the 0.1.0 name');
      expect(isAdioName('KIPL-2M-A1B2C3'), isFalse);
      expect(isAdioName(null), isFalse);
      expect(isAdioModule(name: 'KIPL-IO-A1B2C3'), isTrue);
      expect(isAdioModule(firmware: const [0, 2, 0], name: 'Kitchen inputs'), isTrue);
      expect(isAdioModule(firmware: const [0, 1, 0], name: 'KIPL-IO-A1B2C3'), isFalse);
      expect(isAdioModule(name: 'TMNode-000A6'), isFalse);
    });

    test('C-IO.2: the factory set-up of 0.2.0 is Input 1..8 digital momentary; 0.1.0 keeps Input 1..4 analog; ESP '
        'A1..A4 are the same', () {
      for (var ch = 0; ch < 8; ch++) {
        final c = InputChannelConfig.factoryDefault(ch, adio: true);
        expect((c.type, c.switchType, c.debounceMs, c.longPressMs, c.doublePressMs, c.flags, c.name),
            (kInTypeDigital, kInSwitchMomentary, 50, 1000, 400, kInFlagNotify | kInFlagSensorPub, 'Input ${ch + 1}'));
        // the analog fields of an analog input: switched to analog it shows volts at once
        expect((c.scaleA, c.scaleB, c.unit, c.sampleIntervalMs, c.filterLength, c.publishPeriodS),
            (3.3 / 4095, 0.0, 'V', 1000, 4, 30));
        expect(c.reportDelta, closeTo(0.05, 1e-6));
        expect(c.validate(ch), isEmpty);
      }
      expect((InputChannelConfig.factoryDefault(4, adio: true)..type = kInTypeAnalog).unit, 'V');
      expect(InputChannelConfig.factoryDefault(0).acquisitionClass, 2);
      expect(InputChannelConfig.factoryDefault(0, adio: true).acquisitionClass, 1);
      expect(InputChannelConfig.factoryDefault(8).acquisitionClass, 0);
      expect(InputChannelConfig(type: kInTypeAnalog, sensorType: kInSensorPir).acquisitionClass, 1,
          reason: 'a binary sensor is read as a digital pin');
      expect(InputChannelConfig.factoryDefault(0).type, kInTypeAnalog);
      expect(InputChannelConfig.factoryDefault(4).type, kInTypeDigital);
      for (var ch = 8; ch < 12; ch++) {
        expect(InputChannelConfig.factoryDefault(ch, adio: true), InputChannelConfig.factoryDefault(ch));
      }
    });

    test('C-IO.6: DIAG radio 0xFE is "No radio (inputs only)", not a fault; 0 OK, others a fault code', () {
      InputDiagStatus diag(int radio) => InputDiagStatus(
            firmware: const [0, 2, 0],
            protocol: 1,
            uptimeS: 5,
            events: 0,
            actions: 0,
            sendErrors: 0,
            lastSource: 0,
            lastEvent: 0,
            lastResult: 0,
            link: 1,
            holtekFirmware: const [0, 4, 0],
            linkFrames: 1,
            linkErrors: 0,
            radio: radio,
          );
      final none = InputDiagStatus.decode(diag(0xFE).toBytes())!;
      expect((none.radio, none.noRadio, none.radioOk, none.radioText), (0xFE, true, false, 'No radio (inputs only)'));
      expect(diag(0).radioText, 'OK');
      expect(diag(3).radioText, 'radio fault (code 3)');
      expect(diag(3).noRadio, isFalse);
    });
  });

  // ===============================================================================================
  group('2 the presence recipe (C-IO.3)', () {
    test('firmware 0.2.0, sensor active LOW, a light at 0x0011, 5 min: the channel digital latching, NOTIFY | '
        'SENSOR_PUB, debounce 50; rule 0 EQUAL 1 -> ON; rule 1 BELOW_FOR 0.5 / 300 s -> OFF; NOTIFY, repeat 2', () {
      final r = presenceRecipe(channel: 2, adio: true, target: const PresenceTarget.onOff(0x0011));
      expect(hex(r.config.toBytes()), kCfgAdioLow);
      expect(hex(r.onRule.toBytes()), kRuleOn0011);
      expect(hex(r.offRule.toBytes()), kRuleOff0011s300);
      expect(hex(inCfgSetParams(2, r.config)), '02 $kCfgAdioLow');
      expect(hex(inRuleSetParams(2, kPresenceRuleOn, r.onRule)), '02 00 $kRuleOn0011');
      expect(hex(inRuleSetParams(2, kPresenceRuleOff, r.offRule)), '02 01 $kRuleOff0011s300');
      expect(r.validate(), isEmpty);
      expect(mappingEventsFor(2, r.config), [kInEventOnEdge, kInEventOffEdge], reason: 'latching: edges only');
    });

    test('firmware 0.1.0: the same rules on a binary PIR sensor (type analog, sensor_type 3)', () {
      final r = presenceRecipe(channel: 2, adio: false, target: const PresenceTarget.onOff(0x0011));
      expect(hex(r.config.toBytes()), kCfgPir010Low);
      expect(r.config.isBinarySensor, isTrue);
      expect(hex(r.onRule.toBytes()), kRuleOn0011);
      expect(hex(r.offRule.toBytes()), kRuleOff0011s300);
    });

    test('active HIGH = INVERT; scenes at a group; the delay limits 1 .. 86 400 s (0 is not allowed); Input 1..8 only',
        () {
      final r = presenceRecipe(
          channel: 0,
          adio: true,
          activeHigh: true,
          offDelayS: 86400,
          name: 'Hall PIR',
          target: const PresenceTarget.scenes(onScene: 5, offScene: 6, dst: 0xC001));
      expect(r.config.flags, 0x0D);
      expect(r.config.name, 'Hall PIR');
      expect(hex(r.onRule.toBytes()), '05 01 00 00 80 3f 00 00 00 00 00 00 00 00 00 00 05 00 01 c0 00 00 04 02');
      expect(hex(r.offRule.toBytes()), '07 01 00 00 00 3f 00 c0 a8 47 00 00 00 00 00 00 06 00 01 c0 00 00 04 02');
      expect(presenceRecipe(channel: 7, adio: true, offDelayS: 1, target: const PresenceTarget.onOff(0)).offRule.t2, 1);
      expect(() => presenceRecipe(channel: 0, adio: true, offDelayS: 0, target: const PresenceTarget.onOff(0)),
          throwsRangeError);
      expect(() => presenceRecipe(channel: 0, adio: true, offDelayS: 86401, target: const PresenceTarget.onOff(0)),
          throwsRangeError);
      expect(() => presenceRecipe(channel: 8, adio: true, target: const PresenceTarget.onOff(0)), throwsRangeError,
          reason: 'ESP A1..A4 have no connector');
      expect(kPresenceOffDelayPresets, [30, 60, 120, 300, 600, 1800]);
      expect([for (final s in kPresenceOffDelayPresets) presenceDelayText(s)],
          ['30 s', '1 min', '2 min', '5 min', '10 min', '30 min']);
      expect(presenceDelayText(90), '1 min 30 s');
      expect(presenceDelayText(86400), '24 h');
    });

    test('presenceSetupOf finds the recipe in a channel\'s records (both firmwares) and nothing else', () {
      for (final adio in [true, false]) {
        final r = presenceRecipe(
            channel: 1, adio: adio, activeHigh: true, offDelayS: 120, target: const PresenceTarget.onOff(0xC002));
        final s = presenceSetupOf(r.config, [r.onRule, r.offRule, null, null])!;
        expect((s.target, s.offDelayS, s.activeHigh), (const PresenceTarget.onOff(0xC002), 120, true));
      }
      final r = presenceRecipe(channel: 1, adio: true, target: const PresenceTarget.onOff(0x11));
      expect(presenceSetupOf(r.config, [r.onRule, null]), isNull);
      expect(presenceSetupOf(InputChannelConfig.factoryDefault(1, adio: true), [r.onRule, r.offRule]), isNull,
          reason: 'a push button is no presence sensor');
      expect(presenceSetupOf(r.config, [r.offRule, r.onRule]), isNull);
    });
  });

  // ===============================================================================================
  group('3 the service (C-IO.1, C-IO.3, C-IO.4)', () {
    test('the firmware from INFO and DIAG decides AD IO Module / Input module, is kept with the cache and loaded by '
        'the next app run; rules run on digital channels from 0.2.0 only', () {
      fakeAsync((async) {
        final h = IoHarness(async);
        expect(h.state.firmware, isNull);
        expect(h.service.isAdio(kIo, name: 'KIPL-IO-A1B2C3'), isTrue, reason: 'by its name until it answered');
        expect(h.service.isAdio(kIo, name: 'Hall inputs'), isFalse);
        h.run(() => h.service.readInfo(kIo));
        expect(h.state.firmware, [0, 2, 0]);
        expect(h.service.isAdio(kIo, name: 'Hall inputs'), isTrue);
        h.state.tables.channels[4] = InputChannelConfig.factoryDefault(4, adio: true);
        h.state.tables.channels[0] = InputChannelConfig.factoryDefault(0);
        expect(h.service.rulesRunOn(kIo, 4), isTrue);
        expect(h.service.rulesRunOn(kIo, 0), isTrue, reason: 'analog');
        expect(h.backend.data.values.single['fw'], [0, 2, 0]);

        final again = IoHarness(async, fw: const [0, 1, 0], backend: h.backend);
        expect(again.state.firmware, [0, 2, 0], reason: 'loaded from the cache');
        again.run(() => again.service.readDiag(kIo));
        expect(again.state.firmware, [0, 1, 0], reason: 'DIAG says 0.1.0 now');
        expect(again.service.isAdio(kIo, name: 'KIPL-IO-A1B2C3'), isFalse, reason: 'the firmware wins over the name');
        again.state.tables.channels[4] = InputChannelConfig.factoryDefault(4);
        expect(again.service.rulesRunOn(kIo, 4), isFalse, reason: 'V0.1.0 never ran rules on digital channels');
        h.service.dispose();
        again.service.dispose();
      });
    });

    test('setUpPresence on 0.2.0: CFG_SET and its CFG_GET first, then RULE_SET 1 (OFF) before RULE_SET 0 (ON, review '
        'M1) - the recipe bytes - and RULE_GET 1 and 0 (C-IO.3, spec 7.2); every step "saved and read back"', () {
      fakeAsync((async) {
        final h = IoHarness(async);
        h.state.firmware = const [0, 2, 0];
        final lines = <String>[];
        final r = h.run(() => h.service.setUpPresence(kIo,
            channel: 2, target: const PresenceTarget.onOff(0x0011), progress: lines.add));
        expect(r.ok, isTrue);
        expect(h.vendor(), [
          'd0 02', // review NIT: the input's own name, read first (the cache did not know it)
          'd1 02 $kCfgAdioLow',
          'd0 02',
          'd7 02 01 $kRuleOff0011s300',
          'd7 02 00 $kRuleOn0011',
          'd6 02 01',
          'd6 02 00',
        ]);
        expect([for (final s in r.steps) s.text], List.filled(3, 'saved and read back'));
        expect([for (final s in r.steps) s.what], [
          'Input set-up (digital, latching)',
          'Rule 2: no presence for 5 min -> switch off',
          'Rule 1: presence -> switch on',
        ]);
        expect(hex(h.node.channels[2].toBytes()), kCfgAdioLow);
        expect(hex(h.node.rules[2][1].toBytes()), kRuleOff0011s300);
        expect(presenceSetupOf(h.state.configOf(2), h.state.tables.rules[2]), isNotNull, reason: 'the cache follows');
        expect(lines, contains('Reading back...'));
        h.service.dispose();
      });
    });

    test('review NIT: the input keeps its own name - read from the node when the cache does not know it', () {
      fakeAsync((async) {
        final h = IoHarness(async);
        h.state.firmware = const [0, 2, 0];
        h.node.channels[2] = InputChannelConfig.factoryDefault(2, adio: true)..name = 'Hall PIR';
        final r = h.run(() => h.service.setUpPresence(kIo, channel: 2, target: const PresenceTarget.onOff(0x0011)));
        expect(r.ok, isTrue);
        expect(h.node.channels[2].name, 'Hall PIR', reason: 'not overwritten with "Input 3"');
        h.service.dispose();
      });
    });

    test('C-IO.3 (review M2): 0.2.0 clears the rules of a channel whose acquisition class a CFG_SET changes - so the '
        'set-up goes first: on an ANALOG input the recipe\'s rules survive; rules written before a class change would '
        'be gone; the cache of saveChannel follows the clear', () {
      fakeAsync((async) {
        final h = IoHarness(async);
        h.state.firmware = const [0, 2, 0];
        // Input 3 analog (volts) with an old threshold rule in slot 0
        final analog = InputChannelConfig.factoryDefault(2, adio: true)..type = kInTypeAnalog;
        h.node.channels[2] = analog;
        h.node.rules[2][0] = InputRule(condition: kInCondAbove, t1: 2.5, flags: kInRuleFlagNotify);
        h.run(() => h.service.readChannels(kIo));
        h.run(() => h.service.readRules(kIo, 2));
        final from = h.fake.requests.length;
        final r = h.run(() => h.service.setUpPresence(kIo, channel: 2, target: const PresenceTarget.onOff(0x0011)));
        expect(r.ok, isTrue);
        expect(h.node.rulesCleared, 1, reason: 'analog -> digital: the firmware cleared the rules at the CFG_SET');
        expect([for (final v in h.vendor(from: from)) v.length > 8 ? v.substring(0, 8) : v],
            ['d1 02 01', 'd0 02', 'd7 02 01', 'd7 02 00', 'd6 02 01', 'd6 02 00'],
            reason: 'set-up, its read-back, then the rules (OFF first)');
        expect(hex(h.node.rules[2][0].toBytes()), kRuleOn0011, reason: 'written after the clear: they stay');
        expect(hex(h.node.rules[2][1].toBytes()), kRuleOff0011s300);

        // the wrong order would lose them: a class change after the rules clears them on the node and in the cache
        final back = InputChannelConfig.factoryDefault(2, adio: true)..type = kInTypeAnalog;
        final s = h.run(() => h.service.saveChannel(kIo, 2, back));
        expect(s.ok, isTrue);
        expect(h.node.rules[2][0].isEmpty, isTrue);
        expect(h.state.tables.rules[2].every((x) => x != null && x.isEmpty), isTrue, reason: 'the cache follows');
        // the same class (only a new gain): the rules stay
        h.run(() => h.service.saveRule(kIo, 2, 0, InputRule(condition: kInCondAbove, t1: 1, flags: kInRuleFlagNotify)));
        h.run(() => h.service.saveChannel(kIo, 2, back..scaleA = 0.002));
        expect(h.node.rules[2][0].isEmpty, isFalse);
        expect(h.state.tables.rules[2][0]!.isEmpty, isFalse);
        h.service.dispose();
      });
    });

    test('review m5: a class-changing save on a KIPL-IO- node whose firmware is not known yet leaves its cached rules '
        '"not read" (it may be a 0.2.0 that cleared them); another name keeps them', () {
      fakeAsync((async) {
        final h = IoHarness(async);
        expect(h.state.firmware, isNull);
        h.state.tables.channels[0] = InputChannelConfig.factoryDefault(0); // analog
        h.state.tables.rules[0][0] = InputRule(condition: kInCondAbove, t1: 1, flags: kInRuleFlagNotify);
        h.state.tables.rules[0][1] = InputRule.empty();
        h.run(() =>
            h.service.saveChannel(kIo, 0, InputChannelConfig.factoryDefault(0, adio: true), name: 'KIPL-IO-A1B2C3'));
        expect(h.state.firmware, isNull, reason: 'a CFG_SET says no firmware');
        expect(h.state.tables.rules[0], everyElement(isNull));

        h.state.tables.channels[1] = InputChannelConfig.factoryDefault(1);
        h.state.tables.rules[1][0] = InputRule(condition: kInCondAbove, t1: 1, flags: kInRuleFlagNotify);
        h.run(() =>
            h.service.saveChannel(kIo, 1, InputChannelConfig.factoryDefault(1, adio: true), name: 'Hall inputs'));
        expect(h.state.tables.rules[1][0], isNotNull);
        h.service.dispose();
      });
    });

    test('a 0.1.0 node never clears rules on a CFG_SET (its cache keeps them too)', () {
      fakeAsync((async) {
        final h = IoHarness(async, fw: const [0, 1, 0]);
        h.state.firmware = const [0, 1, 0];
        h.run(() => h.service.readChannels(kIo));
        h.run(() => h.service.saveRule(kIo, 0, 0, InputRule(condition: kInCondAbove, t1: 1, flags: kInRuleFlagNotify)));
        h.run(() => h.service.saveChannel(kIo, 0, InputChannelConfig.factoryDefault(0)..type = kInTypeDigital));
        expect(h.node.rules[0][0].isEmpty, isFalse);
        expect(h.state.tables.rules[0][0]!.isEmpty, isFalse);
        h.service.dispose();
      });
    });

    test('firmware not known: INFO first; a 0.1.0 node gets the binary PIR recipe; a silent node gets nothing', () {
      fakeAsync((async) {
        final h = IoHarness(async, fw: const [0, 1, 0]);
        final r = h.run(() => h.service.setUpPresence(kIo, channel: 2, target: const PresenceTarget.onOff(0x0011)));
        expect(r.ok, isTrue);
        expect(h.vendor().take(3), ['e4', 'd0 02', 'd1 02 $kCfgPir010Low']);
        expect(r.recipe!.adio, isFalse);
        expect(r.steps.first.what, 'Input set-up (presence (PIR) sensor)');
        h.service.dispose();

        final silent = IoHarness(async);
        silent.node.silent = true;
        final s = silent.run(() => silent.service.setUpPresence(kIo, channel: 2, target: const PresenceTarget.onOff(1)));
        expect(s.ok, isFalse);
        expect(s.problem, 'The module did not say its firmware version - nothing was written.');
        expect(silent.vendor().where((v) => v.startsWith('d1') || v.startsWith('d7')), isEmpty);
        silent.service.dispose();
      });
    });

    test('review M1: the OFF rule refused - the ON rule is not written (no "on and never off"); the result is not ok',
        () {
      fakeAsync((async) {
        final h = IoHarness(async);
        h.state.firmware = const [0, 2, 0];
        final normal = h.fake.onVendorRequest!;
        h.fake.onVendorRequest = (node, opcode, params) {
          if (opcode == kOpInRuleSet && params[1] == kPresenceRuleOff) {
            return InputRuleStatus(kInStatusStorage, params[0], params[1], InputRule.empty()).toBytes();
          }
          return normal(node, opcode, params);
        };
        final r = h.run(() => h.service.setUpPresence(kIo, channel: 3, target: const PresenceTarget.onOff(0x0011)));
        expect(r.ok, isFalse);
        expect([for (final s in r.steps) s.text],
            ['saved and read back', 'refused: storage error', 'not written (an earlier step failed)']);
        expect(h.vendor().where((v) => v.startsWith('d7 03 00')), isEmpty, reason: 'no ON rule without its OFF rule');
        expect(h.node.rules[3][0].isEmpty, isTrue);
        h.service.dispose();
      });
    });

    test('review M1: the ON rule refused or unanswered after the OFF rule - RULE_SET 0 empty deletes it again: a half '
        'set-up can only switch off; the safety step is shown', () {
      for (final silentOn in [false, true]) {
        fakeAsync((async) {
          final h = IoHarness(async);
          h.state.firmware = const [0, 2, 0];
          final normal = h.fake.onVendorRequest!;
          h.fake.onVendorRequest = (node, opcode, params) {
            // the ON rule (slot 0, condition EQUAL): refused, or stored without an answer
            if (opcode == kOpInRuleSet && params[1] == kPresenceRuleOn && params[2] == kInCondEqual) {
              if (!silentOn) return InputRuleStatus(kInStatusStorage, params[0], params[1], InputRule.empty()).toBytes();
              normal(node, opcode, params); // the node stores it, the answer is lost
              return null;
            }
            return normal(node, opcode, params);
          };
          final r = h.run(() => h.service.setUpPresence(kIo, channel: 3, target: const PresenceTarget.onOff(0x0011)));
          expect(r.ok, isFalse);
          expect(r.steps, hasLength(4));
          expect(r.steps[1].text, 'saved and read back', reason: 'the OFF rule is there');
          expect(r.steps[2].text, silentOn ? 'no answer from the input node' : 'refused: storage error');
          expect((r.steps[3].what, r.steps[3].text, r.steps[3].safety),
              ('Safety: rule 1 removed (the lights can only be switched off)', 'rule 1 deleted - write the set-up again',
                  true));
          expect(h.vendor().where((v) => v.startsWith('d7 03 00 00')), hasLength(1), reason: 'RULE_SET 0 empty');
          expect(h.node.rules[3][0].isEmpty, isTrue, reason: 'no ON rule left on the node');
          expect(hex(h.node.rules[3][1].toBytes()), kRuleOff0011s300, reason: 'the OFF rule stays');
          h.service.dispose();
        });
      }
    });

    test('testPresence: TEST RULE_0 / RULE_1 of the channel - the rule\'s own action comes back in the EVENT_NOTIFY',
        () {
      fakeAsync((async) {
        final h = IoHarness(async);
        h.state.firmware = const [0, 2, 0];
        h.run(() => h.service.setUpPresence(kIo, channel: 2, target: const PresenceTarget.onOff(0x0011)));
        final from = h.fake.requests.length;
        final (s1, n1) = h.run(() => h.service.testPresence(kIo, 2, on: true));
        final (s2, n2) = h.run(() => h.service.testPresence(kIo, 2, on: false));
        expect(h.vendor(from: from), ['e2 02 10', 'e2 02 11']);
        expect((s1!.accepted, n1!.event, n1.action, n1.result), (true, 0x10, kInActionOnOffOn, kInResultOk));
        expect((s2!.accepted, n2!.event, n2.action), (true, 0x11, kInActionOnOffOff));
        h.service.dispose();
      });
    });

    test('identify on 0.2.0: IDENTIFY {10} to the vendor model 0x02E50002, answered {0, 10}', () {
      fakeAsync((async) {
        final h = IoHarness(async);
        h.state.firmware = const [0, 2, 0];
        final r = h.run(() => h.service.identify(kIo));
        expect(h.vendor(), ['e6 0a']);
        expect(h.fake.models.single, (kOpInIdentify, kInputVendorModelId));
        expect((r.outcome, r.seconds), (InputIdentifyOutcome.ok, 10));
        expect(r.text('Hall IO'), 'Hall IO: its status LED blinks for 10 s.');
        expect(h.node.identifies, [10]);
        h.service.dispose();
      });
    });

    test('identify on 0.1.0: a node known as 0.1.x is asked nothing; an unknown one that does not answer (2 x 3 s) '
        '"needs firmware 0.2.0"', () {
      fakeAsync((async) {
        final known = IoHarness(async, fw: const [0, 1, 0]);
        known.state.firmware = const [0, 1, 0];
        final r = known.run(() => known.service.identify(kIo));
        expect(known.vendor(), isEmpty);
        expect(r.outcome, InputIdentifyOutcome.needsFirmware);
        known.service.dispose();

        final unknown = IoHarness(async, fw: const [0, 1, 0]);
        final r2 = unknown.run(() => unknown.service.identify(kIo));
        expect(unknown.vendor(), ['e6 0a', 'e6 0a']);
        expect(unknown.fake.requests[1].at - unknown.fake.requests[0].at, kInputRequestTimeout);
        expect(r2.text('Hall IO'), 'Hall IO did not answer. Identify needs firmware 0.2.0 or later.');
        unknown.service.dispose();
      });
    });
  });

  // ===============================================================================================
  group('4 the power-cycle reset texts (C-IO.5)', () {
    test('Reset / Force remove / Re-add of an AD IO Module and the radar name the power-cycle reset; a 2M and a KTH '
        'keep their keys', () {
      expect(kAdioPowerCycleResetText,
          'Switch the module on for 2-5 s, then off for at least 1 s - 4 times - then switch it on again: it leaves '
          'the mesh and goes back to the factory set-up.');
      expect(leaveMeshHint(adio: true), '$kAdioPowerCycleResetText It can then be added again.');
      expect(leaveMeshHint(), kLeaveMeshHint);
      expect(leaveMeshHint(kth: true), contains('SW1+SW3'));
      NearbyBoard board(String name, BoardAdvertState state) =>
          NearbyBoard(id: 'x', name: name, rssi: -50, state: state);
      expect(board('KIPL-IO-A1B2C3', BoardAdvertState.inMesh).hint, contains(kAdioPowerCycleResetText));
      expect(board('KIPL-IO-A1B2C3', BoardAdvertState.inMesh).hint, isNot(contains('SW3')));
      expect(board('KIPL-IO-A1B2C3', BoardAdvertState.ownNetwork).hint, contains(kAdioPowerCycleResetText));
      expect(board('KIPL-2M-A1B2C3', BoardAdvertState.inMesh).hint, contains('hold SW3 + SW4'));
    });
  });

  // ===============================================================================================
  group('5 the screens', () {
    testWidgets('the dashboard of an AD IO Module: its name, Identify, the presence entry; a presence input shows '
        'Detected / Clear, a push button Pressed, an analog input its value; "no radio" hides the RF keys', (tester) async {
      phone(tester);
      final (c, service, node) = await ioController(tester);
      final rec = presenceRecipe(channel: 0, adio: true, target: const PresenceTarget.onOff(0x0011));
      node.channels[0] = rec.config;
      node.rules[0][0] = rec.onRule;
      node.rules[0][1] = rec.offRule;
      node.channels[5] = InputChannelConfig(
          type: kInTypeAnalog, flags: kInFlagNotify, unit: 'C', name: 'Temp', scaleA: 0.01, sampleIntervalMs: 1000);
      node.radio = kInRadioNotBuiltIn;
      final state = service.stateOf(kIo)!;
      state.tables.channels[0] = rec.config;
      state.tables.rules[0][0] = rec.onRule;
      state.tables.rules[0][1] = rec.offRule;
      state.tables.channels[5] = node.channels[5];
      node.states[0] = const InputChannelState(kInStateValid | kInStateActive, 1);
      node.states[1] = const InputChannelState(kInStateValid | kInStateActive, 1);
      node.states[5] = const InputChannelState(kInStateValid, 23.5);
      service.stateOf(kIo)!.diag = InputDiagStatus.decode([
        0, 2, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0xFE, //
      ]);
      await tester.pumpWidget(ioApp(c, service, const InputNodeScreen(nodeUuid: kIo)));
      await pumpMs(tester, 500);
      expect(find.text('AD IO Module (TRF-02)'), findsOneWidget);
      expect(find.byKey(const ValueKey('input-identify')), findsOneWidget);
      expect(find.byKey(const ValueKey('presence-setup-entry')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('input-tile-0')), matching: find.text('Detected')),
          findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('input-tile-0')), matching: find.text('presence sensor')),
          findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('input-tile-1')), matching: find.text('Pressed')),
          findsOneWidget);
      // 1.7.0: V2's larger type - Input 6 is further down (the list is lazy)
      await tester.scrollUntilVisible(find.byKey(const ValueKey('input-tile-5')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.descendant(of: find.byKey(const ValueKey('input-tile-5')), matching: find.text('23.5 C')),
          findsOneWidget);
      expect(find.text('inputs only'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('input-no-radio')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('No radio (inputs only) - this module has no radio, RF remote keys are not used.'), findsOneWidget);
      expect(find.text('RF 1'), findsNothing);

      node.states[0] = const InputChannelState(kInStateValid, 0);
      await pumpMs(tester, 15200); // the next live poll (1.9.0, L-7: every 15 s - was 3200 ms after 3 s)
      await tester.scrollUntilVisible(find.byKey(const ValueKey('input-tile-0')), -200,
          scrollable: find.byType(Scrollable).first);
      expect(find.descendant(of: find.byKey(const ValueKey('input-tile-0')), matching: find.text('Clear')),
          findsOneWidget);
      await closeIo(tester, c);
    });

    testWidgets('a 0.1.0 Input Node looks as in 1.5.0 (RF Input Module, RF keys); Identify says "needs firmware 0.2.0" '
        'at once', (tester) async {
      phone(tester);
      final (c, service, node) =
          await ioController(tester, fw: const [0, 1, 0], nodeFw: const [0, 1, 0], name: 'KIPL-IN-A1B2C3');
      await tester.pumpWidget(ioApp(c, service, const InputNodeScreen(nodeUuid: kIo)));
      await pumpMs(tester, 300);
      expect(find.text('RF Input Module (TRF-02)'), findsOneWidget);
      final from = c.fake.requests.length;
      await tester.tap(find.byKey(const ValueKey('input-identify')));
      await pumpMs(tester, 300);
      expect(find.textContaining('Identify needs firmware 0.2.0 or later.'), findsOneWidget);
      expect(c.fake.requests.skip(from).where((r) => r.opcode == kOpInIdentify), isEmpty);
      await tester.scrollUntilVisible(find.text('RF 6'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('RF 6'), findsOneWidget);
      await closeIo(tester, c);
    });

    testWidgets('the board page: "AD IO Module" for firmware 0.2.0 or the name KIPL-IO-; "Input module" for 0.1.0',
        (tester) async {
      phone(tester);
      final c = await roomController();
      c.provisionedNodes = [...c.provisionedNodes, ProvisionedMeshNode(kIo)];
      c.inputNodes.setNodes([(kIo, kUIo)]);
      await c.updateNodeName(kIo, 'KIPL-IO-A1B2C3');
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kIo))));
      await tester.pump();
      expect(find.text('AD IO Module'), findsOneWidget);
      expect(find.text('Inputs, presence set-up, mappings, rules and the event log'), findsOneWidget);
      c.inputNodes.stateOf(kIo)!.firmware = const [0, 1, 0];
      c.notifyAppListeners();
      await tester.pump();
      expect(find.text('Input module'), findsOneWidget, reason: 'the firmware wins over the name');
      expect(find.text('Inputs, RF keys, mappings, rules and the event log'), findsOneWidget);
      await c.updateNodeName(kIo, 'Hall inputs');
      c.inputNodes.stateOf(kIo)!.firmware = const [0, 2, 0];
      c.notifyAppListeners();
      await tester.pump();
      expect(find.text('AD IO Module'), findsOneWidget);
      await closeIo(tester, c);
    });

    testWidgets('the guided presence set-up: Input 3, active HIGH, a light, 2 min - written and read back, each step '
        'shown; Test ON sends TEST RULE_0', (tester) async {
      phone(tester);
      final (c, service, node) = await ioController(tester);
      c.setTiles([tile(kA, kUA, 1, label: 'Hall light')]);
      await tester.pumpWidget(ioApp(c, service, const PresenceSetupScreen(nodeUuid: kIo, channel: 2)));
      await pumpMs(tester, 2000);
      expect(find.text('Presence sensor set-up'), findsOneWidget);
      expect(find.byKey(const ValueKey('presence-firmware')), findsOneWidget);
      expect(find.textContaining('Firmware 0.2.0: the input becomes a digital latching input'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('presence-test-on'))).onPressed, isNull,
          reason: 'nothing to test yet');

      await tester.tap(find.byKey(const ValueKey('presence-active-high')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('presence-device')));
      await pumpMs(tester, 500);
      await tester.tap(find.textContaining('Hall light').last);
      await pumpMs(tester, 500);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('presence-delay-120')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('presence-delay-120')));
      await tester.pump();
      final from = c.fake.requests.length;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('presence-save')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('presence-save')));
      await pumpMs(tester, 3000);

      final sent = [
        for (final r in c.fake.requests.skip(from))
          if (r.opcode != null) '${r.opcode!.toRadixString(16)} ${hex(r.params!)}'.trim(),
      ];
      final want = presenceRecipe(
          channel: 2, adio: true, activeHigh: true, offDelayS: 120, target: const PresenceTarget.onOff(kUA + 1));
      expect(sent, [
        'd1 02 ${hex(want.config.toBytes())}',
        'd0 02',
        'd7 02 01 ${hex(want.offRule.toBytes())}',
        'd7 02 00 ${hex(want.onRule.toBytes())}',
        'd6 02 01',
        'd6 02 00',
      ]);
      expect(node.channels[2].flags, 0x0D, reason: 'active HIGH = INVERT');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('presence-result')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('saved and read back'), findsNWidgets(3));
      expect(find.text('Rule 2: no presence for 2 min -> switch off'), findsOneWidget);

      await tester.scrollUntilVisible(find.byKey(const ValueKey('presence-test-on')), 200,
          scrollable: find.byType(Scrollable).first);
      final testFrom = c.fake.requests.length;
      await tester.tap(find.byKey(const ValueKey('presence-test-on')));
      await pumpMs(tester, 1500);
      expect(
          [for (final r in c.fake.requests.skip(testFrom)) if (r.opcode == kOpInTest) hex(r.params!)], ['02 10']);
      expect(node.tests, [(2, 0x10)]);
      await closeIo(tester, c);
    });

    testWidgets('rules on a digital input: offered on 0.2.0 with the presets "is active" / "inactive for ..."; not on '
        '0.1.0', (tester) async {
      phone(tester);
      final (c, service, node) = await ioController(tester);
      await tester.pumpWidget(ioApp(c, service, const InputChannelScreen(nodeUuid: kIo, index: 4)));
      await pumpMs(tester, 3000);
      expect(find.text('Rules'), findsOneWidget);
      expect(find.byKey(const ValueKey('channel-presence-setup')), findsOneWidget);
      expect(find.text('Set up as presence sensor'), findsOneWidget);

      await tester.pumpWidget(ioApp(c, service, const RuleEditorScreen(nodeUuid: kIo, channel: 4, index: 1)));
      await pumpMs(tester, 300);
      expect(find.byKey(const ValueKey('rule-preset-active')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rule-preset-inactive-300')));
      await tester.pump();
      final from = c.fake.requests.length;
      await tester.scrollUntilVisible(find.text('Save to the input node'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Save to the input node'));
      await pumpMs(tester, 1500);
      final set = c.fake.requests.skip(from).firstWhere((r) => r.opcode == kOpInRuleSet);
      final rule = InputRule.fromBytes(set.params!, 2)!;
      expect((set.params![0], set.params![1], rule.condition, rule.t1, rule.t2, rule.hysteresis),
          (4, 1, kInCondBelowFor, 0.5, 300.0, 0.0));
      expect(node.rules[4][1].condition, kInCondBelowFor);
      await closeIo(tester, c);

      final (c2, service2, _) = await ioController(tester, fw: const [0, 1, 0], nodeFw: const [0, 1, 0]);
      await tester.pumpWidget(ioApp(c2, service2, const InputChannelScreen(nodeUuid: kIo, index: 4)));
      await pumpMs(tester, 3000);
      expect(find.text('Rules'), findsNothing, reason: '0.1.0 never ran rules on a digital channel');
      await closeIo(tester, c2);
    });

    testWidgets('diagnostics of an AD IO Module: product, radio 0xFE "No radio (inputs only)", the power-cycle reset',
        (tester) async {
      phone(tester);
      final (c, service, node) = await ioController(tester);
      node.radio = kInRadioNotBuiltIn;
      await tester.pumpWidget(ioApp(c, service, const InputDiagnosticsScreen(nodeUuid: kIo)));
      await pumpMs(tester, 2000);
      expect(find.text('AD IO Module'), findsOneWidget);
      expect(find.text('No radio (inputs only)'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('input-powercycle-help')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.textContaining(kAdioPowerCycleResetText), findsOneWidget);
      await closeIo(tester, c);
    });
  });

  // ===============================================================================================
  group('6 review fixes (23-Oct)', () {
    InputRule rule(int c) => InputRule(condition: c, t1: 1, t2: 5, flags: kInRuleFlagNotify);
    final empty = InputRule.empty();

    test('m1 / m2: what the presence recipe replaces - on 0.2.0 an input of another kind (or unknown) loses ALL 4 rules; '
        'else rules 1 and 2; a rule never read (null) may hold a rule; the recipe itself is rewritten silently', () {
      final analog = InputChannelConfig.factoryDefault(0);
      final button = InputChannelConfig.factoryDefault(0, adio: true);
      expect(presenceReplaceOf(adio: true, cfg: analog, rules: [empty, empty, empty, rule(kInCondAbove)]),
          PresenceReplace.all4, reason: 'm1: not "rules 3 and 4 stay"');
      expect(presenceReplaceOf(adio: true, cfg: analog, rules: [null, null, null, null]), PresenceReplace.all4);
      expect(presenceReplaceOf(adio: true, cfg: analog, rules: [empty, empty, empty, empty]), PresenceReplace.none);
      expect(presenceReplaceOf(adio: true, cfg: null, rules: [empty, empty, null, empty]), PresenceReplace.all4);
      expect(presenceReplaceOf(adio: true, cfg: button, rules: [null, empty, rule(kInCondAbove), null]),
          PresenceReplace.rules12, reason: 'm2: rule 1 never read');
      expect(presenceReplaceOf(adio: true, cfg: button, rules: [empty, empty, rule(kInCondAbove), null]),
          PresenceReplace.none, reason: 'the same kind: rules 3 and 4 stay');
      expect(presenceReplaceOf(adio: false, cfg: analog, rules: [empty, empty, rule(kInCondAbove), empty]),
          PresenceReplace.none, reason: '0.1.0 never clears');
      expect(presenceReplaceOf(adio: false, cfg: analog, rules: [rule(kInCondAbove), empty, empty, empty]),
          PresenceReplace.rules12);
      final r = presenceRecipe(channel: 0, adio: true, target: const PresenceTarget.onOff(0x11));
      expect(presenceReplaceOf(adio: true, cfg: r.config, rules: [r.onRule, r.offRule, null, null]), PresenceReplace.none);
    });

    test('NIT: a door contact with the recipe\'s rules is no presence sensor', () {
      final r = presenceRecipe(channel: 0, adio: false, target: const PresenceTarget.onOff(0x11));
      final door = r.config.copy()..sensorType = kInSensorDoor;
      expect(presenceSetupOf(r.config, [r.onRule, r.offRule]), isNotNull);
      expect(presenceSetupOf(door, [r.onRule, r.offRule]), isNull);
    });

    test('m3: a save that changes the kind of an input deletes its cached rules on 0.2.0 only, and only when it has '
        'some', () {
      final analog = InputChannelConfig.factoryDefault(0);
      final digital = InputChannelConfig.factoryDefault(0, adio: true);
      final rules = [rule(kInCondAbove), empty, rule(kInCondBelow), null];
      expect(rulesDeletedBySave(adio: true, before: analog, after: digital, rules: rules), 2);
      expect(rulesDeletedBySave(adio: false, before: analog, after: digital, rules: rules), 0);
      expect(rulesDeletedBySave(adio: true, before: analog, after: analog.copy()..scaleA = 0.01, rules: rules), 0);
      expect(rulesDeletedBySave(adio: true, before: analog, after: digital, rules: [empty, empty, null, null]), 0);
      expect(rulesDeletedBySave(adio: true, before: null, after: digital, rules: rules), 0);
    });

    testWidgets('m4: "A light" lists loads only - no scene, no DND / MMR / laundry service, no key-only device',
        (tester) async {
      await openMemoryBoxes();
      final c = RoomTestController();
      await c.initHive();
      c.setTiles([
        tile(kA, kUA, 1, label: 'Hall light'),
        tile(kA, kUA, 2, type: kDevScene, number: 1, label: 'Scene 1'),
        tile(kA, kUA, 3, type: kDevDoNotDisturb, number: 1, label: 'DND'),
        tile(kA, kUA, 4, type: kDevMakeMyRoom, number: 1, label: 'MMR'),
        tile(kA, kUA, 5, number: 9, module: kMapModuleNoRelay, label: 'Lamp of board B'),
      ]);
      expect([for (final (_, text) in presenceLightChoices(c)) text.split(' - ').last], ['Hall light']);
      await closeApp(tester, c);
    });

    testWidgets('m1: the page of an analog input of an AD IO Module says "all 4 rules of this input are replaced" and '
        'asks "Replace all 4 rules?" - Cancel writes nothing', (tester) async {
      phone(tester);
      final (c, service, node) = await ioController(tester);
      node.channels[3] = InputChannelConfig.factoryDefault(3); // analog
      node.rules[3][3] = InputRule(condition: kInCondAbove, t1: 2, flags: kInRuleFlagNotify);
      service.stateOf(kIo)!.tables.channels[3] = node.channels[3];
      c.setTiles([tile(kA, kUA, 1, label: 'Hall light')]);
      await tester.pumpWidget(ioApp(c, service, const PresenceSetupScreen(nodeUuid: kIo, channel: 3)));
      await pumpMs(tester, 2000);
      expect(find.byKey(const ValueKey('presence-replace-all')), findsOneWidget);
      expect(find.textContaining('stay and act'), findsNothing);
      expect(find.textContaining('stays and acts'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('presence-device')));
      await pumpMs(tester, 500);
      await tester.tap(find.textContaining('Hall light').last);
      await pumpMs(tester, 500);
      final from = c.fake.requests.length;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('presence-save')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('presence-save')));
      await pumpMs(tester, 500);
      expect(find.text('Replace all 4 rules?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await pumpMs(tester, 500);
      expect(c.fake.requests.skip(from).where((r) => r.opcode == kOpInCfgSet || r.opcode == kOpInRuleSet), isEmpty);
      expect(node.rules[3][3].isEmpty, isFalse);
      await closeIo(tester, c);
    });

    testWidgets('m3: the channel editor of an AD IO Module asks before a type change deletes the input\'s rules',
        (tester) async {
      phone(tester);
      final c = await roomController();
      c.provisionedNodes = [...c.provisionedNodes, ProvisionedMeshNode(kIo)];
      c.inputNodes.setNodes([(kIo, kUIo)]);
      final state = c.inputNodes.stateOf(kIo)!..firmware = const [0, 2, 0];
      for (var ch = 0; ch < kInputChannels; ch++) {
        state.tables.channels[ch] = InputChannelConfig.factoryDefault(ch);
      }
      state.tables.rules[0][0] = InputRule(condition: kInCondAbove, t1: 2, flags: kInRuleFlagNotify);
      await tester.pumpWidget(appOf(c, const ChannelEditorScreen(nodeUuid: kIo, channel: 0)));
      await tester.pump();
      await tester.tap(find.text('analog (sensor)'));
      await pumpMs(tester, 500);
      await tester.tap(find.text('digital (switch, contact)').last);
      await pumpMs(tester, 500);
      await tester.scrollUntilVisible(find.text('Save to the input node'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Save to the input node'));
      await pumpMs(tester, 500);
      expect(find.text('Delete this input\'s rules?'), findsOneWidget);
      expect(find.textContaining('the module deletes its 1 rule'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await pumpMs(tester, 500);
      expect(state.tables.rules[0][0]!.isEmpty, isFalse, reason: 'nothing saved');
      expect(state.tables.channels[0]!.isAnalog, isTrue);
      await closeIo(tester, c);
    });
  });
}
