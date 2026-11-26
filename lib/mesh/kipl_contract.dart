// kipl_contract.dart - Lumflux Swift 1.1.0 (V0.6.0): the numbers the app shares with
// TPF01-ESP-PANEL 0.6.0, taken from V060_design.md section 2 (CONTRACTS C-6 .. C-10).
// 1.4.0 (V080_design.md C-80.2, C-80.4, C-80.5): the room link and identify opcodes 0x09..0x0D, the MAP entry's
// module bits b4..b7 and the first firmware with them (0.8.0).
// 1.4.0 review fixes (review_apps_080 L-1, L-4, L-6): [hasRoomLinkFirmware] (the room link and Identify are for 0.8.0
// and later only); [isNoRelayDeviceType] (services and scenes: no relay on any master - the function the first 1.4.0
// build called isRoomWideDeviceType) and [isRoomWideDeviceType] as C-80.5 means it (the services only: a scene is
// NOT room-wide, each master's scene n is its own set of states).
// Lumflux Swift 1.5.0 (19-Oct-2026, V090_design.md C-90.4, C-90.7, C-90.9 L-90.1 .. L-90.3): the hotel boards of
// TPF01-ESP-PANEL 0.9.0 - the DPs 0xA401 "key card" (KTH), 0xA501 "corridor lock" (corridor panel) and the occupancy
// 0x0301 (a KTH's main power), the first firmware with them ([hasHotelFirmware]), the Bluetooth names KIPL-KTH-XXYYZZ /
// KIPL-2M-XXYYZZ ([isKiplKthName]) and the keys a board leaves the BLE Mesh with ([leaveMeshKeys]: SW1 + SW3 on a KTH).
// Lumflux Swift 1.8.0 (GWE_V093_design.md C-93.3, C-93.6, L-93.6): the master lights DP 0x0205 of TPF01-ESP-PANEL 0.9.3
// ([kDpMasterLights], [hasMasterLightsFirmware]) and the occupancy value 2 "door wait" ([kOccupancyDoorWait]).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-2 .. L-8): the Set's status wait 1200 ms and its early end
// on an answered mismatch ([kSetStatusWait], [kSetAnswerAfter], [kSetMismatchEnd]); Publish Retransmit count 0 for new
// configurations and the paced upgrade of count 1 ([kPublishRetransmitCount], [kPublicationUpgradeGap]); the page
// STATES GET ([kPageStatesMinGap]); the remembered proxy and the 1 s choice window ([kProxyChoiceWindow],
// [kRememberedProxyRssi]); DP 0x0205's bit 1 "held off by the master" and the press wait ([kMasterLitBit],
// [kMasterHeldBit], [kMasterPressSettle]); the key-only "out of step" time ([kOutOfStepAfter]); the pending look's
// delay ([kPendingLookAfter]).
// 1.9.0 review fixes (30-Oct-2026, review lumflux_190): a Set's status comes twice from the board - the second copy is
// no answer to the next Set ([kSetEchoWindow], L190-1); a bulk Set waits [kBulkStatusWait] (L190-13); the out-of-step
// check waits [kOutOfStepRecheck] while commands run (L190-4).
//
// Pure Dart: no Flutter, no plugin, no I/O. Everything here is a constant or a small pure function,
// so the same values are used by the configurator, the command engine, the tiles and the tests.

// ---------------------------------------------------------------------------------------------
// C-0 / C-6.3: identity of a KIPL node (Composition Data page 0 header)
// ---------------------------------------------------------------------------------------------

/// Bluetooth SIG company id of the vendor model and of the composition (C-6.3).
const int kKiplCompanyId = 0x02E5;

/// Product id of a Touchmatik 2M node (C-6.3).
const int kKiplProductId = 0x0201;

/// Version id = mesh layout format 1 (C-6.3; it is NOT the firmware version).
const int kKiplVersionId = 0x0001;

/// Layout format byte of the layout blob and of the MAP header (C-8.2, C-9.1).
const int kKiplLayoutFormat = 1;

/// The firmware version the MAP header of a V0.6.0 node reports (C-8.2 bytes 18..20).
const List<int> kKiplFirmwareMin = [0, 6, 0];

/// Lumflux Swift 1.2.1 (review_apps_final finding 1): the first firmware whose element 0 has the Scene Server
/// 0x1203 and the Scene Setup Server 0x1204 (V070_design.md C-70.5).
const List<int> kKiplFirmwareScenes = [0, 7, 0];

/// 1.4.0: the first firmware with IDENTIFY, the room link and the MAP module bits (V080_design.md C-80.2..C-80.5).
const List<int> kKiplFirmwareRoomLink = [0, 8, 0];

/// 1.4.0 review fix (L-1, L-8): true when [firmware] (a MAP header's, major / minor / patch) has the room link and
/// IDENTIFY - 0.8.0 and later. An older board gets no room-link subscription and no IDENTIFY.
bool hasRoomLinkFirmware(List<int> firmware) => compareFirmware(firmware, kKiplFirmwareRoomLink) >= 0;

/// 1.5.0 (C-90.4, C-90.7): the first firmware with the KTH profile, the corridor lock and their DPs 0xA401 / 0xA501.
const List<int> kKiplFirmwareHotel = [0, 9, 0];

