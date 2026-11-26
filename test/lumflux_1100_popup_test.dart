// lumflux_1100_popup_test.dart - Lumflux Swift 1.10.0 (30-Oct-2026), implementer P: the popup and radar fixes of the
// merge of the Keetronics 1.7.0+9 copy with our 1.9.0+11 (CONTRACT_1100.md D8, D9; understand/gui_popups.md GP-1,
// GP-3, GP-6, GP-9, GP-12; bug_hunt.md K-M4, K-m13). One group per fix, "1.10.0 P-n <what>".
//   P-1  AppConfirmationDialog: SafeArea outside the card - no notch / navigation-bar band inside it (GP-1)
//   P-2  FeedbackModalCard: the same, and the countdown line on the card's top edge (GP-1)
//   P-3  FeedbackModalCard closes once: a late auto-dismiss timer never pops the page under it (GP-6)
//   P-4  buttonsFitOnOneLine still decides the same (its painters are disposed now, GP-9 / K-m13)
//   P-5  the rename field saves on the keyboard's Done key (GP-12)
//   P-6  the radar fits 393x873, 360x640 and 320x600 at text scale 1.0 and 1.2 with the Bluetooth banner and after a
//        failed add ("Scan again" on the screen and tappable) - Keetronics' bigger fonts stay (GP-3 / K-M4)
//   P-7  the room's Add Board screen, the same check (K-M4)

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/popup_styles.dart';
import 'package:ble_mesh_app/views/boards/add_board_screen.dart';
import 'package:ble_mesh_app/views/scanning/ble_scan_provision_screen.dart';
import 'package:ble_mesh_app/views/scanning/radar_painter.dart';
import 'package:ble_mesh_app/widgets/confirmation_dialog.dart';
import 'package:ble_mesh_app/widgets/feedback_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import 'ble_scanning_typography_test.dart' show ScanningTestController;
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show openMemoryBoxes;
import 'review_lumflux_121_test.dart' show ControllerHarness, app, mockPluginChannels, newBoard;
import 'segoe_font.dart';

/// A phone with a 48 dp status bar / notch and a 34 dp navigation bar (edge-to-edge).
void notchPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = const FakeViewPadding(top: 48, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 48, bottom: 34);
  addTearDown(tester.view.reset);
}

/// A page with one button that runs [open] (the popups are shown the app's way, on the root navigator).
Future<void> openFrom(WidgetTester tester, void Function(BuildContext context) open) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(onPressed: () => open(context), child: const Text('open')),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
}

Rect cardRect(WidgetTester tester) =>
    tester.getRect(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first);

