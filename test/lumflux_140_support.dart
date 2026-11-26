// lumflux_140_support.dart - Lumflux Swift 1.4.0 (19-Oct-2026): the boards, rooms and harnesses of the 1.4.0 tests
// (test/lumflux_140_test.dart, test/lumflux_140_review_test.dart).
//
// Moved out of lumflux_140_test.dart for the fixes after the independent app review (review_apps_080): the review
// tests are run once against the code before the fixes as well (Tests/build/session_20261018_chain/lumflux), so this
// file uses nothing the first 1.4.0 build did not have. Changed with the move:
//   - a board added with [RoomTestController.addBoard] or put into a [LinkJob] has its MAP in its node record, as
//     the configurator leaves it at every connect (review L-1: the room link goes by the MAP's firmware);
//   - [v080Board] answers IDENTIFY as the firmware does ([FakeNode.chainModules], review L-7);
//   - [linkOps] knows the Overwrite ('=') and Delete All ('x') of the vendor DP model (review L-2).

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/mesh_groups.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:ble_mesh_app/mesh/mesh_scene_service.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:ble_mesh_app/mesh/room_link.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'fake_mesh_requests.dart';
import 'kipl_test_support.dart';
import 'lumflux_130_test.dart' show addRoom, openMemoryBoxes;
import 'mesh_link_test.dart' show FakeLinkBackend;

// ---- boards and rooms of the tests ------------------------------------------------------------------------------

const String kA = '00000000-0000-1000-8000-0000000000a1'; // "Living left", a 4M (modules 0 and 1)
const String kB = '00000000-0000-1000-8000-0000000000b2'; // "Living right", a 2M
const String kC = '00000000-0000-1000-8000-0000000000c3'; // "Hall", an older firmware (no module bits)
const int kUA = 0x0010;
const int kUB = 0x0020;
const int kUC = 0x0030;
const String kFav = 'room_favorites';
const String kLiving = 'room_l1';
const String kKitchen = 'room_k1';

const int kVendor = kKiplVendorModelId;

/// The Mesh Profile sample NetKey (8.2.1) and its Network ID (k3).
final List<int> kNetKey = hexBytes('7dd7364cd842ad18c17c2b820c84c3d6');
final List<int> kNetworkId = hexBytes('3ecaff672f673370');

/// MAP page 0 of bench_mesh, provisioned, from a V0.7.0 panel - the twin's contract fixture before V0.8.0 (b7 = 0:
/// no module bits). Boards with that firmware stay in the field; the fixtures are V0.8.0 boards now.
final List<int> kBenchMeshMapV070 = hexBytes('01 00 01 03 03 19 69 f3 0f 4d 69 f3 0f 4d 3b 5a 3a 07 00 07 00 03 | '
    '01 00 01 05 00 00 00 01 | 02 51 01 0f 01 52 00 04 | 03 81 01 05 00 00 00 01');

/// A V0.8.0 board: element 0 with the Scene Server + Scene Setup Server ([scenes]), one device element per entry of
/// [devices] = (type, number, module), the MAP with the C-80.4 module bits ([moduleBits] false: a V0.7.0 MAP, b7 = 0,
/// firmware 0.7.0). It answers IDENTIFY with [chain] modules (default: its highest module + 1); a V0.7.0 one does not.
FakeNode v080Board(String uuid, int unicast, List<(int, int, int)> devices,
    {bool scenes = true, bool moduleBits = true, int? chain}) {
  final node = FakeNode.kipl(
      uuid: uuid, unicast: unicast, devices: [for (final d in devices) TestDeviceElement(locationOf(d.$1, d.$2))]);
  if (scenes) {
    // (the fake's model list is a List<Map<String, int>>: one map at a time)
    final models = node.elements.first['models'] as List;
    models.add(<String, int>{'modelId': kSigSceneServer, 'publishAddress': 0});
    models.add(<String, int>{'modelId': kSigSceneSetupServer, 'publishAddress': 0});
  }
  const base = kMapFlagOnOff | kMapFlagOnOffOnOk;
  final entries = [
    for (var i = 0; i < devices.length; i++)
      KiplMapEntry(
        element: i + 1,
        type: devices[i].$1,
        number: devices[i].$2,
        flags: moduleBits ? mapFlagsWithModule(base, devices[i].$3) : base,
      ),
  ];
  node.mapPages = encodeMapPages(
      entries: entries,
      runningHash: node.composition.layoutHash()!,
      firmware: moduleBits ? kKiplFirmwareRoomLink : kKiplFirmwareScenes);
  if (moduleBits) {
    var highest = 0;
    for (final d in devices) {
      if (d.$3 != kMapModuleNoRelay && d.$3 > highest) highest = d.$3;
    }
    node.chainModules = chain ?? highest + 1;
  }
  return node;
}

