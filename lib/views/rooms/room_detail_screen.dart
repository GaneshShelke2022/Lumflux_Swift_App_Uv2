// room_detail_screen.dart - Lumflux Swift 1.1.0 (V0.6.0): the boards of one room, each with its health
// banner (design 4.8) and its device tiles (4.4).
//
// 1.4.0 (V080_design.md C-80.7 "room view"): THE place that shows every load of a room - reached from Home ("All
// devices of <room>" above the room's board cards; 1.3.0 had no way to this page at all). One section per board,
// headed "<name> · <size>" ("Living left · 4M", the size from the MAP's module bits), with its room link, Identify
// and the board menu; its tiles grouped by module ("Board 1 (master)", "Board 2" ..., "Served by the room link");
// a key-only tile is left out when the room already shows the owner's tile of the same device (the same load twice).
// Room ON / OFF at the bottom switches every board of the room (the owners, never the key-only mirrors) on our
// CommandEngine bulk path. Favorites can be opened too (its boards, no rename / delete, no room link). The content
// is at most 700 px wide on a tablet.
// 1.4.0 review fixes (review_apps_080): the room's line names a board that needs V0.8.0 and promises cross-board
// keys only when every board is linked (L-1), says "set up from an Android phone" on iOS (L-11)
// (RoomLinkSummary); a board's room scenes are shown when they are not on (L-3); its size as its chain reports it
// (L-5).
// 1.5.0 (V090_design.md C-90.9 L-90.2, L-90.3): the card of a KTH says "Key card: ... · Main power: ...", the card of
// a corridor panel its lock (hotel_status.dart HotelRoomLine; asked when the page opens, nothing for other boards);
// a KTH's size is "KTH".
// 1.6.0 (ADIO_V020_design.md C-IO.1): an input node's entry says "AD IO Module" for firmware 0.2.0 (or a KIPL-IO- name);
// the boards' tiles are the 1.6.0 tile buttons in a grid (module_tiles.dart).
// 1.8.0 (GWE_V093_design.md L-93.6): the room's line says "Do not disturb: on - Make my room: off - Laundry: off" (the
// room's service tiles) and a Master tile ("Lights: on / off", DP 0x0205 of the KTH or the first board showing it) sits
// under it; a tap is one press of the master (hotel_status.dart RoomMasterTile).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-3, L-5): the page asks its boards' STATES once when it opens
// (PageStatesRefresh); the Master tile's hold / going texts and its help line (hotel_status.dart).
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 copy merged): reached from Home's room tabs again (a tap on the selected tab,
// a long-press on any tab - their Home has no "All devices of" row); the Master tile is its own TalkBack button, no
// longer inside the summary's MergeSemantics (a double tap on the summary pressed the master, OF-8).

import 'package:flutter/material.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../models/room_model.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import '../boards/add_board_screen.dart';
import '../boards/device_detail_screen.dart';
import '../boards/node_diagnostics_screen.dart';
import '../components/board_on_off_bar.dart';
import '../components/content_width.dart';
import '../components/hotel_status.dart';
import '../components/icon_badge.dart';
import '../components/identify_action.dart';
import '../components/module_tiles.dart';
import '../components/move_board_sheet.dart' show roomDeletedText, showMoveBoardSheet;
import '../components/node_actions.dart';
import '../components/node_health_banner.dart';
import '../input/input_node_screen.dart';

/// The Favorites room (a real room in our model; no room for the room link).
const String _kFavorites = 'room_favorites';

class RoomDetailScreen extends StatelessWidget {
  final RoomModel room;

  const RoomDetailScreen({super.key, required this.room});

  bool get _favorites => room.id == _kFavorites;