/// True when a tap at the centre of [finder] reaches it (it is on the screen and nothing covers it).
bool hittable(WidgetTester tester, Finder finder) {
  final target = tester.renderObject(finder);
  final result = HitTestResult();
  tester.binding.hitTestInView(result, tester.getCenter(finder), tester.view.viewId);
  return result.path.any((entry) => entry.target == target);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadSegoeUi);
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // the BLE singletons start here, outside every test zone (their start-up timer must not belong to a widget test)
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() => mockPluginChannels(messenger));

  // ===============================================================================================
  group('1.10.0 P-1 AppConfirmationDialog on a phone with a notch (GP-1)', () {
    testWidgets('the card keeps 24 above its header and 20 below its buttons; it sits inside the safe area',
        (tester) async {
      notchPhone(tester);
      bool? answer;
      await openFrom(tester, (context) async {
        answer = await AppConfirmationDialog.show(
          context,
          title: 'Reset Node?',
          message: 'The board leaves the network.',
          confirmLabel: 'Reset',
          cancelLabel: 'Cancel',
        );
      });
      await tester.pumpAndSettle();

      final card = cardRect(tester);
      final header = tester.getRect(find.ancestor(of: find.text('Reset Node?'), matching: find.byType(Row)).first);
      final confirm = tester.getRect(find.widgetWithText(ElevatedButton, 'Reset'));
      // Keetronics 1.7.0+9 copy: 24 + 48 above the header and 20 + 34 below the buttons (SafeArea inside the card)
      expect(header.top - card.top, closeTo(24.0, 1.0), reason: 'no 48 dp notch band inside the card');
      expect(card.bottom - confirm.bottom, closeTo(20.0, 1.0), reason: 'no 34 dp navigation-bar band inside the card');
      expect(card.top, greaterThanOrEqualTo(48.0 + 24.0 - 0.5), reason: 'the card is inset from the safe area');
      expect(card.bottom, lessThanOrEqualTo(844.0 - 34.0 - 24.0 + 0.5));

      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(answer, isTrue, reason: 'Confirm still answers true');
    });
  });

  // ===============================================================================================
  group('1.10.0 P-2 FeedbackModalCard on a phone with a notch (GP-1)', () {
    testWidgets('the card keeps 24 above its icon and 20 below its button', (tester) async {
      notchPhone(tester);
      await openFrom(tester, (context) {
        FeedbackModalCard.show<void>(
          context,
          variant: FeedbackVariant.success,
          heading: 'Node Reset',
          message: 'The board left the network.',
          primaryButtonText: 'Ok',
        );
      });
      await tester.pumpAndSettle();

      final card = cardRect(tester);
      final icon = tester.getRect(find.byIcon(Icons.check_circle_rounded));
      final ok = tester.getRect(find.widgetWithText(ElevatedButton, 'Ok'));
      // the 72 dp icon circle starts 24 below the card's top; the 42 dp icon sits in its centre
      expect(icon.center.dy - card.top, closeTo(24.0 + 36.0, 1.0), reason: 'no 48 dp notch band inside the card');
      expect(card.bottom - ok.bottom, closeTo(20.0, 1.0), reason: 'no 34 dp navigation-bar band inside the card');

      await tester.tap(find.text('Ok'));
      await tester.pumpAndSettle();
      expect(find.text('Node Reset'), findsNothing);
    });

    testWidgets('the countdown line sits on the card\'s top edge', (tester) async {
      notchPhone(tester);
      await openFrom(tester, (context) {
        FeedbackModalCard.show<void>(
          context,
          variant: FeedbackVariant.success,
          heading: 'Great!',
          message: 'Scene saved.',
          autoDismissDuration: const Duration(seconds: 3),
        );
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final card = cardRect(tester);
      final line = tester.getRect(find.byType(LinearProgressIndicator));
      expect(line.top, closeTo(card.top, 0.5), reason: 'the countdown line is not pushed down by the notch');

      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Great!'), findsNothing, reason: 'the timer closed it');
    });
  });

  // ===============================================================================================
  group('1.10.0 P-3 FeedbackModalCard closes once (GP-6)', () {
    late int dismissed;
    late int secondary;

    /// Home -> "Page B" -> the modal ("Great!", 2 s auto-dismiss), as the scene editor shows it.
    Future<void> openOverPageB(WidgetTester tester, {String? secondaryText}) async {
      dismissed = 0;
      secondary = 0;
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
                              secondaryButtonText: secondaryText,
                              autoDismissDuration: const Duration(seconds: 2),
                              onDismiss: () => dismissed++,
                              onSecondaryPressed: () => secondary++,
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
      await tester.pump(); // the card is built: its timer starts
      await tester.pump(const Duration(milliseconds: 1900)); // 100 ms before the timer
      expect(find.text('Great!'), findsOneWidget);
    }

    testWidgets('Ok 100 ms before the timer: the page under the card stays, onDismiss runs once', (tester) async {
      await openOverPageB(tester);
      await tester.tap(find.text('Ok'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the timer's moment passes during the exit animation
      await tester.pumpAndSettle();
      expect(find.text('Great!'), findsNothing);
      expect(find.text('Page B'), findsOneWidget, reason: 'the late timer popped the page under the card');
      expect(dismissed, 1);
    });

    testWidgets('the barrier 100 ms before the timer: the page stays; onDismiss does not run (as before)',
        (tester) async {
      await openOverPageB(tester);
      await tester.tapAt(const Offset(4, 4)); // the barrier
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Great!'), findsNothing);
      expect(find.text('Page B'), findsOneWidget, reason: 'the late timer popped the page under the card');
      expect(dismissed, 0, reason: 'a barrier tap runs neither callback (BASE behaviour)');
    });

    testWidgets('the secondary button tapped twice closes the card once', (tester) async {
      await openOverPageB(tester, secondaryText: 'Later');
      final later = find.text('Later');
      await tester.tap(later);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(later, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Page B'), findsOneWidget);
      expect(secondary, 1);
      expect(dismissed, 0);
    });

    testWidgets('a page pushed over the card before its timer: the timer does not pop that page', (tester) async {
      await openOverPageB(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Page C'))));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the timer fires while Page C is on top
      await tester.pumpAndSettle();
      expect(find.text('Page C'), findsOneWidget, reason: 'the timer popped the page on top of the card');
      expect(dismissed, 1, reason: 'the timer still reports its dismissal once');
    });
  });

  // ===============================================================================================
  group('1.10.0 P-4 buttonsFitOnOneLine (GP-9 / K-m13)', () {
    testWidgets('two short labels fit a 294 dp row; a long one does not fit 200 dp', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        context = c;
        return const SizedBox();
      })));
      bool fits(String a, String b, double width) => PopupStyles.buttonsFitOnOneLine(
            context: context,
            label1: a,
            label2: b,
            style: PopupStyles.popupButtonStyle,
            availableWidth: width,
          );
      expect(fits('Cancel', 'Reset', 294), isTrue);
      expect(fits('Cancel', 'Release the corridor lock', 200), isFalse);
      // many layouts in a row (the painters are freed after each measurement)
      for (var i = 0; i < 200; i++) {
        expect(fits('Cancel', 'Save', 294), isTrue);
      }
    });
  });

  // ===============================================================================================
  group('1.10.0 P-5 the rename field saves on Done (GP-12)', () {
    testWidgets('Done returns the trimmed name; an empty name keeps the dialog open', (tester) async {
      String? result = 'unset';
      await openFrom(tester, (context) async {
        result = await AppTextInputDialog.show(
          context,
          title: 'Rename Switch Board',
          labelText: 'Display name',
          initialText: 'Living',
        );
      });
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '   ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget, reason: 'an empty name is not saved');
      expect(result, 'unset');

      await tester.enterText(find.byType(TextField), '  Lobby board  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(result, 'Lobby board');
    });
  });

  // ===============================================================================================
  group('1.10.0 P-6 the radar fits the phone with Keetronics\' fonts (GP-3 / K-M4)', () {
    const phones = [Size(393, 873), Size(360, 640), Size(320, 600)];
    const scales = [1.0, 1.2];

    void phone(WidgetTester tester, Size size, double scale) {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2.0;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }

    void onScreen(WidgetTester tester, Finder finder, Size size, String what) {
      final r = tester.getRect(finder);
      expect(r.top, greaterThanOrEqualTo(-0.5), reason: '$what above the screen');
      expect(r.bottom, lessThanOrEqualTo(size.height + 0.5), reason: '$what below the screen (${r.bottom})');
      expect(hittable(tester, finder), isTrue, reason: '$what cannot be tapped');
    }

    Future<void> leave(WidgetTester tester, ControllerHarness h) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      h.c.dispose();
      await tester.pump();
    }

    for (final size in phones) {
      for (final scale in scales) {
        final at = '${size.width.toInt()}x${size.height.toInt()} @$scale';

        testWidgets('$at with the Bluetooth banner: no overflow, the banner and its Retry on the screen, the radar '
            'shown; it scans once Bluetooth is ready', (tester) async {
          phone(tester, size, scale);
          final h = ControllerHarness();
          h.c.networkLoaded = true;
          h.ble.add(BleStatus.unauthorized);
          await tester.pumpWidget(app(h.c, const BleScanProvisionScreen(roomId: 'room_favorites')));
          await tester.pump(); // the post-frame start
          await tester.pump(const Duration(seconds: 4)); // the scan's Bluetooth wait runs out
          expect(tester.takeException(), isNull, reason: 'the page overflows at $at');

          final banner = find.byKey(const ValueKey('ble_status_banner'));
          expect(banner, findsOneWidget);
          expect(find.textContaining('Nearby devices'), findsWidgets);
          final retry = find.descendant(
            of: find.ancestor(of: banner, matching: find.byType(Row)).first,
            matching: find.text('Retry'),
          );
          await tester.ensureVisible(retry);
          await tester.pump();
          onScreen(tester, retry, size, 'the banner\'s Retry');
          final radar = tester.getRect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is RadarPainter));
          expect(radar.top, lessThan(size.height * 0.75), reason: 'the radar keeps its place on the page');

          h.ble.add(BleStatus.ready);
          await tester.pump(const Duration(milliseconds: 100));
          expect(banner, findsNothing);
          expect(h.c.isScanningUnprovisioned, isTrue);
          expect(tester.takeException(), isNull);
          await leave(tester, h);
        });

        // 1.10.0 (review R-3): checked WITHOUT a scripted scroll - except 320x600 @1.2, where the button is reached by
        // scrolling the radar's bottom box (D9 allows a scroll there) and the title says so
        final scrollNeeded = size.width == 320 && scale == 1.2;
        testWidgets('$at after a failed add: no overflow; "Scan again" '
            '${scrollNeeded ? 'on the screen after scrolling the bottom box' : 'on the screen without scrolling'}, '
            'tappable, and it scans', (tester) async {
          phone(tester, size, scale);
          final h = ControllerHarness();
          h.c.networkLoaded = true;
          h.ble.add(BleStatus.ready);
          await tester.pumpWidget(app(h.c, const BleScanProvisionScreen(roomId: 'room_favorites')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 10));
          expect(h.c.isScanningUnprovisioned, isTrue);

          h.scan!.add(newBoard(withData: false)); // listed, but its device UUID never came: the add fails
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          final board = find.text('KIPL-2M-D4E5F6');
          await tester.ensureVisible(board);
          await tester.pump();
          await tester.tap(board);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Provisioning Failed'), findsOneWidget);
          await tester.tap(find.text('OK'));
          await tester.pump(const Duration(seconds: 1));
          expect(tester.takeException(), isNull, reason: 'the page overflows at $at');
          expect(find.textContaining('Failed to provision'), findsOneWidget, reason: 'the header names the failure');

          final again = find.text('Scan again');
          expect(find.byKey(const ValueKey('scan_again')), findsOneWidget);
          if (scrollNeeded) {
            await tester.ensureVisible(again);
            await tester.pump();
          }
          onScreen(tester, again, size, '"Scan again"');
          await tester.tap(again);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 10));
          expect(h.c.isScanningUnprovisioned, isTrue, reason: '"Scan again" starts the scan');
          expect(h.newBoardScans, 2);
          expect(tester.takeException(), isNull);
          await leave(tester, h);
        });
      }
    }

    testWidgets('393x873 @1.0, failure: the header, the radar and the bottom box do not overlap; "Scan again" '
        'is shown without scrolling', (tester) async {
      phone(tester, const Size(393, 873), 1.0);
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await tester.pumpWidget(app(h.c, const BleScanProvisionScreen(roomId: 'room_favorites')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      h.scan!.add(newBoard(withData: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('KIPL-2M-D4E5F6'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('OK'));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);

      final header = tester.getRect(find.byKey(const ValueKey('radar-header')));
      final bottom = tester.getRect(find.byKey(const ValueKey('radar-bottom')));
      expect(header.bottom, lessThanOrEqualTo(bottom.top), reason: 'the header and the bottom box overlap');
      expect(bottom.bottom, closeTo(873.0, 0.5), reason: 'the bottom box ends at the page\'s bottom');
      onScreen(tester, find.text('Scan again'), const Size(393, 873), '"Scan again" (no scrolling)');
      await leave(tester, h);
    });
  });

  // ===============================================================================================
  group("1.10.0 P-7 AddBoardScreen with Keetronics' fonts (K-M4: the same check)", () {
    late ScanningTestController c;

    setUp(() async {
      await openMemoryBoxes();
      c = ScanningTestController();
      await c.initHive();
    });

    tearDown(() => c.dispose());

    for (final size in const [Size(393, 873), Size(360, 640), Size(320, 600)]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()} @1.2, a scan problem and no board: no overflow; '
          '"Scan Again" on the screen and tappable', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2.0;
        tester.platformDispatcher.textScaleFactorTestValue = 1.2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        c.fakeScanningUnprovisioned = false;
        c.fakeScanProblem = 'Bluetooth permission "Nearby devices" is not allowed for Lumflux - allow it in the '
            'app settings, then tap Retry.';
        await tester.pumpWidget(MultiProvider(
          providers: [ChangeNotifierProvider<MeshController>.value(value: c)],
          child: MaterialApp(theme: AppTheme.theme, home: const AddBoardScreen(roomId: 'room_1')),
        ));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull, reason: 'the Add Board screen overflows');
        expect(find.byKey(const ValueKey('scan_problem')), findsOneWidget);
        final again = find.text('Scan Again');
        await tester.ensureVisible(again);
        await tester.pump();
        final r = tester.getRect(again);
        expect(r.bottom, lessThanOrEqualTo(size.height + 0.5));
        expect(hittable(tester, again), isTrue);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}
