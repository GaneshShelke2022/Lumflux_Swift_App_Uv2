// identify_action.dart - Lumflux Swift 1.4.0 (19-Oct-2026): "which board is this?" (V080_design.md C-80.2).
//
// The vendor IDENTIFY makes a board's status LED blink fast for 6 s and wakes its backlight (the panel dims it again
// after its own delay) - every module of its chain (module 0), or one module (its chain position). Offered on the
// board card's long-press sheet, on the board page and on each module of the room view; only for KIPL boards (a node
// without the vendor model has no identify the app can send: kipl_contract.dart kAttentionTime). The outcome is a
// toast.
// 1.4.0 review fixes (review_apps_080): L-13 - the texts promise what the firmware does (the LED blinks fast, the
// backlight wakes; nothing stays "at full"); L-8 - a board older than V0.8.0 is told so at once.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/kipl_contract.dart' show kIdentifyAllModules, kIdentifySeconds;
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';

/// The toast text for an identify of board [name] ([module] 0 = every module, else its chain position).
String identifyResultText(IdentifyResult result, String name, {int module = kIdentifyAllModules}) {
  final which = module == kIdentifyAllModules ? name : '$name, board $module';
  switch (result.outcome) {
    case IdentifyOutcome.ok:
      final status = result.status!;
      if (status.modules == 0) {
        return module == kIdentifyAllModules
            ? '$name answered, but no module blinks.'
            : 'Board $module of $name did not answer - it is not in the chain.';
      }
      if (module != kIdentifyAllModules) return '$which: its status LED blinks fast for ${status.seconds} s.';
      return status.modules == 1
          ? '$name: its status LED blinks fast for ${status.seconds} s.'
          : '$name: the status LEDs of its ${status.modules} modules blink fast for ${status.seconds} s.';
    case IdentifyOutcome.noAnswer:
      return '$which did not answer. Identify needs the panel firmware V0.8.0 or later.';
    case IdentifyOutcome.noLink:
      return 'Not connected to a panel yet.';
    case IdentifyOutcome.notSupported:
      return '$name cannot identify itself.';
    case IdentifyOutcome.needsFirmware:
      return '$name has a panel firmware older than V0.8.0 - Identify needs V0.8.0 or later.';
  }
}

/// Sends IDENTIFY to board [nodeUuid] ([module] 0 = every module) and shows the outcome as a toast.
Future<IdentifyResult> runIdentify(BuildContext context, MeshController c, String nodeUuid,
    {int module = kIdentifyAllModules}) async {
  final name = c.getNodeDisplayName(nodeUuid);
  final result = await c.identifyBoard(nodeUuid, module: module);
  if (context.mounted) {
    AppToast.show(
      context,
      message: identifyResultText(result, name, module: module),
      variant: result.ok && result.modules > 0 ? AppToastVariant.success : AppToastVariant.warning,
    );
  }
  return result;
}

/// An Identify icon button ([module] 0 = the whole board). Disabled while there is no proxy link.
class IdentifyButton extends StatefulWidget {
  const IdentifyButton({
    super.key,
    required this.nodeUuid,
    this.module = kIdentifyAllModules,
    this.label,
    this.size = 22,
    this.color = AppColors.actionOrange,
  });

  final String nodeUuid;
  final int module;

  /// For TalkBack and the tooltip; default `Identify <board>` / `Identify board <n> of <board>`.
  final String? label;
  final double size;
  final Color color;

  @override
  State<IdentifyButton> createState() => _IdentifyButtonState();
}

class _IdentifyButtonState extends State<IdentifyButton> {
  bool _busy = false;

  Future<void> _run(MeshController c) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await runIdentify(context, c, widget.nodeUuid, module: widget.module);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final name = c.getNodeDisplayName(widget.nodeUuid);
    final label = widget.label ??
        (widget.module == kIdentifyAllModules
            ? 'Identify $name: its status LED blinks fast for $kIdentifySeconds s and its backlight wakes up'
            : 'Identify board ${widget.module} of $name');
    final enabled = c.proxyState == ProxyConnectionState.connected && !_busy;
    return IconButton(
      key: ValueKey('identify-${widget.nodeUuid}-${widget.module}'),
      tooltip: label,
      onPressed: enabled ? () => _run(c) : null,
      icon: _busy
          ? SizedBox(
              width: widget.size - 4,
              height: widget.size - 4,
              child: CircularProgressIndicator(strokeWidth: 2, color: widget.color),
            )
          : Icon(Icons.wb_twilight_rounded, size: widget.size, color: enabled ? widget.color : AppColors.mediumGray),
    );
  }
}
