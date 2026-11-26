// board_on_off_bar.dart - Lumflux Swift 1.3.0 (P6): ON / OFF for every switchable tile of ONE board, at the
// bottom of the board page.
//
// From Keetronics' 17-Oct delivery (inventory D10: their bottom bar called executeReliableBulkOnOff and
// LampElement.appKeyBound, which ours does not have). Rebuilt on our command path, exactly as our All ON / All
// OFF uses it: MeshController.bulkOnOff with the (tile, on) pairs of MeshController.switchableLamps that belong
// to this board, and the engine's problem text as an error toast. The CommandEngine decides per tile as always:
// an OFF-only (lone value) device is refused for ON and switched for OFF, a tile already right is not sent again.
// Improved on the way in: disabled while there is no proxy link, a spinner on the button while the Sets run (both
// buttons wait), and no bar at all for an Input Node or a board with no switchable tile.
//
// 1.4.0 (V080_design.md C-80.7 "room ON / OFF"): RoomOnOffBar - the same bar for every board of a room, at the bottom
// of the room page, on the same bulk path (room_tiles.dart roomOnOffTargets: the owners of key-only devices, not
// their mirrors). The two bars share one implementation; the board bar's keys and texts are unchanged.
// 1.4.0 review fix (review_apps_080 L-4): both switch loads only - no scene, no service (MeshController.
// switchableLamps), a board with nothing else has no bar; TalkBack says so ("every light and appliance").
// 1.8.0 review fix (L180-2): the board bar switches a key-only lamp of this board at its owner (de-duplicated), so it
// keeps switching the board's key-only lamps as 1.7.0 did; All ON / OFF keep leaving them out (the owner is in their
// list).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-6): at its owner only while the owner is ready and not
// unreachable (MeshController.commandTargetOf, as a tap) - else at its own element (its board asks the owner).
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 merged): the board bar opens / closes the board's curtains too (Keetronics'
// feature: a curtain-only board has the bar) through MeshController.setBoardLamps - our switch pairs
// (MeshController.boardSwitchPairs, the rules above) and MeshController.boardCurtains as one bulk with one toast; the bar
// shows when either has a tile, and TalkBack names the curtains when the board has any.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';

import '../scenes/scenes_screen.dart';
import '../schedules/schedules_screen.dart';
import 'pressable_feedback.dart';

/// The (tile, on) pairs ON / OFF sends for board [nodeUuid]: every ready load tile of this board with a switch (as All
/// ON / All OFF takes them). 1.8.0 review fix (L180-2): a key-only tile whose owner is known is switched at its owner
/// (the target a tap of it uses), once even when several tiles name it - All ON / OFF leave such tiles out because
/// the owner's own board is in their list, the board bar must not (1.7.0 switched them through this board's element).
/// 1.10.0: the rule lives in MeshController.boardSwitchPairs (setBoardLamps sends it); the curtains the bar opens /
/// closes (Keetronics 1.7.0+9) are MeshController.boardCurtains.
List<(LampElement, bool)> boardOnOffTargets(MeshController c, String nodeUuid, bool on) =>
    c.boardSwitchPairs(nodeUuid, on);

/// Whether board [nodeUuid] gets the bar: not an Input Node, at least one switch pair ([boardOnOffTargets] - a board
/// whose only load is key-only keeps its bar, L180-2) or curtain (Keetronics 1.7.0+9: a curtain-only board has it).
bool hasBoardOnOffBar(MeshController c, String nodeUuid) =>
    !c.isInputNode(nodeUuid) &&
    (boardOnOffTargets(c, nodeUuid, true).isNotEmpty || c.boardCurtains(nodeUuid).isNotEmpty);

