// Lumflux Swift 1.2.0 - nordic_nrf_mesh 0.13.0+kipl2 - kipl_mesh_commands.dart
// KIPL additions to the DooZ nordic_nrf_mesh plugin (Touchmatik 2M V0.6.0, contract C-11; 0.13.0+kipl2:
// subscriptions, any SIG message, Scene and Sensor messages and statuses for the TRF-02 Input Node).
// 0.13.0+kipl4 (Lumflux Swift 1.4.0, V080_design.md C-80.5): modelSubscriptionDelete - the room link removes a
// room group from a board's Scene Server (the Android side gained the NOT_FOUND answer the Add has). A vendor model
// id (0x02E50001) goes as 4 octets and its status (9 octets) is parsed by the library.
// 0.13.0+kipl4, review fix (review_apps_080 L-2): modelSubscriptionOverwrite and modelSubscriptionDeleteAll - the
// room link SETS the vendor DP model's list to the room group (or empties it): the firmware takes the first group of
// that list, so nothing else may stay in it.
// 0.13.0+kipl4, Lumflux Swift 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-3): modelPublicationSet takes the
// Publish Retransmit count and interval (default 1 / 0 = byte 0x01, as before - the app passes 0 for the boards), and
// KiplPublicationStatus carries the count the node echoed (-1 when the native side does not send it). The Android
// side already read both arguments and sent the count; nothing native changed.
//
// Fire-only sends (no hidden firstWhere subscriptions) + raw status events with status codes.
// The caller subscribes with waitFor() BEFORE sending, so a fast reply is never missed.
//
// Android only in V0.6.0: the Swift side of the plugin implements neither sendVendorModelMessage nor
// compositionHeader and sends no status codes (design 0.7, Swift deferred).
//
// This file is part of a language-2.17 package: no records, patterns or class modifiers here.

import 'dart:async';

import 'package:flutter/foundation.dart'; // listEquals, Uint8List
import 'package:flutter/services.dart';
import 'package:nordic_nrf_mesh/src/constants.dart';
import 'package:nordic_nrf_mesh/src/events/data/event_data.dart';
import 'package:nordic_nrf_mesh/src/mesh_manager_api.dart';

/// Status code used when an event carries no status code at all (a native side without the
/// 0.13.0+kipl1 additions). Never 0x00, so such an event is never taken for a success.
const int kiplStatusUnknown = -1;

int _intOf(Object? value, [int fallback = -1]) => value is int ? value : fallback;

/// The 0.13.0+kipl1 Android side always sends `statusCode`. Without it, `isSuccessful` (when present)
/// still tells success from failure; with neither, the status is unknown and never a success.
int _statusCodeOf(Map e) {
  final code = e['statusCode'];
  if (code is int) return code;
  final ok = e['isSuccessful'];
  if (ok is bool) return ok ? 0 : kiplStatusUnknown;
  return kiplStatusUnknown;
}

String _hex(int v, [int digits = 4]) =>
    v < 0 ? '$v' : '0x${v.toRadixString(16).toUpperCase().padLeft(digits, '0')}';

/// Config Model App Status (0x803E), event `onConfigModelAppStatus`.
class KiplModelAppStatus {
  /// Unicast address of the node that answered (-1 when the native side did not say).
  final int source;

  /// 0x00 = success; any other value is the Mesh status code; [kiplStatusUnknown] when absent.
  final int statusCode;
  final int elementAddress;

  /// 16-bit SIG model id, or the 32-bit vendor id (company << 16 | model, e.g. 0x02E50001).
  final int modelId;
  final int appKeyIndex;

  const KiplModelAppStatus(this.source, this.statusCode, this.elementAddress, this.modelId, this.appKeyIndex);

  factory KiplModelAppStatus.fromEvent(Map e) => KiplModelAppStatus(_intOf(e['source']), _statusCodeOf(e),
      _intOf(e['elementAddress']), _intOf(e['modelId']), _intOf(e['appKeyIndex']));