/// 1.5.0: true when [firmware] (a MAP header's) may have a key card or a corridor lock - 0.9.0 and later. An older
/// board is never asked for them (its vendor DP model would answer known = 0 anyway).
bool hasHotelFirmware(List<int> firmware) => compareFirmware(firmware, kKiplFirmwareHotel) >= 0;

/// 1.8.0 (C-93.3): the first firmware with the master lights DP 0x0205 (the smart toggle) and the door wait.
const List<int> kKiplFirmwareMasterLights = [0, 9, 3];

/// 1.8.0: true when [firmware] (a MAP header's) may show DP 0x0205 - 0.9.3 and later; an older board is not asked.
bool hasMasterLightsFirmware(List<int> firmware) => compareFirmware(firmware, kKiplFirmwareMasterLights) >= 0;

/// Compares two firmware versions (major, minor, patch): < 0, 0 or > 0. Missing parts count as 0.
int compareFirmware(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x - y;
  }
  return 0;
}

/// True for a node that runs KIPL mesh layout 1 (C-10.6). Anything else is a generic node:
/// one OnOff tile per Generic OnOff Server, no vendor messages, no MAP.
bool isKiplLayout1(int? cid, int? pid, int? vid) =>
    cid == kKiplCompanyId && pid == kKiplProductId && vid == kKiplVersionId;

// ---------------------------------------------------------------------------------------------
// Model ids (C-6.3). The Nordic library numbers a vendor model (CID << 16) | model.
// ---------------------------------------------------------------------------------------------

const int kSigConfigurationServer = 0x0000;
const int kSigHealthServer = 0x0002;
const int kSigGenericOnOffServer = 0x1000;
const int kSigGenericLevelServer = 0x1002;

/// Vendor DP model number inside company 0x02E5.
const int kKiplVendorModelNumber = 0x0001;

/// Vendor DP model id as the Nordic library numbers it: 0x02E50001 (C-6.3, C-11).
const int kKiplVendorModelId = (kKiplCompanyId << 16) | kKiplVendorModelNumber;

/// True for a 32-bit (vendor) model id as the Nordic library numbers it.
bool isVendorModelId(int modelId) => modelId > 0xFFFF;

// ---------------------------------------------------------------------------------------------
// Vendor DP model opcodes (C-8). On the air an opcode is 3 bytes: 0xC0|n, 0xE5, 0x02.
// The constants below are the first byte, the value the plugin's sendVendorModelMessage takes.
// ---------------------------------------------------------------------------------------------

const int kOpDpGet = 0xC1; //          param(2)                 -> 0xC4
const int kOpDpSet = 0xC2; //          param(2) value(4)        -> 0xC4 once done (<= 1 s)
const int kOpDpSetUnack = 0xC3; //     param(2) value(4)
const int kOpDpStatus = 0xC4; //       param(2) value(4) known(1)
const int kOpMapGet = 0xC5; //         page(1)                  -> 0xC6
const int kOpMapStatus = 0xC6; //      header(22) + k x entry(8)
const int kOpStatesGet = 0xC7; //      page(1)                  -> 0xC8
const int kOpStatesStatus = 0xC8; //   page pages first count + count x {flags, level}

// 1.4.0 (V080_design.md C-80.5): the room link - sent by the boards to the room group; the app sends none of
// them (it sets and clears the room group, C-80.7), the numbers are here so a log line can name them.
const int kOpRoomSet = 0xC9; //        param(2) value(4)        "set this device"
const int kOpRoomStatus = 0xCA; //     param(2) value(4) known(1) "the owner's state"
const int kOpRoomGet = 0xCB; //        param(2), 0xFFFF = every device the receiver owns

// 1.4.0 (C-80.2): identify - the status LED of a module (or of every module of the chain) blinks fast for [seconds]
// and the backlight wakes up (the panel dims it again after its own delay - firmware review NOTE-3). Seconds 0 stops
// a running identify; {0, 0} blinks nothing and answers the chain's module count (review L-5).
const int kOpIdentify = 0xCC; //       seconds(1) module(1)     -> 0xCD
const int kOpIdentifyStatus = 0xCD; // seconds(1) module(1) modules(1)

/// C-80.2: the app's identify (the board card, the board page, a module of the room view).
const int kIdentifySeconds = 6;

/// C-80.2: seconds 1..60 (0 = stop).
const int kIdentifyMaxSeconds = 60;

/// C-80.2: module 0 = every module of the chain, 1..7 = chain position.
const int kIdentifyAllModules = 0;

/// C-80.1: a chain has at most 7 modules (0x11, 0x12, 0x14, 0x13, 0x16, 0x17, 0x15).
const int kMaxChainModules = 7;

/// The 3 bytes of a vendor opcode on the air, e.g. 0xC5 -> [0xC5, 0xE5, 0x02].
List<int> vendorOpcodeBytes(int opcode) => [0xC0 | (opcode & 0x3F), kKiplCompanyId & 0xFF, kKiplCompanyId >> 8];

