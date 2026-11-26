// node_configurator.dart - Lumflux Swift 1.1.0 (V0.6.0): resumable configuration of one node
// (design 4.6, contract C-10.1). nRF Mesh is the reference for every step.
//
// After the plugin has provisioned a node (PB-GATT only), everything else runs here, over the app's
// own proxy link, one request in flight per node, in this order:
//   1 composition (only when the phone has none)            10 s x 2
//   2 AppKey Add (NetKey 0, AppKey 0)                        4 s x 3   0x00 ok, 0x06 key conflict
//   3 the model list: KIPL = (0, vendor DP model) first, then (e, 0x1000) / (e, 0x1002), e = 1..N;
//     a generic node = every Generic OnOff (+ Level) server
//   4 binds                                                  4 s x 3   status handling of C-10.1;
//     the MAP is read right after the vendor model is bound, so the tiles get their labels early
//   5 MAP: page 0 always, the other pages unless the map CRC is cached; the layout hash of the
//     composition must equal the MAP's running hash (else MISMATCH); b1 STALE, b2 DROPPED
//   6 publications of every BOUND model to this phone       4 s x 3   unless another phone owns it
//   7 STATES GET (KIPL) or OnOff / Level Gets (generic)      3 s x 3
//
// Resumable: every answer is written to the NodeConfigStore at once, and a step the store already
// shows as done is skipped. No answer is never recorded (review P15); after a request that timed
// out, the next request to that node waits a quiet gap of 1.5 s.
//
// 1.2.0: a TRF-02 Input Node (composition header PID 0x0301) gets its own model list - OnOff Client,
// Scene Client and vendor "Input Config" on element 0, Sensor Server + Sensor Setup Server on elements
// 1..12 - of which only the vendor model publishes to this phone; step 7 is an INFO_GET. Any node with a
// Scene Server / Scene Setup Server gets both bound (no publication). The publications of the Input
// Node's clients (default group) and Sensor Servers are set from its screen (InputNodeService).
//
// 1.2.1 (review_apps_final finding 1, "final-1"): a KIPL board that was configured under one firmware and then
// flashed by wire (no erase: it stays in the network, its device layout hash is unchanged) may have new models -
// V0.7.0 added the Scene Server and the Scene Setup Server to element 0. The firmware of the MAP header is kept
// with the record (note kNoteFirmware). When it differs from the one recorded at the last run (a record without
// one: when it is 0.7.0 or later while the composition has no Scene Server), step 5 is followed by a Composition
// Data Get: the new composition is stored by the library, the new models are bound like those of a fresh node
// (nothing bound is sent again), and every Scene Server joins the groups the node's Generic OnOff Servers are
// subscribed to (taken BEFORE the Get: the library forgets subscriptions with it). Once per firmware change.
//
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-3): step 6 sets Publish Retransmit count 0 on a board's
// models ([publishRetransmitFor]; a TRF-02 Input Node keeps 1) and records the count the node confirmed. A publication
// an earlier build made (count 1) is NOT sent again here - the paced upgrade job does that after the connect
// (publication_upgrade.dart).
//
// Pure logic: it talks to the radio only through MeshRequests, so it runs in `flutter test`.

import 'dart:async';

import 'input_node_contract.dart';
import 'kipl_contract.dart';
import 'kipl_crc32.dart';
import 'kipl_device_map.dart';
import 'mesh_requests.dart';
import 'node_config_store.dart';

/// Per-node health; drives the banners of design 4.8. The configurator decides ok, incomplete,
/// stale, dropped, mismatch and foreignPublication; the link session decides unreachable and
/// leftMesh; configuring is shown while a run is active ([NodeConfigurator.isConfiguring]).
enum NodeHealth { ok, configuring, incomplete, stale, dropped, mismatch, unreachable, leftMesh, foreignPublication }

/// The step a progress report belongs to (composition also for a composition read again after a firmware change).
enum ConfigStep { composition, appKey, bind, map, publication, states }

/// Why a configuration run ended early.
enum ConfigStop {
  /// It did not: every step was tried.
  none,

  /// The phone's mesh network has no node with this UUID.
  noNode,

  /// No composition after 2 Composition Data Gets.
  noComposition,

  /// AppKey Add answered 0x06: the node holds another key at index 0 (another network's key).
  keyConflict,

  /// AppKey Add got no success after 3 attempts.
  appKeyFailed,

  /// A bind answered 0x01 / 0x02: the element or model does not exist (C-10.1).
  compositionMismatch,

  /// The layout hash of the composition differs from the MAP's running hash (C-10.6).
  layoutMismatch,

  /// The proxy link went down.
  noLink,

  /// [NodeConfigurator.cancel].
  cancelled,
}

/// Progress of a run: [done] steps of [total] (design 4.6: total = 1 + 1 + binds + MAP pages +
/// publications + 1). A step counts as done when it succeeded or the store already had it.
typedef ConfigProgress = void Function(ConfigStep step, int done, int total);

/// Keys of [NodeConfigRecord.notes] the configurator writes after every run.
const String kNoteHealth = 'health'; //          NodeHealth.name
const String kNoteStop = 'stop'; //              ConfigStop.name
const String kNoteStepsDone = 'stepsDone'; //    int
const String kNoteStepsTotal = 'stepsTotal'; //  int
const String kNoteKipl = 'kipl'; //              bool: KIPL mesh layout 1

/// 1.2.1 (final-1): the firmware ("0.7.0", MAP header) the phone's composition of the node belongs to - written
/// once a MAP was read and the composition is that firmware's. Records of earlier builds have none (= unknown).
const String kNoteFirmware = 'firmware';

/// 1.2.1 (final-1): Scene Server subscriptions still to send after a composition read again, `element/group hex`
/// (e.g. '0/c000'); an entry goes once the node answered it.
const String kNoteSceneGroupsDue = 'sceneGroupsDue';

