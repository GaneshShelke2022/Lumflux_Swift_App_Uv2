// hotel_status.dart - Lumflux Swift 1.5.0 (19-Oct-2026): the hotel boards on the board page and on the room page
// (V090_design.md C-90.9 L-90.2, L-90.3).
//
//   KTH        "Key card: in / no card / refused" and "Main power: on / off" (DP 0xA401, the occupancy DP 0x0301) - report
//              only: no control is offered.
//   corridor   "Corridor lock: locked to the room's KTH / free" (DP 0xA501) and, while locked, "Release lock": a
//              confirmation, then DP SET 0xA501 = 0 (MeshController.releaseCorridorLock - never 1); a toast says how it
//              ended, and the page follows the board's answer.
// The boards' pages ask the board's hotel DPs when they are first built with a link, and once more after each reconnect
// (MeshController.mayReadHotel / readHotelStates: only boards whose MAP says 0.9.0 or later, only what is not known
// yet - a "not shown" answer is kept per board), and follow every DP STATUS the board publishes. The board's card on
// the room page has one line ([HotelRoomLine]).
//
// 1.7.0 (24-Oct-2026): Keetronics' V2 look has its own KTH and corridor pages (kth_corridor_node_views.dart); the 1.5.0
// card is gone and this file gives those pages the board's real data instead of V2's guesses from names and lamps:
// [HotelReadScope] (the reads, around every KIPL board page - a corridor panel is known only once 0xA501 answered),
// [hotelKeyCardTile] / [hotelMainPowerTile] / [hotelLockTile] (the status tiles' texts) and [releaseCorridorLockFlow].
// 1.8.0 (GWE_V093_design.md L-93.6): the main power in the door wait (occupancy 2: "On", "Door - waiting for a card";
// the room line "Main power: on (door - waiting for a card)"), the Master tile ([hotelMasterTile], [pressMasterFlow]).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md S-3, L-3, L-5): the Master tile reads DP 0x0205 bit 0 ("Lights:
// on / off") and bit 1 ("Master: holding the room off" - the master key's LED is green); a press shows "Lights: going
// off..." / "Lights: going on..." and stays disabled until the lights follow or 3 s pass (MeshController.masterGoingOf);
// the room page's master line explains the toggle ([kMasterHelpText]); [PageStatesRefresh] - the STATES GET of a page
// that opens.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/kipl_contract.dart'
    show kCorridorFree, kCorridorLocked, kKeyCardIn, kKeyCardNone, kKeyCardRefused, kOccupancyDoorWait;
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import 'icon_badge.dart';

/// Asks board [nodeUuid]'s hotel DPs once when a link is up (the first build, or later when the link or the board's MAP
/// comes), and once more after each reconnect (MeshController.hotel.linkEpoch) - never twice for one connect, whatever
/// the answer was: no request storm from redraws. A state kept for another board (the same place in a rebuilt tree)
/// starts again for it.
mixin _HotelReads<T extends StatefulWidget> on State<T> {
  int _readEpoch = -1;
  String? _readNode;

  String get nodeUuid;

  void readIfNeeded(MeshController c) {
    final uuid = nodeUuid;
    if (_readNode != uuid) {
      _readNode = uuid;
      _readEpoch = -1;
    }
    final epoch = c.hotel.linkEpoch;
    if (epoch == _readEpoch) return;
    // 1.8.0 (L-93.6): and the master lights DP 0x0205 of a board whose MAP says 0.9.3
    final hotel = c.mayReadHotel(uuid);
    final master = c.mayReadMaster(uuid);
    if (!hotel && !master) return;
    _readEpoch = epoch;
    // after this frame: the read tells the controller's listeners when it starts
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted && hotel) await c.readHotelStates(uuid);
      if (mounted && master) await c.readMasterLights(uuid);
    });
  }
}

