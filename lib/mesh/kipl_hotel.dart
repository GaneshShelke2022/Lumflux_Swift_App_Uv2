// kipl_hotel.dart - Lumflux Swift 1.5.0 (19-Oct-2026): the hotel boards of TPF01-ESP-PANEL 0.9.0 - the KTH key tag
// holder and the corridor panel outside its room (V090_design.md C-90.4, C-90.7; the app's part C-90.9 L-90.1 .. L-90.3).
//
// Nothing of them is new in the mesh layout: the MAP and the composition of a V0.9.0 board are a 2M's (the new DPs have
// no element and no Location). The app tells them apart by the vendor DP model (C-8: DP GET 0xC1 -> DP STATUS 0xC4
// {param, value, known}; DP SET 0xC2 -> DP STATUS once done):
//   KTH        answers DP GET 0xA401 "key card" with known = 1 - 0 no card, 1 card in, 2 card refused (C-90.4). Until
//              0xA401 was answered, a board whose name is KIPL-KTH-XXYYZZ (the advertised name it kept, C-80.7) counts
//              as one. Its main power is the occupancy DP 0x0301. Both are report only: no control is offered.
//   corridor   answers DP GET 0xA501 "corridor lock" with known = 1 - 1 held by its room's KTH, 0 free (C-90.7). DP SET
//              0xA501 = 0 releases it (the hotel's network key is the credential); a SET of 1 is ignored by the firmware
//              and this app cannot even build one ([corridorLockSetParams]).
//   any other  answers known = 0 (a 2M, a 4M..8M master): remembered per board, so its page asks only once. A board
//              whose MAP says a firmware older than 0.9.0 is not asked at all (MeshController.mayReadHotel).
//
// What the app knows of each board ([HotelBoards]) is the last DP STATUS of 0xA401, 0x0301 and 0xA501: the answers to
// its DP GETs and every DP STATUS the board publishes - the configurator points the vendor DP model's publication at
// this phone (C-10.1 step 6), so a card going in or out, the main power and the lock taken or released are heard at
// once. A page asks (DP GET, [kHotelReadTries] x [kHotelReadWait]) only what it does not know: once when it opens and
// once more after each reconnect (publications may have been missed while the link was down); its refresh asks
// everything again. An answer "not shown" (known = 0) holds until the board's MAP changes (firmware, program, a new
// provisioning) or the board publishes the DP after all (a board restarted with a new program publishes every DP it
// shows); no answer is never taken for "not shown".
//
// Releasing a corridor lock (L-90.3): DP SET 0xA501 = 0 (on the air C2 E5 02 | 01 A5 00 00 00 00), then its answer DP
// STATUS 0xA501 = 0 within [kCorridorReleaseWait] (the board answers a Set once done, <= 1 s); without it ONE DP GET
// says what the lock is now. The SET is not sent again.
//
// Pure logic over MeshRequests (test/lumflux_150_test.dart).
//
// 1.8.0 (GWE_V093_design.md C-93.3, C-93.6, L-93.6): the master lights DP 0x0205 of each board - every DP STATUS heard
// (kept apart from the hotel DPs: their reads and their order are unchanged), one DP GET when a page asks
// ([HotelBoards.readMaster]) and the press ([HotelBoards.pressMaster]: DP SET 0x0205 = 1, kOpDpSet 0xC2); the main
// power of a KTH in its door wait (occupancy 2) reads "Main power: on (door - waiting for a card)" (test/lumflux_180_test).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md S-3, L-5): DP 0x0205 STATUS carries bit 0 "the room is lit"
// and bit 1 "the room is held off by the master" ([masterLit], [masterHeld], [masterLightsText], [kMasterHeldText]); the
// master is a room-wide toggle (lit -> every light off, else every light on) and any other key releases it
// ([kMasterHelpText]); the press texts "going off..." / "going on..." ([masterGoingText]).

import 'kipl_contract.dart';
import 'kipl_device_map.dart';
import 'mesh_requests.dart';

/// L-90.1 .. L-90.3: what a KIPL board is for the hotel features.
enum KiplBoardKind {
  /// A 2M / 4M / 6M / 8M master (a room panel or a stand-alone one): nothing new on its page.
  panel,

