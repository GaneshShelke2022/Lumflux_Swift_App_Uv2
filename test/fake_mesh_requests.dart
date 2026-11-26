// fake_mesh_requests.dart - Lumflux Swift 1.1.0 (V0.6.0): a scripted MeshRequests for the MA-4 tests
// (node_configurator_test, command_engine_test, mesh_link_test).
//
// It plays one or more KIPL (or generic) nodes: every single-attempt request is answered after
// [FakeMeshRequests.answerDelay] with the node's data, unless a script says otherwise. A script is a
// queue of answers for one request key; a null entry means "no answer" (the fake then waits the
// request's full timeout and returns null, as PluginMeshRequests does).
//
// Every request and send is logged with its time (fake_async's elapsed time) in a compact text form,
// e.g. "bind 0011 1000", "mapGet 0010 p0", "publish 0012 1000 -> 0001", "onOffSet 0011 on".
//
// fix_lumflux: a node whose composition is not known yet reports the Nordic library's placeholder
// elements (R1), a silent node answers nothing (R2), and a MAP STATUS also arrives on the vendor
// stream, as with the plugin.
//
// 1.2.1 (final-1): a Subscription Status 0x00 is recorded in the node's elements ('subscribedAddresses'), as the
// library does; a node flashed with another firmware answers a Composition Data Get with [FakeNode.compositionOnGet],
// and the library then replaces its elements (subscriptions and publish addresses forgotten); the MAP header's
// firmware can be set ([FakeNode.setMapFirmware]).
//
// 1.4.0 (the room link): Subscription Delete ("unsubscribe <element> <model> - <group>", [FakeMeshRequests.
// onSubscriptionDelete]); a confirmed delete leaves the node's recorded subscriptions, as the library does.
//
// 1.4.0 review fix (review_apps_080 L-7): the node's OWN subscription lists ([FakeNode.slots]) are kept apart from
// what the phone's mesh database records ([FakeNode.subscriptions]) and behave like ESP-IDF's config server: 3 fixed
// slots per model (CONFIG_BLE_MESH_MODEL_GROUP_COUNT), an Add goes into the first free slot (an address already there
// is a success without a change), 0x05 when none is free, a Delete zeroes its slot, an Overwrite leaves [group] in
// slot 0, a Delete All empties the list. [FakeNode.firmwareRoomGroup] is the group the firmware takes as the room
// group (C-80.5: the first slot of element 0's vendor DP model in 0xC000..0xFEFF). A status can be lost after the
// node acted on the message ([FakeMeshRequests.loseSubscriptionStatus]). Overwrite ("overwrite <element> <model> =
// <group>") and Delete All ("unsubscribeAll <element> <model>"). IDENTIFY is answered as the firmware does
// ([FakeNode.chainModules]): module 0 = the chain's module count, a single module 1 when it is in the chain, else 0.
//
// 1.9.0 (L-3): a Publication Set carries its Publish Retransmit count (logged as the request's params [count], the text
// unchanged), the node keeps it per model ([FakeNode.retransmits]) and echoes it in its reply.

import 'dart:async';

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';

import 'kipl_test_support.dart';

String h4(int v) => v.toRadixString(16).padLeft(4, '0');

String modelHex(int modelId) => modelId.toRadixString(16).padLeft(isVendorModelId(modelId) ? 8 : 4, '0');

/// One logged request or send.
class FakeRequest {
  FakeRequest(this.text, this.at, {this.address, this.onOff, this.level, this.tid, this.opcode, this.params});

  /// Compact form, e.g. "bind 0011 1000".
  final String text;

  /// When it was made (fake time).
  final Duration at;

  final int? address;
  final bool? onOff;
  final int? level;
  final int? tid;

  /// 1.2.0: the opcode and parameters of a vendor / SIG message.
  final int? opcode;
  final List<int>? params;

  /// The first word: appKeyAdd, bind, publish, mapGet, statesGet, onOffGet, levelGet, compositionGet,
  /// nodeReset, onOffSet, levelSet, sendOnOffGet, sendStatesGet; 1.2.0: vendor, sendVendor, sig, sendSig,
  /// subscribe.
  String get kind => text.split(' ').first;

  @override
  String toString() => '$text @${at.inMilliseconds}ms';
}