/// 1.7.0: the hotel reads of a board page ([_HotelReads]) around whichever page the board gets - the 2M page, the
/// KTH page or the corridor page. Kept at the root of DeviceDetailScreen, so a board that turns out to be a corridor
/// panel (its 0xA501 answer) changes page without a second read.
class HotelReadScope extends StatefulWidget {
  const HotelReadScope({super.key, required this.nodeUuid, required this.child});

  final String nodeUuid;
  final Widget child;

  @override
  State<HotelReadScope> createState() => _HotelReadScopeState();
}

class _HotelReadScopeState extends State<HotelReadScope> with _HotelReads {
  @override
  String get nodeUuid => widget.nodeUuid;

  @override
  Widget build(BuildContext context) {
    readIfNeeded(context.watch<MeshController>());
    return widget.child;
  }
}

/// 1.7.0: what one status tile of V2's KTH / corridor page shows.
class HotelTileState {
  const HotelTileState(this.value, this.caption, {this.active = false, this.warning = false});

  final String value;
  final String caption;
  final bool active;
  final bool warning;

  @override
  String toString() => 'HotelTileState($value / $caption${active ? ', active' : ''}${warning ? ', warning' : ''})';
}

/// The tile of a DP that has no value yet: why not.
HotelTileState _notKnownTile(HotelBoardView view, HotelDp dp, {required bool online}) {
  if (view.needsFirmware) return const HotelTileState('needs panel firmware V0.9.0', 'Firmware update required', warning: true);
  if (dp.exposed == false) return const HotelTileState('Not reported', 'This board does not show it');
  if (view.reading) return const HotelTileState('Reading...', 'Asking the board');
  if (dp.noAnswer) return const HotelTileState('No answer', 'The board did not answer', warning: true);
  if (!online) return const HotelTileState('Unknown', 'Node offline');
  return const HotelTileState('Not read yet', 'Waiting for status');
}

/// L-90.2: the key card (DP 0xA401 = 1 in / 0 no card / 2 refused) - only what the KTH reported, never a guess.
HotelTileState hotelKeyCardTile(HotelBoardView view, {required bool online}) {
  final dp = view.keyCard;
  if (dp.exposed != true || view.needsFirmware) return _notKnownTile(view, dp, online: online);
  final caption = online ? 'Reported by KTH' : 'Last report - node offline';
  switch (dp.value) {
    case kKeyCardIn:
      return HotelTileState('Card in', caption, active: online);
    case kKeyCardNone:
      return HotelTileState('No card', caption);
    case kKeyCardRefused:
      return HotelTileState('Refused', caption, warning: true);
    default:
      return HotelTileState('Unknown (${dp.value})', caption, warning: true);
  }
}

/// L-90.2: the main power = the room's occupancy (DP 0x0301). When the card leaves it reads "Off" at once, while the
/// KTH keeps the relay on for the card-out delay (the page's note says so).
HotelTileState hotelMainPowerTile(HotelBoardView view, {required bool online}) {
  final dp = view.mainPower;
  if (dp.exposed != true || view.needsFirmware) return _notKnownTile(view, dp, online: online);
  final on = dp.value != 0;
  if (!online) return HotelTileState(on ? 'On' : 'Off', 'Last report - node offline');
  // 1.8.0 (C-93.6): occupancy 2 = the door wait
  if (dp.value == kOccupancyDoorWait) return const HotelTileState('On', 'Door - waiting for a card', active: true);
  return HotelTileState(on ? 'On' : 'Off', on ? 'Room occupied' : 'Room unoccupied', active: on);
}