  /// The KTH key tag holder (C-90.4): key card and main power on its page and room card.
  kth,

  /// A corridor panel (program board type 3, C-90.6 / C-90.7): its lock on its page (with Release) and room card.
  corridor,
}

/// The size text of a KTH on its cards ("Living · KTH" instead of the "2M" of its one module).
const String kKthSizeText = 'KTH';

/// True for the DPs the app keeps per board: the key card, the corridor lock, the occupancy (a KTH's main power).
bool isHotelDp(int dpWord) => dpWord == kDpKeyCard || dpWord == kDpCorridorLock || dpWord == kDpOccupancy;

/// The DP SET parameters of the corridor lock - only [value] 0 (the release, L-90.3). A SET of 1 changes nothing on
/// the board (only its KTH locks it, C-90.7) and must never be sent: it is refused here (ArgumentError), so no path of
/// the app can build one.
List<int> corridorLockSetParams(int value) {
  if (value != kCorridorFree) {
    throw ArgumentError.value(value, 'value', 'the corridor lock is only released (0); a SET of 1 is never sent');
  }
  return dpSetParams(kDpCorridorLock, kCorridorFree);
}

/// L-90.3: the parameters of the release's DP SET (kOpDpSet 0xC2): param 0xA501 LE, value 0 LE32 = 01 A5 00 00 00 00.
List<int> corridorReleaseParams() => corridorLockSetParams(kCorridorFree);

/// The DP STATUS in [params] when it is one of [dpWord] (7 bytes), else null.
KiplDpStatus? dpStatusOf(List<int> params, int dpWord) {
  final status = KiplDpStatus.decode(params);
  return status != null && status.dpWord == dpWord ? status : null;
}

/// What the app knows of one hotel DP of one board (immutable).
class HotelDp {
  const HotelDp({this.exposed, this.value = 0, this.epoch = -1, this.stamp, this.noAnswer = false});

  /// Nothing heard.
  static const HotelDp unknown = HotelDp();

  /// True: the board shows the DP (a DP STATUS with known = 1); false: it answered known = 0 - it has no such DP; null:
  /// nothing heard yet (or what was heard belongs to an earlier MAP of the board).
  final bool? exposed;

  /// The last value heard (meaningful while [exposed] is true).
  final int value;

  /// The link epoch it was heard in ([HotelBoards.linkEpoch]); -1 = never.
  final int epoch;

  /// The board's MAP stamp when it was heard ([HotelBoards.stampOf]).
  final String? stamp;

  /// The last DP GET of it got no answer: it is asked again the next time a page opens.
  final bool noAnswer;

  HotelDp withNoAnswer() => HotelDp(exposed: exposed, value: value, epoch: epoch, stamp: stamp, noAnswer: true);

  @override
  bool operator ==(Object other) =>
      other is HotelDp &&
      other.exposed == exposed &&
      other.value == value &&
      other.epoch == epoch &&
      other.stamp == stamp &&
      other.noAnswer == noAnswer;

  @override
  int get hashCode => Object.hash(exposed, value, epoch, stamp, noAnswer);

  @override
  String toString() =>
      'HotelDp(${exposed == null ? 'unknown' : (exposed! ? 'value $value' : 'not shown')}, epoch $epoch'
      '${noAnswer ? ', no answer' : ''})';
}

/// L-90.2 / L-90.3: the kind of a KIPL board from what it answered - 0xA401 known = 1: a KTH; 0xA501 known = 1: a
/// corridor panel; 0xA401 known = 0: no KTH, whatever its name says (the firmware is the authority - the name is the one
/// the board advertised when it was added); 0xA401 not heard yet: a KTH when its name is KIPL-KTH-XXYYZZ ([kthName]).
KiplBoardKind hotelKindOf({required HotelDp keyCard, required HotelDp lock, bool kthName = false}) {
  if (keyCard.exposed == true) return KiplBoardKind.kth;
  if (lock.exposed == true) return KiplBoardKind.corridor;
  if (keyCard.exposed == null && kthName) return KiplBoardKind.kth;
  return KiplBoardKind.panel;
}

