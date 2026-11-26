// mesh_requests.dart - Lumflux Swift 1.1.0 (V0.6.0): one mesh request, one answer.
//
// MeshRequests is everything the node configurator, the command engine and the link session ask of
// the radio (design 4.4, 4.6, 4.7):
//   - node data the phone's mesh database already holds (no radio): unicast, elements, header;
//   - single-attempt requests: subscribe to the answer FIRST, then send, then wait. The result is the
//     answer, or null when nothing matched within the timeout. Retries, quiet gaps and the meaning of
//     a status code belong to the caller (C-10.1);
//   - fire-only sends whose answers arrive on the two streams (element statuses, vendor messages).
//
// 1.2.0 (TRF-02 Input Node, mesh scenes): vendorRequest / sendVendor (any vendor opcode and model, e.g.
// the Input Node's "Input Config" 0x02E50002), sigRequest / sendSig (Scene and Sensor messages with
// app-built parameters), subscriptionAdd, and the stream of Scene / Sensor statuses (sigStatuses).
//
// The interface is pure Dart, so the logic above it runs in `flutter test` against a fake.
// PluginMeshRequests implements it on nordic_nrf_mesh 0.13.0+kipl2 (contract C-11 + 1.2.0 additions).
// Lumflux Swift 1.2.1 (review_lumflux B3): ownAddress() survives a provisioner without a unicast address in
// the network (plugin 0.13.0+kipl3 reads it as 0).
// Lumflux Swift 1.4.0 (V080_design.md C-80.5, C-80.7): subscriptionDelete, for the room link (plugin 0.13.0+kipl4,
// KiplMeshCommands.modelSubscriptionDelete) - the room group leaves a board that moved out of the room.
// 1.4.0 review fix (review_apps_080 L-2): subscriptionOverwrite (0x801E) and subscriptionDeleteAll (0x801D) - the
// vendor DP model's list is SET to the room group, or emptied, instead of being added to and taken from.
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-3): publicationSet takes the Publish Retransmit count
// (default [kPublishRetransmitCount] = 0) and its reply carries the count the node echoed.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'input_node_contract.dart' show kInputVendorModelId;
import 'kipl_contract.dart';
import 'kipl_level_map.dart';

/// Log sink of the mesh modules: (tag, message). The app passes its debug log.
typedef MeshLogger = void Function(String tag, String message);

/// The default logger: drops everything.
void meshLogNothing(String tag, String message) {}

/// "0x0012" - addresses and ids in log lines.
String meshHex(int value, [int digits = 4]) =>
    value < 0 ? '$value' : '0x${value.toRadixString(16).toUpperCase().padLeft(digits, '0')}';

/// Thrown by a request or a send while there is no proxy link: nothing was sent.
class MeshLinkDownException implements Exception {
  const MeshLinkDownException([this.message = 'no proxy link']);

  final String message;

  @override
  String toString() => 'MeshLinkDownException: $message';
}

/// Which Generic status an element sent.
enum MeshStatusKind { onOff, level }

/// A Generic OnOff Status or Generic Level Status received from an element (an answer to a Set or
/// Get, or a publication after a key press).
class MeshElementStatus {
  const MeshElementStatus.onOff(this.source, bool value)
      : kind = MeshStatusKind.onOff,
        onOff = value,
        level = null;

  const MeshElementStatus.level(this.source, int value)
      : kind = MeshStatusKind.level,
        onOff = null,
        level = value;

  /// Unicast address of the element that sent the status.
  final int source;

  final MeshStatusKind kind;

  /// Present OnOff state (kind onOff only).
  final bool? onOff;

  /// Present level, int16 (kind level only).
  final int? level;

  @override
  String toString() => kind == MeshStatusKind.onOff
      ? 'OnOff Status from ${meshHex(source)}: ${onOff! ? 'ON' : 'OFF'}'
      : 'Level Status from ${meshHex(source)}: $level';
}

/// A KIPL vendor message received from a node (C-8): the first opcode byte and the parameters.
class MeshVendorMessage {
  const MeshVendorMessage(this.source, this.opcode, this.parameters, {this.companyId = kKiplCompanyId});

  /// Unicast address of the sender (element 0 of a KIPL node).
  final int source;