// ---------------------------------------------------------------------------------------------
// 1.5.0: the hotel boards of TPF01-ESP-PANEL 0.9.0 (V090_design.md C-90.4, C-90.7, C-90.9 L-90.1 .. L-90.3). Their
// DPs have no element and no Location (the MAP and the composition are a 2M's): they travel only as DP GET / DP SET /
// DP STATUS of the vendor DP model, and a board that does not show one answers known = 0 (net_mesh.c dp_value).
// ---------------------------------------------------------------------------------------------

/// C-90.4: DP 0xA401 "key card" - only a KTH shows it; report only (net_dp.c DP_R).
const int kDpKeyCard = 0xA401;
const int kKeyCardNone = 0; //     no card in the holder
const int kKeyCardIn = 1; //       a card is in (accepted)
const int kKeyCardRefused = 2; //  the card in the holder was refused

/// C-90.7: DP 0xA501 "corridor lock" - only a corridor panel (program board type 3) shows it: 1 = held by its room's
/// KTH, 0 = free. A DP SET of 0 releases it (net_manager.c net_command, the network key is the hotel's credential); a
/// SET of 1 changes nothing (only a KTH locks) and is never sent by this app.
const int kDpCorridorLock = 0xA501;
const int kCorridorFree = 0;
const int kCorridorLocked = 1;

/// The occupancy DP 0x0301 (report only) - on a KTH its main power (C-90.3, C-90.4 "card -> occupancy").
const int kDpOccupancy = 0x0301;

/// 1.8.0 (C-93.6): occupancy 2 = the door wait - the door opened with no card, the room is alive for the wait.
const int kOccupancyDoorWait = 2;

/// 1.8.0 (C-93.3): DP 0x0205 "master lights" on the vendor DP model only (no element): STATUS = the room's lights
/// (1 = one is on), SET (any value) = one press of the master (smart toggle: lit -> ALL OFF, dark -> ALL ON), refused
/// (re-reported) while the room is vacant. Shown by every KTH and every non-corridor board with a master key.
/// 1.9.0 (S-3.8, L-5): the STATUS carries two bits - [kMasterLitBit] the room is lit, [kMasterHeldBit] the room is held
/// off by the master (= the master key's LED is green); a SET 0 or 1 is one press, answered after the press was taken.
const int kDpMasterLights = 0x0205;

/// 1.9.0 (S-3.8): DP 0x0205 STATUS bit 0 - a master light of the room is on (a press switches ALL OFF, else ALL ON).
const int kMasterLitBit = 0x01;

/// 1.9.0 (S-3.8): DP 0x0205 STATUS bit 1 - the room is held off by the master (its LED green; any key releases it).
const int kMasterHeldBit = 0x02;

/// 1.9.0 (L-5): after a press the Master tile waits this long for a DP 0x0205 STATUS with the lit bit it expects
/// ("going off..." / "going on..."), then shows what the board reports.
const Duration kMasterPressSettle = Duration(seconds: 3);

/// C-80.7 / C-90.4: the Bluetooth names of the boards (configuration window and BLE Mesh advertising) - KIPL-KTH-XXYYZZ
/// on a KTH key tag holder, KIPL-2M-XXYYZZ on every other board (XXYYZZ = the last 3 bytes of the Bluetooth MAC).
const String kKiplNameKthPrefix = 'KIPL-KTH-';
const String kKiplName2mPrefix = 'KIPL-2M-';

/// 1.5.0 (L-90.1): [name] is a KTH's (KIPL-KTH-XXYYZZ; any case, spaces around ignored).
bool isKiplKthName(String? name) => name != null && name.trim().toUpperCase().startsWith(kKiplNameKthPrefix);

/// 1.5.0 (L-90.1): [name] is the name of any other board (KIPL-2M-XXYYZZ).
bool isKipl2mName(String? name) => name != null && name.trim().toUpperCase().startsWith(kKiplName2mPrefix);

/// The keys held 8 s together to make a board leave the BLE Mesh: SW3 + SW4 on a 2M (and every 4M..8M master), 1.5.0
/// SW1 + SW3 on a KTH (C-90.4: it has 3 keys). [spaced]: "SW3 + SW4" (the radar's texts) instead of "SW3+SW4".
String leaveMeshKeys({bool kth = false, bool spaced = false}) {
  final join = spaced ? ' + ' : '+';
  return kth ? 'SW1${join}SW3' : 'SW3${join}SW4';
}

// ---------------------------------------------------------------------------------------------
// SIG opcodes the app uses (C-10.2, C-10.5)
// ---------------------------------------------------------------------------------------------

const int kOpGenericOnOffGet = 0x8201;
const int kOpGenericOnOffSet = 0x8202;
const int kOpGenericOnOffStatus = 0x8204;
const int kOpGenericLevelGet = 0x8205;
const int kOpGenericLevelSet = 0x8206;
const int kOpGenericLevelStatus = 0x8208;
const int kOpConfigNodeReset = 0x8049;
const int kOpConfigNodeResetStatus = 0x804A;

// ---------------------------------------------------------------------------------------------
// MAP STATUS layout and bits (C-8.2)
// ---------------------------------------------------------------------------------------------

/// Bytes of the MAP STATUS header (before the entries).
const int kMapHeaderBytes = 22;

