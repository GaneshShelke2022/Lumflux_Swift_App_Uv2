// kipl_level_map.dart - Lumflux Swift 1.1.0 (V0.6.0): Generic Level <-> raw DP value (contract C-7).
//
// Identical to the firmware's net_mesh_level_of_value() / net_mesh_value_of_level(), so a value the
// app sends comes back unchanged in the node's status: the round trip is exact for every raw
// value, and the mapping is monotonic over all 65536 levels.
//
// lo/hi = the DP's raw range from the MAP entry (fan speed 0..4, dimmer level 0..10,
// set temperature 16..32), or defaultLevelRange() when no MAP was read.

import 'kipl_contract.dart';

/// Lowest and highest Generic Level (int16).
const int kLevelMin = -32768;
const int kLevelMax = 32767;

/// Level of raw value [v] in [lo]..[hi]: lo -> -32768, hi -> 32767 (v is clamped to the range).
int levelOfValue(int lo, int hi, int v) {
  final r = hi - lo;
  if (r <= 0) return kLevelMin;
  if (v < lo) v = lo;
  if (v > hi) v = hi;
  return ((v - lo) * 65535) ~/ r - 32768; // numerator >= 0, so ~/ == C division
}

/// Raw value of [level] in [lo]..[hi] (level is clamped to int16). Rounds so that every value's
/// own level maps back to it.
int valueOfLevel(int lo, int hi, int level) {
  final r = hi - lo;
  if (r <= 0) return lo;
  if (level < kLevelMin) level = kLevelMin;
  if (level > kLevelMax) level = kLevelMax;
  return lo + ((level + 32768) * r + 32767) ~/ 65535;
}

// ---- curtain 0x41: one DP, 0 stop, 1 open, 2 close ------------------------------------------

/// Curtain DP values.
const int kCurtainStop = 0;
const int kCurtainOpen = 1;
const int kCurtainClose = 2;

/// Level status of a curtain DP value: opening 32767, closing -32768, stopped 0.
int curtainLevel(int dpValue) => dpValue == kCurtainOpen ? kLevelMax : (dpValue == kCurtainClose ? kLevelMin : 0);

/// Curtain command of a Level Set: > 0 open, < 0 close, 0 stop.
int curtainCommand(int level) => level > 0 ? kCurtainOpen : (level < 0 ? kCurtainClose : kCurtainStop);

// ---- ranges and per-device helpers -------------------------------------------------------------

/// Raw range of a device type's Level DP when no MAP was read (net_dp.c ranges).
List<int> defaultLevelRange(int deviceType) => deviceType == kDevFan
    ? [0, 4]
    : deviceType == kDevDimmer
        ? [0, 10]
        : deviceType == kDevThermostat
            ? [16, 32]
            : [0, 1];

/// Level a tile shows for raw value [value] of a device of [deviceType] (curtain: its direction).
int levelForDevice(int deviceType, int lo, int hi, int value) =>
    deviceType == kDevCurtain ? curtainLevel(value) : levelOfValue(lo, hi, value);

/// Raw value (curtain: command) a Level Set of [level] means for a device of [deviceType].
int valueForDevice(int deviceType, int lo, int hi, int level) =>
    deviceType == kDevCurtain ? curtainCommand(level) : valueOfLevel(lo, hi, level);

/// Level the node reports for an unknown DP value (C-7): -32768, curtain 0.
int unknownLevel(int deviceType) => deviceType == kDevCurtain ? 0 : kLevelMin;

/// A level as int16 from 2 little-endian bytes.
int int16FromBytes(int lo, int hi) {
  final v = (lo & 0xFF) | ((hi & 0xFF) << 8);
  return v >= 0x8000 ? v - 0x10000 : v;
}

/// The 2 little-endian bytes of an int16 level (clamped).
List<int> int16ToBytes(int level) {
  if (level < kLevelMin) level = kLevelMin;
  if (level > kLevelMax) level = kLevelMax;
  final v = level & 0xFFFF;
  return [v & 0xFF, v >> 8];
}
