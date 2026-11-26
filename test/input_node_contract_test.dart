// input_node_contract_test.dart - Lumflux Swift 1.2.0: the TRF-02 Input Node records and messages
// (Input_Node_Design.md 2.3 - 2.8), byte exact against fixtures computed by hand from the contract tables
// (offsets, little endian, IEEE float32 bit patterns written out below).

import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kipl_test_support.dart';

// float32 bit patterns used below (little endian on the wire):
//   0.5     = 0x3F000000 -> 00 00 00 3F       20.0 = 0x41A00000 -> 00 00 A0 41
//   25.5    = 0x41CC0000 -> 00 00 CC 41       1.5  = 0x3FC00000 -> 00 00 C0 3F
//   1.0     = 0x3F800000 -> 00 00 80 3F       0.05 = 0x3D4CCCCD -> CD CC 4C 3D
//   10000.0 = 0x461C4000 -> 00 40 1C 46       3950 = 0x4576E000 -> 00 E0 76 45

/// ESP A2 (ch 9) as an NTC temperature sensor (2.3), every byte computed by hand.
final List<int> ntcRecord = hexBytes(
  '02 0E 00 02 '        //  type analog, flags PULLUP|NOTIFY|SENSOR_PUB, switch 0, sensor temperature
  '14 00 2C 01 64 00 '  //  debounce 20, long 300, double 100
  'D0 07 08 01 '        //  sample 2000, filter 8, scale NTC
  '00 40 1C 46 '        //  scale_a = R25 10000
  '00 E0 76 45 '        //  scale_b = beta 3950
  '00 00 00 3F '        //  report delta 0.5
  '3C 00 '              //  publish period 60 s
  '43 00 00 00 00 00 00 00 '              // unit "C"
  '42 6F 69 6C 65 72 00 00 00 00 00 00', // name "Boiler"
);

/// Slot: SHORT -> recall scene 0x1234 to group 0xC001, transition 0x41 (1 s), delay 10 (50 ms), ACK|OPT,
/// repeat 2.
final List<int> mappingRecord = hexBytes('01 01 34 12 01 C0 41 0A 03 02 00 00');

/// Rule: BETWEEN 20.0 .. 25.5, hysteresis 0.5, hold-off 300 s, ONOFF_ON to dst 0, NOTIFY, repeat 2.
final List<int> ruleRecord = hexBytes('03 02 00 00 A0 41 00 00 CC 41 00 00 00 3F 2C 01 00 00 00 00 00 00 04 02');

