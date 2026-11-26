// lumflux_1100_integrate_test.dart - Lumflux Swift 1.10.0 (30-Oct-2026): Keetronics' 1.7.0+9 copy with our 1.9.0 -
// the checks that need two groups' fixes together (CONTRACT_1100 integration; each group's own file proves its half):
//   I-1  Home All ON on a board whose only load is an orphan key-only tile: Home lets it run (group H, D2) AND the
//        OnOff Set reaches that tile's own element (group L, B2 / OF-2)
//   I-2  the board ON / OFF bar's curtain move goes out through our bulk path (group L, D3) and, unanswered, the
//        curtain page puts the picture back once the bulk gives up (group B, D5 / B6), with one "No answer" toast

import 'dart:async';

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show BleMeshManager;

import 'fake_mesh_requests.dart' show h4;
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show appOf, closeApp, kBedBoard, phone;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show v090Board;
import 'lumflux_170_test.dart' show boardPage, curtainTile, levelSets, pumpSteps;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;
import 'segoe_font.dart';

/// The x of the curtain picture's left handle (left = open, near the middle = closed).
double handleX(WidgetTester tester) => tester.getCenter(find.byKey(const ValueKey('curtain-left-handle'))).dx;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(loadSegoeUi);

  setUp(() {
    answers.clear();
    mockPluginChannels(messenger);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  // =================================================================================================================
  group('1.10.0 I-1 Home All ON switches an orphan key-only tile (H D2 + L B2)', () {
    testWidgets('Home runs All ON and the OnOff Set goes to the tile\'s own element', (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Commissioning');
      await settle(tester);
      final orphan = tile(kA, kUA, 1, number: 9, module: kMapModuleNoRelay);
      c.setTiles([orphan]);
      expect(orphan.keyOnly, isTrue);
      expect(c.ownerTileOf(orphan), isNull, reason: 'its relay board is not in this phone');
      c.answerOnOff();
      final from = c.fake.requests.length;
      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.text('All ON'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('No devices to switch'), findsNothing, reason: 'Home asks the controller\'s targets');
      await tester.pump(const Duration(seconds: 2));
      expect(c.fake.textsFrom(from).where((t) => t.startsWith('onOffSet ')).toList(),
          ['onOffSet ${h4(orphan.elementAddress)} on'],
          reason: 'setAllLamps sends what Home counted: the orphan at its own element');
      await tester.pump(const Duration(seconds: 3));
      await closeApp(tester, c);
    });
  });

  // =================================================================================================================
  group('1.10.0 I-2 the board bar\'s curtain move on the curtain page (L D3 + B D5)', () {
    testWidgets('unanswered: the bulk gives up, the picture is back at closed, one toast; answered: it stays open',
        (tester) async {
      final curtain = curtainTile();
      final c = await boardPage(tester, [curtain], uuid: kBedBoard);
      c.fake.onRequest = null; // no answer
      expect(c.boardCurtains(kBedBoard), [curtain], reason: 'the board bar moves this curtain');
      final closedX = handleX(tester);
      final toasts = <String>[];
      unawaited(c.setBoardLamps(kBedBoard, true, onErrorToast: toasts.add));
      await pumpSteps(tester, 1500);
      expect(levelSets(c), isNotEmpty, reason: 'a Level Set of Open went out');
      expect(handleX(tester), lessThan(closedX - 20), reason: 'the picture follows the target (their sync)');
      await pumpSteps(tester, 8000);
      expect(curtain.pendingValue, isNull, reason: 'the bulk gave up');
      expect((handleX(tester) - closedX).abs(), lessThan(1.0), reason: 'no answer: the picture is back at closed');
      expect(toasts.length, 1, reason: 'one toast for the whole action');
      expect(toasts.single, contains('Curtain 1'));
      // answered: it stays open
      c.fake.onRequest = (r) {
        if (r.kind == 'levelSet') {
          c.fake.later(const Duration(milliseconds: 100), () => c.fake.emitLevel(r.address!, r.level!));
        }
      };
      toasts.clear();
      unawaited(c.setBoardLamps(kBedBoard, true, onErrorToast: toasts.add));
      await pumpSteps(tester, 6000);
      expect(handleX(tester), lessThan(closedX - 50));
      expect(toasts, isEmpty);
      await closeApp(tester, c);
    });
  });
}