/// A ready tile (switch [number] unless [type]) of board [uuid] at element [element], on [module].
LampElement tile(String uuid, int unicast, int element,
        {int type = kDevSwitch, int? number, int? module, bool? on, String? label}) =>
    LampElement(
      nodeUuid: uuid,
      nodeUnicastAddress: unicast,
      elementIndex: element,
      elementAddress: unicast + element,
      deviceType: type,
      deviceNumber: number ?? element,
      label: label ?? defaultLabel(type, number ?? element),
      onOff: on,
      bindState: LampBindState.ready,
      module: module,
    );

/// Board A (4M): Lamp 1-2 on module 0, Lamp 3-4 on module 1, and Lamp 9 key-only (its relay is board B's).
List<LampElement> tilesA() => [
      tile(kA, kUA, 1, module: 0),
      tile(kA, kUA, 2, module: 0),
      tile(kA, kUA, 3, module: 1),
      tile(kA, kUA, 4, module: 1),
      tile(kA, kUA, 5, number: 9, module: kMapModuleNoRelay),
    ];

/// Board B (2M): Lamp 9 (the owner), Scene 1 (no relay on any master).
List<LampElement> tilesB() => [
      tile(kB, kUB, 1, number: 9, module: 0),
      tile(kB, kUB, 2, type: kDevScene, number: 1, module: kMapModuleNoRelay),
    ];

/// Board C (older firmware): two lamps, no module bits.
List<LampElement> tilesC() => [tile(kC, kUC, 1), tile(kC, kUC, 2)];

/// A MeshController whose 1.4.0 requests (room link, identify, compositions) and commands run on FakeMeshRequests,
/// whose groups are a map, and whose link state the test sets; [supported] false = a phone without the room link
/// (iOS); [now] the controller's clock (default the real one).
class RoomTestController extends MeshController {
  RoomTestController({MapGroupBackend? groups, bool supported = true, DateTime Function()? now})
      : this._(groups ?? MapGroupBackend(), supported, now);

  RoomTestController._(this.groups, bool supported, DateTime Function()? now)
      : super(
          store: NodeConfigStore(MapNodeConfigBackend()),
          inputBackend: MapInputNodeBackend(),
          meshSceneBackend: MapMeshSceneBackend(),
          linkBackend: FakeLinkBackend(() => Duration.zero),
          bleStatusStream: const Stream<BleStatus>.empty(),
          groupBackend: groups,
          roomLinkSupported: supported,
          now: now,
        );

  final MapGroupBackend groups;
  late final FakeMeshRequests fake = FakeMeshRequests(elapsed: () => Duration.zero);
  late final CommandEngine engine = CommandEngine(requests: fake)..onTileChanged = (_) => notifyAppListeners();

  @override
  MeshRequests get meshRequests => fake;

  @override
  CommandEngine get commandEngine => engine;

  ProxyConnectionState link = ProxyConnectionState.connected;

  @override
  ProxyConnectionState get proxyState => link;

  final List<List<(LampElement, bool)>> bulkCalls = [];

  @override
  Future<BulkResult> bulkOnOff(Iterable<(LampElement, bool)> targets, {void Function(String message)? onErrorToast}) {
    bulkCalls.add(targets.toList());
    return super.bulkOnOff(targets, onErrorToast: onErrorToast);
  }

  MeshSceneService? sceneOverride;

  @override
  MeshSceneService get meshSceneService => sceneOverride ?? super.meshSceneService;

  void setTiles(List<LampElement> tiles) {
    lamps
      ..clear()
      ..addAll(tiles);
    engine.setTiles(lamps);
    notifyAppListeners();
  }

  /// The nodes answer every OnOff Set with its target.
  void answerOnOff() {
    fake.onRequest = (r) {
      if (r.kind == 'onOffSet') fake.later(const Duration(milliseconds: 100), () => fake.emitOnOff(r.address!, r.onOff!));
    };
  }

