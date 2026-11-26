// mesh_controller.dart - Lumflux Swift 1.1.0 (V0.6.0): the facade the views use (design 4.4 - 4.9).
//
// 1.0.0 did everything here (proxy scan, binds, publications, commands, reachability) in one 2300-line
// class with several races. In V0.6.0 the work is done by the modules under lib/mesh/ and this class
// only wires them together and keeps what the views show:
//
//   MeshLink          the one BLE link to a proxy (D4): scan, choice, connect, reconnect, watchdog
//   MeshLinkSession   STATES GET after each connect, the configurator per node, reachability
//   NodeConfigurator  binds, MAP, publications of one node, resumable (D3, D6, D7)
//   CommandEngine     single and bulk Sets; the tiles' truth comes only from statuses (D5)
//   NodeConfigStore   what this phone configured, per node UUID (Hive box kipl_node_cfg_v1)
//
// What stays here: the node list, the tiles (LampElement), rooms and node names, provisioning
// (design 4.5), remove and re-add (C-10.5), the per-node health and banners (4.8), export/import,
// permissions (4.9) and the app log. The views keep the 1.0.0 names where they still fit
// (lamps, setLampOnOff, setAllLamps, provisionDevice, resetNode, isNodeActive, ...).
//
// 1.2.0: InputNodeService (TRF-02 Input Nodes: live picture, tables, set-up, alerts) and the mesh scenes
// (MeshSceneRepository + MeshSceneService) are created here; groups (create, subscribe a board) and the
// backup's new parts (localData.meshScenes, localData.inputNodes) too.
//
// Lumflux Swift 1.2.1 (Keetronics' app test of 18-Oct-2026, then review_lumflux.md A1-A9, B3-B5): the scan for
// new boards holds the proxy link's scans from its first check on and says why it cannot run or why it ended
// (scanProblem); Bluetooth statuses have their own texts and a scan restarts when Bluetooth comes back;
// later adverts complete a listed board; startUp() loads the network even when the storage does not open;
// Cancel works while connecting to a new board. The platform edges (link backend, scans, permissions,
// Bluetooth status, the plugin's provisioning, the clock) can be replaced in tests.
//
// Lumflux Swift 1.3.0: deleteRoom moves the room's boards to Favorites (G1) and counts only the boards of the
// network (R6); a scan stopped from a screen's dispose() notifies at the end of that frame, not inside the locked
// widget tree (R1, _notifyScanEnded - the stop itself is unchanged).
//
// Lumflux Swift 1.4.0 (V080_design.md C-80.7: several 2M / 4M / 6M / 8M masters in one room):
//   - the room link (C-80.5): every real room that holds a KIPL board gets a group ("room:<id>", from the
//     provisioner's range through the library, kept with the room); RoomLinkService subscribes element 0's vendor DP
//     model and Scene Server of each board to its room's group and keeps it so on every change - a board added to
//     or moved into a room, a room deleted (its boards go to Favorites: deleted), a board reset or removed (its
//     record is cleared), after every connect (the session's configuration run) and at start-up;
//   - IDENTIFY (C-80.2) of a board or of one module of its chain;
//   - the room scope: roomOnOffTargets / setRoomLamps, and the Quick Actions on the selected room (Favorites = every
//     board, as before; 1.10.0: global again, Keetronics 1.7.0+9); Night Mode no longer lights "the first tile of the
//     first board" when its scene is empty;
//   - the radar knows this network's boards (Network ID / Node Identity, mesh_identity.dart): "In your network";
//   - a new board keeps its advertised name (KIPL-2M-XXYYZZ) instead of "TMNode-<uuid tail>";
//   - the node-list guard is open only while provision() deletes the old entry of a re-added board, not for the
//     whole provisioning; a re-added board that is in no room goes to the room selected on Home.
//
// 1.4.0 review fixes (review_apps_080, 19-Oct-2026):
//   - L-1: the room link and Identify only for boards whose MAP says firmware 0.8.0 or later (kiplFirmwareOf); an
//     older board gets nothing and shows "Room link: needs panel firmware V0.8.0", Identify says so at once (L-8);
//   - L-2 / L-3: RoomLinkService sets the vendor DP model's list (Overwrite / Delete All) first and the Scene Server
//     second, best effort; roomLinkSummaryOf for the room page and Home; "Recall for <room>" names the boards
//     without room scenes (roomScenesMissing);
//   - L-4: switchableLamps (All ON / OFF, Room ON / OFF, a board's ON / OFF) - loads only, no scene, no service;
//   - L-5: the board size from the chain itself (IDENTIFY {0, 0} after a connect: boardModulesOf / boardSizeOf), the
//     MAP rule only when the chain did not answer.
// Then two independent read-only checks of the fix diff: a lower chain count only from a reading at least
// kChainRecheck after the first (an Identify a moment later proves nothing); no IDENTIFY {0, 0} while an Identify of
// this phone is on its way or blinks, asked again before each attempt (_chainReading, _identifyBlinks).
//
// Lumflux Swift 1.5.0 (19-Oct-2026, V090_design.md C-90.9 L-90.1 .. L-90.3: the hotel boards of TPF01-ESP-PANEL 0.9.0):
//   - HotelBoards (kipl_hotel.dart) keeps the key card 0xA401 and main power 0x0301 of a KTH and the lock 0xA501 of a
//     corridor panel - every DP STATUS heard (the answers and the boards' publications) and the DP GETs the board page
//     and the room card ask (readHotelStates: once per page and connect, only of boards whose MAP says 0.9.0 or later,
//     a "not shown" answer is kept per board); boardKindOf (a KTH by its DP, or by its name KIPL-KTH-XXYYZZ until the
//     DP answered), hotelViewOf, releaseCorridorLock (DP SET 0xA501 = 0, never 1);
//   - a KTH's size is "KTH" (boardSizeOf), and the texts that tell the user to hold SW3+SW4 (the banner of a board that
//     left the mesh, a re-add that did not find the board) say SW1+SW3 for a KTH (C-90.4: it has 3 keys).
//
// Lumflux Swift 1.6.0 (23-Oct-2026, ADIO_V020_design.md C-IO.1): isAdioModule / inputNodeKindName - an input node with
// firmware 0.2.0 or later (or, until it answered, named KIPL-IO-XXYYZZ) is shown as "AD IO Module"; 0.1.0 keeps
// "Input module"; onOffGroups (C-IO.3: the groups switches listen to, for the presence set-up). Nothing else changed.
//
// Lumflux Swift 1.8.0 (29-Oct-2026, GWE_V093_design.md L-93.1 .. L-93.6: the GreatWhite room of a 2M, a KTH and an AD IO
// Module on TPF01-ESP-PANEL 0.9.3 / TRF02-ESP-IO 0.4.0):
//   - the boards' own scene tiles for the Scenes tab ([boardSceneTiles], [toggleBoardScene]: Generic OnOff Set !state
//     = V3 SCENE TOGGLE; the welcome and leave scenes 1 and 2 only ever activate);
//   - the AD IO Module in the room link (RoomLinkService.inputFirmwareOf, [inputRoomLinkStatusOf]) and the room devices
//     its room actions name ([roomDeviceChoices]: lamps, fans, dimmers of its room, as V3 param words);
//   - one lamp from keys on several boards (L-93.3): a key-only tile shows its owner's truth and a tap goes to the owner
//     ([ownerTileOf]); All ON / OFF skip key-only tiles whose owner is known; [orphanKeyOnlyTiles] for the attention
//     line;
//   - the room's services line ([roomServicesText]) and the master lights DP 0x0205 ([masterBoardOfRoom],
//     [readMasterLights], [pressRoomMaster], [pressBoardMaster]).
// 1.8.0 review fixes (29-Oct-2026, review lumflux_180):
//   - L180-1: the AD IO Module's room link runs after every connect (MeshLinkSession.onInputNodeReady, wired here),
//     after its provisioning ([linkProvisionedNode]) and asks the firmware again while connected when the one known is
//     older than 0.4.0 or not heard since the connect; [createSession] is the session's factory (L180-8: a test
//     controller runs the production wiring on its fakes);
//   - L180-4: the master toast only from a value heard since this connect, else "Master pressed - the lights follow.";
//     an unanswered press asks the lights again and warns against a second press;
//   - L180-5: the services line takes the active KTH first, then the active boards, then the stale tiles;
//   - X6: [roomSetupOldBoards] for the room set-up pages' attention line (a board of the room below V0.9.3).
//
// Lumflux Swift 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-2 .. L-9: the site's defects 1 / 3 / 4 / 5 / 6
// as the app sees them, on TPF01-ESP-PANEL 0.9.4 / TRF02-ESP-IO 0.4.1):
//   - L-2: a DND tap while the room's KTH reports no card says "refused - no key card in the room" at once (only DND is
//     refused while vacant now - S-5; MMR / laundry go, L-9) and asks the occupancy again;
//   - L-3: the publication upgrade job ([publicationUpgrade]: count 1 -> 0, paced, after each connect's configuration of
//     a complete board) and the STATES GET of a page that opens ([refreshStatesOnOpen], at most one per board in 10 s);
//   - L-4: the last proxy that worked is kept (Hive box lumflux_link_v1) and taken at once on the next connect;
//   - L-5: the Master tile's press - "going off..." / "going on..." until DP 0x0205 shows the expected lights or 3 s
//     pass ([masterGoingOf]);
//   - L-6: a key-only tile keeps what its own board reports ([LampElement.reportedOnOff]); when it differs from the
//     owner's for 1.5 s (and one STATES GET of the board confirms it) the tile is marked out of step and counted
//     ([outOfStepCount]); a key-only tap goes to the owner only while the owner is ready and not unreachable
//     ([commandTargetOf]); the AD IO room-device picker names a device with relays on two boards;
//   - L-8: the owner map is built once per tile / room change ([OwnerIndex], room_tiles.dart) instead of a walk of every
//     tile per lookup; [showsPending] - the pending look only after 300 ms.
// 1.9.0 review fixes (30-Oct-2026, review lumflux_190):
//   - L190-2: the out-of-step check asks the OWNER's board too (one STATES GET each) and marks only when both answers
//     still differ - a lost publication of the owner (count 0) made the phone's owner truth the stale one, and the
//     panel that was right got the mark and the count;
//   - L190-3: a key-only tile shows its owner's truth only while the owner is its command target (ready, not
//     unreachable) - else its own board's report, so the fallback route's answer is not overwritten by an absent owner;
//   - L190-4: one check per key-only BOARD (one STATES GET of it and of each owner's board decides every differing tile
//     of it; a board whose elements in question reported since is not asked again), put off while commands run or a
//     master press waits; its GETs count for the page STATES GET's 10 s;
//   - L190-5: a DND tap is always sent - the board refuses DND = 1 in a vacant room itself (S-5.2) and its answer gives
//     the same "refused - no key card" text within about 350 ms; a stale "vacant" (a lost occupancy publication) no
//     longer refuses a guest's DND with the card in. A refused DND still asks the occupancy again;
//   - L190-6: a master press whose lights did not report within 3 s asks DP 0x0205 again (the tile and the next press's
//     prediction no longer rest on a lost publication);
//   - L190-7: a remembered proxy that cannot be connected is forgotten (also in the link box) - the next scan takes the
//     strongest board again;
//   - L190-9: every room change and every reach change of a board runs the key-only tiles' follow again (an owner that
//     left the room left its mark and its truth behind).
// 1.9.0 re-check fixes (30-Oct-2026, FIX_lumflux_2):
//   - recheck-lumflux-1: a key-only tile keeps its OWN command's target (a tap with no owner - its board in no room -
//     or with an owner that does not serve it, a slider, a scene entry): the engine now tells that target with the
//     element busy, so [_follow] drops only a target copied from the owner (comments here; the fix is in
//     command_engine.dart).
//
// Lumflux Swift 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 merged - their copy of our 1.7.0+9 with every 1.8.0 / 1.9.0
// function):
//   - the Home Quick Actions act on the whole network (Keetronics 1.7.0+9 copy: All ON / All OFF / Night / Party without
//     a room; the room scope of Night / Party and NightModeOutcome.nothingInRoom are gone);
//   - All ON / All OFF and a board's ON / OFF move the curtains too (Keetronics' feature) on OUR rules: the switches are
//     [switchableLamps] ([quickActionTargets]: a key-only tile left out only when its owner is known, L-93.3) and
//     [boardSwitchPairs] (a key-only tile at [commandTargetOf], L180-2 / L-6), the curtains [quickActionTargets] /
//     [boardCurtains]; one bulk on our engine ([bulkOnOff] + CommandEngine.bulkValues: bulk waits, pacing) and ONE
//     toast ([_bulkLoads]); a curtain without a Level switches like any load (K-m16);
//   - an empty Party scene switches the lights only (no curtains), as 1.7.0.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:path_provider/path_provider.dart';

import '../app_version.dart';
import '../mesh/command_engine.dart';
import '../mesh/input_node_contract.dart';
import '../mesh/input_node_service.dart';
import '../mesh/kipl_contract.dart';
import '../mesh/kipl_device_map.dart';
import '../mesh/kipl_level_map.dart';
import '../mesh/kipl_hotel.dart';
import '../mesh/kipl_identify.dart';
import '../mesh/mesh_groups.dart';
import '../mesh/mesh_identity.dart';
import '../mesh/mesh_link.dart';
import '../mesh/mesh_requests.dart';
import '../mesh/mesh_scene_service.dart';
import '../mesh/nearby_board.dart';
import '../mesh/node_config_store.dart';
import '../mesh/node_configurator.dart';
import '../mesh/publication_upgrade.dart';
import '../mesh/room_link.dart';
import '../models/mesh_scene_model.dart';
import '../models/room_model.dart';
import '../models/scene_model.dart';
import '../services/scene_activation_service.dart';
import '../services/scene_repository.dart';
import 'ble_permissions.dart';
import 'lamp_tiles.dart';
import 'node_list_guard.dart';
import 'quick_action_targets.dart';
import 'room_tiles.dart';

export '../mesh/command_engine.dart' show BulkResult, CommandOutcome, CommandResult, CommandStats, CommandTile;
export '../mesh/kipl_hotel.dart'
    show CorridorReleaseOutcome, CorridorReleaseResult, HotelBoardView, HotelDp, KiplBoardKind, MasterPressOutcome,
        corridorReleaseText, kCorridorReleaseConfirmText, kMasterHeldText, kMasterHelpText, masterGoingText, masterHeld,
        masterLightsText, masterLit;
export '../mesh/kipl_identify.dart' show IdentifyOutcome, IdentifyResult;
export '../mesh/mesh_link.dart' show NodeReach;
export '../mesh/nearby_board.dart' show BoardAdvertState, NearbyBoard;
export '../mesh/node_configurator.dart' show NodeHealth;
export '../mesh/room_link.dart'
    show RoomLinkPhase, RoomLinkStatus, RoomLinkSummary, RoomScenesPhase, RoomScenesStatus;
export 'ble_permissions.dart';
export 'lamp_tiles.dart';
export 'room_tiles.dart';

const String _hiveMetaBoxName = 'device_meta_v1'; // V0.6.0: node names only ('node_<uuid>')
const String _hiveRoomBoxName = 'room_box_v1';

/// 1.9.0 (L-4): the link's own box (main.dart opens it) - 'lastProxy': {'id': the device id} of the proxy the last link
/// worked through. Not in the backup (another phone's device id means nothing there), cleared by nothing (an id that is
/// never seen again only costs the 1 s choice window).
const String kLinkBoxName = 'lumflux_link_v1';
const String _kLastProxyKey = 'lastProxy';

/// Design 4.5 step 8: after provisioning, the new node is looked for this long as a proxy.
const Duration kProvisionedProxyScan = Duration(seconds: 30);

void _log(String tag, String msg) => debugPrint('[$tag] $msg');

/// How [MeshController.provision] ended.
enum ProvisionResult {
  /// The plugin's provisioning failed (or was cancelled): the node is not in the network.
  failed,

  /// The node is provisioned, but its configuration is not finished (design 4.5: not a failure;
  /// it resumes on the next proxy connect and the board shows "Finish setup").
  incomplete,

  /// Provisioned and fully configured.
  ok,
}

/// How a removal (Config Node Reset, C-10.5) ended.
enum NodeRemoveResult {
  /// The node acknowledged the reset (or was not in the network any more): removed.
  removed,

  /// No Node Reset Status after 5 s and one retry: the user chooses Retry / Force remove / Cancel.
  noAnswer,

  /// No proxy link, so nothing could be sent: the same choice.
  noLink,

  /// A removal of this node is already running.
  busy,
}

/// How a re-add (C-10.5: reset, scan for the same UUID, provision, configure) ended.
enum ReAddResult { ok, incomplete, resetNoAnswer, noLink, notFound, cancelled, failed, busy }

/// 1.4.0: what the Night Mode quick action did (Home words its toast from it). 1.10.0: Night runs on every board
/// (Keetronics 1.7.0+9: global Quick Actions), so "none on the selected room's boards" (nothingInRoom) is gone.
enum NightModeOutcome {
  /// The Night scene ran on every board.
  ran,

  /// The Night scene has no device yet: nothing was switched (1.3.0 lit the first tile of the first board and
  /// switched every other tile off).
  notSetUp,
}

/// The id of the Favorites room (a real room in our model, but no room for the room link: C-80.7).
const String _kFavorites = 'room_favorites';

/// 1.4.0: a group a mesh scene can be recalled through ([MeshController.sceneRecallGroups]).
class SceneRecallGroup {
  const SceneRecallGroup(this.address, this.name, {this.roomId, this.boards = 0});

  final int address;

  /// "Room Living" for a room's group, else the group's name in the mesh database.
  final String name;

  /// The room whose group it is, or null.
  final String? roomId;

  /// Boards whose Scene Server the phone's database shows subscribed to it.
  final int boards;

  @override
  String toString() => 'SceneRecallGroup($name 0x${address.toRadixString(16)}, $boards boards)';
}

enum _ProvisionPhase { idle, provisioning, connecting, configuring }

/// 1.2.1: the plugin's PB-GATT provisioning of [device] with device UUID [uuid] (replaceable in tests).
typedef NodeProvisioner = Future<ProvisionedMeshNode> Function(
    DiscoveredDevice device, String uuid, ProvisioningEvent events);

/// The facade the views use. See the file header.
class MeshController extends ChangeNotifier {
  /// 1.2.1: [linkBackend], [bleStatusStream], [newBoardScan] (all advertisements), [unprovisionedScan] (0x1827),
  /// [askPermissions] / [checkPermissions] (ensureBlePermissions / checkBlePermissions), [provisionNode] and
  /// [now] replace the platform in tests; the app passes none of them.
  MeshController({
    required this.store,
    InputNodeBackend? inputBackend,
    MeshSceneBackend? meshSceneBackend,
    MeshLinkBackend? linkBackend,
    Stream<BleStatus>? bleStatusStream,
    Stream<DiscoveredDevice> Function()? newBoardScan,
    Stream<DiscoveredDevice> Function()? unprovisionedScan,
    Future<String?> Function()? askPermissions,
    Future<String?> Function()? checkPermissions,
    NodeProvisioner? provisionNode,
    DateTime Function()? now,
    MeshGroupBackend? groupBackend,
    bool? roomLinkSupported,
    Box<Map>? linkBox,
  })  : meshScenes = MeshSceneRepository(meshSceneBackend),
        _linkBox = linkBox,
        _newBoardScanHook = newBoardScan,
        _unprovisionedScanHook = unprovisionedScan,
        _askPermissions = askPermissions ?? ensureBlePermissions,
        _checkPermissions = checkPermissions ?? checkBlePermissions,
        _provisionHook = provisionNode,
        _groupBackendHook = groupBackend,
        // 1.4.0: the plugin's iOS side sends no Subscription Status code (and no answer for a group it does not
        // know): no room link there
        roomLinkSupported = roomLinkSupported ?? !Platform.isIOS,
        _now = now ?? DateTime.now {
    requests = PluginMeshRequests(meshManagerApi, log: _log, linkUp: () => meshLink.isConnected);
    // 1.2.0: TRF-02 Input Nodes and mesh scenes
    inputNodes = InputNodeService(
      requests: requests,
      configStore: store,
      backend: inputBackend ?? MapInputNodeBackend(),
      log: _log,
      linkUp: () => meshLink.isConnected,
    );
    meshSceneService = MeshSceneService(
      ops: MeshSceneOps(requests, log: _log),
      repository: meshScenes,
      nodeOf: _meshSceneNode,
      applyStates: _applySceneStates,
      log: _log,
    );
    meshLink = MeshLink(
        backend: linkBackend ?? PluginLinkBackend(nordicNrfMesh, ble: bleMeshManager, log: _log), now: now, log: _log);
    configurator = NodeConfigurator(
      requests: requests,
      store: store,
      log: _log,
      onRequestOutcome: meshLink.noteRequestOutcome,
    );
    commandEngine = CommandEngine(requests: requests, log: _log)
      ..onRequestOutcome = meshLink.noteRequestOutcome
      // 1.8.0 (L-93.3): a key-only tile follows its owner's truth; 1.9.0 (L-8): the pending look's clock
      ..onTileChanged = onEngineTileChanged
      // 1.9.0 (L-6): what each board itself reported
      ..onReported = noteReported;
    session = createSession()
      // 1.9.0 review fix (L190-3, L190-9): an owner that becomes unreachable (or comes back) changes what its key-only
      // tiles show
      ..onReachChanged = ((uuid, reach) {
        _followAllKeyOnly();
        _notifySoon();
      })
      ..onConfigured = _onSessionConfigured
      // 1.8.0 review fix (L180-1): a configured AD IO Module's room link after every connect
      ..onInputNodeReady = _scheduleRoomLink
      // 1.9.0: a status heard after a STATES GET is newer than its snapshot
      ..onStatesAsked = ((unicast) => commandEngine.noteStatesAsked(unicast));
    meshLink
      ..session = session
      ..onChanged = _notifySoon
      ..onEvent = _onLinkEvent
      // 1.9.0 (L-4): the next start connects to it at once; review fix L190-7: not to one that could not be connected
      ..onProxyFailed = _forgetProxy
      ..onProxyWorked = _rememberProxy
      ..rememberedProxyId = _lastProxyOf(linkBox);

    _bleStatusSub = (bleStatusStream ?? nordicNrfMesh.bleStatusStream)
        .listen(_onBleStatus, onError: (Object e) => _log('BLE', 'status stream: $e'));
    // 1.2.1 (review_lumflux section 6): a scan start that waits for the plugin's scan-start spacing is shown
    nordicNrfMesh.onScanDelayed = noteScanStartDelayed;

    // fix_lumflux R7: a Node Reset Status that arrives after removeNode() gave up - the library has
    // deleted the node by itself, so the list is reloaded (the guard expects that removal)
    _nodeResetSub = requests.kipl.onNodeResetStatus.listen((status) {
      _log('REMOVE', 'Node Reset Status from ${meshHex(status.source)}');
      if (resettingNodeUuids.isEmpty && !isProvisioning) unawaited(refreshProvisionedNodes());
    }, onError: (Object e) => _log('REMOVE', 'node reset status stream: $e'));

    _lifecycle = AppLifecycleListener(onResume: _onResume, onHide: () => session.setForeground(false));
    _configWatch = Timer.periodic(const Duration(seconds: 1), (_) => _watchConfiguration());
    // 1.5.0 (L-90.2, L-90.3): every DP STATUS of a key card, a main power or a corridor lock - answers and publications
    _hotelSub = meshRequests.vendorMessages
        .listen(hotel.onVendorMessage, onError: (Object e) => _log('HOTEL', 'vendor message stream: $e'));
  }

  /// The after-connect session over [requests] and [configurator] (the constructor wires its callbacks to this
  /// controller). 1.8.0 review fix (L180-8): a hook, so a test controller runs the production wiring on its fakes.
  @visibleForTesting
  MeshLinkSession createSession() => MeshLinkSession(
        requests: requests,
        configurator: configurator,
        nodeUuids: () async => [for (final n in provisionedNodes) n.uuid],
        scanUnprovisioned: meshLink.scanUnprovisioned,
        // 1.2.1: also while a scan for new boards is still starting (review_lumflux A1)
        scanBusy: () => newBoardScanActive || isProvisioning || _reAddScanning,
        log: _log,
      );

