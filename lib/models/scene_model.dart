// scene_model.dart - Lumflux Swift 1.1.0 (V0.6.0): saved scenes, and how a scene finds its tiles
// (design 4.9).
//
// A scene is a list of panels (mesh nodes, by UUID) and, for each panel, the devices it switches
// with their target ON or OFF. Scenes stay OnOff-only in V0.6.0 (scenes with fan speeds or dimmer
// levels are deferred to Lumflux 1.2, design 0.7).
//
// From V0.6.0 a scene entry names its device by the panel device itself - the V3 device type and
// number, e.g. (0x00, 3) = switch 3 - besides its position among the node's tiles (elementIndex).
// Type and number survive a re-add of the board and a panel program that adds or moves devices.
// The position is all a V0.5.x scene has, so it stays the fallback for those, and for generic
// (non-KIPL) nodes, whose elements have no panel device.
//
// The second half of this file is pure: it turns a scene into (tile, on) pairs for
// CommandEngine.bulkOnOff and words the outcome for a toast. SceneActivationService feeds it with
// the controller's tiles and command engine; test/scene_test.dart feeds it with BasicCommandTile
// and FakeMeshRequests.
//
// Lumflux Swift 1.4.0 review fix (review_apps_080 L-4): the All ON / All OFF scenes switch loads only - no
// scene and no service (occupancy, DND, MMR, laundry), as MeshController.switchableLamps.
// Lumflux Swift 1.8.0 (GWE_V093_design.md L-93.1, the scene toggle): [sceneStateOf] (on = every entry's tile shows the
// entry's state, V3 scene_scan; unknown until the statuses came), [sceneCanTurnOff] and [sceneOffTargets] (V3 SCENE OFF:
// every entry off, curtains left alone).
// Lumflux Swift 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-6): a scene switches each ELEMENT once - two
// entries whose tiles send to the same element (a key-only entry mapped to its owner, the owner's own entry) give one
// Set, as the first entry says ([SceneTargets.resolve], [SceneTargets.all]).

import '../mesh/command_engine.dart';
import '../mesh/kipl_contract.dart';
import '../mesh/mesh_requests.dart' show meshHex;

// =================================================================================================
// Saved scene data (Hive box "scenes", and the scenes list of the network export, format v1)
// =================================================================================================

/// One device of a scene and its target state.
class SceneLamp {
  SceneLamp({
    required this.elementIndex,
    this.deviceType,
    this.deviceNumber,
    this.isOn = true,
  });

  /// The entry for [tile], which is the [position]-th tile (0-based) of its node. A tile of a KIPL
  /// panel device is stored with its device type and number as well (design 4.9).
  factory SceneLamp.forTile(SceneTile tile, int position, {bool isOn = true}) => SceneLamp(
        elementIndex: position,
        deviceType: tile.hasDevice ? tile.deviceType : null,
        deviceNumber: tile.hasDevice ? tile.deviceNumber : null,
        isOn: isOn,
      );

  /// Position of the device among its node's tiles (0-based) when the scene was saved. V0.5.x
  /// scenes have nothing else; -1 when a stored entry had no position.
  final int elementIndex;

  /// V0.6.0: the panel device, V3 type (0x00 switch .. 0x81 scene) and 1-based number. Null for
  /// V0.5.x scenes and for generic nodes.
  final int? deviceType;
  final int? deviceNumber;

  /// Target state: true = ON.
  bool isOn;

  /// True when the entry names its panel device (type and number).
  bool get hasDevice => deviceType != null && deviceNumber != null;

  /// True when this entry stands for [tile], the [position]-th tile of its node: by panel device
  /// when the entry has one, else by position (V0.5.x scenes, generic nodes).
  bool matches(SceneTile tile, int position) => hasDevice
      ? tile.hasDevice && tile.deviceType == deviceType && tile.deviceNumber == deviceNumber
      : elementIndex == position;

  Map<String, dynamic> toMap() {
    return {
      'elementIndex': elementIndex,
      // only when known, so a V0.5.x app reading an exported file sees just the keys it knows
      if (hasDevice) 'deviceType': deviceType,
      if (hasDevice) 'deviceNumber': deviceNumber,
      'isOn': isOn,
    };
  }

  /// Reads an entry as Hive or an imported file hands it back (loose types). A device type or
  /// number outside 0..255, or one of the two alone, is ignored: the entry then falls back to its
  /// position.
  factory SceneLamp.fromMap(Map map) {
    final type = _byteOrNull(map['deviceType']);
    final number = _byteOrNull(map['deviceNumber']);
    final both = type != null && number != null;
    return SceneLamp(
      elementIndex: (map['elementIndex'] as num?)?.toInt() ?? -1,
      deviceType: both ? type : null,
      deviceNumber: both ? number : null,
      isOn: map['isOn'] as bool? ?? true,
    );
  }

