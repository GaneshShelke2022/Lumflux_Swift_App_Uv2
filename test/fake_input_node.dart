// fake_input_node.dart - Lumflux Swift 1.2.0: a simulated TRF-02 Input Node for the tests. It answers the
// vendor model "Input Config" (Input_Node_Design.md 2.8) and the Sensor / Scene SIG messages through
// FakeMeshRequests' hooks, keeps its tables like the firmware (factory defaults of 2.3), and can be made
// silent, drop requests (retry tests) or store other values than it was sent (read-back tests).
//
// It is written from the same contract as the app, so it cannot catch a misread of the contract; the
// byte-exact fixtures in input_node_contract_test.dart do that.
// 1.6.0 (ADIO_V020_design.md): [FakeInputNode.firmware] (INFO / DIAG; default 0.1.0 as before), [FakeInputNode.radio]
// (DIAG; 0xFE = no radio), IDENTIFY 0xE6 answered from 0.2.0 only (0.1.0 is silent, C-IO.4), the factory set-up of
// 0.2.0 (C-IO.2) for CFG_CLEAR, 0.2.0's clear of a channel's rules when a CFG_SET changes its acquisition class
// (C-IO.3, review M2), and TEST of a RULE_n event as the firmware takes it (input_engine.c
// in_engine_test_ok: any channel 0..11; the rule's own action, NO_ACTION for an empty rule).
// 1.8.0 (GWE_V093_design.md I-93.2, I-93.5): from firmware 0.4.0 it takes event 9 and the room actions 5..8 (the app's
// own validate(room: true)) and TESTs event 9 on a latching input; below 0.4.0 it refuses them with BAD_PARAM, as the
// 0.2.0 / 0.3.0 firmware does.
// 1.8.0 review fix (L180-8): MAP_SET of event 9 is also checked against the channel as the module holds it at that
// moment (the firmware's in_config_check_map): refused (BAD_PARAM) on an analog, disabled or momentary input - the app's
// validate() alone does not decide it any more.

import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:ble_mesh_app/mesh/sensor_data.dart';

import 'fake_mesh_requests.dart';

/// The composition of a TRF-02 Input Node as the plugin reports it (2.7): element 0 Config + Health +
/// OnOff Client + Scene Client + vendor 0x02E50002, elements 1..12 Sensor Server + Sensor Setup Server.
FakeNode inputFakeNode({required String uuid, required int unicast, bool composition = true}) => FakeNode(
      uuid: uuid,
      unicast: unicast,
      compositionKnown: composition,
      header: {'cid': 0x02E5, 'pid': kInputProductId, 'vid': kInputVersionId, 'crpl': 32, 'elementCount': 13},
      elements: [
        {
          'address': unicast,
          'locationDescriptor': 0,
          'models': [
            {'modelId': 0x0000, 'publishAddress': 0},
            {'modelId': 0x0002, 'publishAddress': 0},
            {'modelId': kSigGenericOnOffClient, 'publishAddress': 0},
            {'modelId': kSigSceneClient, 'publishAddress': 0},
            {'modelId': kInputVendorModelId, 'publishAddress': 0},
          ],
        },
        for (var e = 1; e <= kInputChannels; e++)
          {
            'address': unicast + e,
            'locationDescriptor': 0,
            'models': [
              {'modelId': kSigSensorServer, 'publishAddress': 0},
              {'modelId': kSigSensorSetupServer, 'publishAddress': 0},
            ],
          },
      ],
    );

/// A generic output node with a Generic OnOff Server, a Scene Server and a Scene Setup Server on
/// element 0 (what a 2M node with scene support would look like), and [extraOnOff] more OnOff elements.
FakeNode sceneFakeNode({required String uuid, required int unicast, int extraOnOff = 1, bool sceneServer = true}) =>
    FakeNode(
      uuid: uuid,
      unicast: unicast,
      header: {'cid': 0x0059, 'pid': 0x0001, 'vid': 0x0001, 'crpl': 32, 'elementCount': 1 + extraOnOff},
      elements: [
        {
          'address': unicast,
          'locationDescriptor': 0,
          'models': [
            {'modelId': 0x0000, 'publishAddress': 0},
            {'modelId': 0x1000, 'publishAddress': 0},
            if (sceneServer) {'modelId': kSigSceneServer, 'publishAddress': 0},
            if (sceneServer) {'modelId': kSigSceneSetupServer, 'publishAddress': 0},
          ],
        },
        for (var e = 1; e <= extraOnOff; e++)
          {
            'address': unicast + e,
            'locationDescriptor': 0,
            'models': [
              {'modelId': 0x1000, 'publishAddress': 0},
            ],
          },
      ],
    );