  // ---- the modules ----------------------------------------------------------------------------

  /// What this phone configured, per node (Hive box kipl_node_cfg_v1; main.dart opens it).
  final NodeConfigStore store;

  final NordicNrfMesh nordicNrfMesh = NordicNrfMesh();
  MeshManagerApi get meshManagerApi => nordicNrfMesh.meshManagerApi;

  /// The plugin's BLE manager: owned by [meshLink] except while the plugin provisions (D4).
  final BleMeshManager bleMeshManager = BleMeshManager();

  late final PluginMeshRequests requests;
  late final MeshLink meshLink;
  late final NodeConfigurator configurator;
  late final MeshLinkSession session;

  /// Single and bulk Sets (scenes call [CommandEngine.bulkOnOff] with (tile, on) pairs).
  late final CommandEngine commandEngine;

  final SceneRepository sceneRepository = SceneRepository();

  /// 1.2.0: the TRF-02 Input Nodes (live picture, tables, set-up operations, alerts).
  late final InputNodeService inputNodes;

  /// 1.2.0: mesh (SIG) scenes - stored on the nodes, recalled by number.
  final MeshSceneRepository meshScenes;
  late final MeshSceneService meshSceneService;

  // 1.2.1: the platform edges (constructor); null = the plugin's
  final Stream<DiscoveredDevice> Function()? _newBoardScanHook;
  final Stream<DiscoveredDevice> Function()? _unprovisionedScanHook;
  final Future<String?> Function() _askPermissions;
  final Future<String?> Function() _checkPermissions;
  final NodeProvisioner? _provisionHook;
  final DateTime Function() _now;

  // ---- 1.4.0: the room link, identify ---------------------------------------------------------------------

  final MeshGroupBackend? _groupBackendHook;

  /// The groups of the phone's mesh network (the plugin's MeshNetwork; the tests pass a map).
  late final MeshGroupBackend groupBackend =
      _groupBackendHook ?? PluginGroupBackend(() => meshManagerApi.meshNetwork);

  /// False on iOS: the plugin's Swift side sends no Subscription Status code (C-80.7: "mark unsupported").
  final bool roomLinkSupported;

  /// The requests of the 1.4.0 features (the room link, identify); the tests replace them with a fake.
  MeshRequests get meshRequests => requests;

  /// The room link job of each board (C-80.5, C-80.7). Created on first use, on [meshRequests].
  late final RoomLinkService roomLink = RoomLinkService(
    requests: meshRequests,
    store: store,
    loadComposition: (uuid) => loadNodeComposition(meshRequests, uuid),
    wantedGroupOf: _wantedRoomGroupOf,
    roomGroups: roomGroupAddresses,
    inRoomOf: (uuid) {
      final room = getRoomForBoard(uuid);
      return room != null && !_isFavorites(room);
    },
    log: _log,
    onRequestOutcome: meshLink.noteRequestOutcome,
    supported: roomLinkSupported,
    // 1.8.0 (I-93.1): the AD IO Module joins its room from firmware 0.4.0
    inputFirmwareOf: _inputFirmwareOf,
  )..onChanged = ((_) => _notifySoon());

  // ---- 1.5.0: the hotel boards (V090_design.md C-90.4, C-90.7, L-90.1 .. L-90.3) -----------------------------------

  /// The key card and main power of each KTH, the lock of each corridor panel: every DP STATUS heard, and the DP GETs
  /// of the board page and the room card ([readHotelStates]). On [meshRequests] (the tests' fake).
  late final HotelBoards hotel = HotelBoards(
    requests: meshRequests,
    nodeAt: _nodeAtUnicast,
    stampOf: _hotelStamp,
    log: _log,
  )..onChanged = ((uuid) {
      // 1.9.0 (L-5): a press of this board's master waits for the lights it expects
      _settleMaster(uuid);
      _notifySoon();
    });

  /// 1.9.0 (L-3): the Publish Retransmit upgrade of the boards this phone configured before 1.9.0 (count 1 -> 0) - after
  /// each connect's configuration of a complete board, paced, never while the user's commands run. On [meshRequests].
  late final PublicationUpgradeService publicationUpgrade = PublicationUpgradeService(
    requests: meshRequests,
    store: store,
    loadComposition: (uuid) => loadNodeComposition(meshRequests, uuid),
    log: _log,
    onRequestOutcome: meshLink.noteRequestOutcome,
    idleFor: () => commandEngine.idleFor(),
  );

  StreamSubscription<MeshVendorMessage>? _hotelSub;

  /// Address -> name of the network's groups (from [groupBackend]; read at start-up and after every change).
  final Map<int, String> _networkGroups = {};

  /// The models of element 0 the room link subscribes, per board (normalised UUID), as of the last tile rebuild.
  final Map<String, List<int>> _roomLinkModels = {};

  /// The room the user looks at on Home (its tab): Quick Actions act on it; a re-added board in no room goes there.
  /// Null or Favorites = every board.
  String? selectedRoomId;

  /// 1.4.0 (C-80.7): this phone's network as the radar compares it (NetKeys and nodes, from the network export);
  /// read at every start of a scan for new boards. Null: not read (every board in a mesh is "inMesh", as in 1.2.1).
  MeshNetworkIdentity? meshIdentity;

  StreamSubscription<BleStatus>? _bleStatusSub;
  StreamSubscription<Object?>? _nodeResetSub;
  AppLifecycleListener? _lifecycle;
  Timer? _configWatch;
  bool _disposed = false;

  // ---- network ----------------------------------------------------------------------------------

  bool networkLoaded = false;
  String? networkId;
  bool bleReady = false;

  /// 1.2.1 (review_lumflux A4): the last Bluetooth status; [bleStatusText] says what it means for scanning.
  BleStatus bleStatus = BleStatus.unknown;

  /// Null when Bluetooth is ready; else a text for this status (not "turned off" for all of them).
  String? get bleStatusText => bleReady ? null : bleStatusMessage(bleStatus);

  /// The last problem of [ensureBlePermissions] ('denied' | 'blocked' | 'location_off'), or null.
  String? permissionProblem;
  bool _checkingPermissions = false;

  /// The last link event worth showing (connect failed, link lost), null while connected.
  String? linkMessage;

  // ---- scanning and provisioning -----------------------------------------------------------------

  bool isScanningUnprovisioned = false;
  final Map<String, DiscoveredDevice> unprovisionedDevices = {};

  /// Device id -> the device UUID from its 0x1827 service data (Android provisioning needs it).
  final Map<String, String> _serviceDataUuidCache = {};
  StreamSubscription<DiscoveredDevice>? _unprovisionedScanSub;
  Timer? _unprovisionedScanStop;
  bool _reAddScanning = false;

  /// The re-add scan's result; completed early by [cancelProvisioning].
  Completer<DiscoveredDevice?>? _reAddFound;
  bool _reAddCancelled = false;

  bool isProvisioning = false;
  String provisioningStatusText = '';

  /// Configuration progress of the node being provisioned ("finishing setup (9/14)").
  int provisioningStepsDone = 0;
  int provisioningStepsTotal = 0;

  /// The room a new board goes to.
  String? activeRoomIdForProvisioning;

  _ProvisionPhase _phase = _ProvisionPhase.idle;
  String? _provisioningUuid;
  bool _cancelRequested = false;

  // ---- nodes and tiles ---------------------------------------------------------------------------

  /// Provisioned nodes of this network, without this phone's provisioner node.
  List<ProvisionedMeshNode> provisionedNodes = [];

  /// Refuses a node list in which nodes vanished that nobody removed (fix_lumflux R7).
  final NodeListGuard _nodeGuard = NodeListGuard();
  bool _isUserInitiatedReset = false;

  /// 1.4.0: true while a list that lost nodes is accepted as the user's own doing (remove, delete, import, and
  /// during provision() only while it deletes the old entry of a re-added board).
  @visibleForTesting
  bool get nodeListGuardRelaxed => _isUserInitiatedReset;
  final Set<String> resettingNodeUuids = {};
  final Set<String> completedResetNodeUuids = {};

  /// Live configuration progress of nodes configured from the UI ("Finish setup").
  final Map<String, (int, int)> _setupProgress = {};

  /// Every tile of every node (design 4.4), in node order.
  final List<LampElement> lamps = [];

  /// Node unicast addresses seen at the last tile rebuild (shown without an async call).
  final Map<String, int> _unicasts = {};

  Future<void> _tilesTail = Future<void>.value();
  bool _tilesQueued = false;
  bool _configBusy = false;
  int _configTicks = 0;

  // ---- rooms ------------------------------------------------------------------------------------

  List<RoomModel> rooms = [];
  late Box<Map> _deviceMetaBox;
  late Box<Map> _roomBox;

  bool _userDisconnected = false;
  bool _notifyQueued = false;

  void notifyAppListeners() => notifyListeners();

  /// notifyListeners once per microtask: a bulk command changes many tiles at once.
  void _notifySoon() {
    if (_notifyQueued || _disposed) return;
    _notifyQueued = true;
    scheduleMicrotask(() {
      _notifyQueued = false;
      if (!_disposed) notifyListeners();
    });
  }

  // =================================================================================================
  // Start-up
  // =================================================================================================

  Future<void> initHive() async {
    _deviceMetaBox = await Hive.openBox<Map>(_hiveMetaBoxName);
    _roomBox = await Hive.openBox<Map>(_hiveRoomBoxName);
    await sceneRepository.init();
    await meshScenes.init();
    await loadRooms();
  }

  /// 1.9.0 (L-4): [kLinkBoxName] as main.dart opened it (null: no box - the tests, a box that did not open: the first
  /// connect then waits the 1 s choice window).
  final Box<Map>? _linkBox;

  /// 1.9.0 (L-4): the proxy the last link of an earlier start worked through, from [box].
  static String? _lastProxyOf(Box<Map>? box) {
    try {
      final id = box?.get(_kLastProxyKey)?['id'];
      return id is String && id.isNotEmpty ? id : null;
    } catch (e) {
      _log('LINK', 'the last proxy is not known: $e');
      return null;
    }
  }

  /// 1.9.0 (L-4): every link that came up - its proxy is the one the next start connects to at once.
  void _rememberProxy(ProxyAdvert proxy) {
    final box = _linkBox;
    if (box == null || _disposed) return;
    if (box.get(_kLastProxyKey)?['id'] == proxy.id) return;
    unawaited(box.put(_kLastProxyKey, {'id': proxy.id}).catchError((Object e) {
      _log('LINK', 'the last proxy was not stored: $e');
    }));
  }

  /// 1.9.0 review fix (L190-7): the remembered proxy could not be connected (MeshLink forgot it) - the next start does
  /// not take it at once either; it is stored again once a link through it works.
  void _forgetProxy(ProxyAdvert proxy) {
    final box = _linkBox;
    if (box == null || _disposed) return;
    final stored = box.get(_kLastProxyKey)?['id'];
    if (stored is! String || stored.toUpperCase() != proxy.id.toUpperCase()) return;
    unawaited(box.delete(_kLastProxyKey).catchError((Object e) {
      _log('LINK', 'the last proxy was not forgotten: $e');
    }));
  }

  /// 1.2.1 (review_lumflux A9): why the app's own storage (Hive: rooms, node names, scenes) did not open, or null.
  String? storageError;

  /// The start-up (RootShell): storage, mesh network, proxy link.
  ///
  /// 1.2.1 (review_lumflux A9): 1.1.0 ran `initHive().then(...)` without an error handler - a box that did not
  /// open meant the mesh network never loaded, with no word, and every scan was refused. Now the reason is
  /// logged and shown ([startupProblem]), and the network loads all the same.
  Future<void> startUp() async {
    try {
      await initHive();
      storageError = null;
    } catch (e, s) {
      storageError = '$e';
      _log('ERROR', 'the app storage (Hive) did not open - the mesh network loads all the same: $e\n$s');
      notifyListeners();
    }
    await loadOrCreateNetwork();
    await autoConnectProxy();
  }

  /// 1.2.1 (review_lumflux A2, A9): what went wrong at start-up, for the Home screen; null = nothing.
  String? get startupProblem {
    final storage = storageError;
    if (storage != null) {
      return 'Lumflux could not open its storage (rooms, board names, scenes): $storage. Close Lumflux and open '
          'it again; if it stays, send the debug log (Settings).';
    }
    final network = networkError;
    if (!networkLoaded && network != null) {
      return 'This phone\'s mesh network could not be loaded ($network). Tap Retry; if it stays, send the debug '
          'log (Settings).';
    }
    return null;
  }

  /// The Home screen's Retry for a network that did not load.
  Future<void> retryNetworkLoad() async {
    await loadOrCreateNetwork();
    await autoConnectProxy(userAction: true);
  }

  /// 1.2.1: why the mesh network did not load (null = loaded, or not tried yet). Shown by the scan screens.
  String? networkError;
  Future<void>? _networkLoading;

  Future<void> loadOrCreateNetwork() {
    // one load at a time: the start-up and a scan may both ask for it
    return _networkLoading ??= _loadNetwork().whenComplete(() => _networkLoading = null);
  }

  Future<void> _loadNetwork() async {
    try {
      _log('MESH', 'loading the mesh network');
      final network = await meshManagerApi.loadMeshNetwork();
      networkLoaded = true;
      networkError = null;
      networkId = network.id;
      _log('MESH', 'network ready: ${network.id}');
      await refreshProvisionedNodes();
      // 1.4.0 (C-80.7): the network's groups (the rooms' among them), then every board's room link - rooms that
      // hold a KIPL board get their group now; what has to be sent waits for the link (the session's run after the
      // connect starts the job of each board again)
      await _loadNetworkGroups();
      unawaited(reconcileRoomLinks());
    } catch (e, s) {
      // 1.2.1: the plugin's load now ends (time-out / load failed) instead of waiting for ever; the reason
      // is kept for the scan screens, and the next scan tries again
      networkError = '$e';
      _log('ERROR', 'loadOrCreateNetwork failed: $e\n$s');
    }
    notifyListeners();
  }

  /// 1.2.1: the network, loaded now if it is not yet (a scan used to return silently without it).
  Future<bool> ensureNetworkLoaded() async {
    if (networkLoaded) return true;
    await loadOrCreateNetwork();
    return networkLoaded;
  }

  /// "network exported (n bytes)" - the Android library stores the network itself; this only logs
  /// that the export works (and refuses when nodes vanished that nobody removed).
  Future<void> saveNetwork() async {
    try {
      final network = meshManagerApi.meshNetwork;
      if (network != null) {
        final nodes = await network.nodes;
        final provisionerUuid = await network.selectedProvisionerUuid();
        final uuids = [for (final n in nodes) if (n.uuid != provisionerUuid) n.uuid];
        final lost = _nodeGuard.unexpectedDrops(uuids, userAction: _isUserInitiatedReset);
        if (lost.isNotEmpty) {
          _log('ERROR', 'safety guard: ${lost.length} node(s) missing without a user action - not saved');
          return;
        }
      }
      final json = await meshManagerApi.exportMeshNetwork();
      _log('MESH', json == null ? 'network export returned nothing' : 'network exported (${json.length} bytes)');
    } catch (e) {
      _log('ERROR', 'saveNetwork failed: $e');
    }
  }

  /// Reloads the node list from the phone's mesh database, then the link session's node list and
  /// the tiles. A list in which nodes vanished without a user action (remove, re-add, import) is
  /// refused: 1.0.0 lost whole networks that way. Nodes the user asked to remove may vanish later
  /// (a late Node Reset Status), see [NodeListGuard].
  Future<void> refreshProvisionedNodes() async {
    try {
      if (meshManagerApi.meshNetwork == null) await meshManagerApi.loadMeshNetwork();
      final network = meshManagerApi.meshNetwork!;
      final all = await network.nodes;
      final provisionerUuid = await network.selectedProvisionerUuid();
      final fetched = all.where((n) => n.uuid != provisionerUuid).toList();
      final known = _nodeGuard.count;
      if (!_nodeGuard.accept([for (final n in fetched) n.uuid], userAction: _isUserInitiatedReset)) {
        _log('ERROR', 'safety guard: ${fetched.length} of $known nodes reported, without a user action - '
            'node list kept');
        return;
      }
      provisionedNodes = fetched;
      _log('MESH', '${fetched.length} provisioned node(s)');
      await session.refreshNodes();
      await _rebuildTiles();
    } catch (e, s) {
      _log('ERROR', 'refreshProvisionedNodes failed: $e\n$s');
    }
    notifyListeners();
  }

  // =================================================================================================
  // Rooms and names
  // =================================================================================================

  Future<void> loadRooms() async {
    final loaded = <RoomModel>[];
    for (final key in _roomBox.keys.toList()) {
      if (key == 'room_hall' || key == 'room_kitchen' || key == 'unassigned') {
        await _roomBox.delete(key);
        continue;
      }
      final val = _roomBox.get(key);
      if (val != null) {
        try {
          loaded.add(RoomModel.fromMap(val));
        } catch (e) {
          _log('ERROR', 'room $key not readable: $e');
        }
      }
    }
    final favIndex = loaded.indexWhere((r) => r.id == 'room_favorites' || r.name.toLowerCase() == 'favorites');
    RoomModel favRoom;
    if (favIndex != -1) {
      favRoom = loaded.removeAt(favIndex);
      if (favRoom.id != 'room_favorites') {
        favRoom = RoomModel(
          id: 'room_favorites',
          name: 'Favorites',
          boardUuids: favRoom.boardUuids,
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        );
      }
    } else {
      favRoom = RoomModel(id: 'room_favorites', name: 'Favorites', createdAt: DateTime.fromMillisecondsSinceEpoch(0));
      await _roomBox.put(favRoom.id, favRoom.toMap());
    }
    loaded.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    loaded.insert(0, favRoom);
    rooms = loaded;
    _roomsChanged();
    notifyListeners();
  }

  Future<RoomModel> addRoom({required String name, String? imagePath}) async {
    final id = 'room_${DateTime.now().millisecondsSinceEpoch}';
    final room = RoomModel(id: id, name: name, imagePath: imagePath);
    await _roomBox.put(id, room.toMap());
    rooms.add(room);
    _roomsChanged();
    notifyListeners();
    return room;
  }

  /// Deletes room [roomId]. 1.3.0 (G1): its boards move to Favorites first (Favorites is a real room here), so
  /// they stay on Home - they were left in no room and showed on no tab. Returns how many boards moved: R6, only
  /// boards of the network (Home shows only those); a stale UUID (a failed re-add's, an old entry) moves silently.
  Future<int> deleteRoom(String roomId) async {
    if (roomId == 'room_favorites') return 0;
    final index = rooms.indexWhere((r) => r.id == roomId);
    if (index == -1 || rooms[index].name.toLowerCase() == 'favorites') return 0;
    final boards = List<String>.of(rooms[index].boardUuids);
    // 1.4.0: the room's group stays known as a room group until no board holds it any more (the boards' room link
    // deletes it: Favorites has none), then it leaves the network's database (_retireRoomGroups)
    final group = rooms[index].groupAddress;
    if (group != null) _networkGroups.putIfAbsent(group, () => roomGroupName(roomId));
    var added = 0;
    var moved = 0;
    final favIndex = rooms.indexWhere((r) => r.id == 'room_favorites');
    if (favIndex != -1 && boards.isNotEmpty) {
      final favorites = rooms[favIndex];
      for (final uuid in boards) {
        if (favorites.hasBoard(uuid)) continue;
        favorites.addBoard(uuid);
        added++;
        if (provisionedNodes.any((n) => normalizeNodeUuid(n.uuid) == normalizeNodeUuid(uuid))) moved++;
      }
      // Favorites is written before the room goes: a board is never in no room, even if the app stops here
      if (added > 0) await _roomBox.put(favorites.id, favorites.toMap());
    }
    await _roomBox.delete(roomId);
    rooms.removeWhere((r) => r.id == roomId);
    _roomsChanged();
    if (added > 0) {
      _log('ROOM', 'room $roomId deleted: $added board(s) moved to Favorites'
          '${added > moved ? ' (${added - moved} not in the network)' : ''}');
    }
    notifyListeners();
    // 1.4.0 (C-80.7): "deleting the room deletes them" - each board's room group goes (Favorites is no room)
    for (final uuid in boards) {
      _scheduleRoomLink(uuid);
    }
    if (boards.isEmpty) unawaited(_retireRoomGroups());
    return moved;
  }

  Future<void> updateRoomName(String roomId, String newName) async {
    if (roomId == 'room_favorites') return;
    final index = rooms.indexWhere((r) => r.id == roomId);
    if (index == -1 || rooms[index].name.toLowerCase() == 'favorites') return;
    rooms[index].name = newName;
    await _roomBox.put(roomId, rooms[index].toMap());
    notifyListeners();
  }

  Future<void> assignBoardToRoom(String boardUuid, String roomId) async {
    final targetId =
        rooms.any((r) => r.id == roomId) ? roomId : (rooms.isNotEmpty ? rooms.first.id : 'room_favorites');
    for (final room in rooms) {
      if (room.id == targetId) {
        if (!room.hasBoard(boardUuid)) {
          room.addBoard(boardUuid);
          await _roomBox.put(room.id, room.toMap());
        }
      } else if (room.hasBoard(boardUuid)) {
        room.removeBoard(boardUuid);
        await _roomBox.put(room.id, room.toMap());
      }
    }
    _roomsChanged();
    notifyListeners();
    // 1.4.0 (C-80.7): the board's room link follows its room (the old room's group goes, the new room's comes); with
    // no link it waits for the next connect
    _scheduleRoomLink(boardUuid);
  }

  Future<void> _unassignBoard(String boardUuid) async {
    for (final room in rooms) {
      if (room.hasBoard(boardUuid)) {
        room.removeBoard(boardUuid);
        await _roomBox.put(room.id, room.toMap());
      }
    }
    _roomsChanged();
  }

  RoomModel? getRoomForBoard(String boardUuid) {
    for (final room in rooms) {
      if (room.hasBoard(boardUuid)) return room;
    }
    return null;
  }

  /// 1.4.0: the room a board that is in no room goes to - the room selected on Home, else Favorites.
  String get roomForNewBoard {
    final selected = selectedRoomId;
    if (selected != null && rooms.any((r) => r.id == selected)) return selected;
    return _kFavorites;
  }

  int getBoardCountForRoom(String roomId) => getBoardsForRoom(roomId).length;

  List<ProvisionedMeshNode> getBoardsForRoom(String roomId) {
    final room = rooms.firstWhere((r) => r.id == roomId, orElse: () => RoomModel(id: '', name: ''));
    if (room.id.isEmpty) return [];
    return [
      for (final node in provisionedNodes)
        if (room.hasBoard(node.uuid)) node,
    ];
  }

  String getNodeDisplayName(String nodeUuid) {
    final clean = RoomModel.normalizeUuid(nodeUuid);
    try {
      final meta = _deviceMetaBox.get('node_$clean') ?? _deviceMetaBox.get('node_$nodeUuid');
      final name = meta?['name'];
      if (name is String && name.isNotEmpty) return name;
    } catch (_) {
      // the box is not open yet (first frame)
    }
    final shortUuid = nodeUuid.length > 5 ? nodeUuid.substring(nodeUuid.length - 5).toUpperCase() : nodeUuid;
    return 'TMNode-$shortUuid';
  }

  Future<void> updateNodeName(String nodeUuid, String newName) async {
    await _deviceMetaBox.put('node_${RoomModel.normalizeUuid(nodeUuid)}', {'name': newName});
    notifyListeners();
  }

  /// The name stored for node [nodeUuid] (the user's, or 1.4.0 the advertised one), or null.
  String? _storedNodeName(String nodeUuid) {
    try {
      final meta = _deviceMetaBox.get('node_${RoomModel.normalizeUuid(nodeUuid)}') ?? _deviceMetaBox.get('node_$nodeUuid');
      final name = meta?['name'];
      return name is String && name.isNotEmpty ? name : null;
    } catch (_) {
      return null; // the box is not open yet
    }
  }