  SceneLamp clone() => SceneLamp(
        elementIndex: elementIndex,
        deviceType: deviceType,
        deviceNumber: deviceNumber,
        isOn: isOn,
      );

  @override
  String toString() => hasDevice
      ? 'SceneLamp(${defaultLabel(deviceType!, deviceNumber!)}, ${isOn ? 'ON' : 'OFF'})'
      : 'SceneLamp(#$elementIndex, ${isOn ? 'ON' : 'OFF'})';
}

int? _byteOrNull(Object? v) {
  if (v is! num) return null;
  final i = v.toInt();
  return (i >= 0 && i <= 0xFF) ? i : null;
}

/// One panel (mesh node) of a scene and its devices.
class SceneNode {
  final String nodeId; // Node UUID
  List<SceneLamp> lamps;

  SceneNode({
    required this.nodeId,
    List<SceneLamp>? lamps,
  }) : lamps = lamps ?? [];

  Map<String, dynamic> toMap() {
    return {
      'nodeId': nodeId,
      'lamps': lamps.map((l) => l.toMap()).toList(),
    };
  }

  factory SceneNode.fromMap(Map map) {
    return SceneNode(
      nodeId: map['nodeId'] as String,
      lamps: (map['lamps'] as List?)
              ?.map((l) => SceneLamp.fromMap(l as Map))
              .toList() ??
          [],
    );
  }

  SceneNode clone() => SceneNode(
        nodeId: nodeId,
        lamps: lamps.map((l) => l.clone()).toList(),
      );

  /// The index in [lamps] of the entry that stands for [tile], the [position]-th tile of this
  /// node, or -1. When two entries match, the first one counts (the scene run does the same).
  int indexOfTile(SceneTile tile, int position) => lamps.indexWhere((l) => l.matches(tile, position));

  /// Rewrites the entries for the node's current [nodeTiles] (the editor does this when it opens a
  /// scene): every entry that finds its tile is stored with that tile's position and, for a KIPL
  /// device, its type and number (design 4.9: the editor writes both). Entries that find no tile
  /// (or one without Generic OnOff), and second entries for the same tile, are dropped. With no
  /// tiles (the node not loaded yet) the entries stay as they are.
  void upgradeFor(List<SceneTile> nodeTiles) {
    if (nodeTiles.isEmpty) return;
    final upgraded = <SceneLamp>[];
    final taken = <int>{};
    for (final lamp in lamps) {
      for (var p = 0; p < nodeTiles.length; p++) {
        if (!lamp.matches(nodeTiles[p], p)) continue;
        if (nodeTiles[p].canSwitch && taken.add(p)) {
          // a tile that accepts only OFF is stored as OFF (the editor shows it so)
          upgraded.add(SceneLamp.forTile(nodeTiles[p], p, isOn: lamp.isOn && !nodeTiles[p].offOnly));
        }
        break;
      }
    }
    lamps = upgraded;
  }

  /// The entries for a node just added to a scene: every tile with Generic OnOff, ON (a tile that
  /// accepts only OFF: OFF). [nodeTiles] are all the node's tiles, in element order.
  static List<SceneLamp> lampsForNewNode(List<SceneTile> nodeTiles) => [
        for (var p = 0; p < nodeTiles.length; p++)
          if (nodeTiles[p].canSwitch) SceneLamp.forTile(nodeTiles[p], p, isOn: !nodeTiles[p].offOnly),
      ];
}

/// A scene: a name and the devices it switches.
class SceneModel {
  /// The four scenes every installation starts with (SceneRepository seeds them). All ON and All
  /// OFF switch every tile and are not shown on the Scenes page; Night Mode and Party Mode start
  /// empty and can be edited.
  static const String idAllOn = 'default_all_on';
  static const String idAllOff = 'default_all_off';
  static const String idNightMode = 'default_night_mode';
  static const String idPartyMode = 'default_party_mode';

  final String id;
  String name;
  final bool isDefault;
  final bool isDeletable;
  int order;
  List<SceneNode> nodes;

  SceneModel({
    required this.id,
    required this.name,
    this.isDefault = false,
    this.isDeletable = true,
    this.order = 0,
    List<SceneNode>? nodes,
  }) : nodes = nodes ?? [];

  /// True for All ON / All OFF: they switch every tile, whatever [nodes] says.
  bool get isAllOnOff => id == idAllOn || id == idAllOff;