  bool get isSuccess => statusCode == 0;

  @override
  String toString() => 'KiplModelAppStatus(source ${_hex(source)}, status ${_hex(statusCode, 2)}, '
      'element ${_hex(elementAddress)}, model ${_hex(modelId)}, appKey $appKeyIndex)';
}

/// Config AppKey Status (0x8003), event `onConfigAppKeyStatus`.
class KiplAppKeyStatus {
  final int source;
  final int statusCode;
  final int appKeyIndex;

  const KiplAppKeyStatus(this.source, this.statusCode, this.appKeyIndex);

  factory KiplAppKeyStatus.fromEvent(Map e) =>
      KiplAppKeyStatus(_intOf(e['source']), _statusCodeOf(e), _intOf(e['appKeyIndex']));

  bool get isSuccess => statusCode == 0;

  @override
  String toString() => 'KiplAppKeyStatus(source ${_hex(source)}, status ${_hex(statusCode, 2)}, appKey $appKeyIndex)';
}

/// Config Model Publication Status (0x8019), event `onConfigModelPublicationStatus`.
class KiplPublicationStatus {
  final int source;
  final int statusCode;
  final int elementAddress;

  /// Where the model now publishes (0 = nowhere); C-10.1 checks it equals this phone's unicast.
  final int publishAddress;

  /// The event key is `modelIdentifier`; named modelId here like the other KIPL statuses.
  final int modelId;

  /// Lumflux 1.9.0: the Publish Retransmit count the node echoed (0..7), -1 when the event does not carry it.
  final int retransmitCount;

  const KiplPublicationStatus(this.source, this.statusCode, this.elementAddress, this.publishAddress, this.modelId,
      {this.retransmitCount = -1});

  factory KiplPublicationStatus.fromEvent(Map e) => KiplPublicationStatus(_intOf(e['source']), _statusCodeOf(e),
      _intOf(e['elementAddress']), _intOf(e['publishAddress']), _intOf(e['modelIdentifier']),
      retransmitCount: _intOf(e['retransmitCount']));

  bool get isSuccess => statusCode == 0;

  @override
  String toString() => 'KiplPublicationStatus(source ${_hex(source)}, status ${_hex(statusCode, 2)}, '
      'element ${_hex(elementAddress)}, publish ${_hex(publishAddress)}, model ${_hex(modelId)})';
}

/// Config Node Reset Status (0x804A), event `onConfigNodeResetStatus`.
class KiplNodeResetStatus {
  final int source;

  const KiplNodeResetStatus(this.source);

  factory KiplNodeResetStatus.fromEvent(Map e) => KiplNodeResetStatus(_intOf(e['source']));

  @override
  String toString() => 'KiplNodeResetStatus(source ${_hex(source)})';
}

/// A vendor model message received from a node (reply or publication), event `onVendorModelMessage`.
class KiplVendorMessage {
  final int source;

  /// The destination address, -1 when unknown (messages that reached the plugin through the
  /// library's unknown-PDU path carry no destination).
  final int destination;

  /// The first opcode byte, 0xC0..0xFF (e.g. 0xC6 = MAP STATUS).
  final int opcode;

  /// The 16-bit company id from opcode bytes 2 and 3 (little-endian), 0x02E5 for KIPL.
  final int companyId;

  /// The bytes after the 3-byte opcode.
  final List<int> parameters;

  const KiplVendorMessage(this.source, this.destination, this.opcode, this.companyId, this.parameters);

  /// Null when the event is not a vendor message (no payload, shorter than 3 bytes, or a first
  /// byte without both top bits set).
  static KiplVendorMessage? fromEvent(Map e) {
    final raw = e['accessPayload'];
    if (raw is! List) return null;
    final p = raw.cast<int>();
    if (p.length < 3 || (p[0] & 0xC0) != 0xC0) return null;
    return KiplVendorMessage(_intOf(e['source']), _intOf(e['destination']), p[0], p[1] | (p[2] << 8),
        List<int>.unmodifiable(p.sublist(3)));
  }

