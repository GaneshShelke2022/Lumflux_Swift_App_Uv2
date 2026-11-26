// schedule_protocol.dart - Pure Dart wire protocol, data models, error codes,
// and CRC32 verification for the ESP32-C3 BLE Mesh Schedule Management subsystem.
//
// Single source of truth: docs/schedule_protocol.md.
// All multi-byte integers are encoded in Little-Endian.

import 'dart:convert';
import 'dart:typed_data';
import '../../mesh/kipl_crc32.dart';

/// 16-bit Bluetooth SIG Company Identifier for Espressif Systems.
const int kScheduleCompanyId = 0x02E5;

/// 16-bit Vendor Model Identifier for Schedule Management on Element 0.
const int kScheduleVendorModelNumber = 0x0001;

/// 32-bit Vendor Model ID in Nordic nRF Mesh library format: (CID << 16) | ModelNumber.
const int kScheduleVendorModelId = (kScheduleCompanyId << 16) | kScheduleVendorModelNumber;

/// Protocol version supported by this client and firmware.
const int kScheduleProtocolVersion = 1;

/// Maximum number of schedules supported by the master node NVS storage.
const int kScheduleMaxCount = 16;

/// Maximum number of actions allowed per schedule entry.
const int kScheduleMaxActions = 8;

/// Maximum length of a schedule name in characters (UTF-8 bytes).
const int kScheduleNameMaxLen = 16;

// -----------------------------------------------------------------------------
// Vendor Opcode Identifiers (First opcode byte 0xC0..0xFF)
// -----------------------------------------------------------------------------

abstract class ScheduleOpcodes {
  static const int opBegin = 0xC1;
  static const int opActions = 0xC2;
  static const int opCommit = 0xC3;
  static const int opDelete = 0xC4;
  static const int opEnable = 0xC5;
  static const int opClear = 0xC6;
  static const int opGet = 0xC7;
  static const int opList = 0xC8;
  static const int opRunNow = 0xC9;
  static const int opTimeGet = 0xCA;

  static const int opStatus = 0xCB;
  static const int opListStatus = 0xCC;
  static const int opTimeStatus = 0xCD;
}

// -----------------------------------------------------------------------------
// Status & Error Codes
// -----------------------------------------------------------------------------

enum ScheduleStatusCode {
  ok(0x00, 'Success'),
  errBadVersion(0x01, 'Unsupported schedule protocol version'),
  errBadRange(0x02, 'Invalid time, date, or repeat setting'),
  errTooManyActions(0x03, 'Too many actions (maximum 8 allowed)'),
  errStorageFull(0x04, 'Master node schedule memory is full'),
  errCrcMismatch(0x05, 'Schedule data verification failed (CRC mismatch)'),
  errBusy(0x06, 'Master node is busy, please retry in a moment'),
  errUnknownId(0x07, 'Schedule not found on master node'),
  warnTimeNotSynced(0x08, 'Schedule saved, but master clock is not yet NTP-synchronized'),
  errDuplicateTarget(0x09, 'Multiple actions target the same device'),
  errStagingTimeout(0x0A, 'Upload timed out on master, please try again'),
  errInvalidParam(0x0B, 'Invalid parameter sent to master'),
  unknown(-1, 'Unknown response from master node');

  const ScheduleStatusCode(this.code, this.message);
  final int code;
  final String message;

  static ScheduleStatusCode fromCode(int code) {
    for (final v in ScheduleStatusCode.values) {
      if (v.code == code) return v;
    }
    return ScheduleStatusCode.unknown;
  }

  bool get isSuccess => this == ScheduleStatusCode.ok || this == ScheduleStatusCode.warnTimeNotSynced;
}

// -----------------------------------------------------------------------------
// Schedule Repeat Type Enumeration
// -----------------------------------------------------------------------------

enum ScheduleRepeatType {
  once(0),
  daily(1),
  weekdays(2),
  weekends(3),
  custom(4);

  const ScheduleRepeatType(this.value);
  final int value;

  static ScheduleRepeatType fromValue(int val) {
    for (final v in ScheduleRepeatType.values) {
      if (v.value == val) return v;
    }
    return ScheduleRepeatType.once;
  }
}

// -----------------------------------------------------------------------------
// Custom Frequency Selection (UI-level distinction for Custom repeat)
// -----------------------------------------------------------------------------

