// edit_scene_screen.dart - Lumflux Swift 1.1.0 (V0.6.0): create or edit a scene (design 4.9).
//
// Each node card lists the node's tiles that have Generic OnOff, under their own labels (the
// user's label or the default "Lamp n", "Fan n", ...), with a checkbox (in the scene) and the
// target ON / OFF. A tile that accepts only OFF (a lone-value device) is fixed at OFF. Entries are
// written with the tile's position and, for a KIPL panel device, its type and number; an older
// scene's entries are rewritten that way when the editor opens it (SceneNode.upgradeFor) and
// stored on Save.
// 1.3.0 (Keetronics' 17-Oct delivery, rebuilt on ours; the scene logic is unchanged): the cards enter once, later
// only a board added with "+" (P2); the checkbox, the tile label and the "OFF only" note are one tap target that
// runs our add / remove code, read by TalkBack as "<label>, checkbox, checked" (P9); content and Save button at
// most 700 px wide on a tablet (P11).
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 copy merged with our 1.9.0+11): their editor stays (live device and board
// names, the ON / OFF dropdown, 22 / 21 px page type, "Great!"). Fixed inside their look (D10): a device that is not in
// the scene no longer shows a dimmed "ON" - its dropdown says "Not included" (dimmed, their font; TalkBack reads it);
// the dropdown is one TalkBack node "<label> state, ON" (its label went into the page's node); the row's tooltip no
// longer reads the name a second time.

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/kipl_contract.dart';
import '../../models/room_model.dart';
import '../../models/scene_model.dart';
import '../../services/scene_activation_service.dart';
import '../../services/scene_repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/scenes_styles.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/feedback_modal.dart';
import '../components/content_width.dart';
import '../components/pressable_feedback.dart';
import '../components/staggered_entrance.dart';

// Page-local typography constants for Add/Edit Scene pages (UI-only, leaves other pages untouched).
const TextStyle _selectDevicesHeaderStyle = TextStyle(
  fontFamily: ScenesTypography.fontFamily,
  fontFamilyFallback: ScenesTypography.fontFamilyFallback,
  fontSize: 22,
  fontWeight: ScenesTypography.defaultWeight,
  color: ScenesTypography.textColor,
  height: 1.3,
  letterSpacing: 0,
);

const TextStyle _deviceRowNameStyle = TextStyle(
  fontFamily: ScenesTypography.fontFamily,
  fontFamilyFallback: ScenesTypography.fontFamilyFallback,
  fontSize: 21,
  fontWeight: ScenesTypography.defaultWeight,
  color: ScenesTypography.textColor,
  height: 1.3,
  letterSpacing: 0,
);

class EditSceneScreen extends StatefulWidget {
  final SceneModel? scene;

  const EditSceneScreen({super.key, this.scene});

  @override
  State<EditSceneScreen> createState() => _EditSceneScreenState();
}

class _EditSceneScreenState extends State<EditSceneScreen> {
  late bool _isEditing;
  late String _sceneId;
  late TextEditingController _nameController;
  late List<SceneNode> _nodes;
  String? _nameError;

  late String _initialName;
  late String _initialNodesJson;

  @override
  void initState() {
    super.initState();
    _isEditing = widget.scene != null;
    if (_isEditing) {
      _sceneId = widget.scene!.id;
      _nameController = TextEditingController(text: widget.scene!.name);
      _nodes = widget.scene!.nodes.map((n) => n.clone()).toList();
    } else {
      _sceneId = 'scene_${DateTime.now().millisecondsSinceEpoch}';
      _nameController = TextEditingController();
      _nodes = [];
    }

    _initialName = _nameController.text.trim();
    _initialNodesJson = _serializeNodes(_nodes);

    _cleanMissingNodes();
  }

  String _serializeNodes(List<SceneNode> nodes) {
    return jsonEncode(nodes.map((n) => n.toMap()).toList());
  }

  bool get _hasUnsavedChanges {
    if (_nameController.text.trim() != _initialName) return true;
    if (_serializeNodes(_nodes) != _initialNodesJson) return true;
    return false;
  }

  /// After the first frame: drops nodes that are no longer in the network and rewrites the entries
  /// of the others for their current tiles. Neither counts as an unsaved change.
  void _cleanMissingNodes() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = context.read<MeshController>();
      final provUuids = c.provisionedNodes.map((n) => RoomModel.normalizeUuid(n.uuid)).toSet();

      setState(() {
        _nodes.removeWhere((sn) => !provUuids.contains(RoomModel.normalizeUuid(sn.nodeId)));
        _upgradeEntries(c);
        _initialNodesJson = _serializeNodes(_nodes);
      });
    });
  }

  /// Rewrites every node's entries for its current tiles (design 4.9: position plus device type and
  /// number). Nodes whose tiles are not loaded keep their entries.
  void _upgradeEntries(MeshController c) {
    for (final node in _nodes) {
      node.upgradeFor(SceneActivationService.nodeTilesOf(c, node.nodeId));
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _showSceneFeedback(
    BuildContext context, {
    required FeedbackVariant variant,
    required String heading,
    required String message,
    Duration? autoDismissDuration,
  }) {
    return showFeedbackModal(
      context,
      variant: variant,
      heading: heading,
      message: message,
      autoDismissDuration: autoDismissDuration,
    );
  }

  Future<bool> _confirmDiscardIfUnsaved() async {
    if (!_hasUnsavedChanges) return true;

    final discard = await AppConfirmationDialog.show(
      context,
      title: 'Discard Changes?',
      message: 'You have unsaved changes. Are you sure you want to discard them?',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep Editing',
      isDangerous: true,
    );

    return discard ?? false;
  }

  int get _totalSelectedLampsCount {
    int count = 0;
    for (final node in _nodes) {
      count += node.lamps.length;
    }
    return count;
  }

  bool _validateName(SceneRepository repo) {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Scene name cannot be empty');
      return false;
    }
    if (!repo.isNameUnique(name, excludeId: _isEditing ? _sceneId : null)) {
      setState(() => _nameError = 'A scene with this name already exists');
      return false;
    }
    setState(() => _nameError = null);
    return true;
  }

  void _saveScene(SceneRepository repo) async {
    if (!_validateName(repo)) return;
    // tiles that arrived after the editor opened: store their entries in the V0.6.0 form too
    _upgradeEntries(context.read<MeshController>());
    if (_totalSelectedLampsCount == 0) {
      setState(() {});
      await _showSceneFeedback(
        context,
        variant: FeedbackVariant.error,
        heading: 'Oh No!',
        message: 'Please select at least one device to include in this scene.',
      );
      return;
    }

    final sceneToSave = SceneModel(
      id: _sceneId,
      name: _nameController.text.trim(),
      isDefault: widget.scene?.isDefault ?? false,
      isDeletable: widget.scene?.isDeletable ?? true,
      order: widget.scene?.order ?? repo.nextOrder,
      nodes: _nodes,
    );

    try {
      await repo.saveScene(sceneToSave);
      if (!mounted) return;
      // Mark changes as saved
      _initialName = sceneToSave.name;
      _initialNodesJson = _serializeNodes(_nodes);

      await _showSceneFeedback(
        context,
        variant: FeedbackVariant.success,
        heading: 'Great!',
        message: _isEditing ? 'Scene updated successfully!' : 'Scene created successfully!',
        autoDismissDuration: const Duration(seconds: 2),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      await _showSceneFeedback(
        context,
        variant: FeedbackVariant.error,
        heading: 'Oh No!',
        message: 'Failed to save scene: $e',
      );
    }
  }

  void _confirmDeleteScene(SceneRepository repo) async {
    final confirmed = await AppConfirmationDialog.show(
      context,
      title: 'Delete Scene?',
      message: 'Are you sure you want to delete "${_nameController.text}"? This action cannot be undone.',
      confirmLabel: 'Delete',
      cancelLabel: 'Cancel',
      isDangerous: true,
      titleStyle: ScenesTypography.subtitleStyle,
      messageStyle: ScenesTypography.secondaryStyle.copyWith(color: ScenesTypography.secondaryColor),
      confirmStyle: ScenesTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      cancelStyle: ScenesTypography.labelStyle.copyWith(color: ScenesTypography.secondaryColor),
    );

    if (confirmed == true) {
      final success = await repo.deleteScene(_sceneId);
      if (!mounted) return;

      if (success) {
        _initialName = _nameController.text.trim();
        _initialNodesJson = _serializeNodes(_nodes);
        await _showSceneFeedback(
          context,
          variant: FeedbackVariant.success,
          heading: 'Great!',
          message: 'Scene deleted successfully.',
          autoDismissDuration: const Duration(seconds: 2),
        );
        if (mounted) Navigator.of(context).pop();
      } else {
        await _showSceneFeedback(
          context,
          variant: FeedbackVariant.error,
          heading: 'Oh No!',
          message: 'Failed to delete scene.',
        );
      }
    }
  }

  void _showAddNodePicker(MeshController c) {
    final provNodes = c.provisionedNodes;
    final addedUuids = _nodes.map((n) => RoomModel.normalizeUuid(n.nodeId)).toSet();
    final availableNodes = provNodes
        .where((n) => !addedUuids.contains(RoomModel.normalizeUuid(n.uuid)))
        .toList();

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.pureWhite,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final mq = MediaQuery.of(ctx);
        return Theme(
          data: ScenesTypography.createScopedTheme(ctx),
          child: MediaQuery(
            data: mq.copyWith(
              textScaler: mq.textScaler.clamp(maxScaleFactor: ScenesTypography.maxTextScaleFactor),
            ),
            child: _NodePickerBottomSheet(
              availableNodes: availableNodes,
              controller: c,
              onAddSelected: (selectedNodes) {
                setState(() {
                  for (final node in selectedNodes) {
                    final nodeUuid = node.uuid as String;
                    // Every newly added node comes with ALL its devices checked & ON (OFF-only ones OFF)
                    final lamps = SceneNode.lampsForNewNode(SceneActivationService.nodeTilesOf(c, nodeUuid));
                    _nodes.add(SceneNode(nodeId: nodeUuid, lamps: lamps));
                  }
                });
              },
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final repo = context.watch<SceneRepository>();

    final isFormValid = _nameController.text.trim().isNotEmpty &&
        _nameError == null &&
        _totalSelectedLampsCount > 0;

    final mediaQuery = MediaQuery.of(context);
    return Theme(
      data: ScenesTypography.createScopedTheme(context),
      child: MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: ScenesTypography.maxTextScaleFactor),
        ),
        child: PopScope(
          canPop: !_hasUnsavedChanges,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            final shouldPop = await _confirmDiscardIfUnsaved();
            if (shouldPop && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            backgroundColor: AppColors.comfortCream,
            appBar: AppBar(
              backgroundColor: AppColors.comfortCream,
              elevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back, color: ScenesTypography.textColor),
                onPressed: () async {
                  if (await _confirmDiscardIfUnsaved() && context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
              ),
              title: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _isEditing ? 'Edit Scene' : 'Create Scene',
                  style: ScenesTypography.titleStyle,
                ),
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.add_rounded, size: 28, color: AppColors.actionOrange),
                  onPressed: () => _showAddNodePicker(c),
                  tooltip: 'Add Node',
                ),
              ],
            ),
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // P11: at most 700 px wide, centred; the Save button below gets the same width
                  final side = contentSidePadding(constraints.maxWidth, side: AppTheme.spaceLG);
                  // P2: the name card and one card per board; a board added later with "+" enters on its own
                  return EntranceScope(
                    ids: ['scene_name', for (final n in _nodes) RoomModel.normalizeUuid(n.nodeId)],
                    child: Column(
                      children: [
                        Expanded(
                          child: ListView(
                            key: const ValueKey('scene-editor-list'),
                            padding: EdgeInsets.fromLTRB(side, AppTheme.spaceLG, side, AppTheme.spaceLG),
                            children: [
                              // 1. Scene Name Field Card
                              Entrance(
                                key: const ValueKey('entrance-scene_name'),
                                id: 'scene_name',
                                child: Card(
                                  key: const ValueKey('scene-name-card'),
                                  color: AppColors.pureWhite,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  child: Padding(
                                    padding: const EdgeInsets.all(AppTheme.spaceLG),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Scene Name',
                                          style: ScenesTypography.bodyStyle,
                                        ),
                                        const SizedBox(height: AppTheme.spaceSM),
                                        TextField(
                                          controller: _nameController,
                                          style: ScenesTypography.bodyStyle,
                                          onChanged: (_) => _validateName(repo),
                                          decoration: InputDecoration(
                                            hintText: 'e.g. Reading Mode, Dinner Scene',
                                            hintStyle: ScenesTypography.captionStyle.copyWith(
                                              color: ScenesTypography.secondaryColor,
                                            ),
                                            errorText: _nameError,
                                            errorStyle: ScenesTypography.captionStyle.copyWith(
                                              color: AppColors.dangerRed,
                                            ),
                                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                            border: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                              borderSide: const BorderSide(color: Color(0xFFEFE8DE)),
                                            ),
                                            enabledBorder: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                              borderSide: const BorderSide(color: Color(0xFFEFE8DE)),
                                            ),
                                            focusedBorder: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                              borderSide: const BorderSide(color: AppColors.actionOrange, width: 1.5),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(height: AppTheme.spaceLG),

                              // 2. Nodes Cards List
                              if (_nodes.isEmpty)
                                Container(
                                  padding: const EdgeInsets.all(AppTheme.spaceXXL),
                                  decoration: BoxDecoration(
                                    color: AppColors.pureWhite,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: const Color(0xFFEFE8DE)),
                                  ),
                                  child: Column(
                                    children: [
                                      const Icon(Icons.developer_board_outlined, size: 40, color: AppColors.mediumGray),
                                      const SizedBox(height: AppTheme.spaceMD),
                                      const Text(
                                        'No nodes added to this scene',
                                        style: ScenesTypography.bodyStyle,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Tap "+" in the top right to select boards',
                                        style: ScenesTypography.captionStyle.copyWith(
                                          color: ScenesTypography.secondaryColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                ..._nodes.map((sceneNode) {
                                  final id = RoomModel.normalizeUuid(sceneNode.nodeId);
                                  return Entrance(
                                    key: ValueKey('entrance-$id'),
                                    id: id,
                                    child: _buildNodeCard(context, c, sceneNode),
                                  );
                                }),

                              if (_isEditing && (widget.scene?.isDeletable ?? true)) ...[
                                const SizedBox(height: AppTheme.spaceXL),
                                TextButton.icon(
                                  onPressed: () => _confirmDeleteScene(repo),
                                  icon: const Icon(Icons.delete_outline, color: AppColors.dangerRed),
                                  label: Text(
                                    'Delete Scene',
                                    style: ScenesTypography.labelStyle.copyWith(
                                      color: AppColors.dangerRed,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                        // Bottom Full-Width Save / Update Scene Button (P11: as wide as the content)
                        Container(
                          padding: EdgeInsets.fromLTRB(side, AppTheme.spaceLG, side, AppTheme.spaceLG),
                          decoration: const BoxDecoration(
                            color: AppColors.pureWhite,
                            boxShadow: [
                              BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, -2)),
                            ],
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              key: const ValueKey('scene-save'),
                              onPressed: isFormValid ? () => _saveScene(repo) : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.actionOrange,
                                disabledBackgroundColor: AppColors.actionOrange.withValues(alpha: 0.4),
                                foregroundColor: AppColors.pureWhite,
                                disabledForegroundColor: AppColors.pureWhite.withValues(alpha: 0.7),
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                elevation: isFormValid ? 2 : 0,
                              ),
                              child: Text(
                                _isEditing ? 'Update Scene' : 'Save Scene',
                                style: ScenesTypography.labelStyle.copyWith(
                                  color: AppColors.pureWhite,
                                ),
                              ),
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
      ),
    );
  }

  String _resolveDeviceLabel(MeshController c, String nodeUuid, SceneTile tile, int position) {
    // 1. Check user label from store (source of truth for renames)
    final deviceId = KiplDeviceId(tile.deviceType, tile.deviceNumber);
    final storeLabel = c.store.labelOf(nodeUuid, deviceId)?.trim();
    if (storeLabel != null && storeLabel.isNotEmpty && !storeLabel.contains('(@0x')) {
      return storeLabel;
    }

    // 2. Check live lamp from MeshController
    final liveLamp = c.findTile(
      nodeUuid,
      deviceType: tile.deviceType,
      deviceNumber: tile.deviceNumber,
      elementIndex: tile.tile is LampElement ? (tile.tile as LampElement).elementIndex : null,
    );
    if (liveLamp != null) {
      final lampLabel = liveLamp.label.trim();
      if (lampLabel.isNotEmpty && !lampLabel.contains('(@0x')) {
        return lampLabel;
      }
    }

    // 3. Check tile's own label
    final tileLabel = tile.label.trim();
    if (tileLabel.isNotEmpty && !tileLabel.contains('(@0x')) {
      return tileLabel;
    }

    // 4. Fallback to default label for the device type
    if (tile.hasDevice) {
      return defaultLabel(tile.deviceType, tile.deviceNumber);
    }

    return 'Switch ${position + 1}';
  }

  Widget _buildNodeCard(BuildContext context, MeshController c, SceneNode sceneNode) {
    final cleanNodeUuid = RoomModel.normalizeUuid(sceneNode.nodeId);
    final matchingNodes = c.provisionedNodes
        .where((n) => RoomModel.normalizeUuid(n.uuid) == cleanNodeUuid);

    final node = matchingNodes.isNotEmpty ? matchingNodes.first : null;
    final nodeDisplayName = c.getNodeDisplayName(sceneNode.nodeId);

    // all the node's tiles in element order (a scene entry's position counts in this list); the
    // card shows those a scene can switch
    final nodeTiles = SceneActivationService.nodeTilesOf(c, sceneNode.nodeId);
    final switchable = [
      for (var p = 0; p < nodeTiles.length; p++)
        if (nodeTiles[p].canSwitch) (p, nodeTiles[p]),
    ];

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dropdownWidth = screenWidth <= 340 ? 84.0 : 96.0;

    return Card(
      color: AppColors.pureWhite,
      margin: const EdgeInsets.only(bottom: AppTheme.spaceMD),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Node Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // 1.7.0: the name and the count give way to the delete button (V2 overflowed at 360 dp with a long
                // name or 10+ devices; its ellipsis never took effect)
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.actionOrange.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.developer_board, color: AppColors.actionOrange, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              nodeDisplayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ScenesTypography.bodyStyle,
                            ),
                            if (node != null)
                              Text(
                                '${switchable.length} Device(s) Available',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ScenesTypography.captionStyle.copyWith(
                                  color: ScenesTypography.secondaryColor,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: AppColors.dangerRed),
                  onPressed: () {
                    setState(() {
                      _nodes.removeWhere((n) => n.nodeId == sceneNode.nodeId);
                    });
                  },
                ),
              ],
            ),

            const SizedBox(height: AppTheme.spaceMD),
            const Divider(height: 1, color: Color(0xFFEFE8DE)),
            const SizedBox(height: 12),

            Text(
              'Select Devices',
              style: _selectDevicesHeaderStyle,
            ),
            const SizedBox(height: 8),

            if (switchable.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Text(
                  'No devices found for this node. Ensure node is connected.',
                  style: ScenesTypography.captionStyle.copyWith(
                    fontStyle: FontStyle.italic,
                    color: ScenesTypography.secondaryColor,
                  ),
                ),
              )
            else
              ...switchable.map((entry) {
                final (position, tile) = entry;
                final lampIndexInScene = sceneNode.indexOfTile(tile, position);
                final isIncluded = lampIndexInScene >= 0;
                final offOnly = tile.offOnly;
                final targetState = isIncluded ? sceneNode.lamps[lampIndexInScene].isOn && !offOnly : !offOnly;

                // label resolved from store / live tile / default label
                final lampLabel = _resolveDeviceLabel(c, sceneNode.nodeId, tile, position);

                // our add / remove code (1.1.0), now run by the checkbox AND by the whole row (P9)
                void setIncluded(bool value) {
                  setState(() {
                    if (value) {
                      if (lampIndexInScene < 0) {
                        sceneNode.lamps.add(SceneLamp.forTile(tile, position, isOn: !offOnly));
                      }
                    } else {
                      sceneNode.lamps.removeWhere((l) => l.matches(tile, position));
                    }
                  });
                }

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // P9: checkbox + label + "OFF only" note = one tap target; TalkBack: "<label>, checkbox, checked"
                        Expanded(
                          child: MergeSemantics(
                            child: PressableFeedback(
                              key: ValueKey('scene-tile-${RoomModel.normalizeUuid(sceneNode.nodeId)}-$position'),
                              button: false,
                              pressedScale: 0.98,
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => setIncluded(!isIncluded),
                              child: Row(
                                children: [
                                  // the row takes the tap; the Checkbox keeps its look and its checked state.
                                  // R5: and the row is the one keyboard focus stop (IgnorePointer blocks no focus)
                                  IgnorePointer(
                                    child: ExcludeFocus(
                                      child: Checkbox(
                                        value: isIncluded,
                                        activeColor: AppColors.actionOrange,
                                        onChanged: (bool? value) => setIncluded(value == true),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        // 1.10.0 (B10): the row already reads the label - the tooltip only shows
                                        Tooltip(
                                          message: lampLabel,
                                          excludeFromSemantics: true,
                                          child: Text(
                                            lampLabel,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: _deviceRowNameStyle,
                                          ),
                                        ),
                                        if (offOnly)
                                          Text(
                                            'OFF only (use its slider to switch it on)',
                                            style: ScenesTypography.captionStyle.copyWith(
                                              color: ScenesTypography.secondaryColor,
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        _DeviceStateDropdown(
                          key: ValueKey('scene-dropdown-${RoomModel.normalizeUuid(sceneNode.nodeId)}-$position'),
                          isIncluded: isIncluded,
                          offOnly: offOnly,
                          value: targetState,
                          lampLabel: lampLabel,
                          isDark: isDark,
                          width: dropdownWidth,
                          onChanged: (offOnly || !isIncluded)
                              ? null
                              : (bool value) {
                                  setState(() {
                                    if (lampIndexInScene >= 0) {
                                      sceneNode.lamps[lampIndexInScene].isOn = value;
                                    }
                                  });
                                },
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _DeviceStateDropdown extends StatelessWidget {
  final bool isIncluded;
  final bool offOnly;
  final bool value;
  final String lampLabel;
  final ValueChanged<bool>? onChanged;
  final bool isDark;
  final double width;

  const _DeviceStateDropdown({
    super.key,
    required this.isIncluded,
    required this.offOnly,
    required this.value,
    required this.lampLabel,
    required this.onChanged,
    required this.isDark,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = isIncluded && !offOnly && onChanged != null;
    // 1.10.0 (D10, K-m8): a device that is not in the scene has no target - no value, "Not included" (Keetronics showed
    // its would-be "ON", dimmed: it read as "this lamp will be switched on")
    final bool? currentValue = !isIncluded ? null : (offOnly ? false : value);
    final surfaceColor = isDark ? const Color(0xFF24201D) : AppColors.pureWhite;
    final borderColor = isDark ? const Color(0xFF3A3530) : const Color(0xFFEFE8DE);

    // 1.10.0 (B11): ONE TalkBack node "<label> state, ON / OFF / Not included" with the dropdown's tap (the label alone
    // went up into the page's node, and the dropdown was a second node reading only "ON")
    return MergeSemantics(
      child: Semantics(
        label: '$lampLabel state',
        button: enabled,
        enabled: enabled,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: Container(
            width: width,
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor, width: 1.0),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<bool>(
                value: currentValue,
                isExpanded: true,
                isDense: true,
                // not included: the words take the arrow's place (the 84 / 96 px box is narrow)
                icon: isIncluded
                    ? Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: isDark ? Colors.white70 : ScenesTypography.secondaryColor,
                      )
                    : const SizedBox.shrink(),
                disabledHint: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Not included',
                      maxLines: 1,
                      style: ScenesTypography.bodyStyle.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w400,
                        color: ScenesTypography.secondaryColor,
                      ),
                    ),
                  ),
                ),
                dropdownColor: surfaceColor,
                borderRadius: BorderRadius.circular(12),
                elevation: 4,
                itemHeight: 48,
                onChanged: enabled
                    ? (val) {
                        if (val != null) {
                          onChanged!(val);
                        }
                      }
                    : null,
                selectedItemBuilder: (BuildContext context) {
                  return [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'ON',
                        style: ScenesTypography.bodyStyle.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w400,
                          color: AppColors.actionOrange,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'OFF',
                        style: ScenesTypography.bodyStyle.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w400,
                          color: ScenesTypography.secondaryColor,
                        ),
                      ),
                    ),
                  ];
                },
                items: [
                  DropdownMenuItem<bool>(
                    value: true,
                    child: Text(
                      'ON',
                      style: ScenesTypography.bodyStyle.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w400,
                        color: AppColors.actionOrange,
                      ),
                    ),
                  ),
                  DropdownMenuItem<bool>(
                    value: false,
                    child: Text(
                      'OFF',
                      style: ScenesTypography.bodyStyle.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w400,
                        color: ScenesTypography.secondaryColor,
                      ),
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
}

class _NodePickerBottomSheet extends StatefulWidget {
  final List<dynamic> availableNodes; // List<ProvisionedMeshNode>
  final MeshController controller;
  final ValueChanged<List<dynamic>> onAddSelected;

  const _NodePickerBottomSheet({
    required this.availableNodes,
    required this.controller,
    required this.onAddSelected,
  });

  @override
  State<_NodePickerBottomSheet> createState() => _NodePickerBottomSheetState();
}

class _NodePickerBottomSheetState extends State<_NodePickerBottomSheet> {
  final Set<String> _selectedUuids = {};

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    // the tiles a scene can switch, per node (normalised UUID)
    final tilesByNode = sceneTilesByNode(SceneActivationService.tilesOf(c));
    int switchableCount(String uuid) =>
        (tilesByNode[RoomModel.normalizeUuid(uuid)] ?? const <SceneTile>[]).where((t) => t.canSwitch).length;

    final validSelectableNodes = widget.availableNodes.where((n) => switchableCount(n.uuid as String) > 0).toList();

    final isAllSelected = validSelectableNodes.isNotEmpty &&
        validSelectableNodes.every((n) => _selectedUuids.contains(n.uuid as String));

    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Add Nodes to Scene',
                  style: ScenesTypography.subtitleStyle,
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: AppColors.mediumGray),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.spaceSM),

            if (widget.availableNodes.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppTheme.spaceXXL),
                child: Center(
                  child: Text(
                    'All nodes added',
                    style: ScenesTypography.bodyStyle.copyWith(
                      color: ScenesTypography.secondaryColor,
                    ),
                  ),
                ),
              )
            else ...[
              if (validSelectableNodes.isNotEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    setState(() {
                      if (isAllSelected) {
                        _selectedUuids.clear();
                      } else {
                        _selectedUuids.addAll(validSelectableNodes.map((n) => n.uuid as String));
                      }
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    child: Row(
                      children: [
                        IgnorePointer(
                          child: Checkbox(
                            value: isAllSelected,
                            activeColor: AppColors.actionOrange,
                            checkColor: Colors.white,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                            side: BorderSide(
                              color: AppColors.mediumGray.withValues(alpha: 0.60),
                              width: 1.5,
                            ),
                            onChanged: (_) {},
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Text(
                          'Select all',
                          style: ScenesTypography.bodyStyle,
                        ),
                      ],
                    ),
                  ),
                ),
              const Divider(height: 1, color: Color(0xFFEFE8DE)),
              const SizedBox(height: AppTheme.spaceSM),

              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: widget.availableNodes.length,
                  separatorBuilder: (context, index) => const Divider(height: 1, color: Color(0xFFEFE8DE)),
                  itemBuilder: (context, index) {
                    final node = widget.availableNodes[index];
                    final nodeUuid = node.uuid as String;
                    final deviceCount = switchableCount(nodeUuid);

                    final isControllable = deviceCount > 0;
                    final isChecked = _selectedUuids.contains(nodeUuid);

                    final displayName = c.getNodeDisplayName(nodeUuid);

                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: isControllable
                          ? () {
                              setState(() {
                                if (isChecked) {
                                  _selectedUuids.remove(nodeUuid);
                                } else {
                                  _selectedUuids.add(nodeUuid);
                                }
                              });
                            }
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                        child: Row(
                          children: [
                            IgnorePointer(
                              child: Checkbox(
                                value: isChecked,
                                activeColor: AppColors.actionOrange,
                                checkColor: Colors.white,
                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                side: BorderSide(
                                  color: AppColors.mediumGray.withValues(alpha: 0.60),
                                  width: 1.5,
                                ),
                                onChanged: isControllable ? (_) {} : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ScenesTypography.bodyStyle.copyWith(
                                      color: isControllable ? ScenesTypography.textColor : ScenesTypography.secondaryColor,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isControllable ? '$deviceCount Device(s)' : '0 devices - disabled',
                                    style: ScenesTypography.captionStyle.copyWith(
                                      color: isControllable ? ScenesTypography.secondaryColor : AppColors.dangerRed,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: AppTheme.spaceLG),

              PressableFeedback(
                pressedScale: _selectedUuids.isNotEmpty ? 0.96 : 1.0,
                borderRadius: BorderRadius.circular(14),
                onTap: _selectedUuids.isNotEmpty
                    ? () {
                        final selectedNodes = widget.availableNodes
                            .where((n) => _selectedUuids.contains(n.uuid as String))
                            .toList();
                        Navigator.pop(context);
                        widget.onAddSelected(selectedNodes);
                      }
                    : null,
                child: Container(
                  width: double.infinity,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _selectedUuids.isNotEmpty
                        ? AppColors.actionOrange
                        : AppColors.actionOrange.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'Add Selected (${_selectedUuids.length})',
                    style: ScenesTypography.labelStyle.copyWith(
                      color: _selectedUuids.isNotEmpty
                          ? AppColors.pureWhite
                          : AppColors.pureWhite.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
