// room_link.dart - Lumflux Swift 1.4.0 (19-Oct-2026): the room link of V080_design.md C-80.5 / C-80.7 - several
// masters (2M / 4M / 6M / 8M, one ESP32 node each) work as one room.
//
// A room's boards find each other through the ROOM GROUP: "the first group address in the subscription list of the
// vendor DP model (CID 0x02E5, model 0x0001) on element 0" (C-80.5). The firmware does everything else (ROOM SET /
// STATUS / GET between the boards); the app's part is the subscription lists:
//   - every real room that holds a KIPL board has a group (allocated by the mesh library, "room:<room id>", kept
//     with the room - the controller does that); Favorites is no room and has none;
//   - the VENDOR DP MODEL of element 0 holds nothing but the room group: Config Model Subscription Overwrite sets its
//     list to exactly [room group], Delete All empties it when the board is in no room (Favorites, its room deleted,
//     a room without a group yet). One message, and what the node held before does not matter - an Add whose status
//     was lost, a group an earlier installation left, any group of 0xC000..0xFEFF would otherwise stay first in that
//     list and keep the board in another room while the app said "on" (independent review L-2);
//   - the SCENE SERVER 0x1203 of element 0 gets the room group too, so a Scene Recall to the room group reaches every
//     board - second, and best effort (review L-3): its 3 subscription slots are shared with the Input Node groups,
//     so it gets Add / Delete of room groups only; its refusal (0x05: no free slot) is shown as "Room scenes: not on
//     this board" and never makes the room link itself "failed"; an unanswered Scene Server request never holds up
//     the vendor model (that one goes first);
//   - only a board whose MAP says TPF01-ESP-PANEL 0.8.0 or later takes part (review L-1): an older board gets no
//     room-link message at all - it works exactly as with 1.3.0 - and shows "Room link: needs panel firmware V0.8.0";
//   - a board that is reset or removed needs nothing (it forgets its subscriptions); its record is cleared.
//
// The job is resumable like the node configurator's binds and publications: what the node confirmed (status 0x00)
// is written to its NodeConfigRecord at once (RoomLinkRecord), and BEFORE a message goes out the record says what it
// may change (the vendor list "not known"; the group of an Add, an Overwrite or a Delete "maybe there"), so a lost
// answer can never leave the record saying something the node no longer is; a message that found no link at its
// first attempt never left the phone, and that note is taken back. The job runs again after every connect (and
// whenever a board's room changes) until nothing is left to send. A refusal is kept and shown; the next run tries
// again. One job per node at a time; a second call while one runs makes it run once more after it (a move during a
// move).
//
// Pure logic: it talks to the radio only through MeshRequests, so it runs in `flutter test` (test/lumflux_140_test,
// test/lumflux_140_review_test).
//
// 1.8.0 (GWE_V093_design.md I-93.1, L-93.2): the AD IO Module joins the room too - its vendor model "Input Config"
// (CID 0x02E5, model 0x0002) on element 0 holds exactly the room group (Subscription Overwrite; Delete All when it
// leaves the room), only when its INFO firmware is 0.4.0 or later (an older IO has no room ops: nothing is sent to it).
// It has no Scene Server, so there is no second step. Its status is [inputRoomLinkStatus]; a board's is unchanged.

import 'dart:async';

import 'input_node_contract.dart' show kInputVendorModelId, kSigSceneServer, isInputNodeHeader, isRoomFirmware;
import 'kipl_contract.dart';
import 'kipl_device_map.dart';
import 'mesh_requests.dart';
import 'node_config_store.dart';

/// The name of room [roomId]'s group in the phone's mesh database.
String roomGroupName(String roomId) => '$kRoomGroupPrefix$roomId';

/// The room id in a group name made by [roomGroupName], or null for any other group.
String? roomIdOfGroupName(String? name) =>
    name != null && name.length > kRoomGroupPrefix.length && name.startsWith(kRoomGroupPrefix)
        ? name.substring(kRoomGroupPrefix.length)
        : null;

/// The models of element 0 the room link subscribes (C-80.5, C-80.7): the vendor DP model and the Scene Server,
/// those the composition has. Empty for a node that is not a KIPL board.
List<int> roomLinkModels(KiplComposition comp) {
  if (!comp.isKiplLayout1 || comp.elements.isEmpty || isInputNodeHeader(comp.cid, comp.pid)) return const [];
  final e0 = comp.elements.first;
  return [
    if (e0.vendorModels.contains(kKiplVendorModelId)) kKiplVendorModelId,
    if (e0.sigModels.contains(kSigSceneServer)) kSigSceneServer,
  ];
}