/// What a board page and a room card show of a board's hotel DPs (immutable; MeshController.hotelViewOf).
class HotelBoardView {
  const HotelBoardView({
    this.kind = KiplBoardKind.panel,
    this.keyCard = HotelDp.unknown,
    this.mainPower = HotelDp.unknown,
    this.lock = HotelDp.unknown,
    this.reading = false,
    this.releasing = false,
    this.needsFirmware = false,
  });

  /// A board with nothing to show (not a KIPL board, or a plain panel).
  static const HotelBoardView none = HotelBoardView();

  final KiplBoardKind kind;
  final HotelDp keyCard;

  /// The occupancy DP 0x0301 - a KTH's main power.
  final HotelDp mainPower;
  final HotelDp lock;

  /// A read (DP GETs) of the board runs.
  final bool reading;

  /// A release of its corridor lock runs.
  final bool releasing;

  /// A KTH by its name whose MAP says a firmware older than 0.9.0 (nothing is asked of it).
  final bool needsFirmware;

  bool get isKth => kind == KiplBoardKind.kth;
  bool get isCorridor => kind == KiplBoardKind.corridor;

  /// A KTH or a corridor panel: its page has the hotel card, its room card the hotel line.
  bool get isHotel => kind != KiplBoardKind.panel;

  /// L-90.3: held by its room's KTH (DP STATUS 0xA501 = 1) - the page offers "Release lock".
  bool get locked => isCorridor && lock.exposed == true && lock.value == kCorridorLocked;

  String _notKnown(String what, HotelDp dp) {
    if (needsFirmware) return '$what: needs panel firmware V0.9.0';
    if (dp.exposed == false) return '$what: not reported by this board';
    if (reading) return '$what: reading...';
    if (dp.noAnswer) return '$what: no answer from the board';
    return '$what: not read yet';
  }

  /// L-90.2: "Key card: in / no card / refused" (DP STATUS 0xA401 = 1 / 0 / 2); null when the board is no KTH.
  String? get keyCardText {
    if (!isKth) return null;
    if (keyCard.exposed != true) return _notKnown('Key card', keyCard);
    switch (keyCard.value) {
      case kKeyCardIn:
        return 'Key card: in';
      case kKeyCardNone:
        return 'Key card: no card';
      case kKeyCardRefused:
        return 'Key card: refused';
      default:
        return 'Key card: unknown value ${keyCard.value}';
    }
  }

  /// L-90.2: "Main power: on / off" (DP STATUS 0x0301, the occupancy); null when the board is no KTH.
  String? get mainPowerText {
    if (!isKth) return null;
    if (mainPower.exposed != true) return _notKnown('Main power', mainPower);
    if (mainPower.value == kOccupancyDoorWait) return kMainPowerDoorWaitText;
    return mainPower.value != 0 ? 'Main power: on' : 'Main power: off';
  }

  /// L-90.3: "Corridor lock: locked to the room's KTH / free" (DP STATUS 0xA501 = 1 / 0); null when the board is no
  /// corridor panel.
  String? get lockText {
    if (!isCorridor) return null;
    switch (lock.value) {
      case kCorridorLocked:
        return 'Corridor lock: locked to the room\'s KTH';
      case kCorridorFree:
        return 'Corridor lock: free';
      default:
        return 'Corridor lock: unknown value ${lock.value}';
    }
  }

  @override
  String toString() => 'HotelBoardView(${kind.name}, key card $keyCard, main power $mainPower, lock $lock'
      '${reading ? ', reading' : ''}${releasing ? ', releasing' : ''})';
}

/// 1.8.0 (C-93.6): the main power of a KTH in its door wait (occupancy 2).
const String kMainPowerDoorWaitText = 'Main power: on (door - waiting for a card)';

/// 1.9.0 (S-3.8): DP 0x0205 says a master light of the room is on (bit 0) - the next press switches every light off.
bool masterLit(HotelDp dp) => dp.exposed == true && (dp.value & kMasterLitBit) != 0;

/// 1.9.0 (S-3.8): DP 0x0205 says the room is held off by the master (bit 1) - the master key's LED is green.
bool masterHeld(HotelDp dp) => dp.exposed == true && (dp.value & kMasterHeldBit) != 0;