  void _confirmDeleteRoom(BuildContext context) async {
    final confirmed = await AppConfirmationDialog.show(
      context,
      title: 'Delete Room',
      // 1.3.0 (G1): the room's boards move to Favorites (they were left in no room and vanished from Home)
      message: 'Are you sure you want to delete "${room.name}"? Its boards move to Favorites.',
      confirmLabel: 'Delete',
      isDangerous: true,
      icon: Icons.delete_outline_rounded,
    );

    if (confirmed == true && context.mounted) {
      final c = context.read<MeshController>();
      final moved = await c.deleteRoom(room.id);
      if (context.mounted) {
        AppToast.show(context, message: roomDeletedText(room.name, moved), variant: AppToastVariant.info);
        Navigator.pop(context); // back to the room list
      }
    }
  }

  void _navigateToAddBoard(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AddBoardScreen(roomId: room.id)),
    );
  }

  Future<void> _renameRoom(BuildContext context, MeshController c, RoomModel currentRoom) async {
    final result = await AppTextInputDialog.show(
      context,
      title: 'Rename Room',
      initialText: currentRoom.name,
      labelText: 'Room name',
      confirmLabel: 'Save',
    );
    if (result != null && result.isNotEmpty) {
      await c.updateRoomName(currentRoom.id, result);
      if (context.mounted) {
        AppToast.show(context, message: 'Room renamed to "$result"', variant: AppToastVariant.success);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final currentRoom = c.rooms.firstWhere((r) => r.id == room.id, orElse: () => room);
    final boards = c.getBoardsForRoom(currentRoom.id);

    final page = Scaffold(
      backgroundColor: AppColors.comfortCream,
      appBar: AppBar(
        backgroundColor: AppColors.comfortCream,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.deepCharcoal),
          onPressed: () => Navigator.pop(context),
          tooltip: 'Back',
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                currentRoom.name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.deepCharcoal),
              ),
            ),
            if (!_favorites)
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.mediumGray),
                onPressed: () => _renameRoom(context, c, currentRoom),
                tooltip: 'Rename Room',
              ),
          ],
        ),
        actions: [
          if (!_favorites)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.dangerRed),
              onPressed: () => _confirmDeleteRoom(context),
              tooltip: 'Delete Room',
            ),
        ],
      ),
      // 1.4.0: Room ON / OFF (no bar when nothing of the room can be switched; then null, as the board page - R2)
      bottomNavigationBar: hasRoomOnOffBar(c, currentRoom.id)
          ? RoomOnOffBar(roomId: currentRoom.id, roomName: currentRoom.name)
          : null,
      body: SafeArea(
        child: boards.isEmpty ? _buildEmptyState(context) : _buildPopulatedState(context, c, currentRoom, boards),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _navigateToAddBoard(context),
        backgroundColor: AppColors.actionOrange,
        tooltip: 'Add a board to this room',
        child: const Icon(Icons.add, color: AppColors.pureWhite, size: 28),
      ),
    );
    // 1.9.0 (L-3): the room's boards' STATES once when the page opens
    return PageStatesRefresh(nodeUuids: [for (final b in boards) b.uuid], child: page);
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceXXL),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIconBadge(icon: Icons.router_outlined, size: 56, iconSize: 28, isActive: true),
            const SizedBox(height: AppTheme.spaceLG),
            const Text(
              'No boards in this room yet',
              style: TextStyle(fontSize: 16, color: AppColors.deepCharcoal, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'Add a BLE Mesh board to control lights and appliances.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.mediumGray),
            ),
            const SizedBox(height: AppTheme.spaceXXL),
            ElevatedButton.icon(
              onPressed: () => _navigateToAddBoard(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Board', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.actionOrange,
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPopulatedState(
      BuildContext context, MeshController c, RoomModel currentRoom, List<ProvisionedMeshNode> boards) {
    // every tile of the room: a board leaves out a key-only tile whose owner another board of the room shows
    final roomTiles = [for (final b in boards) ...c.lampsOfNode(b.uuid)];
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        key: const ValueKey('room-view-list'),
        padding: EdgeInsets.fromLTRB(
          contentSidePadding(constraints.maxWidth, side: AppTheme.spaceLG),
          AppTheme.spaceLG,
          contentSidePadding(constraints.maxWidth, side: AppTheme.spaceLG),
          96, // the add button floats over the end
        ),
        children: [
          _RoomSummary(room: currentRoom, boards: boards, roomTiles: roomTiles),
          const SizedBox(height: AppTheme.spaceMD),
          for (final node in boards) _buildBoardSection(context, c, node, roomTiles),
        ],
      ),
    );
  }

  Widget _buildBoardSection(BuildContext context, MeshController c, ProvisionedMeshNode node, List<LampElement> roomTiles) {
    final nodeLamps = c.lampsOfNode(node.uuid);
    final displayName = c.getNodeDisplayName(node.uuid);
    final isActive = c.isNodeActive(node.uuid);
    final status = c.nodeStatusOf(node.uuid);
    final banner = c.bannerOf(node.uuid);
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    final kipl = c.isKiplBoard(node.uuid);
    final size = c.boardSizeOf(node.uuid);
    final link = kipl ? c.roomLinkStatusOf(node.uuid) : null;
    final scenes = link?.scenes;
    final shown = roomViewTiles(nodeLamps, roomTiles);
    final hidden = nodeLamps.length - shown.length;
    final title = size == null ? displayName : '$displayName · $size';

    return Card(
      key: ValueKey('room-board-${node.uuid}'),
      color: AppColors.pureWhite,
      margin: const EdgeInsets.only(bottom: AppTheme.spaceMD),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIconBadge(icon: Icons.router_outlined, isActive: isActive, size: 44, iconSize: 22),
                const SizedBox(width: AppTheme.spaceMD),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => DeviceDetailScreen(node: node))),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            title,
                            key: ValueKey('room-board-title-${node.uuid}'),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 2,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.deepCharcoal),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          status,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isActive ? AppColors.actionOrange : AppColors.mediumGray,
                          ),
                        ),
                        if (link?.text != null)
                          Text(
                            link!.text!,
                            key: ValueKey('room-board-link-${node.uuid}'),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: link.isOn
                                  ? AppColors.successGreen
                                  : (link.phase == RoomLinkPhase.failed ? AppColors.dangerRed : AppColors.mediumGray),
                            ),
                          ),
                        // review L-3: room scenes only when they are not on (a recall to the room misses this board)
                        if (scenes != null && !scenes.isOn)
                          Text(
                            scenes.text,
                            key: ValueKey('room-board-scenes-${node.uuid}'),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scenes.phase == RoomScenesPhase.refused
                                  ? AppColors.warningOrange
                                  : AppColors.mediumGray,
                            ),
                          ),
                        // 1.5.0 (L-90.2, L-90.3): a KTH's key card and main power, a corridor panel's lock
                        if (kipl) HotelRoomLine(nodeUuid: node.uuid),
                      ],
                    ),
                  ),
                ),
                if (kipl) IdentifyButton(nodeUuid: node.uuid),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: AppColors.deepCharcoal, size: 24),
                  tooltip: 'Board actions',
                  onSelected: (value) async {
                    switch (value) {
                      case 'open':
                        await Navigator.push(
                            context, MaterialPageRoute(builder: (_) => DeviceDetailScreen(node: node)));
                      case 'move':
                        await showMoveBoardSheet(context, c, node.uuid);
                      case 'diagnostics':
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => NodeDiagnosticsScreen(nodeUuid: node.uuid)),
                        );
                      case 'readd':
                        await reAddNode(context, c, node.uuid);
                      case 'reset':
                        await confirmAndRemoveNode(context, c, node.uuid);
                      case 'delete':
                        await handleDeleteNode(context, c, node.uuid);
                    }
                  },
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(
                      value: 'open',
                      child: Row(children: [
                        Icon(Icons.open_in_new_rounded, size: 18, color: AppColors.deepCharcoal),
                        SizedBox(width: 8),
                        Text('Open board page'),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'move',
                      child: Row(children: [
                        Icon(Icons.drive_file_move_outline, size: 18, color: AppColors.deepCharcoal),
                        SizedBox(width: 8),
                        Text('Move to room'),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'diagnostics',
                      child: Row(children: [
                        Icon(Icons.analytics_outlined, size: 18, color: AppColors.deepCharcoal),
                        SizedBox(width: 8),
                        Text('Diagnostics'),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'readd',
                      child: Row(children: [
                        Icon(Icons.sync_rounded, size: 18, color: AppColors.actionOrange),
                        SizedBox(width: 8),
                        Text('Re-add board'),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'reset',
                      child: Row(children: [
                        Icon(Icons.restart_alt, size: 18, color: AppColors.dangerRed),
                        SizedBox(width: 8),
                        Text('Reset Node'),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(children: [
                        Icon(Icons.delete_outline, size: 18, color: AppColors.dangerRed),
                        SizedBox(width: 8),
                        Text('Delete Node'),
                      ]),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 20, color: Color(0xFFEFE8DE)),
            if (banner != null)
              NodeHealthBanner(
                banner: banner,
                busy: c.isProvisioning,
                onAction: () => runBannerAction(context, c, node.uuid, banner.action),
              ),
            if (c.isInputNode(node.uuid))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.sensors, color: AppColors.actionOrange),
                // 1.6.0 (C-IO.1): "AD IO Module" from firmware 0.2.0 (or its KIPL-IO- name), else as before
                title: Text(c.inputNodeKindName(node.uuid), style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(inputNodeEntryText(c.isAdioModule(node.uuid))),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => InputNodeScreen(nodeUuid: node.uuid))),
              )
            else if (nodeLamps.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No controllable elements yet - they appear once the board is set up.',
                  style: TextStyle(fontStyle: FontStyle.italic, fontSize: 13, color: AppColors.mediumGray),
                ),
              )
            else ...[
              ModuleTileGroups(nodeUuid: node.uuid, tiles: shown, enabled: linkUp, identify: kipl),
              if (hidden > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    hidden == 1
                        ? '1 key of this board switches a device shown above with its owner board.'
                        : '$hidden keys of this board switch devices shown above with their owner boards.',
                    key: ValueKey('room-board-hidden-${node.uuid}'),
                    style: const TextStyle(fontSize: 11.5, color: AppColors.mediumGray),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The room's line above its boards: how many boards and devices, and (a real room) its room link.
class _RoomSummary extends StatelessWidget {
  const _RoomSummary({required this.room, required this.boards, required this.roomTiles});

  final RoomModel room;
  final List<ProvisionedMeshNode> boards;
  final List<LampElement> roomTiles;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final devices = [
      for (final b in boards) ...roomViewTiles(c.lampsOfNode(b.uuid), roomTiles),
    ].length;
    // review L-1 / L-11: RoomLinkSummary names the boards that need V0.8.0 and promises keys across the boards only
    // when every board is linked; on iOS it says the link is made from an Android phone
    final summary = c.roomLinkSummaryOf(room.id);
    final linkText = summary.text;
    final services = c.roomServicesText(room.id);
    // 1.10.0 (OF-8): the summary lines are one TalkBack node; the room Master is its own button below them - inside the
    // MergeSemantics a double tap on the summary pressed the master (every light of the room toggled)
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${boards.length} ${boards.length == 1 ? 'board' : 'boards'} · $devices ${devices == 1 ? 'device' : 'devices'}',
                key: const ValueKey('room-summary'),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.deepCharcoal),
              ),
              if (linkText != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    linkText,
                    key: const ValueKey('room-summary-link'),
                    style: TextStyle(fontSize: 12, color: summary.allOn ? AppColors.successGreen : AppColors.mediumGray),
                  ),
                ),
              // 1.8.0 (L-93.6): the room's services and its master
              if (services != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    services,
                    key: const ValueKey('room-summary-services'),
                    style: const TextStyle(fontSize: 12, color: AppColors.mediumGray),
                  ),
                ),
            ],
          ),
        ),
        if (room.id != _kFavorites) RoomMasterTile(roomId: room.id),
      ],
    );
  }
}
