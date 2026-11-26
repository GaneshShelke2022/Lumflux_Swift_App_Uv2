// lamp_tiles_test.dart - Lumflux Swift 1.1.0 (V0.6.0, MA-5): the tiles and the per-node health the
// views show (design 4.4 tile model and controls, 4.8 banners), in lib/controllers/lamp_tiles.dart.
//
// Tiles are built from fake compositions (FakeNode, as the plugin reports them) with and without a
// MAP and a store record; a LampElement then runs through the real CommandEngine against
// FakeMeshRequests in fake time.

import 'package:ble_mesh_app/controllers/lamp_tiles.dart';
import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:ble_mesh_app/mesh/mesh_link.dart' show NodeReach;
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_mesh_requests.dart';
import 'kipl_test_support.dart';

const String uuidA = '0A0B0C0D-1111-2222-3333-444455556666';
const int unicastA = 0x0010;

/// bench_mesh4: switches 1..4 (C-6.3 Locations 0x0001..0x0004).
FakeNode benchMesh4() => FakeNode.kipl(uuid: uuidA, unicast: unicastA, devices: [
      for (var n = 1; n <= 4; n++) TestDeviceElement(locationOf(kDevSwitch, n)),
    ]);

/// A panel with Lamp 1, Fan 1 (Level), Curtain 1 (Level), Thermostat 1 (Level).
FakeNode mixedPanel() => FakeNode.kipl(uuid: uuidA, unicast: unicastA, devices: [
      TestDeviceElement(locationOf(kDevSwitch, 1)),
      TestDeviceElement(locationOf(kDevFan, 1), level: true),
      TestDeviceElement(locationOf(kDevCurtain, 1), level: true),
      TestDeviceElement(locationOf(kDevThermostat, 1), level: true),
    ]);

/// A record in which the models of [elements] are bound (status 0x00).
NodeConfigRecord recordWithBinds(List<int> elements, {bool level = false}) {
  final rec = NodeConfigRecord(uuid: uuidA, unicast: unicastA);
  for (final e in elements) {
    rec.noteBind(e, kSigGenericOnOffServer, kStatusSuccess);
    if (level) rec.noteBind(e, kSigGenericLevelServer, kStatusSuccess);
  }
  return rec;
}

List<LampElement> build(FakeNode node,
        {KiplDeviceMap? map,
        NodeConfigRecord? record,
        bool configuring = false,
        bool runFinished = false,
        List<LampElement> previous = const []}) =>
    buildNodeTiles(
      nodeUuid: node.uuid,
      unicast: node.unicast,
      composition: node.composition,
      map: map,
      record: record,
      configuring: configuring,
      runFinished: runFinished,
      previous: previous,
    );