  /// First opcode byte, e.g. 0xC6 MAP STATUS.
  final int opcode;

  final int companyId;

  /// The bytes after the 3-byte opcode.
  final List<int> parameters;

  @override
  String toString() => 'vendor ${meshHex(opcode, 2)} from ${meshHex(source)} (${parameters.length} B)';
}

/// 1.2.0: a Scene or Sensor status from an element (plugin event onSigModelStatus): opcode + raw
/// parameters, decoded by scene_codec.dart / sensor_data.dart.
class MeshSigStatus {
  const MeshSigStatus(this.source, this.opcode, this.parameters, {this.destination = -1});

  /// Unicast address of the element that sent it.
  final int source;

  /// 1- or 2-octet SIG opcode (0x52 Sensor Status, 0x8245 Scene Register Status, ...).
  final int opcode;

  final List<int> parameters;

  /// This phone's unicast or a group; -1 when unknown.
  final int destination;

  @override
  String toString() => 'SIG status ${meshHex(opcode)} from ${meshHex(source)} (${parameters.length} B)';
}

/// The answer to a Config Model Publication Set.
class MeshPublicationReply {
  const MeshPublicationReply(this.statusCode, this.publishAddress, {this.retransmitCount = -1});

  /// 0x00 = success.
  final int statusCode;

  /// The publish address the node echoed (C-10.1: success needs it to be this phone's unicast).
  final int publishAddress;

  /// 1.9.0 (L-3): the Publish Retransmit count the node echoed; -1 when the plugin did not say (iOS).
  final int retransmitCount;

  bool get isSuccess => statusCode == kStatusSuccess;

  @override
  String toString() => 'Publication Status ${meshHex(statusCode, 2)} publish ${meshHex(publishAddress)}'
      '${retransmitCount < 0 ? '' : ' retransmit $retransmitCount'}';
}

/// What the mesh modules need from the radio. See the file header.
abstract class MeshRequests {
  // ---- node data held by the phone's mesh database (no radio) ---------------------------------

  /// The primary unicast address of node [uuid], or null when the network does not know the node.
  Future<int?> nodeUnicast(String uuid);

  /// The node's elements as the plugin reports them (`{address, locationDescriptor, models:
  /// [{modelId, publishAddress, ...}]}`); empty while the phone has no composition for it.
  Future<List<Map>> rawElements(String uuid);

  /// Composition Data page 0 header `{cid, pid, vid, crpl, elementCount}`; values null while unknown.
  Future<Map<String, int?>> compositionHeader(String uuid);

  /// This phone's provisioner unicast address (the publish address of C-10.1), or null.
  Future<int?> ownAddress();

  /// A transaction id for a Generic OnOff Set: the low byte of the provisioner's sequence number
  /// (C-10.2). Ask again for every send, a retry included.
  Future<int> transactionId();

  // ---- single attempts: null = no matching answer within [timeout] ------------------------------

  /// Config Composition Data Get page 0 to [node]; true when a Composition Data Status from [node]
  /// arrived (the library then holds the composition).
  Future<bool?> compositionDataGet(int node, Duration timeout);

  /// Config AppKey Add (NetKey 0, AppKey 0) to [node]; the status code of the AppKey Status.
  Future<int?> appKeyAdd(int node, Duration timeout);

  /// Config Model App Bind of AppKey 0 to [modelId] on [elementAddress] of [node]; the status code.
  /// Matched by element address + model id.
  Future<int?> modelAppBind(int node, int elementAddress, int modelId, Duration timeout);

  /// Config Model Publication Set of [modelId] on [elementAddress] of [node] to [publishAddress]
  /// with the C-10.1 parameters. Matched by element address + model id. 1.9.0 (L-3): [retransmitCount] is the
  /// Publish Retransmit count (interval steps 0).
  Future<MeshPublicationReply?> publicationSet(
      int node, int elementAddress, int modelId, int publishAddress, Duration timeout,
      {int retransmitCount = kPublishRetransmitCount});

  /// 0xC5 MAP GET [page] to [node]; the parameters of the matching 0xC6 MAP STATUS.
  Future<List<int>?> mapGet(int node, int page, Duration timeout);