/// 1.8.0 (I-93.1): the model of element 0 the room link subscribes on an AD IO Module - its vendor model "Input
/// Config" 0x02E50002, when the composition has it. Empty for any other node.
List<int> inputRoomLinkModels(KiplComposition comp) {
  if (comp.elements.isEmpty || !isInputNodeHeader(comp.cid, comp.pid)) return const [];
  return comp.elements.first.vendorModels.contains(kInputVendorModelId) ? const [kInputVendorModelId] : const [];
}

/// 1.4.0 review fix (L-1): the firmware of the node of record [rec] - the MAP header's (the configurator stores the
/// MAP at every connect; every page carries the header, page 0 is read); null while no MAP was read.
List<int>? recordFirmware(NodeConfigRecord? rec) {
  final pages = rec?.mapPages;
  if (pages == null || pages.isEmpty) return null;
  return KiplMapPage.decode(pages.first)?.header.firmware;
}

/// What a Subscription Status code means, for the board page.
String subscriptionStatusText(int status) {
  switch (status) {
    case kStatusSuccess:
      return 'success';
    case kStatusInvalidAddress:
      return 'invalid address';
    case kStatusInvalidModel:
      return 'the board has no such model';
    case kStatusInsufficientResources:
      return 'no free subscription slot';
    case kStatusStorageFailure:
      return 'storage failure';
    case kStatusTemporarilyUnable:
      return 'temporarily unable';
    case kStatusUnspecifiedError:
      return 'unspecified error';
    default:
      return 'status ${meshHex(status, 2)}';
  }
}

/// The room link of one board, as the board page shows it - the vendor DP model's part (review L-3: the Scene
/// Server's is [RoomLinkStatus.scenes]).
enum RoomLinkPhase {
  /// Not a KIPL board (an Input Node, a generic node): there is no room link.
  notApplicable,

  /// The board is in no real room (Favorites) and its vendor DP model holds no group.
  off,

  /// Something is still to be sent: the board did not answer, its setup is not finished, the room has no group yet.
  pending,

  /// The job runs now.
  working,

  /// The vendor DP model of element 0 holds exactly the room group.
  on,

  /// The board refused the vendor model's Overwrite / Delete All; the next connect tries again.
  failed,

  /// This phone cannot do it: the plugin's iOS side sends no Subscription Status code.
  unsupported,

  /// 1.4.0 review fix (L-1): the board's MAP says firmware older than 0.8.0 - no room link, nothing is sent to it.
  needsFirmware,
}

/// 1.4.0 review fix (L-3): the Scene Server part of a board's room link (a Scene Recall to the room group).
enum RoomScenesPhase {
  /// The Scene Server of element 0 holds the room group (and no other room's).
  on,

  /// Still to be sent (no answer yet, or an old room's group still to leave).
  pending,

  /// The board refused the room group there (e.g. 0x05: its 3 slots hold Input Node groups).
  refused,
}

class RoomScenesStatus {
  const RoomScenesStatus(this.phase, {this.refusal});

  final RoomScenesPhase phase;
  final RoomLinkRefusal? refusal;

  bool get isOn => phase == RoomScenesPhase.on;

  /// "Room scenes: on", "Room scenes: not on this board (0x05: no free subscription slot)" ...
  String get text {
    switch (phase) {
      case RoomScenesPhase.on:
        return 'Room scenes: on';
      case RoomScenesPhase.pending:
        return 'Room scenes: pending - waiting for the board';
      case RoomScenesPhase.refused:
        final r = refusal!;
        return 'Room scenes: not on this board (${meshHex(r.status, 2)}: ${subscriptionStatusText(r.status)})';
    }
  }

  @override
  String toString() => 'RoomScenesStatus(${phase.name})';
}

class RoomLinkStatus {
  const RoomLinkStatus(this.phase, {this.group, this.refusal, this.detail, this.scenes});

  final RoomLinkPhase phase;

  /// The room group (on, working, pending once the room has one).
  final int? group;

  /// The refusal of a failed link.
  final RoomLinkRefusal? refusal;

  /// Why it is pending ("waiting for the board").
  final String? detail;

  /// Review L-3: the Scene Server part, separately - null when the board is in no room with a group or has no Scene
  /// Server (or no room link at all).
  final RoomScenesStatus? scenes;

  bool get isOn => phase == RoomLinkPhase.on;