class FakeInputNode {
  FakeInputNode({required this.unicast, this.firmware = const [0, 1, 0], this.radio = 0})
      : channels = [
          for (var ch = 0; ch < kInputChannels; ch++)
            InputChannelConfig.factoryDefault(ch, adio: isAdioFirmware(firmware)),
        ],
        mappings = List.generate(kInputSources, (_) => List.generate(kInputMapsPerSource, (_) => InputMapping.empty())),
        rules = List.generate(kInputChannels, (_) => List.generate(kInputRulesPerChannel, (_) => InputRule.empty())),
        states = List.generate(kInputChannels, (_) => const InputChannelState(0, 0));

  final int unicast;

  /// 1.6.0: the ESP firmware (INFO_STATUS / DIAG_STATUS); 0.2.0 and later answer IDENTIFY.
  List<int> firmware;

  /// 1.6.0: DIAG radio (0 OK, 0xFE no radio, else a fault code).
  int radio;

  /// 1.6.0: IDENTIFY requests answered (seconds).
  final List<int> identifies = [];

  /// 1.6.0: CFG_SETs that cleared a channel's rules (0.2.0: its acquisition class changed, C-IO.3).
  int rulesCleared = 0;

  final List<InputChannelConfig> channels;
  final List<List<InputMapping>> mappings;
  final List<List<InputRule>> rules;
  final List<InputChannelState> states;

  /// The log, newest first.
  final List<InputLogEntry> log = [];
  int uptimeS = 3600;

  /// Every vendor request it got: (opcode, params).
  final List<(int, List<int>)> received = [];

  /// Requests left to ignore (no answer), e.g. 1 = the first attempt times out.
  int dropNext = 0;

  /// True: no answer at all.
  bool silent = false;

  /// Changes a record before it is stored (a firmware that clamps or rounds): read-back mismatch.
  InputChannelConfig Function(InputChannelConfig cfg)? normaliseConfig;

  /// TEST requests accepted: (src, event).
  final List<(int, int)> tests = [];

  int clears = 0;

  /// EVENT_NOTIFY sequence counter.
  int seq = 100;

  /// False: an accepted TEST sends no EVENT_NOTIFY (a node whose publication goes to another phone).
  bool notifyTests = true;

  FakeMeshRequests? _fake;

  /// Plugs this node into [fake]: vendor requests to [unicast] are answered here; a fire-only INFO_GET /
  /// STATE_GET is answered on the vendor stream; Sensor Get to elements 1..12 too.
  void attach(FakeMeshRequests fake) {
    _fake = fake;
    final previousVendor = fake.onVendorRequest;
    fake.onVendorRequest = (node, opcode, params) =>
        node == unicast ? handle(opcode, params) : previousVendor?.call(node, opcode, params);
    final previousSend = fake.onVendorSend;
    fake.onVendorSend = (address, opcode, params) {
      if (address != unicast) {
        previousSend?.call(address, opcode, params);
        return;
      }
      final answer = handle(opcode, params);
      final answerOpcode = inputAnswerOpcode(opcode);
      if (answer != null && answerOpcode != null) fake.later(fake.answerDelay, () => fake.emitVendor(unicast, answerOpcode, answer));
    };
    final previousSig = fake.onSigRequest;
    fake.onSigRequest = (address, opcode, params) {
      final element = address - unicast;
      if (element < 1 || element > kInputChannels) return previousSig?.call(address, opcode, params);
      if (opcode == 0x8231 && !silent) {
        // Sensor Get -> Sensor Status of the channel's property
        return MeshSigStatus(address, 0x52, encodeSensorStatus([sensorValueOf(element - 1)]));
      }
      return null;
    };
  }

  /// The Sensor Status value of channel [ch] (2.7).
  MarshalledSensorValue sensorValueOf(int ch) {
    final cfg = channels[ch];
    final property = sensorPropertyForChannel(cfg);
    final s = states[ch];
    if (property == kPropChannelDisabled || !s.valid) return MarshalledSensorValue(property, const [], formatB: true);
    final value = cfg.isBinary ? (s.active ? 1.0 : 0.0) : s.value;
    return MarshalledSensorValue(property, encodeSensorValue(property, value), formatB: property > kFormatAMaxProperty);
  }

  /// 1.8.0 review fix (L180-8): event 9 is taken on input [cfg] - a latching digital or a binary input (not disabled,
  /// not momentary: a momentary input never makes the edge it would need).
  static bool changeEventAllowed(InputChannelConfig cfg) => !cfg.isDisabled && cfg.isBinary && !cfg.isMomentary;

