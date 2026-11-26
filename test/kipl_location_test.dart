// kipl_location_test.dart - Lumflux Swift 1.1.0 (V0.6.0): the Location table of C-6.3 (review P2)
// and the default labels of design 4.4.

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kipl_test_support.dart';

void main() {
  group('locationOf / deviceOfLocation (C-6.3)', () {
    test('every device has a Location <= 0x00FF and deviceOfLocation inverts it', () {
      final devices = allKiplDevices();
      expect(devices, hasLength(32 + 1 + 1 + 1 + 8 + 4 + 16 + 4 + 16));
      final seen = <int>{};
      for (final d in devices) {
        final loc = locationOf(d.type, d.number);
        expect(loc, inInclusiveRange(0x0001, 0x00FF), reason: '$d');
        expect(seen.add(loc), isTrue, reason: '$d: Location 0x${loc.toRadixString(16)} used twice');
        expect(deviceOfLocation(loc), d, reason: 'Location 0x${loc.toRadixString(16)}');
        expect(d.location, loc);
      }
      // the table is the contiguous ordinal range 0x0001..0x0053
      expect(seen, {for (var l = 0x01; l <= 0x53; l++) l});
    });

    test('the rows of C-6.3', () {
      expect(locationOf(kDevSwitch, 1), 0x0001);
      expect(locationOf(kDevSwitch, 32), 0x0020);
      expect(locationOf(kDevDoNotDisturb, 1), 0x0021);
      expect(locationOf(kDevMakeMyRoom, 1), 0x0022);
      expect(locationOf(kDevLaundry, 1), 0x0023);
      expect(locationOf(kDevCurtain, 1), 0x0024);
      expect(locationOf(kDevCurtain, 8), 0x002B);
      expect(locationOf(kDevFan, 1), 0x002C);
      expect(locationOf(kDevFan, 4), 0x002F);
      expect(locationOf(kDevDimmer, 1), 0x0030);
      expect(locationOf(kDevDimmer, 16), 0x003F);
      expect(locationOf(kDevThermostat, 1), 0x0040);
      expect(locationOf(kDevThermostat, 4), 0x0043);
      expect(locationOf(kDevScene, 1), 0x0044);
      expect(locationOf(kDevScene, 16), 0x0053);
    });

    test('devices without an element: Location 0', () {
      expect(locationOf(kDevSwitch, 0), 0);
      expect(locationOf(kDevSwitch, 33), 0);
      expect(locationOf(kDevFan, 5), 0);
      expect(locationOf(kDevDoNotDisturb, 2), 0);
      // report-only and extra DPs (C-6.3): bell, occupancy, fan speed, fan lock, proximity, settings
      for (final type in [0x01, 0x03, 0x52, 0x53, 0x62, 0x72, 0x73, 0x74, 0x75, 0x91, 0xA1, 0xA2, 0xA3]) {
        expect(locationOf(type, 1), 0, reason: 'type 0x${type.toRadixString(16)}');
      }
    });

    test('unknown Locations -> null', () {
      for (final loc in [0x0000, 0x0054, 0x00FF, 0x0100, 0x5101, 0xFFFF]) {
        expect(deviceOfLocation(loc), isNull, reason: 'Location 0x${loc.toRadixString(16)}');
      }
    });

    test('an unknown Location in a KIPL composition is a MISMATCH', () {
      final ok = KiplComposition.decodePage0(encodeCompositionPage0(const [TestDeviceElement(0x0001)]))!;
      expect(ok.layoutHash(), isNotNull);
      final bad = KiplComposition.decodePage0(encodeCompositionPage0(const [TestDeviceElement(0x0060)]))!;
      expect(bad.isKiplLayout1, isTrue);
      expect(bad.layoutHash(), isNull);
      final map = KiplDeviceMap.fromPages(encodeMapPages(entries: const [
        KiplMapEntry(element: 1, type: kDevSwitch, number: 1, flags: 0x05),
      ], runningHash: ok.layoutHash()!))!;
      expect(ok.matchesMap(map), isTrue);
      expect(bad.matchesMap(map), isFalse);
    });

    test('the V0.5.x device-word Locations (0x5101 ...) are not in the table', () {
      // V0.6.0 replaced the device word by the ordinal (review P2): a node still sending device words
      // is a MISMATCH, never a silent mislabel
      expect(deviceOfLocation(0x0001), const KiplDeviceId(kDevSwitch, 1));
      expect(deviceOfLocation(0x5101), isNull);
      expect(deviceOfLocation(0x0401), isNull);
    });
  });

  group('default labels (design 4.4)', () {
    test('per device type', () {
      expect(defaultLabel(kDevSwitch, 3), 'Lamp 3');
      expect(defaultLabel(kDevDoNotDisturb, 1), 'Do not disturb');
      expect(defaultLabel(kDevMakeMyRoom, 1), 'Make my room');
      expect(defaultLabel(kDevLaundry, 1), 'Laundry');
      expect(defaultLabel(kDevCurtain, 2), 'Curtain 2');
      expect(defaultLabel(kDevFan, 1), 'Fan 1');
      expect(defaultLabel(kDevDimmer, 16), 'Dimmer 16');
      expect(defaultLabel(kDevThermostat, 4), 'Thermostat 4');
      expect(defaultLabel(kDevScene, 5), 'Scene 5');
    });

    test('by Location, unknown Location "Device 0xLLLL"', () {
      expect(defaultLabelOfLocation(0x0001), 'Lamp 1');
      expect(defaultLabelOfLocation(0x002C), 'Fan 1');
      expect(defaultLabelOfLocation(0x0054), 'Device 0x0054');
      expect(defaultLabelOfLocation(0x0000), 'Device 0x0000');
    });

    test('an unknown device type is named by its DP word', () {
      expect(defaultLabel(0x53, 1), 'Device 0x5301');
    });

    test('label keys "<type>:<number>" in decimal', () {
      expect(const KiplDeviceId(kDevScene, 1).labelKey, '129:1');
      expect(const KiplDeviceId(kDevSwitch, 12).labelKey, '0:12');
      expect(const KiplDeviceId(kDevFan, 1).dpWord, 0x5101);
    });
  });

  group('contract constants (C-6, C-8, C-10)', () {
    test('identity and models', () {
      expect(isKiplLayout1(0x02E5, 0x0201, 0x0001), isTrue);
      expect(isKiplLayout1(0x02E5, 0x0201, 0x0002), isFalse);
      expect(isKiplLayout1(0x0059, 0x0201, 0x0001), isFalse);
      expect(isKiplLayout1(null, null, null), isFalse);
      expect(kKiplVendorModelId, 0x02E50001);
      expect(isVendorModelId(kKiplVendorModelId), isTrue);
      expect(isVendorModelId(kSigGenericLevelServer), isFalse);
    });

    test('vendor opcodes on the air: 0xC0|n, 0xE5, 0x02', () {
      expect(vendorOpcodeBytes(kOpMapGet), [0xC5, 0xE5, 0x02]);
      expect(vendorOpcodeBytes(kOpStatesStatus), [0xC8, 0xE5, 0x02]);
      expect([kOpDpGet, kOpDpSet, kOpDpSetUnack, kOpDpStatus, kOpMapGet, kOpMapStatus, kOpStatesGet, kOpStatesStatus],
          [0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8]);
    });

    test('bind status handling of C-10.1', () {
      expect(kiplBindOutcome(0x00), KiplBindOutcome.bound);
      expect(kiplBindOutcome(0x03), KiplBindOutcome.addAppKeyAgain);
      expect(kiplBindOutcome(0x01), KiplBindOutcome.compositionMismatch);
      expect(kiplBindOutcome(0x02), KiplBindOutcome.compositionMismatch);
      for (final s in [0x05, 0x09, 0x0E, 0x10]) {
        expect(kiplBindOutcome(s), KiplBindOutcome.retryLater, reason: 'status 0x${s.toRadixString(16)}');
      }
      expect(kiplBindOutcome(0x0D), KiplBindOutcome.failed);
    });

    test('timeouts x tries of C-10.1 and limits of C-10.2 / C-10.7', () {
      expect([kPolicyCompositionGet.timeout, kPolicyCompositionGet.tries], [const Duration(seconds: 10), 2]);
      expect([kPolicyAppKeyAdd.timeout, kPolicyAppKeyAdd.tries], [const Duration(seconds: 4), 3]);
      expect([kPolicyModelAppBind.timeout, kPolicyModelAppBind.tries], [const Duration(seconds: 4), 3]);
      expect([kPolicyMapGet.timeout, kPolicyMapGet.tries], [const Duration(seconds: 3), 3]);
      expect([kPolicyPublicationSet.timeout, kPolicyPublicationSet.tries], [const Duration(seconds: 4), 3]);
      expect([kPolicyStatesGet.timeout, kPolicyStatesGet.tries], [const Duration(seconds: 3), 3]);
      expect(kQuietGapAfterTimeout, const Duration(milliseconds: 1500));
      expect(kBindRetryWait, const Duration(milliseconds: 500));
      expect(kSetStatusWait, const Duration(milliseconds: 1200)); // 1.9.0 (L-2): was 2000 ms
      expect(kBulkInFlightPerNode, 8);
      expect(kBulkSendGap, const Duration(milliseconds: 25));
      expect(kMaxDeviceElements, 24);
      expect(kPublishTtl, 0xFF);
      expect(kPublishRetransmitCount, 0); // 1.9.0 (L-3): was 1
      expect(kPublishRetransmitCountBefore190, 1);
    });

    test('node UUIDs compare without dashes and case', () {
      expect(normalizeNodeUuid(' 00000000-0000-1000-8000-24DCC3A1B2C3 '), '0000000000001000800024dcc3a1b2c3');
    });
  });
}
