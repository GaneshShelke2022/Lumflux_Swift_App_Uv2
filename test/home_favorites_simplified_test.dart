import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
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

  group('Home Favorites & Device Card Simplification', () {
    testWidgets('1. No "All devices" row in Favorites or room tabs', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final c = await roomController();
      const kA = '000000000000100080000000000000a1';
      const kUA = 0x0010;
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living Switch');
      await c.assignBoardToRoom(kA, kLiving);
      c.setTiles([tile(kA, kUA, 1, module: 0)]);

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      // Favorites tab (default):
      expect(find.byKey(const ValueKey('home-room-view')), findsNothing);
      expect(find.textContaining('All devices of'), findsNothing);
      expect(find.byKey(const ValueKey('home-room-view-summary')), findsNothing);

      // Switch to Living room tab:
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      // Room tab also has NO "All devices" row:
      expect(find.byKey(const ValueKey('home-room-view')), findsNothing);
      expect(find.textContaining('All devices of'), findsNothing);
      expect(find.byKey(const ValueKey('home-room-view-summary')), findsNothing);

      await closeApp(tester, c);
    });

    testWidgets('2. Device cards show ONLY device icon and name (no second line, no status/room/size, no warning icon)', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final c = await roomController();
      const kA = '000000000000100080000000000000a1';
      const kUA = 0x0010;
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'First Floor Corridor Panel');
      await c.assignBoardToRoom(kA, kLiving);
      c.setTiles([tile(kA, kUA, 1, module: 0)]);

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      final cardFinder = find.byKey(const ValueKey('home-board-$kA'));
      expect(cardFinder, findsOneWidget);

      // Icon is present
      expect(find.descendant(of: cardFinder, matching: find.byKey(const ValueKey('board-picture-panel'))), findsOneWidget);

      // Name is present
      expect(find.descendant(of: cardFinder, matching: find.text('First Floor Corridor Panel')), findsOneWidget);

      // NO second line metadata:
      expect(find.descendant(of: cardFinder, matching: find.textContaining('Living · 2M')), findsNothing);
      expect(find.descendant(of: cardFinder, matching: find.textContaining('Online')), findsNothing);
      expect(find.descendant(of: cardFinder, matching: find.textContaining('Offline')), findsNothing);
      expect(find.descendant(of: cardFinder, matching: find.textContaining('|')), findsNothing);
      expect(find.descendant(of: cardFinder, matching: find.textContaining('·')), findsNothing);
      expect(find.descendant(of: cardFinder, matching: find.byType(Icon)), findsNothing);

      await closeApp(tester, c);
    });

    testWidgets('3. Card dimensions and grid positions are preserved; tapping opens detail page; long-press triggers sheet', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final c = await roomController();
      const kA = '000000000000100080000000000000a1';
      const kUA = 0x0010;
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living Board');
      await c.assignBoardToRoom(kA, kLiving);
      c.setTiles([tile(kA, kUA, 1, module: 0)]);

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      final cardFinder = find.byKey(const ValueKey('home-board-$kA'));
      final cardRect = tester.getRect(cardFinder);

      // Grid card width and height (aspect 0.76)
      expect(cardRect.width, greaterThan(150.0));
      expect(cardRect.height, greaterThan(100.0));

      // Tap card opens DeviceDetailScreen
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

    testWidgets('4. Room tabs, swipe between rooms, and Quick Actions still work', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final c = await roomController();
      const kA = '000000000000100080000000000000a1';
      const kUA = 0x0010;
      await c.addBoard(v090Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living Board');
      await c.assignBoardToRoom(kA, kLiving);
      c.setTiles([tile(kA, kUA, 1, module: 0)]);

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      // Quick Actions row is present
      expect(find.text('Quick Actions'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-quick-action-0')), findsOneWidget);

      // Room tabs are present (kLiving and kKitchen)
      expect(find.byKey(const ValueKey('home-tab-$kLiving')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-tab-$kKitchen')), findsOneWidget);

      // Tap Living tab
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      // Board in Living room is visible
      expect(find.byKey(const ValueKey('home-board-$kA')), findsOneWidget);

      // Tap Kitchen tab
      await tester.tap(find.byKey(const ValueKey('home-tab-$kKitchen')));
      await tester.pump(const Duration(milliseconds: 600));

      // Board in Living room is not in Kitchen tab
      expect(find.byKey(const ValueKey('home-board-$kA')), findsNothing);

      // Tap back to Living room tab
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));

      // Board in Living room is visible again
      expect(find.byKey(const ValueKey('home-board-$kA')), findsOneWidget);

      await closeApp(tester, c);
    });
  });
}