/// 1.10.0: what TalkBack says for the board bar's ON / OFF - the curtains named when the board has any.
String boardOnOffSemantics(MeshController c, String nodeUuid, bool on) {
  final hasCurtains = c.boardCurtains(nodeUuid).isNotEmpty;
  final hasSwitches = boardOnOffTargets(c, nodeUuid, on).isNotEmpty;
  if (hasCurtains && !hasSwitches) return on ? 'Open every curtain of this board' : 'Close every curtain of this board';
  final switches = 'Switch every light and appliance of this board ${on ? 'on' : 'off'}';
  return hasCurtains ? '$switches and ${on ? 'open' : 'close'} its curtains' : switches;
}

/// 1.4.0: whether room [roomId]'s page gets the Room ON / OFF bar (a switchable tile on one of its boards).
bool hasRoomOnOffBar(MeshController c, String roomId) => c.roomOnOffPairs(roomId, true).isNotEmpty;

class BoardOnOffBar extends StatelessWidget {
  const BoardOnOffBar({super.key, required this.nodeUuid, this.buttonStyle});

  final String nodeUuid;
  final TextStyle? buttonStyle;

  @override
  Widget build(BuildContext context) => _BulkOnOffBar(
        visible: (c) => hasBoardOnOffBar(c, nodeUuid),
        // Keetronics 1.7.0+9 copy: the switches and the curtains go out together (MeshController.setBoardLamps)
        onSend: (c, on) => c.setBoardLamps(nodeUuid, on, onErrorToast: (message) {
          if (context.mounted) AppToast.show(context, message: message, variant: AppToastVariant.error);
        }),
        semanticsOn: 'Switch every light and appliance of this board on',
        semanticsOff: 'Switch every light and appliance of this board off',
        semanticsOf: (c, on) => boardOnOffSemantics(c, nodeUuid, on),
        keyOn: 'board-on',
        keyOff: 'board-off',
        textOn: 'ON',
        textOff: 'OFF',
        buttonStyle: buttonStyle,
      );
}

/// 1.4.0 (C-80.7): Room ON / OFF - every switchable tile of every board of room [roomId] (review L-4: loads only).
class RoomOnOffBar extends StatelessWidget {
  const RoomOnOffBar({super.key, required this.roomId, required this.roomName, this.buttonStyle});

  final String roomId;
  final String roomName;
  final TextStyle? buttonStyle;

  @override
  Widget build(BuildContext context) => _BulkOnOffBar(
        visible: (c) => hasRoomOnOffBar(c, roomId),
        targets: (c, on) => c.roomOnOffPairs(roomId, on),
        semanticsOn: 'Switch every light and appliance of $roomName on',
        semanticsOff: 'Switch every light and appliance of $roomName off',
        keyOn: 'room-on',
        keyOff: 'room-off',
        textOn: 'Room ON',
        textOff: 'Room OFF',
        buttonStyle: buttonStyle,
      );
}

class _BulkOnOffBar extends StatefulWidget {
  const _BulkOnOffBar({
    required this.visible,
    this.targets,
    this.onSend,
    required this.semanticsOn,
    required this.semanticsOff,
    this.semanticsOf,
    required this.keyOn,
    required this.keyOff,
    required this.textOn,
    required this.textOff,
    this.buttonStyle,
  });

  final bool Function(MeshController c) visible;

  /// The (tile, on) pairs sent through MeshController.bulkOnOff - when there is no [onSend] (one of them is given).
  final List<(LampElement, bool)> Function(MeshController c, bool on)? targets;
  final Future<void> Function(MeshController c, bool on)? onSend;
  final String semanticsOn;
  final String semanticsOff;

  /// 1.10.0: the TalkBack text from the current tiles (the board bar names its curtains); else [semanticsOn] / Off.
  final String Function(MeshController c, bool on)? semanticsOf;
  final String keyOn;
  final String keyOff;
  final String textOn;
  final String textOff;
  final TextStyle? buttonStyle;

  @override
  State<_BulkOnOffBar> createState() => _BulkOnOffBarState();
}

