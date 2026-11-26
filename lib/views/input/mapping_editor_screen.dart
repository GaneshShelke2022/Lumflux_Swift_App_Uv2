// mapping_editor_screen.dart - Lumflux Swift 1.2.0: one mapping slot of an Input Node source (the 12-byte
// record of Input_Node_Design.md 2.5): event -> action (scene from the mesh-scene list, or OnOff),
// destination (the node's default group, a group or a board element), transition / delay, acknowledged
// or repeated. Save sends MAP_SET and checks the MAP_STATUS read-back; Test sends TEST.
// 1.8.0 (GWE_V093_design.md L-93.2): on firmware 0.4.0 also "any change (two-way switch)" (event 9) and the room actions
// 5..8 with the room-device picker (the V3 param word in the record's 'scene' field; sent to the room group by the
// module, so no destination, acknowledgement, copies or transition); the door only on the ON edge. An older module
// is offered exactly what it was before (it refuses the new codes).

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../mesh/input_node_service.dart';
import '../../mesh/scene_codec.dart';
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import 'input_widgets.dart';

class MappingEditorScreen extends StatefulWidget {
  const MappingEditorScreen({super.key, required this.nodeUuid, required this.source, required this.slot});

  final String nodeUuid;
  final int source;
  final int slot;

  @override
  State<MappingEditorScreen> createState() => _MappingEditorScreenState();
}

