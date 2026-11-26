// input_node_contract.dart - Lumflux Swift 1.2.0: the TRF-02 Input Node (TRF02-ESP-INPUT 0.1.0) as the
// app sees it - constants, the three records and every message of the vendor model "Input Config",
// byte exact (Input_Node_Design.md sections 2.1 - 2.8, the single source of truth).
//
// Pure Dart: no Flutter, no plugin, no I/O. Every decoder takes the message PARAMETERS (the bytes after
// the 3-byte vendor opcode op, 0xE5, 0x02) and returns null for anything malformed - it never throws on
// input from the air. Every encoder is the exact inverse (the tests check both against hand-computed
// bytes). Multi-byte fields are little endian, floats are IEEE float32.
// 1.6.0 (ADIO_V020_design.md, TRF02-ESP-IO 0.2.0 = the AD IO Module): the identity rule (C-IO.1: firmware >= 0.2.0
// or the name KIPL-IO-), IDENTIFY 0xE6 / IDENTIFY_STATUS 0xE7 (C-IO.4), the factory set-up of 0.2.0 (C-IO.2: Input
// 1..8 digital), DIAG radio 0xFE "no radio" (C-IO.6) and the presence recipe (C-IO.3) - one channel record and two
// rules, built here byte exact. Every message of 0.1.0 keeps its size; a 0.1.0 node is treated exactly as before.
// 1.8.0 (GWE_V093_design.md I-93.2 .. I-93.5, L-93.2, L-93.4, L-93.5: TRF02-ESP-IO 0.4.0 joins the room): event 9 "any
// change (two-way switch)" and the room actions 5 ROOM_ON, 6 ROOM_OFF, 7 ROOM_TOGGLE, 8 ROOM_DOOR, whose target is a V3
// param word in the record's u16 'scene' field (lamp 0x00nn, fan 0x51nn, dimmer 0x61nn; the door: the entrance light
// or 0) - all gated by firmware 0.4.0 ([isRoomFirmware]); the records keep their 12 / 24 bytes. The two-way switch,
// door contact and balcony door recipes are built here byte exact, as the presence recipe.
// 1.8.0 review fixes: every recipe keeps the input's own debounce ([roomInputDebounceOf], L180-6); the row texts of
// the room actions ([roomActionTargetText], [kRoomActionDestinationText], L180-3) and their results in words
// ([roomActionResultText], X7).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-7): the room recipes set NOTIFY without SENSOR_PUB
// ([roomInputConfig]); the two-way switch's debounce is 30 ms ([kTwoWayDebounceMs]; an input set to anything other than
// the default 50 keeps its own), the door and the balcony keep 50.

import 'dart:convert';
import 'dart:typed_data';

import 'kipl_contract.dart';

// =============================================================================================
// Identity and composition (2.7)
// =============================================================================================

/// Product id of the TRF-02 Input Node in the composition header (the 2M panel is 0x0201).
const int kInputProductId = 0x0301;

/// Version id of this composition / protocol 1.
const int kInputVersionId = 0x0001;

/// Vendor model "Input Config" inside company 0x02E5.
const int kInputVendorModelNumber = 0x0002;

/// The vendor model id as the Nordic library numbers it: 0x02E50002.
const int kInputVendorModelId = (kKiplCompanyId << 16) | kInputVendorModelNumber;

/// SIG models of the Input Node (element 0: clients; elements 1..12: one sensor per channel) and of the
/// output nodes' scenes.
const int kSigGenericOnOffClient = 0x1001;
const int kSigSensorServer = 0x1100;
const int kSigSensorSetupServer = 0x1101;
const int kSigSceneServer = 0x1203;
const int kSigSceneSetupServer = 0x1204;
const int kSigSceneClient = 0x1205;

/// Elements of an Input Node: element 0 + one per channel.
const int kInputElementCount = 13;

/// True for the composition header of a TRF-02 Input Node (CID 0x02E5, PID 0x0301). The version id is
/// not required: a later protocol keeps the PID, and the configurator binds what the composition has.
bool isInputNodeHeader(int? cid, int? pid) => cid == kKiplCompanyId && pid == kInputProductId;

// ---- 1.6.0: the AD IO Module (C-IO.1) ------------------------------------------------------------------

/// The product name of an input node with firmware 0.2.0 or later (or named KIPL-IO-), and of the 0.1.0 one.
const String kAdioProductName = 'AD IO Module';
const String kInputModuleProductName = 'Input module';

/// The unprovisioned / proxy name of TRF02-ESP-IO 0.2.0: KIPL-IO-XXYYZZ (0.1.0 advertised KIPL-IN-).
const String kAdioNamePrefix = 'KIPL-IO-';

/// C-IO.5: the factory reset without the app (5 quick starts: the module leaves the BLE Mesh and loads the factory
/// set-up of C-IO.2) - the one text every place that explains it shows.
const String kAdioPowerCycleResetText = 'Switch the module on for 2-5 s, then off for at least 1 s - 4 times - then '
    'switch it on again: it leaves the mesh and goes back to the factory set-up.';

/// The first firmware of the AD IO Module: what IDENTIFY, rules on digital channels and the new factory set-up need.
const List<int> kAdioFirmware = [0, 2, 0];

/// True for firmware 0.2.0 or later (C-IO.1: `fw[0] > 0 || fw[1] >= 2`); false for 0.1.x and for a malformed list.
bool isAdioFirmware(List<int>? fw) => fw != null && fw.length >= 2 && (fw[0] > 0 || fw[1] >= 2);

/// True for the name KIPL-IO-XXYYZZ (any case, spaces around ignored) - the AD IO Module keeps it when it is added.
bool isAdioName(String? name) => name != null && name.trim().toUpperCase().startsWith(kAdioNamePrefix);

/// Whether an input node is an AD IO Module: its firmware decides once it is known (INFO / DIAG); until then its
/// name. Decided (as the KTH rule of 1.5.0 L-90.1): a node that answered 0.1.x is an Input module whatever its name
/// says - it has none of the 0.2.0 messages.
bool isAdioModule({List<int>? firmware, String? name}) => firmware != null ? isAdioFirmware(firmware) : isAdioName(name);

// ---- 1.8.0: the AD IO Module in the room (GWE_V093_design.md I-93.1 .. I-93.5) --------------------------------------

/// The first firmware of the AD IO Module that joins the room link: event 9, actions 5..8, the room ops (I-93.5).
const List<int> kAdioRoomFirmware = [0, 4, 0];

/// True for firmware 0.4.0 or later; false for an older one, an unknown one (null) and a malformed list. An older IO
/// refuses event 9 and actions 5..8 with BAD_PARAM, so the app offers them only when this is true.
bool isRoomFirmware(List<int>? fw) {
  if (fw == null || fw.length < 3) return false;
  for (var i = 0; i < 3; i++) {
    if (fw[i] != kAdioRoomFirmware[i]) return fw[i] > kAdioRoomFirmware[i];
  }
  return true;
}

// =============================================================================================
// Channels and sources (2.1)
// =============================================================================================

/// Channels with a configuration (Input 1..8 on the Holtek, ESP A1..A4).
const int kInputChannels = 12;

/// Event sources: the 12 channels + RF 1..6.
const int kInputSources = 18;

/// Mapping slots per source, rules per channel, log entries per LOG_GET page.
const int kInputMapsPerSource = 4;
const int kInputRulesPerChannel = 4;
const int kInputLogPageMax = 5;

/// Holtek channels are 0..7, ESP channels 8..11, RF sources 12..17.
const int kInputFirstEspChannel = 8;
const int kInputFirstRfSource = 12;

bool isHoltekChannel(int index) => index >= 0 && index < kInputFirstEspChannel;
bool isEspChannel(int index) => index >= kInputFirstEspChannel && index < kInputChannels;
bool isRfSource(int index) => index >= kInputFirstRfSource && index < kInputSources;

/// "Input 1".."Input 8", "ESP A1".."ESP A4", "RF 1".."RF 6" (the names of 2.1).
String inputSourceName(int index) {
  if (isHoltekChannel(index)) return 'Input ${index + 1}';
  if (isEspChannel(index)) return 'ESP A${index - kInputFirstEspChannel + 1}';
  if (isRfSource(index)) return 'RF ${index - kInputFirstRfSource + 1}';
  return 'Source $index';
}

// =============================================================================================
// Opcodes of the vendor model (2.8): the first byte of `op, 0xE5, 0x02`
// =============================================================================================

const int kOpInCfgGet = 0xD0; //          ch(1)                      -> 0xD2
const int kOpInCfgSet = 0xD1; //          ch(1) cfg(48)              -> 0xD2
const int kOpInCfgStatus = 0xD2; //       status(1) ch(1) cfg(48)
const int kOpInMapGet = 0xD3; //          src(1) slot(1)             -> 0xD5
const int kOpInMapSet = 0xD4; //          src(1) slot(1) map(12)     -> 0xD5
const int kOpInMapStatus = 0xD5; //       status(1) src(1) slot(1) map(12)
const int kOpInRuleGet = 0xD6; //         ch(1) rule(1)              -> 0xD8
const int kOpInRuleSet = 0xD7; //         ch(1) rule(1) rule(24)     -> 0xD8
const int kOpInRuleStatus = 0xD8; //      status(1) ch(1) rule(1) rule(24)
const int kOpInStateGet = 0xD9; //        first(1) count(1)          -> 0xDA
const int kOpInStateStatus = 0xDA; //     first(1) count(1) count x {flags(1) value(f32)}
const int kOpInEventNotify = 0xDB; //     src(1) event(1) seq(2) action(1) result(1) scene(2)
const int kOpInLogGet = 0xDC; //          start(1) count(1)          -> 0xDD
const int kOpInLogStatus = 0xDD; //       total start count uptime(4) count x entry(10)
const int kOpInDiagGet = 0xDE; //         -                          -> 0xDF
const int kOpInDiagStatus = 0xDF; //      32 bytes
const int kOpInCfgClear = 0xE0; //        magic 0xA5 0x5A            -> 0xE1
const int kOpInCfgClearStatus = 0xE1; //  status(1)
const int kOpInTest = 0xE2; //            src(1) event(1)            -> 0xE3
const int kOpInTestStatus = 0xE3; //      status(1) src(1) event(1) result(1)
const int kOpInInfoGet = 0xE4; //         -                          -> 0xE5
const int kOpInInfoStatus = 0xE5; //      10 bytes
const int kOpInIdentify = 0xE6; //        seconds(1): 0 = stop, 1..255 -> 0xE7 (1.6.0, C-IO.4; 0.1.0 does not answer)
const int kOpInIdentifyStatus = 0xE7; //  status(1) seconds(1) (as asked)