/// A node the fake answers for.
class FakeNode {
  FakeNode({
    required this.uuid,
    required this.unicast,
    required this.elements,
    Map<String, int?>? header,
    this.mapPages = const [],
    this.statesPage,
    this.compositionKnown = true,
  }) : header = header ?? {'cid': null, 'pid': null, 'vid': null, 'crpl': null, 'elementCount': elements.length};

  final String uuid;
  final int unicast;

  /// The plugin's element maps: {address, locationDescriptor, models: [{modelId, publishAddress}]}.
  final List<Map<String, dynamic>> elements;

  final Map<String, int?> header;

  /// MAP STATUS parameters per page.
  List<List<int>> mapPages;

  /// STATES STATUS page 0 parameters (null: every element unknown).
  List<int>? statesPage;

  /// False until a Composition Data Get was answered (a node the plugin provisioned without one).
  /// Meanwhile the fake reports what the Nordic library holds then (fix_lumflux R1): one placeholder
  /// element per address, Location 0, no models, and a header whose ids are null.
  bool compositionKnown;

  /// True: the node is powered off or out of range - no request to it is answered.
  bool silent = false;

  /// 1.2.1 (final-1): the elements the node's Composition Data Status carries when it differs from the phone's
  /// copy (a firmware flashed without a re-add). Null: the node answers with [elements]. On the answer the
  /// library replaces the node's elements with these - no subscriptions, no publish addresses.
  List<Map<String, dynamic>>? compositionOnGet;

  /// 1.2.1 (final-1): what the phone's database records as subscribed, per element index and model id
  /// (reported by [FakeMeshRequests.rawElements] as each model's 'subscribedAddresses').
  final Map<int, Map<int, List<int>>> subscriptions = {};

  /// 1.4.0 review fix (L-7): the node's own subscription list of each model - [slotCount] fixed slots, 0 = free (ESP-IDF
  /// `bt_mesh_model.groups[]`), per element index and model id.
  final Map<int, Map<int, List<int>>> slots = {};

  /// Slots per model (sdkconfig CONFIG_BLE_MESH_MODEL_GROUP_COUNT = 3).
  int slotCount = 3;

  /// The node's slots of [modelId] on element [elementIndex] (made empty on first use).
  List<int> slotsOf(int elementIndex, int modelId) =>
      slots.putIfAbsent(elementIndex, () => {}).putIfAbsent(modelId, () => List<int>.filled(slotCount, 0));

  /// Test set-up: [modelId] of element [elementIndex] is subscribed to [group] - on the node (its first free slot)
  /// and in the phone's database (as after a Subscription Status 0x00).
  void subscribe(int elementIndex, int modelId, int group) {
    final groups = subscriptions.putIfAbsent(elementIndex, () => {}).putIfAbsent(modelId, () => []);
    if (!groups.contains(group)) groups.add(group);
    final status = nodeSubscription('add', elementIndex, modelId, group);
    if (status != kStatusSuccess) throw StateError('subscribe: every slot of ${modelHex(modelId)} is taken');
  }

  /// 1.4.0: removes a subscription - on the node and in the phone's database (as a Subscription Status 0x00 of a
  /// Delete).
  void unsubscribe(int elementIndex, int modelId, int group) {
    subscriptions[elementIndex]?[modelId]?.remove(group);
    nodeSubscription('delete', elementIndex, modelId, group);
  }

  /// 1.4.0: the groups [modelId] of element [elementIndex] is subscribed to - the node's own list, in slot order.
  List<int> groupsOf(int elementIndex, int modelId) => [
        for (final g in slots[elementIndex]?[modelId] ?? const <int>[])
          if (g != 0) g,
      ];

  /// 1.4.0 review fix (L-7): the room group the firmware uses (C-80.5, net_mesh.c): the first slot of element 0's
  /// vendor DP model that holds a group of 0xC000..0xFEFF; null = no room link.
  int? get firmwareRoomGroup {
    for (final g in slots[0]?[kKiplVendorModelId] ?? const <int>[]) {
      if (g >= 0xC000 && g <= 0xFEFF) return g;
    }
    return null;
  }

