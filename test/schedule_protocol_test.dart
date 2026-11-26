// schedule_protocol_test.dart - Host unit tests for schedule_protocol.dart wire codecs,
// CRC32 verification, repeat summaries, boundary conditions, and test vectors matching firmware.

import 'package:flutter_test/flutter_test.dart';
import 'package:ble_mesh_app/features/schedules/schedule_protocol.dart';

void main() {
  group('Schedule Wire Protocol Tests', () {
    test('BEGIN frame encode and decode matches test vector', () {
      const schedule = Schedule(
        id: 1,
        version: kScheduleProtocolVersion,
        enabled: true,
        hour: 18,
        minute: 30,
        repeatType: ScheduleRepeatType.custom,
        repeatDays: 0x2A, // Mon, Wed, Fri (bits 1, 3, 5)
        onceYear: 2026,
        onceMonth: 9,
        onceDay: 19,
        name: 'Garden Lights',
        actions: [
          ScheduleAction(target: 0, kind: 1, value: true),
          ScheduleAction(target: 1, kind: 1, value: false),
        ],
      );

      final encoded = ScheduleCodec.encodeBegin(tid: 0xA5, schedule: schedule);
      expect(encoded.length, equals(29));

      final decoded = ScheduleCodec.decodeBegin(encoded);
      expect(decoded, isNotNull);
      final (tid, s) = decoded!;
      expect(tid, equals(0xA5));
      expect(s.id, equals(1));
      expect(s.version, equals(1));
      expect(s.enabled, isTrue);
      expect(s.hour, equals(18));
      expect(s.minute, equals(30));
      expect(s.repeatType, equals(ScheduleRepeatType.custom));
      expect(s.repeatDays, equals(0x2A));
      expect(s.onceYear, equals(2026));
      expect(s.onceMonth, equals(9));
      expect(s.onceDay, equals(19));
      expect(s.name, equals('Garden Lights'));
    });

    test('ACTIONS frame chunk encode and decode', () {
      final actions = [
        const ScheduleAction(target: 0x0002, kind: 1, value: true),
        const ScheduleAction(target: 0x0003, kind: 1, value: false),
      ];

      final encoded = ScheduleCodec.encodeActions(tid: 0x42, seq: 0, actions: actions);
      expect(encoded.length, equals(3 + (2 * 4))); // 11 bytes

      final decoded = ScheduleCodec.decodeActions(encoded);
      expect(decoded, isNotNull);
      final (tid, seq, list) = decoded!;
      expect(tid, equals(0x42));
      expect(seq, equals(0));
      expect(list.length, equals(2));
      expect(list[0].target, equals(0x0002));
      expect(list[0].value, isTrue);
      expect(list[1].target, equals(0x0003));
      expect(list[1].value, isFalse);
    });

    test('COMMIT frame encode and decode', () {
      final encoded = ScheduleCodec.encodeCommit(tid: 0x77, crc32: 0x12345678);
      expect(encoded.length, equals(5));

      final decoded = ScheduleCodec.decodeCommit(encoded);
      expect(decoded, isNotNull);
      final (tid, crc) = decoded!;
      expect(tid, equals(0x77));
      expect(crc, equals(0x12345678));
    });

    test('STATUS reply decode', () {
      final raw = [0x00, 0xA5, 0x01]; // OK, TID 0xA5, ID 1
      final decoded = ScheduleCodec.decodeStatus(raw);
      expect(decoded, isNotNull);
      final (status, tid, id) = decoded!;
      expect(status, equals(ScheduleStatusCode.ok));
      expect(status.isSuccess, isTrue);
      expect(tid, equals(0xA5));
      expect(id, equals(1));
    });

    test('STATUS error mapping', () {
      final raw = [0x05, 0x01, 0x02]; // CRC mismatch
      final decoded = ScheduleCodec.decodeStatus(raw);
      expect(decoded, isNotNull);
      final (status, _, _) = decoded!;
      expect(status, equals(ScheduleStatusCode.errCrcMismatch));
      expect(status.isSuccess, isFalse);
      expect(status.message, contains('CRC mismatch'));
    });

    test('LIST_STATUS reply decode', () {
      // TID 10, Count 3, Mask 0x0007 (schedules 1, 2, 3 active)
      final raw = [10, 3, 0x07, 0x00];
      final decoded = ScheduleCodec.decodeListStatus(raw);
      expect(decoded, isNotNull);
      final (tid, count, mask) = decoded!;
      expect(tid, equals(10));
      expect(count, equals(3));
      expect(mask, equals(7));
    });

    test('TIME_STATUS reply decode and IST formatting', () {
      // TID 1, valid=1, epoch=1735689600 (LE: 0x00, 0x86, 0x75, 0x67), tzOffset=330 (LE: 0x4A, 0x01), count=2, free=14, ver=1
      final raw = [
        1, // TID
        1, // valid
        0x80, 0x85, 0x74, 0x67, // epoch 1735689600 (0x67748580)
        0x4A, 0x01, // 330 min (UTC+5:30)
        2, // count
        14, // free
        1, // ver
      ];

      final decoded = ScheduleCodec.decodeTimeStatus(raw);
      expect(decoded, isNotNull);
      final (tid, ts) = decoded!;
      expect(tid, equals(1));
      expect(ts.timeValid, isTrue);
      expect(ts.lastSyncEpoch, equals(1735689600));
      expect(ts.tzOffsetMinutes, equals(330));
      expect(ts.scheduleCount, equals(2));
      expect(ts.freeSlots, equals(14));
      expect(ts.protocolVersion, equals(1));
      expect(ts.formattedIstTime, contains('(IST)'));
    });

    test('CRC32 calculation is deterministic and non-zero', () {
      const s1 = Schedule(
        id: 1,
        hour: 8,
        minute: 0,
        name: 'Morning Light',
        actions: [ScheduleAction(target: 0, value: true)],
      );
      final crc1 = ScheduleCodec.calculateScheduleCrc(s1);
      final crc2 = ScheduleCodec.calculateScheduleCrc(s1);
      expect(crc1, equals(crc2));
      expect(crc1, isNonZero);

      // Mutating field changes CRC
      final s2 = s1.copyWith(minute: 1);
      final crc3 = ScheduleCodec.calculateScheduleCrc(s2);
      expect(crc1, isNot(equals(crc3)));
    });

    test('CRC32 matches cross-platform C firmware test vector (0x62339A63)', () {
      const s = Schedule(
        id: 1,
        version: 1,
        enabled: true,
        hour: 14,
        minute: 29,
        repeatType: ScheduleRepeatType.once,
        repeatDays: 0,
        onceYear: 2026,
        onceMonth: 11,
        onceDay: 6,
        name: 'fho',
        actions: [
          ScheduleAction(target: 0x0002, kind: 1, value: true),
          ScheduleAction(target: 0x0003, kind: 1, value: true),
        ],
      );
      final crc = ScheduleCodec.calculateScheduleCrc(s);
      expect(crc, equals(0x62339A63));
    });

    test('12-hour formatting converts cleanly', () {
      expect(const Schedule(id: 1, hour: 0, minute: 0).formattedTime, equals('12:00 AM'));
      expect(const Schedule(id: 1, hour: 11, minute: 9).formattedTime, equals('11:09 AM'));
      expect(const Schedule(id: 1, hour: 12, minute: 0).formattedTime, equals('12:00 PM'));
      expect(const Schedule(id: 1, hour: 14, minute: 30).formattedTime, equals('2:30 PM'));
      expect(const Schedule(id: 1, hour: 23, minute: 59).formattedTime, equals('11:59 PM'));
    });

    test('Repeat summary text reflects recurrence options', () {
      expect(const Schedule(id: 1, hour: 8, minute: 0, repeatType: ScheduleRepeatType.once).repeatSummary,
          equals('Once only'));
      expect(const Schedule(id: 1, hour: 8, minute: 0, repeatType: ScheduleRepeatType.daily).repeatSummary,
          equals('Every day'));
      expect(const Schedule(id: 1, hour: 8, minute: 0, repeatType: ScheduleRepeatType.weekdays).repeatSummary,
          equals('Mon-Fri'));
      expect(const Schedule(id: 1, hour: 8, minute: 0, repeatType: ScheduleRepeatType.weekends).repeatSummary,
          equals('Weekend'));

      // Custom weekly
      expect(
          const Schedule(
            id: 1,
            hour: 8,
            minute: 0,
            repeatType: ScheduleRepeatType.custom,
            repeatDays: 0x0A, // Mon, Wed (bits 1, 3)
            customFrequency: CustomRepeatFrequency.weekly,
          ).repeatSummary,
          equals('Weekly: Mon, Wed'));

      // Custom monthly
      expect(
          const Schedule(
            id: 1,
            hour: 8,
            minute: 0,
            repeatType: ScheduleRepeatType.custom,
            onceDay: 15,
            customFrequency: CustomRepeatFrequency.monthly,
          ).repeatSummary,
          equals('Monthly: day 15'));

      // Custom yearly
      expect(
          const Schedule(
            id: 1,
            hour: 8,
            minute: 0,
            repeatType: ScheduleRepeatType.custom,
            onceDay: 15,
            onceMonth: 8,
            customFrequency: CustomRepeatFrequency.yearly,
          ).repeatSummary,
          equals('Yearly: 15 Aug'));
    });
  });
}