  /// 1.4.0 (C-80.7 item "names"): a new board keeps the name it advertised (KIPL-2M-XXYYZZ: the name on its label, in
  /// Glide and on the radar) instead of `TMNode-<uuid tail>`. A board that already has a name (the user's, a re-add)
  /// keeps it; a board that advertised none keeps the fallback. 1.5.0 (L-90.1): a KTH keeps KIPL-KTH-XXYYZZ the same
  /// way - and until its key card DP answered, that name is what makes it a KTH ([boardKindOf]).
  Future<void> _keepAdvertisedName(String nodeUuid, String advertised) async {
    final name = advertised.trim();
    if (name.isEmpty || _storedNodeName(nodeUuid) != null) return;
    try {
      await updateNodeName(nodeUuid, name);
      _log('PROVISION', 'board $nodeUuid named "$name" (its advertised name)');
    } catch (e) {
      // the storage did not open (startupProblem says so): the board keeps the fallback name, the add goes on
      _log('PROVISION', 'board $nodeUuid: its name "$name" was not stored: $e');
    }
  }

  // =================================================================================================
  // 1.4.0: the room link (V080_design.md C-80.5, C-80.7) and identify (C-80.2)
  // =================================================================================================

  bool _isFavorites(RoomModel room) => room.id == _kFavorites || room.name.toLowerCase() == 'favorites';

  /// True for a KIPL board (a 2M panel and its chain): the room link, identify, the module view are for these.
  bool isKiplBoard(String nodeUuid) {
    if (isInputNode(nodeUuid)) return false;
    final models = _roomLinkModels[normalizeNodeUuid(nodeUuid)] ?? roomLink.modelsOf(nodeUuid);
    if (models != null && models.isNotEmpty) return true;
    return store.record(nodeUuid)?.notes[kNoteKipl] == true || deviceMapOf(nodeUuid) != null;
  }

  /// Reads the network's groups (start-up, import).
  Future<void> _loadNetworkGroups() async {
    try {
      final groups = await groupBackend.groups();
      _networkGroups
        ..clear()
        ..addAll(groups);
    } catch (e) {
      _log('ROOMLINK', 'the network\'s groups were not read: $e');
    }
  }

  /// Every room group: the rooms' and those of deleted rooms the network still holds (`room:<id>`). The room link
  /// only ever deletes these from a board.
  Set<int> roomGroupAddresses() => {
        for (final r in rooms)
          if (r.groupAddress != null) r.groupAddress!,
        for (final e in _networkGroups.entries)
          if (roomIdOfGroupName(e.value) != null) e.key,
      };

  final Map<String, Future<int?>> _allocating = {};

  /// C-80.7: the group of room [roomId] - allocated now from this phone's group range when the room has none (once,
  /// however many boards ask at the same time). Null for Favorites, a room that does not exist, or when the library
  /// could not allocate one (no network loaded, no free address): the boards' room link then stays pending.
  Future<int?> ensureRoomGroup(String roomId) {
    final index = rooms.indexWhere((r) => r.id == roomId);
    if (index < 0 || _isFavorites(rooms[index])) return Future<int?>.value();
    final have = rooms[index].groupAddress;
    if (have != null) return Future<int?>.value(have);
    // (a block body: an arrow would hand whenComplete the removed Future - this one - and it would wait for itself)
    return _allocating[roomId] ??= _allocateRoomGroup(rooms[index]).whenComplete(() {
      _allocating.remove(roomId);
    });
  }

  Future<int?> _allocateRoomGroup(RoomModel room) async {
    final name = roomGroupName(room.id);
    try {
      final groups = await groupBackend.groups();
      _networkGroups
        ..clear()
        ..addAll(groups);
      // a group the network kept for this room (the app stopped between the two writes) is taken again
      int? address;
      for (final e in groups.entries) {
        if (e.value == name) address = e.key;
      }
      address ??= await groupBackend.addGroup(name);
      if (address == null || !isGroupAddress(address)) {
        _log('ROOMLINK', 'room "${room.name}": no group could be allocated (${address == null ? 'none free' : meshHex(address)})');
        return null;
      }
      _networkGroups[address] = name;
      room.groupAddress = address;
      await _roomBox.put(room.id, room.toMap());
      _log('ROOMLINK', 'room "${room.name}" has the group ${meshHex(address)} ($name)');
      await saveNetwork();
      notifyListeners();
      return address;
    } catch (e) {
      _log('ROOMLINK', 'room "${room.name}": the group was not allocated: $e');
      return null;
    }
  }

  /// The group board [nodeUuid] must hold: its room's (allocated now if needed), null in Favorites or in no room.
  Future<int?> _wantedRoomGroupOf(String nodeUuid) async {
    final room = getRoomForBoard(nodeUuid);
    if (room == null || _isFavorites(room)) return null;
    return ensureRoomGroup(room.id);
  }

  /// Starts the room link job of board [nodeUuid] (its room changed, it was configured after a connect). Not for a
  /// board being reset or not in the network; without a link the job ends "pending" at its first send.
  void _scheduleRoomLink(String nodeUuid) {
    if (_disposed) return;
    final key = normalizeNodeUuid(nodeUuid);
    if (resettingNodeUuids.contains(key)) return;
    if (!provisionedNodes.any((n) => normalizeNodeUuid(n.uuid) == key)) return;
    unawaited(roomLink.reconcile(nodeUuid).then((_) => _retireRoomGroups()));
  }

  /// The room link job of every board (start-up, the session after a connect does it node by node); then the groups
  /// of deleted rooms that no board holds any more leave the network's database.
  Future<void> reconcileRoomLinks() async {
    final jobs = [
      for (final n in List.of(provisionedNodes))
        if (!resettingNodeUuids.contains(normalizeNodeUuid(n.uuid))) roomLink.reconcile(n.uuid),
    ];
    await Future.wait(jobs);
    await _retireRoomGroups();
  }

  bool _retiring = false;

  /// The group of a deleted room goes once no board holds it (as far as this phone made the links).
  Future<void> _retireRoomGroups() async {
    if (_retiring || _disposed) return;
    _retiring = true;
    try {
      final live = {for (final r in rooms) r.id};
      for (final e in Map.of(_networkGroups).entries) {
        final roomId = roomIdOfGroupName(e.value);
        if (roomId == null || live.contains(roomId)) continue;
        // review fix L-2: a group an unanswered Add may have left on a board counts as held too
        if (store.records.any((rec) => rec.roomLink.allMaybeGroups.contains(e.key))) continue;
        if (roomLink.isWorkingAny) continue;
        try {
          if (await groupBackend.removeGroup(e.key)) {
            _log('ROOMLINK', 'group ${meshHex(e.key)} of the deleted room $roomId left the network');
            await saveNetwork();
          }
        } catch (err) {
          _log('ROOMLINK', 'group ${meshHex(e.key)} not removed: $err');
        }
        _networkGroups.remove(e.key);
      }
    } finally {
      _retiring = false;
    }
  }

  /// 1.4.0 review fix (L-1, L-8): the firmware board [nodeUuid] runs - its MAP header's, as the configurator stored it
  /// at the last connect; null while no MAP was read.
  List<int>? kiplFirmwareOf(String nodeUuid) => recordFirmware(store.record(nodeUuid));

  /// The room link of board [nodeUuid] as the board page shows it ("Room link: on (group 0xC001)" ...; review L-3:
  /// the Scene Server's part in [RoomLinkStatus.scenes]).
  RoomLinkStatus roomLinkStatusOf(String nodeUuid) {
    final room = getRoomForBoard(nodeUuid);
    final inRoom = room != null && !_isFavorites(room);
    final status = roomLinkStatus(
      kipl: isKiplBoard(nodeUuid),
      inRoom: inRoom,
      wanted: inRoom ? room.groupAddress : null,
      models: _roomLinkModels[normalizeNodeUuid(nodeUuid)] ?? roomLink.modelsOf(nodeUuid) ?? const [],
      record: store.record(nodeUuid)?.roomLink,
      firmware: kiplFirmwareOf(nodeUuid),
      working: roomLink.isWorking(nodeUuid),
      supported: roomLinkSupported,
    );
    if (status.phase == RoomLinkPhase.off && room != null && _isFavorites(room)) {
      return const RoomLinkStatus(RoomLinkPhase.off, detail: 'Favorites is not a room');
    }
    return status;
  }

  /// Review fix (L-1, L-11): the room link lines of room [roomId] - the room page's sentence, Home's short part; none
  /// for Favorites or a room without a KIPL board.
  RoomLinkSummary roomLinkSummaryOf(String roomId) {
    final room = rooms.where((r) => r.id == roomId).firstOrNull;
    if (room == null || _isFavorites(room)) return RoomLinkSummary.none;
    return RoomLinkSummary.of([
      for (final n in getBoardsForRoom(roomId))
        if (isKiplBoard(n.uuid)) (getNodeDisplayName(n.uuid), roomLinkStatusOf(n.uuid)),
    ], group: room.groupAddress);
  }

  /// Review fix (L-3): the boards of [memberUuids] whose Scene Server does not hold the group of room [roomId] (as
  /// the boards confirmed it) - a Scene Recall to the room group does not reach them. Their names.
  List<String> roomScenesMissing(String roomId, Iterable<String> memberUuids) {
    final room = rooms.where((r) => r.id == roomId).firstOrNull;
    final group = room?.groupAddress;
    return [
      for (final uuid in memberUuids)
        if (group == null || !(store.record(uuid)?.roomLink.groupsOf(kSigSceneServer).contains(group) ?? false))
          getNodeDisplayName(uuid),
    ];
  }

  /// Runs board [nodeUuid]'s room link job now (the board page's Retry); its status when it ends.
  Future<RoomLinkStatus> retryRoomLink(String nodeUuid) async {
    final status = await roomLink.reconcile(nodeUuid);
    unawaited(_retireRoomGroups());
    return status;
  }

  /// C-80.2: IDENTIFY - board [nodeUuid]'s status LED (module 0: of every module of its chain; 1..7: of the module at
  /// that chain position) blinks fast for [seconds] and its backlight wakes up. Only for KIPL boards; review fix
  /// (L-8): a board whose MAP says firmware older than 0.8.0 is answered at once - nothing is sent. An Identify of the
  /// whole board also tells how many modules its chain has (review L-5).
  Future<IdentifyResult> identifyBoard(String nodeUuid,
      {int module = kIdentifyAllModules, int seconds = kIdentifySeconds}) async {
    if (!isKiplBoard(nodeUuid)) return const IdentifyResult(IdentifyOutcome.notSupported);
    final firmware = kiplFirmwareOf(nodeUuid);
    if (firmware != null && !hasRoomLinkFirmware(firmware)) {
      _log('IDENTIFY', 'board $nodeUuid: firmware ${firmware.join('.')} has no IDENTIFY (0.8.0 and later)');
      return const IdentifyResult(IdentifyOutcome.needsFirmware);
    }
    if (proxyState != ProxyConnectionState.connected) return const IdentifyResult(IdentifyOutcome.noLink);
    final unicast = await meshRequests.nodeUnicast(nodeUuid);
    if (unicast == null) return const IdentifyResult(IdentifyOutcome.notSupported);
    _log('IDENTIFY', 'board $nodeUuid @${meshHex(unicast)}: ${seconds}s, ${module == 0 ? 'every module' : 'module $module'}');
    // the fix-diff checks (note 5, the re-check's F2): no IDENTIFY {0, 0} while this one is on its way (it may wait
    // for its turn at the board) or blinks - {0, 0} would end it; it blinks from its answer on
    final key = normalizeNodeUuid(nodeUuid);
    final blinks = seconds > 0;
    if (blinks) {
      _identifiedAt[key] = _now();
      _identifying[key] = (_identifying[key] ?? 0) + 1;
    }
    final IdentifyResult result;
    try {
      result = await identifyKiplBoard(meshRequests, unicast, seconds: seconds, module: module, log: _log);
    } finally {
      if (blinks) {
        final left = (_identifying[key] ?? 1) - 1;
        if (left > 0) {
          _identifying[key] = left;
        } else {
          _identifying.remove(key);
        }
        _identifiedAt[key] = _now();
      }
    }
    if (result.ok && module == kIdentifyAllModules) await _chainReading(nodeUuid, result.modules);
    return result;
  }

  /// When this phone's last Identify of board [uuid] that blinks was asked or answered (normalised UUID).
  final Map<String, DateTime> _identifiedAt = {};

  /// The re-check of the fix diff (F2): this phone's Identifies of board [uuid] still on their way - waiting for their
  /// turn at the board (one request per node at a time) or for its answer (normalised UUID).
  final Map<String, int> _identifying = {};

  /// No IDENTIFY {0, 0} to board [key] now: an Identify of this phone is on its way, or it blinks ({0, 0} would end
  /// it; the fix-diff checks: note 5 and the re-check's F2).
  bool _identifyBlinks(String key) {
    if ((_identifying[key] ?? 0) > 0) return true;
    final at = _identifiedAt[key];
    return at != null && _now().difference(at) < const Duration(seconds: kIdentifySeconds + 1);
  }

  /// The second reading of a lower chain count, per board (normalised UUID).
  final Map<String, Timer> _chainRechecks = {};

  /// Review fix (L-5): after a connect (and after provisioning) a V0.8.0 board is asked how many modules its chain has
  /// (IDENTIFY {0, 0}: nothing blinks) - its size on the card and the board page. Nothing for an older board, and
  /// nothing while an Identify this phone sent is on its way or blinks: {0, 0} would end it (the fix-diff check,
  /// note 5) - asked again before each attempt (the re-check, F2).
  Future<void> _refreshChainModules(String nodeUuid, {bool recheck = false}) async {
    final firmware = kiplFirmwareOf(nodeUuid);
    if (firmware == null || !hasRoomLinkFirmware(firmware) || _disposed) return;
    final key = normalizeNodeUuid(nodeUuid);
    if (_identifyBlinks(key)) {
      _log('IDENTIFY', 'board $nodeUuid blinks for an Identify - its chain size is read at the next connect');
      return;
    }
    try {
      final unicast = await meshRequests.nodeUnicast(nodeUuid);
      if (unicast == null || _disposed) return;
      final modules =
          await readChainModules(meshRequests, unicast, log: _log, mayAsk: () => !_disposed && !_identifyBlinks(key));
      if (modules != null) await _chainReading(nodeUuid, modules, recheck: recheck);
    } catch (e) {
      // never in the way of a connect: the size then stays the MAP's
      _log('IDENTIFY', 'board $nodeUuid: the chain size was not read: $e');
    }
  }

  /// One reading [modules] of board [nodeUuid]'s chain. A count at least the program's (the MAP rule) is taken at
  /// once. A LOWER count - a module of the chain missing, or one the chain manager is still finding after a power-up
  /// (it searches again after 30 s) - is taken only when a reading at least [kChainRecheck] after the first one
  /// agrees: the recheck [kChainRecheck] later, or a connect after that; a reading sooner (an Identify of the whole
  /// board, a quick reconnect) proves nothing yet. Until then the size stays the program's (the fix-diff check,
  /// finding 2, and the re-check's F1). A count that is taken - or the one taken before - ends the recheck.
  Future<void> _chainReading(String nodeUuid, int modules, {bool recheck = false}) async {
    if (modules < 1 || modules > kMaxChainModules || _disposed) return;
    final rec = store.record(nodeUuid);
    if (rec == null) return;
    final key = normalizeNodeUuid(nodeUuid);
    final program = moduleCountOf([for (final e in deviceMapOf(nodeUuid)?.devices ?? const <KiplMapEntry>[]) e.module]);
    final low = rec.notes[kNoteChainModulesLow];
    final lowAt = rec.notes[kNoteChainModulesLowAt];
    final lowSince = lowAt is int ? _now().difference(DateTime.fromMillisecondsSinceEpoch(lowAt)) : null;
    final agrees = low == modules && (recheck || (lowSince != null && lowSince >= kChainRecheck));
    if (program == null || modules >= program || modules == rec.notes[kNoteChainModules] || agrees) {
      _chainRechecks.remove(key)?.cancel();
      await _noteChain(nodeUuid, kNoteChainModulesLow, null);
      await _noteChain(nodeUuid, kNoteChainModulesLowAt, null);
      if (await _noteChain(nodeUuid, kNoteChainModules, modules)) {
        _log('IDENTIFY', 'board $nodeUuid: $modules ${modules == 1 ? 'module' : 'modules'} in its chain');
      }
      return;
    }
    if (low != modules || lowAt is! int) {
      // the first reading of this count: the one that may confirm it comes kChainRecheck later
      await _noteChain(nodeUuid, kNoteChainModulesLow, modules);
      await _noteChain(nodeUuid, kNoteChainModulesLowAt, _now().millisecondsSinceEpoch);
    }
    _log('IDENTIFY', 'board $nodeUuid: its chain reports $modules of the $program modules its program uses - '
        '${recheck ? 'read again at the next connect' : 'read again in ${kChainRecheck.inSeconds} s'}');
    if (recheck) return;
    _chainRechecks.remove(key)?.cancel();
    _chainRechecks[key] = Timer(kChainRecheck, () {
      _chainRechecks.remove(key);
      unawaited(_refreshChainModules(nodeUuid, recheck: true));
    });
  }

  /// Writes the chain note [note] of board [nodeUuid] ([value] null: removes it); true when it changed.
  Future<bool> _noteChain(String nodeUuid, String note, int? value) async {
    if (_disposed || store.record(nodeUuid)?.notes[note] == value) return false;
    final changed = await store.setNote(nodeUuid, note, value);
    if (changed) _notifySoon();
    return changed;
  }

  /// The number of 2M modules of board [nodeUuid] (1 = 2M, 2 = 4M ...): what its chain reported (review L-5,
  /// V0.8.0: the real size), else the MAP rule of room_tiles.dart (boardModuleCount). Null when neither is known
  /// (firmware 0.7.0 and older).
  int? boardModulesOf(String nodeUuid) => _chainModulesOf(nodeUuid) ?? boardModuleCount(lampsOfNode(nodeUuid));

  /// The module count board [nodeUuid]'s chain reported, while its MAP says V0.8.0 or later; else null.
  int? _chainModulesOf(String nodeUuid) {
    final firmware = kiplFirmwareOf(nodeUuid);
    if (firmware == null || !hasRoomLinkFirmware(firmware)) return null;
    final noted = store.record(nodeUuid)?.notes[kNoteChainModules];
    return noted is int && noted >= 1 && noted <= kMaxChainModules ? noted : null;
  }

  /// Review fix (L-5): the modules board [nodeUuid]'s program drives a relay on (the MAP rule) when that is MORE than
  /// its chain reported - a module of the chain is missing (its cable, its Holtek firmware); else null.
  int? missingChainModulesOf(String nodeUuid) {
    final chain = _chainModulesOf(nodeUuid);
    final fromMap = boardModuleCount(lampsOfNode(nodeUuid));
    if (chain == null || fromMap == null || fromMap <= chain) return null;
    return fromMap;
  }

  /// "2M", "4M" ... of board [nodeUuid] ([boardModulesOf]); null when not known. 1.5.0 (L-90.1): "KTH" for a KTH (one
  /// module, but no 2M: 3 keys, the card holder).
  String? boardSizeOf(String nodeUuid) =>
      isKthBoard(nodeUuid) ? kKthSizeText : boardSizeText(boardModulesOf(nodeUuid));

  // =================================================================================================
  // 1.5.0: the hotel boards (V090_design.md C-90.4, C-90.7, C-90.9 L-90.1 .. L-90.3)
  // =================================================================================================

  /// The stamp of board [nodeUuid]'s MAP as the configurator stored it at the last connect (its provisioning, firmware,
  /// state, hashes and map CRC): a key card / lock answer heard under another one (a new program, a firmware update, a
  /// re-add) is asked again. Null while no MAP was read.
  String? _hotelStamp(String nodeUuid) {
    final rec = store.record(nodeUuid);
    if (rec == null || rec.mapPages.isEmpty) return null;
    final header = KiplMapPage.decode(rec.mapPages.first)?.header;
    if (header == null) return null;
    return '${rec.generation}/${header.firmwareVersion}/${header.state}/${header.programHash}/${header.runningHash}/'
        '${header.mapCrc}';
  }

  /// The board of this network whose element 0 is [unicast] (a DP STATUS's source), or null.
  String? _nodeAtUnicast(int unicast) {
    for (final n in provisionedNodes) {
      final known = _unicasts[normalizeNodeUuid(n.uuid)] ?? store.record(n.uuid)?.unicast;
      if (known == unicast) return n.uuid;
    }
    return null;
  }

  /// L-90.1: board [nodeUuid]'s name is a KTH's (KIPL-KTH-XXYYZZ, the name it advertised when it was added).
  bool _kthByName(String nodeUuid) => isKiplKthName(_storedNodeName(nodeUuid));

  /// L-90.1 .. L-90.3: what board [nodeUuid] is - a KTH (its DP 0xA401 answered known = 1, or - until that DP answered -
  /// its name is KIPL-KTH-XXYYZZ), a corridor panel (DP 0xA501 known = 1) or any other KIPL panel; null for a node that
  /// is not a KIPL board.
  KiplBoardKind? boardKindOf(String nodeUuid) {
    if (!isKiplBoard(nodeUuid)) return null;
    return hotel.kindOf(nodeUuid, kthName: _kthByName(nodeUuid));
  }

  bool isKthBoard(String nodeUuid) => boardKindOf(nodeUuid) == KiplBoardKind.kth;

  bool isCorridorPanel(String nodeUuid) => boardKindOf(nodeUuid) == KiplBoardKind.corridor;

  /// What board [nodeUuid]'s page and room card show: key card and main power of a KTH, the lock of a corridor panel.
  HotelBoardView hotelViewOf(String nodeUuid) {
    if (isNodeReset(nodeUuid) || !isKiplBoard(nodeUuid)) return HotelBoardView.none;
    final firmware = kiplFirmwareOf(nodeUuid);
    return hotel.viewOf(nodeUuid,
        kthName: _kthByName(nodeUuid), needsFirmware: firmware != null && !hasHotelFirmware(firmware));
  }

  /// True when a page showing board [nodeUuid] should ask its hotel DPs now: connected, a KIPL board whose MAP says
  /// firmware 0.9.0 or later (an older board, and one whose MAP was not read yet, is asked nothing), and something is
  /// not known yet ([HotelBoards.wanted]: a DP never heard, a value from before the last connect - a DP the board
  /// answered "not shown" is not asked again).
  bool mayReadHotel(String nodeUuid) {
    if (_disposed || proxyState != ProxyConnectionState.connected) return false;
    if (isNodeReset(nodeUuid) || !isKiplBoard(nodeUuid)) return false;
    final firmware = kiplFirmwareOf(nodeUuid);
    if (firmware == null || !hasHotelFirmware(firmware)) return false;
    return hotel.needsRead(nodeUuid, kthName: _kthByName(nodeUuid));
  }

  /// L-90.2 / L-90.3: DP GET of what board [nodeUuid] has to be asked (the key card first, then the main power of a KTH
  /// or the lock of a board without a key card); [refresh] (the card's refresh button): all of them again. Nothing for a
  /// board older than 0.9.0, nothing without a link. Never throws.
  Future<void> readHotelStates(String nodeUuid, {bool refresh = false}) async {
    if (_disposed || proxyState != ProxyConnectionState.connected) return;
    if (isNodeReset(nodeUuid) || !isKiplBoard(nodeUuid)) return;
    final firmware = kiplFirmwareOf(nodeUuid);
    if (firmware == null || !hasHotelFirmware(firmware)) return;
    try {
      final unicast = await meshRequests.nodeUnicast(nodeUuid);
      if (unicast == null || _disposed) return;
      await hotel.read(nodeUuid, unicast, kthName: _kthByName(nodeUuid), refresh: refresh);
    } catch (e) {
      _log('HOTEL', 'board $nodeUuid: key card / corridor lock not read: $e');
    }
  }

  /// L-90.3: releases the corridor lock of board [nodeUuid] - DP SET 0xA501 = 0 (never 1), its answer, else one DP GET.
  /// Only for a board known as a corridor panel (else nothing is sent: notCorridor). Never throws.
  Future<CorridorReleaseResult> releaseCorridorLock(String nodeUuid) async {
    if (!isCorridorPanel(nodeUuid)) return const CorridorReleaseResult(CorridorReleaseOutcome.notCorridor);
    if (proxyState != ProxyConnectionState.connected) return const CorridorReleaseResult(CorridorReleaseOutcome.noLink);
    try {
      final unicast = await meshRequests.nodeUnicast(nodeUuid);
      if (unicast == null) return const CorridorReleaseResult(CorridorReleaseOutcome.notCorridor);
      _log('HOTEL', 'board $nodeUuid: the user releases its corridor lock');
      return await hotel.release(nodeUuid, unicast);
    } catch (e) {
      _log('HOTEL', 'board $nodeUuid: release failed: $e');
      return const CorridorReleaseResult(CorridorReleaseOutcome.noAnswer);
    }
  }

