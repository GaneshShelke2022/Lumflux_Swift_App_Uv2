// input_settings_sheet.dart - Lumflux Swift 1.2.0: the Input Node's default group and sensor publication
// (Input_Node_Design.md 2.7): the OnOff Client and Scene Client publish to the default group (mappings and
// rules with "send to" = default use it); the boards that should follow it subscribe their OnOff and Scene
// Servers to that group; the 12 Sensor Servers can publish their values to this phone.

import 'package:flutter/material.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show GroupData;
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_service.dart';
import '../../mesh/mesh_requests.dart' show meshHex;
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import 'input_widgets.dart';

/// Opens the settings page of input node [nodeUuid].
Future<void> showInputSettingsSheet(BuildContext context, String nodeUuid) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => InputSettingsScreen(nodeUuid: nodeUuid)));

class InputSettingsScreen extends StatefulWidget {
  const InputSettingsScreen({super.key, required this.nodeUuid});

  final String nodeUuid;

  @override
  State<InputSettingsScreen> createState() => _InputSettingsScreenState();
}

class _InputSettingsScreenState extends State<InputSettingsScreen> {
  List<GroupData> _groups = const [];
  int? _group;
  final Set<String> _boards = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _group = context.read<InputNodeService>().defaultGroupOf(widget.nodeUuid);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadGroups());
  }

  Future<void> _loadGroups() async {
    final groups = await context.read<MeshController>().networkGroups();
    if (mounted) setState(() => _groups = groups);
  }

  Future<void> _newGroup() async {
    final name = await AppTextInputDialog.show(
      context,
      title: 'New group',
      labelText: 'Group name',
      confirmLabel: 'Create',
      titleStyle: InputDeviceTypography.subtitleStyle,
      confirmStyle: InputDeviceTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      cancelStyle: InputDeviceTypography.secondaryStyle,
      theme: InputDeviceTypography.createScopedTheme(context),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final g = await context.read<MeshController>().createGroup(name.trim());
    if (!mounted) return;
    if (g == null) {
      AppToast.show(context, message: 'The group could not be created.', variant: AppToastVariant.error);
      return;
    }
    await _loadGroups();
    setState(() => _group = g.address);
  }

  Future<void> _apply() async {
    final group = _group;
    if (group == null) return;
    final c = context.read<MeshController>();
    final service = context.read<InputNodeService>();
    setState(() => _busy = true);
    try {
      final failed = await runInputTask(context, 'Default group', (status) async {
        status('Input node clients -> ${meshHex(group)}');
        final problems = await service.setDefaultGroup(widget.nodeUuid, group);
        for (final uuid in _boards) {
          status('${c.getNodeDisplayName(uuid)} joins ${meshHex(group)}');
          problems.addAll([for (final p in await c.subscribeNodeToGroup(uuid, group)) '${c.getNodeDisplayName(uuid)}: $p']);
        }
        return problems;
      });
      if (mounted) showProblems(context, 'Default group', failed, okText: 'The input node now sends to ${meshHex(group)}.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sensorPublication(bool on) async {
    final service = context.read<InputNodeService>();
    setState(() => _busy = true);
    try {
      final failed = await runInputTask(
          context, 'Sensor publication', (_) => service.setSensorPublication(widget.nodeUuid, on));
      if (mounted) {
        showProblems(context, 'Sensor publication', failed,
            okText: on ? 'The sensors now report to this phone.' : 'The sensors stopped publishing.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final service = context.watch<InputNodeService>();
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    final current = service.defaultGroupOf(widget.nodeUuid);
    final boards = [
      for (final n in c.provisionedNodes)
        if (!c.isInputNode(n.uuid)) n.uuid,
    ];
    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            title: Text(
              'Default group and sensors',
              style: InputDeviceTypography.titleStyle,
            ),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(AppTheme.spaceLG),
              children: [
                Text(
                  'Mappings and rules whose destination is "default group" go to the group the input node\'s OnOff and '
                  'Scene Clients publish to. Boards receive them once they subscribe to that group.',
                  style: InputDeviceTypography.captionStyle.copyWith(
                    fontSize: 18,
                    color: InputDeviceTypography.secondaryColor,
                  ),
                ),
                const SizedBox(height: AppTheme.spaceLG),
                LabeledDropdown<int>(
                  label: 'Default group',
                  value: _group ?? -1,
                  items: [for (final g in _groups) (g.address, '${g.name} (${meshHex(g.address)})')],
                  onChanged: (v) => setState(() => _group = v),
                  helper: current == null ? 'none set yet' : 'now ${meshHex(current)}',
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _newGroup,
                    icon: const Icon(Icons.add),
                    label: Text('New group', style: InputDeviceTypography.labelStyle),
                  ),
                ),
                const InputSectionTitle('Boards that follow this group'),
                if (boards.isEmpty)
                  Text(
                    'No other boards in this network.',
                    style: InputDeviceTypography.captionStyle.copyWith(
                      color: InputDeviceTypography.secondaryColor,
                    ),
                  ),
                for (final uuid in boards)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _boards.contains(uuid),
                    title: Text(
                      c.getNodeDisplayName(uuid),
                      style: InputDeviceTypography.bodyStyle,
                    ),
                    subtitle: Text(
                      'subscribe its switches and scene server',
                      style: InputDeviceTypography.captionStyle.copyWith(
                        color: InputDeviceTypography.secondaryColor,
                      ),
                    ),
                    onChanged: (v) => setState(() => v == true ? _boards.add(uuid) : _boards.remove(uuid)),
                  ),
                const SizedBox(height: AppTheme.spaceMD),
                ElevatedButton(
                  onPressed: linkUp && !_busy && _group != null ? _apply : null,
                  child: Text('Apply',
                      style: inputControlStyle(InputDeviceTypography.labelStyle, InputDeviceTypography.labelStyle.color!,
                          linkUp && !_busy && _group != null)),
                ),
                const InputSectionTitle('Sensor values'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Sensors publish to this phone',
                    style: InputDeviceTypography.bodyStyle,
                  ),
                  subtitle: Text(
                    'Sensor Status of every channel (when its "publish" option is on) reaches this phone '
                    'without asking. Only one phone can receive them.',
                    style: InputDeviceTypography.captionStyle.copyWith(
                      color: InputDeviceTypography.secondaryColor,
                    ),
                  ),
                  value: service.sensorPublicationOn(widget.nodeUuid),
                  onChanged: linkUp && !_busy ? _sensorPublication : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
