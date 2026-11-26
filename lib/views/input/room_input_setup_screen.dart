// room_input_setup_screen.dart - Lumflux Swift 1.8.0 (29-Oct-2026, GWE_V093_design.md L-93.2, L-93.4, L-93.5): the
// guided room set-ups of one input of an AD IO Module (TRF02-ESP-IO 0.4.0) in the presence set-up's look:
//   - "Two-way switch": a latching wall switch toggles a lamp of the room on every flip, from the lamp's true state at
//     its owner (I-93.3: mapping {event 9 "any change", action 7 ROOM_TOGGLE, the lamp});
//   - "Door contact": the door opening tells the room's KTH (I-93.4: mapping {ON edge, action 8 ROOM_DOOR, the entrance
//     light}) - the KTH switches the entrance light on and keeps the room alive for the door wait, which is set in
//     Glide (KTH hotel settings);
//   - "Balcony door": the door opening switches 1..4 balcony lights on (mapping {ON edge, 5 ROOM_ON, the first} + rules
//     {EQUAL 1 -> 5 ROOM_ON} for the others), optionally off again when it closes.
// The input, its contact (NC / NO: inverted so that "active" = open) and the room devices (the room-device picker:
// lamps, fans, dimmers of the module's room as V3 param words) are picked; "Write to the module" runs
// InputNodeService.setUpRoomInput (the firmware asked first - 0.4.0 or nothing is written - then the input set-up and
// every mapping slot and rule, each read back) and lists each step; Test runs the event with TEST. The page shows the
// module's room link ("Room link: on (group 0xC001)"): the room actions travel over it.
// [RoomInputEntries] are the module page's cards that open it (only once the module's firmware is known as 0.4.0).
// 1.8.0 review fixes (29-Oct-2026):
//   - L180-1: "Retry" next to the room link line while it is pending or failed and the link is up
//     (MeshController.retryRoomLink - the module's vendor model Overwrite);
//   - L180-6: the recipes keep the input's own debounce (roomInputDebounceOf: 50 ms only for an input not digital yet);
//   - L180-9: the balcony's "Test: door opened" / "Test: door closed" also run the rules of its other lights, one toast;
//   - X6: an attention line when a board the set-up depends on runs panel firmware older than V0.9.3;
//   - X7: the Test section says the room actions need an occupied room (the test toast says "skipped - the room is
//     vacant ..." then);
//   - X9: next to the door / balcony light picker - the master switches only lights that have a key.
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-7): the two-way switch writes a 30 ms debounce (an input set
// to anything other than the default 50 ms keeps its own), the door and the balcony keep 50 ms; no Sensor Status
// publication for a room input (roomInputConfig).

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../mesh/input_node_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import 'input_widgets.dart';
import 'presence_setup_screen.dart' show InputChoiceCard, InputNote, InputStepsCard;

/// L-93.4: the note of the door contact set-up - the wait itself is the KTH's.
const String kDoorWaitGlideNote = 'Note: the 15-minute wait is set in Glide (KTH hotel settings).';

/// The page title of each room set-up.
String roomInputTitle(RoomInputKind kind) => switch (kind) {
      RoomInputKind.twoWay => 'Two-way switch set-up',
      RoomInputKind.door => 'Door contact set-up',
      RoomInputKind.balcony => 'Balcony door set-up',
    };

/// The input a room set-up starts with when none is given: the door on Input 1, the balcony on Input 2 (the site's
/// wiring, GreatWhite_Site_Requirements.md items 4 and 5), the two-way switch on Input 1.
int roomInputDefaultChannel(RoomInputKind kind) => kind == RoomInputKind.balcony ? 1 : 0;

/// Review fix L180-9: the events a Test button of set-up [kind] runs - the flip (event 9), or the door's edge
/// ([opened]: ON, else OFF), and for the balcony door also every rule of the input ([rules]) that switches a light the
/// same way (ROOM_ON when opened, ROOM_OFF when closed): a TEST of an edge runs only the mappings, a real opening runs
/// the rules too.
List<int> roomInputTestEvents(RoomInputKind kind, List<InputRule?> rules, {required bool opened}) {
  if (kind == RoomInputKind.twoWay) return const [kInEventChange];
  final events = [opened ? kInEventOnEdge : kInEventOffEdge];
  if (kind == RoomInputKind.balcony) {
    final action = opened ? kInActionRoomOn : kInActionRoomOff;
    for (var i = 0; i < rules.length; i++) {
      final r = rules[i];
      if (r != null && !r.isEmpty && r.action == action) events.add(kInEventRule0 + i);
    }
  }
  return events;
}

/// Review note X7: the Test section's line for the set-ups whose room actions the AD IO sends only while the room is
/// occupied (ROOM_ON / OFF / TOGGLE; the door word always goes).
const String kRoomTestOccupiedNote = 'The room actions run only while the room is occupied - a key card in the KTH, or '
    'the door wait running. In a vacant room the test says "skipped".';

/// Review note X9: next to the door / balcony light picker - the master's lights are the lights with a key (C-93.3).
const String kMasterKeyLightsNote = 'The master (KTH and master keys) switches only lights that have a key on a board '
    'of the room - give a balcony or entrance lamp a key (on any board) if the master should switch it.';

/// Review note X6: the attention line when [boards] ("Room panel (0.9.2)") of the module's room run a panel firmware
/// older than V0.9.3 that set-up [kind] depends on (MeshController.roomSetupOldBoards).
String roomSetupFirmwareText(RoomInputKind kind, List<String> boards) {
  final what = switch (kind) {
    RoomInputKind.twoWay => 'the room toggle is ignored there - the switch does nothing to that lamp',
    RoomInputKind.door => 'the door wait needs V0.9.3 on the KTH and on every panel of the room (an older panel takes '
        'the door wait for a key card in)',
    RoomInputKind.balcony => 'the GreatWhite room needs V0.9.3 on every board',
  };
  return '${boards.join(', ')} ${boards.length == 1 ? 'runs' : 'run'} panel firmware older than V0.9.3: $what. '
      'Update the panels first.';
}

class RoomInputSetupScreen extends StatefulWidget {
  const RoomInputSetupScreen({super.key, required this.nodeUuid, required this.kind, this.channel});

  final String nodeUuid;
  final RoomInputKind kind;

  /// The input to start with (0..7); null = the first one holding this set-up, else [roomInputDefaultChannel].
  final int? channel;

  @override
  State<RoomInputSetupScreen> createState() => _RoomInputSetupScreenState();
}

class _RoomInputSetupScreenState extends State<RoomInputSetupScreen> {
  late int _channel;
  bool _normallyClosed = true;
  bool _offWhenClosed = false;

  /// The lamp (two-way), the entrance light (door; 0 = none) or the balcony lights - V3 param words; -1 = not picked.
  List<int> _targets = [-1];
  bool _busy = false;
  bool _linking = false;
  RoomInputSetupResult? _result;

  RoomInputKind get _kind => widget.kind;
  InputNodeService get _service => context.read<InputNodeService>();

  @override
  void initState() {
    super.initState();
    final state = context.read<InputNodeService>().stateOf(widget.nodeUuid);
    _channel = widget.channel ?? _firstChannelWith(state) ?? roomInputDefaultChannel(_kind);
    if (!isHoltekChannel(_channel)) _channel = 0;
    _prefill(state);
    WidgetsBinding.instance.addPostFrameCallback((_) => _readChannel());
  }

  RoomInputSetup? _setupOf(InputNodeState? state, int ch) => state == null
      ? null
      : roomInputSetupOf(state.configOf(ch), state.tables.mappings[ch], state.tables.rules[ch]);

  int? _firstChannelWith(InputNodeState? state) {
    for (var ch = 0; ch < kInputFirstEspChannel; ch++) {
      if (_setupOf(state, ch)?.kind == _kind) return ch;
    }
    return null;
  }

  /// An input that holds this set-up already: its values; another one starts from the defaults.
  void _prefill(InputNodeState? state) {
    final setup = _setupOf(state, _channel);
    if (setup == null || setup.kind != _kind) {
      _normallyClosed = true;
      _offWhenClosed = false;
      _targets = [_kind == RoomInputKind.door ? 0 : -1];
      return;
    }
    _normallyClosed = setup.normallyClosed;
    _offWhenClosed = setup.offWhenClosed;
    _targets = List.of(setup.targets);
  }

  bool get _linkUp => context.read<MeshController>().proxyState == ProxyConnectionState.connected;

  /// The module's firmware and the chosen input's set-up, mappings and rules (the notes and the pre-fill use them).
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
      await service.readMappings(widget.nodeUuid, ch);
      if (!mounted) return;
      await service.readRules(widget.nodeUuid, ch);
    } catch (_) {
      return; // shown as "not read" - the write reads everything back anyway
    }
    if (mounted && ch == _channel && _result == null) setState(() => _prefill(service.stateOf(widget.nodeUuid)));
  }

  void _pickChannel(int ch) {
    setState(() {
      _channel = ch;
      _result = null;
      _prefill(_service.stateOf(widget.nodeUuid));
    });
    _readChannel();
  }

  int get _maxLights => _offWhenClosed ? kBalconyLightsMaxWithOff : kBalconyLightsMax;

  /// The recipe for [service]'s module; review fix L180-6: the input keeps its debounce as configured (50 ms only for an
  /// input that is not digital yet) - setUpRoomInput builds it after reading the input's set-up. 1.9.0 (L-7): the
  /// two-way switch 30 ms instead of the default 50.
  RoomInputRecipe _recipe(InputNodeService service, String? name) {
    final db = roomInputDebounceOf(service.stateOf(widget.nodeUuid)?.configOf(_channel), kind: _kind);
    return switch (_kind) {
      RoomInputKind.twoWay => twoWayRecipe(channel: _channel, lamp: _targets.first, debounceMs: db, name: name),
      RoomInputKind.door => doorRecipe(
          channel: _channel, normallyClosed: _normallyClosed, light: _targets.first, debounceMs: db, name: name),
      RoomInputKind.balcony => balconyRecipe(
          channel: _channel,
          lights: [for (final t in _targets) if (t > 0) t],
          normallyClosed: _normallyClosed,
          offWhenClosed: _offWhenClosed,
          debounceMs: db,
          name: name),
    };
  }

  /// Review fix L180-1: Retry of the module's room link (its vendor model's Overwrite); the status in a toast unless on.
  Future<void> _retryLink(MeshController c) async {
    if (_linking) return;
    setState(() => _linking = true);
    try {
      final status = await c.retryRoomLink(widget.nodeUuid);
      if (mounted && !status.isOn && status.text != null) {
        AppToast.show(context, message: status.text!, variant: AppToastVariant.warning);
      }
    } finally {
      if (mounted) setState(() => _linking = false);
    }
  }

  String? _missing() {
    switch (_kind) {
      case RoomInputKind.twoWay:
        return _targets.first <= 0 ? 'Pick the lamp the switch toggles.' : null;
      case RoomInputKind.door:
        return _targets.first < 0 ? 'Pick the entrance light (or "No light").' : null;
      case RoomInputKind.balcony:
        final lights = _targets.where((t) => t > 0).length;
        if (lights == 0) return 'Pick at least one balcony light.';
        if (lights > _maxLights) return 'At most $_maxLights lights${_offWhenClosed ? ' when they go off again' : ''}.';
        return null;
    }
  }

  Future<void> _write() async {
    final missing = _missing();
    if (missing != null) {
      AppToast.show(context, message: missing, variant: AppToastVariant.warning);
      return;
    }
    final state = _service.stateOf(widget.nodeUuid);
    final held = state == null
        ? 0
        : state.tables.mappings[_channel].where((m) => m == null || !m.isEmpty).length +
            state.tables.rules[_channel].where((r) => r == null || !r.isEmpty).length;
    final existing = _setupOf(state, _channel);
    if (held > 0 && existing?.kind != _kind) {
      final ok = await AppConfirmationDialog.show(context,
          title: 'Replace this input\'s set-up?',
          message: '${sourceTitle(_channel, state?.configOf(_channel))} has (or may have) mappings or rules. The '
              '${roomInputTitle(_kind).toLowerCase()} writes all 4 mapping slots and all 4 rules of this input.',
          confirmLabel: 'Replace',
          titleStyle: InputDeviceTypography.subtitleStyle,
          confirmStyle: InputDeviceTypography.labelStyle.copyWith(color: AppColors.pureWhite),
          cancelStyle: InputDeviceTypography.secondaryStyle,
          theme: InputDeviceTypography.createScopedTheme(context));
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    final service = _service;
    try {
      final r = await runInputTask(context, roomInputTitle(_kind),
          (status) => service.setUpRoomInput(widget.nodeUuid, _channel, (name) => _recipe(service, name), progress: status));
      if (!mounted) return;
      setState(() => _result = r);
      AppToast.show(context,
          title: r.ok ? '${roomInputTitle(_kind).replaceAll(' set-up', '')} set up' : null,
          message: r.ok ? 'Written and read back. Try it, or use Test.' : (r.problem ?? 'Not every step was written - see the list.'),
          variant: r.ok ? AppToastVariant.success : AppToastVariant.warning);
    } catch (e) {
      if (mounted) AppToast.show(context, message: 'Not written: $e', variant: AppToastVariant.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _intro() => switch (_kind) {
        RoomInputKind.twoWay => 'A latching wall switch (rocker) on one input: every flip toggles the lamp, from the '
            'lamp\'s true state - also after a key of a panel or the app switched it. Wire the switch between the input '
            '(J5) and GND.',
        RoomInputKind.door => 'The door contact on one input: when the door opens, the room\'s KTH switches the '
            'entrance light on and keeps the room alive (keys, main power) until a key card goes in; with no card '
            'within the wait, everything goes off. Wire the reed contact between the input (J5) and GND.',
        RoomInputKind.balcony => 'The balcony door contact on one input: when the door opens, only the balcony lights go '
            'on. Wire the reed contact between the input (J5) and GND.',
      };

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
    final fw = state.firmware;
    final link = c.inputRoomLinkStatusOf(widget.nodeUuid);
    final existing = _setupOf(state, _channel);
    final fwText = fw == null
        ? 'The module is asked for its firmware before anything is written.'
        : isRoomFirmware(fw)
            ? 'Firmware ${fw.join('.')}: the input becomes a digital latching input; the room actions go over the room link.'
            : 'Firmware ${fw.join('.')}: the room set-ups need TRF02-ESP-IO 0.4.0 or later - nothing can be written.';
    final canTest = linkUp && !_busy && ((_result?.ok ?? false) || existing?.kind == _kind);
    final small = InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.secondaryColor);
    // review fix L180-1: Retry while the room link waits for something or failed (the link is up)
    final canRetry = linkUp && (link.phase == RoomLinkPhase.pending || link.phase == RoomLinkPhase.failed);
    // review note X6: a board the set-up depends on is older than V0.9.3
    final oldBoards = c.roomSetupOldBoards(widget.nodeUuid, _kind, _targets);
    final rules = state.tables.rules[_channel];

    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(title: Text(roomInputTitle(_kind), style: InputDeviceTypography.titleStyle)),
          body: SafeArea(
            child: ListView(
              key: const ValueKey('room-input-setup-list'),
              padding: const EdgeInsets.all(AppTheme.spaceLG),
              children: [
                InputCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(roomInputEntryTitle(_kind), style: InputDeviceTypography.subtitleStyle),
                    const SizedBox(height: 6),
                    Text(_intro(),
                        style: InputDeviceTypography.captionStyle.copyWith(fontSize: 13, color: InputDeviceTypography.textColor)),
                    if (_kind == RoomInputKind.door) ...[
                      const SizedBox(height: 6),
                      Text(kDoorWaitGlideNote,
                          key: const ValueKey('room-input-door-note'),
                          style: InputDeviceTypography.captionStyle
                              .copyWith(fontSize: 13, color: InputDeviceTypography.textColor)),
                    ],
                    const SizedBox(height: 6),
                    Text(fwText, key: const ValueKey('room-input-firmware'), style: small),
                    if (link.text != null)
                      Row(children: [
                        Expanded(child: Text(link.text!, key: const ValueKey('room-input-link'), style: small)),
                        if (canRetry)
                          TextButton(
                            key: const ValueKey('room-input-link-retry'),
                            onPressed: _linking ? null : () => _retryLink(c),
                            style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
                            child: Text(_linking ? 'Sending...' : 'Retry',
                                style: small.copyWith(color: AppColors.actionOrange)),
                          ),
                      ]),
                  ]),
                ),
                if (!c.inRealRoom(widget.nodeUuid))
                  const InputNote('Put this module in its room first (Rooms page): the room actions go over the room link.'),
                if (oldBoards.isNotEmpty)
                  InputNote(roomSetupFirmwareText(_kind, oldBoards),
                      key: const ValueKey('room-input-old-firmware'), icon: Icons.warning_amber_rounded),
                const InputSectionTitle('1. Input'),
                LabeledDropdown<int>(
                  key: const ValueKey('room-input-channel'),
                  label: _kind == RoomInputKind.twoWay ? 'The switch is wired to' : 'The door contact is wired to',
                  value: _channel,
                  items: [
                    for (var ch = 0; ch < kInputFirstEspChannel; ch++) (ch, sourceTitle(ch, state.configOf(ch))),
                  ],
                  onChanged: _pickChannel,
                ),
                if (existing?.kind == _kind)
                  const InputNote('This input holds this set-up already - its values are shown. Write again to change them.',
                      icon: Icons.check_circle_outline, color: AppColors.successGreen)
                else
                  InputNote('The set-up replaces every mapping and rule of ${sourceTitle(_channel, cfg)}.'),
                if (_kind != RoomInputKind.twoWay) ...[
                  const InputSectionTitle('2. Door contact'),
                  InputChoiceCard(
                    key: const ValueKey('room-input-nc'),
                    selected: _normallyClosed,
                    title: 'NC - closed while the door is shut (most reed contacts)',
                    subtitle: 'The input is inverted, so the door opening is its ON edge.',
                    onTap: () => setState(() => _normallyClosed = true),
                  ),
                  InputChoiceCard(
                    key: const ValueKey('room-input-no'),
                    selected: !_normallyClosed,
                    title: 'NO - closes when the door opens',
                    subtitle: 'The input is not inverted.',
                    onTap: () => setState(() => _normallyClosed = false),
                  ),
                ],
                InputSectionTitle(_kind == RoomInputKind.twoWay ? '2. Lamp' : '3. ${_kind == RoomInputKind.door ? 'Entrance light' : 'Balcony lights'}'),
                ..._deviceFields(c),
                // review note X9: a light only the AD IO switches is outside the master's smart toggle
                if (_kind != RoomInputKind.twoWay)
                  const InputNote(kMasterKeyLightsNote, key: ValueKey('room-input-master-note')),
                const SizedBox(height: AppTheme.spaceXL),
                ElevatedButton.icon(
                  key: const ValueKey('room-input-save'),
                  onPressed: linkUp && !_busy ? _write : null,
                  icon: const Icon(Icons.save_outlined),
                  label: Text('Write to the module',
                      style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.pureWhite, linkUp && !_busy)),
                ),
                if (!linkUp)
                  Padding(
                    padding: const EdgeInsets.only(top: AppTheme.spaceSM),
                    child: Text('Not connected - the set-up is written over the mesh.',
                        textAlign: TextAlign.center, style: small),
                  ),
                if (_result != null) ...[
                  const InputSectionTitle('Result'),
                  InputStepsCard(key: const ValueKey('room-input-result'), steps: _result!.steps, problem: _result!.problem),
                ],
                const InputSectionTitle('Test'),
                Text(
                    switch (_kind) {
                      RoomInputKind.twoWay => 'Runs the saved mapping as if the switch was flipped once.',
                      RoomInputKind.door => 'Runs the saved mapping as if the door opened.',
                      // review fix L180-9: the rules of the other lights run too
                      RoomInputKind.balcony => 'Runs the saved mapping and the rules of the other lights as if the door '
                          '${_offWhenClosed ? 'opened or closed' : 'opened'}.',
                    },
                    style: small),
                if (_kind != RoomInputKind.door)
                  Text(kRoomTestOccupiedNote, key: const ValueKey('room-input-test-occupied'), style: small),
                const SizedBox(height: AppTheme.spaceSM),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('room-input-test'),
                      onPressed: canTest
                          ? () => runInputTests(
                              context, widget.nodeUuid, _channel, roomInputTestEvents(_kind, rules, opened: true),
                              title: _kind == RoomInputKind.twoWay ? null : 'Test: door opened')
                          : null,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(_kind == RoomInputKind.twoWay ? 'Test a flip' : 'Test: door opened',
                          style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.actionOrange, canTest)),
                    ),
                  ),
                  if (_kind == RoomInputKind.balcony && _offWhenClosed) ...[
                    const SizedBox(width: AppTheme.spaceMD),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('room-input-test-off'),
                        onPressed: canTest
                            ? () => runInputTests(
                                context, widget.nodeUuid, _channel, roomInputTestEvents(_kind, rules, opened: false),
                                title: 'Test: door closed')
                            : null,
                        icon: const Icon(Icons.play_arrow),
                        label: Text('Test: door closed',
                            style: inputControlStyle(InputDeviceTypography.labelStyle, AppColors.actionOrange, canTest)),
                      ),
                    ),
                  ],
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _deviceFields(MeshController c) {
    final none = _kind == RoomInputKind.door;
    if (c.roomDeviceChoices(widget.nodeUuid).isEmpty) {
      return [
        const InputNote('No lamp, fan or dimmer of this room is known yet - add the room\'s boards to its room and let '
            'them finish their set-up.'),
        if (none)
          LabeledDropdown<int>(
            key: const ValueKey('room-input-device-0'),
            label: 'Entrance light',
            value: _targets.first,
            items: roomDeviceItems(c, widget.nodeUuid, none: true, current: _targets.first),
            onChanged: (v) => setState(() => _targets = [v]),
          ),
      ];
    }
    if (_kind != RoomInputKind.balcony) {
      return [
        LabeledDropdown<int>(
          key: const ValueKey('room-input-device-0'),
          label: _kind == RoomInputKind.twoWay ? 'Toggle this lamp' : 'Entrance light',
          value: _targets.first,
          items: roomDeviceItems(c, widget.nodeUuid, none: none, current: _targets.first),
          onChanged: (v) => setState(() => _targets = [v]),
          helper: _kind == RoomInputKind.twoWay
              ? 'Its owner board toggles it from its true state; every board and the app show it'
              : 'The KTH switches it on when the door opens (No light: only the room comes alive)',
        ),
      ];
    }
    return [
      for (var i = 0; i < _targets.length; i++)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: LabeledDropdown<int>(
              key: ValueKey('room-input-device-$i'),
              label: 'Light ${i + 1}',
              value: _targets[i],
              items: roomDeviceItems(c, widget.nodeUuid, current: _targets[i]),
              onChanged: (v) => setState(() => _targets[i] = v),
            ),
          ),
          if (_targets.length > 1)
            IconButton(
              tooltip: 'Remove this light',
              onPressed: () => setState(() => _targets.removeAt(i)),
              icon: const Icon(Icons.remove_circle_outline, color: AppColors.mediumGray),
            ),
        ]),
      if (_targets.length < _maxLights)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('room-input-add-light'),
            onPressed: () => setState(() => _targets.add(-1)),
            icon: const Icon(Icons.add, size: 18),
            label: Text('Add a light', style: InputDeviceTypography.labelStyle.copyWith(color: AppColors.actionOrange)),
          ),
        ),
      SwitchListTile(
        key: const ValueKey('room-input-off-when-closed'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Off when the door closes'),
        subtitle: Text('Closing switches them off again (3 lights at most then: each needs an ON and an OFF rule)',
            style: InputDeviceTypography.captionStyle.copyWith(fontSize: 12, color: InputDeviceTypography.secondaryColor)),
        value: _offWhenClosed,
        onChanged: (v) => setState(() {
          _offWhenClosed = v;
          if (_targets.length > _maxLights) _targets = _targets.sublist(0, _maxLights);
        }),
      ),
    ];
  }
}