/// The group addresses a Subscription Add may carry (dynamic groups; the fixed ones 0xFF00..0xFFFF are not).
bool _isGroupAddress(int address) => address >= 0xC000 && address < 0xFF00;

/// True for the composition of a TRF-02 Input Node (header CID 0x02E5, PID 0x0301; Input_Node_Design 2.7).
bool isInputNodeComposition(KiplComposition composition) => isInputNodeHeader(composition.cid, composition.pid);

/// The composition the phone holds for node [uuid] (elements in address order), or null while it has none - what
/// [NodeConfigurator.loadComposition] reads, on any [requests] (1.4.0: the room link and the mesh-scene groups).
Future<KiplComposition?> loadNodeComposition(MeshRequests requests, String uuid) async {
  final elements = await requests.rawElements(uuid);
  if (elements.isEmpty) return null;
  final header = await requests.compositionHeader(uuid);
  final composition = KiplComposition.fromPlugin(header: header, elements: elements);
  return composition.isKnown ? composition : null;
}

/// The models a node needs bound (step 3), in configuration order.
///
/// - KIPL 2M panel: the vendor DP model, then OnOff / Level of every device element;
/// - generic node: every Generic OnOff (+ Level) server;
/// - 1.2.0, TRF-02 Input Node (2.7): on element 0 the Generic OnOff Client, the Scene Client and the
///   vendor model "Input Config" (0x02E50002); on elements 1..12 the Sensor Server and the Sensor Setup
///   Server - every one the composition has;
/// - 1.2.0, any node with a Scene Server / Scene Setup Server (an output node that stores scenes): both,
///   after the models above.
List<KiplModelRef> modelsToConfigure(KiplComposition composition) {
  if (isInputNodeComposition(composition)) return _inputNodeModels(composition);
  final models = <KiplModelRef>[];
  final kipl = composition.isKiplLayout1;
  if (kipl && composition.elements.isNotEmpty && composition.elements.first.vendorModels.contains(kKiplVendorModelId)) {
    models.add(const KiplModelRef(0, kKiplVendorModelId));
  }
  for (final e in composition.elements) {
    if (kipl && e.index == 0) continue; // the panel element has no Generic server on a KIPL node
    if (e.hasOnOff) models.add(KiplModelRef(e.index, kSigGenericOnOffServer));
    if (e.hasLevel) models.add(KiplModelRef(e.index, kSigGenericLevelServer));
  }
  for (final e in composition.elements) {
    if (e.sigModels.contains(kSigSceneServer)) models.add(KiplModelRef(e.index, kSigSceneServer));
    if (e.sigModels.contains(kSigSceneSetupServer)) models.add(KiplModelRef(e.index, kSigSceneSetupServer));
  }
  return models;
}

List<KiplModelRef> _inputNodeModels(KiplComposition composition) {
  final models = <KiplModelRef>[];
  for (final e in composition.elements) {
    if (e.index == 0) {
      for (final id in const [kSigGenericOnOffClient, kSigSceneClient]) {
        if (e.sigModels.contains(id)) models.add(KiplModelRef(0, id));
      }
      if (e.vendorModels.contains(kInputVendorModelId)) models.add(const KiplModelRef(0, kInputVendorModelId));
    } else {
      for (final id in const [kSigSensorServer, kSigSensorSetupServer]) {
        if (e.sigModels.contains(id)) models.add(KiplModelRef(e.index, id));
      }
    }
  }
  return models;
}

/// The bound models that must publish to this phone (step 6), a subset of [modelsToConfigure]:
/// KIPL panels and generic nodes every OnOff / Level server (and the panel's vendor model) as in 1.1.0;
/// an Input Node only its vendor model (EVENT_NOTIFY reaches the phone only through a publication to
/// the phone's own unicast, 2.7). The Input Node's Sensor Servers (optional) and clients (a group) are
/// set from its screen; Scene Servers do not publish.
List<KiplModelRef> modelsToPublish(KiplComposition composition) => [
      for (final m in modelsToConfigure(composition))
        if (m.modelId != kSigSceneServer &&
            m.modelId != kSigSceneSetupServer &&
            (!isInputNodeComposition(composition) || m.modelId == kInputVendorModelId))
          m,
    ];

/// 1.9.0 (L-3): the Publish Retransmit count step 6 sets on the models of a node - 0 on a KIPL board (and a generic
/// node), [kInputPublishRetransmitCount] on a TRF-02 Input Node / AD IO Module.
int publishRetransmitFor(KiplComposition composition) =>
    isInputNodeComposition(composition) ? kInputPublishRetransmitCount : kPublishRetransmitCount;

/// The node's health from what a run found (design 4.4 / 4.8; the most urgent banner first).
NodeHealth configHealth({
  required ConfigStop stop,
  required KiplDeviceMap? map,
  required bool complete,
  required bool foreign,
}) {
  if (stop == ConfigStop.compositionMismatch || stop == ConfigStop.layoutMismatch) return NodeHealth.mismatch;
  if (map?.header.stale == true) return NodeHealth.stale;
  if (!complete) return NodeHealth.incomplete;
  if (map?.header.dropped == true) return NodeHealth.dropped;
  if (foreign) return NodeHealth.foreignPublication;
  return NodeHealth.ok;
}

/// The health stored under [kNoteHealth] (its name), or null.
NodeHealth? _healthNamed(Object? name) {
  for (final h in NodeHealth.values) {
    if (h.name == name) return h;
  }
  return null;
}

/// What one configuration run found and did.
class NodeConfigResult {
  NodeConfigResult({
    required this.uuid,
    required this.unicast,
    required this.isKipl,
    required this.complete,
    required this.health,
    required this.stop,
    required this.stepsDone,
    required this.stepsTotal,
    required this.requests,
    this.composition,
    this.map,
    this.states,
    this.models = const [],
    this.boundModels = const [],
    this.failedBinds = const [],
    this.failedPublications = const [],
    this.foreignPublications = const [],
  });

  /// Node UUID (normalised).
  final String uuid;

