// kipl_level_map_test.dart - Lumflux Swift 1.1.0 (V0.6.0): Generic Level <-> raw DP value (C-7).
//
// The goldens are the tables of contract C-7 (V060_design.md section 2), recomputed there.

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('C-7 value -> level tables', () {
    test('fan speed 0..4', () {
      expect([for (var v = 0; v <= 4; v++) levelOfValue(0, 4, v)], [-32768, -16385, -1, 16383, 32767]);
    });

    test('dimmer level 0..10', () {
      expect([for (var v = 0; v <= 10; v++) levelOfValue(0, 10, v)],
          [-32768, -26215, -19661, -13108, -6554, -1, 6553, 13106, 19660, 26213, 32767]);
    });

    test('set temperature 16, 24, 32', () {
      expect(levelOfValue(16, 32, 16), -32768);
      expect(levelOfValue(16, 32, 24), -1);
      expect(levelOfValue(16, 32, 32), 32767);
    });
  });

  group('C-7 first level of each value', () {
    // valueOfLevel(first) == v and valueOfLevel(first - 1) == v - 1
    void expectFirstLevels(int lo, int hi, Map<int, int> firstLevel) {
      firstLevel.forEach((v, level) {
        expect(valueOfLevel(lo, hi, level), v, reason: 'value $v at level $level');
        expect(valueOfLevel(lo, hi, level - 1), v - 1, reason: 'value ${v - 1} just below level $level');
      });
    }

    test('fan', () {
      expectFirstLevels(0, 4, {1: -24576, 2: -8192, 3: 8192, 4: 24576});
    });

    test('dimmer', () {
      expectFirstLevels(0, 10, {
        1: -29491, 2: -22937, 3: -16384, 4: -9830, 5: -3277,
        6: 3277, 7: 9830, 8: 16384, 9: 22937, 10: 29491,
      });
    });

    test('set temperature: 17 at -30720, then every 4096 up to 32 at 30720', () {
      expectFirstLevels(16, 32, {for (var v = 17; v <= 32; v++) v: -30720 + (v - 17) * 4096});
      expect(valueOfLevel(16, 32, -2048), 24);
      expect(valueOfLevel(16, 32, 2048), 25);
    });
  });

  group('round trip and monotonic', () {
    const ranges = [
      [0, 1], [0, 2], [0, 4], [0, 10], [16, 32], [0, 50], [0, 100], [0, 255],
    ];

    test('valueOfLevel(levelOfValue(v)) == v for every value of every range', () {
      for (final r in ranges) {
        for (var v = r[0]; v <= r[1]; v++) {
          expect(valueOfLevel(r[0], r[1], levelOfValue(r[0], r[1], v)), v, reason: 'range $r value $v');
        }
      }
    });

    test('levelOfValue is strictly increasing over each range', () {
      for (final r in ranges) {
        for (var v = r[0] + 1; v <= r[1]; v++) {
          expect(levelOfValue(r[0], r[1], v), greaterThan(levelOfValue(r[0], r[1], v - 1)), reason: 'range $r value $v');
        }
      }
    });

    test('valueOfLevel is monotonic over all 65536 levels and stays in range', () {
      for (final r in ranges) {
        var previous = valueOfLevel(r[0], r[1], -32768);
        expect(previous, r[0]);
        for (var level = -32767; level <= 32767; level++) {
          final v = valueOfLevel(r[0], r[1], level);
          if (v < previous || v > r[1]) fail('range $r: level $level gives $v after $previous');
          previous = v;
        }
        expect(previous, r[1]);
      }
    });
  });

  group('clamps and degenerate ranges', () {
    test('design 5.4 clamps', () {
      expect(levelOfValue(0, 4, 9), 32767);
      expect(valueOfLevel(0, 4, 40000), 4);
      expect(valueOfLevel(16, 32, -40000), 16);
    });

    test('values below the range and levels beyond int16', () {
      expect(levelOfValue(16, 32, 0), -32768);
      expect(levelOfValue(0, 10, -5), -32768);
      expect(valueOfLevel(0, 10, 99999), 10);
      expect(valueOfLevel(0, 10, -99999), 0);
    });

    test('empty or inverted range: level -32768, value lo', () {
      expect(levelOfValue(5, 5, 5), -32768);
      expect(levelOfValue(10, 0, 3), -32768);
      expect(valueOfLevel(5, 5, 1234), 5);
      expect(valueOfLevel(10, 0, 1234), 10);
    });
  });

  group('curtain 0x41', () {
    test('Level status of the DP value: open 32767, close -32768, stop 0', () {
      expect(curtainLevel(kCurtainOpen), 32767);
      expect(curtainLevel(kCurtainClose), -32768);
      expect(curtainLevel(kCurtainStop), 0);
      expect(curtainLevel(7), 0);
    });

    test('Level Set: > 0 open, < 0 close, 0 stop', () {
      expect(curtainCommand(1), kCurtainOpen);
      expect(curtainCommand(32767), kCurtainOpen);
      expect(curtainCommand(-1), kCurtainClose);
      expect(curtainCommand(-32768), kCurtainClose);
      expect(curtainCommand(0), kCurtainStop);
    });

    test('the tile buttons Open / Stop / Close round-trip', () {
      for (final cmd in [kCurtainOpen, kCurtainStop, kCurtainClose]) {
        expect(curtainCommand(curtainLevel(cmd)), cmd);
      }
    });
  });

  group('per-device helpers', () {
    test('default ranges when no MAP was read', () {
      expect(defaultLevelRange(kDevFan), [0, 4]);
      expect(defaultLevelRange(kDevDimmer), [0, 10]);
      expect(defaultLevelRange(kDevThermostat), [16, 32]);
      expect(defaultLevelRange(kDevSwitch), [0, 1]);
    });

    test('levelForDevice / valueForDevice pick the curtain rule for 0x41 only', () {
      expect(levelForDevice(kDevCurtain, 0, 2, kCurtainClose), -32768);
      expect(valueForDevice(kDevCurtain, 0, 2, 5), kCurtainOpen);
      expect(levelForDevice(kDevFan, 0, 4, 2), -1);
      expect(valueForDevice(kDevFan, 0, 4, -1), 2);
      expect(valueForDevice(kDevDimmer, 0, 10, 16384), 8);
    });

    test('unknown DP value: level -32768, curtain 0', () {
      expect(unknownLevel(kDevFan), -32768);
      expect(unknownLevel(kDevCurtain), 0);
    });

    test('int16 little-endian bytes', () {
      expect(int16FromBytes(0xFF, 0xFF), -1);
      expect(int16FromBytes(0x00, 0x80), -32768);
      expect(int16FromBytes(0xFF, 0x7F), 32767);
      expect(int16ToBytes(-1), [0xFF, 0xFF]);
      expect(int16ToBytes(-32768), [0x00, 0x80]);
      expect(int16ToBytes(40000), [0xFF, 0x7F]);
      for (final level in [-32768, -16385, -1, 0, 1, 6553, 32767]) {
        final b = int16ToBytes(level);
        expect(int16FromBytes(b[0], b[1]), level);
      }
    });
  });
}
