// sensor_scene_codec_test.dart - Lumflux Swift 1.2.0: Marshalled Sensor Data (formats A and B, Mesh Model
// 4.2.14), the property values of the Input Node (Input_Node_Design.md 2.7), Sensor Descriptor / Cadence, the
// Scene statuses (5.2.2) and the transition-time byte - fixtures computed by hand.

import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/scene_codec.dart';
import 'package:ble_mesh_app/mesh/sensor_data.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kipl_test_support.dart';

void main() {
  group('Marshalled Sensor Data', () {
    test('format B, vendor Input State 0xFF04 = 1: 01 04 FF 01', () {
      // octet0 = format 1 | (length-1 = 0) << 1 = 0x01; property 0xFF04 little endian
      final v = parseMarshalledSensorData(hexBytes('01 04 FF 01'))!;
      expect(v, hasLength(1));
      expect(v.single.propertyId, kPropInputState);
      expect(v.single.formatB, isTrue);
      expect(v.single.raw, [1]);
      expect(const MarshalledSensorValue(kPropInputState, [1], formatB: true).toBytes(), hexBytes('01 04 FF 01'));
      expect(decodeSensorValue(kPropInputState, [1]).text, 'ON');
    });

    test('format B zero length (0x7F) = unknown value / disabled channel', () {
      final door = parseMarshalledSensorData(hexBytes('FF 01 FF'))!.single;
      expect(door.propertyId, kPropDoorContact);
      expect(door.raw, isEmpty);
      expect(decodeSensorValue(door.propertyId, door.raw).kind, SensorValueKind.unknown);
      expect(const MarshalledSensorValue(kPropChannelDisabled, []).toBytes(), hexBytes('FF 00 FF'));
      expect(decodeSensorValue(kPropChannelDisabled, const []).kind, SensorValueKind.disabled);
      // an unknown SIG value is format B too (coordinator note: format B, length 0x7F, any property)
      expect(const MarshalledSensorValue(kPropPreciseTemperature, []).toBytes(), hexBytes('FF 75 00'));
    });

    test('format A, 0x0075 Precise Present Ambient Temperature 21.50 C (sint16 0.01 C): A2 0E 66 08', () {
      // contract change 17-Oct: 0x0075, not 0x0056. header = 0x0075 << 5 | (2-1) << 1 = 0x0EA2 -> A2 0E;
      // 2150 = 0x0866 -> 66 08
      final v = parseMarshalledSensorData(hexBytes('A2 0E 66 08'))!.single;
      expect([v.propertyId, v.formatB, v.raw], [kPropPreciseTemperature, false, [0x66, 0x08]]);
      final r = decodeSensorValue(v.propertyId, v.raw);
      expect(r.value, 21.5);
      expect(r.text, '21.5 C');
      expect(sensorPropertyName(0x0075), 'Precise Present Ambient Temperature');
      expect(MarshalledSensorValue(kPropPreciseTemperature, encodeSensorValue(kPropPreciseTemperature, 21.5)).toBytes(),
          hexBytes('A2 0E 66 08'));
      // negative: -5.25 C = -525 = 0xFDF3
      expect(decodeSensorValue(kPropPreciseTemperature, [0xF3, 0xFD]).value, -5.25);
      expect(decodeSensorValue(kPropPreciseTemperature, [0x00, 0x80]).kind, SensorValueKind.unknown);
    });

    test('0x0056 Temperature 8 (sint8 0.5 C, format A 1 octet) is still decoded: c0 0a 2b', () {
      // header = 0x0056 << 5 | 0 = 0x0AC0 -> C0 0A; 0x2B = 43 -> 21.5 C
      final v = parseMarshalledSensorData(hexBytes('C0 0A 2B'))!.single;
      expect([v.propertyId, v.raw], [kPropIndoorTemperature8, [0x2B]]);
      expect(decodeSensorValue(v.propertyId, v.raw).value, 21.5);
      expect(encodeSensorValue(kPropIndoorTemperature8, 21.5), [0x2B]);
      expect(decodeSensorValue(kPropIndoorTemperature8, [0x7F]).kind, SensorValueKind.unknown);
    });

    test('format A, 0x0042 motion 100 % = 200: 40 08 C8; light 123.45 lux; voltage 3.296875 V', () {
      final motion = parseMarshalledSensorData(hexBytes('40 08 C8'))!.single;
      expect(motion.propertyId, kPropMotionSensed);
      final m = decodeSensorValue(motion.propertyId, motion.raw);
      expect(m.active, isTrue);
      expect(m.value, 100.0);
      expect(decodeSensorValue(kPropMotionSensed, [0]).text, 'no motion');
      // 0x004E: header 0x004E << 5 | 2 << 1 = 0x09C4 -> C4 09; 12345 = 0x003039
      final light = parseMarshalledSensorData(hexBytes('C4 09 39 30 00'))!.single;
      expect(light.propertyId, kPropAmbientLight);
      expect(decodeSensorValue(light.propertyId, light.raw).value, 123.45);
      // 0x0059: header 0x0059 << 5 | 1 << 1 = 0x0B22 -> 22 0B; 211 = 0xD3 -> 211 / 64 V
      final volt = parseMarshalledSensorData(hexBytes('22 0B D3 00'))!.single;
      expect(volt.propertyId, kPropInputVoltage);
      expect(decodeSensorValue(volt.propertyId, volt.raw).value, 3.296875);
      expect(encodeSensorValue(kPropInputVoltage, 3.3), [0xD3, 0x00]);
    });

    test('format B, 0xFF05 scaled value -1.5 = -1500 (sint32): 07 05 FF 24 FA FF FF', () {
      final v = parseMarshalledSensorData(hexBytes('07 05 FF 24 FA FF FF'))!.single;
      expect([v.propertyId, v.raw.length], [kPropScaledValue, 4]);
      expect(decodeSensorValue(v.propertyId, v.raw).value, -1.5);
      expect(MarshalledSensorValue(kPropScaledValue, encodeSensorValue(kPropScaledValue, -1.5), formatB: true).toBytes(),
          hexBytes('07 05 FF 24 FA FF FF'));
    });

    test('several properties in one status; truncated entries are malformed', () {
      final v = parseMarshalledSensorData(hexBytes('01 04 FF 00 A2 0E 66 08'))!;
      expect(v.map((e) => e.propertyId), [kPropInputState, kPropPreciseTemperature]);
      expect(parseMarshalledSensorData(hexBytes('A2 0E 66')), isNull);
      expect(parseMarshalledSensorData(hexBytes('01 04')), isNull);
      expect(parseMarshalledSensorData(const []), isEmpty);
    });

    test('the property of a channel follows its set-up (2.7 table)', () {
      expect(sensorPropertyForChannel(InputChannelConfig.factoryDefault(4)), kPropInputState);
      expect(sensorPropertyForChannel(InputChannelConfig.factoryDefault(0)), kPropScaledValue);
      expect(sensorPropertyForChannel(InputChannelConfig.factoryDefault(8)), kPropChannelDisabled);
      InputChannelConfig analog(int s) => InputChannelConfig(type: kInTypeAnalog, sensorType: s);
      expect(sensorPropertyForChannel(analog(kInSensorDoor)), kPropDoorContact);
      expect(sensorPropertyForChannel(analog(kInSensorTemperature)), kPropPreciseTemperature);
      expect(sensorPropertyForChannel(analog(kInSensorPir)), kPropMotionSensed);
      expect(sensorPropertyForChannel(analog(kInSensorLight)), kPropAmbientLight);
      expect(sensorPropertyForChannel(analog(kInSensorVoltage)), kPropInputVoltage);
      expect(sensorPropertyForChannel(analog(kInSensorCurrent)), kPropScaledValue);
      expect([for (final p in [0xFF04, 0xFF01, 0x0042, 0x0075, 0x0059, 0x004E, 0xFF05, 0xFF00]) sensorValueSize(p)],
          [1, 1, 1, 2, 2, 3, 4, 0]);
    });
  });

  group('Sensor Descriptor and Cadence', () {
    test('descriptor 0xFF04 tolerances 0x123 / 0x456: 04 FF 23 61 45 01 00 00', () {
      const d = SensorDescriptor(propertyId: 0xFF04, positiveTolerance: 0x123, negativeTolerance: 0x456, samplingFunction: 1);
      expect(d.toBytes(), hexBytes('04 FF 23 61 45 01 00 00'));
      final s = SensorDescriptorStatus.decode(hexBytes('04 FF 23 61 45 01 00 00'))!;
      expect(s.descriptors.single, d);
      expect(SensorDescriptorStatus.decode(hexBytes('04 FF'))!.notFound, 0xFF04);
      expect(SensorDescriptorStatus.decode(hexBytes('04 FF 23')), isNull);
    });

    test('cadence of 0x0075 (2-byte values), trigger type 0, divisor 2', () {
      // property 75 00 | (0 << 7) | 2 | down 10 | up 10 | min 2^4 ms | low 2000 (20.00 C) | high 2500
      final bytes = hexBytes('75 00 02 0A 00 0A 00 04 D0 07 C4 09');
      const c = SensorCadence(
          propertyId: 0x0075, periodDivisor: 2, deltaDown: 10, deltaUp: 10, minInterval: 4, fastLow: 2000, fastHigh: 2500);
      expect(c.toBytes(), bytes);
      expect(SensorCadenceStatus.decode(bytes)!.cadence, c);
      expect(c.minIntervalMs, 16);
    });

    test('cadence of 0xFF05 (4-byte values), trigger type 1 (deltas in 0.01 % as uint16)', () {
      final bytes = hexBytes('05 FF 81 64 00 64 00 00 00 00 00 00 E8 03 00 00');
      const c = SensorCadence(
          propertyId: 0xFF05, periodDivisor: 1, triggerType: kCadenceTriggerPercent, deltaDown: 100, deltaUp: 100,
          fastLow: 0, fastHigh: 1000);
      expect(c.toBytes(), bytes);
      expect(SensorCadenceStatus.decode(bytes)!.cadence, c);
      expect(SensorCadenceStatus.decode(hexBytes('05 FF'))!.cadence, isNull, reason: 'no cadence for the property');
      expect(SensorCadenceStatus.decode(hexBytes('05 FF 81 64 00')), isNull);
      expect(const SensorCadence(propertyId: 0x1234).toBytes(), isNull, reason: 'unknown value size');
    });
  });

  group('Scene statuses (Mesh Model 5.2.2)', () {
    test('Scene Register Status 00 34 12 01 00 34 12', () {
      final r = SceneRegisterStatusMessage.decode(hexBytes('00 34 12 01 00 34 12'))!;
      expect(r.ok, isTrue);
      expect(r.currentScene, 0x1234);
      expect(r.scenes, [1, 0x1234]);
      expect(r.holds(0x1234), isTrue);
      expect(r.toBytes(), hexBytes('00 34 12 01 00 34 12'));
      expect(SceneRegisterStatusMessage.decode(hexBytes('01 00 00'))!.status, kSceneStatusRegisterFull);
      expect(SceneRegisterStatusMessage.decode(hexBytes('00 34 12 01')), isNull);
    });

    test('Scene Status short and long form', () {
      final s = SceneStatusMessage.decode(hexBytes('02 00 00'))!;
      expect(s.status, kSceneStatusNotFound);
      expect(s.ok, isFalse);
      final l = SceneStatusMessage.decode(hexBytes('00 01 00 34 12 4A'))!;
      expect([l.currentScene, l.targetScene, l.remainingTime], [1, 0x1234, 0x4A]);
      expect(l.toBytes(), hexBytes('00 01 00 34 12 4A'));
      expect(SceneStatusMessage.decode(hexBytes('00 01')), isNull);
    });

    test('transition time byte (steps | resolution << 6)', () {
      expect(encodeTransitionTime(Duration.zero), 0x00);
      expect(encodeTransitionTime(const Duration(milliseconds: 300)), 0x03);
      expect(encodeTransitionTime(const Duration(seconds: 1)), 0x0A);
      expect(encodeTransitionTime(const Duration(seconds: 10)), 0x4A);
      expect(encodeTransitionTime(const Duration(minutes: 2)), 0x8C);
      expect(encodeTransitionTime(const Duration(hours: 1)), 0xC6);
      expect(decodeTransitionTime(0x41), const Duration(seconds: 1));
      expect(decodeTransitionTime(0x86), const Duration(minutes: 1));
      expect(decodeTransitionTime(0x3F), isNull);
      expect(transitionText(0x00), 'instant');
      expect(transitionText(0x05), '500 ms');
      expect(transitionText(0x9E), '5 min');
    });
  });
}