  @override
  bool operator ==(Object other) =>
      other is KiplVendorMessage &&
      other.source == source &&
      other.destination == destination &&
      other.opcode == opcode &&
      other.companyId == companyId &&
      listEquals(other.parameters, parameters);

  @override
  int get hashCode => Object.hash(source, destination, opcode, companyId, Object.hashAll(parameters));

  @override
  String toString() => 'KiplVendorMessage(source ${_hex(source)}, destination ${_hex(destination)}, '
      'opcode ${_hex(opcode, 2)}, company ${_hex(companyId)}, '
      '${parameters.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')})';
}

/// Config Model Subscription Status (0x801F), event `onConfigModelSubscriptionStatus` (0.13.0+kipl2:
/// with `statusCode`).
class KiplSubscriptionStatus {
  final int source;
  final int statusCode;
  final int elementAddress;
  final int subscriptionAddress;

  /// The event key is `modelIdentifier`.
  final int modelId;

  const KiplSubscriptionStatus(
      this.source, this.statusCode, this.elementAddress, this.subscriptionAddress, this.modelId);

  factory KiplSubscriptionStatus.fromEvent(Map e) => KiplSubscriptionStatus(_intOf(e['source']), _statusCodeOf(e),
      _intOf(e['elementAddress']), _intOf(e['subscriptionAddress']), _intOf(e['modelIdentifier']));

  bool get isSuccess => statusCode == 0;

  @override
  String toString() => 'KiplSubscriptionStatus(source ${_hex(source)}, status ${_hex(statusCode, 2)}, '
      'element ${_hex(elementAddress)}, group ${_hex(subscriptionAddress)}, model ${_hex(modelId)})';
}

/// A Scene or Sensor status from an element (0.13.0+kipl2, event `onSigModelStatus`): the SIG opcode
/// and the raw parameters, which the app parses (Mesh Model spec; the library's Sensor parsers are
/// wrong for vendor property ids).
class KiplSigStatus {
  final int source;

  /// The destination address (this phone's unicast, or a group), -1 when unknown.
  final int destination;

  /// 1- or 2-octet SIG opcode, e.g. 0x52 Sensor Status, 0x8245 Scene Register Status.
  final int opcode;

  final List<int> parameters;

  const KiplSigStatus(this.source, this.destination, this.opcode, this.parameters);

  /// Null when the event has no opcode.
  static KiplSigStatus? fromEvent(Map e) {
    final opcode = e['opcode'];
    if (opcode is! int) return null;
    final raw = e['parameters'];
    final params = raw is List ? List<int>.unmodifiable(raw.cast<int>().map((b) => b & 0xFF)) : const <int>[];
    return KiplSigStatus(_intOf(e['source']), _intOf(e['destination']), opcode, params);
  }

  @override
  bool operator ==(Object other) =>
      other is KiplSigStatus &&
      other.source == source &&
      other.destination == destination &&
      other.opcode == opcode &&
      listEquals(other.parameters, parameters);

  @override
  int get hashCode => Object.hash(source, destination, opcode, Object.hashAll(parameters));

  @override
  String toString() => 'KiplSigStatus(source ${_hex(source)}, opcode ${_hex(opcode)}, '
      '${parameters.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')})';
}

/// SIG opcodes of the Scene and Sensor models (Mesh Model 1.0.1, 4.2 and 5.2) used by
/// [KiplMeshCommands] (0.13.0+kipl2).
class KiplSigOpcodes {
  KiplSigOpcodes._();

