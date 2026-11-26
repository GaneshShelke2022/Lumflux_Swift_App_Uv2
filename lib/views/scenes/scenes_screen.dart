// scenes_screen.dart - Lumflux Swift 1.1.0 (V0.6.0): the Scenes page (design 4.9). 1.2.0: a "Mesh scenes"
// section (stored in the boards, MeshSceneCard) above the phone scenes; Create asks which kind.
//
// Lists the scenes (All ON / All OFF are on the home page only), activates one through
// SceneActivationService (CommandEngine.bulkOnOff) and opens the editor. While a scene runs its
// Activate button shows a spinner; a toast follows only when something did not go right.
// 1.3.0 (Keetronics' 17-Oct delivery, rebuilt on ours): the cards enter once per screen open, later only a new
// scene (P2, both sections); a scene whose run went right blinks its icon orange (P10); the list is at most 700 px
// wide on a tablet (P11).
// 1.8.0 (GWE_V093_design.md L-93.1, the scene toggle): a phone scene's button reads "Activate" or, while the scene is
// on (every entry's tile shows its state; not known until the statuses came), "Turn off" - V3 SCENE OFF, every entry
// off, curtains left alone. A third section "Board scenes" lists every board's own (Glide) scene tile (DP 0x81nn,
// its state = the panel's scene state): a tap toggles it (Generic OnOff Set !state = V3 SCENE TOGGLE); the welcome and
// leave scenes only activate.
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 copy merged with our 1.9.0+11): their look - the section titles have no
// subtitle (our "Board scenes" too, OF-14 / GP-10; the title builds no gap and no empty text any more), a scene card
// counts only its devices; ScenesTypography.bodyStyle is their 22 px.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../models/mesh_scene_model.dart';
import '../../models/scene_model.dart';
import '../../models/room_model.dart';
import '../../services/scene_activation_service.dart';
import '../../services/scene_repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/scenes_styles.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import '../components/content_width.dart';
import '../components/pressable_feedback.dart';
import '../components/scene_icon_badge.dart';
import '../components/staggered_entrance.dart';
import 'edit_scene_screen.dart';
import 'mesh_scene_editor_screen.dart';
import 'mesh_scene_widgets.dart';

class ScenesScreen extends StatelessWidget {
  const ScenesScreen({super.key});

