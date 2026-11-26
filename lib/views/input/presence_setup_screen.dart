// presence_setup_screen.dart - Lumflux Swift 1.6.0 (ADIO_V020_design.md C-IO.3): the guided set-up "Presence /
// proximity sensor (digital output) -> lights" on one input of an AD IO Module (on a 0.1.0 Input Node the same rules
// are written on a binary PIR sensor - it behaves the same there).
//
// The user picks the input (Input 1..8, the J5 inputs with their 10 k pull-ups; ESP A1..A4 have no connector on this
// board), the sensor's output (active LOW = NPN / open collector / relay contact to GND, the default; active HIGH ->
// INVERT), what to switch - a light or appliance by Generic OnOff, a group that switches listen to (the phone's mesh
// database: MeshController.onOffGroups), or a mesh scene for ON and one for OFF recalled at a group whose Scene
// Servers listen (a room's group: the room link subscribes them) - and the off delay (30 s, 1, 2, 5, 10, 30 min or
// 1 s .. 24 h custom; never 0: BELOW_FOR needs a time). "Write to the module" sends the recipe
// (InputNodeService.setUpPresence: the input set-up first and read back - firmware 0.2.0 clears the rules of an input
// whose kind changes - then rule 1 and rule 2, each read back) and shows the outcome of each write; Test ON / Test
// OFF run rule 1 / rule 2 with TEST (the real action, its result as a toast). The intro says that after a power cut
// with nobody there the OFF goes out once after the delay (C-IO.3, intended).
// A channel that already holds the recipe opens with its values.
// 1.6.0 review fixes (23-Oct): the results list the steps in the order written (set-up, rule 2 OFF, rule 1 ON, and a
// safety step when rule 1 had to be deleted again - M1); on 0.2.0 an input of another kind says and confirms "all 4
// rules of this input are replaced" (m1); rules never read count as "may hold a rule" and are read before the
// decision (m2, presenceReplaceOf); "A light" lists loads only (m4, presenceLightChoices); another input starts from
// the defaults; mounted checks after every await.

// 1.7.0: in the look of Keetronics' V2 input pages (InputDeviceTypography) - texts and logic as 1.6.0.
// 1.8.0: the choice card, the note and the result card are public (InputChoiceCard, InputNote, InputStepsCard) - the
// room set-ups (room_input_setup_screen.dart) use them; nothing else changed.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../mesh/input_node_service.dart';
import '../../mesh/mesh_requests.dart' show meshHex;
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import 'input_widgets.dart';

enum PresenceTargetKind { device, group, scenes }

/// Review fix m4: the lights "A light" offers - loads only (no scene, no DND / MMR / laundry / occupancy service, no
/// key-only device whose relay is on another board), switchable by OnOff, not a curtain, not an input node's.
List<(int, String)> presenceLightChoices(MeshController c) => [
      for (final l in c.lamps)
        if (l.hasOnOff && l.onOffOnOk && l.isLoad && !l.keyOnly && !l.hasCurtainButtons && !c.isInputNode(l.nodeUuid))
          (l.elementAddress, '${c.getNodeDisplayName(l.nodeUuid)} - ${l.label}'),
    ];

/// What writing the presence recipe replaces of an input's rules.
enum PresenceReplace { none, rules12, all4 }

/// Review fixes m1 / m2: on firmware 0.2.0 ([adio]) the recipe makes the input a digital pin - when [cfg] is of
/// another acquisition class (or not known) the module deletes ALL 4 rules (C-IO.3 M2); else the recipe writes rules
/// 1 and 2 only. A rule never read (null) may hold a rule. An input that holds the recipe already is rewritten
/// without asking.
PresenceReplace presenceReplaceOf({required bool adio, InputChannelConfig? cfg, required List<InputRule?> rules}) {
  if (presenceSetupOf(cfg, rules) != null) return PresenceReplace.none;
  bool holds(int i) => i >= rules.length || rules[i] == null || !rules[i]!.isEmpty;
  if (adio && (cfg == null || cfg.acquisitionClass != 1)) {
    return [for (var i = 0; i < kInputRulesPerChannel; i++) i].any(holds) ? PresenceReplace.all4 : PresenceReplace.none;
  }
  return holds(kPresenceRuleOn) || holds(kPresenceRuleOff) ? PresenceReplace.rules12 : PresenceReplace.none;
}