/// The STATUS opcode that answers request [opcode], or null for a message without an answer.
int? inputAnswerOpcode(int opcode) {
  switch (opcode) {
    case kOpInCfgGet:
    case kOpInCfgSet:
      return kOpInCfgStatus;
    case kOpInMapGet:
    case kOpInMapSet:
      return kOpInMapStatus;
    case kOpInRuleGet:
    case kOpInRuleSet:
      return kOpInRuleStatus;
    case kOpInStateGet:
      return kOpInStateStatus;
    case kOpInLogGet:
      return kOpInLogStatus;
    case kOpInDiagGet:
      return kOpInDiagStatus;
    case kOpInCfgClear:
      return kOpInCfgClearStatus;
    case kOpInTest:
      return kOpInTestStatus;
    case kOpInInfoGet:
      return kOpInInfoStatus;
    case kOpInIdentify:
      return kOpInIdentifyStatus;
    default:
      return null;
  }
}

/// The 2-byte magic of CFG_CLEAR.
const List<int> kInputClearMagic = [0xA5, 0x5A];

// =============================================================================================
// Codes (2.4 - 2.8)
// =============================================================================================

/// Status byte of every STATUS.
const int kInStatusOk = 0;
const int kInStatusBadIndex = 1;
const int kInStatusBadParam = 2;
const int kInStatusStorage = 3;
const int kInStatusBusy = 4;
const int kInStatusNotSupported = 5;

String inputStatusText(int status) {
  switch (status) {
    case kInStatusOk:
      return 'OK';
    case kInStatusBadIndex:
      return 'bad index';
    case kInStatusBadParam:
      return 'bad parameter';
    case kInStatusStorage:
      return 'storage error';
    case kInStatusBusy:
      return 'busy';
    case kInStatusNotSupported:
      return 'not supported';
    default:
      return 'status $status';
  }
}

/// Results (log, notify, diag, TEST_STATUS).
const int kInResultOk = 0;
const int kInResultNotBound = 1;
const int kInResultNoDst = 2;
const int kInResultSendFail = 3;
const int kInResultTimeout = 4; //       acknowledged action to a UNICAST without a status (or the mesh never reported)
const int kInResultBusy = 5; //          a second acknowledged action to a unicast while one is pending
const int kInResultNoAction = 6;
const int kInResultSimulated = 7; //     TEST accepted; the outcome follows as EVENT_NOTIFY / log
const int kInResultSceneNotFound = 8; // acknowledged Scene Recall answered "scene not found"

String inputResultText(int result) {
  switch (result) {
    case kInResultOk:
      return 'OK';
    case kInResultNotBound:
      return 'client not bound';
    case kInResultNoDst:
      return 'no destination';
    case kInResultSendFail:
      return 'send failed';
    case kInResultTimeout:
      return 'no answer';
    case kInResultBusy:
      return 'busy';
    case kInResultNoAction:
      return 'no action';
    case kInResultSimulated:
      return 'test accepted';
    case kInResultSceneNotFound:
      return 'scene not found';
    default:
      return 'result $result';
  }
}

/// Events (2.4).
const int kInEventNone = 0;
const int kInEventShort = 1;
const int kInEventLong = 2;
const int kInEventDouble = 3;
const int kInEventOnEdge = 4;
const int kInEventOffEdge = 5;
const int kInEventRfAny = 6;
const int kInEventRfOn = 7;
const int kInEventRfOff = 8;
const int kInEventChange = 9; // 1.8.0 (I-93.2): every debounced edge of a latching digital or binary channel
const int kInEventRule0 = 0x10; // ..0x13

/// 0x20 TEST is retired (contract change 17-Oct-2026): an accepted TEST now produces one EVENT_NOTIFY with
/// the REAL event code of the tested event. Kept only to name the code should an old firmware send it.
const int kInEventTest = 0x20;

/// True for RULE_0..RULE_3.
bool isRuleEvent(int event) => event >= kInEventRule0 && event < kInEventRule0 + kInputRulesPerChannel;

String inputEventName(int event) {
  switch (event) {
    case kInEventNone:
      return 'none';
    case kInEventShort:
      return 'short press';
    case kInEventLong:
      return 'long press';
    case kInEventDouble:
      return 'double press';
    case kInEventOnEdge:
      return 'on edge';
    case kInEventOffEdge:
      return 'off edge';
    case kInEventRfAny:
      return 'RF any';
    case kInEventRfOn:
      return 'RF on';
    case kInEventRfOff:
      return 'RF off';
    case kInEventChange:
      return 'any change (two-way switch)';
    case kInEventTest:
      return 'test';
    default:
      if (isRuleEvent(event)) return 'rule ${event - kInEventRule0 + 1}';
      return 'event 0x${event.toRadixString(16)}';
  }
}

/// Actions of a mapping (2.5) and of a rule (2.6; 0 = NOTIFY only there).
const int kInActionNone = 0;
const int kInActionSceneRecall = 1;
const int kInActionOnOffOn = 2;
const int kInActionOnOffOff = 3;
const int kInActionOnOffToggle = 4;

/// 1.8.0 (I-93.2): the room actions - ROOM SET / ROOM TOGGLE to the room group, the target a V3 param word in the
/// 'scene' field; DOOR = ROOM SET 0xAC10 to the KTH with the entrance light (0 = none).
const int kInActionRoomOn = 5;
const int kInActionRoomOff = 6;
const int kInActionRoomToggle = 7;
const int kInActionRoomDoor = 8;

/// True for actions 5..8 (firmware 0.4.0).
bool isRoomAction(int action) => action >= kInActionRoomOn && action <= kInActionRoomDoor;

/// I-93.2: a target ROOM_ON / ROOM_OFF / ROOM_TOGGLE accepts - a lamp 0x00nn, a fan 0x51nn or a dimmer 0x61nn,
/// number 1..255 (exactly what TRF02-ESP-IO 0.4.0 takes: input_config.c in_device_param_ok).
bool isRoomDeviceParam(int param) {
  final type = (param >> 8) & 0xFF;
  final number = param & 0xFF;
  if (param < 0 || param > 0xFFFF || number == 0) return false;
  return type == kDevSwitch || type == kDevFan || type == kDevDimmer;
}

/// The V3 param word of device [type] number [number] (lamp 0x00nn, fan 0x51nn, dimmer 0x61nn).
int roomParamOf(int type, int number) => ((type & 0xFF) << 8) | (number & 0xFF);

String inputActionName(int action, {bool rule = false}) {
  switch (action) {
    case kInActionNone:
      return rule ? 'notify only' : 'none';
    case kInActionSceneRecall:
      return 'recall scene';
    case kInActionOnOffOn:
      return 'switch on';
    case kInActionOnOffOff:
      return 'switch off';
    case kInActionOnOffToggle:
      return 'toggle';
    case kInActionRoomOn:
      return 'room: switch on';
    case kInActionRoomOff:
      return 'room: switch off';
    case kInActionRoomToggle:
      return 'room: toggle';
    case kInActionRoomDoor:
      return 'door opened (tell the KTH)';
    default:
      return 'action $action';
  }
}

/// Channel types, switch types, sensor types and scale modes (2.3).
const int kInTypeDisabled = 0;
const int kInTypeDigital = 1;
const int kInTypeAnalog = 2;

const int kInSwitchMomentary = 0;
const int kInSwitchLatching = 1;

const int kInSensorGeneric = 0;
const int kInSensorDoor = 1;
const int kInSensorTemperature = 2;
const int kInSensorPir = 3;
const int kInSensorLight = 4;
const int kInSensorVoltage = 5;
const int kInSensorCurrent = 6;

const int kInScaleLinear = 0;
const int kInScaleNtc = 1;

/// Channel flags (2.3).
const int kInFlagInvert = 0x01;
const int kInFlagPullup = 0x02;
const int kInFlagNotify = 0x04;
const int kInFlagSensorPub = 0x08;

/// Mapping flags (2.5) and rule flags (2.6).
const int kInMapFlagAck = 0x01;
const int kInMapFlagOpt = 0x02;
const int kInRuleFlagNotify = 0x04;

/// Rule conditions (2.6).
const int kInCondNone = 0;
const int kInCondAbove = 1;
const int kInCondBelow = 2;
const int kInCondBetween = 3;
const int kInCondOutside = 4;
const int kInCondEqual = 5;
const int kInCondChanged = 6;
const int kInCondBelowFor = 7;

String inputConditionName(int condition) {
  const names = ['none', 'above', 'below', 'between', 'outside', 'equal', 'changed by', 'below for'];
  return condition >= 0 && condition < names.length ? names[condition] : 'condition $condition';
}

String inputSensorTypeName(int type) {
  const names = ['generic', 'door contact', 'temperature', 'motion (PIR)', 'light', 'voltage', 'current'];
  return type >= 0 && type < names.length ? names[type] : 'type $type';
}

String inputChannelTypeName(int type) {
  const names = ['disabled', 'digital', 'analog'];
  return type >= 0 && type < names.length ? names[type] : 'type $type';
}

/// STATE_STATUS flags.
const int kInStateValid = 0x01;
const int kInStateActive = 0x02;
const int kInStateLinkDown = 0x04;

// =============================================================================================
// Byte helpers
// =============================================================================================

int _u16(List<int> b, int o) => (b[o] & 0xFF) | ((b[o + 1] & 0xFF) << 8);

int _u32(List<int> b, int o) =>
    ((b[o] & 0xFF) | ((b[o + 1] & 0xFF) << 8) | ((b[o + 2] & 0xFF) << 16) | ((b[o + 3] & 0xFF) << 24)) & 0xFFFFFFFF;

