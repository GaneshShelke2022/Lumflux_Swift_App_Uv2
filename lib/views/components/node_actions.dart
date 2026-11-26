// node_actions.dart - Lumflux Swift 1.1.0 (V0.6.0): the board and tile actions shared by the board
// page and the room page: rename, commands with their problem toasts, Remove with Retry / Force
// remove / Cancel (C-10.5), Delete (only after a reset or force remove, design 4.8), Re-add and
// Finish setup.
// 1.5.0 (V090_design.md C-90.4): a KTH leaves the mesh with SW1+SW3 - its hints say so ([leaveMeshHint]).
// 1.6.0 (ADIO_V020_design.md C-IO.5): an AD IO Module has no keys - its hints are the power-cycle reset (off and on 4
// times, each time for less than 6 s), in the Reset Node / Force remove / Re-add dialogs.
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 copy): their "Rename Switch Board" / "Rename Device" titles, with the board's
// own kind ([renameNodeTitle]: a KTH, a corridor panel, an IO Module, an Input Node are no switch boards) and the tile
// toast "Device renamed to"; the no-answer dialog keeps their look without a heading, but has no empty title band
// and TalkBack still names it ("The board did not answer").

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart' show kAdioPowerCycleResetText;
import '../../mesh/kipl_contract.dart' show leaveMeshKeys;
import '../../theme/app_theme.dart';
import '../../theme/device_details_styles.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/feedback_modal.dart';

/// The hint for a board this phone could not reset (C-10.5 "Force remove").
const String kLeaveMeshHint = 'On the board, hold SW3+SW4 for 8 s: it leaves the mesh and can be added again.';

/// 1.5.0: [kLeaveMeshHint] of a board - a KTH ([kth]) is held on SW1+SW3 (C-90.4: it has no SW4). 1.6.0: an AD IO
/// Module ([adio]) is power-cycled (C-IO.5).
String leaveMeshHint({bool kth = false, bool adio = false}) {
  if (adio) return '$kAdioPowerCycleResetText It can then be added again.';
  return kth
      ? 'On the board, hold ${leaveMeshKeys(kth: true)} for 8 s: it leaves the mesh and can be added again.'
      : kLeaveMeshHint;
}

/// 1.10.0: the rename dialog's title (and the rename button's tooltip) by the board's kind - "Rename Switch Board"
/// for a 2M..8M (Keetronics 1.7.0+9 copy), else the kind's own noun.
String renameNodeTitle(MeshController c, String nodeUuid) {
  if (c.isInputNode(nodeUuid)) return c.isAdioModule(nodeUuid) ? 'Rename IO Module' : 'Rename Input Node';
  if (c.isKthBoard(nodeUuid)) return 'Rename Key Tag Holder';
  if (c.isCorridorPanel(nodeUuid)) return 'Rename Corridor Panel';
  return 'Rename Switch Board';
}

Future<void> renameNode(BuildContext context, MeshController c, String nodeUuid, String currentName) async {
  final result = await AppTextInputDialog.show(
    context,
    title: renameNodeTitle(c, nodeUuid),
    initialText: currentName,
    labelText: 'Display name',
    confirmLabel: 'Save',
  );
  if (result != null && result.isNotEmpty) {
    await c.updateNodeName(nodeUuid, result);
    if (context.mounted) {
      AppToast.show(context, message: 'Board renamed to "$result"', variant: AppToastVariant.success);
    }
  }
}

/// Renames a tile. The label is kept per board and device, so it survives a re-add.
Future<void> renameLamp(BuildContext context, MeshController c, LampElement lamp) async {
  final result = await AppTextInputDialog.show(
    context,
    title: 'Rename Device',
    initialText: lamp.label,
    labelText: 'Device name',
    confirmLabel: 'Save',
  );
  if (result == null || result.isEmpty) return;
  await c.updateLampLabel(lamp, result);
  if (context.mounted) {
    AppToast.show(context, message: 'Device renamed to "$result"', variant: AppToastVariant.success);
  }
}