  // =================================================================================================
  // Tiles
  // =================================================================================================

  /// The tiles of node [nodeUuid], in element order.
  List<LampElement> lampsOfNode(String nodeUuid) {
    final key = normalizeNodeUuid(nodeUuid);
    return [
      for (final l in lamps)
        if (l.nodeKey == key) l,
    ];
  }

  /// The tile of a device of node [nodeUuid] ([deviceType] + [deviceNumber]), else the tile at
  /// element [elementIndex] (scenes made with 1.0.0 only know a position).
  LampElement? findTile(String nodeUuid, {int? deviceType, int? deviceNumber, int? elementIndex}) {
    final tiles = lampsOfNode(nodeUuid);
    if (deviceType != null && deviceNumber != null) {
      for (final t in tiles) {
        if (t.deviceType == deviceType && t.deviceNumber == deviceNumber) return t;
      }
    }
    if (elementIndex != null) {
      for (final t in tiles) {
        if (t.elementIndex == elementIndex) return t;
      }
    }
    return null;
  }

  /// Rebuilds every node's tiles (after a node-list change or a configuration run). Calls during a
  /// rebuild are merged into one more rebuild.
  Future<void> _rebuildTiles() {
    if (_tilesQueued) return _tilesTail;
    _tilesQueued = true;
    _tilesTail = _tilesTail.then((_) async {
      _tilesQueued = false;
      await _buildAllTiles();
    }).catchError((Object e) {
      _log('TILES', 'tiles not rebuilt: $e');
    });
    return _tilesTail;
  }

  Future<void> _buildAllTiles() async {
    final all = <LampElement>[];
    final inputs = <(String, int)>[];
    for (final node in List.of(provisionedNodes)) {
      final uuid = node.uuid;
      final key = normalizeNodeUuid(uuid);
      final unicast = await requests.nodeUnicast(uuid) ?? 0;
      if (unicast > 0) _unicasts[key] = unicast;
      final composition = await configurator.loadComposition(uuid);
      // 1.2.0: a TRF-02 Input Node has no tiles; it gets its own screen (InputNodeService)
      final header = composition == null ? await requests.compositionHeader(uuid) : null;
      final isInput = composition != null
          ? isInputNodeComposition(composition)
          : isInputNodeHeader(header?['cid'], header?['pid']);
      if (isInput && unicast > 0) inputs.add((uuid, unicast));
      // 1.4.0: what the room link subscribes on this board (the board page's status reads it)
      if (composition != null) _roomLinkModels[key] = roomLinkModels(composition);
      final record = store.record(uuid);
      final last = configurator.lastResult(uuid);
      all.addAll(buildNodeTiles(
        nodeUuid: uuid,
        unicast: unicast,
        composition: composition,
        map: last?.map ?? record?.map,
        record: record,
        configuring: configurator.isConfiguring(uuid),
        runFinished: last != null || (record?.notes.containsKey(kNoteHealth) ?? false),
        previous: [
          for (final t in lamps)
            if (t.nodeKey == key) t,
        ],
      ));
    }
    lamps
      ..clear()
      ..addAll(all);
    _ownerIndexCache = null;
    _forgetGoneTiles();
    commandEngine.setTiles(lamps);
    inputNodes.setNodes(inputs);
    // 1.8.0 (L-93.3): the key-only tiles show their owners' truth from the start
    _followAllKeyOnly();
    _notifySoon();
  }

  // =================================================================================================
  // 1.2.0: Input Nodes, groups, mesh scenes
  // =================================================================================================

  /// True for a TRF-02 Input Node (composition header PID 0x0301).
  bool isInputNode(String nodeUuid) => inputNodes.isInputNode(nodeUuid);

  /// 1.6.0 (ADIO_V020_design.md C-IO.1): an input node shown as an AD IO Module - its firmware 0.2.0 or later (INFO /
  /// DIAG), or, until it answered, the name KIPL-IO-XXYYZZ it kept when it was added.
  bool isAdioModule(String nodeUuid) => isInputNode(nodeUuid) && inputNodes.isAdio(nodeUuid, name: _storedNodeName(nodeUuid));

  /// 1.6.0: "AD IO Module" or "Input module" (0.1.0, as 1.5.0 showed it) for input node [nodeUuid].
  String inputNodeKindName(String nodeUuid) => isAdioModule(nodeUuid) ? kAdioProductName : kInputModuleProductName;

  /// The groups of the mesh network.
  Future<List<GroupData>> networkGroups() async {
    final network = meshManagerApi.meshNetwork;
    if (network == null) return const [];
    try {
      return await network.groups;
    } catch (e) {
      _log('GROUP', 'groups: $e');
      return const [];
    }
  }

  /// Creates a group in the phone's network (the library allocates the address); null on failure.
  Future<GroupData?> createGroup(String name) async {
    final network = meshManagerApi.meshNetwork;
    if (network == null) return null;
    try {
      final group = await network.addGroupWithName(name);
      _log('GROUP', group == null ? 'group "$name" not added' : 'group "$name" = ${meshHex(group.address)}');
      await saveNetwork();
      return group;
    } catch (e) {
      _log('GROUP', 'add group "$name": $e');
      return null;
    }
  }

  /// Subscribes every Generic OnOff Server and Scene Server of board [nodeUuid] to [group], so that an
  /// Input Node's group messages and a group scene recall reach it. Returns what failed (empty = done).
  Future<List<String>> subscribeNodeToGroup(String nodeUuid, int group) async {
    final unicast = await requests.nodeUnicast(nodeUuid);
    final comp = await configurator.loadComposition(nodeUuid);
    if (unicast == null || comp == null) return ['the board has no composition yet'];
    final failed = <String>[];
    for (final e in comp.elements) {
      final address = e.address != 0 ? e.address : unicast + e.index;
      for (final model in [kSigGenericOnOffServer, kSigSceneServer]) {
        if (!e.sigModels.contains(model)) continue;
        if (comp.isKiplLayout1 && e.index == 0 && model == kSigGenericOnOffServer) continue;
        int? status;
        for (var t = 0; t < 3 && status == null; t++) {
          try {
            status = await requests.subscriptionAdd(unicast, address, model, group, const Duration(seconds: 4));
          } on MeshLinkDownException {
            return ['not connected'];
          }
        }
        if (status != kStatusSuccess) {
          failed.add('${meshHex(address)} ${model == kSigSceneServer ? 'Scene' : 'OnOff'}: '
              '${status == null ? 'no answer' : 'status ${meshHex(status, 2)}'}');
        }
      }
    }
    _log('GROUP', 'node $nodeUuid subscribed to ${meshHex(group)}${failed.isEmpty ? '' : ' - failed: $failed'}');
    return failed;
  }

  /// The member node of a mesh scene: unicast and its Scene Server / Setup Server elements.
  Future<MeshSceneNode?> _meshSceneNode(String uuid) async {
    final unicast = await requests.nodeUnicast(uuid);
    if (unicast == null) return null;
    final comp = await configurator.loadComposition(uuid);
    return MeshSceneNode(uuid, unicast, comp == null ? SceneElements.none : sceneElementsOf(comp, unicast));
  }

  /// True when board [nodeUuid] has a Scene Setup Server (it can store mesh scenes).
  Future<bool> canStoreScenes(String nodeUuid) async => (await _meshSceneNode(nodeUuid))?.elements.canStore ?? false;

  /// 1.4.0: the room whose group is [address], or null.
  RoomModel? roomOfGroup(int? address) {
    if (address == null) return null;
    for (final r in rooms) {
      if (r.groupAddress == address) return r;
    }
    return null;
  }

  /// 1.4.0: the one real room every member of [memberUuids] is in, when it has a group (a mesh scene of one room is
  /// offered `Recall for <room>`); else null.
  RoomModel? singleRoomOf(Iterable<String> memberUuids) {
    RoomModel? found;
    for (final uuid in memberUuids) {
      final room = getRoomForBoard(uuid);
      if (room == null || _isFavorites(room) || (found != null && found.id != room.id)) return null;
      found = room;
    }
    return found?.groupAddress == null ? null : found;
  }

  /// 1.4.0 (survey 18-Oct: "recall via group" subscribed nobody): the groups a mesh scene can be recalled through -
  /// the rooms' groups (the room link subscribes every board's Scene Server to them), and any other group to which
  /// at least one board's Scene Server is subscribed in the phone's mesh database (e.g. an Input Node's default
  /// group). A group no Scene Server listens to is not offered: a recall through it reached no board.
  Future<List<SceneRecallGroup>> sceneRecallGroups() async {
    final subscribers = <int, int>{};
    for (final n in List.of(provisionedNodes)) {
      final comp = await loadNodeComposition(meshRequests, n.uuid);
      if (comp == null) continue;
      final groups = <int>{
        for (final e in comp.elements)
          if (e.sigModels.contains(kSigSceneServer)) ...?e.subscriptions[kSigSceneServer],
      };
      for (final g in groups) {
        if (isGroupAddress(g)) subscribers[g] = (subscribers[g] ?? 0) + 1;
      }
    }
    final names = <int, String>{};
    try {
      names.addAll(await groupBackend.groups());
    } catch (e) {
      _log('GROUP', 'groups: $e');
    }
    final result = <SceneRecallGroup>[
      for (final r in rooms)
        if (r.groupAddress != null && !_isFavorites(r))
          SceneRecallGroup(r.groupAddress!, 'Room ${r.name}', roomId: r.id, boards: subscribers[r.groupAddress!] ?? 0),
    ];
    final roomGroups = roomGroupAddresses();
    for (final e in subscribers.entries) {
      if (roomGroups.contains(e.key)) continue;
      result.add(SceneRecallGroup(e.key, names[e.key] ?? 'Group', boards: e.value));
    }
    return result;
  }