class PresenceSetupScreen extends StatefulWidget {
  const PresenceSetupScreen({super.key, required this.nodeUuid, this.channel});

  final String nodeUuid;

  /// The input to start with (0..7); null = the first one holding a presence set-up, else Input 1.
  final int? channel;

  @override
  State<PresenceSetupScreen> createState() => _PresenceSetupScreenState();
}

class _PresenceSetupScreenState extends State<PresenceSetupScreen> {
  late int _channel;
  bool _activeHigh = false;
  PresenceTargetKind _kind = PresenceTargetKind.device;
  int? _device;
  int? _group;
  int? _onScene;
  int? _offScene;
  int? _sceneDst;
  int _delay = kPresenceOffDelayDefault;
  bool _customDelay = false;
  final _custom = TextEditingController();
  List<(int, String, int)>? _onOffGroups;
  List<SceneRecallGroup>? _sceneGroups;
  bool _busy = false;
  PresenceSetupResult? _result;

  InputNodeService get _service => context.read<InputNodeService>();

  @override
  void initState() {
    super.initState();
    final state = context.read<InputNodeService>().stateOf(widget.nodeUuid);
    _channel = widget.channel ?? _firstPresenceChannel(state) ?? 0;
    if (!isHoltekChannel(_channel)) _channel = 0;
    _prefill(state);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  static int? _firstPresenceChannel(InputNodeState? state) {
    if (state == null) return null;
    for (var ch = 0; ch < kInputFirstEspChannel; ch++) {
      if (presenceSetupOf(state.configOf(ch), state.tables.rules[ch]) != null) return ch;
    }
    return null;
  }

  /// A channel that holds the recipe already: its values. [reset] (another input was picked): an input without the
  /// recipe starts from the defaults again (review NIT), not from the values of the input picked before.
  void _prefill(InputNodeState? state, {bool reset = false}) {
    final setup = state == null ? null : presenceSetupOf(state.configOf(_channel), state.tables.rules[_channel]);
    if (setup == null) {
      if (reset) {
        _activeHigh = false;
        _kind = PresenceTargetKind.device;
        _device = _group = _onScene = _offScene = _sceneDst = null;
        _setDelay(kPresenceOffDelayDefault);
        _custom.clear();
      }
      return;
    }
    _activeHigh = setup.activeHigh;
    _setDelay(setup.offDelayS);
    final t = setup.target;
    if (t.scenes) {
      _kind = PresenceTargetKind.scenes;
      _onScene = t.onScene;
      _offScene = t.offScene;
      _sceneDst = t.dst;
    } else if (t.dst >= 0xC000 || t.dst == 0) {
      _kind = PresenceTargetKind.group;
      _group = t.dst;
    } else {
      _kind = PresenceTargetKind.device;
      _device = t.dst;
    }
  }

  void _setDelay(int seconds) {
    _delay = seconds;
    _customDelay = !kPresenceOffDelayPresets.contains(seconds);
    if (_customDelay) _custom.text = '$seconds';
  }

  bool get _linkUp => context.read<MeshController>().proxyState == ProxyConnectionState.connected;

  Future<void> _load() async {
    if (!mounted) return;
    final c = context.read<MeshController>();
    final groups = await c.onOffGroups();
    if (!mounted) return;
    final sceneGroups = await c.sceneRecallGroups();
    if (!mounted) return;
    setState(() {
      _onOffGroups = groups;
      _sceneGroups = sceneGroups;
    });
    await _readChannel();
  }

  /// The chosen input's set-up, mappings and rules from the node (the warnings and the pre-fill use them).
  Future<void> _readChannel() async {
    if (!mounted || !_linkUp) return;
    final ch = _channel;
    final service = _service;
    try {
      final state = service.stateOf(widget.nodeUuid);
      if (state?.firmware == null) await service.readInfo(widget.nodeUuid);
      if (!mounted) return;
      if (state?.configOf(ch) == null) await service.readChannels(widget.nodeUuid);
      if (!mounted) return;
      await service.readRules(widget.nodeUuid, ch);
      if (!mounted) return;
      await service.readMappings(widget.nodeUuid, ch);
    } catch (_) {
      return; // shown as "not read" - the write reads everything back anyway
    }
    if (mounted && ch == _channel && _result == null) setState(() => _prefill(service.stateOf(widget.nodeUuid)));
  }

  void _pickChannel(int ch) {
    setState(() {
      _channel = ch;
      _result = null;
      _prefill(_service.stateOf(widget.nodeUuid), reset: true);
    });
    _readChannel();
  }

  /// Review fixes m1 / m2: the module counts as an AD IO Module for the rule clear when its firmware says so, or
  /// (not known yet) its name does.
  bool _adio() => _service.isAdio(widget.nodeUuid, name: context.read<MeshController>().getNodeDisplayName(widget.nodeUuid));

  PresenceTarget? _target() => switch (_kind) {
        PresenceTargetKind.device => _device == null ? null : PresenceTarget.onOff(_device!),
        PresenceTargetKind.group => _group == null ? null : PresenceTarget.onOff(_group!),
        PresenceTargetKind.scenes => (_onScene == null || _offScene == null || _sceneDst == null)
            ? null
            : PresenceTarget.scenes(onScene: _onScene!, offScene: _offScene!, dst: _sceneDst!),
      };

  int? _delaySeconds() {
    if (!_customDelay) return _delay;
    final v = int.tryParse(_custom.text.trim());
    if (v == null || v < kPresenceOffDelayMin || v > kPresenceOffDelayMax) return null;
    return v;
  }

  Future<void> _write() async {
    final target = _target();
    if (target == null) {
      AppToast.show(context,
          message: switch (_kind) {
            PresenceTargetKind.device => 'Pick the light to switch.',
            PresenceTargetKind.group => 'Pick the group to switch.',
            PresenceTargetKind.scenes => 'Pick the scene for ON, the scene for OFF and where they are recalled.',
          },
          variant: AppToastVariant.warning);
      return;
    }
    final delay = _delaySeconds();
    if (delay == null) {
      AppToast.show(context,
          message: 'The off delay must be $kPresenceOffDelayMin to $kPresenceOffDelayMax seconds (24 h).',
          variant: AppToastVariant.warning);
      return;
    }
    final service = _service;
    var state = service.stateOf(widget.nodeUuid);
    // review fix m2: rules never read may hold a rule - read them before deciding
    if (state != null && _linkUp && state.tables.rules[_channel].any((r) => r == null)) {
      try {
        await service.readRules(widget.nodeUuid, _channel);
      } catch (_) {
        // not read: counted as "may hold a rule" below
      }
      if (!mounted) return;
      state = service.stateOf(widget.nodeUuid);
    }
    final cfg = state?.configOf(_channel);
    final replace = presenceReplaceOf(
        adio: _adio(), cfg: cfg, rules: state?.tables.rules[_channel] ?? List<InputRule?>.filled(kInputRulesPerChannel, null));
    if (replace != PresenceReplace.none) {
      final input = sourceTitle(_channel, cfg);
      final ok = await AppConfirmationDialog.show(context,
          title: replace == PresenceReplace.all4 ? 'Replace all 4 rules?' : 'Replace rules 1 and 2?',
          message: replace == PresenceReplace.all4
              ? '$input becomes a digital input for the presence set-up: the module deletes all 4 rules of this input '
                  'when its kind changes. Rules 1 and 2 are then the presence rules.'
              : '$input has (or may have) rules 1 and 2 already. The presence set-up writes its own rules there.',
          confirmLabel: 'Replace',
          titleStyle: InputDeviceTypography.subtitleStyle,
          confirmStyle: InputDeviceTypography.labelStyle.copyWith(color: AppColors.pureWhite),
          cancelStyle: InputDeviceTypography.secondaryStyle,
          theme: InputDeviceTypography.createScopedTheme(context));
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final r = await runInputTask(
          context,
          'Presence set-up',
          (status) => _service.setUpPresence(widget.nodeUuid,
              channel: _channel, target: target, activeHigh: _activeHigh, offDelayS: delay, progress: status));
      if (!mounted) return;
      setState(() => _result = r);
      AppToast.show(context,
          title: r.ok ? 'Presence sensor set up' : null,
          message: r.ok
              ? 'Written and read back. Walk past the sensor, or use Test ON / Test OFF.'
              : (r.problem ?? 'Not every step was written - see the list.'),
          variant: r.ok ? AppToastVariant.success : AppToastVariant.warning);
    } catch (e) {
      if (mounted) AppToast.show(context, message: 'Not written: $e', variant: AppToastVariant.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final service = context.watch<InputNodeService>();
    final state = service.stateOf(widget.nodeUuid);
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    if (state == null) {
      return Scaffold(
          appBar: AppBar(),
          body: Center(child: Text('Not an input node.', style: InputDeviceTypography.secondaryStyle)));
    }
    final cfg = state.configOf(_channel);
    final rules = state.tables.rules[_channel];
    final maps = state.tables.mappings[_channel].where((m) => m != null && !m.isEmpty).length;
    final otherRules = [
      for (var r = kPresenceRuleOff + 1; r < kInputRulesPerChannel; r++)
        if (rules[r] != null && !rules[r]!.isEmpty) r,
    ];
    final existing = presenceSetupOf(cfg, rules);
    // review fix m1: on 0.2.0 a change of the input's kind deletes all 4 rules - say so, not "rules 3 and 4 stay"
    final replaceAll = presenceReplaceOf(adio: service.isAdio(widget.nodeUuid, name: c.getNodeDisplayName(widget.nodeUuid)),
            cfg: cfg, rules: rules) ==
        PresenceReplace.all4;
    final fw = state.firmware;
    final fwText = fw == null
        ? 'The module is asked for its firmware before anything is written.'
        : isAdioFirmware(fw)
            ? 'Firmware ${fw.join('.')}: the input becomes a digital latching input (it reports each change).'
            : 'Firmware ${fw.join('.')}: the input is set up as a motion (PIR) sensor - it works the same.';
    final canTest = linkUp && !_busy && ((_result?.ok ?? false) || existing != null);

    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
      backgroundColor: AppColors.comfortCream,
      appBar: AppBar(title: Text('Presence sensor set-up', style: InputDeviceTypography.titleStyle)),
      body: SafeArea(
        child: ListView(
          key: const ValueKey('presence-setup-list'),
          padding: const EdgeInsets.all(AppTheme.spaceLG),
          children: [
            InputCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Presence / proximity sensor -> lights', style: InputDeviceTypography.subtitleStyle),
                const SizedBox(height: 6),
                Text(
                  'A sensor with a digital output (PIR, microwave, IR proximity) on one input: when it sees someone the '
                  'lights go on; when it has seen nobody for the off delay, they go off. Wire its output and GND to the '
                  'input (J5) - the input has a 10 k pull-up to 3.3 V. Never feed more than 3.3 V into an input: use a '
                  'sensor with an NPN / open-collector or relay output.\n'
                  'After a power cut (or a new set-up) with nobody there, the lights get one OFF once the off delay '
                  'has run - lights left on by the power cut go off.',
                  style: InputDeviceTypography.captionStyle.copyWith(fontSize: 13, color: InputDeviceTypography.textColor),
                ),
                const SizedBox(height: 6),
                Text(fwText, key: const ValueKey('presence-firmware'),
                    style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.secondaryColor)),
              ]),
            ),
            const InputSectionTitle('1. Input'),
            LabeledDropdown<int>(
              key: const ValueKey('presence-channel'),
              label: 'The sensor is wired to',
              value: _channel,
              items: [
                for (var ch = 0; ch < kInputFirstEspChannel; ch++)
                  (ch, '${sourceTitle(ch, state.configOf(ch))}${_kindText(state, ch)}'),
              ],
              onChanged: _pickChannel,
            ),
            if (existing != null)
              const InputNote('This input holds a presence set-up already - its values are shown. Write again to change them.',
                  icon: Icons.check_circle_outline, color: AppColors.successGreen),
            if (maps > 0)
              InputNote('${sourceTitle(_channel, cfg)} also has $maps mapping(s): they stay and fire on the sensor\'s changes '
                  'too. Clear them on the input\'s page if they are not wanted.'),
            if (replaceAll)
              InputNote('${sourceTitle(_channel, cfg)} becomes a digital input: all 4 rules of this input are replaced (the '
                  'module deletes them when the kind of an input changes).',
                  key: const ValueKey('presence-replace-all'))
            else if (otherRules.isNotEmpty)
              InputNote('Rule ${otherRules.map((r) => r + 1).join(' and ')} of ${sourceTitle(_channel, cfg)} '
                  '${otherRules.length == 1 ? 'stays and acts' : 'stay and act'} too.'),
            const InputSectionTitle('2. Sensor output'),
            InputChoiceCard(
              key: const ValueKey('presence-active-low'),
              selected: !_activeHigh,
              title: 'Active LOW (most sensors)',
              subtitle: 'NPN / open collector, or a relay contact to GND: the input is pulled low while someone is there.',
              onTap: () => setState(() => _activeHigh = false),
            ),
            InputChoiceCard(
              key: const ValueKey('presence-active-high'),
              selected: _activeHigh,
              title: 'Active HIGH',
              subtitle: 'The output goes high (at most 3.3 V) while someone is there: the input is inverted.',
              onTap: () => setState(() => _activeHigh = true),
            ),
            const InputSectionTitle('3. What to switch'),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final (kind, text, key) in const [
                (PresenceTargetKind.device, 'A light', 'presence-target-device'),
                (PresenceTargetKind.group, 'A group', 'presence-target-group'),
                (PresenceTargetKind.scenes, 'Scenes', 'presence-target-scenes'),
              ])
                ChoiceChip(
                  key: ValueKey(key),
                  label: Text(text),
                  selected: _kind == kind,
                  onSelected: (_) => setState(() => _kind = kind),
                ),
            ]),
            const SizedBox(height: AppTheme.spaceMD),
            ..._targetFields(c, service),
            const InputSectionTitle('4. Off after no presence for'),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final s in kPresenceOffDelayPresets)
                ChoiceChip(
                  key: ValueKey('presence-delay-$s'),
                  label: Text(presenceDelayText(s)),
                  selected: !_customDelay && _delay == s,
                  onSelected: (_) => setState(() {
                    _customDelay = false;
                    _delay = s;
                  }),
                ),
              ChoiceChip(
                key: const ValueKey('presence-delay-custom-chip'),
                label: const Text('Custom'),
                selected: _customDelay,
                onSelected: (_) => setState(() {
                  _customDelay = true;
                  if (_custom.text.isEmpty) _custom.text = '$_delay';
                }),
              ),
            ]),
            if (_customDelay) ...[
              const SizedBox(height: AppTheme.spaceMD),
              TextField(
                key: const ValueKey('presence-delay-custom'),
                controller: _custom,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Off delay',
                  suffixText: 's',
                  helperText: _delaySeconds() == null
                      ? '$kPresenceOffDelayMin to $kPresenceOffDelayMax s (24 h) - 0 is not allowed'
                      : presenceDelayText(_delaySeconds()!),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: AppTheme.spaceXL),
            ElevatedButton.icon(
              key: const ValueKey('presence-save'),
              onPressed: linkUp && !_busy ? _write : null,
              icon: const Icon(Icons.save_outlined),
              label: Text('Write to the module',
                  style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.pureWhite, linkUp && !_busy)),
            ),
            if (!linkUp)
              Padding(
                padding: const EdgeInsets.only(top: AppTheme.spaceSM),
                child: Text('Not connected - the set-up is written over the mesh.',
                    textAlign: TextAlign.center,
                    style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.secondaryColor)),
              ),
            if (_result != null) ...[
              const InputSectionTitle('Result'),
              InputStepsCard(key: const ValueKey('presence-result'), steps: _result!.steps, problem: _result!.problem),
            ],
            const InputSectionTitle('Test'),
            Text('Runs the saved rules as if the sensor changed: ON = rule 1 (presence), OFF = rule 2 (the off '
                'delay ran out).',
                style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.secondaryColor)),
            const SizedBox(height: AppTheme.spaceSM),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('presence-test-on'),
                  onPressed: canTest ? () => runInputTest(context, widget.nodeUuid, _channel, kInEventRule0) : null,
                  icon: const Icon(Icons.lightbulb),
                  label: Text('Test ON', style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.actionOrange, canTest)),
                ),
              ),
              const SizedBox(width: AppTheme.spaceMD),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('presence-test-off'),
                  onPressed:
                      canTest ? () => runInputTest(context, widget.nodeUuid, _channel, kInEventRule0 + kPresenceRuleOff) : null,
                  icon: const Icon(Icons.lightbulb_outline),
                  label: Text('Test OFF', style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.actionOrange, canTest)),
                ),
              ),
            ]),
          ],
        ),
      ),
        ),
      ),
    );
  }

  /// " - presence", " - digital", " - analog", " - not read".
  static String _kindText(InputNodeState state, int ch) {
    final cfg = state.configOf(ch);
    if (cfg == null) return '';
    if (presenceSetupOf(cfg, state.tables.rules[ch]) != null) return ' - presence sensor';
    return ' - ${inputChannelTypeName(cfg.type)}';
  }

  List<Widget> _targetFields(MeshController c, InputNodeService service) {
    switch (_kind) {
      case PresenceTargetKind.device:
        final devices = presenceLightChoices(c);
        if (_device != null && !devices.any((d) => d.$1 == _device)) devices.add((_device!, 'Address ${meshHex(_device!)}'));
        return [
          if (devices.isEmpty)
            const InputNote('No light in this network yet - add a board first, or use a group or scenes.')
          else
            LabeledDropdown<int>(
              key: const ValueKey('presence-device'),
              label: 'Switch on / off',
              value: _device ?? -1,
              items: devices,
              onChanged: (v) => setState(() => _device = v),
              helper: 'One light or appliance (Generic OnOff to its element)',
            ),
        ];
      case PresenceTargetKind.group:
        final groups = _onOffGroups;
        final defaultGroup = service.defaultGroupOf(widget.nodeUuid);
        final items = <(int, String)>[
          if (defaultGroup != null) (0, 'Default group of this module (${meshHex(defaultGroup)})'),
          for (final (address, name, switches) in groups ?? const <(int, String, int)>[])
            (address, '$name (${meshHex(address)}) - $switches ${switches == 1 ? 'switch listens' : 'switches listen'}'),
        ];
        if (_group != null && !items.any((i) => i.$1 == _group)) {
          items.add((_group!, '${_group == 0 ? 'Default group' : 'Group ${meshHex(_group!)}'} - no switch listens'));
        }
        return [
          if (groups == null)
            const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
          else if (items.isEmpty)
            const InputNote('No group of switches yet. Make one on "Default group and sensors" (the module\'s menu: pick the '
                'boards that follow it), pick a single light, or use scenes - a room\'s lights are reached through a '
                'scene recalled at the room\'s group.')
          else
            LabeledDropdown<int>(
              key: const ValueKey('presence-group'),
              label: 'Switch on / off',
              value: _group ?? -1,
              items: items,
              onChanged: (v) => setState(() => _group = v),
              helper: 'Every switch subscribed to the group follows (Generic OnOff to the group)',
            ),
        ];
      case PresenceTargetKind.scenes:
        final scenes = sceneChoices(c, current: _onScene);
        for (final extra in sceneChoices(c, current: _offScene)) {
          if (!scenes.any((s) => s.$1 == extra.$1)) scenes.add(extra);
        }
        final defaultGroup = service.defaultGroupOf(widget.nodeUuid);
        final groups = <(int, String)>[
          for (final g in _sceneGroups ?? const <SceneRecallGroup>[])
            (g.address, '${g.name} (${meshHex(g.address)}) - ${g.boards} ${g.boards == 1 ? 'board' : 'boards'}'),
          if (defaultGroup != null) (0, 'Default group of this module (${meshHex(defaultGroup)})'),
        ];
        if (_sceneDst != null && !groups.any((g) => g.$1 == _sceneDst)) {
          groups.add((_sceneDst!, _sceneDst == 0 ? 'Default group of this module' : 'Address ${meshHex(_sceneDst!)}'));
        }
        return [
          if (scenes.isEmpty)
            const InputNote('No mesh scene yet - make one for "lights on" and one for "lights off" on the Scenes page '
                '(Mesh scenes), then come back.')
          else ...[
            LabeledDropdown<int>(
              key: const ValueKey('presence-scene-on'),
              label: 'When someone is there, recall',
              value: _onScene ?? -1,
              items: scenes,
              onChanged: (v) => setState(() => _onScene = v),
            ),
            LabeledDropdown<int>(
              key: const ValueKey('presence-scene-off'),
              label: 'After the off delay, recall',
              value: _offScene ?? -1,
              items: scenes,
              onChanged: (v) => setState(() => _offScene = v),
            ),
          ],
          if (_sceneGroups == null)
            const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
          else if (groups.isEmpty)
            const InputNote('No group reaches a Scene Server yet: put the boards in a room (its room link subscribes '
                'their scenes to the room\'s group).')
          else
            LabeledDropdown<int>(
              key: const ValueKey('presence-scene-dst'),
              label: 'Recalled at',
              value: _sceneDst ?? -1,
              items: groups,
              onChanged: (v) => setState(() => _sceneDst = v),
              helper: 'The scenes must be stored on the boards of this group (Scenes page)',
            ),
        ];
    }
  }
}

