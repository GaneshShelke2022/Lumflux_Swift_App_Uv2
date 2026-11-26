// publication_upgrade.dart - Lumflux Swift 1.9.0 (30-Oct-2026, site fixes): the Publish Retransmit upgrade of
// GWE_V094_site_design.md L-3.
//
// Every board publishes each change of each element (Generic OnOff, Level) and of its vendor DP model to this phone.
// Lumflux before 1.9.0 set those publications with Publish Retransmit count 1 (two PDUs each in every board's radio
// queue - most of the room's air time, latency.md R3); 1.9.0 configures new boards with count 0 (node_configurator.dart
// step 6) and this job writes the boards it configured earlier ONCE again with count 0:
//   - only a COMPLETE KIPL board (its configuration of this connect has ended) whose record shows a publication to this
//     phone with a count that is not 0 (a record of an earlier build has none: count 1); every such model, element 0's
//     vendor DP model first, the elements in order;
//   - never a board whose publications go to another phone (any model "foreign"): that phone owns them, and a Set of
//     ours would steal them; nothing either for a TRF-02 Input Node (it keeps count 1);
//   - paced: one Publication Set at a time for all boards together, [PublicationUpgradeService.gap] after the previous
//     answer, and only while the user's commands have been idle for [PublicationUpgradeService.quiet] - a tap is never
//     queued behind a configuration message (the Set itself goes to the node's request queue, the taps' OnOff / Level
//     Sets do not wait for it);
//   - idempotent: the count the node confirmed (Publication Status 0x00 echoing this phone's address) is written to the
//     record at once, so a model is never sent twice; no answer leaves the record as it was, and the job of that board
//     ends - the next connect tries again; the link going down ends every job.
//
// Pure logic over MeshRequests and the NodeConfigStore (test/lumflux_190_test.dart).

import 'dart:async';

import 'kipl_contract.dart';
import 'kipl_device_map.dart';
import 'mesh_requests.dart';
import 'node_config_store.dart';
import 'node_configurator.dart' show isInputNodeComposition, modelsToPublish;

/// The models of the board of record [rec] (composition [comp]) the upgrade writes again: those of [modelsToPublish]
/// that publish to this phone ([ownAddress]) with a count other than [kPublishRetransmitCount]. Empty for a board that
/// is not complete, not a KIPL board, or has a publication to another phone.
List<KiplModelRef> retransmitUpgradeDue(NodeConfigRecord rec, KiplComposition comp, int ownAddress) {
  if (!rec.configComplete || !comp.isKiplLayout1 || isInputNodeComposition(comp)) return const [];
  final publish = modelsToPublish(comp);
  if (rec.anyForeignPublication(publish, ownAddress)) return const [];
  return [
    for (final m in publish)
      if (rec.isBound(m.elementIndex, m.modelId) &&
          (rec.retransmitOf(m.elementIndex, m.modelId, ownAddress) ?? kPublishRetransmitCount) !=
              kPublishRetransmitCount)
        m,
  ];
}

/// How the upgrade of one board ended.
enum PublicationUpgradeOutcome {
  /// Nothing to do (every publication already has count 0, or the board is not one the job touches).
  none,

  /// Every due publication was written and confirmed.
  done,

  /// A Publication Set got no answer (or no success): the rest waits for the next connect.
  incomplete,

  /// The link went down, or the job was cancelled (the board was removed / reset).
  stopped,
}

/// The upgrade jobs of every board (see the file header). One job per board at a time; the jobs of all boards run one
/// after the other.
class PublicationUpgradeService {
  PublicationUpgradeService({
    required this.requests,
    required this.store,
    required this.loadComposition,
    this.log = meshLogNothing,
    this.onRequestOutcome,
    this.idleFor,
    this.gap = kPublicationUpgradeGap,
    this.quiet = kPublicationUpgradeQuiet,
    this.policy = kPolicyPublicationSet,
  });

  final MeshRequests requests;
  final NodeConfigStore store;

  /// The node's composition as the phone holds it (NodeConfigurator.loadComposition), null while there is none.
  final Future<KiplComposition?> Function(String uuid) loadComposition;

  final MeshLogger log;

  /// Told after every request whether it was answered (the link's watchdog, as for the configurator).
  void Function(bool answered)? onRequestOutcome;

  /// How long the user's commands have been idle (CommandEngine.idleFor); null = always idle.
  final Duration Function()? idleFor;

  /// The pause after each answered Publication Set.
  final Duration gap;

  /// The user's commands must have been idle this long before a Publication Set goes; also the wait before a job's
  /// first message (the connect's own burst - STATES, MAP, room link - goes first).
  final Duration quiet;

  /// One Publication Set: its wait and attempts.
  final KiplRequestPolicy policy;

  Future<void> _tail = Future<void>.value();
  final Set<String> _queued = {};
  final Set<String> _cancelled = {};