void _problemToast(BuildContext context, String message) {
  if (context.mounted) AppToast.show(context, message: message, variant: AppToastVariant.error);
}

Future<void> toggleLamp(BuildContext context, MeshController c, LampElement lamp, bool value) =>
    c.setLampOnOff(lamp, value, onProblem: (m) => _problemToast(context, m));

/// 1.7.0: returns whether the board took it (the curtain page puts its picture back otherwise).
Future<bool> setLampValue(BuildContext context, MeshController c, LampElement lamp, int value) =>
    c.setLampValue(lamp, value, onProblem: (m) => _problemToast(context, m));

/// Runs [work] behind a dialog that shows the controller's status text (provisioning, re-add).
/// [onCancel] adds a Cancel button.
Future<T> runWithProgress<T>(BuildContext context, String title, Future<T> Function() work,
    {VoidCallback? onCancel}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  var open = true;
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(canPop: false, child: _ProgressDialog(title: title, onCancel: onCancel)),
  ).then((_) => open = false));
  try {
    return await work();
  } finally {
    if (open) navigator.pop();
  }
}

class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog({required this.title, this.onCancel});

  final String title;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final status = context.watch<MeshController>().provisioningStatusText;
    return AlertDialog(
      backgroundColor: AppColors.pureWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        title,
        style: DeviceDetailsTypography.subtitleStyle.copyWith(
          fontWeight: FontWeight.bold,
          color: DeviceDetailsTypography.textColor,
        ),
      ),
      content: Row(
        children: [
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.actionOrange),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              status.isEmpty ? 'Please wait...' : status,
              style: DeviceDetailsTypography.bodyStyle.copyWith(
                color: DeviceDetailsTypography.textColor,
              ),
            ),
          ),
        ],
      ),
      actions: [
        if (onCancel != null)
          TextButton(
            onPressed: onCancel,
            child: Text(
              'Cancel',
              style: DeviceDetailsTypography.labelStyle.copyWith(color: AppColors.actionOrange),
            ),
          ),
      ],
    );
  }
}

enum _NoAckChoice { retry, force, cancel }

/// 1.10.0: what TalkBack calls the dialog after a reset the board did not confirm (it has no visible heading).
const String kNoAnswerDialogLabel = 'The board did not answer';

Future<_NoAckChoice> _askAfterNoAck(BuildContext context, {required bool noLink, bool kth = false, bool adio = false}) async {
  final choice = await showDialog<_NoAckChoice>(
    context: context,
    builder: (ctx) => noAnswerDialog(ctx, noLink: noLink, kth: kth, adio: adio),
  );
  return choice ?? _NoAckChoice.cancel;
}

/// The Retry / Force remove / Cancel dialog after a reset the board did not confirm ([noLink]: none was sent); it pops
/// its choice. 1.10.0: built here (and testable) - no heading, a TalkBack name.
Widget noAnswerDialog(BuildContext ctx, {required bool noLink, bool kth = false, bool adio = false}) {
  final hint = leaveMeshHint(kth: kth, adio: adio);
  return AlertDialog(
      backgroundColor: AppColors.pureWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      // 1.10.0: no heading (Keetronics' look) - title null, so no empty 43 dp band; TalkBack names the dialog
      semanticLabel: kNoAnswerDialogLabel,
      content: Text(
        noLink
            ? 'No board of this network is in range, so the reset could not be sent.\n\n'
                'Force remove deletes the board from this phone only. $hint'
            : 'The board did not confirm the reset within 5 s (it may be switched off).\n\n'
                'Force remove deletes the board from this phone only. $hint',
        style: DeviceDetailsTypography.bodyStyle.copyWith(
          color: DeviceDetailsTypography.textColor,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, _NoAckChoice.cancel),
          child: Text('Cancel', style: DeviceDetailsTypography.labelStyle),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, _NoAckChoice.force),
          child: Text(
            'Force remove',
            style: DeviceDetailsTypography.labelStyle.copyWith(color: AppColors.dangerRed),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, _NoAckChoice.retry),
          child: Text(
            'Retry',
            style: DeviceDetailsTypography.labelStyle.copyWith(color: AppColors.actionOrange),
          ),
        ),
      ],
    );
}