/// 1.8.0 (L-93.6): "Lights: on" / "Lights: off" - the room's lights as the master lights DP 0x0205 says. 1.9.0 (S-3.8):
/// bit 0 only (bit 1 is the master's hold, [kMasterHeldText]).
String masterLightsText(HotelDp dp) {
  if (dp.exposed != true) return 'Lights: not known';
  return masterLit(dp) ? 'Lights: on' : 'Lights: off';
}

/// 1.9.0 (L-5): the Master tile's line while DP 0x0205 bit 1 is set (the room is held off; a press switches every light
/// on).
const String kMasterHeldText = 'Master: holding the room off';

/// 1.9.0 (L-5): the Master tile while a press runs and the lights have not followed yet - [lit] the lights it waits for
/// (true: "going on...", false: "going off...").
String masterGoingText(bool lit) => lit ? 'Lights: going on...' : 'Lights: going off...';

/// 1.9.0 (S-3, L-5): what the master does - the KTH page's note and the room page's master line.
const String kMasterHelpText = 'Master: with any light of the room on, a press switches every light of the room off - '
    'the master key\'s LED turns green (the room is held off). A press while it is green, or in a dark room, switches '
    'every light on. Any other key releases the master (LED white).';

/// 1.8.0 (L-93.6): the toasts of a press of the Master tile (C-93.3: lit -> ALL OFF, dark -> ALL ON; refused while the
/// room is vacant). 1.9.0 (S-3): the same - the decision is the room's lights (DP 0x0205 bit 0).
const String kMasterAllOffText = 'Master: every light of the room goes off.';
const String kMasterAllOnText = 'Master: every light of the room goes on.';
const String kMasterRefusedText = 'Master refused - no key card in the room.';
const String kNoMasterBoardText = 'No board of this room shows the master lights (panel firmware V0.9.3).';

/// 1.8.0 review fix (L180-4): the toast of a press taken while the room's lights were not known (nothing heard since
/// the last connect) - the smart toggle decides on the board.
const String kMasterPressedText = 'Master pressed - the lights follow.';

/// 1.8.0 review fix (L180-4): the toast of a press without an answer - it may have been taken, and a second press would
/// undo it.
String masterNoAnswerText(String board) => '$board did not answer - check the lights before pressing again.';

/// 1.8.0: how a press of the master (DP SET 0x0205) ended.
enum MasterPressOutcome {
  /// The board answered DP STATUS 0x0205: the press was taken (the lights follow one by one).
  pressed,

  /// The board answered known = 0: it has no master lights DP (older firmware, a corridor panel).
  notShown,

  /// No answer within the wait.
  noAnswer,

  /// No proxy link: nothing was sent.
  noLink,
}

/// L-90.3: the confirmation before a release. The contract's text ends "Its KTH takes it again after 10 minutes, or at
/// once after 'kth release'." - the firmware does not do the last part (net_room.c: a release by the network makes the
/// panel ignore its KTH's claims for 10 minutes - kept in NVS by the final V0.9.0, so a restart of the panel starts
/// the 10 minutes again (review MINOR-7) - and 'kth release' makes the KTH stop claiming until 'kth claim on'), so the
/// text says what the firmware does.
const String kCorridorReleaseConfirmText = 'The corridor panel\'s own keys can then open its configuration window. '
    'Its KTH takes it again after 10 minutes (a restart of the panel starts the 10 minutes again). After '
    '\'kth release\' on the KTH it is not taken again until \'kth claim on\'.';

/// How a release of a corridor lock ended.
enum CorridorReleaseOutcome {
  /// The board answered DP STATUS 0xA501 = 0: the lock is free.
  released,

  /// The board says it is still held (0xA501 = 1 after the SET and the one DP GET).
  stillLocked,

  /// The board answered known = 0 - it has no corridor lock (it is no corridor panel, any more); or the app does not
  /// know the board as a corridor panel and sent nothing.
  notCorridor,

  /// Neither the SET nor the one DP GET got an answer: the lock is not known.
  noAnswer,

  /// No proxy link: nothing was sent.
  noLink,

  /// A release of this board runs already: nothing more was sent.
  busy,
}

class CorridorReleaseResult {
  const CorridorReleaseResult(this.outcome, {this.status});

  final CorridorReleaseOutcome outcome;

  /// The DP STATUS 0xA501 the outcome comes from (null without an answer).
  final KiplDpStatus? status;