  /// Number of device entries over all nodes.
  int get lampCount => nodes.fold(0, (n, node) => n + node.lamps.length);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'isDefault': isDefault,
      'isDeletable': isDeletable,
      'order': order,
      'nodes': nodes.map((n) => n.toMap()).toList(),
    };
  }

  factory SceneModel.fromMap(Map map) {
    return SceneModel(
      id: map['id'] as String,
      name: map['name'] as String,
      isDefault: map['isDefault'] as bool? ?? false,
      isDeletable: map['isDeletable'] as bool? ?? true,
      order: (map['order'] as num?)?.toInt() ?? 0,
      nodes: (map['nodes'] as List?)
              ?.map((n) => SceneNode.fromMap(n as Map))
              .toList() ??
          [],
    );
  }

  SceneModel clone() => SceneModel(
        id: id,
        name: name,
        isDefault: isDefault,
        isDeletable: isDeletable,
        order: order,
        nodes: nodes.map((n) => n.clone()).toList(),
      );
}

// =================================================================================================
// Scene targets (pure): which tiles a scene switches, and what the toast says afterwards
// =================================================================================================

/// One tile as scenes see it: the [CommandTile] the engine switches, the node it belongs to and its
/// label (the user's label or the default one, design 4.4).
class SceneTile {
  const SceneTile({required this.nodeUuid, required this.tile, required this.label, this.ready = true});

  final String nodeUuid;
  final CommandTile tile;
  final String label;

  /// False while the node's configuration has not bound the tile yet (LampElement.isReady). A user
  /// scene still sends to it (the toast names it if it does not answer); All ON / All OFF skip it.
  final bool ready;

  int get deviceType => tile.deviceType;
  int get deviceNumber => tile.deviceNumber;

  /// A curtain with a Level: its OnOff is open (1) / close (0) (C-7). A user scene may open or
  /// close it; All ON / All OFF leave it alone, as the home page's buttons do.
  bool get isCurtain => deviceType == kDevCurtain && tile.hasLevel;

  /// True for an element of a KIPL panel device (its type and number are in the Location table,
  /// C-6.3). Generic nodes' elements have none and are found by position.
  bool get hasDevice => locationOf(deviceType, deviceNumber) != 0;

  /// Scenes switch Generic OnOff only; a tile without it (or a lone-value tile without an off value,
  /// [tileCanSwitch]) cannot be in a scene.
  bool get canSwitch => tileCanSwitch(tile);

  /// A lone-value device (MAP: OnOff Set 1 refused): a scene can switch it OFF only (C-10.2).
  bool get offOnly => tile.hasOnOff && !tile.onOffOnOk;

  @override
  String toString() => 'SceneTile($label @${meshHex(tile.elementAddress)})';
}

/// The tiles of each node, in the order given (the controller's order), keyed by the node UUID
/// without dashes, lower case.
Map<String, List<SceneTile>> sceneTilesByNode(Iterable<SceneTile> tiles) {
  final byNode = <String, List<SceneTile>>{};
  for (final t in tiles) {
    byNode.putIfAbsent(normalizeNodeUuid(t.nodeUuid), () => []).add(t);
  }
  return byNode;
}

/// What a scene switches: (tile, on) pairs, one per tile, plus what it could not find.
class SceneTargets {
  SceneTargets._(
    this.targets, {
    this.entries = 0,
    this.missingNodes = 0,
    this.missingLamps = 0,
    this.allOnOff = false,
  });

  /// The All ON / All OFF scenes: every ready tile with a switch, all to [on]; curtains are left
  /// alone (the switches of MeshController.switchableLamps; 1.10.0: the home page's All ON / All OFF move the curtains
  /// too - Keetronics 1.7.0+9 - these hidden scenes, a list of switches, do not). Lumflux
  /// 1.4.0 review fix (L-4): loads only - no scene and no service (occupancy, DND, MMR, laundry), as
  /// switchableLamps.
  factory SceneTargets.all(Iterable<SceneTile> tiles, bool on) {
    // 1.9.0 (L-6): one Set per element (a key-only tile that sends to its owner's element is that element)
    final seen = <int>{};
    final list = [
      for (final t in tiles)
        if (t.ready &&
            t.canSwitch &&
            !t.isCurtain &&
            !isNoRelayDeviceType(t.deviceType) &&
            seen.add(t.tile.elementAddress))
          (t, on),
    ];
    return SceneTargets._(list, entries: list.length, allOnOff: true);
  }

