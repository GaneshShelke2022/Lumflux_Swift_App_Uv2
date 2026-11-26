// mesh_scene_model.dart - Lumflux Swift 1.2.0: mesh (SIG) scenes - spec 7.1.1, FR-SC-01..07.
//
// A mesh scene is stored IN the output nodes (Scene Server + Scene Setup Server): the app sets the
// members' states, then sends Scene Store with the scene's 16-bit number to each member node; from then
// on a Scene Recall of that number (from the app, or from an Input Node's mapping / rule) brings every
// member back to the stored states, without the phone.
//
// This file keeps the app's side: name, icon, number, members and the states the app set before storing
// (the same SceneNode / SceneLamp entries as the phone-side scenes), and what the last store did on each
// node. The repository persists them (Hive box mesh_scenes_v1) and allocates unique numbers per network;
// the network backup carries them.

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import 'scene_model.dart';

/// Hive box of the mesh scenes.
const String kMeshSceneBoxName = 'mesh_scenes_v1';

/// Scene numbers (0 is prohibited, Mesh Model 5.1.3.1).
const int kMeshSceneNumberMin = 0x0001;
const int kMeshSceneNumberMax = 0xFFFF;

/// The icon keys a mesh scene can have (the Scenes page maps each to a Material icon).
const List<String> kMeshSceneIcons = [
  'scene',
  'bulb',
  'night',
  'sun',
  'movie',
  'party',
  'home',
  'away',
  'dinner',
  'bed',
  'work',
  'alarm',
];

/// What the last Scene Store (or Delete) did on one member node.
enum MeshSceneNodeResult {
  /// Stored and verified with Scene Register Get.
  ok,

  /// The node has no Scene Setup Server: it cannot store scenes (2M firmware V0.6.0 has none).
  noSceneServer,

  /// No Scene Register Status after the retries.
  noAnswer,

  /// Register Status with an error (register full, ...), or the number missing in the register.
  failed,

  /// The node is not in the network any more.
  notInNetwork,

  /// No proxy link: nothing was sent.
  noLink,
}

/// The outcome on one node.
class MeshSceneNodeState {
  MeshSceneNodeState({required this.result, this.elements = const [], this.detail, DateTime? at})
      : at = at ?? DateTime.now();

  final MeshSceneNodeResult result;

  /// The element addresses the scene was stored on.
  final List<int> elements;

  /// "scene register full", "number not in the register", ...
  final String? detail;

  final DateTime at;

  bool get ok => result == MeshSceneNodeResult.ok;

  Map<String, dynamic> toMap() => {
        'result': result.name,
        'elements': elements,
        if (detail != null) 'detail': detail,
        'at': at.toIso8601String(),
      };

  static MeshSceneNodeState fromMap(Map<dynamic, dynamic> m) => MeshSceneNodeState(
        result: MeshSceneNodeResult.values.firstWhere((r) => r.name == m['result'],
            orElse: () => MeshSceneNodeResult.failed),
        elements: [for (final e in (m['elements'] as List?) ?? const []) (e as num).toInt()],
        detail: m['detail'] as String?,
        at: DateTime.tryParse('${m['at']}'),
      );

  /// One word for the scene card.
  String get text {
    switch (result) {
      case MeshSceneNodeResult.ok:
        return 'stored';
      case MeshSceneNodeResult.noSceneServer:
        return 'no scene support';
      case MeshSceneNodeResult.noAnswer:
        return 'no answer';
      case MeshSceneNodeResult.failed:
        return detail ?? 'failed';
      case MeshSceneNodeResult.notInNetwork:
        return 'not in the network';
      case MeshSceneNodeResult.noLink:
        return 'not connected';
    }
  }
}

/// One mesh scene.
class MeshSceneModel {
  MeshSceneModel({
    required this.id,
    required this.number,
    required this.name,
    this.icon = 'scene',
    this.networkId,
    List<SceneNode>? members,
    Map<String, MeshSceneNodeState>? stored,
    DateTime? createdAt,
    this.storedAt,
    this.groupAddress,
  })  : members = members ?? [],
        stored = stored ?? {},
        createdAt = createdAt ?? DateTime.now();

  final String id;

  /// The 16-bit scene number on the nodes (unique in the network).
  int number;
  String name;

