// command_engine.dart - Lumflux Swift 1.1.0 (V0.6.0): single and bulk Sets, and the tiles' truth
// (design 4.7, contract C-10.2, decision D5).
//
// Statuses are the truth (D5). A tile shows the last state a node reported plus an optional pending
// target while a command runs; nothing is ever reverted. The engine is the app's one status
// listener: every Generic OnOff / Level Status, STATES STATUS and DP STATUS updates the tile of the
// element it came from, so a status that arrives after a command gave up still updates the tile
// (review P16).
//
// Single Set (C-10.2):
//   1 pending target on the tile; 2 TID = low byte of the provisioner's sequence number;
//   3 listen for statuses of that element, then send;
//   4 a status whose present state = the target -> ok;
//   5 after 2000 ms without one: 1 retry with a new TID; after another 2000 ms: notApplied (statuses
//     came, none matching) or noAnswer (none);
//   6 pending cleared.
// A Set the MAP says the node refuses is never sent (ON needs b2, OFF needs b0, Level needs b3).
// One command at a time per element; a newer target replaces the queued one; taps closer than 60 ms
// are merged. 1.7.0 (review of the V2 fixes, R2-1): a command whose element has a newer target waiting
// is not retried (an outdated target is never sent again); on a CURTAIN (a motor) the newer target also
// ends the running command's wait at once - superseded - so a Stop goes out right after its Open instead
// of after the Open's 2 x 2 s. Lamps, fans and dimmers keep 1.4.0's order: the running command ends,
// then the latest target. Bulk (All ON/OFF, scenes): at most 8 in flight per node, nodes served in turn, 25 ms
// between sends, only tiles whose truth differs from the target.
//
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-2): the verdict comes sooner -
//   - leading edge: a tap on an element with nothing running, queued or waiting is sent at once; only a second tap within
//     [kTapDebounce] waits the 60 ms merge (1.8.0: every tap waited 60 ms);
//   - each attempt waits [kSetStatusWait] = 1200 ms (was 2000 ms; the board answers within 1000 ms);
//   - a status that does not show the target and arrives at least [kSetAnswerAfter] after the send is the board's
//     answer: the attempt ends [kSetMismatchEnd] later (unless the target follows) and the Set is NOT sent again -
//     notApplied at about 350 ms instead of 4 s; only a Set without an answer is retried;
//   - dispose ends a running command too (noLink, nothing more sent);
//   - [CommandEngine.onReported] tells the app what a node itself reported (a key-only tile keeps its own report, L-6),
//     [CommandEngine.idleFor] how long the user's commands have been idle (the publication upgrade waits for it, L-3),
//     and a STATES snapshot asked at [CommandEngine.noteStatesAsked] no longer overwrites an element status heard after
//     the ask (the page STATES GET of L-3 made that race likely).
// 1.9.0 review fixes (30-Oct-2026, review lumflux_190):
//   - L190-1: the board sends every Set's status twice (its publication of the change, then the Set's answer, 90 ..
//     270 ms apart). The second copy reached the NEXT Set of the element (a tap ON, then OFF while ON ran) and, from
//     100 ms after that send, ended it as notApplied without a retry - a false "did not switch" toast while the lamp did
//     switch. A status that shows the state the element's last Set was confirmed with, within [kSetEchoWindow] of that
//     confirmation, is now that copy: heard (the watchdog), but neither the answer nor a mismatch of the running Set;
//   - L190-13: a bulk Set waits [kBulkStatusWait] (2000 ms) per attempt - its board's queue is long then; a tap keeps
//     [kSetStatusWait].
// 1.9.0 re-check fixes (30-Oct-2026, FIX_lumflux_2):
//   - recheck-lumflux-1: a command's target is told to the app ([onTileChanged]) after the command is registered, so
//     [isBusy] is true for its element at that moment. It was told before: the app took the target for one copied from
//     the owner and dropped it - a key-only tile with no owner, or whose owner is unreachable, showed no target at its
//     own tap (a dimmer's slider snapped back) until the board answered;
//   - recheck-lumflux-2: an element's last Set that went out and ended without an answer (superseded by a newer target,
//     or no answer) is remembered too. Its statuses can come late from a loaded radio queue (latency.md: 1-3 s), right
//     into the next Set's wait - a status showing its target up to its own wait + [kSetEchoWindow] after its last send
//     is that Set's, not an answer of the next one (until a later Set of the element is confirmed).
// 1.9.0 re-check fixes 2 (30-Oct-2026, FIX_lumflux_3):
//   - recheck2-lumflux-1: that window ended at a fixed time, so a tap ON then OFF whose statuses all came more than
//     about 2.05 s late (well inside latency.md's 1-3 s) still ended the OFF as "did not switch": ON's first copy was
//     excused, its second one 150 ms later was not. Nothing bounds when a late status reaches the phone (one radio
//     FIFO, 90 ms per PDU, seconds of backlog - latency.md R1 / R4), so the window is now held open through the next
//     Set's first wait, and for [kSetEchoWindow] after each status it excused (its other copy follows); the next Set's
//     retry, past it, still judges a refusal - unless the board answers that retry 200 ms or more sooner than the first
//     send, whose excused answer held the window over it: then "did not answer" (FIX_lumflux_4). A tap ON then an OFF
//     tapped within ON's first wait is covered up to 2.4 s of delay - beyond that the OFF's own status cannot come
//     within its 2 x 1.2 s anyway (FIX_lumflux_4: an OFF tapped later was not, when ON was confirmed on its retry).
// 1.9.0 re-check fixes 3 (30-Oct-2026, FIX_lumflux_4):
//   - recheck3-lumflux-1: a Set confirmed on its retry may have been confirmed by its first send's late status; the
//     retry's answer then comes as late, 1.2 s after that status - past the confirmation's [kSetEchoWindow] - and was
//     taken for the next Set's answer (a tap ON whose statuses came 1.2 .. 2.4 s late, OFF tapped after ON's first
//     wait: "did not switch" while the lamp went off; the same after a Room ON entry). Such a Set now keeps the window
//     of an unanswered one: its wait + [kSetEchoWindow] after its last send, held the same way (FIX_lumflux_5: a bulk
//     Set's longer - below). A tap ON then OFF is covered up to 2.4 s of delay whenever OFF is tapped, except when the
//     answer to ON's retry comes more than 2.2 s after that retry and also after OFF's first wait, or OFF goes out
//     once those 2.2 s are over and 100 ms or more before that answer (FIX_lumflux_5: with every status equally late,
//     2.3 .. 2.4 s and OFF tapped 3.4 .. 3.5 s after ON; wider when the retry's answer comes later than the first
//     send's status). The cost: a refusal of the next Set (DND in a vacant room) that the board answers faster than
//     the confirmed Set's latency, counted from that Set's FIRST send (1.3 s when the first send was lost and the
//     retry answered in 100 ms), may read "did not answer" (its retry's answer falls inside the window); one answered
//     as late is still judged.
//   - recheck3-lumflux-n1: the hold for an excused status's other copy stays [kSetEchoWindow]; cut to one Set's pair
//     spacing (300 ms) it would split the pairs a board's pass spreads (up to 4 publications and a DP STATUS go out
//     before its answers; it answers first when its publication budget is spent).
// 1.9.0 re-check fixes 4 (30-Oct-2026, FIX_lumflux_5):
//   - recheck4-lumflux-1: a bulk Set can be confirmed by statuses up to 2 x [kBulkStatusWait] (4 s) late, but a bulk Set
//     confirmed on its retry kept that window only to its retry + 3 s: Room ON, then Room OFF / All OFF / a scene 5 s
//     or more after it, every status 3.2 .. 4 s late, still ended the OFF entry as "did not switch" while the lamp went
//     off. A bulk Set confirmed on its retry now keeps the window its own latency (from its first send) +
//     [kSetEchoWindow] after its retry; a tap keeps its wait (a longer window hides more of a DND tap's refusals).
//     Room ON then a bulk OFF is covered up to 4 s of delay whenever the OFF comes (while the retry's answer is at
//     most 1 s later than the first send's status); the cost is the one above, after a scene with a DND in it, and
//     after a bulk Set (latency 2 s or more) a DND tap's refusal within about 3 s of its confirmation reads "did not
//     answer" even when answered as late (re-check 5 note).
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 merged): [CommandEngine.bulkValues] - the curtains of All ON / All OFF and a
//   board's ON / OFF (Keetronics' feature) as bulk Level Sets on this bulk path (bulk waits, pacing, idle clock, the app
//   told after the job is queued); Keetronics' unused bulkMixed (a fork of the 1.7.0 bulk) is gone.
//
// Pure logic over MeshRequests: it runs in `flutter test` with fake_async.

