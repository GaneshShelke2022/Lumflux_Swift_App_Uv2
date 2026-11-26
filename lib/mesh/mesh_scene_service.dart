// mesh_scene_service.dart - Lumflux Swift 1.2.0: mesh (SIG) scenes on the nodes - spec 7.1.1,
// FR-SC-01..07 (see models/mesh_scene_model.dart for what is kept on the phone).
//
//   create / edit: set the members' states with the existing commands (CommandEngine bulk, the same
//                  entries as a phone-side scene), wait a moment, then per member node an acknowledged
//                  Scene Store to every element with a Scene Setup Server, verified with Scene Register
//                  Get; a node without one is reported "no scene support"; members dropped by an edit get
//                  a Scene Delete;
//   recall:        acknowledged Scene Recall to every Scene Server element of every member (one TID), or
//                  an unacknowledged one to a group;
//   delete:        acknowledged Scene Delete to the members, then the scene leaves the app.
//
// Requests to one element run one at a time (MeshRequests' per-destination chain); each waits
// [kSceneRequestTimeout] for its status and is sent once more without an answer.
//
// 1.4.0 (V080_design.md C-80.7): recallToGroup - the unacknowledged recall to any group, e.g. a room's group, which
// the room link subscribed every board's Scene Server to ("Recall for <room>").

import 'dart:async';

import '../models/mesh_scene_model.dart';
import '../models/scene_model.dart';
import 'command_engine.dart' show BulkResult;
import 'input_node_contract.dart';
import 'kipl_device_map.dart';
import 'mesh_requests.dart';
import 'scene_codec.dart';

/// One attempt of a Scene request waits this long for its status.
const Duration kSceneRequestTimeout = Duration(seconds: 3);

/// Attempts per Scene request.
const int kSceneRequestTries = 2;

/// After the states were set and before Scene Store: the nodes finish their transitions (all 0 here).
const Duration kSceneSettle = Duration(milliseconds: 600);

/// Copies of an unacknowledged group recall (same TID, 50 ms apart: the nodes act on the first).
const int kSceneGroupRecallCopies = 2;

const int _opSceneGet = 0x8241;
const int _opSceneRecall = 0x8242;
const int _opSceneRecallUnack = 0x8243;
const int _opSceneStatus = 0x5E;
const int _opSceneRegisterGet = 0x8244;
const int _opSceneRegisterStatus = 0x8245;
const int _opSceneStore = 0x8246;
const int _opSceneDelete = 0x829E;

/// The Scene Server elements (recall) and Scene Setup Server elements (store / delete) of a node.
class SceneElements {
  const SceneElements(this.server, this.setup);

  final List<int> server;
  final List<int> setup;

  bool get canStore => setup.isNotEmpty;
  bool get canRecall => server.isNotEmpty;

  static const SceneElements none = SceneElements([], []);
}

/// The scene elements of [comp] (element addresses; [unicast] + index when the composition has none).
SceneElements sceneElementsOf(KiplComposition comp, int unicast) {
  int address(KiplCompositionElement e) => e.address != 0 ? e.address : unicast + e.index;
  return SceneElements(
    [for (final e in comp.elements) if (e.sigModels.contains(kSigSceneServer)) address(e)],
    [for (final e in comp.elements) if (e.sigModels.contains(kSigSceneSetupServer)) address(e)],
  );
}

/// A member node as the service needs it.
class MeshSceneNode {
  const MeshSceneNode(this.uuid, this.unicast, this.elements);
  final String uuid;
  final int unicast;
  final SceneElements elements;
}

/// The Scene request parameters (Mesh Model 5.2.2): Scene Number little endian, then TID etc.
List<int> sceneNumberParams(int number) => [number & 0xFF, (number >> 8) & 0xFF];

List<int> sceneRecallParams(int number, int tid, {int? transitionTime, int? delay}) => [
      ...sceneNumberParams(number),
      tid & 0xFF,
      if (transitionTime != null || delay != null) ...[(transitionTime ?? 0) & 0xFF, (delay ?? 0) & 0xFF],
    ];

