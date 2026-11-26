// curtain_node_view.dart
// Dedicated, page-local UI view for Curtain device/node detail pages.
// UI-ONLY: Does NOT alter business logic, BLE/Mesh, state sync, or other device pages.
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 copy + our 1.9.0): their look stays (45 px header box with the drawn curtain
// icon, 23 px name, icon-only Open / Stop / Close, the board ON / OFF bar) and their picture sync (a wall key, a scene
// or another phone moves the picture); our 1.7.0 drag is back - a drag sends Open or Close by its direction, a short
// touch lets a drawn motion go on (their copy only kept the picture where the finger stopped and sent nothing); an
// Open / Close from elsewhere (the board bar, All ON) that is refused or unanswered puts the picture back (the truth
// wins); TalkBack names the three buttons and hears the curtain's state; a tap on the picture is Stop also while our
// own command waits; the page is chosen by [isCurtainOnlyNode].
// 1.10.0 (31-Oct-2026, review R-1): a drag that ends while nothing can be sent (the link dropped, or Stop went out under
// the finger) puts the picture back where the drag began, and the page keeps following the curtain's status.

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/kipl_contract.dart';
import '../../mesh/kipl_level_map.dart';
import '../../theme/app_theme.dart';
import '../../theme/curtain_styles.dart';
import '../../theme/device_details_styles.dart';
import '../components/board_attention.dart';
import '../components/board_on_off_bar.dart';
import '../components/identify_action.dart';
import '../components/move_board_sheet.dart';
import '../components/node_actions.dart';
import '../components/node_health_banner.dart';
import '../components/pressable_feedback.dart';
import 'curtain_scene.dart';
import 'node_diagnostics_screen.dart';

/// A curtain tile: Open / Stop / Close (a curtain with a Level) or a curtain device type.
bool isCurtainTile(LampElement l) => l.hasCurtainButtons || l.deviceType == kDevCurtain;

/// The board gets this curtain page: every one of its devices is a curtain (Keetronics 1.7.0+9 copy: curtains on a
/// mixed board are full-width curtain blocks on the 2M page). 1.7.0 (review R1-3): from the board's devices only -
/// V2 also took any board NAMED "...curtain..." (a 2M renamed "Curtain lights" showed "No curtain controls found").
bool isCurtainOnlyNode(List<LampElement> lamps) => lamps.isNotEmpty && lamps.every(isCurtainTile);

/// The dedicated Curtain Node Detail View.
class CurtainNodeDetailView extends StatelessWidget {
  const CurtainNodeDetailView({super.key, required this.node, this.actionContext});

  final ProvisionedMeshNode node;

  /// R1-1: the context Re-add / Reset / Delete / Move run on - DeviceDetailScreen's, which lives as long as the
  /// route (this page is replaced by the "reset" page while such a flow still runs, and its dialogs would be lost).
  final BuildContext? actionContext;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final displayName = c.getNodeDisplayName(node.uuid);
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    final nodeLamps = c.lampsOfNode(node.uuid);
    final banner = c.bannerOf(node.uuid);
    final removed = c.isNodeReset(node.uuid);
    final kipl = !removed && c.isKiplBoard(node.uuid);

    // 1.10.0: only curtains reach this page ([isCurtainOnlyNode]) - V2's "OTHER DEVICES" list could no longer show
    final curtainLamps = nodeLamps.where(isCurtainTile).toList();
    final isMultiCurtain = curtainLamps.length > 1;

    return CurtainStyles.wrapWithClampedMediaQuery(
      context,
      Scaffold(
        backgroundColor: CurtainStyles.pageBackground,
        appBar: _CurtainAppBar(
          actionContext: actionContext,
          node: node,
          displayName: displayName,
          kipl: kipl,
        ),
        bottomNavigationBar: removed || !hasBoardOnOffBar(c, node.uuid)
            ? null
            : BoardOnOffBar(
                nodeUuid: node.uuid,
                buttonStyle: DeviceDetailsTypography.bottomOnOffStyle,
              ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: CurtainStyles.contentMaxWidth),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: CurtainStyles.sideMargin,
                  vertical: 12.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Health banner if present
                    if (banner != null) ...[
                      // 1.7.0: with its Re-add / Finish setup button (V2 hid it: no onAction)
                      NodeHealthBanner(
                        banner: banner,
                        busy: c.isProvisioning,
                        onAction: () => runBannerAction(context, c, node.uuid, banner.action),
                      ),
                      const SizedBox(height: CurtainStyles.blockGap),
                    ],
                    // 1.7.0 (review R1-2): the room link / chain problems with Retry - nothing when all is well
                    BoardAttentionLines(
                      nodeUuid: node.uuid,
                      textStyle: CurtainStyles.captionStyle,
                      padding: const EdgeInsets.only(bottom: CurtainStyles.blockGap),
                    ),

                    // Single curtain: show large layout
                    if (!isMultiCurtain && curtainLamps.isNotEmpty) ...[
                      CurtainBlock(
                        key: ValueKey('curtain-block-${curtainLamps.first.elementAddress}'),
                        lamp: curtainLamps.first,
                        nodeUuid: node.uuid,
                        linkUp: linkUp,
                        isCompact: false,
                      ),
                    ]
                    // Multiple curtains: show each curtain card directly without board header
                    else if (isMultiCurtain) ...[
                      for (int i = 0; i < curtainLamps.length; i++) ...[
                        if (i > 0) const SizedBox(height: CurtainStyles.blockGap),
                        CurtainBlock(
                          key: ValueKey('curtain-block-${curtainLamps[i].elementAddress}'),
                          lamp: curtainLamps[i],
                          nodeUuid: node.uuid,
                          linkUp: linkUp,
                          isCompact: true,
                        ),
                      ],
                    ]
                    else ...[
                      // Fallback if no curtain devices found (DeviceDetailScreen opens this page only for curtains)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
                        child: Center(
                          child: Text(
                            removed
                                ? 'This board was reset.'
                                : 'No curtain controls found for this board.',
                            textAlign: TextAlign.center,
                            style: CurtainStyles.captionStyle.copyWith(fontStyle: FontStyle.italic),
                          ),
                        ),
                      ),
                    ],

                    if (!linkUp && nodeLamps.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Not connected to a board of this network - the controls work once connected.',
                        textAlign: TextAlign.center,
                        style: CurtainStyles.captionStyle.copyWith(color: CurtainStyles.secondaryColor),
                      ),
                    ],

                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// App Bar
// =============================================================================

class _CurtainAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _CurtainAppBar({
    required this.node,
    required this.displayName,
    required this.kipl,
    this.actionContext,
  });

  final ProvisionedMeshNode node;
  final String displayName;
  final bool kipl;
  final BuildContext? actionContext;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final c = context.read<MeshController>();

    return AppBar(
      backgroundColor: CurtainStyles.pageBackground,
      elevation: 0,
      centerTitle: true,
      leading: SizedBox(
        width: CurtainStyles.minHitTarget,
        height: CurtainStyles.minHitTarget,
        child: IconButton(
          icon: const Icon(Icons.arrow_back, color: CurtainStyles.textColor, size: 24),
          onPressed: () => Navigator.pop(context),
          tooltip: 'Back',
        ),
      ),
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              displayName,
              overflow: TextOverflow.ellipsis,
              style: CurtainStyles.titleStyle,
            ),
          ),
          SizedBox(
            width: CurtainStyles.minHitTarget,
            height: CurtainStyles.minHitTarget,
            child: IconButton(
              icon: const Icon(Icons.edit_outlined, size: 18, color: CurtainStyles.secondaryColor),
              onPressed: () => renameNode(context, c, node.uuid, displayName),
              tooltip: renameNodeTitle(c, node.uuid),
            ),
          ),
        ],
      ),
      actions: [
        if (kipl)
          SizedBox(
            width: CurtainStyles.minHitTarget,
            height: CurtainStyles.minHitTarget,
            child: IdentifyButton(nodeUuid: node.uuid),
          ),
        SizedBox(
          width: CurtainStyles.minHitTarget,
          height: CurtainStyles.minHitTarget,
          child: PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: CurtainStyles.textColor, size: 24),
            padding: EdgeInsets.zero,
            tooltip: 'Options',
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onSelected: (value) async {
              // review R1-1: the board actions on DeviceDetailScreen's context (this page may be replaced meanwhile)
              final actions = actionContext != null && actionContext!.mounted ? actionContext! : context;
              switch (value) {
                case 'diagnostics':
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => NodeDiagnosticsScreen(nodeUuid: node.uuid)),
                  );
                case 'move':
                  await showMoveBoardSheet(
                    actions,
                    c,
                    node.uuid,
                    theme: Theme.of(context),
                    styles: const MoveBoardSheetStyles(
                      titleStyle: CurtainStyles.titleStyle,
                      subtitleStyle: CurtainStyles.subtitleStyle,
                      secondaryStyle: CurtainStyles.secondaryStyle,
                      captionStyle: CurtainStyles.captionStyle,
                      bodyStyle: CurtainStyles.bodyStyle,
                      labelStyle: CurtainStyles.captionStyle,
                    ),
                  );
                case 'readd':
                  await reAddNode(actions, c, node.uuid);
                case 'reset':
                  await confirmAndRemoveNode(actions, c, node.uuid);
                case 'delete':
                  if (await handleDeleteNode(actions, c, node.uuid) && actions.mounted) {
                    Navigator.pop(actions);
                  }
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'diagnostics',
                child: Row(children: const [
                  Icon(Icons.analytics_outlined, size: 18, color: AppColors.deepCharcoal),
                  SizedBox(width: 8),
                  Text('Diagnostics', style: CurtainStyles.captionStyle),
                ]),
              ),
              PopupMenuItem(
                value: 'move',
                child: Row(children: const [
                  Icon(Icons.drive_file_move_outlined, size: 18, color: AppColors.deepCharcoal),
                  SizedBox(width: 8),
                  Text('Move to room...', style: CurtainStyles.captionStyle),
                ]),
              ),
              PopupMenuItem(
                value: 'readd',
                child: Row(children: const [
                  Icon(Icons.refresh_outlined, size: 18, color: AppColors.deepCharcoal),
                  SizedBox(width: 8),
                  Text('Re-add board...', style: CurtainStyles.captionStyle),
                ]),
              ),
              PopupMenuItem(
                value: 'reset',
                child: Row(children: const [
                  Icon(Icons.restart_alt_outlined, size: 18, color: AppColors.dangerRed),
                  SizedBox(width: 8),
                  Text('Reset board...', style: TextStyle(fontSize: 12, color: AppColors.dangerRed)),
                ]),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Row(children: const [
                  Icon(Icons.delete_outline, size: 18, color: AppColors.dangerRed),
                  SizedBox(width: 8),
                  Text('Delete from app', style: TextStyle(fontSize: 12, color: AppColors.dangerRed)),
                ]),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Curtain Block (Header Card + Scene + Controls)
// =============================================================================

class CurtainBlock extends StatefulWidget {
  const CurtainBlock({
    super.key,
    required this.lamp,
    required this.nodeUuid,
    required this.linkUp,
    required this.isCompact,
  });

  final LampElement lamp;
  final String nodeUuid;
  final bool linkUp;
  final bool isCompact;

  @override
  State<CurtainBlock> createState() => _CurtainBlockState();
}

class _CurtainBlockState extends State<CurtainBlock> with SingleTickerProviderStateMixin {
  // 1.7.0: commands in flight (a Stop may go out while an Open / Close still waits for its answer)
  int _pendingCount = 0;
  bool get _isPending => _pendingCount > 0;

  // 1.7.0: where a drag of a handle started, and where the picture was before the last Open / Close (put back when
  // the board refuses the command or does not answer)
  double? _dragStart;
  double? _restorePos;

  // R2-3: where the picture was heading when a drag began (an Open / Close still being drawn)
  double? _dragMotionTarget;
  // R2-3: where the last confirmed motion goes - a refused command returns the picture to it
  double? _motionTarget;

  // 1.10.0: a finger is on a handle - a target of elsewhere does not move the picture under it
  bool _dragging = false;

  // 1.10.0: where the picture was when an Open / Close of elsewhere (the board bar, All ON, a scene) began - put back
  // when that target ends unconfirmed while the curtain's truth is not moving (the truth wins, as for our buttons)
  double? _externalFrom;
  late final ValueNotifier<double> _positionNotifier;
  late final AnimationController _animController;
  Animation<double>? _animation;

  bool _isMovingOpen = false;
  bool _isMovingClose = false;

  int? _lastKnownCurtainState;
  int? _lastKnownPendingValue;
  int? _lastKnownLevel;

  @override
  void initState() {
    super.initState();
    final initialPos = _initialPositionForLamp(widget.lamp);
    _positionNotifier = ValueNotifier<double>(initialPos);
    _lastKnownCurtainState = widget.lamp.curtainState;
    _lastKnownPendingValue = widget.lamp.pendingValue;
    _lastKnownLevel = widget.lamp.level;

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );

    _animController.addListener(() {
      if (_animation != null) {
        _positionNotifier.value = _animation!.value;
      }
    });

    _animController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        if (mounted) {
          setState(() {
            _isMovingOpen = false;
            _isMovingClose = false;
          });
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant CurtainBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lamp.elementAddress != oldWidget.lamp.elementAddress) {
      _animController.stop();
      _positionNotifier.value = _initialPositionForLamp(widget.lamp);
      _isMovingOpen = false;
      _isMovingClose = false;
      _lastKnownCurtainState = widget.lamp.curtainState;
      _lastKnownPendingValue = widget.lamp.pendingValue;
      _lastKnownLevel = widget.lamp.level;
      _externalFrom = null;
      return;
    }

    final currentCurtainState = widget.lamp.curtainState;
    final currentPending = widget.lamp.pendingValue;
    final currentLevel = widget.lamp.level;
    final previousPending = _lastKnownPendingValue;

    final stateChanged = currentCurtainState != _lastKnownCurtainState;
    final pendingChanged = currentPending != previousPending;
    final levelChanged = currentLevel != _lastKnownLevel;

    _lastKnownCurtainState = currentCurtainState;
    _lastKnownPendingValue = currentPending;
    _lastKnownLevel = currentLevel;

    // 1.10.0: the finger leads while it is on a handle (the drag's end sends its own Open / Close)
    if (_dragging) return;

    bool isMotion(int? v) => v == kCurtainOpen || v == kCurtainClose;
    if (pendingChanged) {
      if (isMotion(currentPending) && _pendingCount == 0) {
        // 1.10.0: a target of elsewhere (not this block's own command): remember where the picture was
        _externalFrom ??= _positionNotifier.value;
      } else if (currentPending == null && isMotion(previousPending) && _externalFrom != null) {
        final from = _externalFrom!;
        _externalFrom = null;
        // refused / unanswered and the curtain is not moving: the picture goes back (truth wins)
        if (currentCurtainState != previousPending && !isMotion(currentCurtainState)) {
          _animController.stop();
          _positionNotifier.value = from;
          if (_isMovingOpen || _isMovingClose) {
            setState(() {
              _isMovingOpen = false;
              _isMovingClose = false;
            });
          }
          return;
        }
      } else if (currentPending == null) {
        _externalFrom = null;
      }
    }

    final isOpeningCommand = currentPending == kCurtainOpen ||
        (currentCurtainState == kCurtainOpen && (stateChanged || pendingChanged || levelChanged));
    final isClosingCommand = currentPending == kCurtainClose ||
        (currentCurtainState == kCurtainClose && (stateChanged || pendingChanged || levelChanged));

    if (isOpeningCommand && !_isMovingOpen) {
      _animateTo(0.0, opening: true);
    } else if (isClosingCommand && !_isMovingClose) {
      _animateTo(1.0, opening: false);
    } else if (currentCurtainState == kCurtainStop && _animController.isAnimating) {
      _animController.stop();
      if (_isMovingOpen || _isMovingClose) {
        setState(() {
          _isMovingOpen = false;
          _isMovingClose = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    _positionNotifier.dispose();
    super.dispose();
  }

  double _initialPositionForLamp(LampElement lamp) {
    if (lamp.curtainState == kCurtainOpen) return 0.0;
    if (lamp.curtainState == kCurtainClose) return 1.0;
    return lamp.displayOn ? 0.0 : 1.0;
  }

  void _animateTo(double target, {required bool opening}) {
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _animController.stop();
      _positionNotifier.value = target;
      setState(() {
        _isMovingOpen = false;
        _isMovingClose = false;
      });
      return;
    }

    final current = _positionNotifier.value;
    if ((current - target).abs() < 0.005) {
      _positionNotifier.value = target;
      if (_isMovingOpen || _isMovingClose) {
        setState(() {
          _isMovingOpen = false;
          _isMovingClose = false;
        });
      }
      return;
    }

    final distance = (target - current).abs();
    final durationMs = (3000 * distance).clamp(600, 3000).toInt();

    setState(() {
      _isMovingOpen = opening;
      _isMovingClose = !opening;
    });

    _animController.stop();
    _animController.duration = Duration(milliseconds: durationMs);
    _animation = Tween<double>(begin: current, end: target).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );
    _animController.forward(from: 0.0);
  }

  // R2-2: [restore] = where the picture goes back to if the board refuses (a drag: where it began)
  void _handleOpen({double? restore}) {
    if (!widget.linkUp || _isPending) return;
    _restorePos = restore ?? _positionNotifier.value;
    _animateTo(0.0, opening: true);
    _sendCommand(kCurtainOpen);
  }

  void _handleClose({double? restore}) {
    if (!widget.linkUp || _isPending) return;
    _restorePos = restore ?? _positionNotifier.value;
    _animateTo(1.0, opening: false);
    _sendCommand(kCurtainClose);
  }

  void _handleStop() {
    _animController.stop();
    // 1.10.0 (review R-1): Stop under a finger on a handle ends the drawn motion too (the drag's end does not resume it)
    _dragMotionTarget = null;
    setState(() {
      _isMovingOpen = false;
      _isMovingClose = false;
    });
    _sendCommand(kCurtainStop);
  }

  /// 1.7.0: where the drag began - before the scene applied any of its moves (a quick drag is one update). R2-3: the
  /// target of a motion still being drawn is taken before Keetronics' stop of the animation.
  void _handleDragStart(double startPos) {
    _dragStart = startPos;
    _dragMotionTarget = _animController.isAnimating ? _currentTarget : null;
    _dragging = true;
    _animController.stop();
  }

  /// R2-3: the target of the animation that runs (0.0 open, 1.0 closed), else null.
  double? get _currentTarget => _isMovingOpen ? 0.0 : (_isMovingClose ? 1.0 : null);

  void _handleDragUpdate(double newPos) {
    _animController.stop();
    if (_isMovingOpen || _isMovingClose) {
      setState(() {
        _isMovingOpen = false;
        _isMovingClose = false;
      });
    }
    _positionNotifier.value = newPos;
  }

  /// 1.7.0 (restored in 1.10.0): a drag of a handle opens or closes the curtain the way it was dragged - the motor
  /// knows Open / Stop / Close only (Level +32767 / 0 / -32768), so it runs to its end and the picture follows it
  /// there. V2 sent Stop at every drag end, and the Keetronics 1.7.0+9 copy sent nothing: the motor did nothing while
  /// the picture showed the curtain moved.
  void _handleDragEnd(double finalPos) {
    final start = _dragStart ?? finalPos;
    _dragStart = null;
    _dragging = false;
    _animController.stop();
    final end = finalPos.clamp(0.0, 1.0);
    setState(() {
      _isMovingOpen = false;
      _isMovingClose = false;
    });
    final moved = end - start;
    final heading = _dragMotionTarget;
    _dragMotionTarget = null;
    // 1.10.0 (review R-1): the link dropped or a command went out while the finger was on a handle - nothing can be
    // sent, so the picture goes back to where the drag began and a motion that was being drawn goes on (truth wins)
    if (!widget.linkUp || _isPending) {
      _positionNotifier.value = start;
      if (heading != null) _animateTo(heading, opening: heading == 0.0);
      return;
    }
    // R2-2: the picture goes on from where the finger left it (it does not jump back to the start first)
    if (moved <= -0.03) {
      _handleOpen(restore: start);
    } else if (moved >= 0.03) {
      _handleClose(restore: start);
    } else {
      // a touch without a real move: nothing is sent; R2-3: a motion that was being drawn goes on
      _positionNotifier.value = start;
      if (heading != null) _animateTo(heading, opening: heading == 0.0);
    }
  }

  Future<void> _sendCommand(int command) async {
    // 1.7.0: Stop always goes out, even while an Open / Close waits for its answer (V2 dropped it for up to 4 s)
    if (!widget.linkUp || (_isPending && command != kCurtainStop)) return;
    setState(() => _pendingCount++);
    final c = context.read<MeshController>();
    try {
      final ok = await setLampValue(context, c, widget.lamp, command);
      if (ok && command != kCurtainStop) _motionTarget = command == kCurtainOpen ? 0.0 : 1.0;
      if (ok && command == kCurtainStop) _motionTarget = null;
      // 1.7.0: a refused / unanswered Open or Close: the picture goes back to where it was (V2 kept it moved);
      // R2-3: when an earlier confirmed motion is still under way, it goes on towards that one's end
      if (!ok && mounted && command != kCurtainStop && _restorePos != null) {
        _animController.stop();
        _positionNotifier.value = _restorePos!;
        setState(() {
          _isMovingOpen = false;
          _isMovingClose = false;
        });
        final previous = _motionTarget;
        if (previous != null && (previous - _restorePos!).abs() > 0.005) {
          _animateTo(previous, opening: previous == 0.0);
        }
      }
    } finally {
      if (mounted) {
        setState(() => _pendingCount--);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lamp = widget.lamp;
    final state = lamp.curtainState ?? kCurtainStop;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Header Card (name and rename; the state for TalkBack only - Keetronics removed the visible status)
        _CurtainHeaderCard(lamp: lamp),

        const SizedBox(height: 12),

        // 2. Interactive Curtain Scene (smooth visual animation & drag)
        CurtainScene(
          key: ValueKey('curtain-scene-${lamp.elementAddress}'),
          lamp: lamp,
          enabled: widget.linkUp && !_isPending,
          // 1.10.0: a tap on the picture is Stop also while our Open / Close waits (as the Stop button, R2-1)
          stopEnabled: widget.linkUp,
          isCompact: widget.isCompact,
          positionNotifier: _positionNotifier,
          onOpen: _handleOpen,
          onStop: _handleStop,
          onClose: _handleClose,
          onDragStart: _handleDragStart,
          onDragUpdate: _handleDragUpdate,
          onDragEnd: _handleDragEnd,
        ),

        const SizedBox(height: 14),

        // 3. Three Equal Standardized Action Buttons: Open | Stop | Close (R2-10: not dimmed as a whole while a
        // command runs - Open and Close show their own disabled state, Stop stays usable and looks it)
        _CurtainControlRow(
          elementAddress: lamp.elementAddress,
          curtainLabel: lamp.label.isNotEmpty ? lamp.label : 'Curtain',
          curtainState: state,
          isMovingOpen: _isMovingOpen,
          isMovingClose: _isMovingClose,
          enabled: widget.linkUp && !_isPending,
          stopEnabled: widget.linkUp,
          dimOpenClose: _isPending,
          onOpen: _handleOpen,
          onStop: _handleStop,
          onClose: _handleClose,
        ),
      ],
    );
  }
}

// =============================================================================
// Curtain Header Card (name + rename, NO address; 1.10.0: the state is spoken, not shown - Keetronics' look)
// =============================================================================

class _CurtainHeaderCard extends StatelessWidget {
  const _CurtainHeaderCard({required this.lamp});

  final LampElement lamp;

  @override
  Widget build(BuildContext context) {
    final c = context.read<MeshController>();
    final name = lamp.label.isNotEmpty ? lamp.label : 'Curtain';

    return Container(
      decoration: BoxDecoration(
        color: CurtainStyles.cardBackground,
        borderRadius: BorderRadius.circular(CurtainStyles.cardRadius),
        boxShadow: CurtainStyles.cardShadow,
      ),
      padding: const EdgeInsets.all(14.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // 45x45 box with the drawn CurtainIcon1.svg path (~73% of the box)
          Container(
            width: 45,
            height: 45,
            decoration: BoxDecoration(
            //  color: CurtainStyles.primaryOrangeTint,
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: const _CurtainIconSvg(
              size: 33,
            ),
          ),

          const SizedBox(width: 14),

          // Name and edit action (vertically centered against the 45x45 icon box)
          Expanded(
            child: Row(
              children: [
                Flexible(
                  // 1.10.0: TalkBack hears the curtain's state (the truth: "Opening", "Stopped (last: open)" ...)
                  child: Semantics(
                    label: '$name, ${lamp.statusLine}',
                    excludeSemantics: true,
                    child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Segoe UI',
                      fontFamilyFallback: CurtainStyles.fontFamilyFallback,
                      fontSize: 23,
                      fontWeight: FontWeight.w400,
                      color: CurtainStyles.textColor,
                      height: 1.3,
                    ),
                  ),
                  ),
                ),
                const SizedBox(width: 2),
                Semantics(
                  button: true,
                  label: 'Rename $name',
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => renameLamp(context, c, lamp),
                    child: const Padding(
                      padding: EdgeInsets.all(4.0),
                      child: Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: CurtainStyles.secondaryColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Curtain Control Row (Open | Stop | Close)
// Equal 3 buttons, single-line text in FittedBox, standard Material rounded icons.
// =============================================================================

class _CurtainControlRow extends StatelessWidget {
  const _CurtainControlRow({
    required this.elementAddress,
    required this.curtainLabel,
    required this.curtainState,
    required this.isMovingOpen,
    required this.isMovingClose,
    required this.enabled,
    required this.onOpen,
    required this.onStop,
    required this.onClose,
    bool? stopEnabled,
    this.dimOpenClose = false,
  }) : stopEnabled = stopEnabled ?? enabled;

  /// R2-10: V2's 0.7 dimming while a command runs - on Open and Close only (Stop stays usable and looks it).
  final bool dimOpenClose;

  final int elementAddress;

  /// 1.10.0: the curtain's name in the buttons' TalkBack labels ("Open Curtain 1" - several curtains on one board).
  final String curtainLabel;
  final int curtainState;
  final bool isMovingOpen;
  final bool isMovingClose;
  final bool enabled;

  /// 1.7.0: Stop stays usable while an Open / Close is in flight.
  final bool stopEnabled;
  final VoidCallback onOpen;
  final VoidCallback onStop;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final bool isMoving = isMovingOpen || isMovingClose;
    final bool openSelected = isMovingOpen || (!isMoving && curtainState == kCurtainOpen);
    final bool closeSelected = isMovingClose || (!isMoving && curtainState == kCurtainClose);
    final bool stopSelected = !isMoving && (curtainState == kCurtainStop || (!openSelected && !closeSelected));

    return Row(
      children: [
        Expanded(
          child: Opacity(
            opacity: dimOpenClose ? 0.70 : 1.0,
            child: _CurtainButton(
              key: Key('curtain-btn-open-$elementAddress'),
              label: '',
              semanticLabel: 'Open $curtainLabel',
              isSelected: openSelected,
              enabled: enabled,
              onPressed: onOpen,
              icon: Icons.unfold_more_rounded,
              iconRotationTurns: 1,
              iconSize: 31.0,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _CurtainButton(
            key: Key('curtain-btn-stop-$elementAddress'),
            label: '',
            semanticLabel: 'Stop $curtainLabel',
            isSelected: stopSelected,
            enabled: stopEnabled,
            onPressed: onStop,
            icon: Icons.stop_rounded,
            iconRotationTurns: 0,
            iconSize: 31.0,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Opacity(
            opacity: dimOpenClose ? 0.70 : 1.0,
            child: _CurtainButton(
              key: Key('curtain-btn-close-$elementAddress'),
              label: '',
              semanticLabel: 'Close $curtainLabel',
              isSelected: closeSelected,
              enabled: enabled,
              onPressed: onClose,
              icon: Icons.unfold_less_rounded,
              iconRotationTurns: 1,
              iconSize: 31.0,
            ),
          ),
        ),
      ],
    );
  }
}

class _CurtainButton extends StatelessWidget {
  const _CurtainButton({
    super.key,
    required this.label,
    required this.isSelected,
    required this.enabled,
    required this.onPressed,
    required this.icon,
    this.semanticLabel,
    this.iconSize = 30.0, // the size of the Open / Stop / Close icons
    this.iconRotationTurns = 0,
  });

  final String label;

  /// 1.10.0: what TalkBack reads for an icon-only button (Keetronics' buttons have no visible label).
  final String? semanticLabel;
  final bool isSelected;
  final bool enabled;
  final VoidCallback onPressed;
  final IconData icon;
  final double iconSize;
  final int iconRotationTurns;

  @override
  Widget build(BuildContext context) {
    final fgColor = isSelected ? AppColors.pureWhite : AppColors.deepCharcoal;
    final bgColor = isSelected ? AppColors.actionOrange : AppColors.pureWhite;
    final borderColor = isSelected ? AppColors.actionOrange : const Color(0xFFEFE8DE);

    return PressableFeedback(
      onTap: enabled ? onPressed : null,
      pressedScale: 0.96,
      borderRadius: BorderRadius.circular(CurtainStyles.buttonRadius),
      semanticLabel: semanticLabel ?? (label.isEmpty ? null : label),
      selected: isSelected,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(CurtainStyles.buttonRadius),
          border: Border.all(color: borderColor, width: 1.0),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: Color(0x33F56A00),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ]
              : const [
                  BoxShadow(
                    color: Color(0x08000000),
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (iconRotationTurns != 0)
                RotatedBox(
                  quarterTurns: iconRotationTurns,
                  child: Icon(icon, size: iconSize, color: fgColor),
                )
              else
                Icon(icon, size: iconSize, color: fgColor),
              // 1.10.0: the gap and the text only with a label (the empty ones put the icon 3 dp off centre)
              if (label.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: CurtainStyles.buttonLabelStyle.copyWith(
                    color: fgColor,
                    fontSize: 15,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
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

// =============================================================================
// Vector SVG Renderer for CurtainIcon1.svg
// =============================================================================

class _CurtainIconSvg extends StatelessWidget {
  const _CurtainIconSvg({
    this.size = 38.0,
  });

  final double size;
  static const Color color = Color(0xFF2B2A29);

  static Path? _cachedPath;

  static Path _getPath() {
    if (_cachedPath != null) return _cachedPath!;
    final path = Path();
    path.fillType = PathFillType.evenOdd;

    const d = "M2.8 2.17c0.14,0.06 0.24,0.2 0.24,0.36l0 14.65c0,0.22 -0.18,0.4 -0.4,0.4 -0.22,0 -0.4,-0.18 -0.4,-0.4l0 -14.65c0,-0.16 0.1,-0.3 0.24,-0.36l0 -0.89 -0.82 0c-0.14,0.29 -0.44,0.49 -0.79,0.49 -0.48,0 -0.87,-0.39 -0.87,-0.87l0 -0.03c0,-0.48 0.39,-0.87 0.87,-0.87 0.34,0 0.64,0.2 0.79,0.49l0.82 0 0 -0.21c0,-0.09 0.07,-0.16 0.16,-0.16 0.09,0 0.16,0.07 0.16,0.16l0 0.21 1.27 0 0 -0.21c0,-0.09 0.07,-0.16 0.16,-0.16 0.09,0 0.16,0.07 0.16,0.16l0 0.21 1.27 0 0 -0.21c0,-0.09 0.07,-0.16 0.16,-0.16 0.09,0 0.16,0.07 0.16,0.16l0 0.21 6.04 0 0 -0.21c0,-0.09 0.07,-0.16 0.16,-0.16 0.09,0 0.16,0.07 0.16,0.16l0 0.21 1.27 0 0 -0.21c0,-0.09 0.07,-0.16 0.16,-0.16 0.09,0 0.16,0.07 0.16,0.16l0 0.21 1.27 0 0 -0.21c0,-0.09 0.07,-0.16 0.16,-0.16 0.09,0 0.16,0.07 0.16,0.16l0 0.21 0.83 0c0.15,-0.28 0.44,-0.48 0.78,-0.48 0.48,0 0.87,0.39 0.87,0.87 0,0.48 -0.39,0.87 -0.87,0.87 -0.34,0 -0.63,-0.19 -0.78,-0.48l-0.83 0 0 0.89c0.14,0.06 0.24,0.2 0.24,0.36l0 14.65c0,0.22 -0.18,0.4 -0.4,0.4 -0.22,0 -0.4,-0.18 -0.4,-0.4l0 -14.65c0,-0.16 0.1,-0.3 0.24,-0.36l0 -0.89 -1.27 0 0 0.89c0.14,0.06 0.24,0.2 0.24,0.36l0 14.65c0,0.22 -0.18,0.4 -0.4,0.4 -0.22,0 -0.4,-0.18 -0.4,-0.4l0 -14.65c0,-0.16 0.1,-0.3 0.24,-0.36l0 -0.89 -1.27 0 0 0.89c0.14,0.06 0.24,0.2 0.24,0.36l0 14.65c0,0.22 -0.18,0.4 -0.4,0.4 -0.22,0 -0.4,-0.18 -0.4,-0.4l0 -14.65c0,-0.16 0.1,-0.3 0.24,-0.36l0 -0.89 -6.04 0 0 0.89c0.14,0.06 0.24,0.2 0.24,0.36l0 14.65c0,0.22 -0.18,0.4 -0.4,0.4 -0.22,0 -0.4,-0.18 -0.4,-0.4l0 -14.65c0,-0.16 0.1,-0.3 0.24,-0.36l0 -0.89 -1.27 0 0 0.89c0.14,0.06 0.24,0.2 0.24,0.36l0 14.65c0,0.22 -0.18,0.4 -0.4,0.4 -0.22,0 -0.4,-0.18 -0.4,-0.4l0 -14.65c0,-0.16 0.1,-0.3 0.24,-0.36l0 -0.89 -1.27 0 0 0.89z";

    final tokens = <String>[];
    final regex = RegExp(r'([a-zA-Z]|[-+]?(?:\d*\.\d+|\d+)(?:[eE][-+]?\d+)?)');
    for (final match in regex.allMatches(d)) {
      tokens.add(match.group(0)!);
    }

    int i = 0;
    String cmd = '';
    bool isCmd(String s) => RegExp(r'^[a-zA-Z]$').hasMatch(s);

    while (i < tokens.length) {
      if (isCmd(tokens[i])) {
        cmd = tokens[i++];
      }
      switch (cmd) {
        case 'M':
          final x = double.parse(tokens[i++]);
          final y = double.parse(tokens[i++]);
          path.moveTo(x, y);
          while (i < tokens.length && !isCmd(tokens[i])) {
            path.lineTo(double.parse(tokens[i++]), double.parse(tokens[i++]));
          }
          break;
        case 'l':
          while (i < tokens.length && !isCmd(tokens[i])) {
            final dx = double.parse(tokens[i++]);
            final dy = double.parse(tokens[i++]);
            path.relativeLineTo(dx, dy);
          }
          break;
        case 'c':
          while (i < tokens.length && !isCmd(tokens[i])) {
            final x1 = double.parse(tokens[i++]);
            final y1 = double.parse(tokens[i++]);
            final x2 = double.parse(tokens[i++]);
            final y2 = double.parse(tokens[i++]);
            final x = double.parse(tokens[i++]);
            final y = double.parse(tokens[i++]);
            path.relativeCubicTo(x1, y1, x2, y2, x, y);
          }
          break;
        case 'z':
        case 'Z':
          path.close();
          // 1.10.0: numbers after a close (not in the shipped path) are skipped - the loop always moves on
          while (i < tokens.length && !isCmd(tokens[i])) {
            i++;
          }
          break;
        default:
          i++;
      }
    }
    _cachedPath = path;
    return path;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CurtainSvgPainter(path: _getPath(), color: color),
      ),
    );
  }
}

class _CurtainSvgPainter extends CustomPainter {
  const _CurtainSvgPainter({required this.path, required this.color});

  final Path path;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    // CurtainIcon1.svg viewBox is 0 0 17.98 17.58
    final scale = math.min(size.width / 17.98, size.height / 17.58);
    final dx = (size.width - 17.98 * scale) / 2;
    final dy = (size.height - 17.58 * scale) / 2;
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CurtainSvgPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.path != path;
  }
}

