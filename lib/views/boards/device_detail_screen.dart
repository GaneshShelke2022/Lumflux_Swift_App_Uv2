// device_detail_screen.dart - the page of one board, in Keetronics' V2 look (their GUI on Lumflux 1.4.0).
// 1.7.0 (24-Oct-2026), V2 review fixes and the 1.5.0 / 1.6.0 logic:
//   - the page is chosen from the board's own data, not from its name: an Input Node first (its entry), a KTH (key
//     card DP 0xA401, or its advertised name KIPL-KTH-XXYYZZ until the DP answered) and a corridor panel (DP 0xA501)
//     get V2's KTH / corridor pages, a board with a curtain V2's curtain page, every other board the 2M page. V2 sent
//     every board whose name holds "2M" (every new KIPL-2M-XXYYZZ), "COR", "DOOR" ... or any scene key to the corridor
//     page, and a TRF-02 node named "Door input" lost its input entry;
//   - the hotel DPs are asked when the page opens and after each reconnect (hotel_status.dart HotelReadScope);
//   - the health banner's text is readable (V2 drew white text on the light banner);
//   - room link / chain problems are shown with Retry when there are any (board_attention.dart);
//   - two fans side by side on a wide screen no longer throw (IntrinsicHeight around a LayoutBuilder);
//   - the input node's entry says "AD IO Module" for firmware 0.2.0 or a KIPL-IO- name (1.6.0 C-IO.1).
// 1.8.0 (GWE_V093_design.md L-93.1, L-93.3): a board scene cell shows the scene icon (the room page's DeviceTile one), not
// a lamp; a key-only cell shows its owner's state and a tap goes to the owner (MeshController.setLampOnOff).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-3, L-6, L-8): the page asks the board's STATES once when it
// opens (PageStatesRefresh); a key-only cell whose panel is out of step with its owner shows the small mark (an orange
// sync icon after its name, "This panel is out of step" for TalkBack); the cell's cross-fades take 120 ms (was 250).
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 copy + our 1.9.0): their page - the public LampCell grid (its icon table draws
// our 1.8.0 scene icon), 23 px names, a board whose every device is a curtain gets the curtain page
// ([isCurtainOnlyNode]) and curtains on a mixed board are full-width curtain blocks, the spinner while the board is
// set up; a dimmer's / thermostat's cell has V2's Level slider under it again (their copy had dropped the module
// tiles, and with them the level / set point); the rename button and dialog name the board's kind.

import 'package:flutter/material.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/kipl_contract.dart';
import '../../theme/app_theme.dart';
import '../../theme/device_details_styles.dart';
import '../../theme/input_device_styles.dart';

import '../components/board_attention.dart';
import '../components/board_on_off_bar.dart';
import '../components/device_tile.dart' show DeviceLevelSlider, kTileIconSwitch;
import '../components/fan_card_widget.dart';
import '../components/hotel_status.dart';
import '../components/identify_action.dart';
import '../components/lamp_icon_widget.dart';
import '../components/move_board_sheet.dart';
import '../components/node_actions.dart';
import '../components/node_health_banner.dart';
import '../components/pressable_feedback.dart';
import '../input/input_node_screen.dart';
import 'curtain_node_view.dart';
import 'kth_corridor_node_views.dart';
import 'node_diagnostics_screen.dart';

class DeviceDetailScreen extends StatelessWidget {
  final ProvisionedMeshNode node;

  const DeviceDetailScreen({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final displayName = c.getNodeDisplayName(node.uuid);
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    final nodeLamps = c.lampsOfNode(node.uuid);
    final removed = c.isNodeReset(node.uuid);
    final banner = c.bannerOf(node.uuid);

    // 1.7.0: the page from the board's own data (see the file header); the hotel reads stay at the root, so a board
    // whose 0xA501 answer makes it a corridor panel changes page without a second read
    final kiplBoard = !removed && c.isKiplBoard(node.uuid);
    final Widget page;
    // review R1-1: the board actions of those pages run on this screen's context (it outlives a page swap)
    if (kiplBoard && !c.isInputNode(node.uuid) && c.isKthBoard(node.uuid)) {
      page = KthNodeDetailView(node: node, actionContext: context);
    } else if (kiplBoard && !c.isInputNode(node.uuid) && c.isCorridorPanel(node.uuid)) {
      page = CorridorNodeDetailView(node: node, actionContext: context);
    } else if (!removed && !c.isInputNode(node.uuid) && isCurtainOnlyNode(nodeLamps)) {
      page = CurtainNodeDetailView(node: node, actionContext: context);
    } else {
      page = _boardPage(context, c, displayName, linkUp, nodeLamps, removed, banner);
    }
    // always the same root (review R1-1): it asks nothing of a board that is no KIPL board or was reset
    // (MeshController.mayReadHotel), and a board becoming KIPL / reset does not rebuild the whole page; 1.9.0 (L-3): the
    // board's STATES once when the page opens
    return PageStatesRefresh(nodeUuids: [node.uuid], child: HotelReadScope(nodeUuid: node.uuid, child: page));
  }

  /// The 2M / 4M / 6M / 8M page (and the Input Node's entry, a reset board) as V2 draws it.
  Widget _boardPage(BuildContext context, MeshController c, String displayName, bool linkUp,
      List<LampElement> nodeLamps, bool removed, NodeBanner? banner) {

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : DeviceDetailsTypography.textColor;
    final iconColor = isDark ? Colors.white70 : DeviceDetailsTypography.secondaryColor;

    // 1.4.0: identify is for KIPL boards
    final kipl = !removed && c.isKiplBoard(node.uuid);
    final isInput = !removed && c.isInputNode(node.uuid);

    final screenTheme = isInput
        ? InputDeviceTypography.createScopedTheme(context)
        : DeviceDetailsTypography.createScopedTheme(context);

    final scaffold = Scaffold(
      backgroundColor: isDark ? const Color(0xFF181512) : AppColors.comfortCream,
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF181512) : AppColors.comfortCream,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor, size: 24),
          onPressed: () => Navigator.pop(context),
          tooltip: 'Back',
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                displayName,
                overflow: TextOverflow.ellipsis,
                style: isInput
                    ? InputDeviceTypography.titleStyle.copyWith(color: textColor)
                    : DeviceDetailsTypography.titleStyle.copyWith(
                        fontSize: 23,
                        fontWeight: FontWeight.w400,
                        color: textColor,
                      ),
              ),
            ),
            IconButton(
              icon: Icon(Icons.edit_outlined, size: 18, color: iconColor),
              onPressed: () => renameNode(context, c, node.uuid, displayName),
              tooltip: renameNodeTitle(c, node.uuid),
            ),
          ],
        ),
        actions: [
          if (kipl) IdentifyButton(nodeUuid: node.uuid),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: textColor, size: 24),
            padding: EdgeInsets.zero,
            tooltip: 'Options',
            constraints: isInput
                ? InputDeviceTypography.menuConstraints
                : const BoxConstraints(minWidth: 160, maxWidth: 280),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onSelected: (value) async {
              switch (value) {
                case 'diagnostics':
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => NodeDiagnosticsScreen(nodeUuid: node.uuid)),
                  );
                case 'move':
                  await showMoveBoardSheet(
                    context,
                    c,
                    node.uuid,
                    theme: screenTheme,
                    styles: isInput
                        ? const MoveBoardSheetStyles(
                            titleStyle: InputDeviceTypography.titleStyle,
                            subtitleStyle: InputDeviceTypography.subtitleStyle,
                            secondaryStyle: InputDeviceTypography.secondaryStyle,
                            captionStyle: InputDeviceTypography.captionStyle,
                            bodyStyle: InputDeviceTypography.bodyStyle,
                            labelStyle: InputDeviceTypography.labelStyle,
                          )
                        : const MoveBoardSheetStyles(
                            titleStyle: DeviceDetailsTypography.titleStyle,
                            subtitleStyle: DeviceDetailsTypography.subtitleStyle,
                            secondaryStyle: DeviceDetailsTypography.secondaryStyle,
                            captionStyle: DeviceDetailsTypography.captionStyle,
                            bodyStyle: DeviceDetailsTypography.bodyStyle,
                            labelStyle: DeviceDetailsTypography.labelStyle,
                          ),
                  );
                case 'readd':
                  await reAddNode(context, c, node.uuid);
                case 'reset':
                  await confirmAndRemoveNode(context, c, node.uuid);
                case 'delete':
                  if (await handleDeleteNode(context, c, node.uuid) && context.mounted) {
                    Navigator.pop(context);
                  }
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'diagnostics',
                padding: isInput ? InputDeviceTypography.menuItemPadding : null,
                child: Row(children: [
                  const Icon(Icons.analytics_outlined, size: 18, color: AppColors.deepCharcoal),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Diagnostics',
                      style: isInput
                          ? InputDeviceTypography.menuItemStyle.copyWith(color: textColor)
                          : DeviceDetailsTypography.menuStyle.copyWith(color: textColor),
                    ),
                  ),
                ]),
              ),
              if (!removed)
                PopupMenuItem(
                  value: 'move',
                  padding: isInput ? InputDeviceTypography.menuItemPadding : null,
                  child: Row(children: [
                    const Icon(Icons.drive_file_move_outline, size: 18, color: AppColors.deepCharcoal),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Move to room',
                        style: isInput
                            ? InputDeviceTypography.menuItemStyle.copyWith(color: textColor)
                            : DeviceDetailsTypography.menuStyle.copyWith(color: textColor),
                      ),
                    ),
                  ]),
                ),
              if (!removed)
                PopupMenuItem(
                  value: 'readd',
                  padding: isInput ? InputDeviceTypography.menuItemPadding : null,
                  child: Row(children: [
                    const Icon(Icons.sync_rounded, size: 18, color: AppColors.actionOrange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Re-add board',
                        style: isInput
                            ? InputDeviceTypography.menuItemStyle.copyWith(color: AppColors.actionOrange)
                            : DeviceDetailsTypography.menuStyle.copyWith(color: AppColors.actionOrange),
                      ),
                    ),
                  ]),
                ),
              if (!removed)
                PopupMenuItem(
                  value: 'reset',
                  padding: isInput ? InputDeviceTypography.menuItemPadding : null,
                  child: Row(children: [
                    const Icon(Icons.restart_alt, size: 18, color: AppColors.dangerRed),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Reset Node',
                        style: isInput
                            ? InputDeviceTypography.menuItemStyle.copyWith(color: AppColors.dangerRed)
                            : DeviceDetailsTypography.menuStyle.copyWith(color: AppColors.dangerRed),
                      ),
                    ),
                  ]),
                ),
              PopupMenuItem(
                value: 'delete',
                padding: isInput ? InputDeviceTypography.menuItemPadding : null,
                child: Row(children: [
                  const Icon(Icons.delete_outline, size: 18, color: AppColors.dangerRed),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Delete Node',
                      style: isInput
                          ? InputDeviceTypography.menuItemStyle.copyWith(color: AppColors.dangerRed)
                          : DeviceDetailsTypography.menuStyle.copyWith(color: AppColors.dangerRed),
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: removed || !hasBoardOnOffBar(c, node.uuid)
          ? null
          : BoardOnOffBar(
              nodeUuid: node.uuid,
              buttonStyle: DeviceDetailsTypography.bottomOnOffStyle,
            ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.only(left: 16, right: 16, top: 30, bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Health banner when needed
              if (banner != null && !removed) ...[
                NodeHealthBanner(
                  banner: banner,
                  busy: c.isProvisioning,
                  onAction: () => runBannerAction(context, c, node.uuid, banner.action),
                  // 1.7.0: readable on the light banner (V2: white text on 0xFFFFF3E0 / 0xFFEBF5FB)
                  textStyle: DeviceDetailsTypography.captionStyle.copyWith(color: AppColors.deepCharcoal),
                  actionStyle: DeviceDetailsTypography.captionStyle.copyWith(
                    fontWeight: FontWeight.w400,
                    color: AppColors.deepCharcoal,
                    decoration: TextDecoration.underline,
                  ),
                ),
                const SizedBox(height: 8),
              ],



              // 1.2.0: TRF-02 Input Node has no tiles - dashboard is on its own screen
              if (c.isInputNode(node.uuid) && !removed) ...[
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Card(
                      color: isDark ? const Color(0xFF242424) : AppColors.pureWhite,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: const BorderSide(color: Color(0xFFEFE8DE), width: 1),
                      ),
                      child: ListTile(
                        leading: const Icon(Icons.sensors, color: AppColors.actionOrange),
                        // 1.6.0 (C-IO.1): "AD IO Module" from firmware 0.2.0 (or its KIPL-IO- name), else as before
                        title: Text(c.inputNodeKindName(node.uuid),
                            style: InputDeviceTypography.subtitleStyle.copyWith(color: textColor)),
                        subtitle: Text(inputNodeEntryText(c.isAdioModule(node.uuid)),
                            style: InputDeviceTypography.captionStyle.copyWith(color: InputDeviceTypography.secondaryColor)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => InputNodeScreen(nodeUuid: node.uuid)),
                        ),
                      ),
                    ),
                  ),
                ),
              ] else ...[
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: isDark
                                ? Colors.black.withValues(alpha: 0.22)
                                : AppColors.deepCharcoal.withValues(alpha: 0.05),
                            blurRadius: 22,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Material(
                        color: isDark ? const Color(0xFF242424) : AppColors.pureWhite,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                        clipBehavior: Clip.antiAlias,
                        child: nodeLamps.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
                                child: Center(
                                  child: c.configurator.isConfiguring(node.uuid)
                                      ? Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.5,
                                                color: AppColors.actionOrange,
                                              ),
                                            ),
                                            const SizedBox(height: 16),
                                            Text(
                                              // Keetronics 1.7.0+9 copy: their words (1.10.0 review G-3, P1)
                                              'Configuring board...',
                                              textAlign: TextAlign.center,
                                              style: DeviceDetailsTypography.captionStyle.copyWith(
                                                color: DeviceDetailsTypography.secondaryColor,
                                              ),
                                            ),
                                          ],
                                        )
                                      : Text(
                                          removed
                                              ? 'This board was reset.'
                                              : 'No controllable elements found for this node.',
                                          textAlign: TextAlign.center,
                                          style: DeviceDetailsTypography.captionStyle.copyWith(
                                            fontStyle: FontStyle.italic,
                                            color: DeviceDetailsTypography.secondaryColor,
                                          ),
                                        ),
                                ),
                              )
                            : LayoutBuilder(
                                builder: (context, constraints) {
                                  return _buildAdaptiveBoardLayout(
                                    context,
                                    c,
                                    nodeLamps,
                                    isDark,
                                    linkUp: linkUp,
                                    cardWidth: constraints.maxWidth,
                                  );
                                },
                              ),
                      ),
                    ),
                  ),
                ),
              ],

              // 1.7.0: the room link / chain problems of this board, with Retry - nothing when all is well
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: BoardAttentionLines(
                    nodeUuid: node.uuid,
                    textStyle: DeviceDetailsTypography.captionStyle,
                    padding: const EdgeInsets.only(top: 14, left: 4, right: 4),
                  ),
                ),
              ),
              if (!linkUp && nodeLamps.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Text(
                    'Not connected to a board of this network - the controls work once connected.',
                    textAlign: TextAlign.center,
                    style: DeviceDetailsTypography.captionStyle.copyWith(color: DeviceDetailsTypography.secondaryColor),
                  ),
                ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );

    return Theme(
      data: screenTheme,
      child: isInput
          ? InputDeviceTypography.wrapWithClampedMediaQuery(context, scaffold)
          : DeviceDetailsTypography.wrapWithClampedMediaQuery(context, scaffold),
    );
  }

  Widget _buildAdaptiveBoardLayout(
    BuildContext context,
    MeshController c,
    List<LampElement> nodeLamps,
    bool isDark, {
    required bool linkUp,
    required double cardWidth,
  }) {
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : AppColors.deepCharcoal.withValues(alpha: 0.09);

    final lampCellWidth = cardWidth / 2;
    final cellHeight = (lampCellWidth * 0.92).clamp(162.0, 195.0); // the height of a lamp cell
    final iconSize = (lampCellWidth * 0.28).clamp(40.0, 72.0); // the size of a lamp cell's icon
    const nameFontSize = 23.0; // the font size of the lamp name
    final barWidth = (lampCellWidth * 0.18).clamp(26.0, 36.0); // the width of the state bar

    final isWide = MediaQuery.sizeOf(context).width >= 600.0;
    final rows = _packChannels(nodeLamps, isWide: isWide);
    final List<Widget> renderedRows = [];

    for (int r = 0; r < rows.length; r++) {
      if (r > 0) {
        renderedRows.add(
          Divider(
            height: 1.0,
            thickness: 1.0,
            color: dividerColor,
          ),
        );
      }

      final row = rows[r];
      if (row is _LampPairRow) {
        renderedRows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: LampCell(
                    lamp: row.lamp1,
                    index: row.index1,
                    isDark: isDark,
                    cellHeight: cellHeight,
                    iconSize: iconSize,
                    nameFontSize: nameFontSize,
                    barWidth: barWidth,
                    onToggle: () => toggleLamp(context, c, row.lamp1, !row.lamp1.displayOn),
                    onRename: () => renameLamp(context, c, row.lamp1),
                  ),
                ),
                VerticalDivider(
                  width: 1.0,
                  thickness: 1.0,
                  color: dividerColor,
                ),
                Expanded(
                  child: LampCell(
                    lamp: row.lamp2,
                    index: row.index2,
                    isDark: isDark,
                    cellHeight: cellHeight,
                    iconSize: iconSize,
                    nameFontSize: nameFontSize,
                    barWidth: barWidth,
                    onToggle: () => toggleLamp(context, c, row.lamp2, !row.lamp2.displayOn),
                    onRename: () => renameLamp(context, c, row.lamp2),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (row is _SingleLampRow) {
        final singleWidth = row.isOnlyLampOnBoard ? (cardWidth * 0.60) : (cardWidth * 0.50);
        renderedRows.add(
          Center(
            child: SizedBox(
              width: singleWidth,
              child: LampCell(
                lamp: row.lamp,
                index: row.index,
                isDark: isDark,
                cellHeight: cellHeight,
                iconSize: iconSize,
                nameFontSize: nameFontSize,
                barWidth: barWidth,
                onToggle: () => toggleLamp(context, c, row.lamp, !row.lamp.displayOn),
                onRename: () => renameLamp(context, c, row.lamp),
              ),
            ),
          ),
        );
      } else if (row is _LevelCellRow) {
        // 1.10.0: a dimmer / thermostat - their cell (tap = on / off) and V2's Level slider under it (the level or set
        // point, sent once when it is let go; a key-only one goes to its owner, MeshController.setLampValue)
        final lamp = row.lamp;
        renderedRows.add(
          Column(
            key: ValueKey('level-row-${lamp.elementAddress}'),
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: SizedBox(
                  width: cardWidth * 0.60,
                  child: LampCell(
                    lamp: lamp,
                    index: row.index,
                    isDark: isDark,
                    cellHeight: cellHeight,
                    iconSize: iconSize,
                    nameFontSize: nameFontSize,
                    barWidth: barWidth,
                    onToggle: () => toggleLamp(context, c, lamp, !lamp.displayOn),
                    onRename: () => renameLamp(context, c, lamp),
                  ),
                ),
              ),
              if (lamp.isReady)
                DeviceLevelSlider(
                  key: Key('tile-slider-${lamp.elementAddress}'),
                  lamp: lamp,
                  enabled: linkUp,
                  onValue: (v) => setLampValue(context, c, lamp, v),
                  padding: const EdgeInsets.only(left: 16, right: 20, bottom: 10),
                  valueWidth: 72,
                  valueStyle: DeviceDetailsTypography.captionStyle.copyWith(
                    color: isDark ? const Color(0xFFDDDDDD) : DeviceDetailsTypography.textColor,
                  ),
                ),
            ],
          ),
        );
      } else if (row is _SingleFanRow) {
        renderedRows.add(
          FanCardWidget(
            lamp: row.fan,
            enabled: linkUp,
            isDark: isDark,
            onToggle: () => toggleLamp(context, c, row.fan, !row.fan.displayOn),
            onSpeedChange: (newSpeed) => setLampValue(context, c, row.fan, newSpeed),
            onRename: () => renameLamp(context, c, row.fan),
          ),
        );
      } else if (row is _FanPairRow) {
        // 1.7.0: no IntrinsicHeight here - FanCardWidget's root is a LayoutBuilder, which has no intrinsic size (V2
        // threw "LayoutBuilder does not support returning intrinsic dimensions" for two fans side by side, >= 600 dp)
        renderedRows.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                Expanded(
                  child: FanCardWidget(
                    lamp: row.fan1,
                    enabled: linkUp,
                    isDark: isDark,
                    onToggle: () => toggleLamp(context, c, row.fan1, !row.fan1.displayOn),
                    onSpeedChange: (newSpeed) => setLampValue(context, c, row.fan1, newSpeed),
                    onRename: () => renameLamp(context, c, row.fan1),
                  ),
                ),
                // review R1-4: the line between the two fans as the second card's left border (a VerticalDivider
                // needs a bounded height, which only the IntrinsicHeight gave)
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(border: Border(left: BorderSide(color: dividerColor, width: 1.0))),
                    child: FanCardWidget(
                    lamp: row.fan2,
                    enabled: linkUp,
                    isDark: isDark,
                    onToggle: () => toggleLamp(context, c, row.fan2, !row.fan2.displayOn),
                    onSpeedChange: (newSpeed) => setLampValue(context, c, row.fan2, newSpeed),
                    onRename: () => renameLamp(context, c, row.fan2),
                  ),
                  ),
                ),
              ],
          ),
        );
      } else if (row is _CurtainRow) {
        renderedRows.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: CurtainBlock(
              key: ValueKey('curtain-block-${row.curtain.elementAddress}'),
              lamp: row.curtain,
              nodeUuid: node.uuid,
              linkUp: linkUp,
              isCompact: true,
            ),
          ),
        );
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: renderedRows,
    );
  }
}

