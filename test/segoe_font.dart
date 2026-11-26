// segoe_font.dart - Lumflux Swift 1.7.0 (24-Oct-2026): the app's own Segoe UI files (assets/fonts, pubspec "Segoe UI")
// for the layout tests of Keetronics' V2 pages. Without it flutter_test draws every glyph one em wide (its test font),
// and a row that fits on a phone "overflows" in the test - e.g. Home's weather card at 320 dp by 13 px, which renders
// without any overflow in Segoe UI. Call [loadSegoeUi] in setUpAll; it loads once per test file (isolate).

import 'dart:io';

import 'package:flutter/services.dart';

bool _loaded = false;

Future<void> loadSegoeUi() async {
  if (_loaded) return;
  final loader = FontLoader('Segoe UI');
  for (final file in ['segoeuisl.ttf', 'segoeui.ttf', 'seguisb.ttf', 'segoeuib.ttf']) {
    final bytes = File('assets/fonts/$file').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
  _loaded = true;
}