double _f32(List<int> b, int o) {
  final data = ByteData(4);
  for (var i = 0; i < 4; i++) {
    data.setUint8(i, b[o + i] & 0xFF);
  }
  return data.getFloat32(0, Endian.little);
}

List<int> _le16(int v) => [v & 0xFF, (v >> 8) & 0xFF];

List<int> _le32(int v) => [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];

/// The IEEE float32 bytes of [v] (little endian). Exposed for the tests and fakes.
List<int> float32Bytes(double v) {
  final data = ByteData(4)..setFloat32(0, v, Endian.little);
  return [for (var i = 0; i < 4; i++) data.getUint8(i)];
}

/// [v] rounded to the nearest float32 (what the node stores).
double toFloat32(double v) => _f32(float32Bytes(v), 0);

/// A text field: [maxBytes] bytes of [text] (UTF-8, cut at a character boundary), NUL padded.
List<int> _textField(String text, int maxBytes, {bool ascii = false}) {
  final out = <int>[];
  for (final rune in text.runes) {
    final char = ascii ? [rune < 0x20 || rune > 0x7E ? 0x3F : rune] : utf8.encode(String.fromCharCode(rune));
    if (out.length + char.length > maxBytes) break;
    out.addAll(char);
  }
  while (out.length < maxBytes) {
    out.add(0);
  }
  return out;
}

/// The text of a NUL-padded field (up to the first NUL; malformed UTF-8 shown as U+FFFD).
String _textOf(List<int> b, int o, int length) {
  var end = o;
  while (end < o + length && b[end] != 0) {
    end++;
  }
  return utf8.decode(b.sublist(o, end), allowMalformed: true);
}

/// How many bytes [text] takes in a field of [maxBytes] (the editor's counter).
int inputTextBytes(String text) => utf8.encode(text).length;

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if ((a[i] & 0xFF) != (b[i] & 0xFF)) return false;
  }
  return true;
}

/// One problem found by a record's validate(): the field and what is wrong.
class InputFieldProblem {
  const InputFieldProblem(this.field, this.message);
  final String field;
  final String message;

  @override
  String toString() => '$field: $message';
}

// =============================================================================================
// Channel configuration record (2.3, 48 bytes)
// =============================================================================================

/// Bytes of a channel configuration record.
const int kInputConfigBytes = 48;

/// Field ranges of 2.3 (the editor shows them, [InputChannelConfig.validate] checks them).
const int kInDebounceMin = 10, kInDebounceMax = 500;
const int kInLongPressMin = 300, kInLongPressMax = 10000;
const int kInDoublePressMin = 100, kInDoublePressMax = 1000;
const int kInSampleMin = 100, kInSampleMax = 60000;
const int kInFilterMin = 1, kInFilterMax = 16;
const int kInUnitBytes = 8;
const int kInNameBytes = 12;

/// The configuration of one channel (0..11).
class InputChannelConfig {
  InputChannelConfig({
    this.type = kInTypeDisabled,
    this.flags = 0,
    this.switchType = kInSwitchMomentary,
    this.sensorType = kInSensorGeneric,
    this.debounceMs = 50,
    this.longPressMs = 1000,
    this.doublePressMs = 400,
    this.sampleIntervalMs = 1000,
    this.filterLength = 4,
    this.scaleMode = kInScaleLinear,
    this.scaleA = 1.0,
    this.scaleB = 0.0,
    this.reportDelta = 0.0,
    this.publishPeriodS = 30,
    this.unit = '',
    this.name = '',
  });

  int type;
  int flags;
  int switchType;
  int sensorType;
  int debounceMs;
  int longPressMs;
  int doublePressMs;
  int sampleIntervalMs;
  int filterLength;
  int scaleMode;

  /// Linear: gain; NTC: R25 in ohm.
  double scaleA;

  /// Linear: offset; NTC: beta.
  double scaleB;

  /// Sensor Status when the value moved by at least this; 0 = off.
  double reportDelta;

  /// Periodic Sensor Status in seconds; 0 = only on change.
  int publishPeriodS;

  /// ASCII, at most 8 bytes.
  String unit;

  /// UTF-8, at most 12 bytes.
  String name;

  bool get isDisabled => type == kInTypeDisabled;
  bool get isDigital => type == kInTypeDigital;
  bool get isAnalog => type == kInTypeAnalog;

  /// An analog channel with sensor type door or PIR: acquired as digital, value 0 / 1.
  bool get isBinarySensor => isAnalog && (sensorType == kInSensorDoor || sensorType == kInSensorPir);

  /// A channel that delivers 0 / 1 (digital, or a binary sensor).
  bool get isBinary => isDigital || isBinarySensor;

  bool get isMomentary => isDigital && switchType == kInSwitchMomentary;

  bool hasFlag(int flag) => (flags & flag) != 0;

  /// The factory default of channel [index] (2.3, FR-IN-03). 1.6.0 [adio]: the factory set-up of firmware 0.2.0
  /// (C-IO.2) - Input 1..8 all digital momentary (0.1.0 had Input 1..4 analog), their analog fields those of an
  /// analog input (gain 3.3/4095, unit "V", delta 0.05: switched to analog it shows volts at once); ESP A1..A4
  /// unchanged.
  factory InputChannelConfig.factoryDefault(int index, {bool adio = false}) {
    if (isHoltekChannel(index) && adio) {
      return InputChannelConfig(
        type: kInTypeDigital,
        flags: kInFlagNotify | kInFlagSensorPub,
        switchType: kInSwitchMomentary,
        debounceMs: 50,
        longPressMs: 1000,
        doublePressMs: 400,
        sampleIntervalMs: 1000,
        filterLength: 4,
        scaleMode: kInScaleLinear,
        scaleA: 3.3 / 4095,
        scaleB: 0,
        reportDelta: 0.05,
        publishPeriodS: 30,
        unit: 'V',
        name: inputSourceName(index),
      );
    }
    if (isHoltekChannel(index) && index < 4) {
      return InputChannelConfig(
        type: kInTypeAnalog,
        flags: kInFlagNotify | kInFlagSensorPub,
        sensorType: kInSensorGeneric,
        scaleMode: kInScaleLinear,
        scaleA: 3.3 / 4095,
        scaleB: 0,
        reportDelta: 0.05,
        publishPeriodS: 30,
        sampleIntervalMs: 1000,
        filterLength: 4,
        unit: 'V',
        name: inputSourceName(index),
      );
    }
    if (isHoltekChannel(index)) {
      return InputChannelConfig(
        type: kInTypeDigital,
        flags: kInFlagNotify | kInFlagSensorPub,
        switchType: kInSwitchMomentary,
        debounceMs: 50,
        longPressMs: 1000,
        doublePressMs: 400,
        unit: '',
        name: inputSourceName(index),
      );
    }
    // ESP A1..A4: disabled, analog generic in volts from millivolts once enabled
    return InputChannelConfig(
      type: kInTypeDisabled,
      flags: kInFlagNotify | kInFlagSensorPub,
      sensorType: kInSensorGeneric,
      scaleA: 0.001,
      scaleB: 0,
      reportDelta: 0.05,
      unit: 'V',
      name: inputSourceName(index),
    );
  }

  /// The 48 record bytes.
  List<int> toBytes() => [
        type & 0xFF,
        flags & 0xFF,
        switchType & 0xFF,
        sensorType & 0xFF,
        ..._le16(debounceMs),
        ..._le16(longPressMs),
        ..._le16(doublePressMs),
        ..._le16(sampleIntervalMs),
        filterLength & 0xFF,
        scaleMode & 0xFF,
        ...float32Bytes(scaleA),
        ...float32Bytes(scaleB),
        ...float32Bytes(reportDelta),
        ..._le16(publishPeriodS),
        ..._textField(unit, kInUnitBytes, ascii: true),
        ..._textField(name, kInNameBytes),
      ];

  /// Decodes 48 bytes at [offset] of [b]; null when fewer bytes are there.
  static InputChannelConfig? fromBytes(List<int> b, [int offset = 0]) {
    if (b.length < offset + kInputConfigBytes) return null;
    final o = offset;
    return InputChannelConfig(
      type: b[o] & 0xFF,
      flags: b[o + 1] & 0xFF,
      switchType: b[o + 2] & 0xFF,
      sensorType: b[o + 3] & 0xFF,
      debounceMs: _u16(b, o + 4),
      longPressMs: _u16(b, o + 6),
      doublePressMs: _u16(b, o + 8),
      sampleIntervalMs: _u16(b, o + 10),
      filterLength: b[o + 12] & 0xFF,
      scaleMode: b[o + 13] & 0xFF,
      scaleA: _f32(b, o + 14),
      scaleB: _f32(b, o + 18),
      reportDelta: _f32(b, o + 22),
      publishPeriodS: _u16(b, o + 26),
      unit: _textOf(b, o + 28, kInUnitBytes),
      name: _textOf(b, o + 36, kInNameBytes),
    );
  }

  InputChannelConfig copy() => fromBytes(toBytes())!;

  /// 1.6.0 (C-IO.3): the acquisition class - 0 none (disabled), 1 a digital pin (digital, and the door / PIR binary
  /// sensors), 2 analog samples. Firmware 0.2.0 clears a channel's 4 rules when a CFG_SET changes it.
  int get acquisitionClass => isDisabled ? 0 : (isDigital || isBinarySensor ? 1 : 2);

