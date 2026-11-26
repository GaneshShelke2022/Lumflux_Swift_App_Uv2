// scene_test.dart - Lumflux Swift 1.1.0 (V0.6.0): scenes (design 4.9, MA-6).
//
// Storage of a scene entry (V0.5.x form and the V0.6.0 device form), how a scene finds its tiles
// (by panel device first, by position for old entries), the editor helpers, a scene run through the
// real CommandEngine against FakeMeshRequests in fake time (fake_async), the toast texts, and the
// SceneRepository on Hive in build/test_tmp (on D:).

import 'dart:io';

import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/services/scene_repository.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'fake_mesh_requests.dart';

const int kNodeA = 0x0010; // a KIPL panel: Lamp 1, Lamp 2, Fan 1, Do not disturb
const int kNodeB = 0x0030; // a generic node: two OnOff servers
const String uuidA = '0A0B0C0D-1111-2222-3333-444455556666';
const String uuidB = 'ffeeddcc-bbaa-9988-7766-554433221100';

Duration ms(int n) => Duration(milliseconds: n);

/// The tiles of node A (KIPL) and node B (generic), as the controller would list them.
class Tiles {
  final lamp1 = BasicCommandTile(nodeUnicastAddress: kNodeA, elementAddress: 0x11, deviceType: kDevSwitch, deviceNumber: 1);
  final lamp2 = BasicCommandTile(nodeUnicastAddress: kNodeA, elementAddress: 0x12, deviceType: kDevSwitch, deviceNumber: 2);
  final fan1 = BasicCommandTile(
    nodeUnicastAddress: kNodeA,
    elementAddress: 0x13,
    deviceType: kDevFan,
    deviceNumber: 1,
    hasLevel: true,
    levelSetOk: true,
    levelDp: 0x5201,
    levelMax: 4,
  );
  final dnd = BasicCommandTile(nodeUnicastAddress: kNodeA, elementAddress: 0x14, deviceType: kDevDoNotDisturb, deviceNumber: 1);
  final g1 = BasicCommandTile(nodeUnicastAddress: kNodeB, elementAddress: 0x31, deviceType: -1, deviceNumber: 1);
  final g2 = BasicCommandTile(nodeUnicastAddress: kNodeB, elementAddress: 0x32, deviceType: -1, deviceNumber: 2);

  late final List<SceneTile> nodeA = [
    SceneTile(nodeUuid: uuidA, tile: lamp1, label: 'Lamp 1'),
    SceneTile(nodeUuid: uuidA, tile: lamp2, label: 'Reading light'),
    SceneTile(nodeUuid: uuidA, tile: fan1, label: 'Fan 1'),
    SceneTile(nodeUuid: uuidA, tile: dnd, label: 'Do not disturb'),
  ];
  late final List<SceneTile> nodeB = [
    SceneTile(nodeUuid: uuidB, tile: g1, label: 'Lamp 1'),
    SceneTile(nodeUuid: uuidB, tile: g2, label: 'Lamp 2'),
  ];
  List<SceneTile> get all => [...nodeA, ...nodeB];
}

/// Curtain 1 of node A (element 0x15, with Level): Open / Stop / Close buttons on the home page.
SceneTile curtainTile() => SceneTile(
    nodeUuid: uuidA,
    tile: BasicCommandTile(
        nodeUnicastAddress: kNodeA, elementAddress: 0x15, deviceType: kDevCurtain, deviceNumber: 1, hasLevel: true, levelSetOk: true),
    label: 'Curtain 1');

SceneLamp dev(int type, int number, {bool on = true, int index = 0}) =>
    SceneLamp(elementIndex: index, deviceType: type, deviceNumber: number, isOn: on);

SceneLamp old(int index, {bool on = true}) => SceneLamp(elementIndex: index, isOn: on);