enum CustomRepeatFrequency {
  weekly,
  monthly,
  yearly,
}

// -----------------------------------------------------------------------------
// Schedule Action Model
// -----------------------------------------------------------------------------

class ScheduleAction {
  const ScheduleAction({
    required this.target,
    this.kind = 1, // 1 = Generic OnOff
    required this.value, // true = ON, false = OFF
  });

  /// Target element unicast address (or channel index 0..3 for master local relays).
  final int target;

  /// Action kind (1 = OnOff).
  final int kind;

  /// Target power state (true = ON, false = OFF).
  final bool value;

  ScheduleAction copyWith({int? target, int? kind, bool? value}) => ScheduleAction(
        target: target ?? this.target,
        kind: kind ?? this.kind,
        value: value ?? this.value,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScheduleAction && target == other.target && kind == other.kind && value == other.value;

  @override
  int get hashCode => Object.hash(target, kind, value);

  @override
  String toString() => 'Action(target: 0x${target.toRadixString(16).padLeft(4, '0')}, state: ${value ? 'ON' : 'OFF'})';
}

// -----------------------------------------------------------------------------
// Main Schedule Model
// -----------------------------------------------------------------------------

class Schedule {
  const Schedule({
    required this.id,
    this.version = kScheduleProtocolVersion,
    this.enabled = true,
    required this.hour,
    required this.minute,
    this.repeatType = ScheduleRepeatType.once,
    this.repeatDays = 0, // Bitmask: bit 0 = Sun, bit 1 = Mon ... bit 6 = Sat
    this.onceYear = 2026,
    this.onceMonth = 1,
    this.onceDay = 1,
    this.name = '',
    this.actions = const [],
    this.customFrequency = CustomRepeatFrequency.weekly,
  });

  /// Schedule ID (1..16).
  final int id;

  /// Protocol version (1).
  final int version;

  /// Enabled state.
  final bool enabled;

  /// Trigger hour (0..23 in IST).
  final int hour;

  /// Trigger minute (0..59 in IST).
  final int minute;

  /// Primary repeat type.
  final ScheduleRepeatType repeatType;

  /// Day bitmask for custom repeat (bits 0..6: Sun=1, Mon=2, Tue=4, Wed=8, Thu=16, Fri=32, Sat=64).
  final int repeatDays;

  /// Execution year for ONCE repeat (e.g. 2026).
  final int onceYear;

  /// Execution month for ONCE repeat (1..12).
  final int onceMonth;

  /// Execution day for ONCE repeat (1..31).
  final int onceDay;

  /// Human-readable schedule label (max 16 chars).
  final String name;

  /// Actions to execute when schedule triggers (max 8).
  final List<ScheduleAction> actions;

  /// UI-level custom frequency metadata (weekly, monthly, yearly).
  final CustomRepeatFrequency customFrequency;

  Schedule copyWith({
    int? id,
    int? version,
    bool? enabled,
    int? hour,
    int? minute,
    ScheduleRepeatType? repeatType,
    int? repeatDays,
    int? onceYear,
    int? onceMonth,
    int? onceDay,
    String? name,
    List<ScheduleAction>? actions,
    CustomRepeatFrequency? customFrequency,
  }) {
    return Schedule(
      id: id ?? this.id,
      version: version ?? this.version,
      enabled: enabled ?? this.enabled,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      repeatType: repeatType ?? this.repeatType,
      repeatDays: repeatDays ?? this.repeatDays,
      onceYear: onceYear ?? this.onceYear,
      onceMonth: onceMonth ?? this.onceMonth,
      onceDay: onceDay ?? this.onceDay,
      name: name ?? this.name,
      actions: actions ?? this.actions,
      customFrequency: customFrequency ?? this.customFrequency,
    );
  }

  /// Returns 12-hour formatted time string, e.g. "11:09 AM".
  String get formattedTime {
    final h12 = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    final amPm = hour >= 12 ? 'PM' : 'AM';
    final mStr = minute.toString().padLeft(2, '0');
    return '$h12:$mStr $amPm';
  }