  /// Problems with this record for channel [index]; empty = valid (2.3 ranges).
  List<InputFieldProblem> validate(int index) {
    final p = <InputFieldProblem>[];
    void range(String field, int v, int min, int max) {
      if (v < min || v > max) p.add(InputFieldProblem(field, 'must be $min..$max'));
    }

    if (index < 0 || index >= kInputChannels) p.add(const InputFieldProblem('channel', 'must be 0..11'));
    range('type', type, 0, 2);
    if ((flags & ~0x0F) != 0) p.add(const InputFieldProblem('flags', 'only bits 0..3 are defined'));
    range('switch type', switchType, 0, 1);
    range('sensor type', sensorType, 0, 6);
    range('debounce', debounceMs, kInDebounceMin, kInDebounceMax);
    range('long press', longPressMs, kInLongPressMin, kInLongPressMax);
    range('double press', doublePressMs, kInDoublePressMin, kInDoublePressMax);
    range('sample interval', sampleIntervalMs, kInSampleMin, kInSampleMax);
    range('filter length', filterLength, kInFilterMin, kInFilterMax);
    range('scale mode', scaleMode, 0, 1);
    range('publish period', publishPeriodS, 0, 0xFFFF);
    for (final (field, v) in [('scale a', scaleA), ('scale b', scaleB), ('report delta', reportDelta)]) {
      if (!v.isFinite) p.add(InputFieldProblem(field, 'must be a number'));
    }
    if (reportDelta < 0) p.add(const InputFieldProblem('report delta', 'must be 0 or more'));
    if (scaleMode == kInScaleNtc) {
      if (!(scaleA > 0)) p.add(const InputFieldProblem('R25', 'must be more than 0 ohm'));
      if (!(scaleB > 0)) p.add(const InputFieldProblem('beta', 'must be more than 0'));
    }
    if (unit.runes.any((r) => r < 0x20 || r > 0x7E)) p.add(const InputFieldProblem('unit', 'ASCII characters only'));
    if (unit.length > kInUnitBytes) p.add(const InputFieldProblem('unit', 'at most 8 characters'));
    if (inputTextBytes(name) > kInNameBytes) p.add(const InputFieldProblem('name', 'at most 12 bytes'));
    return p;
  }

  @override
  bool operator ==(Object other) => other is InputChannelConfig && _sameBytes(other.toBytes(), toBytes());

  @override
  int get hashCode => Object.hashAll(toBytes());

  @override
  String toString() => 'InputChannelConfig(${inputChannelTypeName(type)}'
      '${isAnalog ? ' ${inputSensorTypeName(sensorType)}' : ''} "$name" $unit)';
}

// =============================================================================================
// Mapping record (2.5, 12 bytes)
// =============================================================================================

const int kInputMappingBytes = 12;

/// The default number of extra transmissions of an unacknowledged message.
const int kInDefaultRepeat = 2;
const int kInRepeatMax = 5;

/// One mapping slot of a source: event -> action.
class InputMapping {
  InputMapping({
    this.event = kInEventNone,
    this.action = kInActionNone,
    this.sceneNumber = 0,
    this.dst = 0,
    this.transitionTime = 0,
    this.delay = 0,
    this.flags = 0,
    this.repeat = kInDefaultRepeat,
    this.reserved = 0,
  });

  /// An empty slot (event 0 = delete).
  factory InputMapping.empty() => InputMapping(repeat: 0);

  int event;
  int action;
  int sceneNumber;

  /// Group or unicast; 0 = the client model's publication address.
  int dst;

  /// Generic Default Transition Time format.
  int transitionTime;

  /// 5 ms steps.
  int delay;

  /// [kInMapFlagAck] | [kInMapFlagOpt].
  int flags;

  /// Extra transmissions of an unacknowledged message, 0..5.
  int repeat;

  /// Offset 10..11, 0 (kept as read).
  int reserved;

  bool get isEmpty => event == kInEventNone;
  bool get acknowledged => (flags & kInMapFlagAck) != 0;
  bool get withTransition => (flags & kInMapFlagOpt) != 0;

  List<int> toBytes() => [
        event & 0xFF,
        action & 0xFF,
        ..._le16(sceneNumber),
        ..._le16(dst),
        transitionTime & 0xFF,
        delay & 0xFF,
        flags & 0xFF,
        repeat & 0xFF,
        ..._le16(reserved),
      ];

  static InputMapping? fromBytes(List<int> b, [int offset = 0]) {
    if (b.length < offset + kInputMappingBytes) return null;
    final o = offset;
    return InputMapping(
      event: b[o] & 0xFF,
      action: b[o + 1] & 0xFF,
      sceneNumber: _u16(b, o + 2),
      dst: _u16(b, o + 4),
      transitionTime: b[o + 6] & 0xFF,
      delay: b[o + 7] & 0xFF,
      flags: b[o + 8] & 0xFF,
      repeat: b[o + 9] & 0xFF,
      reserved: _u16(b, o + 10),
    );
  }

  InputMapping copy() => fromBytes(toBytes())!;

  /// Problems with this mapping (an empty slot is always valid). 1.8.0 [room]: the node runs firmware 0.4.0 or later
  /// ([isRoomFirmware]) - event 9 and the room actions 5..8 are allowed; an older one refuses them (BAD_PARAM).
  List<InputFieldProblem> validate({bool room = false}) {
    if (isEmpty) return const [];
    final p = <InputFieldProblem>[];
    if (!((event >= kInEventShort && event <= kInEventRfOff) || (room && event == kInEventChange))) {
      p.add(const InputFieldProblem('event', 'not an event a mapping can use'));
    }
    p.addAll(_validateAction(action, sceneNumber, dst, transitionTime, flags, repeat, rule: false, room: room));
    return p;
  }

  @override
  bool operator ==(Object other) => other is InputMapping && _sameBytes(other.toBytes(), toBytes());

  @override
  int get hashCode => Object.hashAll(toBytes());

  @override
  String toString() => isEmpty
      ? 'InputMapping(empty)'
      : 'InputMapping(${inputEventName(event)} -> ${inputActionName(action)}'
          '${action == kInActionSceneRecall ? ' $sceneNumber' : ''} dst 0x${dst.toRadixString(16)})';
}

/// Shared checks of an action (mapping and rule).
List<InputFieldProblem> _validateAction(int action, int scene, int dst, int transition, int flags, int repeat,
    {required bool rule, bool room = false}) {
  final p = <InputFieldProblem>[];
  if (room) {
    if (action < 0 || action > kInActionRoomDoor) p.add(const InputFieldProblem('action', 'must be 0..8'));
  } else if (action < 0 || action > kInActionOnOffToggle) {
    p.add(const InputFieldProblem('action', 'must be 0..4'));
  }
  if (action == kInActionSceneRecall && (scene < 1 || scene > 0xFFFF)) {
    p.add(const InputFieldProblem('scene', 'pick a scene (number 1..65535)'));
  }
  // 1.8.0 (I-93.2): ROOM_ON / OFF / TOGGLE need a lamp, fan or dimmer; the door takes any light (0 = none)
  if (room && action >= kInActionRoomOn && action <= kInActionRoomToggle && !isRoomDeviceParam(scene)) {
    p.add(const InputFieldProblem('device', 'pick a lamp, fan or dimmer of the room'));
  }
  if (dst >= 0x8000 && dst < 0xC000) p.add(const InputFieldProblem('destination', 'virtual addresses are not supported'));
  if (dst < 0 || dst > 0xFFFF) p.add(const InputFieldProblem('destination', 'must be a 16-bit address'));
  if ((transition & 0x3F) == 0x3F) p.add(const InputFieldProblem('transition', 'steps 0x3F (unknown) is not allowed'));
  final allowed = rule ? 0x07 : 0x03;
  if ((flags & ~allowed) != 0) p.add(InputFieldProblem('flags', 'only bits 0..${rule ? 2 : 1} are defined'));
  if (repeat < 0 || repeat > kInRepeatMax) p.add(const InputFieldProblem('repeat', 'must be 0..5'));
  return p;
}

/// The events a mapping of source [index] may use with the channel configuration [config] (null for RF
/// sources): momentary digital SHORT / LONG / DOUBLE / ON / OFF; latching digital and binary sensors
/// ON / OFF edges; RF keys RF_ANY / RF_ON / RF_OFF; other analog channels none (they act through rules).
/// 1.8.0 [room] (firmware 0.4.0): latching digital and binary sensors also "any change" (event 9, I-93.2).
List<int> mappingEventsFor(int index, InputChannelConfig? config, {bool room = false}) {
  if (isRfSource(index)) return const [kInEventRfOn, kInEventRfOff, kInEventRfAny];
  final c = config;
  if (c == null || c.isDisabled) return const [];
  if (c.isMomentary) return const [kInEventShort, kInEventLong, kInEventDouble, kInEventOnEdge, kInEventOffEdge];
  if (c.isBinary) {
    return room ? const [kInEventOnEdge, kInEventOffEdge, kInEventChange] : const [kInEventOnEdge, kInEventOffEdge];
  }
  return const [];
}

/// 1.8.0: the actions a mapping of [event] may use - SCENE_RECALL .. TOGGLE, and on firmware 0.4.0 ([room]) the room
/// actions; the door (8) only on the ON edge, the "door opened" edge (I-93.2: never on a closing edge).
List<int> mappingActionsFor(int event, {bool room = false}) => [
      for (var a = kInActionSceneRecall; a <= kInActionOnOffToggle; a++) a,
      if (room) ...[kInActionRoomOn, kInActionRoomOff, kInActionRoomToggle],
      if (room && event == kInEventOnEdge) kInActionRoomDoor,
    ];

/// 1.8.0: the actions a rule may use (0 = NOTIFY only); on firmware 0.4.0 also ROOM_ON / ROOM_OFF / ROOM_TOGGLE.
List<int> ruleActionsFor({bool room = false}) => [
      for (var a = kInActionNone; a <= kInActionOnOffToggle; a++) a,
      if (room) ...[kInActionRoomOn, kInActionRoomOff, kInActionRoomToggle],
    ];

// =============================================================================================
// Rule record (2.6, 24 bytes)
// =============================================================================================

const int kInputRuleBytes = 24;

/// One threshold rule of an analog channel.
class InputRule {
  InputRule({
    this.condition = kInCondNone,
    this.action = kInActionNone,
    this.t1 = 0,
    this.t2 = 0,
    this.hysteresis = 0,
    this.holdoffS = 0,
    this.sceneNumber = 0,
    this.dst = 0,
    this.transitionTime = 0,
    this.delay = 0,
    this.flags = 0,
    this.repeat = kInDefaultRepeat,
  });

  /// An empty rule (condition 0 = delete).
  factory InputRule.empty() => InputRule(repeat: 0);

  int condition;
  int action;
  double t1;