import 'dart:async';

import 'kipl_contract.dart';
import 'kipl_device_map.dart';
import 'kipl_level_map.dart';
import 'mesh_requests.dart';

/// What the engine needs of a tile (design 4.4 "Tile model"). The app's LampElement implements it;
/// the names are the design's, so public fields with these names satisfy the interface.
abstract class CommandTile {
  /// Primary unicast address of the node (element 0).
  int get nodeUnicastAddress;

  /// Unicast address of the device element (node unicast + element index).
  int get elementAddress;

  /// V3 device type (kDevSwitch .. kDevScene); only kDevCurtain changes how levels are read here.
  /// Generic nodes: any other value, e.g. -1.
  int get deviceType;

  /// Device number, 1-based (with [deviceType], the device's own DP word for DP STATUS).
  int get deviceNumber;

  /// Generic OnOff / Level servers (composition; MAP b0 / b1).
  bool get hasOnOff;
  bool get hasLevel;

  /// MAP b2 "OnOff Set 1 accepted" / b3 "Level Set accepted"; true when no MAP was read.
  bool get onOffOnOk;
  bool get levelSetOk;

  /// The DP the Level carries and its raw range (MAP, else defaultLevelRange / defaultLevelDp).
  int get levelDp;
  int get levelMin;
  int get levelMax;

  /// TRUTH: the last OnOff state the node reported (null = unknown).
  abstract bool? onOff;

  /// TRUTH: the last level the node reported, int16 (null = unknown).
  abstract int? level;

  /// The OnOff target while a command runs (null = none).
  abstract bool? pendingOnOff;

  /// The raw value target (slider units; curtain: 0 stop, 1 open, 2 close) while a Level command
  /// runs (null = none).
  abstract int? pendingValue;
}

/// True when [tile]'s Generic OnOff can do anything: it has an OnOff server and, on a lone-value
/// device (MAP b2 clear: only the Level DP is exposed, OFF only), the Level range holds the raw
/// value 0 that OFF sets (fix_lumflux R10: a lone set temperature 16..32 has no off value, and the
/// firmware refuses its OnOff Set 0, FW-M deviation 4). The tiles show a switch, and scenes and
/// All ON / OFF use the tile, only when this is true.
bool tileCanSwitch(CommandTile tile) => tile.hasOnOff && (tile.onOffOnOk || tile.levelMin <= 0);

/// A plain [CommandTile] (the tests use it; the app may extend it).
class BasicCommandTile implements CommandTile {
  BasicCommandTile({
    required this.nodeUnicastAddress,
    required this.elementAddress,
    this.deviceType = kDevSwitch,
    this.deviceNumber = 1,
    this.hasOnOff = true,
    this.hasLevel = false,
    this.onOffOnOk = true,
    this.levelSetOk = false,
    this.levelDp = 0,
    this.levelMin = 0,
    this.levelMax = 1,
    this.onOff,
    this.level,
  });

  /// A tile for element [info] of the node at [nodeUnicastAddress] (describeElements output).
  factory BasicCommandTile.fromElementInfo(int nodeUnicastAddress, KiplElementInfo info) => BasicCommandTile(
        nodeUnicastAddress: nodeUnicastAddress,
        elementAddress: info.elementAddress != 0 ? info.elementAddress : nodeUnicastAddress + info.elementIndex,
        deviceType: info.device?.type ?? -1,
        deviceNumber: info.device?.number ?? 0,
        hasOnOff: info.hasOnOff,
        hasLevel: info.hasLevel,
        onOffOnOk: info.onOffOnOk,
        levelSetOk: info.levelSetOk,
        levelDp: info.levelDp,
        levelMin: info.levelMin,
        levelMax: info.levelMax,
      );

  @override
  final int nodeUnicastAddress;
  @override
  final int elementAddress;
  @override
  final int deviceType;
  @override
  final int deviceNumber;
  @override
  final bool hasOnOff;
  @override
  final bool hasLevel;
  @override
  final bool onOffOnOk;
  @override
  final bool levelSetOk;
  @override
  final int levelDp;
  @override
  final int levelMin;
  @override
  final int levelMax;
  @override
  bool? onOff;
  @override
  int? level;
  @override
  bool? pendingOnOff;
  @override
  int? pendingValue;

  /// What the switch shows: the pending target, else the truth, else off.
  bool get displayOn => pendingOnOff ?? onOff ?? false;

  @override
  String toString() => 'tile ${meshHex(elementAddress)}';
}

/// How a command ended.
enum CommandOutcome {
  /// A status with present state = target arrived (bulk: or the truth already was the target).
  ok,

  /// Statuses arrived, none with the target, after the retry (the node refused or the load did not
  /// switch).
  notApplied,

  /// No status at all after the retry.
  noAnswer,