/// Bytes of one MAP entry.
const int kMapEntryBytes = 8;

/// Entries per MAP page.
const int kMapEntriesPerPage = 8;

/// MAP header byte 5 ("state").
const int kMapStateProvisioned = 0x01; // b0 the node is provisioned
const int kMapStateStale = 0x02; //       b1 the program changed the device list (re-add)
const int kMapStateDropped = 0x04; //     b2 more than 24 devices: some have no element
const int kMapStateGuiDpMap = 0x08; //    b3 the device list comes from the GUI DP map
const int kMapStateProgram = 0x10; //     b4 a program is loaded

/// MAP entry byte 3 ("flags").
const int kMapFlagOnOff = 0x01; //       b0 the element has a Generic OnOff Server
const int kMapFlagLevel = 0x02; //       b1 the element has a Generic Level Server
const int kMapFlagOnOffOnOk = 0x04; //   b2 OnOff Set 1 is accepted (0 for a lone-value device)
const int kMapFlagLevelSetOk = 0x08; //  b3 Level Set is accepted

/// 1.4.0 (C-80.4): b7 = the module bits b4..b6 are valid (firmware 0.8.0 and later; 0 = unknown, as before).
const int kMapFlagModuleKnown = 0x80;

/// C-80.4: b4..b6 = the device's module = chain position - 1 of its first relay (0 = the master module).
const int kMapModuleShift = 4;
const int kMapModuleMask = 0x07;

/// C-80.4: module 7 = the device has no relay on this node (a key-only device, served by the room link).
const int kMapModuleNoRelay = 7;

/// C-80.4 / C-80.5: the device types that have no relay on any master - the services occupancy / DND / MMR / laundry
/// (0x03..0x06; occupancy has no element) and the scenes 0x81. Their MAP module is always 7, and that does not make
/// them key-only: a key-only device (module 7) of any other type is a load whose relay is on another master. They are
/// no loads either, so All ON / OFF and Room ON / OFF leave them alone (review L-4).
/// 1.4.0 review fix (L-6): the first 1.4.0 build called this isRoomWideDeviceType.
bool isNoRelayDeviceType(int type) => isRoomWideDeviceType(type) || type == kDevScene;

/// C-80.5 "room-wide": the services occupancy, DND, MMR and laundry (0x03..0x06) - one state for the whole room, kept
/// by every master and sent to the room when it changes here. A scene 0x81 is NOT room-wide (C-80.5, net_room.c):
/// each master's scene n is its own set of states. 1.4.0 review fix (L-6): scenes were counted in by mistake.
bool isRoomWideDeviceType(int type) => type >= 0x03 && type <= kDevLaundry;

/// The module of a MAP entry's [flags] (C-80.4): 0..6, [kMapModuleNoRelay], or null when b7 is clear (V0.7.0 and
/// older: unknown).
int? mapModuleOf(int flags) =>
    (flags & kMapFlagModuleKnown) == 0 ? null : (flags >> kMapModuleShift) & kMapModuleMask;

/// The flags byte with the module bits of C-80.4 set (for fakes and tests): [module] 0..7.
int mapFlagsWithModule(int flags, int module) =>
    (flags & 0x0F) | kMapFlagModuleKnown | ((module & kMapModuleMask) << kMapModuleShift);

// ---------------------------------------------------------------------------------------------
// STATES STATUS layout and bits (C-8.3)
// ---------------------------------------------------------------------------------------------

/// Bytes before the per-element states: page, pages, first_element, count.
const int kStatesHeaderBytes = 4;

/// Bytes of one element state: flags(1) + level(2, int16 LE).
const int kStatesElementBytes = 3;

/// Elements per STATES page.
const int kStatesPerPage = 24;

const int kStateOnOffValue = 0x01; //  b0 OnOff value
const int kStateOnOffKnown = 0x02; //  b1 OnOff known
const int kStateLevelKnown = 0x04; //  b2 Level known

// ---------------------------------------------------------------------------------------------
// Health current faults the node raises (C-9.5)
// ---------------------------------------------------------------------------------------------

const int kHealthFaultStale = 0x80;
const int kHealthFaultDropped = 0x81;

// ---------------------------------------------------------------------------------------------
// Configuration status codes (Mesh Profile 4.3.5) and what the app does with them (C-10.1)
// ---------------------------------------------------------------------------------------------

const int kStatusSuccess = 0x00;
const int kStatusInvalidAddress = 0x01;
const int kStatusInvalidModel = 0x02;
const int kStatusInvalidAppKeyIndex = 0x03;
const int kStatusInvalidNetKeyIndex = 0x04;
const int kStatusInsufficientResources = 0x05;
const int kStatusKeyIndexAlreadyStored = 0x06;
const int kStatusStorageFailure = 0x09;
const int kStatusTemporarilyUnable = 0x0E;
const int kStatusUnspecifiedError = 0x10;

/// What the configurator does with a Config Model App Status (C-10.1).
enum KiplBindOutcome {
  /// 0x00: the model is bound.
  bound,

  /// 0x03: the node does not know AppKey 0 - send AppKey Add again, then retry the bind.
  addAppKeyAgain,

