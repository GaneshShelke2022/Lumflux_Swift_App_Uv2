import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/ble_scanning_styles.dart';
import 'package:ble_mesh_app/views/boards/add_board_screen.dart';
import 'package:ble_mesh_app/views/scanning/ble_scan_provision_screen.dart';
import 'package:ble_mesh_app/views/scanning/scan_status_panel.dart';
import 'package:ble_mesh_app/widgets/message_card.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show TestController, openMemoryBoxes;
import 'segoe_font.dart';

class ScanningTestController extends TestController {
  bool fakeScanStarting = false;
  bool fakeScanningUnprovisioned = true;
  String? fakeScanProblem;

  @override
  bool get scanStarting => fakeScanStarting;

  @override
  bool get isScanningUnprovisioned => fakeScanningUnprovisioned;

  @override
  String? get scanProblem => fakeScanProblem;

  @override
  Future<void> startUnprovisionedScan() async {}

  @override
  Future<void> stopUnprovisionedScan({bool resumeLink = true}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);
  ReactiveBlePlatform.instance = QuietBlePlatform();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in [
    'fr.dooz.nordic_nrf_mesh/mesh_manager_api/methods',
    'flutter_reactive_ble_method',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
  }

  group('STEP 1 & STEP 2: BleScanningTypography tokens and named styles', () {
    test('fontFamily and fallback stack', () {
      expect(BleScanningTypography.fontFamily, 'Segoe UI');
      expect(BleScanningTypography.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
      expect(BleScanningTypography.defaultWeight, FontWeight.w400);
      expect(BleScanningTypography.maxTextScaleFactor, 1.2);
    });

    test('colors and opaque secondary blend (~70%)', () {
      expect(BleScanningTypography.textColor, const Color(0xFF434242));
      expect(BleScanningTypography.secondaryColor, const Color(0xFF7B7B7B));
      expect(BleScanningTypography.secondaryColor.a, 1.0); // Opaque tone, no Opacity widget
    });

    test('all 6 named styles specifications', () {
      final styles = <String, TextStyle>{
        'titleStyle': BleScanningTypography.titleStyle,
        'subtitleStyle': BleScanningTypography.subtitleStyle,
        'deviceNameStyle': BleScanningTypography.deviceNameStyle,
        'bodyStyle': BleScanningTypography.bodyStyle,
        'labelStyle': BleScanningTypography.labelStyle,
        'secondaryStyle': BleScanningTypography.secondaryStyle,
        'captionStyle': BleScanningTypography.captionStyle,
      };

      for (final entry in styles.entries) {
        expect(entry.value.fontFamily, 'Segoe UI', reason: '${entry.key} fontFamily');
        expect(entry.value.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif'], reason: '${entry.key} fallback');
        expect(entry.value.fontWeight, FontWeight.w400, reason: '${entry.key} fontWeight');
        expect(entry.value.color, const Color(0xFF434242), reason: '${entry.key} color');
        expect(entry.value.height, 1.3, reason: '${entry.key} height');
        expect(entry.value.letterSpacing, 0, reason: '${entry.key} letterSpacing');
      }

      expect(BleScanningTypography.titleStyle.fontSize, 26);  // 1.10.0: Keetronics' value
      expect(BleScanningTypography.subtitleStyle.fontSize, 20);
      expect(BleScanningTypography.deviceNameStyle.fontSize, 20);
      expect(BleScanningTypography.bodyStyle.fontSize, 16);
      expect(BleScanningTypography.labelStyle.fontSize, 20);  // 1.10.0: Keetronics' value
      expect(BleScanningTypography.secondaryStyle.fontSize, 18);  // 1.10.0: Keetronics' value
      expect(BleScanningTypography.captionStyle.fontSize, 18);  // 1.10.0: Keetronics' value
    });

    testWidgets('createScopedTheme produces local theme with Segoe UI textTheme', (tester) async {
      late BuildContext capturedContext;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.theme,
        home: Builder(builder: (context) {
          capturedContext = context;
          return const SizedBox();
        }),
      ));

      final scopedTheme = BleScanningTypography.createScopedTheme(capturedContext);
      expect(scopedTheme.textTheme.bodyLarge?.fontFamily, 'Segoe UI');
      expect(scopedTheme.textTheme.bodyLarge?.fontSize, 16);
      expect(scopedTheme.textTheme.bodyMedium?.fontFamily, 'Segoe UI');
      expect(scopedTheme.textTheme.bodyMedium?.fontSize, 18);  // 1.10.0: Keetronics' value
      expect(scopedTheme.textTheme.titleLarge?.fontSize, 26);  // 1.10.0: Keetronics' value
      expect(scopedTheme.textTheme.titleMedium?.fontSize, 20);
    });
  });