  /// The MAP says the node refuses this Set: nothing was sent (C-10.2).
  refused,

  /// A newer command for the same element replaced this one before it was sent.
  superseded,

  /// No proxy link: nothing was sent.
  noLink,

  /// The plugin refused the send (no provisioner, platform error).
  failed,
}

/// The result of one command.
class CommandResult {
  const CommandResult(this.tile, this.outcome, {this.attempts = 0, this.latency, this.skipped = false});

  final CommandTile tile;
  final CommandOutcome outcome;

  /// Sends made (0 when nothing was sent).
  final int attempts;

  /// Time from the first send to the matching status (ok only).
  final Duration? latency;

  /// Bulk: the tile already had the target, so nothing was sent.
  final bool skipped;

  bool get isOk => outcome == CommandOutcome.ok;

  /// The outcomes a toast names (design 4.7).
  bool get isProblem => outcome == CommandOutcome.noAnswer || outcome == CommandOutcome.notApplied;

  @override
  String toString() => '${meshHex(tile.elementAddress)}: ${outcome.name}'
      '${latency == null ? '' : ' ${latency!.inMilliseconds} ms'}${skipped ? ' (already)' : ''}';
}

/// The result of a bulk command.
class BulkResult {
  const BulkResult(this.results);

  final List<CommandResult> results;

  int get total => results.length;
  int get okCount => results.where((r) => r.isOk).length;

  /// The tiles a toast names: noAnswer and notApplied only (design 4.7).
  List<CommandTile> get problemTiles => [
        for (final r in results)
          if (r.isProblem) r.tile,
      ];

  int count(CommandOutcome outcome) => results.where((r) => r.outcome == outcome).length;

  /// No noAnswer, notApplied, noLink or failed.
  bool get allOk => results.every((r) =>
      r.outcome == CommandOutcome.ok || r.outcome == CommandOutcome.refused || r.outcome == CommandOutcome.superseded);

  @override
  String toString() => 'bulk: $okCount/$total ok, ${count(CommandOutcome.noAnswer)} no answer, '
      '${count(CommandOutcome.notApplied)} not applied, ${count(CommandOutcome.refused)} refused';
}

/// Command statistics of one node (diagnostics page; bench D3: median <= 300 ms, max <= 1000 ms).
class CommandStats {
  int ok = 0;
  int notApplied = 0;
  int noAnswer = 0;

  /// The latest latencies in ms (at most [keep]).
  final List<int> latenciesMs = [];
  static const int keep = 200;

  void add(CommandResult result) {
    switch (result.outcome) {
      case CommandOutcome.ok:
        if (result.skipped) return;
        ok++;
        final latency = result.latency;
        if (latency != null) {
          latenciesMs.add(latency.inMilliseconds);
          if (latenciesMs.length > keep) latenciesMs.removeAt(0);
        }
      case CommandOutcome.notApplied:
        notApplied++;
      case CommandOutcome.noAnswer:
        noAnswer++;
      case CommandOutcome.refused:
      case CommandOutcome.superseded:
      case CommandOutcome.noLink:
      case CommandOutcome.failed:
        break;
    }
  }

  int? get medianMs {
    if (latenciesMs.isEmpty) return null;
    final sorted = List.of(latenciesMs)..sort();
    return sorted[sorted.length ~/ 2];
  }

  int? get maxMs => latenciesMs.isEmpty ? null : latenciesMs.reduce((a, b) => a > b ? a : b);

  @override
  String toString() => '$ok ok, $notApplied not applied, $noAnswer no answer, '
      'median ${medianMs ?? '-'} ms, max ${maxMs ?? '-'} ms';
}

enum _Kind { onOff, level }

/// One command for one element.
class _Job {
  _Job(this.tile, this.kind, {this.onOff = false, this.level = 0, this.bulk = false});

  final CommandTile tile;
  final _Kind kind;
  final bool onOff;
  final int level;
  final bool bulk;
  final Completer<CommandResult> done = Completer<CommandResult>();

  int get address => tile.elementAddress;
  int get node => tile.nodeUnicastAddress;

  bool sameSlot(_Job other) => other.address == address && other.kind == kind;

  /// A Level target that switches the device off: raw value 0 of a fan or dimmer with an OnOff
  /// server (fix_lumflux, TW-B finding 1). The firmware keeps a fan's speed (1..4) and a dimmer's
  /// level (1..10) while the device is off (V3 semantics), so its Level Status after "slider to 0"
  /// still carries the old value; the device is off when its OnOff state is 0, which the node
  /// publishes when it changes.
  bool get offTarget =>
      kind == _Kind.level &&
      tile.deviceType != kDevCurtain &&
      tile.hasOnOff &&
      tile.levelMin == 0 &&
      valueOfLevel(tile.levelMin, tile.levelMax, level) == 0;

  /// True when [status] shows this command's target (C-10.2 / design 4.7 step 4). An [offTarget] is
  /// also reached by an OnOff Status 0, or by a Level Status while the tile's OnOff truth is 0.
  bool matches(MeshElementStatus status) {
    if (kind == _Kind.onOff) return status.kind == MeshStatusKind.onOff && status.onOff == onOff;
    if (status.kind == MeshStatusKind.onOff) return offTarget && status.onOff == false;
    if (status.kind != MeshStatusKind.level) return false;
    final got = status.level!;
    if (tile.deviceType == kDevCurtain) return curtainCommand(got) == curtainCommand(level);
    if (valueOfLevel(tile.levelMin, tile.levelMax, got) == valueOfLevel(tile.levelMin, tile.levelMax, level)) {
      return true;
    }
    return offTarget && tile.onOff == false;
  }

  bool sameKind(MeshElementStatus status) =>
      status.kind == (kind == _Kind.onOff ? MeshStatusKind.onOff : MeshStatusKind.level) ||
      (offTarget && status.kind == MeshStatusKind.onOff);

  String get text => kind == _Kind.onOff
      ? 'OnOff ${meshHex(address)} -> ${onOff ? 'ON' : 'OFF'}'
      : 'Level ${meshHex(address)} -> $level';

  void finish(CommandResult result) {
    if (!done.isCompleted) done.complete(result);
  }
}

/// Waits for the status of one attempt; counts the non-matching ones.
class _StatusWaiter {
  _StatusWaiter(this.job, {required this.answerAfter, required this.mismatchEnd, required this.isEcho});

  final _Job job;
  final Completer<bool> _matched = Completer<bool>();
  int mismatches = 0;

  /// 1.9.0 review fix (L190-1): true for the second copy of the element's previous Set's status (the board publishes
  /// the change and then answers that Set) - it is counted in [echoes] only. Re-check fix (recheck-lumflux-2): also for
  /// a late status of a previous Set that ended unanswered.
  final bool Function(MeshElementStatus status) isEcho;
  int echoes = 0;