  /// 0xC7 STATES GET [page] to [node]; the parameters of the matching 0xC8 STATES STATUS.
  Future<List<int>?> statesGet(int node, int page, Duration timeout);

  /// Generic OnOff Get to [address]; the present state.
  Future<bool?> onOffGet(int address, Duration timeout);

  /// Generic Level Get to [address]; the present level (int16).
  Future<int?> levelGet(int address, Duration timeout);

  /// Config Node Reset to [node]; true when the Node Reset Status arrived.
  Future<bool?> nodeReset(int node, Duration timeout);

  // ---- fire-only sends: the answers arrive on [elementStatuses] / [vendorMessages] ---------------

  /// Acknowledged Generic OnOff Set, transition 0, delay 0.
  Future<void> sendOnOffSet(int address, bool on, int tid);

  /// Acknowledged Generic Level Set, transition 0, delay 0 (the plugin picks the TID itself).
  Future<void> sendLevelSet(int address, int level);

  /// Generic OnOff Get.
  Future<void> sendOnOffGet(int address);

  /// 0xC7 STATES GET.
  Future<void> sendStatesGet(int node, int page);

  // ---- 1.2.0: Input Node vendor model, Scene / Sensor messages, subscriptions --------------------

  /// One attempt of a vendor request: [opcode] (first opcode byte) with [params] to [node] (company
  /// 0x02E5, vendor model [modelId]); the parameters of the first vendor message [answerOpcode] from
  /// [node] that passes [match], or null after [timeout].
  Future<List<int>?> vendorRequest(int node, int opcode, List<int> params,
      {required int answerOpcode,
      bool Function(List<int> params)? match,
      required Duration timeout,
      int modelId = kInputVendorModelId});

  /// A vendor message without waiting (its answer, if any, arrives on [vendorMessages]).
  Future<void> sendVendor(int address, int opcode, List<int> params,
      {int modelId = kInputVendorModelId, bool acknowledged = true});

  /// One attempt of a SIG request: [opcode] with [params] to the element [address]; the first status
  /// [answerOpcode] from [address] that passes [match], or null after [timeout].
  Future<MeshSigStatus?> sigRequest(int address, int opcode, List<int> params,
      {required int answerOpcode, bool Function(MeshSigStatus status)? match, required Duration timeout});

  /// A SIG message without waiting (unicast or group; statuses arrive on [sigStatuses]).
  Future<void> sendSig(int address, int opcode, List<int> params);

  /// Config Model Subscription Add of [groupAddress] to [modelId] on [elementAddress] of [node]; the
  /// status code of the Subscription Status (matched by element, model and group).
  Future<int?> subscriptionAdd(int node, int elementAddress, int modelId, int groupAddress, Duration timeout);

  /// 1.4.0: Config Model Subscription Delete of [groupAddress] from [modelId] on [elementAddress] of [node]; the
  /// status code of the Subscription Status (matched by element, model and group, as [subscriptionAdd]).
  Future<int?> subscriptionDelete(int node, int elementAddress, int modelId, int groupAddress, Duration timeout);

  /// 1.4.0 review fix (L-2): Config Model Subscription Overwrite - [modelId]'s list on [elementAddress] of [node] is
  /// exactly [groupAddress] afterwards; the status code (matched by element, model and group).
  Future<int?> subscriptionOverwrite(int node, int elementAddress, int modelId, int groupAddress, Duration timeout);

  /// 1.4.0 review fix (L-2): Config Model Subscription Delete All - [modelId]'s list on [elementAddress] of [node] is
  /// empty afterwards; the status code (its status carries the unassigned address 0x0000).
  Future<int?> subscriptionDeleteAll(int node, int elementAddress, int modelId, Duration timeout);

  // ---- everything the nodes send to this phone --------------------------------------------------

  /// Generic OnOff and Level statuses (answers and publications). A broadcast stream.
  Stream<MeshElementStatus> get elementStatuses;

  /// KIPL vendor messages (MAP, STATES, DP STATUS; the Input Node's STATUS and EVENT_NOTIFY messages).
  /// A broadcast stream.
  Stream<MeshVendorMessage> get vendorMessages;

  /// 1.2.0: Scene and Sensor statuses (answers and publications). A broadcast stream.
  Stream<MeshSigStatus> get sigStatuses;
}

