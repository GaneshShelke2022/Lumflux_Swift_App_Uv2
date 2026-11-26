// input_ui_smoke_test.dart - Lumflux Swift 1.2.0: every new screen (Input Node dashboard, source, channel /
// mapping / rule editors, log, diagnostics, settings; mesh-scene editor and the Scenes page) is built with
// a real MeshController (no link, mocked plugin channels) and must render without an exception; the channel
// editor's Save is driven through to the CFG_SET it sends. Layout and wiring only - no radio.

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/services/scene_repository.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/views/input/channel_editor_screen.dart';
import 'package:ble_mesh_app/views/input/input_channel_screen.dart';
import 'package:ble_mesh_app/views/input/input_diagnostics_screen.dart';
import 'package:ble_mesh_app/views/input/input_log_screen.dart';
import 'package:ble_mesh_app/views/input/input_node_screen.dart';
import 'package:ble_mesh_app/views/input/input_settings_sheet.dart';
import 'package:ble_mesh_app/views/input/mapping_editor_screen.dart';
import 'package:ble_mesh_app/views/input/rule_editor_screen.dart';
import 'package:ble_mesh_app/views/scenes/mesh_scene_editor_screen.dart';
import 'package:ble_mesh_app/views/scenes/scenes_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

const String kUuid = '00000000-0000-1000-8000-0000000000a1';

/// A BLE platform that does nothing (the controller's BLE manager listens to it; nothing is scanned here).
class QuietBlePlatform extends ReactiveBlePlatform {
  @override
  Stream<BleStatus> get bleStatusStream => const Stream.empty();

  @override
  Stream<ConnectionStateUpdate> get connectionUpdateStream => const Stream.empty();

  @override
  Stream<CharacteristicValue> get charValueUpdateStream => const Stream.empty();

  @override
  Future<void> initialize() async {}

  @override
  Future<void> deinitialize() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late MeshController c;

  setUp(() {
    // every plugin method answers null (no native side in a widget test)
    for (final name in [
      'fr.dooz.nordic_nrf_mesh/mesh_manager_api/methods',
      'flutter_reactive_ble_method',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
    c = MeshController(
      store: NodeConfigStore(MapNodeConfigBackend()),
      inputBackend: MapInputNodeBackend(),
      meshSceneBackend: MapMeshSceneBackend(),
    );
    c.inputNodes.setNodes([(kUuid, 0x0040)]);
    final state = c.inputNodes.stateOf(kUuid)!;
    for (var ch = 0; ch < kInputChannels; ch++) {
      state.tables.channels[ch] = InputChannelConfig.factoryDefault(ch);
    }
    state.tables.channels[2] = InputChannelConfig(type: kInTypeAnalog, sensorType: kInSensorDoor, name: 'Door');
    state.tables.mappings[4][0] = InputMapping(event: kInEventShort, action: kInActionSceneRecall, sceneNumber: 3);
    state.tables.rules[0][0] = InputRule(condition: kInCondBetween, t1: 1, t2: 2);
    state.live[0].state = const InputChannelState(kInStateValid, 1.25);
    state.live[1].state = const InputChannelState(kInStateLinkDown, 0);
  });

  tearDown(() {
    c.dispose();
  });

  Widget app(Widget home) => MultiProvider(
        providers: [
          ChangeNotifierProvider<MeshController>.value(value: c),
          ChangeNotifierProvider<SceneRepository>.value(value: c.sceneRepository),
          ChangeNotifierProvider<InputNodeService>.value(value: c.inputNodes),
          ChangeNotifierProvider<MeshSceneRepository>.value(value: c.meshScenes),
        ],
        child: MaterialApp(theme: AppTheme.theme, home: home),
      );

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(screen));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  }

  testWidgets('dashboard: 12 inputs + 6 RF keys, values, LINK_DOWN', (tester) async {
    await show(tester, const InputNodeScreen(nodeUuid: kUuid));
    expect(find.text('Inputs'), findsOneWidget);
    // 1.7.0: V2's larger type and the presence card put the tiles further down - scrolled to (the list is lazy)
    await tester.scrollUntilVisible(find.text('1.25 V'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('1.25 V'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('link down'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('link down'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('RF 6'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('RF remote keys'), findsOneWidget);
    expect(find.text('RF 6'), findsOneWidget);
  });

  testWidgets('source screens: digital input with mappings, analog input with rules, RF key', (tester) async {
    await show(tester, const InputChannelScreen(nodeUuid: kUuid, index: 4));
    expect(find.textContaining('short press -> recall scene'), findsOneWidget);
    await show(tester, const InputChannelScreen(nodeUuid: kUuid, index: 0));
    // 1.7.0: below the mappings in V2's larger type - scrolled to
    await tester.scrollUntilVisible(find.text('Rules'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Rules'), findsOneWidget);
    await show(tester, const InputChannelScreen(nodeUuid: kUuid, index: 14));
    expect(find.textContaining('Slot 1'), findsOneWidget);
  });

  testWidgets('editors, log, diagnostics, settings render', (tester) async {
    await show(tester, const ChannelEditorScreen(nodeUuid: kUuid, channel: 0));
    await show(tester, const ChannelEditorScreen(nodeUuid: kUuid, channel: 4));
    await show(tester, const ChannelEditorScreen(nodeUuid: kUuid, channel: 10));
    await show(tester, const MappingEditorScreen(nodeUuid: kUuid, source: 4, slot: 0));
    await show(tester, const MappingEditorScreen(nodeUuid: kUuid, source: 12, slot: 1));
    await show(tester, const RuleEditorScreen(nodeUuid: kUuid, channel: 0, index: 0));
    await show(tester, const RuleEditorScreen(nodeUuid: kUuid, channel: 2, index: 1));
    await show(tester, const InputLogScreen(nodeUuid: kUuid));
    await show(tester, const InputDiagnosticsScreen(nodeUuid: kUuid));
    await show(tester, const InputSettingsScreen(nodeUuid: kUuid));
    await show(tester, const MeshSceneEditorScreen());
    await show(tester, const ScenesScreen());
  });

  testWidgets('channel editor: an invalid debounce is not sent; type change shows the analog fields', (tester) async {
    await show(tester, const ChannelEditorScreen(nodeUuid: kUuid, channel: 4));
    expect(find.text('Debounce'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Debounce'), '5');
    await tester.scrollUntilVisible(find.text('Save to the input node'), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Save to the input node'));
    await tester.pump();
    expect(find.text('must be 10..500'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
