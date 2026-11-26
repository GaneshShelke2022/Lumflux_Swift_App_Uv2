// input_widgets.dart - Lumflux Swift 1.2.0: pieces shared by the TRF-02 Input Node screens (cards, number
// fields, the progress dialog, value texts, destination / scene pickers).
// 1.6.0 (ADIO_V020_design.md section 3): a binary input's state in words for the tiles (channelView: Detected / Clear,
// Active / Inactive, Pressed / Released, open / closed) shown as a pill.
// 1.8.0 (GWE_V093_design.md L-93.2): [roomDeviceItems] - the room-device picker of the room actions (the lamps, fans
// and dimmers of the AD IO's room, by their V3 param word).
// 1.8.0 review fixes: a TEST's toast ([inputTestOutcome]) names a room action's device (L180-3) and says why it was not
// sent (X7: "skipped - the room is vacant ...", "not sent - the module is not in a room (room link)"); [runInputTests]
// runs several TESTs into one toast (L180-9: a balcony door's ON edge and the rules of its other lights).
// 1.10.0 (31-Oct-2026, review F-3): a TEST's toast shows up to 4 lines (a line per event, at most 6) - AppToast cut it
// at 2.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show GroupData;
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../mesh/input_node_requests.dart';
import '../../mesh/input_node_service.dart';
import '../../mesh/mesh_requests.dart' show meshHex;
import '../../mesh/scene_codec.dart';
import '../../mesh/sensor_data.dart';
import '../../models/mesh_scene_model.dart';
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';

/// The app's card look (white, rounded, thin border).
class InputCard extends StatelessWidget {
  const InputCard({super.key, required this.child, this.padding = const EdgeInsets.all(AppTheme.spaceLG), this.onTap});

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
        color: AppColors.pureWhite,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFEFE8DE), width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

/// A section title.
class InputSectionTitle extends StatelessWidget {
  const InputSectionTitle(this.text, {super.key, this.trailing, this.style});

  final String text;
  final Widget? trailing;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppTheme.spaceLG, bottom: AppTheme.spaceSM),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: style ?? InputDeviceTypography.subtitleStyle,
              ),
            ),
            ?trailing,
          ],
        ),
      );
}

/// 1.7.0: the text style of a control's label in its enabled colour, or greyed while the control is disabled (V2's
/// explicit colours made disabled menu items and buttons look active).
TextStyle inputControlStyle(TextStyle base, Color color, bool enabled) =>
    base.copyWith(color: enabled ? color : AppColors.mediumGray.withValues(alpha: 0.6));

/// A small coloured label.
class InputTag extends StatelessWidget {
  const InputTag(this.text, {super.key, this.color = AppColors.mediumGray, this.background, this.style});

  final String text;
  final Color color;
  final Color? background;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: background ?? color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: style ??
              TextStyle(
                fontFamily: InputDeviceTypography.fontFamily,
                fontFamilyFallback: InputDeviceTypography.fontFamilyFallback,
                fontSize: 16,
                fontWeight: FontWeight.w400,
                color: color,
              ),
        ),
      );
}

/// "just now", "12 s ago", "3 min ago", "2 h ago".
String agoText(DateTime? at, {DateTime? now}) {
  if (at == null) return '';
  final d = (now ?? DateTime.now()).difference(at);
  if (d.inSeconds < 3) return 'just now';
  if (d.inSeconds < 60) return '${d.inSeconds} s ago';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 48) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

/// "17-Oct 14:05:09".
String timeText(DateTime t) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}-${months[t.month - 1]} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// "3 d 04:05:06" for a node uptime in seconds.
String uptimeText(int seconds) {
  final d = seconds ~/ 86400;
  final h = (seconds % 86400) ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d > 0 ? '$d d ' : ''}${two(h)}:${two(m)}:${two(s)}';
}

/// What a channel tile shows: the value text, its colour and an icon. 1.6.0: [pill] - a binary state (Detected /
/// Clear, Active / Inactive ...) the tile shows as the device tiles' ON / OFF pill.
class ChannelView {
  const ChannelView(this.text, this.color, this.icon, {this.active = false, this.pill = false});
  final String text;
  final Color color;
  final IconData icon;
  final bool active;
  final bool pill;
}

