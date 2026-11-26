// module_tiles.dart - Lumflux Swift 1.4.0 (19-Oct-2026): one board's tiles grouped by the module of its chain
// (V080_design.md C-80.4, C-80.7) - on the board page and on the room page.
//
// A 4M / 6M / 8M master is one mesh node: its devices came as one flat list "Lamp 1..16". A V0.8.0 MAP says which
// module holds each device's relay, so the tiles are shown under "Board 1 (master)", "Board 2" ... with an Identify
// button per module (its status LED blinks: which board of the chain is this?), and the key-only devices - a key of
// this master that switches another master's load - under "Served by the room link", each with a link badge; the
// scenes and services (no relay on any master: a service is room-wide, a scene is this board's own - 1.4.0 review
// fix L-6) under "Scenes and services".
// A board without the module bits (firmware 0.7.0 and older) is shown exactly as before: one list, no headings.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import 'device_tile.dart';
import 'identify_action.dart';
import 'node_actions.dart';

/// The link badge of a key-only device (C-80.4 module 7).
class RoomLinkBadge extends StatelessWidget {
  const RoomLinkBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'served by the room link',
      child: const ExcludeSemantics(
        child: Icon(Icons.link_rounded, key: ValueKey('room-link-badge'), size: 16, color: AppColors.infoBlue),
      ),
    );
  }
}

/// The tiles of board [nodeUuid], grouped by module.
class ModuleTileGroups extends StatelessWidget {
  const ModuleTileGroups({
    super.key,
    required this.nodeUuid,
    required this.tiles,
    required this.enabled,
    this.identify = true,
    this.headerStyle,
  });

  final String nodeUuid;

  /// Optional style for the module group header label.
  final TextStyle? headerStyle;

  /// The tiles to show (the board's; the room page leaves out the key-only duplicates).
  final List<LampElement> tiles;

  /// False while there is no proxy link: the controls are shown, disabled.
  final bool enabled;

  /// Identify buttons on the module headings (KIPL boards).
  final bool identify;

  Widget _tile(BuildContext context, LampElement lamp) {
    final c = context.read<MeshController>();
    return DeviceTile(
      key: ValueKey('device-tile-${lamp.elementAddress}'),
      lamp: lamp,
      enabled: enabled,
      badge: lamp.keyOnly ? const RoomLinkBadge() : null,
      onToggle: (v) => toggleLamp(context, c, lamp, v),
      onValue: (v) => setLampValue(context, c, lamp, v),
      onRename: () => renameLamp(context, c, lamp),
    );
  }

  List<Widget> _list(BuildContext context, List<LampElement> list) => [
        for (var i = 0; i < list.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: Color(0xFFEFE8DE)),
          _tile(context, list[i]),
        ],
      ];

  @override
  Widget build(BuildContext context) {
    final groups = groupTilesByModule(tiles);
    // no module bits: the flat list of 1.3.0
    if (groups.length == 1 && groups.first.module == null) {
      return Column(children: _list(context, groups.first.tiles));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var g = 0; g < groups.length; g++) ...[
          if (g > 0) const SizedBox(height: AppTheme.spaceSM),
          _header(context, groups[g]),
          ..._list(context, groups[g].tiles),
        ],
      ],
    );
  }

  Widget _header(BuildContext context, TileModuleGroup group) {
    final position = group.chainPosition;
    final count = group.tiles.length;
    return Container(
      key: ValueKey('module-group-$nodeUuid-${group.module}'),
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEFE8DE)))),
      child: Row(
        children: [
          Icon(
              group.keyOnly
                  ? Icons.link_rounded
                  : (group.module == kTileGroupScenesServices
                      ? Icons.auto_awesome_outlined
                      : Icons.developer_board_outlined),
              size: 18,
              color: group.keyOnly ? AppColors.infoBlue : AppColors.mediumGray),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                '${group.title} · $count ${count == 1 ? 'device' : 'devices'}',
                style: headerStyle ??
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.deepCharcoal),
              ),
            ),
          ),
          if (identify && position != null)
            IdentifyButton(
              nodeUuid: nodeUuid,
              module: position,
              size: 20,
              label: 'Identify ${group.title.toLowerCase()} of ${context.read<MeshController>().getNodeDisplayName(nodeUuid)}',
            ),
        ],
      ),
    );
  }
}