  /// 1.6.0 (ADIO_V020_design.md C-IO.3, the presence set-up): the groups at least one Generic OnOff Server of a board
  /// is subscribed to in the phone's mesh database (subscribeNodeToGroup - the input node's "Default group and sensors"
  /// page - makes them), as (address, name, how many switches listen). An OnOff to such a group switches those devices.
  /// A room group is listed only when switches were subscribed to it too: the room link subscribes the vendor model
  /// and the Scene Server only, so a room's lights are reached through a scene recalled at the room group.
  Future<List<(int, String, int)>> onOffGroups() async {
    final listeners = <int, int>{};
    for (final n in List.of(provisionedNodes)) {
      if (isInputNode(n.uuid)) continue;
      final comp = await loadNodeComposition(meshRequests, n.uuid);
      if (comp == null) continue;
      for (final e in comp.elements) {
        if (!e.sigModels.contains(kSigGenericOnOffServer)) continue;
        for (final g in e.subscriptions[kSigGenericOnOffServer] ?? const <int>[]) {
          if (isGroupAddress(g)) listeners[g] = (listeners[g] ?? 0) + 1;
        }
      }
    }
    final names = <int, String>{};
    try {
      names.addAll(await groupBackend.groups());
    } catch (e) {
      _log('GROUP', 'groups: $e');
    }
    final rooms = {for (final r in this.rooms) if (r.groupAddress != null) r.groupAddress!: 'Room ${r.name}'};
    return [
      for (final e in listeners.entries) (e.key, rooms[e.key] ?? names[e.key] ?? 'Group', e.value),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
  }

  /// Sets the states of a mesh scene's members (the phone-side scene run); null when nothing was sent.
  Future<BulkResult?> _applySceneStates(SceneModel states) async {
    // 1.9.0 (L-6): a key-only entry to its owner, once
    final targets = SceneTargets.resolve(states, SceneActivationService.commandTilesOf(this));
    if (targets.isEmpty) return null;
    final run = await runSceneTargets(targets, commandEngine.bulkOnOff);
    _log('MESHSCENE', 'states set: $run');
    return run.bulk;
  }

  /// Once a second: while a node is being configured, the health chips and (every 2 s) the tiles'
  /// bind states follow; one last rebuild when the configuration ends.
  void _watchConfiguration() {
    if (_disposed) return;
    final busy = provisionedNodes.any((n) => configurator.isConfiguring(n.uuid));
    if (busy) {
      _configTicks++;
      if (_configTicks.isEven) unawaited(_rebuildTiles());
      _notifySoon();
    } else if (_configBusy) {
      unawaited(_rebuildTiles());
    }
    _configBusy = busy;
  }

  void _onSessionConfigured(String uuid, NodeConfigResult result) {
    _log('CONFIG', 'after connect: $result');
    unawaited(_rebuildTiles());
    // 1.4.0 (C-80.7): "retried on the next connect" - each KIPL board's room link job runs after its configuration
    // run of the connect (one request in flight per node: the configurator has finished with it)
    if (result.isKipl && result.stop != ConfigStop.noLink) {
      _scheduleRoomLink(uuid);
      // review fix L-5: and a V0.8.0 board says how many modules its chain has (PluginMeshRequests sends one request
      // to a node at a time; the IDENTIFY {0, 0} may well go before the room link's requests - harmless)
      unawaited(_refreshChainModules(uuid));
      // 1.9.0 (L-3): a complete board this phone configured with Publish Retransmit count 1 is written again with 0 -
      // paced, after the connect's own messages, never while the user's commands run (publication_upgrade.dart)
      if (result.complete && result.stop == ConfigStop.none) _scheduleUpgrade(uuid);
    } else if (_isInputResult(uuid, result) && result.stop != ConfigStop.noLink) {
      // 1.8.0 (I-93.1): an AD IO Module's room link (it does nothing below firmware 0.4.0); review fix L180-1: known by
      // its composition too - the tile rebuild that lists a new module may not have run yet
      _scheduleRoomLink(uuid);
    }
  }

  /// 1.9.0 (L-3): the publication upgrade of board [uuid] (nothing for a board being reset or not in the network).
  void _scheduleUpgrade(String uuid) {
    if (_disposed) return;
    final key = normalizeNodeUuid(uuid);
    if (resettingNodeUuids.contains(key) || !provisionedNodes.any((n) => normalizeNodeUuid(n.uuid) == key)) return;
    unawaited(publicationUpgrade.upgrade(uuid).then((outcome) {
      if (outcome != PublicationUpgradeOutcome.none) _log('CONFIG', 'node $uuid: retransmit upgrade ${outcome.name}');
    }));
  }

  /// 1.8.0 review fix (L180-1): node [uuid] of configuration run [result] is an input node - listed as one, or its
  /// composition says so (a module just provisioned, before the tile rebuild lists it).
  bool _isInputResult(String uuid, NodeConfigResult result) {
    if (result.isKipl) return false;
    final comp = result.composition;
    return isInputNode(uuid) || (comp != null && isInputNodeComposition(comp));
  }

  /// Renames a tile; an empty label goes back to the default (labels are kept per node UUID and
  /// device, so they survive a re-add).
  Future<void> updateLampLabel(LampElement lamp, String newLabel) async {
    await store.setLabel(lamp.nodeUuid, lamp.labelDevice, newLabel);
    await _rebuildTiles();
    notifyListeners();
  }

  // =================================================================================================
  // Health (design 4.4, 4.8)
  // =================================================================================================

  /// "Active" (design 4.7): the link is up and the node was heard within 75 s.
  bool isNodeActive(String nodeUuid) => session.isActive(nodeUuid);

  /// 1.9.0 (L-6): node [nodeUuid]'s reachability (the session's) - a key-only tap goes to an unreachable owner no more.
  NodeReach reachOf(String nodeUuid) => session.reachOf(nodeUuid);

  NodeHealth healthOf(String nodeUuid) {
    final record = store.record(nodeUuid);
    final complete = record?.configComplete ?? false;
    return mergeNodeHealth(
      configured: configurator.lastResult(nodeUuid)?.health ?? healthFromName(record?.notes[kNoteHealth]),
      // a complete node is only re-checked after each connect (MAP page 0): no "setting up" for that
      configuring: configurator.isConfiguring(nodeUuid) && !complete,
      reach: session.reachOf(nodeUuid),
      complete: complete,
    );
  }

  /// Configuration progress: live while the UI configures the node, else the last run's.
  (int, int) setupProgressOf(String nodeUuid) {
    final live = _setupProgress[normalizeNodeUuid(nodeUuid)];
    if (live != null && configurator.isConfiguring(nodeUuid)) return live;
    final notes = store.record(nodeUuid)?.notes;
    final done = notes?[kNoteStepsDone];
    final total = notes?[kNoteStepsTotal];
    return (done is int ? done : 0, total is int ? total : 0);
  }

  NodeBanner? bannerOf(String nodeUuid) {
    final (done, total) = setupProgressOf(nodeUuid);
    final health = healthOf(nodeUuid);
    // 1.5.0: a KTH leaves the mesh with SW1+SW3 (it has no SW4)
    return nodeBanner(health,
        stepsDone: done, stepsTotal: total, kth: health == NodeHealth.leftMesh && isKthBoard(nodeUuid));
  }

  String nodeStatusOf(String nodeUuid) => nodeStatusText(healthOf(nodeUuid), active: isNodeActive(nodeUuid));

  // ---- diagnostics page ----------------------------------------------------------------------------

  NodeConfigRecord? configRecordOf(String nodeUuid) => store.record(nodeUuid);
  NodeConfigResult? lastConfigResultOf(String nodeUuid) => configurator.lastResult(nodeUuid);
  KiplDeviceMap? deviceMapOf(String nodeUuid) =>
      configurator.lastResult(nodeUuid)?.map ?? store.record(nodeUuid)?.map;
  Future<KiplComposition?> compositionOf(String nodeUuid) => configurator.loadComposition(nodeUuid);
  Future<int?> nodeUnicastOf(String nodeUuid) => requests.nodeUnicast(nodeUuid);

  /// The node's unicast address as seen at the last tile rebuild, or null.
  int? knownUnicastOf(String nodeUuid) => _unicasts[normalizeNodeUuid(nodeUuid)];
  Future<int?> ownAddress() => requests.ownAddress();
  CommandStats commandStatsOf([int? nodeUnicast]) => commandEngine.stats(nodeUnicast);

  // =================================================================================================
  // Proxy link
  // =================================================================================================

  ProxyConnectionState get proxyState {
    switch (meshLink.state) {
      case MeshLinkState.connected:
        return ProxyConnectionState.connected;
      case MeshLinkState.scanning:
      case MeshLinkState.connecting:
        return ProxyConnectionState.connecting;
      case MeshLinkState.idle:
        return linkMessage != null ? ProxyConnectionState.failed : ProxyConnectionState.disconnected;
    }
  }

  bool get isAutoConnectingProxy =>
      meshLink.state == MeshLinkState.scanning || meshLink.state == MeshLinkState.connecting;

  /// The node the proxy device belongs to (Android: the BT MAC is bytes 10..15 of a KIPL UUID).
  String? get connectedProxyNodeUuid {
    final proxy = meshLink.proxy;
    if (proxy == null) return null;
    return nodeUuidOfProxy(proxy.id, [for (final n in provisionedNodes) n.uuid]);
  }

  String getConnectedProxyDisplayName() {
    final proxy = meshLink.proxy;
    if (proxy == null) return 'No Connected Device';
    final node = connectedProxyNodeUuid;
    if (node != null) return getNodeDisplayName(node);
    return proxy.name.isNotEmpty ? proxy.name : proxy.id;
  }

  /// Connects to the best proxy of this network unless the link is up or busy, the phone is
  /// provisioning or scanning for new boards, or there is no node yet. [userAction]: the user pressed
  /// Retry or Connect, so a refused permission may be asked for again; an automatic call after a
  /// refusal only reads the permission state (fix_lumflux R6, [resolveBlePermissions]).
  ///
  /// 1.2.1 (review_lumflux A1): also not while a scan for new boards is still STARTING. Its permission dialog
  /// pauses and resumes the app, and the resume (and Bluetooth turning ready) called this before the scan had
  /// set isScanningUnprovisioned - the proxy scan it started replaced the new-board scan at once, and its own
  /// permission request ran into the scan's ("a request is already running" = denied).
  Future<void> autoConnectProxy({bool userAction = false}) async {
    if (_disposed || isProvisioning || newBoardScanActive || _reAddScanning) return;
    if (meshLink.state != MeshLinkState.idle) return;
    if (!networkLoaded || meshManagerApi.meshNetwork == null) return;
    if (provisionedNodes.isEmpty) {
      _log('LINK', 'no node in this network yet - nothing to connect to');
      return;
    }
    // one permission check at a time: the system dialog pauses and resumes the app, and the resume
    // must not start a second check (and a second dialog) while the first one waits (R6)
    if (_checkingPermissions) return;
    _checkingPermissions = true;
    final String? problem;
    try {
      problem = await resolveBlePermissions(
          lastProblem: permissionProblem, userAction: userAction, ask: _askPermissions, check: _checkPermissions);
    } finally {
      _checkingPermissions = false;
    }
    permissionProblem = problem;
    if (problem != null) {
      _log('BLE', 'permissions: $problem');
      notifyListeners();
      return;
    }
    for (var i = 0; !bleReady && i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (newBoardScanActive || isProvisioning) return; // 1.2.1: started meanwhile; the link waits for it
    _userDisconnected = false;
    await meshLink.connectTo();
  }

  /// 1.2.1 (review_lumflux A4): every Bluetooth status change. A scan for new boards that could not run (or
  /// ended) because Bluetooth was not ready starts again once it is - its screen is still open. 1.1.0 only
  /// reconnected the proxy link, and the user had to find Retry.
  void _onBleStatus(BleStatus status) {
    final ready = status == BleStatus.ready;
    final cameUp = ready && !bleReady;
    final wentDown = !ready && bleReady;
    bleReady = ready;
    bleStatus = status;
    _log('BLE', 'Bluetooth status: ${status.name}');
    if (wentDown && isScanningUnprovisioned) {
      scanProblem = bleStatusMessage(status);
      _restartScanWhenReady = true;
      _log('SCAN', 'Bluetooth is not ready any more (${status.name}) - the scan for new boards stops');
      unawaited(_endNewBoardScan());
    }
    notifyListeners();
    if (!cameUp) return;
    if (_restartScanWhenReady && !isProvisioning && !newBoardScanActive && !_disposed) {
      _restartScanWhenReady = false;
      _log('SCAN', 'Bluetooth is ready - the scan for new boards starts again');
      unawaited(startUnprovisionedScan());
      return;
    }
    if (networkLoaded && !meshLink.isConnected && !_userDisconnected) unawaited(autoConnectProxy());
  }

  /// The user disconnects: no automatic reconnect until the next connect.
  Future<void> disconnectProxy() async {
    _userDisconnected = true;
    await meshLink.disconnect();
    notifyListeners();
  }

  void _onLinkEvent(MeshLinkEvent event) {
    _log('LINK', event.toString());
    switch (event.type) {
      case MeshLinkEventType.connected:
        linkMessage = null;
        // 1.5.0: a key card / lock heard before this connect is read again when its page opens (publications may have
        // been missed while the link was down)
        hotel.linkEpoch++;
        // 1.8.0 review fix (L180-1): an AD IO firmware heard before this connect is asked again by its room link
        inputNodes.linkEpoch++;
      case MeshLinkEventType.connectFailed:
        linkMessage = 'Could not connect: ${event.message}';
      case MeshLinkEventType.lost:
        linkMessage = 'Connection to the panel lost - reconnecting';
      case MeshLinkEventType.expectedDrop:
        linkMessage = null;
      case MeshLinkEventType.watchdog:
        linkMessage = 'The panels stopped answering - reconnecting';
    }
    _notifySoon();
  }

  void _onResume() {
    session.setForeground(true);
    if (meshLink.isConnected) {
      unawaited(session.onResume());
    } else if (!_userDisconnected && !isProvisioning) {
      unawaited(autoConnectProxy());
    }
  }

  // =================================================================================================
  // Scanning for new boards
  // =================================================================================================

  /// The device UUID in an unprovisioned board's 0x1827 service data (dashed form), or null.
  String? _uuidOfAdvert(DiscoveredDevice device) {
    final data = PluginLinkBackend.serviceDataOf(device, Uuid.parse('1827'));
    if (data == null || data.length < 16) return null;
    try {
      return meshManagerApi.getDeviceUuid(data);
    } catch (_) {
      return null;
    }
  }

  // ---- 1.2.1 (Keetronics' app test, 18-Oct-2026: the radar searched for ever and listed nothing) ---------
  // 1.1.0 returned SILENTLY when the mesh network was not loaded (and the plugin's load could wait for
  // ever), stopped after 10 s while the radar went on turning, kept scan errors in the log, and shared the
  // one native scanner with the proxy link's reconnects. Now the network is loaded (or the reason shown),
  // the proxy link holds off, the scan listens to ALL advertisements for [kNewBoardScan], and every board
  // heard is sorted (nearby_board.dart): new boards can be tapped, the others say why they cannot be added.

  /// How long one scan for new boards runs.
  static const Duration kNewBoardScan = Duration(seconds: 45);

  /// Why the last scan for new boards could not run (null = it ran). Shown by the scan screens.
  String? scanProblem;

  /// The last scan ran its full length and found no new board.
  bool scanEndedEmpty = false;

  /// 1.2.1 (review_apps_final 4, "final-4"): a scan for new boards ran and has stopped (its time ran out, a board
  /// was tapped, an error); false from the next start on. The scan screens then offer "Scan again" - after a
  /// failed add the radar showed a turning sweep with no scan running.
  bool scanStopped = false;

  /// Our boards heard during the scan that cannot be added now (device id -> board and reason).
  final Map<String, NearbyBoard> otherBoards = {};

  /// Distinct Bluetooth devices heard during the scan - shows that the phone's scanner works at all.
  int scanDevicesHeard = 0;
  final Set<String> _scanHeardIds = {};

  /// When the running scan started (null when none runs); a delayed start moves it to the real start.
  DateTime? scanStartedAt;

  /// 1.2.1 (review_lumflux section 6): the plugin's scan-start spacing made the scan wait until then (null = no
  /// wait). Shown as "starts in N s" - it used to look like a scan that runs and finds nothing.
  DateTime? scanWaitUntil;

  /// Once a second while the scan runs, so the screens' "N s left" moves.
  Timer? _scanTicker;

  // ---- 1.2.1 review fixes (review_lumflux A1, A2, A4, A5) -----------------------------------------------
  // A1: the scanner is held (meshLink.holdScans) from the FIRST check on, and [newBoardScanActive] is true from
  // then, so a resume after the permission dialog or Bluetooth turning ready starts no proxy scan and no second
  // permission request. Every early return ends the hold. flutter_reactive_ble ends a scan that a newer one
  // replaced with onDone and no error: the scan is restarted once, then it ends with a scanProblem saying so.
  // A2: each way a scan ends without a board says why (scanProblem, scanEndedEmpty).

  /// The checks before a scan for new boards are running (network, permissions, Bluetooth).
  bool _scanStarting = false;

  /// A screen stopped the scan while its checks ran: it does not start ([stopUnprovisionedScan]).
  bool _scanStartAborted = false;
  bool _abortResumeLink = true;

  /// A4: the scan could not run (or stopped) because Bluetooth was not ready; it runs when Bluetooth is.
  bool _restartScanWhenReady = false;

  /// Counts the scan streams, so a late onDone / onError of an ended one is ignored.
  int _scanGeneration = 0;

  /// Restarts of the running scan after another scan had replaced it (A1: at most one).
  int _scanRestarts = 0;

  /// A1: a scan for new boards is starting (its checks run) or running - the proxy link and its permission
  /// check keep out of the way.
  bool get newBoardScanActive => _scanStarting || isScanningUnprovisioned;

  /// The checks of a scan for new boards are running (the screens show "preparing").
  bool get scanStarting => _scanStarting;

  /// Seconds the running scan has left (0 when none runs).
  int get scanSecondsLeft {
    final started = scanStartedAt;
    if (!isScanningUnprovisioned || started == null) return 0;
    return (kNewBoardScan - _now().difference(started)).inSeconds.clamp(0, kNewBoardScan.inSeconds);
  }

  /// Seconds until a delayed scan start (0 = it is not waiting).
  int get scanWaitSeconds {
    final until = scanWaitUntil;
    if (!isScanningUnprovisioned || until == null) return 0;
    final ms = until.difference(_now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms + 999) ~/ 1000;
  }

  /// The device UUID read from [deviceId]'s 0x1827 service data during the last scan, or null.
  String? advertisedUuidOf(String deviceId) => _serviceDataUuidCache[deviceId];

  /// The plugin's scan-start spacing makes the next scan start wait [wait] (NordicNrfMesh.onScanDelayed).
  /// Only a wait of the scan for new boards is shown; the proxy link's are not.
  void noteScanStartDelayed(Duration wait) {
    if (!newBoardScanActive || _disposed) return;
    final until = _now().add(wait);
    scanWaitUntil = until;
    scanStartedAt = until;
    _log('SCAN', 'the scan starts in ${(wait.inMilliseconds / 1000).toStringAsFixed(1)} s '
        '(at most 5 Bluetooth scan starts in 30 s)');
    _notifySoon();
  }

  Stream<DiscoveredDevice> _openNewBoardScan() =>
      _newBoardScanHook?.call() ?? nordicNrfMesh.scanWithServices(const []);

  Stream<DiscoveredDevice> _openUnprovisionedScan() =>
      _unprovisionedScanHook?.call() ?? nordicNrfMesh.scanForUnprovisionedNodes();

  /// The start of a scan for new boards whose checks are running (final-3: a second screen joins it).
  Future<void>? _scanStartRun;

  /// Starts the scan for new boards (the screens). Completes once the scan runs, or could not start.
  ///
  /// 1.2.1 (review_apps_final 3, "final-3"): a screen opened while the start of the screen before it is still in
  /// its checks (the network load, the permission dialog, the 3-s Bluetooth wait) - that screen's Back had marked
  /// the start as aborted. The new screen wants the scan: the start goes on for it (one hold, one permission
  /// request) instead of this call returning and the start ending - the radar then said "Search finished" with no
  /// scan, no reason and no "Scan again".
  Future<void> startUnprovisionedScan() {
    final running = _scanStartRun;
    if (_scanStarting && running != null) {
      if (_scanStartAborted) {
        _scanStartAborted = false;
        _abortResumeLink = true;
        _log('SCAN', 'a screen wants the scan again - the start in its checks goes on');
        notifyListeners();
      }
      return running;
    }
    if (newBoardScanActive || isProvisioning || _disposed) return Future<void>.value();
    late final Future<void> run;
    run = _startNewBoardScan().whenComplete(() {
      if (identical(_scanStartRun, run)) _scanStartRun = null;
    });
    _scanStartRun = run;
    return run;
  }

  Future<void> _startNewBoardScan() async {
    // A1: hold first - every await below can let a resume or the Bluetooth hook run
    _scanStarting = true;
    _scanStartAborted = false;
    _restartScanWhenReady = false;
    meshLink.holdScans();
    scanProblem = null;
    scanEndedEmpty = false;
    scanStopped = false;
    notifyListeners();
    String? problem;
    try {
      problem = await _scanPreconditions();
    } catch (e) {
      problem = 'The scan could not start: $e';
      _log('SCAN', 'scan checks: $e');
    }
    _scanStarting = false;
    if (_scanStartAborted || _disposed || isProvisioning) {
      _log('SCAN', 'the scan for new boards was stopped before it started');
      // 1.2.1 (review_apps_final 2, "final-2"): the checks may have ended with "Bluetooth not ready" AFTER the
      // screen's stop cleared the wish to restart: a screen that is gone wants no scan when Bluetooth comes on
      // (that scan ran 45 s with no screen, held the proxy link and cost one of the 5 scan starts per 30 s)
      _restartScanWhenReady = false;
      meshLink.endScanHold(reconnect: _abortResumeLink && !isProvisioning);
      notifyListeners();
      return;
    }
    if (problem != null) {
      scanProblem = problem;
      meshLink.endScanHold();
      notifyListeners();
      return;
    }
    // 1.4.0 (C-80.7): this network's keys and nodes, so the radar tells its own boards from other networks'. Not
    // waited for: the scan starts as in 1.2.1; an advert sorted before the keys are read is sorted again by the next
    unawaited(_refreshMeshIdentity());
    unprovisionedDevices.clear();
    _serviceDataUuidCache.clear();
    otherBoards.clear();
    _scanHeardIds.clear();
    scanDevicesHeard = 0;
    _scanRestarts = 0;
    scanWaitUntil = null;
    isScanningUnprovisioned = true;
    scanStartedAt = _now();
    _log('SCAN', 'scan for new boards started (all advertisements, ${kNewBoardScan.inSeconds} s)');
    notifyListeners();
    try {
      _listenNewBoardScan();
    } catch (e) {
      // e.g. UnsupportedError of the plugin on a platform without BLE: said, and the hold ends
      _log('SCAN', 'scan not started: $e');
      scanProblem = bleScanErrorMessage(e);
      await _endNewBoardScan();
      return;
    }
    _armScanStop();
    _scanTicker?.cancel();
    _scanTicker = Timer.periodic(const Duration(seconds: 1), (_) => _notifySoon());
  }

  /// Why a scan for new boards cannot run now, or null: the network (A2), the permissions (asked once - the
  /// screens no longer ask first, A1), Bluetooth (A4, with its own text per status).
  Future<String?> _scanPreconditions() async {
    if (!await ensureNetworkLoaded()) {
      _log('SCAN', 'no mesh network: ${networkError ?? '-'}');
      return 'This phone\'s mesh network could not be loaded (${networkError ?? 'no answer'}). '
          'Close Lumflux and open it again; if it stays, send the debug log (Settings).';
    }
    final String? problem;
    _checkingPermissions = true;
    try {
      problem = await _askPermissions();
    } finally {
      _checkingPermissions = false;
    }
    permissionProblem = problem;
    if (problem != null) {
      _log('SCAN', 'permissions: $problem');
      return blePermissionMessage(problem);
    }
    // RxAndroidBle polls the permission once a second, so "ready" follows a grant within about 1 s
    for (var i = 0; !bleReady && i < 6; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (!bleReady) {
      _log('SCAN', 'Bluetooth not ready: ${bleStatus.name}');
      _restartScanWhenReady = true;
      return bleStatusMessage(bleStatus) ?? 'Bluetooth is not ready.';
    }
    return null;
  }

  /// Listens to a new scan stream (start, or the A1 restart).
  void _listenNewBoardScan() {
    final generation = ++_scanGeneration;
    final old = _unprovisionedScanSub;
    _unprovisionedScanSub = _openNewBoardScan().listen(
      _onScanResult,
      onError: (Object e) => _onNewBoardScanError(generation, e),
      onDone: () => _onNewBoardScanDone(generation),
    );
    if (old != null) unawaited(old.cancel());
  }

  /// The scan ends [kNewBoardScan] after it really started (a delayed start counts from then).
  void _armScanStop() {
    final end = (scanStartedAt ?? _now()).add(kNewBoardScan);
    final left = end.difference(_now());
    _unprovisionedScanStop?.cancel();
    _unprovisionedScanStop = Timer(left.isNegative ? Duration.zero : left, () {
      scanEndedEmpty = unprovisionedDevices.isEmpty;
      unawaited(_endNewBoardScan());
    });
  }

  /// A2 / A3: a scan error is shown with its meaning (the throttle with its retry time, Bluetooth off, ...).
  void _onNewBoardScanError(int generation, Object e) {
    if (generation != _scanGeneration || !isScanningUnprovisioned) return;
    _log('SCAN', 'scan error: $e');
    scanProblem = bleScanErrorMessage(e);
    if (!bleReady || '$e'.contains('(code 1)')) _restartScanWhenReady = true; // Bluetooth disabled
    unawaited(_endNewBoardScan());
  }

  /// A1: flutter_reactive_ble runs ONE scan; a newer scan anywhere in the app ends this stream with onDone and
  /// no error. 1.1.0 had no onDone: the radar said "scanning" and heard nothing until its timer ran out.
  void _onNewBoardScanDone(int generation) {
    if (generation != _scanGeneration || !isScanningUnprovisioned) return;
    if (_scanRestarts < 1) {
      _scanRestarts++;
      _log('SCAN', 'the scan for new boards was ended by another Bluetooth scan - started again');
      _listenNewBoardScan();
      _armScanStop();
      return;
    }
    _log('SCAN', 'the scan for new boards was ended again by another Bluetooth scan - stopped');
    scanProblem = 'The scan was interrupted twice by another Bluetooth scan of Lumflux. Tap Retry; if it '
        'happens again, send the debug log (Settings).';
    unawaited(_endNewBoardScan());
  }

  /// 1.4.0: reads this network's NetKeys and nodes from the network export (the radar's [meshIdentity]).
  Future<void> _refreshMeshIdentity() async {
    try {
      final identity = MeshNetworkIdentity.fromExport(await meshManagerApi.exportMeshNetwork());
      if (identity != null) meshIdentity = identity;
    } catch (e) {
      _log('SCAN', 'this network\'s identity was not read: $e');
    }
  }

  /// 1.4.0: the board of this network a 0x1828 advert is: by its Node Identity's address, else (a Network ID) by the
  /// MAC a KIPL UUID carries (Android). Null when it cannot be told.
  String? _ownBoardOf(DiscoveredDevice device, ProxyIdentity identity) {
    final uuids = [for (final n in provisionedNodes) n.uuid];
    final byIdentity = identity.nodeUuid;
    if (byIdentity != null) {
      final key = normalizeNodeUuid(byIdentity);
      for (final uuid in uuids) {
        if (normalizeNodeUuid(uuid) == key) return uuid;
      }
    }
    return nodeUuidOfProxy(device.id, uuids);
  }

  void _onScanResult(DiscoveredDevice device) {
    if (!isScanningUnprovisioned) return;
    if (_scanHeardIds.add(device.id)) {
      scanDevicesHeard = _scanHeardIds.length;
      _notifySoon();
    }
    // 1.4.0: a board in a mesh whose 0x1828 data names THIS network is "In your network" (no reset advice)
    final (state, identity) = classifyBoardAdvert(device, meshIdentity);
    if (state == null) return;
    final name = device.name.isEmpty ? device.id : device.name;
    if (state == BoardAdvertState.unprovisioned) {
      final uuid = _uuidOfAdvert(device);
      final hadUuid = _serviceDataUuidCache.containsKey(device.id);
      if (uuid != null) _serviceDataUuidCache[device.id] = uuid;
      final known = unprovisionedDevices[device.id];
      if (known == null) {
        otherBoards.remove(device.id);
        unprovisionedDevices[device.id] = device;
        _log('SCAN', 'found $name RSSI ${device.rssi}${uuid == null ? ' (no device UUID in its advert yet)' : ''}');
        notifyListeners();
        return;
      }
      // A5: every later advert of a listed board counts. With CALLBACK_TYPE_ALL_MATCHES the first result can
      // come before the scan response (no name: the tile read "TMNode-xxxx" for good) or without the service
      // data (no device UUID: the tap failed with "not seen in the last scan"); 1.1.0 ignored the rest.
      final merged = _mergeAdverts(known, device);
      unprovisionedDevices[device.id] = merged;
      final named = known.name.isEmpty && merged.name.isNotEmpty;
      final gotUuid = !hadUuid && uuid != null;
      if (named || gotUuid) {
        _log('SCAN', '${merged.name.isEmpty ? device.id : merged.name}: ${[if (named) 'name', if (gotUuid) 'device UUID'].join(' and ')} '
            'from a later advert');
        notifyListeners();
      }
      return;
    }
    if (unprovisionedDevices.containsKey(device.id)) return; // the same board, other advert type
    if (otherBoards[device.id]?.state == state) return;
    if (state == BoardAdvertState.ownNetwork) {
      final node = _ownBoardOf(device, identity);
      otherBoards[device.id] = NearbyBoard.of(device, state,
          nodeUuid: node,
          boardName: node == null ? null : getNodeDisplayName(node),
          roomName: node == null ? null : getRoomForBoard(node)?.name);
      _log('SCAN', '$name heard: in this network${node == null ? ' (node not known by its advert)' : ' = $node'}');
      notifyListeners();
      return;
    }
    otherBoards[device.id] = NearbyBoard.of(device, state);
    _log('SCAN', '$name heard: ${state.name} - not addable now');
    notifyListeners();
  }

  /// A5: [later] (the newest advert of a device) with what it lacks taken from [earlier].
  static DiscoveredDevice _mergeAdverts(DiscoveredDevice earlier, DiscoveredDevice later) => DiscoveredDevice(
        id: later.id,
        name: later.name.isNotEmpty ? later.name : earlier.name,
        serviceData: later.serviceData.isNotEmpty ? later.serviceData : earlier.serviceData,
        manufacturerData: later.manufacturerData.isNotEmpty ? later.manufacturerData : earlier.manufacturerData,
        rssi: later.rssi,
        serviceUuids: later.serviceUuids.isNotEmpty ? later.serviceUuids : earlier.serviceUuids,
        connectable: later.connectable,
      );

  /// The screens' stop: they close, a board was tapped (provisioning, [resumeLink] false: the caller takes the
  /// radio next - no reconnect is scheduled), or the scan restarts. 1.2.1: also during the scan's checks (it
  /// then does not start, A1), and a restart when Bluetooth comes back is no longer wanted (A4, A6).
  Future<void> stopUnprovisionedScan({bool resumeLink = true}) {
    _restartScanWhenReady = false;
    if (_scanStarting) {
      _scanStartAborted = true;
      _abortResumeLink = resumeLink;
    }
    return _endNewBoardScan(resumeLink: resumeLink);
  }

  /// Ends the running scan (its timer, an error, A1's second interruption, Bluetooth going off, or a screen).
  Future<void> _endNewBoardScan({bool resumeLink = true}) async {
    _scanGeneration++; // a late onDone / onError of this stream is ignored
    _unprovisionedScanStop?.cancel();
    _unprovisionedScanStop = null;
    _scanTicker?.cancel();
    _scanTicker = null;
    final sub = _unprovisionedScanSub;
    _unprovisionedScanSub = null;
    // the scan stops the moment cancel() is called; its Future only reports the clean-up and may be a
    // root-zone Future (as in MeshLink._scan) - awaiting it hung provision() in fake time
    unawaited(sub?.cancel());
    if (isScanningUnprovisioned) {
      isScanningUnprovisioned = false;
      scanStopped = true; // final-4: the screens offer "Scan again"
      scanStartedAt = null;
      scanWaitUntil = null;
      _log('SCAN', 'scan stopped: ${unprovisionedDevices.length} new, ${otherBoards.length} other board(s), '
          '$scanDevicesHeard Bluetooth device(s) heard${scanProblem == null ? '' : ' - $scanProblem'}');
      meshLink.endScanHold(reconnect: resumeLink);
      _notifyScanEnded();
    }
  }

  /// 1.3.0 R1 (review_lumflux_130 finding 1): a scan screen closed while its scan runs stops it from dispose(),
  /// which runs while the widget tree is locked (finalizeTree, in the frame's persistent callbacks). The stop
  /// above stays exactly where it is; only the listeners hear it at the end of that frame. A notify inside the
  /// locked tree threw in debug, and in release it marked Home dirty without asking for a frame (Home froze for
  /// setState-only changes until something else drew one).
  void _notifyScanEnded() {
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      notifyListeners();
      return;
    }
    scheduler.addPostFrameCallback((_) {
      if (_disposed) return;
      notifyListeners();
      scheduler.ensureVisualUpdate();
    }, debugLabel: 'MeshController scan ended');
  }

  /// Why the last re-add scan found nothing, when it was not the time-out (A2).
  String? _reAddProblem;

  /// Scans 0x1827 for the board with [uuid] (re-add, C-10.5 step 2).
  Future<DiscoveredDevice?> _findUnprovisioned(String uuid, Duration timeout) async {
    final key = normalizeNodeUuid(uuid);
    final found = Completer<DiscoveredDevice?>();
    _reAddFound = found;
    _reAddScanning = true;
    _reAddProblem = null;
    StreamSubscription<DiscoveredDevice>? sub;
    final timer = Timer(timeout, () {
      if (!found.isCompleted) found.complete(null);
    });
    meshLink.holdScans(); // 1.2.1: no proxy scan may take the scanner meanwhile
    var restarts = 0;
    void listen() {
      sub = _openUnprovisionedScan().listen((device) {
        final advertised = _uuidOfAdvert(device);
        if (advertised != null && normalizeNodeUuid(advertised) == key && !found.isCompleted) {
          _serviceDataUuidCache[device.id] = advertised;
          found.complete(device);
        }
      }, onError: (Object e) {
        // 1.2.1 (A2): the reason reaches the status text, not only the log
        _log('SCAN', 're-add scan: $e');
        _reAddProblem ??= bleScanErrorMessage(e);
        if (!found.isCompleted) found.complete(null);
      }, onDone: () {
        // 1.2.1 (A1): replaced by another scan - once more, then give up with a reason
        if (found.isCompleted) return;
        if (restarts++ < 1) {
          _log('SCAN', 're-add scan ended by another Bluetooth scan - started again');
          listen();
          return;
        }
        _reAddProblem ??= 'the scan was interrupted twice by another Bluetooth scan of Lumflux';
        found.complete(null);
      });
    }

    try {
      listen();
      return await found.future;
    } finally {
      timer.cancel();
      unawaited(sub?.cancel());
      _reAddScanning = false;
      _reAddFound = null;
      meshLink.endScanHold(); // a provisioning that follows releases the link (and cancels a reconnect)
    }
  }

  // =================================================================================================
  // Provisioning (design 4.5)
  // =================================================================================================

  void _status(String text) {
    provisioningStatusText = text;
    _log('PROVISION', text);
    _notifySoon();
  }

  /// 1.0.0's call: true when the board is provisioned AND configured (design 4.5 step 10).
  Future<bool> provisionDevice(DiscoveredDevice device) async => await provision(device) == ProvisionResult.ok;

  /// Provisions [device] (PB-GATT only), then connects to it as a proxy and configures it.
  /// A failure after the keys are in the node is not a provisioning failure: the node stays with
  /// health "incomplete" and its configuration resumes on the next proxy connect.
  Future<ProvisionResult> provision(DiscoveredDevice device, {String? roomId}) async {
    // 1
    if (isProvisioning) return ProvisionResult.failed;
    isProvisioning = true;
    _cancelRequested = false;
    provisioningStepsDone = 0;
    provisioningStepsTotal = 0;
    _status('Starting...');

    // 3 (looked up first: nothing is released for a board this phone cannot provision). Android: the UUID of
    //   the 0x1827 service data (any advert of the last scan, A5); iOS: the device id. 1.2.1: the scan's UUID on
    //   every platform but iOS (was Android only), so the flow also runs in host tests.
    final uuid = Platform.isIOS ? device.id : _serviceDataUuidCache[device.id];
    // 1.2.1: the plugin takes the radio next - no reconnect is scheduled. 1.2.1 (review_apps_final 5, "final-5"):
    // unless the UUID was not seen - then nothing takes the radio, and the reconnect the scan's hold kept (the
    // link was down with a reconnect due) runs; with reconnect false it was dropped and Home stayed "not
    // connected" until a resume, a Bluetooth change or Connect
    await stopUnprovisionedScan(resumeLink: uuid == null);
    if (uuid == null) {
      provisioningStatusText = 'Provisioning failed: this board was not seen in the last scan - scan again';
      _log('PROVISION', provisioningStatusText);
      isProvisioning = false;
      notifyListeners();
      return ProvisionResult.failed;
    }
    _provisioningUuid = uuid;
    ProvisioningEvent? events;
    var subs = <StreamSubscription<Object?>>[];
    try {
      // 2 the plugin owns the radio until it is done (D4)
      await meshLink.release();
      // 4 a board provisioned before: its old entry goes; room, node name and labels stay (keyed by UUID)
      _nodeGuard.expectRemoval(uuid); // R7: if the provisioning fails, the old entry stays gone
      // 1.4.0 (survey 18-Oct): the guard is relaxed only while the old entry is deleted. The drop of THIS board is
      // expected anyway (expectRemoval); 1.3.0 relaxed it for the whole provisioning (up to a minute), so a node
      // list that lost any other node meanwhile was accepted too
      _isUserInitiatedReset = true;
      try {
        await _deleteFromNetwork(uuid);
      } finally {
        _isUserInitiatedReset = false;
      }
      final key = normalizeNodeUuid(uuid);
      lamps.removeWhere((l) => l.nodeKey == key);
      _ownerIndexCache = null;
      completedResetNodeUuids.removeWhere((u) => normalizeNodeUuid(u) == key);
      // 5
      await meshManagerApi.cleanProvisioningData();
      if (_cancelRequested) throw NrfMeshProvisioningException(ProvisioningFailureCode.unknown, 'cancelled');
      // 6 PB-GATT only (D3); the plugin's guard is 60 s
      _phase = _ProvisionPhase.provisioning;
      events = ProvisioningEvent();
      subs = _listenProvisioning(events);
      _status('Provisioning...');
      final provisionHook = _provisionHook;
      final node = provisionHook != null
          ? await provisionHook(device, uuid, events)
          : await nordicNrfMesh.provisioning(meshManagerApi, bleMeshManager, device, uuid,
              events: events, reconnectAndConfigure: false);
      // 7
      final unicast = await requests.nodeUnicast(node.uuid) ?? await node.unicastAddress;
      await store.resetForProvisioning(node.uuid, unicast);
      hotel.forget(node.uuid); // 1.5.0: its key card / lock are asked again once its MAP is read
      // 1.4.0 review fix (L-2): a node provisioned just now holds no subscription - its vendor DP model's list is known
      // to be empty, so a board added to Favorites gets no Delete All and one added to a room one Overwrite
      await store.noteRoomLinkSet(node.uuid, kKiplVendorModelId, null);
      // 1.4.0: the board keeps its advertised name (KIPL-2M-XXYYZZ) unless it has one already
      await _keepAdvertisedName(node.uuid, device.name);
      final room = roomId ?? activeRoomIdForProvisioning;
      if (room != null) await assignBoardToRoom(node.uuid, room);
      _log('PROVISION', 'node ${node.uuid} provisioned at ${meshHex(unicast)}');
      _nodeGuard.cancelRemoval(node.uuid); // in the network again
      session.resetReach(node.uuid); // 1.2.1 (B4): a re-added node is no longer "left the mesh"
      await saveNetwork();
      await refreshProvisionedNodes();
    } catch (e) {
      final why = e is NrfMeshProvisioningException ? (e.message ?? e.code?.name ?? 'unknown') : '$e';
      _log('PROVISION', 'failed: $why');
      provisioningStatusText = 'Provisioning failed: $why';
      _phase = _ProvisionPhase.idle;
      // fix_lumflux R7: step 4 may have deleted the old entry of a re-added board; the node list is refreshed
      // so no ghost board stays behind (1.4.0: the guard accepts that drop because it was expected - expectRemoval
      // above - not because the whole provisioning counted as a user action)
      await refreshProvisionedNodes();
      isProvisioning = false;
      await _endProvisioningEvents(events, subs);
      meshLink.resume();
      notifyListeners();
      return ProvisionResult.failed;
    }
    await _endProvisioningEvents(events, subs);
    final nodeUuid = uuid;

    // 8 the new node as proxy (preferred), 10 s x 3
    NodeConfigResult? result;
    if (!_cancelRequested) {
      _phase = _ProvisionPhase.connecting;
      _status('Provisioned - connecting to the board...');
      final linked = await meshLink.connectTo(preferDeviceId: device.id, maxScan: kProvisionedProxyScan);
      // 9
      if (linked && !_cancelRequested) {
        _phase = _ProvisionPhase.configuring;
        _status('Provisioned - finishing setup...');
        result = await configurator.configure(nodeUuid, progress: (step, done, total) {
          provisioningStepsDone = done;
          provisioningStepsTotal = total;
          _setupProgress[normalizeNodeUuid(nodeUuid)] = (done, total);
          _status('Provisioned - finishing setup ($done/$total)');
        });
        if (result.stop == ConfigStop.none && !_cancelRequested) await linkProvisionedNode(nodeUuid, result);
      }
    }
    // 10
    _phase = _ProvisionPhase.idle;
    isProvisioning = false;
    if (meshLink.state == MeshLinkState.idle && !meshLink.reconnectPending) meshLink.resume();
    await _rebuildTiles();
    final ok = result?.ok ?? false;
    if (ok) {
      provisioningStatusText = 'Provisioning Completed';
    } else {
      final (done, total) = setupProgressOf(nodeUuid);
      provisioningStatusText = total > 0
          ? 'Provisioned - setup not finished ($done of $total). It continues when the board is in range.'
          : 'Provisioned - setup not finished. It continues when the board is in range.';
    }
    _log('PROVISION', provisioningStatusText);
    notifyListeners();
    return ok ? ProvisionResult.ok : ProvisionResult.incomplete;
  }

  /// Step 9 of [provision], after a configuration run of node [nodeUuid] that ended without a stop ([result]):
  /// 1.4.0 (C-80.7, "provisioning into a room"): a new KIPL board joins its room's link at once - it is the proxy now (in
  /// Favorites there is nothing to send). 1.8.0 review fix (L180-1): so does a new AD IO Module (its vendor model's
  /// Overwrite from firmware 0.4.0) - it is complete by the next connect, so no connect would link it. Its status, null
  /// for another node.
  @visibleForTesting
  Future<RoomLinkStatus?> linkProvisionedNode(String nodeUuid, NodeConfigResult result) async {
    final kipl = result.isKipl;
    if (!kipl && !_isInputResult(nodeUuid, result)) return null;
    _status('Provisioned - linking the ${kipl ? 'board' : 'module'} to its room...');
    final link = await roomLink.reconcile(nodeUuid);
    _log('PROVISION', link.text ?? 'room link: ${link.phase.name}');
    // review fix L-5: the chain's size for the new card (V0.8.0; IDENTIFY {0, 0} blinks nothing) - not waited for: the
    // add is done
    if (kipl) unawaited(_refreshChainModules(nodeUuid));
    return link;
  }

  /// Cancel: the plugin's provisioning (step 6), the connect to the new board (step 8, 1.2.1) or the
  /// configuration (step 9). A board that is already provisioned stays in the network with health
  /// "incomplete".
  Future<void> cancelProvisioning() async {
    final reAddScan = _reAddFound;
    if (reAddScan != null && !reAddScan.isCompleted) {
      _log('READD', 'cancelled while waiting for the board');
      _reAddCancelled = true;
      reAddScan.complete(null);
      return;
    }
    if (!isProvisioning) return;
    _cancelRequested = true;
    _log('PROVISION', 'cancel requested');
    switch (_phase) {
      case _ProvisionPhase.provisioning:
        try {
          await nordicNrfMesh.cancelProvisioning(meshManagerApi, bleMeshManager);
        } catch (e) {
          _log('PROVISION', 'cancel: $e');
        }
      case _ProvisionPhase.configuring:
        final uuid = _provisioningUuid;
        if (uuid != null) configurator.cancel(uuid);
      case _ProvisionPhase.connecting:
        // 1.2.1 (review_lumflux B5): Cancel did nothing here - up to 30 s of proxy scan and 3 x 10 s connects
        // ran on. The link attempt ends now (the scan at once, a BLE connect within its time-out); provision()
        // then ends as "setup not finished" and resumes the link, which configures the node on its next
        // connect, as after any incomplete set-up.
        _log('PROVISION', 'cancel: the connect to the new board stops');
        unawaited(meshLink.release());
      case _ProvisionPhase.idle:
        break;
    }
  }

  /// Every stream of the plugin's ProvisioningEvent gets a listener: its controllers are
  /// single-subscription, and closing one that never had a listener never completes.
  List<StreamSubscription<Object?>> _listenProvisioning(ProvisioningEvent events) => [
        events.onProvisioningInvitation.listen((_) => _status('Invite sent')),
        events.onProvisioningCapabilities.listen((_) => _status('Capabilities received')),
        events.onProvisioning.listen((_) => _status('Exchanging keys')),
        events.onProvisioningReconnect.listen((_) {}),
        events.onConfigCompositionDataStatus.listen((_) {}),
        events.onConfigAppKeyStatus.listen((_) {}),
        events.onProvisioningGattError.listen((e) => _log('PROVISION', 'GATT error: $e')),
      ];

  Future<void> _endProvisioningEvents(ProvisioningEvent? events, List<StreamSubscription<Object?>> subs) async {
    // 1.2.1: each listener is gone the moment cancel() is called; its Future (a root-zone Future for these
    // controllers) is not awaited - it never completed in fake time, so the B5 test could not reach step 8
    for (final s in subs) {
      unawaited(s.cancel().catchError((Object _) {}));
    }
    if (events == null) return;
    try {
      await events.dispose().then<void>((_) {}).timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {}
  }

  // =================================================================================================
  // Remove, re-add, finish setup (C-10.5, design 4.8)
  // =================================================================================================

  /// True once the node was reset or force-removed (the "Delete" button needs it).
  bool isNodeReset(String nodeUuid) {
    final clean = normalizeNodeUuid(nodeUuid);
    return completedResetNodeUuids.any((u) => normalizeNodeUuid(u) == clean) ||
        !provisionedNodes.any((n) => normalizeNodeUuid(n.uuid) == clean);
  }

  /// 1.0.0's call: true when the node acknowledged the reset.
  Future<bool> resetNode(ProvisionedMeshNode node) async => await removeNode(node.uuid) == NodeRemoveResult.removed;

  /// Remove (C-10.5): Config Node Reset to the node; 5 s for the Node Reset Status, one retry. With the
  /// acknowledgement the node is removed (the library deletes it itself). Without one, the caller
  /// offers Retry / Force remove / Cancel. [keepRoom] for a re-add.
  Future<NodeRemoveResult> removeNode(String nodeUuid, {bool keepRoom = false}) async {
    final key = normalizeNodeUuid(nodeUuid);
    if (resettingNodeUuids.contains(key)) return NodeRemoveResult.busy;
    resettingNodeUuids.add(key);
    _isUserInitiatedReset = true;
    // 1.4.0: a reset board forgets its subscriptions - its room link job stops, its record is cleared with the rest
    roomLink.cancel(nodeUuid);
    publicationUpgrade.cancel(nodeUuid); // 1.9.0: and its publication upgrade
    notifyListeners();
    try {
      final unicast = await requests.nodeUnicast(nodeUuid);
      if (unicast == null) {
        _log('REMOVE', 'node $nodeUuid is not in the network any more');
        await _afterRemoval(nodeUuid, keepRoom: keepRoom);
        return NodeRemoveResult.removed;
      }
      configurator.cancel(nodeUuid);
      if (!meshLink.isConnected) {
        _userDisconnected = false;
        if (!await meshLink.connectTo()) return NodeRemoveResult.noLink;
      }
      // the proxy node itself drops the link after its reset: no error for that
      final proxyNode = connectedProxyNodeUuid;
      if (proxyNode == null || normalizeNodeUuid(proxyNode) == key) meshLink.expectDrop(const Duration(seconds: 15));
      // R7: a Node Reset Status that comes after we gave up makes the library delete the node itself
      _nodeGuard.expectRemoval(nodeUuid);
      bool? acknowledged;
      for (var attempt = 0; attempt <= kNodeResetRetries && acknowledged != true; attempt++) {
        _log('REMOVE', 'Config Node Reset to ${meshHex(unicast)} (attempt ${attempt + 1})');
        acknowledged = await requests.nodeReset(unicast, kNodeResetWait);
      }
      if (acknowledged != true) {
        _log('REMOVE', 'node $nodeUuid did not acknowledge the reset');
        return NodeRemoveResult.noAnswer;
      }
      _log('REMOVE', 'node $nodeUuid acknowledged the reset');
      await _deleteFromNetwork(nodeUuid);
      await _afterRemoval(nodeUuid, keepRoom: keepRoom);
      return NodeRemoveResult.removed;
    } on MeshLinkDownException {
      return NodeRemoveResult.noLink;
    } catch (e) {
      _log('REMOVE', 'remove $nodeUuid: $e');
      return NodeRemoveResult.noAnswer;
    } finally {
      _isUserInitiatedReset = false;
      resettingNodeUuids.remove(key);
      notifyListeners();
    }
  }

  /// Force remove (C-10.5, after a missing acknowledgement and the user's confirmation): the node is
  /// deleted from this phone only; the board itself must leave with SW3+SW4 held for 8 s (1.5.0: SW1+SW3 on a KTH).
  Future<void> forceRemoveNode(String nodeUuid, {bool keepRoom = false}) async {
    _isUserInitiatedReset = true;
    try {
      configurator.cancel(nodeUuid);
      roomLink.cancel(nodeUuid);
      publicationUpgrade.cancel(nodeUuid);
      _log('REMOVE', 'force remove of $nodeUuid (local only)');
      await _deleteFromNetwork(nodeUuid);
      await _afterRemoval(nodeUuid, keepRoom: keepRoom);
    } finally {
      _isUserInitiatedReset = false;
      notifyListeners();
    }
  }

  Future<void> _deleteFromNetwork(String nodeUuid) async {
    final network = meshManagerApi.meshNetwork;
    if (network == null) return;
    try {
      final key = normalizeNodeUuid(nodeUuid);
      for (final n in await network.nodes) {
        if (normalizeNodeUuid(n.uuid) == key) {
          await network.deleteNode(n.uuid);
          _log('MESH', 'node ${n.uuid} deleted from the phone\'s network');
        }
      }
    } catch (e) {
      _log('MESH', 'delete node $nodeUuid: $e');
    }
  }

  /// After a removal: tiles, room (unless [keepRoom]) and configuration go; labels and the node name
  /// stay for a re-add (Delete forgets them).
  Future<void> _afterRemoval(String nodeUuid, {required bool keepRoom}) async {
    final key = normalizeNodeUuid(nodeUuid);
    completedResetNodeUuids.add(nodeUuid);
    lamps.removeWhere((l) => l.nodeKey == key);
    _ownerIndexCache = null;
    _forgetGoneTiles();
    commandEngine.setTiles(lamps);
    _setupProgress.remove(key);
    hotel.forget(nodeUuid); // 1.5.0: a reset board has no key card / lock this phone knows
    publicationUpgrade.cancel(nodeUuid); // 1.9.0: nothing more is sent to a removed board
    if (!keepRoom) await _unassignBoard(nodeUuid);
    await store.clearConfiguration(nodeUuid);
    await saveNetwork();
    await refreshProvisionedNodes();
  }

  /// Delete (after a reset or force remove): everything this phone kept about the board goes.
  Future<void> deleteNodeLocalData(String nodeUuid) async {
    final key = normalizeNodeUuid(nodeUuid);
    _log('REMOVE', 'local data of $nodeUuid deleted');
    roomLink.cancel(nodeUuid);
    await _unassignBoard(nodeUuid);
    try {
      await _deviceMetaBox.delete('node_${RoomModel.normalizeUuid(nodeUuid)}');
    } catch (_) {}
    await store.forget(nodeUuid);
    await inputNodes.forget(nodeUuid);
    hotel.forget(nodeUuid);
    publicationUpgrade.cancel(nodeUuid);
    _outOfStep.remove(key);
    lamps.removeWhere((l) => l.nodeKey == key);
    _ownerIndexCache = null;
    _forgetGoneTiles();
    commandEngine.setTiles(lamps);
    completedResetNodeUuids.removeWhere((u) => normalizeNodeUuid(u) == key);
    _isUserInitiatedReset = true;
    try {
      await refreshProvisionedNodes();
    } finally {
      _isUserInitiatedReset = false;
    }
    notifyListeners();
  }

  /// Re-add (C-10.5, for STALE, MISMATCH and LEFT): acknowledged reset (skipped when the board has
  /// already left the mesh; [force] = after a missing acknowledgement the user chose to go on), scan
  /// 0x1827 up to 30 s for the same UUID, provision, configure. Room, node name and labels stay.
  Future<ReAddResult> reAddNode(String nodeUuid, {bool force = false}) async {
    if (isProvisioning || _reAddScanning) return ReAddResult.busy;
    // 1.4.0 (survey 18-Oct): a board that is in no room goes to the room selected on Home - it went to whatever room
    // the last radar had left in activeRoomIdForProvisioning
    final roomId = getRoomForBoard(nodeUuid)?.id ?? roomForNewBoard;
    // 1.5.0: taken before the reset forgets its key card - a KTH leaves the mesh with SW1+SW3
    final kth = isKthBoard(nodeUuid);
    final left = session.reachOf(nodeUuid) == NodeReach.leftMesh;
    _log('READD', 'node $nodeUuid: re-add starts${left ? ' (it has left the mesh)' : ''}');
    if (left || force || !provisionedNodes.any((n) => normalizeNodeUuid(n.uuid) == normalizeNodeUuid(nodeUuid))) {
      await forceRemoveNode(nodeUuid, keepRoom: true);
    } else {
      _status('Resetting the board...');
      switch (await removeNode(nodeUuid, keepRoom: true)) {
        case NodeRemoveResult.removed:
          break;
        case NodeRemoveResult.noAnswer:
          return ReAddResult.resetNoAnswer;
        case NodeRemoveResult.noLink:
          return ReAddResult.noLink;
        case NodeRemoveResult.busy:
          return ReAddResult.busy;
      }
    }
    // the link's own proxy scan (a reconnect after the reset) must not run against this scan; the
    // provisioning would release the link a moment later anyway (D4)
    await meshLink.release();
    _status('Waiting for the board to advertise...');
    _reAddCancelled = false;
    final device = await _findUnprovisioned(nodeUuid, kReAddScan);
    if (device == null) {
      final cancelled = _reAddCancelled;
      final problem = _reAddProblem;
      if (cancelled) {
        provisioningStatusText = 'Re-add cancelled. Use Add board when the board is ready.';
      } else if (problem != null) {
        // 1.2.1 (review_lumflux A2): a scan that failed is not "the board was not found"
        _log('READD', 'node $nodeUuid: the scan failed - $problem');
        provisioningStatusText = 'The board could not be looked for: $problem';
      } else {
        _log('READD', 'node $nodeUuid not seen unprovisioned within ${kReAddScan.inSeconds} s');
        provisioningStatusText =
            'The board was not found. Hold ${leaveMeshKeys(kth: kth)} for 8 s on it, then add it again.';
      }
      notifyListeners();
      meshLink.resume();
      return cancelled ? ReAddResult.cancelled : ReAddResult.notFound;
    }
    switch (await provision(device, roomId: roomId)) {
      case ProvisionResult.ok:
        return ReAddResult.ok;
      case ProvisionResult.incomplete:
        return ReAddResult.incomplete;
      case ProvisionResult.failed:
        return ReAddResult.failed;
    }
  }

  /// "Finish setup": configures the node now (connecting first when needed).
  Future<NodeConfigResult?> finishSetup(String nodeUuid) async {
    if (!meshLink.isConnected) {
      _userDisconnected = false;
      if (!await meshLink.connectTo()) return null;
    }
    final key = normalizeNodeUuid(nodeUuid);
    final result = await configurator.configure(nodeUuid, progress: (step, done, total) {
      _setupProgress[key] = (done, total);
      _notifySoon();
    });
    await _rebuildTiles();
    notifyListeners();
    return result;
  }

  // =================================================================================================
  // Commands (design 4.7)
  // =================================================================================================

  /// A tap on a tile's switch. [onProblem] gets the text for noAnswer / notApplied / refused / no
  /// link. True when the node confirmed (or a newer tap replaced this one). 1.8.0 (L-93.3): a key-only tile whose
  /// owner is known is switched at the owner - its relay, its status (which both tiles show).
  Future<bool> setLampOnOff(LampElement lamp, bool value, {void Function(String message)? onProblem}) async {
    // 1.9.0 review fix (L190-5): a DND tap is sent whatever the phone believes of the room - every board refuses DND = 1
    // while its room is vacant (S-5.2) and answers with the old state at once, so the verdict is notApplied about 350 ms
    // later (L-2) and its text "refused - no key card in the room" (commandProblemText). 1.9.0 decided it here from the
    // last occupancy heard; a lost card-in publication (count 0) then refused a guest's DND with the card in.
    final result = await commandEngine.setOnOff(commandTargetOf(lamp), value);
    final problem = commandProblemText(result, lamp.label);
    if (problem != null) onProblem?.call(problem);
    if (value && lamp.deviceType == kDevDoNotDisturb && result.outcome == CommandOutcome.notApplied) {
      // the board refused DND: the room's occupancy is asked again (the KTH page and the services line follow it)
      _log('CMD', '${lamp.label}: DND on refused by the board'
          '${roomVacantFor(lamp.nodeUuid) ? ' - the room\'s KTH reports no key card' : ''}');
      _askOccupancyAgain(lamp.nodeUuid);
    }
    return result.isOk || result.outcome == CommandOutcome.superseded;
  }

  /// 1.9.0 (L-6): where a tap of [lamp] goes - a key-only tile's owner (its relay switches at once) while the owner is
  /// ready and not unreachable; else [lamp] itself (its board asks the owner over the room link).
  LampElement commandTargetOf(LampElement lamp) {
    final owner = ownerTileOf(lamp);
    return owner != null && _ownerServes(owner) ? owner : lamp;
  }

  /// 1.9.0 (L-6): [owner], the owner of key-only tiles, is ready and neither unreachable nor gone from the mesh - their
  /// taps go to it, and (review fix L190-3) they show its truth; otherwise they go to, and show, their own element.
  bool _ownerServes(LampElement owner) {
    if (!owner.isReady) return false;
    final reach = reachOf(owner.nodeUuid);
    return reach != NodeReach.unreachable && reach != NodeReach.leftMesh;
  }

  /// 1.9.0 (L-2, S-5.2): the room of board [nodeUuid] is vacant as its KTH (or the board itself, a KTH) reported it since
  /// this connect - occupancy 0 (the door wait, 2, is not vacant). Review fix L190-5: for the log only - a DND tap is
  /// sent whatever it says (the board decides).
  bool roomVacantFor(String nodeUuid) {
    final roomId = getRoomForBoard(nodeUuid)?.id;
    final kths = {
      if (roomId != null && roomId != _kFavorites)
        for (final b in boardUuidsOfRoom(roomId))
          if (isKthBoard(b)) normalizeNodeUuid(b),
      if (isKthBoard(nodeUuid)) normalizeNodeUuid(nodeUuid),
    };
    return kths.any((b) {
      final dp = hotel.dpOf(b, kDpOccupancy);
      return dp.exposed == true && dp.value == 0 && dp.epoch == hotel.linkEpoch;
    });
  }

  void _askOccupancyAgain(String nodeUuid) {
    final roomId = getRoomForBoard(nodeUuid)?.id;
    final boards = roomId == null || roomId == _kFavorites ? [nodeUuid] : boardUuidsOfRoom(roomId);
    for (final b in boards) {
      if (isKthBoard(b) && !hotel.isReading(b)) unawaited(readHotelStates(b, refresh: true));
    }
  }

  /// A slider released (fan 0..4, dimmer 0..10, thermostat 16..32) or a curtain button (1 open,
  /// 0 stop, 2 close).
  Future<bool> setLampValue(LampElement lamp, int value, {void Function(String message)? onProblem}) async {
    final result = await commandEngine.setValue(commandTargetOf(lamp), value);
    final problem = commandProblemText(result, lamp.label);
    if (problem != null) onProblem?.call(problem);
    return result.isOk || result.outcome == CommandOutcome.superseded;
  }

  /// Bulk OnOff (All ON / All OFF, scenes): only the tiles whose truth differs are sent; the toast
  /// names the noAnswer / notApplied tiles only.
  Future<BulkResult> bulkOnOff(Iterable<(LampElement, bool)> targets, {void Function(String message)? onErrorToast}) async {
    final result = await commandEngine.bulkOnOff(targets);
    final problem = bulkProblemText(result, (t) => t is LampElement ? t.label : meshHex(t.elementAddress));
    if (problem != null) onErrorToast?.call(problem);
    return result;
  }

  /// The tiles All ON / All OFF switch: every ready tile with a switch (a curtain with Open / Stop / Close has none - it
  /// is moved by [quickActionTargets]' curtains). 1.4.0 review fix (L-4): loads only - no scene (all 16 of every board
  /// recalled in turn) and no service (occupancy, DND, MMR, laundry: DND and MMR on together), also on Favorites; a
  /// change from 1.3.0. Room ON / OFF and a board's ON / OFF use the same tiles. 1.8.0 (L-93.3): a key-only tile whose
  /// owner is known is left out - its owner is switched (the same lamp once, not a second time over the room link).
  List<LampElement> get switchableLamps => [
        for (final l in lamps)
          if (l.isReady && l.hasSwitch && l.isLoad && ownerTileOf(l) == null) l,
      ];

  /// 1.10.0 (Keetronics 1.7.0+9, quick_action_targets.dart): what All ON / All OFF send - the switches of
  /// [switchableLamps] (loads with a switch; a key-only tile whose owner is known is left out, L-93.3 - an orphan is in)
  /// and the curtains they move (ready loads with Open / Stop / Close whose node accepts Level Set; ON opens, OFF
  /// closes). Home asks the same before its toast ("No devices to switch").
  QuickActionTargets get quickActionTargets => QuickActionTargets.resolve(lamps, ownerOf: ownerTileOf);

  /// All ON / All OFF of every board - Keetronics 1.7.0+9: the Home Quick Actions act on the whole network (every room,
  /// Favorites, no room) and open / close the curtains too. One bulk, one toast for everything that did not switch.
  Future<BulkResult> setAllLamps(bool value, {void Function(String message)? onErrorToast}) {
    final t = quickActionTargets;
    return _bulkLoads([for (final l in t.switchTargets) (l, value)], t.curtainTargets, value, onErrorToast);
  }

  /// A board's ON / OFF (1.8.0 review fix L180-2, 1.9.0 L-6): every ready load of board [nodeUuid] with a switch at the
  /// target a tap of it uses ([commandTargetOf]: a key-only tile at its owner while the owner serves it, else at its own
  /// element), once per element - a board whose only loads are key-only keeps its ON / OFF.
  List<(LampElement, bool)> boardSwitchPairs(String nodeUuid, bool on) {
    final seen = <int>{};
    final pairs = <(LampElement, bool)>[];
    for (final lamp in lampsOfNode(nodeUuid)) {
      if (!lamp.isReady || !lamp.hasSwitch || !lamp.isLoad) continue;
      final target = commandTargetOf(lamp); // 1.9.0 (L-6): the target a tap uses
      if (target.isReady && seen.add(target.elementAddress)) pairs.add((target, on));
    }
    return pairs;
  }

  /// 1.10.0 (Keetronics 1.7.0+9): the curtains a board's ON / OFF moves - its ready load curtains with Open / Stop /
  /// Close whose node accepts Level Set, at their command target (as [boardSwitchPairs]), once per element.
  List<LampElement> boardCurtains(String nodeUuid) {
    final seen = <int>{};
    final curtains = <LampElement>[];
    for (final lamp in lampsOfNode(nodeUuid)) {
      if (!lamp.isReady || !lamp.isLoad || !lamp.hasCurtainButtons || !lamp.levelSetOk) continue;
      final target = commandTargetOf(lamp);
      if (target.isReady && target.hasCurtainButtons && target.levelSetOk && seen.add(target.elementAddress)) {
        curtains.add(target);
      }
    }
    return curtains;
  }

  /// A board's ON / OFF: [boardSwitchPairs] and (Keetronics 1.7.0+9) [boardCurtains], as one bulk with one toast.
  Future<BulkResult> setBoardLamps(String nodeUuid, bool value, {void Function(String message)? onErrorToast}) =>
      _bulkLoads(boardSwitchPairs(nodeUuid, value), boardCurtains(nodeUuid), value, onErrorToast);

  /// 1.10.0: one bulk - the OnOff Sets through [bulkOnOff] (our pacing, verdicts, "already there"; no toast of its own)
  /// and the curtain moves through CommandEngine.bulkValues (bulk waits, L190-13), queued in the same turn (the OnOff
  /// jobs first); ONE toast for both ([bulkProblemText]: "No answer: Lamp 1, Curtain 1.").
  Future<BulkResult> _bulkLoads(List<(LampElement, bool)> switches, List<LampElement> curtains, bool on,
      void Function(String message)? onErrorToast) async {
    final onOff = switches.isEmpty ? Future.value(const BulkResult([])) : bulkOnOff(switches);
    final moves = curtains.isEmpty
        ? Future.value(const BulkResult([]))
        : commandEngine.bulkValues([for (final c in curtains) (c, on ? kCurtainOpen : kCurtainClose)]);
    final done = await Future.wait([onOff, moves]);
    final combined = BulkResult([...done[0].results, ...done[1].results]);
    final problem = bulkProblemText(combined, (t) => t is LampElement ? t.label : meshHex(t.elementAddress));
    if (problem != null) onErrorToast?.call(problem);
    return combined;
  }

  // ---- 1.4.0 (C-80.7): the room scope ------------------------------------------------------------------------

  /// True when [roomId] means "every board": none, Favorites (the Quick Actions there act on every board, as
  /// before 1.4.0), or a room that no longer exists.
  bool isEveryBoardScope(String? roomId) =>
      roomId == null || roomId == _kFavorites || !rooms.any((r) => r.id == roomId && !_isFavorites(r));

  /// The node UUIDs of room [roomId]'s boards (in the network).
  List<String> boardUuidsOfRoom(String roomId) => [for (final n in getBoardsForRoom(roomId)) n.uuid];

  /// Room ON / OFF of room [roomId] (any room, Favorites too: what the room page shows): every switchable tile of
  /// every board of the room, the owners of key-only devices (room_tiles.dart roomOnOffTargets).
  List<(LampElement, bool)> roomOnOffPairs(String roomId, bool on) =>
      roomOnOffTargets(switchableLamps, boardUuidsOfRoom(roomId), on);

  /// All ON / All OFF on room [roomId]; every board ([setAllLamps]) for Favorites or no room. 1.10.0: the Home Quick
  /// Actions no longer call it (Keetronics 1.7.0+9: global, [setAllLamps]); the room page's Room ON / OFF is
  /// [roomOnOffPairs].
  Future<BulkResult> setRoomLamps(String? roomId, bool value, {void Function(String message)? onErrorToast}) {
    if (isEveryBoardScope(roomId)) return setAllLamps(value, onErrorToast: onErrorToast);
    return bulkOnOff(roomOnOffPairs(roomId!, value), onErrorToast: onErrorToast);
  }

  /// The tiles Room ON would switch in [roomId] (Home's toast says "nothing to switch" when there are none).
  int roomSwitchableCount(String? roomId) =>
      isEveryBoardScope(roomId) ? switchableLamps.length : roomOnOffPairs(roomId!, true).length;

  /// Night Mode (Quick Actions): the user's Night scene, on every board (1.10.0, Keetronics 1.7.0+9: the Quick Actions
  /// are global - 1.4.0 ran it on the selected room's boards).
  ///
  /// 1.4.0 (survey 18-Oct): an empty Night scene switches nothing and says so ([NightModeOutcome.notSetUp]; Home asks
  /// the user to set it up in Scenes). 1.3.0 then lit the first tile of the first board of the whole network and
  /// switched every other tile off - with several masters in a house, a lamp somewhere "at random" stayed on and
  /// every other room went dark. There is no right automatic guess for a night light, so there is none.
  Future<NightModeOutcome> setNightMode({void Function(String message)? onErrorToast}) async {
    final scene = sceneRepository.getSceneById(SceneModel.idNightMode);
    if (scene == null || scene.lampCount == 0) return NightModeOutcome.notSetUp;
    await SceneActivationService.activateScene(scene, this, onErrorToast: onErrorToast);
    return NightModeOutcome.ran;
  }

  /// What [setNightMode] would do, without doing it (Home words its toast first).
  NightModeOutcome nightModeReadiness() {
    final scene = sceneRepository.getSceneById(SceneModel.idNightMode);
    return scene == null || scene.lampCount == 0 ? NightModeOutcome.notSetUp : NightModeOutcome.ran;
  }

  /// Party Mode (Quick Actions): the user's Party scene on every board (1.10.0: global, Keetronics 1.7.0+9); an empty
  /// Party scene switches the lights on - every [switchableLamps] tile, the curtains left alone (as 1.7.0; All ON moves
  /// them, a party does not open every curtain of the house).
  Future<void> setPartyMode({void Function(String message)? onErrorToast}) async {
    final scene = sceneRepository.getSceneById(SceneModel.idPartyMode);
    if (scene != null && scene.lampCount > 0) {
      await SceneActivationService.activateScene(scene, this, onErrorToast: onErrorToast);
      return;
    }
    await bulkOnOff([for (final l in switchableLamps) (l, true)], onErrorToast: onErrorToast);
  }

  // =================================================================================================
  // 1.8.0: the GreatWhite room (GWE_V093_design.md L-93.1 .. L-93.6)
  // =================================================================================================

  /// L-93.1: the boards' own (Glide) scene tiles (DP 0x81nn, live state = the panel's scene state), board by board in
  /// the node order, for the Scenes tab's "Board scenes".
  List<LampElement> get boardSceneTiles => [
        for (final l in lamps)
          if (l.deviceType == kDevScene && !isInputNode(l.nodeUuid)) l,
      ];

  /// L-93.1: a board scene only ever activates - the welcome scene 1 and the leave scene 2 (run by the room's
  /// occupancy; the leave scene switches things off, so it can never be "turned off").
  static bool isActivateOnlyScene(LampElement tile) =>
      tile.deviceType == kDevScene && (tile.deviceNumber == 1 || tile.deviceNumber == 2);

  /// L-93.1: a tap on a board scene - Generic OnOff Set !state (the board's V3 SCENE ON / OFF, together SCENE TOGGLE);
  /// an activate-only scene is always switched on.
  Future<bool> toggleBoardScene(LampElement tile, {void Function(String message)? onProblem}) =>
      setLampOnOff(tile, isActivateOnlyScene(tile) ? true : !tile.displayOn, onProblem: onProblem);

  /// L-93.3: the owner's tile of key-only tile [tile] - the one tile of another board of the same real room with the
  /// same device (type and number) whose relay is on that board (MAP module 0..6). Null when [tile] is no key-only tile,
  /// its board is in no real room (Favorites: no room link), no board of the room holds the relay, or two boards do (no
  /// single owner: the tile keeps its own truth, Glide warns about it).
  /// 1.9.0 (L-8): the owners of every key-only tile - [OwnerIndex] over [lamps] and [rooms], built at the first lookup
  /// of an event and kept for the rest of it (a build asks it for every tile); a tile rebuild or a room change drops it
  /// at once, and the next event builds it afresh (so a change made directly to [lamps] / [rooms] is seen too).
  OwnerIndex? _ownerIndexCache;

  OwnerIndex get _ownerIndex {
    final cached = _ownerIndexCache;
    if (cached != null) return cached;
    final built = OwnerIndex.build(lamps, rooms, isFavorites: _isFavorites);
    _ownerIndexCache = built;
    scheduleMicrotask(() {
      if (identical(_ownerIndexCache, built)) _ownerIndexCache = null;
    });
    return built;
  }

  /// 1.9.0 (L-8): a room was added, deleted or a board moved - the owner map is built again. Review fix L190-9: and every
  /// key-only tile follows its new (or no) owner at once - a tile whose owner's board left the room kept the mark and
  /// that owner's truth until its own board reported again.
  void _roomsChanged() {
    _ownerIndexCache = null;
    _followAllKeyOnly();
  }

  LampElement? ownerTileOf(LampElement tile) => _ownerIndex.ownerOf(tile);

  /// L-93.3: the truth of [changed] goes to the key-only tiles it owns, and a key-only tile takes its owner's again
  /// (its own element may publish a stale mirror). A key-only tile's own command (a scene entry) keeps its target.
  /// The command engine calls it at every change of a tile (the tests' engine through their own hook). 1.9.0 (L-6):
  /// the key-only tile's own report is compared with its owner's truth ([outOfStepAt]). Review fix L190-3: only while
  /// the owner serves the tile ([commandTargetOf]) - else the tile shows what its own element reports.
  void followOwner(CommandTile changed) {
    if (changed is! LampElement) return;
    final index = _ownerIndex;
    if (changed.keyOnly) {
      _follow(changed, index.ownerOf(changed));
      return;
    }
    final m = changed.module;
    if (m == null || m == kMapModuleNoRelay) return;
    for (final t in index.mirrorsOf(changed)) {
      _follow(t, changed);
    }
  }

  /// 1.9.0 review fixes (L190-3, L190-9): every key-only tile follows its owner again - after a tile rebuild, a room
  /// change, a change of a board's reach.
  void _followAllKeyOnly() {
    final index = _ownerIndex;
    for (final t in lamps) {
      if (t.keyOnly) _follow(t, index.ownerOf(t));
    }
  }

  /// Key-only tile [keyOnly] shows [owner]'s truth while the owner serves it (ready and reachable - its taps go there
  /// too) and is compared with it. Review fix L190-3: otherwise it shows its own board's report, unmarked - its taps go
  /// to its own element then, and that element's answer was overwritten by the absent owner's stale (or unknown) truth:
  /// the tile flipped back and the next tap sent the same target again.
  void _follow(LampElement keyOnly, LampElement? owner) {
    if (owner != null && _ownerServes(owner)) {
      _copyTruth(owner, keyOnly);
      _checkStep(keyOnly, owner);
      return;
    }
    final on = keyOnly.reportedOnOff;
    final level = keyOnly.reportedLevel;
    if (on != null) keyOnly.onOff = on;
    if (level != null) keyOnly.level = level;
    if (!commandEngine.isBusy(keyOnly.elementAddress)) {
      // a target copied from the owner is not this tile's own (re-check fix recheck-lumflux-1: the engine tells the
      // tile's own command's target with the element busy, so that one stays)
      keyOnly
        ..pendingOnOff = null
        ..pendingValue = null;
      _trackPending(keyOnly);
    }
    _checkStep(keyOnly, null);
  }

  void _copyTruth(LampElement from, LampElement to) {
    to
      ..onOff = from.onOff
      ..level = from.level;
    if (!commandEngine.isBusy(to.elementAddress)) {
      to
        ..pendingOnOff = from.pendingOnOff
        ..pendingValue = from.pendingValue;
      _trackPending(to);
    }
  }

  /// 1.9.0 (L-6, L-8): the production hook of the command engine - a key-only tile follows its owner, the pending look's
  /// clock runs, the views redraw.
  void onEngineTileChanged(CommandTile tile) {
    followOwner(tile);
    _trackPending(tile);
    _notifySoon();
  }

  /// 1.9.0 (L-6): the engine's report hook - what board [tile]'s own message said ([onOff] / [level]: which of the truth
  /// fields it carried) is kept apart from the truth a key-only tile then takes from its owner.
  void noteReported(CommandTile tile, {required bool onOff, required bool level}) {
    if (tile is! LampElement) return;
    if (onOff) tile.reportedOnOff = tile.onOff;
    if (level) tile.reportedLevel = tile.level;
    _reportedAt[tile.elementAddress] = _now();
  }

  /// Review fix L190-4: element address -> when its board last reported it (the out-of-step check does not ask a board
  /// again whose elements in question all reported after the tiles began to differ).
  final Map<int, DateTime> _reportedAt = {};

  // ---- 1.9.0 (L-6): "this panel is out of step" ------------------------------------------------------------------

  /// Key-only tile (element address) -> since when its board's report differs from its owner's truth.
  final Map<int, DateTime> _stepSince = {};

  /// Review fix L190-4: key-only board (normalised UUID) -> the timer of its next check; the boards whose check runs.
  final Map<String, Timer> _stepTimers = {};
  final Set<String> _stepChecks = {};

  /// Board (normalised UUID) -> how often one of its key-only tiles was found out of step, and the last one.
  final Map<String, (int, String, DateTime)> _outOfStep = {};

  /// 1.9.0 (L-6): how often a key-only tile of board [nodeUuid] was out of step with its owner since the app started
  /// (the diagnostics page), with the last tile's label and time; null when never.
  (int, String, DateTime)? outOfStepOf(String nodeUuid) => _outOfStep[normalizeNodeUuid(nodeUuid)];

  /// 1.9.0 (L-6): the out-of-step count of board [nodeUuid] (0 when never).
  int outOfStepCount(String nodeUuid) => outOfStepOf(nodeUuid)?.$1 ?? 0;

  /// 1.9.0 (L-6): since when key-only tile [tile]'s board reports another state than its owner (null: in step).
  DateTime? outOfStepAt(LampElement tile) => _stepSince[tile.elementAddress];

  void _checkStep(LampElement keyOnly, LampElement? owner) {
    final address = keyOnly.elementAddress;
    if (owner == null || !keyOnlyDiffers(keyOnly, owner)) {
      _stepSince.remove(address);
      if (keyOnly.outOfStep) {
        keyOnly.outOfStep = false;
        _log('TILES', '${keyOnly.label} (${getNodeDisplayName(keyOnly.nodeUuid)}): in step with its owner again');
        _notifySoon();
      }
      return;
    }
    if (_stepSince.containsKey(address) || keyOnly.outOfStep) return;
    _stepSince[address] = _now();
    _armStepCheck(keyOnly.nodeKey, kOutOfStepAfter);
  }

  /// Review fix L190-4: one check per key-only board - a timer already set (or a check running) covers a tile that
  /// begins to differ meanwhile (the check sets the next timer for it).
  void _armStepCheck(String board, Duration after) {
    if (_disposed || _stepTimers.containsKey(board) || _stepChecks.contains(board)) return;
    _stepTimers[board] = Timer(after, () => unawaited(_checkBoardStep(board)));
  }

  /// The key-only tiles of [board] that have differed from their owners for [kOutOfStepAfter] are decided together
  /// ([_decideStep]); a tile that began to differ later gets the next timer. While the user's commands run or a master
  /// press waits for its lights, the boards differ for a moment by design - the check is put off (no GET into that air).
  Future<void> _checkBoardStep(String board) async {
    _stepTimers.remove(board);
    if (_disposed) return;
    if (!commandEngine.isIdle || _masterGoing.isNotEmpty) {
      _armStepCheck(board, kOutOfStepRecheck);
      return;
    }
    final now = _now();
    final due = [
      for (final t in lamps)
        if (t.nodeKey == board && !t.outOfStep)
          if (_stepSince[t.elementAddress] case final since? when now.difference(since) >= kOutOfStepAfter) t,
    ];
    if (due.isNotEmpty) await _decideStep(board, due);
    _armNextStepCheck(board);
  }

  void _armNextStepCheck(String board) {
    if (_disposed) return;
    final now = _now();
    Duration? next;
    for (final t in lamps) {
      final since = _stepSince[t.elementAddress];
      if (t.nodeKey != board || since == null || t.outOfStep) continue;
      final left = kOutOfStepAfter - now.difference(since);
      final wait = left.isNegative ? Duration.zero : left;
      if (next == null || wait < next) next = wait;
    }
    if (next != null) _armStepCheck(board, next);
  }

  /// The tiles [due] of key-only board [board] have differed from their owners for [kOutOfStepAfter]: ONE STATES GET of
  /// that board and (review fix L190-2) one of each owner's board - the phone's owner truth may be the stale one (the
  /// owner's publication lost, count 0; another phone's board) and the panel that is right must not get the mark. A
  /// board whose elements in question all reported after the latest of the tiles began to differ (a page's STATES, a
  /// poll, a status) is not asked again. The engine applies the answers (a status heard after the ask stays); a tile
  /// still differing then is marked and counted. No answer from either board: no mark (a board that does not answer has
  /// its banner), the next change starts again.
  Future<void> _decideStep(String board, List<LampElement> due) async {
    _stepChecks.add(board);
    try {
      final began = {for (final t in due) t.elementAddress: _stepSince[t.elementAddress]!};
      final latest = began.values.reduce((a, b) => a.isAfter(b) ? a : b);
      // board (unicast) -> its UUID and the elements of it the decision needs
      final boards = <int, (String, Set<int>)>{};
      void need(LampElement t) =>
          boards.putIfAbsent(t.nodeUnicastAddress, () => (t.nodeKey, <int>{})).$2.add(t.elementAddress);
      for (final t in due) {
        need(t);
        final owner = ownerTileOf(t);
        if (owner != null) need(owner);
      }
      final answered = <int>{
        for (final b in boards.entries)
          if (b.value.$2.every((a) => _reportedAt[a]?.isAfter(latest) ?? false)) b.key,
      };
      await Future.wait([
        for (final b in boards.entries)
          if (!answered.contains(b.key))
            _statesForStep(b.value.$1, b.key).then((ok) {
              if (ok) answered.add(b.key);
            }),
      ]);
      // the engine has applied the answers - the same vendor stream brought them to it first; one turn more to be sure
      await Future<void>.delayed(Duration.zero);
      if (_disposed) return;
      for (final t in due) {
        final address = t.elementAddress;
        // in step meanwhile, or differing anew (its own 1.5 s), or marked
        if (_stepSince[address] != began[address] || t.outOfStep) continue;
        final owner = ownerTileOf(t);
        if (!lamps.any((l) => identical(l, t)) ||
            owner == null ||
            !_ownerServes(owner) ||
            !answered.contains(t.nodeUnicastAddress) ||
            !answered.contains(owner.nodeUnicastAddress) ||
            !keyOnlyDiffers(t, owner)) {
          _stepSince.remove(address);
          continue;
        }
        t.outOfStep = true;
        final before = _outOfStep[board];
        _outOfStep[board] = ((before?.$1 ?? 0) + 1, t.label, _now());
        _log('TILES', '${t.label} (${getNodeDisplayName(t.nodeUuid)}): OUT OF STEP - the board shows '
            '${t.reportedOnOff == true ? 'on' : 'off'}, its owner ${owner.onOff == true ? 'on' : 'off'} '
            '(${_outOfStep[board]!.$1} time(s))');
        _notifySoon();
      }
    } finally {
      _stepChecks.remove(board);
    }
  }

  /// One STATES GET of board [uuid] at [unicast] for the out-of-step check (told to the engine - a status heard after it
  /// is newer than the snapshot - and, review fix L190-4, to the session: a page that opens next does not ask again).
  /// True when it answered. Never throws.
  Future<bool> _statesForStep(String uuid, int unicast) async {
    try {
      commandEngine.noteStatesAsked(unicast);
      session.noteStatesAsked(uuid);
      return await meshRequests.statesGet(unicast, 0, kPolicyStatesGet.timeout) != null;
    } on MeshLinkDownException {
      return false;
    } catch (e) {
      _log('TILES', 'STATES of ${meshHex(unicast)}: $e');
      return false;
    }
  }

  // ---- 1.9.0 (L-8): the pending look after 300 ms ------------------------------------------------------------------

  final Map<int, DateTime> _pendingSince = {};
  final Map<int, Timer> _pendingTimers = {};

  void _trackPending(CommandTile tile) {
    final address = tile.elementAddress;
    if (tile.pendingOnOff == null && tile.pendingValue == null) {
      _pendingSince.remove(address);
      _pendingTimers.remove(address)?.cancel();
      return;
    }
    if (_pendingSince.containsKey(address)) return;
    _pendingSince[address] = _now();
    _pendingTimers[address] = Timer(kPendingLookAfter, () {
      _pendingTimers.remove(address);
      _notifySoon();
    });
  }

  /// 1.9.0 (L-8): [lamp] shows the pending look (60 % and a progress bar) - a command for it still runs
  /// [kPendingLookAfter] after it was asked for (a quick answer never flashes it).
  bool showsPending(LampElement lamp) {
    if (lamp.pendingOnOff == null && lamp.pendingValue == null) return false;
    final since = _pendingSince[lamp.elementAddress];
    return since != null && _now().difference(since) >= kPendingLookAfter;
  }

  /// The per-tile state of tiles that are gone (a rebuild, a removal).
  void _forgetGoneTiles() {
    final live = {for (final t in lamps) t.elementAddress};
    final boards = {for (final t in lamps) t.nodeKey};
    for (final address in [..._pendingTimers.keys]) {
      if (!live.contains(address)) _pendingTimers.remove(address)?.cancel();
    }
    // review fix L190-4: the out-of-step timers are per board
    for (final board in [..._stepTimers.keys]) {
      if (!boards.contains(board)) _stepTimers.remove(board)?.cancel();
    }
    _stepSince.removeWhere((a, _) => !live.contains(a));
    _reportedAt.removeWhere((a, _) => !live.contains(a));
    _pendingSince.removeWhere((a, _) => !live.contains(a));
  }

  // ---- 1.9.0 (L-3): the page STATES GET -----------------------------------------------------------------------------

  /// 1.9.0 (L-3): a board page or a room page opened - ONE STATES GET of each of [nodeUuids] whose states were not asked
  /// within 10 s ([kPageStatesMinGap]): a status publication that did not reach the phone is healed when the user
  /// looks. Nothing without a link.
  Future<int> refreshStatesOnOpen(Iterable<String> nodeUuids) async {
    if (_disposed || proxyState != ProxyConnectionState.connected) return 0;
    return session.askStatesOf([
      for (final uuid in nodeUuids)
        if (!isInputNode(uuid) && !isNodeReset(uuid)) uuid,
    ]);
  }

  /// L-93.3: the key-only tiles of board [nodeUuid] that no board of its room serves - its board is in a real room and
  /// no other board of the room has the device's relay (the key switches nothing). Two owners are no orphan.
  List<LampElement> orphanKeyOnlyTiles(String nodeUuid) {
    final room = getRoomForBoard(nodeUuid);
    if (room == null || _isFavorites(room)) return const [];
    final board = normalizeNodeUuid(nodeUuid);
    return [
      for (final t in lampsOfNode(nodeUuid))
        if (t.keyOnly &&
            t.deviceType >= 0 &&
            !lamps.any((o) =>
                o.module != null &&
                o.module != kMapModuleNoRelay &&
                o.deviceType == t.deviceType &&
                o.deviceNumber == t.deviceNumber &&
                normalizeNodeUuid(o.nodeUuid) != board &&
                room.hasBoard(o.nodeUuid)))
          t,
    ];
  }

  /// L-93.6: "Do not disturb: on - Make my room: off - Laundry: off" - the room's services as its boards' service tiles
  /// report them (room-wide: every board keeps the same state); a part only for a service a board of the room has a
  /// tile of that reported. Null when there is none (or [roomId] is Favorites).
  ///
  /// Review fix L180-5: per service the tile of the best source - the room's KTH while it is active, then another active
  /// board, and only when none of those reported, a board that is not active (its tile keeps its last state), the KTH
  /// first again. An offline board's stale DND no longer hides the KTH's room-wide clear.
  String? roomServicesText(String roomId) {
    if (roomId == _kFavorites) return null;
    final boards = boardUuidsOfRoom(roomId);
    int rank(int i) => (isNodeActive(boards[i]) ? 0 : 2) + (isKthBoard(boards[i]) ? 0 : 1);
    // the room's order within a rank (List.sort is not stable)
    final order = [for (var i = 0; i < boards.length; i++) i]..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a - b);
    final tiles = [for (final i in order) ...lampsOfNode(boards[i])];
    String? part(int type, String name) {
      for (final t in tiles) {
        final on = t.onOff;
        if (t.deviceType == type && on != null) return '$name: ${on ? 'on' : 'off'}';
      }
      return null;
    }

    final parts = [
      ?part(kDevDoNotDisturb, 'Do not disturb'),
      ?part(kDevMakeMyRoom, 'Make my room'),
      ?part(kDevLaundry, 'Laundry'),
    ];
    return parts.isEmpty ? null : parts.join(' - ');
  }

  /// L-93.2: board / module [uuid] is in a real room (not Favorites, not in no room) - the room link can reach it.
  bool inRealRoom(String uuid) {
    final room = getRoomForBoard(uuid);
    return room != null && !_isFavorites(room);
  }

  /// L-93.2: the devices the room actions of AD IO Module [ioUuid] may name - the lamps, fans and dimmers of the boards
  /// of its room (of every board while it is in no real room), one entry per device as its V3 param word (lamp 0x00nn,
  /// fan 0x51nn, dimmer 0x61nn), named after the tile of the board that holds its relay ("Entrance (Room panel)").
  List<(int, String)> roomDeviceChoices(String ioUuid) {
    final room = getRoomForBoard(ioUuid);
    final real = room != null && !_isFavorites(room);
    final boards = real ? boardUuidsOfRoom(room.id) : [for (final n in provisionedNodes) n.uuid];
    final byParam = <int, (String, bool)>{};
    // 1.9.0 (L-6): the boards that hold a relay of each device (MAP module 0..6) - two of them are two lamps with one
    // number (Glide: give the second its own number); a room toggle switches both, each from its own state
    final relayBoards = <int, Set<String>>{};
    for (final uuid in boards) {
      if (isInputNode(uuid)) continue;
      for (final t in lampsOfNode(uuid)) {
        if (t.deviceType != kDevSwitch && t.deviceType != kDevFan && t.deviceType != kDevDimmer) continue;
        if (t.deviceNumber < 1 || t.deviceNumber > 0xFF) continue;
        final param = roomParamOf(t.deviceType, t.deviceNumber);
        final known = byParam[param];
        if (known == null || (!t.keyOnly && !known.$2)) byParam[param] = ('${t.label} (${getNodeDisplayName(uuid)})', !t.keyOnly);
        final m = t.module;
        if (m != null && m != kMapModuleNoRelay) relayBoards.putIfAbsent(param, () => <String>{}).add(t.nodeKey);
      }
    }
    final params = byParam.keys.toList()..sort();
    String label(int p) {
      final relays = relayBoards[p]?.length ?? 0;
      return relays > 1 ? '${byParam[p]!.$1} ${relayOnBoardsText(relays)}' : byParam[p]!.$1;
    }

    return [for (final p in params) (p, label(p))];
  }

  /// Review note X6: the boards of AD IO Module [ioUuid]'s room whose MAP says a panel firmware older than V0.9.3 and
  /// that room set-up [kind] depends on - "Room panel (0.9.2)": for the two-way switch and the balcony the board with the
  /// relay of each of [targets] (V3 param words; a V0.9.2 owner drops ROOM TOGGLE), for the door contact every board of
  /// the room (a V0.9.2 KTH ignores the door word, a V0.9.2 panel takes the door wait for a card-in). Boards whose MAP
  /// was not read are not named; none when the module is in no real room.
  List<String> roomSetupOldBoards(String ioUuid, RoomInputKind kind, Iterable<int> targets) {
    final room = getRoomForBoard(ioUuid);
    if (room == null || _isFavorites(room)) return const [];
    final wanted = {for (final t in targets) if (t > 0) t};
    final names = <String>[];
    for (final uuid in boardUuidsOfRoom(room.id)) {
      if (isInputNode(uuid) || !isKiplBoard(uuid)) continue;
      final fw = kiplFirmwareOf(uuid);
      if (fw == null || hasMasterLightsFirmware(fw)) continue;
      final needed = kind == RoomInputKind.door ||
          lampsOfNode(uuid).any((t) =>
              t.module != null &&
              t.module != kMapModuleNoRelay &&
              (t.deviceType == kDevSwitch || t.deviceType == kDevFan || t.deviceType == kDevDimmer) &&
              wanted.contains(roomParamOf(t.deviceType, t.deviceNumber)));
      if (needed) names.add('${getNodeDisplayName(uuid)} (${fw.join('.')})');
    }
    return names;
  }

  /// I-93.1: the firmware of AD IO Module [uuid] for the room link (asked once when not known). Review fix L180-1: the
  /// room link reaches here only for an input node's composition - a module the tile rebuild has not listed yet (just
  /// provisioned) is listed now; while connected, a firmware older than 0.4.0 or not heard since this connect is asked
  /// again (the cache of a module updated over the air still says its old firmware).
  Future<List<int>?> _inputFirmwareOf(String uuid) async {
    if (!inputNodes.isInputNode(uuid)) {
      final unicast = await meshRequests.nodeUnicast(uuid);
      if (unicast == null || _disposed) return null;
      inputNodes.noteNode(uuid, unicast);
    }
    return inputNodes.firmwareOf(uuid, fresh: proxyState == ProxyConnectionState.connected);
  }

  /// L-93.2: the room link of AD IO Module [uuid] ("Room link: on (group 0xC001)", "Room link: needs AD IO firmware
  /// 0.4.0" ...).
  RoomLinkStatus inputRoomLinkStatusOf(String uuid) {
    final room = getRoomForBoard(uuid);
    final inRoom = room != null && !_isFavorites(room);
    return inputRoomLinkStatus(
      inRoom: inRoom,
      wanted: inRoom ? room.groupAddress : null,
      record: store.record(uuid)?.roomLink,
      firmware: inputNodes.stateOf(uuid)?.firmware,
      working: roomLink.isWorking(uuid),
      supported: roomLinkSupported,
    );
  }

  final Set<String> _masterBusy = {};

  /// L-93.6: board [uuid] may show the master lights DP 0x0205 - a KIPL board whose MAP says 0.9.3 or later, not a
  /// corridor panel (it has no master).
  bool hasMasterLights(String uuid) {
    if (isNodeReset(uuid) || !isKiplBoard(uuid) || isInputNode(uuid) || isCorridorPanel(uuid)) return false;
    final fw = kiplFirmwareOf(uuid);
    return fw != null && hasMasterLightsFirmware(fw);
  }

  /// L-93.6: what board [uuid] reported of DP 0x0205 (the room's lights).
  HotelDp masterLightsOf(String uuid) => hotel.masterOf(uuid);

  /// L-93.6: a page showing board [uuid] should ask its DP 0x0205 now (connected, firmware 0.9.3, not known for this
  /// connect, no press running).
  bool mayReadMaster(String uuid) =>
      !_disposed &&
      proxyState == ProxyConnectionState.connected &&
      hasMasterLights(uuid) &&
      !isMasterPressing(uuid) &&
      hotel.masterDue(uuid);

  /// L-93.6: a board of room [roomId] may show DP 0x0205 (its MAP says 0.9.3) - the room page shows the Master tile.
  bool roomHasMasterLights(String roomId) =>
      roomId != _kFavorites && boardUuidsOfRoom(roomId).any(hasMasterLights);

  /// L-93.6: a press of board / room [key]'s Master runs. 1.9.0 (L-5): also while the lights it switches have not
  /// followed yet ([masterGoingOf]) - the tile stays disabled.
  bool isMasterPressing(String key) {
    final k = normalizeNodeUuid(key);
    return _masterBusy.contains(k) || _masterGoing.containsKey(k);
  }

  /// 1.9.0 (L-5): board [uuid]'s master was pressed and the lights have not followed yet - true: waiting for "lit"
  /// (ALL ON), false: for "dark" (ALL OFF); null when no press waits. A press waits until DP 0x0205 reports the lights
  /// it expects, or [kMasterPressSettle].
  bool? masterGoingOf(String uuid) => _masterGoing[normalizeNodeUuid(uuid)]?.$1;

  /// Board (normalised UUID) -> (the lit bit the press waits for, the timer that ends the wait).
  final Map<String, (bool, Timer)> _masterGoing = {};

  void _startMasterGoing(String key, bool lit) {
    _masterGoing.remove(key)?.$2.cancel();
    _masterGoing[key] = (
      lit,
      Timer(kMasterPressSettle, () {
        if (_masterGoing.remove(key) != null) {
          _log('HOTEL', 'board $key: the master lights did not report ${lit ? 'lit' : 'dark'} within '
              '${kMasterPressSettle.inSeconds} s - asked again');
          // 1.9.0 review fix (L190-6): its 0x0205 publication may be lost (count 0) - the last value heard is out of
          // date, and the next press's "going off / on" would be predicted from it: one DP GET now; until it answers the
          // next press gets the neutral toast (markMasterDue: the value is not trusted)
          hotel.markMasterDue(key);
          unawaited(readMasterLights(key));
          _notifySoon();
        }
      }),
    );
    _settleMaster(key);
  }

  /// A DP 0x0205 STATUS of board [uuid] (HotelBoards.onChanged): a press that waits for these lights has its result.
  /// A value with the old lit bit (the board's answer to the SET, a publication from before the press) is not it.
  void _settleMaster(String uuid) {
    final key = normalizeNodeUuid(uuid);
    final going = _masterGoing[key];
    if (going == null) return;
    final dp = hotel.masterOf(key);
    if (dp.exposed != true || masterLit(dp) != going.$1) return;
    going.$2.cancel();
    _masterGoing.remove(key);
  }

  /// L-93.6: the board the room's Master tile presses - the room's KTH (unless it answered that it has no DP 0x0205),
  /// else the first board of the room that showed DP 0x0205; null when none (yet).
  String? masterBoardOfRoom(String roomId) {
    final boards = [
      for (final uuid in boardUuidsOfRoom(roomId))
        if (hasMasterLights(uuid)) uuid,
    ];
    for (final b in boards) {
      if (isKthBoard(b) && hotel.masterOf(b).exposed != false) return b;
    }
    for (final b in boards) {
      if (hotel.masterOf(b).exposed == true) return b;
    }
    return null;
  }

  /// L-93.6: DP GET 0x0205 of board [uuid] when it is due (once per page and connect). Never throws.
  Future<void> readMasterLights(String uuid) async {
    if (_disposed || proxyState != ProxyConnectionState.connected || !hasMasterLights(uuid)) return;
    if (!hotel.masterDue(uuid)) return;
    try {
      final unicast = await meshRequests.nodeUnicast(uuid);
      if (unicast == null || _disposed) return;
      await hotel.readMaster(uuid, unicast);
    } catch (e) {
      _log('HOTEL', 'board $uuid: master lights not read: $e');
    }
  }

  /// L-93.6: the room page asks the master lights of its boards - its KTH first, then the others one by one until one
  /// shows DP 0x0205 (the Master tile's board).
  Future<void> readRoomMaster(String roomId) async {
    final boards = [
      for (final uuid in boardUuidsOfRoom(roomId))
        if (hasMasterLights(uuid)) uuid,
    ]..sort((a, b) => (isKthBoard(a) ? 0 : 1) - (isKthBoard(b) ? 0 : 1));
    for (final b in boards) {
      await readMasterLights(b);
      if (hotel.masterOf(b).exposed == true) return;
    }
  }

  /// L-93.6: the room's Master tile pressed - one press of [masterBoardOfRoom]; the toast text and whether it went
  /// right, null while a press runs.
  Future<(String, bool)?> pressRoomMaster(String roomId) async {
    final board = masterBoardOfRoom(roomId);
    if (board == null) return (kNoMasterBoardText, false);
    return _pressMaster(board, roomId);
  }

  /// L-93.6: the KTH page's Master tile pressed - one press of board [uuid] (its room's state as it reports it).
  Future<(String, bool)?> pressBoardMaster(String uuid) => _pressMaster(uuid, getRoomForBoard(uuid)?.id);

  Future<(String, bool)?> _pressMaster(String uuid, String? roomId) async {
    final key = normalizeNodeUuid(uuid);
    if (_masterBusy.contains(key)) return null;
    if (proxyState != ProxyConnectionState.connected) return ('Not connected to a panel yet.', false);
    final name = getNodeDisplayName(uuid);
    // review fix L180-4: the off / on toast only from a value heard since this connect (an unknown DP reads 0, an older
    // one may be out of date) - else the neutral one
    final before = hotel.masterOf(uuid);
    // 1.9.0 (S-3.8): the decision is the room's lights - bit 0 (bit 1 is the master's hold)
    final bool? wasLit = before.exposed == true && !before.noAnswer && before.epoch == hotel.linkEpoch
        ? masterLit(before)
        : null;
    // C-93.3: refused while the room is vacant - its KTH (or this board) reports occupancy 0
    final kths = [
      if (roomId != null)
        for (final b in boardUuidsOfRoom(roomId))
          if (isKthBoard(b)) b,
      if (isKthBoard(uuid)) uuid,
    ];
    final vacant = kths.any((b) => hotel.dpOf(b, kDpOccupancy).exposed == true && hotel.dpOf(b, kDpOccupancy).value == 0);
    _masterBusy.add(key);
    _notifySoon();
    try {
      final unicast = await meshRequests.nodeUnicast(uuid);
      if (unicast == null) return ('$name is not in this network.', false);
      final outcome = await hotel.pressMaster(uuid, unicast);
      switch (outcome) {
        case MasterPressOutcome.pressed:
          if (vacant) return (kMasterRefusedText, false);
          if (wasLit == null) return (kMasterPressedText, true);
          // 1.9.0 (L-5): the tile says "going off..." / "going on..." and stays disabled until the lights follow
          _startMasterGoing(key, !wasLit);
          return (wasLit ? kMasterAllOffText : kMasterAllOnText, true);
        case MasterPressOutcome.notShown:
          return ('$name has no master lights - it needs panel firmware V0.9.3.', false);
        case MasterPressOutcome.noAnswer:
          // review fix L180-4: the press may have been taken - the lights are asked again (one DP GET now, and the
          // next page asks too), and the toast warns against a second toggle
          hotel.markMasterDue(uuid);
          unawaited(readMasterLights(uuid));
          return (masterNoAnswerText(name), false);
        case MasterPressOutcome.noLink:
          return ('Not connected to a panel yet.', false);
      }
    } catch (e) {
      _log('HOTEL', 'board $uuid: master press failed: $e');
      hotel.markMasterDue(uuid);
      return (masterNoAnswerText(name), false);
    } finally {
      _masterBusy.remove(key);
      _notifySoon();
    }
  }

  // =================================================================================================
  // Export / import (stays format v1; labels are not exported, design 0.7)
  // =================================================================================================

  Future<String?> exportMeshAndAppData() async {
    try {
      final meshJson = await meshManagerApi.exportMeshNetwork();
      if (meshJson == null || meshJson.isEmpty) throw Exception('the mesh library returned no network');
      final roomsData = <Map<String, dynamic>>[];
      for (final room in rooms) {
        final map = room.toMap();
        final image = room.imagePath;
        if (image != null && image.isNotEmpty && !image.startsWith('http')) {
          final file = File(image);
          if (file.existsSync()) {
            try {
              map['imageBase64'] = base64Encode(await file.readAsBytes());
            } catch (e) {
              _log('EXPORT', 'image of room ${room.name} not exported: $e');
            }
          }
        }
        roomsData.add(map);
      }
      final deviceMeta = <String, dynamic>{};
      for (final key in _deviceMetaBox.keys) {
        final val = _deviceMetaBox.get(key);
        if (val != null && key.toString().startsWith('node_')) deviceMeta[key.toString()] = Map<String, dynamic>.from(val);
      }
      final bundle = {
        'version': 1,
        'app': kAppName,
        'appVersion': kAppVersion,
        'exportedAt': DateTime.now().toIso8601String(),
        'meshDatabase': jsonDecode(meshJson),
        'localData': {
          'rooms': roomsData,
          'deviceMeta': deviceMeta,
          'scenes': sceneRepository.exportScenes(),
          // 1.2.0: the mesh-scene database and each Input Node's channel / mapping / rule tables
          'meshScenes': meshScenes.exportScenes(),
          'inputNodes': inputNodes.exportTables(),
        },
      };
      final text = jsonEncode(bundle);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/touchmatik_mesh_backup.json');
      await file.writeAsString(text);
      _log('EXPORT', 'backup written (${text.length} bytes)');
      return file.path;
    } catch (e) {
      _log('ERROR', 'export failed: $e');
      return null;
    }
  }

  Future<bool> importMeshAndAppData(String jsonContent) async {
    try {
      final Map<String, dynamic> bundle = jsonDecode(jsonContent);
      Map<String, dynamic> meshDb;
      var localData = <String, dynamic>{};
      if (bundle.containsKey('meshDatabase')) {
        meshDb = Map<String, dynamic>.from(bundle['meshDatabase']);
        if (bundle['localData'] is Map) localData = Map<String, dynamic>.from(bundle['localData']);
      } else if (bundle.containsKey('meshUUID') || bundle.containsKey('netKeys') || bundle.containsKey('nodes')) {
        meshDb = bundle;
      } else {
        throw const FormatException('not a mesh backup: no mesh network in the file');
      }
      // the link belongs to the old network
      await meshLink.release();
      final network = await meshManagerApi.importMeshNetworkJson(jsonEncode(meshDb));
      networkLoaded = true;
      networkId = network.id;
      _log('IMPORT', 'mesh network imported: ${network.id}');
      try {
        final name = 'Touchmatik Device ${DateTime.now().millisecondsSinceEpoch % 10000}';
        if (await network.addProvisioner(0x0199, 0x00FF, 0x00FF, 5, name: name)) {
          final provisioners = await network.provisioners;
          await network.selectProvisioner(provisioners.length - 1);
          _log('IMPORT', 'this phone is provisioner ${provisioners.last.provisionerName} '
              '@${meshHex(provisioners.last.provisionerAddress)}');
        } else {
          _log('IMPORT', 'no new provisioner could be added - using the selected one');
        }
      } catch (e) {
        _log('IMPORT', 'provisioner: $e');
      }
      requests.forgetOwnAddress();

      final docs = await getApplicationDocumentsDirectory();
      await _roomBox.clear();
      await _deviceMetaBox.clear();
      rooms.clear();
      if (localData['deviceMeta'] is Map) {
        final meta = Map<String, dynamic>.from(localData['deviceMeta']);
        for (final entry in meta.entries) {
          // 1.0.0 also exported per-element entries; only the node names are kept in V0.6.0
          if (entry.key.startsWith('node_') && entry.value is Map) {
            await _deviceMetaBox.put(entry.key, Map<String, dynamic>.from(entry.value));
          }
        }
      }
      if (localData['scenes'] is List) await sceneRepository.importScenes(localData['scenes'] as List);
      // 1.2.0: mesh scenes replace the phone's; Input Node tables wait on each node's screen for "Restore"
      if (localData['meshScenes'] is List) {
        final n = await meshScenes.importScenes(localData['meshScenes'] as List, networkId: network.id);
        _log('IMPORT', '$n mesh scene(s) imported');
      }
      if (localData['inputNodes'] is Map) {
        final n = await inputNodes.importTables(localData['inputNodes'] as Map);
        _log('IMPORT', 'tables of $n input node(s) ready to restore');
      }
      if (localData['rooms'] is List) {
        for (final raw in localData['rooms'] as List) {
          final map = Map<String, dynamic>.from(raw as Map);
          String? imagePath = map['imagePath'] as String?;
          final image = map['imageBase64'];
          if (image is String) {
            try {
              final file = File('${docs.path}/room_img_${map['id']}_${DateTime.now().millisecondsSinceEpoch}.jpg');
              await file.writeAsBytes(base64Decode(image));
              imagePath = file.path;
            } catch (e) {
              _log('IMPORT', 'room image not restored: $e');
            }
          }
          map['imagePath'] = imagePath;
          final room = RoomModel.fromMap(map);
          await _roomBox.put(room.id, room.toMap());
          rooms.add(room);
        }
      }
      _roomsChanged();
      _isUserInitiatedReset = true;
      try {
        await refreshProvisionedNodes();
        await saveNetwork();
      } finally {
        _isUserInitiatedReset = false;
      }
      // 1.4.0: the imported network's groups (the rooms' groups came with the rooms); the boards' room links are
      // checked after the next connect
      await _loadNetworkGroups();
      notifyListeners();
      meshLink.resume();
      unawaited(autoConnectProxy());
      _log('IMPORT', 'import done');
      return true;
    } catch (e) {
      _log('ERROR', 'import failed: $e');
      meshLink.resume();
      return false;
    }
  }

  // =================================================================================================

  @override
  void dispose() {
    _disposed = true;
    for (final t in _chainRechecks.values) {
      t.cancel();
    }
    _chainRechecks.clear();
    // 1.9.0: the out-of-step, pending-look and master timers
    for (final t in [..._stepTimers.values, ..._pendingTimers.values, for (final g in _masterGoing.values) g.$2]) {
      t.cancel();
    }
    _stepTimers.clear();
    _pendingTimers.clear();
    _masterGoing.clear();
    publicationUpgrade.cancel();
    unawaited(_hotelSub?.cancel());
    nordicNrfMesh.onScanDelayed = null;
    _lifecycle?.dispose();
    _configWatch?.cancel();
    _unprovisionedScanStop?.cancel();
    _scanTicker?.cancel();
    unawaited(_unprovisionedScanSub?.cancel());
    unawaited(_bleStatusSub?.cancel());
    unawaited(_nodeResetSub?.cancel());
    unawaited(commandEngine.dispose());
    inputNodes.dispose();
    unawaited(session.dispose());
    unawaited(meshLink.dispose());
    super.dispose();
  }
}