/// The radio part (single nodes).
class MeshSceneOps {
  MeshSceneOps(this.requests,
      {this.timeout = kSceneRequestTimeout, this.tries = kSceneRequestTries, this.log = meshLogNothing});

  final MeshRequests requests;
  final Duration timeout;
  final int tries;
  final MeshLogger log;

  Future<MeshSigStatus?> _ask(int element, int opcode, List<int> params, int answer) async {
    for (var t = 0; t < tries; t++) {
      final s = await requests.sigRequest(element, opcode, params, answerOpcode: answer, timeout: timeout);
      if (s != null) return s;
    }
    return null;
  }

  /// Scene Register Get to [element].
  Future<SceneRegisterStatusMessage?> registerGet(int element) async {
    final s = await _ask(element, _opSceneRegisterGet, const [], _opSceneRegisterStatus);
    return s == null ? null : SceneRegisterStatusMessage.decode(s.parameters);
  }

  /// Scene Get to [element].
  Future<SceneStatusMessage?> sceneGet(int element) async {
    final s = await _ask(element, _opSceneGet, const [], _opSceneStatus);
    return s == null ? null : SceneStatusMessage.decode(s.parameters);
  }

  /// Scene Store [number] on every Setup Server element of [node], each verified with Register Get.
  Future<MeshSceneNodeState> store(MeshSceneNode node, int number) async {
    if (!node.elements.canStore) {
      return MeshSceneNodeState(result: MeshSceneNodeResult.noSceneServer);
    }
    try {
      for (final element in node.elements.setup) {
        final s = await _ask(element, _opSceneStore, sceneNumberParams(number), _opSceneRegisterStatus);
        final reg = s == null ? null : SceneRegisterStatusMessage.decode(s.parameters);
        if (reg == null) {
          return MeshSceneNodeState(
              result: MeshSceneNodeResult.noAnswer, elements: node.elements.setup, detail: 'no answer to Scene Store');
        }
        if (!reg.ok) {
          return MeshSceneNodeState(
              result: MeshSceneNodeResult.failed, elements: node.elements.setup, detail: sceneStatusText(reg.status));
        }
        // FR: verify with Scene Register Get (the Store answer already carries the register; the Get
        // proves it from a second message)
        final check = await registerGet(element);
        if (check == null) {
          return MeshSceneNodeState(
              result: MeshSceneNodeResult.noAnswer, elements: node.elements.setup, detail: 'no answer to Register Get');
        }
        if (!check.holds(number)) {
          return MeshSceneNodeState(
              result: MeshSceneNodeResult.failed, elements: node.elements.setup, detail: 'scene not in the register');
        }
      }
    } on MeshLinkDownException {
      return MeshSceneNodeState(result: MeshSceneNodeResult.noLink);
    }
    log('MESHSCENE', 'scene $number stored on ${node.uuid} (${node.elements.setup.map(meshHex).join(', ')})');
    return MeshSceneNodeState(result: MeshSceneNodeResult.ok, elements: node.elements.setup);
  }

  /// Scene Delete [number] on every Setup Server element of [node].
  Future<MeshSceneNodeState> delete(MeshSceneNode node, int number) async {
    if (!node.elements.canStore) return MeshSceneNodeState(result: MeshSceneNodeResult.noSceneServer);
    try {
      for (final element in node.elements.setup) {
        final s = await _ask(element, _opSceneDelete, sceneNumberParams(number), _opSceneRegisterStatus);
        final reg = s == null ? null : SceneRegisterStatusMessage.decode(s.parameters);
        if (reg == null) {
          return MeshSceneNodeState(result: MeshSceneNodeResult.noAnswer, elements: node.elements.setup);
        }
        // "not found" after a delete means the node does not hold it: that is what we want
        if (!reg.ok && reg.status != kSceneStatusNotFound) {
          return MeshSceneNodeState(
              result: MeshSceneNodeResult.failed, elements: node.elements.setup, detail: sceneStatusText(reg.status));
        }
        if (reg.holds(number)) {
          return MeshSceneNodeState(
              result: MeshSceneNodeResult.failed, elements: node.elements.setup, detail: 'scene still in the register');
        }
      }
    } on MeshLinkDownException {
      return MeshSceneNodeState(result: MeshSceneNodeResult.noLink);
    }
    return MeshSceneNodeState(result: MeshSceneNodeResult.ok, elements: node.elements.setup);
  }