  /// 1.4.0 review fix (L-7): the node acting on a Config Model Subscription message as ESP-IDF's config server does -
  /// [op] 'add', 'delete', 'overwrite' or 'deleteAll'; its status code.
  int nodeSubscription(String op, int elementIndex, int modelId, int group) {
    final list = slotsOf(elementIndex, modelId);
    switch (op) {
      case 'add':
        if (list.contains(group)) return kStatusSuccess; // an address already there: success, nothing changes
        final free = list.indexOf(0);
        if (free < 0) return kStatusInsufficientResources;
        list[free] = group;
        return kStatusSuccess;
      case 'delete':
        final at = list.indexOf(group);
        if (at >= 0) list[at] = 0;
        return kStatusSuccess;
      case 'overwrite':
        list.fillRange(0, list.length, 0);
        list[0] = group;
        return kStatusSuccess;
      case 'deleteAll':
        list.fillRange(0, list.length, 0);
        return kStatusSuccess;
    }
    throw ArgumentError.value(op, 'op');
  }

  /// What the library records in its node for a delivered Subscription Status 0x00 (DefaultNoOperationMessageState).
  void recordSubscription(String op, int elementIndex, int modelId, int group) {
    final groups = subscriptions.putIfAbsent(elementIndex, () => {}).putIfAbsent(modelId, () => []);
    switch (op) {
      case 'add':
        if (!groups.contains(group)) groups.add(group);
      case 'delete':
        groups.remove(group);
      case 'overwrite':
        groups
          ..clear()
          ..add(group);
      case 'deleteAll':
        groups.clear();
    }
  }

  /// 1.4.0 review fix (L-7): the modules of the chain of a V0.8.0 board (IDENTIFY STATUS of module 0), its chain
  /// positions 1..[chainModules]; null = a board without IDENTIFY (firmware 0.7.0 and older): no answer.
  int? chainModules;

  /// IDENTIFY STATUS as the firmware answers it (net_mesh.c handle_identify): {seconds, module, modules} - module 0 =
  /// every module of the chain, a chain position 1 when it is in the chain, else 0; null when the node has none.
  List<int>? identifyAnswer(List<int> params) {
    final chain = chainModules;
    if (chain == null || params.length < 2) return null;
    final module = params[1];
    return [params[0], module, module == 0 ? chain : (module <= chain ? 1 : 0)];
  }

  /// The firmware of every MAP page header (C-8.2 bytes 18..20; the map CRC covers only the entries).
  void setMapFirmware(List<int> firmware) {
    mapPages = [
      for (final page in mapPages) [...page.sublist(0, 18), ...firmware, ...page.sublist(21)],
    ];
  }

  /// The elements with [subscriptions] filled in (the plugin's model maps carry 'subscribedAddresses').
  List<Map<String, dynamic>> get elementsWithSubscriptions => [
        for (var i = 0; i < elements.length; i++)
          {
            ...elements[i],
            'models': [
              for (final m in elements[i]['models'] as List)
                {
                  ...(m as Map),
                  'subscribedAddresses': List<int>.of(subscriptions[i]?[m['modelId']] ?? const <int>[]),
                },
            ],
          },
      ];

  /// The library's placeholder elements of a node provisioned without a composition
  /// (ProvisionedMeshNode.java:102-105): N+1 elements, Location 0, empty model maps.
  List<Map<String, dynamic>> get placeholderElements => [
        for (var i = 0; i < elements.length; i++) {'address': unicast + i, 'locationDescriptor': 0, 'models': []},
      ];

  KiplComposition get composition => KiplComposition.fromPlugin(header: header, elements: elements);

  /// 1.9.0 (L-3): the Publish Retransmit count each model was last set to, keyed (element index, model id).
  final Map<(int, int), int> retransmits = {};

  /// Sets where model [modelId] of element [elementIndex] publishes (as the library stores it).
  void setPublishAddress(int elementIndex, int modelId, int address) {
    final models = elements[elementIndex]['models'] as List;
    for (final m in models) {
      if ((m as Map)['modelId'] == modelId) m['publishAddress'] = address;
    }
  }

