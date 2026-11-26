// mesh_scene_editor_screen.dart - Lumflux Swift 1.2.0: create or edit a mesh scene (spec 7.1.1,
// FR-SC-01..07): name, icon, the member boards (one by one, or a whole room) and the states of their
// devices, an optional group for a
// group recall. "Save and store" sets the states with the usual commands, then stores the scene (Scene
// Store, verified with Scene Register Get) on every member board and shows the outcome per board. Boards
// without a Scene Server are marked; a new scene gets the lowest free 16-bit number of this network.
// 1.3.0 (P11, Keetronics' 17-Oct delivery E12): the content, Save button included, is at most 700 px wide on a
// tablet.
// 1.4.0 (survey 18-Oct, V080_design.md C-80.7): "Group recall" offers the rooms' groups - the room link subscribes
// every board's Scene Server to its room's group, so one message reaches every board of the room - and only those
// other groups at least one board's Scene Server listens to (1.2.0 listed every group of the network, and a recall
// "via group" through most of them reached no board: nothing subscribed the members). A scene whose group no board
// listens to keeps it, marked so, until the user picks another.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/mesh_requests.dart' show meshHex;
import '../../models/mesh_scene_model.dart';
import '../../models/room_model.dart';
import '../../models/scene_model.dart';
import '../../services/scene_activation_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/scenes_styles.dart';
import '../../widgets/app_toast.dart';
import '../components/content_width.dart';
import '../input/input_widgets.dart';
import 'mesh_scene_widgets.dart';

class MeshSceneEditorScreen extends StatefulWidget {
  const MeshSceneEditorScreen({super.key, this.scene});

  /// Null = a new scene.
  final MeshSceneModel? scene;

  @override
  State<MeshSceneEditorScreen> createState() => _MeshSceneEditorScreenState();
}

class _MeshSceneEditorScreenState extends State<MeshSceneEditorScreen> {
  final _name = TextEditingController();
  late String _icon;
  int? _group;
  late List<SceneNode> _members;
  late final Set<String> _originalMembers;
  final Map<String, bool> _sceneSupport = {};
  List<SceneRecallGroup> _groups = const [];
  String? _nameError;
  bool _saving = false;

  bool get _editing => widget.scene != null;

