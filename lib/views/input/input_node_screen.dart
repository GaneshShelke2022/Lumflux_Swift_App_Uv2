// input_node_screen.dart - Lumflux Swift 1.2.0: the dashboard of one TRF-02 Input Node
// (Input_Node_Design.md section 5): 12 channel tiles + 6 RF tiles with their live values (STATE_GET every
// 3 s while the screen is open, plus EVENT_NOTIFY and Sensor Status as they come), LINK_DOWN shown; from
// here the channel / mapping / rule editors, the event log, diagnostics, the default group and sensor
// publication, read / restore of the tables and the factory reset.
// 1.6.0 (ADIO_V020_design.md section 3, the AD IO Module = TRF02-ESP-IO 0.2.0), in the V2 look since 1.7.0:
//   - the node is "AD IO Module" from firmware 0.2.0 (or its KIPL-IO- name until it answered), else as before (C-IO.1);
//   - Identify in the top bar (C-IO.4: the status LED blinks 10 s; "needs firmware 0.2.0" without an answer);
//   - the guided presence set-up ("Presence / proximity sensor -> lights", C-IO.3) as a card above the inputs;
//   - a binary input's state in words (Detected / Clear, Active / Inactive, Pressed / Released, open / closed);
//   - "Reset without the app" (C-IO.5, the power-cycle reset) in the menu and the factory set-up of 0.2.0 (C-IO.2)
//     in the factory reset's text; no RF key tiles on a board whose DIAG says "no radio" (C-IO.6).
// 1.8.0 (GWE_V093_design.md L-93.2, L-93.4, L-93.5): the room set-ups (two-way switch, door contact, balcony door) as
// cards under the presence one (room_input_setup_screen.dart RoomInputEntries; only for firmware 0.4.0 and later).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-7): the live STATE_GET every 15 s (was 3 s) and at once when
// an EVENT_NOTIFY gap says notifications were lost (InputNodeService.startLive).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../mesh/input_node_requests.dart';
import '../../mesh/input_node_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import 'input_channel_screen.dart';
import 'input_diagnostics_screen.dart';
import 'input_log_screen.dart';
import 'input_settings_sheet.dart';
import 'input_widgets.dart';
import 'presence_setup_screen.dart';
import 'room_input_setup_screen.dart';

/// 1.6.0: the second line of the input node's entry on the board page and the room page.
String inputNodeEntryText(bool adio) => adio
    ? 'Inputs, presence set-up, mappings, rules and the event log'
    : 'Inputs, RF keys, mappings, rules and the event log';

/// 1.6.0 (C-IO.2): what the factory reset (CFG_CLEAR) loads, per firmware.
String inputFactorySetupText(bool adio) => adio
    ? 'Input 1-8 digital (push buttons), ESP A1-A4 off, no mappings, no rules'
    : 'Input 1-4 analog, Input 5-8 digital, ESP A1-A4 off, no mappings, no rules';

/// 1.6.0 (C-IO.5): the power-cycle reset, explained (menu "Reset without the app", diagnostics).
Future<void> showPowerCycleResetHelp(BuildContext context) => showDialog<void>(
      context: context,
      builder: (ctx) => Theme(
        data: InputDeviceTypography.createScopedTheme(ctx),
        child: AlertDialog(
          backgroundColor: AppColors.pureWhite,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('Reset without the app', style: InputDeviceTypography.subtitleStyle),
          content: Text(
            '$kAdioPowerCycleResetText\n\n'
            'Its status LED then blinks fast (waiting to be added): add it again with "+" on Home. Every input set-up, '
            'mapping and rule is back to the factory set-up (Input 1-8 digital).\n\n'
            'Use it when the module belongs to a network you cannot reach any more. While it is in this network, '
            '"Reset Node" on its board page does the same from the phone.',
            style: InputDeviceTypography.bodyStyle.copyWith(color: InputDeviceTypography.textColor),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('OK', style: InputDeviceTypography.labelStyle.copyWith(color: AppColors.actionOrange)),
            ),
          ],
        ),
      ),
    );

class InputNodeScreen extends StatefulWidget {
  const InputNodeScreen({super.key, required this.nodeUuid});

  final String nodeUuid;

