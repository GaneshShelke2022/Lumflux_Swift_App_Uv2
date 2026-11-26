// move_board_sheet.dart - Lumflux Swift 1.3.0 (P4): move a board to another room.
//
// From Keetronics' 17-Oct delivery (inventory H14: long-press a board card, "Move", "Move to Room"), rebuilt on
// our room model: Favorites is a real room in ours, so it is listed like any other room and the move is our
// MeshController.assignBoardToRoom, unchanged (their Favorites row relied on their new "no room" rule, M1/M2).
// Improved on the way in:
//   - one sheet: the board's name and room, then "Move to room" with every room except the board's own (theirs
//     needed a second sheet);
//   - also on the board page's menu (a long-press is hard to find);
//   - the toast "Moved to <room>" has Undo, which moves the board back;
//   - only the room changes: the board's name, its tile labels (kept per board UUID), and its phone-scene and
//     mesh-scene entries (kept per board UUID) stay as they are.
// 1.4.0 (V080_design.md C-80.2, C-80.7): "Identify" on top for a KIPL board (its status LED blinks for 6 s - which
// board of the room is this?), and the board's room link under its room. A move takes the room link with it (the
// old room's group leaves the board, the new room's comes: MeshController.assignBoardToRoom).

import 'package:flutter/material.dart';

import '../../controllers/mesh_controller.dart';
import '../../models/room_model.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';
import 'identify_action.dart';

/// What the sheet's Identify row returns (a room id never looks like it).
const String _kIdentifyChoice = '\u0000identify';

/// Optional typography configuration for [showMoveBoardSheet].
class MoveBoardSheetStyles {
  final TextStyle titleStyle;
  final TextStyle subtitleStyle;
  final TextStyle secondaryStyle;
  final TextStyle captionStyle;
  final TextStyle bodyStyle;
  final TextStyle labelStyle;

  const MoveBoardSheetStyles({
    required this.titleStyle,
    required this.subtitleStyle,
    required this.secondaryStyle,
    required this.captionStyle,
    required this.bodyStyle,
    required this.labelStyle,
  });
}

/// Shows the rooms board [nodeUuid] can move to and moves it to the one chosen. 1.4.0: Identify above them.
Future<void> showMoveBoardSheet(
  BuildContext context,
  MeshController c,
  String nodeUuid, {
  ThemeData? theme,
  MoveBoardSheetStyles? styles,
}) async {
  final from = c.getRoomForBoard(nodeUuid);
  final targets = [
    for (final room in c.rooms)
      if (room.id != from?.id) room,
  ];
  final kipl = c.isKiplBoard(nodeUuid);
  final roomId = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppColors.pureWhite,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) {
      final sheet = _MoveBoardSheet(
        boardName: c.getNodeDisplayName(nodeUuid),
        fromName: from?.name,
        targets: targets,
        boardCount: (room) => c.getBoardCountForRoom(room.id),
        canIdentify: kipl,
        identifyEnabled: c.proxyState == ProxyConnectionState.connected,
        roomLink: kipl ? c.roomLinkStatusOf(nodeUuid).text : null,
        styles: styles,
      );
      return theme != null ? Theme(data: theme, child: sheet) : sheet;
    },
  );
  if (roomId == null || !context.mounted) return;
  if (roomId == _kIdentifyChoice) {
    await runIdentify(context, c, nodeUuid);
    return;
  }
  await moveBoardToRoom(
    context,
    c,
    nodeUuid,
    roomId,
    messageStyle: styles?.secondaryStyle,
    actionStyle: styles?.labelStyle,
  );
}

