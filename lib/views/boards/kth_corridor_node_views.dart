// kth_corridor_node_views.dart
// Dedicated, page-local UI views for KTH (Key Tag Holder) and Corridor node detail pages.
// UI-ONLY: Does NOT alter business logic, BLE/Mesh, state sync, or other pages.
//
// 1.7.0 (24-Oct-2026, Agragamee): the pages keep Keetronics' V2 look; what they show is now the board's own data
// (Lumflux 1.5.0, V090_design.md C-90.9):
//   - which page: DeviceDetailScreen decides from MeshController.isKthBoard / isCorridorPanel (DP 0xA401 / 0xA501, or
//     the advertised name KIPL-KTH-XXYYZZ until the key card answered) - the name / lamp guesses of V2 are gone (they
//     sent every KIPL-2M-XXYYZZ board here);
//   - Key card = DP 0xA401 (in / no card / refused), Main power = the occupancy DP 0x0301, Corridor lock = DP 0xA501,
//     with "Release lock" while locked (DP SET 0xA501 = 0) - V2 showed "No card" always and guessed the main power from
//     the room's lights (hotel_status.dart hotelKeyCardTile / hotelMainPowerTile / hotelLockTile);
//   - pull down to read the key card / main power / lock again;
//   - no made-up address or group (V2: 0x5b / 0xC000, 0x21 / 0xC100 when unknown); "needs panel firmware V0.9.0" for a
//     KTH by its name with older firmware (V2 used the room link's V0.8.0 rule);
//   - only the board's real devices are listed (V2 always drew "Do not disturb" and "Make my room" rows that switched
//     nothing, and took any label with "room" for Make my room);
//   - the health banner's text is readable; the room link / chain problems with Retry (board_attention.dart);
//   - a slider sends its value when it is let go, not at every step of the drag, and says what it sets.
// 1.8.0 (GWE_V093_design.md L-93.6): a Master tile ("Lights: on / off", DP 0x0205) under the key card and main power -
// a tap is one press of the KTH's master (DP SET 0x0205 = 1: smart toggle), only on a KTH whose MAP says 0.9.3; the
// main power in the door wait reads "On" / "Door - waiting for a card".
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-5, L-6, L-8, L-9): the Master tile shows "Master: holding the
// room off" (DP 0x0205 bit 1) and "Lights: going off..." / "going on..." after a press, and the note says what the master
// does (toggle all, green = held off, any other key releases it); the service rows say that DND needs the card and MMR /
// laundry work without it; a row's pending look only after 300 ms (MeshController.showsPending); a key-only row whose
// panel is out of step with its owner says so.
// 1.9.0 review fix (30-Oct-2026, review lumflux_190 L190-12): the Master tile's caption may take two lines - "Master:
// holding the room off - tap: every light on" was cut on a 360 dp phone at text scale 1.2.
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 copy + our 1.9.0): their KTH look (header "KTH" without badge or room chips,
// 19 / 21 / 17 px tiles with orange icons, 18 px notes, rows without the On / Off line) now also for our Master tile
// and the services note; the room link's problems are told under the header (their header no longer shows the link
// chips); the out-of-step note shows on rows without the On / Off line; the tiles' texts get the lines they need at
// text scale 1.2 ("needs panel firmware V0.9.0" whole).

import 'package:flutter/material.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/kipl_contract.dart';
import '../../theme/app_theme.dart';
import '../../theme/node_detail_styles.dart';
import '../components/board_attention.dart';
import '../components/hotel_status.dart';
import '../components/lamp_icon_widget.dart';
import '../components/node_actions.dart';
import '../components/node_health_banner.dart';
import 'node_detail_widgets.dart';

/// 1.10.0: the KTH page's notes (Keetronics 1.7.0+9 copy: 18 px, line height 1.4, regular).
final TextStyle _kthNoteStyle = NodeDetailStyles.noteStyle.copyWith(fontSize: 18, height: 1.4, fontWeight: FontWeight.w400);

// =============================================================================
// 1. KTH Node Detail View
// =============================================================================

class KthNodeDetailView extends StatelessWidget {
  const KthNodeDetailView({super.key, required this.node, this.actionContext});

  final ProvisionedMeshNode node;

  /// R1-1: the context Re-add / Reset / Delete / Move run on - DeviceDetailScreen's, which lives as long as the
  /// route (this page is replaced by the "reset" page while such a flow still runs, and its dialogs would be lost).
  final BuildContext? actionContext;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final displayName = c.getNodeDisplayName(node.uuid);
    final isOnline = c.isNodeActive(node.uuid);
    final kipl = c.isKiplBoard(node.uuid);
    final link = kipl ? c.roomLinkStatusOf(node.uuid) : null;
    final nodeLamps = c.lampsOfNode(node.uuid);
    final banner = c.bannerOf(node.uuid);
    final removed = c.isNodeReset(node.uuid);

    // 1.7.0: the board's real address and room group - nothing made up while they are not known
    final addressText = _addressText(c, node.uuid, link?.group);

    // 1.7.0 (C-90.9 L-90.2): the key card (DP 0xA401) and the main power (occupancy DP 0x0301) as the KTH reports them
    final view = c.hotelViewOf(node.uuid);
    final keyCard = hotelKeyCardTile(view, online: isOnline);
    final mainPower = hotelMainPowerTile(view, online: isOnline);
    // 1.8.0 (L-93.6): the room's lights and the master (KTH firmware 0.9.3)
    final master = c.hasMasterLights(node.uuid)
        ? hotelMasterTile(c.masterLightsOf(node.uuid),
            online: isOnline, pressing: c.isMasterPressing(node.uuid), going: c.masterGoingOf(node.uuid))
        : null;

    return NodeDetailStyles.wrapWithClampedMediaQuery(
      context,
      Scaffold(
        backgroundColor: NodeDetailStyles.pageBackground,
        appBar: NodeDetailAppBar(
          node: node,
          displayName: displayName,
          onBack: () => Navigator.pop(context),
          actionContext: actionContext,
        ),
        body: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: NodeDetailStyles.kContentMaxWidth),
              // 1.7.0: pull down = read the key card and the main power again
              child: RefreshIndicator(
                color: NodeDetailStyles.primaryOrange,
                onRefresh: () => _readHotelAgain(c, node.uuid),
                child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                padding: const EdgeInsets.symmetric(
                  horizontal: NodeDetailStyles.kSideMargin,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Health Banner if any
                    if (banner != null && !removed) ...[
                      NodeHealthBanner(
                        banner: banner,
                        busy: c.isProvisioning,
                        onAction: () => runBannerAction(context, c, node.uuid, banner.action),
                        // 1.7.0: readable on the light banner (V2: white text)
                        textStyle: NodeDetailStyles.captionStyle.copyWith(color: AppColors.deepCharcoal),
                        actionStyle: NodeDetailStyles.captionStyle.copyWith(
                          fontWeight: NodeDetailStyles.emphasisWeight,
                          color: AppColors.deepCharcoal,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      const SizedBox(height: NodeDetailStyles.kBlockGap),
                    ],

                    // Block 1: Header Card
                    NodeDetailStaggeredEntrance(
                      index: 0,
                      child: NodeDetailHeaderCard(
                        icon: Icons.vpn_key_outlined,
                        title: 'KTH',
                        titleFontWeight: FontWeight.w400,
                        addressText: addressText,
                        isOnline: isOnline,
                        showStatusBadge: false,
                        showIconBackground: false,
                      ),
                    ),
                    BoardAttentionLines(
                      nodeUuid: node.uuid,
                      textStyle: NodeDetailStyles.captionStyle,
                      padding: const EdgeInsets.only(top: 10, left: 4, right: 4),
                      // 1.10.0: Keetronics' header has no room-link chips - the link's problems are told here
                      headerShowsLink: false,
                    ),
                    const SizedBox(height: NodeDetailStyles.kBlockGap),

                    // Block 2: Section Label "KEY TAG HOLDER"
                    NodeDetailStaggeredEntrance(
                      index: 1,
                      child: const NodeDetailSectionLabel(
                        label: 'KEY TAG HOLDER',
                        fontSize: 20,
                      ),
                    ),
                    const SizedBox(height: NodeDetailStyles.kSectionLabelGap),

                    // Block 3: Status Tiles (Key card & Main power)
                    NodeDetailStaggeredEntrance(
                      index: 2,
                      child: NodeStatusTilesGroup(
                        tile1: NodeStatusTileItem(
                          icon: Icons.credit_card_outlined,
                          iconColor: NodeDetailStyles.primaryOrange,
                          label: 'Key card',
                          labelFontSize: 19,
                          value: keyCard.value,
                          valueFontSize: 21,
                          valueMaxLines: 3,
                          valueFontWeight: FontWeight.w400,
                          caption: keyCard.caption,
                          captionFontSize: 17,
                          isActive: keyCard.active,
                          isWarning: keyCard.warning,
                        ),
                        tile2: NodeStatusTileItem(
                          icon: Icons.power_settings_new_outlined,
                          iconColor: NodeDetailStyles.primaryOrange,
                          label: 'Main power',
                          labelFontSize: 19,
                          value: mainPower.value,
                          valueFontSize: 21,
                          valueMaxLines: 3,
                          valueFontWeight: FontWeight.w400,
                          caption: mainPower.caption,
                          captionFontSize: 17,
                          isActive: mainPower.active,
                          isWarning: mainPower.warning,
                        ),
                      ),
                    ),
                    if (master != null) ...[
                      const SizedBox(height: 8),
                      NodeDetailStaggeredEntrance(
                        index: 2,
                        child: NodeStatusTilesGroup(
                          key: const ValueKey('kth-master-tile'),
                          // 1.10.0: in Keetronics' KTH tile look (as Key card / Main power); a button for TalkBack
                          tile1: NodeStatusTileItem(
                            icon: Icons.lightbulb_outline,
                            iconColor: NodeDetailStyles.primaryOrange,
                            label: 'Master',
                            labelFontSize: 19,
                            value: master.value,
                            valueFontSize: 21,
                            valueFontWeight: FontWeight.w400,
                            caption: master.caption,
                            captionFontSize: 17,
                            isActive: master.active,
                            isWarning: master.warning,
                            tappable: true,
                            // 17 px at text scale 1.2 on a 320 dp phone: up to 3 lines
                            captionMaxLines: 3,
                            // 1.9.0 (L-5): no second press while one waits for its lights
                            onTap: c.isMasterPressing(node.uuid)
                                ? null
                                : () => pressMasterFlow(actionContext ?? context, c, node.uuid),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),

                    // Block 4: Note text (1.9.0 (S-3, L-5): and what the master does)
                    NodeDetailStaggeredEntrance(
                      index: 3,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          'Report only. Main power follows room occupancy. When the card leaves, the KTH keeps power on for the card-out delay.'
                          '${master != null ? ' $kMasterHelpText' : ''}',
                          key: const ValueKey('kth-note'),
                          style: _kthNoteStyle,
                        ),
                      ),
                    ),
                    const SizedBox(height: NodeDetailStyles.kBlockGap),

                    // Block 5: no "SCENES" label (Keetronics 1.7.0+9 copy) - its gap stays
                    const SizedBox(height: NodeDetailStyles.kSectionLabelGap),

                    // Block 6: Scenes Control Card
                    NodeDetailStaggeredEntrance(
                      index: 5,
                      child: _buildKthScenesCard(context, c, nodeLamps),
                    ),
                    // 1.9.0 (L-9, S-5): DND needs the card, MMR / laundry do not
                    if (nodeLamps.any((l) => isServiceDeviceType(l.deviceType))) ...[
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          kServicesCardNoteText,
                          key: const ValueKey('kth-services-note'),
                          style: _kthNoteStyle,
                        ),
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
      ),
    );
  }

  Widget _buildKthScenesCard(BuildContext context, MeshController c, List<LampElement> nodeLamps) {
    // 1.7.0: only the devices the KTH really has (its program's keys), by their device type - V2 always drew a "Do not
    // disturb" and a "Make my room" row (dead switches when the KTH has none) and took any label with "room" for MMR
    final dndLamp = nodeLamps.cast<LampElement?>().firstWhere((l) => l!.deviceType == kDevDoNotDisturb, orElse: () => null);
    final mmrLamp = nodeLamps.cast<LampElement?>().firstWhere((l) => l!.deviceType == kDevMakeMyRoom, orElse: () => null);
    final otherLamps = nodeLamps.where((l) => l != dndLamp && l != mmrLamp).toList();

    if (nodeLamps.isEmpty) {
      return const NodeControlCard(
        children: [
          Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No keys configured for this KTH.',
              textAlign: TextAlign.center,
              style: NodeDetailStyles.captionStyle,
            ),
          ),
        ],
      );
    }

    return NodeControlCard(
      children: [
        // Do Not Disturb row
        if (dndLamp != null)
          NodeControlRow(
            icon: Icons.do_not_disturb_on,
            name: dndLamp.label,
            isOn: dndLamp.displayOn,
            isPending: c.showsPending(dndLamp),
            onToggle: (val) => toggleLamp(context, c, dndLamp, val),
            onRename: () => renameLamp(context, c, dndLamp),
            iconSize: 30,
            tileBoxSize: 56,
            nameFontSize: 19,
            alwaysPrimaryIcon: true,
            showIconBackground: false,
            showStateLabel: false,
          ),

        // Make My Room row
        if (mmrLamp != null)
          NodeControlRow(
            icon: Icons.cleaning_services,
            name: mmrLamp.label,
            isOn: mmrLamp.displayOn,
            isPending: c.showsPending(mmrLamp),
            onToggle: (val) => toggleLamp(context, c, mmrLamp, val),
            onRename: () => renameLamp(context, c, mmrLamp),
            iconSize: 30,
            tileBoxSize: 56,
            nameFontSize: 19,
            alwaysPrimaryIcon: true,
            showIconBackground: false,
            showStateLabel: false,
          ),

        // Any additional real scenes/services on this board
        for (final lamp in otherLamps)
          NodeControlRow(
            icon: _iconForDevice(lamp),
            customIcon: lamp.deviceType == kDevSwitch ? LampIconWidget(isOn: lamp.displayOn, size: 28) : null,
            name: lamp.label,
            isOn: lamp.displayOn,
            isPending: c.showsPending(lamp),
            stateNote: lamp.outOfStep ? kOutOfStepText : null,
            // 1.10.0 (review G-1, D7): the out-of-step note in their 18 px note size - the state line is hidden on
            // these rows, so this size is the note's only (it was the 12 px caption under their 19 px names)
            stateFontSize: _kthNoteStyle.fontSize,
            onToggle: (val) => toggleLamp(context, c, lamp, val),
            onRename: () => renameLamp(context, c, lamp),
            iconSize: 30,
            tileBoxSize: 56,
            nameFontSize: 19,
            alwaysPrimaryIcon: true,
            showIconBackground: false,
            showStateLabel: false,
          ),
      ],
    );
  }

  IconData _iconForDevice(LampElement lamp) {
    switch (lamp.deviceType) {
      case kDevLaundry:
        return Icons.local_laundry_service;
      case kDevScene:
        return Icons.auto_awesome;
      default:
        return Icons.lightbulb_outline;
    }
  }
}

// =============================================================================
// 2. Corridor Node Detail View
// =============================================================================

class CorridorNodeDetailView extends StatelessWidget {
  const CorridorNodeDetailView({super.key, required this.node, this.actionContext});

  final ProvisionedMeshNode node;

  /// R1-1: the context Re-add / Reset / Delete / Move run on - DeviceDetailScreen's, which lives as long as the
  /// route (this page is replaced by the "reset" page while such a flow still runs, and its dialogs would be lost).
  final BuildContext? actionContext;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final displayName = c.getNodeDisplayName(node.uuid);
    final isOnline = c.isNodeActive(node.uuid);
    final room = c.getRoomForBoard(node.uuid);
    final kipl = c.isKiplBoard(node.uuid);
    final link = kipl ? c.roomLinkStatusOf(node.uuid) : null;
    final scenes = link?.scenes;
    final nodeLamps = c.lampsOfNode(node.uuid);
    final banner = c.bannerOf(node.uuid);
    final removed = c.isNodeReset(node.uuid);

    // 1.7.0: the board's real address and room group - nothing made up while they are not known
    final addressText = _addressText(c, node.uuid, link?.group);
    final groupHex = link?.group == null ? '-' : '0x${link!.group!.toRadixString(16).toUpperCase()}';

    // 1.7.0: "Linked" only when the room link is on (V2: any online board counted as linked)
    final bool isLinked = link?.isOn ?? false;

    // 1.7.0 (C-90.9 L-90.3): the corridor lock (DP 0xA501) as the panel reports it, "Release lock" while locked
    final view = c.hotelViewOf(node.uuid);
    final lock = hotelLockTile(view, online: isOnline);
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    final String linkStatusValue = link?.phase == RoomLinkPhase.needsFirmware
        ? 'needs panel firmware V0.8.0'
        : (isLinked ? 'Linked' : 'Unlinked');

    final bool hasLightingLoads = nodeLamps.any((l) =>
        l.isLoad &&
        !l.sceneOrService &&
        l.deviceType != kDevDoNotDisturb &&
        l.deviceType != kDevMakeMyRoom &&
        l.deviceType != kDevLaundry &&
        !l.label.toLowerCase().contains('disturb') &&
        !l.label.toLowerCase().contains('make my room') &&
        !l.label.toLowerCase().contains('dnd') &&
        !l.label.toLowerCase().contains('mmr'));
    final String controlsSectionLabel = hasLightingLoads ? 'CORRIDOR LIGHTING' : 'SCENES';

    return NodeDetailStyles.wrapWithClampedMediaQuery(
      context,
      Scaffold(
        backgroundColor: NodeDetailStyles.pageBackground,
        appBar: NodeDetailAppBar(
          node: node,
          displayName: displayName,
          onBack: () => Navigator.pop(context),
          actionContext: actionContext,
        ),
        body: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: NodeDetailStyles.kContentMaxWidth),
              // 1.7.0: pull down = read the corridor lock again
              child: RefreshIndicator(
                color: NodeDetailStyles.primaryOrange,
                onRefresh: () => _readHotelAgain(c, node.uuid),
                child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                padding: const EdgeInsets.symmetric(
                  horizontal: NodeDetailStyles.kSideMargin,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Health Banner if any
                    if (banner != null && !removed) ...[
                      NodeHealthBanner(
                        banner: banner,
                        busy: c.isProvisioning,
                        onAction: () => runBannerAction(context, c, node.uuid, banner.action),
                        // 1.7.0: readable on the light banner (V2: white text)
                        textStyle: NodeDetailStyles.captionStyle.copyWith(color: AppColors.deepCharcoal),
                        actionStyle: NodeDetailStyles.captionStyle.copyWith(
                          fontWeight: NodeDetailStyles.emphasisWeight,
                          color: AppColors.deepCharcoal,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      const SizedBox(height: NodeDetailStyles.kBlockGap),
                    ],

                    // Block 1: Header Card
                    NodeDetailStaggeredEntrance(
                      index: 0,
                      child: NodeDetailHeaderCard(
                        icon: Icons.meeting_room_outlined,
                        title: room?.name ?? displayName,
                        addressText: addressText,
                        isOnline: isOnline,
                        roomName: room?.name,
                        roomLinkText: link?.text,
                        roomScenesText: (scenes != null && !scenes.isOn) ? scenes.text : null,
                      ),
                    ),
                    BoardAttentionLines(
                      nodeUuid: node.uuid,
                      textStyle: NodeDetailStyles.captionStyle,
                      padding: const EdgeInsets.only(top: 10, left: 4, right: 4),
                      headerShowsLink: true,
                    ),
                    const SizedBox(height: NodeDetailStyles.kBlockGap),

                    // Block 2: Section Label "STATUS"
                    NodeDetailStaggeredEntrance(
                      index: 1,
                      child: const NodeDetailSectionLabel(label: 'STATUS'),
                    ),
                    const SizedBox(height: NodeDetailStyles.kSectionLabelGap),

                    // Block 3: Status Tiles ("Mesh link" live; "Motion" omitted as instructed; 1.7.0: the corridor lock)
                    NodeDetailStaggeredEntrance(
                      index: 2,
                      child: NodeStatusTilesGroup(
                        tile1: NodeStatusTileItem(
                          icon: Icons.link,
                          label: 'Mesh link',
                          value: linkStatusValue,
                          caption: 'Group $groupHex',
                          isActive: isLinked,
                          isWarning: link?.phase == RoomLinkPhase.needsFirmware,
                        ),
                        tile2: NodeStatusTileItem(
                          icon: view.locked ? Icons.lock_outline : Icons.lock_open_outlined,
                          label: 'Corridor lock',
                          value: lock.value,
                          caption: lock.caption,
                          isActive: lock.active,
                          isWarning: lock.warning,
                        ),
                      ),
                    ),
                    // 1.7.0 (L-90.3): while its room's KTH holds it, the panel's own keys cannot open its configuration
                    // window - "Release lock" frees it (DP SET 0xA501 = 0, never 1)
                    if (view.locked) ...[
                      const SizedBox(height: NodeDetailStyles.kSectionLabelGap),
                      _ReleaseLockButton(nodeUuid: node.uuid, enabled: linkUp && !view.releasing, busy: view.releasing),
                    ],
                    const SizedBox(height: NodeDetailStyles.kBlockGap),

                    // Block 4: Section Label
                    NodeDetailStaggeredEntrance(
                      index: 3,
                      child: NodeDetailSectionLabel(label: controlsSectionLabel),
                    ),
                    const SizedBox(height: NodeDetailStyles.kSectionLabelGap),

                    // Block 5: Control Card with Real Corridor Controls
                    NodeDetailStaggeredEntrance(
                      index: 4,
                      child: _buildCorridorControlsCard(context, c, nodeLamps),
                    ),
                    const SizedBox(height: 24),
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

  Widget _buildCorridorControlsCard(BuildContext context, MeshController c, List<LampElement> nodeLamps) {
    if (nodeLamps.isEmpty) {
      // Fallback if node has no lamps discovered yet
      return const NodeControlCard(
        children: [
          Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No controls configured for this corridor board.',
              textAlign: TextAlign.center,
              style: NodeDetailStyles.captionStyle,
            ),
          ),
        ],
      );
    }

    final List<Widget> controlRows = [];

    for (final lamp in nodeLamps) {
      final isNightMode = lamp.label.toLowerCase().contains('night');
      final isDnd = lamp.deviceType == kDevDoNotDisturb ||
          lamp.label.toLowerCase().contains('disturb') ||
          lamp.label.toLowerCase().trim() == 'dnd';
      final isMmr = lamp.deviceType == kDevMakeMyRoom ||
          lamp.label.toLowerCase().contains('make my room') ||
          lamp.label.toLowerCase().contains('clean') ||
          lamp.label.toLowerCase().trim() == 'mmr' ||
          lamp.label.toLowerCase().contains('maid') ||
          (lamp.label.toLowerCase().contains('room') && !lamp.label.toLowerCase().contains('light'));
      final isLaundry = lamp.deviceType == kDevLaundry || lamp.label.toLowerCase().contains('laundry');

      final IconData icon;
      Widget? customIcon;

      if (isDnd) {
        icon = Icons.do_not_disturb_on;
      } else if (isMmr) {
        icon = Icons.cleaning_services;
      } else if (isLaundry) {
        icon = Icons.local_laundry_service;
      } else if (isNightMode) {
        icon = Icons.bedtime_outlined;
      } else {
        icon = Icons.lightbulb_outline;
        customIcon = LampIconWidget(isOn: lamp.displayOn, size: 22);
      }

      controlRows.add(
        NodeControlRow(
          icon: icon,
          customIcon: customIcon,
          name: lamp.label,
          isOn: lamp.displayOn,
          isPending: c.showsPending(lamp),
          stateNote: lamp.outOfStep ? kOutOfStepText : null,
          onToggle: (val) => toggleLamp(context, c, lamp, val),
          onRename: () => renameLamp(context, c, lamp),
        ),
      );

      // If the lamp is a dimmer with slider support, add the Brightness slider (1.7.0: a fan its speed, a thermostat
      // its set point; the value is sent when the slider is let go)
      if (lamp.hasSlider) {
        final currentVal = (lamp.displayValue ?? lamp.levelMin).toDouble();
        controlRows.add(
          NodeDetailSliderRow(
            label: switch (lamp.deviceType) {
              kDevFan => 'Speed',
              kDevThermostat => 'Set point',
              _ => 'Brightness',
            },
            value: currentVal,
            min: lamp.levelMin.toDouble(),
            max: lamp.levelMax.toDouble(),
            percent: lamp.deviceType != kDevFan && lamp.deviceType != kDevThermostat,
            onChangeEnd: (newVal) => setLampValue(context, c, lamp, newVal.round()),
          ),
        );
      }
    }

    return NodeControlCard(children: controlRows);
  }
}

// =============================================================================
// 1.7.0 helpers
// =============================================================================

/// "Address 0x5b · Group 0xC000" from what the phone knows - "..." / "-" while it does not (V2 showed 0x5b / 0xC000).
String _addressText(MeshController c, String nodeUuid, int? group) {
  final unicast = c.knownUnicastOf(nodeUuid);
  final address = unicast == null ? '...' : '0x${unicast.toRadixString(16)}';
  final groupText = group == null ? '-' : '0x${group.toRadixString(16).toUpperCase()}';
  return 'Address $address · Group $groupText';
}

/// Pull to refresh: the key card / main power / corridor lock read again (nothing without a link).
Future<void> _readHotelAgain(MeshController c, String nodeUuid) async {
  if (c.proxyState != ProxyConnectionState.connected) return;
  await c.readHotelStates(nodeUuid, refresh: true);
}

/// The corridor page's "Release lock" (L-90.3): the confirmation, DP SET 0xA501 = 0, a toast with the outcome.
class _ReleaseLockButton extends StatelessWidget {
  const _ReleaseLockButton({required this.nodeUuid, required this.enabled, required this.busy});

  final String nodeUuid;
  final bool enabled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.read<MeshController>();
    return SizedBox(
      height: NodeDetailStyles.kMinTapTarget,
      child: OutlinedButton.icon(
        key: const ValueKey('corridor-release'),
        style: OutlinedButton.styleFrom(
          foregroundColor: NodeDetailStyles.primaryOrange,
          side: BorderSide(color: enabled ? NodeDetailStyles.primaryOrange : NodeDetailStyles.dividerColor),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: enabled
            ? () => releaseCorridorLockFlow(
                  context,
                  c,
                  nodeUuid,
                  titleStyle: NodeDetailStyles.subtitleStyle,
                  messageStyle: NodeDetailStyles.bodyStyle,
                )
            : null,
        icon: busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: NodeDetailStyles.primaryOrange),
              )
            : const Icon(Icons.lock_open_rounded, size: 18),
        label: Text(busy ? 'Releasing...' : 'Release lock', style: NodeDetailStyles.bodyStyle.copyWith(
          color: enabled ? NodeDetailStyles.primaryOrange : NodeDetailStyles.secondaryColor,
        )),
      ),
    );
  }
}
