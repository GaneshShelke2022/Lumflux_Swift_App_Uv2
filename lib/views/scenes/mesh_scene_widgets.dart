// mesh_scene_widgets.dart - Lumflux Swift 1.2.0: the mesh-scene card of the Scenes page (recall, edit,
// delete with the Input Node check), the icons, and the per-node report dialog.
// 1.3.0 (P10): a recall every member board confirmed blinks the card's icon orange (SceneIconBadge).
// 1.4.0 (V080_design.md C-80.7): "Recall for <room>" - one unacknowledged Scene Recall to the room's group, which the
// room link subscribed every board's Scene Server to; offered when the scene's group is a room's, or when every
// member of the scene sits in one room that has its group. "Recall via group" stays for another group.
// 1.4.0 review fix (review_apps_080 L-3): the room link's Scene Server part is best effort (its 3 slots are shared
// with the Input Node groups), so the toast names the member boards whose Scene Server does not hold the room group -
// the recall does not reach them - instead of "sent to every board".
// 1.8.0 (GWE_V093_design.md L-93.1, the scene toggle): the card's button reads "Activate" (= Recall) or, while the scene
// is on (its members' tiles show the stored states; not known until the statuses came), "Turn off" - every entry of
// the scene off through the phone (SIG Scenes have no "scene off"; curtains left alone).

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/mesh_scene_service.dart';
import '../../models/mesh_scene_model.dart';
import '../../models/room_model.dart';
import '../../services/scene_activation_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/scenes_styles.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import '../components/pressable_feedback.dart';
import '../components/scene_icon_badge.dart';
import '../input/input_widgets.dart' show runInputTask;
import 'mesh_scene_editor_screen.dart';

/// The Material icon of a mesh-scene icon key.
IconData meshSceneIcon(String key) {
  switch (key) {
    case 'bulb':
      return Icons.lightbulb_outline;
    case 'night':
      return Icons.dark_mode_outlined;
    case 'sun':
      return Icons.light_mode_outlined;
    case 'movie':
      return Icons.movie_outlined;
    case 'party':
      return Icons.celebration_outlined;
    case 'home':
      return Icons.home_outlined;
    case 'away':
      return Icons.sensor_door_outlined;
    case 'dinner':
      return Icons.restaurant_outlined;
    case 'bed':
      return Icons.bed_outlined;
    case 'work':
      return Icons.work_outline;
    case 'alarm':
      return Icons.alarm;
    default:
      return Icons.palette_outlined;
  }
}

/// Shows what a store / recall / delete did on each member board.
Future<void> showMeshSceneReport(BuildContext context, String title, MeshSceneReport report, {String? note}) {
  final c = context.read<MeshController>();
  return showDialog<void>(
    context: context,
    builder: (ctx) => Theme(
      data: ScenesTypography.createScopedTheme(ctx),
      child: AlertDialog(
        backgroundColor: AppColors.pureWhite,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title, style: ScenesTypography.subtitleStyle),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(note, style: ScenesTypography.secondaryStyle),
              ),
            if (report.nodes.isEmpty)
              const Text('Sent to the group (no answers are expected).', style: ScenesTypography.secondaryStyle),
            for (final e in report.nodes.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Icon(e.value.ok ? Icons.check_circle : Icons.error_outline,
                      size: 18, color: e.value.ok ? AppColors.successGreen : AppColors.dangerRed),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('${c.getNodeDisplayName(e.key)}: ${e.value.text}', style: ScenesTypography.secondaryStyle),
                  ),
                ]),
              ),
            if (report.noSceneServer.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Boards without scene support need a firmware with Scene Server + Scene Setup Server '
                  '(the 2M firmware 0.6.0 has none).',
                  style: ScenesTypography.captionStyle.copyWith(color: ScenesTypography.secondaryColor),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('OK', style: ScenesTypography.labelStyle.copyWith(color: AppColors.actionOrange)),
          ),
        ],
      ),
    ),
  );
}

/// Recall with a spinner and a toast for problems. 1.3.0: true when every member board confirmed the recall (a
/// group recall is not confirmed: false). 1.4.0: [roomGroup] = recall through that room's group.
Future<bool> recallMeshScene(BuildContext context, MeshSceneModel scene,
    {bool viaGroup = false, RoomModel? roomGroup}) async {
  final c = context.read<MeshController>();
  if (c.proxyState != ProxyConnectionState.connected) {
    AppToast.show(context, message: 'Not connected to the mesh.', variant: AppToastVariant.warning);
    return false;
  }
  final room = roomGroup;
  if (room != null && room.groupAddress != null) {
    final report = await c.meshSceneService.recallToGroup(scene, room.groupAddress!);
    if (!context.mounted) return false;
    if (report.allOk) {
      // review L-3: a member whose Scene Server does not hold the room group does not recall
      final missed = c.roomScenesMissing(room.id, [for (final m in scene.members) m.nodeId]);
      AppToast.show(context,
          message: roomRecallText(scene.name, room.name, missed),
          variant: missed.isEmpty ? AppToastVariant.success : AppToastVariant.warning);
    } else {
      await showMeshSceneReport(context, 'Recall "${scene.name}" for ${room.name}', report);
    }
    return false;
  }
  final report = await c.meshSceneService.recall(scene, viaGroup: viaGroup);
  if (!context.mounted) return false;
  if (report.allOk) {
    AppToast.show(context,
        message: viaGroup ? '"${scene.name}" sent to its group.' : '"${scene.name}" recalled on ${report.okCount} board(s).',
        variant: AppToastVariant.success);
    return !viaGroup && report.nodes.isNotEmpty;
  }
  await showMeshSceneReport(context, 'Recall "${scene.name}"', report);
  return false;
}