IconData channelIcon(InputChannelConfig? cfg, {bool rf = false}) {
  if (rf) return Icons.settings_remote_outlined;
  if (cfg == null) return Icons.sensors_outlined;
  if (cfg.isDisabled) return Icons.block_outlined;
  if (cfg.isDigital) return cfg.switchType == kInSwitchLatching ? Icons.toggle_on_outlined : Icons.radio_button_checked;
  switch (cfg.sensorType) {
    case kInSensorDoor:
      return Icons.sensor_door_outlined;
    case kInSensorTemperature:
      return Icons.thermostat_outlined;
    case kInSensorPir:
      return Icons.directions_walk;
    case kInSensorLight:
      return Icons.light_mode_outlined;
    case kInSensorVoltage:
      return Icons.bolt_outlined;
    case kInSensorCurrent:
      return Icons.electrical_services_outlined;
    default:
      return Icons.show_chart;
  }
}

/// The live value of channel [index] as its tile shows it (STATE_STATUS first, else a Sensor Status).
/// 1.6.0 (ADIO_V020_design.md section 3): a binary input shows its state in words - [presence] (the channel holds the
/// presence recipe, C-IO.3) and a PIR sensor "Detected" / "Clear", a door "open" / "closed", a latching input
/// "Active" / "Inactive", a push button "Pressed" / "Released" (1.5.0: "ON" / "OFF", "motion" / "no motion").
ChannelView channelView(int index, InputChannelConfig? cfg, InputSourceLive live, {bool presence = false}) {
  final icon = presence ? Icons.directions_walk : channelIcon(cfg, rf: isRfSource(index));
  if (isRfSource(index)) {
    final e = live.lastEvent;
    if (e == null) return ChannelView('no key press yet', AppColors.mediumGray, icon);
    final on = e.event == kInEventRfOn;
    final off = e.event == kInEventRfOff;
    return ChannelView(on ? 'ON' : (off ? 'OFF' : inputEventName(e.event)), AppColors.deepCharcoal, icon, active: on);
  }
  if (cfg != null && cfg.isDisabled) return ChannelView('disabled', AppColors.mediumGray, icon);
  final s = live.state;
  if (s == null) {
    final sensor = live.sensor;
    if (sensor != null && sensor.known) return ChannelView(sensor.text, AppColors.deepCharcoal, icon);
    return ChannelView('-', AppColors.mediumGray, icon);
  }
  if (s.linkDown) return ChannelView('link down', AppColors.dangerRed, Icons.link_off);
  if (!s.valid) return ChannelView('no value yet', AppColors.mediumGray, icon);
  if (cfg == null) return ChannelView(formatSensorNumber(s.value), AppColors.deepCharcoal, icon, active: s.active);
  if (cfg.isBinary) {
    final String text;
    if (presence || (cfg.isBinarySensor && cfg.sensorType == kInSensorPir)) {
      text = s.active ? 'Detected' : 'Clear';
    } else if (cfg.isBinarySensor) {
      text = s.active ? 'open' : 'closed';
    } else if (cfg.switchType == kInSwitchLatching) {
      text = s.active ? 'Active' : 'Inactive';
    } else {
      text = s.active ? 'Pressed' : 'Released';
    }
    return ChannelView(text, s.active ? AppColors.actionOrange : AppColors.deepCharcoal, icon,
        active: s.active, pill: true);
  }
  final unit = cfg.unit.isEmpty ? '' : ' ${cfg.unit}';
  return ChannelView('${formatSensorNumber(s.value)}$unit', AppColors.deepCharcoal, icon);
}

/// 1.6.0 (C-IO.3): a rule of a 0/1 input in words - "is active" (EQUAL 1), "is inactive" (EQUAL 0), "inactive for
/// 5 min" (BELOW_FOR 0.5 for t2 seconds); null for any other rule (shown with its numbers).
String? binaryRuleText(InputRule r) {
  if (r.condition == kInCondEqual && r.hysteresis < 0.5) {
    if (r.t1 == 1) return 'is active';
    if (r.t1 == 0) return 'is inactive';
  }
  if (r.condition == kInCondBelowFor && r.t1 > 0 && r.t1 <= 1 && r.t2 >= 1) {
    return 'inactive for ${presenceDelayText(r.t2.round())}';
  }
  return null;
}