class _BulkOnOffBarState extends State<_BulkOnOffBar> {
  final ValueNotifier<bool?> _runningNotifier = ValueNotifier<bool?>(null);

  @override
  void dispose() {
    _runningNotifier.dispose();
    super.dispose();
  }

  void _send(MeshController c, bool on) {
    if (_runningNotifier.value != null) return;
    if (widget.onSend != null) {
      _runningNotifier.value = on;
      () async {
        try {
          await widget.onSend!(c, on);
        } finally {
          if (mounted) _runningNotifier.value = null;
        }
      }();
      return;
    }
    final targets = widget.targets?.call(c, on) ?? const <(LampElement, bool)>[];
    if (targets.isEmpty) return;
    _runningNotifier.value = on;
    () async {
      try {
        await c.bulkOnOff(targets, onErrorToast: (message) {
          if (mounted) AppToast.show(context, message: message, variant: AppToastVariant.error);
        });
      } finally {
        if (mounted) _runningNotifier.value = null;
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    if (!widget.visible(c)) return const SizedBox.shrink(); // the page shows none (R2)
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isBoardBar = widget.keyOn == 'board-on';
    final semanticsOn = widget.semanticsOf?.call(c, true) ?? widget.semanticsOn;
    final semanticsOff = widget.semanticsOf?.call(c, false) ?? widget.semanticsOff;

    Widget button(bool on) {
      if (isBoardBar) {
        return _InstantBoardTextButton(
          key: ValueKey(on ? widget.keyOn : widget.keyOff),
          on: on,
          text: on ? widget.textOn : widget.textOff,
          semanticsLabel: on ? semanticsOn : semanticsOff,
          enabled: linkUp,
          isDark: isDark,
          runningNotifier: _runningNotifier,
          buttonStyle: widget.buttonStyle,
          onTap: () => _send(c, on),
        );
      }

      return ValueListenableBuilder<bool?>(
        valueListenable: _runningNotifier,
        builder: (context, running, _) {
          final busy = running == on;
          final enabled = linkUp && running == null;
          final buttonContent = ElevatedButton.icon(
            key: ValueKey(on ? widget.keyOn : widget.keyOff),
            onPressed: enabled ? () => _send(c, on) : null,
            icon: busy
                ? SizedBox(
                    key: const ValueKey('board-on-off-busy'),
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: isDark ? Colors.white : AppColors.deepCharcoal,
                    ),
                  )
                : const SizedBox.shrink(),
            label: Text(
              on ? widget.textOn : widget.textOff,
              style: widget.buttonStyle?.copyWith(
                    color: isDark ? Colors.white : AppColors.deepCharcoal,
                  ) ??
                  TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : AppColors.deepCharcoal,
                  ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: on ? AppColors.actionOrange : AppColors.pureWhite,
              foregroundColor: isDark ? Colors.white : AppColors.deepCharcoal,
              disabledBackgroundColor:
                  on ? AppColors.actionOrange.withValues(alpha: 0.4) : const Color(0xFFF3EDE4),
              disabledForegroundColor: AppColors.mediumGray,
              side: on ? null : const BorderSide(color: Color(0xFFEFE8DE)),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 0,
            ),
          );

          return Expanded(
            child: Semantics(
              label: on ? semanticsOn : semanticsOff,
              excludeSemantics: true,
              button: true,
              enabled: enabled,
              onTap: enabled ? () => _send(c, on) : null,
              child: buttonContent,
            ),
          );
        },
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF242424) : AppColors.pureWhite,
        borderRadius: isBoardBar ? const BorderRadius.vertical(top: Radius.circular(24)) : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isBoardBar ? 16 : AppTheme.spaceLG,
            vertical: isBoardBar ? 12 : AppTheme.spaceMD,
          ),
          child: Row(
            mainAxisAlignment: isBoardBar ? MainAxisAlignment.spaceEvenly : MainAxisAlignment.center,
            children: [
              button(true),
              if (!isBoardBar) const SizedBox(width: AppTheme.spaceMD),
              button(false),
              if (isBoardBar) ...[
                PressableFeedback(
                  pressedScale: 0.93,
                  borderRadius: BorderRadius.circular(24),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SchedulesScreen()),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Icon(
                      Icons.schedule_outlined,
                      size: 24,
                      color: isDark ? Colors.white70 : AppColors.deepCharcoal,
                    ),
                  ),
                ),
                PressableFeedback(
                  pressedScale: 0.93,
                  borderRadius: BorderRadius.circular(24),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ScenesScreen()),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Icon(
                      Icons.grid_view_outlined,
                      size: 24,
                      color: isDark ? Colors.white70 : AppColors.deepCharcoal,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean, transparent text-only button with instant touch-down feedback (scale 0.94, primary tint,
/// 10% circular highlight) and a non-blocking 2px pending cue.
class _InstantBoardTextButton extends StatefulWidget {
  const _InstantBoardTextButton({
    super.key,
    required this.on,
    required this.text,
    required this.semanticsLabel,
    required this.enabled,
    required this.isDark,
    required this.runningNotifier,
    required this.onTap,
    this.buttonStyle,
  });

  final bool on;
  final String text;
  final String semanticsLabel;
  final bool enabled;
  final bool isDark;
  final ValueNotifier<bool?> runningNotifier;
  final VoidCallback onTap;
  final TextStyle? buttonStyle;

  @override
  State<_InstantBoardTextButton> createState() => _InstantBoardTextButtonState();
}

class _InstantBoardTextButtonState extends State<_InstantBoardTextButton> {
  bool _pressed = false;

  void _handleTapDown(TapDownDetails details) {
    if (!widget.enabled || widget.runningNotifier.value != null) return;
    setState(() => _pressed = true);
  }

  void _handleTapUp(TapUpDetails details) {
    if (_pressed) setState(() => _pressed = false);
  }

  void _handleTapCancel() {
    if (_pressed) setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final enabled = widget.enabled;

    return ValueListenableBuilder<bool?>(
      valueListenable: widget.runningNotifier,
      builder: (context, running, _) {
        final isThisPending = running == widget.on;
        final isAnyPending = running != null;
        final canTap = enabled && !isAnyPending;

        final Color textColor = !enabled
            ? AppColors.mediumGray
            : (_pressed
                ? AppColors.actionOrange
                : (isDark ? Colors.white : AppColors.deepCharcoal));

        return Semantics(
          label: widget.semanticsLabel,
          button: true,
          enabled: canTap,
          excludeSemantics: true,
          onTap: canTap ? widget.onTap : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: canTap ? _handleTapDown : null,
            onTapUp: canTap ? _handleTapUp : null,
            onTapCancel: canTap ? _handleTapCancel : null,
            onTap: canTap ? widget.onTap : null,
            child: AnimatedScale(
              scale: _pressed ? 0.94 : 1.0,
              duration: _pressed
                  ? const Duration(milliseconds: 90)
                  : const Duration(milliseconds: 180),
              curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
              child: Container(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  color: _pressed
                      ? AppColors.actionOrange.withValues(alpha: 0.10)
                      : Colors.transparent,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: isThisPending ? 0.60 : 1.0,
                      child: Text(
                        widget.text,
                        style: widget.buttonStyle?.copyWith(color: textColor) ??
                            TextStyle(
                              fontFamily: 'Segoe UI',
                              fontFamilyFallback: const ['Segoe UI Semilight', 'Selawik', 'Roboto', 'sans-serif'],
                              fontSize: 20,
                              fontWeight: FontWeight.w400,
                              color: textColor,
                            ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 2.0,
                      width: isThisPending ? 24.0 : 0.0,
                      decoration: BoxDecoration(
                        color: isThisPending ? AppColors.actionOrange : Colors.transparent,
                        borderRadius: BorderRadius.circular(1.0),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
