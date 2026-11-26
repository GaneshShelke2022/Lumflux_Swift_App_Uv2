// node_detail_widgets.dart
// Page-local UI widgets for KTH and Corridor node detail pages ONLY.
// UI-ONLY: Does NOT alter shared widgets, global themes, or other screens.
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-6): NodeControlRow.stateNote - a warning line under the
// row's state ("This panel is out of step"), in the row's own caption style.
// 1.9.0 review fix (30-Oct-2026, review lumflux_190 L190-12): NodeStatusTileItem.captionMaxLines - the KTH's Master
// tile lets its caption take a second line (360 dp at text scale 1.2 cut "... tap: every light on"); every other tile
// keeps one.
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 copy + our 1.9.0): their parameters (header without badge / icon tint, tile
// and row font sizes, rows without the On / Off line) next to ours (the Master tile's tap, caption lines - now 2 for
// every tile, their look -, the out-of-step note, drawn also when a row hides its On / Off); the header's pulse runs
// only while its Online badge shows; a tappable tile (the Master) is one TalkBack button, disabled while it waits;
// the rename tooltip names the board's kind.

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../../theme/node_detail_styles.dart';
import '../components/identify_action.dart';
import '../components/move_board_sheet.dart';
import '../components/node_actions.dart';
import 'node_diagnostics_screen.dart';

// =============================================================================
// Animations & Feedback
// =============================================================================

/// Page-local press scale feedback (scale down to 0.96 in 90ms easeOut, spring 180ms easeOutBack).
class NodeDetailPressable extends StatefulWidget {
  const NodeDetailPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? borderRadius;
  final bool enabled;

  @override
  State<NodeDetailPressable> createState() => _NodeDetailPressableState();
}

class _NodeDetailPressableState extends State<NodeDetailPressable> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      reverseDuration: const Duration(milliseconds: 180),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.96).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOut,
        reverseCurve: Curves.easeOutBack,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails _) {
    if (!widget.enabled) return;
    setState(() => _isPressed = true);
    _controller.forward();
  }

  void _handleTapUp(TapUpDetails _) {
    if (!widget.enabled) return;
    setState(() => _isPressed = false);
    _controller.reverse();
  }

  void _handleTapCancel() {
    if (!widget.enabled) return;
    setState(() => _isPressed = false);
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reducedMotion || !widget.enabled) {
      return GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        behavior: HitTestBehavior.opaque,
        child: widget.child,
      );
    }

    return GestureDetector(
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _scaleAnimation,
        builder: (context, child) {
          return Transform.scale(
            scale: _scaleAnimation.value,
            child: child,
          );
        },
        child: Stack(
          children: [
            widget.child,
            if (_isPressed)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: widget.borderRadius ?? BorderRadius.circular(NodeDetailStyles.kCardRadius),
                  child: Container(color: const Color(0x0A000000)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Slide + fade entrance on first build only (40ms stagger per index, 8px slide up).
class NodeDetailStaggeredEntrance extends StatefulWidget {
  const NodeDetailStaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  State<NodeDetailStaggeredEntrance> createState() => _NodeDetailStaggeredEntranceState();
}

class _NodeDetailStaggeredEntranceState extends State<NodeDetailStaggeredEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );

    _fadeAnimation = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 8.0 / 600.0), // ~8px relative slide
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    final delay = Duration(milliseconds: widget.index * 40);
    Future.delayed(delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reducedMotion) return widget.child;

    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(
        position: _slideAnimation,
        child: widget.child,
      ),
    );
  }
}

// =============================================================================
// App Bar
// =============================================================================

class NodeDetailAppBar extends StatelessWidget implements PreferredSizeWidget {
  const NodeDetailAppBar({
    super.key,
    required this.node,
    required this.displayName,
    required this.onBack,
    this.actionContext,
  });

  final ProvisionedMeshNode node;
  final String displayName;
  final VoidCallback onBack;

  /// R1-1: the context Re-add / Reset / Delete / Move run on - DeviceDetailScreen's, which lives as long as the
  /// route (this page is replaced by the "reset" page while such a flow still runs, and its dialogs would be lost).
  final BuildContext? actionContext;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final kipl = !c.isNodeReset(node.uuid) && c.isKiplBoard(node.uuid);
    final removed = c.isNodeReset(node.uuid);

