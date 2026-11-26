// input_channel_screen.dart - Lumflux Swift 1.2.0: one source of an Input Node (channel 0..11 or RF key):
// live value, set-up summary (-> ChannelEditorScreen), the 4 mapping slots (-> MappingEditorScreen, Test),
// copy the mappings to another source, and the 4 rules of an analog channel (-> RuleEditorScreen).
// 1.6.0 (ADIO_V020_design.md C-IO.3): the rules of a DIGITAL channel too when the node's firmware is 0.2.0 or later
// (V0.1.0 stored them but never ran them, so a 0.1.0 node shows no rules there, as before); a 0/1 rule reads "is
// active" / "inactive for 5 min"; "Set up as presence sensor" (presence_setup_screen.dart) on Input 1..8.
// 1.8.0 (GWE_V093_design.md L-93.2): "Set up as two-way switch" (room_input_setup_screen.dart) under it once the
// module's firmware is known as 0.4.0; "Copy to..." knows event 9.
// 1.8.0 review fix (L180-3): a mapping / rule row of a room action names its device ("room: toggle Lamp 3 (Room
// panel)", the door's "entrance light: ...") and says "to the room (room link) - sent 3 times" - not the record's unused
// destination and copies.
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-7): the live poll asks only this channel (STATE_GET first =
// the channel, count 1; an RF key's page every channel, as before), every 15 s and at an EVENT_NOTIFY gap.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../mesh/input_node_service.dart';
import '../../mesh/mesh_requests.dart' show meshHex;
import '../../mesh/scene_codec.dart';
import '../../mesh/sensor_data.dart';
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import 'channel_editor_screen.dart';
import 'input_widgets.dart';
import 'mapping_editor_screen.dart';
import 'presence_setup_screen.dart';
import 'room_input_setup_screen.dart';
import 'rule_editor_screen.dart';

class InputChannelScreen extends StatefulWidget {
  const InputChannelScreen({super.key, required this.nodeUuid, required this.index});

  final String nodeUuid;

  /// Source index 0..17 (0..11 channels, 12..17 RF keys).
  final int index;

  @override
  State<InputChannelScreen> createState() => _InputChannelScreenState();
}

class _InputChannelScreenState extends State<InputChannelScreen> {
  late final InputNodeService _service;
  bool _loading = false;
  SensorReading? _sensor;

  bool get _isChannel => widget.index < kInputChannels;

  // 1.9.0 (L-7): the live poll asks only this channel (an RF key has no channel state: every channel, as before)
  int get _liveFirst => _isChannel ? widget.index : 0;
  int get _liveCount => _isChannel ? 1 : 0;

  @override
  void initState() {
    super.initState();
    _service = context.read<InputNodeService>();
    _service.startLive(widget.nodeUuid, first: _liveFirst, count: _liveCount);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _service.stopLive(widget.nodeUuid, first: _liveFirst, count: _liveCount);
    super.dispose();
  }

  bool get _linkUp => context.read<MeshController>().proxyState == ProxyConnectionState.connected;

  /// Reads this source's mappings (and the rules of an analog channel) so the screen shows the node's truth.
  Future<void> _load() async {
    if (!mounted || !_linkUp) return;
    setState(() => _loading = true);
    try {
      final state = _service.stateOf(widget.nodeUuid);
      if (_isChannel && state?.configOf(widget.index) == null) await _service.readChannels(widget.nodeUuid);
      await _service.readMappings(widget.nodeUuid, widget.index);
      // 1.6.0: digital channels have rules from firmware 0.2.0 (C-IO.3)
      if (_isChannel && _service.rulesRunOn(widget.nodeUuid, widget.index)) {
        await _service.readRules(widget.nodeUuid, widget.index);
      }
    } catch (e) {
      if (mounted) AppToast.show(context, message: 'Could not read: $e', variant: AppToastVariant.error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _readSensor() async {
    final r = await _service.readSensor(widget.nodeUuid, widget.index);
    if (!mounted) return;
    setState(() => _sensor = r);
    if (r == null) AppToast.show(context, message: 'No answer from the sensor.', variant: AppToastVariant.warning);
  }

  Future<void> _test(InputMapping m) => runInputTest(context, widget.nodeUuid, widget.index, m.event);

  Future<void> _copyMappings(InputNodeState state) async {
    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Copy the mappings to', style: InputDeviceTypography.subtitleStyle),
        children: [
          for (var s = 0; s < kInputSources; s++)
            if (s != widget.index)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, s),
                child: Text(sourceTitle(s, state.configOf(s)), style: InputDeviceTypography.bodyStyle),
              ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    final allowed = mappingEventsFor(target, state.configOf(target), room: isRoomFirmware(state.firmware));
    final events = [
      for (final m in state.tables.mappings[widget.index])
        if (m != null && !m.isEmpty) m.event,
    ];
    final unsupported = events.where((e) => !allowed.contains(e)).toSet();
    if (unsupported.isNotEmpty) {
      AppToast.show(context,
          message: '${sourceTitle(target, state.configOf(target))} cannot produce '
              '${unsupported.map(inputEventName).join(', ')} - set it up first, or edit the mappings after copying.',
          variant: AppToastVariant.warning,
          duration: const Duration(seconds: 6));
    }
    final failed = await runInputTask(
        context, 'Copying the mappings', (_) => _service.copyMappings(widget.nodeUuid, widget.index, target));
    if (mounted) showProblems(context, 'Mappings copied', failed, okText: 'All 4 slots were written and read back.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final service = context.watch<InputNodeService>();
    final state = service.stateOf(widget.nodeUuid);
    if (state == null) {
      return Scaffold(
        appBar: AppBar(title: Text('Input channel', style: InputDeviceTypography.titleStyle)),
        body: Center(child: Text('Not an input node.', style: InputDeviceTypography.secondaryStyle)),
      );
    }
    final cfg = state.configOf(widget.index);
    final live = state.live[widget.index];
    final presence = _isChannel && presenceSetupOf(cfg, state.tables.rules[widget.index]) != null;
    // 1.8.0 (L-93.2): an input that holds the two-way recipe says so on its button
    final twoWay = _isChannel &&
        roomInputSetupOf(cfg, state.tables.mappings[widget.index], state.tables.rules[widget.index])?.kind ==
            RoomInputKind.twoWay;
    final view = channelView(widget.index, cfg, live, presence: presence);
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    final hasRules = _isChannel && service.rulesRunOn(widget.nodeUuid, widget.index);
    final maps = state.tables.mappings[widget.index];
    // review fix L180-3: a room action's row names its device as the room-device picker does (looked up once per build,
    // only when a row has a room action)
    final roomTarget = roomTargetNamer(c, widget.nodeUuid);

    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            title: Text(sourceTitle(widget.index, cfg), style: InputDeviceTypography.titleStyle),
            actions: [
              IconButton(
                tooltip: 'Read again',
                onPressed: linkUp && !_loading ? _load : null,
                icon: _loading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(AppTheme.spaceLG),
              children: [
                InputCard(
                  child: Row(children: [
                    Icon(view.icon, size: 32, color: view.active ? AppColors.actionOrange : AppColors.mediumGray),
                    const SizedBox(width: AppTheme.spaceMD),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          view.text,
                          style: InputDeviceTypography.titleStyle.copyWith(
                            fontSize: 20,
                            fontWeight: FontWeight.w400,
                            color: view.color,
                          ),
                        ),
                        Text(
                          [
                            inputSourceName(widget.index),
                            if (live.stateAt != null) 'updated ${agoText(live.stateAt)}',
                            if (live.lastEvent != null)
                              'last event ${inputEventName(live.lastEvent!.event)} ${agoText(live.lastEventAt)}',
                          ].join(' - '),
                          style: InputDeviceTypography.captionStyle.copyWith(
                            fontSize: 20,
                            color: InputDeviceTypography.secondaryColor,
                          ),
                        ),
                        if (_sensor != null || live.sensor != null)
                          Text(
                            'Sensor: ${(_sensor ?? live.sensor)!.text} (${sensorPropertyName((_sensor ?? live.sensor)!.propertyId)})',
                            style: InputDeviceTypography.captionStyle.copyWith(
                              fontSize: 20,
                              color: InputDeviceTypography.secondaryColor,
                            ),
                          ),
                      ]),
                    ),
                    if (_isChannel)
                      IconButton(
                          tooltip: 'Read the sensor', onPressed: linkUp ? _readSensor : null, icon: const Icon(Icons.sensors)),
                  ]),
                ),
                if (_isChannel) ...[
                  InputSectionTitle('Set-up',
                      trailing: TextButton.icon(
                        onPressed: linkUp
                            ? () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => ChannelEditorScreen(nodeUuid: widget.nodeUuid, channel: widget.index)))
                            : null,
                        icon: const Icon(Icons.tune, size: 18),
                        label: Text('Edit', style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.actionOrange, linkUp)),
                      )),
                  InputCard(child: _ConfigSummary(index: widget.index, cfg: cfg)),
                  // 1.6.0 (C-IO.3): the guided set-up of this input
                  if (isHoltekChannel(widget.index))
                    Padding(
                      padding: const EdgeInsets.only(top: AppTheme.spaceSM),
                      child: OutlinedButton.icon(
                        key: const ValueKey('channel-presence-setup'),
                        onPressed: linkUp
                            ? () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) =>
                                        PresenceSetupScreen(nodeUuid: widget.nodeUuid, channel: widget.index)))
                            : null,
                        icon: const Icon(Icons.directions_walk, size: 18),
                        label: Text(presence ? 'Change the presence set-up' : 'Set up as presence sensor',
                            style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.actionOrange, linkUp)),
                      ),
                    ),
                  // 1.8.0 (L-93.2): the guided two-way switch (firmware known as 0.4.0; an older module is offered nothing new)
                  if (isHoltekChannel(widget.index) && isRoomFirmware(state.firmware))
                    Padding(
                      padding: const EdgeInsets.only(top: AppTheme.spaceSM),
                      child: OutlinedButton.icon(
                        key: const ValueKey('channel-two-way-setup'),
                        onPressed: linkUp
                            ? () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => RoomInputSetupScreen(
                                        nodeUuid: widget.nodeUuid, kind: RoomInputKind.twoWay, channel: widget.index)))
                            : null,
                        icon: const Icon(Icons.swap_vert, size: 18),
                        label: Text(twoWay ? 'Change the two-way switch' : 'Set up as two-way switch',
                            style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.actionOrange, linkUp)),
                      ),
                    ),
                ],
                InputSectionTitle('Mappings (event -> action)',
                    trailing: TextButton.icon(
                      onPressed: linkUp ? () => _copyMappings(state) : null,
                      icon: const Icon(Icons.copy_all, size: 18),
                      label: Text('Copy to...',
                          style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.actionOrange, linkUp)),
                    )),
                if (mappingEventsFor(widget.index, cfg).isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppTheme.spaceSM),
                    child: Text('This input produces no events in its present set-up (an analog value acts through rules).',
                        style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.secondaryColor)),
                  ),
            for (var slot = 0; slot < kInputMapsPerSource; slot++)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTheme.spaceSM),
                child: _MappingTile(
                  slot: slot,
                  mapping: maps[slot],
                  enabled: linkUp,
                  sceneName: (n) => c.meshScenes.byNumber(n, networkId: c.networkId)?.name,
                  roomTarget: roomTarget,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) =>
                              MappingEditorScreen(nodeUuid: widget.nodeUuid, source: widget.index, slot: slot))),
                  onTest: (m) => _test(m),
                ),
              ),
            if (hasRules) ...[
              const InputSectionTitle('Rules'),
              for (var r = 0; r < kInputRulesPerChannel; r++)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppTheme.spaceSM),
                  child: _RuleTile(
                    index: r,
                    rule: state.tables.rules[widget.index][r],
                    unit: cfg?.unit ?? '',
                    binary: cfg?.isBinary ?? false,
                    enabled: linkUp,
                    roomTarget: roomTarget,
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => RuleEditorScreen(nodeUuid: widget.nodeUuid, channel: widget.index, index: r))),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  ),
);
}
}

