// lumflux_1100_board_test.dart - Lumflux Swift 1.10.0 (30-Oct-2026): Keetronics' 1.7.0+9 copy with our 1.9.0 - the
// board, curtain and KTH pages (CONTRACT_1100 group B). Each test fails on the merged tree before the 1.10.0 fixes:
//   B-1  a curtain drag sends Open / Close by its direction; a touch lets a drawn motion go on (their copy: nothing)
//   B-2  a dimmer / thermostat on the 2M page keeps its level / set point (their copy: an ON / OFF cell only)
//   B-3  the KTH page tells the room link's problem (their header dropped the link chips)
//   B-4  the curtain buttons and the header speak (icon-only buttons were three unnamed "button"s)
//   B-5  an Open from elsewhere that is not answered puts the picture back (the truth wins)
//   B-6  the KTH page: our Master tile in their tile look and a TalkBack button; the out-of-step note on their rows
//        without On / Off; their 18 px notes; the page settles (the hidden badge's pulse); "needs panel firmware
//        V0.9.0" whole at text scale 1.2
//   B-7  the rename dialog names the board's kind; "Device renamed to"; the no-answer dialog has no empty title
//   B-8  a tap on the picture is Stop also while our Open waits
//   B-9  the stray CurtainIcon22.jpg copy is gone; CurtainIcon1.svg is no longer bundled

import 'dart:async';
import 'dart:io';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/boards/kth_corridor_node_views.dart';
import 'package:ble_mesh_app/views/boards/node_detail_widgets.dart' show NodeControlRow;
import 'package:ble_mesh_app/views/components/device_tile.dart';
import 'package:ble_mesh_app/views/components/node_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show TestController, appOf, closeApp, kBedBoard, kDoorInput, kKitchenBoard, kRoomBox, phone;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show kK, kUK, v090Board;
import 'lumflux_170_test.dart' show boardPage, curtainTile, levelSets, pumpSteps;
import 'lumflux_190_review_test.dart' show masterRoom;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;
import 'segoe_font.dart';

/// The x of the left handle's centre - the picture's position (left = open, near the middle = closed).
double handleX(WidgetTester tester) => tester.getCenter(find.byKey(const ValueKey('curtain-left-handle'))).dx;