// =================================================================================================
// The plugin implementation
// =================================================================================================

/// [MeshRequests] on nordic_nrf_mesh 0.13.0+kipl1 ([KiplMeshCommands], contract C-11).
///
/// - Every single-attempt request subscribes to its answer before it sends (design 4.6), and
///   requests to one destination run one at a time (the library keeps one message state per
///   destination, BaseMeshMessageHandler.java:148).
/// - While [linkUp] says there is no proxy link, requests and sends throw [MeshLinkDownException]
///   and nothing is handed to the library.
/// - A send the plugin refuses (PlatformException, MissingPluginException) is logged and counts as
///   "no answer" at once.
class PluginMeshRequests implements MeshRequests {
  PluginMeshRequests(
    this.api, {
    KiplMeshCommands? commands,
    this.log = meshLogNothing,
    this.linkUp,
    this.ownAddressLookup,
  }) : kipl = commands ?? KiplMeshCommands(api);

  final MeshManagerApi api;
  final KiplMeshCommands kipl;
  final MeshLogger log;

  /// True while a proxy link is up (the app passes `() => meshLink.isConnected`). Null = always.
  bool Function()? linkUp;

  /// Replaces the provisioner lookup of [ownAddress] (tests; an app with a fixed address).
  final Future<int?> Function()? ownAddressLookup;

  /// Per destination address: the end of its request chain.
  final Map<int, Future<void>> _tails = {};

  /// The plugin's own spelling of each node UUID, by normalised UUID.
  final Map<String, String> _uuids = {};

  int? _ownAddress;
  String? _ownAddressNetwork;

  /// Forgets the cached provisioner address (after a network import or a provisioner change).
  void forgetOwnAddress() {
    _ownAddress = null;
    _ownAddressNetwork = null;
  }

  // ---- node data ---------------------------------------------------------------------------------

  Future<ProvisionedMeshNode?> _node(String uuid) async {
    final network = api.meshNetwork;
    if (network == null) return null;
    final key = normalizeNodeUuid(uuid);
    for (final node in await network.nodes) {
      if (normalizeNodeUuid(node.uuid) == key) {
        _uuids[key] = node.uuid;
        return node;
      }
    }
    return null;
  }

  Future<String> _pluginUuid(String uuid) async {
    final known = _uuids[normalizeNodeUuid(uuid)];
    if (known != null) return known;
    return (await _node(uuid))?.uuid ?? uuid;
  }

  @override
  Future<int?> nodeUnicast(String uuid) async {
    try {
      final node = await _node(uuid);
      return node == null ? null : await node.unicastAddress;
    } catch (e) {
      log('MESH', 'unicast of node $uuid: $e');
      return null;
    }
  }

  @override
  Future<List<Map>> rawElements(String uuid) async {
    try {
      return await kipl.rawElements(await _pluginUuid(uuid));
    } catch (e) {
      log('MESH', 'elements of node $uuid: $e');
      return const [];
    }
  }

  @override
  Future<Map<String, int?>> compositionHeader(String uuid) async {
    try {
      return await kipl.compositionHeader(await _pluginUuid(uuid));
    } catch (e) {
      log('MESH', 'composition header of node $uuid: $e');
      return const {'cid': null, 'pid': null, 'vid': null, 'crpl': null, 'elementCount': null};
    }
  }

  @override
  Future<int?> ownAddress() async {
    final lookup = ownAddressLookup;
    if (lookup != null) return lookup();
    final network = api.meshNetwork;
    if (network == null) return null;
    if (_ownAddress != null && _ownAddressNetwork == network.id) return _ownAddress;
    try {
      final selected = await network.selectedProvisionerUuid();
      final provisioners = await network.provisioners;
      Provisioner? chosen;
      for (final p in provisioners) {
        if (p.provisionerUuid == selected) chosen = p;
      }
      for (final p in provisioners) {
        if (chosen == null && p.lastSelected) chosen = p;
      }
      if (chosen == null && provisioners.isNotEmpty) chosen = provisioners.first;
      // 1.2.1 (review_lumflux B3): plugin 0.13.0+kipl3 reads a provisioner without a unicast address (e.g. one
      // of an imported nRF Mesh network) as 0 instead of failing the whole list - which made this null, every
      // publication skipped and every Set "failed". Address 0 is "none": only this phone's own provisioner
      // counts, the library sends with it.
      final address = chosen?.provisionerAddress;
      if (address == null || address == 0) {
        log('MESH', 'this phone\'s provisioner ${chosen?.provisionerName ?? '-'} has no unicast address');
        return null;
      }
      _ownAddress = address;
      _ownAddressNetwork = network.id;
      return _ownAddress;
    } catch (e) {
      log('MESH', 'provisioner address: $e');
      return null;
    }
  }