/// Moves board [nodeUuid] to room [roomId] (assignBoardToRoom) and offers Undo, which moves it back.
/// [context] must outlive the move: a page's context, not a list item's (R3 - Home passes its State's context;
/// a card's grid item is gone when Home redraws during the Hive writes, and the toast with it).
Future<void> moveBoardToRoom(
  BuildContext context,
  MeshController c,
  String nodeUuid,
  String roomId, {
  TextStyle? messageStyle,
  TextStyle? actionStyle,
}) async {
  final from = c.getRoomForBoard(nodeUuid)?.id;
  await c.assignBoardToRoom(nodeUuid, roomId);
  if (!context.mounted) return;
  final to = c.getRoomForBoard(nodeUuid);
  AppToast.show(
    context,
    message: 'Moved to ${to?.name ?? 'Favorites'}',
    variant: AppToastVariant.success,
    duration: const Duration(seconds: 5),
    // a board that was in no room (a room deleted by an older version) has nothing to go back to
    actionLabel: from == null ? null : 'Undo',
    onAction: from == null ? null : () => c.assignBoardToRoom(nodeUuid, from),
  );
}

class _MoveBoardSheet extends StatelessWidget {
  const _MoveBoardSheet({
    required this.boardName,
    required this.fromName,
    required this.targets,
    required this.boardCount,
    this.canIdentify = false,
    this.identifyEnabled = false,
    this.roomLink,
    this.styles,
  });

  final String boardName;
  final String? fromName;
  final List<RoomModel> targets;
  final int Function(RoomModel room) boardCount;

  /// 1.4.0: a KIPL board - the Identify row is shown (enabled while connected).
  final bool canIdentify;
  final bool identifyEnabled;

  /// 1.4.0: "Room link: on (group 0xC001)" ..., null for a board without one.
  final String? roomLink;

  final MoveBoardSheetStyles? styles;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    boardName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: styles?.subtitleStyle ?? const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.deepCharcoal),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    fromName == null ? 'In no room' : 'In $fromName',
                    style: styles?.secondaryStyle ?? const TextStyle(fontSize: 13, color: AppColors.mediumGray),
                  ),
                  if (roomLink != null)
                    Text(roomLink!, style: styles?.captionStyle ?? const TextStyle(fontSize: 12, color: AppColors.mediumGray)),
                  if (canIdentify)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ListTile(
                        key: const ValueKey('board-identify'),
                        contentPadding: EdgeInsets.zero,
                        enabled: identifyEnabled,
                        leading: const Icon(Icons.wb_twilight_rounded, color: AppColors.actionOrange),
                        title: Text('Identify', style: styles?.labelStyle ?? const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          identifyEnabled
                              ? 'Its status LED blinks fast for 6 s (every module of the chain)'
                              : 'Not connected to a panel yet',
                          style: styles?.captionStyle,
                        ),
                        onTap: () => Navigator.pop(context, _kIdentifyChoice),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Semantics(
                    header: true,
                    child: Text(
                      'Move to room',
                      style: styles?.subtitleStyle ?? const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.deepCharcoal),
                    ),
                  ),
                ],
              ),
            ),
            if (targets.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Text(
                  'There is no other room yet. Create one in Room Management (the arrow next to the room tabs).',
                  style: styles?.secondaryStyle ?? const TextStyle(fontSize: 13, color: AppColors.mediumGray),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    for (final room in targets)
                      ListTile(
                        key: ValueKey('move-to-${room.id}'),
                        leading: Icon(
                          room.id == 'room_favorites' ? Icons.star_outline_rounded : Icons.meeting_room_outlined,
                          color: AppColors.actionOrange,
                        ),
                        title: Text(room.name, style: styles?.bodyStyle ?? const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(_boards(boardCount(room)), style: styles?.captionStyle),
                        onTap: () => Navigator.pop(context, room.id),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _boards(int n) => n == 1 ? '1 board' : '$n boards';
}

/// The toast after a room was deleted (G1: its boards moved to Favorites).
String roomDeletedText(String roomName, int boardsMoved) => boardsMoved == 0
    ? 'Room "$roomName" deleted'
    : 'Room "$roomName" deleted - ${boardsMoved == 1 ? 'its board is' : 'its $boardsMoved boards are'} now in Favorites';