  /// The node's primary unicast address (0 when the network does not know the node).
  final int unicast;

  /// KIPL mesh layout 1 (C-10.6); otherwise a generic node.
  final bool isKipl;

  /// Every model bound, every publication ours or another phone's, and (KIPL) a valid MAP read.
  /// The same value is stored as [NodeConfigRecord.configComplete].
  final bool complete;

  final NodeHealth health;
  final ConfigStop stop;
  final int stepsDone;
  final int stepsTotal;

  /// Requests sent in this run (retries included).
  final int requests;

  /// The node's composition (null when there is none); build the tiles from it with
  /// `describeElements(composition, map: map)`.
  final KiplComposition? composition;

  /// The MAP read in this run (or taken from the cache), null when none could be read.
  final KiplDeviceMap? map;

  /// STATES page 0 when it was read in this run.
  final KiplStatesPage? states;

  /// Every model the node needs (step 3).
  final List<KiplModelRef> models;

  /// The models of [models] the store shows as bound after the run.
  final List<KiplModelRef> boundModels;

  /// Models still unbound after their attempts in this run (their tiles show "failed").
  final List<KiplModelRef> failedBinds;

  /// Bound models whose publication could not be set to this phone.
  final List<KiplModelRef> failedPublications;

  /// Models that publish to another address ("key presses go to another phone").
  final List<KiplModelRef> foreignPublications;

  /// True when the node is fully configured and no stop occurred (design 4.5 step 10).
  bool get ok => complete && stop == ConfigStop.none;

  /// True when every model of element [elementIndex] is bound (its tile is "ready"; a tile whose
  /// model is in [failedBinds] is "failed"; otherwise it is still "binding").
  bool elementReady(int elementIndex) => models
      .where((m) => m.elementIndex == elementIndex)
      .every((m) => boundModels.contains(m));

  @override
  String toString() => 'node $uuid @${meshHex(unicast)}: ${health.name}, ${complete ? 'complete' : 'incomplete'}'
      '${stop == ConfigStop.none ? '' : ' (stop ${stop.name})'}, $stepsDone/$stepsTotal steps, $requests requests';
}

class _Stopped implements Exception {
  const _Stopped(this.reason);
  final ConfigStop reason;
}

/// The state of one running configuration.
class _Run {
  _Run(this.uuid, ConfigProgress? progress, {this.readStates = true}) {
    if (progress != null) listeners.add(progress);
  }

  final String uuid;
  final List<ConfigProgress> listeners = [];
  final Completer<NodeConfigResult> result = Completer<NodeConfigResult>();
  bool cancelled = false;

  /// Step 7 runs (true when any caller of this run asked for it).
  bool readStates;

  /// The run that starts when this cancelled run has ended (fix_lumflux R9): callers that came while
  /// this run was already cancelled wait for that one instead of joining a run that cannot succeed.
  _Run? next;

  /// The previous request timed out: wait the quiet gap before the next one.
  bool quietGapDue = false;

  int requests = 0;
  int done = 0;
  int total = 1;

  final List<KiplModelRef> failedBinds = [];
  final List<KiplModelRef> failedPublications = [];
  final List<KiplModelRef> foreignPublications = [];

  /// Step 1 of this run read the composition (a node just provisioned): it is that of the running firmware.
  bool compositionRead = false;

  /// final-1: the firmware change ("0.6.2 -> 0.7.0") for which this run read the composition again, or null.
  String? firmwareChange;

  /// final-1: the models the composition read again added (bound in this run).
  List<KiplModelRef> newModels = const [];

  /// final-1: the groups a Scene Server joined in this run ("0xC000").
  final List<String> sceneGroupsJoined = [];

  void report(ConfigStep step) {
    if (done > total) total = done;
    for (final listener in List.of(listeners)) {
      listener(step, done, total);
    }
  }

  void stepDone(ConfigStep step, [int count = 1]) {
    done += count;
    report(step);
  }
}

/// Configures nodes (design 4.6). One run per node at a time: a second [configure] of a node that
/// is being configured joins the running one.
class NodeConfigurator {
  NodeConfigurator({
    required this.requests,
    required this.store,
    this.log = meshLogNothing,
    this.onRequestOutcome,
    this.quietGap = kQuietGapAfterTimeout,
    this.retryWait = kBindRetryWait,
  });

  final MeshRequests requests;
  final NodeConfigStore store;
  final MeshLogger log;

  /// Told after every request whether it was answered (the link's watchdog: 3 timeouts in a row
  /// force a reconnect, design 4.7).
  void Function(bool answered)? onRequestOutcome;

  /// C-10.1: after a timed-out request, wait this long before the next request to that node.
  final Duration quietGap;

  /// C-10.1: wait before re-sending a request answered 0x05 / 0x09 / 0x0E / 0x10.
  final Duration retryWait;

  final Map<String, _Run> _runs = {};
  final Map<String, NodeConfigResult> _results = {};

  /// True while node [uuid] is being configured (health "configuring").
  bool isConfiguring(String uuid) => _runs.containsKey(normalizeNodeUuid(uuid));

  /// The result of the last finished run for node [uuid], or null.
  NodeConfigResult? lastResult(String uuid) => _results[normalizeNodeUuid(uuid)];

  /// Stops the run of node [uuid] (or every run) before its next request; a run queued behind a
  /// cancelled one (R9) is cancelled too.
  void cancel([String? uuid]) {
    for (final entry in _runs.entries) {
      if (uuid == null || entry.key == normalizeNodeUuid(uuid)) {
        for (_Run? run = entry.value; run != null; run = run.next) {
          run.cancelled = true;
        }
      }
    }
  }

  /// The composition the phone holds for node [uuid] (elements in address order), or null while it
  /// has none. The library's placeholder elements of a node that was just provisioned (no models,
  /// header ids null) are not a composition (fix_lumflux R1, [KiplComposition.isKnown]).
  Future<KiplComposition?> loadComposition(String uuid) => loadNodeComposition(requests, uuid);