  /// A KIPL layout-1 node with one element per [devices] entry; its MAP is built like the firmware's
  /// (state, hashes and pages can be overridden). Element 0 is that of a V0.6.x panel (no Scene Server /
  /// Scene Setup Server); [FakeNode.fromFixture] gives the V0.7.0 one.
  factory FakeNode.kipl({
    required String uuid,
    required int unicast,
    required List<TestDeviceElement> devices,
    int state = kMapStateProvisioned | kMapStateGuiDpMap | kMapStateProgram,
    int? runningHash,
    int? programHash,
  }) {
    final elements = <Map<String, dynamic>>[
      {
        'address': unicast,
        'locationDescriptor': 0,
        'models': [
          {'modelId': kSigConfigurationServer, 'publishAddress': 0},
          {'modelId': kSigHealthServer, 'publishAddress': 0},
          {'modelId': kKiplVendorModelId, 'publishAddress': 0},
        ],
      },
      for (var i = 0; i < devices.length; i++)
        {
          'address': unicast + 1 + i,
          'locationDescriptor': devices[i].location,
          'models': [
            {'modelId': kSigGenericOnOffServer, 'publishAddress': 0},
            if (devices[i].level) {'modelId': kSigGenericLevelServer, 'publishAddress': 0},
          ],
        },
    ];
    final header = <String, int?>{
      'cid': kKiplCompanyId,
      'pid': kKiplProductId,
      'vid': kKiplVersionId,
      'crpl': kNodeCrpl,
      'elementCount': elements.length,
    };
    final node = FakeNode(uuid: uuid, unicast: unicast, elements: elements, header: header);
    final entries = <KiplMapEntry>[];
    for (var i = 0; i < devices.length; i++) {
      final device = deviceOfLocation(devices[i].location)!;
      final level = devices[i].level;
      final range = device.type == kDevCurtain ? [kCurtainStop, kCurtainClose] : defaultLevelRange(device.type);
      entries.add(KiplMapEntry(
        element: i + 1,
        type: device.type,
        number: device.number,
        flags: kMapFlagOnOff | kMapFlagOnOffOnOk | (level ? kMapFlagLevel | kMapFlagLevelSetOk : 0),
        dpWord: level ? defaultLevelDp(device.type, device.number) : 0,
        min: level ? range[0] : 0,
        max: level ? range[1] : 1,
      ));
    }
    final hash = runningHash ?? node.composition.layoutHash()!;
    node.mapPages = encodeMapPages(entries: entries, state: state, runningHash: hash, programHash: programHash);
    return node;
  }

  /// A node from a contract fixture: Composition Data page 0 + MAP pages, as the twin writes them.
  factory FakeNode.fromFixture(ContractFixture fixture, {required String uuid, required int unicast}) {
    final comp = KiplComposition.decodePage0(fixture.bytes('comp_page0'))!;
    final elements = <Map<String, dynamic>>[
      for (final e in comp.elements)
        {
          'address': unicast + e.index,
          'locationDescriptor': e.location,
          'models': [
            for (final id in e.modelIds) {'modelId': id, 'publishAddress': 0},
          ],
        },
    ];
    final header = <String, int?>{
      'cid': comp.cid,
      'pid': comp.pid,
      'vid': comp.vid,
      'crpl': comp.crpl,
      'elementCount': elements.length,
    };
    final node = FakeNode(
      uuid: uuid,
      unicast: unicast,
      elements: elements,
      header: header,
      mapPages: [for (final label in fixture.mapPageLabels('prov')) fixture.bytes(label)],
      statesPage: fixture.has('states_page0') ? fixture.bytes('states_page0') : null,
    );
    // review L-7: a V0.8.0 fixture board answers IDENTIFY (the twin's boards are 2M: one module)
    final page0 = node.mapPages.isEmpty ? null : KiplMapPage.decode(node.mapPages.first);
    if (page0 != null && compareFirmware(page0.header.firmware, const [0, 8, 0]) >= 0) node.chainModules = 1;
    return node;
  }
}

/// The scripted [MeshRequests].
class FakeMeshRequests implements MeshRequests {
  FakeMeshRequests({required this.elapsed, this.answerDelay = const Duration(milliseconds: 40), this.own = 0x0001});

  /// fake_async's elapsed time (the log's clock).
  final Duration Function() elapsed;

  /// How long a node takes to answer a request.
  Duration answerDelay;

  /// This phone's provisioner unicast address.
  int? own;

  /// False: every request and send throws MeshLinkDownException.
  bool linkUp = true;