  @override
  Future<int> transactionId() async {
    final own = await ownAddress();
    if (own == null) throw StateError('no provisioner in the mesh network');
    // MeshManagerApi.getSequenceNumber(node) does the same after looking the node up again
    final seq = await KiplMeshCommands.methods.invokeMethod<int>('getSequenceNumberForAddress', {'address': own});
    return (seq ?? 0) & 0xFF;
  }

  // ---- single attempts -----------------------------------------------------------------------------

  @override
  Future<bool?> compositionDataGet(int node, Duration timeout) => _request<ConfigCompositionDataStatusData, bool>(
        what: 'Composition Data Get to ${meshHex(node)}',
        destination: node,
        answers: kipl.onCompositionDataStatus,
        match: (s) => s.source == node,
        result: (_) => true,
        send: () => kipl.compositionDataGet(node),
        timeout: timeout,
      );

  @override
  Future<int?> appKeyAdd(int node, Duration timeout) => _request<KiplAppKeyStatus, int>(
        what: 'AppKey Add to ${meshHex(node)}',
        destination: node,
        answers: kipl.onAppKeyStatus,
        match: (s) => s.source == node,
        result: (s) => s.statusCode,
        send: () => kipl.appKeyAdd(node),
        timeout: timeout,
      );

  @override
  Future<int?> modelAppBind(int node, int elementAddress, int modelId, Duration timeout) =>
      _request<KiplModelAppStatus, int>(
        what: 'Model App Bind ${meshHex(elementAddress)}/${meshHex(modelId)}',
        destination: node,
        answers: kipl.onModelAppStatus,
        match: (s) => s.elementAddress == elementAddress && s.modelId == modelId,
        result: (s) => s.statusCode,
        send: () => kipl.modelAppBind(node, elementAddress, modelId),
        timeout: timeout,
      );

  @override
  Future<MeshPublicationReply?> publicationSet(
          int node, int elementAddress, int modelId, int publishAddress, Duration timeout,
          {int retransmitCount = kPublishRetransmitCount}) =>
      _request<KiplPublicationStatus, MeshPublicationReply>(
        what: 'Publication Set ${meshHex(elementAddress)}/${meshHex(modelId)} -> ${meshHex(publishAddress)}'
            ' retransmit $retransmitCount',
        destination: node,
        answers: kipl.onPublicationStatus,
        match: (s) => s.elementAddress == elementAddress && s.modelId == modelId,
        result: (s) => MeshPublicationReply(s.statusCode, s.publishAddress, retransmitCount: s.retransmitCount),
        send: () => kipl.modelPublicationSet(elementAddress, publishAddress, modelId,
            retransmitCount: retransmitCount, retransmitIntervalSteps: kPublishRetransmitIntervalSteps),
        timeout: timeout,
      );

  @override
  Future<List<int>?> mapGet(int node, int page, Duration timeout) => _request<KiplVendorMessage, List<int>>(
        what: 'MAP GET page $page to ${meshHex(node)}',
        destination: node,
        answers: kipl.onVendorMessage,
        match: (m) =>
            m.source == node &&
            m.companyId == kKiplCompanyId &&
            m.opcode == kOpMapStatus &&
            m.parameters.length >= 2 &&
            m.parameters[1] == page,
        result: (m) => m.parameters,
        send: () => kipl.vendorSend(node, kOpMapGet, [page & 0xFF]),
        timeout: timeout,
      );