  /// Acknowledged Scene Recall [number] with [tid] to every Scene Server element of [node].
  Future<MeshSceneNodeState> recall(MeshSceneNode node, int number, int tid, {int? transitionTime, int? delay}) async {
    if (!node.elements.canRecall) return MeshSceneNodeState(result: MeshSceneNodeResult.noSceneServer);
    try {
      for (final element in node.elements.server) {
        final s = await _ask(element, _opSceneRecall,
            sceneRecallParams(number, tid, transitionTime: transitionTime, delay: delay), _opSceneStatus);
        final st = s == null ? null : SceneStatusMessage.decode(s.parameters);
        if (st == null) return MeshSceneNodeState(result: MeshSceneNodeResult.noAnswer, elements: node.elements.server);
        if (!st.ok) {
          return MeshSceneNodeState(
              result: MeshSceneNodeResult.failed, elements: node.elements.server, detail: sceneStatusText(st.status));
        }
      }
    } on MeshLinkDownException {
      return MeshSceneNodeState(result: MeshSceneNodeResult.noLink);
    }
    return MeshSceneNodeState(result: MeshSceneNodeResult.ok, elements: node.elements.server);
  }

  /// Unacknowledged Scene Recall to [group] ([kSceneGroupRecallCopies] copies with the same TID).
  Future<void> recallGroup(int group, int number, int tid, {Duration gap = const Duration(milliseconds: 50)}) async {
    for (var i = 0; i < kSceneGroupRecallCopies; i++) {
      if (i > 0) await Future<void>.delayed(gap);
      await requests.sendSig(group, _opSceneRecallUnack, sceneRecallParams(number, tid));
    }
  }
}

/// What a store / delete / recall did, per member node.
class MeshSceneReport {
  MeshSceneReport(this.nodes, {this.states});

  /// Per member node (uuid).
  final Map<String, MeshSceneNodeState> nodes;

  /// The bulk command that set the states before the store (null for delete / recall).
  final BulkResult? states;

  bool get allOk => nodes.values.every((s) => s.ok);
  int get okCount => nodes.values.where((s) => s.ok).length;

  List<String> get noSceneServer => [
        for (final e in nodes.entries)
          if (e.value.result == MeshSceneNodeResult.noSceneServer) e.key,
      ];
}

/// The orchestration (needs the app for the node list and the commands).
class MeshSceneService {
  MeshSceneService({
    required this.ops,
    required this.repository,
    required this.nodeOf,
    required this.applyStates,
    this.settle = kSceneSettle,
    this.log = meshLogNothing,
  });

  final MeshSceneOps ops;
  final MeshSceneRepository repository;

  /// The member node [uuid] now (unicast + scene elements), null when it is not in the network.
  final Future<MeshSceneNode?> Function(String uuid) nodeOf;

  /// Sets the states of a phone-side scene (CommandEngine bulk OnOff); null when nothing was sent.
  final Future<BulkResult?> Function(SceneModel states) applyStates;

  final Duration settle;
  final MeshLogger log;

  MeshRequests get requests => ops.requests;

  /// The members of [scene] that cannot store scenes (no Scene Setup Server), for the editor's warning.
  Future<List<String>> membersWithoutSceneServer(Iterable<String> uuids) async => [
        for (final uuid in uuids)
          if (!((await nodeOf(uuid))?.elements.canStore ?? false)) uuid,
      ];