  /// 0x01 / 0x02: the element or model does not exist - the composition differs, stop.
  compositionMismatch,

  /// 0x05, 0x09, 0x0E, 0x10: transient - wait [kBindRetryWait] and retry.
  retryLater,

  /// Any other status: the bind failed; the status is kept for the diagnostics page.
  failed,
}

/// Maps a bind status code to the action of C-10.1. A missing answer is not a status:
/// the caller never records it (no answer is never recorded as bound).
KiplBindOutcome kiplBindOutcome(int status) {
  switch (status) {
    case kStatusSuccess:
      return KiplBindOutcome.bound;
    case kStatusInvalidAppKeyIndex:
      return KiplBindOutcome.addAppKeyAgain;
    case kStatusInvalidAddress:
    case kStatusInvalidModel:
      return KiplBindOutcome.compositionMismatch;
    case kStatusInsufficientResources:
    case kStatusStorageFailure:
    case kStatusTemporarilyUnable:
    case kStatusUnspecifiedError:
      return KiplBindOutcome.retryLater;
    default:
      return KiplBindOutcome.failed;
  }
}

// ---------------------------------------------------------------------------------------------
// Timeouts and limits (C-10; app-side timings of design 4.7)
// ---------------------------------------------------------------------------------------------

/// One configuration request: how long to wait for its status, and how often to send it.
class KiplRequestPolicy {
  const KiplRequestPolicy(this.timeout, this.tries);

  /// Wait for the status of one attempt.
  final Duration timeout;

  /// Attempts in all (the first send included).
  final int tries;
}

/// C-10.1 step 1: Config Composition Data Get page 0 (only if the phone has no composition).
const KiplRequestPolicy kPolicyCompositionGet = KiplRequestPolicy(Duration(seconds: 10), 2);

/// C-10.1 step 2: Config AppKey Add (NetKey 0, AppKey 0).
const KiplRequestPolicy kPolicyAppKeyAdd = KiplRequestPolicy(Duration(seconds: 4), 3);

/// C-10.1 steps 3 and 5: Config Model App Bind.
const KiplRequestPolicy kPolicyModelAppBind = KiplRequestPolicy(Duration(seconds: 4), 3);

/// C-10.1 step 4: MAP GET (each page).
const KiplRequestPolicy kPolicyMapGet = KiplRequestPolicy(Duration(seconds: 3), 3);

/// C-10.1 step 6: Config Model Publication Set.
const KiplRequestPolicy kPolicyPublicationSet = KiplRequestPolicy(Duration(seconds: 4), 3);

/// C-10.1 step 7: STATES GET page 0.
const KiplRequestPolicy kPolicyStatesGet = KiplRequestPolicy(Duration(seconds: 3), 3);

/// 1.2.1 (final-1): Config Model Subscription Add of a Scene Server to a group (as MeshController.subscribeNodeToGroup).
const KiplRequestPolicy kPolicySubscriptionAdd = KiplRequestPolicy(Duration(seconds: 4), 3);

/// C-10.1: wait before re-sending a bind answered 0x05 / 0x09 / 0x0E / 0x10.
const Duration kBindRetryWait = Duration(milliseconds: 500);

/// C-10.1 / P15: quiet gap after a timed-out request before the next request to that node.
const Duration kQuietGapAfterTimeout = Duration(milliseconds: 1500);

/// C-10.1: publication parameters of every Publication Set the app sends.
const int kPublishAppKeyIndex = 0;
const bool kPublishCredentialFlag = false;
const int kPublishTtl = 0xFF;
const int kPublishPeriodSteps = 0;
const int kPublishPeriodResolution = 0;
/// 1.9.0 (L-3): Publish Retransmit count 0 - every status reaches the phone once (1.8.0 and earlier: count 1 = 2 PDUs
/// of every board's radio queue per publication, most of the room's air time). The phone heals a lost one with the
/// STATES GET of a page that opens ([kPageStatesMinGap]) and the reachability polls.
const int kPublishRetransmitCount = 0; //          retransmit byte 0x00: no retransmission
const int kPublishRetransmitIntervalSteps = 0; //  (50 ms - not used with count 0)

/// 1.9.0 (L-3): the count every Lumflux before 1.9.0 wrote - a publication this phone made with it (its record has no
/// count) is written again once with [kPublishRetransmitCount] by the upgrade job after a connect.
const int kPublishRetransmitCountBefore190 = 1;

/// 1.9.0 (L-3 names the boards' models only): a TRF-02 Input Node / AD IO Module keeps count 1 on the publications
/// the app sets (its vendor model's EVENT_NOTIFY, its Sensor Servers) - they are rare, and a lost one is a gap the input
/// node service counts and polls for.
const int kInputPublishRetransmitCount = 1;

/// 1.9.0 (L-3): the upgrade job's pace - one Publication Set at a time, this long after the previous one's answer.
const Duration kPublicationUpgradeGap = Duration(milliseconds: 400);

/// 1.9.0 (L-3): the upgrade job waits until the user's commands have been idle this long (a tap is never queued behind
/// a configuration message), and starts this long after the connect's configuration of the board.
const Duration kPublicationUpgradeQuiet = Duration(milliseconds: 1500);