  /// "Room link: on (group 0xC001)", "Room link: pending - ...", "Room link: failed (0x02: the board has no such
  /// model)" ...; null when the board has no room link at all.
  String? get text {
    switch (phase) {
      case RoomLinkPhase.notApplicable:
        return null;
      case RoomLinkPhase.off:
        return detail == null ? 'Room link: off' : 'Room link: off ($detail)';
      case RoomLinkPhase.pending:
        return detail == null ? 'Room link: pending' : 'Room link: pending - $detail';
      case RoomLinkPhase.working:
        return 'Room link: setting up${group == null ? '' : ' (group ${meshHex(group!)})'}...';
      case RoomLinkPhase.on:
        return 'Room link: on (group ${meshHex(group!)})';
      case RoomLinkPhase.failed:
        final r = refusal;
        return r == null
            ? 'Room link: failed'
            : 'Room link: failed (${meshHex(r.status, 2)}: ${subscriptionStatusText(r.status)}) - tried again at '
                'the next connect';
      case RoomLinkPhase.unsupported:
        // review L-11: the room link of the boards is made by an Android phone of the same network
        return 'Room link: set up from an Android phone';
      case RoomLinkPhase.needsFirmware:
        // 1.8.0: an AD IO Module names its own firmware (detail)
        return detail == null ? 'Room link: needs panel firmware V0.8.0' : 'Room link: needs $detail';
    }
  }

  @override
  String toString() => 'RoomLinkStatus(${phase.name}${group == null ? '' : ' ${meshHex(group!)}'}'
      '${scenes == null ? '' : ', scenes ${scenes!.phase.name}'})';
}

/// The room link status of one board from what the phone knows (pure: the board page and the tests).
///
/// [kipl]: the node is a KIPL board (else [RoomLinkPhase.notApplicable]); [inRoom]: it is in a real room (not
/// Favorites, not in no room); [wanted]: that room's group (null while the room has none yet); [models]: the models
/// of element 0 the link subscribes (empty while the phone has no composition); [record]: what the node confirmed;
/// [firmware]: its MAP header's firmware (null while no MAP was read).
///
/// Review L-3: the phase is the vendor DP model's alone - the one the firmware's room link uses; the Scene Server's
/// part is [RoomLinkStatus.scenes].
RoomLinkStatus roomLinkStatus({
  required bool kipl,
  required bool inRoom,
  required int? wanted,
  required List<int> models,
  required RoomLinkRecord? record,
  required List<int>? firmware,
  bool working = false,
  bool supported = true,
}) {
  if (!kipl) return const RoomLinkStatus(RoomLinkPhase.notApplicable);
  const vendor = kKiplVendorModelId;
  // the room link is the vendor DP model's: a node without it has none (fix-diff check, note 9)
  if (models.isNotEmpty && !models.contains(vendor)) return const RoomLinkStatus(RoomLinkPhase.notApplicable);
  // an old board first, also on iOS: an Android phone cannot link it either (fix-diff check, finding 3)
  if (firmware != null && !hasRoomLinkFirmware(firmware)) return const RoomLinkStatus(RoomLinkPhase.needsFirmware);
  if (!supported) return const RoomLinkStatus(RoomLinkPhase.unsupported);
  if (working) return RoomLinkStatus(RoomLinkPhase.working, group: wanted);
  if (firmware == null || models.isEmpty) {
    return RoomLinkStatus(RoomLinkPhase.pending, group: wanted, detail: 'the board is being set up');
  }
  final rec = record ?? RoomLinkRecord();
  // a refused Overwrite of the group wanted now, or a refused Delete All while none is wanted: failed (a refusal of
  // a group the board no longer wants - it moved on - is no failure any more)
  final refusal = rec.refused[vendor];
  if (refusal != null && (refusal.add ? refusal.group == wanted : wanted == null)) {
    return RoomLinkStatus(RoomLinkPhase.failed, group: wanted, refusal: refusal);
  }
  final list = rec.exactListOf(vendor);
  if (wanted == null) {
    if (inRoom) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'the room gets its group first');
    if (list != null && list.isEmpty) return const RoomLinkStatus(RoomLinkPhase.off, detail: 'not in a room');
    // nothing in the record says the board ever held a room group (e.g. added before 1.4.0): off - its one Delete
    // All still goes out (fix-diff check, note 7)
    if (rec.groupsOf(vendor).isEmpty && rec.unsureOf(vendor).isEmpty) {
      return const RoomLinkStatus(RoomLinkPhase.off, detail: 'not in a room');
    }
    return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'the old room\'s group leaves the board');
  }
  final scenes = models.contains(kSigSceneServer) ? roomScenesStatus(rec, wanted) : null;
  if (list != null && list.length == 1 && list.contains(wanted)) {
    return RoomLinkStatus(RoomLinkPhase.on, group: wanted, scenes: scenes);
  }
  return RoomLinkStatus(RoomLinkPhase.pending, group: wanted, detail: 'waiting for the board', scenes: scenes);
}

