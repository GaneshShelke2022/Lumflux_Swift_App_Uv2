// lumflux_1100_home_test.dart - Lumflux Swift 1.10.0+12 (30-Oct-2026): Home, scenes and rooms after the merge of
// Keetronics' 1.7.0+9 copy with our 1.9.0+11 (CONTRACT_1100.md group H). Their look stays; each test pins one fix:
//   H-1  the room page's entry (D1): a tap on the selected room tab / a long-press on any tab, TalkBack hints
//   H-2  the Home card's status for TalkBack (D4, K-m15)
//   H-3  the card's name is the name - no U+200B mid-word breaks (D4, K-m4)
//   H-4  row heights measured at the grid's real width (D4, K-m5) and per name (the cache follows a rename, OF-9)
//   H-5  "No devices to switch" asks our targets (an orphan key-only tile counts, D2)
//   H-6  the scene editor: "Not included" instead of a dimmed "ON", its own TalkBack node, the name read once (D10)
//   H-7  the room page: the Master tile is not merged into the summary (D12 OF-8)
//   H-8  the Scenes tab: "Board scenes" has no subtitle, as Keetronics' other sections (OF-14 / GP-10)
// No Segoe UI here: the test font's glyphs are 1 em wide, so the widths below are exact.

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/models/room_model.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/theme/home_styles.dart';
import 'package:ble_mesh_app/views/components/hotel_status.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:ble_mesh_app/views/rooms/room_detail_screen.dart';
import 'package:ble_mesh_app/views/scenes/edit_scene_screen.dart';
import 'package:ble_mesh_app/views/scenes/scenes_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show BleMeshManager;

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart'
    show TestController, addBoards, addRoom, appOf, closeApp, kKitchenBoard, lampTile, openMemoryBoxes, phone;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show hotelController, kK, kP, kUK, kUP, v090Board;
import 'lumflux_180_test.dart' show v093Board;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;

/// The Home card's TalkBack words (the picture's Semantics label).
Finder cardSays(String text) =>
    find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').contains(text));