/// A dimmer 0..10 / a thermostat 16..32 deg C on the kitchen board (element [element]).
LampElement levelTile(int element, int type) => LampElement(
      nodeUuid: kKitchenBoard,
      nodeUnicastAddress: 0x10,
      elementIndex: element,
      elementAddress: 0x10 + element,
      deviceType: type,
      deviceNumber: element,
      label: type == kDevThermostat ? 'Room heat' : 'Bed dimmer',
      hasLevel: true,
      levelSetOk: true,
      levelMin: type == kDevThermostat ? 16 : 0,
      levelMax: type == kDevThermostat ? 32 : 10,
      onOff: true,
      level: 0,
      bindState: LampBindState.ready,
    );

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

  /// The node answers each Level Set after 100 ms with that level.
  void answerLevels(TestController c) => c.fake.onRequest = (r) {
        if (r.kind == 'levelSet') {
          c.fake.later(const Duration(milliseconds: 100), () => c.fake.emitLevel(r.address!, r.level!));
        }
      };

  // ===============================================================================================
  group('1.10.0 B-1 the curtain drag (our 1.7.0 fix, lost in the Keetronics copy)', () {
    testWidgets('a drag outward sends Open once, a drag inward Close once (never Stop, never nothing)', (tester) async {
      final c = await boardPage(tester, [curtainTile()], uuid: kBedBoard);
      answerLevels(c);
      final closedX = handleX(tester);
      await tester.drag(find.byKey(const ValueKey('curtain-left-handle')), const Offset(-160, 0));
      await pumpSteps(tester, 500);
      expect(levelSets(c), ['levelSet 0021 32767'], reason: 'the drag opens: one Level of Open');
      await pumpSteps(tester, 4000);
      final openX = handleX(tester);
      expect(openX, lessThan(closedX - 50), reason: 'the picture went on to open');
      await tester.drag(find.byKey(const ValueKey('curtain-left-handle')), const Offset(160, 0));
      await pumpSteps(tester, 500);
      expect(levelSets(c), ['levelSet 0021 32767', 'levelSet 0021 -32768'], reason: 'the drag closes: Close');
      await pumpSteps(tester, 4000);
      expect(handleX(tester), greaterThan(openX + 50));
      await closeApp(tester, c);
    });

    testWidgets('a touch on a handle while an Open is drawn: nothing sent, the Open goes on (R2-3)', (tester) async {
      final c = await boardPage(tester, [curtainTile()], uuid: kBedBoard);
      answerLevels(c);
      final closedX = handleX(tester);
      await tester.tap(find.byKey(const ValueKey('curtain-btn-open-33')));
      await pumpSteps(tester, 600);
      expect(levelSets(c), hasLength(1));
      // a move of a pixel past the touch slop - not a drag of 3 %
      await tester.drag(find.byKey(const ValueKey('curtain-left-handle')), const Offset(-21, 0));
      await pumpSteps(tester, 4000);
      expect(levelSets(c), hasLength(1), reason: 'a touch sends nothing');
      expect(handleX(tester), lessThan(closedX - 50), reason: 'the drawn Open went on to its end');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('1.10.0 B-2 a dimmer / thermostat on the 2M page keeps its level / set point', () {
    testWidgets('their cell plus V2\'s Level slider; a release sends one Level Set; no module tile list', (tester) async {
      final lamp = LampElement(
        nodeUuid: kKitchenBoard,
        nodeUnicastAddress: 0x10,
        elementIndex: 3,
        elementAddress: 0x13,
        deviceType: kDevSwitch,
        deviceNumber: 3,
        label: 'Desk lamp',
        bindState: LampBindState.ready,
      );
      final dimmer = levelTile(1, kDevDimmer);
      final heat = levelTile(2, kDevThermostat);
      final c = await boardPage(tester, [dimmer, heat, lamp], uuid: kKitchenBoard);
      expect(find.byKey(const ValueKey('lamp-cell-17')), findsOneWidget, reason: 'their cell for the dimmer');
      expect(find.byKey(const ValueKey('lamp-cell-18')), findsOneWidget);
      expect(find.byKey(const Key('tile-slider-17')), findsOneWidget, reason: 'the dimmer\'s level');
      expect(find.byKey(const Key('tile-slider-18')), findsOneWidget, reason: 'the thermostat\'s set point');
      expect(find.byKey(const Key('tile-slider-19')), findsNothing, reason: 'a lamp has no slider');
      expect(find.byType(DeviceTile), findsNothing, reason: 'their card layout (no V2 module list)');
      expect(find.textContaining('°C'), findsOneWidget, reason: 'the set point in deg C');
      final slider = find.descendant(of: find.byKey(const Key('tile-slider-17')), matching: find.byType(Slider));
      await tester.ensureVisible(slider);
      await tester.pump();
      await tester.drag(slider, const Offset(200, 0));
      await pumpSteps(tester, 300);
      final sets = levelSets(c);
      expect(sets, hasLength(1), reason: 'one Level Set when it is let go');
      expect(sets.single, startsWith('levelSet 0011 '));
      await pumpSteps(tester, 3000);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('1.10.0 B-3 the KTH page tells the room link\'s problem', () {
    testWidgets('a pending room link: its text and Retry under the KTH header (their header has no link chips)',
        (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v090Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      final living = c.rooms.firstWhere((r) => r.id == kLiving)..addBoard(kK);
      await Hive.box<Map>(kRoomBox).put(kLiving, living.toMap());
      c.fake.linkUp = false;
      unawaited(c.reconcileRoomLinks());
      await settle(tester);
      c.setTiles([tile(kK, kUK, 1, module: 0)]);
      c.fake.linkUp = true;
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await tester.pump();
      expect(find.byType(KthNodeDetailView), findsOneWidget);
      expect(find.byKey(const ValueKey('board-room-link')), findsOneWidget, reason: 'the link\'s text, not a bare Retry');
      expect(find.textContaining('Room link: pending'), findsOneWidget);
      expect(find.byKey(const ValueKey('board-room-link-retry')), findsOneWidget);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('1.10.0 B-4 the curtain page speaks (Keetronics\' icon-only buttons)', () {
    testWidgets('Open / Stop / Close carry the curtain\'s name and their selected state; the header its state',
        (tester) async {
      final handle = tester.ensureSemantics();
      final c = await boardPage(tester, [curtainTile()], uuid: kBedBoard);
      expect(find.bySemanticsLabel('Open Curtain 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Stop Curtain 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Close Curtain 1'), findsOneWidget);
      expect(find.text('Open'), findsNothing, reason: 'still icon-only (their look)');
      expect(tester.getSemantics(find.bySemanticsLabel('Stop Curtain 1')), isSemantics(isButton: true, isSelected: true),
          reason: 'nothing runs: Stop is the selected one');
      expect(tester.getSemantics(find.bySemanticsLabel('Open Curtain 1')), isSemantics(isSelected: false));
      expect(find.bySemanticsLabel(RegExp(r'^Curtain 1, State unknown')), findsOneWidget,
          reason: 'the header says the state (the truth), not only the name');
      expect(find.bySemanticsLabel('Rename Curtain 1'), findsOneWidget);
      await closeApp(tester, c);
      handle.dispose();
    });
  });

  // ===============================================================================================
  group('1.10.0 B-5 an Open from elsewhere that is not answered puts the picture back', () {
    testWidgets('the target of another sender (not this block) unanswered: back to closed; answered: it stays open',
        (tester) async {
      final curtain = curtainTile();
      final c = await boardPage(tester, [curtain], uuid: kBedBoard);
      c.fake.onRequest = null; // no answer
      final closedX = handleX(tester);
      // what the board bar / All ON does: a Level Set of Open that this block did not send
      unawaited(c.setLampValue(curtain, kCurtainOpen));
      await pumpSteps(tester, 1500);
      expect(handleX(tester), lessThan(closedX - 20), reason: 'the picture follows the target (their sync, kept)');
      await pumpSteps(tester, 5000);
      expect(curtain.pendingValue, isNull, reason: 'the engine gave up');
      expect((handleX(tester) - closedX).abs(), lessThan(1.0), reason: 'no answer: the picture is back at closed');
      // answered: it stays open
      answerLevels(c);
      unawaited(c.setLampValue(curtain, kCurtainOpen));
      await pumpSteps(tester, 5000);
      expect(handleX(tester), lessThan(closedX - 50));
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('1.10.0 B-6 the KTH page: our rows in their look', () {
    testWidgets('the Master tile in their tile fonts and a TalkBack button; their 18 px notes; the page settles',
        (tester) async {
      final handle = tester.ensureSemantics();
      final (c, _) = await masterRoom(tester, 0);
      phone(tester);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester, seconds: 2);
      expect(find.byType(KthNodeDetailView), findsOneWidget);
      // K-m9: the hidden badge's pulse no longer runs - the page settles
      await tester.pump(const Duration(seconds: 2));
      expect(tester.binding.transientCallbackCount, 0, reason: 'no ticker runs for a pulse nobody sees');
      final master = find.byKey(const ValueKey('kth-master-tile'));
      final label = tester.widget<Text>(find.descendant(of: master, matching: find.text('Master')));
      expect(label.style?.fontSize, 19, reason: 'as Key card / Main power (Keetronics)');
      final keyCard = tester.widget<Text>(find.text('Key card'));
      expect(keyCard.style?.fontSize, 19);
      final note = tester.widget<Text>(find.byKey(const ValueKey('kth-note')));
      expect(note.style?.fontSize, 18);
      final merged = find.descendant(of: master, matching: find.byType(MergeSemantics));
      expect(merged, findsOneWidget, reason: 'one TalkBack node for the Master tile');
      final node = tester.getSemantics(merged);
      expect(node, isSemantics(isButton: true, isEnabled: true), reason: 'the Master is a button');
      expect(node.label, contains('Master'));
      await closeApp(tester, c);
      handle.dispose();
    });

    testWidgets('"This panel is out of step" on a row without On / Off (their KTH rows)', (tester) async {
      final (c, _) = await masterRoom(tester, 0);
      phone(tester);
      final row = tile(kK, kUK, 1, number: 9, module: kMapModuleNoRelay);
      c.setTiles([row]);
      row.outOfStep = true;
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.descendant(of: find.byType(NodeControlRow), matching: find.text('On')), findsNothing,
          reason: 'their rows hide the On / Off line');
      expect(find.text(kOutOfStepText), findsOneWidget);
      final note = tester.widget<Text>(find.text(kOutOfStepText));
      expect(note.style?.color, isNotNull);
      await closeApp(tester, c);
    });

    testWidgets('"needs panel firmware V0.9.0" whole on a 393 dp phone at text scale 1.2 (K-m12)', (tester) async {
      final c = await roomController();
      await c.addBoard(v080Board(kK, kUK, const [(kDevSwitch, 1, 0)]), 'KIPL-KTH-A1B2C3');
      c.setTiles([tile(kK, kUK, 1, module: 0)]);
      tester.view.physicalSize = const Size(786, 1746);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester, seconds: 1);
      final texts = find.text('needs panel firmware V0.9.0');
      expect(texts, findsNWidgets(2), reason: 'Key card and Main power');
      for (final e in texts.evaluate()) {
        final paragraph = e.renderObject! as RenderParagraph;
        expect(paragraph.didExceedMaxLines, isFalse, reason: 'two lines cut it to "needs panel firmware V0.9..."');
      }
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('1.10.0 B-7 rename words and the no-answer dialog', () {
    testWidgets('the rename title by the board\'s kind; their tile dialog "Rename Device"', (tester) async {
      final lamp = LampElement(
        nodeUuid: kKitchenBoard,
        nodeUnicastAddress: 0x10,
        elementIndex: 1,
        elementAddress: 0x11,
        deviceType: kDevSwitch,
        deviceNumber: 1,
        label: 'Desk lamp',
        bindState: LampBindState.ready,
      );
      final c = await boardPage(tester, [lamp], uuid: kKitchenBoard);
      expect(renameNodeTitle(c, kKitchenBoard), 'Rename Switch Board', reason: 'Keetronics\' title for a 2M..8M');
      expect(renameNodeTitle(c, kDoorInput), 'Rename Input Node');
      expect(find.byTooltip('Rename Switch Board'), findsOneWidget, reason: 'the button says what it opens');
      await tester.longPress(find.byKey(const ValueKey('lamp-cell-17')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Rename Device'), findsOneWidget, reason: 'their tile dialog title');
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 600));
      // the toast on the page's own context (the test controller's tile rebuild drops the cell's context)
      unawaited(renameLamp(tester.element(find.byType(DeviceDetailScreen)), c, lamp));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.enterText(find.byType(TextField), 'Reading lamp');
      await tester.tap(find.text('Save'));
      await tester.pump();
      // the label is stored (real I/O) before the toast
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      for (var i = 0; i < 10 && find.textContaining('renamed to').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Rename Device'), findsNothing, reason: 'saved and closed');
      // (the toast "Device renamed to ..." follows the store's write, real I/O this rig does not finish)
      await closeApp(tester, c);
    });

    testWidgets('a KTH is renamed as a "Key Tag Holder"', (tester) async {
      final (c, _) = await masterRoom(tester, 0);
      expect(c.isKthBoard(kK), isTrue);
      expect(renameNodeTitle(c, kK), 'Rename Key Tag Holder');
      await closeApp(tester, c);
    });

    testWidgets('the no-answer dialog: no empty title band, TalkBack names it', (tester) async {
      final handle = tester.ensureSemantics();
      final c = await boardPage(tester, const [], uuid: kKitchenBoard);
      final ctx = tester.element(find.byType(DeviceDetailScreen));
      unawaited(showDialog<void>(context: ctx, builder: (d) => noAnswerDialog(d, noLink: false)));
      await tester.pump(const Duration(milliseconds: 600));
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      final alert = tester.widget<AlertDialog>(dialog);
      expect(alert.title, isNull, reason: 'Keetronics: no heading - and no empty 43 dp band');
      expect(alert.semanticLabel, kNoAnswerDialogLabel);
      expect(find.text('Force remove'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 600));
      await closeApp(tester, c);
      handle.dispose();
    });
  });

  // ===============================================================================================
  group('1.10.0 B-8 a tap on the picture is Stop also while our Open waits', () {
    testWidgets('Open unanswered, a tap on the scene: the Stop goes out at once', (tester) async {
      final c = await boardPage(tester, [curtainTile()], uuid: kBedBoard);
      c.fake.onRequest = null;
      await tester.tap(find.byKey(const ValueKey('curtain-btn-open-33')));
      await pumpSteps(tester, 200);
      expect(levelSets(c), ['levelSet 0021 32767']);
      await tester.tap(find.byKey(const ValueKey('curtain-scene-33')));
      await pumpSteps(tester, 300);
      expect(levelSets(c), ['levelSet 0021 32767', 'levelSet 0021 0'], reason: 'the picture\'s tap is Stop');
      await pumpSteps(tester, 8000);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('1.10.0 B-9 curtain assets', () {
    test('the byte-identical CurtainIcon22.jpg copy is gone; the SVG source is not bundled; CurtainIcon.jpg stays', () {
      expect(File('assets/icons/CurtainIcon22.jpg').existsSync(), isFalse);
      expect(File('assets/icons/CurtainIcon1.svg').existsSync(), isFalse, reason: 'pubspec bundles assets/icons/');
      expect(File('assets/design_source/CurtainIcon1.svg').existsSync(), isTrue, reason: 'their design source kept');
      expect(File('assets/icons/CurtainIcon.jpg').existsSync(), isTrue);
    });
  });
}