/// 1.8.0 (I-93.1, L-93.2): the room link of an AD IO Module from what the phone knows - [inRoom] / [wanted] as for a
/// board, [firmware] its INFO firmware (null: not known yet), [record] what it confirmed.
RoomLinkStatus inputRoomLinkStatus({
  required bool inRoom,
  required int? wanted,
  required RoomLinkRecord? record,
  required List<int>? firmware,
  bool working = false,
  bool supported = true,
}) {
  if (firmware != null && !isRoomFirmware(firmware)) {
    return const RoomLinkStatus(RoomLinkPhase.needsFirmware, detail: kInputRoomLinkFirmwareText);
  }
  if (!supported) return const RoomLinkStatus(RoomLinkPhase.unsupported);
  if (working) return RoomLinkStatus(RoomLinkPhase.working, group: wanted);
  if (firmware == null) {
    return RoomLinkStatus(RoomLinkPhase.pending, group: wanted, detail: 'the module is asked its firmware');
  }
  const model = kInputVendorModelId;
  final rec = record ?? RoomLinkRecord();
  final refusal = rec.refused[model];
  if (refusal != null && (refusal.add ? refusal.group == wanted : wanted == null)) {
    return RoomLinkStatus(RoomLinkPhase.failed, group: wanted, refusal: refusal);
  }
  final list = rec.exactListOf(model);
  if (wanted == null) {
    if (inRoom) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'the room gets its group first');
    if ((list != null && list.isEmpty) || (list == null && rec.groupsOf(model).isEmpty && rec.unsureOf(model).isEmpty)) {
      return const RoomLinkStatus(RoomLinkPhase.off, detail: 'not in a room');
    }
    return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'the old room\'s group leaves the module');
  }
  if (list != null && list.length == 1 && list.contains(wanted)) return RoomLinkStatus(RoomLinkPhase.on, group: wanted);
  return RoomLinkStatus(RoomLinkPhase.pending, group: wanted, detail: 'waiting for the module');
}

/// 1.8.0: what an AD IO Module older than 0.4.0 needs for the room link ("Room link: needs AD IO firmware 0.4.0").
const String kInputRoomLinkFirmwareText = 'AD IO firmware 0.4.0';

/// Review L-3: the Scene Server part for room group [wanted] - on when the node confirmed the group there and holds
/// no other room's (confirmed or maybe); refused when it refused the group.
RoomScenesStatus roomScenesStatus(RoomLinkRecord rec, int wanted) {
  final refusal = rec.refused[kSigSceneServer];
  if (refusal != null && refusal.add && refusal.group == wanted) {
    return RoomScenesStatus(RoomScenesPhase.refused, refusal: refusal);
  }
  final stale = {...rec.groupsOf(kSigSceneServer), ...rec.unsureOf(kSigSceneServer)}..remove(wanted);
  if (rec.groupsOf(kSigSceneServer).contains(wanted) && stale.isEmpty) {
    return const RoomScenesStatus(RoomScenesPhase.on);
  }
  return const RoomScenesStatus(RoomScenesPhase.pending);
}

/// The room's room-link lines (the room page, Home's `All devices of <room>`), from the status of each KIPL board of
/// the room (with its name). Review L-1: a board that needs V0.8.0 is named and never counted as linked, and only
/// boards that are all linked are promised "their keys work across the boards"; L-11: on iOS the link is made from an
/// Android phone.
class RoomLinkSummary {
  const RoomLinkSummary._(this.text, this.short, {this.allOn = false});

  /// The room page's sentence; null for Favorites or a room without a KIPL board.
  final String? text;

  /// Home's part of `n boards · m devices · <short>`; null as [text].
  final String? short;

  /// Every board of the room is linked (the line is green).
  final bool allOn;

  static const RoomLinkSummary none = RoomLinkSummary._(null, null);

  factory RoomLinkSummary.of(List<(String, RoomLinkStatus)> boards, {int? group}) {
    final statuses = [for (final b in boards) if (b.$2.phase != RoomLinkPhase.notApplicable) b];
    if (statuses.isEmpty) return none;
    final old = [for (final b in statuses) if (b.$2.phase == RoomLinkPhase.needsFirmware) b.$1];
    final linkable = [for (final b in statuses) if (b.$2.phase != RoomLinkPhase.needsFirmware) b];
    final linked = linkable.where((b) => b.$2.isOn).length;
    final total = statuses.length;
    final oldText = old.isEmpty
        ? ''
        : '${old.join(', ')} ${old.length == 1 ? 'needs' : 'need'} panel firmware V0.8.0';
    final groupText = group == null ? '' : ' (group ${meshHex(group)})';
    if (linkable.isEmpty) {
      return RoomLinkSummary._('No room link: $oldText.', 'room link needs V0.8.0');
    }
    // iOS: the boards that can be linked are linked from an Android phone; an old board not even from there
    if (linkable.any((b) => b.$2.phase == RoomLinkPhase.unsupported)) {
      return RoomLinkSummary._(
          'The room link is set up from an Android phone.${old.isEmpty ? '' : ' $oldText for it.'}',
          'room link from an Android phone');
    }
    if (linked == linkable.length) {
      if (old.isEmpty) {
        return RoomLinkSummary._(
            total == 1
                ? 'Room link on for its board$groupText.'
                : 'Room link on for all $total boards$groupText - their keys work across the boards.',
            'room link on',
            allOn: true);
      }
      return RoomLinkSummary._(
          'Room link on for $linked of $total boards$groupText - $oldText: '
          '${old.length == 1 ? 'its keys and devices work on that board' : 'their keys and devices work on those boards'}'
          ' only.',
          'room link $linked of $total');
    }
    return RoomLinkSummary._(
        'Room link on for $linked of $total boards - '
        '${old.isEmpty ? '' : '$oldText, '}the others follow once they are reached.',
        'room link $linked of $total');
  }
}