  /// Upper limit (BETWEEN / OUTSIDE) or seconds (BELOW_FOR).
  double t2;
  double hysteresis;
  int holdoffS;
  int sceneNumber;
  int dst;
  int transitionTime;
  int delay;

  /// [kInMapFlagAck] | [kInMapFlagOpt] | [kInRuleFlagNotify].
  int flags;
  int repeat;

  bool get isEmpty => condition == kInCondNone;

  /// True when t2 means something for the condition.
  bool get usesT2 => condition == kInCondBetween || condition == kInCondOutside || condition == kInCondBelowFor;

  List<int> toBytes() => [
        condition & 0xFF,
        action & 0xFF,
        ...float32Bytes(t1),
        ...float32Bytes(t2),
        ...float32Bytes(hysteresis),
        ..._le16(holdoffS),
        ..._le16(sceneNumber),
        ..._le16(dst),
        transitionTime & 0xFF,
        delay & 0xFF,
        flags & 0xFF,
        repeat & 0xFF,
      ];

  static InputRule? fromBytes(List<int> b, [int offset = 0]) {
    if (b.length < offset + kInputRuleBytes) return null;
    final o = offset;
    return InputRule(
      condition: b[o] & 0xFF,
      action: b[o + 1] & 0xFF,
      t1: _f32(b, o + 2),
      t2: _f32(b, o + 6),
      hysteresis: _f32(b, o + 10),
      holdoffS: _u16(b, o + 14),
      sceneNumber: _u16(b, o + 16),
      dst: _u16(b, o + 18),
      transitionTime: b[o + 20] & 0xFF,
      delay: b[o + 21] & 0xFF,
      flags: b[o + 22] & 0xFF,
      repeat: b[o + 23] & 0xFF,
    );
  }

  InputRule copy() => fromBytes(toBytes())!;

  /// 1.8.0 [room]: as [InputMapping.validate].
  List<InputFieldProblem> validate({bool room = false}) {
    if (isEmpty) return const [];
    final p = <InputFieldProblem>[];
    if (condition < 0 || condition > kInCondBelowFor) p.add(const InputFieldProblem('condition', 'must be 0..7'));
    for (final (field, v) in [('threshold', t1), ('second value', t2), ('hysteresis', hysteresis)]) {
      if (!v.isFinite) p.add(InputFieldProblem(field, 'must be a number'));
    }
    if (hysteresis < 0) p.add(const InputFieldProblem('hysteresis', 'must be 0 or more'));
    if ((condition == kInCondBetween || condition == kInCondOutside) && !(t2 > t1)) {
      p.add(const InputFieldProblem('upper limit', 'must be above the lower limit'));
    }
    if (condition == kInCondOutside && !(t1 + hysteresis <= t2 - hysteresis)) {
      p.add(const InputFieldProblem('hysteresis', 'too large for the window (t1 + h must be <= t2 - h)'));
    }
    if (condition == kInCondBelowFor && !(t2 > 0)) p.add(const InputFieldProblem('seconds', 'must be more than 0'));
    if (condition == kInCondChanged && !(t1 > 0)) p.add(const InputFieldProblem('change', 'must be more than 0'));
    if (holdoffS < 0 || holdoffS > 0xFFFF) p.add(const InputFieldProblem('hold-off', 'must be 0..65535 s'));
    p.addAll(_validateAction(action, sceneNumber, dst, transitionTime, flags, repeat, rule: true, room: room));
    return p;
  }

  @override
  bool operator ==(Object other) => other is InputRule && _sameBytes(other.toBytes(), toBytes());

  @override
  int get hashCode => Object.hashAll(toBytes());

  @override
  String toString() => isEmpty
      ? 'InputRule(empty)'
      : 'InputRule(${inputConditionName(condition)} $t1${usesT2 ? '/$t2' : ''} -> ${inputActionName(action, rule: true)})';
}

// =============================================================================================
// Requests (parameters only; the opcode goes separately to sendVendorModelMessage)
// =============================================================================================

List<int> inCfgGetParams(int ch) => [ch & 0xFF];
List<int> inCfgSetParams(int ch, InputChannelConfig cfg) => [ch & 0xFF, ...cfg.toBytes()];
List<int> inMapGetParams(int src, int slot) => [src & 0xFF, slot & 0xFF];
List<int> inMapSetParams(int src, int slot, InputMapping map) => [src & 0xFF, slot & 0xFF, ...map.toBytes()];
List<int> inRuleGetParams(int ch, int rule) => [ch & 0xFF, rule & 0xFF];
List<int> inRuleSetParams(int ch, int rule, InputRule r) => [ch & 0xFF, rule & 0xFF, ...r.toBytes()];

/// STATE_GET: [count] 0 = every channel from [first].
List<int> inStateGetParams(int first, int count) => [first & 0xFF, count & 0xFF];

/// LOG_GET: [start] 0 = the newest entry; at most 5 per page.
List<int> inLogGetParams(int start, int count) => [start & 0xFF, count.clamp(0, kInputLogPageMax)];
List<int> inTestParams(int src, int event) => [src & 0xFF, event & 0xFF];
const List<int> inCfgClearParams = kInputClearMagic;

/// 1.6.0 (C-IO.4): the app's Identify time - the status LED D1 blinks at 2 Hz for this long.
const int kInIdentifySeconds = 10;
const int kInIdentifyMaxSeconds = 255;

/// IDENTIFY: [seconds] 0 = stop, 1..255. Out of range throws a RangeError (refused, never clamped: nothing is sent).
List<int> inIdentifyParams(int seconds) => [RangeError.checkValueInInterval(seconds, 0, kInIdentifyMaxSeconds, 'seconds')];

// =============================================================================================
// Answers
// =============================================================================================

/// CFG_STATUS: status(1) ch(1) cfg(48).
class InputCfgStatus {
  const InputCfgStatus(this.status, this.channel, this.config);
  final int status;
  final int channel;
  final InputChannelConfig config;

  bool get ok => status == kInStatusOk;

  static InputCfgStatus? decode(List<int> p) {
    if (p.length != 2 + kInputConfigBytes) return null;
    return InputCfgStatus(p[0] & 0xFF, p[1] & 0xFF, InputChannelConfig.fromBytes(p, 2)!);
  }

  List<int> toBytes() => [status & 0xFF, channel & 0xFF, ...config.toBytes()];
}

/// MAP_STATUS: status(1) src(1) slot(1) map(12).
class InputMapStatus {
  const InputMapStatus(this.status, this.source, this.slot, this.mapping);
  final int status;
  final int source;
  final int slot;
  final InputMapping mapping;

  bool get ok => status == kInStatusOk;

  static InputMapStatus? decode(List<int> p) {
    if (p.length != 3 + kInputMappingBytes) return null;
    return InputMapStatus(p[0] & 0xFF, p[1] & 0xFF, p[2] & 0xFF, InputMapping.fromBytes(p, 3)!);
  }

  List<int> toBytes() => [status & 0xFF, source & 0xFF, slot & 0xFF, ...mapping.toBytes()];
}

/// RULE_STATUS: status(1) ch(1) rule(1) rule(24).
class InputRuleStatus {
  const InputRuleStatus(this.status, this.channel, this.index, this.rule);
  final int status;
  final int channel;
  final int index;
  final InputRule rule;

  bool get ok => status == kInStatusOk;

  static InputRuleStatus? decode(List<int> p) {
    if (p.length != 3 + kInputRuleBytes) return null;
    return InputRuleStatus(p[0] & 0xFF, p[1] & 0xFF, p[2] & 0xFF, InputRule.fromBytes(p, 3)!);
  }

  List<int> toBytes() => [status & 0xFF, channel & 0xFF, index & 0xFF, ...rule.toBytes()];
}

/// The live state of one channel in STATE_STATUS: flags(1) value(float32).
class InputChannelState {
  const InputChannelState(this.flags, this.value);
  final int flags;
  final double value;

  bool get valid => (flags & kInStateValid) != 0;
  bool get active => (flags & kInStateActive) != 0;
  bool get linkDown => (flags & kInStateLinkDown) != 0;

  List<int> toBytes() => [flags & 0xFF, ...float32Bytes(value)];

  @override
  bool operator ==(Object other) =>
      other is InputChannelState && other.flags == flags && _sameBytes(float32Bytes(other.value), float32Bytes(value));

  @override
  int get hashCode => Object.hash(flags, Object.hashAll(float32Bytes(value)));

  @override
  String toString() => 'state(${valid ? value : '-'}${active ? ' active' : ''}${linkDown ? ' link down' : ''})';
}

/// STATE_STATUS: first(1) count(1) then count x {flags(1) value(float32)}.
class InputStateStatus {
  const InputStateStatus(this.first, this.states);
  final int first;
  final List<InputChannelState> states;

  int get count => states.length;

  /// The state of channel (or source) [index], or null when this answer does not cover it.
  InputChannelState? stateOf(int index) {
    final i = index - first;
    return (i >= 0 && i < states.length) ? states[i] : null;
  }

  static InputStateStatus? decode(List<int> p) {
    if (p.length < 2) return null;
    final count = p[1] & 0xFF;
    if (p.length != 2 + 5 * count) return null;
    return InputStateStatus(p[0] & 0xFF, List.unmodifiable([
      for (var i = 0; i < count; i++) InputChannelState(p[2 + 5 * i] & 0xFF, _f32(p, 3 + 5 * i)),
    ]));
  }

  List<int> toBytes() => [first & 0xFF, states.length & 0xFF, for (final s in states) ...s.toBytes()];
}

/// EVENT_NOTIFY: src(1) event(1) seq(2) action(1) result(1) scene(2).
class InputEventNotify {
  const InputEventNotify({
    required this.source,
    required this.event,
    required this.seq,
    required this.action,
    required this.result,
    required this.scene,
  });
  final int source;
  final int event;

  /// Counts every event since the node started (mod 65536): a gap = lost notifications.
  final int seq;
  final int action;
  final int result;
  final int scene;

  static const int bytes = 8;

  static InputEventNotify? decode(List<int> p) {
    if (p.length != bytes) return null;
    return InputEventNotify(
      source: p[0] & 0xFF,
      event: p[1] & 0xFF,
      seq: _u16(p, 2),
      action: p[4] & 0xFF,
      result: p[5] & 0xFF,
      scene: _u16(p, 6),
    );
  }

