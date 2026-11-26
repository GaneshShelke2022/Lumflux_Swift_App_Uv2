// room_tiles.dart - Lumflux Swift 1.4.0 (19-Oct-2026): the tiles of a room of several masters (V080_design.md
// C-80.4, C-80.7).
//
// A room may hold several masters (2M / 4M / 6M / 8M: one ESP32 node each, with up to 6 chained expansion boards).
// The MAP entry of every device of a V0.8.0 master says which module of its chain holds the device's relay
// (b4..b6, valid when b7 = 1), or that it has no relay on this node at all (module 7: a key of this master names
// another master's device, which the room link serves; a scene or service device has module 7 too - it has no relay
// on any master: a service is room-wide, kept by every master; a scene is each board's own). From that:
//   - a board's tiles are grouped by module ("Board 1 (master)", "Board 2" ..., "Scenes and services", "Served by
//     the room link");
//   - a board's size is counted from its modules (1 = 2M, 2 = 4M ...) when the chain did not say it itself
//     (MeshController.boardModulesOf: IDENTIFY {0, 0}, review L-5);
//   - in the room view a key-only tile is not shown when the room already shows the owner's tile of the same
//     device (the same load twice), and Room ON / OFF switches the owners, never the key-only mirrors - and loads
//     only (review L-4: no scene, no service).
// A board of firmware 0.7.0 and older has no module bits: its tiles stay one flat list, as before.
// 1.4.0 review fix (L-6): the scenes are shown per board (each board's scene n is its own); kTileGroupRoomWide is
// now kTileGroupScenesServices.
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-8): [OwnerIndex] - the owner of every key-only tile from
// one pass over the tiles and the rooms (MeshController builds it once per event; 1.8.0 walked every tile, with a fresh
// normalised UUID per comparison, at every lookup - for every tile of a page build); the board keys are the tiles' own
// [LampElement.nodeKey].
//
// Pure Dart: test/lumflux_140_test.dart, test/lumflux_190_test.dart.

import '../mesh/kipl_contract.dart';
import '../models/room_model.dart';
import 'lamp_tiles.dart';

/// 1.9.0 (L-8): who owns each key-only tile (L-93.3) - the one tile of another board of the same real room with the same
/// device whose relay is on that board (MAP module 0..6); none in Favorites or in no room, none when two boards of the
/// room hold the relay. The rule of MeshController.ownerTileOf in 1.8.0, answered from maps built once.
class OwnerIndex {
  OwnerIndex._(this._roomOf, this._boardsOf, this._favorites, this._relays, this._keyOnly);

  /// The index of [lamps] in [rooms]: a board's room is the first room that lists it (MeshController.getRoomForBoard);
  /// [isFavorites] tells the Favorites room (no room link).
  factory OwnerIndex.build(Iterable<LampElement> lamps, List<RoomModel> rooms,
      {required bool Function(RoomModel room) isFavorites}) {
    final roomOf = <String, int>{};
    final boardsOf = <Set<String>>[];
    final favorites = <bool>[];
    for (var i = 0; i < rooms.length; i++) {
      final boards = {for (final b in rooms[i].boardUuids) normalizeNodeUuid(b)};
      boardsOf.add(boards);
      favorites.add(isFavorites(rooms[i]));
      for (final b in boards) {
        roomOf.putIfAbsent(b, () => i);
      }
    }
    final relays = <(int, int), List<LampElement>>{};
    final keyOnly = <(int, int), List<LampElement>>{};
    for (final t in lamps) {
      if (t.deviceType < 0) continue;
      final m = t.module;
      if (t.keyOnly) {
        keyOnly.putIfAbsent((t.deviceType, t.deviceNumber), () => []).add(t);
      } else if (m != null && m != kMapModuleNoRelay) {
        relays.putIfAbsent((t.deviceType, t.deviceNumber), () => []).add(t);
      }
    }
    return OwnerIndex._(roomOf, boardsOf, favorites, relays, keyOnly);
  }

  final Map<String, int> _roomOf;
  final List<Set<String>> _boardsOf;
  final List<bool> _favorites;
  final Map<(int, int), List<LampElement>> _relays;
  final Map<(int, int), List<LampElement>> _keyOnly;

  /// The owner's tile of key-only tile [tile], or null (see the class).
  LampElement? ownerOf(LampElement tile) {
    if (!tile.keyOnly || tile.deviceType < 0) return null;
    final room = _roomOf[tile.nodeKey];
    if (room == null || _favorites[room]) return null;
    final members = _boardsOf[room];
    LampElement? owner;
    for (final t in _relays[(tile.deviceType, tile.deviceNumber)] ?? const <LampElement>[]) {
      final b = t.nodeKey;
      if (b == tile.nodeKey || !members.contains(b)) continue;
      if (owner != null && owner.nodeKey != b) return null;
      owner ??= t;
    }
    return owner;
  }

  /// The key-only tiles [owner] is the owner of.
  List<LampElement> mirrorsOf(LampElement owner) => [
        for (final t in _keyOnly[(owner.deviceType, owner.deviceNumber)] ?? const <LampElement>[])
          if (identical(ownerOf(t), owner)) t,
      ];
}

/// The group of a board's scene and service devices (no relay on any master; not a chain module, C-80.5).
const int kTileGroupScenesServices = 8;

/// One group of a board's tiles: one module of its chain, the scenes and services, the key-only devices, or (no
/// module bits) all of them.
class TileModuleGroup {
  const TileModuleGroup(this.module, this.tiles);