  /// The status that showed the target (null until one did).
  MeshElementStatus? matchedBy;

  /// 1.9.0 (L-2): a mismatching status this long after the send is the board's answer ...
  final Duration answerAfter;

  /// ... and ends the wait this long after it, unless the target follows.
  final Duration mismatchEnd;

  /// 1.7.0 (R2-1): a newer target for the same element waits - this wait ends now, without a retry.
  bool abandoned = false;

  /// 1.9.0 (L-2): the board answered with a status that is not the target (the Set is not sent again).
  bool answeredMismatch = false;

  bool _answerWindow = false;
  Timer? _windowTimer;
  Timer? _endTimer;

  void abandon() {
    abandoned = true;
    if (!_matched.isCompleted) _matched.complete(false);
  }

  /// The Set went out: from [answerAfter] on, a mismatching status counts as its answer.
  void sent() {
    _windowTimer = Timer(answerAfter, () => _answerWindow = true);
  }

  void offer(MeshElementStatus status) {
    if (_matched.isCompleted || status.source != job.address || !job.sameKind(status)) return;
    if (job.matches(status)) {
      matchedBy = status;
      _matched.complete(true);
    } else if (isEcho(status)) {
      // 1.9.0 review fix (L190-1): the previous Set's answer, right behind its publication (re-check fix
      // recheck-lumflux-2: or the late status of a previous Set that ended unanswered) - it says nothing of this Set
      echoes++;
    } else {
      mismatches++;
      if (_answerWindow && _endTimer == null) {
        answeredMismatch = true;
        _endTimer = Timer(mismatchEnd, () {
          if (!_matched.isCompleted) _matched.complete(false);
        });
      }
    }
  }

  Future<bool> wait(Duration timeout) {
    final timer = Timer(timeout, () {
      if (!_matched.isCompleted) _matched.complete(false);
    });
    return _matched.future.whenComplete(() {
      timer.cancel();
      _windowTimer?.cancel();
      _endTimer?.cancel();
    });
  }
}

class _Debounce {
  _Debounce(this.job, this.timer);
  final _Job job;
  final Timer timer;
}

/// 1.9.0 review fix (L190-1): an element's last confirmed Set - when, and the state the element showed then (the
/// status that matched, and the tile's other truth field).
class _Confirmed {
  _Confirmed(this.at, this.onOff, this.level);
  final DateTime at;
  final bool? onOff;
  final int? level;
}

/// Re-check fix (recheck-lumflux-2): an element's last Set that went out and ended without its answer (superseded, or no
/// answer) - its statuses may still come while the next Set of the element waits; until [until] (re-check fix
/// recheck2-lumflux-1: a later [until] replaces the record while the window is held open). Re-check fix
/// (recheck3-lumflux-1): also a Set confirmed on its retry - the answer to its last send may still come.
class _Unanswered {
  _Unanswered(this.job, this.until);
  final _Job job;
  final DateTime until;
}

/// Single and bulk Sets, and the truth of the tiles. Create one per app; it listens to the
/// statuses from construction until [dispose].
class CommandEngine {
  CommandEngine({
    required this.requests,
    this.log = meshLogNothing,
    DateTime Function()? now,
    this.statusWait = kSetStatusWait,
    this.retries = kSetRetries,
    this.inFlightPerNode = kBulkInFlightPerNode,
    this.sendGap = kBulkSendGap,
    this.tapDebounce = kTapDebounce,
    this.answerAfter = kSetAnswerAfter,
    this.mismatchEnd = kSetMismatchEnd,
    this.bulkStatusWait = kBulkStatusWait,
    this.echoWindow = kSetEchoWindow,
  }) : _now = now ?? DateTime.now {
    _statusSub = requests.elementStatuses.listen(_onStatus);
    _vendorSub = requests.vendorMessages.listen(_onVendor);
  }

  final MeshRequests requests;
  final MeshLogger log;
  final DateTime Function() _now;

  /// C-10.2: wait for a matching status after each send.
  final Duration statusWait;

  /// C-10.2: retries after the first send.
  final int retries;

  /// C-10.2: acknowledged Sets in flight per node.
  final int inFlightPerNode;

  /// C-10.2: gap between two sends.
  final Duration sendGap;

  /// Design 4.7: taps on one switch closer than this are merged. 1.9.0 (L-2): only a tap that follows another one (or
  /// one on an element whose command runs) waits; the first tap goes at once.
  final Duration tapDebounce;

  /// 1.9.0 (L-2): a status that does not show the target is the board's answer from this long after the send ...
  final Duration answerAfter;

  /// ... and ends the attempt this long after it: notApplied, without a retry.
  final Duration mismatchEnd;

  /// 1.9.0 review fix (L190-13): the wait of a bulk Set's attempt (its board's queue is long then).
  final Duration bulkStatusWait;

  /// 1.9.0 review fix (L190-1): a status showing the state an element's last Set was confirmed with is that Set's
  /// second copy for this long after the confirmation. Re-check fix (recheck2-lumflux-1): the window of an unanswered
  /// Set is held this long after each late status of it that was excused, for its other copy.
  final Duration echoWindow;

  /// Called when the truth or the pending target of a tile changed (the app redraws). Re-check fix
  /// (recheck-lumflux-1): a command's own target is told once the command is registered - [isBusy] is true for its
  /// element then (the app keeps that target; a target it copied to an idle tile is not the tile's own).
  void Function(CommandTile tile)? onTileChanged;

  /// 1.9.0 (L-6): called when a node's own message set a tile's truth (an element status, a STATES page, a DP STATUS),
  /// before [onTileChanged] - [onOff] / [level] say which truth fields the message carried. The app keeps what the board
  /// itself reported (a key-only tile then shows its owner's).
  void Function(CommandTile tile, {required bool onOff, required bool level})? onReported;

  /// Told after every attempt whether the node answered at all (the link's watchdog).
  void Function(bool answered)? onRequestOutcome;

  late final StreamSubscription<MeshElementStatus> _statusSub;
  late final StreamSubscription<MeshVendorMessage> _vendorSub;

  final Map<int, CommandTile> _tiles = {};
  final Map<String, _Debounce> _debounces = {};
  final Map<int, List<_Job>> _queues = {};
  final Map<int, _Job> _running = {};
  final Map<int, int> _inFlight = {};
  final List<int> _nodeOrder = [];
  int _nextNode = 0;
  final List<_StatusWaiter> _waiters = [];
  Future<void> _gateTail = Future<void>.value();
  final Map<int, CommandStats> _stats = {};
  final CommandStats _allStats = CommandStats();
  bool _disposed = false;

  /// 1.9.0 (L-2): the last tap per element and kind (the 60 ms merge only for a tap that follows it).
  final Map<String, DateTime> _lastTap = {};

