// app_log_test.dart - Lumflux Swift 1.1.0 (V0.6.0, MA-5): the app's debug log (design D12): time
// stamps, multi-line texts, the ring-buffer limit, the file name and the written file ("Share debug
// log" sends that file). Files go to build/test_tmp inside the package (on D:).

import 'dart:io';

import 'package:ble_mesh_app/app_version.dart';
import 'package:ble_mesh_app/services/app_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(appLogClear);

  test('a line gets the time stamp hh:mm:ss.mmm', () {
    appLog('[LINK] connected', now: DateTime(2026, 10, 16, 9, 5, 7, 42));
    expect(appLogLines(), ['09:05:07.042 [LINK] connected']);
  });

  test('a multi-line text becomes several lines; empty lines and trailing blanks are dropped', () {
    appLog('first  \n\n  second\n', now: DateTime(2026, 10, 16, 14, 3, 27, 512));
    expect(appLogLines(), ['14:03:27.512 first', '14:03:27.512   second']);
  });

  test('ring buffer: at most appLogMax lines, the oldest go first and are counted', () {
    final t = DateTime(2026, 10, 16, 12);
    for (var i = 0; i < appLogMax + 25; i++) {
      appLog('line $i', now: t);
    }
    final lines = appLogLines();
    expect(lines.length, appLogMax);
    expect(lines.first, '12:00:00.000 line 25');
    expect(lines.last, '12:00:00.000 line ${appLogMax + 24}');
    expect(appLogDropped, 25);
  });

  test('appLogLines is a copy', () {
    appLog('one');
    final copy = appLogLines();
    appLog('two');
    expect(copy.length, 1);
    expect(() => copy.add('x'), throwsUnsupportedError);
  });

  test('file name: lumflux_log_<yyyyMMdd_HHmmss>.txt', () {
    expect(appLogFileName(DateTime(2026, 1, 2, 3, 4, 5)), 'lumflux_log_20260102_030405.txt');
    expect(appLogFileName(DateTime(2026, 10, 16, 14, 3, 27)), 'lumflux_log_20261016_140327.txt');
  });

  test('the text starts with the About line, the date and the line count', () {
    appLog('[MESH] network ready', now: DateTime(2026, 10, 16, 8));
    final text = appLogText(now: DateTime(2026, 10, 16, 8, 30));
    final lines = text.split('\n');
    expect(lines[0], kAppAbout);
    expect(lines[1], 'Log written 2026-10-16 08:30:00.000, 1 lines');
    expect(lines[2], '----');
    expect(lines[3], '08:00:00.000 [MESH] network ready');
  });

  test('writeAppLog writes the file into the given folder and logs where', () async {
    final dir = Directory('build/test_tmp/app_log');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    appLog('[CMD] OnOff 0x0011 -> ON: ok 120 ms');
    final path = await writeAppLog(dir: dir.path, now: DateTime(2026, 10, 16, 9));
    expect(path, endsWith('lumflux_log_20261016_090000.txt'));
    final text = File(path).readAsStringSync();
    expect(text, startsWith(kAppAbout));
    expect(text, contains('[CMD] OnOff 0x0011 -> ON: ok 120 ms'));
    expect(appLogLines().last, contains('log written to $path'));
  });
}