class _ConfigSummary extends StatelessWidget {
  const _ConfigSummary({required this.index, required this.cfg});

  final int index;
  final InputChannelConfig? cfg;

  @override
  Widget build(BuildContext context) {
    final c = cfg;
    if (c == null) return Text('Not read yet.', style: InputDeviceTypography.captionStyle.copyWith(color: InputDeviceTypography.secondaryColor));
    final lines = <String>[
      'Type: ${inputChannelTypeName(c.type)}${c.isAnalog ? ', ${inputSensorTypeName(c.sensorType)}' : ''}',
      if (c.isDigital) 'Switch: ${c.switchType == kInSwitchLatching ? 'latching' : 'momentary'}, debounce ${c.debounceMs} ms',
      if (c.isMomentary) 'Long press ${c.longPressMs} ms, double press ${c.doublePressMs} ms',
      if (c.isBinarySensor) 'Debounce ${c.debounceMs} ms',
      if (c.isAnalog && !c.isBinarySensor)
        'Every ${c.sampleIntervalMs} ms, average of ${c.filterLength}, '
            '${c.scaleMode == kInScaleNtc ? 'NTC R25 ${formatSensorNumber(c.scaleA)} ohm beta ${formatSensorNumber(c.scaleB)}' : 'value = raw x ${formatSensorNumber(c.scaleA)} + ${formatSensorNumber(c.scaleB)}'}',
      if (c.isAnalog && !c.isBinarySensor)
        'Report on change >= ${formatSensorNumber(c.reportDelta)} ${c.unit}, every ${c.publishPeriodS} s',
      'Flags: ${[
        if (c.hasFlag(kInFlagInvert)) 'invert',
        if (c.hasFlag(kInFlagPullup)) 'pull-up',
        if (c.hasFlag(kInFlagNotify)) 'notify',
        if (c.hasFlag(kInFlagSensorPub)) 'sensor publication',
      ].join(', ').ifEmpty('none')}',
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final l in lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(l, style: InputDeviceTypography.captionStyle.copyWith(fontSize: 13, color: InputDeviceTypography.textColor)),
        ),
    ]);
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// "Group 0xC001", "the default group", "0x0012".
String destinationText(int dst) {
  if (dst == 0) return 'the default group';
  if (dst >= 0xC000) return 'group ${meshHex(dst)}';
  return meshHex(dst);
}