/// 1.4.0 review fix (L-3): the toast after `Recall for <room>` - every member board reached, or which are not (their
/// Scene Server does not hold the room group: no free slot, not answered yet, firmware older than V0.8.0).
String roomRecallText(String sceneName, String roomName, List<String> missed) {
  if (missed.isEmpty) return '"$sceneName" sent to every board of $roomName.';
  final one = missed.length == 1;
  return '"$sceneName" sent to $roomName - ${missed.join(', ')} ${one ? 'does' : 'do'} not get it (room scenes are '
      'not on ${one ? 'that board' : 'those boards'}).';
}

/// Delete: warns when an Input Node mapping or rule recalls the scene (reading the input nodes' tables
/// first when they are not known), sends Scene Delete to the members, then removes the scene.
Future<void> deleteMeshScene(BuildContext context, MeshSceneModel scene) async {
  final c = context.read<MeshController>();
  final linkUp = c.proxyState == ProxyConnectionState.connected;
  if (!c.inputNodes.tablesKnown && linkUp && c.inputNodes.nodes.isNotEmpty) {
    final read = await AppConfirmationDialog.show(
      context,
      title: 'Check the input nodes?',
      message: 'The mappings and rules of some input nodes were never read, so the app does not know whether they '
          'recall this scene. Read them now (about a minute per input node)?',
      confirmLabel: 'Read',
      cancelLabel: 'Skip',
      titleStyle: ScenesTypography.subtitleStyle,
      messageStyle: ScenesTypography.secondaryStyle.copyWith(color: ScenesTypography.secondaryColor),
      confirmStyle: ScenesTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      cancelStyle: ScenesTypography.labelStyle.copyWith(color: ScenesTypography.secondaryColor),
    );
    if (read == true && context.mounted) {
      await runInputTask(context, 'Reading the input nodes', (status) async {
        for (final n in c.inputNodes.nodes.toList()) {
          if (n.tablesReadAt != null) continue;
          await c.inputNodes.readTables(n.uuid,
              progress: (done, total) => status('${c.getNodeDisplayName(n.uuid)}: $done of $total'));
        }
      });
    }
  }
  if (!context.mounted) return;
  final uses = c.inputNodes.usesOfScene(scene.number);
  final usesText = [
    for (final e in uses.entries) '${c.getNodeDisplayName(e.key)}: ${e.value.join(', ')}',
  ].join('\n');
  final ok = await AppConfirmationDialog.show(
    context,
    title: 'Delete "${scene.name}"?',
    message: uses.isEmpty
        ? 'The scene ${scene.numberText} is deleted on its ${scene.members.length} board(s) and in this app.'
        : 'Input nodes still recall this scene:\n$usesText\n\nAfter deleting, those mappings / rules recall a scene '
            'the boards no longer have ("scene not found"). Delete anyway?',
    confirmLabel: 'Delete',
    isDangerous: true,
    titleStyle: ScenesTypography.subtitleStyle,
    messageStyle: ScenesTypography.secondaryStyle.copyWith(color: ScenesTypography.secondaryColor),
    confirmStyle: ScenesTypography.labelStyle.copyWith(color: AppColors.pureWhite),
    cancelStyle: ScenesTypography.labelStyle.copyWith(color: ScenesTypography.secondaryColor),
  );
  if (ok != true || !context.mounted) return;
  if (!linkUp) {
    final local = await AppConfirmationDialog.show(
      context,
      title: 'Not connected',
      message: 'The boards cannot be told now. Remove the scene from this app only (the boards keep it)?',
      confirmLabel: 'Remove',
      isDangerous: true,
      titleStyle: ScenesTypography.subtitleStyle,
      messageStyle: ScenesTypography.secondaryStyle.copyWith(color: ScenesTypography.secondaryColor),
      confirmStyle: ScenesTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      cancelStyle: ScenesTypography.labelStyle.copyWith(color: ScenesTypography.secondaryColor),
    );
    if (local == true) await c.meshScenes.delete(scene.id);
    return;
  }
  final report = await runInputTask(context, 'Deleting "${scene.name}"', (_) => c.meshSceneService.delete(scene));
  if (!context.mounted) return;
  if (c.meshScenes.byId(scene.id) == null) {
    AppToast.show(context, message: '"${scene.name}" deleted.', variant: AppToastVariant.success);
    return;
  }
  await showMeshSceneReport(context, 'Delete "${scene.name}"', report, note: 'Not every board confirmed the delete.');
  if (!context.mounted) return;
  final force = await AppConfirmationDialog.show(
    context,
    title: 'Remove from the app anyway?',
    message: 'The boards that did not answer may still hold the scene.',
    confirmLabel: 'Remove',
    isDangerous: true,
    titleStyle: ScenesTypography.subtitleStyle,
    messageStyle: ScenesTypography.secondaryStyle.copyWith(color: ScenesTypography.secondaryColor),
    confirmStyle: ScenesTypography.labelStyle.copyWith(color: AppColors.pureWhite),
    cancelStyle: ScenesTypography.labelStyle.copyWith(color: ScenesTypography.secondaryColor),
  );
  if (force == true) await c.meshScenes.delete(scene.id);
}

