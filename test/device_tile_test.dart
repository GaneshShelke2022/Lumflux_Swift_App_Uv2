// device_tile_test.dart - Lumflux Swift 1.1.0 (V0.6.0, MA-5): the controls of one tile (design 4.4
// "Controls per device type") and the health banner (4.8), as widgets. No plugin and no controller:
// the widgets only report what the user did.

import 'package:ble_mesh_app/controllers/lamp_tiles.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:ble_mesh_app/views/components/device_tile.dart';
import 'package:ble_mesh_app/views/components/node_health_banner.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

LampElement tile({
  int type = kDevSwitch,
  int number = 1,
  bool level = false,
  bool onOk = true,
  int lo = 0,
  int hi = 1,
  bool? on,
  int? levelValue,
  LampBindState bind = LampBindState.ready,
}) =>
    LampElement(
      nodeUuid: 'a',
      nodeUnicastAddress: 0x10,
      elementIndex: 1,
      elementAddress: 0x11,
      deviceType: type,
      deviceNumber: number,
      label: defaultLabel(type, number),
      hasLevel: level,
      levelSetOk: level,
      onOffOnOk: onOk,
      levelMin: lo,
      levelMax: hi,
      onOff: on,
      level: levelValue,
      bindState: bind,
    );

Future<void> pump(WidgetTester tester, Widget child) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))));

void main() {
  group('DeviceTile', () {
    testWidgets('lamp: a switch that reports the new state; no slider, no curtain buttons', (tester) async {
      final toggles = <bool>[];
      await pump(tester, DeviceTile(lamp: tile(on: false), onToggle: toggles.add, onValue: (_) {}));
      expect(find.text('Lamp 1'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.byKey(const Key('tile-slider-17')), findsNothing);
      expect(find.byKey(const Key('tile-curtain-open-17')), findsNothing);
      await tester.tap(find.byKey(const Key('tile-switch-17')));
      expect(toggles, [true]);
    });

    testWidgets('no link: the switch is shown but disabled', (tester) async {
      final toggles = <bool>[];
      await pump(tester, DeviceTile(lamp: tile(on: true), enabled: false, onToggle: toggles.add));
      final sw = tester.widget<Switch>(find.byKey(const Key('tile-switch-17')));
      expect(sw.value, isTrue);
      expect(sw.onChanged, isNull);
      await tester.tap(find.byKey(const Key('tile-switch-17')));
      expect(toggles, isEmpty);
    });

    testWidgets('binding: a spinner instead of the switch; failed: an error icon', (tester) async {
      await pump(tester, DeviceTile(lamp: tile(bind: LampBindState.binding), onToggle: (_) {}));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Setting up...'), findsOneWidget);
      await pump(tester, DeviceTile(lamp: tile(bind: LampBindState.failed), onToggle: (_) {}));
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Not set up yet'), findsOneWidget);
    });

    testWidgets('fan: switch + slider 0..4, sent on release only', (tester) async {
      final values = <int>[];
      final fan = tile(type: kDevFan, level: true, hi: 4, on: true, levelValue: levelForDevice(kDevFan, 0, 4, 1));
      await pump(tester, DeviceTile(lamp: fan, onToggle: (_) {}, onValue: values.add));
      expect(find.byType(Switch), findsOneWidget);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect((slider.min, slider.max, slider.divisions, slider.value), (0.0, 4.0, 4, 1.0));
      await tester.drag(find.byType(Slider), const Offset(600, 0));
      await tester.pumpAndSettle();
      expect(values, [4], reason: 'one value, at the end of the drag');
    });

    testWidgets('thermostat: slider 16..32', (tester) async {
      final values = <int>[];
      final t = tile(type: kDevThermostat, level: true, lo: 16, hi: 32, on: true, levelValue: levelForDevice(kDevThermostat, 16, 32, 22));
      await pump(tester, DeviceTile(lamp: t, onToggle: (_) {}, onValue: values.add));
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect((slider.min, slider.max, slider.divisions, slider.value), (16.0, 32.0, 16, 22.0));
      await tester.drag(find.byType(Slider), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(values, [16]);
    });

    testWidgets('curtain: Open / Stop / Close -> 1 / 0 / 2 (C-7), no switch', (tester) async {
      final values = <int>[];
      final curtain = tile(type: kDevCurtain, level: true, lo: kCurtainStop, hi: kCurtainClose, levelValue: 0);
      await pump(tester, DeviceTile(lamp: curtain, onToggle: (_) {}, onValue: values.add));
      expect(find.byType(Switch), findsNothing);
      await tester.tap(find.byKey(const Key('tile-curtain-open-17')));
      await tester.tap(find.byKey(const Key('tile-curtain-stop-17')));
      await tester.tap(find.byKey(const Key('tile-curtain-close-17')));
      expect(values, [kCurtainOpen, kCurtainStop, kCurtainClose]);
    });

    testWidgets('lone value: the switch only turns it off ("use the slider")', (tester) async {
      final toggles = <bool>[];
      final off = tile(type: kDevFan, level: true, hi: 4, onOk: false, on: false);
      await pump(tester, DeviceTile(lamp: off, onToggle: toggles.add, onValue: (_) {}));
      expect(find.text('This switch only turns it off: use the slider.'), findsOneWidget);
      expect(tester.widget<Switch>(find.byKey(const Key('tile-switch-17'))).onChanged, isNull);
      final on = tile(type: kDevFan, level: true, hi: 4, onOk: false, on: true, levelValue: levelForDevice(kDevFan, 0, 4, 3));
      await pump(tester, DeviceTile(lamp: on, onToggle: toggles.add, onValue: (_) {}));
      await tester.tap(find.byKey(const Key('tile-switch-17')));
      expect(toggles, [false]);
    });

    testWidgets('rename: the edit icon calls back', (tester) async {
      var renamed = 0;
      await pump(tester, DeviceTile(lamp: tile(), onToggle: (_) {}, onRename: () => renamed++));
      await tester.tap(find.byIcon(Icons.edit_outlined));
      expect(renamed, 1);
    });
  });

  group('NodeHealthBanner', () {
    testWidgets('stale: text and Re-add', (tester) async {
      var pressed = 0;
      await pump(tester, NodeHealthBanner(banner: nodeBanner(NodeHealth.stale)!, onAction: () => pressed++));
      expect(find.text("This panel's program changed its device list. Re-add it to update the switches."), findsOneWidget);
      await tester.tap(find.text('Re-add'));
      expect(pressed, 1);
    });

    testWidgets('incomplete: Finish setup, disabled while busy', (tester) async {
      var pressed = 0;
      await pump(
          tester,
          NodeHealthBanner(
              banner: nodeBanner(NodeHealth.incomplete, stepsDone: 9, stepsTotal: 14)!,
              busy: true,
              onAction: () => pressed++));
      expect(find.text('Setup not finished (9 of 14).'), findsOneWidget);
      await tester.tap(find.text('Finish setup'));
      expect(pressed, 0);
    });

    testWidgets('information banner: no button', (tester) async {
      await pump(tester, NodeHealthBanner(banner: nodeBanner(NodeHealth.foreignPublication)!, onAction: () {}));
      expect(find.byType(TextButton), findsNothing);
    });
  });
}
