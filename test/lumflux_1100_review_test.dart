// lumflux_1100_review_test.dart - Lumflux Swift 1.10.0 (31-Oct-2026): the fixes of the three 1.10.0 reviews
// (reviews/features.md, gui.md, regress.md). One group per finding, "1.10.0 review <id>"; each test fails before its fix.
//   G-1  the KTH page's out-of-step note in their 18 px note size (it was the 12 px caption under 19 px names, D7)
//   R-1  a drag that ends while the link is down: the picture goes back, and the page keeps following the status
//   R-2  a real curtain drag with the link up: the header shows no status or percentage, one Open goes out
//   G-4  a card whose auto-dismiss ran under a pushed page is gone once that page is closed (no dead buttons)
//   G-3  the board page's setup spinner keeps Keetronics' words "Configuring board..."
//   F-3  AppToast keeps their 2 lines by default; an Input Node TEST's toast gets up to 4 (D12 / GP-8)
//   RC-1 (recheck) a caller awaiting that card pops its own page, not the page pushed over the card
//   RC-2 (recheck) the real "Test accepted; its report did not reach ..." text fits the 4 lines at 320 dp x1.2

import 'dart:io';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/views/boards/curtain_node_view.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/boards/kth_corridor_node_views.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/views/input/input_widgets.dart' show inputTestOutcome, kTestToastMaxLines;
import 'package:ble_mesh_app/widgets/app_toast.dart';
import 'package:ble_mesh_app/widgets/feedback_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show TestController, appOf, closeApp, kBedBoard, phone;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show kK, kUK;
import 'lumflux_170_test.dart' show boardPage, curtainTile, levelSets, pumpSteps;
import 'lumflux_190_review_test.dart' show masterRoom;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;
import 'segoe_font.dart';

