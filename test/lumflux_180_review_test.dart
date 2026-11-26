// lumflux_180_review_test.dart - Lumflux Swift 1.8.0 review fixes (29-Oct-2026, review lumflux_180 of the GreatWhite
// release, GWE_V093_design.md L-93.2 .. L-93.6):
//   1 L180-1 (BLOCKER) the AD IO room link after a session connect (a module configured by 1.7.0, its cache 0.4.0 or
//     0.3.0), after its provisioning, and the room set-up page's Retry - on the controller's PRODUCTION wiring
//     (MeshController.createSession builds the session on the test's fakes, the constructor wires it); re-review
//     RV-L180-N1: provision() itself through step 9 (ProvisionTestController) and a configuration run of a module the
//     tile rebuild has not listed yet (_onSessionConfigured by its composition);
//   2 L180-2 a board's ON / OFF bar switches its key-only lamps at their owners;
//   3 L180-3 / X7 the input page's room-action rows and the test toasts;
//   4 L180-4 the master toast; L180-5 the services line; L180-6 the recipes keep the debounce;
//   5 L180-8 the fake IO's channel check of event 9, the production engine hook; L180-9 the balcony test runs its
//     rules; X6 the old-firmware line; X9 the master note.
// Proved by mutations that put the code before the fixes (refs/snapshots/impl) back or break the new rule, each of which
// makes this file fail (Tests/build/session_20261029_gwe/work_lumflux/mutate_180_review.py, mutations_180_review.txt);
// N2: every failing test on an assertion (roomGroup expects the group, no '!' of a null).

import 'dart:async';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/kipl_hotel.dart';
import 'package:ble_mesh_app/mesh/mesh_groups.dart';
import 'package:ble_mesh_app/mesh/mesh_link.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/board_on_off_bar.dart';
import 'package:ble_mesh_app/views/input/input_channel_screen.dart';
import 'package:ble_mesh_app/views/input/input_widgets.dart';
import 'package:ble_mesh_app/views/input/room_input_setup_screen.dart';
import 'package:ble_mesh_app/widgets/app_toast.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show BleMeshManager, ProvisionedMeshNode;

import 'fake_input_node.dart';
import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show addRoom, appOf, closeApp, openMemoryBoxes, phone;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show dpRequests, hotelController, kK, kP, kUK, kUP;
import 'lumflux_160_test.dart' show IoHarness, hex, ioApp, ioController, kIo, kUIo;
import 'lumflux_180_test.dart' show kIoOldFw, kIoRoomFw, v093Board;
import 'mesh_link_test.dart' show FakeLinkBackend, advert;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels, uuidBytes;
import 'segoe_font.dart';

const String kGuest = 'room_g1';

/// A [RoomTestController] whose after-connect session and input-node service run on its FakeMeshRequests: the
/// session comes from the controller's own factory hook ([MeshController.createSession]) and gets the constructor's
/// PRODUCTION wiring (onConfigured, onInputNodeReady); [inputNodes] is the one the controller's room link asks.
/// [active]: the boards that count as active (null: the session decides).
class ReviewController extends RoomTestController {
  ReviewController() : super();

  final MapInputNodeBackend ioBackend = MapInputNodeBackend();

  late final InputNodeService ioService = InputNodeService(
    requests: fake,
    configStore: store,
    backend: ioBackend,
    linkUp: () => link == ProxyConnectionState.connected,
  );

  @override
  InputNodeService get inputNodes => ioService;

  @override
  MeshLinkSession createSession() => MeshLinkSession(
        requests: fake,
        configurator: NodeConfigurator(requests: fake, store: store),
        nodeUuids: () async => [for (final n in provisionedNodes) n.uuid],
      );

  Set<String>? active;

  @override
  bool isNodeActive(String nodeUuid) => active?.contains(normalizeNodeUuid(nodeUuid)) ?? super.isNodeActive(nodeUuid);
}

Future<ReviewController> reviewController() async {
  await openMemoryBoxes();
  final c = ReviewController();
  await c.initHive();
  return c;
}

/// The site case of L180-1: an AD IO Module configured by 1.7.0 (its record complete), in room "Guest 101", its cache
/// saying [cachedFw] (1.7.0 kept 'fw'), the module itself running [moduleFw]; the start-up tile rebuild listed it.
Future<(ReviewController, FakeInputNode)> configuredIo({required List<int> cachedFw, List<int> moduleFw = kIoRoomFw}) async {
  final c = await reviewController();
  c.fake.addNode(inputFakeNode(uuid: kIo, unicast: kUIo));
  final node = FakeInputNode(unicast: kUIo, firmware: moduleFw)..attach(c.fake);
  final key = kIo.replaceAll('-', '').toLowerCase();
  await c.ioBackend.write(key, {'v': 1, 'uuid': key, 'fw': List<int>.of(cachedFw)});
  await c.store.ensureGeneration(kIo, kUIo);
  await c.store.setConfigComplete(kIo, true);
  await c.updateNodeName(kIo, 'KIPL-IO-A1B2C3');
  await addRoom(c, kGuest, 'Guest 101', boards: [kIo]);
  c.provisionedNodes = [ProvisionedMeshNode(kIo)];
  c.inputNodes.setNodes([(kIo, kUIo)]);
  return (c, node);
}