  /// The tiles [scene] switches among [tiles] (design 4.9): every entry is looked up among its
  /// node's tiles, by panel device first, by position for an entry without one (V0.5.x scenes).
  /// An entry of a device the panel no longer has is skipped: switching whatever now sits at its
  /// old position would be wrong. A tile named twice is switched once, as the first entry says. 1.9.0 (L-6): so is an
  /// element two entries send to (a key-only tile mapped to its owner and the owner's own tile).
  factory SceneTargets.resolve(SceneModel scene, Iterable<SceneTile> tiles) {
    final byNode = sceneTilesByNode(tiles);
    final list = <(SceneTile, bool)>[];
    final taken = <int>{};
    var missingNodes = 0;
    var missingLamps = 0;
    for (final sNode in scene.nodes) {
      final nodeTiles = byNode[normalizeNodeUuid(sNode.nodeId)];
      if (nodeTiles == null || nodeTiles.isEmpty) {
        missingNodes++;
        missingLamps += sNode.lamps.length;
        continue;
      }
      for (final lamp in sNode.lamps) {
        SceneTile? found;
        for (var p = 0; p < nodeTiles.length; p++) {
          if (lamp.matches(nodeTiles[p], p)) {
            found = nodeTiles[p];
            break;
          }
        }
        if (found == null || !found.canSwitch) {
          missingLamps++;
        } else if (taken.add(found.tile.elementAddress)) {
          list.add((found, lamp.isOn));
        }
      }
    }
    return SceneTargets._(list, entries: scene.lampCount, missingNodes: missingNodes, missingLamps: missingLamps);
  }

  /// [scene] on [tiles]: All ON / All OFF switch every tile, any other scene its own entries.
  factory SceneTargets.forScene(SceneModel scene, Iterable<SceneTile> tiles) => scene.isAllOnOff
      ? SceneTargets.all(tiles, scene.id == SceneModel.idAllOn)
      : SceneTargets.resolve(scene, tiles);

  /// The pairs, in scene order.
  final List<(SceneTile, bool)> targets;

  /// Entries the scene has (All ON / OFF: the tiles).
  final int entries;

  /// Scene nodes that have no tiles now (removed from the network, or not loaded yet).
  final int missingNodes;

  /// Entries that found no tile (on a missing node, or a device the panel no longer has).
  final int missingLamps;

  /// True for All ON / All OFF.
  final bool allOnOff;

  bool get isEmpty => targets.isEmpty;
  int get length => targets.length;

  /// The pairs for CommandEngine.bulkOnOff.
  List<(CommandTile, bool)> get commands => [for (final t in targets) (t.$1.tile, t.$2)];

  /// The label of [tile] among the targets, or its element address.
  String labelOf(CommandTile tile) {
    for (final t in targets) {
      if (identical(t.$1.tile, tile)) return t.$1.label;
    }
    return 'element ${meshHex(tile.elementAddress)}';
  }

  /// One line for the log.
  String describe() => '${targets.length} tiles'
      '${missingLamps > 0 ? ', $missingLamps of $entries entries not found' : ''}'
      '${missingNodes > 0 ? ' ($missingNodes nodes without tiles)' : ''}';
}

/// CommandEngine.bulkOnOff (or a stand-in): sends the pairs, returns one result per pair.
typedef SceneBulkOnOff = Future<BulkResult> Function(Iterable<(CommandTile, bool)> targets);

/// Toast texts of a scene run (English; Lumflux has no localisation yet). The wording follows the
/// All ON / All OFF toast of the controller (lamp_tiles.dart bulkProblemText).
class SceneToastText {
  SceneToastText._();

  static const String noLink = 'Not connected to a panel yet.';
  static const String empty = 'This scene has no devices yet. Edit it to add some.';
  static const String nothingFound = 'None of the devices of this scene is available now.';
  static const String noTiles = 'No devices to switch.';

  /// How many tiles one part of a toast names before it says "and n more".
  static const int maxNames = 4;

  /// "A, B, C" or "A, B, C, D and 2 more".
  static String names(List<String> labels) {
    final shown = labels.take(maxNames).join(', ');
    final more = labels.length - maxNames;
    return more > 0 ? '$shown and $more more' : shown;
  }
}

/// The outcome of one scene run.
class SceneRunResult {
  SceneRunResult(this.targets, this.bulk);

  final SceneTargets targets;

  /// The engine's results, one per pair; null when nothing was sent.
  final BulkResult? bulk;

  int _count(CommandOutcome o) => bulk?.count(o) ?? 0;

  /// Tiles that did not answer or did not switch (design 4.7: the only tiles a toast names).
  List<CommandTile> get problemTiles => bulk?.problemTiles ?? const [];

