// scene_activation_service.dart - Lumflux Swift 1.1.0 (V0.6.0): runs a scene through the command
// engine (design 4.9, 4.7).
//
// A scene becomes (tile, on) pairs (SceneTargets, scene_model.dart) and goes to
// CommandEngine.bulkOnOff in one call: nodes interleaved, at most 8 Sets in flight per node, 25 ms
// apart, 2000 ms + 1 retry each, only the tiles whose state differs. Statuses are the truth: no tile
// is reverted afterwards, and the toast names only the tiles that did not answer or did not switch.
//
// This file is the only glue between the scenes and MeshController. It needs two things of the
// controller (MA-5): `lamps`, the tiles (LampElement implements CommandTile), and `commandEngine`,
// the app's one CommandEngine. Everything else is pure and lives in scene_model.dart, where
// test/scene_test.dart reaches it without a controller.
// 1.8.0 (GWE_V093_design.md L-93.1): [SceneActivationService.stateOf] and [SceneActivationService.turnOffScene] - the
// scene toggle of the Scenes page (phone and mesh scenes: "Activate" / "Turn off" by the scene's state).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-6): a scene SENDS to [SceneActivationService.commandTilesOf]
// - a key-only entry goes to its owner's element (MeshController.commandTargetOf: the relay switches at once, not a
// second time over the room link), and an element named twice gets one Set (SceneTargets); the scene's state is still
// read from the tiles as the pages show them ([SceneActivationService.tilesOf]).

import 'package:flutter/foundation.dart';

// mesh_controller.dart re-exports the engine types used here (BulkResult, CommandResult, ...)
import '../controllers/mesh_controller.dart';
import '../mesh/kipl_contract.dart' show normalizeNodeUuid;
import '../models/scene_model.dart';

class SceneActivationService {
  SceneActivationService._();

  /// The controller's tiles as scenes see them, in the controller's order (node by node, element
  /// order within a node: the order a scene entry's position counts in).
  static List<SceneTile> tilesOf(MeshController controller) => [
        for (final lamp in controller.lamps)
          SceneTile(nodeUuid: lamp.nodeUuid, tile: lamp, label: lamp.label, ready: lamp.isReady),
      ];

  /// 1.9.0 (L-6): the tiles a scene sends to - [tilesOf], but a key-only tile is its owner's (while the owner is ready and
  /// reachable, MeshController.commandTargetOf); it stays under its own board and label, so the scene's entries find it.
  static List<SceneTile> commandTilesOf(MeshController controller) => [
        for (final lamp in controller.lamps) _commandTile(lamp, controller.commandTargetOf(lamp)),
      ];

  static SceneTile _commandTile(LampElement lamp, LampElement target) =>
      SceneTile(nodeUuid: lamp.nodeUuid, tile: target, label: lamp.label, ready: target.isReady);

  /// The tiles of the node with [nodeUuid] (with or without dashes), in element order.
  static List<SceneTile> nodeTilesOf(MeshController controller, String nodeUuid) =>
      sceneTilesByNode(tilesOf(controller))[normalizeNodeUuid(nodeUuid)] ?? const [];

  /// Activates [scene] (a default, edited or user-created one): All ON / All OFF switch every tile,
  /// any other scene its own entries. The Future ends when every Set has ended; callers may ignore
  /// it. [onErrorToast] gets the toast text when something did not go right (no link, tiles with
  /// no answer or not switched, entries not found, an empty scene).
  static Future<SceneRunResult> activateScene(
    SceneModel scene,
    MeshController controller, {
    void Function(String message)? onErrorToast,
  }) async {
    final targets = SceneTargets.forScene(scene, commandTilesOf(controller));
    debugPrint('[SCENE] "${scene.name}" (${scene.id}): ${targets.describe()}');
    SceneRunResult result;
    try {
      result = await runSceneTargets(targets, controller.commandEngine.bulkOnOff);
    } catch (e) {
      // The engine reports every failure as an outcome, so this is only a last guard: count every
      // pair as not sent instead of letting an error escape a fire-and-forget call.
      debugPrint('[SCENE] "${scene.name}" failed: $e');
      result = SceneRunResult(
          targets, BulkResult([for (final c in targets.commands) CommandResult(c.$1, CommandOutcome.failed)]));
    }
    debugPrint('[SCENE] "${scene.name}": $result');
    final toast = result.toast;
    if (toast != null) onErrorToast?.call(toast);
    return result;
  }

  /// 1.8.0 (L-93.1): the state of [scene] on the controller's tiles ([sceneStateOf]); All ON / All OFF are not judged.
  static SceneState stateOf(SceneModel scene, MeshController controller) =>
      scene.isAllOnOff ? SceneState.unknown : sceneStateOf(SceneTargets.resolve(scene, tilesOf(controller)));

  /// 1.8.0 (L-93.1): true when [scene] is on and "Turn off" would switch something.
  static bool canTurnOff(SceneModel scene, MeshController controller) {
    if (scene.isAllOnOff) return false;
    final targets = SceneTargets.resolve(scene, tilesOf(controller));
    return sceneStateOf(targets) == SceneState.on && sceneCanTurnOff(targets);
  }

  /// 1.8.0 (L-93.1): "Turn off" - V3 SCENE OFF: every entry of [scene] off (curtains left alone), one bulk through the
  /// engine as an activation; [onErrorToast] as [activateScene].
  static Future<SceneRunResult> turnOffScene(
    SceneModel scene,
    MeshController controller, {
    void Function(String message)? onErrorToast,
  }) async {
    final targets = sceneOffTargets(SceneTargets.resolve(scene, commandTilesOf(controller)));
    debugPrint('[SCENE] "${scene.name}" (${scene.id}) off: ${targets.describe()}');
    SceneRunResult result;
    try {
      result = await runSceneTargets(targets, controller.commandEngine.bulkOnOff);
    } catch (e) {
      debugPrint('[SCENE] "${scene.name}" off failed: $e');
      result = SceneRunResult(
          targets, BulkResult([for (final c in targets.commands) CommandResult(c.$1, CommandOutcome.failed)]));
    }
    debugPrint('[SCENE] "${scene.name}" off: $result');
    final toast = result.toast;
    if (toast != null) onErrorToast?.call(toast);
    return result;
  }
}