/// Remove (C-10.5): confirm, Config Node Reset, then on a missing acknowledgement Retry / Force remove /
/// Cancel. True when the board was removed (reset or forced).
Future<bool> confirmAndRemoveNode(BuildContext context, MeshController c, String nodeUuid) async {
  final confirmed = await AppConfirmationDialog.show(
    context,
    title: 'Reset Node',
    message: 'Reset this board? It forgets the network keys and its address, and can then be added again.',
    confirmLabel: 'Reset Node',
    isDangerous: true,
    icon: Icons.restart_alt_rounded,
  );
  if (confirmed != true || !context.mounted) return false;
  // 1.5.0: taken before the reset (it forgets the board's key card): a KTH leaves the mesh with SW1+SW3
  final kth = c.isKthBoard(nodeUuid);
  // 1.6.0: and an AD IO Module by the power-cycle reset (C-IO.5)
  final adio = c.isAdioModule(nodeUuid);
  while (true) {
    if (!context.mounted) return false;
    c.provisioningStatusText = 'Resetting the board...';
    final result = await runWithProgress(context, 'Reset Node', () => c.removeNode(nodeUuid));
    if (!context.mounted) return result == NodeRemoveResult.removed;
    switch (result) {
      case NodeRemoveResult.removed:
        await showFeedbackModal(
          context,
          variant: FeedbackVariant.success,
          heading: 'Node Reset',
          message: 'The board was reset and removed from this network.',
          primaryButtonText: 'Ok',
        );
        return true;
      case NodeRemoveResult.busy:
        return false;
      case NodeRemoveResult.noAnswer:
      case NodeRemoveResult.noLink:
        final choice =
            await _askAfterNoAck(context, noLink: result == NodeRemoveResult.noLink, kth: kth, adio: adio);
        if (!context.mounted) return false;
        if (choice == _NoAckChoice.retry) continue;
        if (choice == _NoAckChoice.cancel) return false;
        await c.forceRemoveNode(nodeUuid);
        if (context.mounted) {
          await showFeedbackModal(
            context,
            variant: FeedbackVariant.warning,
            heading: 'Removed from this phone',
            message: leaveMeshHint(kth: kth, adio: adio),
            primaryButtonText: 'Ok',
          );
        }
        return true;
    }
  }
}

/// Delete (design 4.8): only after a reset or force remove; otherwise it offers the reset first.
/// True when the board's local data was deleted.
Future<bool> handleDeleteNode(BuildContext context, MeshController c, String nodeUuid) async {
  if (!c.isNodeReset(nodeUuid)) {
    final shouldReset = await AppConfirmationDialog.show(
      context,
      title: 'Reset Required',
      message: 'Please reset this node before deleting it from your room setup.',
      confirmLabel: 'Reset Node',
      cancelLabel: 'Cancel',
      isDangerous: true,
      icon: Icons.warning_amber_rounded,
    );
    if (shouldReset == true && context.mounted) await confirmAndRemoveNode(context, c, nodeUuid);
    return false;
  }
  final confirmed = await AppConfirmationDialog.show(
    context,
    title: 'Delete Node',
    message: 'Delete this node permanently from your app database (room, name and labels)? '
        'This action cannot be undone.',
    confirmLabel: 'Delete Node',
    isDangerous: true,
    icon: Icons.delete_outline_rounded,
  );
  if (confirmed != true || !context.mounted) return false;
  await c.deleteNodeLocalData(nodeUuid);
  if (context.mounted) {
    await showFeedbackModal(
      context,
      variant: FeedbackVariant.success,
      heading: 'Node Deleted',
      message: 'Node deleted successfully.',
    );
  }
  return true;
}