  /// Configures node [uuid] (design 4.6). [readStates] false skips step 7 (the link session sends
  /// STATES GET to every node right after a connect anyway); a run joined by a caller that wants it
  /// reads the states. Never throws.
  Future<NodeConfigResult> configure(String uuid, {ConfigProgress? progress, bool readStates = true}) {
    final key = normalizeNodeUuid(uuid);
    final running = _runs[key];
    if (running != null) {
      // fix_lumflux R9: a cancelled run (link lost, cancel()) only ends after its request in flight
      // timed out; joining it would end this call as "cancelled" too, and the node would not be
      // configured on the new link. The call joins the run queued behind it (started when that one
      // ended), or queues one; cancelled runs are never joined.
      var join = running;
      while (join.cancelled) {
        join = join.next ??= _Run(key, null, readStates: false);
      }
      if (progress != null) join.listeners.add(progress);
      join.readStates = join.readStates || readStates;
      return join.result.future;
    }
    final run = _Run(key, progress, readStates: readStates);
    _start(run);
    return run.result.future;
  }

  void _start(_Run run) {
    final key = run.uuid;
    _runs[key] = run;
    void finish(NodeConfigResult result) {
      _results[key] = result;
      _runs.remove(key);
      run.result.complete(result);
      final next = run.next;
      if (next != null) _start(next);
    }

    _configure(run).then(finish, onError: (Object e, StackTrace s) {
      // _configure catches everything it expects; anything else is a bug: report, never hang
      log('CONFIG', 'node $key: configuration failed: $e');
      finish(NodeConfigResult(
        uuid: key,
        unicast: 0,
        isKipl: false,
        complete: false,
        health: NodeHealth.incomplete,
        stop: ConfigStop.noLink,
        stepsDone: run.done,
        stepsTotal: run.total,
        requests: run.requests,
      ));
    });
  }