  List<int> toBytes() =>
      [source & 0xFF, event & 0xFF, ..._le16(seq), action & 0xFF, result & 0xFF, ..._le16(scene)];

  @override
  String toString() => 'EVENT ${inputSourceName(source)} ${inputEventName(event)} #$seq '
      '${inputActionName(action)} ${inputResultText(result)}${scene != 0 ? ' scene $scene' : ''}';
}

/// Notifications lost between seq [last] and the received seq [now] (16-bit wrap); 0 when none.
int lostNotifications(int last, int now) {
  final gap = (now - last) & 0xFFFF;
  return gap == 0 ? 0 : gap - 1;
}

/// One LOG_STATUS entry: age_s(4) src(1) event(1) action(1) result(1) scene(2).
class InputLogEntry {
  const InputLogEntry({
    required this.ageS,
    required this.source,
    required this.event,
    required this.action,
    required this.result,
    required this.scene,
  });

  /// Seconds since the event when the log was read.
  final int ageS;
  final int source;
  final int event;
  final int action;
  final int result;
  final int scene;

  static const int bytes = 10;

  List<int> toBytes() =>
      [..._le32(ageS), source & 0xFF, event & 0xFF, action & 0xFF, result & 0xFF, ..._le16(scene)];

  /// The node's uptime when the event happened, given the uptime of the LOG_STATUS.
  int uptimeAt(int uptimeNowS) => uptimeNowS - ageS;

  @override
  bool operator ==(Object other) =>
      other is InputLogEntry &&
      other.ageS == ageS &&
      other.source == source &&
      other.event == event &&
      other.action == action &&
      other.result == result &&
      other.scene == scene;

  @override
  int get hashCode => Object.hash(ageS, source, event, action, result, scene);
}

/// LOG_STATUS: total(1) start(1) count(1) uptime_now_s(4) then count x entry(10). Index 0 = newest.
class InputLogStatus {
  const InputLogStatus(this.total, this.start, this.uptimeNowS, this.entries);

  /// Entries the node holds (<= 50).
  final int total;

  /// Index of the first entry of this page (0 = the newest).
  final int start;
  final int uptimeNowS;
  final List<InputLogEntry> entries;

  static InputLogStatus? decode(List<int> p) {
    if (p.length < 7) return null;
    final count = p[2] & 0xFF;
    if (p.length != 7 + InputLogEntry.bytes * count) return null;
    final entries = <InputLogEntry>[];
    for (var i = 0; i < count; i++) {
      final o = 7 + InputLogEntry.bytes * i;
      entries.add(InputLogEntry(
        ageS: _u32(p, o),
        source: p[o + 4] & 0xFF,
        event: p[o + 5] & 0xFF,
        action: p[o + 6] & 0xFF,
        result: p[o + 7] & 0xFF,
        scene: _u16(p, o + 8),
      ));
    }
    return InputLogStatus(p[0] & 0xFF, p[1] & 0xFF, _u32(p, 3), List.unmodifiable(entries));
  }

  List<int> toBytes() => [
        total & 0xFF,
        start & 0xFF,
        entries.length & 0xFF,
        ..._le32(uptimeNowS),
        for (final e in entries) ...e.toBytes(),
      ];
}

/// DIAG_STATUS (32 bytes): fw(3) proto(1) uptime_s(4) events(4) actions(4) send_errors(2) last_src(1)
/// last_event(1) last_result(1) link(1) holtek_fw(3) link_frames(4) link_errors(2) radio(1).
class InputDiagStatus {
  const InputDiagStatus({
    required this.firmware,
    required this.protocol,
    required this.uptimeS,
    required this.events,
    required this.actions,
    required this.sendErrors,
    required this.lastSource,
    required this.lastEvent,
    required this.lastResult,
    required this.link,
    required this.holtekFirmware,
    required this.linkFrames,
    required this.linkErrors,
    required this.radio,
  });

  final List<int> firmware;
  final int protocol;
  final int uptimeS;
  final int events;
  final int actions;
  final int sendErrors;
  final int lastSource;
  final int lastEvent;
  final int lastResult;

  /// Holtek link state: 1 = up, 0 = down (2.8).
  final int link;
  final List<int> holtekFirmware;
  final int linkFrames;
  final int linkErrors;

  /// The radio byte of the Holtek's last 0xA0 link status frame (2.8): 0 = OK, any other value = an RX-TX
  /// radio fault code. NOT a flag byte. 1.6.0 (C-IO.6): 0xFE = the Holtek has no radio built in (an AD IO Module).
  final int radio;

  static const int bytes = 32;

  String get firmwareVersion => firmware.join('.');
  String get holtekVersion => holtekFirmware.join('.');

  bool get linkUp => link != 0;

  bool get radioOk => radio == 0;

  /// 1.6.0 (C-IO.6): no radio on this board (TRF02-HOLTEK-IO built without RFPDK settings) - not a fault.
  bool get noRadio => radio == kInRadioNotBuiltIn;

  /// "OK", "No radio (inputs only)" or "radio fault (code n)".
  String get radioText => radioOk ? 'OK' : (noRadio ? kInNoRadioText : 'radio fault (code $radio)');

  static InputDiagStatus? decode(List<int> p) {
    if (p.length != bytes) return null;
    return InputDiagStatus(
      firmware: [p[0] & 0xFF, p[1] & 0xFF, p[2] & 0xFF],
      protocol: p[3] & 0xFF,
      uptimeS: _u32(p, 4),
      events: _u32(p, 8),
      actions: _u32(p, 12),
      sendErrors: _u16(p, 16),
      lastSource: p[18] & 0xFF,
      lastEvent: p[19] & 0xFF,
      lastResult: p[20] & 0xFF,
      link: p[21] & 0xFF,
      holtekFirmware: [p[22] & 0xFF, p[23] & 0xFF, p[24] & 0xFF],
      linkFrames: _u32(p, 25),
      linkErrors: _u16(p, 29),
      radio: p[31] & 0xFF,
    );
  }

  List<int> toBytes() => [
        ...firmware.map((b) => b & 0xFF),
        protocol & 0xFF,
        ..._le32(uptimeS),
        ..._le32(events),
        ..._le32(actions),
        ..._le16(sendErrors),
        lastSource & 0xFF,
        lastEvent & 0xFF,
        lastResult & 0xFF,
        link & 0xFF,
        ...holtekFirmware.map((b) => b & 0xFF),
        ..._le32(linkFrames),
        ..._le16(linkErrors),
        radio & 0xFF,
      ];
}

/// TEST_STATUS: status(1) src(1) event(1) result(1). Accepted = status 0 and result 7 SIMULATED; the node
/// then ALWAYS sends one EVENT_NOTIFY for the tested event (real event code, whatever the channel's NOTIFY
/// flag) carrying the action's real result (contract change 17-Oct-2026). Status 1 / 2 = bad index / not
/// an event of that source.
class InputTestStatus {
  const InputTestStatus(this.status, this.source, this.event, this.result);
  final int status;
  final int source;
  final int event;
  final int result;

  bool get accepted => status == kInStatusOk;

  static InputTestStatus? decode(List<int> p) {
    if (p.length != 4) return null;
    return InputTestStatus(p[0] & 0xFF, p[1] & 0xFF, p[2] & 0xFF, p[3] & 0xFF);
  }

  List<int> toBytes() => [status & 0xFF, source & 0xFF, event & 0xFF, result & 0xFF];
}

/// INFO_STATUS: proto(1) holtek_ch(1) esp_ch(1) rf(1) maps(1) rules(1) log(1) fw(3).
class InputInfoStatus {
  const InputInfoStatus({
    required this.protocol,
    required this.holtekChannels,
    required this.espChannels,
    required this.rfSources,
    required this.mapsPerSource,
    required this.rulesPerChannel,
    required this.logEntries,
    required this.firmware,
  });

  final int protocol;
  final int holtekChannels;
  final int espChannels;
  final int rfSources;
  final int mapsPerSource;
  final int rulesPerChannel;
  final int logEntries;
  final List<int> firmware;

  static const int bytes = 10;

  String get firmwareVersion => firmware.join('.');

  /// True for the protocol and table sizes this app is made for (1, 8, 4, 6, 4, 4).
  bool get matchesApp =>
      protocol == 1 &&
      holtekChannels == kInputFirstEspChannel &&
      espChannels == kInputChannels - kInputFirstEspChannel &&
      rfSources == kInputSources - kInputFirstRfSource &&
      mapsPerSource == kInputMapsPerSource &&
      rulesPerChannel == kInputRulesPerChannel;

  static InputInfoStatus? decode(List<int> p) {
    if (p.length != bytes) return null;
    return InputInfoStatus(
      protocol: p[0] & 0xFF,
      holtekChannels: p[1] & 0xFF,
      espChannels: p[2] & 0xFF,
      rfSources: p[3] & 0xFF,
      mapsPerSource: p[4] & 0xFF,
      rulesPerChannel: p[5] & 0xFF,
      logEntries: p[6] & 0xFF,
      firmware: [p[7] & 0xFF, p[8] & 0xFF, p[9] & 0xFF],
    );
  }

  List<int> toBytes() => [
        protocol & 0xFF,
        holtekChannels & 0xFF,
        espChannels & 0xFF,
        rfSources & 0xFF,
        mapsPerSource & 0xFF,
        rulesPerChannel & 0xFF,
        logEntries & 0xFF,
        ...firmware.map((b) => b & 0xFF),
      ];
}

/// CFG_CLEAR_STATUS: status(1); null when malformed.
int? decodeInputClearStatus(List<int> p) => p.length == 1 ? p[0] & 0xFF : null;

// =============================================================================================
// 1.6.0: the AD IO Module (ADIO_V020_design.md C-IO.3, C-IO.4, C-IO.6)
// =============================================================================================

/// DIAG_STATUS `radio` of a board whose Holtek has no radio built in (product info flags b1, C-IO.6).
const int kInRadioNotBuiltIn = 0xFE;
const String kInNoRadioText = 'No radio (inputs only)';

