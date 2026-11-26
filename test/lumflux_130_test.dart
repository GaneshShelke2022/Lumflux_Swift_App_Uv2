// lumflux_130_test.dart - Lumflux Swift 1.3.0 (18-Oct-2026): the features taken from Keetronics' 17-Oct delivery
// (inventory Tests/build/session_20261018/reports/keetronics_app_17oct_inventory.md), rebuilt on our architecture,
// and our own gaps G1 / G2. One group per entry of APP_CHANGES_V1.3.0_Lumflux.txt:
//   P1  PressableFeedback (one tap = one action, null onTap does nothing, 80 ms hold, keyboard, TalkBack)
//   P2  EntranceScope / Entrance (once per screen open, later only new items; tappable while it runs)
//   P3  swipe between the room tabs on Home; the selected tab stays valid when rooms change
//   P4  move a board to another room (long-press, board page menu, Undo; labels and scenes stay)
//   P5  the board picture (the asset, the card, the Input Node icon)
//   P6  ON / OFF of one board through our CommandEngine bulk path (OFF-only device, spinner, link down)
//   P7  DeviceTile icon cross-fade
//   P8  radar: the other boards fade while one is added
//   P9  scene editor: checkbox + label + note = one tap target ("<label>, checkbox, checked")
//   P10 Scenes: the success sign after a run that went right (phone scene, mesh scene, reduced motion)
//   P11 scene screens at most 700 px wide on a tablet
//   G1  deleting a room moves its boards to Favorites
//   G2  after an add from the + radar, Home shows the room the board went into
//   R1..R6 the fixes of the 1.3.0 review (Tests/build/session_20261018/reports/review_lumflux_130.md), each in the
//       group of the feature it fixes: R1 leaving the radar / Add Board while scanning, R2 the board page's
//       bottom bar, R3 the move toast, R4 the picture at a huge text size, R5 one focus stop per editor row,
//       R6 the room-delete count
// Real MeshControllers on fakes: the review harness (scans, provisioning, link) or [TestController] (a CommandEngine
// on FakeMeshRequests, a chosen link state); Hive boxes in memory (Hive.openBox(bytes:), nothing on disk).

import 'dart:async';
import 'dart:io';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/mesh_scene_service.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/models/room_model.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/services/scene_repository.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/views/boards/add_board_screen.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/content_width.dart';
import 'package:ble_mesh_app/views/components/device_tile.dart';
import 'package:ble_mesh_app/views/components/icon_badge.dart';
import 'package:ble_mesh_app/views/components/lamp_icon_widget.dart';
import 'package:ble_mesh_app/views/components/move_board_sheet.dart';
import 'package:ble_mesh_app/views/components/pressable_feedback.dart';
import 'package:ble_mesh_app/views/components/staggered_entrance.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:ble_mesh_app/views/scanning/ble_scan_provision_screen.dart';
import 'package:ble_mesh_app/views/scenes/edit_scene_screen.dart';
import 'package:ble_mesh_app/views/scenes/mesh_scene_editor_screen.dart';
import 'package:ble_mesh_app/views/scenes/scenes_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import 'device_tile_test.dart' show tile;
import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'mesh_link_test.dart' show FakeLinkBackend, kUuid;
import 'review_lumflux_121_test.dart' show ControllerHarness, mockPluginChannels, newBoard;

// ---- boards and rooms of the tests ----------------------------------------------------------------------------

const String kHall = '00000000-0000-1000-8000-0000000000c1';
const String kKitchenBoard = '00000000-0000-1000-8000-0000000000c2';
const String kBedBoard = '00000000-0000-1000-8000-0000000000c3';
const String kDoorInput = '00000000-0000-1000-8000-0000000000c4';
const String kFav = 'room_favorites';
const String kKitchen = 'room_k1'; // not 'room_kitchen': loadRooms drops that 1.0.0 key
const String kBedroom = 'room_b1';

/// MeshController's Hive boxes (main.dart opens them on disk; here they live in memory).
const String kRoomBox = 'room_box_v1';
const String kMetaBox = 'device_meta_v1';

Future<void> openMemoryBoxes() async {
  await Hive.close();
  for (final name in [kMetaBox, kRoomBox, SceneRepository.boxName]) {
    await Hive.openBox<Map>(name, bytes: Uint8List(0));
  }
}

/// A room as RoomManagement makes it (written to its box, listed after Favorites).
Future<RoomModel> addRoom(MeshController c, String id, String name, {List<String> boards = const []}) async {
  final room = RoomModel(id: id, name: name, boardUuids: List.of(boards), createdAt: DateTime(2026, 10, 18, 9, c.rooms.length));
  await Hive.box<Map>(kRoomBox).put(id, room.toMap());
  c.rooms.add(room);
  c.notifyAppListeners();
  return room;
}

/// Boards in the network, with their names.
Future<void> addBoards(MeshController c, Map<String, String> names) async {
  c.provisionedNodes = [...c.provisionedNodes, for (final uuid in names.keys) ProvisionedMeshNode(uuid)];
  for (final e in names.entries) {
    await c.updateNodeName(e.key, e.value);
  }
}

/// A ready tile of node [uuid] ([unicast] + element); [offOnly] = a lone-value fan (the node accepts only OFF).
LampElement lampTile(String uuid, int element,
        {int unicast = 0x10, int type = kDevSwitch, int number = 1, bool? on, bool offOnly = false}) =>
    LampElement(
      nodeUuid: uuid,
      nodeUnicastAddress: unicast,
      elementIndex: element,
      elementAddress: unicast + element,
      deviceType: offOnly ? kDevFan : type,
      deviceNumber: number,
      label: defaultLabel(offOnly ? kDevFan : type, number),
      hasLevel: offOnly,
      levelSetOk: offOnly,
      onOffOnOk: !offOnly,
      levelMin: 0,
      levelMax: offOnly ? 4 : 1,
      onOff: on,
      level: offOnly && (on ?? false) ? 20000 : null,
      bindState: LampBindState.ready,
    );

/// A MeshController whose CommandEngine runs on FakeMeshRequests (the nodes answer as a test says) and whose link
/// state the test sets; the link backend is the fake one, nothing touches the radio.
class TestController extends MeshController {
  TestController()
      : super(
          store: NodeConfigStore(MapNodeConfigBackend()),
          inputBackend: MapInputNodeBackend(),
          meshSceneBackend: MapMeshSceneBackend(),
          linkBackend: FakeLinkBackend(() => Duration.zero),
          bleStatusStream: const Stream<BleStatus>.empty(),
        );

  late final FakeMeshRequests fake = FakeMeshRequests(elapsed: () => Duration.zero);
  late final CommandEngine engine = CommandEngine(requests: fake)..onTileChanged = (_) => notifyAppListeners();

  @override
  CommandEngine get commandEngine => engine;

  ProxyConnectionState link = ProxyConnectionState.connected;

  @override
  ProxyConnectionState get proxyState => link;

  /// Every bulkOnOff call (the pairs as given), before the engine runs them.
  final List<List<(LampElement, bool)>> bulkCalls = [];

  @override
  Future<BulkResult> bulkOnOff(Iterable<(LampElement, bool)> targets, {void Function(String message)? onErrorToast}) {
    bulkCalls.add(targets.toList());
    return super.bulkOnOff(targets, onErrorToast: onErrorToast);
  }

  MeshSceneService? meshSceneOverride;

  @override
  MeshSceneService get meshSceneService => meshSceneOverride ?? super.meshSceneService;

  /// The nodes answer every OnOff Set with the target after [delay].
  void answerOnOff({Duration delay = const Duration(milliseconds: 150)}) {
    fake.onRequest = (r) {
      if (r.kind == 'onOffSet') fake.later(delay, () => fake.emitOnOff(r.address!, r.onOff!));
    };
  }

  void setTiles(List<LampElement> tiles) {
    lamps
      ..clear()
      ..addAll(tiles);
    engine.setTiles(lamps);
    notifyAppListeners();
  }
}

/// R3: a TestController whose board move waits at its end until the test lets it go - the Hive writes take
/// longer than a frame and Home redraws meanwhile (in the app: a node status, the link, the 1-s watch).
class HeldMoveController extends TestController {
  Completer<void>? holdMove;

  @override
  Future<void> assignBoardToRoom(String boardUuid, String roomId) async {
    await super.assignBoardToRoom(boardUuid, roomId);
    final hold = holdMove;
    holdMove = null;
    if (hold != null) await hold.future;
  }
}