  /// 1.9.0 (L-3): when a command was last asked for or ended ([idleFor]).
  DateTime? _lastActivity;

  /// 1.9.0: when the app asked each node's STATES ([noteStatesAsked]), and when each element's own status came.
  final Map<int, DateTime> _statesAskedAt = {};
  final Map<int, DateTime> _statusAt = {};

  /// 1.9.0: a STATES ask older than this no longer guards its answer (it was lost; a later page is not ours).
  static const Duration _statesAskValid = Duration(seconds: 6);

  /// 1.9.0 review fix (L190-1): per element, its last confirmed Set.
  final Map<int, _Confirmed> _confirmed = {};

  /// Re-check fix (recheck-lumflux-2): per element, its last Set that went out and ended without an answer (re-check
  /// fix recheck3-lumflux-1: or was confirmed on its retry).
  final Map<int, _Unanswered> _unanswered = {};

  // ---- tiles ------------------------------------------------------------------------------------

  /// Replaces the tiles the statuses are applied to (call it whenever the app rebuilds its tiles).
  void setTiles(Iterable<CommandTile> tiles) {
    _tiles
      ..clear()
      ..addAll({for (final t in tiles) t.elementAddress: t});
  }

  /// The tile of element [address], or null.
  CommandTile? tileAt(int address) => _tiles[address];

  /// Commands of node [nodeUnicast] currently in flight (sent or waiting at the send gap).
  int inFlight(int nodeUnicast) => _inFlight[nodeUnicast] ?? 0;

  /// True while a command for element [address] runs or waits.
  bool isBusy(int address) =>
      _running.containsKey(address) ||
      _queues.values.any((q) => q.any((j) => j.address == address)) ||
      _debounces.values.any((d) => d.job.address == address);

  /// Statistics of node [nodeUnicast] (all nodes when null).
  CommandStats stats([int? nodeUnicast]) =>
      nodeUnicast == null ? _allStats : _stats.putIfAbsent(nodeUnicast, CommandStats.new);

  /// 1.9.0 (L-3): true while no command runs, waits in a queue or in the tap merge.
  bool get isIdle => _running.isEmpty && _queues.values.every((q) => q.isEmpty) && _debounces.isEmpty;

  /// 1.9.0 (L-3): how long the user's commands have been idle - zero while one runs or waits; a day when none ever ran.
  /// The publication upgrade sends nothing until it is long enough.
  Duration idleFor() {
    if (!isIdle) return Duration.zero;
    final last = _lastActivity;
    return last == null ? const Duration(days: 1) : _now().difference(last);
  }

  void _active() => _lastActivity = _now();

  /// 1.9.0: the app sent node [nodeUnicast] a STATES GET now - an element status heard after this keeps its tile's truth
  /// when the (older) snapshot arrives.
  void noteStatesAsked(int nodeUnicast) => _statesAskedAt[nodeUnicast] = _now();

  // ---- commands ---------------------------------------------------------------------------------

  /// Switches [tile] on or off (a tap). Taps within [tapDebounce] are merged: the earlier ones end
  /// as superseded. 1.9.0 (L-2): the first tap on an idle element is sent at once; the taps that follow it within
  /// [tapDebounce] are merged into the one sent after it.
  Future<CommandResult> setOnOff(CommandTile tile, bool on) {
    final refusal = _onOffRefusal(tile, on);
    if (refusal != null) {
      log('CMD', 'OnOff ${meshHex(tile.elementAddress)} -> ${on ? 'ON' : 'OFF'} not sent: $refusal');
      return Future.value(CommandResult(tile, CommandOutcome.refused));
    }
    tile.pendingOnOff = on;
    _active();
    final job = _Job(tile, _Kind.onOff, onOff: on);
    _debounced(job);
    // re-check fix (recheck-lumflux-1): told once the job is in the merge or the queue - the app sees its element busy
    _changed(tile);
    return job.done.future;
  }

  /// Sets the Generic Level of [tile] (int16). Sliders call it on onChangeEnd; while a Level Set of
  /// the tile runs, only the latest target waits.
  Future<CommandResult> setLevel(CommandTile tile, int level) {
    if (!tile.hasLevel || !tile.levelSetOk) {
      log('CMD', 'Level ${meshHex(tile.elementAddress)} not sent: the node does not accept Level Set');
      return Future.value(CommandResult(tile, CommandOutcome.refused));
    }
    final target = level.clamp(kLevelMin, kLevelMax);
    tile.pendingValue = valueForDevice(tile.deviceType, tile.levelMin, tile.levelMax, target);
    _active();
    final job = _Job(tile, _Kind.level, level: target);
    _enqueue(job);
    // re-check fix (recheck-lumflux-1): told once the job is queued (or runs)
    _changed(tile);
    return job.done.future;
  }

  /// Sets [tile] to raw value [value] in slider units (fan 0..4, dimmer 0..10, thermostat 16..32;
  /// curtain 1 open, 0 stop, 2 close) through its Generic Level (C-7).
  Future<CommandResult> setValue(CommandTile tile, int value) =>
      setLevel(tile, levelForDevice(tile.deviceType, tile.levelMin, tile.levelMax, value));

  /// All ON / All OFF and scenes: (tile, on) pairs. Only tiles whose truth differs from the target
  /// are sent (all of them when every truth matches already); refused tiles are skipped.
  Future<BulkResult> bulkOnOff(Iterable<(CommandTile, bool)> targets) async {
    final list = targets.toList();
    final sendable = [
      for (final t in list)
        if (_onOffRefusal(t.$1, t.$2) == null) t,
    ];
    var toSend = sendable.where((t) => t.$1.onOff != t.$2).toList();
    if (toSend.isEmpty) toSend = sendable;
    log('CMD', 'bulk: ${list.length} tiles, ${toSend.length} to send');
    _active();
    final futures = <Future<CommandResult>>[];
    for (final t in list) {
      final tile = t.$1;
      if (!sendable.contains(t)) {
        futures.add(Future.value(CommandResult(tile, CommandOutcome.refused)));
      } else if (!toSend.contains(t)) {
        futures.add(Future.value(CommandResult(tile, CommandOutcome.ok, skipped: true)));
      } else {
        tile.pendingOnOff = t.$2;
        final job = _Job(tile, _Kind.onOff, onOff: t.$2, bulk: true);
        // queue every job first and start them together below: started one by one, the first node's
        // jobs would all take their send slots before the second node's (design 4.7: interleaved)
        _enqueue(job, start: false);
        // re-check fix (recheck-lumflux-1): told once the job is queued
        _changed(tile);
        futures.add(job.done.future);
      }
    }
    _pump();
    final result = BulkResult(await Future.wait(futures));
    log('CMD', result.toString());
    return result;
  }