  final Map<String, FakeNode> nodes = {};
  final List<FakeRequest> requests = [];
  final Map<String, List<Object?>> _scripts = {};
  int _seq = 0x20;

  /// Called after every logged request or send (tests answer Sets from here).
  void Function(FakeRequest request)? onRequest;

  final StreamController<MeshElementStatus> _statuses = StreamController<MeshElementStatus>.broadcast();
  final StreamController<MeshVendorMessage> _vendor = StreamController<MeshVendorMessage>.broadcast();
  final StreamController<MeshSigStatus> _sig = StreamController<MeshSigStatus>.broadcast();

  /// 1.2.0: answers a vendor request (node, opcode, params) with the answer's parameters; null = no
  /// answer. The answer is also put on [vendorMessages], as the plugin does.
  List<int>? Function(int node, int opcode, List<int> params)? onVendorRequest;

  /// 1.2.0: called for a fire-only vendor message (a simulated node may answer with [emitVendor]).
  void Function(int address, int opcode, List<int> params)? onVendorSend;

  /// 1.2.0: answers a SIG request (address, opcode, params); null = no answer. Also put on [sigStatuses].
  MeshSigStatus? Function(int address, int opcode, List<int> params)? onSigRequest;

  /// 1.2.0: called for a fire-only SIG message (unicast or group).
  void Function(int address, int opcode, List<int> params)? onSigSend;

  /// 1.2.0: the status code a Subscription Add gets (null = no answer).
  int? Function(int elementAddress, int modelId, int group)? onSubscriptionAdd;

  /// 1.4.0: the status code a Subscription Delete gets (null = no answer); without a hook every delete is 0x00.
  int? Function(int elementAddress, int modelId, int group)? onSubscriptionDelete;

  /// 1.4.0 review fix (L-7): the status codes an Overwrite / a Delete All get (null = no answer; group 0 for Delete
  /// All). For every subscription hook: 0x00 lets the node act as ESP-IDF does (an Add can still get 0x05 when every
  /// slot is taken), another code is a refusal that changes nothing on the node; without a hook the node acts.
  int? Function(int elementAddress, int modelId, int group)? onSubscriptionOverwrite;
  int? Function(int elementAddress, int modelId, int group)? onSubscriptionDeleteAll;

  /// 1.4.0 review fix (L-2, L-7): true = the node acts on this subscription message but its status is lost (a link
  /// drop): the request times out and the phone's database records nothing. [op]: 'add', 'delete', 'overwrite',
  /// 'deleteAll' (group 0).
  bool Function(String op, int elementAddress, int modelId, int group)? loseSubscriptionStatus;

  void addNode(FakeNode node) => nodes[normalizeNodeUuid(node.uuid)] = node;

  FakeNode? nodeAt(int unicast) {
    for (final n in nodes.values) {
      if (n.unicast == unicast) return n;
    }
    return null;
  }

  /// The node one of whose elements has [address], or null.
  FakeNode? nodeOwning(int address) {
    for (final n in nodes.values) {
      if (address >= n.unicast && address < n.unicast + n.elements.length) return n;
    }
    return null;
  }

  /// False: [rawElements] returns nothing (instead of the library's placeholders) while a node's
  /// composition is unknown - the fake's behaviour before fix_lumflux R1.
  bool placeholdersBeforeComposition = true;

  /// Answers for the request [key] (its log text, e.g. "bind 0012 1000"), used in order; null = no
  /// answer. Requests beyond the script get the node's normal answer.
  void script(String key, List<Object?> answers) => _scripts[key] = List.of(answers);

  /// The texts of the logged requests, optionally only those of [kinds].
  List<String> texts([Set<String>? kinds]) => [
        for (final r in requests)
          if (kinds == null || kinds.contains(r.kind)) r.text,
      ];

  /// The logged requests after index [from] (a second run).
  List<String> textsFrom(int from) => [for (final r in requests.skip(from)) r.text];

  // ---- statuses the tests make the nodes send --------------------------------------------------------

  void emitOnOff(int source, bool value) => _statuses.add(MeshElementStatus.onOff(source, value));

  void emitLevel(int source, int level) => _statuses.add(MeshElementStatus.level(source, level));

  void emitVendor(int source, int opcode, List<int> params) => _vendor.add(MeshVendorMessage(source, opcode, params));