Future<void> openHome(WidgetTester tester, RoomTestController c, {String? tab}) async {
  await tester.pumpWidget(appOf(c, const HomeScreen()));
  await tester.pump(const Duration(milliseconds: 800));
  if (tab != null) {
    await tester.tap(find.byKey(ValueKey('home-tab-$tab')));
    await tester.pump(const Duration(milliseconds: 600));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    answers.clear();
    mockPluginChannels(messenger);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });
  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  // =================================================================================================================
  group('1.10.0 H-1 the room page entry (D1: their Home has no "All devices of" row)', () {
    testWidgets('a tap on an unselected tab selects it; a tap on the selected tab opens its room page (Room ON / OFF, '
        'the Master); no row above the cards', (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living Switch');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      c.setTiles([tile(kA, kUA, 1, module: 0)]);
      await openHome(tester, c, tab: kLiving);
      expect(find.byType(RoomDetailScreen), findsNothing, reason: 'the first tap only selects the tab');
      expect(find.textContaining('All devices of'), findsNothing, reason: "Keetronics' look: no row");

      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(RoomDetailScreen), findsOneWidget);
      expect(tester.widget<RoomDetailScreen>(find.byType(RoomDetailScreen)).room.id, kLiving);
      expect(find.byType(RoomMasterTile), findsOneWidget, reason: 'the room Master lives on this page');
      expect(find.text('1 board · 1 device'), findsOneWidget);
      await closeApp(tester, c);
    });

    testWidgets('a long-press on any tab (selected or not, Favorites too) opens that room\'s page', (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living Switch');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      await openHome(tester, c);
      await tester.longPress(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.widget<RoomDetailScreen>(find.byType(RoomDetailScreen)).room.id, kLiving,
          reason: 'not selected, still opened');
      Navigator.pop(tester.element(find.byType(RoomDetailScreen)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(RoomDetailScreen), findsNothing);
      await tester.longPress(find.byKey(const ValueKey('home-tab-$kFav')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.widget<RoomDetailScreen>(find.byType(RoomDetailScreen)).room.id, kFav);
      await closeApp(tester, c);
    });

    testWidgets('TalkBack: the selected tab says "double tap to open the room page", every tab "double tap and hold"',
        (tester) async {
      phone(tester);
      final semantics = tester.ensureSemantics();
      final c = await roomController();
      await settle(tester);
      await openHome(tester, c, tab: kLiving);
      final living = tester.getSemantics(find.byKey(const ValueKey('home-tab-$kLiving')));
      final fav = tester.getSemantics(find.byKey(const ValueKey('home-tab-$kFav')));
      expect(living, isSemantics(isSelected: true, hasTapAction: true, hasLongPressAction: true));
      expect(living.hintOverrides?.onTapHint, 'open the room page');
      expect(living.hintOverrides?.onLongPressHint, 'open the room page');
      expect(fav, isSemantics(isSelected: false, hasTapAction: true, hasLongPressAction: true));
      expect(fav.hintOverrides?.onTapHint, isNull, reason: 'a tap on an unselected tab selects it');
      expect(fav.hintOverrides?.onLongPressHint, 'open the room page');
      semantics.dispose();
      await closeApp(tester, c);
    });
  });

  // =================================================================================================================
  group('1.10.0 H-2 the Home card says its board\'s room, size and status (D4, K-m15)', () {
    testWidgets('"<name>, <room> · <size>, <status>, needs attention" for TalkBack; nothing of it drawn (their compact '
        'card)',
        (tester) async {
      phone(tester);
      final semantics = tester.ensureSemantics();
      final c = await roomController();
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living Switch');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      c.setTiles([tile(kA, kUA, 1, module: 0)]);
      await openHome(tester, c, tab: kLiving);
      final card = tester.getSemantics(find.byKey(const ValueKey('home-board-$kA')));
      // this fixture's board has not finished its setup: its banner warns
      expect(c.bannerOf(kA)?.warning, isTrue);
      expect(card.label, 'Living Switch, Living · 2M, ${c.nodeStatusOf(kA)}, needs attention');
      expect(c.nodeStatusOf(kA), 'Setup not finished');
      expect(card, isSemantics(isButton: true, hasTapAction: true, hasLongPressAction: true));
      expect(find.descendant(of: find.byKey(const ValueKey('home-board-$kA')), matching: find.textContaining('·')),
          findsNothing, reason: "Keetronics' card draws no second line");
      expect(find.descendant(of: find.byKey(const ValueKey('home-board-$kA')), matching: find.byType(Icon)),
          findsNothing);
      semantics.dispose();
      await closeApp(tester, c);
    });
  });

  // =================================================================================================================
  group('1.10.0 H-3 the card name is the name (D4, K-m4)', () {
    testWidgets('no U+200B: the Text is the name, drawn as the plain name wraps; a long id still fits the card',
        (tester) async {
      phone(tester);
      final c = await roomController();
      const name = 'Master Bedroom Main Chandelier';
      const longId = 'KIPL-KTH-4615FEA1B2C3D4EXTRAEXTRATEXT';
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), name);
      await c.addBoard(v090Board(kB, kUB, [(kDevSwitch, 1, 0)]), longId);
      await c.assignBoardToRoom(kA, kLiving);
      await c.assignBoardToRoom(kB, kLiving);
      await settle(tester);
      await openHome(tester, c, tab: kLiving);
      expect(tester.takeException(), isNull);
      final cardA = find.byKey(const ValueKey('home-board-$kA'));
      final text = find.descendant(of: cardA, matching: find.text(name));
      expect(text, findsOneWidget, reason: 'the Text is the name (no U+200B)');
      expect(tester.widget<Text>(text).data!.contains('​'), isFalse);
      // the drawn lines are the lines of the plain name (Keetronics' U+200B let "Chandelier" break mid-word)
      final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: text, matching: find.byType(RichText)));
      final plain = TextPainter(
        text: TextSpan(text: name, style: paragraph.text.style),
        textDirection: TextDirection.ltr,
        maxLines: 3,
        ellipsis: '…',
        textScaler: paragraph.textScaler,
      )..layout(maxWidth: paragraph.size.width);
      expect(plain.computeLineMetrics().length, greaterThan(1), reason: 'it wraps');
      expect(paragraph.size.height, plain.height, reason: 'drawn as the plain name wraps');
      plain.dispose();
      final cardB = tester.getRect(find.byKey(const ValueKey('home-board-$kB')));
      final idRect = tester.getRect(find.descendant(of: find.byKey(const ValueKey('home-board-$kB')),
          matching: find.text(longId)));
      expect(idRect.right, lessThanOrEqualTo(cardB.right));
      expect(idRect.bottom, lessThanOrEqualTo(cardB.bottom), reason: 'the long id is broken by the text engine');
      await closeApp(tester, c);
    });
  });

  // =================================================================================================================
  group('1.10.0 H-4 the row heights (D4, K-m5, OF-9)', () {
    testWidgets('a 600 dp screen at text scale 1.2: the names are measured on the real cards - no overflow',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1600); // 600 x 800 dp: 3 columns, the page is 600 wide (not 640)
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final c = await roomController();
      // two 7-letter words: one line each on a 640-wide grid's card, broken in two each on the real (600) card
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Bedroom Balcony');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString());
      await openHome(tester, c, tab: kLiving);
      FlutterError.onError = previous;
      expect(errors.where((e) => e.contains('overflowed')), isEmpty);
      final card = tester.getRect(find.byKey(const ValueKey('home-board-$kA')));
      final name = tester.getRect(find.text('Bedroom Balcony'));
      expect(name.bottom, lessThanOrEqualTo(card.bottom - HomeDimens.deviceCardPadding + 0.5));
      await closeApp(tester, c);
    });

    testWidgets('a rename re-measures the row (the kept heights are per name)', (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Lamp');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      await openHome(tester, c, tab: kLiving);
      final before = tester.getRect(find.byKey(const ValueKey('home-board-$kA'))).height;
      await c.updateNodeName(kA, 'Master Bedroom Main Chandelier');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final after = tester.getRect(find.byKey(const ValueKey('home-board-$kA')));
      expect(after.height, greaterThan(before), reason: 'two more lines');
      expect(tester.getRect(find.text('Master Bedroom Main Chandelier')).bottom, lessThanOrEqualTo(after.bottom));
      expect(tester.takeException(), isNull);
      await closeApp(tester, c);
    });
  });

  // =================================================================================================================
  group('1.10.0 H-5 All ON asks our targets first (D2)', () {
    testWidgets('a board whose only load is a key-only tile with no known owner: All ON runs (no "No devices to '
        'switch")', (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Commissioning');
      await settle(tester);
      final orphan = tile(kA, kUA, 1, number: 9, module: kMapModuleNoRelay);
      c.setTiles([orphan]);
      expect(orphan.keyOnly, isTrue);
      expect(c.ownerTileOf(orphan), isNull, reason: 'its relay board is not in this phone');
      expect(c.switchableLamps, [orphan], reason: 'our rule: an orphan key-only tile is switched at its own element');
      c.answerOnOff();
      await openHome(tester, c);
      await tester.tap(find.text('All ON'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('No devices to switch'), findsNothing);
      expect(find.text('Turning ON all lights'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await closeApp(tester, c);
    });

    testWidgets('nothing at all to switch: "No devices to switch"', (tester) async {
      phone(tester);
      final c = await roomController();
      await settle(tester);
      await openHome(tester, c);
      await tester.tap(find.text('All OFF'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('No devices to switch'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await closeApp(tester, c);
    });
  });

  // =================================================================================================================
  group('1.10.0 H-6 the scene editor (D10)', () {
    Future<TestController> editor(WidgetTester tester) async {
      phone(tester);
      await openMemoryBoxes();
      final c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen panel'});
      c.setTiles([lampTile(kKitchenBoard, 1, on: false), lampTile(kKitchenBoard, 2, number: 2, on: false)]);
      final scene = SceneModel(id: 'scene_evening', name: 'Evening', nodes: [
        SceneNode(nodeId: kKitchenBoard, lamps: [SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1)])
      ]);
      await tester.pumpWidget(appOf(c, EditSceneScreen(scene: scene)));
      await tester.pump(const Duration(milliseconds: 800));
      return c;
    }

    testWidgets('a device not in the scene: no value, "Not included" (dimmed) - never a dimmed "ON"', (tester) async {
      final c = await editor(tester);
      final key = RoomModel.normalizeUuid(kKitchenBoard);
      final included = find.byKey(ValueKey('scene-dropdown-$key-0'));
      final excluded = find.byKey(ValueKey('scene-dropdown-$key-1'));
      DropdownButton<bool> button(Finder f) =>
          tester.widget<DropdownButton<bool>>(find.descendant(of: f, matching: find.byType(DropdownButton<bool>)));
      expect(button(included).value, isTrue);
      expect(find.descendant(of: included, matching: find.text('ON')), findsOneWidget);
      expect(button(excluded).value, isNull, reason: 'no target for a device that is not in the scene');
      expect(button(excluded).onChanged, isNull);
      expect(find.descendant(of: excluded, matching: find.text('Not included')), findsOneWidget);
      expect(find.descendant(of: excluded, matching: find.text('ON')), findsNothing, reason: 'Keetronics: a dimmed ON');
      expect(tester.widget<Opacity>(find.descendant(of: excluded, matching: find.byType(Opacity)).first).opacity, 0.45);
      expect(tester.takeException(), isNull);
      await closeApp(tester, c);
    });

    testWidgets('TalkBack: the dropdown is its own node "<label> state" with ON / Not included; the row reads its label '
        'once (no tooltip)', (tester) async {
      final semantics = tester.ensureSemantics();
      final c = await editor(tester);
      final key = RoomModel.normalizeUuid(kKitchenBoard);
      // the merged data of each node (what TalkBack reads)
      final lampState = tester.getSemantics(find.byKey(ValueKey('scene-dropdown-$key-0'))).getSemanticsData();
      final otherState = tester.getSemantics(find.byKey(ValueKey('scene-dropdown-$key-1'))).getSemanticsData();
      expect(lampState.label, 'Lamp 1 state\nON');
      expect(lampState.hasAction(SemanticsAction.tap), isTrue, reason: 'one node that opens the menu');
      expect(otherState.label, 'Lamp 2 state\nNot included');
      expect(otherState.hasAction(SemanticsAction.tap), isFalse);
      final row = tester.getSemantics(find.byKey(ValueKey('scene-tile-$key-0')));
      expect(row, isSemantics(label: 'Lamp 1', hasCheckedState: true, isChecked: true));
      expect(row.getSemanticsData().tooltip, isEmpty, reason: 'the tooltip read the name a second time');
      semantics.dispose();
      await closeApp(tester, c);
    });
  });

  // =================================================================================================================
  group('1.10.0 H-7 the room page summary and its Master (D12 OF-8)', () {
    testWidgets('the summary lines are one node without a tap; the Master is its own button', (tester) async {
      final semantics = tester.ensureSemantics();
      final (c, fw) = await hotelController();
      await c.addBoard(v093Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      await c.addBoard(v093Board(kP, kUP), 'KIPL-2M-0000F6');
      final room = await addRoom(c, 'room_g1', 'Guest 101', boards: [kP, kK]);
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1, kDpMasterLights: 1};
      fw.shows[kUP] = {kDpMasterLights: 1};
      c.setTiles([tile(kK, kUK, 1, type: kDevDoNotDisturb, number: 1, module: 7, on: true)]);
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: room)));
      await settle(tester, seconds: 3);
      expect(find.byKey(const ValueKey('room-master-tile')), findsOneWidget);
      final summary = tester.getSemantics(find.byKey(const ValueKey('room-summary')));
      expect(summary.label, contains('Do not disturb: on'));
      expect(summary.label, isNot(contains('Master')));
      expect(summary, isSemantics(hasTapAction: false), reason: 'a double tap on the summary pressed the master');
      final master = tester.getSemantics(find.byKey(const ValueKey('room-master-tile')));
      expect(master.label, contains('Master'));
      expect(master, isSemantics(hasTapAction: true));
      semantics.dispose();
      await closeApp(tester, c);
    });
  });

  // =================================================================================================================
  group('1.10.0 H-8 the Scenes tab (OF-14 / GP-10)', () {
    testWidgets('"Board scenes" is a title without a subtitle (Keetronics blanked the others)', (tester) async {
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevScene, 3, 7)]), 'Living left');
      c.setTiles([tile(kA, kUA, 1, type: kDevScene, number: 3, module: kMapModuleNoRelay, on: true, label: 'Movie')]);
      c.answerOnOff();
      await tester.pumpWidget(appOf(c, const ScenesScreen()));
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('Board scenes'), findsOneWidget);
      expect(find.text('Kept by the panels'), findsNothing);
      final row = find.ancestor(of: find.text('Board scenes'), matching: find.byType(Row)).first;
      expect(find.descendant(of: row, matching: find.byType(Text)), findsOneWidget, reason: 'no empty subtitle Text');
      await closeApp(tester, c);
    });
  });
}