  /// 1.10.0 (Keetronics 1.7.0+9: All ON / All OFF and a board's ON / OFF move the curtains too), on our bulk path -
  /// replaces Keetronics' bulkMixed (a fork of the 1.7.0 bulk: no idle clock, the app told before the job was queued).
  /// (tile, raw value) pairs - a curtain's kCurtainOpen / kCurtainClose - as BULK Level Sets (review fix L190-13:
  /// [kBulkStatusWait] per attempt, the board's queue is long during a bulk), queued with the other bulk jobs and
  /// started by one [_pump] (nodes served in turn, [kBulkInFlightPerNode]). A tile whose node does not accept Level Set
  /// is refused (nothing sent). Every value is sent: a curtain's Open is a move, not a state ("already there" does not
  /// apply). Queued in the same turn as a [bulkOnOff], its jobs follow the OnOff ones.
  Future<BulkResult> bulkValues(Iterable<(CommandTile, int)> targets) async {
    final list = targets.toList();
    log('CMD', 'bulk values: ${list.length} tiles');
    _active();
    final futures = <Future<CommandResult>>[];
    for (final (tile, value) in list) {
      if (!tile.hasLevel || !tile.levelSetOk) {
        log('CMD', 'Level ${meshHex(tile.elementAddress)} not sent: the node does not accept Level Set');
        futures.add(Future.value(CommandResult(tile, CommandOutcome.refused)));
        continue;
      }
      final target = levelForDevice(tile.deviceType, tile.levelMin, tile.levelMax, value).clamp(kLevelMin, kLevelMax);
      tile.pendingValue = valueForDevice(tile.deviceType, tile.levelMin, tile.levelMax, target);
      final job = _Job(tile, _Kind.level, level: target, bulk: true);
      _enqueue(job, start: false);
      // re-check fix (recheck-lumflux-1): told once the job is queued
      _changed(tile);
      futures.add(job.done.future);
    }
    _pump();
    final result = BulkResult(await Future.wait(futures));
    log('CMD', result.toString());
    return result;
  }

  /// Stops listening; commands still waiting end as noLink. 1.9.0: a running command too - its wait ends now and it is
  /// not sent again.
  Future<void> dispose() async {
    _disposed = true;
    for (final w in List.of(_waiters)) {
      w.abandon();
    }
    for (final d in _debounces.values) {
      d.timer.cancel();
      d.job.finish(CommandResult(d.job.tile, CommandOutcome.noLink));
    }
    _debounces.clear();
    for (final q in _queues.values) {
      for (final j in q) {
        j.finish(CommandResult(j.tile, CommandOutcome.noLink));
      }
      q.clear();
    }
    await _statusSub.cancel();
    await _vendorSub.cancel();
  }

  // ---- truth --------------------------------------------------------------------------------------

  void _changed(CommandTile tile) => onTileChanged?.call(tile);

  void _onStatus(MeshElementStatus status) {
    final tile = _tiles[status.source];
    if (tile != null) {
      if (status.kind == MeshStatusKind.onOff) {
        tile.onOff = status.onOff;
      } else {
        tile.level = status.level;
      }
      _statusAt[status.source] = _now();
      onReported?.call(tile, onOff: status.kind == MeshStatusKind.onOff, level: status.kind == MeshStatusKind.level);
      _changed(tile);
    }
    for (final waiter in List.of(_waiters)) {
      waiter.offer(status);
    }
  }

  void _onVendor(MeshVendorMessage message) {
    if (message.opcode == kOpStatesStatus) {
      final page = KiplStatesPage.decode(message.parameters);
      if (page == null) return;
      // 1.9.0: the snapshot was taken when the board got our STATES GET - an element status heard after the ask is newer
      var asked = _statesAskedAt[message.source];
      if (asked != null && _now().difference(asked) > _statesAskValid) asked = null;
      if (page.page + 1 >= page.pages) _statesAskedAt.remove(message.source);
      for (final s in page.states) {
        final tile = _tiles[message.source + s.element];
        if (tile == null || tile.nodeUnicastAddress != message.source) continue;
        final heard = _statusAt[tile.elementAddress];
        if (asked != null && heard != null && heard.isAfter(asked)) {
          log('CMD', 'STATES of ${meshHex(message.source)}: ${meshHex(tile.elementAddress)} kept (a newer status came)');
          continue;
        }
        if (tile.hasOnOff) tile.onOff = s.onOff;
        if (tile.hasLevel) tile.level = s.level;
        onReported?.call(tile, onOff: tile.hasOnOff, level: tile.hasLevel);
        _changed(tile);
      }
    } else if (message.opcode == kOpDpStatus) {
      final dp = KiplDpStatus.decode(message.parameters);
      if (dp == null || !dp.known) return;
      for (final tile in _tiles.values) {
        if (tile.nodeUnicastAddress != message.source) continue;
        final curtain = tile.deviceType == kDevCurtain;
        var levelSet = false;
        var onOffSet = false;
        if (tile.hasLevel && tile.levelDp != 0 && tile.levelDp == dp.dpWord) {
          tile.level = levelForDevice(tile.deviceType, tile.levelMin, tile.levelMax, dp.value);
          if (curtain) {
            // C-7: a curtain's OnOff is the last direction, kept through a stop
            if (dp.value == kCurtainOpen) tile.onOff = true;
            if (dp.value == kCurtainClose) tile.onOff = false;
            onOffSet = dp.value == kCurtainOpen || dp.value == kCurtainClose;
          } else if (tile.hasOnOff && !tile.onOffOnOk) {
            // C-7: a lone-value device (Level DP exposed, on/off DP not) is "on" while its value > 0
            tile.onOff = dp.value > 0;
            onOffSet = true;
          }
          levelSet = true;
        }
        final ownDp = ((tile.deviceType & 0xFF) << 8) | (tile.deviceNumber & 0xFF);
        if (!curtain && tile.deviceType >= 0 && tile.hasOnOff && ownDp == dp.dpWord) {
          tile.onOff = dp.value != 0;
          onOffSet = true;
        }
        if (levelSet || onOffSet) {
          _statusAt[tile.elementAddress] = _now();
          onReported?.call(tile, onOff: onOffSet, level: levelSet);
          _changed(tile);
        }
      }
    }
  }

  // ---- scheduling ---------------------------------------------------------------------------------

  String? _onOffRefusal(CommandTile tile, bool on) {
    if (!tile.hasOnOff) return 'no Generic OnOff server';
    if (on && !tile.onOffOnOk) return 'the node accepts only OFF here (use the slider)';
    if (!tileCanSwitch(tile)) {
      return 'no OFF value: raw 0 is outside ${tile.levelMin}..${tile.levelMax} (use the slider)';
    }
    return null;
  }