  /// One of [kMeshSceneIcons].
  String icon;

  /// The mesh network the scene belongs to.
  String? networkId;

  /// The member nodes and the states the app set on them before storing.
  List<SceneNode> members;

  /// Per member node (uuid): what the last store did.
  Map<String, MeshSceneNodeState> stored;

  final DateTime createdAt;
  DateTime? storedAt;

  /// Optional group for an unacknowledged recall (all members subscribed to it).
  int? groupAddress;

  /// "0x0012" (how the number is shown next to the name).
  String get numberText => '0x${number.toRadixString(16).toUpperCase().padLeft(4, '0')}';

  int get storedOkCount => stored.values.where((s) => s.ok).length;

  /// Members whose last store did not succeed.
  List<String> get problemMembers => [
        for (final m in members)
          if (!(stored[m.nodeId]?.ok ?? false)) m.nodeId,
      ];

  /// The phone-side scene with the same entries (the states to set before Scene Store).
  SceneModel asStateScene() => SceneModel(id: 'mesh_$id', name: name, nodes: [for (final m in members) m.clone()]);

  Map<String, dynamic> toMap() => {
        'v': 1,
        'id': id,
        'number': number,
        'name': name,
        'icon': icon,
        if (networkId != null) 'networkId': networkId,
        'members': [for (final m in members) m.toMap()],
        'stored': {for (final e in stored.entries) e.key: e.value.toMap()},
        'createdAt': createdAt.toIso8601String(),
        if (storedAt != null) 'storedAt': storedAt!.toIso8601String(),
        if (groupAddress != null) 'group': groupAddress,
      };

  /// Null for a map that is not a mesh scene (no id, a number outside 1..0xFFFF).
  static MeshSceneModel? fromMap(Map<dynamic, dynamic> m) {
    final id = m['id'];
    final number = m['number'];
    if (id is! String || number is! num) return null;
    final n = number.toInt();
    if (n < kMeshSceneNumberMin || n > kMeshSceneNumberMax) return null;
    final stored = <String, MeshSceneNodeState>{};
    final rawStored = m['stored'];
    if (rawStored is Map) {
      rawStored.forEach((k, v) {
        if (k is String && v is Map) stored[k] = MeshSceneNodeState.fromMap(v);
      });
    }
    final icon = m['icon'];
    final group = m['group'];
    return MeshSceneModel(
      id: id,
      number: n,
      name: (m['name'] as String?) ?? 'Scene $n',
      icon: icon is String && kMeshSceneIcons.contains(icon) ? icon : 'scene',
      networkId: m['networkId'] as String?,
      members: [
        for (final raw in (m['members'] as List?) ?? const [])
          if (raw is Map && raw['nodeId'] is String) SceneNode.fromMap(raw),
      ],
      stored: stored,
      createdAt: DateTime.tryParse('${m['createdAt']}'),
      storedAt: DateTime.tryParse('${m['storedAt']}'),
      groupAddress: group is num ? group.toInt() : null,
    );
  }

  MeshSceneModel clone() => fromMap(toMap())!;
}

/// Storage of the mesh scenes (Hive box in the app, a Map in the tests).
abstract class MeshSceneBackend {
  Iterable<String> get keys;
  Map<dynamic, dynamic>? read(String key);
  Future<void> write(String key, Map<String, dynamic> value);
  Future<void> remove(String key);
  Future<void> clear();
}

class MapMeshSceneBackend implements MeshSceneBackend {
  MapMeshSceneBackend([Map<String, Map<dynamic, dynamic>>? data]) : data = data ?? {};
  final Map<String, Map<dynamic, dynamic>> data;

  @override
  Iterable<String> get keys => data.keys;

  @override
  Map<dynamic, dynamic>? read(String key) => data[key];

  @override
  Future<void> write(String key, Map<String, dynamic> value) async => data[key] = value;

  @override
  Future<void> remove(String key) async => data.remove(key);

  @override
  Future<void> clear() async => data.clear();
}

class HiveMeshSceneBackend implements MeshSceneBackend {
  HiveMeshSceneBackend(this.box);
  final Box<Map> box;

  static Future<HiveMeshSceneBackend> open() async => HiveMeshSceneBackend(await Hive.openBox<Map>(kMeshSceneBoxName));