enum _LinkOp { add, delete, overwrite, deleteAll }

/// Runs the room link job of each node (see the file header).
class RoomLinkService {
  RoomLinkService({
    required this.requests,
    required this.store,
    required this.loadComposition,
    required this.wantedGroupOf,
    required this.roomGroups,
    this.inRoomOf,
    this.log = meshLogNothing,
    this.onRequestOutcome,
    this.retryWait = kBindRetryWait,
    this.supported = true,
    this.inputFirmwareOf,
  });

  final MeshRequests requests;
  final NodeConfigStore store;

  /// The node's composition as the phone holds it (NodeConfigurator.loadComposition), null while there is none.
  final Future<KiplComposition?> Function(String uuid) loadComposition;

  /// The group node [uuid] must hold: its room's (allocated now when the room has none yet), or null - Favorites,
  /// no room, or the group could not be allocated.
  final Future<int?> Function(String uuid) wantedGroupOf;

  /// Every room group of the network - the rooms' and those of deleted rooms still named `room:<id>` in the mesh
  /// database. Only these are ever deleted from a Scene Server: a group an Input Node's set-up subscribed a Scene
  /// Server to is left alone.
  final Set<int> Function() roomGroups;

  /// True when node [uuid] is in a real room (not Favorites, not in no room) - only for the job's status text ("the
  /// room gets its group first" instead of "off"); null: a node with a group is in a room.
  final bool Function(String uuid)? inRoomOf;

  final MeshLogger log;

  /// Told after every request whether it was answered (the link's watchdog, as for the configurator).
  void Function(bool answered)? onRequestOutcome;

  /// Wait before re-sending a request answered 0x09 / 0x0E / 0x10.
  final Duration retryWait;

  /// False: the job sends nothing and every KIPL board is "set up from an Android phone" (iOS).
  final bool supported;

  /// 1.8.0 (I-93.1): the INFO firmware of AD IO Module [uuid] (asked when not known), null without an answer; no
  /// callback: an AD IO Module never takes part (as before 1.8.0).
  final Future<List<int>?> Function(String uuid)? inputFirmwareOf;

  /// Told when a job starts or ends (the views redraw the status).
  void Function(String uuid)? onChanged;

  final Map<String, Future<RoomLinkStatus>> _running = {};
  final Map<String, Completer<RoomLinkStatus>> _queued = {};
  final Set<String> _cancelled = {};
  final Map<String, RoomLinkStatus> _last = {};
  final Map<String, List<int>> _models = {};

  /// The models of element 0 the last job of node [uuid] found (empty: not a KIPL board), or null before one ran.
  List<int>? modelsOf(String uuid) => _models[normalizeNodeUuid(uuid)];

  /// True while the job of node [uuid] runs.
  bool isWorking(String uuid) => _running.containsKey(normalizeNodeUuid(uuid));

  /// True while any job runs.
  bool get isWorkingAny => _running.isNotEmpty;

  /// The status the last job of node [uuid] ended with, or null.
  RoomLinkStatus? lastStatus(String uuid) => _last[normalizeNodeUuid(uuid)];

  /// Runs the job of node [uuid]: what its room link needs, sent until done, or until the node does not answer.
  /// Joins a running job by running once more after it (its room may have changed meanwhile). Never throws.
  Future<RoomLinkStatus> reconcile(String uuid) {
    final key = normalizeNodeUuid(uuid);
    _cancelled.remove(key);
    if (_running.containsKey(key)) return (_queued[key] ??= Completer<RoomLinkStatus>()).future;
    return _start(key);
  }

  /// Stops the job of node [uuid] before its next request and drops a queued run (the node is being reset or
  /// removed: whatever it confirms now is forgotten with it).
  void cancel(String uuid) {
    final key = normalizeNodeUuid(uuid);
    _cancelled.add(key);
    final queued = _queued.remove(key);
    queued?.complete(const RoomLinkStatus(RoomLinkPhase.pending, detail: 'cancelled'));
  }