/// R1 / R4: the FlutterError reports while [body] runs (the test's own handler is put back after it).
Future<List<FlutterErrorDetails>> collectErrors(Future<void> Function() body) async {
  final errors = <FlutterErrorDetails>[];
  final previous = FlutterError.onError;
  FlutterError.onError = errors.add;
  try {
    await body();
  } finally {
    FlutterError.onError = previous;
  }
  return errors;
}

/// R5: the keyboard focus stops under [finder] (focus nodes that can take focus and are not skipped by Tab).
List<FocusNode> focusStops(Finder finder) {
  final nodes = <FocusNode>{};
  for (final focus in find.descendant(of: finder, matching: find.byType(Focus), matchRoot: true).evaluate()) {
    Element? scope;
    focus.visitChildren((child) => scope = child);
    final node = scope == null ? null : Focus.maybeOf(scope!, createDependency: false);
    if (node != null && node.canRequestFocus && !node.skipTraversal) nodes.add(node);
  }
  return nodes.toList();
}

/// A mesh-scene service whose recall every member confirms (100 ms).
class OkRecallService extends MeshSceneService {
  OkRecallService(MeshSceneRepository repository)
      : super(
          ops: MeshSceneOps(FakeMeshRequests(elapsed: () => Duration.zero)),
          repository: repository,
          nodeOf: (_) async => null,
          applyStates: (_) async => null,
        );

  int recalls = 0;

  @override
  Future<MeshSceneReport> recall(MeshSceneModel scene, {bool viaGroup = false, int? transitionTime, int? delay}) async {
    recalls++;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return MeshSceneReport({for (final m in scene.members) m.nodeId: MeshSceneNodeState(result: MeshSceneNodeResult.ok)});
  }
}

/// The app's providers around [home]; [reduceMotion] = MediaQuery.disableAnimations.
Widget appOf(MeshController c, Widget home, {bool reduceMotion = false}) => MultiProvider(
      providers: [
        ChangeNotifierProvider<MeshController>.value(value: c),
        ChangeNotifierProvider<SceneRepository>.value(value: c.sceneRepository),
        ChangeNotifierProvider<InputNodeService>.value(value: c.inputNodes),
        ChangeNotifierProvider<MeshSceneRepository>.value(value: c.meshScenes),
      ],
      child: MaterialApp(
        theme: AppTheme.theme,
        home: home,
        builder: reduceMotion
            ? (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!)
            : null,
      ),
    );

/// 800 x 1400 logical: the test font draws every glyph 1 em wide, which overflows rows of the existing Home
/// weather card and the Scenes section titles at phone width (not in a real font; not changed by 1.3.0).
void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 2800);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

/// Toasts end (their timers), then the tree, the controller and the boxes go.
Future<void> closeApp(WidgetTester tester, MeshController c, {Duration wait = const Duration(seconds: 6)}) async {
  await tester.pump(wait);
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
  c.dispose();
  await tester.pump();
  await Hive.close();
}

/// The opacity of the entrance around [text] (the FadeTransition an Entrance builds), or null when it has none.
double? entranceOpacity(WidgetTester tester, Finder text) {
  final entrance = tester.element(find.ancestor(of: text, matching: find.byType(Entrance)).first);
  Widget? built;
  entrance.visitChildren((child) => built = child.widget);
  final fade = built;
  return fade is FadeTransition ? fade.opacity.value : null;
}

/// The background alpha of a scene card's icon badge (0.12 at rest, 1.0 = solid orange).
double badgeAlpha(WidgetTester tester, String sceneKey) {
  final badge = find.descendant(of: find.byKey(ValueKey(sceneKey)), matching: find.byKey(const ValueKey('scene-icon-badge')));
  return (tester.widget<Container>(badge).decoration! as BoxDecoration).color!.a;
}