/// 1.8.0 (L-93.6): the Master tile - "Lights: on" / "Lights: off" (DP 0x0205 STATUS of [dp]) and what a tap does.
/// 1.9.0 (S-3.8, L-5): the lights are bit 0; bit 1 = the room is held off by the master ("Master: holding the room off -
/// tap: every light on"); [going] - a press waits for its lights (true: going on, false: going off), the tile is
/// disabled meanwhile.
HotelTileState hotelMasterTile(HotelDp dp, {required bool online, bool pressing = false, bool? going}) {
  if (going != null) return HotelTileState(masterGoingText(going), 'Master pressed - the lights follow', active: going);
  if (pressing) return HotelTileState(masterLightsText(dp), 'Sending the press...', active: masterLit(dp));
  if (dp.exposed == false) return const HotelTileState('Not reported', 'This board has no master key');
  if (dp.exposed != true) {
    if (dp.noAnswer) return const HotelTileState('No answer', 'The board did not answer', warning: true);
    return HotelTileState('Lights: not known', online ? 'Waiting for status' : 'Node offline');
  }
  final lit = masterLit(dp);
  if (masterHeld(dp)) return HotelTileState(masterLightsText(dp), '$kMasterHeldText - tap: every light on', active: lit);
  return HotelTileState(masterLightsText(dp), lit ? 'Tap: every light off' : 'Tap: every light on', active: lit);
}

/// 1.8.0 (L-93.6): a tap on the Master tile - one press (DP SET 0x0205 = 1) of board [roomOrBoardUuid], or ([room])
/// of the master board of that room; the toast says how it ended (refused while the room's KTH reports it vacant).
Future<void> pressMasterFlow(BuildContext context, MeshController c, String roomOrBoardUuid, {bool room = false}) async {
  final result = await (room ? c.pressRoomMaster(roomOrBoardUuid) : c.pressBoardMaster(roomOrBoardUuid));
  if (!context.mounted || result == null) return;
  AppToast.show(context, message: result.$1, variant: result.$2 ? AppToastVariant.info : AppToastVariant.warning);
}

/// L-90.3: the corridor lock (DP 0xA501 = 1 locked to the room's KTH / 0 free).
HotelTileState hotelLockTile(HotelBoardView view, {required bool online}) {
  final dp = view.lock;
  if (dp.exposed != true) return _notKnownTile(view, dp, online: online);
  final suffix = online ? '' : ' (last report)';
  switch (dp.value) {
    case kCorridorLocked:
      return HotelTileState('Locked', 'To the room\'s KTH$suffix', active: online, warning: false);
    case kCorridorFree:
      return HotelTileState('Free', 'Its own keys work$suffix');
    default:
      return HotelTileState('Unknown (${dp.value})', 'Corridor lock$suffix', warning: true);
  }
}

/// L-90.3: the confirmation, then the release of board [nodeUuid]'s corridor lock; the toast says how it ended. The
/// styles are the calling page's (V2 look).
Future<void> releaseCorridorLockFlow(
  BuildContext context,
  MeshController c,
  String nodeUuid, {
  TextStyle? titleStyle,
  TextStyle? messageStyle,
  TextStyle? confirmStyle,
  TextStyle? cancelStyle,
}) async {
  final name = c.getNodeDisplayName(nodeUuid);
  final confirmed = await AppConfirmationDialog.show(
    context,
    title: 'Release the corridor lock?',
    message: kCorridorReleaseConfirmText,
    confirmLabel: 'Release',
    icon: Icons.lock_open_rounded,
    titleStyle: titleStyle,
    messageStyle: messageStyle,
    confirmStyle: confirmStyle,
    cancelStyle: cancelStyle,
  );
  if (confirmed != true || !context.mounted) return;
  final result = await c.releaseCorridorLock(nodeUuid);
  if (!context.mounted) return;
  AppToast.show(
    context,
    message: corridorReleaseText(result, name),
    variant: result.released ? AppToastVariant.success : AppToastVariant.error,
  );
}

/// 1.8.0 (L-93.6): the room page's Master tile - "Lights: on / off" of the room's master board (its KTH, else the first
/// board that shows DP 0x0205); a tap is one press there. Asked when the page opens and after each reconnect; nothing
/// at all while no board of the room has firmware 0.9.3.
class RoomMasterTile extends StatefulWidget {
  const RoomMasterTile({super.key, required this.roomId});

  final String roomId;

  @override
  State<RoomMasterTile> createState() => _RoomMasterTileState();
}