/// 1.9.0 (L-3): a page that opens asks STATES of the boards it shows - not when the board's states were asked less
/// than this long ago (after a connect, by another page).
const Duration kPageStatesMinGap = Duration(seconds: 10);

/// C-10.2: a single acknowledged Set waits this long for a matching status, then retries once. 1.9.0 (L-2): 1200 ms
/// (was 2000 ms) - the board answers every Set within 1000 ms of receiving it (net_mesh.c MESH_ANSWER_MS).
const Duration kSetStatusWait = Duration(milliseconds: 1200);
const int kSetRetries = 1;

/// 1.9.0 (L-2): a status of the element that does not show the target and arrives at least this long after the send is
/// the board's answer (an earlier one was on its way before the board saw the Set) ...
const Duration kSetAnswerAfter = Duration(milliseconds: 100);

/// ... and ends the attempt this long after it unless the target follows: the Set was answered "not done", so it is
/// not sent again (notApplied). A Set without any answer is retried as before.
const Duration kSetMismatchEnd = Duration(milliseconds: 250);

/// 1.9.0 review fix (L190-1): the board sends two statuses for every acknowledged Set that changed something - the
/// publication of the change, then the Set's own answer (net_mesh.c publish_element, then answer_pending in the same
/// pass: 90 .. 270 ms apart on the air, later when the radio queue is long). A status that shows the state the
/// element's last Set was confirmed with, and comes within this long of that confirmation, is that second copy - not
/// the answer to the Set running now (it used to end the next tap as notApplied). The board answers within 1000 ms.
const Duration kSetEchoWindow = Duration(milliseconds: 1000);

/// 1.9.0 review fix (L190-13): a bulk Set (Room / All ON-OFF, a scene) waits this long per attempt - the L-2 band's
/// upper end (800 .. 2000 ms) and the wait of 1.8.0. Each change costs its board about 3 PDUs of 90 ms (the room
/// STATUS, the publication, the DP STATUS, the answer), so the first status of the last lamps of an 8-lamp board can
/// come after [kSetStatusWait]; a retry there only adds Sets when the air is busiest. A tap keeps [kSetStatusWait].
const Duration kBulkStatusWait = Duration(milliseconds: 2000);

/// C-10.2: bulk Sets - in flight per node, gap between sends.
const int kBulkInFlightPerNode = 8;
const Duration kBulkSendGap = Duration(milliseconds: 25);

/// C-10.3: outstanding acknowledged Sets a node accepts.
const int kNodeMaxPendingSets = 24;

/// C-10.4: proxy candidates are collected this long after the first one, the best RSSI wins. 1.9.0 (L-4): 1 s (was 4 s).
const Duration kProxyChoiceWindow = Duration(seconds: 1);

/// 1.9.0 (L-4): the proxy the last link worked through is connected the moment it is seen at this RSSI or better (dBm);
/// a weaker advert of it waits the choice window like any other candidate.
const int kRememberedProxyRssi = -80;

/// C-10.5: Config Node Reset waits this long for Node Reset Status, with one retry.
const Duration kNodeResetWait = Duration(seconds: 5);
const int kNodeResetRetries = 1;

/// C-10.5: a re-add scans 0x1827 this long for the same UUID.
const Duration kReAddScan = Duration(seconds: 30);

/// C-10.5: a node silent this long, and seen unprovisioned in 0x1827, has left the mesh.
const Duration kLeftMeshSilence = Duration(seconds: 60);

/// C-10.5: Health Attention Set to identify a panel. NOT offered by Lumflux 1.1.0 (review_lumflux R5,
/// an owner decision): the Nordic library has no Health messages, and C-10.1 binds no AppKey to the
/// Health Server, so the node's access layer would drop an Attention Set sent with AppKey 0.
/// 1.4.0: still not - a KIPL board identifies with the vendor IDENTIFY (C-80.2, [kOpIdentify]), and a node that is
/// not a KIPL board gets no Identify button (the same two reasons: no Health message in the plugin, no AppKey on
/// the Health Server).
const Duration kAttentionTime = Duration(seconds: 5);

/// 1.4.0 (C-80.2): one IDENTIFY waits this long for its IDENTIFY STATUS, [kIdentifyTries] attempts.
const Duration kIdentifyWait = Duration(seconds: 3);
const int kIdentifyTries = 2;

/// 1.4.0 (C-80.5, C-80.7): the room link's Subscription Add / Delete of element 0 (vendor DP model, Scene Server).
const KiplRequestPolicy kPolicyRoomLink = KiplRequestPolicy(Duration(seconds: 4), 3);

/// 1.5.0 (L-90.2, L-90.3): one DP GET of a hotel DP (0xA401, 0x0301, 0xA501) waits this long for its DP STATUS (the
/// board answers a GET at once), [kHotelReadTries] attempts; a board that answers neither is not asked for its other
/// DPs in the same read.
const Duration kHotelReadWait = Duration(seconds: 3);
const int kHotelReadTries = 2;