/// What MeshLink does when the proxy link comes up: the connected event (its link epochs), then the session.
void connect(MeshController c) {
  c.meshLink.onEvent!(const MeshLinkEvent(MeshLinkEventType.connected, 'Guest 101 panel'));
  unawaited(c.session.onConnected());
}

/// The group of "Guest 101". The room gets it at its first room link (ensureRoomGroup): none means no room link ran -
/// an expectation, so such a test fails on an assertion, not on the null check.
int roomGroup(MeshController c) {
  final group = c.rooms.firstWhere((r) => r.id == kGuest).groupAddress;
  expect(group, isNotNull, reason: 'the room has no group: no room link ran');
  return group!;
}

String ioOverwrite(int group) => 'overwrite ${h4(kUIo)} ${modelHex(kInputVendorModelId)} = ${h4(group)}';

/// The Android device id of the new AD IO Module (the radar's tile, then its proxy).
const String kIoDeviceId = 'A1:B2:C3:00:00:A6';

/// The plugin's channel of the module the provisioning hook returns (step 7 asks it for its unicast address).
const MethodChannel kIoNodeChannel = MethodChannel('fr.dooz.nordic_nrf_mesh/provisioned_mesh_node/$kIo/methods');

/// The new module's 0x1827 advert (its device UUID in the service data).
DiscoveredDevice newIo() => DiscoveredDevice(
      id: kIoDeviceId,
      name: 'KIPL-IO-0000A6',
      serviceData: {Uuid.parse('1827'): Uint8List.fromList([...uuidBytes(kIo), 0x00, 0x00])},
      manufacturerData: Uint8List(0),
      rssi: -50,
      serviceUuids: [Uuid.parse('1827')],
    );

/// RV-L180-N1: a MeshController that runs provision() itself - the scan for new boards, the permissions, Bluetooth
/// and the plugin's provisioning (the provisionNode hook) scripted, the proxy link on a FakeLinkBackend ([proxies]);
/// the configuration of step 9 (its [configurator]), the room link and the module's INFO on [fake]. The plugin's node
/// list is not there in a host test: [provisionedNodes] stays as the test sets it, so the session of the connect does
/// not list the new module and step 9 is the only room link.
class ProvisionTestController extends MeshController {
  factory ProvisionTestController() => ProvisionTestController._(FakeLinkBackend(() => Duration.zero),
      StreamController<BleStatus>.broadcast(), StreamController<DiscoveredDevice>.broadcast(), <String>[]);

  ProvisionTestController._(this.proxies, this.ble, this.scan, this.provisioned)
      : super(
          store: NodeConfigStore(MapNodeConfigBackend()),
          inputBackend: MapInputNodeBackend(),
          meshSceneBackend: MapMeshSceneBackend(),
          linkBackend: proxies,
          bleStatusStream: ble.stream,
          newBoardScan: () => scan.stream,
          unprovisionedScan: () => scan.stream,
          askPermissions: () async => null,
          checkPermissions: () async => null,
          provisionNode: (device, uuid, events) async {
            provisioned.add(uuid);
            return ProvisionedMeshNode(uuid);
          },
          groupBackend: MapGroupBackend(),
          roomLinkSupported: true,
        );

  final FakeLinkBackend proxies;
  final StreamController<BleStatus> ble;
  final StreamController<DiscoveredDevice> scan;

  /// The UUIDs the provisioning hook was called for.
  final List<String> provisioned;

  late final FakeMeshRequests fake = FakeMeshRequests(elapsed: () => Duration.zero);
  late final NodeConfigurator _configurator = NodeConfigurator(requests: fake, store: store);
  late final InputNodeService ioService = InputNodeService(
    requests: fake,
    configStore: store,
    backend: MapInputNodeBackend(),
    linkUp: () => proxyState == ProxyConnectionState.connected,
  );

  @override
  MeshRequests get meshRequests => fake;

  @override
  NodeConfigurator get configurator => _configurator;

  @override
  InputNodeService get inputNodes => ioService;

  @override
  MeshLinkSession createSession() => MeshLinkSession(
        requests: fake,
        configurator: configurator,
        nodeUuids: () async => [for (final n in provisionedNodes) n.uuid],
      );