  /// 0..6 = the module (chain position - 1), [kMapModuleNoRelay] = the key-only devices, [kTileGroupScenesServices] =
  /// the scenes and services, null = no module known.
  final int? module;

  final List<LampElement> tiles;

  /// The devices of this group have no relay on their node (C-80.4 module 7).
  bool get keyOnly => module == kMapModuleNoRelay;

  /// The chain position IDENTIFY names (C-80.2: 1..7), or null (key-only devices, scenes and services, no module).
  int? get chainPosition {
    final m = module;
    return m == null || m >= kMapModuleNoRelay ? null : m + 1;
  }

  String get title => moduleTitle(module);

  @override
  String toString() => 'TileModuleGroup($title: ${tiles.length})';
}

/// The heading of a module group: "Board 1 (master)" (the board with the ESP32), "Board 2" ...
String moduleTitle(int? module) {
  if (module == null) return 'Devices';
  if (module == kMapModuleNoRelay) return 'Served by the room link';
  if (module == kTileGroupScenesServices) return 'Scenes and services';
  return module == 0 ? 'Board 1 (master)' : 'Board ${module + 1}';
}

/// [tiles] (one board's, in element order) grouped by module: the modules in chain order, a group of tiles
/// without a module (mixed lists only) after them, then the scenes and services, the key-only devices last. Without
/// any module bits (firmware 0.7.0 and older) one group with module null: the flat list of before.
List<TileModuleGroup> groupTilesByModule(Iterable<LampElement> tiles) {
  final list = tiles.toList();
  if (list.isEmpty) return const [];
  if (list.every((t) => t.module == null)) return [TileModuleGroup(null, List.unmodifiable(list))];
  final byModule = <int?, List<LampElement>>{};
  for (final t in list) {
    byModule.putIfAbsent(t.sceneOrService ? kTileGroupScenesServices : t.module, () => []).add(t);
  }
  int rank(int? m) => m == null ? 100 : (m == kTileGroupScenesServices ? 150 : (m == kMapModuleNoRelay ? 200 : m));
  final modules = byModule.keys.toList()..sort((a, b) => rank(a).compareTo(rank(b)));
  return [for (final m in modules) TileModuleGroup(m, List.unmodifiable(byModule[m]!))];
}

/// How many 2M modules a board has (C-80.7 "board size"), from its tiles: the highest module that holds a relay,
/// plus one. That is the number of distinct modules whenever every module of the chain switches a device of the
/// program; a module without any relay in the program between two others (modules 0 and 2 used) would otherwise
/// make a 6M look like a 4M. A board whose tiles are all key-only is one module. Null when no tile carries the
/// module bits (firmware 0.7.0 and older, no MAP yet).
int? boardModuleCount(Iterable<LampElement> tiles) => moduleCountOf([for (final t in tiles) t.module]);

/// The rule of [boardModuleCount] on the modules of a board's devices (its tiles', or its MAP entries': null = no
/// module bits).
int? moduleCountOf(Iterable<int?> modules) {
  var known = false;
  var highest = -1;
  for (final m in modules) {
    if (m == null) continue;
    known = true;
    if (m != kMapModuleNoRelay && m > highest) highest = m;
  }
  if (!known) return null;
  return highest < 0 ? 1 : highest + 1;
}

/// "2M", "4M", "6M", "8M" ... for [modules] modules; null when unknown.
String? boardSizeText(int? modules) => modules == null || modules < 1 ? null : '${2 * modules}M';

/// C-80.7: a key-only tile (module 7) of one board is a duplicate in the room view when another board of the room
/// shows the owner's tile of the same device - type and number, with its relay on that board (module 0..6). Device
/// numbers are room-wide with the room link (C-80.6), so type + number name one load of the room.
bool isKeyOnlyDuplicate(LampElement tile, Iterable<LampElement> roomTiles) {
  if (!tile.keyOnly || tile.deviceType < 0) return false;
  final board = tile.nodeKey;
  for (final t in roomTiles) {
    final m = t.module;
    if (m == null || m == kMapModuleNoRelay) continue;
    if (t.nodeKey == board) continue;
    if (t.deviceType == tile.deviceType && t.deviceNumber == tile.deviceNumber) return true;
  }
  return false;
}

/// The tiles the room view shows for one board: its tiles without the key-only duplicates of [roomTiles] (every
/// tile of every board of the room).
List<LampElement> roomViewTiles(Iterable<LampElement> boardTiles, Iterable<LampElement> roomTiles) {
  final all = roomTiles.toList();
  return [
    for (final t in boardTiles)
      if (!isKeyOnlyDuplicate(t, all)) t,
  ];
}

/// C-80.7: what Room ON / OFF and the Quick Actions on a room tab switch - the tiles of [switchable] (those All ON /
/// All OFF switch: ready, with a switch, loads only) that belong to a board of [roomBoards] (node UUIDs), except
/// key-only devices: their owner's tile is switched when the owner is in the room, and a Set to a key-only element
/// would only ask the owner over the room link a second time. Review fix L-4: never a scene or a service, even when
/// the caller passes one (DND and MMR on together, every scene of every board recalled in turn).
List<(LampElement, bool)> roomOnOffTargets(Iterable<LampElement> switchable, Iterable<String> roomBoards, bool on) {
  final boards = {for (final b in roomBoards) normalizeNodeUuid(b)};
  return [
    for (final t in switchable)
      if (boards.contains(t.nodeKey) && !t.keyOnly && t.isLoad) (t, on),
  ];
}
