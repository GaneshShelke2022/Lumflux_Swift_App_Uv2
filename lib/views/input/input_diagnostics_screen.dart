// input_diagnostics_screen.dart - Lumflux Swift 1.2.0: diagnostics of an Input Node - INFO_STATUS
// (protocol, table sizes, firmware), DIAG_STATUS (uptime, counters, last event, Holtek link and radio),
// the configuration this phone made (binds, publications), the sensors (Sensor Get, Descriptor Get and
// Cadence Get per channel).
// 1.6.0 (ADIO_V020_design.md): the product (AD IO Module / Input module, C-IO.1); DIAG radio 0xFE reads "No radio
// (inputs only)", not a fault (C-IO.6); an AD IO Module's card "Factory reset without the app" (C-IO.5).

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/input_node_contract.dart';
import '../../mesh/input_node_service.dart';
import '../../mesh/mesh_requests.dart' show meshHex;
import '../../mesh/node_config_store.dart' show PublicationRecord;
import '../../mesh/sensor_data.dart';
import '../../theme/app_theme.dart';
import '../../theme/input_device_styles.dart';
import '../../widgets/app_toast.dart';
import 'input_widgets.dart';

class InputDiagnosticsScreen extends StatefulWidget {
  const InputDiagnosticsScreen({super.key, required this.nodeUuid});

  final String nodeUuid;

  @override
  State<InputDiagnosticsScreen> createState() => _InputDiagnosticsScreenState();
}