SceneModel sceneOf(Map<String, List<SceneLamp>> nodes, {String id = 'scene_1', String name = 'Evening'}) =>
    SceneModel(id: id, name: name, nodes: [
      for (final e in nodes.entries) SceneNode(nodeId: e.key, lamps: e.value),
    ]);

/// The (element address, on) pairs of [targets], for compact expectations.
List<(int, bool)> pairs(SceneTargets targets) => [for (final t in targets.targets) (t.$1.tile.elementAddress, t.$2)];

/// A CommandEngine over FakeMeshRequests in fake time; Sets are answered with the target after
/// 100 ms, except for the addresses in [silent] (no answer) and [refusing] (the old state).
class Bench {
  Bench(this.async) {
    fake = FakeMeshRequests(elapsed: () => async.elapsed);
    engine = CommandEngine(requests: fake, now: async.getClock(DateTime(2026, 10, 16)).now, tapDebounce: Duration.zero);
    fake.onRequest = (r) {
      if (r.kind != 'onOffSet' || silent.contains(r.address)) return;
      final value = refusing.contains(r.address) ? !r.onOff! : r.onOff!;
      fake.later(ms(100), () => fake.emitOnOff(r.address!, value));
    };
  }

  final FakeAsync async;
  late final FakeMeshRequests fake;
  late final CommandEngine engine;
  final Set<int> silent = {};
  final Set<int> refusing = {};

  List<String> sends() => fake.texts({'onOffSet'});

  /// Runs [targets] through the engine and lets fake time pass until every Set has ended.
  SceneRunResult run(SceneTargets targets) {
    engine.setTiles([for (final t in targets.targets) t.$1.tile]);
    SceneRunResult? result;
    runSceneTargets(targets, engine.bulkOnOff).then((r) => result = r);
    async.elapse(const Duration(seconds: 10));
    expect(result, isNotNull, reason: 'the run ends');
    return result!;
  }
}