  Future<RoomLinkStatus> _start(String key) {
    final job = _run(key).catchError((Object e, StackTrace s) {
      log('ROOMLINK', 'node $key: the job failed: $e');
      return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'internal error');
    });
    _running[key] = job;
    onChanged?.call(key);
    unawaited(job.then((status) {
      _last[key] = status;
      _running.remove(key);
      final next = _queued.remove(key);
      if (next != null) next.complete(_start(key));
      onChanged?.call(key);
    }));
    return job;
  }

  bool _stopped(String key, NodeConfigRecord rec, int generation) =>
      _cancelled.contains(key) || !identical(store.record(key), rec) || rec.generation != generation;

  Future<RoomLinkStatus> _run(String key) async {
    final unicast = await requests.nodeUnicast(key);
    if (unicast == null) return const RoomLinkStatus(RoomLinkPhase.notApplicable);
    final comp = await loadComposition(key);
    if (comp == null) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'the board is being set up');
    if (isInputNodeHeader(comp.cid, comp.pid)) return _runInput(key, unicast, comp);
    final models = roomLinkModels(comp);
    _models[key] = models;
    // the room link is the vendor DP model's: a node without it has none (fix-diff check, note 9)
    if (!models.contains(kKiplVendorModelId)) return const RoomLinkStatus(RoomLinkPhase.notApplicable);
    if (!supported) return const RoomLinkStatus(RoomLinkPhase.unsupported);
    final rec = store.record(key);
    if (rec == null) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'the board is being set up');
    final generation = rec.generation;
    final e0 = comp.elements.first;
    final element = e0.address != 0 ? e0.address : unicast;
    // review L-1: nothing for a board older than 0.8.0 (the configurator reads its MAP before this runs)
    final firmware = recordFirmware(rec);
    if (firmware == null) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'the board is being set up');
    if (!hasRoomLinkFirmware(firmware)) return _undoOnOldFirmware(key, rec, generation, unicast, element, models, firmware);
    final wanted = await wantedGroupOf(key);
    final owned = roomGroups();
    // a refused Add / Overwrite of another group than the one wanted now is not tried again: forgotten
    final stale = [
      for (final e in rec.roomLink.refused.entries)
        if (e.value.add && e.value.group != wanted) e.key,
    ];
    if (stale.isNotEmpty && identical(store.record(key), rec)) {
      stale.forEach(rec.roomLink.refused.remove);
      await store.save(rec);
    }
    RoomLinkStatus status() => roomLinkStatus(
          kipl: true,
          inRoom: inRoomOf?.call(key) ?? wanted != null,
          wanted: wanted,
          models: models,
          record: store.record(key)?.roomLink,
          firmware: firmware,
        );

    // 1) the vendor DP model - the room link itself (review L-2): its list is set to exactly [wanted], or emptied
    const vendor = kKiplVendorModelId;
    final list = rec.roomLink.exactListOf(vendor);
    final vendorDone = list != null && (wanted == null ? list.isEmpty : list.length == 1 && list.contains(wanted));
    if (!vendorDone) {
      if (_stopped(key, rec, generation)) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'cancelled');
      final op = wanted == null ? _LinkOp.deleteAll : _LinkOp.overwrite;
      log('ROOMLINK', 'node $key @${meshHex(unicast)}: vendor DP model '
          '${wanted == null ? 'Delete All' : 'Overwrite = ${meshHex(wanted)}'}');
      try {
        final answered = await _send(key, rec, generation, unicast, element, vendor, wanted, op);
        if (!answered) {
          log('ROOMLINK', 'node $key: no answer - the room link waits for the next connect');
          return RoomLinkStatus(RoomLinkPhase.pending, group: wanted, detail: 'waiting for the board');
        }
      } on MeshLinkDownException {
        return RoomLinkStatus(RoomLinkPhase.pending, group: wanted, detail: 'not connected');
      }
    }

    // 2) the Scene Server - room scenes, best effort (review L-3): an old room's group leaves (Delete), the room's
    //    comes (Add); nothing but room groups is ever deleted there - its slots hold the Input Node groups too
    if (models.contains(kSigSceneServer)) {
      final link = rec.roomLink;
      final known = <int>{
        ...link.groupsOf(kSigSceneServer),
        ...link.unsureOf(kSigSceneServer),
        // what the phone's mesh database records (another installation of this phone, an imported network)
        for (final g in e0.subscriptions[kSigSceneServer] ?? const <int>[])
          if (owned.contains(g)) g,
      };
      final ops = <(_LinkOp, int)>[
        for (final g in known)
          if (g != wanted) (_LinkOp.delete, g),
        if (wanted != null && !link.groupsOf(kSigSceneServer).contains(wanted)) (_LinkOp.add, wanted),
      ];
      if (ops.isNotEmpty) {
        log('ROOMLINK', 'node $key @${meshHex(unicast)}: Scene Server ${[
          for (final (op, g) in ops) '${op == _LinkOp.add ? '+' : '-'} ${meshHex(g)}',
        ].join(', ')}');
      }
      try {
        for (final (op, group) in ops) {
          if (_stopped(key, rec, generation)) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'cancelled');
          final answered = await _send(key, rec, generation, unicast, element, kSigSceneServer, group, op);
          if (!answered) {
            log('ROOMLINK', 'node $key: the Scene Server did not answer - room scenes wait for the next connect');
            break;
          }
        }
      } on MeshLinkDownException {
        log('ROOMLINK', 'node $key: the link went down - room scenes wait for the next connect');
      }
    }
    final done = status();
    log('ROOMLINK', 'node $key: ${done.text}${done.scenes == null ? '' : '; ${done.scenes!.text}'}');
    return done;
  }

  /// 1.8.0 (I-93.1, L-93.2): the room link of an AD IO Module - its vendor model's list set to exactly [room group]
  /// (Overwrite) while it is in a room, emptied (Delete All) when it left one; nothing for firmware older than 0.4.0,
  /// nothing while the firmware is not known, nothing for a module that never held a room group and is in none.
  Future<RoomLinkStatus> _runInput(String key, int unicast, KiplComposition comp) async {
    // not a KIPL board: modelsOf stays empty (MeshController.isKiplBoard reads it)
    _models[key] = const [];
    const model = kInputVendorModelId;
    final ask = inputFirmwareOf;
    if (ask == null || inputRoomLinkModels(comp).isEmpty) return const RoomLinkStatus(RoomLinkPhase.notApplicable);
    if (!supported) return const RoomLinkStatus(RoomLinkPhase.unsupported);
    final rec = store.record(key);
    if (rec == null) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'the module is being set up');
    final generation = rec.generation;
    final e0 = comp.elements.first;
    final element = e0.address != 0 ? e0.address : unicast;
    final List<int>? firmware;
    try {
      firmware = await ask(key);
    } on MeshLinkDownException {
      return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'not connected');
    }
    if (firmware == null) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'the module did not say its firmware');
    if (!isRoomFirmware(firmware)) {
      log('ROOMLINK', 'node $key: AD IO firmware ${firmware.join('.')} has no room link (0.4.0 and later) - nothing sent');
      return const RoomLinkStatus(RoomLinkPhase.needsFirmware, detail: kInputRoomLinkFirmwareText);
    }
    final wanted = await wantedGroupOf(key);
    final link = rec.roomLink;
    final list = link.exactListOf(model);
    final neverHeld = list == null && link.groupsOf(model).isEmpty && link.unsureOf(model).isEmpty;
    final done = wanted == null
        ? (neverHeld || (list != null && list.isEmpty))
        : (list != null && list.length == 1 && list.contains(wanted));
    if (!done) {
      if (_stopped(key, rec, generation)) return const RoomLinkStatus(RoomLinkPhase.pending, detail: 'cancelled');
      log('ROOMLINK', 'node $key @${meshHex(unicast)}: AD IO vendor model '
          '${wanted == null ? 'Delete All' : 'Overwrite = ${meshHex(wanted)}'}');
      try {
        final answered = await _send(key, rec, generation, unicast, element, model, wanted,
            wanted == null ? _LinkOp.deleteAll : _LinkOp.overwrite);
        if (!answered) {
          log('ROOMLINK', 'node $key: no answer - the room link waits for the next connect');
          return RoomLinkStatus(RoomLinkPhase.pending, group: wanted, detail: 'waiting for the module');
        }
      } on MeshLinkDownException {
        return RoomLinkStatus(RoomLinkPhase.pending, group: wanted, detail: 'not connected');
      }
    }
    final result = inputRoomLinkStatus(
      inRoom: inRoomOf?.call(key) ?? wanted != null,
      wanted: wanted,
      record: store.record(key)?.roomLink,
      firmware: firmware,
    );
    log('ROOMLINK', 'node $key: ${result.text}');
    return result;
  }

  /// A board older than 0.8.0 (review L-1) gets no room-link message - except, once, a Subscription Delete of each
  /// room group this phone's record says it may hold: what the first 1.4.0 build subscribed there (fix-diff check,
  /// note 4). Then it is exactly the 1.3.0 board again, and the groups of deleted rooms can leave the network.
  Future<RoomLinkStatus> _undoOnOldFirmware(String key, NodeConfigRecord rec, int generation, int unicast, int element,
      List<int> models, List<int> firmware) async {
    final leftovers = <(int, int)>[
      for (final m in models)
        for (final g in {...rec.roomLink.groupsOf(m), ...rec.roomLink.unsureOf(m)}) (m, g),
    ];
    if (leftovers.isEmpty) {
      log('ROOMLINK', 'node $key: firmware ${firmware.join('.')} has no room link (0.8.0 and later) - nothing sent');
      return const RoomLinkStatus(RoomLinkPhase.needsFirmware);
    }
    log('ROOMLINK', 'node $key: firmware ${firmware.join('.')} has no room link - the room groups an earlier build '
        'subscribed leave it: ${[for (final (m, g) in leftovers) '${meshHex(g)} ${meshHex(m)}'].join(', ')}');
    try {
      for (final (model, group) in leftovers) {
        if (_stopped(key, rec, generation)) break;
        if (!await _send(key, rec, generation, unicast, element, model, group, _LinkOp.delete)) break;
      }
    } on MeshLinkDownException {
      log('ROOMLINK', 'node $key: not connected - the old room groups leave at the next connect');
    }
    return const RoomLinkStatus(RoomLinkPhase.needsFirmware);
  }

  static bool _transient(int status) =>
      status == kStatusStorageFailure || status == kStatusTemporarilyUnable || status == kStatusUnspecifiedError;

  /// One Subscription Add / Delete / Overwrite / Delete All with its attempts; false when the node never answered.
  /// What the message may change is written before it goes out ([NodeConfigStore.noteRoomLinkSending]); an answer is
  /// recorded at once (a refusal included); nothing is recorded once the job was stopped.
  Future<bool> _send(String key, NodeConfigRecord rec, int generation, int unicast, int element, int model, int? group,
      _LinkOp op) async {
    final timeout = kPolicyRoomLink.timeout;
    final what = switch (op) {
      _LinkOp.add => 'Subscription Add ${meshHex(group!)}',
      _LinkOp.delete => 'Subscription Delete ${meshHex(group!)}',
      _LinkOp.overwrite => 'Subscription Overwrite ${meshHex(group!)}',
      _LinkOp.deleteAll => 'Subscription Delete All',
    };
    // the group may be on the node from now on until its answer says otherwise - an Add's or an Overwrite's (fix-diff
    // check, finding 1: a lost Overwrite left its group untracked, and a deleted room's group could leave the network
    // while a board still held it), and a Delete's until it is confirmed (note 8)
    final before = store.record(key)?.roomLink;
    final wasExact = before?.exact.contains(model) ?? false;
    final wasUnsure = group != null && (before?.unsureOf(model).contains(group) ?? false);
    await store.noteRoomLinkSending(key, model,
        group: group, wholeList: op == _LinkOp.overwrite || op == _LinkOp.deleteAll);
    for (var t = 0; t < kPolicyRoomLink.tries; t++) {
      int? status;
      try {
        status = switch (op) {
          _LinkOp.add => await requests.subscriptionAdd(unicast, element, model, group!, timeout),
          _LinkOp.delete => await requests.subscriptionDelete(unicast, element, model, group!, timeout),
          _LinkOp.overwrite => await requests.subscriptionOverwrite(unicast, element, model, group!, timeout),
          _LinkOp.deleteAll => await requests.subscriptionDeleteAll(unicast, element, model, timeout),
        };
      } on MeshLinkDownException {
        // no link at the first attempt: the message never left the phone (MeshRequests hands nothing to the library
        // without a link), so the record says again what it said before; after an unanswered attempt it stays "maybe"
        if (t == 0 && !_stopped(key, rec, generation)) {
          await store.noteRoomLinkNotSent(key, model, group: group, wasExact: wasExact, wasUnsure: wasUnsure);
        }
        rethrow;
      }
      onRequestOutcome?.call(status != null);
      if (status == null) continue;
      if (_stopped(key, rec, generation)) return true;
      if (status == kStatusSuccess) {
        switch (op) {
          case _LinkOp.add:
            await store.noteRoomLink(key, model, group!, added: true);
          case _LinkOp.delete:
            await store.noteRoomLink(key, model, group!, added: false);
          case _LinkOp.overwrite:
            await store.noteRoomLinkSet(key, model, group);
          case _LinkOp.deleteAll:
            await store.noteRoomLinkSet(key, model, null);
        }
        return true;
      }
      log('ROOMLINK', 'node $key: $what ${meshHex(model)} answered ${meshHex(status, 2)} '
          '(${subscriptionStatusText(status)})');
      if (_transient(status) && t + 1 < kPolicyRoomLink.tries) {
        await Future<void>.delayed(retryWait);
        continue;
      }
      await store.noteRoomLinkRefused(key, model, group ?? 0x0000, status,
          add: op == _LinkOp.add || op == _LinkOp.overwrite);
      return true;
    }
    return false;
  }
}