  static const int sceneGet = 0x8241;
  static const int sceneRecall = 0x8242;
  static const int sceneRecallUnacknowledged = 0x8243;
  static const int sceneStatus = 0x5E;
  static const int sceneRegisterGet = 0x8244;
  static const int sceneRegisterStatus = 0x8245;
  static const int sceneStore = 0x8246;
  static const int sceneStoreUnacknowledged = 0x8247;
  static const int sceneDelete = 0x829E;
  static const int sceneDeleteUnacknowledged = 0x829F;

  static const int sensorDescriptorGet = 0x8230;
  static const int sensorDescriptorStatus = 0x51;
  static const int sensorGet = 0x8231;
  static const int sensorStatus = 0x52;
  static const int sensorColumnGet = 0x8232;
  static const int sensorColumnStatus = 0x53;
  static const int sensorSeriesGet = 0x8233;
  static const int sensorSeriesStatus = 0x54;
  static const int sensorCadenceGet = 0x8234;
  static const int sensorCadenceSet = 0x55;
  static const int sensorCadenceSetUnacknowledged = 0x56;
  static const int sensorCadenceStatus = 0x57;
  static const int sensorSettingsGet = 0x8235;
  static const int sensorSettingsStatus = 0x58;
  static const int sensorSettingGet = 0x8236;
  static const int sensorSettingSet = 0x59;
  static const int sensorSettingSetUnacknowledged = 0x5A;
  static const int sensorSettingStatus = 0x5B;

  /// True for an opcode `sendSigModelMessage` can send: 0x00..0x7E and 0x8000..0x83FF (the range the
  /// library's opcode encoder handles; KiplSigModelMessage.isSupportedOpCode).
  static bool isSendable(int opcode) => (opcode >= 0x00 && opcode <= 0x7E) || (opcode >= 0x8000 && opcode <= 0x83FF);
}

List<int> _le16(int v) => [v & 0xFF, (v >> 8) & 0xFF];

/// KIPL commands and events on top of [MeshManagerApi] (contract C-11).
///
/// Every send only hands the message to the native library ("fire-only"): its Future completes when
/// the PDU was created, never with the answer. Answers come as events; to match one, subscribe with
/// [waitFor] first, then send:
/// ```dart
/// final reply = KiplMeshCommands.waitFor(kipl.onModelAppStatus,
///     (s) => s.elementAddress == element && s.modelId == model, const Duration(seconds: 4));
/// await kipl.modelAppBind(node, element, model);
/// final status = await reply;           // null after the timeout
/// ```
class KiplMeshCommands {
  KiplMeshCommands(this.api);

  final MeshManagerApi api;

  /// The same channel [MeshManagerApi] uses.
  static const MethodChannel methods = MethodChannel('$namespace/mesh_manager_api/methods');

  /// KIPL vendor DP model: company 0x02E5, model 0x0001 (C-8).
  static const int kiplCompanyId = 0x02E5;
  static const int kiplVendorModelId = 0x02E50001;

  // ---- events (every getter returns a new broadcast-derived stream; listen as often as needed)

  Stream<KiplModelAppStatus> get onModelAppStatus =>
      _events('onConfigModelAppStatus').map(KiplModelAppStatus.fromEvent);

  Stream<KiplAppKeyStatus> get onAppKeyStatus => _events('onConfigAppKeyStatus').map(KiplAppKeyStatus.fromEvent);

  Stream<KiplPublicationStatus> get onPublicationStatus =>
      _events('onConfigModelPublicationStatus').map(KiplPublicationStatus.fromEvent);

  Stream<KiplNodeResetStatus> get onNodeResetStatus =>
      _events('onConfigNodeResetStatus').map(KiplNodeResetStatus.fromEvent);

  Stream<KiplVendorMessage> get onVendorMessage => _events('onVendorModelMessage')
      .map(KiplVendorMessage.fromEvent)
      .where((m) => m != null)
      .cast<KiplVendorMessage>();

