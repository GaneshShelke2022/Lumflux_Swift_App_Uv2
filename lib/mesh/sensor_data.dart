// sensor_data.dart - Lumflux Swift 1.2.0: SIG Sensor messages in pure Dart (Mesh Model 1.0.1 section 4.2)
// for the TRF-02 Input Node's Sensor Servers (Input_Node_Design.md 2.7).
//
//   - Marshalled Sensor Data of a Sensor Status (formats A and B) -> property id + raw value;
//   - the value of each property the Input Node uses -> number, unit, text (2.7 table);
//   - Sensor Descriptor Status and Sensor Cadence Status / Set (layout and value sizes of 2.7 / the
//     firmware's answer: property(2), (trigger << 7) | divisor, delta down / up, min interval, fast low / high).
//
// The library's own SensorStatus parser was wrong for format B (fixed in 0.13.0+kipl2, but the app does
// not rely on it: the plugin forwards the raw parameters). Decoders never throw on input from the air.

import 'dart:math' as math;

import 'input_node_contract.dart';

// ---------------------------------------------------------------------------------------------
// Property ids (2.7)
// ---------------------------------------------------------------------------------------------

const int kPropChannelDisabled = 0xFF00; // vendor, zero-length value
const int kPropDoorContact = 0xFF01; //     vendor, uint8 0 closed / 1 open
const int kPropInputState = 0xFF04; //      vendor, uint8 0/1
const int kPropScaledValue = 0xFF05; //     vendor, sint32 value x 1000
const int kPropMotionSensed = 0x0042; //    Percentage 8 (uint8, 0.5 %)
const int kPropAmbientLight = 0x004E; //    Illuminance (uint24, 0.01 lux)
const int kPropInputVoltage = 0x0059; //    Voltage (uint16, 1/64 V)

/// The temperature property of an analog temperature channel (contract change 17-Oct-2026, firmware
/// review): 0x0075 Precise Present Ambient Temperature = Temperature (sint16, 0.01 C, 2 octets, format A).
const int kPropPreciseTemperature = 0x0075;

/// 0x0056 Present Indoor Ambient Temperature = Temperature 8 (sint8, 0.5 C, 1 octet). The first contract
/// used it with a sint16 value by mistake; the Input Node no longer sends it, the app still decodes it.
const int kPropIndoorTemperature8 = 0x0056;

/// Highest property id format A can carry (11 bits).
const int kFormatAMaxProperty = 0x07FF;

/// The value size (octets) of a property the Input Node uses, or null for an unknown property (2.7 and
/// the cadence note: 0xFF04 / 0xFF01 / 0x0042 = 1, 0x0075 / 0x0059 = 2, 0x004E = 3, 0xFF05 = 4; 0x0056 = 1).
int? sensorValueSize(int propertyId) {
  switch (propertyId) {
    case kPropChannelDisabled:
      return 0;
    case kPropInputState:
    case kPropDoorContact:
    case kPropMotionSensed:
    case kPropIndoorTemperature8:
      return 1;
    case kPropPreciseTemperature:
    case kPropInputVoltage:
      return 2;
    case kPropAmbientLight:
      return 3;
    case kPropScaledValue:
      return 4;
    default:
      return null;
  }
}

/// The property the Sensor Server of a channel with [config] reports (2.7 table).
int sensorPropertyForChannel(InputChannelConfig config) {
  if (config.isDisabled) return kPropChannelDisabled;
  if (config.isDigital) return kPropInputState;
  switch (config.sensorType) {
    case kInSensorDoor:
      return kPropDoorContact;
    case kInSensorTemperature:
      return kPropPreciseTemperature;
    case kInSensorPir:
      return kPropMotionSensed;
    case kInSensorLight:
      return kPropAmbientLight;
    case kInSensorVoltage:
      return kPropInputVoltage;
    default:
      return kPropScaledValue; // generic and current
  }
}