sealed class _BoardRowItem {}

class _LampPairRow extends _BoardRowItem {
  final LampElement lamp1;
  final LampElement lamp2;
  final int index1;
  final int index2;
  _LampPairRow(this.lamp1, this.lamp2, this.index1, this.index2);
}

class _SingleLampRow extends _BoardRowItem {
  final LampElement lamp;
  final int index;
  final bool isOnlyLampOnBoard;
  _SingleLampRow(this.lamp, this.index, {required this.isOnlyLampOnBoard});
}

/// 1.10.0: a dimmer or thermostat with a Level - its cell and the Level slider (a full-width row).
class _LevelCellRow extends _BoardRowItem {
  final LampElement lamp;
  final int index;
  _LevelCellRow(this.lamp, this.index);
}

class _SingleFanRow extends _BoardRowItem {
  final LampElement fan;
  _SingleFanRow(this.fan);
}

class _FanPairRow extends _BoardRowItem {
  final LampElement fan1;
  final LampElement fan2;
  _FanPairRow(this.fan1, this.fan2);
}

class _CurtainRow extends _BoardRowItem {
  final LampElement curtain;
  _CurtainRow(this.curtain);
}

bool _isCurtainDevice(LampElement item) => isCurtainTile(item);

bool _isFanDevice(LampElement item) => item.deviceType == kDevFan;