  bool get released => outcome == CorridorReleaseOutcome.released;

  @override
  String toString() => 'CorridorReleaseResult(${outcome.name}${status == null ? '' : ', $status'})';
}

/// The toast after a release of board [name]'s corridor lock.
String corridorReleaseText(CorridorReleaseResult result, String name) {
  switch (result.outcome) {
    case CorridorReleaseOutcome.released:
      return '$name: the corridor lock is released - its own keys can open its configuration window now.';
    case CorridorReleaseOutcome.stillLocked:
      return '$name is still locked to the room\'s KTH.';
    case CorridorReleaseOutcome.notCorridor:
      return '$name has no corridor lock - it is not a corridor panel.';
    case CorridorReleaseOutcome.noAnswer:
      return '$name did not answer - its corridor lock is not known. Try again.';
    case CorridorReleaseOutcome.noLink:
      return 'Not connected to a panel yet.';
    case CorridorReleaseOutcome.busy:
      return 'The corridor lock of $name is being released.';
  }
}

/// The key card, main power and corridor lock of every board (see the file header). Create one per app; the owner
/// passes it every vendor message ([onVendorMessage]) and adds one to [linkEpoch] at every proxy connect.
class HotelBoards {
  HotelBoards({
    required this.requests,
    required this.nodeAt,
    required this.stampOf,
    this.log = meshLogNothing,
    this.readWait = kHotelReadWait,
    this.readTries = kHotelReadTries,
    this.releaseWait = kCorridorReleaseWait,
  });

  final MeshRequests requests;

  /// The node UUID of the board whose element 0 is [unicast], or null (a node this phone does not list).
  final String? Function(int unicast) nodeAt;

  /// A stamp of board [uuid]'s MAP as the configurator stored it (firmware, program, provisioning; null = no MAP read):
  /// what was heard under another stamp is not believed any more.
  final String? Function(String uuid) stampOf;

  final MeshLogger log;

  /// One DP GET: its wait and attempts.
  final Duration readWait;
  final int readTries;

  /// The release's DP SET waits this long for DP STATUS 0xA501 = 0.
  final Duration releaseWait;

  /// Told when what is known of a board changes, or a read / release of it starts or ends (the views redraw).
  void Function(String uuid)? onChanged;

  /// Counts the proxy connects (the owner adds one at each): a value heard before the last connect is read again when
  /// a page opens - publications may have been missed while the link was down.
  int linkEpoch = 0;

  final Map<String, Map<int, HotelDp>> _dps = {};

  /// 1.8.0: the master lights DP 0x0205 of each board (kept apart from the hotel DPs).
  final Map<String, HotelDp> _master = {};
  final Map<String, int> _unicasts = {};
  final Set<String> _reading = {};
  final Set<String> _releasing = {};

  /// What is known of DP [dpWord] of board [uuid] - unknown when it was heard under an earlier MAP of the board.
  HotelDp dpOf(String uuid, int dpWord) {
    final key = normalizeNodeUuid(uuid);
    final known = _dps[key]?[dpWord];
    if (known == null || known.stamp != stampOf(key)) return HotelDp.unknown;
    return known;
  }

  bool isReading(String uuid) => _reading.contains(normalizeNodeUuid(uuid));
  bool isReleasing(String uuid) => _releasing.contains(normalizeNodeUuid(uuid));

  /// The kind of board [uuid] ([hotelKindOf]); [kthName]: its name is KIPL-KTH-XXYYZZ.
  KiplBoardKind kindOf(String uuid, {bool kthName = false}) =>
      hotelKindOf(keyCard: dpOf(uuid, kDpKeyCard), lock: dpOf(uuid, kDpCorridorLock), kthName: kthName);

  /// What board [uuid]'s page and room card show.
  HotelBoardView viewOf(String uuid, {bool kthName = false, bool needsFirmware = false}) => HotelBoardView(
        kind: kindOf(uuid, kthName: kthName),
        keyCard: dpOf(uuid, kDpKeyCard),
        mainPower: dpOf(uuid, kDpOccupancy),
        lock: dpOf(uuid, kDpCorridorLock),
        reading: isReading(uuid),
        releasing: isReleasing(uuid),
        needsFirmware: needsFirmware,
      );

