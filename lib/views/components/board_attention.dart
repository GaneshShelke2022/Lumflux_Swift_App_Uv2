// board_attention.dart - Lumflux Swift 1.7.0 (24-Oct-2026): what a board page must say when something needs the
// user - in Keetronics' V2 look, which dropped the 1.4.0 lines of the board card (V2 review finding: "Retry" of the
// room link had no caller left, the chain's missing module was never shown).
//
// Shown only when there is something to do or to know - nothing at all for a board whose room link is on and whose
// chain is complete, so the page looks exactly as V2 draws it:
//   - review fix L-5 (1.4.0): the chain reported fewer modules than the board's program has relays on;
//   - the room link when it is not on - pending, setting up, failed, needs firmware V0.8.0, set up from an Android
//     phone - or on while the room scenes are not (review L-3), with Retry where a retry can help (1.4.0
//     MeshController.retryRoomLink: one Overwrite of the vendor model, one Add to the Scene Server).
// Keys as in 1.4.0: board-size-missing, board-room-link, board-room-link-retry, board-room-scenes.
// 1.8.0 (GWE_V093_design.md L-93.3): a key-only device of this board that no board of its room has the relay of - its
// key switches nothing (board-key-orphan-<element>).

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';

/// The lines of board [nodeUuid] that need the user (see the file header); an empty box when there are none.
class BoardAttentionLines extends StatefulWidget {
  const BoardAttentionLines({
    super.key,
    required this.nodeUuid,
    required this.textStyle,
    this.padding = EdgeInsets.zero,
    this.headerShowsLink = false,
  });

  final String nodeUuid;

  /// The page's caption style (V2 typography); colours are set here.
  final TextStyle textStyle;
  final EdgeInsetsGeometry padding;

  /// The page's header shows the room link texts already (V2's KTH / corridor header chips): only Retry is added.
  final bool headerShowsLink;

  @override
  State<BoardAttentionLines> createState() => _BoardAttentionLinesState();
}

class _BoardAttentionLinesState extends State<BoardAttentionLines> {
  bool _busy = false;

  Future<void> _retry(MeshController c) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final status = await c.retryRoomLink(widget.nodeUuid);
      if (mounted && !status.isOn && status.text != null) {
        AppToast.show(context, message: status.text!, variant: AppToastVariant.warning);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final uuid = widget.nodeUuid;
    if (c.isNodeReset(uuid) || !c.isKiplBoard(uuid)) return const SizedBox.shrink();
    final missing = c.missingChainModulesOf(uuid);
    final orphans = c.orphanKeyOnlyTiles(uuid);
    final link = c.roomLinkStatusOf(uuid);
    final scenes = link.scenes;
    final scenesNeedUser = link.phase == RoomLinkPhase.on && scenes != null && !scenes.isOn;
    final phase = link.phase;
    final canRetry = (phase == RoomLinkPhase.pending || phase == RoomLinkPhase.failed || scenesNeedUser) &&
        c.proxyState == ProxyConnectionState.connected;
    final style = widget.textStyle;
    final retry = TextButton(
      key: const ValueKey('board-room-link-retry'),
      onPressed: _busy ? null : () => _retry(c),
      style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
      child: Text(_busy ? 'Sending...' : 'Retry', style: style.copyWith(color: AppColors.actionOrange)),
    );
    if (widget.headerShowsLink) {
      // the header chips say what the room link is: the missing module and Retry only
      if (missing == null && !canRetry && orphans.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: widget.padding,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (missing != null) _missingLine(missing, style),
          for (final t in orphans) _orphanLine(t, style),
          if (canRetry) Align(alignment: Alignment.centerRight, child: retry),
        ]),
      );
    }
    final linkNeedsUser = link.text != null && phase != RoomLinkPhase.on && phase != RoomLinkPhase.off;
    if (missing == null && !linkNeedsUser && !scenesNeedUser && orphans.isEmpty) return const SizedBox.shrink();

    final linkColor = phase == RoomLinkPhase.failed ? AppColors.dangerRed : AppColors.mediumGray;
    return Padding(
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (missing != null) _missingLine(missing, style),
          for (final t in orphans) _orphanLine(t, style),
          if (linkNeedsUser || scenesNeedUser)
            Row(children: [
              Icon(phase == RoomLinkPhase.on ? Icons.link_rounded : Icons.link_off_rounded, size: 16, color: linkColor),
              const SizedBox(width: 6),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (linkNeedsUser)
                    Text(link.text!, key: const ValueKey('board-room-link'), style: style.copyWith(color: linkColor)),
                  if (scenesNeedUser)
                    Text(scenes.text,
                        key: const ValueKey('board-room-scenes'), style: style.copyWith(color: AppColors.mediumGray)),
                ]),
              ),
              if (canRetry) retry,
            ]),
        ],
      ),
    );
  }

  /// 1.8.0 (L-93.3): a key of this board for a device whose relay no board of the room has.
  Widget _orphanLine(LampElement tile, TextStyle style) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.warningOrange),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              keyOnlyOrphanText(tile.label),
              key: ValueKey('board-key-orphan-${tile.elementAddress}'),
              style: style.copyWith(color: AppColors.warningOrange),
            ),
          ),
        ]),
      );

  /// Review fix L-5 (1.4.0): the chain reported fewer modules than the program has relays on.
  Widget _missingLine(int missing, TextStyle style) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.warningOrange),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Its program uses $missing modules - check the chain cable and the boards.',
              key: const ValueKey('board-size-missing'),
              style: style.copyWith(color: AppColors.warningOrange),
            ),
          ),
        ]),
      );
}
