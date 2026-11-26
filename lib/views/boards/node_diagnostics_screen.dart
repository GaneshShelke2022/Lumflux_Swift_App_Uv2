// node_diagnostics_screen.dart - Lumflux Swift 1.1.0 (V0.6.0): what this phone knows about one board,
// for the bench (TEST_SHEET part D: D2 binds / publications / MAP, D3 command latencies):
//   - health, reachability, the last configuration run;
//   - the composition (CID/PID/VID, layout hash) and the MAP header (firmware, state, hashes, CRC);
//   - every bind and publication with its status code;
//   - command statistics (answered, not applied, no answer, median / max latency);
//   - the proxy link.
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-3, L-6): each publication's Publish Retransmit count
// ("retransmit count 0", "retransmit count 1 (before 1.9.0)"), and how often a key-only device of the board was out of
// step with its relay board.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/kipl_crc32.dart';
import '../../mesh/kipl_device_map.dart';
import '../../mesh/kipl_contract.dart';
import '../../mesh/mesh_requests.dart';
import '../../mesh/node_config_store.dart';
import '../../theme/app_theme.dart';
import '../../theme/device_details_styles.dart';
import '../components/node_actions.dart';

class NodeDiagnosticsScreen extends StatefulWidget {
  const NodeDiagnosticsScreen({super.key, required this.nodeUuid});

  final String nodeUuid;

  @override
  State<NodeDiagnosticsScreen> createState() => _NodeDiagnosticsScreenState();
}

class _Loaded {
  const _Loaded(this.composition, this.unicast, this.own);
  final KiplComposition? composition;
  final int? unicast;
  final int? own;
}

class _NodeDiagnosticsScreenState extends State<NodeDiagnosticsScreen> {
  late Future<_Loaded> _loaded;

  @override
  void initState() {
    super.initState();
    _loaded = _load();
  }