  /// True when every target ended ok (sent and confirmed, or already right) or was refused by the
  /// node's MAP, and every entry found its tile.
  bool get ok => bulk != null && bulk!.allOk && targets.missingLamps == 0;

  /// The labels of the tiles that ended with [outcome].
  List<String> _labels(CommandOutcome outcome) => [
        for (final r in bulk?.results ?? const <CommandResult>[])
          if (r.outcome == outcome) targets.labelOf(r.tile),
      ];

  /// The toast for this run, or null when there is nothing to say:
  ///  - nothing to send: why (an empty scene, devices not available, no tiles at all);
  ///  - no proxy link for every Set: "Not connected to a panel yet.";
  ///  - otherwise, in one line: the tiles with no answer and those not switched, by name (design
  ///    4.7: the only tiles a toast names); Sets that were not sent; entries that found no tile.
  String? get toast {
    final b = bulk;
    if (b == null) {
      if (targets.allOnOff) return SceneToastText.noTiles;
      return targets.entries == 0 ? SceneToastText.empty : SceneToastText.nothingFound;
    }
    final noLink = _count(CommandOutcome.noLink);
    final tried = b.results.where((r) => !r.skipped && r.outcome != CommandOutcome.refused).length;
    if (noLink > 0 && noLink == tried) return SceneToastText.noLink;

    final noAnswer = _labels(CommandOutcome.noAnswer);
    final notApplied = _labels(CommandOutcome.notApplied);
    final notSent = _count(CommandOutcome.failed) + noLink;
    final missing = targets.missingLamps;
    final parts = <String>[
      if (noAnswer.isNotEmpty) 'No answer: ${SceneToastText.names(noAnswer)}',
      if (notApplied.isNotEmpty) 'Not switched: ${SceneToastText.names(notApplied)}',
      if (notSent > 0) '$notSent ${notSent == 1 ? 'command was' : 'commands were'} not sent',
      if (missing > 0) '$missing ${missing == 1 ? 'device of this scene was' : 'devices of this scene were'} not found',
    ];
    return parts.isEmpty ? null : '${parts.join('. ')}.';
  }

  @override
  String toString() => bulk == null ? 'nothing sent (${targets.describe()})' : '$bulk; ${targets.describe()}';
}

/// Sends [targets] through [bulkOnOff] (CommandEngine.bulkOnOff) as one bulk: nodes interleaved,
/// at most 8 Sets in flight per node, only tiles whose state differs (design 4.7). Nothing is sent
/// when there are no targets.
Future<SceneRunResult> runSceneTargets(SceneTargets targets, SceneBulkOnOff bulkOnOff) async {
  if (targets.isEmpty) return SceneRunResult(targets, null);
  return SceneRunResult(targets, await bulkOnOff(targets.commands));
}

// =================================================================================================
// 1.8.0 (GWE_V093_design.md L-93.1): the scene toggle - the state of a scene, and its "Turn off"
// =================================================================================================

/// What the tiles say of a scene: on (it is active), off, or not known yet.
enum SceneState { on, off, unknown }

/// The state of [targets] as V3's scene_scan judges it: on when every tile shows its entry's state; off as soon as one
/// tile that reported differs; unknown while none differs but one has not reported yet (after a start or a reconnect,
/// until the statuses came) and for a scene with nothing to judge. Curtains do not count: their entry is a move (open /
/// close) that ends - V3 counts a curtain as matching only while it moves.
SceneState sceneStateOf(SceneTargets targets) {
  var unknown = false;
  var judged = 0;
  for (final (t, want) in targets.targets) {
    if (t.isCurtain) continue;
    final truth = t.tile.onOff;
    if (truth == null) {
      unknown = true;
    } else if (truth != want) {
      return SceneState.off;
    }
    judged++;
  }
  if (judged == 0 || unknown) return SceneState.unknown;
  return SceneState.on;
}

/// True when "Turn off" can change anything: an entry switches something ON (a scene of OFF entries only - a leave
/// scene - is activate-only: it is "on" exactly when everything is off).
bool sceneCanTurnOff(SceneTargets targets) => targets.targets.any((t) => t.$2 && !t.$1.isCurtain);

/// V3 SCENE OFF (every entry AND 0): every tile of [targets] to OFF. Curtains are left alone - Generic OnOff 0 would
/// CLOSE a curtain (C-7), V3's scene off stops it.
SceneTargets sceneOffTargets(SceneTargets targets) => SceneTargets._(
      [
        for (final t in targets.targets)
          if (!t.$1.isCurtain) (t.$1, false),
      ],
      entries: targets.entries,
      missingNodes: targets.missingNodes,
      missingLamps: targets.missingLamps,
    );
