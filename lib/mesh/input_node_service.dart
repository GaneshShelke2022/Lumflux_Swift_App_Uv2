// input_node_service.dart - Lumflux Swift 1.2.0: everything the app knows and does about its TRF-02 Input
// Nodes (Input_Node_Design.md section 5).
//
//   - which nodes are input nodes (composition header PID 0x0301), by UUID and unicast;
//   - the live picture of each node from what it sends to this phone: STATE_STATUS (channel values,
//     LINK_DOWN), EVENT_NOTIFY (events; a gap in seq = lost notifications), Sensor Status of its
//     elements 1..12, INFO_STATUS, DIAG_STATUS;
//   - a cache of its tables (channel configurations, mappings, rules), filled by reads and by every
//     CFG / MAP / RULE STATUS seen, persisted (Hive box kipl_input_nodes_v1) - the mesh scenes use it to
//     warn before deleting a scene a mapping or rule recalls, and the backup carries it;
//   - the operations of the input node screens (set-up with read-back, test, log, diagnostics, factory
//     reset, copy mappings, default group, sensor publication, restore from a backup);
//   - live polling (STATE_GET every 3 s while a screen shows the node) and alerts (rule firings and door /
//     motion edges) for the app to show while connected.
//
// Pure Dart on MeshRequests (+ ChangeNotifier): runs in `flutter test` against FakeMeshRequests.
//
// 1.6.0 (ADIO_V020_design.md, the AD IO Module = TRF02-ESP-IO 0.2.0):
//   - the node's firmware from INFO_STATUS / DIAG_STATUS, kept with its cache (key 'fw'): what it is (AD IO Module
//     from 0.2.0 - before an answer, its name KIPL-IO- - else Input module, C-IO.1) and what it can do (rules on
//     digital channels C-IO.3, IDENTIFY C-IO.4); a 0.1.0 node is asked and shown exactly as before;
//   - [InputNodeService.identify] (C-IO.4): IDENTIFY, "needs firmware 0.2.0" without an answer - nothing is sent to
//     a node known as 0.1.x;
//   - [InputNodeService.setUpPresence] (C-IO.3): the presence recipe written step by step - the channel set-up first
//     and read back (CFG_GET), then rule 0 and rule 1, each read back (RULE_GET; spec 7.2) - since 0.2.0 clears the
//     rules of a channel whose acquisition class a CFG_SET changes (review M2; saveChannel's cache follows that); a
//     step after a failed one is not written. [InputNodeService.testPresence] runs rule 0 / rule 1 with TEST.
//   - 1.6.0 review fixes (23-Oct): M1 - the OFF rule (slot 1) is written before the ON rule (slot 0), and an ON rule
//     sent but not confirmed is deleted again (RULE_SET 0 empty): a half-written set-up can only switch off; m5 - a
//     class-changing saveChannel on a KIPL-IO- node whose firmware is not known yet leaves its rules "not read"; the
//     input keeps its own name (CFG_GET first when the cache does not know it).
// 1.8.0 (GWE_V093_design.md L-93.2, L-93.4, L-93.5): [InputNodeService.setUpRoomInput] writes the two-way switch, door
// contact and balcony door recipes in the presence set-up's way (firmware first - 0.4.0 or nothing is written - then the
// input set-up, then every mapping slot and rule, each read back); [InputNodeService.roomFirmware] / [firmwareOf] gate
// the room codes and the AD IO's room link.
// 1.8.0 review fix (L180-1): [InputNodeService.linkEpoch] / [InputNodeState.firmwareEpoch] - firmwareOf(fresh: true)
// asks again a firmware older than 0.4.0 or not heard since the last connect; [InputNodeService.noteNode] lists a module
// just provisioned before the next tile rebuild does.
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-7): the live poll runs every 15 s (was 3 s: a 6-segment
// answer of all 12 channels every 3 s took about 18 % of the AD IO's radio queue, ahead of its room messages - lumflux
// F8), asks only the channels the page on top shows ([InputNodeService.startLive] channels: one on a channel page), and
// runs at once when an EVENT_NOTIFY sequence gap says notifications were lost; EVENT_NOTIFY carries every edge.
// 1.9.0 review fix (30-Oct-2026, review lumflux_190 L190-10): the client and sensor publications record the Publish
// Retransmit count they were set with (1) - the diagnostics page said "retransmit count 1 (before 1.9.0)" for them.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import 'input_node_contract.dart';
import 'input_node_requests.dart';
import 'kipl_contract.dart' show kInputPublishRetransmitCount;
import 'mesh_requests.dart';
import 'node_config_store.dart';
import 'sensor_data.dart';

/// Hive box of the Input Node cache.
const String kInputNodeBoxName = 'kipl_input_nodes_v1';

/// The dashboard refreshes the channel states this often while it is open. 1.9.0 (L-7): 15 s (was 3 s) - every edge
/// comes as an EVENT_NOTIFY, and a lost one (a sequence gap) is polled for at once.
const Duration kInputLivePollEvery = Duration(seconds: 15);

/// One live poll (single attempt, the link session's poll timeout).
const Duration kInputLivePollTimeout = Duration(seconds: 2);

/// Live notifications kept per node for the event log screen.
const int kInputLiveEventsKept = 100;

/// NodeConfigRecord notes the service writes.
const String kNoteInputGroup = 'inputGroup'; //          int: group the clients publish to (0 = none)
const String kNoteInputSensorPub = 'inputSensorPub'; //  bool: Sensor Servers publish to this phone

/// Storage of the cache (Hive box in the app, a Map in the tests).
abstract class InputNodeBackend {
  Iterable<String> get keys;
  Map<dynamic, dynamic>? read(String key);
  Future<void> write(String key, Map<String, dynamic> value);
  Future<void> remove(String key);
}

class MapInputNodeBackend implements InputNodeBackend {
  MapInputNodeBackend([Map<String, Map<dynamic, dynamic>>? data]) : data = data ?? {};
  final Map<String, Map<dynamic, dynamic>> data;

  @override
  Iterable<String> get keys => data.keys;

  @override
  Map<dynamic, dynamic>? read(String key) => data[key];

  @override
  Future<void> write(String key, Map<String, dynamic> value) async => data[key] = value;

  @override
  Future<void> remove(String key) async => data.remove(key);
}

class HiveInputNodeBackend implements InputNodeBackend {
  HiveInputNodeBackend(this.box);
  final Box<Map> box;

  static Future<HiveInputNodeBackend> open() async => HiveInputNodeBackend(await Hive.openBox<Map>(kInputNodeBoxName));

  @override
  Iterable<String> get keys => box.keys.whereType<String>();

  @override
  Map<dynamic, dynamic>? read(String key) => box.get(key);

  @override
  Future<void> write(String key, Map<String, dynamic> value) => box.put(key, value);

  @override
  Future<void> remove(String key) => box.delete(key);
}

/// What the app knows live about one source (channel 0..11 or RF 12..17).
class InputSourceLive {
  /// From STATE_STATUS.
  InputChannelState? state;
  DateTime? stateAt;

  /// From a Sensor Status of the channel's element.
  SensorReading? sensor;
  DateTime? sensorAt;

  /// The last EVENT_NOTIFY of this source.
  InputEventNotify? lastEvent;
  DateTime? lastEventAt;
}

/// One event as the log screen shows it.
class InputEventRecord {
  const InputEventRecord({
    required this.source,
    required this.event,
    required this.action,
    required this.result,
    required this.scene,
    required this.at,
    this.uptimeS,
    this.seq,
    this.live = false,
  });

  final int source;
  final int event;
  final int action;
  final int result;
  final int scene;

  /// Wall-clock time: received time (live) or the read time minus the entry's age (log).
  final DateTime at;

  /// The node's uptime at the event (log entries), null for live notifications.
  final int? uptimeS;

  /// EVENT_NOTIFY sequence number (live notifications).
  final int? seq;

  final bool live;

  factory InputEventRecord.fromNotify(InputEventNotify n, DateTime at) => InputEventRecord(
      source: n.source, event: n.event, action: n.action, result: n.result, scene: n.scene, at: at, seq: n.seq, live: true);

  factory InputEventRecord.fromLog(InputLogEntry e, {required DateTime readAt, required int uptimeNowS}) =>
      InputEventRecord(
        source: e.source,
        event: e.event,
        action: e.action,
        result: e.result,
        scene: e.scene,
        at: readAt.subtract(Duration(seconds: e.ageS)),
        uptimeS: e.uptimeAt(uptimeNowS),
      );

  String get text => '${inputSourceName(source)}: ${inputEventName(event)}'
      '${action == kInActionNone ? '' : ' -> ${inputActionName(action, rule: isRuleEvent(event))}'}'
      '${scene != 0 && action == kInActionSceneRecall ? ' $scene' : ''}'
      '${action == kInActionNone && result == kInResultNoAction ? '' : ' (${inputResultText(result)})'}';
}

/// An alert while connected: a rule fired, or a door / motion sensor changed.
class InputAlert {
  const InputAlert(this.uuid, this.notify, this.at, this.text);
  final String uuid;
  final InputEventNotify notify;
  final DateTime at;
  final String text;

  @override
  String toString() => 'InputAlert($uuid: $text)';
}

/// 1.6.0 (C-IO.4): what an IDENTIFY gave.
enum InputIdentifyOutcome {
  /// IDENTIFY_STATUS OK: the LED blinks for [InputIdentifyResult.seconds].
  ok,

  /// IDENTIFY_STATUS with another status.
  refused,

  /// Firmware 0.1.x known (nothing sent), or no answer after 2 x 3 s.
  needsFirmware,

  /// No proxy link.
  noLink,
}

class InputIdentifyResult {
  const InputIdentifyResult(this.outcome, {this.status, this.firmware});
  final InputIdentifyOutcome outcome;
  final InputIdentifyStatus? status;

  /// The firmware the node is known by when it was asked nothing (needsFirmware without a request).
  final List<int>? firmware;

  bool get ok => outcome == InputIdentifyOutcome.ok;
  int get seconds => status?.seconds ?? 0;

  /// The toast text for module [name].
  String text(String name) => switch (outcome) {
        InputIdentifyOutcome.ok => status!.seconds == 0
            ? '$name: identify stopped.'
            : '$name: its status LED blinks for ${status!.seconds} s.',
        InputIdentifyOutcome.refused => '$name refused identify (${inputStatusText(status!.status)}).',
        InputIdentifyOutcome.needsFirmware => firmware != null
            ? '$name has firmware ${firmware!.join('.')}. Identify needs firmware 0.2.0 or later.'
            : '$name did not answer. Identify needs firmware 0.2.0 or later.',
        InputIdentifyOutcome.noLink => 'Not connected to the mesh yet.',
      };

  @override
  String toString() => 'InputIdentifyResult(${outcome.name}${status == null ? '' : ', $status'})';
}

/// 1.6.0 (C-IO.3): one write of the presence set-up - its SET result (null = not written: an earlier step failed)
/// and the read-back after all writes (true = the node holds the recipe's record, false = other values, null = not
/// read / no answer).
class PresenceStep {
  const PresenceStep(this.what, this.write, this.readBack, {this.okText = 'saved and read back', this.safety = false});
  final String what;
  final InputSetResult<Object>? write;
  final bool? readBack;

  /// The text of a step that worked.
  final String okText;

  /// Review fix M1: the clean-up after a half-written set-up (the ON rule deleted again), not a step of the recipe.
  final bool safety;

  bool get ok => (write?.ok ?? false) && readBack == true;

  String get text {
    final w = write;
    if (w == null) return 'not written (an earlier step failed)';
    if (!w.ok) return w.text;
    if (readBack == null) return 'saved, but not read back (no answer)';
    return readBack! ? okText : 'saved, but the module holds other values';
  }
}

/// 1.6.0 (C-IO.3): the outcome of [InputNodeService.setUpPresence]. Steps: the input set-up, rule 2 (OFF), rule 1
/// (ON) - in the order written - and, review fix M1, a safety step when rule 1 had to be deleted again.
class PresenceSetupResult {
  PresenceSetupResult({this.recipe, List<PresenceStep>? steps, this.problem}) : steps = steps ?? const [];

  /// What was written (null when nothing could be built: the firmware is not known).
  final PresenceRecipe? recipe;
  final List<PresenceStep> steps;

  /// Why nothing was written, or null.
  final String? problem;

  bool get ok => problem == null && steps.length == 3 && steps.every((s) => s.ok);
}

/// 1.8.0: the outcome of [InputNodeService.setUpRoomInput] - the input set-up, then each mapping slot and rule that
/// had to be written (one the module held already as the recipe says is not written again), in the order written.
class RoomInputSetupResult {
  RoomInputSetupResult({this.recipe, List<PresenceStep>? steps, this.problem}) : steps = steps ?? const [];

  final RoomInputRecipe? recipe;
  final List<PresenceStep> steps;
  final String? problem;

  bool get ok => problem == null && steps.isNotEmpty && steps.every((s) => s.ok);
}

/// Everything known about one Input Node.
class InputNodeState {
  InputNodeState(this.uuid, this.unicast) : live = List.generate(kInputSources, (_) => InputSourceLive());

  final String uuid;
  int unicast;

  InputInfoStatus? info;
  DateTime? infoAt;
  InputDiagStatus? diag;
  DateTime? diagAt;

  /// 1.6.0: the node's firmware (INFO_STATUS or DIAG_STATUS, the last one heard; kept with the cache), null while
  /// it never answered.
  List<int>? firmware;

  /// 1.8.0 review fix (L180-1): the link epoch ([InputNodeService.linkEpoch]) [firmware] was last heard in; -1 = it
  /// comes from the cache only (heard before this app start).
  int firmwareEpoch = -1;

  /// 1.6.0: firmware 0.2.0 or later known (rules on digital channels, IDENTIFY, the 0.2.0 factory set-up).
  bool get adioFirmware => isAdioFirmware(firmware);

  /// 1.6.0 (C-IO.1): shown as an AD IO Module - its firmware decides once known, before that its [name].
  bool isAdio({String? name}) => isAdioModule(firmware: firmware, name: name);

  /// The cached tables (persisted).
  InputNodeTables tables = InputNodeTables();
  DateTime? tablesReadAt;

  /// Tables of an imported backup, waiting to be written to the node (persisted).
  InputNodeTables? pendingRestore;

  final List<InputSourceLive> live;

  /// The last EVENT_NOTIFY seq, and notifications lost since this phone listens.
  int? lastSeq;
  int lostNotifications = 0;

  /// Live notifications, newest last.
  final List<InputEventRecord> events = [];

  /// The channel configuration of [index] if it was read.
  InputChannelConfig? configOf(int index) => index < kInputChannels ? tables.channels[index] : null;

  /// The element address of channel [ch] (elements 1..12).
  int elementOf(int ch) => unicast + 1 + ch;
}

/// See the file header.
class InputNodeService extends ChangeNotifier {
  InputNodeService({
    required this.requests,
    required this.configStore,
    required this.backend,
    this.log = meshLogNothing,
    this.linkUp,
    DateTime Function()? now,
    this.pollEvery = kInputLivePollEvery,
    this.pollTimeout = kInputLivePollTimeout,
    InputNodeRequests? input,
  })  : _now = now ?? DateTime.now,
        input = input ?? InputNodeRequests(requests, log: log) {
    _subs = [
      requests.vendorMessages.listen(_onVendor),
      requests.sigStatuses.listen(_onSig),
    ];
  }

  final MeshRequests requests;
  final NodeConfigStore configStore;
  final InputNodeBackend backend;
  final MeshLogger log;
  final InputNodeRequests input;

  /// True while a proxy link is up (polls and operations skip otherwise). Null = always.
  bool Function()? linkUp;

  /// 1.8.0 review fix (L180-1): counts the proxy connects (MeshController adds one at each) - a firmware heard before
  /// the last connect may have changed since (an AD IO Module updated over the air).
  int linkEpoch = 0;

  final DateTime Function() _now;
  final Duration pollEvery;
  final Duration pollTimeout;

  late final List<StreamSubscription<Object?>> _subs;
  final Map<String, InputNodeState> _nodes = {};

  /// 1.9.0 (L-7): per node the pages that show it, in the order they opened - each the channels it shows ((first,
  /// count): count 0 = every channel from first); the last one (the page on top) is what the poll asks.
  final Map<String, List<(int, int)>> _liveViewers = {};
  final Set<String> _pollBusy = {};

  /// TESTs waiting for their notification: (node unicast, source, event) - no alert for those.
  final Set<(int, int, int)> _pendingTests = {};
  Timer? _pollTimer;
  final StreamController<InputAlert> _alerts = StreamController<InputAlert>.broadcast();
  bool _disposed = false;

  /// Alerts (rule firings, door / motion edges) as they arrive. A broadcast stream.
  Stream<InputAlert> get alerts => _alerts.stream;

  /// Every known Input Node.
  Iterable<InputNodeState> get nodes => _nodes.values;

  bool isInputNode(String uuid) => _nodes.containsKey(_key(uuid));

  InputNodeState? stateOf(String uuid) => _nodes[_key(uuid)];

  static String _key(String uuid) => uuid.replaceAll('-', '').toLowerCase().trim();

  InputNodeState? _byUnicast(int address) {
    for (final n in _nodes.values) {
      if (n.unicast == address) return n;
    }
    return null;
  }

  /// The node one of whose elements 0..12 is [address], with the element index.
  (InputNodeState, int)? _byElement(int address) {
    for (final n in _nodes.values) {
      final e = address - n.unicast;
      if (e >= 0 && e < kInputElementCount) return (n, e);
    }
    return null;
  }

  // =================================================================================================
  // The node list
  // =================================================================================================

  /// The input nodes of the network now: (uuid, unicast). Others are forgotten from memory (their cache
  /// stays until [forget]). Loads each node's cache from the backend the first time.
  void setNodes(Iterable<(String, int)> inputNodes) {
    final keep = <String>{};
    for (final (uuid, unicast) in inputNodes) {
      final key = _key(uuid);
      keep.add(key);
      final existing = _nodes[key];
      if (existing != null) {
        existing.unicast = unicast;
        continue;
      }
      final state = InputNodeState(key, unicast);
      _load(state);
      _nodes[key] = state;
    }
    _nodes.removeWhere((key, _) => !keep.contains(key));
    _notify();
  }

  /// 1.8.0 review fix (L180-1): input node [uuid] at [unicast] is known from now on, before the next [setNodes] lists it
  /// (a module just provisioned: its room link asks its firmware at once). The other nodes stay.
  void noteNode(String uuid, int unicast) {
    final key = _key(uuid);
    final existing = _nodes[key];
    if (existing != null) {
      existing.unicast = unicast;
      return;
    }
    final state = InputNodeState(key, unicast);
    _load(state);
    _nodes[key] = state;
    _notify();
  }

  void _load(InputNodeState state) {
    final raw = backend.read(state.uuid);
    if (raw == null) return;
    final tables = raw['tables'];
    if (tables is Map) state.tables = InputNodeTables.fromJson(tables);
    final readAt = raw['readAt'];
    if (readAt is String) state.tablesReadAt = DateTime.tryParse(readAt);
    final pending = raw['pendingRestore'];
    if (pending is Map) state.pendingRestore = InputNodeTables.fromJson(pending);
    // 1.6.0: the firmware last heard (an AD IO Module is shown as one before it answered again)
    final fw = raw['fw'];
    if (fw is List && fw.length == 3 && fw.every((b) => b is int)) state.firmware = List<int>.unmodifiable(fw.cast<int>());
  }

  Future<void> _save(InputNodeState state) => backend.write(state.uuid, {
        'v': 1,
        'uuid': state.uuid,
        'tables': state.tables.toJson(),
        if (state.tablesReadAt != null) 'readAt': state.tablesReadAt!.toIso8601String(),
        if (state.pendingRestore != null) 'pendingRestore': state.pendingRestore!.toJson(),
        if (state.firmware != null) 'fw': List<int>.of(state.firmware!),
      });

  /// 1.6.0: the firmware a node reported (INFO / DIAG); true when it changed (the cache is saved then).
  bool _noteFirmware(InputNodeState node, List<int> fw) {
    node.firmwareEpoch = linkEpoch;
    final old = node.firmware;
    if (old != null && old.length == fw.length && Iterable.generate(fw.length).every((i) => old[i] == fw[i])) {
      return false;
    }
    node.firmware = List<int>.unmodifiable(fw);
    log('INPUT', 'node ${node.uuid}: firmware ${fw.join('.')}'
        '${isAdioFirmware(fw) ? ' - AD IO Module (0.2.0 messages)' : ''}');
    return true;
  }

  /// The node was removed for good: its cache goes.
  Future<void> forget(String uuid) async {
    _nodes.remove(_key(uuid));
    await backend.remove(_key(uuid));
    _notify();
  }

  // =================================================================================================
  // What the nodes send
  // =================================================================================================

  void _onVendor(MeshVendorMessage m) {
    final node = _byUnicast(m.source);
    if (node == null || m.opcode < kOpInCfgGet || m.opcode > kOpInInfoStatus) return;
    final now = _now();
    var cacheChanged = false;
    switch (m.opcode) {
      case kOpInInfoStatus:
        final info = InputInfoStatus.decode(m.parameters);
        if (info != null) {
          node.info = info;
          node.infoAt = now;
          if (!info.matchesApp) log('INPUT', 'node ${node.uuid}: protocol ${info.protocol} / sizes differ from this app');
          cacheChanged = _noteFirmware(node, info.firmware);
        }
      case kOpInDiagStatus:
        final diag = InputDiagStatus.decode(m.parameters);
        if (diag != null) {
          node.diag = diag;
          node.diagAt = now;
          cacheChanged = _noteFirmware(node, diag.firmware);
        }
      case kOpInStateStatus:
        final s = InputStateStatus.decode(m.parameters);
        if (s != null) {
          for (var i = 0; i < s.count; i++) {
            final index = s.first + i;
            if (index < 0 || index >= kInputSources) continue;
            node.live[index]
              ..state = s.states[i]
              ..stateAt = now;
          }
        }
      case kOpInEventNotify:
        final n = InputEventNotify.decode(m.parameters);
        if (n != null) _onNotify(node, n, now);
      case kOpInCfgStatus:
        final s = InputCfgStatus.decode(m.parameters);
        if (s != null && s.ok && s.channel < kInputChannels) {
          node.tables.channels[s.channel] = s.config;
          cacheChanged = true;
        }
      case kOpInMapStatus:
        final s = InputMapStatus.decode(m.parameters);
        if (s != null && s.ok && s.source < kInputSources && s.slot < kInputMapsPerSource) {
          node.tables.mappings[s.source][s.slot] = s.mapping;
          cacheChanged = true;
        }
      case kOpInRuleStatus:
        final s = InputRuleStatus.decode(m.parameters);
        if (s != null && s.ok && s.channel < kInputChannels && s.index < kInputRulesPerChannel) {
          node.tables.rules[s.channel][s.index] = s.rule;
          cacheChanged = true;
        }
      default:
        break;
    }
    if (cacheChanged) unawaited(_save(node));
    _notify();
  }

  void _onNotify(InputNodeState node, InputEventNotify n, DateTime now) {
    final last = node.lastSeq;
    if (last != null) {
      final lost = lostNotifications(last, n.seq);
      // a seq far behind is a restart of the node (seq counts from its start), not 65 000 lost events
      if (lost > 0 && lost < 0x8000) {
        node.lostNotifications += lost;
        log('INPUT', 'node ${node.uuid}: $lost notification(s) lost before #${n.seq}');
        // 1.9.0 (L-7): a page that shows the node asks its states now (the lost edges changed them)
        if (_liveViewers.containsKey(node.uuid)) unawaited(pollNow(node.uuid));
      }
    }
    node.lastSeq = n.seq;
    if (n.source < kInputSources) {
      node.live[n.source]
        ..lastEvent = n
        ..lastEventAt = now;
    }
    node.events.add(InputEventRecord.fromNotify(n, now));
    if (node.events.length > kInputLiveEventsKept) node.events.removeAt(0);
    final alert = alertText(n, node.configOf(n.source));
    final isTest = _pendingTests.contains((node.unicast, n.source, n.event));
    if (alert != null && !isTest && !_alerts.isClosed) _alerts.add(InputAlert(node.uuid, n, now, alert));
  }

  void _onSig(MeshSigStatus s) {
    if (s.opcode != 0x52) return; // Sensor Status
    final found = _byElement(s.source);
    if (found == null || found.$2 == 0) return;
    final (node, element) = found;
    final values = parseMarshalledSensorData(s.parameters);
    if (values == null || values.isEmpty) {
      log('INPUT', 'node ${node.uuid}: malformed Sensor Status from element $element');
      return;
    }
    final v = values.first;
    node.live[element - 1]
      ..sensor = decodeSensorValue(v.propertyId, v.raw)
      ..sensorAt = _now();
    _notify();
  }

  /// The alert text of a notification, or null when it is not an alert: a rule firing (any channel), or an
  /// edge of a door / motion sensor (known from [config]).
  static String? alertText(InputEventNotify n, InputChannelConfig? config) {
    final name = (config != null && config.name.isNotEmpty) ? config.name : inputSourceName(n.source);
    if (isRuleEvent(n.event)) {
      final action = n.action == kInActionNone ? '' : ' - ${inputActionName(n.action, rule: true)}';
      return '$name: rule ${n.event - kInEventRule0 + 1} fired$action';
    }
    if (config == null || !config.isBinarySensor) return null;
    final on = n.event == kInEventOnEdge;
    if (n.event != kInEventOnEdge && n.event != kInEventOffEdge) return null;
    if (config.sensorType == kInSensorDoor) return '$name: door ${on ? 'opened' : 'closed'}';
    return '$name: ${on ? 'motion detected' : 'no motion'}';
  }

  // =================================================================================================
  // Live polling (while a screen shows a node)
  // =================================================================================================

  /// A screen shows node [uuid]: its states are asked every [pollEvery] (and once now). 1.9.0 (L-7): [first] / [count]
  /// - the channels (sources) the screen shows (count 0 = every channel from [first]: the module page; a channel page
  /// passes its own, count 1); the screen opened last decides what is asked.
  void startLive(String uuid, {int first = 0, int count = 0}) {
    final key = _key(uuid);
    _liveViewers.putIfAbsent(key, () => []).add((first, count));
    _pollTimer ??= Timer.periodic(pollEvery, (_) => _pollAll());
    unawaited(pollNow(key));
  }

  /// The screen of node [uuid] closed ([first] / [count] as it started).
  void stopLive(String uuid, {int first = 0, int count = 0}) {
    final key = _key(uuid);
    final views = _liveViewers[key];
    if (views != null) {
      final i = views.lastIndexOf((first, count));
      views.removeAt(i >= 0 ? i : views.length - 1);
      if (views.isEmpty) _liveViewers.remove(key);
    }
    if (_liveViewers.isEmpty) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  /// 1.9.0 (L-7): the channels a poll of node [uuid] asks - those of the screen on top ((0, 0) = every channel).
  (int, int) liveChannelsOf(String uuid) {
    final views = _liveViewers[_key(uuid)];
    return views == null || views.isEmpty ? (0, 0) : views.last;
  }

  bool get isPolling => _pollTimer != null;

  void _pollAll() {
    for (final key in List.of(_liveViewers.keys)) {
      unawaited(pollNow(key));
    }
  }

  /// One STATE_GET of every channel (single attempt; skipped while one is running or the link is down). 1.9.0 (L-7): of
  /// the channels the screen on top shows ([liveChannelsOf]).
  Future<bool> pollNow(String uuid) async {
    final node = stateOf(uuid);
    if (node == null || _pollBusy.contains(node.uuid)) return false;
    if (!(linkUp?.call() ?? true)) return false;
    final (first, count) = liveChannelsOf(node.uuid);
    _pollBusy.add(node.uuid);
    try {
      final p = await requests.vendorRequest(node.unicast, kOpInStateGet, inStateGetParams(first, count),
          answerOpcode: kOpInStateStatus,
          match: (p) => p.isNotEmpty && p[0] == first,
          timeout: pollTimeout,
          modelId: kInputVendorModelId);
      return p != null; // the answer is taken by _onVendor
    } on MeshLinkDownException {
      return false;
    } finally {
      _pollBusy.remove(node.uuid);
    }
  }

  // =================================================================================================
  // Operations of the screens
  // =================================================================================================

  InputNodeState _require(String uuid) {
    final node = stateOf(uuid);
    if (node == null) throw StateError('$uuid is not an input node of this network');
    return node;
  }

  Future<InputInfoStatus?> readInfo(String uuid) => input.infoGet(_require(uuid).unicast);

  Future<InputDiagStatus?> readDiag(String uuid) => input.diagGet(_require(uuid).unicast);

  /// Reads every table of the node into the cache (persisted).
  Future<InputNodeTables> readTables(String uuid, {InputProgress? progress}) async {
    final node = _require(uuid);
    final t = await input.readTables(node.unicast, progress: progress);
    // keep what was cached for entries that did not answer this time
    for (var ch = 0; ch < kInputChannels; ch++) {
      t.channels[ch] ??= node.tables.channels[ch];
      for (var r = 0; r < kInputRulesPerChannel; r++) {
        t.rules[ch][r] ??= node.tables.rules[ch][r];
      }
    }
    for (var s = 0; s < kInputSources; s++) {
      for (var i = 0; i < kInputMapsPerSource; i++) {
        t.mappings[s][i] ??= node.tables.mappings[s][i];
      }
    }
    node.tables = t;
    node.tablesReadAt = _now();
    await _save(node);
    _notify();
    return t;
  }

  /// Reads the channel configurations only (the dashboard needs names, types and units).
  Future<void> readChannels(String uuid) async {
    final node = _require(uuid);
    for (var ch = 0; ch < kInputChannels; ch++) {
      final s = await input.cfgGet(node.unicast, ch);
      if (s != null && s.ok) node.tables.channels[ch] = s.config;
    }
    await _save(node);
    _notify();
  }

  /// Reads the 4 mappings of [source] (the mapping editor).
  Future<void> readMappings(String uuid, int source) async {
    final node = _require(uuid);
    for (var slot = 0; slot < kInputMapsPerSource; slot++) {
      final s = await input.mapGet(node.unicast, source, slot);
      if (s != null && s.ok) node.tables.mappings[source][slot] = s.mapping;
    }
    await _save(node);
    _notify();
  }

  /// Reads the 4 rules of channel [ch] (the rule editor).
  Future<void> readRules(String uuid, int ch) async {
    final node = _require(uuid);
    for (var r = 0; r < kInputRulesPerChannel; r++) {
      final s = await input.ruleGet(node.unicast, ch, r);
      if (s != null && s.ok) node.tables.rules[ch][r] = s.rule;
    }
    await _save(node);
    _notify();
  }

  /// [name]: the node's stored / advertised name (1.6.0: a KIPL-IO- node whose firmware is not known yet may be a
  /// 0.2.0 one that clears the rules of a channel whose class changes).
  Future<InputSetResult<InputChannelConfig>> saveChannel(String uuid, int ch, InputChannelConfig cfg,
      {String? name}) async {
    final node = _require(uuid);
    final before = node.tables.channels[ch];
    final r = await input.cfgSet(node.unicast, ch, cfg);
    if (r.answered && r.status == kInStatusOk) {
      node.tables.channels[ch] = r.stored;
      // 1.6.0 (C-IO.3, review M2): firmware 0.2.0 clears the 4 rules of a channel whose acquisition class changed
      // (none / digital pin / analog) - the cache says so; an unknown former class: the rules are "not read".
      // Review fix m5: a node not answered yet but named KIPL-IO- may have cleared them - "not read" too.
      final stored = r.stored;
      final maybeAdio = node.firmware == null && isAdioName(name);
      if ((node.adioFirmware || maybeAdio) && stored != null && before?.acquisitionClass != stored.acquisitionClass) {
        for (var i = 0; i < kInputRulesPerChannel; i++) {
          node.tables.rules[ch][i] = (before == null || maybeAdio) ? null : InputRule.empty();
        }
      }
    }
    await _save(node);
    _notify();
    return r;
  }

  Future<InputSetResult<InputMapping>> saveMapping(String uuid, int source, int slot, InputMapping map) async {
    final node = _require(uuid);
    final r = await input.mapSet(node.unicast, source, slot, map);
    if (r.answered && r.status == kInStatusOk) node.tables.mappings[source][slot] = r.stored;
    await _save(node);
    _notify();
    return r;
  }

  Future<InputSetResult<InputRule>> saveRule(String uuid, int ch, int index, InputRule rule) async {
    final node = _require(uuid);
    final r = await input.ruleSet(node.unicast, ch, index, rule);
    if (r.answered && r.status == kInStatusOk) node.tables.rules[ch][index] = r.stored;
    await _save(node);
    _notify();
    return r;
  }

  /// Copies the 4 mapping slots of [from] to [to] (events that [to] cannot produce are copied as they
  /// are: the caller checks with [mappingEventsFor]). Returns the slots that failed.
  Future<List<String>> copyMappings(String uuid, int from, int to) async {
    final node = _require(uuid);
    final failed = <String>[];
    for (var slot = 0; slot < kInputMapsPerSource; slot++) {
      final m = node.tables.mappings[from][slot] ?? InputMapping.empty();
      final r = await saveMapping(uuid, to, slot, m.copy());
      if (!r.ok) failed.add('slot ${slot + 1}: ${r.text}');
    }
    return failed;
  }

  /// TEST (simulate an event of [source]); the outcome follows as EVENT_NOTIFY.
  Future<InputTestStatus?> test(String uuid, int source, int event) => input.test(_require(uuid).unicast, source, event);

  /// TEST, then the EVENT_NOTIFY the node sends for it (contract change 17-Oct-2026: always one, with the
  /// real event code and the action's real result). The notification is null when none came within [wait]
  /// (the node's vendor model does not publish to this phone, or it was lost). A test notification raises
  /// no alert.
  Future<(InputTestStatus?, InputEventNotify?)> testAndReport(String uuid, int source, int event,
      {Duration wait = const Duration(seconds: 8)}) async {
    final node = _require(uuid);
    final key = (node.unicast, source, event);
    final waiter = AnswerWaiter<MeshVendorMessage>(requests.vendorMessages, (m) {
      if (m.source != node.unicast || m.opcode != kOpInEventNotify) return false;
      final n = InputEventNotify.decode(m.parameters);
      return n != null && n.source == source && n.event == event;
    });
    _pendingTests.add(key);
    try {
      final status = await input.test(node.unicast, source, event);
      if (status == null || !status.accepted) {
        waiter.cancel();
        return (status, null);
      }
      final m = await waiter.wait(wait);
      return (status, m == null ? null : InputEventNotify.decode(m.parameters));
    } catch (_) {
      waiter.cancel();
      rethrow;
    } finally {
      // the notification may be handled by _onNotify after the waiter: keep the mark a moment longer
      Timer(const Duration(seconds: 1), () => _pendingTests.remove(key));
    }
  }

  // ---- 1.6.0: the AD IO Module (ADIO_V020_design.md) ---------------------------------------------------

  /// 1.6.0 (C-IO.1): node [uuid] is shown as an AD IO Module ([name]: its stored / advertised name).
  bool isAdio(String uuid, {String? name}) => stateOf(uuid)?.isAdio(name: name) ?? false;

  /// 1.6.0 (C-IO.3): rules run on the channel [ch] of node [uuid] in its present set-up - every analog channel (as
  /// in 0.1.0), and from firmware 0.2.0 the digital channels too.
  bool rulesRunOn(String uuid, int ch) {
    final node = stateOf(uuid);
    final cfg = node?.configOf(ch);
    if (node == null || cfg == null || ch >= kInputChannels) return false;
    return cfg.isAnalog || (cfg.isDigital && node.adioFirmware);
  }

  /// 1.6.0 (C-IO.4): IDENTIFY [seconds] - the status LED blinks at 2 Hz. A node known as firmware 0.1.x is asked
  /// nothing ([InputIdentifyOutcome.needsFirmware] at once); no answer after 2 x 3 s is "needs firmware 0.2.0" too.
  Future<InputIdentifyResult> identify(String uuid, {int seconds = kInIdentifySeconds}) async {
    final node = _require(uuid);
    if (node.firmware != null && !node.adioFirmware) {
      log('INPUT', 'node ${node.uuid}: no IDENTIFY - firmware ${node.firmware!.join('.')} has none');
      return InputIdentifyResult(InputIdentifyOutcome.needsFirmware, firmware: node.firmware);
    }
    if (!(linkUp?.call() ?? true)) return const InputIdentifyResult(InputIdentifyOutcome.noLink);
    try {
      final s = await input.identify(node.unicast, seconds);
      if (s == null) {
        log('INPUT', 'node ${node.uuid}: no IDENTIFY_STATUS (firmware 0.1.0, or the node is off)');
        return const InputIdentifyResult(InputIdentifyOutcome.needsFirmware);
      }
      return InputIdentifyResult(s.ok ? InputIdentifyOutcome.ok : InputIdentifyOutcome.refused, status: s);
    } on MeshLinkDownException {
      return const InputIdentifyResult(InputIdentifyOutcome.noLink);
    }
  }

  /// 1.6.0 (C-IO.3): writes the presence recipe on channel [channel] of node [uuid]: first the channel set-up
  /// (digital latching on firmware 0.2.0, a binary PIR sensor on 0.1.0 - the firmware is asked first when it is not
  /// known) and its read-back (CFG_GET: 0.2.0 clears the rules of a channel whose acquisition class changed), then
  /// rule 1 (no presence for [offDelayS] -> OFF) and only then rule 0 (presence -> ON) - review fix M1 - each SET
  /// checked by its STATUS and read again (RULE_GET), every record compared byte for byte with the recipe (spec
  /// 7.2); a step after a failed one is not written, and a rule 0 that was sent but not confirmed is deleted again
  /// (a half-written set-up can only switch off). [progress] gets a line per step.
  Future<PresenceSetupResult> setUpPresence(
    String uuid, {
    required int channel,
    required PresenceTarget target,
    bool activeHigh = false,
    int offDelayS = kPresenceOffDelayDefault,
    String? name,
    void Function(String status)? progress,
  }) async {
    final node = _require(uuid);
    if (node.firmware == null) {
      progress?.call('Asking the firmware version...');
      final info = await input.infoGet(node.unicast);
      if (info != null) _noteFirmware(node, info.firmware);
      if (node.firmware == null) {
        final diag = await input.diagGet(node.unicast);
        if (diag != null) _noteFirmware(node, diag.firmware);
      }
      if (node.firmware == null) {
        return PresenceSetupResult(problem: 'The module did not say its firmware version - nothing was written.');
      }
    }
    // review NIT: the input keeps its own name - read it when the cache does not know it
    if (name == null && node.configOf(channel) == null) {
      final c = await input.cfgGet(node.unicast, channel);
      if (c != null && c.ok) node.tables.channels[channel] = c.config;
    }
    final recipe = presenceRecipe(
      channel: channel,
      adio: node.adioFirmware,
      target: target,
      activeHigh: activeHigh,
      offDelayS: offDelayS,
      name: name ?? node.configOf(channel)?.name,
    );
    final problems = recipe.validate();
    if (problems.isNotEmpty) return PresenceSetupResult(recipe: recipe, problem: problems.join('; '));
    log('INPUT', 'node ${node.uuid}: presence set-up on ${inputSourceName(channel)} '
        '(${recipe.adio ? 'digital latching' : 'binary PIR (0.1.0)'}, $target, off after ${offDelayS}s'
        '${activeHigh ? ', active HIGH' : ''})');
    // the steps in the order they are written: the set-up, the OFF rule (slot 1), the ON rule (slot 0)
    final what = [
      'Input set-up (${recipe.adio ? 'digital, latching' : 'presence (PIR) sensor'})',
      'Rule 2: no presence for ${presenceDelayText(offDelayS)} -> ${target.scenes ? 'recall scene ${target.offScene}' : 'switch off'}',
      'Rule 1: presence -> ${target.scenes ? 'recall scene ${target.onScene}' : 'switch on'}',
    ];
    final writes = <InputSetResult<Object>?>[null, null, null];
    final readBack = <bool?>[null, null, null];
    // C-IO.3 (review M2): the set-up FIRST and read back - a CFG_SET that changes the acquisition class clears the
    // channel's rules on 0.2.0 - THEN the rules; spec 7.2: every record read again (the cache follows, _onVendor).
    // Review fix M1: the OFF rule before the ON rule, so that a write that fails half way can leave "off only",
    // never "on and never off".
    progress?.call('${what[0]}...');
    writes[0] = await saveChannel(uuid, channel, recipe.config);
    if (writes[0]!.answered) {
      final c = await input.cfgGet(node.unicast, channel);
      readBack[0] = c == null ? null : (c.ok && c.config == recipe.config);
    }
    if (writes[0]!.ok && readBack[0] == true) {
      progress?.call('${what[1]}...');
      writes[1] = await saveRule(uuid, channel, kPresenceRuleOff, recipe.offRule);
    }
    if (writes[1]?.ok ?? false) {
      progress?.call('${what[2]}...');
      writes[2] = await saveRule(uuid, channel, kPresenceRuleOn, recipe.onRule);
    }
    if (writes[1]?.answered ?? false) progress?.call('Reading back...');
    for (final (i, slot, rule) in [(1, kPresenceRuleOff, recipe.offRule), (2, kPresenceRuleOn, recipe.onRule)]) {
      if (!(writes[i]?.answered ?? false)) continue;
      final r = await input.ruleGet(node.unicast, channel, slot);
      readBack[i] = r == null ? null : (r.ok && r.rule == rule);
    }
    final steps = [for (var i = 0; i < 3; i++) PresenceStep(what[i], writes[i], readBack[i])];
    // review fix M1: the ON rule was sent (maybe stored without an answer) but is not confirmed - delete it, so a
    // half-written set-up can only switch the lights off
    if (writes[2] != null && !steps[2].ok) {
      progress?.call('Removing rule 1 (safety)...');
      final del = await saveRule(uuid, channel, kPresenceRuleOn, InputRule.empty());
      bool? gone;
      if (del.answered) {
        final r = await input.ruleGet(node.unicast, channel, kPresenceRuleOn);
        gone = r == null ? null : (r.ok && r.rule.isEmpty);
      }
      steps.add(PresenceStep('Safety: rule 1 removed (the lights can only be switched off)', del, gone,
          okText: 'rule 1 deleted - write the set-up again', safety: true));
      log('INPUT', 'node ${node.uuid}: presence rule 1 not confirmed - deleted it again: ${steps.last.text}');
    }
    final result = PresenceSetupResult(recipe: recipe, steps: steps);
    log('INPUT', 'node ${node.uuid}: presence set-up ${result.ok ? 'written and read back' : 'NOT complete'}: '
        '${steps.map((s) => s.text).join(' | ')}');
    _notify();
    return result;
  }

  /// 1.6.0 (C-IO.3): TEST of the presence rules of [channel] - rule 0 ([on]) or rule 1 - with the real action, its
  /// result in the EVENT_NOTIFY (as [testAndReport]).
  Future<(InputTestStatus?, InputEventNotify?)> testPresence(String uuid, int channel, {required bool on}) =>
      testAndReport(uuid, channel, kInEventRule0 + (on ? kPresenceRuleOn : kPresenceRuleOff));

  // ---- 1.8.0: the AD IO Module in the room (GWE_V093_design.md I-93.1 .. I-93.5, L-93.2, L-93.4, L-93.5) ----------

  /// 1.8.0 (I-93.5): node [uuid] is known to run firmware 0.4.0 or later - event 9, the room actions, the room link.
  bool roomFirmware(String uuid) => isRoomFirmware(stateOf(uuid)?.firmware);

  /// The firmware of node [uuid] - the one known, else asked once (INFO_GET, then DIAG_GET); null without an answer.
  /// 1.8.0 review fix (L180-1): [fresh] (the room link after a connect) asks again when the one known is older than
  /// 0.4.0 or was not heard since the last connect ([linkEpoch]) - the cache of a module updated over the air still says
  /// its old firmware; without an answer the one known stays.
  Future<List<int>?> firmwareOf(String uuid, {bool fresh = false}) async {
    final node = _require(uuid);
    final known = node.firmware;
    final ask = known == null || (fresh && (!isRoomFirmware(known) || node.firmwareEpoch != linkEpoch));
    if (!ask) return known;
    final info = await input.infoGet(node.unicast);
    if (info != null) {
      _noteFirmware(node, info.firmware);
    } else {
      final diag = await input.diagGet(node.unicast);
      if (diag != null) _noteFirmware(node, diag.firmware);
    }
    return node.firmware;
  }

  /// 1.8.0: writes the room recipe [build] makes for node [uuid] (two-way switch, door contact, balcony door; it gets
  /// the input's own name) step by step, as the presence set-up: the firmware is asked first when it is not known and
  /// must be 0.4.0 or later (an older IO refuses the room codes: nothing is written then); the input set-up FIRST and
  /// read back (a class change clears the input's rules), then every mapping slot and every rule the module does not
  /// already hold as the recipe says - each SET checked by its STATUS and read again (MAP_GET / RULE_GET). A step after
  /// a failed one is not written. [progress] gets a line per step.
  Future<RoomInputSetupResult> setUpRoomInput(String uuid, int channel, RoomInputRecipe Function(String? name) build,
      {void Function(String status)? progress}) async {
    final node = _require(uuid);
    if (node.firmware == null) progress?.call('Asking the firmware version...');
    final fw = await firmwareOf(uuid);
    if (fw == null) {
      return RoomInputSetupResult(problem: 'The module did not say its firmware version - nothing was written.');
    }
    if (!isRoomFirmware(fw)) {
      log('INPUT', 'node ${node.uuid}: no room set-up - firmware ${fw.join('.')} refuses the room codes');
      return RoomInputSetupResult(
          problem: 'This module runs firmware ${fw.join('.')}: the room set-ups need TRF02-ESP-IO 0.4.0 or later. '
              'Nothing was written.');
    }
    // the input keeps its own name - read it when the cache does not know it
    if (node.configOf(channel) == null) {
      final c = await input.cfgGet(node.unicast, channel);
      if (c != null && c.ok) node.tables.channels[channel] = c.config;
    }
    final named = build(node.configOf(channel)?.name);
    final ch = named.channel;
    final problems = named.validate();
    if (problems.isNotEmpty) return RoomInputSetupResult(recipe: named, problem: problems.join('; '));
    log('INPUT', 'node ${node.uuid}: ${named.kind.name} set-up on ${inputSourceName(ch)}');
    final steps = <PresenceStep>[];
    var failed = false;

    // the input set-up first, read back (0.2.0 and later clear the rules of an input whose class changes)
    final cfgWhat = 'Input set-up (digital, latching${named.config.hasFlag(kInFlagInvert) ? ', inverted' : ''})';
    progress?.call('$cfgWhat...');
    final cfgSet = await saveChannel(uuid, ch, named.config);
    bool? cfgBack;
    if (cfgSet.answered) {
      final c = await input.cfgGet(node.unicast, ch);
      cfgBack = c == null ? null : (c.ok && c.config == named.config);
    }
    steps.add(PresenceStep(cfgWhat, cfgSet, cfgBack));
    failed = !steps.last.ok;

    for (var s = 0; s < kInputMapsPerSource; s++) {
      final want = named.mappings[s];
      final what = 'Slot ${s + 1}: ${want.isEmpty ? 'cleared' : roomStepText(inputEventName(want.event), want.action, want.sceneNumber)}';
      if (failed) {
        steps.add(PresenceStep(what, null, null));
        continue;
      }
      if (node.tables.mappings[ch][s] == want) continue;
      progress?.call('$what...');
      final w = await saveMapping(uuid, ch, s, want);
      bool? back;
      if (w.answered) {
        final r = await input.mapGet(node.unicast, ch, s);
        back = r == null ? null : (r.ok && r.mapping == want);
      }
      steps.add(PresenceStep(what, w, back));
      failed = !steps.last.ok;
    }
    for (var i = 0; i < kInputRulesPerChannel; i++) {
      final want = named.rules[i];
      final what = 'Rule ${i + 1}: '
          '${want.isEmpty ? 'cleared' : roomStepText('input = ${want.t1.round()}', want.action, want.sceneNumber)}';
      if (failed) {
        steps.add(PresenceStep(what, null, null));
        continue;
      }
      if (node.tables.rules[ch][i] == want) continue;
      progress?.call('$what...');
      final w = await saveRule(uuid, ch, i, want);
      bool? back;
      if (w.answered) {
        final r = await input.ruleGet(node.unicast, ch, i);
        back = r == null ? null : (r.ok && r.rule == want);
      }
      steps.add(PresenceStep(what, w, back));
      failed = !steps.last.ok;
    }
    final result = RoomInputSetupResult(recipe: named, steps: steps);
    log('INPUT', 'node ${node.uuid}: ${named.kind.name} set-up ${result.ok ? 'written and read back' : 'NOT complete'}: '
        '${steps.map((s) => s.text).join(' | ')}');
    _notify();
    return result;
  }

  /// The whole event log, newest first, with absolute times (read time minus age).
  Future<List<InputEventRecord>?> readLog(String uuid, {InputProgress? progress}) async {
    final node = _require(uuid);
    final pages = await input.logAll(node.unicast, progress: progress);
    if (pages == null) return null;
    final readAt = _now();
    return [
      for (final page in pages)
        for (final e in page.entries) InputEventRecord.fromLog(e, readAt: readAt, uptimeNowS: page.uptimeNowS),
    ];
  }

  /// Sensor Get to the Sensor Server of channel [ch] (element ch + 1); the reading (also kept as the
  /// channel's live sensor value), or null without an answer.
  Future<SensorReading?> readSensor(String uuid, int ch) async {
    final node = _require(uuid);
    final element = node.elementOf(ch);
    for (var t = 0; t < kInputRequestTries; t++) {
      final s = await requests.sigRequest(element, 0x8231, const [], answerOpcode: 0x52, timeout: kInputRequestTimeout);
      if (s == null) continue;
      final values = parseMarshalledSensorData(s.parameters);
      if (values == null || values.isEmpty) return null;
      return decodeSensorValue(values.first.propertyId, values.first.raw);
    }
    return null;
  }

  /// Sensor Descriptor Get to channel [ch]'s Sensor Server.
  Future<SensorDescriptorStatus?> readDescriptor(String uuid, int ch) async {
    final element = _require(uuid).elementOf(ch);
    for (var t = 0; t < kInputRequestTries; t++) {
      final s = await requests.sigRequest(element, 0x8230, const [], answerOpcode: 0x51, timeout: kInputRequestTimeout);
      if (s != null) return SensorDescriptorStatus.decode(s.parameters);
    }
    return null;
  }

  /// Sensor Cadence Get of [propertyId] on channel [ch].
  Future<SensorCadenceStatus?> readCadence(String uuid, int ch, int propertyId) async {
    final element = _require(uuid).elementOf(ch);
    final params = [propertyId & 0xFF, (propertyId >> 8) & 0xFF];
    for (var t = 0; t < kInputRequestTries; t++) {
      final s = await requests.sigRequest(element, 0x8234, params,
          answerOpcode: 0x57,
          match: (s) => s.parameters.length >= 2 && (s.parameters[0] | (s.parameters[1] << 8)) == propertyId,
          timeout: kInputRequestTimeout);
      if (s != null) return SensorCadenceStatus.decode(s.parameters);
    }
    return null;
  }

  /// Acknowledged Sensor Cadence Set on channel [ch]; the cadence the node answered with, or null.
  Future<SensorCadenceStatus?> writeCadence(String uuid, int ch, SensorCadence cadence) async {
    final element = _require(uuid).elementOf(ch);
    final params = cadence.toBytes();
    if (params == null) return null;
    for (var t = 0; t < kInputRequestTries; t++) {
      final s = await requests.sigRequest(element, 0x55, params,
          answerOpcode: 0x57,
          match: (s) =>
              s.parameters.length >= 2 && (s.parameters[0] | (s.parameters[1] << 8)) == cadence.propertyId,
          timeout: kInputSetTimeout);
      if (s != null) return SensorCadenceStatus.decode(s.parameters);
    }
    return null;
  }

  /// CFG_CLEAR: factory defaults on the node; the cached tables are forgotten and read again.
  Future<int?> factoryReset(String uuid) async {
    final node = _require(uuid);
    final status = await input.cfgClear(node.unicast);
    if (status == kInStatusOk) {
      node.tables = InputNodeTables();
      node.tablesReadAt = null;
      await _save(node);
      _notify();
    }
    return status;
  }

  // ---- publications of the clients and of the sensors ---------------------------------------------

  /// The group the node's OnOff and Scene Clients publish to (mappings / rules with dst 0), or null.
  int? defaultGroupOf(String uuid) {
    final v = configStore.record(uuid)?.notes[kNoteInputGroup];
    return v is int && v != 0 ? v : null;
  }

  bool sensorPublicationOn(String uuid) => configStore.record(uuid)?.notes[kNoteInputSensorPub] == true;

  /// Sets the publication of the OnOff Client and the Scene Client (element 0) to [group] (0 = none).
  /// Returns the models that failed.
  Future<List<String>> setDefaultGroup(String uuid, int group) async {
    final node = _require(uuid);
    final failed = <String>[];
    for (final (model, name) in const [(kSigGenericOnOffClient, 'OnOff Client'), (kSigSceneClient, 'Scene Client')]) {
      final reply = await _publication(node.unicast, node.unicast, model, group);
      if (reply == null) {
        failed.add('$name: no answer');
      } else if (!reply.isSuccess || reply.publishAddress != group) {
        failed.add('$name: status 0x${reply.statusCode.toRadixString(16)}');
      } else {
        await configStore.notePublicationStatus(uuid, 0, model, reply.statusCode,
            publishAddress: reply.publishAddress, retransmit: _retransmitOf(reply));
      }
    }
    if (failed.isEmpty) await configStore.setNote(uuid, kNoteInputGroup, group);
    _notify();
    return failed;
  }

  /// Sets the publication of the 12 Sensor Servers to this phone ([on]) or to nothing. Returns the
  /// channels that failed.
  Future<List<String>> setSensorPublication(String uuid, bool on) async {
    final node = _require(uuid);
    final own = on ? await requests.ownAddress() : 0;
    if (own == null) return ['no provisioner address'];
    final failed = <String>[];
    for (var ch = 0; ch < kInputChannels; ch++) {
      final reply = await _publication(node.unicast, node.elementOf(ch), kSigSensorServer, own);
      if (reply == null || !reply.isSuccess || reply.publishAddress != own) {
        failed.add('${inputSourceName(ch)}: ${reply == null ? 'no answer' : 'status 0x${reply.statusCode.toRadixString(16)}'}');
      } else {
        await configStore.notePublicationStatus(uuid, ch + 1, kSigSensorServer, reply.statusCode,
            publishAddress: reply.publishAddress, retransmit: _retransmitOf(reply));
      }
    }
    if (failed.isEmpty) await configStore.setNote(uuid, kNoteInputSensorPub, on);
    _notify();
    return failed;
  }

  /// One Publication Set with up to 3 attempts (C-10.1 policy). 1.9.0: Publish Retransmit count 1 as before
  /// ([kInputPublishRetransmitCount] - the boards' models get 0).
  Future<MeshPublicationReply?> _publication(int node, int element, int model, int address) async {
    for (var t = 0; t < 3; t++) {
      final reply = await requests.publicationSet(node, element, model, address, const Duration(seconds: 4),
          retransmitCount: kInputPublishRetransmitCount);
      if (reply != null) return reply;
    }
    return null;
  }

  /// 1.9.0 review fix (L190-10): the count [reply] confirmed - the one sent when the plugin does not echo it (as the
  /// configurator records it).
  static int _retransmitOf(MeshPublicationReply reply) =>
      reply.retransmitCount >= 0 ? reply.retransmitCount : kInputPublishRetransmitCount;

  // =================================================================================================
  // Mesh scenes: where a scene number is used
  // =================================================================================================

  /// Per input node (uuid), where its cached tables recall [scene]. Nodes without a use are left out.
  Map<String, List<String>> usesOfScene(int scene) => {
        for (final n in _nodes.values)
          if (n.tables.usesOfScene(scene) case final uses when uses.isNotEmpty) n.uuid: uses,
      };

  /// True when every input node's mapping and rule tables are cached (a scene-use check is complete).
  bool get tablesKnown => _nodes.values.every((n) => n.tablesReadAt != null);

  // =================================================================================================
  // Backup / restore
  // =================================================================================================

  /// `{uuid: {tables, readAt}}` of every input node with cached tables (the network backup).
  Map<String, dynamic> exportTables() => {
        for (final key in backend.keys)
          if (backend.read(key) case final raw? when raw['tables'] is Map)
            key: {
              'tables': raw['tables'],
              if (raw['readAt'] != null) 'readAt': raw['readAt'],
            },
      };

  /// Takes the tables of a backup as "to restore" (nothing is written to the nodes here; the input node
  /// screen offers [restore]). Returns how many nodes got tables.
  Future<int> importTables(Map<dynamic, dynamic> data) async {
    var count = 0;
    for (final entry in data.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String || value is! Map || value['tables'] is! Map) continue;
      final tables = InputNodeTables.fromJson(value['tables'] as Map);
      final uuid = _key(key);
      final state = _nodes[uuid] ?? InputNodeState(uuid, 0);
      state.pendingRestore = tables;
      if (state.tablesReadAt == null) state.tables = InputNodeTables.fromJson(value['tables'] as Map);
      await _save(state);
      count++;
    }
    _notify();
    return count;
  }

  /// Writes the pending (backup) tables to the node with read-back, then reads every table again.
  /// Returns the entries that failed (empty = restored).
  Future<List<String>> restore(String uuid, {InputProgress? progress}) async {
    final node = _require(uuid);
    final pending = node.pendingRestore;
    if (pending == null) return const [];
    final failed = await input.writeTables(node.unicast, pending, progress: progress);
    if (failed.isEmpty) node.pendingRestore = null;
    await _save(node);
    _notify();
    return failed;
  }

  /// Drops the pending backup tables of [uuid].
  Future<void> discardRestore(String uuid) async {
    final node = _require(uuid);
    node.pendingRestore = null;
    await _save(node);
    _notify();
  }

  // =================================================================================================

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_alerts.close());
    super.dispose();
  }
}