  Future<_Loaded> _load() async {
    final c = context.read<MeshController>();
    return _Loaded(
      await c.compositionOf(widget.nodeUuid),
      await c.nodeUnicastOf(widget.nodeUuid),
      await c.ownAddress(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    return Theme(
      data: DeviceDetailsTypography.createScopedTheme(context),
      child: DeviceDetailsTypography.wrapWithClampedMediaQuery(
        context,
        Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            backgroundColor: AppColors.comfortCream,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: AppColors.deepCharcoal),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              'Diagnostics',
              style: DeviceDetailsTypography.titleStyle.copyWith(
                fontWeight: FontWeight.w400,
                color: DeviceDetailsTypography.textColor,
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh, color: AppColors.deepCharcoal),
                tooltip: 'Refresh',
                onPressed: () => setState(() => _loaded = _load()),
              ),
            ],
          ),
          body: SafeArea(
            child: FutureBuilder<_Loaded>(
              future: _loaded,
              builder: (context, snap) {
                final loaded = snap.data;
                return ListView(
                  padding: const EdgeInsets.all(AppTheme.spaceLG),
                  children: [
                    _board(c, loaded),
                    _composition(c, loaded),
                    _map(c, loaded),
                    _binds(c),
                    _publications(c, loaded),
                    _commands(c, loaded),
                    _link(c),
                    const SizedBox(height: AppTheme.spaceMD),
                    OutlinedButton.icon(
                      onPressed: c.isProvisioning ? null : () => finishSetup(context, c, widget.nodeUuid),
                      icon: const Icon(Icons.build_circle_outlined),
                      label: Text(
                        'Run the setup again',
                        style: DeviceDetailsTypography.labelStyle.copyWith(color: AppColors.actionOrange),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  String _hex(int? v, [int digits = 4]) => v == null ? '-' : meshHex(v, digits);

  /// 1.9.0: "21:04:17".
  static String _clock(DateTime t) =>
      [t.hour, t.minute, t.second].map((v) => v.toString().padLeft(2, '0')).join(':');

  Widget _board(MeshController c, _Loaded? loaded) {
    final uuid = widget.nodeUuid;
    final record = c.configRecordOf(uuid);
    final last = c.lastConfigResultOf(uuid);
    final (done, total) = c.setupProgressOf(uuid);
    return _Section(title: 'Board', rows: [
      ('Name', c.getNodeDisplayName(uuid)),
      ('UUID', normalizeNodeUuid(uuid)),
      ('Unicast', _hex(loaded?.unicast)),
      ('This phone', _hex(loaded?.own)),
      ('Health', c.healthOf(uuid).name),
      ('Reachability', c.session.reachOf(uuid).name),
      ('Setup', '${record?.configComplete == true ? 'complete' : 'not complete'} ($done of $total steps)'),
      ('Last run', last == null ? '-' : '${last.stop.name}, ${last.requests} requests'),
      ('Generation', '${record?.generation ?? '-'}'),
    ]);
  }

  Widget _composition(MeshController c, _Loaded? loaded) {
    final comp = loaded?.composition;
    if (comp == null) return const _Section(title: 'Composition', rows: [('State', 'not known yet')]);
    final hash = comp.layoutHash();
    return _Section(title: 'Composition', rows: [
      ('Layout', comp.isKiplLayout1 ? 'KIPL layout 1' : 'generic node'),
      ('CID / PID / VID', '${_hex(comp.cid)} / ${_hex(comp.pid)} / ${_hex(comp.vid)}'),
      ('CRPL', '${comp.crpl ?? '-'}'),
      ('Elements', '${comp.elements.length} (1 + ${comp.deviceElementCount} devices)'),
      if (comp.isKiplLayout1) ('Layout hash', hash == null ? 'unknown Location (mismatch)' : kiplCrcHex(hash)),
    ]);
  }

  Widget _map(MeshController c, _Loaded? loaded) {
    final map = c.deviceMapOf(widget.nodeUuid);
    if (map == null) return const _Section(title: 'Device map (MAP)', rows: [('State', 'not read')]);
    final h = map.header;
    final flags = [
      if (h.provisioned) 'provisioned',
      if (h.stale) 'STALE',
      if (h.dropped) 'DROPPED',
      if (h.fromGuiDpMap) 'GUI DP map',
      if (h.programLoaded) 'program',
    ].join(', ');
    final compHash = loaded?.composition?.layoutHash();
    return _Section(title: 'Device map (MAP)', rows: [
      ('Firmware', h.firmwareVersion),
      ('State', '${meshHex(h.state, 2)} ($flags)'),
      ('Running hash', kiplCrcHex(h.runningHash)),
      ('Program hash', kiplCrcHex(h.programHash)),
      ('Map CRC', kiplCrcHex(h.mapCrc)),
      ('Entries', '${h.entries} in ${h.pages} page(s), ${h.elementCount} elements'),
      ('Layout check',
          compHash == null ? '-' : (compHash == h.runningHash ? 'composition hash = running hash' : 'MISMATCH')),
    ]);
  }

  Widget _binds(MeshController c) {
    final record = c.configRecordOf(widget.nodeUuid);
    final binds = record?.binds.entries.toList() ?? [];
    binds.sort((a, b) => a.key.compareTo(b.key));
    return _Section(
      title: 'Binds (AppKey 0)',
      rows: binds.isEmpty
          ? const [('-', 'none recorded')]
          : [
              for (final b in binds)
                (b.key, '${b.value.bound ? 'bound' : 'not bound'}, status ${_hex(b.value.status, 2)}'),
            ],
    );
  }

  Widget _publications(MeshController c, _Loaded? loaded) {
    final record = c.configRecordOf(widget.nodeUuid);
    final pubs = record?.publications.entries.toList() ?? [];
    pubs.sort((a, b) => a.key.compareTo(b.key));
    final own = loaded?.own;
    String state(PublicationRecord p) => own == null ? '' : ', ${p.stateFor(own).name}';
    // 1.9.0 (L-3): the count the board confirmed; a publication of an earlier build has count 1
    String count(PublicationRecord p) => p.retransmit != null
        ? ', retransmit count ${p.retransmit}'
        : (p.confirmed ? ', retransmit count 1 (before 1.9.0)' : '');
    return _Section(
      title: 'Publications',
      rows: pubs.isEmpty
          ? const [('-', 'none recorded')]
          : [
              for (final p in pubs)
                (
                  p.key,
                  'to ${_hex(p.value.publishAddress)}, status ${_hex(p.value.status, 2)}'
                      '${p.value.confirmed ? ', confirmed' : ''}${state(p.value)}${count(p.value)}'
                ),
            ],
    );
  }

  Widget _commands(MeshController c, _Loaded? loaded) {
    final unicast = loaded?.unicast;
    if (unicast == null) return const _Section(title: 'Commands', rows: [('-', 'no address yet')]);
    final s = c.commandStatsOf(unicast);
    // 1.9.0 (L-6): how often a key-only device of this board was out of step with the board that has its relay
    final step = c.outOfStepOf(widget.nodeUuid);
    return _Section(title: 'Commands (this session)', rows: [
      ('Confirmed', '${s.ok}'),
      ('Not applied', '${s.notApplied}'),
      ('No answer', '${s.noAnswer}'),
      ('Latency', 'median ${s.medianMs ?? '-'} ms, max ${s.maxMs ?? '-'} ms'),
      (
        'Out of step',
        step == null
            ? 'never (a key-only device of this panel always followed its relay board)'
            : '${step.$1} time(s), last: ${step.$2} at ${_clock(step.$3)}'
      ),
    ]);
  }

  Widget _link(MeshController c) {
    final proxy = c.meshLink.proxy;
    final q = c.meshLink.pduQueue;
    return _Section(title: 'Proxy link', rows: [
      ('State', c.meshLink.state.name),
      ('Proxy', proxy == null ? '-' : '${c.getConnectedProxyDisplayName()} (${proxy.id}), RSSI ${proxy.rssi}'),
      ('PDUs', '${q.sent} sent, ${q.failed} failed, ${q.pending} waiting'),
      ('Failed connects', '${c.meshLink.failures} in a row'),
    ]);
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.rows});

  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.pureWhite,
      margin: const EdgeInsets.only(bottom: AppTheme.spaceMD),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFEFE8DE)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: DeviceDetailsTypography.subtitleStyle.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: DeviceDetailsTypography.textColor,
              ),
            ),
            const SizedBox(height: AppTheme.spaceSM),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 120,
                      child: Text(
                        label,
                        style: DeviceDetailsTypography.captionStyle.copyWith(
                          color: DeviceDetailsTypography.secondaryColor,
                        ),
                      ),
                    ),
                    Expanded(
                      child: SelectableText(
                        value,
                        style: DeviceDetailsTypography.codeStyle.copyWith(
                          color: DeviceDetailsTypography.textColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