  /// 0.13.0+kipl2: Config Model Subscription Status with its status code.
  Stream<KiplSubscriptionStatus> get onSubscriptionStatus =>
      _events('onConfigModelSubscriptionStatus').map(KiplSubscriptionStatus.fromEvent);

  /// 0.13.0+kipl2: every Scene and Sensor status (opcode + raw parameters).
  Stream<KiplSigStatus> get onSigStatus =>
      _events('onSigModelStatus').map(KiplSigStatus.fromEvent).where((s) => s != null).cast<KiplSigStatus>();

  Stream<GenericOnOffStatusData> get onOnOffStatus => api.onGenericOnOffStatus;

  Stream<GenericLevelStatusData> get onLevelStatus => api.onGenericLevelStatus;

  /// Composition Data Status (match by `source`); a pass-through of the plugin's own stream.
  Stream<ConfigCompositionDataStatusData> get onCompositionDataStatus => api.onConfigCompositionDataStatus;

  Stream<Map<String, dynamic>> _events(String name) => api.rawEvents.where((e) => e['eventName'] == name);

  // ---- fire-only sends

  /// Config Composition Data Get (page 0) to the node's unicast [node].
  Future<void> compositionDataGet(int node) => methods.invokeMethod('sendConfigCompositionDataGet', {'dest': node});

  /// Config AppKey Add with NetKey 0 and AppKey 0 of the network, to the node's unicast [node].
  Future<void> appKeyAdd(int node) => methods.invokeMethod('sendConfigAppKeyAdd', {'dest': node});

  /// Config Model App Bind of AppKey 0 to [modelId] on [elementAddress], sent to the node's unicast [node].
  Future<void> modelAppBind(int node, int elementAddress, int modelId) => methods.invokeMethod(
      'sendConfigModelAppBind', {'nodeId': node, 'elementId': elementAddress, 'modelId': modelId, 'appKeyIndex': 0});

  /// Config Model Publication Set with the C-10.1 values: AppKey 0, CredentialFlag 0, TTL 0xFF, period 0,
  /// retransmit count 1 with interval steps 0 (byte 0x01). The plugin's own sendConfigModelPublicationSet
  /// defaults publicationResolution to 100, which is not a 2-bit code, and its matcher never completes.
  /// Lumflux 1.9.0: [retransmitCount] (0..7) and [retransmitIntervalSteps] (0..31) - Lumflux passes count 0 for the
  /// boards' models (GWE_V094_site_design.md L-3).
  Future<void> modelPublicationSet(int elementAddress, int publishAddress, int modelId,
          {int retransmitCount = 1, int retransmitIntervalSteps = 0}) =>
      methods.invokeMethod('sendConfigModelPublicationSet', {
        'elementAddress': elementAddress,
        'publishAddress': publishAddress,
        'appKeyIndex': 0,
        'credentialFlag': false,
        'publishTtl': 0xFF,
        'publicationSteps': 0,
        'publicationResolution': 0,
        'retransmitCount': retransmitCount,
        'retransmitIntervalSteps': retransmitIntervalSteps,
        'modelIdentifier': modelId,
      });

  /// Config Node Reset to the node's unicast [node]. The native side answers once: true (sent),
  /// false (send failed), or a PlatformException NOT_FOUND (no such node in the local network).
  /// The node's acknowledgement comes as [onNodeResetStatus].
  Future<void> nodeReset(int node) => methods.invokeMethod('deprovision', {'unicastAddress': node});

  /// Generic OnOff Set (acknowledged) with transition 0 and delay 0; [tid] is the transaction id
  /// (C-10.2: low byte of the provisioner's sequence number, new for every send including a retry).
  Future<void> onOffSet(int address, bool on, int tid) => methods.invokeMethod('sendGenericOnOffSet', {
        'address': address,
        'value': on,
        'sequenceNumber': tid,
        'keyIndex': 0,
        'transitionStep': 0,
        'transitionResolution': 0,
        'delay': 0,
      });