  /// The room link's requests (Add, Delete, Overwrite, Delete All).
  List<String> sent() => fake.texts({'subscribe', 'unsubscribe', 'overwrite', 'unsubscribeAll'});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // the BLE singletons start here, outside every test zone (their start-up timer must not belong to a widget test)
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(loadSegoeUi);
  setUp(() {
    answers.clear();
    mockPluginChannels(messenger);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });
  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  // ===============================================================================================================
  group('1 L180-1 the AD IO room link runs after every connect, after provisioning, and on Retry', () {
    testWidgets('a complete IO record, cached firmware 0.4.0, in a real room: a session connect sends exactly one '
        'Subscription Overwrite of 02E50002 = the room group - "Room link: on"', (tester) async {
      final (c, _) = await configuredIo(cachedFw: kIoRoomFw);
      expect(c.sent(), isEmpty, reason: 'nothing before the connect');
      connect(c);
      await settle(tester, seconds: 5);
      final group = roomGroup(c);
      expect(c.sent(), [ioOverwrite(group)]);
      expect(c.inputRoomLinkStatusOf(kIo).text, 'Room link: on (group ${meshHex(group)})');
      // the next connect: the link is on - nothing more is sent
      connect(c);
      await settle(tester, seconds: 5);
      expect(c.sent(), [ioOverwrite(group)]);
      await closeApp(tester, c);
    });

    testWidgets('cached firmware 0.3.0 (the module was updated over the air), INFO_STATUS 0.4.0 at the connect: the '
        'firmware is asked again - one Overwrite, "Room link: on"', (tester) async {
      final (c, _) = await configuredIo(cachedFw: kIoOldFw, moduleFw: kIoRoomFw);
      expect(c.inputRoomLinkStatusOf(kIo).text, 'Room link: needs AD IO firmware 0.4.0', reason: 'the cache says 0.3.0');
      connect(c);
      await settle(tester, seconds: 5);
      final group = roomGroup(c);
      expect(c.sent(), [ioOverwrite(group)]);
      expect(c.inputNodes.stateOf(kIo)!.firmware, kIoRoomFw);
      expect(c.inputRoomLinkStatusOf(kIo).text, 'Room link: on (group ${meshHex(group)})');
      await closeApp(tester, c);
    });

    testWidgets('cached 0.4.0 but the module answers 0.3.0 (downgraded): nothing is sent, "needs AD IO firmware 0.4.0"',
        (tester) async {
      final (c, _) = await configuredIo(cachedFw: kIoRoomFw, moduleFw: kIoOldFw);
      connect(c);
      await settle(tester, seconds: 5);
      expect(c.sent(), isEmpty);
      expect(c.inputRoomLinkStatusOf(kIo).text, 'Room link: needs AD IO firmware 0.4.0');
      await closeApp(tester, c);
    });

    test('firmwareOf(fresh): a firmware older than 0.4.0 or not heard since the last connect is asked again; without '
        'an answer the one known stays; not fresh (the set-ups): the one known', () {
      fakeAsync((async) {
        final h = IoHarness(async, fw: kIoRoomFw);
        h.state.firmware = kIoRoomFw; // the cache of an earlier app start
        expect(h.state.firmwareEpoch, -1);
        expect(h.run(() => h.service.firmwareOf(kIo)), kIoRoomFw);
        expect(h.vendor(), isEmpty, reason: 'not fresh: the cache');
        expect(h.run(() => h.service.firmwareOf(kIo, fresh: true)), kIoRoomFw);
        expect(h.vendor(), ['e4'], reason: 'not heard in this link epoch: INFO_GET');
        h.run(() => h.service.firmwareOf(kIo, fresh: true));
        expect(h.vendor().length, 1, reason: 'heard in this epoch, 0.4.0: not asked again');
        h.service.linkEpoch++; // a new connect
        h.node.firmware = kIoOldFw;
        expect(h.run(() => h.service.firmwareOf(kIo, fresh: true)), kIoOldFw);
        expect(h.vendor().length, 2);
        h.node.firmware = kIoRoomFw; // updated over the air, same connect
        expect(h.run(() => h.service.firmwareOf(kIo, fresh: true)), kIoRoomFw, reason: 'below 0.4.0: asked every time');
        h.service.linkEpoch++;
        h.node.silent = true;
        expect(h.run(() => h.service.firmwareOf(kIo, fresh: true)), kIoRoomFw, reason: 'no answer: the one known');
        expect(h.vendor().skip(3).toSet(), {'e4', 'de'}, reason: 'INFO_GET, then DIAG_GET');
        expect(h.vendor()[3], 'e4');
        h.service.dispose();
      });
    });

    testWidgets('a module just provisioned (not listed yet): the configuration ended without a stop - its room link at '
        'once (linkProvisionedNode)', (tester) async {
      final c = await reviewController();
      c.fake.addNode(inputFakeNode(uuid: kIo, unicast: kUIo));
      FakeInputNode(unicast: kUIo, firmware: kIoRoomFw).attach(c.fake);
      await c.store.ensureGeneration(kIo, kUIo);
      await c.store.setConfigComplete(kIo, true);
      await addRoom(c, kGuest, 'Guest 101', boards: [kIo]);
      c.provisionedNodes = [ProvisionedMeshNode(kIo)];
      expect(c.isInputNode(kIo), isFalse, reason: 'the tile rebuild has not listed it yet');
      KiplComposition? comp;
      unawaited(loadNodeComposition(c.fake, kIo).then((x) => comp = x));
      await tester.pump();
      final result = NodeConfigResult(
        uuid: kIo,
        unicast: kUIo,
        isKipl: false,
        complete: true,
        health: NodeHealth.ok,
        stop: ConfigStop.none,
        stepsDone: 3,
        stepsTotal: 3,
        requests: 3,
        composition: comp,
      );
      RoomLinkStatus? status;
      unawaited(c.linkProvisionedNode(kIo, result).then((s) => status = s));
      await settle(tester, seconds: 5);
      final group = roomGroup(c);
      expect(c.sent(), [ioOverwrite(group)]);
      expect(status?.text, 'Room link: on (group ${meshHex(group)})');
      expect(c.isInputNode(kIo), isTrue, reason: 'listed for its firmware question');
      await closeApp(tester, c);
    });

    testWidgets('RV-L180-N1: provision() of an AD IO Module into "Guest 101" - the plugin\'s provisioning (hook), the '
        'connect, step 9\'s configuration ends without a stop: exactly one Overwrite of 02E50002 = the room group',
        (tester) async {
      await openMemoryBoxes();
      final c = ProvisionTestController();
      messenger.setMockMethodCallHandler(kIoNodeChannel, (call) async => call.method == 'unicastAddress' ? kUIo : null);
      addTearDown(() => messenger.setMockMethodCallHandler(kIoNodeChannel, null));
      c.networkLoaded = true;
      c.ble.add(BleStatus.ready);
      await c.initHive();
      // what the module answers once it is in the network (its AD IO composition, firmware 0.4.0)
      c.fake.addNode(inputFakeNode(uuid: kIo, unicast: kUIo));
      FakeInputNode(unicast: kUIo, firmware: kIoRoomFw).attach(c.fake);
      await addRoom(c, kGuest, 'Guest 101');
      unawaited(c.startUnprovisionedScan());
      await tester.pump(const Duration(milliseconds: 10));
      c.scan.add(newIo());
      await tester.pump();
      ProvisionResult? result;
      unawaited(c.provision(c.unprovisionedDevices.values.single, roomId: kGuest).then((r) => result = r));
      for (var i = 0; i < 60 && !c.proxies.scanning; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(c.provisioned, [kIo]);
      expect(c.sent(), isEmpty, reason: 'nothing before step 9 (the module is not in the node list yet)');
      c.proxies.advertise(advert(kIoDeviceId)); // step 8: the new module as proxy
      for (var i = 0; i < 60 && result == null; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(result, ProvisionResult.ok, reason: c.provisioningStatusText);
      expect(c.store.record(kIo)!.configComplete, isTrue);
      expect(c.sent().where((s) => s.startsWith('overwrite ')), hasLength(1), reason: 'step 9: the room link');
      final group = roomGroup(c);
      expect(c.sent(), [ioOverwrite(group)]);
      // the module confirmed it (the page's "Room link: on" also needs the firmware the step-10 tile rebuild drops
      // here: the plugin lists no node in a host test)
      expect(c.store.record(kIo)!.roomLink.exactListOf(kInputVendorModelId), {group});
      await closeApp(tester, c, wait: const Duration(seconds: 25));
      await c.scan.close();
      await c.ble.close();
    });

    // RV-L180-N1: a module the tile rebuild has not listed yet whose configuration run of the connect ends complete,
    // one test per case (the N2 check: R8 must fail both) - [completeBefore] false: its set-up unfinished at the add;
    // true: complete, but the phone holds no composition
    Future<void> notListedYet(WidgetTester tester, {required bool completeBefore}) async {
      final c = await reviewController();
      c.fake.addNode(inputFakeNode(uuid: kIo, unicast: kUIo, composition: !completeBefore));
      FakeInputNode(unicast: kUIo, firmware: kIoRoomFw).attach(c.fake);
      await c.store.ensureGeneration(kIo, kUIo);
      if (completeBefore) await c.store.setConfigComplete(kIo, true);
      await addRoom(c, kGuest, 'Guest 101', boards: [kIo]);
      c.provisionedNodes = [ProvisionedMeshNode(kIo)];
      expect(c.isInputNode(kIo), isFalse, reason: 'the tile rebuild has not listed it');
      connect(c);
      await settle(tester, seconds: 10);
      expect(c.store.record(kIo)!.configComplete, isTrue, reason: 'complete before: $completeBefore');
      expect(c.sent(), hasLength(1), reason: 'onConfigured: an input node by its composition ($completeBefore)');
      final group = roomGroup(c);
      expect(c.sent(), [ioOverwrite(group)]);
      expect(c.inputRoomLinkStatusOf(kIo).text, 'Room link: on (group ${meshHex(group)})');
      await closeApp(tester, c);
    }

    testWidgets('RV-L180-N1: a module the tile rebuild has not listed yet, its set-up unfinished at the add - the '
        'connect\'s configuration run ends complete: its room link by the run\'s composition, exactly one Overwrite',
        (tester) => notListedYet(tester, completeBefore: false));

    testWidgets('RV-L180-N1: a module the tile rebuild has not listed yet, complete but the phone holds no '
        'composition - the connect\'s configuration run ends complete: its room link by the run\'s composition, '
        'exactly one Overwrite', (tester) => notListedYet(tester, completeBefore: true));

    testWidgets('the room set-up page: "Retry" while the link is pending (the Overwrite got no answer) - a tap sends it '
        'again, "Room link: on"', (tester) async {
      phone(tester);
      final (c, _) = await configuredIo(cachedFw: kIoRoomFw);
      c.fake.onSubscriptionOverwrite = (element, model, group) => null; // the module does not answer
      connect(c);
      await settle(tester, seconds: 20);
      expect(c.inputRoomLinkStatusOf(kIo).phase, RoomLinkPhase.pending);
      await tester.pumpWidget(appOf(c, const RoomInputSetupScreen(nodeUuid: kIo, kind: RoomInputKind.twoWay)));
      await settle(tester, seconds: 2);
      expect(find.textContaining('Room link: pending'), findsOneWidget);
      expect(find.byKey(const ValueKey('room-input-link-retry')), findsOneWidget);
      c.fake.onSubscriptionOverwrite = null; // it answers again
      final before = c.sent().length;
      await tester.tap(find.byKey(const ValueKey('room-input-link-retry')));
      await settle(tester, seconds: 5);
      final group = roomGroup(c);
      expect(c.sent().skip(before), [ioOverwrite(group)]);
      expect(find.text('Room link: on (group ${meshHex(group)})'), findsOneWidget);
      expect(find.byKey(const ValueKey('room-input-link-retry')), findsNothing, reason: 'on: nothing to retry');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('2 L180-2 the board ON / OFF bar maps key-only tiles to their owners', () {
    Future<RoomTestController> room({bool keyOnlyBoard = false}) async {
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 0), (kDevSwitch, 3, 1), (kDevSwitch, 4, 1),
        (kDevSwitch, 9, kMapModuleNoRelay)]), 'Living left');
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 9, 0), (kDevScene, 1, 7)]), 'Living right');
      await c.addBoard(v080Board(kC, kUC, [(kDevSwitch, 9, kMapModuleNoRelay)]), 'Hall');
      await addRoom(c, kGuest, 'Guest 101', boards: [kA, kB, kC]);
      c.setTiles([
        ...[for (final t in tilesA()) t..onOff = true],
        ...[for (final t in tilesB()) t..onOff = true],
        tile(kC, kUC, 1, number: 9, module: kMapModuleNoRelay, on: true),
      ]);
      c.answerOnOff();
      return c;
    }