    return AppBar(
      backgroundColor: NodeDetailStyles.pageBackground,
      elevation: 0,
      centerTitle: false,
      leading: SizedBox(
        width: NodeDetailStyles.kMinTapTarget,
        height: NodeDetailStyles.kMinTapTarget,
        child: IconButton(
          icon: const Icon(Icons.arrow_back, color: NodeDetailStyles.textColor, size: 24),
          onPressed: onBack,
          tooltip: 'Back',
        ),
      ),
      titleSpacing: 0,
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              displayName,
              overflow: TextOverflow.ellipsis,
              style: NodeDetailStyles.titleStyle,
            ),
          ),
          SizedBox(
            width: NodeDetailStyles.kMinTapTarget,
            height: NodeDetailStyles.kMinTapTarget,
            child: IconButton(
              icon: const Icon(Icons.edit_outlined, size: 20, color: NodeDetailStyles.secondaryColor),
              onPressed: () => renameNode(context, c, node.uuid, displayName),
              tooltip: renameNodeTitle(c, node.uuid),
            ),
          ),
        ],
      ),
      actions: [
        if (kipl)
          SizedBox(
            width: NodeDetailStyles.kMinTapTarget,
            height: NodeDetailStyles.kMinTapTarget,
            child: IdentifyButton(nodeUuid: node.uuid),
          ),
        SizedBox(
          width: NodeDetailStyles.kMinTapTarget,
          height: NodeDetailStyles.kMinTapTarget,
          child: PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: NodeDetailStyles.textColor, size: 24),
            padding: EdgeInsets.zero,
            tooltip: 'Options',
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onSelected: (value) async {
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
                    styles: const MoveBoardSheetStyles(
                      titleStyle: NodeDetailStyles.titleStyle,
                      subtitleStyle: NodeDetailStyles.subtitleStyle,
                      secondaryStyle: NodeDetailStyles.secondaryStyle,
                      captionStyle: NodeDetailStyles.captionStyle,
                      bodyStyle: NodeDetailStyles.bodyStyle,
                      labelStyle: NodeDetailStyles.bodyStyle,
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
                child: Row(children: [
                  const Icon(Icons.analytics_outlined, size: 18, color: NodeDetailStyles.textColor),
                  const SizedBox(width: 8),
                  Text('Diagnostics', style: NodeDetailStyles.bodyStyle),
                ]),
              ),
              if (!removed)
                PopupMenuItem(
                  value: 'move',
                  child: Row(children: [
                    const Icon(Icons.drive_file_move_outline, size: 18, color: NodeDetailStyles.textColor),
                    const SizedBox(width: 8),
                    Text('Move to room', style: NodeDetailStyles.bodyStyle),
                  ]),
                ),
              if (!removed)
                PopupMenuItem(
                  value: 'readd',
                  child: Row(children: [
                    const Icon(Icons.sync_rounded, size: 18, color: NodeDetailStyles.primaryOrange),
                    const SizedBox(width: 8),
                    Text('Re-add board', style: NodeDetailStyles.bodyStyle.copyWith(color: NodeDetailStyles.primaryOrange)),
                  ]),
                ),
              if (!removed)
                PopupMenuItem(
                  value: 'reset',
                  child: Row(children: [
                    const Icon(Icons.restart_alt, size: 18, color: AppColors.dangerRed),
                    const SizedBox(width: 8),
                    Text('Reset Node', style: NodeDetailStyles.bodyStyle.copyWith(color: AppColors.dangerRed)),
                  ]),
                ),
              PopupMenuItem(
                value: 'delete',
                child: Row(children: [
                  const Icon(Icons.delete_outline, size: 18, color: AppColors.dangerRed),
                  const SizedBox(width: 8),
                  Text('Delete Node', style: NodeDetailStyles.bodyStyle.copyWith(color: AppColors.dangerRed)),
                ]),
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

// =============================================================================
// Header Card
// =============================================================================

class NodeDetailHeaderCard extends StatefulWidget {
  const NodeDetailHeaderCard({
    super.key,
    required this.icon,
    required this.title,
    required this.addressText,
    required this.isOnline,
    this.roomName,
    this.roomLinkText,
    this.roomScenesText,
    this.showStatusBadge = true,
    this.showIconBackground = true,
    this.titleFontWeight,
  });

  final IconData icon;
  final String title;
  final String addressText;
  final bool isOnline;
  final String? roomName;
  final String? roomLinkText;
  final String? roomScenesText;
  final bool showStatusBadge;
  final bool showIconBackground;
  final FontWeight? titleFontWeight;

  @override
  State<NodeDetailHeaderCard> createState() => _NodeDetailHeaderCardState();
}

class _NodeDetailHeaderCardState extends State<NodeDetailHeaderCard> with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant NodeDetailHeaderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulse();
  }

  /// 1.10.0: the dot pulses only while it is drawn - the badge shows, the board is online, no reduced motion (the
  /// KTH page hides the badge: its ticker ran for the whole visit, and the page never settled).
  void _syncPulse() {
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final run = widget.showStatusBadge && widget.isOnline && !reducedMotion;
    if (run && !_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    } else if (!run && _pulseController.isAnimating) {
      _pulseController.stop();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Container(
      decoration: BoxDecoration(
        color: NodeDetailStyles.cardBackground,
        borderRadius: BorderRadius.circular(NodeDetailStyles.kCardRadius),
        boxShadow: NodeDetailStyles.cardShadow,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 52x52 icon tile
              Container(
                width: NodeDetailStyles.kHeaderIconTileSize,
                height: NodeDetailStyles.kHeaderIconTileSize,
                decoration: widget.showIconBackground
                    ? BoxDecoration(
                        color: NodeDetailStyles.primaryOrangeTint,
                        borderRadius: BorderRadius.circular(16),
                      )
                    : null,
                alignment: Alignment.center,
                child: Icon(
                  widget.icon,
                  size: 26,
                  color: NodeDetailStyles.primaryOrange,
                ),
              ),
              const SizedBox(width: 14),

              // Title and address line
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: NodeDetailStyles.subtitleStyle.copyWith(
                        fontWeight: widget.titleFontWeight ?? NodeDetailStyles.emphasisWeight,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.addressText,
                      style: NodeDetailStyles.secondaryStyle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (widget.showStatusBadge) ...[
                const SizedBox(width: 8),

                // Online / Offline pill
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: widget.isOnline ? NodeDetailStyles.successGreenTint : const Color(0xFFEEEEEE),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.isOnline && !reducedMotion)
                        AnimatedBuilder(
                          animation: _pulseController,
                          builder: (context, _) {
                            return Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: NodeDetailStyles.successGreen.withValues(
                                  alpha: 0.4 + (_pulseController.value * 0.6),
                                ),
                              ),
                            );
                          },
                        )
                      else
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: widget.isOnline ? NodeDetailStyles.successGreen : NodeDetailStyles.inactiveGrey,
                          ),
                        ),
                      const SizedBox(width: 6),
                      Text(
                        widget.isOnline ? 'Online' : 'Offline',
                        style: NodeDetailStyles.captionStyle.copyWith(
                          color: widget.isOnline ? NodeDetailStyles.successGreen : NodeDetailStyles.inactiveGrey,
                          fontWeight: NodeDetailStyles.emphasisWeight,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),

          // Extra metadata chips (Room, Room link, Room scenes)
          if (widget.roomName != null || widget.roomLinkText != null || widget.roomScenesText != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (widget.roomName != null && widget.roomName!.isNotEmpty)
                  _buildChip('Room: ${widget.roomName}', Icons.meeting_room_outlined),
                if (widget.roomLinkText != null && widget.roomLinkText!.isNotEmpty)
                  _buildChip(widget.roomLinkText!, Icons.link_rounded),
                if (widget.roomScenesText != null && widget.roomScenesText!.isNotEmpty)
                  _buildChip(widget.roomScenesText!, Icons.auto_awesome_outlined),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChip(String text, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: NodeDetailStyles.neutralOffBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: NodeDetailStyles.secondaryColor),
          const SizedBox(width: 4),
          // 1.7.0: a long room link text ("Room link: failed (0x02: ...) - tried again at the next connect") wraps
          // inside the chip instead of overflowing at 360 dp
          Flexible(
            child: Text(
              text,
              style: NodeDetailStyles.captionStyle.copyWith(fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Status Tiles & Group
// =============================================================================

class NodeStatusTileItem {
  const NodeStatusTileItem({
    required this.icon,
    required this.label,
    required this.value,
    required this.caption,
    required this.isActive,
    this.isWarning = false,
    this.onTap,
    this.tappable = false,
    this.valueMaxLines = 2,
    this.captionMaxLines = 2,
    this.iconColor,
    this.labelFontSize,
    this.valueFontSize,
    this.captionFontSize,
    this.valueFontWeight,
  });

  final IconData icon;
  final String label;
  final String value;
  final String caption;
  final bool isActive;
  final bool isWarning;

  /// 1.8.0 (L-93.6): a tile that does something when tapped (the Master tile); null = report only, as before.
  final VoidCallback? onTap;

  /// 1.10.0: a tile that is a button (the Master tile): TalkBack reads it as one, disabled while [onTap] is null (a
  /// press waits), and it does not play the press while disabled. False = a report tile (Keetronics' press look).
  final bool tappable;

  /// 1.10.0: the value's lines (the KTH's 21 px "needs panel firmware V0.9.0" needs 3 at text scale 1.2).
  final int valueMaxLines;

  /// The caption's lines - 2 for every tile (Keetronics 1.7.0+9 copy); 1.9.0 L190-12 needed 2 for the Master's.
  final int captionMaxLines;
  final Color? iconColor;
  final double? labelFontSize;
  final double? valueFontSize;
  final double? captionFontSize;
  final FontWeight? valueFontWeight;
}

class NodeStatusTilesGroup extends StatelessWidget {
  const NodeStatusTilesGroup({
    super.key,
    required this.tile1,
    this.tile2,
  });

  final NodeStatusTileItem tile1;
  final NodeStatusTileItem? tile2;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack = constraints.maxWidth < NodeDetailStyles.kStatusTileStackBreakpoint || tile2 == null;

        if (stack) {
          return Column(
            children: [
              NodeStatusTile(item: tile1),
              if (tile2 != null) ...[
                const SizedBox(height: 8),
                NodeStatusTile(item: tile2!),
              ],
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: NodeStatusTile(item: tile1)),
            const SizedBox(width: 12),
            Expanded(child: NodeStatusTile(item: tile2!)),
          ],
        );
      },
    );
  }
}

class NodeStatusTile extends StatelessWidget {
  const NodeStatusTile({
    super.key,
    required this.item,
  });

  final NodeStatusTileItem item;

  @override
  Widget build(BuildContext context) {
    final Color bgColor;
    final Color valueColor;

    if (item.isWarning) {
      bgColor = NodeDetailStyles.warningAmberTint;
      valueColor = NodeDetailStyles.warningAmber;
    } else if (item.isActive) {
      bgColor = NodeDetailStyles.successGreenTint;
      valueColor = NodeDetailStyles.successGreen;
    } else {
      bgColor = NodeDetailStyles.cardBackground;
      valueColor = NodeDetailStyles.inactiveGrey;
    }

    final tile = NodeDetailPressable(
      borderRadius: BorderRadius.circular(NodeDetailStyles.kCardRadius),
      onTap: item.onTap,
      enabled: !item.tappable || item.onTap != null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(NodeDetailStyles.kStatusTilePadding),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(NodeDetailStyles.kCardRadius),
          boxShadow: NodeDetailStyles.cardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top: Icon + Label
            Row(
              children: [
                Icon(
                  item.icon,
                  size: item.labelFontSize != null ? 18 : 16,
                  color: item.iconColor ?? NodeDetailStyles.secondaryColor,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.label,
                    style: NodeDetailStyles.secondaryStyle.copyWith(
                      fontSize: item.labelFontSize,
                      fontWeight: FontWeight.w400,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Value (own line, subtitle size 18, emphasis weight)
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: Text(
                item.value,
                key: ValueKey<String>(item.value),
                style: NodeDetailStyles.subtitleStyle.copyWith(
                  fontSize: item.valueFontSize,
                  fontWeight: item.valueFontWeight ?? NodeDetailStyles.emphasisWeight,
                  color: valueColor,
                ),
                maxLines: item.valueMaxLines,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 4),

            // Caption below (12-14pt secondary)
            Text(
              item.caption,
              style: NodeDetailStyles.captionStyle.copyWith(
                fontSize: item.captionFontSize,
                fontWeight: FontWeight.w400,
              ),
              maxLines: item.captionMaxLines,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
    if (!item.tappable) return tile;
    // 1.10.0 (OF-12): one node - label, value and caption - with the button role and its enabled state
    return MergeSemantics(
      child: Semantics(button: true, enabled: item.onTap != null, child: tile),
    );
  }
}

// =============================================================================
// Section Label
// =============================================================================

class NodeDetailSectionLabel extends StatelessWidget {
  const NodeDetailSectionLabel({
    super.key,
    required this.label,
    this.fontSize,
  });

  final String label;
  final double? fontSize;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 4, bottom: 2),
      child: Text(
        label.toUpperCase(),
        style: fontSize == null
            ? NodeDetailStyles.sectionLabelStyle
            : NodeDetailStyles.sectionLabelStyle.copyWith(
                fontSize: fontSize,
                fontWeight: FontWeight.w400,
              ),
      ),
    );
  }
}

// =============================================================================
// Custom Switch matching reference image
// =============================================================================

class NodeDetailSwitch extends StatelessWidget {
  const NodeDetailSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.isPending = false,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final bool isPending;

  @override
  Widget build(BuildContext context) {
    final trackColor = value ? NodeDetailStyles.primaryOrange : NodeDetailStyles.switchInactiveTrack;
    final thumbColor = value ? Colors.white : NodeDetailStyles.switchInactiveThumb;

    return Semantics(
      toggled: value,
      child: InkWell(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(24),
        child: Opacity(
          opacity: isPending ? 0.60 : 1.0,
          child: Container(
            width: NodeDetailStyles.kMinTapTarget + 8,
            height: NodeDetailStyles.kMinTapTarget,
            alignment: Alignment.center,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              width: 54,
              height: 30,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(15),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeInOut,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: thumbColor,
                    shape: BoxShape.circle,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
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
// Control Row & Card
// =============================================================================

class NodeControlRow extends StatelessWidget {
  const NodeControlRow({
    super.key,
    required this.icon,
    required this.name,
    required this.isOn,
    required this.onToggle,
    this.onRename,
    this.isPending = false,
    this.customIcon,
    this.stateNote,
    this.iconSize = 22,
    this.tileBoxSize,
    this.tileBorderRadius,
    this.nameFontSize,
    this.stateFontSize,
    this.stateFontWeight,
    this.alwaysPrimaryIcon = false,
    this.alwaysPrimaryTileTint = false,
    this.showIconBackground = true,
    this.showStateLabel = true,
  });

  final IconData icon;
  final String name;
  final bool isOn;
  final ValueChanged<bool> onToggle;
  final VoidCallback? onRename;
  final bool isPending;
  final Widget? customIcon;
  final double iconSize;
  final double? tileBoxSize;
  final double? tileBorderRadius;
  final double? nameFontSize;
  final double? stateFontSize;
  final FontWeight? stateFontWeight;
  final bool alwaysPrimaryIcon;
  final bool alwaysPrimaryTileTint;
  final bool showIconBackground;
  final bool showStateLabel;

  /// 1.9.0 (L-6): a warning under the row's name / state ("This panel is out of step"), null for none. 1.10.0: drawn
  /// also when [showStateLabel] is false (Keetronics' KTH rows), in the state line's size.
  final String? stateNote;

  @override
  Widget build(BuildContext context) {
    final effectiveTileSize = tileBoxSize ?? NodeDetailStyles.kRowIconTileSize;
    final effectiveBorderRadius = tileBorderRadius ?? 12.0;
    final Color? tileColor;
    if (!showIconBackground) {
      tileColor = null;
    } else if (alwaysPrimaryTileTint) {
      tileColor = NodeDetailStyles.primaryOrangeTint;
    } else {
      tileColor = isOn ? NodeDetailStyles.primaryOrangeTint : NodeDetailStyles.neutralOffBackground;
    }

    final Color iconColor;
    if (alwaysPrimaryIcon) {
      iconColor = NodeDetailStyles.primaryOrange;
    } else {
      iconColor = isOn ? NodeDetailStyles.primaryOrange : NodeDetailStyles.secondaryColor;
    }

    return NodeDetailPressable(
      onTap: () => onToggle(!isOn),
      onLongPress: onRename,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                // Icon tile
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: effectiveTileSize,
                  height: effectiveTileSize,
                  decoration: tileColor != null
                      ? BoxDecoration(
                          color: tileColor,
                          borderRadius: BorderRadius.circular(effectiveBorderRadius),
                        )
                      : null,
                  alignment: Alignment.center,
                  child: customIcon ??
                      Icon(
                        icon,
                        size: iconSize,
                        color: iconColor,
                      ),
                ),
                const SizedBox(width: 14),

                // Name and state text
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              style: NodeDetailStyles.bodyStyle.copyWith(
                                fontSize: nameFontSize,
                                fontWeight: FontWeight.w400,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (onRename != null) ...[
                            const SizedBox(width: 4),
                            IconButton(
                              icon: const Icon(Icons.edit_outlined, size: 16, color: NodeDetailStyles.secondaryColor),
                              onPressed: onRename,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              tooltip: 'Rename',
                            ),
                          ],
                        ],
                      ),
                      if (showStateLabel) ...[
                        const SizedBox(height: 2),
                        Text(
                          isOn ? 'On' : 'Off',
                          style: NodeDetailStyles.captionStyle.copyWith(
                            fontSize: stateFontSize,
                            color: isOn ? NodeDetailStyles.primaryOrange : NodeDetailStyles.secondaryColor,
                            fontWeight: stateFontWeight ?? NodeDetailStyles.emphasisWeight,
                          ),
                        ),
                      ],
                      // 1.9.0 (L-6): outside the On / Off block - Keetronics' KTH rows hide that line
                      if (stateNote != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          stateNote!,
                          key: const ValueKey('row-state-note'),
                          style: NodeDetailStyles.captionStyle.copyWith(
                            fontSize: stateFontSize,
                            color: AppColors.warningOrange,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Switch
                NodeDetailSwitch(
                  value: isOn,
                  onChanged: onToggle,
                  isPending: isPending,
                ),
              ],
            ),
          ),
          if (isPending)
            const LinearProgressIndicator(
              minHeight: 2,
              color: NodeDetailStyles.primaryOrange,
              backgroundColor: NodeDetailStyles.primaryOrangeTint,
            ),
        ],
      ),
    );
  }
}

// =============================================================================
// Slider Row (Brightness / Fan speed)
// =============================================================================

/// 1.7.0: the slider follows the finger on the page and sends its value once, when it is let go ([onChangeEnd]) -
/// V2 sent a Level Set at every step of the drag (1.4.0 tiles sent on release only). [percent] false = the raw value
/// (a fan's speed, a thermostat's set point) instead of a percentage.
class NodeDetailSliderRow extends StatefulWidget {
  const NodeDetailSliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChangeEnd,
    this.percent = true,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChangeEnd;
  final bool percent;

  @override
  State<NodeDetailSliderRow> createState() => _NodeDetailSliderRowState();
}

class _NodeDetailSliderRowState extends State<NodeDetailSliderRow> {
  /// The value under the finger while a drag runs (null = show the device's value).
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final min = widget.min;
    final max = widget.max;
    final label = widget.label;
    final value = _drag ?? widget.value;
    final percent = ((value - min) / math.max(1, max - min) * 100).round();
    final valueText = widget.percent ? '$percent%' : '${value.round()}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: NodeDetailStyles.bodyStyle),
              Text(
                valueText,
                style: NodeDetailStyles.bodyStyle.copyWith(fontWeight: NodeDetailStyles.emphasisWeight),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SliderTheme(
            data: SliderThemeData(
              activeTrackColor: NodeDetailStyles.primaryOrange,
              inactiveTrackColor: NodeDetailStyles.switchInactiveTrack,
              thumbColor: Colors.white,
              overlayColor: NodeDetailStyles.primaryOrange.withValues(alpha: 0.16),
              trackHeight: 6,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              // the MAP's raw steps (dimmer 0..10, fan 0..4): the slider stops on values the device has
              divisions: max > min && max - min <= 200 ? (max - min).round() : null,
              semanticFormatterCallback: (v) => widget.percent
                  ? '$label ${((v - min) / math.max(1, max - min) * 100).round()}%'
                  : '$label ${v.round()}',
              onChanged: (v) => setState(() => _drag = v),
              onChangeEnd: (v) {
                setState(() => _drag = null);
                widget.onChangeEnd(v);
              },
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Control Card Container
// =============================================================================

class NodeControlCard extends StatelessWidget {
  const NodeControlCard({
    super.key,
    required this.children,
  });

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: NodeDetailStyles.cardBackground,
        borderRadius: BorderRadius.circular(NodeDetailStyles.kCardRadius),
        boxShadow: NodeDetailStyles.cardShadow,
      ),
      child: Column(
        children: [
          for (int i = 0; i < children.length; i++) ...[
            if (i > 0)
              const Divider(
                height: 0.5,
                thickness: 0.5,
                color: NodeDetailStyles.dividerColor,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}