  void emitSig(MeshSigStatus status) => _sig.add(status);

  /// Sends a status [after] a delay (a Timer, so it follows fake_async).
  void later(Duration after, void Function() action) => Timer(after, action);

  // ---- MeshRequests: node data ------------------------------------------------------------------------

  @override
  Future<int?> nodeUnicast(String uuid) async => nodes[normalizeNodeUuid(uuid)]?.unicast;

  @override
  Future<List<Map>> rawElements(String uuid) async {
    final node = nodes[normalizeNodeUuid(uuid)];
    if (node == null) return const [];
    if (!node.compositionKnown) return placeholdersBeforeComposition ? node.placeholderElements : const [];
    return node.subscriptions.isEmpty ? node.elements : node.elementsWithSubscriptions;
  }

  @override
  Future<Map<String, int?>> compositionHeader(String uuid) async {
    final node = nodes[normalizeNodeUuid(uuid)];
    if (node == null || !node.compositionKnown) {
      return {'cid': null, 'pid': null, 'vid': null, 'crpl': null, 'elementCount': null};
    }
    return node.header;
  }

  @override
  Future<int?> ownAddress() async => own;

  /// The TIDs handed out, in order.
  final List<int> tids = [];

  @override
  Future<int> transactionId() async {
    final tid = (_seq++) & 0xFF;
    tids.add(tid);
    return tid;
  }

  // ---- MeshRequests: single attempts ------------------------------------------------------------------

  void _check() {
    if (!linkUp) throw const MeshLinkDownException();
  }

  FakeRequest _log(String text,
      {int? address, bool? onOff, int? level, int? tid, int? opcode, List<int>? params}) {
    final r = FakeRequest(text, elapsed(),
        address: address, onOff: onOff, level: level, tid: tid, opcode: opcode, params: params);
    requests.add(r);
    onRequest?.call(r);
    return r;
  }

  /// Logs the request, then answers: the next scripted answer, else [normal]; null = timeout. A
  /// request [to] an address of a silent node is never answered.
  Future<T?> _answer<T>(String text, Duration timeout, T? Function() normal,
      {void Function(T answer)? onAnswer, required int to, int? opcode, List<int>? params}) async {
    _check();
    _log(text, address: opcode == null ? null : to, opcode: opcode, params: params);
    final script = _scripts[text];
    Object? answer;
    if (script != null && script.isNotEmpty) {
      answer = script.removeAt(0);
    } else {
      answer = normal();
    }
    if (nodeOwning(to)?.silent ?? false) answer = null;
    if (answer == null) {
      await Future<void>.delayed(timeout);
      return null;
    }
    await Future<void>.delayed(answerDelay);
    final typed = answer as T;
    onAnswer?.call(typed);
    return typed;
  }

  @override
  Future<bool?> compositionDataGet(int node, Duration timeout) =>
      _answer<bool>('compositionGet ${h4(node)}', timeout, () => nodeAt(node) == null ? null : true, onAnswer: (_) {
        final n = nodeAt(node);
        if (n == null) return;
        n.compositionKnown = true;
        final fresh = n.compositionOnGet;
        if (fresh != null) {
          // ProvisionedMeshNode.setCompositionData: the elements of the answer replace the library's
          n.compositionOnGet = null;
          n.elements
            ..clear()
            ..addAll(fresh);
          n.subscriptions.clear();
        }
      }, to: node);

  @override
  Future<int?> appKeyAdd(int node, Duration timeout) =>
      _answer<int>('appKeyAdd ${h4(node)}', timeout, () => nodeAt(node) == null ? null : kStatusSuccess, to: node);

  @override
  Future<int?> modelAppBind(int node, int elementAddress, int modelId, Duration timeout) => _answer<int>(
      'bind ${h4(elementAddress)} ${modelHex(modelId)}', timeout, () => nodeAt(node) == null ? null : kStatusSuccess,
      to: node);