    testWidgets('board A\'s OFF: its own lamps and lamp 9 at its owner on B (not A\'s key-only element); a board whose '
        'only load is key-only keeps its bar; All OFF still switches lamp 9 once', (tester) async {
      final c = await room();
      final a = boardOnOffTargets(c, kA, false);
      expect([for (final (t, on) in a) (h4(t.elementAddress), on)],
          [for (final e in [kUA + 1, kUA + 2, kUA + 3, kUA + 4, kUB + 1]) (h4(e), false)]);
      expect([for (final (t, _) in boardOnOffTargets(c, kC, true)) h4(t.elementAddress)], [h4(kUB + 1)],
          reason: 'Hall\'s key-only lamp 9 = the owner\'s element');
      expect(hasBoardOnOffBar(c, kC), isTrue, reason: '1.7.0 had the bar: its key switched lamp 9 over the room link');
      expect([for (final (t, _) in boardOnOffTargets(c, kB, true)) h4(t.elementAddress)], [h4(kUB + 1)],
          reason: 'the owner board: its own tile once (its scene is no load)');
      // L-93.3 unchanged: All ON / OFF leave the key-only tiles out (the owner is in their list)
      expect([for (final l in c.switchableLamps) h4(l.elementAddress)].where((e) => e == h4(kUB + 1)).length, 1);
      expect(c.switchableLamps.any((l) => l.elementAddress == kUA + 5 || l.elementAddress == kUC + 1), isFalse);

      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump(const Duration(milliseconds: 900));
      await tester.tap(find.byKey(const ValueKey('board-off')));
      await settle(tester, seconds: 2);
      final sets = c.fake.texts({'onOffSet'});
      expect(sets.where((s) => s == 'onOffSet ${h4(kUB + 1)} off').length, 1, reason: 'lamp 9 once, at its owner');
      expect(sets.any((s) => s.startsWith('onOffSet ${h4(kUA + 5)}')), isFalse, reason: 'not the key-only element');
      expect(sets.toSet(), {for (final e in [kUA + 1, kUA + 2, kUA + 3, kUA + 4, kUB + 1]) 'onOffSet ${h4(e)} off'});
      await closeApp(tester, c);
    });