class MeshSceneCard extends StatefulWidget {
  const MeshSceneCard({super.key, required this.scene});

  final MeshSceneModel scene;

  @override
  State<MeshSceneCard> createState() => _MeshSceneCardState();
}

class _MeshSceneCardState extends State<MeshSceneCard> {
  bool _running = false;

  /// P10: recalls every member confirmed; each one blinks the icon.
  int _successes = 0;

  /// 1.8.0 (L-93.1): the run is a "Turn off".
  bool _turningOff = false;

  MeshSceneModel get scene => widget.scene;

  /// 1.8.0 (L-93.1): every entry of the scene off - the phone switches them (no SIG message for it).
  Future<void> _turnOff(MeshController c) async {
    if (_running) return;
    if (c.proxyState != ProxyConnectionState.connected) {
      AppToast.show(context, message: 'Not connected to the mesh.', variant: AppToastVariant.warning);
      return;
    }
    setState(() {
      _running = true;
      _turningOff = true;
    });
    try {
      final result = await SceneActivationService.turnOffScene(scene.asStateScene(), c, onErrorToast: (msg) {
        if (mounted) AppToast.show(context, message: msg, variant: AppToastVariant.warning);
      });
      if (result.toast == null) _successes++;
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _turningOff = false;
        });
      }
    }
  }

  Future<void> _recall({bool viaGroup = false, RoomModel? roomGroup}) async {
    if (_running) return;
    setState(() => _running = true);
    try {
      if (await recallMeshScene(context, scene, viaGroup: viaGroup, roomGroup: roomGroup)) _successes++;
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final problems = scene.problemMembers.length;
    // 1.4.0: the room whose group reaches this scene's boards - the scene's own group when it is a room's, else the
    // one room all its members are in
    final c = context.watch<MeshController>();
    final room = c.roomOfGroup(scene.groupAddress) ??
        (scene.groupAddress == null ? c.singleRoomOf([for (final m in scene.members) m.nodeId]) : null);
    // 1.8.0 (L-93.1): on = the members' tiles show the scene's stored states
    final canTurnOff = SceneActivationService.canTurnOff(scene.asStateScene(), c);
    return Card(
      color: AppColors.pureWhite,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFEFE8DE), width: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SceneIconBadge(icon: meshSceneIcon(scene.icon), color: AppColors.infoBlue, successes: _successes),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  scene.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ScenesTypography.bodyStyle,
                ),
                const SizedBox(height: 4),
                Text(
                  'Mesh scene ${scene.numberText} - ${scene.members.length} '
                  '${scene.members.length == 1 ? 'board' : 'boards'} - stored on ${scene.storedOkCount}',
                  style: ScenesTypography.captionStyle.copyWith(color: ScenesTypography.secondaryColor),
                ),
                if (problems > 0)
                  Text(
                    '$problems board(s) without the scene - edit to store again',
                    style: ScenesTypography.captionStyle.copyWith(color: AppColors.warningOrange),
                  ),
              ]),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: AppColors.mediumGray),
              onSelected: (v) async {
                switch (v) {
                  case 'edit':
                    await Navigator.push(
                        context, MaterialPageRoute(builder: (_) => MeshSceneEditorScreen(scene: scene)));
                  case 'group':
                    await _recall(viaGroup: true);
                  case 'room':
                    await _recall(roomGroup: room);
                  case 'delete':
                    await deleteMeshScene(context, scene);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit (store again)', style: ScenesTypography.labelStyle)),
                if (room != null)
                  PopupMenuItem(
                    key: const ValueKey('mesh-scene-recall-room'),
                    value: 'room',
                    child: Text('Recall for ${room.name}', style: ScenesTypography.labelStyle),
                  )
                else if (scene.groupAddress != null)
                  const PopupMenuItem(value: 'group', child: Text('Recall via group', style: ScenesTypography.labelStyle)),
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Delete', style: ScenesTypography.labelStyle.copyWith(color: AppColors.dangerRed)),
                ),
              ],
            ),
          ]),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            PressableFeedback(
              pressedScale: 0.96,
              borderRadius: BorderRadius.circular(13),
              onTap: _running ? null : () => canTurnOff ? _turnOff(c) : _recall(),
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 19),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: AppColors.infoBlue.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  _running ? (_turningOff ? 'Turning off' : 'Activating') : (canTurnOff ? 'Turn off' : 'Activate'),
                  style: ScenesTypography.labelStyle.copyWith(color: AppColors.infoBlue),
                ),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