  /// A DP to ask: nothing heard (or no answer the last time), or a value heard before the last connect. A DP the board
  /// does not show (known = 0) is not asked again.
  bool _due(HotelDp dp) => dp.exposed == null || dp.noAnswer || (dp.exposed == true && dp.epoch != linkEpoch);

  /// The DPs a read of board [uuid] would ask now, in their order: the key card first; the main power of a KTH; the
  /// corridor lock of a board without a key card. [refresh]: all of them.
  List<int> wanted(String uuid, {bool kthName = false, bool refresh = false}) {
    final keyCard = dpOf(uuid, kDpKeyCard);
    final kth = kindOf(uuid, kthName: kthName) == KiplBoardKind.kth;
    return [
      if (refresh || _due(keyCard)) kDpKeyCard,
      if (kth && (refresh || _due(dpOf(uuid, kDpOccupancy)))) kDpOccupancy,
      if (keyCard.exposed != true && (refresh || _due(dpOf(uuid, kDpCorridorLock)))) kDpCorridorLock,
    ];
  }

  /// True when a page of board [uuid] has something to ask (and no read or release of it runs).
  bool needsRead(String uuid, {bool kthName = false}) =>
      !isReading(uuid) && !isReleasing(uuid) && wanted(uuid, kthName: kthName).isNotEmpty;

  /// A DP STATUS of board [uuid] (an answer or a publication); only the hotel DPs are kept.
  void note(String uuid, KiplDpStatus status) {
    if (!isHotelDp(status.dpWord)) return;
    final key = normalizeNodeUuid(uuid);
    final next = HotelDp(
        exposed: status.known, value: status.known ? status.value : 0, epoch: linkEpoch, stamp: stampOf(key));
    if (_dps[key]?[status.dpWord] == next) return;
    _dps.putIfAbsent(key, () => {})[status.dpWord] = next;
    onChanged?.call(key);
  }

  /// Every vendor message the phone receives: the DP STATUS of a hotel DP is kept for its board (1.8.0: and that of the
  /// master lights DP 0x0205).
  void onVendorMessage(MeshVendorMessage message) {
    if (message.opcode != kOpDpStatus || message.companyId != kKiplCompanyId) return;
    final status = KiplDpStatus.decode(message.parameters);
    if (status == null) return;
    if (status.dpWord == kDpMasterLights) {
      final uuid = _nodeOf(message.source);
      if (uuid != null) noteMaster(uuid, status);
      return;
    }
    if (!isHotelDp(status.dpWord)) return;
    final uuid = _nodeOf(message.source);
    if (uuid != null) note(uuid, status);
  }

  // ---- 1.8.0: the master lights DP 0x0205 (C-93.3, L-93.6) ---------------------------------------------------------

  /// What is known of board [uuid]'s master lights - unknown when it was heard under an earlier MAP of the board.
  HotelDp masterOf(String uuid) {
    final key = normalizeNodeUuid(uuid);
    final known = _master[key];
    if (known == null || known.stamp != stampOf(key)) return HotelDp.unknown;
    return known;
  }

  /// A DP STATUS 0x0205 of board [uuid] (an answer or a publication).
  void noteMaster(String uuid, KiplDpStatus status) {
    final key = normalizeNodeUuid(uuid);
    final next = HotelDp(
        exposed: status.known, value: status.known ? status.value : 0, epoch: linkEpoch, stamp: stampOf(key));
    if (_master[key] == next) return;
    _master[key] = next;
    onChanged?.call(key);
  }

  /// True when a page should ask board [uuid]'s master lights: nothing heard (or no answer the last time), or a value
  /// heard before the last connect; never again once the board answered "not shown".
  bool masterDue(String uuid) => _due(masterOf(uuid));

  /// 1.8.0 review fix (L180-4): a press of board [uuid]'s master got no answer - what is known of its lights may be out
  /// of date: it is asked again ([masterDue]) the next time, the last value still shown.
  void markMasterDue(String uuid) {
    final key = normalizeNodeUuid(uuid);
    final stamp = stampOf(key);
    final before = _master[key];
    _master[key] = (before != null && before.stamp == stamp ? before : HotelDp(stamp: stamp)).withNoAnswer();
    onChanged?.call(key);
  }