  /// 1.2.0: a phone scene (switched by the app) or a mesh scene (stored in the boards).
  Future<void> _create(BuildContext context) async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.pureWhite,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Theme(
        data: ScenesTypography.createScopedTheme(ctx),
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.lightbulb, color: AppColors.actionOrange),
              title: const Text('Phone scene', style: ScenesTypography.bodyStyle),
              subtitle: Text(
                'The app switches the devices one by one',
                style: ScenesTypography.secondaryStyle.copyWith(color: ScenesTypography.secondaryColor),
              ),
              onTap: () => Navigator.pop(ctx, 'phone'),
            ),
            ListTile(
              leading: const Icon(Icons.hub_outlined, color: AppColors.infoBlue),
              title: const Text('Mesh scene', style: ScenesTypography.bodyStyle),
              subtitle: Text(
                'Stored in the boards - recalled by the app or an input node, without the phone',
                style: ScenesTypography.secondaryStyle.copyWith(color: ScenesTypography.secondaryColor),
              ),
              onTap: () => Navigator.pop(ctx, 'mesh'),
            ),
          ]),
        ),
      ),
    );
    if (!context.mounted || kind == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => kind == 'mesh' ? const MeshSceneEditorScreen() : const EditSceneScreen()),
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Scenes',
                    style: ScenesTypography.titleStyle.copyWith(
                      color: isDark ? Colors.white : ScenesTypography.textColor,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Preset lighting scenes',
                    style: ScenesTypography.subtitleStyles.copyWith(
                      color: isDark ? Colors.white70 : ScenesTypography.secondaryColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          PressableFeedback(
            borderRadius: BorderRadius.circular(24),
            onTap: () => _create(context),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(
                Icons.add_rounded,
                size: 32,
                color: AppColors.actionOrange,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<SceneRepository>();
    final c = context.watch<MeshController>();
    final meshScenes = context.watch<MeshSceneRepository>().scenesOf(c.networkId);
    // Hide "All ON" and "All OFF" from Scenes page list only
    final visibleScenes = repo.scenes.where((s) => !s.isAllOnOff).toList();
    // 1.8.0 (L-93.1): the boards' own scenes
    final boardScenes = c.boardSceneTiles;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final mediaQuery = MediaQuery.of(context);
    return Theme(
      data: ScenesTypography.createScopedTheme(context),
      child: MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: ScenesTypography.maxTextScaleFactor),
        ),
        child: Scaffold(
          backgroundColor: isDark ? const Color(0xFF181512) : AppColors.comfortCream,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final side = contentSidePadding(constraints.maxWidth, side: AppTheme.spaceLG);
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeader(context, isDark),
                      Expanded(
                        child: visibleScenes.isEmpty && meshScenes.isEmpty && boardScenes.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(Icons.palette_outlined, size: 48, color: AppColors.mediumGray),
                                    const SizedBox(height: 12),
                                    Text(
                                      'No scenes configured',
                                      style: ScenesTypography.subtitleStyle.copyWith(
                                        color: isDark ? Colors.white : ScenesTypography.textColor,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            // P2: one scope for both sections; P11: at most 700 px wide, centred
                            : EntranceScope(
                                ids: [
                                  for (final s in meshScenes) s.id,
                                  for (final s in visibleScenes) s.id,
                                  for (final t in boardScenes) _boardSceneId(t),
                                ],
                                child: ListView(
                                  key: const ValueKey('scenes-list'),
                                  physics: const BouncingScrollPhysics(),
                                  padding: const EdgeInsets.only(top: 8, bottom: 24),
                                  children: [
                                    // 1.2.0: mesh scenes (stored in the boards) first, then the phone scenes
                                    if (meshScenes.isNotEmpty) ...[
                                      const _SectionTitle('Mesh scenes'), // Switched by this mesh
                                      for (final scene in meshScenes) ...[
                                        Entrance(
                                          key: ValueKey('entrance-${scene.id}'),
                                          id: scene.id,
                                          child: MeshSceneCard(key: ValueKey(scene.id), scene: scene),
                                        ),
                                        const SizedBox(height: AppTheme.spaceMD),
                                      ],
                                    ],
                                    if (meshScenes.isNotEmpty || boardScenes.isNotEmpty)
                                      const _SectionTitle('Phone scenes'), // Switched by this phone
                                    for (final scene in visibleScenes) ...[
                                      Entrance(
                                        key: ValueKey('entrance-${scene.id}'),
                                        id: scene.id,
                                        child: _SceneCard(key: ValueKey(scene.id), scene: scene),
                                      ),
                                      const SizedBox(height: AppTheme.spaceMD),
                                    ],
                                    // 1.8.0 (L-93.1): the scenes the panels keep (their scene keys show them)
                                    if (boardScenes.isNotEmpty) ...[
                                      // 1.10.0: no subtitle, as Keetronics' other sections ("Kept by the panels")
                                      const _SectionTitle('Board scenes'),
                                      for (final tile in boardScenes) ...[
                                        Entrance(
                                          key: ValueKey('entrance-${_boardSceneId(tile)}'),
                                          id: _boardSceneId(tile),
                                          child: _BoardSceneCard(key: ValueKey(_boardSceneId(tile)), tile: tile),
                                        ),
                                        const SizedBox(height: AppTheme.spaceMD),
                                      ],
                                    ],
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 1.8.0: the list id of a board scene tile.
String _boardSceneId(LampElement tile) => 'board-scene-${tile.elementAddress}';

/// A section's title. Keetronics 1.7.0+9 blanked the subtitles ("Switched by this mesh / phone", our "Kept by the
/// panels"); 1.10.0: so the title is all there is - no 8 px gap and no empty Text (an empty node for TalkBack), drawn
/// the same.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppTheme.spaceSM, bottom: AppTheme.spaceSM),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(title, style: ScenesTypography.subtitleStyle),
        ]),
      );
}

class _SceneCard extends StatefulWidget {
  final SceneModel scene;

  const _SceneCard({super.key, required this.scene});

  @override
  State<_SceneCard> createState() => _SceneCardState();
}

class _SceneCardState extends State<_SceneCard> {
  /// True while the scene's Sets run (the engine needs up to about 4 s for a Set with no answer).
  bool _running = false;

  /// P10: runs that went right (no toast); each one blinks the icon.
  int _successes = 0;

  /// 1.8.0 (L-93.1): the run is a "Turn off".
  bool _turningOff = false;

  SceneModel get scene => widget.scene;

  /// Nodes of the scene that are in this network, and their device entries.
  (int nodeCount, int deviceCount) _calculateCounts(MeshController c) {
    final provNodeUuids = c.provisionedNodes.map((n) => RoomModel.normalizeUuid(n.uuid)).toSet();
    int validNodes = 0;
    int totalDevices = 0;

    for (final sNode in scene.nodes) {
      if (provNodeUuids.contains(RoomModel.normalizeUuid(sNode.nodeId))) {
        validNodes++;
        totalDevices += sNode.lamps.length;
      }
    }
    return (validNodes, totalDevices);
  }

  /// 1.8.0 (L-93.1): the scene toggle - "Turn off" while the scene is on, else Activate.
  Future<void> _activate(MeshController c) async {
    if (_running) return;
    final off = SceneActivationService.canTurnOff(scene, c);
    setState(() {
      _running = true;
      _turningOff = off;
    });
    try {
      void onErrorToast(String msg) {
        if (mounted) {
          AppToast.show(
            context,
            message: msg,
            variant: AppToastVariant.warning,
          );
        }
      }

      final result = off
          ? await SceneActivationService.turnOffScene(scene, c, onErrorToast: onErrorToast)
          : await SceneActivationService.activateScene(scene, c, onErrorToast: onErrorToast);
      // P10: no toast = every device switched (or was already right): the success sign
      if (result.toast == null) _successes++;
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  void _confirmDelete(SceneRepository repo) async {
    final confirmed = await AppConfirmationDialog.show(
      context,
      title: 'Delete Scene?',
      message: 'Are you sure you want to delete "${scene.name}"?',
      confirmLabel: 'Delete',
      cancelLabel: 'Cancel',
      isDangerous: true,
      titleStyle: ScenesTypography.subtitleStyle,
      messageStyle: ScenesTypography.secondaryStyle.copyWith(
        color: ScenesTypography.secondaryColor,
      ),
      confirmStyle: ScenesTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      cancelStyle: ScenesTypography.labelStyle.copyWith(color: ScenesTypography.secondaryColor),
    );

    if (confirmed == true) {
      await repo.deleteScene(scene.id);
      if (mounted) {
        AppToast.show(
          context,
          message: 'Scene deleted',
          variant: AppToastVariant.info,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final repo = context.watch<SceneRepository>();
    // Keetronics 1.7.0+9: the card counts its devices only (no "n Switches •")
    final (_, deviceCount) = _calculateCounts(c);

    final canEdit = !scene.isAllOnOff;
    final isDeletable = scene.isDeletable;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canTurnOff = SceneActivationService.canTurnOff(scene, c);

    return Card(
      color: isDark ? const Color(0xFF242424) : AppColors.pureWhite,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF383228) : const Color(0xFFEFE8DE),
          width: 0.5,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: isDark
                  ? Colors.black.withValues(alpha: 0.20)
                  : AppColors.deepCharcoal.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppTheme.spaceLG),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Lamp outline icon without peach circle, blinks orange on success
                  SceneIconBadge(
                    icon: Icons.lightbulb,
                    color: AppColors.actionOrange,
                    successes: _successes,
                  ),
                  const SizedBox(width: 14),

                  // Name and node / device counts
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          scene.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ScenesTypography.bodyStyle.copyWith(
                            color: isDark ? Colors.white : ScenesTypography.textColor,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          // 1.7.0: every switchable device counts (fans, dimmers, sockets) - not only lamps
                          '$deviceCount ${deviceCount == 1 ? 'Device' : 'Devices'}',
                          style: ScenesTypography.captionStyle.copyWith(
                            color: isDark ? Colors.white70 : ScenesTypography.secondaryColor,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Three-Dot Menu (Edit / Delete)
                  if (canEdit || isDeletable)
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_vert, color: isDark ? Colors.white70 : AppColors.mediumGray),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      onSelected: (value) {
                        if (value == 'edit') {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EditSceneScreen(scene: scene),
                            ),
                          );
                        } else if (value == 'delete') {
                          _confirmDelete(repo);
                        }
                      },
                      itemBuilder: (ctx) => [
                        if (canEdit)
                          const PopupMenuItem(
                            value: 'edit',
                            child: Row(
                              children: [
                                Icon(Icons.edit_outlined, size: 18, color: ScenesTypography.textColor),
                                SizedBox(width: 10),
                                Text('Edit', style: ScenesTypography.labelStyle),
                              ],
                            ),
                          ),
                        if (isDeletable)
                          PopupMenuItem(
                            value: 'delete',
                            child: Row(
                              children: [
                                const Icon(Icons.delete_outline, size: 18, color: AppColors.dangerRed),
                                const SizedBox(width: 10),
                                Text(
                                  'Delete',
                                  style: ScenesTypography.labelStyle.copyWith(color: AppColors.dangerRed),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Bottom Right Outlined Activate Button (no fill, no icon)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  PressableFeedback(
                    pressedScale: 0.96,
                    borderRadius: BorderRadius.circular(13),
                    onTap: _running ? null : () => _activate(c),
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 19),
                      decoration: BoxDecoration(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: AppColors.actionOrange.withValues(alpha: 0.28),
                          width: 1,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _running
                            ? (_turningOff ? 'Turning off' : 'Activating')
                            : (canTurnOff ? 'Turn off' : 'Activate'),
                        style: ScenesTypography.labelStyle.copyWith(
                          color: AppColors.actionOrange,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 1.8.0 (L-93.1): one board's own (Glide) scene - its tile (DP 0x81nn) in the phone scene card's look. A tap toggles
/// it ([MeshController.toggleBoardScene]); the welcome scene 1 and the leave scene 2 only activate.
class _BoardSceneCard extends StatefulWidget {
  const _BoardSceneCard({super.key, required this.tile});

  final LampElement tile;

  @override
  State<_BoardSceneCard> createState() => _BoardSceneCardState();
}

class _BoardSceneCardState extends State<_BoardSceneCard> {
  bool _running = false;
  bool _turningOff = false;
  int _successes = 0;

  Future<void> _toggle(MeshController c) async {
    if (_running) return;
    final off = !MeshController.isActivateOnlyScene(widget.tile) && widget.tile.displayOn;
    setState(() {
      _running = true;
      _turningOff = off;
    });
    try {
      final ok = await c.toggleBoardScene(widget.tile, onProblem: (msg) {
        if (mounted) AppToast.show(context, message: msg, variant: AppToastVariant.warning);
      });
      if (ok) _successes++;
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final tile = widget.tile;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activateOnly = MeshController.isActivateOnlyScene(tile);
    final on = tile.onOff;
    final String stateText;
    if (activateOnly) {
      stateText = tile.deviceNumber == 1 ? 'Welcome scene - activate only' : 'Leave scene - activate only';
    } else {
      stateText = on == null ? 'State unknown' : (on ? 'On' : 'Off');
    }
    final canTurnOff = !activateOnly && tile.displayOn;
    return Card(
      color: isDark ? const Color(0xFF242424) : AppColors.pureWhite,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF383228) : const Color(0xFFEFE8DE),
          width: 0.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SceneIconBadge(icon: Icons.auto_awesome, color: AppColors.actionOrange, successes: _successes),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tile.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ScenesTypography.bodyStyle.copyWith(
                          color: isDark ? Colors.white : ScenesTypography.textColor,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${c.getNodeDisplayName(tile.nodeUuid)} • $stateText',
                        key: ValueKey('board-scene-state-${tile.elementAddress}'),
                        style: ScenesTypography.captionStyle.copyWith(
                          color: isDark ? Colors.white70 : ScenesTypography.secondaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                PressableFeedback(
                  pressedScale: 0.96,
                  borderRadius: BorderRadius.circular(13),
                  onTap: _running ? null : () => _toggle(c),
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 19),
                    decoration: BoxDecoration(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: AppColors.actionOrange.withValues(alpha: 0.28),
                        width: 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _running
                          ? (_turningOff ? 'Turning off' : 'Activating')
                          : (canTurnOff ? 'Turn off' : 'Activate'),
                      style: ScenesTypography.labelStyle.copyWith(
                        color: AppColors.actionOrange,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