/// The name of a property (the diagnostics page).
String sensorPropertyName(int propertyId) {
  switch (propertyId) {
    case kPropChannelDisabled:
      return 'Channel Disabled';
    case kPropDoorContact:
      return 'Door Contact';
    case kPropInputState:
      return 'Input State';
    case kPropScaledValue:
      return 'Scaled Value';
    case kPropMotionSensed:
      return 'Motion Sensed';
    case kPropAmbientLight:
      return 'Present Ambient Light Level';
    case kPropPreciseTemperature:
      return 'Precise Present Ambient Temperature';
    case kPropIndoorTemperature8:
      return 'Present Indoor Ambient Temperature';
    case kPropInputVoltage:
      return 'Present Input Voltage';
    default:
      return 'Property 0x${propertyId.toRadixString(16).padLeft(4, '0')}';
  }
}

// ---------------------------------------------------------------------------------------------
// Marshalled Sensor Data (Mesh Model 4.2.14)
// ---------------------------------------------------------------------------------------------

/// One property of a Sensor Status.
class MarshalledSensorValue {
  const MarshalledSensorValue(this.propertyId, this.raw, {this.formatB = false});

  final int propertyId;

  /// The value octets (empty = the value is unknown, or a property without value).
  final List<int> raw;

  /// True when it came in format B (1-bit format = 1, 7-bit length - 1, 16-bit id).
  final bool formatB;

  bool get isEmpty => raw.isEmpty;

  /// Encodes this value as the node does: format A for SIG ids with 1..16 octets, format B otherwise
  /// (vendor ids, a zero-length value of any id, or more than 16 octets). [forceB] always uses B.
  List<int> toBytes({bool forceB = false}) {
    final length = raw.length;
    final useA = !forceB && propertyId <= kFormatAMaxProperty && length >= 1 && length <= 16;
    if (useA) {
      final header = ((propertyId & 0x7FF) << 5) | ((length - 1) << 1); // format bit 0 = 0
      return [header & 0xFF, (header >> 8) & 0xFF, ...raw.map((b) => b & 0xFF)];
    }
    final lengthField = length == 0 ? 0x7F : length - 1;
    return [0x01 | (lengthField << 1), propertyId & 0xFF, (propertyId >> 8) & 0xFF, ...raw.map((b) => b & 0xFF)];
  }

  @override
  bool operator ==(Object other) {
    if (other is! MarshalledSensorValue || other.propertyId != propertyId || other.raw.length != raw.length) {
      return false;
    }
    for (var i = 0; i < raw.length; i++) {
      if (other.raw[i] != raw[i]) return false;
    }
    return other.formatB == formatB;
  }

  @override
  int get hashCode => Object.hash(propertyId, Object.hashAll(raw), formatB);

  @override
  String toString() => 'sensor 0x${propertyId.toRadixString(16)} ${formatB ? 'B' : 'A'} '
      '[${raw.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}]';
}

/// Decodes the parameters of a Sensor Status into its properties; null when an entry is truncated or a
/// format B length field is 0x00..0x7E but runs past the end (a malformed message).
List<MarshalledSensorValue>? parseMarshalledSensorData(List<int> params) {
  final out = <MarshalledSensorValue>[];
  var o = 0;
  while (o < params.length) {
    final octet0 = params[o] & 0xFF;
    int propertyId;
    int length;
    var formatB = false;
    if ((octet0 & 0x01) == 0) {
      // format A: format(1) length-1(4) property(11), little endian over 2 octets
      if (o + 2 > params.length) return null;
      final header = octet0 | ((params[o + 1] & 0xFF) << 8);
      length = ((header >> 1) & 0x0F) + 1;
      propertyId = header >> 5;
      o += 2;
    } else {
      // format B: format(1) length-1(7, 0x7F = zero length) property(16)
      if (o + 3 > params.length) return null;
      final lengthField = octet0 >> 1;
      length = lengthField == 0x7F ? 0 : lengthField + 1;
      propertyId = (params[o + 1] & 0xFF) | ((params[o + 2] & 0xFF) << 8);
      formatB = true;
      o += 3;
    }
    if (o + length > params.length) return null;
    out.add(MarshalledSensorValue(propertyId, List.unmodifiable(params.sublist(o, o + length).map((b) => b & 0xFF)),
        formatB: formatB));
    o += length;
  }
  return out;
}