  @override
  void initState() {
    super.initState();
    final s = widget.scene;
    _name.text = s?.name ?? '';
    _icon = s?.icon ?? 'scene';
    _group = s?.groupAddress;
    _members = [for (final m in s?.members ?? const <SceneNode>[]) m.clone()];
    _originalMembers = {for (final m in _members) RoomModel.normalizeUuid(m.nodeId)};
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final c = context.read<MeshController>();
    for (final m in _members) {
      m.upgradeFor(SceneActivationService.nodeTilesOf(c, m.nodeId));
    }
    // 1.6.0: the rows show the rewritten entries at once - until the reads below ended, a change of a device's state
    // went to the entry objects of before the rewrite and was lost
    if (!mounted) return;
    setState(() {});
    final groups = await c.sceneRecallGroups();
    final support = <String, bool>{};
    for (final n in c.provisionedNodes) {
      if (c.isInputNode(n.uuid)) continue;
      support[RoomModel.normalizeUuid(n.uuid)] = await c.canStoreScenes(n.uuid);
    }
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _sceneSupport.addAll(support);
    });
  }

  SceneNode? _memberOf(String uuid) {
    final key = RoomModel.normalizeUuid(uuid);
    for (final m in _members) {
      if (RoomModel.normalizeUuid(m.nodeId) == key) return m;
    }
    return null;
  }

  void _toggleMember(MeshController c, String uuid, bool on) {
    setState(() {
      if (on) {
        _members.add(SceneNode(nodeId: uuid, lamps: SceneNode.lampsForNewNode(SceneActivationService.nodeTilesOf(c, uuid))));
      } else {
        _members.removeWhere((m) => RoomModel.normalizeUuid(m.nodeId) == RoomModel.normalizeUuid(uuid));
      }
    });
  }

  Future<void> _save() async {
    final c = context.read<MeshController>();
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'A scene needs a name');
      return;
    }
    if (!c.meshScenes.isNameUnique(name, networkId: c.networkId, excludeId: widget.scene?.id)) {
      setState(() => _nameError = 'A mesh scene with this name already exists');
      return;
    }
    setState(() => _nameError = null);
    if (_members.isEmpty) {
      AppToast.show(context, message: 'Choose at least one board.', variant: AppToastVariant.warning);
      return;
    }
    if (c.proxyState != ProxyConnectionState.connected) {
      AppToast.show(context, message: 'Connect to the mesh first: the scene is stored in the boards.',
          variant: AppToastVariant.warning);
      return;
    }
    final MeshSceneModel scene;
    if (_editing) {
      scene = widget.scene!.clone();
    } else {
      // numbers an input node still recalls are not reused for a new scene
      final avoid = {for (final n in c.inputNodes.nodes) ...n.tables.recalledScenes};
      final number = c.meshScenes.allocateNumber(networkId: c.networkId, avoid: avoid);
      if (number == null) {
        AppToast.show(context, message: 'No free scene number left.', variant: AppToastVariant.error);
        return;
      }
      scene = MeshSceneModel(
          id: 'mesh_${DateTime.now().millisecondsSinceEpoch}', number: number, name: name, networkId: c.networkId);
    }
    scene
      ..name = name
      ..icon = _icon
      ..groupAddress = _group
      ..members = [for (final m in _members) m.clone()];
    final removed = [
      for (final uuid in _originalMembers)
        if (_memberOf(uuid) == null) uuid,
    ];
    setState(() => _saving = true);
    try {
      final report = await runInputTask(context, 'Storing "${scene.name}"', (status) {
        status('Setting the states...');
        return c.meshSceneService.store(scene, removedMembers: removed, onNode: (uuid, state) {
          status('${c.getNodeDisplayName(uuid)}: ${state.text}');
        });
      });
      if (!mounted) return;
      if (report.allOk) {
        AppToast.show(context,
            title: 'Scene stored',
            message: '"${scene.name}" (${scene.numberText}) is stored on ${report.okCount} board(s).',
            variant: AppToastVariant.success);
        Navigator.pop(context);
      } else {
        await showMeshSceneReport(context, 'Stored on ${report.okCount} of ${report.nodes.length}', report,
            note: 'The scene is saved in the app; store it again (Edit) once every board is reachable.');
        if (mounted) Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final boards = [
      for (final n in c.provisionedNodes)
        if (!c.isInputNode(n.uuid)) n,
    ];
    final mediaQuery = MediaQuery.of(context);
    return Theme(
      data: ScenesTypography.createScopedTheme(context),
      child: MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: ScenesTypography.maxTextScaleFactor),
        ),
        child: Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            title: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                _editing ? 'Edit mesh scene ${widget.scene!.numberText}' : 'New mesh scene',
                style: ScenesTypography.titleStyle,
              ),
            ),
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => ListView(
                key: const ValueKey('mesh-scene-editor-list'),
                padding: EdgeInsets.symmetric(
                  horizontal: contentSidePadding(constraints.maxWidth, side: AppTheme.spaceLG),
                  vertical: AppTheme.spaceLG,
                ),
                children: [
                  TextField(
                    controller: _name,
                    style: ScenesTypography.bodyStyle,
                    decoration: InputDecoration(
                      labelText: 'Scene name',
                      labelStyle: ScenesTypography.captionStyle.copyWith(color: ScenesTypography.secondaryColor),
                      errorText: _nameError,
                      errorStyle: ScenesTypography.captionStyle.copyWith(color: AppColors.dangerRed),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const InputSectionTitle('Icon', style: ScenesTypography.subtitleStyle),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final key in kMeshSceneIcons)
                      ChoiceChip(
                        label: Icon(meshSceneIcon(key), size: 20),
                        selected: _icon == key,
                        onSelected: (_) => setState(() => _icon = key),
                      ),
                  ]),
                  const InputSectionTitle('Boards and their states', style: ScenesTypography.subtitleStyle),
                  Text(
                    'A board stores the present state of ALL its devices under the scene number - the states set below '
                    'are applied first.',
                    style: ScenesTypography.captionStyle.copyWith(color: ScenesTypography.secondaryColor),
                  ),
                  const SizedBox(height: AppTheme.spaceSM),
                  // a room adds all its boards at once
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    for (final room in c.rooms)
                      if (c.getBoardsForRoom(room.id).any((n) => !c.isInputNode(n.uuid)))
                        ActionChip(
                          avatar: const Icon(Icons.meeting_room_outlined, size: 18),
                          label: Text(
                            '+ ${room.name}',
                            style: ScenesTypography.captionStyle,
                          ),
                          onPressed: () {
                            for (final n in c.getBoardsForRoom(room.id)) {
                              if (!c.isInputNode(n.uuid) && _memberOf(n.uuid) == null) _toggleMember(c, n.uuid, true);
                            }
                          },
                        ),
                  ]),
                  if (boards.isEmpty)
                    Text(
                      'No boards in this network yet.',
                      style: ScenesTypography.secondaryStyle.copyWith(color: ScenesTypography.secondaryColor),
                    ),
                  for (final node in boards) _boardCard(c, node.uuid),
                  const InputSectionTitle('Group recall (optional)', style: ScenesTypography.subtitleStyle),
                  LabeledDropdown<int>(
                    key: const ValueKey('mesh-scene-group'),
                    label: 'Group',
                    value: _group ?? 0,
                    items: [
                      (0, 'none - recall each board'),
                      for (final g in _groups) (g.address, _groupText(g)),
                      // a group no board listens to (chosen with 1.3.0) stays visible, so it can be changed
                      if (_group != null && !_groups.any((g) => g.address == _group))
                        (_group!, 'group ${meshHex(_group!)} - no board is subscribed (reaches nobody)'),
                    ],
                    onChanged: (v) => setState(() => _group = v == 0 ? null : v),
                    helper: 'A room\'s group reaches every board of the room (room link): "Recall for <room>" sends one '
                        'message. Other groups are listed when a board listens to them.',
                  ),
                  const SizedBox(height: AppTheme.spaceLG),
                  ElevatedButton.icon(
                    key: const ValueKey('mesh-scene-save'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.actionOrange,
                      foregroundColor: AppColors.pureWhite,
                    ),
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.save_outlined, color: AppColors.pureWhite),
                    label: Text(
                      _editing ? 'Save and store again' : 'Save and store',
                      style: ScenesTypography.labelStyle.copyWith(color: AppColors.pureWhite),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// "Room Living (0xC001)", "Hall keys (0xC003) - 2 boards".
  static String _groupText(SceneRecallGroup g) => g.roomId != null
      ? '${g.name} (${meshHex(g.address)})'
      : '${g.name} (${meshHex(g.address)}) - ${g.boards} ${g.boards == 1 ? 'board' : 'boards'}';

  Widget _boardCard(MeshController c, String uuid) {
    final member = _memberOf(uuid);
    final support = _sceneSupport[RoomModel.normalizeUuid(uuid)];
    final tiles = SceneActivationService.nodeTilesOf(c, uuid);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spaceSM),
      child: InputCard(
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceMD, vertical: AppTheme.spaceSM),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Checkbox(value: member != null, onChanged: (v) => _toggleMember(c, uuid, v == true)),
            Expanded(
              child: Text(
                c.getNodeDisplayName(uuid),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ScenesTypography.bodyStyle,
              ),
            ),
            if (support == false)
              InputTag(
                'no scene support',
                color: AppColors.warningOrange,
                style: ScenesTypography.captionStyle.copyWith(
                  color: AppColors.warningOrange,
                ),
              ),
            if (support == true)
              InputTag(
                'scene server',
                color: AppColors.successGreen,
                style: ScenesTypography.captionStyle.copyWith(
                  color: AppColors.successGreen,
                ),
              ),
          ]),
          if (member != null)
            for (var p = 0; p < tiles.length; p++)
              if (tiles[p].canSwitch) _tileRow(member, tiles[p], p),
        ]),
      ),
    );
  }

  Widget _tileRow(SceneNode member, SceneTile tile, int position) {
    final index = member.indexOfTile(tile, position);
    final entry = index >= 0 ? member.lamps[index] : null;
    return Row(children: [
      const SizedBox(width: 40),
      Expanded(
        child: Text(
          tile.label,
          overflow: TextOverflow.ellipsis,
          style: ScenesTypography.secondaryStyle,
        ),
      ),
      if (entry == null)
        TextButton(
          onPressed: () => setState(() => member.lamps.add(SceneLamp.forTile(tile, position, isOn: !tile.offOnly))),
          child: Text(
            'add',
            style: ScenesTypography.labelStyle.copyWith(color: AppColors.actionOrange),
          ),
        )
      else ...[
        Switch(
          value: entry.isOn,
          activeTrackColor: AppColors.actionOrange,
          onChanged: tile.offOnly ? null : (v) => setState(() => entry.isOn = v),
        ),
        IconButton(
          tooltip: 'Leave as it is',
          onPressed: () => setState(() => member.lamps.removeAt(index)),
          icon: const Icon(Icons.close, size: 18),
        ),
      ],
    ]);
  }
}