class _RoomMasterTileState extends State<RoomMasterTile> {
  int _readEpoch = -1;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    if (!c.roomHasMasterLights(widget.roomId)) return const SizedBox.shrink();
    final epoch = c.hotel.linkEpoch;
    if (epoch != _readEpoch && c.proxyState == ProxyConnectionState.connected) {
      _readEpoch = epoch;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(c.readRoomMaster(widget.roomId));
      });
    }
    final board = c.masterBoardOfRoom(widget.roomId);
    final pressing = board != null && c.isMasterPressing(board);
    final tile = board == null
        ? const HotelTileState('Lights: not known', 'Asking the boards')
        : hotelMasterTile(c.masterLightsOf(board),
            online: c.isNodeActive(board), pressing: pressing, going: c.masterGoingOf(board));
    return ListTile(
      key: const ValueKey('room-master-tile'),
      contentPadding: EdgeInsets.zero,
      leading: AppIconBadge(icon: Icons.lightbulb_outline, isActive: tile.active, size: 44, iconSize: 22),
      title: const Text('Master',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.deepCharcoal)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${tile.value} · ${tile.caption}',
            key: const ValueKey('room-master-text'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color:
                  tile.warning ? AppColors.warningOrange : (tile.active ? AppColors.actionOrange : AppColors.mediumGray),
            ),
          ),
          // 1.9.0 (S-3, L-5): what the master does - toggle all, green = held off, any other key releases it
          const Text(
            kMasterHelpText,
            key: ValueKey('room-master-help'),
            style: TextStyle(fontSize: 11.5, color: AppColors.mediumGray),
          ),
        ],
      ),
      onTap: pressing ? null : () => pressMasterFlow(context, c, widget.roomId, room: true),
    );
  }
}

/// 1.9.0 (L-3): the STATES GET of a page that opens - [nodeUuids] (the board of a board page, every board of a room
/// page) are asked once when the page is first built with a link (MeshController.refreshStatesOnOpen: at most one per
/// board in 10 s), so a status publication that did not reach the phone is healed when the user looks.
class PageStatesRefresh extends StatefulWidget {
  const PageStatesRefresh({super.key, required this.nodeUuids, required this.child});

  final List<String> nodeUuids;
  final Widget child;

  @override
  State<PageStatesRefresh> createState() => _PageStatesRefreshState();
}

class _PageStatesRefreshState extends State<PageStatesRefresh> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.read<MeshController>().refreshStatesOnOpen(widget.nodeUuids));
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Color _keyCardColor(HotelBoardView view) {
  if (view.keyCard.exposed != true) return AppColors.mediumGray;
  if (view.keyCard.value == kKeyCardIn) return AppColors.successGreen;
  if (view.keyCard.value == kKeyCardRefused) return AppColors.dangerRed;
  return AppColors.mediumGray;
}

Color _lockColor(HotelBoardView view) => view.locked ? AppColors.warningOrange : AppColors.successGreen;

/// The line of a KTH or a corridor panel on its card of the room page ("Key card: in · Main power: on", "Corridor
/// lock: free"); nothing for any other board.
class HotelRoomLine extends StatefulWidget {
  const HotelRoomLine({super.key, required this.nodeUuid});

  final String nodeUuid;

  @override
  State<HotelRoomLine> createState() => _HotelRoomLineState();
}

class _HotelRoomLineState extends State<HotelRoomLine> with _HotelReads {
  @override
  String get nodeUuid => widget.nodeUuid;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    readIfNeeded(c);
    final view = c.hotelViewOf(widget.nodeUuid);
    if (!view.isHotel) return const SizedBox.shrink();
    final text = view.isKth ? '${view.keyCardText} · ${view.mainPowerText}' : view.lockText!;
    final color = view.isKth ? _keyCardColor(view) : _lockColor(view);
    return Text(
      text,
      key: ValueKey('room-board-hotel-${widget.nodeUuid}'),
      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color),
    );
  }
}