  /// DP GET 0x0205 of board [uuid] at [unicast] ([readTries] x [readWait]); true when its DP STATUS came. Never throws.
  Future<bool> readMaster(String uuid, int unicast) async {
    final key = normalizeNodeUuid(uuid);
    _unicasts[key] = unicast;
    try {
      for (var t = 0; t < readTries; t++) {
        final answer = await requests.vendorRequest(unicast, kOpDpGet, dpGetParams(kDpMasterLights),
            answerOpcode: kOpDpStatus,
            match: (p) => dpStatusOf(p, kDpMasterLights) != null,
            timeout: readWait,
            modelId: kKiplVendorModelId);
        final status = answer == null ? null : dpStatusOf(answer, kDpMasterLights);
        if (status != null) {
          log('HOTEL', 'board $key @${meshHex(unicast)}: master lights $status');
          noteMaster(key, status);
          return true;
        }
      }
    } on MeshLinkDownException {
      return false;
    }
    final stamp = stampOf(key);
    final before = _master[key];
    _master[key] = (before != null && before.stamp == stamp ? before : HotelDp(stamp: stamp)).withNoAnswer();
    log('HOTEL', 'board $key @${meshHex(unicast)}: no DP STATUS 0x0205 after $readTries DP GET');
    onChanged?.call(key);
    return false;
  }

  /// L-93.6: one press of the master of board [uuid] at [unicast] - DP SET 0x0205 = 1 (kOpDpSet 0xC2: on the air
  /// C2 E5 02 | 05 02 01 00 00 00), its answer DP STATUS 0x0205 within [releaseWait]. Sent once. Never throws.
  Future<MasterPressOutcome> pressMaster(String uuid, int unicast) async {
    final key = normalizeNodeUuid(uuid);
    _unicasts[key] = unicast;
    try {
      log('HOTEL', 'board $key @${meshHex(unicast)}: DP SET 0x0205 = 1 - the master is pressed');
      final answer = await requests.vendorRequest(unicast, kOpDpSet, dpSetParams(kDpMasterLights, 1),
          answerOpcode: kOpDpStatus,
          match: (p) => dpStatusOf(p, kDpMasterLights) != null,
          timeout: releaseWait,
          modelId: kKiplVendorModelId);
      final status = answer == null ? null : dpStatusOf(answer, kDpMasterLights);
      if (status == null) return MasterPressOutcome.noAnswer;
      noteMaster(key, status);
      return status.known ? MasterPressOutcome.pressed : MasterPressOutcome.notShown;
    } on MeshLinkDownException {
      return MasterPressOutcome.noLink;
    }
  }

  String? _nodeOf(int unicast) {
    final listed = nodeAt(unicast);
    if (listed != null) return listed;
    for (final e in _unicasts.entries) {
      if (e.value == unicast) return e.key;
    }
    return null;
  }

  /// Reads what board [uuid] at [unicast] has to be asked ([wanted]; [refresh]: everything) - one DP after the other,
  /// and no further DP once one got no answer (the board is not answering). One read per board at a time; none while
  /// its lock is released. Never throws.
  Future<void> read(String uuid, int unicast, {bool kthName = false, bool refresh = false}) async {
    final key = normalizeNodeUuid(uuid);
    if (_reading.contains(key) || _releasing.contains(key)) return;
    _unicasts[key] = unicast;
    _reading.add(key);
    onChanged?.call(key);
    try {
      if (refresh || _due(dpOf(key, kDpKeyCard))) {
        if (!await _get(key, unicast, kDpKeyCard)) return;
      }
      if (kindOf(key, kthName: kthName) == KiplBoardKind.kth && (refresh || _due(dpOf(key, kDpOccupancy)))) {
        if (!await _get(key, unicast, kDpOccupancy)) return;
      }
      if (dpOf(key, kDpKeyCard).exposed != true && (refresh || _due(dpOf(key, kDpCorridorLock)))) {
        await _get(key, unicast, kDpCorridorLock);
      }
    } on MeshLinkDownException {
      log('HOTEL', 'board $key: no link - its key card / corridor lock are read when its page opens connected');
    } finally {
      _reading.remove(key);
      onChanged?.call(key);
    }
  }