class _MappingEditorScreenState extends State<MappingEditorScreen> {
  final _form = GlobalKey<FormState>();
  late InputMapping _m;
  final _scene = TextEditingController();
  final _delay = TextEditingController();
  List<(int, String)>? _destinations;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final state = context.read<InputNodeService>().stateOf(widget.nodeUuid);
    final cached = state?.tables.mappings[widget.source][widget.slot];
    _m = (cached == null || cached.isEmpty) ? _newMapping(state) : cached.copy();
    _scene.text = _m.sceneNumber == 0 ? '' : '${_m.sceneNumber}';
    _delay.text = '${_m.delay * kDelayStepMs}';
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final list = await destinationChoices(context.read<MeshController>(), current: _m.dst);
      if (mounted) setState(() => _destinations = list);
    });
  }

  @override
  void dispose() {
    _scene.dispose();
    _delay.dispose();
    super.dispose();
  }

  InputMapping _newMapping(InputNodeState? state) {
    final events = mappingEventsFor(widget.source, state?.configOf(widget.source), room: isRoomFirmware(state?.firmware));
    return InputMapping(
      event: events.isEmpty ? kInEventShort : events.first,
      action: kInActionOnOffToggle,
      repeat: kInDefaultRepeat,
    );
  }

  InputMapping _collect() {
    final m = _m.copy();
    if (isRoomAction(m.action)) {
      // 1.8.0 (I-93.2): the module sends it to the room group itself, 3 times
      m
        ..dst = 0
        ..flags = 0
        ..repeat = 0
        ..transitionTime = 0
        ..delay = 0;
      return m;
    }
    m.sceneNumber = m.action == kInActionSceneRecall ? (int.tryParse(_scene.text) ?? 0) : 0;
    final delayMs = int.tryParse(_delay.text) ?? 0;
    m.delay = m.withTransition ? (delayMs / kDelayStepMs).round().clamp(0, 255) : 0;
    if (!m.withTransition) m.transitionTime = 0;
    return m;
  }

  Future<void> _save({bool delete = false}) async {
    final service = context.read<InputNodeService>();
    final InputMapping m;
    if (delete) {
      m = InputMapping.empty();
    } else {
      if (!(_form.currentState?.validate() ?? false)) return;
      m = _collect();
      final problems = m.validate(room: service.roomFirmware(widget.nodeUuid));
      if (problems.isNotEmpty) {
        AppToast.show(context, message: problems.join('; '), variant: AppToastVariant.error);
        return;
      }
    }
    setState(() => _busy = true);
    try {
      final r = await service.saveMapping(widget.nodeUuid, widget.source, widget.slot, m);
      if (!mounted) return;
      showSetResult(context, r, what: delete ? 'Deleted' : 'Saved');
      if (r.ok) Navigator.pop(context);
    } catch (e) {
      if (mounted) AppToast.show(context, message: 'Not saved: $e', variant: AppToastVariant.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Runs the SAVED mapping of the event (a changed slot must be saved first to be tested).
  Future<void> _test() => runInputTest(context, widget.nodeUuid, widget.source, _m.event);

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final service = context.watch<InputNodeService>();
    final state = service.stateOf(widget.nodeUuid);
    final defaultGroup = service.defaultGroupOf(widget.nodeUuid);
    final cfg = state?.configOf(widget.source);
    final room = service.roomFirmware(widget.nodeUuid);
    final events = mappingEventsFor(widget.source, cfg, room: room);
    final eventItems = [
      for (final e in events) (e, inputEventName(e)),
      if (!events.contains(_m.event)) (_m.event, '${inputEventName(_m.event)} (not produced by this set-up)'),
    ];
    final actions = mappingActionsFor(_m.event, room: room);
    final actionItems = [
      for (final a in actions) (a, inputActionName(a)),
      if (!actions.contains(_m.action)) (_m.action, '${inputActionName(_m.action)} (not for this event)'),
    ];
    final roomAction = isRoomAction(_m.action);
    final scenes = sceneChoices(c, current: int.tryParse(_scene.text));
    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            title: Text(
              '${sourceTitle(widget.source, cfg)} - slot ${widget.slot + 1}',
              style: InputDeviceTypography.titleStyle,
            ),
          ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(AppTheme.spaceLG),
            children: [
              LabeledDropdown<int>(
                label: 'When',
                value: _m.event,
                items: eventItems,
                onChanged: (v) => setState(() => _m.event = v),
                helper: _m.event == kInEventShort
                    ? 'Fires at the press when neither long nor double press is mapped on this input'
                    : _m.event == kInEventRfAny
                        ? 'Only when the key has no mapping for its RF on / RF off'
                        : _m.event == kInEventChange
                            ? 'Every flip of the switch - with "room: toggle" a two-way switch'
                            : null,
              ),
              LabeledDropdown<int>(
                label: 'Do',
                value: _m.action,
                items: actionItems,
                onChanged: (v) => setState(() => _m.action = v),
              ),
              // 1.8.0 (L-93.2): the room device the room action switches (the door: its entrance light)
              if (roomAction)
                LabeledDropdown<int>(
                  key: const ValueKey('mapping-room-device'),
                  label: _m.action == kInActionRoomDoor ? 'Entrance light' : 'Device',
                  value: _m.sceneNumber,
                  items: roomDeviceItems(c, widget.nodeUuid,
                      none: _m.action == kInActionRoomDoor, current: _m.sceneNumber),
                  onChanged: (v) => setState(() => _m.sceneNumber = v),
                  helper: _m.action == kInActionRoomDoor
                      ? 'The KTH switches it on and keeps the room alive for the door wait (set in Glide)'
                      : 'Sent to the room: the board with its relay switches it, every board shows it',
                ),
              if (_m.action == kInActionSceneRecall) ...[
                if (scenes.isNotEmpty)
                  LabeledDropdown<int>(
                    label: 'Scene',
                    value: int.tryParse(_scene.text) ?? -1,
                    items: scenes,
                    onChanged: (v) => setState(() => _scene.text = '$v'),
                  ),
                IntField(
                  label: 'Scene number',
                  controller: _scene,
                  min: 1,
                  max: 0xFFFF,
                  helper: scenes.isEmpty ? 'No mesh scene in this app yet - create one on the Scenes page' : '1..65535',
                ),
              ],
              if (!roomAction && _destinations == null)
                const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
              else if (!roomAction)
                LabeledDropdown<int>(
                  label: 'Send to',
                  value: _m.dst,
                  items: _destinations!,
                  onChanged: (v) => setState(() => _m.dst = v),
                  helper: _m.dst == 0 && defaultGroup == null
                      ? 'This input node has no default group yet (menu: Default group and sensors)'
                      : null,
                ),
              if (!roomAction) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Acknowledged'),
                  subtitle: const Text('The node waits for the board\'s answer - for a single board only: to a group '
                      'it reports OK as soon as it is sent. Off: extra copies are sent instead'),
                  value: _m.acknowledged,
                  onChanged: (v) => setState(() => _m.flags = v ? (_m.flags | kInMapFlagAck) : (_m.flags & ~kInMapFlagAck)),
                ),
                if (!_m.acknowledged)
                  LabeledDropdown<int>(
                    label: 'Extra copies',
                    value: _m.repeat,
                    items: [for (var r = 0; r <= kInRepeatMax; r++) (r, '$r')],
                    onChanged: (v) => setState(() => _m.repeat = v),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Transition and delay'),
                  value: _m.withTransition,
                  onChanged: (v) => setState(() => _m.flags = v ? (_m.flags | kInMapFlagOpt) : (_m.flags & ~kInMapFlagOpt)),
                ),
                if (_m.withTransition) ...[
                  LabeledDropdown<int>(
                    label: 'Transition',
                    value: _m.transitionTime,
                    items: transitionChoices(current: _m.transitionTime),
                    onChanged: (v) => setState(() => _m.transitionTime = v),
                  ),
                  IntField(label: 'Delay', controller: _delay, min: 0, max: 255 * kDelayStepMs, suffix: 'ms', helper: '5 ms steps'),
                ],
              ],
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
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _test,
                    icon: const Icon(Icons.play_arrow),
                    label: Text('Test', style: InputDeviceTypography.labelStyle),
                  ),
                ),
                const SizedBox(width: AppTheme.spaceMD),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.dangerRed, side: const BorderSide(color: AppColors.dangerRed)),
                    onPressed: _busy ? null : () => _save(delete: true),
                    icon: const Icon(Icons.delete_outline),
                    label: Text(
                      'Clear slot',
                      style: InputDeviceTypography.labelStyle.copyWith(color: AppColors.dangerRed),
                    ),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
        ),
      ),
    );
  }
}