  /// The answer parameters to [opcode] + [p], or null (no answer).
  List<int>? handle(int opcode, List<int> p) {
    received.add((opcode, List.of(p)));
    if (silent) return null;
    if (dropNext > 0) {
      dropNext--;
      return null;
    }
    switch (opcode) {
      case kOpInCfgGet:
        final ch = p[0];
        if (ch >= kInputChannels) return InputCfgStatus(kInStatusBadIndex, ch, InputChannelConfig()).toBytes();
        return InputCfgStatus(kInStatusOk, ch, channels[ch]).toBytes();
      case kOpInCfgSet:
        final ch = p[0];
        if (ch >= kInputChannels || p.length != 1 + kInputConfigBytes) {
          return InputCfgStatus(kInStatusBadIndex, ch, InputChannelConfig()).toBytes();
        }
        final cfg = InputChannelConfig.fromBytes(p, 1)!;
        if (cfg.validate(ch).isNotEmpty) return InputCfgStatus(kInStatusBadParam, ch, channels[ch]).toBytes();
        final classBefore = channels[ch].acquisitionClass;
        channels[ch] = normaliseConfig?.call(cfg) ?? cfg;
        // 1.6.0 (C-IO.3, review M2): 0.2.0 clears the 4 rules of a channel whose acquisition class changed
        if (isAdioFirmware(firmware) && channels[ch].acquisitionClass != classBefore) {
          for (var r = 0; r < kInputRulesPerChannel; r++) {
            rules[ch][r] = InputRule.empty();
          }
          rulesCleared++;
        }
        return InputCfgStatus(kInStatusOk, ch, channels[ch]).toBytes();
      case kOpInMapGet:
        final src = p[0], slot = p[1];
        if (src >= kInputSources || slot >= kInputMapsPerSource) {
          return InputMapStatus(kInStatusBadIndex, src, slot, InputMapping.empty()).toBytes();
        }
        return InputMapStatus(kInStatusOk, src, slot, mappings[src][slot]).toBytes();
      case kOpInMapSet:
        final src = p[0], slot = p[1];
        if (src >= kInputSources || slot >= kInputMapsPerSource) {
          return InputMapStatus(kInStatusBadIndex, src, slot, InputMapping.empty()).toBytes();
        }
        final m = InputMapping.fromBytes(p, 2)!;
        if (m.validate(room: isRoomFirmware(firmware)).isNotEmpty) {
          return InputMapStatus(kInStatusBadParam, src, slot, mappings[src][slot]).toBytes();
        }
        // 1.8.0 review fix (L180-8): the firmware's own check of the channel at MAP_SET time (input_config.c
        // in_config_check_map, I-93.2; review ADIO-3 for a momentary input) - event 9 only on a latching digital or a
        // binary input, whatever the app's validate() says: a mapping written before its input's CFG_SET is refused
        if (m.event == kInEventChange && (src >= kInputChannels || !changeEventAllowed(channels[src]))) {
          return InputMapStatus(kInStatusBadParam, src, slot, mappings[src][slot]).toBytes();
        }
        // event 0 = delete: the firmware clears the whole slot
        mappings[src][slot] = m.isEmpty ? InputMapping.empty() : m;
        return InputMapStatus(kInStatusOk, src, slot, mappings[src][slot]).toBytes();
      case kOpInRuleGet:
        final ch = p[0], r = p[1];
        if (ch >= kInputChannels || r >= kInputRulesPerChannel) {
          return InputRuleStatus(kInStatusBadIndex, ch, r, InputRule.empty()).toBytes();
        }
        return InputRuleStatus(kInStatusOk, ch, r, rules[ch][r]).toBytes();
      case kOpInRuleSet:
        final ch = p[0], r = p[1];
        if (ch >= kInputChannels || r >= kInputRulesPerChannel) {
          return InputRuleStatus(kInStatusBadIndex, ch, r, InputRule.empty()).toBytes();
        }
        final rule = InputRule.fromBytes(p, 2)!;
        if (rule.validate(room: isRoomFirmware(firmware)).isNotEmpty) {
          return InputRuleStatus(kInStatusBadParam, ch, r, rules[ch][r]).toBytes();
        }
        rules[ch][r] = rule.isEmpty ? InputRule.empty() : rule;
        return InputRuleStatus(kInStatusOk, ch, r, rules[ch][r]).toBytes();
      case kOpInStateGet:
        final first = p[0];
        final count = p[1] == 0 ? kInputChannels - first : p[1];
        final list = [for (var i = first; i < first + count && i < kInputChannels; i++) states[i]];
        return InputStateStatus(first, list).toBytes();
      case kOpInLogGet:
        final start = p[0];
        final count = p[1].clamp(0, kInputLogPageMax);
        final page = [for (var i = start; i < start + count && i < log.length; i++) log[i]];
        return InputLogStatus(log.length, start, uptimeS, page).toBytes();
      case kOpInDiagGet:
        return InputDiagStatus(
          firmware: firmware,
          protocol: 1,
          uptimeS: uptimeS,
          events: log.length,
          actions: 0,
          sendErrors: 0,
          lastSource: 0,
          lastEvent: 0,
          lastResult: 0,
          link: 1,
          holtekFirmware: const [0, 3, 0],
          linkFrames: 1234,
          linkErrors: 0,
          radio: radio, // 0 = radio OK, 0xFE = no radio (1.6.0), a fault code otherwise
        ).toBytes();
      case kOpInInfoGet:
        return InputInfoStatus(
          protocol: 1,
          holtekChannels: 8,
          espChannels: 4,
          rfSources: 6,
          mapsPerSource: 4,
          rulesPerChannel: 4,
          logEntries: 50,
          firmware: firmware,
        ).toBytes();
      case kOpInIdentify:
        // C-IO.4: 0.1.0 does not know the opcode (no answer)
        if (!isAdioFirmware(firmware) || p.length != 1) return null;
        identifies.add(p[0]);
        return InputIdentifyStatus(kInStatusOk, p[0]).toBytes();
      case kOpInCfgClear:
        if (p.length != 2 || p[0] != 0xA5 || p[1] != 0x5A) return [kInStatusBadParam];
        clears++;
        for (var ch = 0; ch < kInputChannels; ch++) {
          channels[ch] = InputChannelConfig.factoryDefault(ch, adio: isAdioFirmware(firmware));
          for (var r = 0; r < kInputRulesPerChannel; r++) {
            rules[ch][r] = InputRule.empty();
          }
        }
        for (final s in mappings) {
          for (var i = 0; i < s.length; i++) {
            s[i] = InputMapping.empty();
          }
        }
        return [kInStatusOk];
      case kOpInTest:
        final src = p[0], event = p[1];
        if (src >= kInputSources) return InputTestStatus(kInStatusBadIndex, src, event, kInResultNoAction).toBytes();
        // 1.6.0: a rule's event, as the firmware takes it (any channel; the rule's own action)
        if (isRuleEvent(event)) {
          if (src >= kInputChannels) return InputTestStatus(kInStatusBadParam, src, event, kInResultNoAction).toBytes();
          tests.add((src, event));
          final rule = rules[src][event - kInEventRule0];
          final fake = _fake;
          if (fake != null && notifyTests) {
            final n = InputEventNotify(
              source: src,
              event: event,
              seq: (++seq) & 0xFFFF,
              action: rule.isEmpty ? kInActionNone : rule.action,
              result: rule.isEmpty ? kInResultNoAction : kInResultOk,
              scene: rule.isEmpty ? 0 : rule.sceneNumber,
            );
            fake.later(const Duration(milliseconds: 300), () => fake.emitVendor(unicast, kOpInEventNotify, n.toBytes()));
          }
          return InputTestStatus(kInStatusOk, src, event, kInResultSimulated).toBytes();
        }
        final allowed = mappingEventsFor(src, src < kInputChannels ? channels[src] : null, room: isRoomFirmware(firmware));
        if (!allowed.contains(event)) return InputTestStatus(kInStatusBadParam, src, event, kInResultNoAction).toBytes();
        tests.add((src, event));
        // contract change 17-Oct-2026: one EVENT_NOTIFY for the tested event (its real code), with the
        // result of the mapped action (the lowest slot with that event)
        final fake = _fake;
        if (fake != null && notifyTests) {
          InputMapping? mapped;
          for (final m in mappings[src]) {
            if (!m.isEmpty && m.event == event) {
              mapped = m;
              break;
            }
          }
          final n = InputEventNotify(
            source: src,
            event: event,
            seq: (++seq) & 0xFFFF,
            action: mapped?.action ?? kInActionNone,
            result: mapped == null ? kInResultNoAction : kInResultOk,
            scene: mapped?.sceneNumber ?? 0,
          );
          fake.later(const Duration(milliseconds: 300), () => fake.emitVendor(unicast, kOpInEventNotify, n.toBytes()));
        }
        return InputTestStatus(kInStatusOk, src, event, kInResultSimulated).toBytes();
      default:
        return null;
    }
  }
}