/// 1.5.0 (L-90.3): the release's DP SET 0xA501 = 0 waits this long for DP STATUS 0xA501 = 0 (the board answers a Set
/// once done, within 1 s: net_mesh.c MESH_ANSWER_MS); without it ONE DP GET ([kHotelReadWait]) - the SET is not sent
/// again.
const Duration kCorridorReleaseWait = Duration(milliseconds: 1500);

/// 1.4.0 (C-80.7): the name of a room's group in the phone's mesh database (`room:<room id>`).
const String kRoomGroupPrefix = 'room:';

/// C-10.6 / C-10.7: limits of a node.
const int kMaxDeviceElements = 24;
const int kMaxGattLinksPerNode = 4;
const int kProxyFilterAddressesPerClient = 4;
const int kMaxAppKeysPerModel = 3;
const int kMaxGroupsPerModel = 3;
const int kNodeCrpl = 32;

/// Design 4.7: reachability - a node heard within this time is active (checked every 15 s).
const Duration kReachableWithin = Duration(seconds: 75);
const Duration kReachabilityCheckEvery = Duration(seconds: 15);

/// Design 4.7: a node silent this long gets one STATES GET every [kSilentPollEvery];
/// [kSilentPollMisses] misses in a row make it unreachable.
const Duration kSilentAfter = Duration(seconds: 60);
const Duration kSilentPollEvery = Duration(seconds: 30);
const int kSilentPollMisses = 2;

/// Design 4.7: an unreachable node (this long) is looked for in a short 0x1827 scan.
const Duration kUnreachableScanAfter = Duration(seconds: 60);
const Duration kUnreachableScanTime = Duration(seconds: 5);

/// 1.2.1 (review_lumflux B4): while NOT connected, this many proxy scans in a row without a proxy of the network
/// are followed by one [kUnreachableScanTime] 0x1827 scan for the network's nodes (reset or reflashed boards).
const int kNoProxyScansBeforeLeftCheck = 3;

/// Design 4.7: proxy connect attempts and scan limit.
const Duration kProxyConnectTimeout = Duration(seconds: 10);
const int kProxyConnectTries = 3;
const Duration kProxyScanMax = Duration(seconds: 16);

/// Design 4.7: request timeouts in a row that make the watchdog probe the link (it is rebuilt only
/// when no node answers the probe either: fix_lumflux R2).
const int kWatchdogTimeoutsInARow = 3;

/// The watchdog's probe asks at most this many recently heard nodes (besides the proxy's own node).
const int kWatchdogProbeNodes = 2;

/// Design 4.7 PDU send queue: a single PDU write that has not finished after this long means the
/// GATT link is stuck: the link counts as lost (fix_lumflux R4; the plugin's own retries of a refused
/// write take up to about 25 s).
const Duration kPduWriteTimeout = Duration(seconds: 5);

/// Design 4.7: reconnect timing (first after 1 s, then every 6 s, 30 s after 5 failures).
const Duration kReconnectFirst = Duration(seconds: 1);
const Duration kReconnectEvery = Duration(seconds: 6);
const Duration kReconnectBackoff = Duration(seconds: 30);
const int kReconnectFailuresBeforeBackoff = 5;

/// Design 4.7: taps on one element closer together than this are merged. 1.9.0 (L-2): only a second tap waits it - the
/// first tap on an idle element is sent at once.
const Duration kTapDebounce = Duration(milliseconds: 60);

/// 1.9.0 (L-6): a key-only tile whose own board reports another state than its owner's for this long gets the "out of
/// step" mark (after one STATES GET of the key-only board confirmed it). Review fixes L190-2 / L190-4: one STATES GET
/// of the key-only board and one of each owner's board decide every differing tile of that key-only board.
const Duration kOutOfStepAfter = Duration(milliseconds: 1500);

/// 1.9.0 review fix (L190-4): while the user's commands run or a master press waits for its lights, the boards differ
/// for a moment by design - the out-of-step check is put off by this much (no STATES GET into the busiest air).
const Duration kOutOfStepRecheck = Duration(milliseconds: 500);

/// 1.9.0 (L-8): a command's pending look (60 % and a progress bar) shows only when it still runs this long after the tap.
const Duration kPendingLookAfter = Duration(milliseconds: 300);

// ---------------------------------------------------------------------------------------------
// Devices and the Location table (C-6.3; review P2)
// ---------------------------------------------------------------------------------------------

/// V3 device types that get an element (the high byte of their on/off DP word).
const int kDevSwitch = 0x00;
const int kDevDoNotDisturb = 0x04;
const int kDevMakeMyRoom = 0x05;
const int kDevLaundry = 0x06;
const int kDevCurtain = 0x41;
const int kDevFan = 0x51;
const int kDevDimmer = 0x61;
const int kDevThermostat = 0x71;
const int kDevScene = 0x81;

/// DP types a Generic Level carries (C-6.3, C-7). The curtain's Level carries its own DP 0x41nn.
const int kDpFanSpeed = 0x52;
const int kDpDimmerLevel = 0x62;
const int kDpSetTemperature = 0x73;

/// One device of a panel: V3 device type + number (1-based). It is what a Location stands for,
/// what the MAP lists and what user labels are keyed by.
class KiplDeviceId {
  const KiplDeviceId(this.type, this.number);