  Future<void> onOffGet(int address) => methods.invokeMethod('sendGenericOnOffGet', {'address': address, 'keyIndex': 0});

  /// Generic Level Set (acknowledged), [level] int16, transition 0 and delay 0. The native side takes
  /// the TID from the provisioner's sequence number itself.
  Future<void> levelSet(int address, int level) => methods.invokeMethod('sendGenericLevelSet', {
        'address': address,
        'level': level,
        'keyIndex': 0,
        'transitionStep': 0,
        'transitionResolution': 0,
        'delay': 0,
      });

  Future<void> levelGet(int address) => methods.invokeMethod('sendGenericLevelGet', {'address': address, 'keyIndex': 0});

  /// Vendor model message to [address] (element 0 of a KIPL node for the DP model). [opcode] is the first
  /// opcode byte, 0xC0..0xFF; the company id goes into opcode bytes 2-3. The answer arrives as
  /// [onVendorMessage].
  Future<void> vendorSend(int address, int opcode, List<int> params,
      {int companyId = kiplCompanyId, int modelId = kiplVendorModelId, bool acknowledged = true}) {
    if (opcode < 0xC0 || opcode > 0xFF) {
      return Future<void>.error(ArgumentError.value(opcode, 'opcode', 'a vendor opcode byte is 0xC0..0xFF'));
    }
    return methods.invokeMethod('sendVendorModelMessage', {
      'address': address,
      'companyId': companyId,
      'modelId': modelId,
      'opcode': opcode,
      'parameters': Uint8List.fromList(params),
      'acknowledged': acknowledged,
      'keyIndex': 0,
    });
  }

  // ---- 0.13.0+kipl2: subscriptions, any SIG message, Scene and Sensor messages

  /// Config Model Subscription Add of [groupAddress] to [modelId] on [elementAddress]. The native side
  /// sends it to the node that owns the element (error NOT_FOUND when none does). The answer comes as
  /// [onSubscriptionStatus]; no hidden subscription here (the DooZ sendConfigModelSubscriptionAdd of
  /// MeshManagerApi waits with a firstWhere that never times out).
  Future<void> modelSubscriptionAdd(int elementAddress, int groupAddress, int modelId) =>
      methods.invokeMethod('sendConfigModelSubscriptionAdd', {
        'elementAddress': elementAddress,
        'subscriptionAddress': groupAddress,
        'modelIdentifier': modelId,
      });

  /// 0.13.0+kipl4: Config Model Subscription Delete of [groupAddress] from [modelId] on [elementAddress] (16-bit
  /// SIG id or 32-bit vendor id). Fire-only like [modelSubscriptionAdd]: the answer comes as [onSubscriptionStatus]
  /// (its subscriptionAddress is the deleted one); error NOT_FOUND when no node owns the element. iOS: the Swift
  /// side sends no status code and no answer at all for a group it does not know - not used there (the app marks
  /// the room link "not supported on iOS").
  Future<void> modelSubscriptionDelete(int elementAddress, int groupAddress, int modelId) =>
      methods.invokeMethod('sendConfigModelSubscriptionDelete', {
        'elementAddress': elementAddress,
        'subscriptionAddress': groupAddress,
        'modelIdentifier': modelId,
      });

  /// 0.13.0+kipl4 (review fix L-2): Config Model Subscription Overwrite (0x801E) - [modelId]'s list on
  /// [elementAddress] is exactly [groupAddress] afterwards (the node clears it first). Fire-only: the answer comes as
  /// [onSubscriptionStatus] with [groupAddress]; error NOT_FOUND when no node owns the element. Android only (as the
  /// Delete).
  Future<void> modelSubscriptionOverwrite(int elementAddress, int groupAddress, int modelId) =>
      methods.invokeMethod('sendConfigModelSubscriptionOverwrite', {
        'elementAddress': elementAddress,
        'subscriptionAddress': groupAddress,
        'modelIdentifier': modelId,
      });