  /// Returns human-readable repeat summary string.
  String get repeatSummary {
    switch (repeatType) {
      case ScheduleRepeatType.once:
        return 'Once only';
      case ScheduleRepeatType.daily:
        return 'Every day';
      case ScheduleRepeatType.weekdays:
        return 'Mon-Fri';
      case ScheduleRepeatType.weekends:
        return 'Weekend';
      case ScheduleRepeatType.custom:
        if (customFrequency == CustomRepeatFrequency.weekly) {
          final days = <String>[];
          const names = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
          for (var i = 0; i < 7; i++) {
            if ((repeatDays & (1 << i)) != 0) {
              days.add(names[i]);
            }
          }
          if (days.isEmpty) return 'Custom';
          if (days.length == 7) return 'Every day';
          if (days.length == 5 && repeatDays == 0x3E) return 'Mon-Fri'; // Mon..Fri (bits 1..5)
          if (days.length == 2 && repeatDays == 0x41) return 'Weekend'; // Sun (bit 0) + Sat (bit 6)
          return 'Weekly: ${days.join(', ')}';
        } else if (customFrequency == CustomRepeatFrequency.monthly) {
          return 'Monthly: day $onceDay';
        } else {
          const mNames = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
          final mStr = (onceMonth >= 1 && onceMonth <= 12) ? mNames[onceMonth] : '$onceMonth';
          return 'Yearly: $onceDay $mStr';
        }
    }
  }

  @override
  String toString() => 'Schedule #$id "$name" at $formattedTime ($repeatSummary, ${actions.length} actions)';
}

// -----------------------------------------------------------------------------
// Time & Master System Status Model
// -----------------------------------------------------------------------------

class ScheduleTimeStatus {
  const ScheduleTimeStatus({
    required this.timeValid,
    required this.lastSyncEpoch,
    required this.tzOffsetMinutes,
    required this.scheduleCount,
    required this.freeSlots,
    required this.protocolVersion,
  });

  /// True if master node has calibrated its internal clock against SNTP over Wi-Fi.
  final bool timeValid;

  /// UTC epoch timestamp of the last successful NTP sync.
  final int lastSyncEpoch;

  /// Timezone offset from UTC in minutes (+330 for IST).
  final int tzOffsetMinutes;

  /// Total count of schedules currently saved in master NVS.
  final int scheduleCount;

  /// Remaining free schedule slots on master node.
  final int freeSlots;

  /// Schedule protocol version reported by master node.
  final int protocolVersion;

  /// True if master time is NTP synchronized.
  bool get isNtpSynced => timeValid;

  /// Formatted IST time from current time or last sync epoch.
  String get formattedIstTime {
    final nowUtc = DateTime.now().toUtc();
    final ist = nowUtc.add(Duration(minutes: tzOffsetMinutes));
    final h12 = ist.hour == 0 ? 12 : (ist.hour > 12 ? ist.hour - 12 : ist.hour);
    final amPm = ist.hour >= 12 ? 'PM' : 'AM';
    final mStr = ist.minute.toString().padLeft(2, '0');
    return '$h12:$mStr $amPm (IST)';
  }

  @override
  String toString() =>
      'TimeStatus(valid: $timeValid, offset: +$tzOffsetMinutes min, schedules: $scheduleCount/$kScheduleMaxCount, free: $freeSlots)';
}

// -----------------------------------------------------------------------------
// Wire Protocol Codec Functions
// -----------------------------------------------------------------------------

class ScheduleCodec {
  /// Calculates the IEEE 802.3 CRC32 over the exact 60-byte payload of [schedule].
  static int calculateScheduleCrc(Schedule s) {
    final bytes = Uint8List(60);
    final bd = ByteData.sublistView(bytes);

    bd.setUint8(0, s.id);
    bd.setUint8(1, s.version);
    bd.setUint8(2, s.enabled ? 1 : 0);
    bd.setUint8(3, s.hour);
    bd.setUint8(4, s.minute);
    bd.setUint8(5, s.repeatType.value);
    bd.setUint8(6, s.repeatDays);
    bd.setUint16(7, s.onceYear, Endian.little);
    bd.setUint8(9, s.onceMonth);
    bd.setUint8(10, s.onceDay);

    // Name (16 bytes, null-padded)
    final nameBytes = utf8.encode(s.name);
    for (var i = 0; i < kScheduleNameMaxLen; i++) {
      bytes[11 + i] = i < nameBytes.length ? nameBytes[i] : 0;
    }

    bd.setUint8(27, s.actions.length);

    // Actions (8 slots * 4 bytes = 32 bytes)
    var offset = 28;
    for (var i = 0; i < kScheduleMaxActions; i++) {
      if (i < s.actions.length) {
        final a = s.actions[i];
        bd.setUint16(offset, a.target, Endian.little);
        bd.setUint8(offset + 2, a.kind);
        bd.setUint8(offset + 3, a.value ? 1 : 0);
      } else {
        bd.setUint32(offset, 0, Endian.little);
      }
      offset += 4;
    }

    return kiplCrc32(bytes);
  }