/// Re-add (C-10.5): reset (unless the board already left the mesh), wait for it to advertise, provision
/// and configure it again. Room, name and labels are kept. True when the board is back.
Future<bool> reAddNode(BuildContext context, MeshController c, String nodeUuid) async {
  final confirmed = await AppConfirmationDialog.show(
    context,
    title: 'Re-add board',
    message: 'The board is reset and added again with its new device list. Its room, name and labels '
        'are kept. Keep the phone near the board.',
    confirmLabel: 'Re-add',
    icon: Icons.sync_rounded,
  );
  if (confirmed != true || !context.mounted) return false;
  // 1.5.0: taken before the reset (it forgets the board's key card): a KTH leaves the mesh with SW1+SW3
  final kth = c.isKthBoard(nodeUuid);
  // 1.6.0: an AD IO Module by the power-cycle reset (C-IO.5)
  final adio = c.isAdioModule(nodeUuid);
  var force = false;
  while (true) {
    if (!context.mounted) return false;
    c.provisioningStatusText = 'Starting...';
    final result = await runWithProgress(context, 'Re-adding the board', () => c.reAddNode(nodeUuid, force: force),
        onCancel: c.cancelProvisioning);
    if (!context.mounted) return result == ReAddResult.ok || result == ReAddResult.incomplete;
    switch (result) {
      case ReAddResult.ok:
        await showFeedbackModal(context,
            variant: FeedbackVariant.success, heading: 'Board re-added', message: 'The board is back with its new devices.');
        return true;
      case ReAddResult.incomplete:
        await showFeedbackModal(context,
            variant: FeedbackVariant.warning, heading: 'Board re-added', message: c.provisioningStatusText);
        return true;
      case ReAddResult.resetNoAnswer:
      case ReAddResult.noLink:
        final choice = await _askAfterNoAck(context, noLink: result == ReAddResult.noLink, kth: kth, adio: adio);
        if (!context.mounted || choice == _NoAckChoice.cancel) return false;
        force = choice == _NoAckChoice.force;
        if (force) {
          await showFeedbackModal(context,
              variant: FeedbackVariant.info,
              heading: adio ? 'Power-cycle the module now' : 'Hold ${leaveMeshKeys(kth: kth)} now',
              message: '${leaveMeshHint(kth: kth, adio: adio)} Press Ok once the status LED blinks fast; the phone '
                  'then looks for the board for 30 s.',
              primaryButtonText: 'Ok');
        }
        continue;
      case ReAddResult.notFound:
        await showFeedbackModal(context,
            variant: FeedbackVariant.error, heading: 'Board not found', message: c.provisioningStatusText);
        return false;
      case ReAddResult.cancelled:
        AppToast.show(context, message: c.provisioningStatusText, variant: AppToastVariant.info);
        return false;
      case ReAddResult.failed:
        await showFeedbackModal(context,
            variant: FeedbackVariant.error, heading: 'Re-add failed', message: c.provisioningStatusText);
        return false;
      case ReAddResult.busy:
        AppToast.show(context, message: 'A board is being added - try again in a moment', variant: AppToastVariant.warning);
        return false;
    }
  }
}

/// Finish setup (design 4.8): configures the board now.
Future<void> finishSetup(BuildContext context, MeshController c, String nodeUuid) async {
  AppToast.show(context, message: 'Finishing the setup of this board...', variant: AppToastVariant.info);
  final result = await c.finishSetup(nodeUuid);
  if (!context.mounted) return;
  if (result == null) {
    AppToast.show(context, message: 'No board of this network is in range', variant: AppToastVariant.warning);
  } else if (result.ok) {
    AppToast.show(context, message: 'Setup finished', variant: AppToastVariant.success);
  } else {
    AppToast.show(context,
        message: 'Setup not finished (${result.stepsDone} of ${result.stepsTotal})', variant: AppToastVariant.warning);
  }
}

/// The banner action of a board: Re-add or Finish setup.
Future<void> runBannerAction(BuildContext context, MeshController c, String nodeUuid, NodeBannerAction action) async {
  switch (action) {
    case NodeBannerAction.reAdd:
      await reAddNode(context, c, nodeUuid);
    case NodeBannerAction.finishSetup:
      await finishSetup(context, c, nodeUuid);
    case NodeBannerAction.none:
      break;
  }
}