  @override
  Future<List<int>?> statesGet(int node, int page, Duration timeout) => _request<KiplVendorMessage, List<int>>(
        what: 'STATES GET page $page to ${meshHex(node)}',
        destination: node,
        answers: kipl.onVendorMessage,
        match: (m) =>
            m.source == node &&
            m.companyId == kKiplCompanyId &&
            m.opcode == kOpStatesStatus &&
            m.parameters.isNotEmpty &&
            m.parameters[0] == page,
        result: (m) => m.parameters,
        send: () => kipl.vendorSend(node, kOpStatesGet, [page & 0xFF]),
        timeout: timeout,
      );

  @override
  Future<bool?> onOffGet(int address, Duration timeout) => _request<GenericOnOffStatusData, bool>(
        what: 'OnOff Get to ${meshHex(address)}',
        destination: address,
        answers: kipl.onOnOffStatus,
        match: (s) => s.source == address,
        result: (s) => s.presentState,
        send: () => kipl.onOffGet(address),
        timeout: timeout,
      );

  @override
  Future<int?> levelGet(int address, Duration timeout) => _request<GenericLevelStatusData, int>(
        what: 'Level Get to ${meshHex(address)}',
        destination: address,
        answers: kipl.onLevelStatus,
        match: (s) => s.source == address,
        result: (s) => _int16(s.level),
        send: () => kipl.levelGet(address),
        timeout: timeout,
      );

  @override
  Future<bool?> nodeReset(int node, Duration timeout) => _request<KiplNodeResetStatus, bool>(
        what: 'Node Reset to ${meshHex(node)}',
        destination: node,
        answers: kipl.onNodeResetStatus,
        match: (s) => s.source == node,
        result: (_) => true,
        send: () async {
          // C-11: 'deprovision' answers true (Config Node Reset sent), false (the send failed) or
          // NOT_FOUND. KiplMeshCommands.nodeReset drops that answer, so the same call is made here
          // to tell "not sent" (no answer at once) from "sent, wait for the status".
          final sent = await KiplMeshCommands.methods.invokeMethod<Object?>('deprovision', {'unicastAddress': node});
          if (sent == false) throw StateError('the library could not send Config Node Reset');
        },
        timeout: timeout,
      );

  // ---- fire-only sends -----------------------------------------------------------------------------

  @override
  Future<void> sendOnOffSet(int address, bool on, int tid) async {
    _checkLink();
    await kipl.onOffSet(address, on, tid & 0xFF);
  }

  @override
  Future<void> sendLevelSet(int address, int level) async {
    _checkLink();
    await kipl.levelSet(address, level.clamp(kLevelMin, kLevelMax));
  }

  @override
  Future<void> sendOnOffGet(int address) async {
    _checkLink();
    await kipl.onOffGet(address);
  }

  @override
  Future<void> sendStatesGet(int node, int page) async {
    _checkLink();
    await kipl.vendorSend(node, kOpStatesGet, [page & 0xFF]);
  }

  // ---- 1.2.0 -----------------------------------------------------------------------------------------

  @override
  Future<List<int>?> vendorRequest(int node, int opcode, List<int> params,
          {required int answerOpcode,
          bool Function(List<int> params)? match,
          required Duration timeout,
          int modelId = kInputVendorModelId}) =>
      _request<KiplVendorMessage, List<int>>(
        what: 'vendor ${meshHex(opcode, 2)} to ${meshHex(node)}',
        destination: node,
        answers: kipl.onVendorMessage,
        match: (m) =>
            m.source == node &&
            m.companyId == kKiplCompanyId &&
            m.opcode == answerOpcode &&
            (match == null || match(m.parameters)),
        result: (m) => m.parameters,
        send: () => kipl.vendorSend(node, opcode, params, modelId: modelId),
        timeout: timeout,
      );

  @override
  Future<void> sendVendor(int address, int opcode, List<int> params,
      {int modelId = kInputVendorModelId, bool acknowledged = true}) async {
    _checkLink();
    await kipl.vendorSend(address, opcode, params, modelId: modelId, acknowledged: acknowledged);
  }

  @override
  Future<MeshSigStatus?> sigRequest(int address, int opcode, List<int> params,
          {required int answerOpcode, bool Function(MeshSigStatus status)? match, required Duration timeout}) =>
      _request<KiplSigStatus, MeshSigStatus>(
        what: 'SIG ${meshHex(opcode)} to ${meshHex(address)}',
        destination: address,
        answers: kipl.onSigStatus,
        match: (s) => s.source == address && s.opcode == answerOpcode && (match == null || match(_sig(s))),
        result: _sig,
        send: () => kipl.sigSend(address, opcode, params),
        timeout: timeout,
      );