  /// 0.13.0+kipl4 (review fix L-2): Config Model Subscription Delete All (0x801D) - [modelId]'s list on
  /// [elementAddress] is empty afterwards. Fire-only: the answer comes as [onSubscriptionStatus] with the unassigned
  /// address 0x0000; error NOT_FOUND when no node owns the element. Android only (as the Delete).
  Future<void> modelSubscriptionDeleteAll(int elementAddress, int modelId) =>
      methods.invokeMethod('sendConfigModelSubscriptionDeleteAll', {
        'elementAddress': elementAddress,
        'modelIdentifier': modelId,
      });

  /// Any SIG model message: [opcode] 0x00..0x7E or 0x8000..0x83FF, [params] built by the caller, sent
  /// with AppKey [keyIndex] to [address] (unicast or group). Scene and Sensor statuses come back as
  /// [onSigStatus].
  Future<void> sigSend(int address, int opcode, List<int> params, {int keyIndex = 0}) {
    if (!KiplSigOpcodes.isSendable(opcode)) {
      return Future<void>.error(ArgumentError.value(opcode, 'opcode', 'not a 1- or 2-octet SIG opcode'));
    }
    return methods.invokeMethod('sendSigModelMessage', {
      'address': address,
      'opcode': opcode,
      'parameters': Uint8List.fromList([for (final b in params) b & 0xFF]),
      'keyIndex': keyIndex,
    });
  }

  /// Scene Get (no parameters) -> Scene Status.
  Future<void> sceneGet(int address) => sigSend(address, KiplSigOpcodes.sceneGet, const []);

  /// Scene Register Get (no parameters) -> Scene Register Status.
  Future<void> sceneRegisterGet(int address) => sigSend(address, KiplSigOpcodes.sceneRegisterGet, const []);

  /// Scene Store [scene] (1..0xFFFF); acknowledged -> Scene Register Status.
  Future<void> sceneStore(int address, int scene, {bool acknowledged = true}) => sigSend(address,
      acknowledged ? KiplSigOpcodes.sceneStore : KiplSigOpcodes.sceneStoreUnacknowledged, sceneStoreParams(scene));

  /// Scene Delete [scene]; acknowledged -> Scene Register Status.
  Future<void> sceneDelete(int address, int scene, {bool acknowledged = true}) => sigSend(address,
      acknowledged ? KiplSigOpcodes.sceneDelete : KiplSigOpcodes.sceneDeleteUnacknowledged, sceneStoreParams(scene));

  /// Scene Recall [scene] with transaction id [tid]; [transitionTime] (Generic Default Transition Time
  /// format) and [delay] (5 ms steps) go together or not at all. Acknowledged -> Scene Status.
  Future<void> sceneRecall(int address, int scene, int tid,
          {bool acknowledged = true, int? transitionTime, int? delay}) =>
      sigSend(address, acknowledged ? KiplSigOpcodes.sceneRecall : KiplSigOpcodes.sceneRecallUnacknowledged,
          sceneRecallParams(scene, tid, transitionTime: transitionTime, delay: delay));

  /// Sensor Get, all properties or [propertyId] -> Sensor Status.
  Future<void> sensorGet(int address, [int? propertyId]) =>
      sigSend(address, KiplSigOpcodes.sensorGet, propertyId == null ? const [] : _le16(propertyId));

  /// Sensor Descriptor Get, all or [propertyId] -> Sensor Descriptor Status.
  Future<void> sensorDescriptorGet(int address, [int? propertyId]) =>
      sigSend(address, KiplSigOpcodes.sensorDescriptorGet, propertyId == null ? const [] : _le16(propertyId));

  /// Sensor Cadence Get [propertyId] -> Sensor Cadence Status.
  Future<void> sensorCadenceGet(int address, int propertyId) =>
      sigSend(address, KiplSigOpcodes.sensorCadenceGet, _le16(propertyId));