class _InputDiagnosticsScreenState extends State<InputDiagnosticsScreen> {
  bool _busy = false;
  final Map<int, String> _sensorLines = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (context.read<MeshController>().proxyState != ProxyConnectionState.connected) return;
    setState(() => _busy = true);
    final service = context.read<InputNodeService>();
    try {
      final info = await service.readInfo(widget.nodeUuid);
      final diag = await service.readDiag(widget.nodeUuid);
      if (mounted && info == null && diag == null) {
        AppToast.show(context, message: 'No answer from the input node.', variant: AppToastVariant.warning);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _readSensor(int ch) async {
    final service = context.read<InputNodeService>();
    final cfg = service.stateOf(widget.nodeUuid)?.configOf(ch);
    setState(() => _sensorLines[ch] = 'reading...');
    final reading = await service.readSensor(widget.nodeUuid, ch);
    final descriptor = await service.readDescriptor(widget.nodeUuid, ch);
    final property = reading?.propertyId ?? (cfg == null ? null : sensorPropertyForChannel(cfg));
    final cadence = property == null || sensorValueSize(property) == 0
        ? null
        : await service.readCadence(widget.nodeUuid, ch, property);
    if (!mounted) return;
    setState(() {
      _sensorLines[ch] = [
        reading == null ? 'no Sensor Status' : '${sensorPropertyName(reading.propertyId)} = ${reading.text}',
        if (descriptor != null)
          descriptor.notFound != null
              ? 'descriptor: property ${meshHex(descriptor.notFound!)} not found'
              : 'descriptor: ${descriptor.descriptors.map((d) => meshHex(d.propertyId)).join(', ')}',
        if (cadence != null)
          cadence.cadence == null ? 'no cadence for this property' : cadence.cadence.toString(),
      ].join('\n');
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final service = context.watch<InputNodeService>();
    final state = service.stateOf(widget.nodeUuid);
    final record = c.configRecordOf(widget.nodeUuid);
    final info = state?.info;
    final diag = state?.diag;
    final linkUp = c.proxyState == ProxyConnectionState.connected;
    final adio = service.isAdio(widget.nodeUuid, name: c.getNodeDisplayName(widget.nodeUuid));

    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 150,
              child: Text(
                k,
                style: InputDeviceTypography.captionStyle.copyWith(
                  fontSize: 20,
                  color: InputDeviceTypography.secondaryColor,
                ),
              ),
            ),
            Expanded(
              child: Text(
                v,
                style: InputDeviceTypography.bodyStyle.copyWith(
                  fontSize: 20,
                  color: InputDeviceTypography.textColor,
                ),
              ),
            ),
          ]),
        );

    return Theme(
      data: InputDeviceTypography.createScopedTheme(context),
      child: InputDeviceTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            title: Text(
              'Input node diagnostics',
              style: InputDeviceTypography.titleStyle,
            ),
            actions: [
              IconButton(
                onPressed: linkUp && !_busy ? _refresh : null,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(AppTheme.spaceLG),
              children: [
                const InputSectionTitle('Node'),
                InputCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    row('Product', adio ? kAdioProductName : kInputModuleProductName),
                    row('Address', state == null ? '-' : meshHex(state.unicast)),
                    if (info != null) ...[
                      row('Firmware', info.firmwareVersion),
                      row('Protocol', '${info.protocol}${info.matchesApp ? '' : ' (this app expects 1)'}'),
                      row('Channels', '${info.holtekChannels} Holtek + ${info.espChannels} ESP, ${info.rfSources} RF keys'),
                      row('Tables', '${info.mapsPerSource} mappings per input, ${info.rulesPerChannel} rules per channel, '
                          'log of ${info.logEntries}'),
                    ] else
                      row('INFO', 'not received'),
                    if (state != null) row('Events missed', '${state.lostNotifications} (since the app started)'),
                    if (state?.tablesReadAt != null) row('Tables read', timeText(state!.tablesReadAt!)),
                  ]),
                ),
                const InputSectionTitle('Diagnostics (DIAG)'),
                InputCard(
                  child: diag == null
                      ? Text(
                          'Not received.',
                          style: InputDeviceTypography.captionStyle.copyWith(
                            color: InputDeviceTypography.secondaryColor,
                          ),
                        )
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          row('Firmware / protocol', '${diag.firmwareVersion} / ${diag.protocol}'),
                          row('Uptime', uptimeText(diag.uptimeS)),
                          row('Events / actions', '${diag.events} / ${diag.actions}'),
                          row('Send errors', '${diag.sendErrors}'),
                          row('Last event', '${inputSourceName(diag.lastSource)} ${inputEventName(diag.lastEvent)} - '
                              '${inputResultText(diag.lastResult)}'),
                          row('Holtek link', '${diag.linkUp ? 'up' : 'down'}, firmware ${diag.holtekVersion}'),
                          row('Link frames / errors', '${diag.linkFrames} / ${diag.linkErrors}'),
                          // 0 = OK, 1.6.0: 0xFE = no radio built in (C-IO.6), anything else = the RX-TX radio fault
                          // code of the last 0xA0 frame (2.8)
                          row('Radio', diag.radioText),
                        ]),
                ),
                // 1.6.0 (C-IO.5): where the user looks for it
                if (adio) ...[
                  const InputSectionTitle('Factory reset without the app'),
                  InputCard(
                    key: const ValueKey('input-powercycle-help'),
                    child: Text(
                      '$kAdioPowerCycleResetText\n\nIts status LED then blinks fast (waiting to be added). Use it when '
                      'the module belongs to a network you cannot reach any more.',
                      style: InputDeviceTypography.bodyStyle.copyWith(color: InputDeviceTypography.textColor),
                    ),
                  ),
                ],
                const InputSectionTitle('Configuration by this phone'),
                InputCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    row('Complete', '${record?.configComplete ?? false}'),
                    row('Bound models', '${record?.binds.values.where((b) => b.bound).length ?? 0} of ${record?.binds.length ?? 0}'),
                    for (final MapEntry<String, PublicationRecord> e in record?.publications.entries ?? const [])
                      row('Publishes ${e.key}', meshHex(e.value.publishAddress)),
                    row('Default group', service.defaultGroupOf(widget.nodeUuid) == null
                        ? 'none'
                        : meshHex(service.defaultGroupOf(widget.nodeUuid)!)),
                    row('Sensor publication', service.sensorPublicationOn(widget.nodeUuid) ? 'to this phone' : 'off'),
                  ]),
                ),
                const InputSectionTitle('Sensors'),
                for (var ch = 0; ch < kInputChannels; ch++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: InputCard(
                      padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceMD, vertical: AppTheme.spaceSM),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              '${sourceTitle(ch, state?.configOf(ch))} - element ${state == null ? '-' : meshHex(state.elementOf(ch))}',
                              style: InputDeviceTypography.bodyStyle.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                color: InputDeviceTypography.textColor,
                              ),
                            ),
                            if (_sensorLines[ch] != null)
                              Text(
                                _sensorLines[ch]!,
                                style: InputDeviceTypography.captionStyle.copyWith(
                                  color: InputDeviceTypography.secondaryColor,
                                ),
                              ),
                          ]),
                        ),
                        IconButton(onPressed: linkUp ? () => _readSensor(ch) : null, icon: const Icon(Icons.sensors)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