/// The name of a source: the configured name, else "Input 3" / "RF 2".
String sourceTitle(int index, InputChannelConfig? cfg) =>
    (cfg != null && cfg.name.trim().isNotEmpty) ? cfg.name.trim() : inputSourceName(index);

/// The toast of a SET with read-back.
void showSetResult(BuildContext context, InputSetResult<Object> result, {String what = 'Saved'}) {
  AppToast.show(
    context,
    title: result.ok ? what : null,
    message: result.ok ? 'The node confirmed the new values.' : 'The node: ${result.text}.',
    variant: result.ok ? AppToastVariant.success : (result.answered ? AppToastVariant.warning : AppToastVariant.error),
  );
}

/// What a TEST ended with ([status] and its EVENT_NOTIFY [notify]), as its toast says it: (title, message, variant).
/// 1.8.0 review fixes: a room action names its device ([roomTarget], L180-3) and says why it was not sent (X7: the
/// vacancy gate, no room group - [roomActionResultText], a warning).
(String?, String, AppToastVariant) inputTestOutcome(InputTestStatus? status, InputEventNotify? notify,
    {String Function(int action, int param)? roomTarget}) {
  if (status == null) return (null, 'No answer to the test.', AppToastVariant.error);
  if (!status.accepted) {
    return (
      null,
      status.status == kInStatusBadParam
          ? 'Not an event this input can produce in its present set-up.'
          : 'Refused: ${inputStatusText(status.status)}.',
      AppToastVariant.warning
    );
  }
  if (notify == null) {
    return (
      null,
      // 1.10.0 (recheck RC-2): shortened to fit the TEST toast's 4 lines at 320 dp and text scale 1.2
      'Test accepted; its report did not reach this phone - see the event log.',
      AppToastVariant.warning
    );
  }
  final title = 'Test: ${inputEventName(notify.event)}';
  if (notify.action == kInActionNone) return (title, 'No action is mapped to this event.', AppToastVariant.success);
  final action = notify.action;
  if (isRoomAction(action)) {
    final target = roomTarget?.call(action, notify.scene) ?? roomActionTargetText(action, notify.scene);
    final why = roomActionResultText(action, notify.result);
    return (
      title,
      '${inputActionName(action)} $target: ${why ?? inputResultText(notify.result)}.',
      why == null && (notify.result == kInResultOk || notify.result == kInResultNoAction)
          ? AppToastVariant.success
          : AppToastVariant.warning
    );
  }
  final ok = notify.result == kInResultOk || notify.result == kInResultNoAction;
  return (
    title,
    '${inputActionName(action)}${action == kInActionSceneRecall ? ' ${meshHex(notify.scene)}' : ''}: '
        '${inputResultText(notify.result)}.',
    ok ? AppToastVariant.success : AppToastVariant.warning
  );
}

/// Review fix L180-3: the room-device names of input node [uuid]'s room ([roomActionTargetText] with the picker's names).
String Function(int action, int param) roomTargetNamer(MeshController c, String uuid) {
  Map<int, String>? names;
  return (action, param) {
    final known = names ??= {for (final (p, name) in c.roomDeviceChoices(uuid)) p: name};
    return roomActionTargetText(action, param, name: known[param]);
  };
}

/// TEST of ([source], [event]) on input node [uuid]: the node runs the SAVED mapping as if the event
/// happened and reports the outcome in one EVENT_NOTIFY (contract change 17-Oct-2026); the toast shows it.
Future<void> runInputTest(BuildContext context, String uuid, int source, int event) =>
    runInputTests(context, uuid, source, [event]);