    testWidgets('two key-only tiles of one board for the same lamp: its owner once', (tester) async {
      final c = await room();
      c.setTiles([...c.lamps, tile(kA, kUA, 6, number: 9, module: kMapModuleNoRelay, on: true)]);
      expect([for (final (t, _) in boardOnOffTargets(c, kA, false)) h4(t.elementAddress)],
          [for (final e in [kUA + 1, kUA + 2, kUA + 3, kUA + 4, kUB + 1]) h4(e)]);
      await closeApp(tester, c, wait: Duration.zero);
    });
  });

  // ===============================================================================================================
  group('3 L180-3 / X7 room-action rows and test toasts', () {
    test('the target texts: the picker\'s name, else the param word; the door\'s entrance light or "no light"', () {
      expect(roomActionTargetText(kInActionRoomToggle, 0x0003), 'lamp 0x0003');
      expect(roomActionTargetText(kInActionRoomOn, 0x6101, name: 'Reading (Room panel)'), 'Reading (Room panel)');
      expect(roomActionTargetText(kInActionRoomDoor, 0), 'no light');
      expect(roomActionTargetText(kInActionRoomDoor, 1, name: 'Entrance (Room panel)'),
          'entrance light: Entrance (Room panel)');
      expect(kRoomActionDestinationText, 'to the room (room link) - sent 3 times');
    });

    testWidgets('the input page: "any change (two-way switch) -> room: toggle Entrance (Room panel)" / "to the room '
        '(room link) - sent 3 times"; a rule with a room action the same - no default group, no repeat', (tester) async {
      phone(tester);
      final (c, service, node) = await ioController(tester, fw: kIoRoomFw, nodeFw: kIoRoomFw);
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 1, 0)]), 'Room panel');
      c.setTiles([tile(kB, kUB, 1, module: 0, label: 'Entrance')]);
      await addRoom(c, kGuest, 'Guest 101', boards: [kB, kIo]);
      final rec = twoWayRecipe(channel: 0, lamp: 0x0001);
      node.channels[0] = rec.config;
      node.mappings[0][0] = rec.mappings[0];
      node.rules[0][0] = InputRule(condition: kInCondEqual, action: kInActionRoomOn, t1: 1, sceneNumber: 0x0001,
          flags: kInRuleFlagNotify, repeat: 0);
      service.stateOf(kIo)!.tables.channels[0] = rec.config;
      await tester.pumpWidget(ioApp(c, service, const InputChannelScreen(nodeUuid: kIo, index: 0)));
      await settle(tester, seconds: 2);
      expect(find.text('any change (two-way switch) -> room: toggle Entrance (Room panel)'), findsOneWidget);
      expect(find.text(kRoomActionDestinationText), findsOneWidget);
      expect(find.textContaining('default group'), findsNothing);
      await tester.scrollUntilVisible(find.textContaining('room: switch on Entrance (Room panel)'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('room: switch on Entrance (Room panel) to the room (room link) - sent 3 times'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      await closeApp(tester, c);
    });

    test('X7: a vacancy-gated room action "skipped - the room is vacant ...", no room group "not sent - the module is '
        'not in a room (room link)" - warnings; OK and the door unchanged', () {
      final accepted = InputTestStatus(kInStatusOk, 0, kInEventChange, kInResultSimulated);
      InputEventNotify n(int action, int result, int scene) =>
          InputEventNotify(source: 0, event: kInEventChange, seq: 1, action: action, result: result, scene: scene);
      expect(inputTestOutcome(accepted, n(kInActionRoomToggle, kInResultNoAction, 3)), (
        'Test: any change (two-way switch)',
        'room: toggle lamp 0x0003: skipped - the room is vacant (no key card in the KTH, no door wait).',
        AppToastVariant.warning
      ));
      expect(inputTestOutcome(accepted, n(kInActionRoomOn, kInResultNoDst, 5)).$2,
          'room: switch on lamp 0x0005: not sent - the module is not in a room (room link).');
      expect(inputTestOutcome(accepted, n(kInActionRoomOn, kInResultNoDst, 5)).$3, AppToastVariant.warning);
      expect(inputTestOutcome(accepted, n(kInActionRoomToggle, kInResultOk, 3), roomTarget: (a, p) => 'Lamp 3 (Hall)'),
          ('Test: any change (two-way switch)', 'room: toggle Lamp 3 (Hall): OK.', AppToastVariant.success));
      expect(roomActionResultText(kInActionRoomDoor, kInResultNoAction), isNull, reason: 'the door word always goes');
      expect(inputTestOutcome(accepted, n(kInActionOnOffToggle, kInResultNoAction, 0)).$2,
          '${inputActionName(kInActionOnOffToggle)}: no action.',
          reason: 'not a room action: as before');
    });
  });

  // ===============================================================================================================
  group('4 L180-4 the master toast, L180-5 the services line, L180-6 the debounce', () {
    testWidgets('a press while the lights are not known: "Master pressed - the lights follow."; once known, the off / on '
        'text', (tester) async {
      final (c, fw) = await hotelController();
      await c.addBoard(v093Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      await addRoom(c, kGuest, 'Guest 101', boards: [kK]);
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1, kDpMasterLights: 1};
      expect(c.masterLightsOf(kK).exposed, isNull, reason: 'nothing read yet - an unknown DP reads 0');
      (String, bool)? result;
      unawaited(c.pressBoardMaster(kK).then((r) => result = r));
      await settle(tester, seconds: 3);
      expect(result, (kMasterPressedText, true));
      unawaited(c.pressBoardMaster(kK).then((r) => result = r));
      await settle(tester, seconds: 3);
      expect(result, (kMasterAllOffText, true), reason: 'the answer said "lit": the press switches them off');
      await closeApp(tester, c, wait: Duration.zero);
    });

    testWidgets('a press without an answer: "<board> did not answer - check the lights before pressing again." and the '
        'lights are asked again (DP GET 0x0205)', (tester) async {
      final (c, fw) = await hotelController();
      await c.addBoard(v093Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      await addRoom(c, kGuest, 'Guest 101', boards: [kK]);
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1, kDpMasterLights: 0};
      fw.loseSetAnswer = true;
      (String, bool)? result;
      unawaited(c.pressBoardMaster(kK).then((r) => result = r));
      await settle(tester, seconds: 6);
      expect(result, ('KIPL-KTH-A1B2C3 did not answer - check the lights before pressing again.', false));
      expect(dpRequests(c.fake), ['SET ${h4(kUK)} 0x0205 = 1', 'GET ${h4(kUK)} 0x0205']);
      expect(masterLightsText(c.masterLightsOf(kK)), 'Lights: off', reason: 'the GET answered');
      await closeApp(tester, c, wait: Duration.zero);
    });

    testWidgets('the services line: the active KTH before a stale 2M listed first; an active 2M before an offline KTH; '
        'nothing active: the KTH\'s last report', (tester) async {
      final c = await reviewController();
      await c.addBoard(v093Board(kP, kUP), 'KIPL-2M-0000F6');
      await c.addBoard(v093Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      await addRoom(c, kGuest, 'Guest 101', boards: [kP, kK]);
      expect(c.boardUuidsOfRoom(kGuest), [kP, kK], reason: 'the 2M is listed first');
      c.setTiles([
        tile(kP, kUP, 1, type: kDevDoNotDisturb, number: 1, module: 7, on: true), // stale: the 2M went offline
        tile(kK, kUK, 1, type: kDevDoNotDisturb, number: 1, module: 7, on: false), // the card-out cleared DND
      ]);
      c.active = {normalizeNodeUuid(kK)};
      expect(c.roomServicesText(kGuest), 'Do not disturb: off');
      c.active = {normalizeNodeUuid(kP)};
      expect(c.roomServicesText(kGuest), 'Do not disturb: on');
      c.active = {};
      expect(c.roomServicesText(kGuest), 'Do not disturb: off');
      await closeApp(tester, c, wait: Duration.zero);
    });

    test('the recipes keep the input\'s debounce (I-93.3 "as configured"); 50 ms only for an input not digital yet', () {
      expect(roomInputDebounceOf(InputChannelConfig(type: kInTypeDigital, switchType: kInSwitchLatching, debounceMs: 200)),
          200);
      expect(roomInputDebounceOf(InputChannelConfig(type: kInTypeDigital, debounceMs: 0)), kPresenceDebounceMs);
      expect(roomInputDebounceOf(InputChannelConfig(type: kInTypeAnalog, debounceMs: 200)), kPresenceDebounceMs);
      expect(roomInputDebounceOf(null), kPresenceDebounceMs);
      expect(doorRecipe(channel: 0, normallyClosed: true, debounceMs: 120).config.debounceMs, 120);
      expect(balconyRecipe(channel: 1, lights: const [5], debounceMs: 80).config.debounceMs, 80);
    });

    testWidgets('"Set up as two-way switch" on a digital input at 200 ms keeps 200 ms', (tester) async {
      phone(tester);
      final (c, service, node) = await ioController(tester, fw: kIoRoomFw, nodeFw: kIoRoomFw);
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 1, 0)]), 'Room panel');
      c.setTiles([tile(kB, kUB, 1, module: 0, label: 'Entrance')]);
      await addRoom(c, kGuest, 'Guest 101', boards: [kB, kIo]);
      final bouncy = InputChannelConfig(
          type: kInTypeDigital, flags: kInFlagNotify, switchType: kInSwitchLatching, debounceMs: 200, name: 'Rocker');
      node.channels[0] = bouncy;
      service.stateOf(kIo)!.tables.channels[0] = bouncy;
      await tester.pumpWidget(ioApp(c, service, const RoomInputSetupScreen(nodeUuid: kIo, kind: RoomInputKind.twoWay)));
      await settle(tester, seconds: 2);
      await tester.tap(find.byKey(const ValueKey('room-input-device-0')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Entrance (Room panel)').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(find.byKey(const ValueKey('room-input-save')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('room-input-save')));
      await tester.pump(const Duration(milliseconds: 300));
      if (find.text('Replace').evaluate().isNotEmpty) await tester.tap(find.text('Replace'));
      await settle(tester, seconds: 4);
      expect(hex(node.mappings[0][0].toBytes()), '09 07 01 00 00 00 00 00 00 00 00 00');
      expect(node.channels[0].debounceMs, 200);
      expect(node.channels[0].name, 'Rocker');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('5 L180-8 tests against the firmware and the production wiring, L180-9, X6, X9', () {
    test('L180-8: the fake IO 0.4.0 refuses event 9 on a momentary (factory), analog or RF source at MAP_SET, takes it '
        'on a latching one - a mapping written before its CFG_SET is refused', () {
      final node = FakeInputNode(unicast: kUIo, firmware: kIoRoomFw);
      final map = InputMapping(event: kInEventChange, action: kInActionRoomToggle, sceneNumber: 3, repeat: 0);
      expect(node.channels[0].isMomentary, isTrue, reason: 'the 0.2.0 factory set-up');
      expect(node.handle(kOpInMapSet, [0, 0, ...map.toBytes()])![0], kInStatusBadParam);
      node.channels[0] = InputChannelConfig(type: kInTypeAnalog);
      expect(node.handle(kOpInMapSet, [0, 0, ...map.toBytes()])![0], kInStatusBadParam);
      expect(node.handle(kOpInMapSet, [kInputChannels, 0, ...map.toBytes()])![0], kInStatusBadParam, reason: 'RF 1');
      node.channels[0] = twoWayRecipe(channel: 0, lamp: 3).config;
      expect(node.handle(kOpInMapSet, [0, 0, ...map.toBytes()])![0], kInStatusOk);
      expect(FakeInputNode.changeEventAllowed(InputChannelConfig(type: kInTypeAnalog, sensorType: kInSensorDoor)), isTrue,
          reason: 'a binary (door) input');
    });

    testWidgets('L180-8: the PRODUCTION engine hook - a MeshController (no test engine) makes a key-only tile follow its '
        'owner at every tile change', (tester) async {
      await openMemoryBoxes();
      final c = MeshController(
        store: NodeConfigStore(MapNodeConfigBackend()),
        inputBackend: MapInputNodeBackend(),
        meshSceneBackend: MapMeshSceneBackend(),
        linkBackend: FakeLinkBackend(() => Duration.zero),
        bleStatusStream: const Stream<BleStatus>.empty(),
        groupBackend: MapGroupBackend(),
      );
      await c.initHive();
      c.provisionedNodes = [ProvisionedMeshNode(kA), ProvisionedMeshNode(kB)];
      await addRoom(c, kGuest, 'Guest 101', boards: [kA, kB]);
      c.lamps.addAll([...tilesA(), ...tilesB()]);
      c.commandEngine.setTiles(c.lamps);
      final mirror = c.lamps.firstWhere((t) => t.nodeUuid == kA && t.deviceNumber == 9);
      final owner = c.lamps.firstWhere((t) => t.nodeUuid == kB && t.deviceNumber == 9);
      expect(c.commandEngine.onTileChanged, isNotNull, reason: 'the constructor wires the hook');
      owner.onOff = true;
      c.commandEngine.onTileChanged!(owner);
      expect(mirror.onOff, isTrue);
      owner.onOff = false;
      c.commandEngine.onTileChanged!(owner);
      expect(mirror.onOff, isFalse);
      await closeApp(tester, c, wait: Duration.zero);
    });

    test('L180-9: the balcony\'s "door opened" runs the ON edge and its ROOM_ON rules, "door closed" the OFF edge and its '
        'ROOM_OFF rules; the two-way switch and the door one event', () {
      final r = balconyRecipe(channel: 1, lights: const [5, 6, 7], offWhenClosed: true);
      expect(roomInputTestEvents(RoomInputKind.balcony, r.rules, opened: true),
          [kInEventOnEdge, kInEventRule0, kInEventRule0 + 1]);
      expect(roomInputTestEvents(RoomInputKind.balcony, r.rules, opened: false),
          [kInEventOffEdge, kInEventRule0 + 2, kInEventRule0 + 3]);
      expect(roomInputTestEvents(RoomInputKind.twoWay, r.rules, opened: true), [kInEventChange]);
      expect(roomInputTestEvents(RoomInputKind.door, const [], opened: true), [kInEventOnEdge]);
    });

    testWidgets('L180-9 / X9: the balcony page\'s "Test: door opened" TESTs the ON edge and the rule of light 2 (one '
        'toast); the master note next to the light picker', (tester) async {
      phone(tester);
      final (c, service, node) = await ioController(tester, fw: kIoRoomFw, nodeFw: kIoRoomFw);
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 5, 0), (kDevSwitch, 6, 0)]), 'Room panel');
      c.setTiles([tile(kB, kUB, 1, number: 5, module: 0, label: 'Balcony 1'),
        tile(kB, kUB, 2, number: 6, module: 0, label: 'Balcony 2')]);
      await addRoom(c, kGuest, 'Guest 101', boards: [kB, kIo]);
      final rec = balconyRecipe(channel: 1, lights: const [5, 6], name: 'Input 2');
      node.channels[1] = rec.config;
      for (var s = 0; s < 4; s++) {
        node.mappings[1][s] = rec.mappings[s];
        node.rules[1][s] = rec.rules[s];
      }
      service.stateOf(kIo)!.tables.channels[1] = rec.config;
      await tester.pumpWidget(ioApp(c, service, const RoomInputSetupScreen(nodeUuid: kIo, kind: RoomInputKind.balcony)));
      await settle(tester, seconds: 2);
      expect(find.text(kMasterKeyLightsNote), findsOneWidget);
      expect(find.text(kRoomTestOccupiedNote), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('room-input-test')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('room-input-test')));
      await settle(tester, seconds: 3);
      expect(node.tests, [(1, kInEventOnEdge), (1, kInEventRule0)]);
      expect(find.text('room: switch on Balcony 1 (Room panel): OK.\nroom: switch on Balcony 2 (Room panel): OK.'),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      await closeApp(tester, c);
    });

    testWidgets('X6: the two-way page names the lamp\'s owner that runs panel firmware 0.9.2; nothing once it runs '
        '0.9.3; the door set-up needs every board of the room', (tester) async {
      final (c, service, node) = await ioController(tester, fw: kIoRoomFw, nodeFw: kIoRoomFw);
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 1, 0)])..setMapFirmware(const [0, 9, 2]), 'Room panel');
      await c.addBoard(v093Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      c.setTiles([tile(kB, kUB, 1, module: 0, label: 'Entrance'), tile(kK, kUK, 1, number: 2, module: 0)]);
      await addRoom(c, kGuest, 'Guest 101', boards: [kB, kK, kIo]);
      expect(c.roomSetupOldBoards(kIo, RoomInputKind.twoWay, [0x0001]), ['Room panel (0.9.2)']);
      expect(c.roomSetupOldBoards(kIo, RoomInputKind.twoWay, [0x0002]), isEmpty, reason: 'lamp 2 is the KTH\'s (0.9.3)');
      expect(c.roomSetupOldBoards(kIo, RoomInputKind.door, [0]), ['Room panel (0.9.2)']);
      expect(roomSetupFirmwareText(RoomInputKind.twoWay, ['Room panel (0.9.2)']),
          'Room panel (0.9.2) runs panel firmware older than V0.9.3: the room toggle is ignored there - the switch does '
          'nothing to that lamp. Update the panels first.');
      // the module holds the two-way set-up for lamp 1 (the page reads it and starts from it)
      final rec = twoWayRecipe(channel: 0, lamp: 0x0001);
      node.channels[0] = rec.config;
      service.stateOf(kIo)!.tables.channels[0] = rec.config;
      for (var s = 0; s < 4; s++) {
        node.mappings[0][s] = rec.mappings[s];
      }
      await tester.pumpWidget(ioApp(c, service, const RoomInputSetupScreen(nodeUuid: kIo, kind: RoomInputKind.twoWay)));
      await settle(tester, seconds: 2);
      expect(find.byKey(const ValueKey('room-input-old-firmware')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      await closeApp(tester, c);
    });
  });
}