class _MappingTile extends StatelessWidget {
  const _MappingTile({
    required this.slot,
    required this.mapping,
    required this.enabled,
    required this.sceneName,
    required this.roomTarget,
    required this.onTap,
    required this.onTest,
  });

  final int slot;
  final InputMapping? mapping;
  final bool enabled;
  final String? Function(int number) sceneName;

  /// Review fix L180-3: the target of a room action ([roomActionTargetText]).
  final String Function(int action, int param) roomTarget;
  final VoidCallback onTap;
  final void Function(InputMapping m) onTest;

  @override
  Widget build(BuildContext context) {
    final m = mapping;
    String text;
    String? sub;
    if (m == null) {
      text = 'Slot ${slot + 1}: not read';
    } else if (m.isEmpty) {
      text = 'Slot ${slot + 1}: empty';
    } else if (isRoomAction(m.action)) {
      // review fix L180-3: the module sends a room action to the room group 3 times - no destination, no repeat
      final target = roomTarget(m.action, m.sceneNumber);
      text = '${inputEventName(m.event)} -> ${inputActionName(m.action)}'
          '${m.action == kInActionRoomDoor ? ' - $target' : ' $target'}';
      sub = kRoomActionDestinationText;
    } else {
      final scene = m.action == kInActionSceneRecall ? (sceneName(m.sceneNumber) ?? meshHex(m.sceneNumber)) : null;
      text = '${inputEventName(m.event)} -> ${inputActionName(m.action)}${scene == null ? '' : ' "$scene"'}';
      sub = [
        'to ${destinationText(m.dst)}',
        if (m.withTransition) 'transition ${transitionText(m.transitionTime)}, delay ${m.delay * kDelayStepMs} ms',
        m.acknowledged ? 'acknowledged' : 'repeat ${m.repeat}',
      ].join(' - ');
    }
    return InputCard(
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceMD, vertical: AppTheme.spaceSM),
      onTap: enabled ? onTap : null,
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              text,
              style: InputDeviceTypography.bodyStyle.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w400,
                color: InputDeviceTypography.textColor,
              ),
            ),
            if (sub != null)
              Text(
                sub,
                style: InputDeviceTypography.captionStyle.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w400,
                  color: InputDeviceTypography.secondaryColor,
                ),
              ),
          ]),
        ),
        if (m != null && !m.isEmpty)
          IconButton(
            tooltip: 'Test',
            onPressed: enabled ? () => onTest(m) : null,
            icon: const Icon(Icons.play_circle_outline, color: AppColors.actionOrange),
          ),
        const Icon(Icons.chevron_right, color: AppColors.mediumGray),
      ]),
    );
  }
}