/// Review fix L180-9: the TESTs of [events] on ([source]) of input node [uuid], one after the other (a balcony door's ON
/// edge and the rules that switch its other lights), in ONE toast - titled [title] when given, a line per event.
Future<void> runInputTests(BuildContext context, String uuid, int source, List<int> events, {String? title}) async {
  final service = context.read<InputNodeService>();
  final namer = roomTargetNamer(context.read<MeshController>(), uuid);
  AppToast.show(context,
      message: events.length == 1 ? 'Testing "${inputEventName(events.first)}"...' : 'Testing ${events.length} events...',
      variant: AppToastVariant.info);
  final outcomes = <(String?, String, AppToastVariant)>[];
  for (final event in events) {
    final (status, notify) = await service.testAndReport(uuid, source, event);
    if (!context.mounted) return;
    outcomes.add(inputTestOutcome(status, notify, roomTarget: namer));
  }
  // 1.10.0 (review F-3, D12 GP-8): the result is not cut at the toast's 2 lines ("Test accepted; its report did not
  // reach ..." needs 4 on a small phone; a balcony door's lights a line each)
  if (outcomes.length == 1) {
    final (t, message, variant) = outcomes.single;
    AppToast.show(context, title: title ?? t, message: message, variant: variant, messageMaxLines: kTestToastMaxLines);
    return;
  }
  // the worst variant of the lines (error > warning > success)
  final variant = outcomes.any((o) => o.$3 == AppToastVariant.error)
      ? AppToastVariant.error
      : (outcomes.any((o) => o.$3 == AppToastVariant.warning) ? AppToastVariant.warning : AppToastVariant.success);
  AppToast.show(context,
      title: title,
      message: [for (final o in outcomes) o.$2].join('\n'),
      variant: variant,
      duration: const Duration(seconds: 6),
      messageMaxLines: outcomes.length.clamp(kTestToastMaxLines, 6));
}

/// 1.10.0 (review F-3): the lines a TEST's toast may use (AppToast's own default is Keetronics' 2).
const int kTestToastMaxLines = 4;

void showProblems(BuildContext context, String title, List<String> problems, {String okText = 'Done.'}) {
  AppToast.show(
    context,
    title: title,
    message: problems.isEmpty
        ? okText
        : '${problems.take(3).join('; ')}${problems.length > 3 ? ' and ${problems.length - 3} more' : ''}',
    variant: problems.isEmpty ? AppToastVariant.success : AppToastVariant.warning,
    duration: Duration(seconds: problems.isEmpty ? 3 : 6),
  );
}

/// Runs [work] behind a modal dialog; [work] may update the status line.
Future<T> runInputTask<T>(BuildContext context, String title,
    Future<T> Function(void Function(String status) setStatus) work) async {
  final status = ValueNotifier<String>('Please wait...');
  final navigator = Navigator.of(context, rootNavigator: true);
  var open = true;
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: AppColors.pureWhite,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title, style: InputDeviceTypography.subtitleStyle),
        content: Row(
          children: [
            const SizedBox(
                width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.actionOrange)),
            const SizedBox(width: 16),
            Expanded(
              child: ValueListenableBuilder<String>(
                valueListenable: status,
                builder: (_, s, _) => Text(s, style: InputDeviceTypography.bodyStyle),
              ),
            ),
          ],
        ),
      ),
    ),
  ).then((_) => open = false));
  try {
    return await work((s) => status.value = s);
  } finally {
    if (open) navigator.pop();
    status.dispose();
  }
}

/// A labelled integer field with a range check.
class IntField extends StatelessWidget {
  const IntField({
    super.key,
    required this.label,
    required this.controller,
    required this.min,
    required this.max,
    this.suffix,
    this.helper,
    this.enabled = true,
  });

  final String label;
  final TextEditingController controller;
  final int min;
  final int max;
  final String? suffix;
  final String? helper;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.spaceMD),
        child: TextFormField(
          controller: controller,
          enabled: enabled,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: label,
            suffixText: suffix,
            helperText: helper ?? '$min..$max',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          validator: (v) {
            final n = int.tryParse(v ?? '');
            if (n == null) return 'a whole number';
            if (n < min || n > max) return 'must be $min..$max';
            return null;
          },
        ),
      );
}

/// A labelled number field (float32 on the node).
class NumberField extends StatelessWidget {
  const NumberField({
    super.key,
    required this.label,
    required this.controller,
    this.min,
    this.max,
    this.suffix,
    this.helper,
    this.enabled = true,
  });

  final String label;
  final TextEditingController controller;
  final double? min;
  final double? max;
  final String? suffix;
  final String? helper;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.spaceMD),
        child: TextFormField(
          controller: controller,
          enabled: enabled,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: InputDecoration(
            labelText: label,
            suffixText: suffix,
            helperText: helper,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          validator: (v) {
            final n = double.tryParse((v ?? '').replaceAll(',', '.'));
            if (n == null || !n.isFinite) return 'a number';
            if (min != null && n < min!) return 'at least ${formatSensorNumber(min!)}';
            if (max != null && n > max!) return 'at most ${formatSensorNumber(max!)}';
            return null;
          },
        ),
      );
}

