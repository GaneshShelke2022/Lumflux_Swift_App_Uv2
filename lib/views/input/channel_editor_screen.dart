// channel_editor_screen.dart - Lumflux Swift 1.2.0: the set-up of one Input Node channel - the 48-byte
// record of Input_Node_Design.md 2.3 with its ranges. Save sends CFG_SET and compares the record of the
// CFG_STATUS with what was sent (read-back); a difference is shown with the node's values.
// 1.6.0 (ADIO_V020_design.md C-IO.2): "Defaults" of an AD IO Module are its factory set-up (Input 1..8 digital).
// 1.6.0 review fix m3 (C-IO.3 M2): on an AD IO Module a save that changes the input's kind (off / digital pin /
// analog) while it has rules asks first - "Delete this input's rules?" - the module deletes them.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../mesh/input_node_service.dart';
import '../../mesh/sensor_data.dart';
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import 'input_widgets.dart';

/// Review fix m3: how many cached rules of an input a save of [after] over [before] deletes - firmware 0.2.0 ([adio])
/// clears the 4 rules of an input whose acquisition class changes (C-IO.3 M2); 0 = nothing (no question).
int rulesDeletedBySave(
    {required bool adio, InputChannelConfig? before, required InputChannelConfig after, required List<InputRule?> rules}) {
  if (!adio || before == null || before.acquisitionClass == after.acquisitionClass) return 0;
  return rules.where((r) => r != null && !r.isEmpty).length;
}

class ChannelEditorScreen extends StatefulWidget {
  const ChannelEditorScreen({super.key, required this.nodeUuid, required this.channel});

  final String nodeUuid;
  final int channel;

  @override
  State<ChannelEditorScreen> createState() => _ChannelEditorScreenState();
}

class _ChannelEditorScreenState extends State<ChannelEditorScreen> {
  final _form = GlobalKey<FormState>();
  late InputChannelConfig _cfg;
  bool _saving = false;

  final _name = TextEditingController();
  final _unit = TextEditingController();
  final _debounce = TextEditingController();
  final _long = TextEditingController();
  final _double = TextEditingController();
  final _sample = TextEditingController();
  final _filter = TextEditingController();
  final _scaleA = TextEditingController();
  final _scaleB = TextEditingController();
  final _delta = TextEditingController();
  final _period = TextEditingController();

  int get ch => widget.channel;

  /// 1.6.0: the factory set-up of this node's firmware (C-IO.2 for an AD IO Module).
  InputChannelConfig _factory() =>
      InputChannelConfig.factoryDefault(ch, adio: context.read<MeshController>().isAdioModule(widget.nodeUuid));

  @override
  void initState() {
    super.initState();
    final cached = context.read<InputNodeService>().stateOf(widget.nodeUuid)?.configOf(ch);
    _show(cached?.copy() ?? _factory());
  }

  @override
  void dispose() {
    for (final c in [_name, _unit, _debounce, _long, _double, _sample, _filter, _scaleA, _scaleB, _delta, _period]) {
      c.dispose();
    }
    super.dispose();
  }

  void _show(InputChannelConfig cfg) {
    _cfg = cfg;
    _name.text = cfg.name;
    _unit.text = cfg.unit;
    _debounce.text = '${cfg.debounceMs}';
    _long.text = '${cfg.longPressMs}';
    _double.text = '${cfg.doublePressMs}';
    _sample.text = '${cfg.sampleIntervalMs}';
    _filter.text = '${cfg.filterLength}';
    _scaleA.text = formatFloat(cfg.scaleA);
    _scaleB.text = formatFloat(cfg.scaleB);
    _delta.text = formatFloat(cfg.reportDelta);
    _period.text = '${cfg.publishPeriodS}';
  }

  /// A float32 as text with enough digits to come back to the same float32.
  static String formatFloat(double v) {
    for (var digits = 1; digits <= 9; digits++) {
      final s = v.toStringAsPrecision(digits);
      if (toFloat32(double.parse(s)) == toFloat32(v)) return double.parse(s).toString().replaceFirst(RegExp(r'\.0$'), '');
    }
    return v.toString();
  }