/// Samples the badge every 25 ms for [duration]; returns the number of separate peaks (alpha > 0.9).
Future<int> countBlinks(WidgetTester tester, String sceneKey, {Duration duration = const Duration(milliseconds: 1500)}) async {
  var peaks = 0;
  var high = false;
  for (var t = Duration.zero; t < duration; t += const Duration(milliseconds: 25)) {
    await tester.pump(const Duration(milliseconds: 25));
    final a = badgeAlpha(tester, sceneKey);
    if (a > 0.9 && !high) peaks++;
    high = a > 0.9;
  }
  return peaks;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // the BLE singletons start here, outside every test zone (their start-up timer must not belong to a widget test)
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    mockPluginChannels(messenger);
    // haptics (the long-press tick, the swipe tick) and system sounds answer nothing
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  // ===============================================================================================
  group('P1 PressableFeedback', () {
    Future<void> pumpPressable(WidgetTester tester, Widget pressable, {bool reduceMotion = false}) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: reduceMotion
                  ? Builder(
                      builder: (context) => MediaQuery(
                          data: MediaQuery.of(context).copyWith(disableAnimations: true), child: pressable))
                  : pressable,
            ),
          ),
        ));

    double scaleOf(WidgetTester tester) =>
        tester.widget<AnimatedScale>(find.descendant(of: find.byType(PressableFeedback), matching: find.byType(AnimatedScale))).scale;

    testWidgets('one tap = exactly one action; the press shows at once, holds 80 ms, springs back', (tester) async {
      var taps = 0;
      await pumpPressable(
          tester, PressableFeedback(onTap: () => taps++, child: const SizedBox(width: 120, height: 60, child: Text('Go'))));
      await tester.tap(find.text('Go'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, 1);

      final gesture = await tester.startGesture(tester.getCenter(find.text('Go')));
      await tester.pump();
      expect(scaleOf(tester), 0.96, reason: 'pressed at the touch-down');
      await tester.pump(const Duration(milliseconds: 10));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 30));
      expect(scaleOf(tester), 0.96, reason: 'a quick tap still shows the press for 80 ms');
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester), 1.0, reason: 'released after the 80 ms');
      expect(taps, 2, reason: 'one more tap, one more action');
    });

    testWidgets('null onTap does nothing: no press, no action, "disabled" for TalkBack', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpPressable(tester, const PressableFeedback(child: SizedBox(width: 120, height: 60, child: Text('Off'))));
      final gesture = await tester.startGesture(tester.getCenter(find.text('Off')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(scaleOf(tester), 1.0);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      expect(tester.getSemantics(find.byType(PressableFeedback)),
          isSemantics(isButton: true, hasEnabledState: true, isEnabled: false, hasTapAction: false));
      semantics.dispose();
    });

    testWidgets('TalkBack: a button with a tap action; keyboard: Enter activates it once', (tester) async {
      final semantics = tester.ensureSemantics();
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var taps = 0;
      await pumpPressable(
          tester,
          PressableFeedback(
              focusNode: focus,
              semanticLabel: 'Add a board',
              onTap: () => taps++,
              child: const SizedBox(width: 48, height: 48, child: Icon(Icons.add))));
      expect(tester.getSemantics(find.byType(PressableFeedback)),
          isSemantics(label: 'Add a board', isButton: true, isEnabled: true, hasTapAction: true, isFocusable: true));
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(taps, 1);
      semantics.dispose();
    });

    testWidgets('a drag past the touch slop ends the press at once and fires nothing', (tester) async {
      var taps = 0;
      await pumpPressable(
          tester, PressableFeedback(onTap: () => taps++, child: const SizedBox(width: 200, height: 60, child: Text('Card'))));
      final gesture = await tester.startGesture(tester.getCenter(find.text('Card')));
      await tester.pump();
      expect(scaleOf(tester), 0.96);
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(scaleOf(tester), 1.0, reason: 'a scroll or a swipe is not a press');
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(taps, 0);
    });

    testWidgets('reduced motion: no scale, no overlay; the tap still works once', (tester) async {
      var taps = 0;
      await pumpPressable(
          tester, PressableFeedback(onTap: () => taps++, child: const SizedBox(width: 120, height: 60, child: Text('Go'))),
          reduceMotion: true);
      final gesture = await tester.startGesture(tester.getCenter(find.text('Go')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(scaleOf(tester), 1.0);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(taps, 1);
    });
  });

  // ===============================================================================================
  group('P2 EntranceScope / Entrance', () {
    Widget list(List<String> ids, {List<String>? shown, VoidCallback? onTap, bool reduceMotion = false}) => MaterialApp(
          builder: reduceMotion
              ? (context, child) =>
                  MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!)
              : null,
          home: Scaffold(
            body: EntranceScope(
              ids: ids,
              child: Column(children: [
                for (final id in shown ?? ids)
                  Entrance(
                    key: ValueKey('e-$id'),
                    id: id,
                    child: GestureDetector(onTap: onTap, child: SizedBox(height: 40, width: 200, child: Text(id))),
                  ),
              ]),
            ),
          ),
        );

    testWidgets('staggered at open; tappable while it runs; later only a new id enters, a reorder replays nothing',
        (tester) async {
      var taps = 0;
      await tester.pumpWidget(list(['a', 'b', 'c'], onTap: () => taps++));
      expect(entranceOpacity(tester, find.text('a')), 0.0);
      await tester.tap(find.text('a'));
      expect(taps, 1, reason: 'a card is tappable at opacity 0');
      await tester.pump(const Duration(milliseconds: 120));
      final a = entranceOpacity(tester, find.text('a'))!;
      final c = entranceOpacity(tester, find.text('c'))!;
      expect(a, greaterThan(c), reason: '40 ms apart');
      expect(c, greaterThan(0.0));
      await tester.pump(const Duration(milliseconds: 400));
      for (final id in ['a', 'b', 'c']) {
        expect(entranceOpacity(tester, find.text(id)), 1.0);
      }

      await tester.pumpWidget(list(['a', 'b', 'c', 'd'], onTap: () => taps++));
      expect(entranceOpacity(tester, find.text('d')), 0.0, reason: 'a new item enters');
      expect(entranceOpacity(tester, find.text('a')), 1.0, reason: 'the others are not replayed');
      await tester.pump(const Duration(milliseconds: 300));
      expect(entranceOpacity(tester, find.text('d')), 1.0);

      await tester.pumpWidget(list(['d', 'c', 'b', 'a'], onTap: () => taps++));
      for (final id in ['a', 'b', 'c', 'd']) {
        expect(entranceOpacity(tester, find.text(id)), 1.0, reason: 'a reorder is not new');
      }
    });

    testWidgets('an item the screen already had appears later without an entrance (another room tab)', (tester) async {
      await tester.pumpWidget(list(['a', 'b', 'x'], shown: ['a', 'b']));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(list(['a', 'b', 'x'], shown: ['x']));
      expect(entranceOpacity(tester, find.text('x')), isNull, reason: 'x was known at open: no replay');
    });

    testWidgets('a screen that opens before its data staggers the first data', (tester) async {
      await tester.pumpWidget(list(const []));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(list(['a', 'b', 'c']));
      await tester.pump(const Duration(milliseconds: 100));
      expect(entranceOpacity(tester, find.text('a'))!, greaterThan(entranceOpacity(tester, find.text('c'))!));
      await tester.pump(const Duration(milliseconds: 400));
      expect(entranceOpacity(tester, find.text('c')), 1.0);
    });

    testWidgets('reduced motion: no entrance at all', (tester) async {
      await tester.pumpWidget(list(['a', 'b'], reduceMotion: true));
      expect(entranceOpacity(tester, find.text('a')), isNull);
      expect(entranceOpacity(tester, find.text('b')), isNull);
    });
  });

  // ===============================================================================================
  group('Home (P1, P2, P3, P4, P5, G1, G2)', () {
    /// Favorites [Hall], Kitchen [Kitchen panel], Bedroom [Bed panel]; Home on a phone.
    Future<ControllerHarness> home(WidgetTester tester, {bool withInput = false}) async {
      phone(tester);
      await openMemoryBoxes();
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await h.c.initHive();
      await addBoards(h.c, {
        kHall: 'Hall panel',
        kKitchenBoard: 'Kitchen panel',
        kBedBoard: 'Bed panel',
        if (withInput) kDoorInput: 'Door input',
      });
      await h.c.assignBoardToRoom(kHall, kFav);
      await addRoom(h.c, kKitchen, 'Kitchen', boards: [kKitchenBoard, if (withInput) kDoorInput]);
      await addRoom(h.c, kBedroom, 'Bedroom', boards: [kBedBoard]);
      if (withInput) h.c.inputNodes.setNodes([(kDoorInput, 0x0040)]);
      await tester.pumpWidget(appOf(h.c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800)); // the entrance
      return h;
    }

    /// True when the room tab [roomId] is the selected one (TalkBack: "selected").
    bool tabSelected(WidgetTester tester, String roomId) {
      try {
        expect(tester.getSemantics(find.byKey(ValueKey('home-tab-$roomId'))), isSemantics(isSelected: true));
        return true;
      } on TestFailure {
        return false;
      }
    }

    /// A fling on the board section; the frames after it run the tab strip's reveal (250 ms) to its end.
    Future<void> swipe(WidgetTester tester, double dx) async {
      await tester.fling(find.byKey(const ValueKey('home-boards')), Offset(dx, 0), 900);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('P3: a swipe shows the next room\'s boards (no PageView); the ends stop; the banners stay',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final h = await home(tester);
      expect(find.byType(PageView), findsNothing);
      expect(find.text('Hall panel'), findsOneWidget);
      expect(find.text('Kitchen panel'), findsNothing);
      expect(tabSelected(tester, kFav), isTrue);

      await swipe(tester, -260);
      expect(find.text('Kitchen panel'), findsOneWidget);
      expect(find.text('Hall panel'), findsNothing);
      expect(tabSelected(tester, kKitchen), isTrue);
      expect(tabSelected(tester, kFav), isFalse);

      await swipe(tester, -260);
      expect(find.text('Bed panel'), findsOneWidget);
      await swipe(tester, -260);
      expect(find.text('Bed panel'), findsOneWidget, reason: 'the last room: nothing further');
      expect(tabSelected(tester, kBedroom), isTrue);

      await swipe(tester, 260);
      expect(find.text('Kitchen panel'), findsOneWidget);
      expect(tabSelected(tester, kKitchen), isTrue);
      await closeApp(tester, h.c);
      semantics.dispose();
    });

    testWidgets('P3: the selected tab is revealed in the tab strip only (the page does not jump); the boards '
        'of another room appear without a replayed entrance (P2)', (tester) async {
      final h = await home(tester);
      for (var i = 1; i <= 5; i++) {
        await addRoom(h.c, 'room_x$i', 'Far room $i');
      }
      await tester.pump(const Duration(milliseconds: 400));
      await tester.fling(find.byKey(const ValueKey('home-boards')), const Offset(-260, 0), 900);
      await tester.pump();
      expect(find.text('Kitchen panel'), findsOneWidget);
      expect(entranceOpacity(tester, find.text('Kitchen panel')), isNull, reason: 'known at open: no replay');
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 7; i++) {
        await swipe(tester, -260);
      }
      final last = find.byKey(const ValueKey('home-tab-room_x5'));
      expect(tabSelected(tester, 'room_x5'), isTrue);
      final strip = tester.getRect(find.ancestor(of: last, matching: find.byType(SingleChildScrollView)).first);
      final tab = tester.getRect(last);
      expect(tab.left, greaterThanOrEqualTo(strip.left - 0.5));
      expect(tab.right, lessThanOrEqualTo(strip.right + 0.5), reason: 'the last tab is fully visible');
      final stripScroll = tester.state<ScrollableState>(
          find.descendant(of: find.ancestor(of: last, matching: find.byType(SingleChildScrollView)).first,
              matching: find.byType(Scrollable)).first);
      expect(stripScroll.position.pixels, greaterThan(0), reason: 'the strip scrolled to it');
      final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(page.position.axis, Axis.vertical);
      expect(page.position.pixels, 0, reason: 'our one page scroll view stays where it was');

      // and back to the first: revealed at the start again
      for (var i = 0; i < 7; i++) {
        await swipe(tester, 260);
      }
      expect(tabSelected(tester, kFav), isTrue);
      expect(stripScroll.position.pixels, 0);
      await closeApp(tester, h.c);
    });

    testWidgets('P3 + G1: renaming keeps the tab; deleting the selected room selects Favorites, which shows its boards',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final h = await home(tester);
      await swipe(tester, -260); // Kitchen
      expect(find.text('Kitchen panel'), findsOneWidget);

      await h.c.updateRoomName(kKitchen, 'Cookroom');
      await tester.pump();
      expect(find.text('Cookroom'), findsOneWidget);
      expect(tabSelected(tester, kKitchen), isTrue, reason: 'a rename keeps the selection');

      expect(await h.c.deleteRoom(kKitchen), 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Cookroom'), findsNothing);
      expect(tabSelected(tester, kFav), isTrue, reason: 'the tab and the boards agree (Keetronics H11)');
      expect(find.text('Hall panel'), findsOneWidget);
      expect(find.text('Kitchen panel'), findsOneWidget, reason: 'G1: the deleted room\'s board is in Favorites');
      await closeApp(tester, h.c);
      semantics.dispose();
    });

    testWidgets('P4: long-press -> Move to room (every room but its own), toast with Undo; labels and scenes stay',
        (tester) async {
      final h = await home(tester);
      final c = h.c;
      // what must survive a move: a tile label, a phone-scene entry, a mesh-scene member
      await c.store.setLabel(kKitchenBoard, const KiplDeviceId(kDevSwitch, 1), 'Desk lamp');
      final entry = SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1);
      await c.sceneRepository
          .saveScene(SceneModel(id: 'scene_evening', name: 'Evening', nodes: [SceneNode(nodeId: kKitchenBoard, lamps: [entry])]));
      await c.meshScenes.save(MeshSceneModel(
          id: 'mesh_movie', number: 1, name: 'Movie', members: [SceneNode(nodeId: kKitchenBoard, lamps: [entry])]));
      String sceneMap() => '${c.sceneRepository.getSceneById('scene_evening')!.toMap()}';
      String meshMap() => '${c.meshScenes.byId('mesh_movie')!.members.map((m) => m.toMap()).toList()}';
      final scenesBefore = sceneMap();
      final meshBefore = meshMap();

      await tester.tap(find.byKey(const ValueKey('home-tab-$kKitchen')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.longPress(find.byKey(const ValueKey('home-board-$kKitchenBoard')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Move to room'), findsOneWidget);
      expect(find.text('In Kitchen'), findsOneWidget);
      expect(find.byKey(const ValueKey('move-to-$kFav')), findsOneWidget, reason: 'Favorites is a room like the others');
      expect(find.byKey(const ValueKey('move-to-$kBedroom')), findsOneWidget);
      expect(find.byKey(const ValueKey('move-to-$kKitchen')), findsNothing, reason: 'not its own room');

      await tester.tap(find.byKey(const ValueKey('move-to-$kBedroom')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.getRoomForBoard(kKitchenBoard)!.id, kBedroom);
      expect(find.text('Moved to Bedroom'), findsOneWidget);
      expect(find.text('Kitchen panel'), findsNothing, reason: 'the Kitchen tab no longer lists it');

      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.getRoomForBoard(kKitchenBoard)!.id, kKitchen, reason: 'Undo moved it back');
      expect(find.text('Kitchen panel'), findsOneWidget);
      expect(Hive.box<Map>(kRoomBox).get(kKitchen)!['boardUuids'], contains(kKitchenBoard), reason: 'stored');

      expect(c.store.labelOf(kKitchenBoard, const KiplDeviceId(kDevSwitch, 1)), 'Desk lamp');
      expect(c.getNodeDisplayName(kKitchenBoard), 'Kitchen panel');
      expect(sceneMap(), scenesBefore);
      expect(meshMap(), meshBefore);
      await closeApp(tester, c);
    });

    testWidgets('P4: an Input Node moves too; an empty room says how to fill it and adds a board right there',
        (tester) async {
      final h = await home(tester, withInput: true);
      final c = h.c;
      await tester.tap(find.byKey(const ValueKey('home-tab-$kKitchen')));
      await tester.pump(const Duration(milliseconds: 400));
      // P5: the Input Node's card has the input icon, the panel the panel picture
      expect(find.descendant(of: find.byKey(const ValueKey('home-board-$kDoorInput')),
          matching: find.byKey(const ValueKey('board-picture-input'))), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('home-board-$kKitchenBoard')),
          matching: find.byKey(const ValueKey('board-picture-panel'))), findsOneWidget);

      await tester.longPress(find.byKey(const ValueKey('home-board-$kDoorInput')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const ValueKey('move-to-$kFav')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.getRoomForBoard(kDoorInput)!.id, kFav);
      expect(c.isInputNode(kDoorInput), isTrue);
      await tester.pump(const Duration(seconds: 6)); // the toast ends

      await tester.longPress(find.byKey(const ValueKey('home-board-$kKitchenBoard')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const ValueKey('move-to-$kBedroom')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('home-empty-$kKitchen')), findsOneWidget);
      expect(find.text('No boards in this room'), findsOneWidget);
      expect(find.text('Long-press a board card to move it here'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));

      await tester.tap(find.byKey(const ValueKey('home-add-board-here')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<AddBoardScreen>(find.byType(AddBoardScreen)).roomId, kKitchen);
      expect(c.activeRoomIdForProvisioning, kKitchen);
      expect(c.isScanningUnprovisioned, isTrue);
      // R1: Back while its scan RUNS - AddBoardScreen.dispose stops it (before R1 its notify ran while the tree was
      // locked, so this test stopped the scan first)
      Navigator.of(tester.element(find.byType(AddBoardScreen))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600)); // the pop transition
      expect(c.isScanningUnprovisioned, isFalse);

      // Favorites keeps its own empty text
      await addRoom(c, 'room_e1', 'Empty');
      await c.assignBoardToRoom(kHall, 'room_e1');
      await c.assignBoardToRoom(kDoorInput, 'room_e1');
      await tester.tap(find.byKey(const ValueKey('home-tab-$kFav')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('No devices yet'), findsOneWidget);
      expect(find.text('Tap + to add one'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-add-board-here')), findsNothing);
      await closeApp(tester, c);
    });

    testWidgets('P4: the board page menu has "Move to room" too', (tester) async {
      final h = await home(tester);
      await tester.tap(find.byKey(const ValueKey('home-board-$kHall')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(DeviceDetailScreen), findsOneWidget, reason: 'the card\'s tap is unchanged');
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // the menu opens
      await tester.tap(find.text('Move to room'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600)); // the sheet opens
      expect(find.byKey(const ValueKey('move-to-$kFav')), findsNothing, reason: 'it is in Favorites');
      await tester.tap(find.byKey(const ValueKey('move-to-$kKitchen')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(h.c.getRoomForBoard(kHall)!.id, kKitchen);
      // 1.7.0: V2's board page has no "Room:" line - the move shows in the controller (above) and the toast
      expect(find.text('Moved to Kitchen'), findsOneWidget);
      await closeApp(tester, h.c);
    });

    testWidgets('P1 + P2 + P5 on Home: each card is a button labelled with the board name; the cards enter once',
        (tester) async {
      final semantics = tester.ensureSemantics();
      phone(tester);
      await openMemoryBoxes();
      final h = ControllerHarness();
      await h.c.initHive();
      await addBoards(h.c, {kHall: 'Hall panel'});
      await h.c.assignBoardToRoom(kHall, kFav);
      await tester.pumpWidget(appOf(h.c, const HomeScreen()));
      expect(entranceOpacity(tester, find.text('Hall panel')), 0.0, reason: 'P2: the entrance starts');
      expect(entranceOpacity(tester, find.text('All ON')), 0.0);
      await tester.pump(const Duration(milliseconds: 800));
      expect(entranceOpacity(tester, find.text('Hall panel')), 1.0);

      final card = tester.getSemantics(find.byKey(const ValueKey('home-board-$kHall')));
      expect(card, isSemantics(isButton: true, isEnabled: true, hasTapAction: true, hasLongPressAction: true));
      expect(card.label, startsWith('Hall panel'), reason: 'P5: the picture carries the board name');
      expect(card.label.split('Hall panel').length, 2, reason: 'the name is read once');
      expect(tester.getSemantics(find.byKey(const ValueKey('home-add-board'))),
          isSemantics(label: 'Add a board', isButton: true));
      expect(tester.getSemantics(find.byKey(const ValueKey('home-quick-action-0'))),
          isSemantics(label: 'All ON', isButton: true));

      // a board added later (the radar) enters on its own; the old one is not replayed
      await addBoards(h.c, {kBedBoard: 'Bed panel'});
      await h.c.assignBoardToRoom(kBedBoard, kFav);
      await tester.pump();
      expect(entranceOpacity(tester, find.text('Bed panel')), 0.0);
      expect(entranceOpacity(tester, find.text('Hall panel')), 1.0);

      // P1: the quick action runs once per tap (not connected: its warning toast, no command)
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('All OFF'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Connect proxy node first'), findsOneWidget);
      await closeApp(tester, h.c);
      semantics.dispose();
    });

    testWidgets('G2: after an add from the + radar, Home shows the room the board went into', (tester) async {
      // no boards yet: without the plugin, the tile rebuild after provisioning waits for ever on a known node
      final semantics = tester.ensureSemantics();
      phone(tester);
      await openMemoryBoxes();
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await h.c.initHive();
      await addRoom(h.c, kKitchen, 'Kitchen');
      await tester.pumpWidget(appOf(h.c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.byKey(const ValueKey('home-tab-$kKitchen')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('No boards in this room'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-add-board')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(BleScanProvisionScreen), findsOneWidget, reason: 'one tap, one radar');
      expect(tester.widget<BleScanProvisionScreen>(find.byType(BleScanProvisionScreen)).roomId, kKitchen);
      await tester.pump(const Duration(milliseconds: 10));
      expect(h.c.isScanningUnprovisioned, isTrue);

      h.scan!.add(newBoard());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('KIPL-2M-D4E5F6'));
      for (var i = 0; i < 60 && !h.backend.scanning; i++) {
        await tester.pump(const Duration(seconds: 1)); // the node list reload after provisioning waits 20 s
      }
      expect(h.provisioned, [kUuid]);
      expect(h.c.getRoomForBoard(kUuid)!.id, kKitchen, reason: 'provision() put it into the open tab\'s room');
      await tester.tap(find.text('Cancel')); // "connecting to the board": setup finishes later
      for (var i = 0; i < 40 && find.text('Device Provisioned').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Device Provisioned'), findsOneWidget);
      // the plugin's node list would now list it
      h.c.provisionedNodes = [...h.c.provisionedNodes, ProvisionedMeshNode(kUuid)];
      // 1.4.0 (multi-add, C-80.7): the success dialog's "OK" is "Done" (beside "Add another")
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.byType(BleScanProvisionScreen), findsNothing);
      expect(tester.getSemantics(find.byKey(const ValueKey('home-tab-$kKitchen'))), isSemantics(isSelected: true));
      expect(tester.getSemantics(find.byKey(const ValueKey('home-tab-$kFav'))), isSemantics(isSelected: false));
      expect(find.text(h.c.getNodeDisplayName(kUuid)), findsOneWidget, reason: 'Favorites was shown before');
      expect(find.text('No boards in this room'), findsNothing);
      await closeApp(tester, h.c, wait: const Duration(seconds: 25)); // the node list reload of Home
      semantics.dispose();
    });

    /// R1: leaves the scan screen [screen] with Back while its scan runs; returns the errors reported meanwhile.
    /// The stop must be the one of 1.2.1 (scan off, "Scan again" state, hold ended, the stream cancelled once)
    /// and the listeners must hear it.
    Future<void> leaveWhileScanning(WidgetTester tester, ControllerHarness h, Type screen) async {
      final c = h.c;
      expect(find.byType(screen), findsOneWidget);
      expect(c.isScanningUnprovisioned, isTrue);
      expect(c.meshLink.scanHeld, isTrue);
      final cancelled = h.cancelledScans;
      final heard = <bool>[]; // isScanningUnprovisioned at each notification
      void listener() => heard.add(c.isScanningUnprovisioned);
      c.addListener(listener);
      final errors = await collectErrors(() async {
        Navigator.of(tester.element(find.byType(screen))).pop(); // Back, the scan still runs
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600)); // the pop transition; the screen's dispose stops it
        await tester.pump();
      });
      c.removeListener(listener);
      expect(errors.map((e) => e.exceptionAsString()), isEmpty,
          reason: 'before R1: "setState() or markNeedsBuild() called when widget tree was locked"');
      expect(find.byType(screen), findsNothing);
      expect(c.isScanningUnprovisioned, isFalse);
      expect(c.scanStopped, isTrue);
      expect(c.meshLink.scanHeld, isFalse);
      expect(h.cancelledScans, cancelled + 1);
      expect(heard, contains(false), reason: 'the listeners heard the stop (at the end of that frame)');
    }

    /// R1: Home follows the next change at once - a tab tap and a controller change each ask for a frame, and
    /// that one frame shows them (in release the lost notify left Home without frames for setState changes).
    Future<void> homeFollows(WidgetTester tester, MeshController c) async {
      await tester.tap(find.byKey(const ValueKey('home-tab-$kKitchen')));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(find.text('Kitchen panel'), findsOneWidget, reason: 'the other room\'s boards, after one frame');
      expect(find.text('Hall panel'), findsNothing);
      await c.updateNodeName(kKitchenBoard, 'Cook panel');
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(find.text('Cook panel'), findsOneWidget, reason: 'a controller change rebuilds Home');
    }

    testWidgets('R1: Back on the + radar while its scan runs - the scan stops as before, no notify in the locked '
        'tree, Home follows the next change', (tester) async {
      final h = await home(tester);
      await tester.tap(find.byKey(const ValueKey('home-add-board')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 10));
      await leaveWhileScanning(tester, h, BleScanProvisionScreen);
      await homeFollows(tester, h.c);
      await closeApp(tester, h.c);
    });

    testWidgets('R1: Back on Add Board ("Add board here") while its scan runs - the same', (tester) async {
      final h = await home(tester);
      await addRoom(h.c, 'room_e1', 'Empty');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('home-tab-room_e1')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('home-add-board-here')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await leaveWhileScanning(tester, h, AddBoardScreen);
      await homeFollows(tester, h.c);
      await closeApp(tester, h.c);
    });

    testWidgets('R3: "Moved to <room>" with Undo shows even when Home redraws during the move (the card has left '
        'the tab)', (tester) async {
      phone(tester);
      await openMemoryBoxes();
      final c = HeldMoveController();
      await c.initHive();
      await addBoards(c, {kHall: 'Hall panel', kKitchenBoard: 'Kitchen panel'});
      await c.assignBoardToRoom(kHall, kFav);
      await addRoom(c, kKitchen, 'Kitchen', boards: [kKitchenBoard]);
      await addRoom(c, kBedroom, 'Bedroom');
      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.byKey(const ValueKey('home-tab-$kKitchen')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.longPress(find.byKey(const ValueKey('home-board-$kKitchenBoard')));
      await tester.pump(const Duration(milliseconds: 500));

      final hold = Completer<void>();
      c.holdMove = hold;
      await tester.tap(find.byKey(const ValueKey('move-to-$kBedroom')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500)); // Home redraws while the move has not ended
      expect(c.getRoomForBoard(kKitchenBoard)!.id, kBedroom);
      expect(find.byKey(const ValueKey('home-board-$kKitchenBoard')), findsNothing, reason: 'the card left the tab');
      expect(find.text('Moved to Bedroom'), findsNothing, reason: 'the move has not ended yet');
      hold.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Moved to Bedroom'), findsOneWidget,
          reason: 'before R3 the toast used the card\'s own context, gone with the card: no toast, no Undo');
      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.getRoomForBoard(kKitchenBoard)!.id, kKitchen, reason: 'Undo moved it back');
      expect(find.text('Kitchen panel'), findsOneWidget);
      await closeApp(tester, c);
    });

    testWidgets('R4: a two-line name at a very large text size - the picture shrinks to nothing without an error '
        '(cacheWidth at least 1)', (tester) async {
      phone(tester);
      await openMemoryBoxes();
      final h = ControllerHarness();
      await h.c.initHive();
      await addBoards(h.c, {kHall: 'Hall panel by the door'});
      await h.c.assignBoardToRoom(kHall, kFav);
      final errors = await collectErrors(() async {
        await tester.pumpWidget(appOf(
            h.c,
            Builder(
                builder: (context) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(3)),
                    child: const HomeScreen()))));
        await tester.pump(const Duration(milliseconds: 800));
        expect(find.byType(ErrorWidget), findsNothing);
        final image = tester.widget<Image>(
            find.descendant(of: find.byKey(const ValueKey('board-picture-panel')), matching: find.byType(Image)));
        // 1.7.0: V2 caps Home's text scale at 1.2 - the picture keeps a size (it may not be 0 any more); what R4
        // guards stays: no error, a cacheWidth of at least 1
        expect(image.width, greaterThanOrEqualTo(0));
        expect((image.image as ResizeImage).width, greaterThanOrEqualTo(1));
        await closeApp(tester, h.c);
      });
      expect(errors.where((e) => e.exceptionAsString().contains('cacheWidth')), isEmpty,
          reason: 'before R4: "cacheWidth == null || cacheWidth > 0" is not true');
      // at this size the card (and other Home rows) overflow, as in 1.2.1 - nothing else may be reported
      expect(errors.where((e) => !e.exceptionAsString().contains('overflowed')).map((e) => e.exceptionAsString()),
          isEmpty);
    });
  });

  // ===============================================================================================
  group('P5 the board picture', () {
    test('board_panel.png (1x, 2.0x, 3.0x) replaces cartIcon.svg, a byte copy of Party_mood.svg (MD5 380b9dec...): '
        'the party popper is gone from the app', () {
      expect(File('assets/icons/cartIcon.svg').existsSync(), isFalse, reason: 'nothing used it after P5');
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
        final code = file.readAsStringSync().split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
        expect(code.contains('cartIcon'), isFalse, reason: file.path);
      }
      for (final (path, width) in [
        ('assets/icons/board_panel.png', 400),
        ('assets/icons/2.0x/board_panel.png', 800),
        ('assets/icons/3.0x/board_panel.png', 1144),
      ]) {
        final bytes = File(path).readAsBytesSync();
        expect(bytes.sublist(1, 4), 'PNG'.codeUnits, reason: path);
        final w = (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
        final h = (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
        expect(w, width, reason: path);
        expect((w / h - 1.9).abs(), lessThan(0.01), reason: 'the rockers, cropped to 1.9');
        expect(bytes.length, lessThan(120 * 1024), reason: '$path: not the 1.3 MB original');
      }
      expect(File('assets/icons/SwitchCartIcon.png').existsSync(), isFalse, reason: 'the original is not shipped');
    });
  });

  // ===============================================================================================
  group('P6 ON / OFF of one board', () {
    Future<TestController> boardPage(WidgetTester tester, List<LampElement> tiles, {String uuid = kKitchenBoard}) async {
      phone(tester);
      await openMemoryBoxes();
      final c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen panel', kBedBoard: 'Bed panel', kDoorInput: 'Door input'});
      c.inputNodes.setNodes([(kDoorInput, 0x0040)]);
      c.setTiles(tiles);
      c.answerOnOff();
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(uuid))));
      await tester.pump();
      return c;
    }

    // 1.7.0: V2's board bar draws its own text buttons (a pending one is dimmed and underlined); "enabled" = it takes a tap
    bool enabled(WidgetTester tester, String key) => tester
            .widget<GestureDetector>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(GestureDetector)).first)
            .onTap !=
        null;

    testWidgets('two tiles, one OFF-only: ON goes through our bulk path, the engine refuses ON for the OFF-only one; '
        'OFF switches both; a spinner while it runs', (tester) async {
      final lamp = lampTile(kKitchenBoard, 1, on: false);
      final fan = lampTile(kKitchenBoard, 2, offOnly: true, on: true);
      final other = lampTile(kBedBoard, 1, unicast: 0x20, on: false); // another board: never part of this bar
      final c = await boardPage(tester, [lamp, fan, other]);
      expect(find.byKey(const ValueKey('board-on')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('board-on')));
      await tester.pump();
      expect(enabled(tester, 'board-on'), isFalse, reason: 'V2: the running button is dimmed and takes no tap');
      expect(enabled(tester, 'board-off'), isFalse, reason: 'both wait');
      expect(c.bulkCalls.single, [(lamp, true), (fan, true)], reason: 'the All ON tiles of THIS board');
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.fake.texts({'onOffSet'}), ['onOffSet 0011 on'], reason: 'the OFF-only fan is refused by the engine');
      expect(enabled(tester, 'board-on'), isTrue, reason: 'done: tappable again');
      expect(lamp.onOff, isTrue);
      expect(find.textContaining('No answer'), findsNothing, reason: 'no toast when every tile switched');

      await tester.tap(find.byKey(const ValueKey('board-off')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.bulkCalls.last, [(lamp, false), (fan, false)]);
      expect(c.fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off', 'onOffSet 0012 off']);
      expect(fan.onOff, isFalse);
      expect(enabled(tester, 'board-on'), isTrue);
      await closeApp(tester, c);
    });

    testWidgets('no answer: our toast names the tile; link down: disabled', (tester) async {
      final lamp = lampTile(kKitchenBoard, 1, on: false);
      final c = await boardPage(tester, [lamp]);
      c.fake.onRequest = null; // the node does not answer
      await tester.tap(find.byKey(const ValueKey('board-on')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('No answer: Lamp 1.'), findsOneWidget, reason: 'the engine\'s problem text, as All ON');
      await tester.pump(const Duration(seconds: 4));

      c.link = ProxyConnectionState.disconnected;
      c.notifyAppListeners();
      await tester.pump();
      expect(enabled(tester, 'board-on'), isFalse);
      expect(enabled(tester, 'board-off'), isFalse);
      await closeApp(tester, c);
    });

    testWidgets('hidden for an Input Node and for a board with no switchable tile', (tester) async {
      final curtain = LampElement(
        nodeUuid: kBedBoard,
        nodeUnicastAddress: 0x20,
        elementIndex: 1,
        elementAddress: 0x21,
        deviceType: kDevCurtain,
        deviceNumber: 1,
        label: 'Curtain 1',
        hasLevel: true,
        levelSetOk: true,
        levelMin: 0,
        levelMax: 2,
        bindState: LampBindState.ready,
      );
      var c = await boardPage(tester, [curtain], uuid: kBedBoard);
      expect(find.text('Curtain 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('board-on')), findsOneWidget, reason: 'curtains now support the bottom ON/OFF bar');
      await closeApp(tester, c);

      c = await boardPage(tester, const [], uuid: kDoorInput);
      expect(find.text('Input module'), findsOneWidget);
      expect(find.byKey(const ValueKey('board-on')), findsNothing);
      await closeApp(tester, c);
    });

    testWidgets('R2: no bar = no bottomNavigationBar (Input Node, a board without a switchable tile): the page keeps '
        'its bottom safe area; a board with a switch has the bar', (tester) async {
      // a 48 dp system navigation bar (Android 15+ draws the app under it)
      tester.view.padding = const FakeViewPadding(bottom: 96);
      tester.view.viewPadding = const FakeViewPadding(bottom: 96);
      Widget? bottomBar() => tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar;
      // what the body's SafeArea pads under the page's scroll view
      double bottomPad() {
        final page = find.byType(SingleChildScrollView).first;
        final safe = find.ancestor(of: page, matching: find.byType(SafeArea)).first;
        return tester.getRect(safe).bottom - tester.getRect(page).bottom;
      }

      var c = await boardPage(tester, const [], uuid: kDoorInput);
      expect(find.text('Input module'), findsOneWidget);
      expect(bottomBar(), isNull, reason: 'before R2: a SizedBox.shrink() there removed the body\'s bottom padding');
      expect(bottomPad(), closeTo(48, 0.5), reason: 'the end of the page stays above the system bar');
      await closeApp(tester, c);

      final curtain = LampElement(
        nodeUuid: kBedBoard,
        nodeUnicastAddress: 0x20,
        elementIndex: 1,
        elementAddress: 0x21,
        deviceType: kDevCurtain,
        deviceNumber: 1,
        label: 'Curtain 1',
        hasLevel: true,
        levelSetOk: true,
        levelMin: 0,
        levelMax: 2,
        bindState: LampBindState.ready,
      );
      c = await boardPage(tester, [curtain], uuid: kBedBoard);
      expect(find.text('Curtain 1'), findsOneWidget);
      expect(bottomBar(), isNotNull, reason: 'curtains now have the bottom ON/OFF bar');
      await closeApp(tester, c);

      c = await boardPage(tester, [lampTile(kKitchenBoard, 1, on: false)]);
      expect(bottomBar(), isNotNull);
      expect(find.byKey(const ValueKey('board-on')), findsOneWidget);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('P7 DeviceTile icon', () {
    Future<void> pumpTile(WidgetTester tester, LampElement lamp, {bool reduceMotion = false}) => tester.pumpWidget(
          MaterialApp(
            builder: reduceMotion
                ? (context, child) =>
                    MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!)
                : null,
            home: Scaffold(body: SingleChildScrollView(child: DeviceTile(lamp: lamp, onToggle: (_) {}))),
          ),
        );

    Finder iconsInBadge() => find.descendant(of: find.byType(AppIconBadge), matching: find.byType(LampIconWidget));

    // 1.9.0 (GWE_V094_site_design.md L-8): 120 ms (was 250 ms: 0.95 at 125 ms, done at 275 ms)
    testWidgets('displayOn changes: the icon cross-fades and grows 0.9 -> 1.0 in 120 ms; the switch is unchanged',
        (tester) async {
      final lamp = tile(on: false);
      await pumpTile(tester, lamp);
      expect(iconsInBadge(), findsOneWidget);
      lamp.pendingOnOff = true; // the command's target shows
      await pumpTile(tester, lamp);
      expect(iconsInBadge(), findsNWidgets(2), reason: 'the old icon fades out while the new one comes in');
      final scale = find.descendant(of: find.byType(AppIconBadge), matching: find.byType(ScaleTransition));
      expect(tester.widget<ScaleTransition>(scale.last).scale.value, closeTo(0.9, 0.001));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.widget<ScaleTransition>(scale.last).scale.value, closeTo(0.95, 0.01));
      await tester.pump(const Duration(milliseconds: 75));
      expect(iconsInBadge(), findsOneWidget);
      expect(tester.widget<LampIconWidget>(iconsInBadge()).isOn, isTrue);
      expect(tester.widget<Switch>(find.byKey(const Key('tile-switch-17'))).value, isTrue);
    });

    testWidgets('reduced motion: the icon changes at once', (tester) async {
      final lamp = tile(on: false);
      await pumpTile(tester, lamp, reduceMotion: true);
      lamp.pendingOnOff = true;
      await pumpTile(tester, lamp, reduceMotion: true);
      expect(iconsInBadge(), findsOneWidget);
      expect(find.descendant(of: find.byType(AppIconBadge), matching: find.byType(ScaleTransition)), findsNothing);
    });
  });

  // ===============================================================================================
  group('P8 radar', () {
    testWidgets('while a board is added the other boards fade to 45 % and leave TalkBack; their taps stay ignored',
        (tester) async {
      final semantics = tester.ensureSemantics();
      phone(tester);
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await tester.pumpWidget(appOf(h.c, const BleScanProvisionScreen(roomId: kFav)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      h.scan!.add(newBoard());
      h.scan!.add(DiscoveredDevice(
        id: 'A1:B2:C3:00:00:B2',
        name: 'KIPL-2M-0000B2',
        serviceData: const {},
        manufacturerData: Uint8List(0),
        rssi: -60,
        serviceUuids: [Uuid.parse('1827')],
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      double opacityOf(String name) =>
          tester.widget<AnimatedOpacity>(find.ancestor(of: find.text(name), matching: find.byType(AnimatedOpacity)).first).opacity;
      expect(opacityOf('KIPL-2M-0000B2'), 1.0);
      expect(find.semantics.byLabel(RegExp('KIPL-2M-0000B2')), findsOne);

      await tester.tap(find.text('KIPL-2M-D4E5F6'));
      for (var i = 0; i < 60 && !h.backend.scanning; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(h.c.isProvisioning, isTrue);
      expect(opacityOf('KIPL-2M-0000B2'), 0.45);
      expect(opacityOf('KIPL-2M-D4E5F6'), 1.0, reason: 'the board being added stays clear');
      expect(find.semantics.byLabel(RegExp('KIPL-2M-0000B2')), findsNothing, reason: 'out of TalkBack while it waits');
      expect(find.semantics.byLabel(RegExp('KIPL-2M-D4E5F6')), findsOne);
      expect(find.text('KIPL-2M-0000B2'), findsOneWidget, reason: 'still on the radar');
      await tester.tap(find.text('KIPL-2M-0000B2'), warnIfMissed: false);
      await tester.pump();
      expect(h.provisioned, [kUuid], reason: 'the tap is ignored, as before');

      await tester.tap(find.text('Cancel'));
      // 1.4.0 (multi-add, C-80.7): the success dialog's "OK" is "Done" (beside "Add another")
      for (var i = 0; i < 40 && find.text('Done').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.tap(find.text('Done'));
      await tester.pump(const Duration(seconds: 25)); // the node list reload
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      h.c.dispose();
      await tester.pump();
      semantics.dispose();
    });
  });

  // ===============================================================================================
  group('Scenes (P2, P9, P10, P11)', () {
    final lampEntry = SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1);

    Future<TestController> scenes(WidgetTester tester, {bool reduceMotion = false, Size? size}) async {
      if (size == null) {
        phone(tester);
      } else {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
      }
      await openMemoryBoxes();
      final c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen panel'});
      c.setTiles([lampTile(kKitchenBoard, 1, on: false), lampTile(kKitchenBoard, 2, offOnly: true, on: false)]);
      c.answerOnOff();
      await c.sceneRepository.saveScene(
          SceneModel(id: 'scene_evening', name: 'Evening', order: 9, nodes: [SceneNode(nodeId: kKitchenBoard, lamps: [lampEntry])]));
      await tester.pumpWidget(appOf(c, const ScenesScreen(), reduceMotion: reduceMotion));
      return c;
    }

    Finder activate(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.text('Activate'));

    testWidgets('P10: a run that went right blinks the icon orange twice in 1 s; the spinner runs before', (tester) async {
      final c = await scenes(tester);
      await tester.pump(const Duration(milliseconds: 800));
      expect(badgeAlpha(tester, 'scene_evening'), closeTo(0.12, 0.01));
      await tester.tap(activate('scene_evening'));
      await tester.pump();
      expect(find.descendant(of: find.byKey(const ValueKey('scene_evening')), matching: find.text('Activating')),
          findsOneWidget);
      expect(await countBlinks(tester, 'scene_evening'), 2, reason: 'two pulses after the run ended');
      expect(badgeAlpha(tester, 'scene_evening'), closeTo(0.12, 0.01), reason: 'back to rest');
      expect(c.fake.texts({'onOffSet'}), ['onOffSet 0011 on']);
      await closeApp(tester, c);
    });

    testWidgets('P10: no blink when the run did not go right (no link: our toast)', (tester) async {
      final c = await scenes(tester);
      await tester.pump(const Duration(milliseconds: 800));
      c.fake.linkUp = false;
      await tester.tap(activate('scene_evening'));
      await tester.pump();
      expect(await countBlinks(tester, 'scene_evening'), 0);
      expect(find.text(SceneToastText.noLink), findsOneWidget);
      await closeApp(tester, c);
    });

    testWidgets('P10: reduced motion - a still orange tick for 1 s instead of the blink', (tester) async {
      final c = await scenes(tester, reduceMotion: true);
      await tester.pump();
      final tick = find.descendant(of: find.byKey(const ValueKey('scene_evening')), matching: find.byIcon(Icons.check_rounded));
      await tester.tap(activate('scene_evening'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200)); // the node answers at 150 ms
      await tester.pump();
      expect(tick, findsOneWidget);
      expect(badgeAlpha(tester, 'scene_evening'), 1.0);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tick, findsOneWidget, reason: 'still, for the whole second');
      await tester.pump(const Duration(milliseconds: 600));
      expect(tick, findsNothing);
      expect(badgeAlpha(tester, 'scene_evening'), closeTo(0.12, 0.01));
      await closeApp(tester, c);
    });

    testWidgets('P10: a mesh-scene recall every board confirmed blinks too; P2: a new scene enters on its own',
        (tester) async {
      final c = await scenes(tester);
      final service = OkRecallService(c.meshScenes);
      c.meshSceneOverride = service;
      await c.meshScenes.save(MeshSceneModel(id: 'mesh_movie', number: 1, name: 'Movie', members: [
        SceneNode(nodeId: kKitchenBoard, lamps: [lampEntry])
      ]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(entranceOpacity(tester, find.text('Movie')), anyOf(isNull, 1.0));
      // 1.8.0 (L-93.1): the mesh scene's button reads "Activate" (was "Recall") - "Turn off" while the scene is on
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('mesh_movie')), matching: find.text('Activate')));
      await tester.pump();
      expect(await countBlinks(tester, 'mesh_movie'), 2);
      expect(service.recalls, 1);
      await tester.pump(const Duration(seconds: 4)); // the success toast

      await c.sceneRepository.saveScene(SceneModel(id: 'scene_late', name: 'Late', order: -1));
      await tester.pump();
      expect(entranceOpacity(tester, find.text('Late')), 0.0, reason: 'the new scene enters');
      expect(entranceOpacity(tester, find.text('Evening')), anyOf(isNull, 1.0), reason: 'the others are not replayed');
      await closeApp(tester, c);
    });

    testWidgets('P2 + P9: the editor\'s cards enter; the row (checkbox, label, OFF-only note) is one tap target on our '
        'add / remove code, read as "<label>, checkbox, checked"', (tester) async {
      final semantics = tester.ensureSemantics();
      phone(tester);
      await openMemoryBoxes();
      final c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen panel'});
      c.setTiles([lampTile(kKitchenBoard, 1, on: false), lampTile(kKitchenBoard, 2, offOnly: true, on: false)]);
      final scene = SceneModel(id: 'scene_evening', name: 'Evening', nodes: [
        SceneNode(nodeId: kKitchenBoard, lamps: [SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1)])
      ]);
      await tester.pumpWidget(appOf(c, EditSceneScreen(scene: scene)));
      await tester.pump();
      expect(entranceOpacity(tester, find.text('Lamp 1')), lessThan(1.0), reason: 'P2: the board card enters');
      await tester.pump(const Duration(milliseconds: 800));

      final key = RoomModel.normalizeUuid(kKitchenBoard);
      final lampRow = find.byKey(ValueKey('scene-tile-$key-0'));
      final fanRow = find.byKey(ValueKey('scene-tile-$key-1'));
      expect(tester.getSemantics(lampRow),
          isSemantics(label: 'Lamp 1', hasCheckedState: true, isChecked: true, hasTapAction: true, isButton: false));

      await tester.tap(find.text('Lamp 1')); // the label
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Not included'), findsNWidgets(2), reason: 'the lamp left the scene');
      expect(tester.getSemantics(lampRow), isSemantics(label: 'Lamp 1', hasCheckedState: true, isChecked: false));

      await tester.tap(find.text('OFF only (use its slider to switch it on)')); // the note
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSemantics(fanRow), isSemantics(hasCheckedState: true, isChecked: true));
      expect(find.text('Not included'), findsOneWidget);
      expect(find.text('OFF'), findsOneWidget, reason: 'an OFF-only device joins at OFF (our rule)');

      // the checkbox itself (the row takes the tap): the same code, once
      await tester.tap(find.byType(Checkbox).first, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSemantics(lampRow), isSemantics(isChecked: true));
      expect(find.text('Not included'), findsNothing);
      await closeApp(tester, c);
      semantics.dispose();
    });

    testWidgets('R5: each scene-editor row is ONE keyboard focus stop (the checkbox is not a second one)',
        (tester) async {
      phone(tester);
      await openMemoryBoxes();
      final c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen panel'});
      c.setTiles([lampTile(kKitchenBoard, 1, on: false), lampTile(kKitchenBoard, 2, offOnly: true, on: false)]);
      final scene = SceneModel(id: 'scene_evening', name: 'Evening', nodes: [
        SceneNode(nodeId: kKitchenBoard, lamps: [SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1)])
      ]);
      await tester.pumpWidget(appOf(c, EditSceneScreen(scene: scene)));
      await tester.pump(const Duration(milliseconds: 800));
      final key = RoomModel.normalizeUuid(kKitchenBoard);
      final lampRow = find.byKey(ValueKey('scene-tile-$key-0'));
      final fanRow = find.byKey(ValueKey('scene-tile-$key-1'));
      expect(find.descendant(of: lampRow, matching: find.byType(Checkbox)), findsOneWidget, reason: 'still drawn');
      expect(focusStops(lampRow), hasLength(1), reason: 'before R5: the row and its checkbox (two Tab stops)');
      expect(focusStops(fanRow), hasLength(1));

      // Tab from the row goes on, not into the row's own checkbox; Enter on the row toggles it once
      final row = focusStops(lampRow).single;
      row.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final next = FocusManager.instance.primaryFocus;
      expect(next, isNot(same(row)));
      expect(find.descendant(of: lampRow, matching: find.byElementPredicate((e) => identical(e, next?.context))),
          findsNothing, reason: 'the next stop is outside the row');
      row.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Not included'), findsNWidgets(2), reason: 'the lamp left the scene (one toggle)');
      await closeApp(tester, c);
    });

    testWidgets('P11: at most 700 px wide and centred on a tablet - Scenes page, scene editor (Save the same width), '
        'mesh-scene editor', (tester) async {
      final c = await scenes(tester, size: const Size(1280, 800));
      await tester.pump(const Duration(milliseconds: 800));
      final card = tester.getRect(find.byKey(const ValueKey('scene_evening')));
      expect(card.width, lessThanOrEqualTo(kContentMaxWidth));
      expect(card.center.dx, closeTo(640, 0.5));

      await tester.pumpWidget(appOf(c, const EditSceneScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      final name = tester.getRect(find.byKey(const ValueKey('scene-name-card')));
      final save = tester.getRect(find.byKey(const ValueKey('scene-save')));
      expect(name.width, lessThanOrEqualTo(kContentMaxWidth));
      expect(name.center.dx, closeTo(640, 0.5));
      expect(save.width, kContentMaxWidth, reason: 'the Save button is as wide as the content');
      expect(save.center.dx, closeTo(640, 0.5));

      await tester.pumpWidget(appOf(c, const MeshSceneEditorScreen()));
      await tester.pump(const Duration(milliseconds: 300));
      final field = tester.getRect(find.byType(TextField));
      expect(field.width, kContentMaxWidth);
      expect(field.center.dx, closeTo(640, 0.5));
      expect(tester.getRect(find.byKey(const ValueKey('mesh-scene-save'))).width, kContentMaxWidth);

      // a phone keeps its 16 px margins
      expect(contentSidePadding(392, side: 16), 16);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('G1 deleting a room', () {
    testWidgets('its boards move to Favorites (stored), no duplicates; Favorites cannot be deleted', (tester) async {
      await openMemoryBoxes();
      final c = TestController();
      await c.initHive();
      await addBoards(c, {kHall: 'Hall panel', kKitchenBoard: 'Kitchen panel', kDoorInput: 'Door input'});
      await c.assignBoardToRoom(kHall, kFav);
      await addRoom(c, kKitchen, 'Kitchen', boards: [kKitchenBoard, kDoorInput, kHall.toUpperCase()]);
      expect(await c.deleteRoom(kKitchen), 2, reason: 'the Hall panel was in Favorites already');
      expect(c.rooms.map((r) => r.id), [kFav]);
      expect(c.getRoomForBoard(kKitchenBoard)!.id, kFav);
      expect(c.getRoomForBoard(kDoorInput)!.id, kFav);
      expect(c.getBoardsForRoom(kFav).map((n) => n.uuid), [kHall, kKitchenBoard, kDoorInput]);
      expect(Hive.box<Map>(kRoomBox).containsKey(kKitchen), isFalse);
      await c.loadRooms(); // what the next start reads
      expect(c.getRoomForBoard(kKitchenBoard)!.id, kFav);
      expect(c.rooms.single.boardUuids.where((u) => RoomModel.normalizeUuid(u) == RoomModel.normalizeUuid(kHall)),
          hasLength(1));
      expect(await c.deleteRoom(kFav), 0);
      expect(c.rooms.single.id, kFav);
      c.dispose();
      await Hive.close();
    });

    testWidgets('R6: the count (and so the toast) is of the boards in the network only; a stale UUID still moves, '
        'silently', (tester) async {
      await openMemoryBoxes();
      final c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen panel'});
      // kept by a re-add that failed (removeNode with keepRoom), or an old entry: not a node of the network now
      const stale = '00000000-0000-1000-8000-0000000000d9';
      const staleOnly = '00000000-0000-1000-8000-0000000000da';
      List<Object?> storedFavorites() => Hive.box<Map>(kRoomBox).get(kFav)!['boardUuids'] as List<Object?>;

      await addRoom(c, kKitchen, 'Kitchen', boards: [kKitchenBoard, stale]);
      final moved = await c.deleteRoom(kKitchen);
      expect(moved, 1, reason: 'before R6: 2 - Favorites gains one card on Home');
      expect(roomDeletedText('Kitchen', moved), 'Room "Kitchen" deleted - its board is now in Favorites');
      expect(c.getBoardsForRoom(kFav).map((n) => n.uuid), [kKitchenBoard]);
      expect(storedFavorites(), containsAll(<String>[kKitchenBoard, stale]),
          reason: 'the stale UUID moves too (a later re-add keeps its room)');

      await addRoom(c, kBedroom, 'Bedroom', boards: [staleOnly]);
      expect(await c.deleteRoom(kBedroom), 0, reason: 'no board of the network moved');
      expect(roomDeletedText('Bedroom', 0), 'Room "Bedroom" deleted');
      expect(storedFavorites(), contains(staleOnly), reason: 'stored all the same');
      expect(Hive.box<Map>(kRoomBox).containsKey(kBedroom), isFalse);
      c.dispose();
      await Hive.close();
    });
  });
}