void main() {
  group('identity and opcodes (2.7, 2.8)', () {
    test('composition header and model ids', () {
      expect(kInputProductId, 0x0301);
      expect(kInputVendorModelId, 0x02E50002);
      expect(isInputNodeHeader(0x02E5, 0x0301), isTrue);
      expect(isInputNodeHeader(0x02E5, 0x0201), isFalse, reason: 'the 2M panel');
      expect(isInputNodeHeader(null, 0x0301), isFalse);
      expect([kSigGenericOnOffClient, kSigSceneClient, kSigSensorServer, kSigSensorSetupServer],
          [0x1001, 0x1205, 0x1100, 0x1101]);
      expect([kSigSceneServer, kSigSceneSetupServer], [0x1203, 0x1204]);
    });

    test('opcodes 0xD0..0xE5 = 0xC0 | 0x10..0x25 and their answers', () {
      expect(kOpInCfgGet, 0xC0 | 0x10);
      expect(kOpInInfoStatus, 0xC0 | 0x25);
      expect(inputAnswerOpcode(kOpInCfgGet), 0xD2);
      expect(inputAnswerOpcode(kOpInCfgSet), 0xD2);
      expect(inputAnswerOpcode(kOpInMapSet), 0xD5);
      expect(inputAnswerOpcode(kOpInRuleGet), 0xD8);
      expect(inputAnswerOpcode(kOpInStateGet), 0xDA);
      expect(inputAnswerOpcode(kOpInLogGet), 0xDD);
      expect(inputAnswerOpcode(kOpInDiagGet), 0xDF);
      expect(inputAnswerOpcode(kOpInCfgClear), 0xE1);
      expect(inputAnswerOpcode(kOpInTest), 0xE3);
      expect(inputAnswerOpcode(kOpInInfoGet), 0xE5);
      expect(inputAnswerOpcode(kOpInEventNotify), isNull);
    });

    test('source names (2.1)', () {
      expect(inputSourceName(0), 'Input 1');
      expect(inputSourceName(7), 'Input 8');
      expect(inputSourceName(8), 'ESP A1');
      expect(inputSourceName(11), 'ESP A4');
      expect(inputSourceName(12), 'RF 1');
      expect(inputSourceName(17), 'RF 6');
    });

    test('result 8 SCENE_NOT_FOUND and 7 SIMULATED (coordinator clarification)', () {
      expect(kInResultSceneNotFound, 8);
      expect(inputResultText(8), 'scene not found');
      expect(kInResultSimulated, 7);
    });
  });

  group('channel configuration record (2.3, 48 bytes)', () {
    test('encodes byte exact', () {
      final cfg = InputChannelConfig(
        type: kInTypeAnalog,
        flags: kInFlagPullup | kInFlagNotify | kInFlagSensorPub,
        switchType: kInSwitchMomentary,
        sensorType: kInSensorTemperature,
        debounceMs: 20,
        longPressMs: 300,
        doublePressMs: 100,
        sampleIntervalMs: 2000,
        filterLength: 8,
        scaleMode: kInScaleNtc,
        scaleA: 10000,
        scaleB: 3950,
        reportDelta: 0.5,
        publishPeriodS: 60,
        unit: 'C',
        name: 'Boiler',
      );
      expect(ntcRecord, hasLength(kInputConfigBytes));
      expect(cfg.toBytes(), ntcRecord);
      expect(cfg.validate(9), isEmpty);
    });

    test('decodes byte exact and round-trips', () {
      final cfg = InputChannelConfig.fromBytes(ntcRecord)!;
      expect(cfg.type, kInTypeAnalog);
      expect(cfg.flags, 0x0E);
      expect(cfg.sensorType, kInSensorTemperature);
      expect(cfg.debounceMs, 20);
      expect(cfg.longPressMs, 300);
      expect(cfg.doublePressMs, 100);
      expect(cfg.sampleIntervalMs, 2000);
      expect(cfg.filterLength, 8);
      expect(cfg.scaleMode, kInScaleNtc);
      expect(cfg.scaleA, 10000.0);
      expect(cfg.scaleB, 3950.0);
      expect(cfg.reportDelta, 0.5);
      expect(cfg.publishPeriodS, 60);
      expect(cfg.unit, 'C');
      expect(cfg.name, 'Boiler');
      expect(cfg.toBytes(), ntcRecord);
      expect(InputChannelConfig.fromBytes(ntcRecord.sublist(0, 47)), isNull);
    });

    test('a 12-byte UTF-8 name fills the field; a longer one is cut at a character boundary', () {
      final full = InputChannelConfig(name: 'Kitchen door').toBytes().sublist(36);
      expect(full, 'Kitchen door'.codeUnits);
      // "Küchentür 12" is 14 bytes in UTF-8: cut to whole characters within 12 bytes
      final cut = InputChannelConfig(name: 'Küchentür 12').toBytes().sublist(36);
      expect(cut.length, 12);
      expect(InputChannelConfig.fromBytes(InputChannelConfig(name: 'Küchentür 12').toBytes())!.name, 'Küchentür ');
      expect(InputChannelConfig(name: 'Küchentür 12').validate(0).map((p) => p.field), contains('name'));
    });

    test('factory defaults (2.3, FR-IN-03)', () {
      final in1 = InputChannelConfig.factoryDefault(0);
      expect(in1.type, kInTypeAnalog);
      expect(in1.sensorType, kInSensorGeneric);
      expect(in1.flags, kInFlagNotify | kInFlagSensorPub);
      expect(in1.unit, 'V');
      expect(in1.name, 'Input 1');
      expect(in1.reportDelta, closeTo(0.05, 1e-9));
      expect(in1.toBytes().sublist(22, 26), hexBytes('CD CC 4C 3D'), reason: '0.05 as float32');
      expect(in1.scaleA, closeTo(3.3 / 4095, 1e-9));
      expect(in1.publishPeriodS, 30);
      final in5 = InputChannelConfig.factoryDefault(4);
      expect(in5.type, kInTypeDigital);
      expect(in5.switchType, kInSwitchMomentary);
      expect([in5.debounceMs, in5.longPressMs, in5.doublePressMs], [50, 1000, 400]);
      expect(in5.name, 'Input 5');
      final esp = InputChannelConfig.factoryDefault(8);
      expect(esp.type, kInTypeDisabled);
      expect(esp.scaleA, closeTo(0.001, 1e-9));
      expect(esp.name, 'ESP A1');
      for (var ch = 0; ch < kInputChannels; ch++) {
        expect(InputChannelConfig.factoryDefault(ch).validate(ch), isEmpty, reason: 'channel $ch');
      }
    });

    test('ranges of 2.3', () {
      List<String> bad(InputChannelConfig c) => [for (final p in c.validate(0)) p.field];
      expect(bad(InputChannelConfig(debounceMs: 9)), contains('debounce'));
      expect(bad(InputChannelConfig(debounceMs: 501)), contains('debounce'));
      expect(bad(InputChannelConfig(longPressMs: 299)), contains('long press'));
      expect(bad(InputChannelConfig(longPressMs: 10001)), contains('long press'));
      expect(bad(InputChannelConfig(doublePressMs: 1001)), contains('double press'));
      expect(bad(InputChannelConfig(sampleIntervalMs: 99)), contains('sample interval'));
      expect(bad(InputChannelConfig(filterLength: 0)), contains('filter length'));
      expect(bad(InputChannelConfig(filterLength: 17)), contains('filter length'));
      expect(bad(InputChannelConfig(type: 3)), contains('type'));
      expect(bad(InputChannelConfig(sensorType: 7)), contains('sensor type'));
      expect(bad(InputChannelConfig(flags: 0x10)), contains('flags'));
      expect(bad(InputChannelConfig(reportDelta: -1)), contains('report delta'));
      expect(bad(InputChannelConfig(scaleMode: kInScaleNtc, scaleA: 0, scaleB: 3950)), contains('R25'));
      expect(bad(InputChannelConfig(unit: 'µA')), contains('unit'));
      expect(bad(InputChannelConfig(unit: '123456789')), contains('unit'));
      expect(InputChannelConfig().validate(12).map((p) => p.field), contains('channel'));
    });

    test('binary sensors and events a mapping can use', () {
      final door = InputChannelConfig(type: kInTypeAnalog, sensorType: kInSensorDoor);
      expect(door.isBinarySensor, isTrue);
      expect(mappingEventsFor(0, door), [kInEventOnEdge, kInEventOffEdge]);
      expect(mappingEventsFor(4, InputChannelConfig.factoryDefault(4)),
          [kInEventShort, kInEventLong, kInEventDouble, kInEventOnEdge, kInEventOffEdge]);
      expect(mappingEventsFor(4, InputChannelConfig(type: kInTypeDigital, switchType: kInSwitchLatching)),
          [kInEventOnEdge, kInEventOffEdge]);
      expect(mappingEventsFor(0, InputChannelConfig.factoryDefault(0)), isEmpty, reason: 'analog acts through rules');
      expect(mappingEventsFor(8, InputChannelConfig.factoryDefault(8)), isEmpty, reason: 'disabled');
      expect(mappingEventsFor(12, null), [kInEventRfOn, kInEventRfOff, kInEventRfAny]);
    });
  });

  group('mapping record (2.5, 12 bytes)', () {
    test('encode / decode byte exact', () {
      final m = InputMapping(
        event: kInEventShort,
        action: kInActionSceneRecall,
        sceneNumber: 0x1234,
        dst: 0xC001,
        transitionTime: 0x41,
        delay: 10,
        flags: kInMapFlagAck | kInMapFlagOpt,
        repeat: 2,
      );
      expect(m.toBytes(), mappingRecord);
      final d = InputMapping.fromBytes(mappingRecord)!;
      expect([d.event, d.action, d.sceneNumber, d.dst, d.transitionTime, d.delay, d.flags, d.repeat, d.reserved],
          [1, 1, 0x1234, 0xC001, 0x41, 10, 3, 2, 0]);
      expect(d, m);
      expect(d.acknowledged, isTrue);
      expect(d.withTransition, isTrue);
      expect(m.validate(), isEmpty);
    });

    test('an empty slot (event 0 = delete) is 12 zero bytes', () {
      expect(InputMapping.empty().toBytes(), List.filled(12, 0));
      expect(InputMapping.empty().isEmpty, isTrue);
      expect(InputMapping.empty().validate(), isEmpty);
    });

    test('checks', () {
      List<String> bad(InputMapping m) => [for (final p in m.validate()) p.field];
      expect(bad(InputMapping(event: kInEventShort, action: kInActionSceneRecall, sceneNumber: 0)), contains('scene'));
      expect(bad(InputMapping(event: kInEventShort, action: kInActionOnOffOn, dst: 0x8001)), contains('destination'));
      expect(bad(InputMapping(event: kInEventShort, action: kInActionOnOffOn, repeat: 6)), contains('repeat'));
      expect(bad(InputMapping(event: kInEventShort, action: 5)), contains('action'));
      expect(bad(InputMapping(event: kInEventTest, action: kInActionOnOffOn)), contains('event'));
      expect(bad(InputMapping(event: kInEventShort, action: kInActionOnOffOn, transitionTime: 0x3F)), contains('transition'));
      expect(bad(InputMapping(event: kInEventShort, action: kInActionOnOffOn, flags: 0x04)), contains('flags'));
    });
  });

  group('rule record (2.6, 24 bytes)', () {
    test('encode / decode byte exact', () {
      final r = InputRule(
        condition: kInCondBetween,
        action: kInActionOnOffOn,
        t1: 20,
        t2: 25.5,
        hysteresis: 0.5,
        holdoffS: 300,
        flags: kInRuleFlagNotify,
        repeat: 2,
      );
      expect(r.toBytes(), ruleRecord);
      final d = InputRule.fromBytes(ruleRecord)!;
      expect([d.condition, d.action, d.t1, d.t2, d.hysteresis, d.holdoffS, d.sceneNumber, d.dst, d.flags, d.repeat],
          [3, 2, 20.0, 25.5, 0.5, 300, 0, 0, 4, 2]);
      expect(d, r);
      expect(r.validate(), isEmpty);
    });

    test('checks of the conditions', () {
      List<String> bad(InputRule r) => [for (final p in r.validate()) p.field];
      expect(bad(InputRule(condition: kInCondBetween, t1: 5, t2: 5)), contains('upper limit'));
      expect(bad(InputRule(condition: kInCondOutside, t1: 0, t2: 1, hysteresis: 0.6)), contains('hysteresis'));
      expect(bad(InputRule(condition: kInCondBelowFor, t1: 0.5, t2: 0)), contains('seconds'));
      expect(bad(InputRule(condition: kInCondChanged, t1: 0)), contains('change'));
      expect(bad(InputRule(condition: kInCondAbove, hysteresis: -1)), contains('hysteresis'));
      expect(bad(InputRule(condition: 8)), contains('condition'));
      expect(bad(InputRule(condition: kInCondAbove, action: kInActionSceneRecall)), contains('scene'));
      // PIR "no motion for 5 min" (2.6): BELOW_FOR t1 = 0.5, t2 = 300
      expect(InputRule(condition: kInCondBelowFor, t1: 0.5, t2: 300).validate(), isEmpty);
      expect(InputRule.empty().toBytes(), List.filled(24, 0));
    });
  });

  group('messages (2.8)', () {
    test('request parameters', () {
      expect(inCfgGetParams(9), [0x09]);
      expect(inCfgSetParams(9, InputChannelConfig.fromBytes(ntcRecord)!), [0x09, ...ntcRecord]);
      expect(inCfgSetParams(9, InputChannelConfig.fromBytes(ntcRecord)!), hasLength(49));
      expect(inMapGetParams(4, 2), [0x04, 0x02]);
      expect(inMapSetParams(4, 2, InputMapping.fromBytes(mappingRecord)!), [0x04, 0x02, ...mappingRecord]);
      expect(inRuleGetParams(1, 3), [0x01, 0x03]);
      expect(inRuleSetParams(1, 3, InputRule.fromBytes(ruleRecord)!), [0x01, 0x03, ...ruleRecord]);
      expect(inStateGetParams(0, 0), [0x00, 0x00]);
      expect(inLogGetParams(5, 9), [0x05, 0x05], reason: 'at most 5 per page');
      expect(inTestParams(12, kInEventRfOn), [0x0C, 0x07]);
      expect(inCfgClearParams, [0xA5, 0x5A]);
    });

    test('CFG_STATUS / MAP_STATUS / RULE_STATUS', () {
      final cfg = InputCfgStatus.decode([0x00, 0x09, ...ntcRecord])!;
      expect(cfg.ok, isTrue);
      expect(cfg.channel, 9);
      expect(cfg.config.name, 'Boiler');
      expect(cfg.toBytes(), [0x00, 0x09, ...ntcRecord]);
      expect(InputCfgStatus.decode([0x00, 0x09, ...ntcRecord.sublist(1)]), isNull);
      final map = InputMapStatus.decode([0x02, 0x04, 0x01, ...mappingRecord])!;
      expect([map.status, map.source, map.slot], [kInStatusBadParam, 4, 1]);
      expect(map.mapping.sceneNumber, 0x1234);
      final rule = InputRuleStatus.decode([0x00, 0x01, 0x03, ...ruleRecord])!;
      expect([rule.channel, rule.index, rule.rule.condition], [1, 3, kInCondBetween]);
      expect(InputRuleStatus.decode([0x00, 0x01, 0x03]), isNull);
    });

    test('STATE_STATUS: first count then flags + float32 per channel', () {
      final p = hexBytes('00 02 01 00 00 C0 3F 03 00 00 80 3F');
      final s = InputStateStatus.decode(p)!;
      expect(s.first, 0);
      expect(s.count, 2);
      expect(s.states[0].valid, isTrue);
      expect(s.states[0].active, isFalse);
      expect(s.states[0].value, 1.5);
      expect(s.states[1].active, isTrue);
      expect(s.states[1].value, 1.0);
      expect(s.stateOf(1)!.value, 1.0);
      expect(s.stateOf(2), isNull);
      expect(s.toBytes(), p);
      final down = InputStateStatus.decode(hexBytes('05 01 04 00 00 00 00'))!;
      expect(down.stateOf(5)!.linkDown, isTrue);
      expect(down.stateOf(5)!.valid, isFalse);
      expect(InputStateStatus.decode(hexBytes('00 02 01 00 00 C0 3F')), isNull, reason: 'count 2, one entry');
    });

    test('EVENT_NOTIFY (8 bytes, one segment)', () {
      final p = hexBytes('04 01 02 01 01 00 34 12');
      final n = InputEventNotify.decode(p)!;
      expect([n.source, n.event, n.seq, n.action, n.result, n.scene], [4, kInEventShort, 0x0102, 1, 0, 0x1234]);
      expect(n.toBytes(), p);
      expect(3 + p.length, lessThanOrEqualTo(11), reason: 'opcode + parameters fit an unsegmented access PDU');
      expect(InputEventNotify.decode(p.sublist(1)), isNull);
      expect(lostNotifications(10, 11), 0);
      expect(lostNotifications(10, 14), 3);
      expect(lostNotifications(0xFFFF, 0x0001), 1, reason: '16-bit wrap');
    });

    test('LOG_STATUS: total start count uptime, entries of 10 bytes (index 0 = newest)', () {
      final p = hexBytes('07 05 02 10 0E 00 00 '
          '3C 00 00 00 0C 07 02 00 00 00 '
          '45 23 01 00 00 11 00 06 00 00');
      final log = InputLogStatus.decode(p)!;
      expect([log.total, log.start, log.uptimeNowS, log.entries.length], [7, 5, 3600, 2]);
      final e0 = log.entries[0];
      expect([e0.ageS, e0.source, e0.event, e0.action, e0.result, e0.scene], [60, 12, kInEventRfOn, 2, 0, 0]);
      expect(e0.uptimeAt(log.uptimeNowS), 3540);
      final e1 = log.entries[1];
      expect([e1.ageS, e1.source, e1.event, e1.result], [0x012345, 0, 0x11, kInResultNoAction]);
      expect(log.toBytes(), p);
      expect(InputLogStatus.decode(p.sublist(0, p.length - 1)), isNull);
    });

    test('DIAG_STATUS (32 bytes)', () {
      final p = hexBytes('00 01 00 01 80 51 01 00 E8 03 00 00 E7 03 00 00 03 00 04 01 00 01 00 03 00 04 03 02 01 02 01 01');
      expect(p, hasLength(32));
      final d = InputDiagStatus.decode(p)!;
      expect(d.firmwareVersion, '0.1.0');
      expect(d.protocol, 1);
      expect(d.uptimeS, 86400);
      expect([d.events, d.actions, d.sendErrors], [1000, 999, 3]);
      expect([d.lastSource, d.lastEvent, d.lastResult, d.link], [4, 1, 0, 1]);
      expect(d.holtekVersion, '0.3.0');
      expect([d.linkFrames, d.linkErrors, d.radio], [0x01020304, 0x0102, 1]);
      expect(d.toBytes(), p);
      // link 1 = up / 0 = down; radio = the RX-TX fault code of the last 0xA0 frame: 0 = OK, not a flag byte
      expect(d.linkUp, isTrue);
      expect(d.radioOk, isFalse);
      expect(d.radioText, 'radio fault (code 1)');
      final ok = InputDiagStatus.decode([...p.sublist(0, 21), 0x00, ...p.sublist(22, 31), 0x00])!;
      expect(ok.linkUp, isFalse);
      expect(ok.radioOk, isTrue);
      expect(ok.radioText, 'OK');
      expect(InputDiagStatus.decode([...p.sublist(0, 31), 0x07])!.radioText, 'radio fault (code 7)');
    });

    test('INFO_STATUS, TEST_STATUS, CFG_CLEAR_STATUS', () {
      final info = InputInfoStatus.decode(hexBytes('01 08 04 06 04 04 32 00 01 00'))!;
      expect([info.protocol, info.holtekChannels, info.espChannels, info.rfSources], [1, 8, 4, 6]);
      expect([info.mapsPerSource, info.rulesPerChannel, info.logEntries], [4, 4, 50]);
      expect(info.firmwareVersion, '0.1.0');
      expect(info.matchesApp, isTrue);
      expect(InputInfoStatus.decode(hexBytes('02 08 04 06 04 04 32 00 01 00'))!.matchesApp, isFalse);
      final t = InputTestStatus.decode(hexBytes('00 04 01 07'))!;
      expect(t.accepted, isTrue);
      expect(t.result, kInResultSimulated);
      expect(InputTestStatus.decode(hexBytes('02 04 08 06'))!.accepted, isFalse);
      expect(decodeInputClearStatus([0x00]), 0);
      expect(decodeInputClearStatus([0x00, 0x00]), isNull);
    });
  });
}