  /// V3 device type, e.g. 0x00 switch, 0x51 fan.
  final int type;

  /// 1-based device number within its type.
  final int number;

  /// The V3 DP word of the device's on/off DP, e.g. 0x5101 for fan 1.
  int get dpWord => ((type & 0xFF) << 8) | (number & 0xFF);

  /// Key of the user label of this device inside a node record: `<type>:<number>` in decimal.
  String get labelKey => '$type:$number';

  /// The Location of this device's element, or 0 for a device without one (C-6.3).
  int get location => locationOf(type, number);

  @override
  bool operator ==(Object other) => other is KiplDeviceId && other.type == type && other.number == number;

  @override
  int get hashCode => type * 256 + number;

  @override
  String toString() => 'KiplDeviceId(0x${type.toRadixString(16).padLeft(2, '0')}, $number)';
}

/// One row of the Location table: devices of [type] numbered 1..[count] have
/// Location [base] + number.
class _LocationRow {
  const _LocationRow(this.type, this.base, this.count);
  final int type;
  final int base;
  final int count;
}

/// C-6.3: Bluetooth GATT namespace ordinals 0x0001..0x0053, so that every provisioner accepts
/// the composition (nRF Mesh iOS refuses any other value). Same table as the firmware's
/// net_mesh_location_of().
const List<_LocationRow> _locationTable = [
  _LocationRow(kDevSwitch, 0x00, 32), //       switches 1..32    -> 0x0001..0x0020
  _LocationRow(kDevDoNotDisturb, 0x20, 1), //  do not disturb    -> 0x0021
  _LocationRow(kDevMakeMyRoom, 0x21, 1), //    make my room      -> 0x0022
  _LocationRow(kDevLaundry, 0x22, 1), //       laundry           -> 0x0023
  _LocationRow(kDevCurtain, 0x23, 8), //       curtains 1..8     -> 0x0024..0x002B
  _LocationRow(kDevFan, 0x2B, 4), //           fans 1..4         -> 0x002C..0x002F
  _LocationRow(kDevDimmer, 0x2F, 16), //       dimmers 1..16     -> 0x0030..0x003F
  _LocationRow(kDevThermostat, 0x3F, 4), //    thermostats 1..4  -> 0x0040..0x0043
  _LocationRow(kDevScene, 0x43, 16), //        scenes 1..16      -> 0x0044..0x0053
];

/// Every device that can have an element, in Location order (0x0001..0x0053).
List<KiplDeviceId> allKiplDevices() => [
      for (final row in _locationTable)
        for (var n = 1; n <= row.count; n++) KiplDeviceId(row.type, n),
    ];

/// How many devices of [type] a panel can have (0 for a type without an element).
int kiplDeviceCount(int type) {
  for (final row in _locationTable) {
    if (row.type == type) return row.count;
  }
  return 0;
}

/// The element Location of device ([type], [number]), or 0 when that device has no element
/// (an unknown type, or a number outside the type's range).
int locationOf(int type, int number) {
  for (final row in _locationTable) {
    if (row.type == type) {
      return (number >= 1 && number <= row.count) ? row.base + number : 0;
    }
  }
  return 0;
}

/// The device of an element Location (the inverse of [locationOf]), or null for a Location
/// that is not in the table. A KIPL node with such a Location is a MISMATCH (C-10.6).
KiplDeviceId? deviceOfLocation(int location) {
  for (final row in _locationTable) {
    if (location > row.base && location <= row.base + row.count) {
      return KiplDeviceId(row.type, location - row.base);
    }
  }
  return null;
}

/// The default tile label of a device (design 4.4). Unknown types are named by their DP word.
String defaultLabel(int type, int number) {
  switch (type) {
    case kDevSwitch:
      return 'Lamp $number';
    case kDevDoNotDisturb:
      return 'Do not disturb';
    case kDevMakeMyRoom:
      return 'Make my room';
    case kDevLaundry:
      return 'Laundry';
    case kDevCurtain:
      return 'Curtain $number';
    case kDevFan:
      return 'Fan $number';
    case kDevDimmer:
      return 'Dimmer $number';
    case kDevThermostat:
      return 'Thermostat $number';
    case kDevScene:
      return 'Scene $number';
    default:
      return 'Device 0x${_hex4(((type & 0xFF) << 8) | (number & 0xFF))}';
  }
}

/// The default tile label of an element Location: the device's label, or "Device 0xLLLL" for a
/// Location outside the table (design 4.4).
String defaultLabelOfLocation(int location) {
  final device = deviceOfLocation(location);
  return device == null ? 'Device 0x${_hex4(location)}' : defaultLabel(device.type, device.number);
}

/// The kind of control a device type gets (design 4.4 "Controls per device type").
bool isLevelDeviceType(int type) =>
    type == kDevCurtain || type == kDevFan || type == kDevDimmer || type == kDevThermostat;

/// Node UUIDs are compared without dashes, lower case (the same rule as RoomModel.normalizeUuid).
String normalizeNodeUuid(String uuid) => uuid.replaceAll('-', '').toLowerCase().trim();

String _hex4(int v) => (v & 0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0');