/// A one-of-two choice as a card (the sensor output).
class InputChoiceCard extends StatelessWidget {
  const InputChoiceCard({super.key, required this.selected, required this.title, required this.subtitle, required this.onTap});

  final bool selected;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.spaceSM),
        child: Semantics(
          selected: selected,
          inMutuallyExclusiveGroup: true,
          button: true,
          child: InputCard(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceMD, vertical: AppTheme.spaceSM + 2),
            onTap: onTap,
            child: Row(children: [
              Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: selected ? AppColors.actionOrange : AppColors.mediumGray),
              const SizedBox(width: AppTheme.spaceMD),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: InputDeviceTypography.bodyStyle.copyWith(fontSize: 14, color: InputDeviceTypography.textColor)),
                  Text(subtitle,
                      style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.secondaryColor)),
                ]),
              ),
            ]),
          ),
        ),
      );
}

class InputNote extends StatelessWidget {
  const InputNote(this.text, {super.key, this.icon = Icons.info_outline, this.color = AppColors.warningOrange});

  final String text;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.spaceSM),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
              child: Text(text,
                  style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.textColor))),
        ]),
      );
}

/// The outcome of each write (spec 7.2: written, then read back). 1.8.0: public - the room set-ups show their steps too.
class InputStepsCard extends StatelessWidget {
  const InputStepsCard({super.key, required this.steps, this.problem});

  final List<PresenceStep> steps;
  final String? problem;

  @override
  Widget build(BuildContext context) => InputCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (problem != null)
            InputNote(problem!, icon: Icons.error_outline, color: AppColors.dangerRed),
          for (final s in steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(s.ok ? Icons.check_circle : Icons.error_outline,
                    size: 18, color: s.ok ? AppColors.successGreen : AppColors.dangerRed),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.what, style: InputDeviceTypography.bodyStyle.copyWith(fontSize: 13, color: InputDeviceTypography.textColor)),
                    Text(s.text,
                        style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.secondaryColor)),
                  ]),
                ),
              ]),
            ),
        ]),
      );
}