/// The parameters of a Sensor Status with [values] (fakes, tests).
List<int> encodeSensorStatus(List<MarshalledSensorValue> values) => [for (final v in values) ...v.toBytes()];

// ---------------------------------------------------------------------------------------------
// Values (2.7 table)
// ---------------------------------------------------------------------------------------------

/// What one property value means.
enum SensorValueKind {
  /// Digital input (0xFF04): [SensorReading.active].
  inputState,

  /// Door contact (0xFF01): active = open.
  door,

  /// Motion sensed (0x0042): active = motion; value = percent.
  motion,

  /// A number with a unit (temperature, light, voltage, scaled value).
  number,

  /// The channel is disabled (0xFF00).
  disabled,

  /// No value yet (zero-length) or the "unknown" code of the characteristic.
  unknown,

  /// A property this app does not know.
  other,
}

/// A decoded property value.
class SensorReading {
  const SensorReading(this.propertyId, this.kind, {this.value, this.unit = '', this.active});

  final int propertyId;
  final SensorValueKind kind;

  /// The number (degrees C, lux, V, percent, or the scaled value), null when not a number.
  final double? value;
  final String unit;

  /// For input state / door / motion.
  final bool? active;

  bool get known => kind != SensorValueKind.unknown && kind != SensorValueKind.disabled;

  /// "21.50 C", "open", "motion", "3.30 V", "-" ...
  String get text {
    switch (kind) {
      case SensorValueKind.inputState:
        return active! ? 'ON' : 'OFF';
      case SensorValueKind.door:
        return active! ? 'open' : 'closed';
      case SensorValueKind.motion:
        return active! ? 'motion' : 'no motion';
      case SensorValueKind.number:
        return '${formatSensorNumber(value!)}${unit.isEmpty ? '' : ' $unit'}';
      case SensorValueKind.disabled:
        return 'disabled';
      case SensorValueKind.unknown:
        return '-';
      case SensorValueKind.other:
        return value == null ? '?' : formatSensorNumber(value!);
    }
  }

  @override
  String toString() => 'SensorReading(${sensorPropertyName(propertyId)}: $text)';
}

/// A number with up to 3 decimals, trailing zeros dropped ("21.5", "0.05", "1000").
String formatSensorNumber(double v) {
  if (!v.isFinite) return v.toString();
  final rounded = (v * 1000).round() / 1000;
  var s = rounded.toStringAsFixed(3);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s == '-0' ? '0' : s;
}

int _uint(List<int> b) {
  var v = 0;
  for (var i = b.length - 1; i >= 0; i--) {
    v = (v << 8) | (b[i] & 0xFF);
  }
  return v;
}

int _sint(List<int> b) {
  final u = _uint(b);
  final bits = 8 * b.length;
  return (u & (1 << (bits - 1))) != 0 ? u - (1 << bits) : u;
}