  /// The record from the form (hidden fields keep their values).
  InputChannelConfig _collect() => InputChannelConfig(
        type: _cfg.type,
        flags: _cfg.flags,
        switchType: _cfg.switchType,
        sensorType: _cfg.sensorType,
        debounceMs: int.tryParse(_debounce.text) ?? _cfg.debounceMs,
        longPressMs: int.tryParse(_long.text) ?? _cfg.longPressMs,
        doublePressMs: int.tryParse(_double.text) ?? _cfg.doublePressMs,
        sampleIntervalMs: int.tryParse(_sample.text) ?? _cfg.sampleIntervalMs,
        filterLength: int.tryParse(_filter.text) ?? _cfg.filterLength,
        scaleMode: _cfg.scaleMode,
        scaleA: parseNumber(_scaleA.text),
        scaleB: parseNumber(_scaleB.text),
        reportDelta: parseNumber(_delta.text),
        publishPeriodS: int.tryParse(_period.text) ?? _cfg.publishPeriodS,
        unit: _unit.text.trim(),
        name: _name.text.trim(),
      );

  void _setFlag(int flag, bool on) => setState(() => _cfg.flags = on ? (_cfg.flags | flag) : (_cfg.flags & ~flag));

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final cfg = _collect();
    final problems = cfg.validate(ch);
    if (problems.isNotEmpty) {
      AppToast.show(context, message: problems.join('; '), variant: AppToastVariant.error);
      return;
    }
    final c = context.read<MeshController>();
    final service = context.read<InputNodeService>();
    // review fix m3: on an AD IO Module a change of the input's kind deletes its rules (C-IO.3 M2) - ask first
    final state = service.stateOf(widget.nodeUuid);
    final deleted = rulesDeletedBySave(
        adio: c.isAdioModule(widget.nodeUuid),
        before: state?.configOf(ch),
        after: cfg,
        rules: state?.tables.rules[ch] ?? const <InputRule?>[]);
    if (deleted > 0) {
      final ok = await AppConfirmationDialog.show(context,
          title: 'Delete this input\'s rules?',
          message: 'This changes the kind of ${inputSourceName(ch)} (${inputChannelTypeName(state!.configOf(ch)!.type)} '
              '-> ${inputChannelTypeName(cfg.type)}${cfg.isBinarySensor ? ' sensor' : ''}): the module deletes its '
              '$deleted ${deleted == 1 ? 'rule' : 'rules'}. Make new rules for it afterwards.',
          confirmLabel: 'Save',
          isDangerous: true,
          titleStyle: InputDeviceTypography.subtitleStyle,
          confirmStyle: InputDeviceTypography.labelStyle.copyWith(color: AppColors.pureWhite),
          cancelStyle: InputDeviceTypography.secondaryStyle,
          theme: InputDeviceTypography.createScopedTheme(context));
      if (ok != true || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      final r = await service.saveChannel(widget.nodeUuid, ch, cfg, name: c.getNodeDisplayName(widget.nodeUuid));
      if (!mounted) return;
      showSetResult(context, r);
      if (r.answered && r.stored != null) setState(() => _show(r.stored!.copy()));
      if (r.ok) Navigator.pop(context);
    } catch (e) {
      if (mounted) AppToast.show(context, message: 'Not saved: $e', variant: AppToastVariant.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _cfg;
    final analog = cfg.type == kInTypeAnalog;
    final digital = cfg.type == kInTypeDigital;
    final binary = analog && (cfg.sensorType == kInSensorDoor || cfg.sensorType == kInSensorPir);
    final momentary = digital && cfg.switchType == kInSwitchMomentary;
    final ntc = cfg.scaleMode == kInScaleNtc;
    final value = analog && !binary;

    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            title: Text('Set-up of ${inputSourceName(ch)}', style: InputDeviceTypography.titleStyle),
            actions: [
              TextButton(
                onPressed: () => setState(() => _show(_factory())),
                child: Text('Defaults', style: InputDeviceTypography.labelStyle.copyWith(color: AppColors.actionOrange)),
              ),
            ],
          ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(AppTheme.spaceLG),
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(
                    labelText: 'Name', helperText: 'up to 12 bytes', border: OutlineInputBorder(), isDense: true),
                validator: (v) => inputTextBytes(v?.trim() ?? '') > kInNameBytes ? 'at most 12 bytes' : null,
              ),
              const SizedBox(height: AppTheme.spaceMD),
              LabeledDropdown<int>(
                label: 'Type',
                value: cfg.type,
                items: const [(kInTypeDisabled, 'disabled'), (kInTypeDigital, 'digital (switch, contact)'), (kInTypeAnalog, 'analog (sensor)')],
                onChanged: (v) => setState(() => cfg.type = v),
              ),
              if (digital)
                LabeledDropdown<int>(
                  label: 'Switch',
                  value: cfg.switchType,
                  items: const [(kInSwitchMomentary, 'momentary (push button)'), (kInSwitchLatching, 'latching (on/off switch)')],
                  onChanged: (v) => setState(() => cfg.switchType = v),
                ),
              if (analog)
                LabeledDropdown<int>(
                  label: 'Sensor',
                  value: cfg.sensorType,
                  items: [for (var t = 0; t <= kInSensorCurrent; t++) (t, inputSensorTypeName(t))],
                  onChanged: (v) => setState(() => cfg.sensorType = v),
                  helper: 'Reported as ${sensorPropertyName(sensorPropertyForChannel(cfg))}',
                ),
              if (digital || binary)
                IntField(
                  label: 'Debounce',
                  controller: _debounce,
                  min: kInDebounceMin,
                  max: kInDebounceMax,
                  suffix: 'ms',
                  helper: isHoltekChannel(ch) ? '10..500, Input 1-8 in 2 ms steps' : '10..500',
                ),
              if (momentary) ...[
                IntField(label: 'Long press', controller: _long, min: kInLongPressMin, max: kInLongPressMax, suffix: 'ms'),
                IntField(
                    label: 'Double press window',
                    controller: _double,
                    min: kInDoublePressMin,
                    max: kInDoublePressMax,
                    suffix: 'ms'),
              ],
              if (value) ...[
                IntField(label: 'Sample interval', controller: _sample, min: kInSampleMin, max: kInSampleMax, suffix: 'ms'),
                IntField(
                    label: 'Average of', controller: _filter, min: kInFilterMin, max: kInFilterMax, suffix: 'samples'),
                LabeledDropdown<int>(
                  label: 'Scaling',
                  value: cfg.scaleMode,
                  items: const [(kInScaleLinear, 'linear: raw x gain + offset'), (kInScaleNtc, 'NTC thermistor (beta)')],
                  onChanged: (v) => setState(() {
                    cfg.scaleMode = v;
                    if (v == kInScaleNtc && parseNumber(_scaleA.text) <= 1) {
                      _scaleA.text = '10000';
                      _scaleB.text = '3950';
                    }
                  }),
                  helper: isHoltekChannel(ch) ? 'raw = 0..4095 of 3.3 V' : 'raw = millivolts',
                ),
                NumberField(
                    label: ntc ? 'R25' : 'Gain', controller: _scaleA, suffix: ntc ? 'ohm' : null, min: ntc ? 0.001 : null),
                NumberField(label: ntc ? 'Beta' : 'Offset', controller: _scaleB, min: ntc ? 0.001 : null),
                TextFormField(
                  controller: _unit,
                  decoration: const InputDecoration(
                      labelText: 'Unit', helperText: 'ASCII, up to 8 characters', border: OutlineInputBorder(), isDense: true),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.length > kInUnitBytes) return 'at most 8 characters';
                    if (t.runes.any((r) => r < 0x20 || r > 0x7E)) return 'ASCII only';
                    return null;
                  },
                ),
                const SizedBox(height: AppTheme.spaceMD),
                NumberField(
                    label: 'Report when the value moved by',
                    controller: _delta,
                    min: 0,
                    helper: '0 = off',
                    suffix: _unit.text.trim()),
                IntField(
                    label: 'Report every', controller: _period, min: 0, max: 65535, suffix: 's', helper: '0 = only on change'),
              ],
              const InputSectionTitle('Options'),
              if (digital || binary)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Invert'),
                  subtitle: const Text('Active when the input is HIGH (open contact) instead of LOW'),
                  value: cfg.hasFlag(kInFlagInvert),
                  onChanged: (v) => _setFlag(kInFlagInvert, v),
                ),
              if (isEspChannel(ch))
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Internal pull-up'),
                  value: cfg.hasFlag(kInFlagPullup),
                  onChanged: (v) => _setFlag(kInFlagPullup, v),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Notify this phone of events'),
                value: cfg.hasFlag(kInFlagNotify),
                onChanged: (v) => _setFlag(kInFlagNotify, v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Publish Sensor Status'),
                value: cfg.hasFlag(kInFlagSensorPub),
                onChanged: (v) => _setFlag(kInFlagSensorPub, v),
              ),
              if (ch == 10)
                Padding(
                  padding: const EdgeInsets.only(top: AppTheme.spaceSM),
                  child: Text('ESP A3 is IO2, a strapping pin of the ESP32-C3: a sensor that pulls it low at reset '
                      'can stop the module from starting.',
                      style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: AppColors.warningOrange)),
                ),
              const SizedBox(height: AppTheme.spaceXL),
              ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.pureWhite))
                    : const Icon(Icons.save_outlined),
                label: Text(
                  _saving ? 'Saving' : 'Save to the input node',
                  style: InputDeviceTypography.labelStyle.copyWith(color: AppColors.pureWhite),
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
