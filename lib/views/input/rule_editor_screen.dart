// rule_editor_screen.dart - Lumflux Swift 1.2.0: one threshold rule of an analog Input Node channel (the
// 24-byte record of Input_Node_Design.md 2.6): condition with t1 / t2 / hysteresis / hold-off, the action
// (1.8.0, GWE_V093_design.md L-93.2 / L-93.5: on firmware 0.4.0 also the room actions ROOM_ON / ROOM_OFF / ROOM_TOGGLE
// with the room-device picker - the balcony's extra lights are rules)
// (notify only, recall a scene, OnOff) with its destination, and the notify flag. Save sends RULE_SET and
// checks the RULE_STATUS read-back.
// 1.6.0 (ADIO_V020_design.md C-IO.3): also the rules of a digital channel (firmware 0.2.0 runs them; the channel screen
// offers them only then). A 0/1 input (digital, door / PIR) gets two presets - "is active" (EQUAL 1, hysteresis 0) and
// "inactive for ..." (BELOW_FOR 0.5 for 30 s .. 30 min) - and a new rule starts as "is active".

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../mesh/input_node_service.dart';
import '../../mesh/scene_codec.dart';
import '../../mesh/sensor_data.dart';
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import 'input_widgets.dart';

class RuleEditorScreen extends StatefulWidget {
  const RuleEditorScreen({super.key, required this.nodeUuid, required this.channel, required this.index});

  final String nodeUuid;
  final int channel;
  final int index;

  @override
  State<RuleEditorScreen> createState() => _RuleEditorScreenState();
}

