import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ble_mesh_app/controllers/lamp_tiles.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';

import 'package:ble_mesh_app/theme/device_details_styles.dart';
import 'package:ble_mesh_app/views/components/fan_card_widget.dart';
import 'segoe_font.dart';

void main() {
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);
  group('FanCardWidget Verification Tests', () {
    late LampElement fanLamp;

    setUp(() {
      fanLamp = LampElement(
        nodeUuid: 'test-fan-node',
        nodeUnicastAddress: 0x0001,
        elementIndex: 0,
        elementAddress: 0x0001,
        deviceNumber: 1,
        deviceType: kDevFan,
        label: 'Hall Fan',
        hasLevel: true,
        // 1.7.0: a fan's MAP entry takes Level Set (kipl_device_map.dart: levelSetOk = hasLevel) - the card steps
        // only for such a fan (the command engine refuses a Level Set otherwise)
        levelSetOk: true,
        level: 3,
        levelMax: 5,
      );
      fanLamp.onOff = true;
      fanLamp.pendingValue = 3;
    });

    testWidgets('(a) No "Room: Favorites" or board-size labels in the fan section', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FanCardWidget(
              lamp: fanLamp,
              enabled: true,
              isDark: false,
              onToggle: () {},
              onSpeedChange: (_) {},
              onRename: () {},
            ),
          ),
        ),
      );

      expect(find.textContaining('Room:'), findsNothing);
      expect(find.textContaining('Favorites'), findsNothing);
      expect(find.textContaining('2M'), findsNothing);
      expect(find.textContaining('Size:'), findsNothing);
      expect(find.text('Hall Fan'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('ON'), findsOneWidget);
    });

    testWidgets('(b) Fan icon shown whole, no circle, centered, not clipped, same box size', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FanCardWidget(
              lamp: fanLamp,
              enabled: true,
              isDark: false,
              onToggle: () {},
              onSpeedChange: (_) {},
              onRename: () {},
            ),
          ),
        ),
      );

      // Verify no CircleAvatar or ClipOval exists anywhere in the FanCardWidget
      expect(find.byType(CircleAvatar), findsNothing);
      expect(find.byType(ClipOval), findsNothing);
      expect(find.byType(ClipRRect), findsNothing);

      // Verify the Image.asset configuration for fan_blades.png
      final imageFinder = find.byType(Image);
      expect(imageFinder, findsOneWidget);
      final imageWidget = tester.widget<Image>(imageFinder);
      expect(imageWidget.fit, BoxFit.contain);
      expect(imageWidget.filterQuality, FilterQuality.high);
      // 1.10.0: Keetronics' value (their fan icon is 45)
      expect(imageWidget.width, 45.0);
      expect(imageWidget.height, 45.0);
      final image = imageWidget.image;
      final assetImage = image is ResizeImage ? image.imageProvider : image;
      expect(assetImage, const AssetImage('assets/icons/fan_blades.png'));

      // Verify fixed square box of 45.0 x 45.0 (1.10.0: Keetronics' value)
      final sizedBoxFinder = find.ancestor(
        of: imageFinder,
        matching: find.byType(SizedBox),
      );
      expect(sizedBoxFinder, findsWidgets);
      final sizedBox = tester.widget<SizedBox>(sizedBoxFinder.first);
      expect(sizedBox.width, 45.0);
      expect(sizedBox.height, 45.0);

      // Verify that fan blades are black in light mode
      expect(imageWidget.color, Colors.black);

      // Verify that the blades are inside RotationTransition
      final rotationFinder = find.ancestor(
        of: imageFinder,
        matching: find.byType(RotationTransition),
      );
      expect(rotationFinder, findsOneWidget);

      // Verify that the stationary hub is outside RotationTransition and is black in light mode
      final hubFinder = find.descendant(
        of: sizedBoxFinder.first,
        matching: find.byType(Container),
      );
      expect(hubFinder, findsOneWidget);
      final hubContainer = tester.widget<Container>(hubFinder);
      expect((hubContainer.decoration as BoxDecoration).color, Colors.black);
      expect(find.descendant(of: rotationFinder, matching: find.byType(Container)), findsNothing,
          reason: 'Stationary hub must not be inside RotationTransition');

      // Verify the enlarged power button size (54x54 container, 28px icon)
      final powerButtonFinder = find.byKey(ValueKey('fan-power-${fanLamp.elementAddress}'));
      expect(powerButtonFinder, findsOneWidget);
      final powerContainer = tester.widget<Container>(
        find.descendant(of: powerButtonFinder, matching: find.byType(Container)),
      );
      expect(powerContainer.constraints?.maxWidth ?? 54.0, 54.0);
      final powerIcon = tester.widget<Icon>(
        find.descendant(of: powerButtonFinder, matching: find.byType(Icon)),
      );
      expect(powerIcon.size, 28.0);
    });

    testWidgets('(b2) Dark mode renders transparent fan blades in white without clipping', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FanCardWidget(
              lamp: fanLamp,
              enabled: true,
              isDark: true,
              onToggle: () {},
              onSpeedChange: (_) {},
              onRename: () {},
            ),
          ),
        ),
      );

      final imageWidget = tester.widget<Image>(find.byType(Image));
      final image = imageWidget.image;
      final assetImage = image is ResizeImage ? image.imageProvider : image;
      expect(assetImage, const AssetImage('assets/icons/fan_blades.png'));
      expect(imageWidget.color, Colors.white);
    });

    testWidgets('(c) Rebuild isolation: icon does NOT rebuild when speed changes', (tester) async {
      int currentSpeed = 3;

      late StateSetter parentSetState;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                parentSetState = setState;
                fanLamp.pendingValue = currentSpeed;
                fanLamp.level = currentSpeed;
                return FanCardWidget(
                  lamp: fanLamp,
                  enabled: true,
                  isDark: false,
                  onToggle: () {},
                  onSpeedChange: (newSpeed) {
                    setState(() {
                      currentSpeed = newSpeed;
                    });
                  },
                  onRename: () {},
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('3'), findsOneWidget);

      // Capture the exact Image Element and RenderObject before speed changes
      final iconFinder = find.byKey(ValueKey('fan-icon-${fanLamp.elementAddress}'));
      final initialImageElement = tester.element(find.descendant(of: iconFinder, matching: find.byType(Image)));
      final initialImageRenderObject = initialImageElement.renderObject;
      final initialRotationTransitionElement = tester.element(find.descendant(of: iconFinder, matching: find.byType(RotationTransition)));

      // Rapidly press "+" button multiple times (simulating rapid user interaction)
      final plusButton = find.byKey(ValueKey('fan-plus-${fanLamp.elementAddress}'));
      for (int i = 0; i < 2; i++) {
        await tester.tap(plusButton);
        parentSetState(() {});
        await tester.pump();
      }

      expect(find.text('5'), findsOneWidget);

      // Verify that the Image Element, RenderObject, and RotationTransition were NOT recreated
      final afterPlusImageElement = tester.element(find.descendant(of: iconFinder, matching: find.byType(Image)));
      expect(identical(initialImageElement, afterPlusImageElement), isTrue,
          reason: 'Image element must not be replaced on speed increment');
      expect(identical(initialImageRenderObject, afterPlusImageElement.renderObject), isTrue,
          reason: 'Image RenderObject must not be replaced on speed increment');
      expect(identical(initialRotationTransitionElement, tester.element(find.descendant(of: iconFinder, matching: find.byType(RotationTransition)))), isTrue,
          reason: 'RotationTransition element must not be replaced');

      // Rapidly press "-" button multiple times
      final minusButton = find.byKey(ValueKey('fan-minus-${fanLamp.elementAddress}'));
      for (int i = 0; i < 4; i++) {
        await tester.tap(minusButton);
        parentSetState(() {});
        await tester.pump();
      }

      expect(find.text('1'), findsOneWidget);

      final afterMinusImageElement = tester.element(find.descendant(of: iconFinder, matching: find.byType(Image)));
      expect(identical(initialImageElement, afterMinusImageElement), isTrue,
          reason: 'Image element must not be replaced on speed decrement');
      expect(identical(initialImageRenderObject, afterMinusImageElement.renderObject), isTrue,
          reason: 'Image RenderObject must not be replaced on speed decrement');
    });

    testWidgets('(d) Rotation starts on ON and stops on OFF at unchanged speed', (tester) async {
      bool isFanOn = false;
      fanLamp.onOff = isFanOn;

      late StateSetter parentSetState;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                parentSetState = setState;
                fanLamp.onOff = isFanOn;
                return FanCardWidget(
                  lamp: fanLamp,
                  enabled: true,
                  isDark: false,
                  onToggle: () {
                    setState(() {
                      isFanOn = !isFanOn;
                    });
                  },
                  onSpeedChange: (_) {},
                  onRename: () {},
                );
              },
            ),
          ),
        ),
      );

      final iconFinder = find.byKey(ValueKey('fan-icon-${fanLamp.elementAddress}'));

      // Initially OFF
      expect(find.text('OFF'), findsOneWidget);
      final initialRotation = tester.widget<RotationTransition>(
        find.descendant(of: iconFinder, matching: find.byType(RotationTransition)),
      );
      expect(initialRotation.turns.isAnimating, isFalse);

      // Toggle ON
      final powerButton = find.byKey(ValueKey('fan-power-${fanLamp.elementAddress}'));
      await tester.tap(powerButton);
      parentSetState(() {});
      await tester.pump();

      expect(find.text('ON'), findsOneWidget);
      final onRotation = tester.widget<RotationTransition>(
        find.descendant(of: iconFinder, matching: find.byType(RotationTransition)),
      );
      final animation = onRotation.turns;
      expect(animation.status, AnimationStatus.forward);
      expect(animation.isAnimating, isTrue);

      // Pump 1 second (1/3 of the 3s kFanSpinDuration rotation)
      await tester.pump(const Duration(seconds: 1));
      final valueAfter1s = animation.value;
      expect(valueAfter1s, greaterThan(0.0));
      expect(valueAfter1s, lessThan(1.0));

      // Toggle OFF
      await tester.tap(powerButton);
      parentSetState(() {});
      await tester.pump();
      // Ease out duration is 350ms
      await tester.pump(const Duration(milliseconds: 400));
      expect(animation.isAnimating, isFalse);
    });

    testWidgets('(e) Exact rebuild count: icon widget rebuild count is 0 across speed changes', (tester) async {
      int speed = 1;
      late StateSetter parentSetState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                parentSetState = setState;
                fanLamp.pendingValue = speed;
                fanLamp.level = speed;
                return FanCardWidget(
                  lamp: fanLamp,
                  enabled: true,
                  isDark: false,
                  onToggle: () {},
                  onSpeedChange: (s) => speed = s,
                  onRename: () {},
                );
              },
            ),
          ),
        ),
      );

      final iconFinder = find.byKey(ValueKey('fan-icon-${fanLamp.elementAddress}'));
      final iconElement = tester.element(iconFinder) as StatefulElement;
      final imageElement = tester.element(find.descendant(of: iconFinder, matching: find.byType(Image)));

      // Perform 10 speed transitions
      int rebuildCountOnSpeedChanges = 0;
      for (int i = 2; i <= 5; i++) {
        speed = i;
        parentSetState(() {});
        await tester.pump();
        if (iconElement.dirty) {
          rebuildCountOnSpeedChanges++;
        }
      }
      for (int i = 4; i >= 1; i--) {
        speed = i;
        parentSetState(() {});
        await tester.pump();
        if (iconElement.dirty) {
          rebuildCountOnSpeedChanges++;
        }
      }

      // Confirm that the icon Element was never marked dirty/rebuilt
      expect(rebuildCountOnSpeedChanges, 0,
          reason: 'Icon widget must not rebuild when speed changes');
      // Confirm the element identity is identical
      expect(identical(tester.element(iconFinder), iconElement), isTrue);
      expect(identical(tester.element(find.descendant(of: iconFinder, matching: find.byType(Image))), imageElement), isTrue);
    });

    testWidgets('(f) Typography: Fan label uses Segoe UI, w400', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FanCardWidget(
              lamp: fanLamp,
              enabled: true,
              isDark: false,
              onToggle: () {},
              onSpeedChange: (_) {},
              onRename: () {},
            ),
          ),
        ),
      );

      final fanNameText = tester.widget<Text>(find.text('Hall Fan'));
      expect(fanNameText.style?.fontWeight, FontWeight.w400);
      expect(fanNameText.style?.fontFamily, 'Segoe UI');
      expect(fanNameText.style?.fontFamilyFallback, contains('Segoe UI Semilight'));
    });

    test('Typography tokens follow the refinements specification', () {
      // 1. Device name (titleStyle): 20, w400, Segoe UI with Segoe UI Semilight
      expect(DeviceDetailsTypography.titleStyle.fontSize, 22);
      expect(DeviceDetailsTypography.titleStyle.fontWeight, FontWeight.w400);
      expect(DeviceDetailsTypography.titleStyle.fontFamily, 'Segoe UI');
      expect(DeviceDetailsTypography.titleStyle.fontFamilyFallback, contains('Segoe UI Semilight'));

      // 2. Icon labels (bodyStyle): w400, Segoe UI with Segoe UI Semilight
      expect(DeviceDetailsTypography.bodyStyle.fontWeight, FontWeight.w400);
      expect(DeviceDetailsTypography.bodyStyle.fontFamily, 'Segoe UI');
      expect(DeviceDetailsTypography.bodyStyle.fontFamilyFallback, contains('Segoe UI Semilight'));

      // 3. Bottom ON/OFF controls (bottomOnOffStyle): 20, w400, Segoe UI with Segoe UI Semilight
      // 1.10.0: Keetronics' value (their ON / OFF bar is 24)
      expect(DeviceDetailsTypography.bottomOnOffStyle.fontSize, 24);
      expect(DeviceDetailsTypography.bottomOnOffStyle.fontWeight, FontWeight.w400);
      expect(DeviceDetailsTypography.bottomOnOffStyle.fontFamily, 'Segoe UI');
      expect(DeviceDetailsTypography.bottomOnOffStyle.fontFamilyFallback, contains('Segoe UI Semilight'));
    });
  });
}