  @override
  State<InputNodeScreen> createState() => _InputNodeScreenState();
}

class _InputNodeScreenState extends State<InputNodeScreen> {
  late final InputNodeService _service;
  bool _readingChannels = false;
  bool _identifying = false;

  @override
  void initState() {
    super.initState();
    _service = context.read<InputNodeService>();
    _service.startLive(widget.nodeUuid);
    WidgetsBinding.instance.addPostFrameCallback((_) => _readChannelsIfNeeded());
  }

  @override
  void dispose() {
    _service.stopLive(widget.nodeUuid);
    super.dispose();
  }

  /// The tiles need names, types and units: the channel configurations are read once when unknown.
  Future<void> _readChannelsIfNeeded() async {
    final state = _service.stateOf(widget.nodeUuid);
    if (state == null || !mounted) return;
    final c = context.read<MeshController>();
    if (c.proxyState != ProxyConnectionState.connected) return;
    if (state.tables.channels.every((ch) => ch != null)) return;
    await _readChannels();
  }

  Future<void> _readChannels() async {
    if (_readingChannels) return;
    setState(() => _readingChannels = true);
    try {
      await _service.readChannels(widget.nodeUuid);
      unawaited(_service.readInfo(widget.nodeUuid));
    } catch (e) {
      if (mounted) AppToast.show(context, message: 'Could not read the channels: $e', variant: AppToastVariant.error);
    } finally {
      if (mounted) setState(() => _readingChannels = false);
    }
  }

  Future<void> _readAllTables() async {
    final t = await runInputTask(context, 'Reading the input node', (status) async {
      return _service.readTables(widget.nodeUuid,
          progress: (done, total) => status('Channels, mappings and rules: $done of $total'));
    });
    if (!mounted) return;
    AppToast.show(context,
        message: t.complete
            ? 'Every table was read.'
            : '${t.readCount} of ${InputNodeTables.totalCount} entries read - the others did not answer.',
        variant: t.complete ? AppToastVariant.success : AppToastVariant.warning);
  }

  Future<void> _restore() async {
    final ok = await AppConfirmationDialog.show(
      context,
      title: 'Restore from the backup?',
      message: 'The channel set-up, mappings and rules of the imported backup are written to this input node '
          'and read back. What the node holds now is replaced.',
      confirmLabel: 'Restore',
      titleStyle: InputDeviceTypography.subtitleStyle,
      confirmStyle: InputDeviceTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      cancelStyle: InputDeviceTypography.secondaryStyle,
      theme: InputDeviceTypography.createScopedTheme(context),
    );
    if (ok != true || !mounted) return;
    final failed = await runInputTask(context, 'Restoring', (status) {
      return _service.restore(widget.nodeUuid, progress: (done, total) => status('Written $done of $total'));
    });
    if (mounted) showProblems(context, 'Restore', failed, okText: 'Every entry was written and read back.');
  }

  Future<void> _factoryReset(bool adio) async {
    final ok = await AppConfirmationDialog.show(
      context,
      title: adio ? 'Factory reset the AD IO Module?' : 'Factory reset the input node?',
      message: 'Every channel set-up, mapping and rule of this ${adio ? 'module' : 'input node'} goes back to the '
          'factory defaults (${inputFactorySetupText(adio)}). The ${adio ? 'module' : 'node'} stays in the '
          'network.',
      confirmLabel: 'Reset',
      isDangerous: true,
      titleStyle: InputDeviceTypography.subtitleStyle,
      confirmStyle: InputDeviceTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      cancelStyle: InputDeviceTypography.secondaryStyle,
      theme: InputDeviceTypography.createScopedTheme(context),
    );
    if (ok != true || !mounted) return;
    final status = await runInputTask(context, 'Factory reset', (_) => _service.factoryReset(widget.nodeUuid));
    if (!mounted) return;
    if (status == kInStatusOk) {
      AppToast.show(context, message: 'The node is back to its factory set-up.', variant: AppToastVariant.success);
      unawaited(_readChannels());
    } else {
      AppToast.show(context,
          message: status == null ? 'No answer from the input node.' : 'Refused: ${inputStatusText(status)}.',
          variant: AppToastVariant.error);
    }
  }