/// Decodes the value of property [propertyId] (2.7). A zero-length value is "unknown" for every property
/// (no sample yet / link down), except 0xFF00, which has no value at all.
///
/// Temperatures: 0x0075 (the Input Node's, sint16 0.01 C; 0x8000 = unknown) and 0x0056 (Temperature 8,
/// sint8 0.5 C; 0x7F = unknown - as a third-party sensor or the first contract sends it; a 2-octet 0x0056
/// value is read as sint16 0.01 C, the first contract's mistaken encoding).
SensorReading decodeSensorValue(int propertyId, List<int> raw) {
  if (propertyId == kPropChannelDisabled) return SensorReading(propertyId, SensorValueKind.disabled);
  if (raw.isEmpty) return SensorReading(propertyId, SensorValueKind.unknown);
  switch (propertyId) {
    case kPropInputState:
      return SensorReading(propertyId, SensorValueKind.inputState, active: raw[0] != 0, value: raw[0] == 0 ? 0 : 1);
    case kPropDoorContact:
      return SensorReading(propertyId, SensorValueKind.door, active: raw[0] != 0, value: raw[0] == 0 ? 0 : 1);
    case kPropMotionSensed:
      if (raw[0] == 0xFF) return SensorReading(propertyId, SensorValueKind.unknown); // Percentage 8: unknown
      return SensorReading(propertyId, SensorValueKind.motion,
          active: raw[0] != 0, value: raw[0] * 0.5, unit: '%');
    case kPropPreciseTemperature:
    case kPropIndoorTemperature8:
      if (raw.length >= 2) {
        final v = _sint(raw.sublist(0, 2));
        if (v == -0x8000) return SensorReading(propertyId, SensorValueKind.unknown); // Temperature: 0x8000 unknown
        return SensorReading(propertyId, SensorValueKind.number, value: v / 100, unit: 'C');
      }
      if (propertyId == kPropPreciseTemperature) {
        return SensorReading(propertyId, SensorValueKind.other, value: _sint(raw).toDouble());
      }
      final v8 = _sint(raw.sublist(0, 1));
      if (v8 == 0x7F) return SensorReading(propertyId, SensorValueKind.unknown); // Temperature 8: 0x7F unknown
      return SensorReading(propertyId, SensorValueKind.number, value: v8 * 0.5, unit: 'C');
    case kPropAmbientLight:
      if (raw.length < 3) return SensorReading(propertyId, SensorValueKind.other, value: _uint(raw).toDouble());
      final lux = _uint(raw.sublist(0, 3));
      if (lux == 0xFFFFFF) return SensorReading(propertyId, SensorValueKind.unknown);
      return SensorReading(propertyId, SensorValueKind.number, value: lux / 100, unit: 'lux');
    case kPropInputVoltage:
      if (raw.length < 2) return SensorReading(propertyId, SensorValueKind.other, value: _uint(raw).toDouble());
      final v = _uint(raw.sublist(0, 2));
      if (v == 0xFFFF) return SensorReading(propertyId, SensorValueKind.unknown);
      return SensorReading(propertyId, SensorValueKind.number, value: v / 64, unit: 'V');
    case kPropScaledValue:
      if (raw.length < 4) return SensorReading(propertyId, SensorValueKind.other, value: _sint(raw).toDouble());
      return SensorReading(propertyId, SensorValueKind.number, value: _sint(raw.sublist(0, 4)) / 1000);
    default:
      return SensorReading(propertyId, SensorValueKind.other,
          value: raw.length <= 4 ? _uint(raw).toDouble() : null);
  }
}

/// The value octets the node sends for [value] of [propertyId] (the inverse of [decodeSensorValue] for
/// the contract encodings; fakes and tests).
List<int> encodeSensorValue(int propertyId, double value) {
  List<int> le(int v, int n) => [for (var i = 0; i < n; i++) (v >> (8 * i)) & 0xFF];
  switch (propertyId) {
    case kPropInputState:
    case kPropDoorContact:
      return [value != 0 ? 1 : 0];
    case kPropMotionSensed:
      return [(value * 2).round().clamp(0, 200)];
    case kPropPreciseTemperature:
      return le((value * 100).round().clamp(-0x7FFF, 0x7FFF), 2);
    case kPropIndoorTemperature8:
      return [(value * 2).round().clamp(-128, 126) & 0xFF];
    case kPropAmbientLight:
      return le((value * 100).round().clamp(0, 0xFFFFFE), 3);
    case kPropInputVoltage:
      return le((value * 64).round().clamp(0, 0xFFFE), 2);
    case kPropScaledValue:
      return le((value * 1000).round().clamp(-0x7FFFFFFF, 0x7FFFFFFF), 4);
    default:
      return const [];
  }
}

// ---------------------------------------------------------------------------------------------
// Sensor Descriptor Status (Mesh Model 4.2.2)
// ---------------------------------------------------------------------------------------------