/// 1.10.0: a dimmer / thermostat with a Level (a slider) - not a fan, which has its own card.
bool _isLevelDevice(LampElement item) => item.hasSlider && !_isFanDevice(item);

bool _isFullWidthDevice(LampElement item) =>
    _isFanDevice(item) || _isCurtainDevice(item) || _isLevelDevice(item);

List<_BoardRowItem> _packChannels(List<LampElement> channels, {required bool isWide}) {
  final List<_BoardRowItem> rows = [];
  final totalHalfWidth = channels.where((c) => !_isFullWidthDevice(c)).length;
  final isOnlyOneHalfWidthOnBoard = totalHalfWidth == 1;

  LampElement? pendingLamp;
  int? pendingLampIndex;

  void flushPendingLamp() {
    if (pendingLamp != null) {
      rows.add(_SingleLampRow(
        pendingLamp!,
        pendingLampIndex!,
        isOnlyLampOnBoard: isOnlyOneHalfWidthOnBoard,
      ));
      pendingLamp = null;
      pendingLampIndex = null;
    }
  }

  int i = 0;
  while (i < channels.length) {
    final item = channels[i];

    if (_isCurtainDevice(item)) {
      flushPendingLamp();
      rows.add(_CurtainRow(item));
      i++;
    } else if (_isLevelDevice(item)) {
      flushPendingLamp();
      rows.add(_LevelCellRow(item, i));
      i++;
    } else if (_isFanDevice(item)) {
      flushPendingLamp();
      if (isWide && i + 1 < channels.length && _isFanDevice(channels[i + 1])) {
        rows.add(_FanPairRow(item, channels[i + 1]));
        i += 2;
      } else {
        rows.add(_SingleFanRow(item));
        i++;
      }
    } else {
      // Lamp or generic half-width device
      if (pendingLamp == null) {
        pendingLamp = item;
        pendingLampIndex = i;
        i++;
      } else {
        rows.add(_LampPairRow(pendingLamp!, item, pendingLampIndex!, i));
        pendingLamp = null;
        pendingLampIndex = null;
        i++;
      }
    }
  }

  flushPendingLamp();
  return rows;
}