  /// Create / edit: sets the states, stores the scene on every member, deletes it on [removedMembers],
  /// saves the scene with the outcome per node. [onNode] reports progress per node.
  Future<MeshSceneReport> store(MeshSceneModel scene,
      {Iterable<String> removedMembers = const [],
      void Function(String uuid, MeshSceneNodeState state)? onNode}) async {
    final states = await applyStates(scene.asStateScene());
    if (states != null) await Future<void>.delayed(settle);
    final outcome = <String, MeshSceneNodeState>{};
    for (final member in scene.members) {
      final node = await nodeOf(member.nodeId);
      final state = node == null
          ? MeshSceneNodeState(result: MeshSceneNodeResult.notInNetwork)
          : await ops.store(node, scene.number);
      outcome[member.nodeId] = state;
      onNode?.call(member.nodeId, state);
    }
    for (final uuid in removedMembers) {
      final node = await nodeOf(uuid);
      if (node != null) {
        final state = await ops.delete(node, scene.number);
        log('MESHSCENE', 'scene ${scene.number} deleted on removed member $uuid: ${state.text}');
      }
    }
    scene
      ..stored = outcome
      ..storedAt = DateTime.now();
    await repository.save(scene);
    log('MESHSCENE', '"${scene.name}" (${scene.numberText}) stored on ${outcome.values.where((s) => s.ok).length} '
        'of ${outcome.length} nodes');
    return MeshSceneReport(outcome, states: states);
  }

  /// Recall from the app: acknowledged to every member, or (when [viaGroup] and the scene has a group)
  /// unacknowledged to the group (no per-node outcome then).
  Future<MeshSceneReport> recall(MeshSceneModel scene,
      {bool viaGroup = false, int? transitionTime, int? delay}) async {
    final group = scene.groupAddress;
    if (viaGroup && group != null) return recallToGroup(scene, group);
    final tid = await requests.transactionId();
    final outcome = <String, MeshSceneNodeState>{};
    for (final member in scene.members) {
      final node = await nodeOf(member.nodeId);
      outcome[member.nodeId] = node == null
          ? MeshSceneNodeState(result: MeshSceneNodeResult.notInNetwork)
          : await ops.recall(node, scene.number, tid, transitionTime: transitionTime, delay: delay);
    }
    return MeshSceneReport(outcome);
  }

  /// 1.4.0: an unacknowledged Scene Recall of [scene] to [group] - the scene's own group, or a room's group (every
  /// board of the room that stored the scene recalls it). No per-node outcome (an empty report), as before.
  Future<MeshSceneReport> recallToGroup(MeshSceneModel scene, int group) async {
    try {
      final tid = await requests.transactionId();
      await ops.recallGroup(group, scene.number, tid);
    } on MeshLinkDownException {
      return MeshSceneReport({for (final m in scene.members) m.nodeId: MeshSceneNodeState(result: MeshSceneNodeResult.noLink)});
    }
    log('MESHSCENE', '"${scene.name}" (${scene.numberText}) recalled through group ${meshHex(group)}');
    return MeshSceneReport(const {});
  }

  /// Delete: Scene Delete on every member, then (when every member answered, or [force]) the scene
  /// leaves the app. Returns the outcome; the caller checks the Input Node uses BEFORE (see
  /// InputNodeService.usesOfScene).
  Future<MeshSceneReport> delete(MeshSceneModel scene, {bool force = false}) async {
    final outcome = <String, MeshSceneNodeState>{};
    for (final member in scene.members) {
      final node = await nodeOf(member.nodeId);
      outcome[member.nodeId] = node == null
          ? MeshSceneNodeState(result: MeshSceneNodeResult.notInNetwork)
          : await ops.delete(node, scene.number);
    }
    final report = MeshSceneReport(outcome);
    final settled = outcome.values.every((s) =>
        s.ok || s.result == MeshSceneNodeResult.noSceneServer || s.result == MeshSceneNodeResult.notInNetwork);
    if (settled || force) await repository.delete(scene.id);
    return report;
  }
}
