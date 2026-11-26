import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/models/room_model.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/home_styles.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:ble_mesh_app/views/rooms/create_room_screen.dart';
import 'package:ble_mesh_app/views/rooms/room_management_screen.dart';
import 'package:ble_mesh_app/widgets/confirmation_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'review_lumflux_121_test.dart' show ControllerHarness, mockPluginChannels;
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);
  ReactiveBlePlatform.instance = QuietBlePlatform();
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => mockPluginChannels(messenger));

  group('STEP 1 & STEP 2: HomeTypography tokens and named styles', () {
    test('fontFamily and fallback', () {
      expect(HomeTypography.fontFamily, 'Segoe UI');
      expect(HomeTypography.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
      expect(HomeTypography.defaultWeight, FontWeight.w400);
    });

    test('colors and opaque blend', () {
      expect(HomeTypography.textColor, const Color(0xFF434242));
      expect(HomeTypography.secondaryColor, const Color(0xFF7B7B7B));
      expect(HomeColors.onSurface, const Color(0xFF434242));
      expect(HomeColors.secondaryText, const Color(0xFF7B7B7B));
    });

    test('named styles specifications', () {
      final styles = [
        HomeTypography.titleStyle,
        HomeTypography.subtitleStyle,
        HomeTypography.bodyStyle,
        HomeTypography.labelStyle,
        HomeTypography.secondaryStyle,
        HomeTypography.captionStyle,
      ];

      for (final s in styles) {
        expect(s.fontFamily, 'Segoe UI');
        expect(s.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
        expect(s.fontWeight, FontWeight.w400);
        expect(s.color, const Color(0xFF434242));
        expect(s.height, 1.3);
        expect(s.letterSpacing, 0);
      }

      expect(HomeTypography.titleStyle.fontSize, 22);
      expect(HomeTypography.subtitleStyle.fontSize, 20);
      expect(HomeTypography.bodyStyle.fontSize, 20);
      expect(HomeTypography.labelStyle.fontSize, 16);
      expect(HomeTypography.secondaryStyle.fontSize, 16);
      expect(HomeTypography.captionStyle.fontSize, 12);
    });

    test('roomTab selected and unselected share the same bodyStyle', () {
      final sel = HomeTextStyles.roomTab(selected: true);
      final unsel = HomeTextStyles.roomTab(selected: false);
      expect(sel.fontSize, 20);
      expect(unsel.fontSize, 20);
      expect(sel.fontWeight, FontWeight.w400);
      expect(unsel.fontWeight, FontWeight.w400);
      expect(sel.fontFamily, 'Segoe UI');
      expect(unsel.fontFamily, 'Segoe UI');
      expect(sel.color, const Color(0xFF434242));
      expect(unsel.color, const Color(0xFF434242));
    });

    test('temperature exception is 30', () {
      final temp = HomeTextStyles.tempValue;
      expect(temp.fontSize, 30);
      expect(temp.fontFamily, 'Segoe UI');
    });
  });

  group('STEP 4 & STEP 5: Protected other pages', () {
    test('Global AppTheme is untouched and retains Roboto', () {
      final theme = AppTheme.theme;
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Roboto');
      expect(AppTheme.primaryOrange, const Color(0xFFF28C33));
    });

    testWidgets('AppConfirmationDialog preserves defaults when no custom styles are passed', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => AppConfirmationDialog.show(
                  ctx,
                  title: 'Default Dialog',
                  message: 'This is a test message',
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final titleText = tester.widget<Text>(find.text('Default Dialog'));
      expect(titleText.style?.fontSize, 20);
      expect(titleText.style?.fontWeight, FontWeight.w400);
    });
  });

  group('HomeScreen typography and responsive layouts', () {
    Widget buildHomeTestApp(MeshController c, {double width = 390, double height = 844, double textScale = 1.0}) {
      return MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, height),
            textScaler: TextScaler.linear(textScale),
          ),
          child: ChangeNotifierProvider<MeshController>.value(
            value: c,
            child: const HomeScreen(),
          ),
        ),
      );
    }

    testWidgets('HomeScreen renders with HomeTypography and without overflow at multiple screen sizes', (tester) async {
      final h = ControllerHarness(now: () => DateTime(2026, 10, 18, 9));
      h.c.networkLoaded = true;
      h.c.rooms.add(RoomModel(id: 'room_living', name: 'Living Room', createdAt: DateTime(2026)));

      // 1. Narrow 320 width
      tester.view.physicalSize = const Size(320 * 2, 600 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildHomeTestApp(h.c, width: 320, height: 600, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Verify Quick Actions section title
      final qaText = tester.widget<Text>(find.text('Quick Actions'));
      expect(qaText.style?.fontSize, 20);
      expect(qaText.style?.fontFamily, 'Segoe UI');

      // Verify Quick Action buttons
      expect(find.text('All ON'), findsOneWidget);
      final allOn = tester.widget<Text>(find.text('All ON'));
      expect(allOn.style?.fontSize, 16);
      expect(allOn.style?.fontFamily, 'Segoe UI');

      // Verify Room Tab
      expect(find.text('Living Room'), findsOneWidget);
      final tabText = tester.widget<Text>(find.text('Living Room'));
      expect(tabText.style?.fontSize, 20);
      expect(tabText.style?.fontFamily, 'Segoe UI');

      // 2. Normal 390 width
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3.0;
      await tester.pumpWidget(buildHomeTestApp(h.c, width: 390, height: 844, textScale: 1.0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. Tablet 600 width
      tester.view.physicalSize = const Size(600 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildHomeTestApp(h.c, width: 600, height: 900, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 4. Landscape 800 width
      tester.view.physicalSize = const Size(800 * 2, 400 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildHomeTestApp(h.c, width: 800, height: 400, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      h.c.dispose();
    });
  });

  group('RoomManagementScreen and CreateRoomScreen typography', () {
    Widget buildRoomMgmtApp(MeshController c, {double width = 390, double height = 844, double textScale = 1.0}) {
      return MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, height),
            textScaler: TextScaler.linear(textScale),
          ),
          child: ChangeNotifierProvider<MeshController>.value(
            value: c,
            child: const RoomManagementScreen(),
          ),
        ),
      );
    }

    testWidgets('RoomManagementScreen renders typography and handles deletion dialog correctly', (tester) async {
      final h = ControllerHarness(now: () => DateTime(2026, 10, 18, 9));
      h.c.networkLoaded = true;
      h.c.rooms.add(RoomModel(id: 'room_test1', name: 'Study Room', createdAt: DateTime(2026)));

      // Test 320 width
      tester.view.physicalSize = const Size(320 * 2, 600 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildRoomMgmtApp(h.c, width: 320, height: 600, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Title
      final title = tester.widget<Text>(find.text('Room Management'));
      expect(title.style?.fontSize, 22);
      expect(title.style?.fontFamily, 'Segoe UI');

      // Create Room card
      final createRoom = tester.widget<Text>(find.text('Create Room'));
      expect(createRoom.style?.fontSize, 20);
      expect(createRoom.style?.fontFamily, 'Segoe UI');

      // Delete Room section
      final deleteHeader = tester.widget<Text>(find.text('Delete Room'));
      expect(deleteHeader.style?.fontSize, 20);
      expect(deleteHeader.style?.fontFamily, 'Segoe UI');

      // Room name in list
      final roomRow = tester.widget<Text>(find.text('Study Room'));
      expect(roomRow.style?.fontSize, 20);
      expect(roomRow.style?.fontFamily, 'Segoe UI');

      // Tap delete icon to open confirmation dialog
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();

      // Dialog title uses subtitleStyle (18)
      final dialogTitle = tester.widget<Text>(
        find.descendant(of: find.byType(Dialog), matching: find.text('Delete Room')).first,
      );
      expect(dialogTitle.style?.fontSize, 20);
      expect(dialogTitle.style?.fontFamily, 'Segoe UI');

      // Dialog confirm button uses popupButtonStyle (20, w400)
      final dialogConfirm = tester.widget<Text>(
        find.descendant(of: find.byType(Dialog), matching: find.text('Delete Room')).last,
      );
      expect(dialogConfirm.style?.fontSize, 20);
      expect(dialogConfirm.style?.fontFamily, 'Segoe UI');
      expect(dialogConfirm.style?.fontWeight, FontWeight.w400);

      // Cancel dialog
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      h.c.dispose();
    });

    testWidgets('CreateRoomScreen renders typography and text fields correctly', (tester) async {
      final h = ControllerHarness(now: () => DateTime(2026, 10, 18, 9));
      h.c.networkLoaded = true;

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<MeshController>.value(
            value: h.c,
            child: const CreateRoomScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Title
      final title = tester.widget<Text>(find.text('Create Room'));
      expect(title.style?.fontSize, 22);
      expect(title.style?.fontFamily, 'Segoe UI');

      // Subtitle
      final details = tester.widget<Text>(find.text('Room Details'));
      expect(details.style?.fontSize, 20);
      expect(details.style?.fontFamily, 'Segoe UI');

      // Save button
      final saveBtn = tester.widget<Text>(find.text('Save'));
      expect(saveBtn.style?.fontSize, 16);
      expect(saveBtn.style?.fontFamily, 'Segoe UI');
      expect(saveBtn.style?.color, const Color(0xFFFFFFFF));
      h.c.dispose();
    });
  });
}