class LampCell extends StatelessWidget {
  final LampElement lamp;
  final int index;
  final bool isDark;
  final double cellHeight;
  final double iconSize;
  final double nameFontSize;
  final double barWidth;
  final VoidCallback onToggle;
  final VoidCallback onRename;

  const LampCell({
    super.key,
    required this.lamp,
    required this.index,
    required this.isDark,
    required this.cellHeight,
    required this.iconSize,
    required this.nameFontSize,
    required this.barWidth,
    required this.onToggle,
    required this.onRename,
  });

  Widget _buildCellIcon(bool isLampOn) {
    final activeColor = AppColors.actionOrange;
    final inactiveColor = isDark ? const Color(0xFF555555) : AppColors.mediumGray;
    final color = isLampOn ? activeColor : inactiveColor;

    final IconData? iconData = switch (lamp.deviceType) {
      kDevDimmer => Icons.light_mode,
      kDevThermostat => Icons.thermostat,
      kDevDoNotDisturb => Icons.do_not_disturb_on,
      kDevMakeMyRoom => Icons.cleaning_services,
      kDevLaundry => Icons.local_laundry_service,
      kDevScene => Icons.auto_awesome,
      _ => null,
    };

    if (iconData != null) {
      return Icon(
        iconData,
        key: ValueKey<bool>(isLampOn),
        size: iconSize,
        color: color,
      );
    }

    return LampIconWidget(
      key: ValueKey<bool>(isLampOn),
      isOn: isLampOn,
      size: iconSize,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLampOn = lamp.displayOn;
    final rawLabel = lamp.label.trim();
    final switchName = (rawLabel.isNotEmpty && !rawLabel.contains('(@0x'))
        ? rawLabel
        : 'Switch ${index + 1}';

    // 1.7.0: TalkBack reads the name with a toggled state on the button itself (V2 read the name only); "state
    // unknown" while the board has not reported
    final known = lamp.onOff != null || lamp.pendingOnOff != null;
    // 1.9.0 (L-6): a key-only cell whose own panel shows another state than the relay board
    final outOfStep = lamp.outOfStep;
    final spoken = outOfStep ? '$switchName, $kOutOfStepText' : switchName;
    return PressableFeedback(
      key: ValueKey('lamp-cell-${lamp.elementAddress}'),
      pressedScale: 0.96,
      borderRadius: BorderRadius.circular(16),
      semanticLabel: known ? spoken : '$spoken, state unknown',
      onTap: onToggle,
      onLongPress: onRename,
      child: Semantics(
      toggled: known ? isLampOn : null,
      child: SizedBox(
        height: cellHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(height: (cellHeight * 0.11).clamp(16.0, 20.0)),
            AnimatedSwitcher(
              duration: kTileIconSwitch,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.90, end: 1.0).animate(
                      CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
                    ),
                    child: child,
                  ),
                );
              },
              child: _buildCellIcon(isLampOn),
            ),
            const SizedBox(height: 46),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      switchName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: DeviceDetailsTypography.bodyStyle.copyWith(
                        fontSize: nameFontSize,
                        fontWeight: FontWeight.w400,
                        color: isDark ? const Color(0xFFDDDDDD) : DeviceDetailsTypography.textColor,
                      ),
                    ),
                    if (outOfStep) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.sync_problem,
                          key: ValueKey('out-of-step-${lamp.elementAddress}'),
                          size: nameFontSize,
                          color: AppColors.warningOrange),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            AnimatedContainer(
              duration: kTileIconSwitch,
              width: barWidth,
              height: 4,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: isLampOn
                    ? AppColors.actionOrange
                    : (isDark ? const Color(0xFF555555) : const Color(0xFFD6D6D6)),
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
      ),
    );
  }
}