  Future<NodeConfigResult> _configure(_Run run) async {
    final uuid = run.uuid;
    final unicast = await requests.nodeUnicast(uuid);
    if (unicast == null) {
      log('CONFIG', 'node $uuid: not in the mesh network');
      return NodeConfigResult(
        uuid: uuid,
        unicast: 0,
        isKipl: false,
        complete: false,
        health: NodeHealth.incomplete,
        stop: ConfigStop.noNode,
        stepsDone: 0,
        stepsTotal: 0,
        requests: 0,
      );
    }
    final rec = await store.ensureGeneration(uuid, unicast);
    // a re-check of a complete node must not demote it when the node only did not answer (R3)
    final wasComplete = rec.configComplete;
    log('CONFIG', 'node $uuid @${meshHex(unicast)}: configuration starts (generation ${rec.generation})');

    var stop = ConfigStop.none;
    KiplComposition? composition;
    KiplDeviceMap? map;
    KiplStatesPage? states;
    var models = const <KiplModelRef>[];
    var publish = const <KiplModelRef>[];
    int? own;
    try {
      // ---- 1 composition (only if the phone has none) -------------------------------------------
      composition = await loadComposition(uuid);
      for (var t = 0; composition == null && t < kPolicyCompositionGet.tries; t++) {
        final got = await _attempt(run, () => requests.compositionDataGet(unicast, kPolicyCompositionGet.timeout));
        if (got != null) composition = await loadComposition(uuid);
        run.compositionRead = composition != null;
      }
      if (composition == null) throw const _Stopped(ConfigStop.noComposition);
      var comp = composition; // final-1: replaced when the composition is read again after a firmware change
      final kipl = comp.isKiplLayout1;
      final input = isInputNodeComposition(comp);
      models = modelsToConfigure(comp);
      publish = modelsToPublish(comp);
      // where the models publish according to the phone's database (another phone may own one)
      for (final e in comp.elements) {
        e.publishAddresses.forEach((modelId, address) {
          if (models.contains(KiplModelRef(e.index, modelId))) rec.notePublicationSeen(e.index, modelId, address);
        });
      }
      await _save(rec);
      final mapPagesEstimate = kipl ? _pagesFor(comp.deviceElementCount) : 0;
      run.total = 1 + 1 + models.length + mapPagesEstimate + publish.length + 1;
      run.stepDone(ConfigStep.composition);
      log(
          'CONFIG',
          'node $uuid: ${kipl ? 'KIPL layout 1' : input ? 'TRF-02 input node' : 'generic node'}, '
              '${comp.elements.length} elements, ${models.length} models');

      // ---- 2 AppKey (skipped when every model is bound: the node holds the key) -------------------
      // (an empty model list proves nothing, so the key is added then: fix_lumflux R1)
      if (models.isEmpty || !rec.allBound(models)) await _addAppKey(run, unicast);
      run.stepDone(ConfigStep.appKey);

      // ---- 3 + 4 binds; 5 the MAP right after the vendor model --------------------------------------
      var mapDone = !kipl;
      final tried = <KiplModelRef>{};
      for (var i = 0; i < models.length; i++) {
        final model = models[i];
        if (!tried.add(model)) continue; // final-1: the list of a composition read again starts over
        if (await _bind(run, rec, unicast, comp, model)) {
          run.stepDone(ConfigStep.bind);
        } else {
          run.failedBinds.add(model);
        }
        if (!mapDone && model.elementIndex == 0 && model.modelId == kKiplVendorModelId) {
          mapDone = true;
          if (rec.isBound(0, kKiplVendorModelId)) {
            map = await _readMap(run, rec, unicast, mapPagesEstimate);
            // final-1: a firmware change (wire flash, the node stayed in the network) -> the composition again
            final fresh = map == null ? null : await _recheckFirmware(run, rec, unicast, comp, map);
            if (fresh != null) {
              final freshModels = modelsToConfigure(fresh);
              final freshPublish = modelsToPublish(fresh);
              run.newModels = [
                for (final m in freshModels)
                  if (!models.contains(m)) m,
              ];
              // only the new models: the library's copy of the old ones lost its publish addresses with the Get
              for (final e in fresh.elements) {
                e.publishAddresses.forEach((modelId, address) {
                  if (run.newModels.contains(KiplModelRef(e.index, modelId))) {
                    rec.notePublicationSeen(e.index, modelId, address);
                  }
                });
              }
              run.total += 1 + freshModels.length - models.length + freshPublish.length - publish.length;
              run.stepDone(ConfigStep.composition);
              comp = fresh;
              composition = fresh;
              models = freshModels;
              publish = freshPublish;
              await _save(rec);
              i = -1; // the new list from its start; models already tried are skipped, bound ones send nothing
            }
            _checkLayout(uuid, comp, map);
          } else {
            log('CONFIG', 'node $uuid: vendor model not bound - no MAP, the tiles use the default ranges');
          }
        }
      }

      // final-1: Scene Servers of a composition read again join the groups of the node's OnOff Servers
      await _subscribeSceneGroups(run, rec, unicast, comp);
      final change = run.firmwareChange;
      if (change != null) log('CONFIG', 'node $uuid: firmware $change: ${_upgradeSummary(run, rec)}');

      // ---- 6 publications of the bound models that report to this phone ----------------------------
      own = await requests.ownAddress();
      if (own == null) log('CONFIG', 'node $uuid: no provisioner address - publications skipped');
      for (final model in publish) {
        if (own == null || !rec.isBound(model.elementIndex, model.modelId)) continue;
        if (await _publish(run, rec, unicast, comp, model, own)) run.stepDone(ConfigStep.publication);
      }

      // ---- 7 states ---------------------------------------------------------------------------------
      if (run.readStates) {
        final bool answered;
        if (kipl) {
          answered = (states = await _readStates(run, unicast)) != null;
        } else if (input) {
          answered = await _readInputInfo(run, unicast); // 1.2.0: INFO_GET, the Input Node's first answer
        } else {
          answered = await _readGeneric(run, rec, comp);
        }
        if (answered) run.stepDone(ConfigStep.states);
      } else {
        run.stepDone(ConfigStep.states); // the link session asked right after connecting
      }
    } on _Stopped catch (s) {
      stop = s.reason;
    } on MeshLinkDownException {
      stop = ConfigStop.noLink;
    }

    // ---- result ---------------------------------------------------------------------------------------
    own ??= await requests.ownAddress();
    final kipl = composition?.isKiplLayout1 ?? false;
    final configured = composition != null &&
        rec.allBound(models) &&
        own != null &&
        rec.allPublishedOursOrForeign(publish, own);
    var complete = stop == ConfigStop.none && configured && (!kipl || map != null);
    final foreign = own != null && rec.anyForeignPublication(publish, own);
    var health = configHealth(stop: stop, map: map, complete: complete, foreign: foreign);
    // fix_lumflux R3: a node that was complete and only did not answer this run (MAP page 0 timed
    // out, the link dropped, the run was cancelled) is powered off or out of range, not unconfigured.
    // It stays complete with its cached MAP and its last health; the link session reports it
    // unreachable. A status that did answer (mismatch, a new composition) still counts.
    final unanswered = stop == ConfigStop.noLink ||
        stop == ConfigStop.cancelled ||
        (stop == ConfigStop.none && configured && kipl && map == null);
    final keptComplete = wasComplete && !complete && unanswered;
    if (keptComplete) {
      complete = true;
      map ??= rec.map;
      health = _healthNamed(rec.notes[kNoteHealth]) ??
          configHealth(stop: ConfigStop.none, map: map, complete: true, foreign: foreign);
      log('CONFIG', 'node $uuid: no answer to the re-check (${stop.name}) - stays complete');
    }
    rec.configComplete = complete;
    if (!keptComplete) {
      rec.notes[kNoteHealth] = health.name;
      rec.notes[kNoteStepsDone] = run.done;
      rec.notes[kNoteStepsTotal] = run.total;
      rec.notes[kNoteKipl] = kipl;
    }
    rec.notes[kNoteStop] = stop.name;
    await _save(rec);
    final result = NodeConfigResult(
      uuid: uuid,
      unicast: unicast,
      isKipl: kipl,
      complete: complete,
      health: health,
      stop: stop,
      stepsDone: run.done,
      stepsTotal: run.total,
      requests: run.requests,
      composition: composition,
      map: map,
      states: states,
      models: List.unmodifiable(models),
      boundModels: List.unmodifiable(models.where((m) => rec.isBound(m.elementIndex, m.modelId))),
      failedBinds: List.unmodifiable(run.failedBinds),
      failedPublications: List.unmodifiable(run.failedPublications),
      foreignPublications: List.unmodifiable(run.foreignPublications),
    );
    log('CONFIG', result.toString());
    return result;
  }

  /// Writes [rec] unless the node's record was deleted or replaced while the run was going on (the
  /// node was removed meanwhile): a removed node must not come back from a late save.
  Future<void> _save(NodeConfigRecord rec) async {
    if (identical(store.record(rec.uuid), rec)) await store.save(rec);
  }

  static int _pagesFor(int entries) => entries <= 0 ? 1 : (entries + kMapEntriesPerPage - 1) ~/ kMapEntriesPerPage;

  /// The unicast address of element [index] of the node.
  static int _elementAddress(KiplComposition comp, int unicast, int index) {
    for (final e in comp.elements) {
      if (e.index == index && e.address != 0) return e.address;
    }
    return unicast + index;
  }

  static bool _transient(int status) => kiplBindOutcome(status) == KiplBindOutcome.retryLater;

  /// One request with the quiet-gap and cancel rules. Null = no answer.
  Future<T?> _attempt<T>(_Run run, Future<T?> Function() request) async {
    if (run.cancelled) throw const _Stopped(ConfigStop.cancelled);
    if (run.quietGapDue) {
      await Future<void>.delayed(quietGap);
      run.quietGapDue = false;
      if (run.cancelled) throw const _Stopped(ConfigStop.cancelled);
    }
    run.requests++;
    final answer = await request();
    run.quietGapDue = answer == null;
    onRequestOutcome?.call(answer != null);
    return answer;
  }