  /// Encodes `SCHED_VND_OP_BEGIN` payload (29 bytes).
  static Uint8List encodeBegin({required int tid, required Schedule schedule}) {
    final data = Uint8List(29);
    final bd = ByteData.sublistView(data);

    bd.setUint8(0, tid & 0xFF);
    bd.setUint8(1, schedule.id & 0xFF);
    bd.setUint8(2, schedule.version & 0xFF);
    bd.setUint8(3, schedule.enabled ? 1 : 0);
    bd.setUint8(4, schedule.hour & 0xFF);
    bd.setUint8(5, schedule.minute & 0xFF);
    bd.setUint8(6, schedule.repeatType.value & 0xFF);
    bd.setUint8(7, schedule.repeatDays & 0xFF);
    bd.setUint16(8, schedule.onceYear, Endian.little);
    bd.setUint8(10, schedule.onceMonth & 0xFF);
    bd.setUint8(11, schedule.onceDay & 0xFF);

    final nameBytes = utf8.encode(schedule.name);
    for (var i = 0; i < kScheduleNameMaxLen; i++) {
      data[12 + i] = i < nameBytes.length ? nameBytes[i] : 0;
    }

    bd.setUint8(28, schedule.actions.length & 0xFF);
    return data;
  }

  /// Decodes `SCHED_VND_OP_BEGIN` payload into partial Schedule (header).
  static (int tid, Schedule schedule)? decodeBegin(List<int> bytes) {
    if (bytes.length < 29) return null;
    final bd = ByteData.sublistView(Uint8List.fromList(bytes));

    final tid = bd.getUint8(0);
    final id = bd.getUint8(1);
    final ver = bd.getUint8(2);
    final en = bd.getUint8(3) != 0;
    final hr = bd.getUint8(4);
    final min = bd.getUint8(5);
    final repType = ScheduleRepeatType.fromValue(bd.getUint8(6));
    final repDays = bd.getUint8(7);
    final year = bd.getUint16(8, Endian.little);
    final mon = bd.getUint8(10);
    final day = bd.getUint8(11);

    final nameRaw = bytes.sublist(12, 12 + kScheduleNameMaxLen);
    final nullIdx = nameRaw.indexOf(0);
    final nameClean = nullIdx >= 0 ? nameRaw.sublist(0, nullIdx) : nameRaw;
    final name = utf8.decode(nameClean, allowMalformed: true);

    return (
      tid,
      Schedule(
        id: id,
        version: ver,
        enabled: en,
        hour: hr,
        minute: min,
        repeatType: repType,
        repeatDays: repDays,
        onceYear: year,
        onceMonth: mon,
        onceDay: day,
        name: name,
        actions: const [],
      )
    );
  }

  /// Encodes `SCHED_VND_OP_ACTIONS` chunk payload (3 + count * 4 bytes).
  static Uint8List encodeActions({
    required int tid,
    required int seq,
    required List<ScheduleAction> actions,
  }) {
    final count = actions.length;
    final data = Uint8List(3 + (count * 4));
    final bd = ByteData.sublistView(data);

    bd.setUint8(0, tid & 0xFF);
    bd.setUint8(1, seq & 0xFF);
    bd.setUint8(2, count & 0xFF);

    var offset = 3;
    for (final a in actions) {
      bd.setUint16(offset, a.target, Endian.little);
      bd.setUint8(offset + 2, a.kind & 0xFF);
      bd.setUint8(offset + 3, a.value ? 1 : 0);
      offset += 4;
    }

    return data;
  }

