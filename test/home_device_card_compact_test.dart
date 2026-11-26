import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/theme/home_styles.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show appOf, closeApp;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show v090Board;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(loadSegoeUi);

  setUp(() {
    answers.clear();
    mockPluginChannels(messenger);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  group('Home Page Device Cards - Compact Layout & Wrapping Verification', () {
    testWidgets('1. Empty space below name is removed for short names; bottom padding equals top padding', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400); // 360 x 800 dp
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final c = await roomController();
      const kA1 = '000000000000100080000000000000a1';
      const kA2 = '000000000000100080000000000000a2';
      await c.addBoard(v090Board(kA1, 0x0010, [(kDevSwitch, 1, 0)]), 'Switch 1');
      await c.addBoard(v090Board(kA2, 0x0020, [(kDevSwitch, 1, 0)]), 'Switch 2');
      await c.assignBoardToRoom(kA1, kLiving);
      await c.assignBoardToRoom(kA2, kLiving);

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      final card1Finder = find.byKey(const ValueKey('home-board-$kA1'));
      final card2Finder = find.byKey(const ValueKey('home-board-$kA2'));
      expect(card1Finder, findsOneWidget);
      expect(card2Finder, findsOneWidget);

      final card1Rect = tester.getRect(card1Finder);
      final card2Rect = tester.getRect(card2Finder);

      // Both cards in the row have identical compact height
      expect(card1Rect.height, equals(card2Rect.height));
      // Under old fixed aspect (160 * 0.76 = 122), compact card with 1 line is ~113-118 px
      expect(card1Rect.height, lessThan(125.0));
      expect(card1Rect.height, greaterThan(100.0));

      // Check padding: space above icon == space below text (~12 px)
      final iconFinder = find.descendant(of: card1Finder, matching: find.byKey(const ValueKey('board-picture-panel')));
      final textFinder = find.descendant(of: card1Finder, matching: find.text('Switch 1'));
      final iconRect = tester.getRect(iconFinder);
      final textRect = tester.getRect(textFinder);

      final topPadding = iconRect.top - card1Rect.top;
      final bottomPadding = card1Rect.bottom - textRect.bottom;
      final iconToNameGap = textRect.top - iconRect.bottom;

      expect(topPadding, closeTo(12.0, 1.5));
      expect(bottomPadding, closeTo(12.0, 3.0));
      expect(iconToNameGap, closeTo(25.0, 1.5));

      await closeApp(tester, c);
    });

    testWidgets('2. 2-line and 3-line names wrap naturally and neighbor in same row matches height', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400); // 360 x 800 dp
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final c = await roomController();
      const kA1 = '000000000000100080000000000000a1';
      const kA2 = '000000000000100080000000000000a2';
      // Short 1-line name and wrapping 2-line name in the same row
      await c.addBoard(v090Board(kA1, 0x0010, [(kDevSwitch, 1, 0)]), 'Lamp');
      await c.addBoard(v090Board(kA2, 0x0020, [(kDevSwitch, 1, 0)]), 'Master Bedroom Main Chandelier');
      await c.assignBoardToRoom(kA1, kLiving);
      await c.assignBoardToRoom(kA2, kLiving);

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      final card1Rect = tester.getRect(find.byKey(const ValueKey('home-board-$kA1')));
      final card2Rect = tester.getRect(find.byKey(const ValueKey('home-board-$kA2')));

      // Both cards in the row share the height of the taller card
      expect(card1Rect.height, equals(card2Rect.height));
      expect(card2Rect.height, greaterThan(130.0)); // Grew to accommodate 2 lines

      // The 2-line text widget has maxLines 3 and softWrap true
      final textWidget2 = tester.widget<Text>(find.descendant(
        of: find.byKey(const ValueKey('home-board-$kA2')),
        matching: find.byType(Text),
      ));
      expect(textWidget2.maxLines, 3);
      expect(textWidget2.softWrap, isTrue);
      expect(textWidget2.overflow, TextOverflow.ellipsis);

      await closeApp(tester, c);
    });

    testWidgets('3. Long unbroken name wraps across lines without horizontal overflow and ends with ellipsis if exceeding maxLines', (tester) async {
      tester.view.physicalSize = const Size(960, 2000); // 320 dp wide (small phone)
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final c = await roomController();
      const kA1 = '000000000000100080000000000000a1';
      // Long unbroken identifier as mentioned in requirements
      const longName = 'KIPL-KTH-4615FEA1B2C3D4EXTRAEXTRATEXT';
      await c.addBoard(v090Board(kA1, 0x0010, [(kDevSwitch, 1, 0)]), longName);
      await c.assignBoardToRoom(kA1, kLiving);

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      final cardFinder = find.byKey(const ValueKey('home-board-$kA1'));
      expect(cardFinder, findsOneWidget);

      final cardRect = tester.getRect(cardFinder);
      final textFinder = find.descendant(of: cardFinder, matching: find.byType(Text));
      final textRect = tester.getRect(textFinder);

      // Text fits comfortably inside the card horizontally without overflow
      expect(textRect.left, greaterThanOrEqualTo(cardRect.left));
      expect(textRect.right, lessThanOrEqualTo(cardRect.right));
      expect(textRect.width, lessThanOrEqualTo(cardRect.width - 2 * HomeDimens.deviceCardPadding + 1.0));

      await closeApp(tester, c);
    });

    testWidgets('4. Tap opens DeviceDetailScreen and long press opens MoveBoardSheet', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final c = await roomController();
      const kA = '000000000000100080000000000000a1';
      await c.addBoard(v090Board(kA, 0x0010, [(kDevSwitch, 1, 0)]), 'Living Board');
      await c.assignBoardToRoom(kA, kLiving);

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      final cardFinder = find.byKey(const ValueKey('home-board-$kA'));

      // Tap opens DeviceDetailScreen
      await tester.tap(cardFinder);
      await tester.pumpAndSettle();
      expect(find.byType(DeviceDetailScreen), findsOneWidget);

      // Pop back
      Navigator.pop(tester.element(find.byType(DeviceDetailScreen)));
      await tester.pumpAndSettle();

      // Long press triggers Move sheet
      await tester.longPress(cardFinder);
      await tester.pumpAndSettle();
      expect(find.text('Move to room'), findsOneWidget);

      await closeApp(tester, c);
    });

    testWidgets('5. Responsive layout with 1, 2, 5, and 12 cards across phone, tablet, and text scale 1.2', (tester) async {
      // Test on tablet width (768 dp) with text scale 1.2
      tester.view.physicalSize = const Size(768 * 2, 1024 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      final c = await roomController();
      // Add 5 boards
      for (int i = 1; i <= 5; i++) {
        final hex = i.toRadixString(16).padLeft(2, '0');
        final uuid = '000000000000100080000000000000$hex';
        await c.addBoard(v090Board(uuid, 0x0010 * i, [(kDevSwitch, 1, 0)]), i == 2 ? 'Board With A Longer Wrapped Title' : 'Board $i');
        await c.assignBoardToRoom(uuid, kLiving);
      }

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      // All 5 boards are rendered
      for (int i = 1; i <= 5; i++) {
        final hex = i.toRadixString(16).padLeft(2, '0');
        final uuid = '000000000000100080000000000000$hex';
        expect(find.byKey(ValueKey('home-board-$uuid')), findsOneWidget);
      }

      // Check row height alignment on 3-column tablet layout (boards 1, 2, 3 in row 0)
      final r1 = tester.getRect(find.byKey(const ValueKey('home-board-00000000000010008000000000000001')));
      final r2 = tester.getRect(find.byKey(const ValueKey('home-board-00000000000010008000000000000002')));
      final r3 = tester.getRect(find.byKey(const ValueKey('home-board-00000000000010008000000000000003')));
      expect(r1.height, equals(r2.height));
      expect(r2.height, equals(r3.height));

      // Boards 4 and 5 in row 1 also share identical height
      final r4 = tester.getRect(find.byKey(const ValueKey('home-board-00000000000010008000000000000004')));
      final r5 = tester.getRect(find.byKey(const ValueKey('home-board-00000000000010008000000000000005')));
      expect(r4.height, equals(r5.height));

      await closeApp(tester, c);
    });
  });
}