  /// A KIPL board in the network (the fake answers for [node]), named [name], with its record (KIPL noted, its MAP as
  /// the configurator stores it).
  Future<void> addBoard(FakeNode node, String name) async {
    fake.addNode(node);
    provisionedNodes = [...provisionedNodes, ProvisionedMeshNode(node.uuid)];
    await store.ensureGeneration(node.uuid, node.unicast);
    await store.setNote(node.uuid, kNoteKipl, true);
    final map = KiplDeviceMap.fromPages(node.mapPages);
    if (map != null) await store.noteMap(node.uuid, map);
    await updateNodeName(node.uuid, name);
  }

  /// The requests the 1.4.0 jobs sent of [kinds] (default: the subscription messages), from index [from].
  List<String> sent(
          {Set<String> kinds = const {'subscribe', 'unsubscribe', 'overwrite', 'unsubscribeAll'}, int from = 0}) =>
      [
        for (final r in fake.requests.skip(from))
          if (kinds.contains(r.kind)) r.text,
      ];
}

/// The room link's requests for element [unicast] - a compact form for expectations: '+' Add, '-' Delete, '='
/// Overwrite (review L-2), 'x' Delete All (its group is not used).
List<String> linkOps(int unicast, List<(String, int, int)> ops) => [
      for (final (op, model, group) in ops)
        switch (op) {
          '+' => 'subscribe ${h4(unicast)} ${modelHex(model)} + ${h4(group)}',
          '-' => 'unsubscribe ${h4(unicast)} ${modelHex(model)} - ${h4(group)}',
          '=' => 'overwrite ${h4(unicast)} ${modelHex(model)} = ${h4(group)}',
          _ => 'unsubscribeAll ${h4(unicast)} ${modelHex(model)}',
        },
    ];

/// A RoomLinkService on FakeMeshRequests in fake time; [wanted] says each node's group, [owned] the room groups. Every
/// node's record holds its MAP, as the configurator leaves it.
class LinkJob {
  LinkJob(this.async, List<FakeNode> nodes) {
    fake = FakeMeshRequests(elapsed: () => async.elapsed);
    store = NodeConfigStore(MapNodeConfigBackend());
    for (final n in nodes) {
      fake.addNode(n);
      store.ensureGeneration(n.uuid, n.unicast);
      final map = KiplDeviceMap.fromPages(n.mapPages);
      if (map != null) store.noteMap(n.uuid, map);
    }
    async.flushMicrotasks();
    service = RoomLinkService(
      requests: fake,
      store: store,
      loadComposition: (uuid) => loadNodeComposition(fake, uuid),
      wantedGroupOf: (uuid) async => wanted[normalizeNodeUuid(uuid)],
      roomGroups: () => owned,
      log: (tag, msg) => log.add('[$tag] $msg'),
    );
  }

  final FakeAsync async;
  late final FakeMeshRequests fake;
  late final NodeConfigStore store;
  late final RoomLinkService service;
  final Map<String, int?> wanted = {};
  final Set<int> owned = {};
  final List<String> log = [];

  void want(String uuid, int? group) {
    wanted[normalizeNodeUuid(uuid)] = group;
    if (group != null) owned.add(group);
  }

  RoomLinkStatus run(String uuid) {
    RoomLinkStatus? status;
    service.reconcile(uuid).then((s) => status = s);
    async.elapse(const Duration(minutes: 2));
    expect(status, isNotNull, reason: 'the job ended');
    return status!;
  }

  RoomLinkRecord record(String uuid) => store.record(uuid)!.roomLink;

  FakeNode node(String uuid) => fake.nodes[normalizeNodeUuid(uuid)]!;
}

/// A controller on fakes, its boxes in memory, Living and Kitchen made (empty), Favorites there; [now] its clock.
Future<RoomTestController> roomController({bool supported = true, DateTime Function()? now}) async {
  await openMemoryBoxes();
  final c = RoomTestController(supported: supported, now: now);
  await c.initHive();
  await addRoom(c, kLiving, 'Living');
  await addRoom(c, kKitchen, 'Kitchen');
  return c;
}

/// Runs the jobs the controller started (requests 40 ms each; [seconds] of fake time).
Future<void> settle(WidgetTester tester, {int seconds = 3}) async {
  for (var i = 0; i < seconds * 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// The configuration run of a connect for KIPL board [uuid] at [unicast], as MeshLinkSession reports it.
NodeConfigResult configured(String uuid, int unicast) => NodeConfigResult(
      uuid: uuid,
      unicast: unicast,
      isKipl: true,
      complete: true,
      health: NodeHealth.ok,
      stop: ConfigStop.none,
      stepsDone: 1,
      stepsTotal: 1,
      requests: 0,
    );