  /// DP GET [dpWord] of board [key] at [unicast]: [readTries] attempts of [readWait]; true when its DP STATUS came.
  /// Without one the DP is marked "no answer" (asked again next time) - never "not shown".
  Future<bool> _get(String key, int unicast, int dpWord) async {
    for (var t = 0; t < readTries; t++) {
      final answer = await requests.vendorRequest(unicast, kOpDpGet, dpGetParams(dpWord),
          answerOpcode: kOpDpStatus,
          match: (p) => dpStatusOf(p, dpWord) != null,
          timeout: readWait,
          modelId: kKiplVendorModelId);
      final status = answer == null ? null : dpStatusOf(answer, dpWord);
      if (status != null) {
        log('HOTEL', 'board $key @${meshHex(unicast)}: $status');
        note(key, status);
        return true;
      }
    }
    final stamp = stampOf(key);
    final before = _dps[key]?[dpWord];
    final known = before != null && before.stamp == stamp ? before : HotelDp(stamp: stamp);
    _dps.putIfAbsent(key, () => {})[dpWord] = known.withNoAnswer();
    log('HOTEL', 'board $key @${meshHex(unicast)}: no DP STATUS ${meshHex(dpWord)} after $readTries DP GET');
    onChanged?.call(key);
    return false;
  }

  /// L-90.3: releases the corridor lock of board [uuid] at [unicast] - DP SET 0xA501 = 0, its answer DP STATUS 0xA501
  /// = 0 within [releaseWait]; without it ONE DP GET says what the lock is now. The SET goes out once; a SET of 1 is
  /// never sent ([corridorReleaseParams]). Never throws.
  Future<CorridorReleaseResult> release(String uuid, int unicast) async {
    final key = normalizeNodeUuid(uuid);
    if (_releasing.contains(key)) return const CorridorReleaseResult(CorridorReleaseOutcome.busy);
    _unicasts[key] = unicast;
    _releasing.add(key);
    onChanged?.call(key);
    try {
      log('HOTEL', 'board $key @${meshHex(unicast)}: DP SET 0xA501 = 0 - the corridor lock is released');
      final answer = await requests.vendorRequest(unicast, kOpDpSet, corridorReleaseParams(),
          answerOpcode: kOpDpStatus,
          // the SET's answer (or the publication of the change): free, or "no such DP" - a 1 heard meanwhile (a
          // publication sent before the SET arrived) is not the answer
          match: (p) {
            final s = dpStatusOf(p, kDpCorridorLock);
            return s != null && (!s.known || s.value == kCorridorFree);
          },
          timeout: releaseWait,
          modelId: kKiplVendorModelId);
      var status = answer == null ? null : dpStatusOf(answer, kDpCorridorLock);
      if (status == null) {
        log('HOTEL', 'board $key: no DP STATUS 0xA501 = 0 within ${releaseWait.inMilliseconds} ms - one DP GET');
        final checked = await requests.vendorRequest(unicast, kOpDpGet, dpGetParams(kDpCorridorLock),
            answerOpcode: kOpDpStatus,
            match: (p) => dpStatusOf(p, kDpCorridorLock) != null,
            timeout: readWait,
            modelId: kKiplVendorModelId);
        status = checked == null ? null : dpStatusOf(checked, kDpCorridorLock);
      }
      if (status == null) {
        log('HOTEL', 'board $key: no answer to the release - the corridor lock is not known');
        return const CorridorReleaseResult(CorridorReleaseOutcome.noAnswer);
      }
      note(key, status);
      final outcome = !status.known
          ? CorridorReleaseOutcome.notCorridor
          : (status.value == kCorridorFree ? CorridorReleaseOutcome.released : CorridorReleaseOutcome.stillLocked);
      log('HOTEL', 'board $key: release ${outcome.name} ($status)');
      return CorridorReleaseResult(outcome, status: status);
    } on MeshLinkDownException {
      return const CorridorReleaseResult(CorridorReleaseOutcome.noLink);
    } finally {
      _releasing.remove(key);
      onChanged?.call(key);
    }
  }

  /// Forgets board [uuid] (removed, reset, provisioned again).
  void forget(String uuid) {
    final key = normalizeNodeUuid(uuid);
    _dps.remove(key);
    _master.remove(key);
    _unicasts.remove(key);
  }
}