  @override
  Future<MeshPublicationReply?> publicationSet(
          int node, int elementAddress, int modelId, int publishAddress, Duration timeout,
          {int retransmitCount = kPublishRetransmitCount}) =>
      _answer<MeshPublicationReply>(
        'publish ${h4(elementAddress)} ${modelHex(modelId)} -> ${h4(publishAddress)}',
        timeout,
        () => nodeAt(node) == null
            ? null
            : MeshPublicationReply(kStatusSuccess, publishAddress, retransmitCount: retransmitCount),
        onAnswer: (reply) {
          // the library stores the publication the node confirmed
          final n = nodeAt(node);
          if (n != null && reply.isSuccess) {
            n.setPublishAddress(elementAddress - n.unicast, modelId, reply.publishAddress);
            n.retransmits[(elementAddress - n.unicast, modelId)] = retransmitCount;
          }
        },
        to: node,
        params: [retransmitCount],
      );

  // the MAP STATUS also arrives on the vendor stream, as the plugin delivers it (the node is heard)
  @override
  Future<List<int>?> mapGet(int node, int page, Duration timeout) =>
      _answer<List<int>>('mapGet ${h4(node)} p$page', timeout, () {
        final n = nodeAt(node);
        if (n == null || page >= n.mapPages.length) return null;
        return n.mapPages[page];
      }, onAnswer: (params) => emitVendor(node, kOpMapStatus, params), to: node);

  @override
  Future<List<int>?> statesGet(int node, int page, Duration timeout) =>
      _answer<List<int>>('statesGet ${h4(node)} p$page', timeout, () {
        final n = nodeAt(node);
        if (n == null) return null;
        return n.statesPage ?? _unknownStates(n);
      }, onAnswer: (params) => emitVendor(node, kOpStatesStatus, params), to: node);

  List<int> _unknownStates(FakeNode n) {
    final count = n.elements.length - 1;
    return [0, 1, 1, count, for (var i = 0; i < count; i++) ...[0, 0, 0]];
  }

  @override
  Future<bool?> onOffGet(int address, Duration timeout) => _answer<bool>('onOffGet ${h4(address)}', timeout, () => false,
      onAnswer: (v) => emitOnOff(address, v), to: address);

  @override
  Future<int?> levelGet(int address, Duration timeout) => _answer<int>('levelGet ${h4(address)}', timeout, () => kLevelMin,
      onAnswer: (v) => emitLevel(address, v), to: address);

  @override
  Future<bool?> nodeReset(int node, Duration timeout) =>
      _answer<bool>('nodeReset ${h4(node)}', timeout, () => nodeAt(node) == null ? null : true, to: node);

  // ---- MeshRequests: fire-only sends --------------------------------------------------------------------

  @override
  Future<void> sendOnOffSet(int address, bool on, int tid) async {
    _check();
    _log('onOffSet ${h4(address)} ${on ? 'on' : 'off'}', address: address, onOff: on, tid: tid);
  }

  @override
  Future<void> sendLevelSet(int address, int level) async {
    _check();
    _log('levelSet ${h4(address)} $level', address: address, level: level);
  }

  @override
  Future<void> sendOnOffGet(int address) async {
    _check();
    _log('sendOnOffGet ${h4(address)}', address: address);
  }

  @override
  Future<void> sendStatesGet(int node, int page) async {
    _check();
    _log('sendStatesGet ${h4(node)} p$page', address: node);
  }

  // ---- 1.2.0 -------------------------------------------------------------------------------------------

  static String _h2(int v) => v.toRadixString(16).padLeft(2, '0');

  @override
  Future<List<int>?> vendorRequest(int node, int opcode, List<int> params,
          {required int answerOpcode,
          bool Function(List<int> params)? match,
          required Duration timeout,
          int modelId = 0}) =>
      _answer<List<int>>('vendor ${h4(node)} ${_h2(opcode)}', timeout, () {
        // review L-7: without a hook the node answers IDENTIFY as the firmware does (FakeNode.identifyAnswer)
        final hook = onVendorRequest;
        final answer = hook != null
            ? hook(node, opcode, params)
            : (opcode == kOpIdentify ? nodeAt(node)?.identifyAnswer(params) : null);
        if (answer == null || (match != null && !match(answer))) return null;
        return answer;
      }, onAnswer: (p) => emitVendor(node, answerOpcode, p), to: node, opcode: opcode, params: List.of(params));

  @override
  Future<void> sendVendor(int address, int opcode, List<int> params, {int modelId = 0, bool acknowledged = true}) async {
    _check();
    _log('sendVendor ${h4(address)} ${_h2(opcode)}', address: address, opcode: opcode, params: List.of(params));
    onVendorSend?.call(address, opcode, params);
  }