  /// Step 2: AppKey Add until 0x00. 0x06 = another key at index 0: stop.
  Future<void> _addAppKey(_Run run, int unicast) async {
    for (var t = 0; t < kPolicyAppKeyAdd.tries; t++) {
      final status = await _attempt(run, () => requests.appKeyAdd(unicast, kPolicyAppKeyAdd.timeout));
      if (status == null) continue;
      if (status == kStatusSuccess) return;
      if (status == kStatusKeyIndexAlreadyStored) {
        log('CONFIG', 'node ${run.uuid}: AppKey index 0 holds another key (0x06) - remove and provision again');
        throw const _Stopped(ConfigStop.keyConflict);
      }
      log('CONFIG', 'node ${run.uuid}: AppKey Add status ${meshHex(status, 2)}');
      if (_transient(status)) await Future<void>.delayed(retryWait);
    }
    throw const _Stopped(ConfigStop.appKeyFailed);
  }

  /// Step 4 for one model. True when the model is bound (now or before).
  Future<bool> _bind(_Run run, NodeConfigRecord rec, int unicast, KiplComposition comp, KiplModelRef model) async {
    if (rec.isBound(model.elementIndex, model.modelId)) return true;
    final address = _elementAddress(comp, unicast, model.elementIndex);
    for (var t = 0; t < kPolicyModelAppBind.tries; t++) {
      final status =
          await _attempt(run, () => requests.modelAppBind(unicast, address, model.modelId, kPolicyModelAppBind.timeout));
      if (status == null) continue; // no answer: no trace (P15); the quiet gap follows
      await store.noteBind(run.uuid, model.elementIndex, model.modelId, status);
      switch (kiplBindOutcome(status)) {
        case KiplBindOutcome.bound:
          return true;
        case KiplBindOutcome.addAppKeyAgain:
          log('CONFIG', 'node ${run.uuid}: bind $model answered 0x03 - AppKey Add again');
          await _addAppKey(run, unicast);
        case KiplBindOutcome.compositionMismatch:
          log('CONFIG', 'node ${run.uuid}: bind $model answered ${meshHex(status, 2)} - composition mismatch');
          throw const _Stopped(ConfigStop.compositionMismatch);
        case KiplBindOutcome.retryLater:
          await Future<void>.delayed(retryWait);
        case KiplBindOutcome.failed:
          log('CONFIG', 'node ${run.uuid}: bind $model failed with ${meshHex(status, 2)}');
          return false;
      }
    }
    log('CONFIG', 'node ${run.uuid}: bind $model not confirmed after ${kPolicyModelAppBind.tries} attempts');
    return false;
  }

  /// One MAP page (3 s x 3); null when no valid answer came.
  Future<KiplMapPage?> _mapPage(_Run run, int unicast, int page) async {
    for (var t = 0; t < kPolicyMapGet.tries; t++) {
      final params = await _attempt(run, () => requests.mapGet(unicast, page, kPolicyMapGet.timeout));
      if (params == null) continue;
      final decoded = KiplMapPage.decode(params);
      if (decoded != null && decoded.header.page == page) return decoded;
      log('CONFIG', 'node ${run.uuid}: MAP page $page malformed (${params.length} B)');
    }
    return null;
  }

  /// Step 5: page 0, then the other pages unless the cache still matches; CRC-checked; cached.
  Future<KiplDeviceMap?> _readMap(_Run run, NodeConfigRecord rec, int unicast, int pagesEstimate) async {
    var totalAdjusted = false;
    // a second round when the pages do not fit together (the node changed between two pages) or
    // the map CRC fails
    for (var round = 0; round < 2; round++) {
      final doneBefore = run.done;
      final page0 = await _mapPage(run, unicast, 0);
      if (page0 == null) return null;
      final pages = page0.header.pages;
      if (!totalAdjusted) {
        run.total += pages - pagesEstimate;
        totalAdjusted = true;
      }
      run.stepDone(ConfigStep.map);
      final cached = KiplMapAssembler.withCachedPages(page0, rec.mapPages);
      if (cached != null) {
        if (pages > 1) {
          log('CONFIG', 'node ${run.uuid}: map CRC ${kiplCrcHex(page0.header.mapCrc)} cached - '
              '${pages - 1} more pages not read');
          run.stepDone(ConfigStep.map, pages - 1);
        }
        await store.noteMap(run.uuid, cached);
        return cached;
      }
      final assembler = KiplMapAssembler()..add(page0);
      var fits = true;
      for (final p in assembler.missingPages) {
        final page = await _mapPage(run, unicast, p);
        if (page == null) return null;
        if (!assembler.add(page)) {
          fits = false;
          break;
        }
        run.stepDone(ConfigStep.map);
      }
      final map = fits ? assembler.build() : null;
      if (map != null) {
        await store.noteMap(run.uuid, map);
        return map;
      }
      log('CONFIG', 'node ${run.uuid}: MAP pages do not fit together (${assembler.problem.name}) - reading again');
      run.done = doneBefore; // the pages are read again
    }
    return null;
  }

  /// C-10.6: the composition's layout must be the one the node runs.
  void _checkLayout(String uuid, KiplComposition comp, KiplDeviceMap? map) {
    if (map == null) return;
    final header = map.header;
    if (!comp.matchesMap(map)) {
      final hash = comp.layoutHash();
      log(
          'CONFIG',
          'node $uuid: MISMATCH - composition layout ${hash == null ? 'unknown' : kiplCrcHex(hash)}, '
              'node runs ${kiplCrcHex(header.runningHash)}');
      throw const _Stopped(ConfigStop.layoutMismatch);
    }
    if (header.stale) {
      log(
          'CONFIG',
          'node $uuid: STALE - the program changed the device list (running ${kiplCrcHex(header.runningHash)}, '
              'program ${kiplCrcHex(header.programHash)}): re-add the panel');
    }
    if (header.dropped) log('CONFIG', 'node $uuid: DROPPED - more than $kMaxDeviceElements devices');
    if (!header.firmwareAtLeastMin) log('CONFIG', 'node $uuid: firmware ${header.firmwareVersion} is older than 0.6.0');
  }