/// IDENTIFY_STATUS: status(1) seconds(1) - the seconds as asked (C-IO.4).
class InputIdentifyStatus {
  const InputIdentifyStatus(this.status, this.seconds);
  final int status;
  final int seconds;

  bool get ok => status == kInStatusOk;

  static InputIdentifyStatus? decode(List<int> p) => p.length == 2 ? InputIdentifyStatus(p[0] & 0xFF, p[1] & 0xFF) : null;

  List<int> toBytes() => [status & 0xFF, seconds & 0xFF];

  @override
  String toString() => 'IDENTIFY_STATUS(${inputStatusText(status)}, $seconds s)';
}

/// C-IO.3 "proximity sensor -> lights, off after N s without presence": the off delay (seconds), its range and the
/// presets the set-up offers (30 s, 1, 2, 5, 10, 30 min). 0 is not allowed: BELOW_FOR needs a time.
const int kPresenceOffDelayMin = 1;
const int kPresenceOffDelayMax = 86400;
const int kPresenceOffDelayDefault = 300;
const List<int> kPresenceOffDelayPresets = [30, 60, 120, 300, 600, 1800];

/// The two rule slots of the recipe and their constants.
const int kPresenceRuleOn = 0;
const int kPresenceRuleOff = 1;
const double kPresenceOffBelow = 0.5;
const int kPresenceDebounceMs = 50;

/// "30 s", "1 min", "1 min 30 s", "2 h", "1 h 5 min".
String presenceDelayText(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  return [if (h > 0) '$h h', if (m > 0) '$m min', if (s > 0 || seconds == 0) '$s s'].join(' ');
}

/// What a presence set-up switches: Generic OnOff ON / OFF to [dst] (a board element, a group, or 0 = the node's
/// default group), or - [scenes] - mesh scene [onScene] when presence starts and [offScene] after the delay, recalled
/// at [dst].
class PresenceTarget {
  const PresenceTarget.onOff(this.dst)
      : scenes = false,
        onScene = 0,
        offScene = 0;

  const PresenceTarget.scenes({required this.onScene, required this.offScene, this.dst = 0}) : scenes = true;

  final bool scenes;
  final int dst;
  final int onScene;
  final int offScene;

  @override
  bool operator ==(Object other) =>
      other is PresenceTarget &&
      other.scenes == scenes &&
      other.dst == dst &&
      other.onScene == onScene &&
      other.offScene == offScene;

  @override
  int get hashCode => Object.hash(scenes, dst, onScene, offScene);

  @override
  String toString() =>
      scenes ? 'scenes $onScene / $offScene at 0x${dst.toRadixString(16)}' : 'OnOff to 0x${dst.toRadixString(16)}';
}

/// The records of the presence recipe (C-IO.3) for one channel: its configuration and rules 0 and 1.
class PresenceRecipe {
  const PresenceRecipe({
    required this.channel,
    required this.adio,
    required this.config,
    required this.onRule,
    required this.offRule,
  });

  final int channel;

  /// True: firmware 0.2.0 (digital latching channel); false: 0.1.0 (binary PIR sensor, type analog).
  final bool adio;
  final InputChannelConfig config;
  final InputRule onRule;
  final InputRule offRule;

  List<InputFieldProblem> validate() => [...config.validate(channel), ...onRule.validate(), ...offRule.validate()];
}

/// Builds the presence recipe of C-IO.3 for Holtek channel [channel] (Input 1..8):
///   - [adio] (firmware >= 0.2.0): the channel digital, latching (edges only), debounce 50 ms, NOTIFY | SENSOR_PUB,
///     INVERT when the sensor's output is [activeHigh] (default active LOW: NPN / open collector / relay contact to
///     GND); else (0.1.0) the same as a binary PIR sensor - type analog, sensor_type 3 (design 2.3: read as digital);
///   - rule 0: EQUAL t1 = 1, h = 0 -> ON (ONOFF_ON, or SCENE_RECALL of the "on" scene) to the destination, NOTIFY,
///     repeat 2;
///   - rule 1: BELOW_FOR t1 = 0.5, t2 = [offDelayS] -> OFF (ONOFF_OFF, or SCENE_RECALL of the "off" scene) to the
///     same destination, NOTIFY, repeat 2.
/// The other fields are the record defaults (unit "", the analog fields as 2.3's defaults - unused here), [name]
/// the channel's name (default "Input n"). A channel outside 0..7 or a delay outside 1..86 400 s throws a RangeError.
PresenceRecipe presenceRecipe({
  required int channel,
  required bool adio,
  required PresenceTarget target,
  bool activeHigh = false,
  int offDelayS = kPresenceOffDelayDefault,
  String? name,
}) {
  RangeError.checkValueInInterval(channel, 0, kInputFirstEspChannel - 1, 'channel');
  RangeError.checkValueInInterval(offDelayS, kPresenceOffDelayMin, kPresenceOffDelayMax, 'offDelayS');
  final flags = kInFlagNotify | kInFlagSensorPub | (activeHigh ? kInFlagInvert : 0);
  final config = InputChannelConfig(
    type: adio ? kInTypeDigital : kInTypeAnalog,
    flags: flags,
    switchType: adio ? kInSwitchLatching : kInSwitchMomentary,
    sensorType: adio ? kInSensorGeneric : kInSensorPir,
    debounceMs: kPresenceDebounceMs,
    unit: '',
    name: (name == null || name.trim().isEmpty) ? inputSourceName(channel) : name.trim(),
  );
  InputRule rule(int condition, int onOffAction, int scene, double t1, double t2) => InputRule(
        condition: condition,
        action: target.scenes ? kInActionSceneRecall : onOffAction,
        t1: t1,
        t2: t2,
        sceneNumber: target.scenes ? scene : 0,
        dst: target.dst,
        flags: kInRuleFlagNotify,
        repeat: kInDefaultRepeat,
      );
  return PresenceRecipe(
    channel: channel,
    adio: adio,
    config: config,
    onRule: rule(kInCondEqual, kInActionOnOffOn, target.onScene, 1, 0),
    offRule: rule(kInCondBelowFor, kInActionOnOffOff, target.offScene, kPresenceOffBelow, offDelayS.toDouble()),
  );
}

/// A presence set-up found in a channel's records (the recipe's shape - the set-up screen starts from it, the
/// dashboard shows "Detected" / "Clear"), or null.
class PresenceSetup {
  const PresenceSetup({required this.target, required this.offDelayS, required this.activeHigh});
  final PresenceTarget target;
  final int offDelayS;
  final bool activeHigh;
}

/// The presence set-up of a channel whose configuration [cfg] is digital latching or a PIR binary sensor (review
/// NIT: not a door contact) and whose rules 0 and 1 are the recipe's (EQUAL 1 -> on, BELOW_FOR 0.5 / delay -> off,
/// same destination).
PresenceSetup? presenceSetupOf(InputChannelConfig? cfg, List<InputRule?> rules) {
  final pir = cfg != null && cfg.isBinarySensor && cfg.sensorType == kInSensorPir;
  if (cfg == null || !(pir || (cfg.isDigital && cfg.switchType == kInSwitchLatching))) return null;
  if (rules.length <= kPresenceRuleOff) return null;
  final on = rules[kPresenceRuleOn];
  final off = rules[kPresenceRuleOff];
  if (on == null || off == null || on.condition != kInCondEqual || off.condition != kInCondBelowFor) return null;
  if (on.t1 != 1 || off.t1 != kPresenceOffBelow || on.dst != off.dst) return null;
  final delay = off.t2.round();
  if (delay < kPresenceOffDelayMin || delay > kPresenceOffDelayMax) return null;
  final PresenceTarget target;
  if (on.action == kInActionSceneRecall && off.action == kInActionSceneRecall) {
    target = PresenceTarget.scenes(onScene: on.sceneNumber, offScene: off.sceneNumber, dst: on.dst);
  } else if (on.action == kInActionOnOffOn && off.action == kInActionOnOffOff) {
    target = PresenceTarget.onOff(on.dst);
  } else {
    return null;
  }
  return PresenceSetup(target: target, offDelayS: delay, activeHigh: cfg.hasFlag(kInFlagInvert));
}

// =============================================================================================
// 1.8.0: the room recipes - two-way switch, door contact, balcony door (GWE_V093_design.md I-93.3, I-93.4;
// L-93.2, L-93.4, L-93.5)
// =============================================================================================

/// What a room recipe makes of an input.
enum RoomInputKind { twoWay, door, balcony }

/// The balcony recipe switches 1..4 lights: the first by the mapping, the others by rules. With "off when the door
/// closes" each extra light needs an ON and an OFF rule, so 3 lights at most then (4 rules per input).
const int kBalconyLightsMax = 4;
const int kBalconyLightsMaxWithOff = 3;

/// The records of one room recipe for one input: its set-up and ALL its 4 mapping slots and 4 rules (empty where the
/// recipe has none) - the input does exactly what the recipe says, nothing an earlier set-up left behind.
class RoomInputRecipe {
  const RoomInputRecipe({
    required this.kind,
    required this.channel,
    required this.config,
    required this.mappings,
    required this.rules,
  });

  final RoomInputKind kind;
  final int channel;
  final InputChannelConfig config;

  /// [kInputMapsPerSource] slots, in slot order.
  final List<InputMapping> mappings;

  /// [kInputRulesPerChannel] rules, in rule order.
  final List<InputRule> rules;

  List<InputFieldProblem> validate() => [
        ...config.validate(channel),
        for (final m in mappings) ...m.validate(room: true),
        for (final r in rules) ...r.validate(room: true),
      ];
}

/// The input set-up of every room recipe: digital, latching (edges only), NOTIFY, [invert] as wired (a door: "active" =
/// open), the given debounce, the input's own [name] (default "Input n"). 1.9.0 (L-7): no SENSOR_PUB - the room
/// messages are what a room input is for, and the Sensor Status publication of every edge only cost air time (A-3
/// keeps the NOTIFY from delaying the room copies).
InputChannelConfig roomInputConfig(int channel, {bool invert = false, int debounceMs = kPresenceDebounceMs, String? name}) =>
    InputChannelConfig(
      type: kInTypeDigital,
      flags: kInFlagNotify | (invert ? kInFlagInvert : 0),
      switchType: kInSwitchLatching,
      sensorType: kInSensorGeneric,
      debounceMs: debounceMs,
      unit: '',
      name: (name == null || name.trim().isEmpty) ? inputSourceName(channel) : name.trim(),
    );