  /// Decodes `SCHED_VND_OP_ACTIONS` chunk.
  static (int tid, int seq, List<ScheduleAction> actions)? decodeActions(List<int> bytes) {
    if (bytes.length < 3) return null;
    final bd = ByteData.sublistView(Uint8List.fromList(bytes));

    final tid = bd.getUint8(0);
    final seq = bd.getUint8(1);
    final count = bd.getUint8(2);

    if (bytes.length < 3 + (count * 4)) return null;

    final list = <ScheduleAction>[];
    var offset = 3;
    for (var i = 0; i < count; i++) {
      final tgt = bd.getUint16(offset, Endian.little);
      final kind = bd.getUint8(offset + 2);
      final val = bd.getUint8(offset + 3) != 0;
      list.add(ScheduleAction(target: tgt, kind: kind, value: val));
      offset += 4;
    }

    return (tid, seq, list);
  }

  /// Encodes `SCHED_VND_OP_COMMIT` payload (5 bytes).
  static Uint8List encodeCommit({required int tid, required int crc32}) {
    final data = Uint8List(5);
    final bd = ByteData.sublistView(data);
    bd.setUint8(0, tid & 0xFF);
    bd.setUint32(1, crc32 & 0xFFFFFFFF, Endian.little);
    return data;
  }

  /// Decodes `SCHED_VND_OP_COMMIT`.
  static (int tid, int crc32)? decodeCommit(List<int> bytes) {
    if (bytes.length < 5) return null;
    final bd = ByteData.sublistView(Uint8List.fromList(bytes));
    return (bd.getUint8(0), bd.getUint32(1, Endian.little));
  }

  /// Encodes `SCHED_VND_OP_DELETE` or `SCHED_VND_OP_RUN_NOW` payload (2 bytes).
  static Uint8List encodeIdOnly({required int tid, required int id}) {
    final data = Uint8List(2);
    data[0] = tid & 0xFF;
    data[1] = id & 0xFF;
    return data;
  }

  /// Encodes `SCHED_VND_OP_ENABLE` payload (3 bytes).
  static Uint8List encodeEnable({required int tid, required int id, required bool enabled}) {
    final data = Uint8List(3);
    data[0] = tid & 0xFF;
    data[1] = id & 0xFF;
    data[2] = enabled ? 1 : 0;
    return data;
  }

  /// Encodes `SCHED_VND_OP_CLEAR`, `SCHED_VND_OP_LIST`, or `SCHED_VND_OP_TIME_GET` (1 byte TID).
  static Uint8List encodeTidOnly(int tid) {
    final data = Uint8List(1);
    data[0] = tid & 0xFF;
    return data;
  }

  /// Decodes `SCHED_VND_OP_STATUS` reply (3 bytes).
  static (ScheduleStatusCode status, int tid, int id)? decodeStatus(List<int> bytes) {
    if (bytes.length < 3) return null;
    final status = ScheduleStatusCode.fromCode(bytes[0]);
    final tid = bytes[1];
    final id = bytes[2];
    return (status, tid, id);
  }

  /// Decodes `SCHED_VND_OP_LIST_STATUS` reply (4 bytes).
  static (int tid, int count, int activeMask)? decodeListStatus(List<int> bytes) {
    if (bytes.length < 4) return null;
    final bd = ByteData.sublistView(Uint8List.fromList(bytes));
    final tid = bd.getUint8(0);
    final count = bd.getUint8(1);
    final mask = bd.getUint16(2, Endian.little);
    return (tid, count, mask);
  }

  /// Decodes `SCHED_VND_OP_TIME_STATUS` reply (11 bytes).
  static (int tid, ScheduleTimeStatus timeStatus)? decodeTimeStatus(List<int> bytes) {
    if (bytes.length < 11) return null;
    final bd = ByteData.sublistView(Uint8List.fromList(bytes));

    final tid = bd.getUint8(0);
    final valid = bd.getUint8(1) != 0;
    final epoch = bd.getUint32(2, Endian.little);
    final tzOffset = bd.getInt16(6, Endian.little);
    final count = bd.getUint8(8);
    final free = bd.getUint8(9);
    final ver = bd.getUint8(10);

    final status = ScheduleTimeStatus(
      timeValid: valid,
      lastSyncEpoch: epoch,
      tzOffsetMinutes: tzOffset,
      scheduleCount: count,
      freeSlots: free,
      protocolVersion: ver,
    );

    return (tid, status);
  }
}