  @override
  Future<void> sendSig(int address, int opcode, List<int> params) async {
    _checkLink();
    await kipl.sigSend(address, opcode, params);
  }

  @override
  Future<int?> subscriptionAdd(int node, int elementAddress, int modelId, int groupAddress, Duration timeout) =>
      _request<KiplSubscriptionStatus, int>(
        what: 'Subscription Add ${meshHex(elementAddress)}/${meshHex(modelId)} + ${meshHex(groupAddress)}',
        destination: node,
        answers: kipl.onSubscriptionStatus,
        match: (s) =>
            s.elementAddress == elementAddress && s.modelId == modelId && s.subscriptionAddress == groupAddress,
        result: (s) => s.statusCode,
        send: () => kipl.modelSubscriptionAdd(elementAddress, groupAddress, modelId),
        timeout: timeout,
      );

  // 1.4.0: the Subscription Status of a Delete echoes the deleted address (Mesh Profile 4.3.2.26), so the match is
  // that of the Add; requests to one node run one at a time, so the library files it under the Delete
  @override
  Future<int?> subscriptionDelete(int node, int elementAddress, int modelId, int groupAddress, Duration timeout) =>
      _request<KiplSubscriptionStatus, int>(
        what: 'Subscription Delete ${meshHex(elementAddress)}/${meshHex(modelId)} - ${meshHex(groupAddress)}',
        destination: node,
        answers: kipl.onSubscriptionStatus,
        match: (s) =>
            s.elementAddress == elementAddress && s.modelId == modelId && s.subscriptionAddress == groupAddress,
        result: (s) => s.statusCode,
        send: () => kipl.modelSubscriptionDelete(elementAddress, groupAddress, modelId),
        timeout: timeout,
      );

  // review fix L-2: the status of an Overwrite carries the address the list now holds (Mesh Profile 4.3.2.26)
  @override
  Future<int?> subscriptionOverwrite(int node, int elementAddress, int modelId, int groupAddress, Duration timeout) =>
      _request<KiplSubscriptionStatus, int>(
        what: 'Subscription Overwrite ${meshHex(elementAddress)}/${meshHex(modelId)} = ${meshHex(groupAddress)}',
        destination: node,
        answers: kipl.onSubscriptionStatus,
        match: (s) =>
            s.elementAddress == elementAddress && s.modelId == modelId && s.subscriptionAddress == groupAddress,
        result: (s) => s.statusCode,
        send: () => kipl.modelSubscriptionOverwrite(elementAddress, groupAddress, modelId),
        timeout: timeout,
      );

  // review fix L-2: the status of a Delete All carries the unassigned address 0x0000 (ESP-IDF mod_sub_del_all);
  // no Add, Delete or Overwrite has that address, so the match cannot take another request's answer
  @override
  Future<int?> subscriptionDeleteAll(int node, int elementAddress, int modelId, Duration timeout) =>
      _request<KiplSubscriptionStatus, int>(
        what: 'Subscription Delete All ${meshHex(elementAddress)}/${meshHex(modelId)}',
        destination: node,
        answers: kipl.onSubscriptionStatus,
        match: (s) => s.elementAddress == elementAddress && s.modelId == modelId && s.subscriptionAddress == 0x0000,
        result: (s) => s.statusCode,
        send: () => kipl.modelSubscriptionDeleteAll(elementAddress, modelId),
        timeout: timeout,
      );

  static MeshSigStatus _sig(KiplSigStatus s) =>
      MeshSigStatus(s.source, s.opcode, s.parameters, destination: s.destination);

  // ---- streams -------------------------------------------------------------------------------------

  @override
  late final Stream<MeshElementStatus> elementStatuses = mergeBroadcast<MeshElementStatus>([
    kipl.onOnOffStatus.map((s) => MeshElementStatus.onOff(s.source, s.presentState)),
    kipl.onLevelStatus.map((s) => MeshElementStatus.level(s.source, _int16(s.level))),
  ]);