  /// final-1 (review_apps_final 1): a board provisioned under V0.6.x and flashed to V0.7.0 by wire stays in the
  /// network with the same device list (no MISMATCH), but element 0 gained the Scene Server and the Scene Setup
  /// Server. The phone kept the composition of the provisioning, so they were never bound, and mesh scenes and the
  /// Input Module's scene buttons did nothing on that board.
  ///
  /// The composition is read again when the MAP's firmware differs from the one recorded ([kNoteFirmware]), or -
  /// a record without one - when it is [kKiplFirmwareScenes] or later and the composition has no Scene Server.
  /// Not when step 1 of this run read it. Returns the new composition (the caller binds what is new), or null:
  /// nothing to read, or no answer (the firmware is then not recorded, so the next connect tries again).
  Future<KiplComposition?> _recheckFirmware(
      _Run run, NodeConfigRecord rec, int unicast, KiplComposition comp, KiplDeviceMap map) async {
    final firmware = map.header.firmwareVersion;
    final noted = rec.notes[kNoteFirmware];
    final recorded = noted is String ? noted : null;
    final hasScene = comp.elements.any((e) => e.sigModels.contains(kSigSceneServer));
    final changed = recorded != null
        ? recorded != firmware
        : !hasScene && compareFirmware(map.header.firmware, kKiplFirmwareScenes) >= 0;
    if (!changed || run.compositionRead) {
      rec.notes[kNoteFirmware] = firmware;
      return null;
    }
    final change = '${recorded ?? 'unknown'} -> $firmware';
    log('CONFIG', 'node ${run.uuid}: firmware $change${recorded == null ? ' (no Scene Server in the stored composition)' : ''}'
        ' - Composition Data Get');
    // the library replaces the node's elements with the answer's (ProvisionedMeshNode.setCompositionData): the
    // groups the OnOff Servers are subscribed to are taken first
    final groups = <int>{
      for (final e in comp.elements)
        if (!(comp.isKiplLayout1 && e.index == 0)) ...?e.subscriptions[kSigGenericOnOffServer],
    }.where(_isGroupAddress).toList()
      ..sort();
    KiplComposition? fresh;
    for (var t = 0; fresh == null && t < kPolicyCompositionGet.tries; t++) {
      final got = await _attempt(run, () => requests.compositionDataGet(unicast, kPolicyCompositionGet.timeout));
      if (got != null) fresh = await loadComposition(run.uuid);
    }
    if (fresh == null) {
      log('CONFIG', 'node ${run.uuid}: firmware $change: no composition - asked again at the next connect');
      return null;
    }
    rec.notes[kNoteFirmware] = firmware;
    final due = <String>{..._sceneGroupsDue(rec)};
    for (final e in fresh.elements) {
      if (!e.sigModels.contains(kSigSceneServer)) continue;
      final before = [
        for (final o in comp.elements)
          if (o.index == e.index) ...?o.subscriptions[kSigSceneServer],
      ];
      for (final g in groups) {
        if (!before.contains(g)) due.add(_sceneGroupKey(e.index, g));
      }
    }
    if (due.isEmpty) {
      rec.notes.remove(kNoteSceneGroupsDue);
    } else {
      rec.notes[kNoteSceneGroupsDue] = due.toList();
    }
    run.firmwareChange = change;
    return fresh;
  }

  static String _sceneGroupKey(int elementIndex, int group) => '$elementIndex/${group.toRadixString(16).padLeft(4, '0')}';

  /// The due Scene Server subscriptions of [rec] ([kNoteSceneGroupsDue]).
  static List<String> _sceneGroupsDue(NodeConfigRecord rec) {
    final raw = rec.notes[kNoteSceneGroupsDue];
    return raw is List ? [for (final k in raw) if (k is String) k] : const [];
  }

  /// final-1: Config Model Subscription Add of every due group to its element's Scene Server (4 s x 3). An entry
  /// goes once the node answered (0x00, or a refusal: logged); without an answer it waits for the next run.
  Future<void> _subscribeSceneGroups(_Run run, NodeConfigRecord rec, int unicast, KiplComposition comp) async {
    final due = _sceneGroupsDue(rec);
    if (due.isEmpty) return;
    final left = List.of(due);
    for (final key in due) {
      final parts = key.split('/');
      final element = parts.length == 2 ? int.tryParse(parts[0]) : null;
      final group = parts.length == 2 ? int.tryParse(parts[1], radix: 16) : null;
      final scene = element != null &&
          comp.elements.any((e) => e.index == element && e.sigModels.contains(kSigSceneServer));
      if (group == null || element == null || !scene) {
        log('CONFIG', 'node ${run.uuid}: Scene Server subscription $key dropped - no such Scene Server');
      } else {
        final address = _elementAddress(comp, unicast, element);
        int? status;
        for (var t = 0; t < kPolicySubscriptionAdd.tries && status == null; t++) {
          status = await _attempt(run,
              () => requests.subscriptionAdd(unicast, address, kSigSceneServer, group, kPolicySubscriptionAdd.timeout));
        }
        if (status == null) continue; // no answer: the next run sends it again
        if (status == kStatusSuccess) {
          run.sceneGroupsJoined.add(meshHex(group));
        } else {
          log('CONFIG', 'node ${run.uuid}: Scene Server ${meshHex(address)} + ${meshHex(group)} refused with '
              '${meshHex(status, 2)}');
        }
      }
      left.remove(key);
      rec.notes[kNoteSceneGroupsDue] = List.of(left);
      await _save(rec);
    }
    if (left.isEmpty) {
      rec.notes.remove(kNoteSceneGroupsDue);
      await _save(rec);
    }
    if (run.firmwareChange == null && run.sceneGroupsJoined.isNotEmpty) {
      log('CONFIG', 'node ${run.uuid}: Scene Server subscribed to ${run.sceneGroupsJoined.join(', ')}');
    }
  }

