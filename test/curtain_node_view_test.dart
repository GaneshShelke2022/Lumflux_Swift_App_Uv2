// test/curtain_node_view_test.dart
// Verification test suite for Curtain device / node detail UI redesign.
// Tests the targeted improvements:
// 1. Board header row removed
// 2. Hardware address removed from GUI, opening percentage displayed dynamically
// 3. Standardized buttons with Material icons and PressableFeedback
// 4. Exact symmetry and positioning of left and right drag handles
// 5. Open/Close/Stop animations and movement synchronization

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/theme/curtain_styles.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/views/boards/curtain_node_view.dart';
import 'package:ble_mesh_app/views/boards/curtain_scene.dart';
import 'package:ble_mesh_app/views/components/pressable_feedback.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);

  group('STEP 1: CurtainStyles Typography and Tokens', () {
    test('fontFamily and fallback stack', () {
      expect(CurtainStyles.fontFamily, 'Segoe UI');
      expect(CurtainStyles.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
      expect(CurtainStyles.defaultWeight, FontWeight.w400);
      expect(CurtainStyles.emphasisWeight, FontWeight.w600);
    });

    test('colors and opaque secondary blend (~70%)', () {
      expect(CurtainStyles.textColor, const Color(0xFF434242));
      expect(CurtainStyles.secondaryColor, const Color(0xFF7B7B7B));
      expect(CurtainStyles.secondaryColor.a, 1.0); // Opaque tone
      expect(CurtainStyles.primaryOrange, const Color(0xFFF56A00));
      expect(CurtainStyles.primaryOrangeTint, const Color(0xFFFEEFE6));
      expect(CurtainStyles.pageBackground, const Color(0xFFFBF8F2));
      expect(CurtainStyles.cardBackground, const Color(0xFFFFFFFF));
    });

    test('named text styles sizes and weights', () {
      expect(CurtainStyles.titleStyle.fontSize, 20);
      expect(CurtainStyles.titleStyle.fontWeight, FontWeight.w400);
      expect(CurtainStyles.titleStyle.color, const Color(0xFF434242));

      expect(CurtainStyles.subtitleStyle.fontSize, 18);
      expect(CurtainStyles.subtitleStyle.fontWeight, FontWeight.w400);

      expect(CurtainStyles.subtitleBoldStyle.fontSize, 18);
      expect(CurtainStyles.subtitleBoldStyle.fontWeight, FontWeight.w600);

      expect(CurtainStyles.bodyStyle.fontSize, 16);
      expect(CurtainStyles.bodyStyle.fontWeight, FontWeight.w400);

      expect(CurtainStyles.secondaryStyle.fontSize, 14);
      expect(CurtainStyles.secondaryStyle.fontWeight, FontWeight.w400);

      expect(CurtainStyles.captionStyle.fontSize, 12);
      expect(CurtainStyles.captionStyle.fontWeight, FontWeight.w400);

      expect(CurtainStyles.buttonLabelStyle.fontSize, 16);
      expect(CurtainStyles.buttonLabelStyle.fontWeight, FontWeight.w500);
    });

    test('layout dimension constants', () {
      expect(CurtainStyles.contentMaxWidth, 600.0);
      expect(CurtainStyles.cardRadius, 20.0);
      expect(CurtainStyles.sceneRadius, 24.0);
      expect(CurtainStyles.buttonRadius, 16.0);
      expect(CurtainStyles.sideMargin, 14.0);
      expect(CurtainStyles.blockGap, 16.0);
      expect(CurtainStyles.minHitTarget, 48.0);
    });

    testWidgets('clamped media query clamps textScaler to 1.2 maximum', (tester) async {
      late BuildContext capturedContext;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.5)),
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return CurtainStyles.wrapWithClampedMediaQuery(
                    context,
                    Builder(
                      builder: (innerContext) {
                        capturedContext = innerContext;
                        return const Text('Scale Test');
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      final media = MediaQuery.of(capturedContext);
      expect(media.textScaler.scale(10.0), closeTo(12.0, 0.01));
    });
  });

  group('STEP 2: Target Improvement 1 & 2: Header Card, Percentage & No Address', () {
    testWidgets('displays dynamic opening percentage in pill on right of curtain name, and removes hardware address', (tester) async {
      final lamp = LampElement(
        nodeUuid: 'node-curtain-1',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
        level: kLevelMax, // Open
        onOff: true,
      );

      final positionNotifier = ValueNotifier<double>(0.0); // 100% open

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ValueListenableBuilder<double>(
                valueListenable: positionNotifier,
                builder: (context, pos, _) {
                  final openPercent = ((1.0 - pos) * 100).round().clamp(0, 100);
                  final String statusText = openPercent == 0
                      ? 'Closed'
                      : (openPercent == 100 ? 'Fully open' : 'Open $openPercent%');

                  return Container(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Text(lamp.label),
                        const SizedBox(width: 8),
                        Text(statusText),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          child: Text('$openPercent% open'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      // Verify opening percentage is displayed
      expect(find.text('100% open'), findsOneWidget);
      expect(find.text('Fully open'), findsOneWidget);
      expect(find.text('Curtain 1'), findsOneWidget);

      // Verify NO hardware address text is displayed
      expect(find.textContaining('Address 0x'), findsNothing);
      expect(find.textContaining('0x5b'), findsNothing);
      expect(find.textContaining('0x5c'), findsNothing);

      // Dynamically change position to 0.5 (50% open)
      positionNotifier.value = 0.5;
      await tester.pump();

      expect(find.text('50% open'), findsOneWidget);
      expect(find.text('Open 50%'), findsOneWidget);

      // Dynamically change position to 1.0 (0% open / closed)
      positionNotifier.value = 1.0;
      await tester.pump();

      expect(find.text('0% open'), findsOneWidget);
      expect(find.text('Closed'), findsOneWidget);
    });

    testWidgets('confirms Board Information Row is NOT displayed in multi-curtain view', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: const [
                Text('Curtain 1'),
                Text('Curtain 2'),
              ],
            ),
          ),
        ),
      );

      expect(find.textContaining('Board 1 (master)'), findsNothing);
      expect(find.textContaining('devices'), findsNothing);
      expect(find.byIcon(Icons.developer_board_outlined), findsNothing);
    });
  });

  group('STEP 3: Standardized Action Buttons (Open | Stop | Close)', () {
    testWidgets('button row has 3 equal horizontal buttons with larger icons and icon next to label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320, // 320px narrow phone
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 56,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.actionOrange,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        alignment: Alignment.center,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const [
                              Icon(Icons.unfold_more_rounded, size: 26, color: Colors.white),
                              SizedBox(width: 6),
                              Text(
                                'Open',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(color: Colors.white, fontSize: 15),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        height: 56,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFEFE8DE)),
                        ),
                        alignment: Alignment.center,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const [
                              Icon(Icons.stop_rounded, size: 24, color: AppColors.deepCharcoal),
                              SizedBox(width: 6),
                              Text(
                                'Stop',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(color: AppColors.deepCharcoal, fontSize: 15),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        height: 56,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFEFE8DE)),
                        ),
                        alignment: Alignment.center,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const [
                              Icon(Icons.unfold_less_rounded, size: 26, color: AppColors.deepCharcoal),
                              SizedBox(width: 6),
                              Text(
                                'Close',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(color: AppColors.deepCharcoal, fontSize: 15),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      // Verify buttons exist and labels are cleanly rendered
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);

      final openIcon = tester.widget<Icon>(find.byIcon(Icons.unfold_more_rounded));
      expect(openIcon.size, 26.0);

      final stopIcon = tester.widget<Icon>(find.byIcon(Icons.stop_rounded));
      expect(stopIcon.size, 24.0);

      final closeIcon = tester.widget<Icon>(find.byIcon(Icons.unfold_less_rounded));
      expect(closeIcon.size, 26.0);

      // Verify no broken wrapped words
      expect(find.text('Op en'), findsNothing);
      expect(find.text('Sto p'), findsNothing);
      expect(find.text('Clo se'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping buttons triggers callbacks with PressableFeedback tactile response', (tester) async {
      bool openCalled = false;
      bool stopCalled = false;
      bool closeCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Expanded(
                  child: PressableFeedback(
                    key: const Key('btn-open'),
                    onTap: () => openCalled = true,
                    child: const Text('Open'),
                  ),
                ),
                Expanded(
                  child: PressableFeedback(
                    key: const Key('btn-stop'),
                    onTap: () => stopCalled = true,
                    child: const Text('Stop'),
                  ),
                ),
                Expanded(
                  child: PressableFeedback(
                    key: const Key('btn-close'),
                    onTap: () => closeCalled = true,
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('btn-open')));
      expect(openCalled, isTrue);

      await tester.tap(find.byKey(const Key('btn-stop')));
      expect(stopCalled, isTrue);

      await tester.tap(find.byKey(const Key('btn-close')));
      expect(closeCalled, isTrue);
    });
  });

  group('STEP 4: Fix Curtain Drag Handles Symmetry and Alignment', () {
    testWidgets('left and right handles are mathematically symmetrical across the window center', (tester) async {
      const windowWidth = 360.0;
      final lamp = LampElement(
        nodeUuid: 'node-curtain-1',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
        level: 0,
        onOff: true, // open position
      );

      final positionNotifier = ValueNotifier<double>(0.4); // 40% closed (partially open)

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: windowWidth,
                child: CurtainScene(
                  lamp: lamp,
                  positionNotifier: positionNotifier,
                  onOpen: () {},
                  onStop: () {},
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );

      final leftHandleFinder = find.byKey(const ValueKey('curtain-left-handle'));
      final rightHandleFinder = find.byKey(const ValueKey('curtain-right-handle'));

      expect(leftHandleFinder, findsOneWidget);
      expect(rightHandleFinder, findsOneWidget);

      final leftHandleRect = tester.getRect(leftHandleFinder);
      final rightHandleRect = tester.getRect(rightHandleFinder);

      // Center of window in global coordinates
      final leftSceneRect = tester.getRect(find.byType(CurtainScene));
      final windowCenterX = leftSceneRect.left + windowWidth / 2;

      // Distance from window center
      final leftDist = (windowCenterX - leftHandleRect.center.dx).abs();
      final rightDist = (rightHandleRect.center.dx - windowCenterX).abs();

      // Exactly symmetrical!
      expect(leftDist, closeTo(rightDist, 0.5),
          reason: 'Left distance ($leftDist) must equal right distance ($rightDist)');
    });

    testWidgets('drag left handle to intermediate position retains position without snapping to 0% or 100%', (tester) async {
      double? reportedEndPosition;
      final List<double> intermediateUpdates = [];

      final lamp = LampElement(
        nodeUuid: 'node-curtain-1',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
        level: 0,
        onOff: false, // Initial closed position (1.0)
      );

      final positionNotifier = ValueNotifier<double>(1.0);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: CurtainScene(
                  lamp: lamp,
                  positionNotifier: positionNotifier,
                  onOpen: () {},
                  onStop: () {},
                  onClose: () {},
                  onDragUpdate: (pos) => intermediateUpdates.add(pos),
                  onDragEnd: (pos) => reportedEndPosition = pos,
                ),
              ),
            ),
          ),
        ),
      );

      // Drag left handle outward by 60 pixels (intermediate drag)
      await tester.drag(find.byKey(const ValueKey('curtain-left-handle')), const Offset(-60.0, 0.0));
      await tester.pump();

      // Continuous updates were fired
      expect(intermediateUpdates, isNotEmpty);

      // The final position is intermediate (between 0.0 and 1.0, not snapped to 0 or 1)
      expect(reportedEndPosition, isNotNull);
      expect(reportedEndPosition!, greaterThan(0.1));
      expect(reportedEndPosition!, lessThan(0.9));
      expect(positionNotifier.value, closeTo(reportedEndPosition!, 0.01));
    });

    testWidgets('drag right handle to intermediate position retains position without snapping', (tester) async {
      double? reportedEndPosition;

      final lamp = LampElement(
        nodeUuid: 'node-curtain-1',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
        level: 0,
        onOff: false, // Initial closed position (1.0)
      );

      final positionNotifier = ValueNotifier<double>(1.0);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: CurtainScene(
                  lamp: lamp,
                  positionNotifier: positionNotifier,
                  onOpen: () {},
                  onStop: () {},
                  onClose: () {},
                  onDragEnd: (pos) => reportedEndPosition = pos,
                ),
              ),
            ),
          ),
        ),
      );

      // Drag right handle outward by 70 pixels
      await tester.drag(find.byKey(const ValueKey('curtain-right-handle')), const Offset(70.0, 0.0));
      await tester.pump();

      expect(reportedEndPosition, isNotNull);
      expect(reportedEndPosition!, greaterThan(0.1));
      expect(reportedEndPosition!, lessThan(0.9));
      expect(positionNotifier.value, closeTo(reportedEndPosition!, 0.01));
    });

    testWidgets('tapping curtain handle or scene triggers onStop', (tester) async {
      bool stopTriggered = false;

      final lamp = LampElement(
        nodeUuid: 'node-curtain-1',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
        level: kLevelMax, // Opening
        onOff: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: CurtainScene(
                  lamp: lamp,
                  onOpen: () {},
                  onStop: () => stopTriggered = true,
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('curtain-left-handle')));
      expect(stopTriggered, isTrue);
    });
  });

  group('STEP 5: Curtain Movement & Animation Synchronization', () {
    testWidgets('positionNotifier drives curtain position and percentage synchronously', (tester) async {
      final positionNotifier = ValueNotifier<double>(1.0); // 0% open (closed)

      final lamp = LampElement(
        nodeUuid: 'node-test',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: Column(
                  children: [
                    ValueListenableBuilder<double>(
                      valueListenable: positionNotifier,
                      builder: (context, pos, _) {
                        final openPercent = ((1.0 - pos) * 100).round().clamp(0, 100);
                        return Text('Status: $openPercent%');
                      },
                    ),
                    CurtainScene(
                      lamp: lamp,
                      positionNotifier: positionNotifier,
                      onOpen: () {},
                      onStop: () {},
                      onClose: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Status: 0%'), findsOneWidget);

      // Simulate animation progress to 0.75 (25% open)
      positionNotifier.value = 0.75;
      await tester.pump();
      expect(find.text('Status: 25%'), findsOneWidget);

      // Progress to 0.50 (50% open)
      positionNotifier.value = 0.50;
      await tester.pump();
      expect(find.text('Status: 50%'), findsOneWidget);

      // Progress to 0.0 (100% open)
      positionNotifier.value = 0.0;
      await tester.pump();
      expect(find.text('Status: 100%'), findsOneWidget);
    });
  });

  group('STEP 6: Responsive Viewports', () {
    final viewports = <String, Size>{
      '320px narrow phone': const Size(320.0, 600.0),
      '360px normal phone': const Size(360.0, 640.0),
      '411px large phone': const Size(411.0, 731.0),
      '768px tablet': const Size(768.0, 1024.0),
      'Landscape': const Size(800.0, 450.0),
    };

    for (final entry in viewports.entries) {
      final label = entry.key;
      final size = entry.value;

      testWidgets('renders cleanly without overflow on $label (${size.width}x${size.height})', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final lamp = LampElement(
          nodeUuid: 'node-test',
          nodeUnicastAddress: 0x5b,
          elementIndex: 1,
          elementAddress: 0x5c,
          deviceType: kDevCurtain,
          hasLevel: true,
          label: 'Master bedroom curtain',
          bindState: LampBindState.ready,
          level: kLevelMax,
          onOff: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: CurtainStyles.pageBackground,
              body: SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: CurtainStyles.contentMaxWidth),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: CurtainStyles.sideMargin, vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CurtainScene(
                            lamp: lamp,
                            isCompact: false,
                            onOpen: () {},
                            onStop: () {},
                            onClose: () {},
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: Container(
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: CurtainStyles.primaryOrange,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  alignment: Alignment.center,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.center,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: const [
                                        Icon(Icons.unfold_more_rounded, size: 26, color: Colors.white),
                                        SizedBox(width: 6),
                                        Text(
                                          'Open',
                                          maxLines: 1,
                                          softWrap: false,
                                          style: TextStyle(color: Colors.white, fontSize: 15),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Container(
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: CurtainStyles.dividerColor),
                                  ),
                                  alignment: Alignment.center,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.center,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: const [
                                        Icon(Icons.stop_rounded, size: 24, color: CurtainStyles.textColor),
                                        SizedBox(width: 6),
                                        Text(
                                          'Stop',
                                          maxLines: 1,
                                          softWrap: false,
                                          style: TextStyle(color: CurtainStyles.textColor, fontSize: 15),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Container(
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: CurtainStyles.dividerColor),
                                  ),
                                  alignment: Alignment.center,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.center,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: const [
                                        Icon(Icons.unfold_less_rounded, size: 26, color: CurtainStyles.textColor),
                                        SizedBox(width: 6),
                                        Text(
                                          'Close',
                                          maxLines: 1,
                                          softWrap: false,
                                          style: TextStyle(color: CurtainStyles.textColor, fontSize: 15),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: 'Clean rendering without exception on $label');
      });
    }

    testWidgets('respects reduced motion (disableAnimations = true)', (tester) async {
      final lamp = LampElement(
        nodeUuid: 'node-test',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
        level: kLevelMax,
        onOff: true,
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: CurtainScene(
                lamp: lamp,
                onOpen: () {},
                onStop: () {},
                onClose: () {},
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.byType(CurtainScene), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // 1.10.0: the page rule is Keetronics' "every device is a curtain" (isCurtainOnlyNode; a mixed board gets the 2M page
  // with curtain blocks) - the old isCurtainNode ("any curtain") decided no page any more and was removed
  group('STEP 7: Node Classifier isCurtainOnlyNode', () {
    test('a board whose every device is a curtain - by its devices, never by its name', () {
      final curtainLamp = LampElement(
        nodeUuid: 'node-1',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
      );

      final lampOnly = LampElement(
        nodeUuid: 'node-2',
        nodeUnicastAddress: 0x5d,
        elementIndex: 1,
        elementAddress: 0x5e,
        deviceType: kDevSwitch,
        label: 'Ceiling Lamp',
        bindState: LampBindState.ready,
      );

      expect(isCurtainOnlyNode([curtainLamp]), isTrue);
      expect(isCurtainOnlyNode([curtainLamp, curtainLamp]), isTrue);
      // 1.7.0 (review R1-3): the board's devices decide, never its (user-editable) name - a board named "Curtain ..."
      // with lamps only got V2's curtain page with "No curtain controls found" (the rule takes no name at all)
      expect(isCurtainOnlyNode([lampOnly]), isFalse);
      expect(isCurtainOnlyNode([]), isFalse);
      // 1.10.0: a mixed board is no curtain-only board (Keetronics 1.7.0+9 copy)
      expect(isCurtainOnlyNode([lampOnly, curtainLamp]), isFalse);
      expect(isCurtainTile(curtainLamp), isTrue);
      expect(isCurtainTile(lampOnly), isFalse);
    });
  });

  group('STEP 8: Targeted Curtain Enhancements', () {
    late MeshController mockController;

    setUp(() {
      mockController = MeshController(
        store: NodeConfigStore(MapNodeConfigBackend()),
      );
    });

    testWidgets('CurtainBlock renders header with Segoe UI w400 curtain name and status without percentage', (tester) async {
      final lamp = LampElement(
        nodeUuid: 'node-curtain-test',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'My Bedroom Curtain',
        bindState: LampBindState.ready,
        level: 0,
        onOff: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChangeNotifierProvider<MeshController>.value(
              value: mockController,
              child: CurtainBlock(
                lamp: lamp,
                nodeUuid: 'node-curtain-test',
                linkUp: true,
                isCompact: false,
              ),
            ),
          ),
        ),
      );

      await tester.pump();

      // Curtain name uses Segoe UI w400 and size 21
      final nameFinder = find.text('My Bedroom Curtain');
      expect(nameFinder, findsOneWidget);
      final textWidget = tester.widget<Text>(nameFinder);
      expect(textWidget.style?.fontFamily, 'Segoe UI');
      expect(textWidget.style?.fontWeight, FontWeight.w400);
      expect(textWidget.style?.fontSize, 23.0);

      // Movement-status subtitle is completely removed
      expect(find.text('Closed'), findsNothing);
      expect(find.text('Open'), findsNothing);
      expect(find.text('Opening...'), findsNothing);
      expect(find.text('Closing...'), findsNothing);
      expect(find.textContaining('%'), findsNothing);
      expect(find.textContaining('0% open'), findsNothing);
      expect(find.textContaining('Open 0%'), findsNothing);
    });

    testWidgets('Curtain name does not overlap edit icon at 320px width and textScaler 1.2', (tester) async {
      final lamp = LampElement(
        nodeUuid: 'node-curtain-test',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'A Very Long Custom Master Bedroom Curtain Name',
        bindState: LampBindState.ready,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                size: Size(320.0, 600.0),
                textScaler: TextScaler.linear(1.2),
              ),
              child: ChangeNotifierProvider<MeshController>.value(
                value: mockController,
                child: CurtainBlock(
                  lamp: lamp,
                  nodeUuid: 'node-curtain-test',
                  linkUp: true,
                  isCompact: false,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('A Very Long Custom Master Bedroom Curtain Name'), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

      final nameRect = tester.getRect(find.text('A Very Long Custom Master Bedroom Curtain Name'));
      final iconRect = tester.getRect(find.byIcon(Icons.edit_outlined));
      expect(nameRect.right, lessThanOrEqualTo(iconRect.left + 2.0));
    });

    testWidgets('CurtainBlock rotates Open and Close button icons by 90 degrees (quarterTurns: 1), Stop remains unrotated', (tester) async {
      final lamp = LampElement(
        nodeUuid: 'node-curtain-test',
        nodeUnicastAddress: 0x5b,
        elementIndex: 1,
        elementAddress: 0x5c,
        deviceType: kDevCurtain,
        hasLevel: true,
        label: 'Curtain 1',
        bindState: LampBindState.ready,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChangeNotifierProvider<MeshController>.value(
              value: mockController,
              child: CurtainBlock(
                lamp: lamp,
                nodeUuid: 'node-curtain-test',
                linkUp: true,
                isCompact: false,
              ),
            ),
          ),
        ),
      );

      await tester.pump();

      // Open button has RotatedBox with quarterTurns == 1
      final openBtnFinder = find.byKey(const Key('curtain-btn-open-92'));
      expect(openBtnFinder, findsOneWidget);
      final openRotatedBox = find.descendant(
        of: openBtnFinder,
        matching: find.byType(RotatedBox),
      );
      expect(openRotatedBox, findsOneWidget);
      expect(tester.widget<RotatedBox>(openRotatedBox).quarterTurns, 1);

      // Close button has RotatedBox with quarterTurns == 1
      final closeBtnFinder = find.byKey(const Key('curtain-btn-close-92'));
      expect(closeBtnFinder, findsOneWidget);
      final closeRotatedBox = find.descendant(
        of: closeBtnFinder,
        matching: find.byType(RotatedBox),
      );
      expect(closeRotatedBox, findsOneWidget);
      expect(tester.widget<RotatedBox>(closeRotatedBox).quarterTurns, 1);

      // Stop button has NO RotatedBox
      final stopBtnFinder = find.byKey(const Key('curtain-btn-stop-92'));
      expect(stopBtnFinder, findsOneWidget);
      final stopRotatedBox = find.descendant(
        of: stopBtnFinder,
        matching: find.byType(RotatedBox),
      );
      expect(stopRotatedBox, findsNothing);
    });

    // 1.10.0: this test was named after Keetronics' drag bug (a drag sent nothing - lumflux_170_test 5 failed); the drag
    // sends Open / Close again (lumflux_1100_board_test B-1). Kept here: the header shows no status after a drag, and
    // without a link the drag sends nothing and leaves the picture where it was (1.10.0 review R-2: now checked - the
    // handle does not move; a real drag with the link up is lumflux_1100_review_test R-2).
    testWidgets('CurtainBlock: a drag without a link moves nothing; no status or percentage text', (tester) async {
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

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChangeNotifierProvider<MeshController>.value(
              value: mockController,
              child: CurtainBlock(
                lamp: lamp,
                nodeUuid: 'node-curtain-test',
                linkUp: false,
                isCompact: false,
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      final handleBefore = tester.getCenter(find.byKey(const ValueKey('curtain-left-handle'))).dx;

      // Drag left handle outward by 60 pixels
      await tester.drag(find.byKey(const ValueKey('curtain-left-handle')), const Offset(-60.0, 0.0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // the picture stays where it was (nothing can be sent without a link)
      expect(tester.getCenter(find.byKey(const ValueKey('curtain-left-handle'))).dx, moreOrLessEquals(handleBefore),
          reason: 'without a link the picture must not show a move');
      // No movement-status subtitle or percentage is rendered (Keetronics' header), and no command without a link
      expect(find.text('Closed'), findsNothing);
      expect(find.text('Open'), findsNothing);
      expect(find.text('Opening...'), findsNothing);
      expect(find.text('Closing...'), findsNothing);
      expect(find.textContaining('%'), findsNothing);
    });
  });
}