  static String _slotKey(_Job job) => '${job.address}/${job.kind.index}';

  void _debounced(_Job job) {
    final key = _slotKey(job);
    final previous = _debounces.remove(key);
    if (previous != null) {
      previous.timer.cancel();
      previous.job.finish(CommandResult(previous.job.tile, CommandOutcome.superseded));
    }
    // 1.9.0 (L-2): leading edge - a tap on an idle element that does not follow another tap within the merge time goes
    // at once; the merge below is only for the taps that follow it
    final now = _now();
    final last = _lastTap[key];
    _lastTap[key] = now;
    final follows = last != null && now.difference(last) < tapDebounce;
    if (tapDebounce <= Duration.zero || (previous == null && !follows && !isBusy(job.address))) {
      _enqueue(job);
      return;
    }
    _debounces[key] = _Debounce(
        job,
        Timer(tapDebounce, () {
          if (identical(_debounces[key]?.job, job)) _debounces.remove(key);
          _enqueue(job);
        }));
  }

  /// Queues [job] behind the jobs of its node; a queued job for the same element and kind is
  /// superseded. [start] false leaves starting to the caller (bulk: one [_pump] for all jobs).
  void _enqueue(_Job job, {bool start = true}) {
    if (_disposed) {
      job.finish(CommandResult(job.tile, CommandOutcome.noLink));
      return;
    }
    final queue = _queues.putIfAbsent(job.node, () => []);
    for (final old in queue.where(job.sameSlot).toList()) {
      queue.remove(old);
      old.finish(CommandResult(old.tile, CommandOutcome.superseded));
    }
    queue.add(job);
    // 1.7.0 (R2-1): a curtain's running command stops waiting - the newer target (a Stop) goes next
    final running = _running[job.address];
    if (running != null && running.sameSlot(job) && running.tile.deviceType == kDevCurtain) {
      for (final w in _waiters) {
        if (identical(w.job, running)) w.abandon();
      }
    }
    if (!_nodeOrder.contains(job.node)) _nodeOrder.add(job.node);
    if (start) _pump();
  }

  /// Starts every job that may start: nodes in turn, at most [inFlightPerNode] per node, one job
  /// per element.
  void _pump() {
    var started = true;
    while (started) {
      started = false;
      final n = _nodeOrder.length;
      for (var i = 0; i < n && !started; i++) {
        final index = (_nextNode + i) % n;
        final node = _nodeOrder[index];
        if ((_inFlight[node] ?? 0) >= inFlightPerNode) continue;
        final queue = _queues[node];
        if (queue == null || queue.isEmpty) continue;
        _Job? job;
        for (final j in queue) {
          if (!_running.containsKey(j.address)) {
            job = j;
            break;
          }
        }
        if (job == null) continue;
        queue.remove(job);
        _running[job.address] = job;
        _inFlight[node] = (_inFlight[node] ?? 0) + 1;
        _nextNode = (index + 1) % n;
        started = true;
        unawaited(_execute(job));
      }
    }
  }

  /// The send gap: each caller gets the next slot, [sendGap] after the previous one.
  Future<void> _sendSlot() {
    final previous = _gateTail;
    final release = Completer<void>();
    _gateTail = release.future;
    return previous.then((_) {
      Timer(sendGap, release.complete);
    });
  }

  Future<void> _execute(_Job job) async {
    CommandResult result;
    try {
      result = await _attempts(job);
    } catch (e) {
      log('CMD', '${job.text}: $e');
      result = CommandResult(job.tile, CommandOutcome.failed);
    }
    _running.remove(job.address);
    _inFlight[job.node] = (_inFlight[job.node] ?? 1) - 1;
    _active();
    _finish(job, result);
    _pump();
  }

  Future<CommandResult> _attempts(_Job job) async {
    final tries = 1 + retries;
    // 1.9.0 review fix (L190-13): a bulk Set's board has a long queue (every change of the bulk costs it ~3 PDUs)
    final wait = job.bulk ? bulkStatusWait : statusWait;
    var mismatches = 0;
    DateTime? firstSend;
    late DateTime lastSend;
    for (var attempt = 1; attempt <= tries; attempt++) {
      final waiter = _StatusWaiter(job, answerAfter: answerAfter, mismatchEnd: mismatchEnd, isEcho: _isEcho);
      _waiters.add(waiter); // listening before the send (design 4.7 step 3)
      try {
        await _sendSlot();
        // 1.9.0: the engine was disposed while this command waited for its send slot - nothing is sent
        if (_disposed) {
          _waiters.remove(waiter);
          return CommandResult(job.tile, CommandOutcome.noLink, attempts: attempt - 1);
        }
        if (job.kind == _Kind.onOff) {
          final tid = await requests.transactionId(); // a new TID for every send, a retry included
          await requests.sendOnOffSet(job.address, job.onOff, tid & 0xFF);
        } else {
          await requests.sendLevelSet(job.address, job.level);
        }
      } on MeshLinkDownException {
        _waiters.remove(waiter);
        return CommandResult(job.tile, CommandOutcome.noLink, attempts: attempt - 1);
      } catch (e) {
        _waiters.remove(waiter);
        log('CMD', '${job.text}: not sent ($e)');
        return CommandResult(job.tile, CommandOutcome.failed, attempts: attempt - 1);
      }
      lastSend = _now();
      firstSend ??= lastSend;
      // re-check fix (recheck2-lumflux-1): a late status of the element's previous unanswered Set is excused all
      // through this Set's first wait - the retry judges what comes after it
      if (attempt == 1) _holdUnanswered(job.address, lastSend.add(wait));
      waiter.sent();
      final matched = await waiter.wait(wait);
      _waiters.remove(waiter);
      if (!matched && waiter.abandoned) {
        if (_disposed) return CommandResult(job.tile, CommandOutcome.noLink, attempts: attempt);
        log('CMD', '${job.text}: a newer target waits - not retried');
        _noteUnanswered(job, lastSend, wait); // a curtain's Open whose Stop goes now
        return CommandResult(job.tile, CommandOutcome.superseded, attempts: attempt);
      }
      mismatches += waiter.mismatches;
      onRequestOutcome?.call(matched || waiter.mismatches > 0 || waiter.echoes > 0);
      if (matched) {
        _noteConfirmed(job, waiter.matchedBy!);
        // re-check fix (recheck3-lumflux-1): confirmed on the retry, maybe by the first send's late status - the retry's
        // answer then comes as late, past this confirmation's copy window: excused as an unanswered Set's (re-check fix
        // recheck4-lumflux-1: a bulk Set's for as long as its first send took - its own band runs to 2 x its 2 s wait)
        if (attempt > 1) _noteUnanswered(job, lastSend, job.bulk ? _now().difference(firstSend) : wait);
        return CommandResult(job.tile, CommandOutcome.ok, attempts: attempt, latency: _now().difference(firstSend));
      }
      // 1.9.0 (L-2): the board answered with another state - the Set was refused (or the load did not switch); sending
      // it again would only get the same answer
      if (waiter.answeredMismatch) {
        log('CMD', '${job.text}: answered with another state - not applied, not retried');
        return CommandResult(job.tile, CommandOutcome.notApplied, attempts: attempt);
      }
      if (attempt < tries) {
        // 1.7.0 (R2-1): a newer target for this element waits - this one is outdated, it is not sent again
        if (_queues[job.node]?.any(job.sameSlot) ?? false) {
          log('CMD', '${job.text}: a newer target waits - not retried');
          _noteUnanswered(job, lastSend, wait); // a tap ON, then OFF while ON waited
          return CommandResult(job.tile, CommandOutcome.superseded, attempts: attempt);
        }
        log('CMD', '${job.text}: no matching status within ${wait.inMilliseconds} ms - retry');
      }
    }
    _noteUnanswered(job, lastSend, wait); // no answer (only early statuses, if any)
    return CommandResult(job.tile, mismatches > 0 ? CommandOutcome.notApplied : CommandOutcome.noAnswer,
        attempts: tries);
  }