class _RuleEditorScreenState extends State<RuleEditorScreen> {
  final _form = GlobalKey<FormState>();
  late InputRule _r;
  final _t1 = TextEditingController();
  final _t2 = TextEditingController();
  final _h = TextEditingController();
  final _holdoff = TextEditingController();
  final _scene = TextEditingController();
  final _delay = TextEditingController();
  List<(int, String)>? _destinations;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final state = context.read<InputNodeService>().stateOf(widget.nodeUuid);
    final cached = state?.tables.rules[widget.channel][widget.index];
    final cfg = state?.configOf(widget.channel);
    _r = (cached == null || cached.isEmpty) ? _newRule(cfg) : cached.copy();
    _t1.text = formatSensorNumber(_r.t1);
    _t2.text = formatSensorNumber(_r.t2);
    _h.text = formatSensorNumber(_r.hysteresis);
    _holdoff.text = '${_r.holdoffS}';
    _scene.text = _r.sceneNumber == 0 ? '' : '${_r.sceneNumber}';
    _delay.text = '${_r.delay * kDelayStepMs}';
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final list = await destinationChoices(context.read<MeshController>(), current: _r.dst);
      if (mounted) setState(() => _destinations = list);
    });
  }

  @override
  void dispose() {
    for (final c in [_t1, _t2, _h, _holdoff, _scene, _delay]) {
      c.dispose();
    }
    super.dispose();
  }

  /// A new rule: binary sensors (1.6.0: and digital channels) start as "equal 1" (door open / motion / active),
  /// others "above".
  InputRule _newRule(InputChannelConfig? cfg) {
    final binary = cfg?.isBinary ?? false;
    return InputRule(
      condition: binary ? kInCondEqual : kInCondAbove,
      action: kInActionNone,
      t1: binary ? 1 : 0,
      flags: kInRuleFlagNotify,
      repeat: kInDefaultRepeat,
    );
  }

  InputRule _collect() {
    final r = _r.copy();
    r.t1 = parseNumber(_t1.text);
    r.t2 = r.usesT2 ? parseNumber(_t2.text) : 0;
    r.hysteresis = parseNumber(_h.text);
    r.holdoffS = int.tryParse(_holdoff.text) ?? 0;
    if (isRoomAction(r.action)) {
      // 1.8.0 (I-93.2): sent to the room group by the module itself; NOTIFY is kept
      r
        ..dst = 0
        ..flags &= kInRuleFlagNotify
        ..repeat = 0
        ..transitionTime = 0
        ..delay = 0;
      return r;
    }
    r.sceneNumber = r.action == kInActionSceneRecall ? (int.tryParse(_scene.text) ?? 0) : 0;
    final withTransition = (r.flags & kInMapFlagOpt) != 0;
    r.delay = withTransition ? ((int.tryParse(_delay.text) ?? 0) / kDelayStepMs).round().clamp(0, 255) : 0;
    if (!withTransition) r.transitionTime = 0;
    if (r.action == kInActionNone) r.dst = 0;
    return r;
  }

  Future<void> _save({bool delete = false}) async {
    final InputRule r;
    if (delete) {
      r = InputRule.empty();
    } else {
      if (!(_form.currentState?.validate() ?? false)) return;
      r = _collect();
      final problems = r.validate(room: context.read<InputNodeService>().roomFirmware(widget.nodeUuid));
      if (problems.isNotEmpty) {
        AppToast.show(context, message: problems.join('; '), variant: AppToastVariant.error);
        return;
      }
    }
    setState(() => _busy = true);
    try {
      final result = await context.read<InputNodeService>().saveRule(widget.nodeUuid, widget.channel, widget.index, r);
      if (!mounted) return;
      showSetResult(context, result, what: delete ? 'Deleted' : 'Saved');
      if (result.ok) Navigator.pop(context);
    } catch (e) {
      if (mounted) AppToast.show(context, message: 'Not saved: $e', variant: AppToastVariant.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _flag(int flag, bool on) => setState(() => _r.flags = on ? (_r.flags | flag) : (_r.flags & ~flag));

  /// 1.6.0: a preset of a 0/1 input - condition, t1, t2 (seconds for BELOW_FOR), hysteresis 0.
  void _preset(int condition, double t1, double t2) => setState(() {
        _r.condition = condition;
        _t1.text = formatSensorNumber(t1);
        _t2.text = formatSensorNumber(t2);
        _h.text = '0';
      });

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final state = context.watch<InputNodeService>().stateOf(widget.nodeUuid);
    final cfg = state?.configOf(widget.channel);
    final unit = cfg?.unit ?? '';
    final scenes = sceneChoices(c, current: int.tryParse(_scene.text));
    final t1Label = switch (_r.condition) {
      kInCondBetween || kInCondOutside => 'Lower limit',
      kInCondChanged => 'Change of at least',
      kInCondEqual => 'Value',
      _ => 'Threshold',
    };
    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            title: Text(
              '${sourceTitle(widget.channel, cfg)} - rule ${widget.index + 1}',
              style: InputDeviceTypography.titleStyle,
            ),
          ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(AppTheme.spaceLG),
            children: [
              // 1.6.0 (C-IO.3): a 0/1 input - the two rules it is set up with in practice
              if (cfg?.isBinary ?? false) ...[
                Text('Quick choice',
                    style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.secondaryColor)),
                const SizedBox(height: 4),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  ChoiceChip(
                    key: const ValueKey('rule-preset-active'),
                    label: const Text('is active'),
                    selected: _r.condition == kInCondEqual && parseNumber(_t1.text) == 1,
                    onSelected: (_) => _preset(kInCondEqual, 1, 0),
                  ),
                  for (final s in kPresenceOffDelayPresets)
                    ChoiceChip(
                      key: ValueKey('rule-preset-inactive-$s'),
                      label: Text('inactive for ${presenceDelayText(s)}'),
                      selected: _r.condition == kInCondBelowFor && parseNumber(_t2.text) == s,
                      onSelected: (_) => _preset(kInCondBelowFor, kPresenceOffBelow, s.toDouble()),
                    ),
                ]),
                const SizedBox(height: AppTheme.spaceMD),
              ],
              LabeledDropdown<int>(
                label: 'When the value is',
                value: _r.condition,
                items: [for (var cnd = kInCondAbove; cnd <= kInCondBelowFor; cnd++) (cnd, inputConditionName(cnd))],
                onChanged: (v) => setState(() => _r.condition = v),
                helper: (cfg?.isBinarySensor ?? false)
                    ? 'Binary sensor: 1 = open / motion, 0 = closed / no motion'
                    : (cfg?.isDigital ?? false)
                        ? 'Digital input: 1 = active, 0 = inactive'
                        : null,
              ),
              NumberField(label: t1Label, controller: _t1, suffix: unit),
              if (_r.usesT2)
                NumberField(
                  label: _r.condition == kInCondBelowFor ? 'For' : 'Upper limit',
                  controller: _t2,
                  suffix: _r.condition == kInCondBelowFor ? 's' : unit,
                  min: _r.condition == kInCondBelowFor ? 0 : null,
                ),
              NumberField(label: 'Hysteresis', controller: _h, suffix: unit, min: 0, helper: 'how far back before it can fire again'),
              IntField(label: 'Hold-off', controller: _holdoff, min: 0, max: 65535, suffix: 's', helper: 'least time between two firings'),
              LabeledDropdown<int>(
                label: 'Then',
                value: _r.action,
                items: [
                  for (final a in ruleActionsFor(room: context.read<InputNodeService>().roomFirmware(widget.nodeUuid)))
                    (a, inputActionName(a, rule: true)),
                ],
                onChanged: (v) => setState(() => _r.action = v),
              ),
              // 1.8.0 (L-93.2): the room device the room action switches
              if (isRoomAction(_r.action))
                LabeledDropdown<int>(
                  key: const ValueKey('rule-room-device'),
                  label: 'Device',
                  value: _r.sceneNumber,
                  items: roomDeviceItems(context.read<MeshController>(), widget.nodeUuid, current: _r.sceneNumber),
                  onChanged: (v) => setState(() => _r.sceneNumber = v),
                  helper: 'Sent to the room: the board with its relay switches it, every board shows it',
                ),
              if (_r.action == kInActionSceneRecall) ...[
                if (scenes.isNotEmpty)
                  LabeledDropdown<int>(
                    label: 'Scene',
                    value: int.tryParse(_scene.text) ?? -1,
                    items: scenes,
                    onChanged: (v) => setState(() => _scene.text = '$v'),
                  ),
                IntField(label: 'Scene number', controller: _scene, min: 1, max: 0xFFFF),
              ],
              if (_r.action != kInActionNone && !isRoomAction(_r.action)) ...[
                if (_destinations == null)
                  const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
                else
                  LabeledDropdown<int>(
                    label: 'Send to',
                    value: _r.dst,
                    items: _destinations!,
                    onChanged: (v) => setState(() => _r.dst = v),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Acknowledged'),
                  subtitle: const Text('For a single board only: to a group the node reports OK once sent'),
                  value: (_r.flags & kInMapFlagAck) != 0,
                  onChanged: (v) => _flag(kInMapFlagAck, v),
                ),
                if ((_r.flags & kInMapFlagAck) == 0)
                  LabeledDropdown<int>(
                    label: 'Extra copies',
                    value: _r.repeat,
                    items: [for (var r = 0; r <= kInRepeatMax; r++) (r, '$r')],
                    onChanged: (v) => setState(() => _r.repeat = v),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Transition and delay'),
                  value: (_r.flags & kInMapFlagOpt) != 0,
                  onChanged: (v) => _flag(kInMapFlagOpt, v),
                ),
                if ((_r.flags & kInMapFlagOpt) != 0) ...[
                  LabeledDropdown<int>(
                    label: 'Transition',
                    value: _r.transitionTime,
                    items: transitionChoices(current: _r.transitionTime),
                    onChanged: (v) => setState(() => _r.transitionTime = v),
                  ),
                  IntField(label: 'Delay', controller: _delay, min: 0, max: 255 * kDelayStepMs, suffix: 'ms'),
                ],
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Notify this phone when it fires'),
                value: (_r.flags & kInRuleFlagNotify) != 0,
                onChanged: (v) => _flag(kInRuleFlagNotify, v),
              ),
              const SizedBox(height: AppTheme.spaceXL),
              ElevatedButton.icon(
                onPressed: _busy ? null : () => _save(),
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  'Save to the input node',
                  style: InputDeviceTypography.labelStyle.copyWith(color: AppColors.pureWhite),
                ),
              ),
              const SizedBox(height: AppTheme.spaceMD),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.dangerRed, side: const BorderSide(color: AppColors.dangerRed)),
                onPressed: _busy ? null : () => _save(delete: true),
                icon: const Icon(Icons.delete_outline),
                label: Text(
                  'Delete rule',
                  style: InputDeviceTypography.labelStyle.copyWith(color: AppColors.dangerRed),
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