void main() {
  group('scene entry storage', () {
    test('a V0.6.0 entry keeps its device; a V0.5.x entry has its position only', () {
      final entry = dev(kDevFan, 1, on: false, index: 2);
      final map = entry.toMap();
      expect(map, {'elementIndex': 2, 'deviceType': 0x51, 'deviceNumber': 1, 'isOn': false});
      final back = SceneLamp.fromMap(map);
      expect((back.elementIndex, back.deviceType, back.deviceNumber, back.isOn, back.hasDevice), (2, 0x51, 1, false, true));

      final v05 = SceneLamp.fromMap({'elementIndex': 1, 'isOn': true});
      expect(v05.hasDevice, isFalse);
      expect(v05.elementIndex, 1);
      expect(v05.toMap(), {'elementIndex': 1, 'isOn': true}, reason: 'no device keys for an old entry');
    });

    test('loose and broken values: numbers as Hive returns them, half a device, out of range', () {
      final loose = SceneLamp.fromMap(<dynamic, dynamic>{'elementIndex': 3.0, 'deviceType': 0, 'deviceNumber': 4.0});
      expect((loose.elementIndex, loose.deviceType, loose.deviceNumber, loose.isOn), (3, 0, 4, true));
      expect(SceneLamp.fromMap({'elementIndex': 0, 'deviceType': 0}).hasDevice, isFalse, reason: 'number missing');
      expect(SceneLamp.fromMap({'elementIndex': 0, 'deviceType': 300, 'deviceNumber': 1}).hasDevice, isFalse);
      expect(SceneLamp.fromMap({'deviceType': 'x', 'deviceNumber': 1}).elementIndex, -1, reason: 'no position');
    });

    test('a scene round trip through the loose maps Hive hands back', () {
      final scene = sceneOf({
        uuidA: [dev(kDevSwitch, 1, index: 0), old(1, on: false)],
        uuidB: [old(0)],
      });
      final loose = _loosen(scene.toMap()) as Map;
      final back = SceneModel.fromMap(loose);
      expect(back.toMap(), scene.toMap());
      expect(back.lampCount, 3);
      expect(back.clone().toMap(), scene.toMap());
    });
  });

  group('a scene finds its tiles (design 4.9)', () {
    test('by panel device: the entries of node A switch Reading light ON and Fan 1 OFF', () {
      final t = Tiles();
      final targets = SceneTargets.resolve(
          sceneOf({uuidA: [dev(kDevSwitch, 2, index: 1), dev(kDevFan, 1, on: false, index: 2)]}), t.all);
      expect(pairs(targets), [(0x12, true), (0x13, false)]);
      expect((targets.missingLamps, targets.missingNodes, targets.entries), (0, 0, 2));
    });

    test('the device wins over a stale position (the panel program moved it)', () {
      final t = Tiles();
      // stored when Fan 1 was the first tile; it is the third one now
      final targets = SceneTargets.resolve(sceneOf({uuidA: [dev(kDevFan, 1, index: 0)]}), t.all);
      expect(pairs(targets), [(0x13, true)]);
    });

    test('V0.5.x entries and generic nodes go by position', () {
      final t = Tiles();
      final targets = SceneTargets.resolve(sceneOf({uuidA: [old(1, on: false)], uuidB: [old(0), old(1)]}), t.all);
      expect(pairs(targets), [(0x12, false), (0x31, true), (0x32, true)]);
    });

    test('a device the panel no longer has is skipped, not replaced by the tile at its position', () {
      final t = Tiles();
      final targets = SceneTargets.resolve(sceneOf({uuidA: [dev(kDevSwitch, 5, index: 0), old(9)]}), t.all);
      expect(targets.isEmpty, isTrue);
      expect(targets.missingLamps, 2);
      expect(targets.describe(), '0 tiles, 2 of 2 entries not found');
    });

    test('a node without tiles counts as missing; UUIDs match with or without dashes, any case', () {
      final t = Tiles();
      final targets = SceneTargets.resolve(
          sceneOf({
            uuidA.toLowerCase().replaceAll('-', ''): [dev(kDevSwitch, 1)],
            'deadbeef-0000-0000-0000-000000000000': [old(0), old(1)],
          }),
          t.all);
      expect(pairs(targets), [(0x11, true)]);
      expect((targets.missingNodes, targets.missingLamps), (1, 2));
      expect(targets.describe(), '1 tiles, 2 of 3 entries not found (1 nodes without tiles)');
    });

    test('a tile named twice is switched once, as the first entry says', () {
      final t = Tiles();
      final targets = SceneTargets.resolve(sceneOf({uuidA: [old(0, on: false), dev(kDevSwitch, 1)]}), t.all);
      expect(pairs(targets), [(0x11, false)]);
    });

    test('a tile without Generic OnOff cannot be in a scene', () {
      final levelOnly = BasicCommandTile(
          nodeUnicastAddress: kNodeA, elementAddress: 0x15, deviceType: kDevDimmer, deviceNumber: 1, hasOnOff: false, hasLevel: true);
      final tiles = [SceneTile(nodeUuid: uuidA, tile: levelOnly, label: 'Dimmer 1')];
      final targets = SceneTargets.resolve(sceneOf({uuidA: [dev(kDevDimmer, 1)]}), tiles);
      expect(targets.isEmpty, isTrue);
      expect(targets.missingLamps, 1);
    });

    test('fix_lumflux R10: a lone set temperature (16..32, no off value) cannot be in a scene', () {
      final lone = BasicCommandTile(
          nodeUnicastAddress: kNodeA,
          elementAddress: 0x17,
          deviceType: kDevThermostat,
          deviceNumber: 1,
          hasLevel: true,
          onOffOnOk: false,
          levelSetOk: true,
          levelDp: 0x7301,
          levelMin: 16,
          levelMax: 32);
      final tile = SceneTile(nodeUuid: uuidA, tile: lone, label: 'Thermostat 1');
      expect((tile.offOnly, tile.canSwitch), (true, false));
      final targets = SceneTargets.resolve(sceneOf({uuidA: [dev(kDevThermostat, 1, on: false)]}), [tile]);
      expect(targets.isEmpty, isTrue);
      expect(targets.missingLamps, 1);
      expect(SceneTargets.all([tile], false).isEmpty, isTrue);
    });

    test('All ON / All OFF: every ready tile with a switch, curtains left alone, whatever nodes says', () {
      final t = Tiles();
      final unbound = BasicCommandTile(nodeUnicastAddress: kNodeB, elementAddress: 0x33, deviceType: -1, deviceNumber: 3);
      final tiles = [...t.all, curtainTile(), SceneTile(nodeUuid: uuidB, tile: unbound, label: 'Lamp 3', ready: false)];
      final allOn = SceneTargets.forScene(SceneModel(id: SceneModel.idAllOn, name: 'All ON'), tiles);
      // Lumflux 1.4.0 review fix (L-4): loads only - the Do-not-disturb service (0x14) is left alone too
      expect(pairs(allOn), [(0x11, true), (0x12, true), (0x13, true), (0x31, true), (0x32, true)]);
      final allOff = SceneTargets.forScene(
          SceneModel(id: SceneModel.idAllOff, name: 'All OFF', nodes: [SceneNode(nodeId: uuidA, lamps: [old(0)])]), t.all);
      expect(allOff.length, 5);
      expect(allOff.targets.every((p) => p.$2 == false), isTrue);
      expect(SceneModel(id: SceneModel.idNightMode, name: 'Night Mode').isAllOnOff, isFalse);
    });

    test('a user scene may open or close a curtain (OnOff 1 / 0, C-7) and sends to a tile not bound yet', () {
      final t = Tiles();
      final notReady = SceneTile(nodeUuid: uuidB, tile: t.g2, label: 'Lamp 2', ready: false);
      final tiles = [...t.nodeA, curtainTile(), t.nodeB[0], notReady];
      final targets = SceneTargets.resolve(
          sceneOf({uuidA: [dev(kDevCurtain, 1, on: false)], uuidB: [old(1)]}), tiles);
      expect(pairs(targets), [(0x15, false), (0x32, true)]);
    });

    test('SceneTile: device, OFF-only and labels', () {
      final t = Tiles();
      expect(t.nodeA[2].hasDevice, isTrue);
      expect(t.nodeB[0].hasDevice, isFalse, reason: 'generic node: type -1');
      final lone = SceneTile(
          nodeUuid: uuidA,
          tile: BasicCommandTile(nodeUnicastAddress: kNodeA, elementAddress: 0x16, deviceType: kDevFan, deviceNumber: 2, onOffOnOk: false),
          label: 'Fan 2');
      expect((lone.offOnly, lone.canSwitch), (true, true));
      final targets = SceneTargets.resolve(sceneOf({uuidA: [dev(kDevSwitch, 2)]}), t.all);
      expect(targets.labelOf(t.lamp2), 'Reading light');
      expect(targets.labelOf(t.g1), 'element 0x0031', reason: 'a tile that is not a target');
    });
  });

  group('editor helpers', () {
    test('upgradeFor writes position + device, drops what has no tile and doubles, keeps OFF-only OFF', () {
      final t = Tiles();
      final lone = BasicCommandTile(
          nodeUnicastAddress: kNodeA, elementAddress: 0x15, deviceType: kDevFan, deviceNumber: 2, onOffOnOk: false);
      final tiles = [...t.nodeA, SceneTile(nodeUuid: uuidA, tile: lone, label: 'Fan 2')];
      final node = SceneNode(nodeId: uuidA, lamps: [
        old(1, on: false), // Reading light, old form
        dev(kDevSwitch, 2), // the same tile again
        old(7), // no tile at position 7
        dev(kDevThermostat, 1), // the panel has no thermostat
        dev(kDevFan, 2, index: 9), // OFF-only tile stored as ON
      ]);
      node.upgradeFor(tiles);
      expect([for (final l in node.lamps) l.toMap()], [
        {'elementIndex': 1, 'deviceType': kDevSwitch, 'deviceNumber': 2, 'isOn': false},
        {'elementIndex': 4, 'deviceType': kDevFan, 'deviceNumber': 2, 'isOn': false},
      ]);

      final notLoaded = SceneNode(nodeId: uuidA, lamps: [old(7)]);
      notLoaded.upgradeFor(const []);
      expect(notLoaded.lamps.single.elementIndex, 7, reason: 'no tiles yet: entries stay');
    });

    test('generic node: upgradeFor keeps the position form', () {
      final t = Tiles();
      final node = SceneNode(nodeId: uuidB, lamps: [old(1)]);
      node.upgradeFor(t.nodeB);
      expect(node.lamps.single.toMap(), {'elementIndex': 1, 'isOn': true});
    });

    test('a new node gets every switchable tile, ON; indexOfTile finds old and new entries', () {
      final t = Tiles();
      final lamps = SceneNode.lampsForNewNode(t.nodeA);
      expect([for (final l in lamps) (l.elementIndex, l.deviceType, l.deviceNumber, l.isOn)], [
        (0, kDevSwitch, 1, true),
        (1, kDevSwitch, 2, true),
        (2, kDevFan, 1, true),
        (3, kDevDoNotDisturb, 1, true),
      ]);
      final node = SceneNode(nodeId: uuidA, lamps: [old(2), dev(kDevSwitch, 1)]);
      expect(node.indexOfTile(t.nodeA[2], 2), 0);
      expect(node.indexOfTile(t.nodeA[0], 0), 1);
      expect(node.indexOfTile(t.nodeA[1], 1), -1);
    });
  });

  group('a scene run through CommandEngine.bulkOnOff (design 4.7)', () {
    test('every tile answers: one bulk, nodes interleaved, truth from the statuses, no toast', () {
      fakeAsync((async) {
        final b = Bench(async);
        final t = Tiles();
        final targets = SceneTargets.resolve(
            sceneOf({uuidA: [dev(kDevSwitch, 1), dev(kDevSwitch, 2, on: false)], uuidB: [old(0)]}), t.all);
        t.lamp2.onOff = true;
        final result = b.run(targets);
        expect(b.sends(), ['onOffSet 0011 on', 'onOffSet 0031 on', 'onOffSet 0012 off']);
        expect(result.bulk!.okCount, 3);
        expect((result.ok, result.toast), (true, null));
        expect((t.lamp1.onOff, t.lamp2.onOff, t.g1.onOff), (true, false, true));
        expect(t.lamp1.pendingOnOff, isNull);
      });
    });

    test('only tiles whose state differs are sent', () {
      fakeAsync((async) {
        final b = Bench(async);
        final t = Tiles();
        t.lamp1.onOff = true;
        final result = b.run(SceneTargets.resolve(sceneOf({uuidA: [dev(kDevSwitch, 1), dev(kDevSwitch, 2)]}), t.all));
        expect(b.sends(), ['onOffSet 0012 on']);
        expect(result.bulk!.results.first.skipped, isTrue);
        expect(result.toast, isNull);
      });
    });

    test('no answer and not switched: the toast names those tiles by label, nothing is reverted', () {
      fakeAsync((async) {
        final b = Bench(async);
        final t = Tiles();
        b.silent.add(0x12);
        b.refusing.add(0x13);
        t.lamp2.onOff = false;
        t.fan1.onOff = false;
        final result = b.run(SceneTargets.resolve(
            sceneOf({uuidA: [dev(kDevSwitch, 1), dev(kDevSwitch, 2), dev(kDevFan, 1)]}), t.all));
        expect(result.bulk!.count(CommandOutcome.noAnswer), 1);
        expect(result.bulk!.count(CommandOutcome.notApplied), 1);
        expect(result.problemTiles, [t.lamp2, t.fan1]);
        expect(result.toast, 'No answer: Reading light. Not switched: Fan 1.');
        expect(result.ok, isFalse);
        expect(t.lamp2.onOff, isFalse, reason: 'statuses are the truth; nothing reverted or invented');
        expect(t.lamp2.pendingOnOff, isNull);
        expect(b.sends().where((s) => s.startsWith('onOffSet 0012')), hasLength(2), reason: 'one retry');
      });
    });

    test('no proxy link: nothing is sent, the toast says so', () {
      fakeAsync((async) {
        final b = Bench(async);
        final t = Tiles();
        b.fake.linkUp = false;
        final result = b.run(SceneTargets.resolve(sceneOf({uuidA: [dev(kDevSwitch, 1)], uuidB: [old(1)]}), t.all));
        expect(b.sends(), isEmpty);
        expect(result.bulk!.count(CommandOutcome.noLink), 2);
        expect(result.toast, SceneToastText.noLink);
      });
    });

    test('an OFF-only tile with an ON target is refused by the engine and not named', () {
      fakeAsync((async) {
        final b = Bench(async);
        final lone = BasicCommandTile(
            nodeUnicastAddress: kNodeA, elementAddress: 0x15, deviceType: kDevFan, deviceNumber: 2, onOffOnOk: false);
        final t = Tiles();
        final tiles = [...t.nodeA, SceneTile(nodeUuid: uuidA, tile: lone, label: 'Fan 2')];
        final result = b.run(SceneTargets.resolve(sceneOf({uuidA: [dev(kDevFan, 2), dev(kDevSwitch, 1)]}), tiles));
        expect(b.sends(), ['onOffSet 0011 on']);
        expect(result.bulk!.count(CommandOutcome.refused), 1);
        expect((result.ok, result.toast), (true, null));
      });
    });

    test('entries not found are reported after a run that went well', () {
      fakeAsync((async) {
        final b = Bench(async);
        final t = Tiles();
        final result = b.run(SceneTargets.resolve(sceneOf({uuidA: [dev(kDevSwitch, 1), dev(kDevSwitch, 9)]}), t.all));
        expect(b.sends(), ['onOffSet 0011 on']);
        expect(result.ok, isFalse);
        expect(result.toast, '1 device of this scene was not found.');
      });
    });

    test('nothing to send: an empty scene, a scene whose devices are gone, no tiles for All ON', () {
      fakeAsync((async) {
        final b = Bench(async);
        final t = Tiles();
        final empty = b.run(SceneTargets.resolve(sceneOf({}), t.all));
        expect((empty.bulk, empty.toast), (null, SceneToastText.empty));
        final gone = b.run(SceneTargets.resolve(sceneOf({'cafe0000-0000-0000-0000-000000000000': [old(0)]}), t.all));
        expect(gone.toast, SceneToastText.nothingFound);
        final noTiles = b.run(SceneTargets.forScene(SceneModel(id: SceneModel.idAllOff, name: 'All OFF'), const []));
        expect(noTiles.toast, SceneToastText.noTiles);
        expect(b.sends(), isEmpty);
      });
    });

    test('many silent tiles: the toast names four and counts the rest', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tiles = [
          for (var n = 1; n <= 6; n++)
            SceneTile(
                nodeUuid: uuidA,
                tile: BasicCommandTile(nodeUnicastAddress: kNodeA, elementAddress: kNodeA + n, deviceNumber: n),
                label: 'Lamp $n'),
        ];
        b.silent.addAll([for (var n = 1; n <= 6; n++) kNodeA + n]);
        final result = b.run(SceneTargets.resolve(
            sceneOf({uuidA: [for (var n = 1; n <= 6; n++) dev(kDevSwitch, n)]}), tiles));
        expect(result.toast, 'No answer: Lamp 1, Lamp 2, Lamp 3, Lamp 4 and 2 more.');
      });
    });
  });

  group('SceneRepository (Hive box "scenes" in build/test_tmp)', () {
    late Directory dir;

    setUp(() {
      dir = Directory('build/test_tmp/scene_repository_${DateTime.now().microsecondsSinceEpoch}');
      dir.createSync(recursive: true);
      Hive.init(dir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('a new box gets the four default scenes; they cannot be deleted', () async {
      final repo = SceneRepository();
      await repo.init();
      expect([for (final s in repo.scenes) s.id],
          [SceneModel.idAllOn, SceneModel.idAllOff, SceneModel.idNightMode, SceneModel.idPartyMode]);
      expect(await repo.deleteScene(SceneModel.idNightMode), isFalse);
      expect(repo.nextOrder, 4);
      expect(File('${dir.path}/scenes.hive').existsSync(), isTrue);
    });

    test('a scene with V0.6.0 entries survives a restart; nextOrder follows the highest order', () async {
      final repo = SceneRepository();
      await repo.init();
      final scene = sceneOf({uuidA: [dev(kDevFan, 1, on: false, index: 2), old(0)]})..order = repo.nextOrder;
      await repo.saveScene(scene);
      expect(repo.isNameUnique(' evening '), isFalse);
      expect(repo.isNameUnique('Evening', excludeId: scene.id), isTrue);
      await Hive.close();

      final again = SceneRepository();
      await again.init();
      expect(again.getSceneById(scene.id)!.toMap(), scene.toMap());
      expect(again.scenes.last.id, scene.id);
      expect(again.nextOrder, 5);
      expect(await again.deleteScene(scene.id), isTrue);
      expect(again.getSceneById(scene.id), isNull);
    });

    test('missing default scenes are put back; an edited default is kept', () async {
      final box = await Hive.openBox<Map>(SceneRepository.boxName);
      final night = SceneRepository.defaultScenes()[2]..nodes = [SceneNode(nodeId: uuidA, lamps: [old(0)])];
      await box.put(night.id, night.toMap());
      await box.put('scene_9', sceneOf({uuidB: [old(1)]}, id: 'scene_9', name: 'Mine').toMap());
      await box.close();

      final repo = SceneRepository();
      await repo.init();
      expect(repo.scenes, hasLength(5), reason: 'the 4 defaults (3 put back, Night Mode kept) + Mine');
      expect(repo.getSceneById(SceneModel.idAllOn), isNotNull);
      expect(repo.getSceneById('scene_9'), isNotNull);
      expect(repo.getSceneById(SceneModel.idNightMode)!.lampCount, 1);
    });

    test('import: 1.0.0 scenes load as position entries, unreadable entries are skipped', () async {
      final repo = SceneRepository();
      await repo.init();
      await repo.importScenes([
        {
          'id': 'scene_100',
          'name': 'Old one',
          'order': 7,
          'nodes': [
            {
              'nodeId': uuidA,
              'lamps': [
                {'elementIndex': 1, 'isOn': false},
              ],
            },
          ],
        },
        {'name': 'no id'},
        'not a map',
      ]);
      final imported = repo.getSceneById('scene_100')!;
      expect(imported.nodes.single.lamps.single.hasDevice, isFalse);
      expect(repo.scenes, hasLength(5));
      final t = Tiles();
      expect(pairs(SceneTargets.forScene(imported, t.all)), [(0x12, false)]);
      expect(repo.exportScenes().firstWhere((m) => m['id'] == 'scene_100')['nodes'], isNotEmpty);
    });
  });
}

/// The map with every `Map<String, ...>` turned into `Map<dynamic, dynamic>` and every typed list
/// into `List<dynamic>`, as Hive hands them back.
Object? _loosen(Object? v) {
  if (v is Map) return <dynamic, dynamic>{for (final e in v.entries) e.key: _loosen(e.value)};
  if (v is List) return <dynamic>[for (final e in v) _loosen(e)];
  return v;
}