void main() {
  group('buildNodeTiles (design 4.4)', () {
    test('bench_mesh4: 4 tiles Lamp 1..4 at unicast+1..4; element 0 (the panel) is no tile', () {
      final tiles = build(benchMesh4());
      expect(tiles.map((t) => t.label), ['Lamp 1', 'Lamp 2', 'Lamp 3', 'Lamp 4']);
      expect(tiles.map((t) => t.elementIndex), [1, 2, 3, 4]);
      expect(tiles.map((t) => t.elementAddress), [0x11, 0x12, 0x13, 0x14]);
      expect(tiles.map((t) => t.location), [1, 2, 3, 4]);
      for (final t in tiles) {
        expect(t.nodeUuid, uuidA);
        expect(t.nodeUnicastAddress, unicastA);
        expect(t.deviceType, kDevSwitch);
        expect(t.hasSwitch, isTrue);
        expect(t.hasSlider, isFalse);
        expect(t.hasCurtainButtons, isFalse);
        expect(t.onOffOnOk, isTrue, reason: 'no MAP: ON accepted');
        expect(t.userLabel, isFalse);
      }
      expect(tiles.map((t) => t.deviceNumber), [1, 2, 3, 4]);
    });

    test('no composition or no unicast -> no tiles', () {
      final node = benchMesh4();
      expect(buildNodeTiles(nodeUuid: uuidA, unicast: unicastA, composition: null), isEmpty);
      expect(buildNodeTiles(nodeUuid: uuidA, unicast: 0, composition: node.composition), isEmpty);
    });

    test('bind state: ready when every model is bound; binding before the first run or while configuring; '
        'failed after a run', () {
      final node = benchMesh4();
      final rec = recordWithBinds([1, 2]);
      expect(build(node, record: rec).map((t) => t.bindState),
          [LampBindState.ready, LampBindState.ready, LampBindState.binding, LampBindState.binding]);
      expect(build(node, record: rec, runFinished: true, configuring: true).map((t) => t.bindState).skip(2),
          [LampBindState.binding, LampBindState.binding]);
      expect(build(node, record: rec, runFinished: true).map((t) => t.bindState).skip(2),
          [LampBindState.failed, LampBindState.failed]);
      // a bind answered with an error is not "bound"
      rec.noteBind(3, kSigGenericOnOffServer, kStatusInvalidModel);
      expect(build(node, record: rec, runFinished: true)[2].bindState, LampBindState.failed);
      // a tile with OnOff + Level needs both bound
      final mixed = mixedPanel();
      final partial = NodeConfigRecord(uuid: uuidA, unicast: unicastA)
        ..noteBind(2, kSigGenericOnOffServer, kStatusSuccess);
      expect(build(mixed, record: partial, runFinished: true)[1].bindState, LampBindState.failed);
      partial.noteBind(2, kSigGenericLevelServer, kStatusSuccess);
      expect(build(mixed, record: partial, runFinished: true)[1].bindState, LampBindState.ready);
    });

    test('user labels come from the record, keyed by device (they survive a re-add)', () {
      final rec = NodeConfigRecord(uuid: uuidA, unicast: unicastA)
        ..setLabel(const KiplDeviceId(kDevSwitch, 2), 'Reading light');
      final tiles = build(benchMesh4(), record: rec);
      expect(tiles[1].label, 'Reading light');
      expect(tiles[1].userLabel, isTrue);
      expect(tiles[1].labelDevice, const KiplDeviceId(kDevSwitch, 2));
      expect(tiles[0].label, 'Lamp 1');
      // a re-provisioned board (new unicast) keeps the label
      rec
        ..clearConfiguration()
        ..unicast = 0x0040;
      final again = buildNodeTiles(
          nodeUuid: uuidA,
          unicast: 0x0040,
          composition: FakeNode.kipl(uuid: uuidA, unicast: 0x0040, devices: [
            for (var n = 1; n <= 4; n++) TestDeviceElement(locationOf(kDevSwitch, n)),
          ]).composition,
          record: rec);
      expect(again[1].label, 'Reading light');
      expect(again[1].elementAddress, 0x42);
    });

    test('mixed panel with its MAP: fan slider 0..4, curtain buttons, thermostat 16..32', () {
      final node = mixedPanel();
      final map = KiplDeviceMap.fromPages(node.mapPages)!;
      final tiles = build(node, map: map, record: recordWithBinds([1, 2, 3, 4], level: true));
      expect(tiles.map((t) => t.label), ['Lamp 1', 'Fan 1', 'Curtain 1', 'Thermostat 1']);
      final fan = tiles[1];
      expect(fan.hasSlider, isTrue);
      expect(fan.hasSwitch, isTrue);
      expect((fan.levelMin, fan.levelMax, fan.levelDp), (0, 4, 0x5201));
      final curtain = tiles[2];
      expect(curtain.hasCurtainButtons, isTrue);
      expect(curtain.hasSwitch, isFalse, reason: 'a curtain gets Open / Stop / Close, no switch');
      expect(curtain.hasSlider, isFalse);
      final thermostat = tiles[3];
      expect(thermostat.hasSlider, isTrue);
      expect((thermostat.levelMin, thermostat.levelMax), (16, 32));
      expect(tiles[0].hasSlider, isFalse);
    });

    test('a lone-value device (MAP b2 clear) gets an off-only switch', () {
      final node = FakeNode.kipl(uuid: uuidA, unicast: unicastA, devices: [
        TestDeviceElement(locationOf(kDevFan, 1), level: true),
      ]);
      final pages = encodeMapPages(entries: const [
        KiplMapEntry(
            element: 1,
            type: kDevFan,
            number: 1,
            flags: kMapFlagOnOff | kMapFlagLevel | kMapFlagLevelSetOk,
            dpWord: 0x5201,
            min: 0,
            max: 4),
      ], runningHash: node.composition.layoutHash()!);
      final tile = build(node, map: KiplDeviceMap.fromPages(pages)).single;
      expect(tile.offOnly, isTrue);
      expect(tile.onOffOnOk, isFalse);
      expect(tile.hasSlider, isTrue);
    });

    test('fix_lumflux R8: a MAP of another layout (MISMATCH) does not drive the tiles: the C-7 defaults', () {
      // the composition says Fan 1 (Level 0..4); the cached MAP is another device list's, whose entry
      // for element 1 is a thermostat-like value 16..32 that refuses ON and Level
      final node = FakeNode.kipl(uuid: uuidA, unicast: unicastA, devices: [
        TestDeviceElement(locationOf(kDevFan, 1), level: true),
      ]);
      final foreignPages = encodeMapPages(entries: const [
        KiplMapEntry(element: 1, type: kDevThermostat, number: 1, flags: kMapFlagOnOff | kMapFlagLevel,
            dpWord: 0x7301, min: 16, max: 32),
      ], runningHash: 0x12345678);
      final foreign = KiplDeviceMap.fromPages(foreignPages)!;
      expect(node.composition.matchesMap(foreign), isFalse);
      final tile = build(node, map: foreign).single;
      expect(tile.label, 'Fan 1');
      expect((tile.levelMin, tile.levelMax, tile.levelDp), (0, 4, 0x5201), reason: 'C-7 defaults of a fan');
      expect(tile.onOffOnOk, isTrue);
      expect(tile.levelSetOk, isTrue);
      // control: the node's own MAP is used
      final own = KiplDeviceMap.fromPages(node.mapPages)!;
      final ownTile = build(node, map: own).single;
      expect((ownTile.levelMin, ownTile.levelMax), (0, 4));
      expect(ownTile.levelSetOk, isTrue);
    });

    test('fix_lumflux R10: a lone set temperature (16..32, no raw 0) has no switch; a lone fan (0..4) keeps '
        'its off-only switch', () {
      final node = FakeNode.kipl(uuid: uuidA, unicast: unicastA, devices: [
        TestDeviceElement(locationOf(kDevThermostat, 1), level: true),
        TestDeviceElement(locationOf(kDevFan, 1), level: true),
      ]);
      final pages = encodeMapPages(entries: const [
        // C-8.2 flags 0x0B: OnOff server, Level server, Level Set accepted, OnOff Set 1 refused
        KiplMapEntry(element: 1, type: kDevThermostat, number: 1,
            flags: kMapFlagOnOff | kMapFlagLevel | kMapFlagLevelSetOk, dpWord: 0x7301, min: 16, max: 32),
        KiplMapEntry(element: 2, type: kDevFan, number: 1,
            flags: kMapFlagOnOff | kMapFlagLevel | kMapFlagLevelSetOk, dpWord: 0x5201, min: 0, max: 4),
      ], runningHash: node.composition.layoutHash()!);
      final tiles = build(node, map: KiplDeviceMap.fromPages(pages), record: recordWithBinds([1, 2], level: true));
      final thermostat = tiles[0];
      expect(thermostat.offOnly, isTrue);
      expect(thermostat.hasSwitch, isFalse, reason: 'OFF would set raw 0, outside 16..32: the node refuses it');
      expect(thermostat.hasSlider, isTrue);
      expect(tileCanSwitch(thermostat), isFalse);
      final fan = tiles[1];
      expect(fan.offOnly, isTrue);
      expect(fan.hasSwitch, isTrue);
      expect(tileCanSwitch(fan), isTrue);
    });

    test('a generic node: one OnOff tile per server, "Lamp n", device type -1', () {
      final node = FakeNode(uuid: uuidA, unicast: 0x0030, elements: [
        {
          'address': 0x30,
          'locationDescriptor': 0,
          'models': [
            {'modelId': kSigConfigurationServer},
            {'modelId': kSigGenericOnOffServer},
          ],
        },
        {
          'address': 0x31,
          'locationDescriptor': 0,
          'models': [
            {'modelId': kSigGenericOnOffServer},
            {'modelId': kSigGenericLevelServer},
          ],
        },
        {
          'address': 0x32,
          'locationDescriptor': 0,
          'models': [
            {'modelId': 0x1100},
          ],
        },
      ]);
      final tiles = build(node);
      expect(tiles.map((t) => t.label), ['Lamp 1', 'Lamp 2']);
      expect(tiles.map((t) => t.elementAddress), [0x30, 0x31]);
      expect(tiles.map((t) => t.deviceType), [-1, -1]);
      expect(tiles.map((t) => t.deviceNumber), [1, 2]);
      expect(tiles.every((t) => !t.hasLevel && !t.hasSlider), isTrue, reason: 'generic mode is OnOff only (D9)');
    });

    test('a rebuild keeps the tile objects, their truth and pending targets; a new layout gets new tiles', () {
      final node = benchMesh4();
      final first = build(node);
      first[0]
        ..onOff = true
        ..pendingOnOff = false;
      final rec = recordWithBinds([1, 2, 3, 4])..setLabel(const KiplDeviceId(kDevSwitch, 1), 'Hall');
      final second = build(node, record: rec, previous: first);
      expect(identical(second[0], first[0]), isTrue);
      expect(second[0].onOff, isTrue);
      expect(second[0].pendingOnOff, isFalse);
      expect(second[0].label, 'Hall');
      expect(second[0].bindState, LampBindState.ready);
      // the panel's program changed: element 1 is now Fan 1
      final changed = FakeNode.kipl(uuid: uuidA, unicast: unicastA, devices: [
        TestDeviceElement(locationOf(kDevFan, 1), level: true),
      ]);
      final third = build(changed, previous: second);
      expect(identical(third[0], first[0]), isFalse);
      expect(third[0].onOff, isNull);
      expect(third[0].label, 'Fan 1');
    });
  });

  group('LampElement', () {
    LampElement lamp({int type = kDevSwitch, bool level = false, int lo = 0, int hi = 1}) => LampElement(
          nodeUuid: uuidA,
          nodeUnicastAddress: unicastA,
          elementIndex: 1,
          elementAddress: 0x11,
          deviceType: type,
          deviceNumber: 1,
          label: defaultLabel(type, 1),
          hasLevel: level,
          levelSetOk: level,
          levelMin: lo,
          levelMax: hi,
          bindState: LampBindState.ready,
        );

    test('displayOn: the pending target first, then the truth, else off', () {
      final t = lamp();
      expect(t.displayOn, isFalse);
      t.onOff = true;
      expect(t.displayOn, isTrue);
      t.pendingOnOff = false;
      expect(t.displayOn, isFalse);
    });

    test('status line of a switch', () {
      final t = lamp();
      expect(t.statusLine, 'State unknown');
      t.onOff = true;
      expect(t.statusLine, 'On');
      t.onOff = false;
      expect(t.statusLine, 'Off');
      t.bindState = LampBindState.binding;
      expect(t.statusLine, 'Setting up...');
      t.bindState = LampBindState.failed;
      expect(t.statusLine, 'Not set up yet');
    });

    test('fan: the slider shows the raw value of the reported Level (C-7)', () {
      final t = lamp(type: kDevFan, level: true, hi: 4);
      expect(t.displayValue, isNull);
      t
        ..onOff = true
        ..level = levelForDevice(kDevFan, 0, 4, 2);
      expect(t.displayValue, 2);
      expect(t.statusLine, 'Speed 2');
      t.pendingValue = 4;
      expect(t.displayValue, 4, reason: 'the pending target first');
      t
        ..pendingValue = null
        ..onOff = false;
      expect(t.statusLine, 'Off');
    });

    test('fix_lumflux (TW-B finding 1): a fan or dimmer that is off shows slider 0 although its Level keeps '
        'the stored speed / level; a thermostat keeps its set temperature', () {
      final fan = lamp(type: kDevFan, level: true, hi: 4)
        ..onOff = false
        ..level = levelForDevice(kDevFan, 0, 4, 2); // speed 2 kept while off (V3 semantics)
      expect(fan.displayValue, 0);
      expect(fan.statusLine, 'Off');
      fan.pendingOnOff = true; // switching on: the stored speed comes back
      expect(fan.displayValue, 2);
      fan
        ..pendingOnOff = null
        ..onOff = true;
      expect(fan.displayValue, 2);
      fan.pendingOnOff = false;
      expect(fan.displayValue, 0);
      final dimmer = lamp(type: kDevDimmer, level: true, hi: 10)
        ..onOff = false
        ..level = levelForDevice(kDevDimmer, 0, 10, 7);
      expect(dimmer.displayValue, 0);
      final thermostat = lamp(type: kDevThermostat, level: true, lo: 16, hi: 32)
        ..onOff = false
        ..level = levelForDevice(kDevThermostat, 16, 32, 21);
      expect(thermostat.displayValue, 21);
    });

    test('thermostat status in deg C', () {
      final t = lamp(type: kDevThermostat, level: true, lo: 16, hi: 32)
        ..onOff = true
        ..level = levelForDevice(kDevThermostat, 16, 32, 24);
      expect(t.displayValue, 24);
      expect(t.statusLine, 'Set 24 °C');
    });

    test('curtain: the state follows the Level, the last direction its OnOff', () {
      final t = lamp(type: kDevCurtain, level: true, lo: kCurtainStop, hi: kCurtainClose);
      expect(t.hasCurtainButtons, isTrue);
      expect(t.statusLine, 'State unknown');
      t.level = kLevelMax;
      expect(t.curtainState, kCurtainOpen);
      expect(t.statusLine, 'Opening');
      t.level = kLevelMin;
      expect(t.statusLine, 'Closing');
      t
        ..level = 0
        ..onOff = true;
      expect(t.statusLine, 'Stopped (last: open)');
    });

    test('a LampElement is a CommandTile: a Set through the real engine, truth from the status', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(requests: fake, tapDebounce: Duration.zero);
        final t = lamp()..onOff = false;
        engine.setTiles([t]);
        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') fake.later(const Duration(milliseconds: 120), () => fake.emitOnOff(0x11, true));
        };
        CommandResult? result;
        engine.setOnOff(t, true).then((r) => result = r);
        async.flushMicrotasks();
        expect(t.pendingOnOff, isTrue);
        expect(t.displayOn, isTrue);
        async.elapse(const Duration(milliseconds: 200));
        expect(result?.outcome, CommandOutcome.ok);
        expect(t.onOff, isTrue);
        expect(t.pendingOnOff, isNull);
        engine.dispose();
      });
    });
  });

  group('health (design 4.4 / 4.8)', () {
    test('the most urgent state wins', () {
      expect(mergeNodeHealth(configured: NodeHealth.mismatch, reach: NodeReach.leftMesh), NodeHealth.leftMesh);
      expect(mergeNodeHealth(configured: NodeHealth.ok, configuring: true), NodeHealth.configuring);
      expect(mergeNodeHealth(configured: NodeHealth.stale, reach: NodeReach.unreachable), NodeHealth.stale);
      expect(mergeNodeHealth(configured: NodeHealth.mismatch, reach: NodeReach.unreachable), NodeHealth.mismatch);
      expect(mergeNodeHealth(configured: NodeHealth.ok, reach: NodeReach.unreachable), NodeHealth.unreachable);
      expect(mergeNodeHealth(configured: NodeHealth.foreignPublication, reach: NodeReach.active),
          NodeHealth.foreignPublication);
      expect(mergeNodeHealth(configured: NodeHealth.dropped), NodeHealth.dropped);
    });

    test('no run yet: ok when the record is complete, else incomplete', () {
      expect(mergeNodeHealth(), NodeHealth.incomplete);
      expect(mergeNodeHealth(complete: true), NodeHealth.ok);
    });

    test('the health stored in the record notes is read back', () {
      expect(healthFromName('stale'), NodeHealth.stale);
      expect(healthFromName('foreignPublication'), NodeHealth.foreignPublication);
      expect(healthFromName('nonsense'), isNull);
      expect(healthFromName(null), isNull);
      expect(healthFromName(3), isNull);
    });

    test('banners: the texts and actions of design 4.8', () {
      expect(nodeBanner(NodeHealth.stale)!.text,
          "This panel's program changed its device list. Re-add it to update the switches.");
      expect(nodeBanner(NodeHealth.stale)!.action, NodeBannerAction.reAdd);
      expect(nodeBanner(NodeHealth.mismatch)!.text, "This panel's devices differ from what this phone knows.");
      expect(nodeBanner(NodeHealth.mismatch)!.action, NodeBannerAction.reAdd);
      expect(nodeBanner(NodeHealth.leftMesh)!.text, 'This panel has left the mesh (SW3+SW4 or a firmware update).');
      expect(nodeBanner(NodeHealth.leftMesh)!.action, NodeBannerAction.reAdd);
      expect(nodeBanner(NodeHealth.incomplete, stepsDone: 9, stepsTotal: 14)!.text, 'Setup not finished (9 of 14).');
      expect(nodeBanner(NodeHealth.incomplete)!.text, 'Setup not finished.');
      expect(nodeBanner(NodeHealth.incomplete)!.action, NodeBannerAction.finishSetup);
      expect(nodeBanner(NodeHealth.dropped)!.text, 'More than 24 devices: some are not shown in this app.');
      expect(nodeBanner(NodeHealth.dropped)!.action, NodeBannerAction.none);
      expect(nodeBanner(NodeHealth.dropped)!.warning, isFalse);
      expect(nodeBanner(NodeHealth.foreignPublication)!.text,
          'Key presses are reported to another phone; this phone refreshes every 30 s.');
      expect(nodeBanner(NodeHealth.foreignPublication)!.action, NodeBannerAction.none);
      expect(nodeBanner(NodeHealth.ok), isNull);
    });

    test('status text of a board card', () {
      expect(nodeStatusText(NodeHealth.ok, active: true), 'Online');
      expect(nodeStatusText(NodeHealth.ok, active: false), 'Offline');
      expect(nodeStatusText(NodeHealth.foreignPublication, active: true), 'Online');
      expect(nodeStatusText(NodeHealth.stale, active: true), 'Needs re-add');
      expect(nodeStatusText(NodeHealth.leftMesh, active: false), 'Left the mesh');
      expect(nodeStatusText(NodeHealth.incomplete, active: true), 'Setup not finished');
      expect(nodeStatusText(NodeHealth.unreachable, active: false), 'Not answering');
    });
  });

  group('problem texts', () {
    final t1 = BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x11);
    final t2 = BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x12);
    final t3 = BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x13);
    String label(CommandTile t) => 'Lamp ${t.elementAddress - 0x10}';

    test('single command', () {
      expect(commandProblemText(CommandResult(t1, CommandOutcome.ok), 'Lamp 1'), isNull);
      expect(commandProblemText(CommandResult(t1, CommandOutcome.superseded), 'Lamp 1'), isNull);
      expect(commandProblemText(CommandResult(t1, CommandOutcome.noAnswer), 'Lamp 1'), 'Lamp 1 did not answer.');
      expect(commandProblemText(CommandResult(t1, CommandOutcome.notApplied), 'Lamp 1'), startsWith('Lamp 1 did not switch'));
      expect(commandProblemText(CommandResult(t1, CommandOutcome.noLink), 'Lamp 1'), 'Not connected to a panel yet.');
    });

    test('bulk toast names only the noAnswer and notApplied tiles (design 4.7)', () {
      final ok = BulkResult([
        CommandResult(t1, CommandOutcome.ok),
        CommandResult(t2, CommandOutcome.ok, skipped: true),
        CommandResult(t3, CommandOutcome.refused),
      ]);
      expect(bulkProblemText(ok, label), isNull);
      final bad = BulkResult([
        CommandResult(t1, CommandOutcome.noAnswer),
        CommandResult(t2, CommandOutcome.ok),
        CommandResult(t3, CommandOutcome.notApplied),
      ]);
      expect(bulkProblemText(bad, label), 'No answer: Lamp 1. Not switched: Lamp 3.');
      final noLink = BulkResult([CommandResult(t1, CommandOutcome.noLink)]);
      expect(bulkProblemText(noLink, label), 'Not connected to a panel yet.');
    });
  });
}