double parseNumber(String text) => double.tryParse(text.replaceAll(',', '.')) ?? 0;

/// A dropdown with a label.
class LabeledDropdown<T> extends StatelessWidget {
  const LabeledDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.helper,
  });

  final String label;
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final known = items.any((i) => i.$1 == value);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spaceMD),
      child: DropdownButtonFormField<T>(
        // keyed by the value: a value changed by the screen (defaults, another choice) is shown at once
        key: ValueKey<Object?>(known ? value : null),
        initialValue: known ? value : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, helperText: helper, border: const OutlineInputBorder(), isDense: true),
        items: [for (final (v, text) in items) DropdownMenuItem<T>(value: v, child: Text(text))],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Destination and scene choices (mapping and rule editors)
// ---------------------------------------------------------------------------------------------

/// The destinations an action can go to: 0 = the node's default group (client publication), the network's
/// groups, every switchable element of the boards.
Future<List<(int, String)>> destinationChoices(MeshController c, {int? current}) async {
  final groups = await c.networkGroups();
  final out = <(int, String)>[(0, 'Default group of this input node')];
  for (final GroupData g in groups) {
    out.add((g.address, 'Group ${g.name} (${meshHex(g.address)})'));
  }
  for (final lamp in c.lamps) {
    if (!lamp.hasOnOff) continue;
    out.add((lamp.elementAddress, '${c.getNodeDisplayName(lamp.nodeUuid)} - ${lamp.label} (${meshHex(lamp.elementAddress)})'));
  }
  for (final node in c.provisionedNodes) {
    if (c.isInputNode(node.uuid)) continue;
    final unicast = c.knownUnicastOf(node.uuid);
    if (unicast == null || out.any((o) => o.$1 == unicast)) continue;
    out.add((unicast, '${c.getNodeDisplayName(node.uuid)} (${meshHex(unicast)})'));
  }
  if (current != null && !out.any((o) => o.$1 == current)) out.add((current, 'Address ${meshHex(current)}'));
  return out;
}

/// 1.8.0 (L-93.2): the room devices the room actions of AD IO Module [nodeUuid] may name (MeshController
/// .roomDeviceChoices: lamp 0x00nn, fan 0x51nn, dimmer 0x61nn of its room) - [none]: first "No light" (0, the door
/// without an entrance light); a [current] value no board shows any more is kept, named by its param word.
List<(int, String)> roomDeviceItems(MeshController c, String nodeUuid, {bool none = false, int? current}) {
  final items = [
    if (none) (0, 'No light'),
    ...c.roomDeviceChoices(nodeUuid),
  ];
  if (current != null && current != 0 && !items.any((i) => i.$1 == current)) {
    items.add((current, '${roomParamText(current)} - not on a board of this room'));
  }
  return items;
}

/// The scene numbers to choose from: the mesh scenes of this network (+ [current] if unknown).
List<(int, String)> sceneChoices(MeshController c, {int? current}) {
  final scenes = c.meshScenes.scenesOf(c.networkId);
  final out = <(int, String)>[for (final MeshSceneModel s in scenes) (s.number, '${s.name} (${s.numberText})')];
  if (current != null && current != 0 && !out.any((o) => o.$1 == current)) {
    out.add((current, 'Scene ${meshHex(current)} (not in this app)'));
  }
  return out;
}

/// Transition time choices: Generic Default Transition Time bytes (steps | resolution << 6): instant,
/// 200 ms, 500 ms, 1 s, 2 s, 5 s, 10 s, 30 s, 1 min, 5 min. [current] is added when it is another value.
List<(int, String)> transitionChoices({int? current}) {
  const bytes = [0x00, 0x02, 0x05, 0x0A, 0x14, 0x45, 0x4A, 0x5E, 0x86, 0x9E];
  final out = [for (final b in bytes) (b, transitionText(b))];
  if (current != null && !bytes.contains(current)) out.add((current, transitionText(current)));
  return out;
}