/// The card title of each room set-up on the module page (and the page's first line).
String roomInputEntryTitle(RoomInputKind kind) => switch (kind) {
      RoomInputKind.twoWay => 'Two-way switch -> a lamp of the room',
      RoomInputKind.door => 'Door contact -> entrance light and card wait',
      RoomInputKind.balcony => 'Balcony door -> balcony lights',
    };

String _entryText(RoomInputKind kind) => switch (kind) {
      RoomInputKind.twoWay => 'Every flip of a wall switch toggles the lamp, wherever it was switched.',
      RoomInputKind.door => 'The door opening lights the entrance and keeps the room alive until a key card goes in.',
      RoomInputKind.balcony => 'Only the balcony lights go on when the balcony door opens.',
    };

/// 1.8.0: the module page's cards that open the room set-ups - shown once the module's firmware is known to be 0.4.0
/// or later (an older one refuses the room codes: its page stays as before; the INFO_GET of every connect tells it).
class RoomInputEntries extends StatelessWidget {
  const RoomInputEntries({super.key, required this.nodeUuid, required this.linkUp});

  final String nodeUuid;
  final bool linkUp;

  @override
  Widget build(BuildContext context) {
    final fw = context.watch<InputNodeService>().stateOf(nodeUuid)?.firmware;
    if (!isRoomFirmware(fw)) return const SizedBox.shrink();
    return Column(children: [
      for (final kind in RoomInputKind.values)
        Padding(
          padding: const EdgeInsets.only(top: AppTheme.spaceMD),
          child: InputCard(
            key: ValueKey('room-input-entry-${kind.name}'),
            onTap: linkUp
                ? () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => RoomInputSetupScreen(nodeUuid: nodeUuid, kind: kind)))
                : null,
            child: Row(children: [
              Icon(
                  switch (kind) {
                    RoomInputKind.twoWay => Icons.swap_vert,
                    RoomInputKind.door => Icons.sensor_door_outlined,
                    RoomInputKind.balcony => Icons.balcony,
                  },
                  color: AppColors.actionOrange),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(roomInputEntryTitle(kind), style: InputDeviceTypography.subtitleStyle),
                  const SizedBox(height: 2),
                  Text(_entryText(kind), style: InputDeviceTypography.secondaryStyle),
                ]),
              ),
              Text('Set up',
                  style: InputDeviceTypography.labelStyle
                      .copyWith(color: linkUp ? AppColors.actionOrange : AppColors.mediumGray)),
              const Icon(Icons.chevron_right, color: AppColors.mediumGray),
            ]),
          ),
        ),
    ]);
  }
}
