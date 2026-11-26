// app_log.dart - Lumflux Swift 1.1.0 (V0.6.0, Agragamee, Oct-2026): the app's own debug log
// (design decision D12).
//
// A phone has no console an installer can read, so everything the app logs - the controller, the
// mesh modules (link, configurator, command engine) and, through main.dart, every debugPrint - lands
// here: the last [appLogMax] lines, each with a time stamp, kept in memory only. Settings -> "Share
// debug log" writes them to a file (lumflux_log_<yyyyMMdd_HHmmss>.txt) and hands it to the share
// sheet, so Keetronics can send it with the panel's UART log of the same bench step (bench D15).
//
// appLog() never calls debugPrint: main.dart routes debugPrint into appLog, and a call back would
// loop forever.

import 'dart:collection';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../app_version.dart';

/// Lines kept; the oldest line is dropped when a new one would exceed this.
const int appLogMax = 5000;

/// First line of a written log file.
String appLogHeader = kAppAbout;

final Queue<String> _lines = Queue<String>();
int _dropped = 0;

String _two(int v) => v.toString().padLeft(2, '0');
String _three(int v) => v.toString().padLeft(3, '0');

// "14:03:27.512" - the date is in the file's name and header
String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}.${_three(t.millisecond)}';

String _date(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

/// Adds [text] to the log. A text with several lines becomes several log lines with the same time
/// stamp; empty lines are skipped. [now] is for tests.
void appLog(String text, {DateTime? now}) {
  final stamp = _clock(now ?? DateTime.now());
  for (final raw in text.split('\n')) {
    final line = raw.trimRight();
    if (line.isEmpty) continue;
    _lines.addLast('$stamp $line');
    while (_lines.length > appLogMax) {
      _lines.removeFirst();
      _dropped++;
    }
  }
}

/// A copy of the kept lines, oldest first.
List<String> appLogLines() => List<String>.unmodifiable(_lines);

/// Lines dropped because the log was full (shown in the file header).
int get appLogDropped => _dropped;

/// Empties the log (tests; the app never needs it).
void appLogClear() {
  _lines.clear();
  _dropped = 0;
}

/// The file name of a log written at [t]: lumflux_log_20261016_140327.txt
String appLogFileName(DateTime t) =>
    'lumflux_log_${t.year}${_two(t.month)}${_two(t.day)}_${_two(t.hour)}${_two(t.minute)}${_two(t.second)}.txt';

/// The whole log as one text: a header (app, time, line count), then every kept line.
String appLogText({DateTime? now}) {
  final when = now ?? DateTime.now();
  final text = StringBuffer()
    ..writeln(appLogHeader)
    ..writeln('Log written ${_date(when)} ${_clock(when)}, ${_lines.length} lines'
        '${_dropped > 0 ? ' ($_dropped older lines dropped)' : ''}')
    ..writeln('----');
  for (final line in _lines) {
    text.writeln(line);
  }
  return text.toString();
}

/// Writes the log to a file in [dir] (default: the app's temporary folder, which the share sheet can
/// read) and returns the file's path. Throws a FileSystemException when the folder cannot be written;
/// the caller shows that to the user.
Future<String> writeAppLog({String? dir, DateTime? now}) async {
  final when = now ?? DateTime.now();
  final folder = dir != null ? Directory(dir) : await getTemporaryDirectory();
  if (!await folder.exists()) {
    await folder.create(recursive: true);
  }
  final path = '${folder.path}${Platform.pathSeparator}${appLogFileName(when)}';
  await File(path).writeAsString(appLogText(now: when), flush: true);
  appLog('[LOG] log written to $path');
  return path;
}
