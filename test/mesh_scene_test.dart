// mesh_scene_test.dart - Lumflux Swift 1.2.0: mesh (SIG) scenes - the scene database (numbers, names,
// backup), the Scene Store / Register Get / Recall / Delete flows per node and the create / recall / delete
// orchestration, against FakeMeshRequests with simulated Scene Servers, in fake time.

import 'dart:convert';

import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:ble_mesh_app/mesh/mesh_scene_service.dart';
import 'package:ble_mesh_app/mesh/scene_codec.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_mesh_requests.dart';

/// A Scene Server + Setup Server on one element (Mesh Model 5.1.3): a register of stored numbers.
class FakeSceneServer {
  FakeSceneServer(this.element);

  final int element;
  final Set<int> scenes = {};
  int current = 0;
  bool full = false;
  bool silent = false;

  /// Stores ignored (the node answers but does not keep the number).
  bool forgetful = false;
  final List<(int, List<int>)> got = [];

  MeshSigStatus? handle(int opcode, List<int> p) {
    got.add((opcode, List.of(p)));
    if (silent) return null;
    final number = p.length >= 2 ? p[0] | (p[1] << 8) : 0;
    SceneRegisterStatusMessage register(int status) =>
        SceneRegisterStatusMessage(status, current, (scenes.toList()..sort()));
    switch (opcode) {
      case 0x8246: // Scene Store
        if (full && !scenes.contains(number)) return MeshSigStatus(element, 0x8245, register(kSceneStatusRegisterFull).toBytes());
        if (!forgetful) scenes.add(number);
        current = number;
        return MeshSigStatus(element, 0x8245, register(kSceneStatusSuccess).toBytes());
      case 0x8244: // Register Get
        return MeshSigStatus(element, 0x8245, register(kSceneStatusSuccess).toBytes());
      case 0x829E: // Scene Delete
        final had = scenes.remove(number);
        if (current == number) current = 0;
        return MeshSigStatus(element, 0x8245, register(had ? kSceneStatusSuccess : kSceneStatusNotFound).toBytes());
      case 0x8242: // Scene Recall
        if (!scenes.contains(number)) return MeshSigStatus(element, 0x5E, SceneStatusMessage(kSceneStatusNotFound, current).toBytes());
        current = number;
        return MeshSigStatus(element, 0x5E, SceneStatusMessage(kSceneStatusSuccess, number).toBytes());
      default:
        return null;
    }
  }
}

class SceneHarness {
  SceneHarness(this.async) {
    fake = FakeMeshRequests(elapsed: () => async.elapsed);
    fake.onSigRequest = (address, opcode, params) => servers[address]?.handle(opcode, params);
    repo = MeshSceneRepository(MapMeshSceneBackend());
    service = MeshSceneService(
      ops: MeshSceneOps(fake),
      repository: repo,
      nodeOf: (uuid) async => nodes[uuid],
      applyStates: (scene) async {
        applied.add(scene);
        return BulkResult(const []);
      },
    );
  }

  final FakeAsync async;
  late final FakeMeshRequests fake;
  late final MeshSceneRepository repo;
  late final MeshSceneService service;
  final Map<int, FakeSceneServer> servers = {};
  final Map<String, MeshSceneNode> nodes = {};
  final List<SceneModel> applied = [];

  /// A member node with a Scene Server on its element 0.
  FakeSceneServer addNode(String uuid, int unicast, {bool scene = true}) {
    final server = FakeSceneServer(unicast);
    if (scene) servers[unicast] = server;
    nodes[uuid] = MeshSceneNode(uuid, unicast, scene ? SceneElements([unicast], [unicast]) : SceneElements.none);
    return server;
  }

  T run<T>(Future<T> Function() f) {
    T? result;
    var done = false;
    f().then((r) {
      result = r;
      done = true;
    });
    async.elapse(const Duration(minutes: 2));
    expect(done, isTrue);
    return result as T;
  }
}

MeshSceneModel sceneOf(List<String> members, {int number = 5, String id = 'm1'}) => MeshSceneModel(
      id: id,
      number: number,
      name: 'Evening',
      icon: 'night',
      networkId: 'net',
      members: [for (final m in members) SceneNode(nodeId: m, lamps: [SceneLamp(elementIndex: 0, isOn: true)])],
    );