  /// Publication Sets the jobs sent (answered or not) - the diagnostics page and the tests.
  int sent = 0;

  /// True while the job of board [uuid] waits or runs.
  bool isWorking(String uuid) => _queued.contains(normalizeNodeUuid(uuid));

  /// Queues the job of board [uuid] (a second call while one waits or runs joins it). Never throws.
  Future<PublicationUpgradeOutcome> upgrade(String uuid) {
    final key = normalizeNodeUuid(uuid);
    if (!_queued.add(key)) return Future.value(PublicationUpgradeOutcome.none);
    _cancelled.remove(key);
    final job = _tail.then((_) => _run(key)).catchError((Object e) {
      log('CONFIG', 'node $key: retransmit upgrade failed: $e');
      return PublicationUpgradeOutcome.stopped;
    }).whenComplete(() => _queued.remove(key));
    _tail = job.then((_) {});
    return job;
  }

  /// Stops the job of board [uuid] (every job when null) before its next message.
  void cancel([String? uuid]) {
    if (uuid == null) {
      _cancelled.addAll(_queued);
    } else {
      _cancelled.add(normalizeNodeUuid(uuid));
    }
  }

  Future<PublicationUpgradeOutcome> _run(String key) async {
    if (_cancelled.contains(key)) return PublicationUpgradeOutcome.stopped;
    final rec = store.record(key);
    final comp = await loadComposition(key);
    final own = await requests.ownAddress();
    if (rec == null || comp == null || own == null) return PublicationUpgradeOutcome.none;
    var due = retransmitUpgradeDue(rec, comp, own);
    if (due.isEmpty) return PublicationUpgradeOutcome.none;
    log('CONFIG', 'node $key: ${due.length} publication(s) to this phone with Publish Retransmit count 1 - written '
        'again with count $kPublishRetransmitCount');
    await Future<void>.delayed(quiet);
    for (final model in due) {
      if (!await _waitIdle(key)) return PublicationUpgradeOutcome.stopped;
      // the record may have changed meanwhile (a configuration run, a removal): still due?
      final now = store.record(key);
      final address = _elementAddress(comp, rec.unicast, model.elementIndex);
      if (now == null || !identical(now, rec)) return PublicationUpgradeOutcome.stopped;
      due = retransmitUpgradeDue(rec, comp, own);
      if (!due.contains(model)) continue;
      final ok = await _write(key, rec, address, model, own);
      if (ok == null) return PublicationUpgradeOutcome.stopped;
      if (!ok) return PublicationUpgradeOutcome.incomplete;
      await Future<void>.delayed(gap);
    }
    log('CONFIG', 'node $key: every publication to this phone has Publish Retransmit count $kPublishRetransmitCount');
    return PublicationUpgradeOutcome.done;
  }

  /// Waits until the user's commands have been idle for [quiet]; false when the job was cancelled meanwhile.
  Future<bool> _waitIdle(String key) async {
    while (true) {
      if (_cancelled.contains(key)) return false;
      final idle = idleFor?.call() ?? quiet;
      if (idle >= quiet) return true;
      final rest = quiet - idle;
      await Future<void>.delayed(rest < const Duration(milliseconds: 100) ? const Duration(milliseconds: 100) : rest);
    }
  }

  /// One model: [policy] attempts; true when the node confirmed (recorded), false without an answer or with a refusal,
  /// null when the link went down.
  Future<bool?> _write(String key, NodeConfigRecord rec, int address, KiplModelRef model, int own) async {
    for (var t = 0; t < policy.tries; t++) {
      MeshPublicationReply? reply;
      try {
        sent++;
        reply = await requests.publicationSet(rec.unicast, address, model.modelId, own, policy.timeout,
            retransmitCount: kPublishRetransmitCount);
      } on MeshLinkDownException {
        return null;
      }
      onRequestOutcome?.call(reply != null);
      if (reply == null) continue;
      if (!reply.isSuccess || reply.publishAddress != own) {
        // a refusal, or another address (another phone took it meanwhile): nothing is recorded, the job ends
        log('CONFIG', 'node $key: $model retransmit upgrade answered $reply - left as it is');
        return false;
      }
      final count = reply.retransmitCount >= 0 ? reply.retransmitCount : kPublishRetransmitCount;
      await store.notePublicationStatus(key, model.elementIndex, model.modelId, reply.statusCode,
          publishAddress: reply.publishAddress, retransmit: count);
      return true;
    }
    log('CONFIG', 'node $key: $model retransmit upgrade not answered - the next connect tries again');
    return false;
  }

  static int _elementAddress(KiplComposition comp, int unicast, int index) {
    for (final e in comp.elements) {
      if (e.index == index && e.address != 0) return e.address;
    }
    return unicast + index;
  }
}
