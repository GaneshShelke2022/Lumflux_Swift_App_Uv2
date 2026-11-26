// input_log_screen.dart - Lumflux Swift 1.2.0: the event log of an Input Node - the node's last 50 events
// (LOG_GET pages, index 0 = newest; wall-clock time = read time minus the entry's age, plus the node's
// uptime at the event) and the notifications this phone received live since the app started.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../mesh/input_node_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import 'input_widgets.dart';

class InputLogScreen extends StatefulWidget {
  const InputLogScreen({super.key, required this.nodeUuid});

  final String nodeUuid;

  @override
  State<InputLogScreen> createState() => _InputLogScreenState();
}

class _InputLogScreenState extends State<InputLogScreen> {
  List<InputEventRecord>? _log;
  DateTime? _readAt;
  bool _reading = false;
  String _progress = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  Future<void> _read() async {
    final c = context.read<MeshController>();
    if (c.proxyState != ProxyConnectionState.connected) return;
    setState(() {
      _reading = true;
      _progress = '';
    });
    try {
      final log = await context.read<InputNodeService>().readLog(widget.nodeUuid,
          progress: (done, total) => mounted ? setState(() => _progress = '$done of $total') : null);
      if (!mounted) return;
      if (log == null) {
        AppToast.show(context, message: 'The input node did not send its log.', variant: AppToastVariant.warning);
      } else {
        setState(() {
          _log = log;
          _readAt = DateTime.now();
        });
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<InputNodeService>();
    final state = service.stateOf(widget.nodeUuid);
    final live = state == null ? const <InputEventRecord>[] : state.events.reversed.toList();
    final names = <int, String>{
      for (var s = 0; s < kInputSources; s++) s: sourceTitle(s, state?.configOf(s)),
    };
    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            title: Text(
              'Event log',
              style: InputDeviceTypography.titleStyle,
            ),
            actions: [
              IconButton(
                onPressed: _reading ? null : _read,
                icon: _reading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(AppTheme.spaceLG),
              children: [
                InputSectionTitle('Received live (${live.length})',
                    trailing: state != null && state.lostNotifications > 0
                        ? InputTag('${state.lostNotifications} missed', color: AppColors.warningOrange)
                        : null),
                if (live.isEmpty)
                  Text(
                    'No notification since the app started. The node notifies this phone once it is set up '
                    '(its vendor model publishes to this phone).',
                    style: InputDeviceTypography.captionStyle.copyWith(color: InputDeviceTypography.secondaryColor),
                  ),
                for (final e in live) _EventRow(record: e, names: names),
                InputSectionTitle(
                    'Stored on the node${_log == null ? '' : ' (${_log!.length})'}${_readAt == null ? '' : ' - read ${agoText(_readAt)}'}'),
                if (_reading)
                  Text(
                    'Reading... $_progress',
                    style: InputDeviceTypography.captionStyle.copyWith(color: InputDeviceTypography.secondaryColor),
                  ),
                if (_log != null && _log!.isEmpty)
                  Text(
                    'The log is empty.',
                    style: InputDeviceTypography.captionStyle.copyWith(color: InputDeviceTypography.secondaryColor),
                  ),
                for (final e in _log ?? const <InputEventRecord>[]) _EventRow(record: e, names: names),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.record, required this.names});

  final InputEventRecord record;
  final Map<int, String> names;

  @override
  Widget build(BuildContext context) {
    final bad = record.result != kInResultOk && record.result != kInResultNoAction && record.result != kInResultSimulated;
    final source = names[record.source] ?? inputSourceName(record.source);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InputCard(
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceMD, vertical: AppTheme.spaceSM),
        child: Row(children: [
          Icon(isRuleEvent(record.event) ? Icons.rule : Icons.bolt,
              size: 18, color: bad ? AppColors.dangerRed : AppColors.actionOrange),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                '$source: ${inputEventName(record.event)}',
                style: InputDeviceTypography.bodyStyle.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w400,
                  color: InputDeviceTypography.textColor,
                ),
              ),
              Text(
                [
                  if (record.action != kInActionNone) inputActionName(record.action, rule: isRuleEvent(record.event)),
                  if (record.action == kInActionSceneRecall) 'scene 0x${record.scene.toRadixString(16).padLeft(4, '0')}',
                  inputResultText(record.result),
                ].join(' - '),
                style: InputDeviceTypography.captionStyle.copyWith(
                  color: bad ? AppColors.dangerRed : InputDeviceTypography.secondaryColor,
                ),
              ),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
              timeText(record.at),
              style: InputDeviceTypography.captionStyle.copyWith(
                fontSize: 18,
                color: InputDeviceTypography.secondaryColor,
              ),
            ),
            if (record.uptimeS != null)
              Text(
                'uptime ${uptimeText(record.uptimeS! < 0 ? 0 : record.uptimeS!)}',
                style: InputDeviceTypography.captionStyle.copyWith(
                  fontSize: 20,
                  color: InputDeviceTypography.secondaryColor,
                ),
              ),
            if (record.seq != null)
              Text(
                '#${record.seq}',
                style: InputDeviceTypography.captionStyle.copyWith(
                  fontSize: 20,
                  color: InputDeviceTypography.secondaryColor,
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}