  /// Sensor Cadence Set: [cadence] = the whole parameter block (property id first), built by the app.
  /// Acknowledged -> Sensor Cadence Status.
  Future<void> sensorCadenceSet(int address, List<int> cadence, {bool acknowledged = true}) => sigSend(address,
      acknowledged ? KiplSigOpcodes.sensorCadenceSet : KiplSigOpcodes.sensorCadenceSetUnacknowledged, cadence);

  /// Sensor Settings Get [propertyId] -> Sensor Settings Status.
  Future<void> sensorSettingsGet(int address, int propertyId) =>
      sigSend(address, KiplSigOpcodes.sensorSettingsGet, _le16(propertyId));

  /// Scene Store / Delete parameters: Scene Number (2, little endian).
  static List<int> sceneStoreParams(int scene) {
    if (scene < 1 || scene > 0xFFFF) throw ArgumentError.value(scene, 'scene', 'scene numbers are 0x0001..0xFFFF');
    return _le16(scene);
  }

  /// Scene Recall parameters: Scene Number (2), TID (1), [Transition Time (1), Delay (1)].
  static List<int> sceneRecallParams(int scene, int tid, {int? transitionTime, int? delay}) {
    final params = [...sceneStoreParams(scene), tid & 0xFF];
    if (transitionTime != null || delay != null) params.addAll([(transitionTime ?? 0) & 0xFF, (delay ?? 0) & 0xFF]);
    return params;
  }

  // ---- node data as stored by the native library

  /// Composition Data page 0 header of the node [uuid]: `{cid, pid, vid, crpl, elementCount}`;
  /// a value is null while the library has no composition for the node.
  Future<Map<String, int?>> compositionHeader(String uuid) async {
    final raw = await _nodeChannel(uuid).invokeMethod<Map>('compositionHeader');
    final header = <String, int?>{};
    for (final key in const ['cid', 'pid', 'vid', 'crpl', 'elementCount']) {
      final value = raw == null ? null : raw[key];
      header[key] = value is int ? value : null;
    }
    return header;
  }

  /// The elements of the node [uuid] as raw maps: `{key, address, name, locationDescriptor, models}`,
  /// each model `{key, modelId, subscribedAddresses, boundAppKey, publishAddress}` (publishAddress 0 = none).
  Future<List<Map>> rawElements(String uuid) async {
    final raw = await _nodeChannel(uuid).invokeMethod<List>('elements');
    if (raw == null) return <Map>[];
    return raw.whereType<Map>().map(_stringKeyed).toList();
  }

  static MethodChannel _nodeChannel(String uuid) => MethodChannel('$namespace/provisioned_mesh_node/$uuid/methods');

  /// Converts the codec's Map<Object?, Object?> (and the nested model maps) to String-keyed maps.
  static Map<String, dynamic> _stringKeyed(Map m) {
    final out = <String, dynamic>{};
    m.forEach((k, v) {
      if (v is List) {
        out['$k'] = v.map((x) => x is Map ? _stringKeyed(x) : x).toList();
      } else if (v is Map) {
        out['$k'] = _stringKeyed(v);
      } else {
        out['$k'] = v;
      }
    });
    return out;
  }

  // ---- matching

  /// Waits for the first event of [stream] that [match]es, or null after [timeout].
  /// The subscription is always cancelled, and errors on the stream are ignored.
  /// Call it BEFORE sending the request whose answer it waits for.
  static Future<T?> waitFor<T>(Stream<T> stream, bool Function(T) match, Duration timeout) async {
    final done = Completer<T?>();
    final sub = stream.listen((e) {
      if (!done.isCompleted && match(e)) done.complete(e);
    }, onError: (Object _) {});
    final timer = Timer(timeout, () {
      if (!done.isCompleted) done.complete(null);
    });
    final result = await done.future;
    timer.cancel();
    await sub.cancel();
    return result;
  }
}
