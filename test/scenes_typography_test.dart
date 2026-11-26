import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/services/scene_repository.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/input_device_styles.dart';
import 'package:ble_mesh_app/theme/scenes_styles.dart';
import 'package:ble_mesh_app/views/input/input_widgets.dart';
import 'package:ble_mesh_app/views/scenes/edit_scene_screen.dart';
import 'package:ble_mesh_app/views/scenes/mesh_scene_editor_screen.dart';
import 'package:ble_mesh_app/views/scenes/scenes_screen.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show TestController, addBoards, openMemoryBoxes, kKitchenBoard, lampTile;
import 'segoe_font.dart';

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

  group('STEP 1 & STEP 2: ScenesTypography tokens and named styles', () {
    test('fontFamily and fallback stack', () {
      expect(ScenesTypography.fontFamily, 'Segoe UI');
      expect(ScenesTypography.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
      expect(ScenesTypography.defaultWeight, FontWeight.w400);
      expect(ScenesTypography.maxTextScaleFactor, 1.2);
    });

    test('colors and opaque secondary blend (~70%)', () {
      expect(ScenesTypography.textColor, const Color(0xFF434242));
      expect(ScenesTypography.secondaryColor, const Color(0xFF7B7B7B));
      expect(ScenesTypography.secondaryColor.a, 1.0); // Opaque tone, no Opacity widget
    });

    test('all 6 named styles specifications', () {
      final styles = <String, TextStyle>{
        'titleStyle': ScenesTypography.titleStyle,
        'subtitleStyle': ScenesTypography.subtitleStyle,
        'bodyStyle': ScenesTypography.bodyStyle,
        'labelStyle': ScenesTypography.labelStyle,
        'secondaryStyle': ScenesTypography.secondaryStyle,
        'captionStyle': ScenesTypography.captionStyle,
      };

      for (final entry in styles.entries) {
        expect(entry.value.fontFamily, 'Segoe UI', reason: '${entry.key} fontFamily');
        expect(entry.value.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif'], reason: '${entry.key} fallback');
        expect(entry.value.fontWeight, FontWeight.w400, reason: '${entry.key} fontWeight');
        expect(entry.value.color, const Color(0xFF434242), reason: '${entry.key} color');
        expect(entry.value.height, 1.3, reason: '${entry.key} height');
        expect(entry.value.letterSpacing, 0, reason: '${entry.key} letterSpacing');
      }

      expect(ScenesTypography.titleStyle.fontSize, 26);
      expect(ScenesTypography.subtitleStyle.fontSize, 21);
      expect(ScenesTypography.bodyStyle.fontSize, 22); // 1.10.0: Keetronics' value (their code; the test said 20)
      expect(ScenesTypography.labelStyle.fontSize, 20);
      expect(ScenesTypography.secondaryStyle.fontSize, 18);
      expect(ScenesTypography.captionStyle.fontSize, 18);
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

      final scopedTheme = ScenesTypography.createScopedTheme(capturedContext);
      expect(scopedTheme.textTheme.bodyLarge?.fontFamily, 'Segoe UI');
      expect(scopedTheme.textTheme.bodyLarge?.fontSize, 22); // 1.10.0: Keetronics' value (bodyStyle 22)
      expect(scopedTheme.textTheme.bodyMedium?.fontFamily, 'Segoe UI');
      expect(scopedTheme.textTheme.bodyMedium?.fontSize, 18);
      expect(scopedTheme.textTheme.titleLarge?.fontSize, 26);
      expect(scopedTheme.textTheme.titleMedium?.fontSize, 21);
    });
  });

  group('STEP 5: Protection of other pages and shared widgets', () {
    test('Global AppTheme is untouched and retains Roboto', () {
      final globalTheme = AppTheme.theme;
      expect(globalTheme.textTheme.bodyLarge?.fontFamily, 'Roboto');
      expect(globalTheme.textTheme.bodyMedium?.fontFamily, 'Roboto');
      expect(globalTheme.textTheme.titleLarge?.fontFamily, 'Roboto');
    });

    testWidgets('InputSectionTitle maintains backward compatibility when style is omitted', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InputSectionTitle('Legacy Input Title'),
          ),
        ),
      );

      final text = tester.widget<Text>(find.text('Legacy Input Title'));
      // 1.7.0: V2's default for the input pages - InputDeviceTypography.subtitleStyle (20, w400)
      expect(text.style?.fontSize, 20);
      expect(text.style?.fontWeight, FontWeight.w400);
      expect(text.style?.color, InputDeviceTypography.textColor);
    });

    testWidgets('InputTag maintains backward compatibility when style is omitted', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InputTag('legacy tag', color: AppColors.actionOrange),
          ),
        ),
      );

      final text = tester.widget<Text>(find.text('legacy tag'));
      // 1.7.0: V2's tag (16, w400) in the tag's colour
      expect(text.style?.fontSize, 16);
      expect(text.style?.fontWeight, FontWeight.w400);
      expect(text.style?.color, AppColors.actionOrange);
    });
  });

  group('Scenes screens typography and responsive layout tests', () {
    late TestController c;

    setUp(() async {
      await openMemoryBoxes();
      c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen Panel'});
      c.setTiles([lampTile(kKitchenBoard, 1, on: false), lampTile(kKitchenBoard, 2, offOnly: true, on: false)]);
      c.answerOnOff();
      final lampEntry = SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1);
      await c.sceneRepository.saveScene(
        SceneModel(
          id: 'scene_dinner',
          name: 'Dinner Time',
          order: 1,
          nodes: [SceneNode(nodeId: kKitchenBoard, lamps: [lampEntry])],
        ),
      );
    });

    Widget buildTestApp(Widget child, {double width = 390, double height = 844, double textScale = 1.0}) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<MeshController>.value(value: c),
          ChangeNotifierProvider<SceneRepository>.value(value: c.sceneRepository),
          ChangeNotifierProvider<InputNodeService>.value(value: c.inputNodes),
          ChangeNotifierProvider<MeshSceneRepository>.value(value: c.meshScenes),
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

    testWidgets('ScenesScreen renders typography tokens and adapts across viewports', (tester) async {
      tester.view.physicalSize = const Size(320 * 2, 600 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      // 1. Narrow 320 viewport with 1.2 text scaler
      await tester.pumpWidget(buildTestApp(const ScenesScreen(), width: 320, height: 600, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Verify Header Title: titleStyle
      final titleWidget = tester.widget<Text>(find.text('Scenes').first);
      expect(titleWidget.style?.fontSize, 26);
      expect(titleWidget.style?.fontFamily, 'Segoe UI');
      expect(titleWidget.style?.color, const Color(0xFF434242));

      // Verify Header Subtitle: captionStyle
      final subtitleWidget = tester.widget<Text>(find.text('Preset lighting scenes'));
      expect(subtitleWidget.style?.fontSize, 22);
      expect(subtitleWidget.style?.fontFamily, 'Segoe UI');
      expect(subtitleWidget.style?.color, const Color(0xFF7B7B7B));

      // Verify Scene Card name: bodyStyle
      final sceneNameWidget = tester.widget<Text>(find.text('Dinner Time'));
      expect(sceneNameWidget.style?.fontSize, 22); // 1.10.0: Keetronics' value (bodyStyle 22)
      expect(sceneNameWidget.style?.fontFamily, 'Segoe UI');
      expect(sceneNameWidget.style?.color, const Color(0xFF434242));

      // Verify Activate Button: labelStyle with actionOrange
      final activateButton = tester.widget<Text>(find.text('Activate').first);
      expect(activateButton.style?.fontSize, 20);
      expect(activateButton.style?.fontFamily, 'Segoe UI');
      expect(activateButton.style?.color, AppColors.actionOrange);

      // 2. Standard 390 viewport
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3.0;
      await tester.pumpWidget(buildTestApp(const ScenesScreen(), width: 390, height: 844, textScale: 1.0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. Tablet 600 viewport with 1.2 text scaler
      tester.view.physicalSize = const Size(600 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildTestApp(const ScenesScreen(), width: 600, height: 900, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 4. Landscape 800 viewport with 1.2 text scaler
      tester.view.physicalSize = const Size(800 * 2, 400 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildTestApp(const ScenesScreen(), width: 800, height: 400, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('EditSceneScreen renders typography tokens without overflow', (tester) async {
      tester.view.physicalSize = const Size(320 * 2, 600 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final scene = c.sceneRepository.scenes.first;
      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene), width: 320, height: 600, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Verify AppBar Title: titleStyle
      final appBarTitle = tester.widget<Text>(find.text('Edit Scene'));
      expect(appBarTitle.style?.fontSize, 26);
      expect(appBarTitle.style?.fontFamily, 'Segoe UI');

      // Verify Section Title "Scene Name": bodyStyle
      final sectionTitle = tester.widget<Text>(find.text('Scene Name'));
      expect(sectionTitle.style?.fontSize, 22); // 1.10.0: Keetronics' value (bodyStyle 22)
      expect(sectionTitle.style?.fontFamily, 'Segoe UI');

      // Verify Save Button: labelStyle with pureWhite
      final saveBtn = tester.widget<Text>(find.text('Update Scene'));
      expect(saveBtn.style?.fontSize, 20);
      expect(saveBtn.style?.fontFamily, 'Segoe UI');
      expect(saveBtn.style?.color, AppColors.pureWhite);
    });

    testWidgets('MeshSceneEditorScreen renders typography tokens without overflow', (tester) async {
      tester.view.physicalSize = const Size(600 * 2, 1000 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildTestApp(const MeshSceneEditorScreen(), width: 600, height: 1000, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Verify AppBar Title: titleStyle
      final appBarTitle = tester.widget<Text>(find.text('New mesh scene'));
      expect(appBarTitle.style?.fontSize, 26);
      expect(appBarTitle.style?.fontFamily, 'Segoe UI');

      // Verify Section Title "Boards and their states": subtitleStyle
      final sectionTitle = tester.widget<Text>(find.text('Boards and their states'));
      expect(sectionTitle.style?.fontSize, 21);
      expect(sectionTitle.style?.fontFamily, 'Segoe UI');

      // Verify Save Button: labelStyle with pureWhite
      final saveBtn = tester.widget<Text>(find.text('Save and store'));
      expect(saveBtn.style?.fontSize, 20);
      expect(saveBtn.style?.fontFamily, 'Segoe UI');
      expect(saveBtn.style?.color, AppColors.pureWhite);
    });
  });
}
