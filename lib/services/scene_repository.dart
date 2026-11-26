// scene_repository.dart - Lumflux Swift 1.1.0 (V0.6.0): the scenes, kept in the Hive box "scenes"
// (design 4.9).
//
// Box and format are those of 1.0.0 plus the optional deviceType / deviceNumber of a scene entry
// (scene_model.dart), so scenes saved by 1.0.0 load unchanged and the network export stays format
// v1. The four default scenes (All ON, All OFF, Night Mode, Party Mode) are put back whenever one
// is missing, e.g. after importing a file that lacks them.

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/scene_model.dart';

class SceneRepository extends ChangeNotifier {
  static const String boxName = 'scenes';

  Box<Map>? _box;
  List<SceneModel> _scenes = [];

  List<SceneModel> get scenes => List.unmodifiable(_scenes);

  /// Opens the box (Hive must be initialised: Hive.initFlutter in the app, Hive.init in tests) and
  /// loads the scenes.
  Future<void> init() async {
    _box = await Hive.openBox<Map>(boxName);
    await loadScenes();
  }

  Future<void> loadScenes() async {
    if (_box == null) return;

    await _ensureDefaultScenes();

    final list = <SceneModel>[];
    for (var key in _box!.keys) {
      final val = _box!.get(key);
      if (val != null) {
        try {
          list.add(SceneModel.fromMap(val));
        } catch (e) {
          debugPrint('[SCENE] stored scene $key not readable: $e');
        }
      }
    }

    _sort(list);
    _scenes = list;
    notifyListeners();
  }

  /// The scenes a new installation starts with. All ON / All OFF switch every tile; Night Mode and
  /// Party Mode start empty (the controller has a fallback for them until the user edits them).
  static List<SceneModel> defaultScenes() => [
        SceneModel(id: SceneModel.idAllOn, name: 'All ON', isDefault: true, isDeletable: false, order: 0),
        SceneModel(id: SceneModel.idAllOff, name: 'All OFF', isDefault: true, isDeletable: false, order: 1),
        SceneModel(id: SceneModel.idNightMode, name: 'Night Mode', isDefault: true, isDeletable: false, order: 2),
        SceneModel(id: SceneModel.idPartyMode, name: 'Party Mode', isDefault: true, isDeletable: false, order: 3),
      ];

  /// Puts back every default scene the box does not hold (1.0.0 seeded them only into an empty
  /// box). A default scene the user edited is left as it is.
  Future<void> _ensureDefaultScenes() async {
    if (_box == null) return;
    for (final s in defaultScenes()) {
      if (!_box!.containsKey(s.id)) {
        await _box!.put(s.id, s.toMap());
      }
    }
  }

  // by order, then by name, so scenes with the same order keep a fixed place
  static void _sort(List<SceneModel> list) {
    list.sort((a, b) {
      final byOrder = a.order.compareTo(b.order);
      return byOrder != 0 ? byOrder : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  SceneModel? getSceneById(String id) {
    for (final s in _scenes) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// The order for a new scene: after every scene there is.
  int get nextOrder => _scenes.fold(-1, (max, s) => s.order > max ? s.order : max) + 1;

  bool isNameUnique(String name, {String? excludeId}) {
    final cleanName = name.trim().toLowerCase();
    return !_scenes.any((s) => s.id != excludeId && s.name.trim().toLowerCase() == cleanName);
  }

  Future<SceneModel> saveScene(SceneModel scene) async {
    if (_box == null) throw StateError('Scenes box not initialized');

    await _box!.put(scene.id, scene.toMap());

    final index = _scenes.indexWhere((s) => s.id == scene.id);
    if (index >= 0) {
      _scenes[index] = scene;
    } else {
      _scenes.add(scene);
    }

    _sort(_scenes);
    notifyListeners();
    return scene;
  }

  Future<bool> deleteScene(String id) async {
    if (_box == null) return false;

    final scene = getSceneById(id);
    if (scene == null || !scene.isDeletable) {
      return false;
    }

    await _box!.delete(id);
    _scenes.removeWhere((s) => s.id == id);
    notifyListeners();
    return true;
  }

  /// The scenes for the network export (format v1).
  List<Map<String, dynamic>> exportScenes() {
    return _scenes.map((s) => s.toMap()).toList();
  }

  /// Adds or replaces the scenes of an imported network file (format v1, 1.0.0 or 1.1.0). Entries
  /// that are not readable scenes are skipped.
  Future<void> importScenes(List<dynamic> rawList) async {
    if (_box == null) return;

    var imported = 0;
    for (final raw in rawList) {
      if (raw is Map) {
        try {
          final scene = SceneModel.fromMap(raw);
          await _box!.put(scene.id, scene.toMap());
          imported++;
        } catch (e) {
          debugPrint('[SCENE] imported scene not readable: $e');
        }
      }
    }
    debugPrint('[SCENE] imported $imported of ${rawList.length} scenes');
    await loadScenes();
  }
}