  // derived from the plugin's broadcast event stream, so it is a broadcast stream itself
  @override
  late final Stream<MeshVendorMessage> vendorMessages = kipl.onVendorMessage
      .where((m) => m.companyId == kKiplCompanyId)
      .map((m) => MeshVendorMessage(m.source, m.opcode, m.parameters, companyId: m.companyId));

  @override
  late final Stream<MeshSigStatus> sigStatuses = kipl.onSigStatus.map(_sig);

  // ---- internals -----------------------------------------------------------------------------------

  void _checkLink() {
    final up = linkUp;
    if (up != null && !up()) throw const MeshLinkDownException();
  }

  /// One attempt: (wait for the previous request to [destination]) -> subscribe -> send -> wait.
  Future<R?> _request<E, R>({
    required String what,
    required int destination,
    required Stream<E> answers,
    required bool Function(E) match,
    required R Function(E) result,
    required Future<void> Function() send,
    required Duration timeout,
  }) =>
      _serialised<R?>(destination, () async {
        _checkLink();
        final waiter = AnswerWaiter<E>(answers, match); // subscribed before the send
        try {
          await send();
        } catch (e) {
          waiter.cancel();
          if (e is MeshLinkDownException) rethrow;
          log('MESH', '$what: not sent ($e)');
          return null;
        }
        final answer = await waiter.wait(timeout);
        if (answer == null) {
          log('MESH', '$what: no answer within ${timeout.inMilliseconds} ms');
          return null;
        }
        return result(answer);
      });

  Future<T> _serialised<T>(int destination, Future<T> Function() body) async {
    final previous = _tails[destination];
    final gate = Completer<void>();
    _tails[destination] = gate.future;
    if (previous != null) await previous;
    try {
      return await body();
    } finally {
      gate.complete();
      if (identical(_tails[destination], gate.future)) _tails.remove(destination);
    }
  }
}

/// Level statuses may come as an unsigned 16-bit value; the app works with int16.
int _int16(int v) {
  final u = v & 0xFFFF;
  return u >= 0x8000 ? u - 0x10000 : u;
}

/// Waits for the first event of a stream that matches. It subscribes when it is created, so it
/// must be created BEFORE the request is sent; an answer that arrives during the send is kept.
class AnswerWaiter<E> {
  AnswerWaiter(Stream<E> stream, this._match) {
    _sub = stream.listen(_onEvent, onError: (Object _) {});
  }

  final bool Function(E) _match;
  late final StreamSubscription<E> _sub;
  final Completer<E?> _done = Completer<E?>();

  void _onEvent(E event) {
    if (!_done.isCompleted && _match(event)) _done.complete(event);
  }

  /// The matching event, or null after [timeout]. The subscription is cancelled either way.
  Future<E?> wait(Duration timeout) async {
    final timer = Timer(timeout, () {
      if (!_done.isCompleted) _done.complete(null);
    });
    final result = await _done.future;
    timer.cancel();
    _stop();
    return result;
  }

  /// Gives up without waiting.
  void cancel() {
    if (!_done.isCompleted) _done.complete(null);
    _stop();
  }

  // No event reaches the listener once cancel() was called; the Future cancel() returns only reports
  // the clean-up (a root-zone Future, which would resume the caller outside a test's fake time).
  void _stop() => unawaited(_sub.cancel());
}

/// One broadcast stream of every event of [sources]; it listens to them while it has listeners.
Stream<T> mergeBroadcast<T>(List<Stream<T>> sources) {
  final subs = <StreamSubscription<T>>[];
  late final StreamController<T> controller;
  controller = StreamController<T>.broadcast(
    onListen: () {
      for (final source in sources) {
        subs.add(source.listen(controller.add, onError: controller.addError));
      }
    },
    onCancel: () async {
      final list = List.of(subs);
      subs.clear();
      for (final s in list) {
        await s.cancel();
      }
    },
  );
  return controller.stream;
}

/// True when [e] means the device has no Mesh service (Android GATT cache) - used by the link.
bool isServiceNotFound(Object e) =>
    (e is BleManagerException && e.code == BleManagerFailureCode.serviceNotFound) ||
    (e is PlatformException && e.message?.toLowerCase().contains('service') == true);