class _RuleTile extends StatelessWidget {
  const _RuleTile(
      {required this.index,
      required this.rule,
      required this.unit,
      required this.enabled,
      required this.onTap,
      required this.roomTarget,
      this.binary = false});

  final int index;
  final InputRule? rule;
  final String unit;
  final bool enabled;
  final VoidCallback onTap;

  /// Review fix L180-3: the target of a room action ([roomActionTargetText]).
  final String Function(int action, int param) roomTarget;

  /// 1.6.0: a 0/1 input (digital, door / PIR) - its rules in words ([binaryRuleText]).
  final bool binary;

  @override
  Widget build(BuildContext context) {
    final r = rule;
    final String text;
    String? sub;
    if (r == null) {
      text = 'Rule ${index + 1}: not read';
    } else if (r.isEmpty) {
      text = 'Rule ${index + 1}: empty';
    } else {
      final u = unit.isEmpty ? '' : ' $unit';
      final cond = (binary ? binaryRuleText(r) : null) ??
          switch (r.condition) {
            kInCondBetween || kInCondOutside =>
              '${inputConditionName(r.condition)} ${formatSensorNumber(r.t1)}..${formatSensorNumber(r.t2)}$u',
            kInCondBelowFor => 'below ${formatSensorNumber(r.t1)}$u for ${formatSensorNumber(r.t2)} s',
            _ => '${inputConditionName(r.condition)} ${formatSensorNumber(r.t1)}$u',
          };
      text = 'Rule ${index + 1}: $cond';
      final room = isRoomAction(r.action);
      sub = '${inputActionName(r.action, rule: true)}'
          '${r.action == kInActionSceneRecall ? ' ${meshHex(r.sceneNumber)}' : ''}'
          // review fix L180-3: a room action names its device and goes to the room (the record's dst is not used)
          '${room ? ' ${roomTarget(r.action, r.sceneNumber)} $kRoomActionDestinationText' : ''}'
          '${r.action != kInActionNone && !room ? ' to ${destinationText(r.dst)}' : ''}'
          '${r.hysteresis > 0 ? ' - hysteresis ${formatSensorNumber(r.hysteresis)}' : ''}'
          '${r.holdoffS > 0 ? ' - hold-off ${r.holdoffS} s' : ''}';
    }
    return InputCard(
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceMD, vertical: AppTheme.spaceSM + 4),
      onTap: enabled ? onTap : null,
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              text,
              style: InputDeviceTypography.bodyStyle.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w400,
                color: InputDeviceTypography.textColor,
              ),
            ),
            if (sub != null)
              Text(
                sub,
                style: InputDeviceTypography.captionStyle.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w400,
                  color: InputDeviceTypography.secondaryColor,
                ),
              ),
          ]),
        ),
        const Icon(Icons.chevron_right, color: AppColors.mediumGray),
      ]),
    );
  }
}