  /// 1.6.0 (C-IO.4): the status LED blinks for 10 s.
  Future<void> _identify(String name) async {
    if (_identifying) return;
    setState(() => _identifying = true);
    try {
      final r = await _service.identify(widget.nodeUuid);
      if (mounted) {
        AppToast.show(context,
            message: r.text(name), variant: r.ok ? AppToastVariant.success : AppToastVariant.warning);
      }
    } finally {
      if (mounted) setState(() => _identifying = false);
    }
  }

  Future<void> _openPresenceSetup({int? channel}) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => PresenceSetupScreen(nodeUuid: widget.nodeUuid, channel: channel)));

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final service = context.watch<InputNodeService>();
    final state = service.stateOf(widget.nodeUuid);
    final name = c.getNodeDisplayName(widget.nodeUuid);
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    final adio = state?.isAdio(name: name) ?? false;
    // C-IO.6: a Holtek without radio - its RF keys never fire
    final noRadio = state?.diag?.noRadio ?? false;

    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            title: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: InputDeviceTypography.titleStyle,
            ),
            actions: [
              if (state != null)
                IconButton(
                  key: const ValueKey('input-identify'),
                  tooltip: 'Identify: its status LED blinks for $kInIdentifySeconds s',
                  onPressed: linkUp && !_identifying ? () => _identify(name) : null,
                  icon: _identifying
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(Icons.wb_twilight_rounded, color: linkUp ? AppColors.actionOrange : AppColors.mediumGray),
                ),
              IconButton(
                tooltip: 'Read the channels again',
                onPressed: linkUp && !_readingChannels ? _readChannels : null,
                icon: _readingChannels
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh),
              ),
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                constraints: InputDeviceTypography.menuConstraints,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                onSelected: (v) async {
                  switch (v) {
                    case 'presence':
                      await _openPresenceSetup();
                    case 'log':
                      await Navigator.push(
                          context, MaterialPageRoute(builder: (_) => InputLogScreen(nodeUuid: widget.nodeUuid)));
                    case 'diag':
                      await Navigator.push(
                          context, MaterialPageRoute(builder: (_) => InputDiagnosticsScreen(nodeUuid: widget.nodeUuid)));
                    case 'settings':
                      await showInputSettingsSheet(context, widget.nodeUuid);
                    case 'readall':
                      await _readAllTables();
                    case 'restore':
                      await _restore();
                    case 'reset':
                      await _factoryReset(adio);
                    case 'powercycle':
                      await showPowerCycleResetHelp(context);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'presence',
                    enabled: linkUp,
                    padding: InputDeviceTypography.menuItemPadding,
                    child: Text('Set up a presence sensor',
                        style: inputControlStyle(InputDeviceTypography.menuItemStyle, InputDeviceTypography.textColor, linkUp)),
                  ),
                  PopupMenuItem(
                    value: 'log',
                    padding: InputDeviceTypography.menuItemPadding,
                    child: Text('Event log', style: InputDeviceTypography.menuItemStyle),
                  ),
                  PopupMenuItem(
                    value: 'diag',
                    padding: InputDeviceTypography.menuItemPadding,
                    child: Text('Diagnostics', style: InputDeviceTypography.menuItemStyle),
                  ),
                  PopupMenuItem(
                    value: 'settings',
                    padding: InputDeviceTypography.menuItemPadding,
                    child: Text('Default group and sensors', style: InputDeviceTypography.menuItemStyle),
                  ),
                  PopupMenuItem(
                    value: 'readall',
                    enabled: linkUp,
                    padding: InputDeviceTypography.menuItemPadding,
                    child: Text('Read all tables',
                        style: inputControlStyle(InputDeviceTypography.menuItemStyle, InputDeviceTypography.textColor, linkUp)),
                  ),
                  if (state?.pendingRestore != null)
                    PopupMenuItem(
                      value: 'restore',
                      enabled: linkUp,
                      padding: InputDeviceTypography.menuItemPadding,
                      child: Text('Restore from backup',
                          style: inputControlStyle(InputDeviceTypography.menuItemStyle, InputDeviceTypography.textColor, linkUp)),
                    ),
                  PopupMenuItem(
                    value: 'reset',
                    enabled: linkUp,
                    padding: InputDeviceTypography.menuItemPadding,
                    child: Text(
                      'Factory reset',
                      style: inputControlStyle(InputDeviceTypography.menuItemStyle, AppColors.dangerRed, linkUp),
                    ),
                  ),
                  if (adio)
                    PopupMenuItem(
                      value: 'powercycle',
                      padding: InputDeviceTypography.menuItemPadding,
                      child: Text('Reset without the app', style: InputDeviceTypography.menuItemStyle),
                    ),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: state == null
                ? Center(
                    child: Text(
                      'This board is not an input node of this network.',
                      style: InputDeviceTypography.secondaryStyle,
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () async {
                      await service.pollNow(widget.nodeUuid);
                    },
                    child: ListView(
                      padding: const EdgeInsets.all(AppTheme.spaceLG),
                      children: [
                        _HeaderCard(
                            state: state,
                            adio: adio,
                            linkUp: linkUp,
                            defaultGroup: service.defaultGroupOf(widget.nodeUuid)),
                        if (state.pendingRestore != null)
                          Padding(
                            padding: const EdgeInsets.only(top: AppTheme.spaceMD),
                            child: InputCard(
                              onTap: linkUp ? _restore : null,
                              child: Row(children: [
                                const Icon(Icons.restore, color: AppColors.infoBlue),
                                const SizedBox(width: 12),
                                Expanded(
                                    child: Text(
                                      'A backup of this node\'s tables was imported. Tap to write it to the node.',
                                      style: InputDeviceTypography.secondaryStyle,
                                    )),
                              ]),
                            ),
                          ),
                        // 1.6.0 (C-IO.3): the guided set-up, where it is found
                        Padding(
                          padding: const EdgeInsets.only(top: AppTheme.spaceMD),
                          child: InputCard(
                            key: const ValueKey('presence-setup-entry'),
                            onTap: linkUp ? () => _openPresenceSetup() : null,
                            child: Row(children: [
                              const Icon(Icons.directions_walk, color: AppColors.actionOrange),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('Presence / proximity sensor -> lights', style: InputDeviceTypography.subtitleStyle),
                                  const SizedBox(height: 2),
                                  Text('Lights on when someone is there, off a few minutes after the last presence.',
                                      style: InputDeviceTypography.secondaryStyle),
                                ]),
                              ),
                              Text('Set up',
                                  style: InputDeviceTypography.labelStyle
                                      .copyWith(color: linkUp ? AppColors.actionOrange : AppColors.mediumGray)),
                              const Icon(Icons.chevron_right, color: AppColors.mediumGray),
                            ]),
                          ),
                        ),
                        // 1.8.0 (L-93.2, L-93.4, L-93.5): the room set-ups (firmware 0.4.0)
                        RoomInputEntries(nodeUuid: widget.nodeUuid, linkUp: linkUp),
                        const InputSectionTitle('Inputs'),
                        _Grid(children: [
                          for (var ch = 0; ch < kInputChannels; ch++)
                            _SourceTile(nodeUuid: widget.nodeUuid, index: ch, state: state),
                        ]),
                        const InputSectionTitle('RF remote keys'),
                        if (noRadio)
                          Text('$kInNoRadioText - this module has no radio, RF remote keys are not used.',
                              key: const ValueKey('input-no-radio'),
                              style: InputDeviceTypography.captionStyle
                                  .copyWith(color: InputDeviceTypography.secondaryColor))
                        else
                          _Grid(children: [
                            for (var s = kInputFirstRfSource; s < kInputSources; s++)
                              _SourceTile(nodeUuid: widget.nodeUuid, index: s, state: state),
                          ]),
                        if (!linkUp)
                          Padding(
                            padding: const EdgeInsets.only(top: AppTheme.spaceLG),
                            child: Text(
                              'Not connected - values and set-up need a link to the mesh.',
                              textAlign: TextAlign.center,
                              style: InputDeviceTypography.captionStyle.copyWith(color: InputDeviceTypography.secondaryColor),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.state, required this.adio, required this.linkUp, required this.defaultGroup});

  final InputNodeState state;
  final bool adio;
  final bool linkUp;
  final int? defaultGroup;

  @override
  Widget build(BuildContext context) {
    final info = state.info;
    final firmware = state.firmware;
    final anyLinkDown = state.live.any((l) => l.state?.linkDown ?? false);
    return InputCard(
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: AppColors.softShield, borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.sensors, color: AppColors.actionOrange),
          ),
          const SizedBox(width: AppTheme.spaceMD),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  adio ? '$kAdioProductName (TRF-02)' : 'RF Input Module (TRF-02)',
                  key: const ValueKey('input-kind'),
                  style: InputDeviceTypography.subtitleStyle,
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    'Address 0x${state.unicast.toRadixString(16).padLeft(4, '0')}',
                    if (firmware != null) 'firmware ${firmware.join('.')}',
                    defaultGroup == null ? 'no default group' : 'group 0x${defaultGroup!.toRadixString(16)}',
                  ].join(' - '),
                  style: InputDeviceTypography.captionStyle.copyWith(color: InputDeviceTypography.secondaryColor),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  InputTag(linkUp ? 'connected' : 'offline',
                      color: linkUp ? AppColors.successGreen : AppColors.mediumGray),
                  if (anyLinkDown) const InputTag('Holtek link down', color: AppColors.dangerRed),
                  if (info != null && !info.matchesApp) const InputTag('other protocol', color: AppColors.warningOrange),
                  if (state.diag?.noRadio ?? false) const InputTag('inputs only', color: AppColors.infoBlue),
                  if (state.lostNotifications > 0)
                    InputTag('${state.lostNotifications} events missed', color: AppColors.warningOrange),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final columns = box.maxWidth > 520 ? 3 : 2;
        const gap = AppTheme.spaceMD;
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final child in children) SizedBox(width: width, child: child),
        ]);
      });
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.nodeUuid, required this.index, required this.state});

  final String nodeUuid;
  final int index;
  final InputNodeState state;

  @override
  Widget build(BuildContext context) {
    final cfg = state.configOf(index);
    final live = state.live[index];
    // 1.6.0 (C-IO.3): an input that holds the presence recipe says so
    final presence = index < kInputChannels && presenceSetupOf(cfg, state.tables.rules[index]) != null;
    final view = channelView(index, cfg, live, presence: presence);
    final maps = state.tables.mappings[index].where((m) => m != null && !m.isEmpty).length;
    final subtitle = isRfSource(index)
        ? (live.lastEventAt == null ? 'RF key' : agoText(live.lastEventAt))
        : presence
            ? 'presence sensor'
            : cfg == null
                ? inputSourceName(index)
                : '${inputChannelTypeName(cfg.type)}${cfg.isAnalog ? ' - ${inputSensorTypeName(cfg.sensorType)}' : ''}';
    return InputCard(
      key: ValueKey('input-tile-$index'),
      padding: const EdgeInsets.all(AppTheme.spaceMD),
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => InputChannelScreen(nodeUuid: nodeUuid, index: index))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(view.icon, size: 20, color: view.active ? AppColors.actionOrange : AppColors.mediumGray),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                sourceTitle(index, cfg),
                overflow: TextOverflow.ellipsis,
                style: InputDeviceTypography.bodyStyle.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w400,
                  color: InputDeviceTypography.textColor,
                ),
              ),
            ),
            if (maps > 0)
              Text(
                '$maps',
                style: InputDeviceTypography.captionStyle.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w400,
                  color: InputDeviceTypography.secondaryColor,
                ),
              ),
            if (maps > 0) const Icon(Icons.link, size: 14, color: AppColors.mediumGray),
          ]),
          const SizedBox(height: 8),
          Text(
            view.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: InputDeviceTypography.subtitleStyle.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w400,
              color: view.color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: InputDeviceTypography.captionStyle.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w400,
              color: InputDeviceTypography.secondaryColor,
            ),
          ),
          if (!isRfSource(index) && live.lastEvent != null)
            Text(
              '${inputEventName(live.lastEvent!.event)} ${agoText(live.lastEventAt)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: InputDeviceTypography.captionStyle.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w400,
                color: InputDeviceTypography.secondaryColor,
              ),
            ),
        ],
      ),
    );
  }
}