void main() {
  group('scene database', () {
    test('a scene survives toMap / jsonEncode / fromMap; a number outside 1..0xFFFF is refused', () {
      final s = sceneOf(['a', 'b'])
        ..groupAddress = 0xC003
        ..stored = {'a': MeshSceneNodeState(result: MeshSceneNodeResult.ok, elements: const [0x10])};
      final back = MeshSceneModel.fromMap(jsonDecode(jsonEncode(s.toMap())) as Map)!;
      expect([back.id, back.number, back.name, back.icon, back.networkId, back.groupAddress],
          ['m1', 5, 'Evening', 'night', 'net', 0xC003]);
      expect(back.members.map((m) => m.nodeId), ['a', 'b']);
      expect(back.stored['a']!.ok, isTrue);
      expect(back.stored['a']!.elements, [0x10]);
      expect(back.problemMembers, ['b']);
      expect(back.numberText, '0x0005');
      expect(MeshSceneModel.fromMap({'id': 'x', 'number': 0}), isNull);
      expect(MeshSceneModel.fromMap({'id': 'x', 'number': 0x10000}), isNull);
      expect(MeshSceneModel.fromMap({'id': 'x', 'number': 7, 'icon': 'nonsense'})!.icon, 'scene');
    });

    test('numbers: the lowest free one of the network, avoiding numbers an input node recalls', () async {
      final repo = MeshSceneRepository(MapMeshSceneBackend());
      expect(repo.allocateNumber(networkId: 'net'), 1);
      await repo.save(sceneOf(['a'], number: 1, id: 's1'));
      await repo.save(sceneOf(['a'], number: 2, id: 's2'));
      await repo.save(sceneOf(['a'], number: 4, id: 's4'));
      expect(repo.allocateNumber(networkId: 'net'), 3);
      expect(repo.allocateNumber(networkId: 'net', avoid: {3}), 5);
      expect(repo.byNumber(4, networkId: 'net')!.id, 's4');
      expect(repo.isNameUnique('evening', networkId: 'net'), isFalse);
      expect(repo.isNameUnique('Evening', networkId: 'net', excludeId: 's1'), isFalse, reason: 's2 has the name too');
      expect(repo.isNameUnique('Morning', networkId: 'net'), isTrue);
    });

    test('backup: export -> import replaces the scenes and takes the new network id', () async {
      final repo = MeshSceneRepository(MapMeshSceneBackend());
      await repo.save(sceneOf(['a'], number: 9, id: 's9'));
      final exported = jsonDecode(jsonEncode(repo.exportScenes())) as List;
      final other = MeshSceneRepository(MapMeshSceneBackend());
      await other.save(sceneOf(['z'], number: 1, id: 'old'));
      expect(await other.importScenes([...exported, 'junk', {'id': 'bad'}], networkId: 'net2'), 1);
      expect(other.scenes.map((s) => s.id), ['s9']);
      expect(other.scenes.single.networkId, 'net2');
    });
  });

  group('per node', () {
    test('Scene Store (acknowledged) then Register Get to verify', () {
      fakeAsync((async) {
        final h = SceneHarness(async);
        final server = h.addNode('a', 0x0050);
        final state = h.run(() => h.service.ops.store(h.nodes['a']!, 0x1234));
        expect(state.ok, isTrue);
        expect(h.fake.texts(), ['sig 0050 8246', 'sig 0050 8244']);
        expect(h.fake.requests.first.params, [0x34, 0x12]);
        expect(server.scenes, {0x1234});
      });
    });

    test('no scene server / no answer / register full / not kept', () {
      fakeAsync((async) {
        final h = SceneHarness(async);
        h.addNode('none', 0x0060, scene: false);
        expect(h.run(() => h.service.ops.store(h.nodes['none']!, 1)).result, MeshSceneNodeResult.noSceneServer);
        expect(h.fake.requests, isEmpty, reason: 'nothing sent to a node without Scene Setup Server');
        final silent = h.addNode('silent', 0x0070)..silent = true;
        final s1 = h.run(() => h.service.ops.store(h.nodes['silent']!, 1));
        expect(s1.result, MeshSceneNodeResult.noAnswer);
        expect(silent.got, hasLength(2), reason: 'one retry');
        h.addNode('full', 0x0080).full = true;
        final s2 = h.run(() => h.service.ops.store(h.nodes['full']!, 1));
        expect([s2.result, s2.detail], [MeshSceneNodeResult.failed, 'scene register full']);
        h.addNode('forgetful', 0x0090).forgetful = true;
        final s3 = h.run(() => h.service.ops.store(h.nodes['forgetful']!, 1));
        expect([s3.result, s3.detail], [MeshSceneNodeResult.failed, 'scene not in the register']);
      });
    });

    test('Recall (acknowledged, TID, transition / delay) and "not found"; Delete', () {
      fakeAsync((async) {
        final h = SceneHarness(async);
        final server = h.addNode('a', 0x0050)..scenes.add(7);
        final ok = h.run(() => h.service.ops.recall(h.nodes['a']!, 7, 0x21, transitionTime: 0x41, delay: 10));
        expect(ok.ok, isTrue);
        expect(h.fake.requests.last.params, [0x07, 0x00, 0x21, 0x41, 0x0A]);
        final missing = h.run(() => h.service.ops.recall(h.nodes['a']!, 8, 0x22));
        expect([missing.result, missing.detail], [MeshSceneNodeResult.failed, 'scene not found']);
        expect(h.run(() => h.service.ops.delete(h.nodes['a']!, 7)).ok, isTrue);
        expect(server.scenes, isEmpty);
        expect(h.run(() => h.service.ops.delete(h.nodes['a']!, 7)).ok, isTrue, reason: 'not found = not held');
      });
    });

    test('group recall: unacknowledged, 2 copies with one TID', () {
      fakeAsync((async) {
        final h = SceneHarness(async);
        h.run(() => h.service.ops.recallGroup(0xC001, 0x0102, 0x33));
        expect(h.fake.texts(), ['sendSig c001 8243', 'sendSig c001 8243']);
        expect(h.fake.requests.map((r) => r.params), [
          [0x02, 0x01, 0x33],
          [0x02, 0x01, 0x33],
        ]);
      });
    });
  });

  group('orchestration', () {
    test('create: states first, then a store on every member; result per node is saved', () {
      fakeAsync((async) {
        final h = SceneHarness(async);
        h.addNode('a', 0x0050);
        h.addNode('b', 0x0060, scene: false);
        final scene = sceneOf(['a', 'b', 'gone']);
        final report = h.run(() => h.service.store(scene));
        expect(h.applied.single.nodes.map((n) => n.nodeId), ['a', 'b', 'gone']);
        expect(report.nodes['a']!.ok, isTrue);
        expect(report.nodes['b']!.result, MeshSceneNodeResult.noSceneServer);
        expect(report.nodes['gone']!.result, MeshSceneNodeResult.notInNetwork);
        expect(report.noSceneServer, ['b']);
        expect(report.allOk, isFalse);
        final saved = h.repo.byId('m1')!;
        expect(saved.storedOkCount, 1);
        expect(saved.storedAt, isNotNull);
      });
    });

    test('edit: a member that was dropped gets a Scene Delete', () {
      fakeAsync((async) {
        final h = SceneHarness(async);
        final a = h.addNode('a', 0x0050);
        final b = h.addNode('b', 0x0060);
        h.run(() => h.service.store(sceneOf(['a', 'b'])));
        expect(b.scenes, {5});
        h.run(() => h.service.store(sceneOf(['a']), removedMembers: ['b']));
        expect(a.scenes, {5});
        expect(b.scenes, isEmpty);
      });
    });

    test('recall: acknowledged to every member with one TID, or via the group', () {
      fakeAsync((async) {
        final h = SceneHarness(async);
        h.addNode('a', 0x0050).scenes.add(5);
        h.addNode('b', 0x0060).scenes.add(5);
        final report = h.run(() => h.service.recall(sceneOf(['a', 'b'])));
        expect(report.allOk, isTrue);
        final tids = h.fake.requests.where((r) => r.opcode == 0x8242).map((r) => r.params![2]).toSet();
        expect(tids, hasLength(1));
        final viaGroup = h.run(() => h.service.recall(sceneOf(['a', 'b'])..groupAddress = 0xC009, viaGroup: true));
        expect(viaGroup.nodes, isEmpty);
        expect(h.fake.texts({'sendSig'}), ['sendSig c009 8243', 'sendSig c009 8243']);
      });
    });

    test('delete: kept in the app while a member did not answer; force removes it', () {
      fakeAsync((async) {
        final h = SceneHarness(async);
        h.addNode('a', 0x0050).scenes.add(5);
        final b = h.addNode('b', 0x0060)..scenes.add(5);
        final scene = sceneOf(['a', 'b']);
        h.run(() => h.repo.save(scene));
        b.silent = true;
        final report = h.run(() => h.service.delete(scene));
        expect(report.nodes['a']!.ok, isTrue);
        expect(report.nodes['b']!.result, MeshSceneNodeResult.noAnswer);
        expect(h.repo.byId('m1'), isNotNull);
        h.run(() => h.service.delete(scene, force: true));
        expect(h.repo.byId('m1'), isNull);
      });
    });
  });
}