/// 1.8.0 review fix (L180-6): the debounce a room recipe gives input [cfg] - its own while it is a digital input with
/// one (I-93.3 "debounce as configured": a bouncy rocker set to 200 ms keeps it), [kPresenceDebounceMs] for an input
/// that is not digital yet (or not read).
/// 1.9.0 (L-7): the two-way switch ([kind] [RoomInputKind.twoWay]) gets [kTwoWayDebounceMs] = 30 ms instead of the
/// default 50 (a wall rocker settles fast: 20 ms sooner on every flip) - an input set to anything other than 50 keeps
/// its own; the door and the balcony (reed contacts) keep 50.
int roomInputDebounceOf(InputChannelConfig? cfg, {RoomInputKind? kind}) {
  final own = (cfg != null && cfg.isDigital && cfg.debounceMs > 0) ? cfg.debounceMs : null;
  if (kind == RoomInputKind.twoWay) return (own == null || own == kPresenceDebounceMs) ? kTwoWayDebounceMs : own;
  return own ?? kPresenceDebounceMs;
}

/// 1.9.0 (L-7): the debounce the two-way switch recipe writes (a wall rocker).
const int kTwoWayDebounceMs = 30;

InputMapping _roomMapping(int event, int action, int param) =>
    InputMapping(event: event, action: action, sceneNumber: param, repeat: 0);

InputRule _roomRule(double value, int action, int param) => InputRule(
      condition: kInCondEqual,
      action: action,
      t1: value,
      sceneNumber: param,
      flags: kInRuleFlagNotify,
      repeat: 0,
    );

List<InputMapping> _slots(List<InputMapping> used) =>
    [for (var s = 0; s < kInputMapsPerSource; s++) s < used.length ? used[s] : InputMapping.empty()];

List<InputRule> _ruleSlots(List<InputRule> used) =>
    [for (var r = 0; r < kInputRulesPerChannel; r++) r < used.length ? used[r] : InputRule.empty()];

/// I-93.3: a two-way (staircase) switch on Holtek input [channel] - every flip of the wall switch toggles [lamp] (a V3
/// param word: lamp 0x00nn, fan 0x51nn, dimmer 0x61nn) at its owner, from the owner's true state: mapping slot 1
/// {event 9 "any change", action 7 ROOM_TOGGLE, lamp}. [debounceMs]: the input's debounce as configured.
RoomInputRecipe twoWayRecipe({required int channel, required int lamp, int debounceMs = kTwoWayDebounceMs, String? name}) {
  RangeError.checkValueInInterval(channel, 0, kInputFirstEspChannel - 1, 'channel');
  return RoomInputRecipe(
    kind: RoomInputKind.twoWay,
    channel: channel,
    config: roomInputConfig(channel, debounceMs: debounceMs, name: name),
    mappings: _slots([_roomMapping(kInEventChange, kInActionRoomToggle, lamp)]),
    rules: _ruleSlots(const []),
  );
}

/// I-93.4: the door contact on [channel] - [normallyClosed] (a reed contact closed while the door is shut, the usual
/// one: the input is inverted so that "active" = open); the door opening sends ROOM_DOOR with the entrance [light]
/// (0 = none) to the KTH, which switches it on and runs the card wait (the wait itself is set in Glide). [debounceMs]:
/// the input's debounce as configured (review fix L180-6, [roomInputDebounceOf]).
RoomInputRecipe doorRecipe(
    {required int channel, required bool normallyClosed, int light = 0, int debounceMs = kPresenceDebounceMs, String? name}) {
  RangeError.checkValueInInterval(channel, 0, kInputFirstEspChannel - 1, 'channel');
  return RoomInputRecipe(
    kind: RoomInputKind.door,
    channel: channel,
    config: roomInputConfig(channel, invert: normallyClosed, debounceMs: debounceMs, name: name),
    mappings: _slots([_roomMapping(kInEventOnEdge, kInActionRoomDoor, light)]),
    rules: _ruleSlots(const []),
  );
}

/// L-93.5: the balcony door on [channel] - opening switches [lights] on (1..4: the first by mapping {ON_EDGE,
/// ROOM_ON}, the others by rules {EQUAL 1 -> ROOM_ON}); [offWhenClosed]: closing switches them off again (mapping
/// {OFF_EDGE, ROOM_OFF} for the first, rules {EQUAL 0 -> ROOM_OFF} for the others - 3 lights at most then).
/// [debounceMs]: the input's debounce as configured (review fix L180-6, [roomInputDebounceOf]).
RoomInputRecipe balconyRecipe({
  required int channel,
  required List<int> lights,
  bool normallyClosed = true,
  bool offWhenClosed = false,
  int debounceMs = kPresenceDebounceMs,
  String? name,
}) {
  RangeError.checkValueInInterval(channel, 0, kInputFirstEspChannel - 1, 'channel');
  final max = offWhenClosed ? kBalconyLightsMaxWithOff : kBalconyLightsMax;
  if (lights.isEmpty || lights.length > max) {
    throw RangeError.range(lights.length, 1, max, 'lights', '1..$max balcony lights');
  }
  final rest = lights.skip(1).toList();
  return RoomInputRecipe(
    kind: RoomInputKind.balcony,
    channel: channel,
    config: roomInputConfig(channel, invert: normallyClosed, debounceMs: debounceMs, name: name),
    mappings: _slots([
      _roomMapping(kInEventOnEdge, kInActionRoomOn, lights.first),
      if (offWhenClosed) _roomMapping(kInEventOffEdge, kInActionRoomOff, lights.first),
    ]),
    rules: _ruleSlots([
      for (final l in rest) _roomRule(1, kInActionRoomOn, l),
      if (offWhenClosed)
        for (final l in rest) _roomRule(0, kInActionRoomOff, l),
    ]),
  );
}

/// "lamp 0x0003", "dimmer 0x6101", "fan 0x5102", "no light" (the door without an entrance light) - a room target as
/// the result lines and the log name it.
String roomParamText(int param) {
  if (param == 0) return 'no light';
  final type = (param >> 8) & 0xFF;
  final kind = type == kDevSwitch ? 'lamp' : (type == kDevFan ? 'fan' : (type == kDevDimmer ? 'dimmer' : 'device'));
  return '$kind 0x${param.toRadixString(16).padLeft(4, '0').toUpperCase()}';
}

/// One step of a room set-up for the result list: `when -> action target`.
String roomStepText(String when, int action, int param) =>
    '$when -> ${inputActionName(action, rule: true)}${isRoomAction(action) ? ' ${roomParamText(param)}' : ''}';

/// 1.8.0 review fix (L180-3): where a room action goes - the module ignores the record's destination and copies for
/// them (I-93.2): the room group, 3 times.
const String kRoomActionDestinationText = 'to the room (room link) - sent 3 times';

/// 1.8.0 review fix (L180-3): the target of room action [action] on a mapping / rule row - the device's [name] (the
/// room-device picker's "Entrance (Room panel)"), else its param word ("lamp 0x0003"); the door's "entrance light: ..."
/// or "no light".
String roomActionTargetText(int action, int param, {String? name}) {
  if (action == kInActionRoomDoor) return param == 0 ? 'no light' : 'entrance light: ${name ?? roomParamText(param)}';
  return name ?? roomParamText(param);
}

/// Review note X7: the result of room action [action] (EVENT_NOTIFY / log) in words the installer can act on - NO_ACTION
/// is the AD IO's vacancy gate for ROOM_ON / OFF / TOGGLE (I-93.2), NO_DST a module with no room group; null for any
/// other result (inputResultText says it).
String? roomActionResultText(int action, int result) {
  if (!isRoomAction(action)) return null;
  if (result == kInResultNoAction && action != kInActionRoomDoor) {
    return 'skipped - the room is vacant (no key card in the KTH, no door wait)';
  }
  if (result == kInResultNoDst) return 'not sent - the module is not in a room (room link)';
  return null;
}

/// A room recipe found in an input's records (the set-up page starts from it), or null.
class RoomInputSetup {
  const RoomInputSetup({required this.kind, required this.targets, this.normallyClosed = false, this.offWhenClosed = false});

  final RoomInputKind kind;

  /// The lamp (two-way), the entrance light (door; 0 = none) or the balcony lights - V3 param words.
  final List<int> targets;
  final bool normallyClosed;
  final bool offWhenClosed;
}

/// The room recipe that [cfg] (digital latching) and the input's [mappings] / [rules] hold (as the recipes above
/// write it), or null.
RoomInputSetup? roomInputSetupOf(InputChannelConfig? cfg, List<InputMapping?> mappings, List<InputRule?> rules) {
  if (cfg == null || !cfg.isDigital || cfg.switchType != kInSwitchLatching || mappings.isEmpty) return null;
  final first = mappings.first;
  if (first == null || first.isEmpty) return null;
  final nc = cfg.hasFlag(kInFlagInvert);
  if (first.event == kInEventChange && first.action == kInActionRoomToggle) {
    return RoomInputSetup(kind: RoomInputKind.twoWay, targets: [first.sceneNumber]);
  }
  if (first.event == kInEventOnEdge && first.action == kInActionRoomDoor) {
    return RoomInputSetup(kind: RoomInputKind.door, targets: [first.sceneNumber], normallyClosed: nc);
  }
  if (first.event == kInEventOnEdge && first.action == kInActionRoomOn) {
    final second = mappings.length > 1 ? mappings[1] : null;
    final off = second != null && second.event == kInEventOffEdge && second.action == kInActionRoomOff;
    return RoomInputSetup(
      kind: RoomInputKind.balcony,
      targets: [
        first.sceneNumber,
        for (final r in rules)
          if (r != null && r.condition == kInCondEqual && r.t1 == 1 && r.action == kInActionRoomOn) r.sceneNumber,
      ],
      normallyClosed: nc,
      offWhenClosed: off,
    );
  }
  return null;
}