/// One Sensor Descriptor (8 octets): property(2) positive tolerance(12 bits) negative tolerance(12 bits)
/// sampling function(1) measurement period(1) update interval(1).
class SensorDescriptor {
  const SensorDescriptor({
    required this.propertyId,
    this.positiveTolerance = 0,
    this.negativeTolerance = 0,
    this.samplingFunction = 0,
    this.measurementPeriod = 0,
    this.updateInterval = 0,
  });

  final int propertyId;
  final int positiveTolerance;
  final int negativeTolerance;
  final int samplingFunction;
  final int measurementPeriod;
  final int updateInterval;

  List<int> toBytes() {
    final tol = (positiveTolerance & 0xFFF) | ((negativeTolerance & 0xFFF) << 12);
    return [
      propertyId & 0xFF,
      (propertyId >> 8) & 0xFF,
      tol & 0xFF,
      (tol >> 8) & 0xFF,
      (tol >> 16) & 0xFF,
      samplingFunction & 0xFF,
      measurementPeriod & 0xFF,
      updateInterval & 0xFF,
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is SensorDescriptor &&
      other.propertyId == propertyId &&
      other.positiveTolerance == positiveTolerance &&
      other.negativeTolerance == negativeTolerance &&
      other.samplingFunction == samplingFunction &&
      other.measurementPeriod == measurementPeriod &&
      other.updateInterval == updateInterval;

  @override
  int get hashCode =>
      Object.hash(propertyId, positiveTolerance, negativeTolerance, samplingFunction, measurementPeriod, updateInterval);
}

/// A Sensor Descriptor Status: the descriptors, or (2 octets) the one property that was not found.
class SensorDescriptorStatus {
  const SensorDescriptorStatus(this.descriptors, {this.notFound});

  final List<SensorDescriptor> descriptors;

  /// The property id of a "not found" answer.
  final int? notFound;

  static SensorDescriptorStatus? decode(List<int> p) {
    if (p.length == 2) return SensorDescriptorStatus(const [], notFound: (p[0] & 0xFF) | ((p[1] & 0xFF) << 8));
    if (p.length % 8 != 0) return null;
    return SensorDescriptorStatus(List.unmodifiable([
      for (var o = 0; o < p.length; o += 8)
        SensorDescriptor(
          propertyId: (p[o] & 0xFF) | ((p[o + 1] & 0xFF) << 8),
          positiveTolerance: (p[o + 2] & 0xFF) | ((p[o + 3] & 0x0F) << 8),
          negativeTolerance: ((p[o + 3] & 0xF0) >> 4) | ((p[o + 4] & 0xFF) << 4),
          samplingFunction: p[o + 5] & 0xFF,
          measurementPeriod: p[o + 6] & 0xFF,
          updateInterval: p[o + 7] & 0xFF,
        ),
    ]));
  }
}

// ---------------------------------------------------------------------------------------------
// Sensor Cadence (Mesh Model 4.2.3 / 4.2.5)
// ---------------------------------------------------------------------------------------------

/// Status Trigger Type: 0 = the deltas are values of the property, 1 = unitless percent (uint16, 0.01 %).
const int kCadenceTriggerValue = 0;
const int kCadenceTriggerPercent = 1;

/// The cadence of one property: property(2), (trigger << 7) | period divisor(7 bits), delta down, delta
/// up (value size, or 2 octets for trigger type 1), min interval(1, 2^n ms), fast cadence low / high
/// (value size). Deltas and limits are the raw integer values of the property (or 0.01 % units).
class SensorCadence {
  const SensorCadence({
    required this.propertyId,
    this.periodDivisor = 0,
    this.triggerType = kCadenceTriggerValue,
    this.deltaDown = 0,
    this.deltaUp = 0,
    this.minInterval = 0,
    this.fastLow = 0,
    this.fastHigh = 0,
  });

  final int propertyId;

  /// Fast cadence period divisor, 0..15 meaningful (period / 2^n), 7 bits on the wire.
  final int periodDivisor;
  final int triggerType;
  final int deltaDown;
  final int deltaUp;

  /// Status Min Interval: 2^n milliseconds, 0..26.
  final int minInterval;
  final int fastLow;
  final int fastHigh;

  /// The minimum interval in milliseconds.
  int get minIntervalMs => minInterval >= 0 && minInterval <= 26 ? math.pow(2, minInterval).toInt() : 0;

  /// The parameter block of a Cadence Set (and of a Cadence Status). Null when the property's value size
  /// is unknown (the app cannot size the fields).
  List<int>? toBytes() {
    final size = sensorValueSize(propertyId);
    if (size == null || size == 0) return null;
    final deltaSize = triggerType == kCadenceTriggerPercent ? 2 : size;
    List<int> le(int v, int n) => [for (var i = 0; i < n; i++) (v >> (8 * i)) & 0xFF];
    return [
      ...le(propertyId, 2),
      ((triggerType & 0x01) << 7) | (periodDivisor & 0x7F),
      ...le(deltaDown, deltaSize),
      ...le(deltaUp, deltaSize),
      minInterval & 0xFF,
      ...le(fastLow, size),
      ...le(fastHigh, size),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is SensorCadence &&
      other.propertyId == propertyId &&
      other.periodDivisor == periodDivisor &&
      other.triggerType == triggerType &&
      other.deltaDown == deltaDown &&
      other.deltaUp == deltaUp &&
      other.minInterval == minInterval &&
      other.fastLow == fastLow &&
      other.fastHigh == fastHigh;

  @override
  int get hashCode =>
      Object.hash(propertyId, periodDivisor, triggerType, deltaDown, deltaUp, minInterval, fastLow, fastHigh);

  @override
  String toString() => 'cadence 0x${propertyId.toRadixString(16)} divisor $periodDivisor trigger $triggerType '
      'down $deltaDown up $deltaUp min 2^$minInterval ms fast $fastLow..$fastHigh';
}

/// A Sensor Cadence Status: just the property id (no cadence for it), or the full cadence. Values are
/// raw unsigned integers of their octets (signed properties: see [cadenceSigned]).
class SensorCadenceStatus {
  const SensorCadenceStatus(this.propertyId, this.cadence);

  final int propertyId;

  /// Null when the node answered the property id alone (cadence not supported for it).
  final SensorCadence? cadence;

  static SensorCadenceStatus? decode(List<int> p) {
    if (p.length < 2) return null;
    final property = (p[0] & 0xFF) | ((p[1] & 0xFF) << 8);
    if (p.length == 2) return SensorCadenceStatus(property, null);
    final size = sensorValueSize(property);
    if (size == null || size == 0) return null;
    final trigger = (p[2] & 0xFF) >> 7;
    final deltaSize = trigger == kCadenceTriggerPercent ? 2 : size;
    if (p.length != 3 + 2 * deltaSize + 1 + 2 * size) return null;
    int le(int o, int n) {
      var v = 0;
      for (var i = n - 1; i >= 0; i--) {
        v = (v << 8) | (p[o + i] & 0xFF);
      }
      return v;
    }

    var o = 3;
    final down = le(o, deltaSize);
    o += deltaSize;
    final up = le(o, deltaSize);
    o += deltaSize;
    final minInterval = p[o] & 0xFF;
    o += 1;
    final low = le(o, size);
    o += size;
    final high = le(o, size);
    return SensorCadenceStatus(
        property,
        SensorCadence(
          propertyId: property,
          periodDivisor: (p[2] & 0xFF) & 0x7F,
          triggerType: trigger,
          deltaDown: down,
          deltaUp: up,
          minInterval: minInterval,
          fastLow: low,
          fastHigh: high,
        ));
  }
}

/// True for the properties whose values are signed (their cadence limits are two's complement).
bool cadenceSigned(int propertyId) =>
    propertyId == kPropPreciseTemperature || propertyId == kPropIndoorTemperature8 || propertyId == kPropScaledValue;