/// The x of the left handle's centre - the picture's position (left = open, near the middle = closed).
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

  // ===============================================================================================
  group('1.10.0 review G-1', () {
    testWidgets('the KTH page\'s "This panel is out of step" is drawn in their 18 px note size, not the 12 px caption',
        (tester) async {
      final (c, _) = await masterRoom(tester, 0);
      phone(tester);
      final row = tile(kK, kUK, 1, number: 9, module: kMapModuleNoRelay);
      c.setTiles([row]);
      row.outOfStep = true;
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(KthNodeDetailView), findsOneWidget);
      final note = tester.widget<Text>(find.text(kOutOfStepText));
      final kthNote = tester.widget<Text>(find.byKey(const ValueKey('kth-note')));
      expect(note.style?.fontSize, greaterThanOrEqualTo(17), reason: 'D7: their fonts (it was the 12 px caption)');
      expect(note.style?.fontSize, kthNote.style?.fontSize, reason: 'their 18 px KTH note size');
      final paragraph = tester.renderObject<RenderParagraph>(find.text(kOutOfStepText));
      expect(paragraph.text.style?.fontSize ?? note.style?.fontSize, greaterThanOrEqualTo(17));
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('1.10.0 review R-1', () {
    /// A curtain page on a plain controller whose link the test can drop and bring back.
    Future<(LampElement, void Function(bool), MeshController)> rig(WidgetTester tester) async {
      final c = MeshController(store: NodeConfigStore(MapNodeConfigBackend()));
      final lamp = LampElement(
        nodeUuid: 'node-curtain-test',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
        level: 0,
        onOff: false,
      );
      var linkUp = true;
      late StateSetter rebuild;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ChangeNotifierProvider<MeshController>.value(
            value: c,
            child: StatefulBuilder(builder: (context, setState) {
              rebuild = setState;
              return SingleChildScrollView(
                child: CurtainBlock(lamp: lamp, nodeUuid: 'node-curtain-test', linkUp: linkUp, isCompact: false),
              );
            }),
          ),
        ),
      ));
      await tester.pump();
      return (lamp, (bool up) => rebuild(() => linkUp = up), c);
    }

    testWidgets('the link drops while a finger is on a handle and comes back: a wall key still moves the picture',
        (tester) async {
      final (lamp, setLink, c) = await rig(tester);
      final closedX = handleX(tester);
      final g = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('curtain-left-handle'))));
      await g.moveBy(const Offset(-20, 0));
      await tester.pump();
      await g.moveBy(const Offset(-1, 0));
      await tester.pump();
      setLink(false);
      await tester.pump();
      await g.up();
      await tester.pump();
      setLink(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // a wall key opens the curtain: the board's status says Open
      lamp.level = 32767;
      setLink(true); // a rebuild with the new status
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(handleX(tester), lessThan(closedX - 30),
          reason: 'the page stayed "dragging" and no longer followed the curtain\'s status');
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('a long drag that ends after the link dropped: the picture goes back to where the drag began',
        (tester) async {
      final (_, setLink, c) = await rig(tester);
      final closedX = handleX(tester);
      final g = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('curtain-left-handle'))));
      await g.moveBy(const Offset(-40, 0));
      await tester.pump();
      await g.moveBy(const Offset(-80, 0));
      await tester.pump();
      setLink(false);
      await tester.pump();
      await g.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(handleX(tester), moreOrLessEquals(closedX, epsilon: 1),
          reason: 'nothing could be sent - the picture must not show the curtain moved');
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  // ===============================================================================================
  group('1.10.0 review R-2', () {
    testWidgets('a real drag with the link up: one Open goes out; the header shows no status or percentage',
        (tester) async {
      final TestController c = await boardPage(tester, [curtainTile()], uuid: kBedBoard);
      c.fake.onRequest = (r) {
        if (r.kind == 'levelSet') {
          c.fake.later(const Duration(milliseconds: 100), () => c.fake.emitLevel(r.address!, r.level!));
        }
      };
      await tester.drag(find.byKey(const ValueKey('curtain-left-handle')), const Offset(-160, 0));
      await pumpSteps(tester, 500);
      expect(levelSets(c), ['levelSet 0021 32767'], reason: 'the drag was processed: one Open');
      for (final text in ['Closed', 'Open', 'Opening...', 'Closing...']) {
        expect(find.text(text), findsNothing, reason: 'Keetronics\' header has no status line ($text)');
      }
      expect(find.textContaining('%'), findsNothing, reason: 'no percentage after a drag');
      await pumpSteps(tester, 4000);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('1.10.0 review G-4', () {
    testWidgets('the timer runs out under a pushed page: once that page closes, the card is gone and Page B stays',
        (tester) async {
      var dismissed = 0;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: Builder(
                      builder: (pageContext) => Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('Page B'),
                          ElevatedButton(
                            onPressed: () => FeedbackModalCard.show<void>(
                              pageContext,
                              variant: FeedbackVariant.success,
                              heading: 'Great!',
                              message: 'Scene saved.',
                              primaryButtonText: 'Ok',
                              autoDismissDuration: const Duration(seconds: 2),
                              onDismiss: () => dismissed++,
                            ),
                            child: const Text('show'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('show'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1900));
      expect(find.text('Great!'), findsOneWidget);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Page C'))));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the timer runs out while Page C is on top
      await tester.pumpAndSettle();
      expect(find.text('Page C'), findsOneWidget, reason: 'the timer must not pop the page on top');
      expect(dismissed, 1);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Great!'), findsNothing, reason: 'the card stayed with dead Ok / secondary buttons');
      expect(find.text('Page B'), findsOneWidget, reason: 'the page under the card stays');
      expect(dismissed, 1, reason: 'onDismiss ran once');
    });
  });

  // ===============================================================================================
  group('1.10.0 review G-3', () {
    test('the board page\'s setup spinner keeps Keetronics\' words "Configuring board..." (P1)', () {
      final source = File('lib/views/boards/device_detail_screen.dart').readAsStringSync();
      expect(source, contains("'Configuring board...'"), reason: 'their spinner text');
      expect(source, isNot(contains('Setting up the board...')), reason: 'a wording change no decision asked for');
    });
  });

  // ===============================================================================================
  group('1.10.0 review F-3', () {
    const threeLines = 'Test accepted, but its report did not reach the phone. Look at the light itself.';

    Future<RenderParagraph> toast(WidgetTester tester, {int? maxLines}) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => maxLines == null
                    ? AppToast.show(context, title: 'TEST', message: threeLines)
                    : AppToast.show(context, title: 'TEST', message: threeLines, messageMaxLines: maxLines),
                child: const Text('toast'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('toast'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      return tester.renderObject<RenderParagraph>(find.text(threeLines));
    }

    testWidgets('by default the toast keeps their 2 lines (the long TEST text is cut)', (tester) async {
      final p = await toast(tester);
      expect(p.maxLines, 2, reason: 'Keetronics\' look');
      expect(p.didExceedMaxLines, isTrue);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('a TEST toast gets kTestToastMaxLines (4): the long result is shown whole', (tester) async {
      expect(kTestToastMaxLines, 4, reason: 'D12: up to 4 lines for the TEST toast');
      final p = await toast(tester, maxLines: kTestToastMaxLines);
      expect(p.maxLines, 4);
      expect(p.didExceedMaxLines, isFalse, reason: 'the TEST result was cut at 2 lines (GP-8)');
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('recheck RC-2: the real "Test accepted" result fits the 4 lines at 320 dp and text scale 1.2',
        (tester) async {
      final accepted = inputTestOutcome(const InputTestStatus(kInStatusOk, 0, 0, kInResultSimulated), null).$2;
      tester.view.physicalSize = const Size(640, 1200);
      tester.view.devicePixelRatio = 2.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => AppToast.show(context,
                    title: 'Test: Door opened',
                    message: accepted,
                    variant: AppToastVariant.warning,
                    messageMaxLines: kTestToastMaxLines),
                child: const Text('toast'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('toast'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final p = tester.renderObject<RenderParagraph>(find.text(accepted));
      expect(p.didExceedMaxLines, isFalse, reason: 'the real TEST result was cut on a small phone');
      await tester.pump(const Duration(seconds: 4));
    });

    test('recheck RC-2: runInputTests passes the TEST line limit to its toasts', () {
      final source = File('lib/views/input/input_widgets.dart').readAsStringSync();
      expect(source, contains('messageMaxLines: kTestToastMaxLines);'), reason: 'a single TEST toast');
      expect(source, contains('messageMaxLines: outcomes.length.clamp(kTestToastMaxLines, 6));'),
          reason: 'a multi-event TEST toast');
    });
  });

  // ===============================================================================================
  group('1.10.0 recheck RC-1', () {
    testWidgets('a caller awaiting the card pops its own page once the page over the card is gone', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: Builder(
                      builder: (pageContext) => Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('Editor B'),
                          ElevatedButton(
                            // as edit_scene_screen.dart: await the 2 s "Great!", then pop the editor
                            onPressed: () async {
                              await showFeedbackModal(pageContext,
                                  variant: FeedbackVariant.success,
                                  heading: 'Great!',
                                  message: 'Scene saved.',
                                  autoDismissDuration: const Duration(seconds: 2));
                              if (pageContext.mounted) Navigator.of(pageContext).pop();
                            },
                            child: const Text('save'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1900));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Page C'))));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the timer runs out while Page C is on top
      await tester.pumpAndSettle();
      expect(find.text('Page C'), findsOneWidget, reason: 'the awaiting caller popped the page over the card');
      expect(find.text('Editor B', skipOffstage: false), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Great!', skipOffstage: false), findsNothing, reason: 'the card stayed behind');
      expect(find.text('Editor B', skipOffstage: false), findsNothing, reason: 'the caller pops its own editor');
      expect(find.text('go'), findsOneWidget);
    });
  });
}