  @override
  Iterable<String> get keys => box.keys.whereType<String>();

  @override
  Map<dynamic, dynamic>? read(String key) => box.get(key);

  @override
  Future<void> write(String key, Map<String, dynamic> value) => box.put(key, value);

  @override
  Future<void> remove(String key) => box.delete(key);

  @override
  Future<void> clear() async {
    await box.clear();
  }
}

/// The mesh scenes, in memory and written through to the backend.
class MeshSceneRepository extends ChangeNotifier {
  MeshSceneRepository([MeshSceneBackend? backend]) : _backend = backend;

  MeshSceneBackend? _backend;
  final List<MeshSceneModel> _scenes = [];

  /// Opens the Hive box (Hive must be initialised) and loads the scenes.
  Future<void> init() async {
    _backend ??= await HiveMeshSceneBackend.open();
    load();
  }

  /// Uses [backend] (tests) and loads it.
  void attach(MeshSceneBackend backend) {
    _backend = backend;
    load();
  }

  void load() {
    final b = _backend;
    _scenes.clear();
    if (b == null) return;
    for (final key in b.keys.toList()) {
      final raw = b.read(key);
      final scene = raw == null ? null : MeshSceneModel.fromMap(raw);
      if (scene != null) {
        _scenes.add(scene);
      } else {
        debugPrint('[MESHSCENE] stored scene $key not readable');
      }
    }
    _sort();
    notifyListeners();
  }

  void _sort() => _scenes.sort((a, b) => a.number.compareTo(b.number));

  /// The scenes of network [networkId] (and scenes without a network), by number.
  List<MeshSceneModel> scenesOf(String? networkId) => List.unmodifiable(
      _scenes.where((s) => networkId == null || s.networkId == null || s.networkId == networkId));

  List<MeshSceneModel> get scenes => List.unmodifiable(_scenes);

  MeshSceneModel? byId(String id) {
    for (final s in _scenes) {
      if (s.id == id) return s;
    }
    return null;
  }

  MeshSceneModel? byNumber(int number, {String? networkId}) {
    for (final s in scenesOf(networkId)) {
      if (s.number == number) return s;
    }
    return null;
  }

  /// The lowest scene number not used by a scene of [networkId] nor in [avoid] (numbers an input node
  /// still recalls), or null when all 65535 are taken.
  int? allocateNumber({String? networkId, Set<int> avoid = const {}}) {
    final used = {for (final s in scenesOf(networkId)) s.number, ...avoid};
    for (var n = kMeshSceneNumberMin; n <= kMeshSceneNumberMax; n++) {
      if (!used.contains(n)) return n;
    }
    return null;
  }

  bool isNameUnique(String name, {String? networkId, String? excludeId}) {
    final clean = name.trim().toLowerCase();
    return !scenesOf(networkId).any((s) => s.id != excludeId && s.name.trim().toLowerCase() == clean);
  }

  Future<void> save(MeshSceneModel scene) async {
    final i = _scenes.indexWhere((s) => s.id == scene.id);
    if (i >= 0) {
      _scenes[i] = scene;
    } else {
      _scenes.add(scene);
    }
    _sort();
    await _backend?.write(scene.id, scene.toMap());
    notifyListeners();
  }

  Future<void> delete(String id) async {
    _scenes.removeWhere((s) => s.id == id);
    await _backend?.remove(id);
    notifyListeners();
  }

  /// The scenes for the network backup.
  List<Map<String, dynamic>> exportScenes() => [for (final s in _scenes) s.toMap()];

  /// Replaces every mesh scene by those of a backup. Unreadable entries are skipped; returns how many
  /// were taken.
  Future<int> importScenes(List<dynamic> raw, {String? networkId}) async {
    await _backend?.clear();
    _scenes.clear();
    var count = 0;
    for (final entry in raw) {
      if (entry is! Map) continue;
      final scene = MeshSceneModel.fromMap(entry);
      if (scene == null) continue;
      scene.networkId ??= networkId;
      if (networkId != null) scene.networkId = networkId;
      _scenes.add(scene);
      await _backend?.write(scene.id, scene.toMap());
      count++;
    }
    _sort();
    notifyListeners();
    return count;
  }
}