  /// 1.9.0 review fix (L190-1): [job] was confirmed by [status] - its board's other copy of that status may still come.
  /// Re-check fix (recheck-lumflux-2): an earlier Set of the element that ended unanswered is forgotten - the board
  /// sends its statuses in order, so that Set's are behind this one. (Re-check fix recheck3-lumflux-1: [job] itself is
  /// remembered then when it was confirmed on its retry - [_attempts].)
  void _noteConfirmed(_Job job, MeshElementStatus status) {
    final onOff = status.kind == MeshStatusKind.onOff;
    _confirmed[job.address] =
        _Confirmed(_now(), onOff ? status.onOff : job.tile.onOff, onOff ? job.tile.level : status.level);
    _unanswered.remove(job.address);
  }

  /// Re-check fix (recheck-lumflux-2): [job] went out last at [lastSend] and ended without its answer - its statuses may
  /// still come (the board got it, its radio queue was long) while the element's next Set waits: up to the job's own
  /// [wait] + [echoWindow] after that send. Re-check fix (recheck2-lumflux-1): that end is a choice, not a bound on
  /// their arrival (the board queues its answer within 1000 ms of the Set, but its radio FIFO can hold seconds of PDUs
  /// ahead of it - latency.md R1 / R4); [_holdUnanswered] keeps the window open while the next Set's first wait runs.
  /// Re-check fix (recheck3-lumflux-1): also [job] confirmed on its retry - the status that confirmed it may have been
  /// its first send's, late, and the answer to the retry then still comes (as late, past the confirmation's copy
  /// window). Re-check fix (recheck4-lumflux-1): a bulk Set's [wait] is then its latency (from its first send) - its
  /// band runs to 2 x its wait, and its retry's answer comes about that long after the retry.
  void _noteUnanswered(_Job job, DateTime lastSend, Duration wait) =>
      _unanswered[job.address] = _Unanswered(job, lastSend.add(wait + echoWindow));

  /// Re-check fix (recheck2-lumflux-1): the window of [address]'s unanswered Set stays open until at least [until] -
  /// the end of the next Set's first wait, or [echoWindow] after a late status it excused (the publication and the
  /// answer come as a pair). A window that has ended stays closed: that Set's statuses are taken as past by then.
  void _holdUnanswered(int address, DateTime until) {
    final open = _unanswered[address];
    if (open == null || _now().isAfter(open.until) || !until.isAfter(open.until)) return;
    _unanswered[address] = _Unanswered(open.job, until);
  }

  /// 1.9.0 review fix (L190-1): [status] shows the state its element's last Set was confirmed with, within [echoWindow]
  /// of that confirmation - the board's second copy of that Set's status (its answer behind its publication), not an
  /// answer to the Set running now. (A refusal of the running Set within that time looks the same: it is then found by
  /// the retry, whose answer comes after the window.) Re-check fix (recheck-lumflux-2): the same for a status of the
  /// element's last Set that ended unanswered ([_unansweredStatus]).
  bool _isEcho(MeshElementStatus status) => _confirmedCopy(status) || _unansweredStatus(status);

  bool _confirmedCopy(MeshElementStatus status) {
    final last = _confirmed[status.source];
    if (last == null || _now().difference(last.at) > echoWindow) return false;
    return status.kind == MeshStatusKind.onOff ? status.onOff == last.onOff : status.level == last.level;
  }

  /// Re-check fix (recheck-lumflux-2): [status] shows the target of its element's last Set that ended unanswered
  /// (superseded, or no answer), before that Set's window ends - its late status, not an answer of the Set running now
  /// (1.9.0 ended a tap OFF as "did not switch" when the superseded ON's statuses came 150 ms after the OFF went out).
  /// A refusal of the running Set in that time looks the same: it is found by the retry, which goes out after the
  /// window (a curtain's Stop, sent at once, aside; re-check fix recheck3-lumflux-1: and the Set right after one
  /// confirmed on its retry - a refusal the board answers faster than that Set's latency, counted from its first send,
  /// may fall inside: noAnswer).
  /// Re-check fix (recheck2-lumflux-1): a status it excuses holds the window [echoWindow] longer, so its other copy is
  /// excused too - shorter than a wait, so the retry's answer to a refusal that comes as late as the first one's is
  /// still judged (one that comes 200 ms or more sooner is excused: noAnswer, "did not answer"; recheck3-lumflux-n1:
  /// the hold is not cut to one Set's pair spacing, 90 .. 270 ms - a pass sends up to 4 publications and a DP STATUS
  /// before its answers, and answers before it publishes when its publication budget is spent).
  bool _unansweredStatus(MeshElementStatus status) {
    final open = _unanswered[status.source];
    if (open == null || _now().isAfter(open.until)) return false;
    if (!open.job.matches(status)) return false;
    _holdUnanswered(status.source, _now().add(echoWindow));
    return true;
  }

  void _finish(_Job job, CommandResult result) {
    // the pending target goes only when no newer command for the same element and kind waits
    final key = _slotKey(job);
    final newer = _debounces.containsKey(key) || (_queues[job.node]?.any(job.sameSlot) ?? false);
    if (!newer) {
      if (job.kind == _Kind.onOff) {
        job.tile.pendingOnOff = null;
      } else {
        job.tile.pendingValue = null;
      }
      _changed(job.tile);
    }
    stats(job.node).add(result);
    _allStats.add(result);
    log('CMD', '${job.text}${job.bulk ? ' (bulk)' : ''}: $result');
    job.finish(result);
  }
}