  @override
  Future<MeshSigStatus?> sigRequest(int address, int opcode, List<int> params,
          {required int answerOpcode, bool Function(MeshSigStatus status)? match, required Duration timeout}) =>
      _answer<MeshSigStatus>('sig ${h4(address)} ${h4(opcode)}', timeout, () {
        final answer = onSigRequest?.call(address, opcode, params);
        if (answer == null || answer.opcode != answerOpcode || (match != null && !match(answer))) return null;
        return answer;
      }, onAnswer: emitSig, to: address, opcode: opcode, params: List.of(params));

  @override
  Future<void> sendSig(int address, int opcode, List<int> params) async {
    _check();
    _log('sendSig ${h4(address)} ${h4(opcode)}', address: address, opcode: opcode, params: List.of(params));
    onSigSend?.call(address, opcode, params);
  }

  @override
  Future<int?> subscriptionAdd(int node, int elementAddress, int modelId, int groupAddress, Duration timeout) =>
      _subscription('subscribe ${h4(elementAddress)} ${modelHex(modelId)} + ${h4(groupAddress)}', 'add', node,
          elementAddress, modelId, groupAddress, onSubscriptionAdd, timeout);

  @override
  Future<int?> subscriptionDelete(int node, int elementAddress, int modelId, int groupAddress, Duration timeout) =>
      _subscription('unsubscribe ${h4(elementAddress)} ${modelHex(modelId)} - ${h4(groupAddress)}', 'delete', node,
          elementAddress, modelId, groupAddress, onSubscriptionDelete, timeout);

  // 1.4.0 review fix (L-2)
  @override
  Future<int?> subscriptionOverwrite(int node, int elementAddress, int modelId, int groupAddress, Duration timeout) =>
      _subscription('overwrite ${h4(elementAddress)} ${modelHex(modelId)} = ${h4(groupAddress)}', 'overwrite', node,
          elementAddress, modelId, groupAddress, onSubscriptionOverwrite, timeout);

  @override
  Future<int?> subscriptionDeleteAll(int node, int elementAddress, int modelId, Duration timeout) => _subscription(
      'unsubscribeAll ${h4(elementAddress)} ${modelHex(modelId)}', 'deleteAll', node, elementAddress, modelId, 0,
      onSubscriptionDeleteAll, timeout);

  /// One Config Model Subscription message: a script for [text] or the [hook] may answer nothing (null) or refuse
  /// (a code other than 0x00: the node changes nothing); else the node acts on it ([FakeNode.nodeSubscription]) and
  /// its status comes back - unless [loseSubscriptionStatus] drops it. A delivered 0x00 is recorded in the phone's
  /// database (as DefaultNoOperationMessageState does).
  Future<int?> _subscription(String text, String op, int node, int elementAddress, int modelId, int group,
      int? Function(int elementAddress, int modelId, int group)? hook, Duration timeout) async {
    _check();
    _log(text);
    final n = nodeAt(node);
    final script = _scripts[text];
    var decided = false;
    int? forced;
    if (script != null && script.isNotEmpty) {
      decided = true;
      forced = script.removeAt(0) as int?;
    } else if (hook != null) {
      decided = true;
      forced = hook(elementAddress, modelId, group);
    }
    if (n == null || n.silent || (decided && forced == null)) {
      await Future<void>.delayed(timeout);
      return null;
    }
    final index = elementAddress - n.unicast;
    final status = decided && forced != kStatusSuccess ? forced! : n.nodeSubscription(op, index, modelId, group);
    if (loseSubscriptionStatus?.call(op, elementAddress, modelId, group) ?? false) {
      await Future<void>.delayed(timeout); // the node acted; its status never reaches the phone
      return null;
    }
    await Future<void>.delayed(answerDelay);
    if (status == kStatusSuccess) n.recordSubscription(op, index, modelId, group);
    return status;
  }

  // ---- streams -------------------------------------------------------------------------------------------

  @override
  Stream<MeshElementStatus> get elementStatuses => _statuses.stream;

  @override
  Stream<MeshVendorMessage> get vendorMessages => _vendor.stream;

  @override
  Stream<MeshSigStatus> get sigStatuses => _sig.stream;
}