  group('STEP 5: Protection of other pages and shared widgets', () {
    test('Global AppTheme is untouched and retains Roboto', () {
      final globalTheme = AppTheme.theme;
      expect(globalTheme.textTheme.bodyLarge?.fontFamily, 'Roboto');
      expect(globalTheme.textTheme.bodyMedium?.fontFamily, 'Roboto');
      expect(globalTheme.textTheme.titleLarge?.fontFamily, 'Roboto');
    });

    testWidgets('AppMessageCard maintains backward compatibility when style is omitted', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppMessageCard(
              variant: AppMessageVariant.info,
              title: 'Default Card Title',
              message: 'Default Card Message',
            ),
          ),
        ),
      );

      final titleText = tester.widget<Text>(find.text('Default Card Title'));
      expect(titleText.style?.fontSize, 14.0);
      expect(titleText.style?.fontWeight, FontWeight.w700);

      final msgText = tester.widget<Text>(find.text('Default Card Message'));
      expect(msgText.style?.fontSize, 13.0);
    });

    testWidgets('ScanStatusPanel maintains backward compatibility when style parameters are omitted', (tester) async {
      final controller = ScanningTestController();
      controller.fakeScanStarting = true;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScanStatusPanel(
              controller: controller,
              onScan: () {},
            ),
          ),
        ),
      );

      final statusText = tester.widget<Text>(find.byKey(const ValueKey('scan_starting')));
      expect(statusText.style?.fontSize, 12.5);
      expect(statusText.style?.color, AppColors.mediumGray);
      expect(statusText.style?.fontWeight, FontWeight.w500);

      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  group('ScanStatusPanel with scoped typography tokens', () {
    testWidgets('ScanStatusPanel applies scoped typography when parameters are passed', (tester) async {
      final controller = ScanningTestController();
      controller.fakeScanStarting = true;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScanStatusPanel(
              controller: controller,
              onScan: () {},
              statusStyle: BleScanningTypography.captionStyle.copyWith(
                color: BleScanningTypography.secondaryColor,
              ),
              messageTitleStyle: BleScanningTypography.bodyStyle,
              messageBodyStyle: BleScanningTypography.captionStyle.copyWith(
                color: BleScanningTypography.secondaryColor,
              ),
              messageActionStyle: BleScanningTypography.labelStyle,
            ),
          ),
        ),
      );

      final statusText = tester.widget<Text>(find.byKey(const ValueKey('scan_starting')));
      expect(statusText.style?.fontSize, 18);  // 1.10.0: Keetronics' value (captionStyle)
      expect(statusText.style?.fontFamily, 'Segoe UI');
      expect(statusText.style?.color, const Color(0xFF7B7B7B));
      expect(statusText.style?.fontWeight, FontWeight.w400);

      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  group('BleScanProvisionScreen typography and responsive viewport tests', () {
    late ScanningTestController c;

    setUp(() async {
      await openMemoryBoxes();
      c = ScanningTestController();
      await c.initHive();
    });

    tearDown(() async {
      c.dispose();
    });

    Widget buildTestApp(Widget child, {double width = 390, double height = 844, double textScale = 1.0}) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<MeshController>.value(value: c),
        ],
        child: MaterialApp(
          theme: AppTheme.theme,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, height),
              textScaler: TextScaler.linear(textScale),
            ),
            child: child,
          ),
        ),
      );
    }

    testWidgets('BleScanProvisionScreen renders scoped typography on 320x600 narrow viewport with textScaler 1.2', (tester) async {
      tester.view.physicalSize = const Size(320 * 2, 600 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildTestApp(
        const BleScanProvisionScreen(roomId: 'room_1'),
        width: 320,
        height: 600,
        textScale: 1.2,
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      // Verify Header Title: titleStyle
      final titleWidget = tester.widget<Text>(find.text('Searching for new boards...'));
      expect(titleWidget.style?.fontSize, 26);  // 1.10.0: Keetronics' value
      expect(titleWidget.style?.fontFamily, 'Segoe UI');
      expect(titleWidget.style?.color, const Color(0xFF434242));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('BleScanProvisionScreen renders on 390x844 normal viewport with textScaler 1.2', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildTestApp(
        const BleScanProvisionScreen(roomId: 'room_1'),
        width: 390,
        height: 844,
        textScale: 1.2,
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      final titleWidget = tester.widget<Text>(find.text('Searching for new boards...'));
      expect(titleWidget.style?.fontSize, 26);  // 1.10.0: Keetronics' value
      expect(titleWidget.style?.fontFamily, 'Segoe UI');

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('BleScanProvisionScreen renders on 600x960 tablet viewport with textScaler 1.2', (tester) async {
      tester.view.physicalSize = const Size(600 * 2, 960 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildTestApp(
        const BleScanProvisionScreen(roomId: 'room_1'),
        width: 600,
        height: 960,
        textScale: 1.2,
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('BleScanProvisionScreen renders on 800x450 landscape viewport with textScaler 1.2', (tester) async {
      tester.view.physicalSize = const Size(800 * 2, 450 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildTestApp(
        const BleScanProvisionScreen(roomId: 'room_1'),
        width: 800,
        height: 450,
        textScale: 1.2,
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Pairing help dialog renders with Segoe UI scoped typography', (tester) async {
      await tester.pumpWidget(buildTestApp(
        const BleScanProvisionScreen(roomId: 'room_1'),
        width: 390,
        height: 844,
      ));
      await tester.pump(const Duration(milliseconds: 100));

      final pairingTextFinder = find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('pairing mode'),
      );
      expect(pairingTextFinder, findsOneWidget);

      final richTextWidget = tester.widget<RichText>(pairingTextFinder);
      TextSpan? pairingSpan;
      richTextWidget.text.visitChildren((span) {
        if (span is TextSpan && span.text == 'pairing mode') {
          pairingSpan = span;
          return false;
        }
        return true;
      });

      expect(pairingSpan, isNotNull);
      (pairingSpan!.recognizer as TapGestureRecognizer?)?.onTap?.call();
      await tester.pumpAndSettle();

      // Check Dialog Title: subtitleStyle (20, Segoe UI)
      final dialogTitle = tester.widget<Text>(find.text('Pairing Instructions'));
      expect(dialogTitle.style?.fontSize, 20);
      expect(dialogTitle.style?.fontFamily, 'Segoe UI');
      expect(dialogTitle.style?.color, const Color(0xFF434242));

      // Check Dialog Section Header: bodyStyle (16, Segoe UI)
      final sectionHeader = tester.widget<Text>(find.text('How to enter pairing mode:'));
      expect(sectionHeader.style?.fontSize, 16);
      expect(sectionHeader.style?.fontFamily, 'Segoe UI');

      // Check Dialog Got it button: labelStyle (20, Segoe UI)
      final gotItButton = tester.widget<Text>(find.text('Got it'));
      expect(gotItButton.style?.fontSize, 20);  // 1.10.0: Keetronics' value
      expect(gotItButton.style?.fontFamily, 'Segoe UI');

      // Dismiss dialog
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('Pairing Instructions'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    // 1.10.0: Keetronics' value (titleStyle 26; the test was named "... at font size 20")
    testWidgets('AddBoardScreen renders "Searching for new boards..." at font size 26', (tester) async {
      c.fakeScanningUnprovisioned = true;
      c.unprovisionedDevices.clear();

      await tester.pumpWidget(buildTestApp(
        const AddBoardScreen(roomId: 'room_1'),
        width: 390,
        height: 844,
      ));
      await tester.pump(const Duration(milliseconds: 100));

      final scanningText = tester.widget<Text>(find.text('Searching for new boards...'));
      expect(scanningText.style?.fontSize, 26);  // 1.10.0: Keetronics' value
      expect(scanningText.style?.fontFamily, 'Segoe UI');
      expect(scanningText.style?.fontWeight, FontWeight.w400);
      expect(scanningText.style?.color, const Color(0xFF434242));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('AddBoardScreen displays scanned device name at font size 20 in device list', (tester) async {
      c.fakeScanningUnprovisioned = true;
      final testDevice = DiscoveredDevice(
        id: 'AA:BB:CC:DD:EE:FF',
        name: 'Touchmatik Board 1',
        serviceData: const {},
        serviceUuids: const [],
        manufacturerData: Uint8List(0),
        rssi: -65,
      );
      c.unprovisionedDevices[testDevice.id] = testDevice;

      await tester.pumpWidget(buildTestApp(
        const AddBoardScreen(roomId: 'room_1'),
        width: 390,
        height: 844,
      ));
      await tester.pump(const Duration(milliseconds: 100));

      final deviceNameWidget = tester.widget<Text>(find.text('Touchmatik Board 1'));
      expect(deviceNameWidget.style?.fontSize, 20);
      expect(deviceNameWidget.style?.fontFamily, 'Segoe UI');
      expect(deviceNameWidget.style?.fontWeight, FontWeight.w400);
      expect(deviceNameWidget.style?.color, const Color(0xFF434242));

      expect(find.text('MAC: AA:BB:CC:DD:EE:FF'), findsOneWidget);
      expect(find.text('RSSI: -65 dBm'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