  /// final-1: the log line of a composition read again ("composition read again, Scene models bound ...").
  String _upgradeSummary(_Run run, NodeConfigRecord rec) {
    final added = run.newModels;
    final bound = [for (final m in added) if (rec.isBound(m.elementIndex, m.modelId)) m];
    final scenesOnly = added.isNotEmpty &&
        added.every((m) => m.modelId == kSigSceneServer || m.modelId == kSigSceneSetupServer);
    String names(List<KiplModelRef> models) =>
        [for (final m in models) 'element ${m.elementIndex} ${meshHex(m.modelId)}'].join(', ');
    final bindText = added.isEmpty
        ? 'no new model'
        : bound.length == added.length
            ? '${scenesOnly ? 'Scene models' : 'new models'} bound (${names(added)})'
            : '${bound.length} of ${added.length} new models bound (${names(added)})';
    final joined = run.sceneGroupsJoined;
    final left = _sceneGroupsDue(rec);
    return 'composition read again, $bindText'
        '${joined.isEmpty ? '' : ', Scene Server subscribed to ${joined.join(', ')}'}'
        '${left.isEmpty ? '' : ', ${left.length} Scene Server subscription(s) wait for the next connect'}';
  }

  /// Step 6 for one bound model. True when it publishes to this phone or to another phone.
  Future<bool> _publish(
      _Run run, NodeConfigRecord rec, int unicast, KiplComposition comp, KiplModelRef model, int own) async {
    switch (rec.publicationState(model.elementIndex, model.modelId, own)) {
      case KiplPublicationState.ours:
        return true;
      case KiplPublicationState.foreign:
        final other = rec.publication(model.elementIndex, model.modelId)?.publishAddress ?? 0;
        log('CONFIG', 'node ${run.uuid}: $model publishes to ${meshHex(other)} - key presses go to another phone');
        run.foreignPublications.add(model);
        return true;
      case KiplPublicationState.unknown:
      case KiplPublicationState.none:
      case KiplPublicationState.failed:
        break;
    }
    final address = _elementAddress(comp, unicast, model.elementIndex);
    final retransmit = publishRetransmitFor(comp);
    for (var t = 0; t < kPolicyPublicationSet.tries; t++) {
      final reply = await _attempt(
          run,
          () => requests.publicationSet(unicast, address, model.modelId, own, kPolicyPublicationSet.timeout,
              retransmitCount: retransmit));
      if (reply == null) continue;
      if (reply.isSuccess && reply.publishAddress != own) {
        // a success that does not echo our address is not a success (C-10.1); not recorded
        log('CONFIG', 'node ${run.uuid}: $model publication echoed ${meshHex(reply.publishAddress)}, not ours');
        continue;
      }
      // 1.9.0 (L-3): the count the node echoed (the one sent when the plugin does not say)
      await store.notePublicationStatus(run.uuid, model.elementIndex, model.modelId, reply.statusCode,
          publishAddress: reply.publishAddress,
          retransmit: reply.retransmitCount >= 0 ? reply.retransmitCount : retransmit);
      if (reply.isSuccess) return true;
      log('CONFIG', 'node ${run.uuid}: $model publication status ${meshHex(reply.statusCode, 2)}');
      if (!_transient(reply.statusCode)) break;
      await Future<void>.delayed(retryWait);
    }
    run.failedPublications.add(model);
    return false;
  }

  /// Step 7, KIPL: STATES GET page 0 (and the next pages, should a node ever have them).
  Future<KiplStatesPage?> _readStates(_Run run, int unicast) async {
    KiplStatesPage? first;
    var page = 0;
    var pages = 1;
    while (page < pages) {
      KiplStatesPage? decoded;
      for (var t = 0; t < kPolicyStatesGet.tries && decoded == null; t++) {
        final p = page;
        final params = await _attempt(run, () => requests.statesGet(unicast, p, kPolicyStatesGet.timeout));
        if (params != null) decoded = KiplStatesPage.decode(params);
      }
      if (decoded == null) return first;
      first ??= decoded;
      pages = decoded.pages;
      page++;
    }
    return first;
  }

  /// Step 7, TRF-02 Input Node (1.2.0): INFO_GET (3 s x 3) once the vendor model is bound; true when
  /// INFO_STATUS came (the answer also reaches the app's input node service on the vendor stream).
  Future<bool> _readInputInfo(_Run run, int unicast) async {
    for (var t = 0; t < kPolicyStatesGet.tries; t++) {
      final params = await _attempt(
          run,
          () => requests.vendorRequest(unicast, kOpInInfoGet, const [],
              answerOpcode: kOpInInfoStatus, timeout: kPolicyStatesGet.timeout, modelId: kInputVendorModelId));
      if (params != null) return true;
    }
    return false;
  }

  /// Step 7, generic node: one Get per bound OnOff / Level server; true when any answered.
  Future<bool> _readGeneric(_Run run, NodeConfigRecord rec, KiplComposition comp) async {
    var answered = false;
    final unicast = rec.unicast;
    for (final model in modelsToConfigure(comp)) {
      // 1.2.0: only the Generic servers (a node may now also have Scene Servers bound)
      if (model.modelId != kSigGenericOnOffServer && model.modelId != kSigGenericLevelServer) continue;
      if (!rec.isBound(model.elementIndex, model.modelId)) continue;
      final address = _elementAddress(comp, unicast, model.elementIndex);
      final Object? reply = model.modelId == kSigGenericOnOffServer
          ? await _attempt(run, () => requests.onOffGet(address, kPolicyStatesGet.timeout))
          : await _attempt(run, () => requests.levelGet(address, kPolicyStatesGet.timeout));
      answered = answered || reply != null;
    }
    return answered;
  }
}
