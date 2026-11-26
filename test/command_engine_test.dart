// command_engine_test.dart - Lumflux Swift 1.1.0 (V0.6.0): single and bulk Sets and the tiles' truth
// (design 4.7, contract C-10.2, test plan 5.4) against FakeMeshRequests, in fake time (fake_async).
// 1.9.0 (GWE_V094_site_design.md L-2): the status wait is 1200 ms (the verdicts at 2400 ms instead of 4000 ms); the
// first tap goes at once (leading edge) - the merge test now expects the first tap sent and the later two merged into
// one Set after it. The new rules (the answered mismatch, the leading edge, idleFor, the STATES guard) are tested in
// test/lumflux_190_test.dart.

import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_mesh_requests.dart';
import 'kipl_test_support.dart';

const int kNodeA = 0x0010;
const int kNodeB = 0x0030;

const Duration ms0 = Duration.zero;
Duration ms(int n) => Duration(milliseconds: n);

class Bench {
  Bench(this.async, {Duration tapDebounce = Duration.zero}) {
    fake = FakeMeshRequests(elapsed: () => async.elapsed);
    engine = CommandEngine(
      requests: fake,
      now: async.getClock(DateTime(2026, 10, 15)).now,
      tapDebounce: tapDebounce,
      log: (tag, msg) => log.add('[$tag] $msg'),
    );
    engine.onTileChanged = (tile) => changes.add(tile.elementAddress);
  }

  final FakeAsync async;
  late final FakeMeshRequests fake;
  late final CommandEngine engine;
  final List<String> log = [];
  final List<int> changes = [];

  /// A switch tile of node [node], element [element].
  BasicCommandTile lamp(int node, int element, {bool? on, bool onOk = true}) =>
      BasicCommandTile(nodeUnicastAddress: node, elementAddress: node + element, onOff: on, onOffOnOk: onOk);

  /// Fan 1 with a Level 0..4 (C-7).
  BasicCommandTile fan(int node, int element) => BasicCommandTile(
        nodeUnicastAddress: node,
        elementAddress: node + element,
        deviceType: kDevFan,
        hasLevel: true,
        levelSetOk: true,
        levelDp: 0x5201,
        levelMin: 0,
        levelMax: 4,
      );

  /// Answers every OnOff Set of [address] with [value] after [delay] (default: the target).
  void answerOnOff({Duration delay = const Duration(milliseconds: 150), bool? value}) {
    fake.onRequest = (r) {
      if (r.kind == 'onOffSet') {
        fake.later(delay, () => fake.emitOnOff(r.address!, value ?? r.onOff!));
      }
    };
  }

  List<String> sends() => fake.texts({'onOffSet', 'levelSet'});
}

void main() {
  group('single Set (C-10.2)', () {
    test('a matching status at 150 ms -> ok after 150 ms; truth updated, pending cleared', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.lamp(kNodeA, 1, on: false);
        b.engine.setTiles([tile]);
        b.answerOnOff();
        CommandResult? result;
        b.engine.setOnOff(tile, true).then((r) => result = r);
        async.flushMicrotasks();
        expect(tile.pendingOnOff, isTrue, reason: 'optimistic target while the command runs');
        expect(tile.displayOn, isTrue);
        expect(tile.onOff, isFalse, reason: 'truth only from statuses');

        async.elapse(ms(149));
        expect(result, isNull);
        async.elapse(ms(1));
        expect(result!.outcome, CommandOutcome.ok);
        expect(result!.latency, ms(150));
        expect(result!.attempts, 1);
        expect(tile.onOff, isTrue);
        expect(tile.pendingOnOff, isNull);
        expect(b.sends(), ['onOffSet 0011 on']);
        expect(b.engine.stats(kNodeA).ok, 1);
        expect(b.engine.stats(kNodeA).medianMs, 150);
      });
    });

    test('a mismatch at 50 ms, then the match at 900 ms -> ok, one send (P16)', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.lamp(kNodeA, 1, on: false);
        b.engine.setTiles([tile]);
        CommandResult? result;
        b.engine.setOnOff(tile, true).then((r) => result = r);
        b.fake.later(ms(50), () => b.fake.emitOnOff(0x0011, false));
        b.fake.later(ms(900), () => b.fake.emitOnOff(0x0011, true));
        async.elapse(ms(899));
        expect(result, isNull);
        expect(tile.onOff, isFalse);
        async.elapse(ms(1));
        expect(result!.outcome, CommandOutcome.ok);
        expect(result!.latency, ms(900));
        expect(b.sends(), hasLength(1));
      });
    });

    // 1.9.0 (L-2): a mismatch within 100 ms of the send is no answer (it was on its way before the node saw the Set), so
    // this node is retried; waits of 1200 ms (was: notApplied at 4000 ms, the retry at 2000 ms)
    test('mismatching statuses only, each within 100 ms of its send -> notApplied at 2400 ms, after one retry with a '
        'new TID', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.lamp(kNodeA, 1, on: false, onOk: true);
        b.engine.setTiles([tile]);
        b.answerOnOff(delay: ms(50), value: false); // the node refuses: answers with the present state
        CommandResult? result;
        b.engine.setOnOff(tile, true).then((r) => result = r);
        async.elapse(ms(2399));
        expect(result, isNull);
        async.elapse(ms(1));
        expect(result!.outcome, CommandOutcome.notApplied);
        expect(result!.attempts, 2);
        final sets = b.fake.requests.where((r) => r.kind == 'onOffSet').toList();
        expect(sets.map((r) => r.at), [ms0, ms(1200)]);
        expect(sets[0].tid, isNot(sets[1].tid), reason: 'every send, a retry included, has a new TID');
        expect(tile.onOff, isFalse);
        expect(tile.pendingOnOff, isNull, reason: 'nothing is reverted; the pending target just ends');
        expect(b.engine.stats(kNodeA).notApplied, 1);
      });
    });

    // 1.9.0 (L-2): 2 x 1200 ms (was 4000 ms)
    test('silence -> noAnswer at 2400 ms; a status at 2900 ms still updates the truth', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.lamp(kNodeA, 1, on: false);
        b.engine.setTiles([tile]);
        CommandResult? result;
        b.engine.setOnOff(tile, true).then((r) => result = r);
        async.elapse(ms(2399));
        expect(result, isNull);
        async.elapse(ms(1));
        expect(result!.outcome, CommandOutcome.noAnswer);
        expect(result!.isProblem, isTrue);
        expect(tile.onOff, isFalse);
        expect(tile.pendingOnOff, isNull);

        b.fake.later(ms(500), () => b.fake.emitOnOff(0x0011, true));
        async.elapse(ms(500));
        expect(tile.onOff, isTrue, reason: 'statuses are the truth, also late ones');
        expect(b.engine.stats(kNodeA).noAnswer, 1);
      });
    });

    test('ON on a lone-value tile is refused without a send; OFF is sent', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.lamp(kNodeA, 1, on: true, onOk: false);
        b.engine.setTiles([tile]);
        b.answerOnOff();
        CommandResult? on;
        CommandResult? off;
        b.engine.setOnOff(tile, true).then((r) => on = r);
        async.elapse(ms(10));
        expect(on!.outcome, CommandOutcome.refused);
        expect(tile.pendingOnOff, isNull);
        expect(b.sends(), isEmpty);
        b.engine.setOnOff(tile, false).then((r) => off = r);
        async.elapse(ms(200));
        expect(off!.outcome, CommandOutcome.ok);
        expect(b.sends(), ['onOffSet 0011 off']);
      });
    });

    test('fix_lumflux R10: OFF on a lone set temperature (16..32: no raw 0) is refused without a send; a lone '
        'fan (0..4) is switched off; bulk OFF skips the thermostat', () {
      fakeAsync((async) {
        final b = Bench(async);
        final thermostat = BasicCommandTile(
          nodeUnicastAddress: kNodeA,
          elementAddress: 0x0011,
          deviceType: kDevThermostat,
          hasLevel: true,
          onOffOnOk: false,
          levelSetOk: true,
          levelDp: 0x7301,
          levelMin: 16,
          levelMax: 32,
          onOff: true,
        );
        final fan = BasicCommandTile(
          nodeUnicastAddress: kNodeA,
          elementAddress: 0x0012,
          deviceType: kDevFan,
          hasLevel: true,
          onOffOnOk: false,
          levelSetOk: true,
          levelDp: 0x5201,
          levelMin: 0,
          levelMax: 4,
          onOff: true,
        );
        b.engine.setTiles([thermostat, fan]);
        b.answerOnOff();
        expect(tileCanSwitch(thermostat), isFalse);
        expect(tileCanSwitch(fan), isTrue);
        CommandResult? off;
        b.engine.setOnOff(thermostat, false).then((r) => off = r);
        async.elapse(ms(10));
        expect(off!.outcome, CommandOutcome.refused);
        expect(b.sends(), isEmpty);
        BulkResult? bulk;
        b.engine.bulkOnOff([(thermostat, false), (fan, false)]).then((r) => bulk = r);
        async.elapse(ms(500));
        expect(b.sends(), ['onOffSet 0012 off']);
        expect(bulk!.results.map((r) => r.outcome), [CommandOutcome.refused, CommandOutcome.ok]);
      });
    });

    // 1.9.0 (L-2): the first tap is sent at once (leading edge); the taps that follow it within 60 ms are merged into one
    // Set, sent after the first one's answer (was: all three merged, one Set at 100 ms)
    test('taps within 60 ms: the first goes at once, the next ones are merged - one more send with the last target', () {
      fakeAsync((async) {
        final b = Bench(async, tapDebounce: kTapDebounce);
        final tile = b.lamp(kNodeA, 1, on: false);
        b.engine.setTiles([tile]);
        b.answerOnOff();
        final results = <CommandResult>[];
        b.engine.setOnOff(tile, true).then(results.add);
        async.elapse(ms(20));
        b.engine.setOnOff(tile, false).then(results.add);
        async.elapse(ms(20));
        b.engine.setOnOff(tile, true).then(results.add);
        async.elapse(ms(1000));
        expect(results.map((r) => r.outcome),
            [CommandOutcome.superseded, CommandOutcome.ok, CommandOutcome.ok]);
        expect(b.sends(), ['onOffSet 0011 on', 'onOffSet 0011 on']);
        expect(b.fake.requests.map((r) => r.at), [ms0, ms(150)],
            reason: 'the first at once, the merged one after the first one\'s answer (150 ms)');
      });
    });

    test('no link -> noLink, nothing sent, pending cleared', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.lamp(kNodeA, 1, on: false);
        b.engine.setTiles([tile]);
        b.fake.linkUp = false;
        CommandResult? result;
        b.engine.setOnOff(tile, true).then((r) => result = r);
        async.elapse(ms(10));
        expect(result!.outcome, CommandOutcome.noLink);
        expect(tile.pendingOnOff, isNull);
      });
    });
  });

  group('Level (C-7)', () {
    test('fan speed 2 -> Level -1; the matching status -> ok, pending value 2 meanwhile', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.fan(kNodeA, 2);
        b.engine.setTiles([tile]);
        b.fake.onRequest = (r) {
          if (r.kind == 'levelSet') b.fake.later(ms(120), () => b.fake.emitLevel(r.address!, r.level!));
        };
        CommandResult? result;
        b.engine.setValue(tile, 2).then((r) => result = r);
        async.flushMicrotasks();
        expect(tile.pendingValue, 2);
        async.elapse(ms(200));
        expect(b.sends(), ['levelSet 0012 -1']);
        expect(result!.outcome, CommandOutcome.ok);
        expect(tile.level, -1);
        expect(valueOfLevel(tile.levelMin, tile.levelMax, tile.level!), 2);
        expect(tile.pendingValue, isNull);
      });
    });

    test('a Level status of another speed is a mismatch; the first level of the target speed matches', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.fan(kNodeA, 2);
        b.engine.setTiles([tile]);
        CommandResult? result;
        b.engine.setValue(tile, 3).then((r) => result = r); // level 16383
        b.fake.later(ms(100), () => b.fake.emitLevel(0x0012, -1)); // speed 2
        b.fake.later(ms(300), () => b.fake.emitLevel(0x0012, 8192)); // first level of speed 3
        async.elapse(ms(400));
        expect(result!.outcome, CommandOutcome.ok);
        expect(result!.latency, ms(300));
      });
    });

    test('curtain Open / Stop / Close -> Level 32767 / 0 / -32768, matched by direction', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = BasicCommandTile(
          nodeUnicastAddress: kNodeA,
          elementAddress: 0x0013,
          deviceType: kDevCurtain,
          hasLevel: true,
          levelSetOk: true,
          levelDp: 0x4101,
          levelMin: 0,
          levelMax: 2,
        );
        b.engine.setTiles([tile]);
        b.fake.onRequest = (r) {
          if (r.kind == 'levelSet') b.fake.later(ms(80), () => b.fake.emitLevel(r.address!, r.level!));
        };
        final results = <CommandResult>[];
        b.engine.setValue(tile, kCurtainOpen).then(results.add);
        async.elapse(ms(100));
        b.engine.setValue(tile, kCurtainStop).then(results.add);
        async.elapse(ms(100));
        b.engine.setValue(tile, kCurtainClose).then(results.add);
        async.elapse(ms(100));
        expect(b.sends(), ['levelSet 0013 32767', 'levelSet 0013 0', 'levelSet 0013 -32768']);
        expect(results.every((r) => r.isOk), isTrue);
      });
    });

    test('fix_lumflux (TW-B finding 1): fan at speed 2, slider to 0 -> the node switches it off but its Level '
        'Status keeps speed 2; the OnOff 0 it publishes -> ok (was notApplied)', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.fan(kNodeA, 2)
          ..onOff = true
          ..level = -1;
        b.engine.setTiles([tile]);
        b.fake.onRequest = (r) {
          if (r.kind != 'levelSet') return;
          b.fake.later(ms(100), () => b.fake.emitLevel(r.address!, -1)); // the answer: the kept speed 2
          b.fake.later(ms(130), () => b.fake.emitOnOff(r.address!, false)); // the publication: now off
        };
        CommandResult? result;
        b.engine.setValue(tile, 0).then((r) => result = r);
        async.elapse(ms(129));
        expect(b.sends(), ['levelSet 0012 -32768']);
        expect(result, isNull, reason: 'the Level Status alone (speed 2) is no match while the fan is on');
        async.elapse(ms(1));
        expect(result!.outcome, CommandOutcome.ok);
        expect(result!.latency, ms(130));
        expect(tile.onOff, isFalse);
        expect(tile.level, -1, reason: 'the truth is what the node reported');
        expect(b.sends(), hasLength(1), reason: 'no retry');
      });
    });

    test('fix_lumflux (TW-B finding 1): slider to 0 on a fan that is already off -> its Level Status (kept '
        'speed) while its OnOff truth is 0 -> ok', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.fan(kNodeA, 2)
          ..onOff = false
          ..level = -16385; // speed 1 kept while off
        b.engine.setTiles([tile]);
        b.fake.onRequest = (r) {
          if (r.kind == 'levelSet') b.fake.later(ms(90), () => b.fake.emitLevel(r.address!, -16385));
        };
        CommandResult? result;
        b.engine.setValue(tile, 0).then((r) => result = r);
        async.elapse(ms(100));
        expect(result!.outcome, CommandOutcome.ok);
      });
    });

    test('only raw 0 of a 0-based range is an off target: thermostat 16 and a curtain stop are not matched '
        'by OnOff 0', () {
      fakeAsync((async) {
        final b = Bench(async);
        final thermostat = BasicCommandTile(
          nodeUnicastAddress: kNodeA,
          elementAddress: 0x0014,
          deviceType: kDevThermostat,
          hasLevel: true,
          levelSetOk: true,
          levelDp: 0x7301,
          levelMin: 16,
          levelMax: 32,
        );
        final curtain = BasicCommandTile(
          nodeUnicastAddress: kNodeB,
          elementAddress: 0x0031,
          deviceType: kDevCurtain,
          hasLevel: true,
          levelSetOk: true,
          levelDp: 0x4101,
          levelMin: 0,
          levelMax: 2,
        );
        b.engine.setTiles([thermostat, curtain]);
        b.fake.onRequest = (r) {
          if (r.kind == 'levelSet') b.fake.later(ms(50), () => b.fake.emitOnOff(r.address!, false));
        };
        final results = <int, CommandResult>{};
        b.engine.setValue(thermostat, 16).then((r) => results[0x14] = r);
        b.engine.setValue(curtain, kCurtainStop).then((r) => results[0x31] = r);
        async.elapse(ms(4300));
        expect(results[0x14]!.outcome, CommandOutcome.noAnswer, reason: 'OnOff is not its status kind');
        expect(results[0x31]!.outcome, CommandOutcome.noAnswer);
      });
    });

    test('a Level Set the MAP refuses (b3 clear) is never sent', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = BasicCommandTile(nodeUnicastAddress: kNodeA, elementAddress: 0x0012, hasLevel: true);
        CommandResult? result;
        b.engine.setValue(tile, 1).then((r) => result = r);
        async.elapse(ms(10));
        expect(result!.outcome, CommandOutcome.refused);
        expect(b.sends(), isEmpty);
      });
    });

    test('while a Level Set runs, only the latest target waits (the others are superseded)', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tile = b.fan(kNodeA, 2);
        b.engine.setTiles([tile]);
        b.fake.onRequest = (r) {
          if (r.kind == 'levelSet') b.fake.later(ms(300), () => b.fake.emitLevel(r.address!, r.level!));
        };
        final results = <int, CommandOutcome>{};
        b.engine.setValue(tile, 1).then((r) => results[1] = r.outcome);
        async.elapse(ms(50));
        b.engine.setValue(tile, 2).then((r) => results[2] = r.outcome);
        b.engine.setValue(tile, 4).then((r) => results[4] = r.outcome);
        async.flushMicrotasks();
        expect(tile.pendingValue, 4);
        async.elapse(ms(1000));
        expect(results, {2: CommandOutcome.superseded, 1: CommandOutcome.ok, 4: CommandOutcome.ok});
        expect(b.sends(), ['levelSet 0012 ${levelOfValue(0, 4, 1)}', 'levelSet 0012 32767']);
        expect(tile.pendingValue, isNull);
      });
    });
  });

  group('bulk (C-10.2, design 4.7)', () {
    test('24 elements of one node: never more than 8 in flight, 25 ms between sends, all ok', () {
      fakeAsync((async) {
        final b = Bench(async);
        final tiles = [for (var e = 1; e <= 24; e++) b.lamp(kNodeA, e, on: false)];
        b.engine.setTiles(tiles);
        var outstanding = 0;
        var maxOutstanding = 0;
        var maxInFlight = 0;
        b.fake.onRequest = (r) {
          if (r.kind != 'onOffSet') return;
          outstanding++;
          if (outstanding > maxOutstanding) maxOutstanding = outstanding;
          final inFlight = b.engine.inFlight(kNodeA);
          if (inFlight > maxInFlight) maxInFlight = inFlight;
          b.fake.later(ms(400), () {
            outstanding--;
            b.fake.emitOnOff(r.address!, r.onOff!);
          });
        };
        BulkResult? result;
        b.engine.bulkOnOff([for (final t in tiles) (t, true)]).then((r) => result = r);
        async.elapse(const Duration(seconds: 10));

        expect(result!.okCount, 24);
        expect(result!.allOk, isTrue);
        expect(result!.problemTiles, isEmpty);
        expect(maxOutstanding, lessThanOrEqualTo(kBulkInFlightPerNode));
        expect(maxOutstanding, kBulkInFlightPerNode, reason: 'the window is used');
        expect(maxInFlight, lessThanOrEqualTo(kBulkInFlightPerNode));
        final sets = b.fake.requests.where((r) => r.kind == 'onOffSet').toList();
        expect(sets, hasLength(24));
        for (var i = 1; i < sets.length; i++) {
          expect(sets[i].at - sets[i - 1].at, greaterThanOrEqualTo(kBulkSendGap));
        }
        expect(tiles.every((t) => t.onOff == true && t.pendingOnOff == null), isTrue);
      });
    });

    test('two nodes: their Sets alternate', () {
      fakeAsync((async) {
        final b = Bench(async);
        final a = [for (var e = 1; e <= 3; e++) b.lamp(kNodeA, e, on: false)];
        final c = [for (var e = 1; e <= 3; e++) b.lamp(kNodeB, e, on: false)];
        b.engine.setTiles([...a, ...c]);
        b.answerOnOff(delay: ms(100));
        BulkResult? result;
        b.engine.bulkOnOff([for (final t in [...a, ...c]) (t, true)]).then((r) => result = r);
        async.elapse(const Duration(seconds: 5));
        expect(b.sends(), [
          'onOffSet 0011 on',
          'onOffSet 0031 on',
          'onOffSet 0012 on',
          'onOffSet 0032 on',
          'onOffSet 0013 on',
          'onOffSet 0033 on',
        ]);
        expect(result!.okCount, 6);
      });
    });

    test('a big node and a small one: the small one is served in turn, not after the big one', () {
      fakeAsync((async) {
        final b = Bench(async);
        final big = [for (var e = 1; e <= 12; e++) b.lamp(kNodeA, e, on: false)];
        final small = [for (var e = 1; e <= 2; e++) b.lamp(kNodeB, e, on: false)];
        b.engine.setTiles([...big, ...small]);
        b.answerOnOff(delay: ms(300));
        BulkResult? result;
        b.engine.bulkOnOff([for (final t in [...big, ...small]) (t, true)]).then((r) => result = r);
        async.elapse(const Duration(seconds: 10));
        // node B's two Sets go out 2nd and 4th; node A's window of 8 fills up meanwhile
        expect(b.sends().take(6).toList(), [
          'onOffSet 0011 on',
          'onOffSet 0031 on',
          'onOffSet 0012 on',
          'onOffSet 0032 on',
          'onOffSet 0013 on',
          'onOffSet 0014 on',
        ]);
        expect(result!.okCount, 14);
        expect(b.sends(), hasLength(14));
      });
    });

    test('only tiles whose truth differs are sent; when all match already, all are sent', () {
      fakeAsync((async) {
        final b = Bench(async);
        final t1 = b.lamp(kNodeA, 1, on: true);
        final t2 = b.lamp(kNodeA, 2, on: false);
        final t3 = b.lamp(kNodeA, 3);
        b.engine.setTiles([t1, t2, t3]);
        b.answerOnOff(delay: ms(100));
        BulkResult? result;
        b.engine.bulkOnOff([(t1, true), (t2, true), (t3, true)]).then((r) => result = r);
        async.elapse(const Duration(seconds: 3));
        expect(b.sends(), ['onOffSet 0012 on', 'onOffSet 0013 on']);
        expect(result!.results.first.skipped, isTrue);
        expect(result!.okCount, 3);

        final from = b.fake.requests.length;
        b.engine.bulkOnOff([(t1, true), (t2, true), (t3, true)]).then((r) => result = r);
        async.elapse(const Duration(seconds: 3));
        expect(b.fake.textsFrom(from), ['onOffSet 0011 on', 'onOffSet 0012 on', 'onOffSet 0013 on']);
      });
    });

    test('the toast names only noAnswer / notApplied tiles; refused tiles are skipped silently', () {
      fakeAsync((async) {
        final b = Bench(async);
        final ok = b.lamp(kNodeA, 1, on: false);
        final silent = b.lamp(kNodeA, 2, on: false);
        final refusing = b.lamp(kNodeA, 3, on: false);
        final lone = b.lamp(kNodeA, 4, on: false, onOk: false);
        b.engine.setTiles([ok, silent, refusing, lone]);
        b.fake.onRequest = (r) {
          if (r.kind != 'onOffSet') return;
          if (r.address == 0x0011) b.fake.later(ms(100), () => b.fake.emitOnOff(0x0011, true));
          if (r.address == 0x0013) b.fake.later(ms(100), () => b.fake.emitOnOff(0x0013, false));
        };
        BulkResult? result;
        b.engine.bulkOnOff([(ok, true), (silent, true), (refusing, true), (lone, true)]).then((r) => result = r);
        async.elapse(const Duration(seconds: 6));
        expect(result!.problemTiles, [silent, refusing]);
        expect(result!.count(CommandOutcome.noAnswer), 1);
        expect(result!.count(CommandOutcome.notApplied), 1);
        expect(result!.count(CommandOutcome.refused), 1);
        expect(result!.allOk, isFalse);
        expect(b.sends().where((s) => s.startsWith('onOffSet 0014')), isEmpty);
      });
    });
  });

  group('truth from STATES and DP STATUS', () {
    test('STATES STATUS (C-8.3 example) updates OnOff and Level of every element', () {
      fakeAsync((async) {
        final b = Bench(async);
        final e1 = b.lamp(kNodeA, 1);
        final e2 = BasicCommandTile(
            nodeUnicastAddress: kNodeA, elementAddress: 0x0012, hasLevel: true, levelSetOk: true, levelMax: 4);
        final e3 = b.lamp(kNodeA, 3, on: true);
        b.engine.setTiles([e1, e2, e3]);
        b.fake.emitVendor(kNodeA, kOpStatesStatus, hexBytes('00 01 01 03 | 03 00 00 | 06 ff ff | 00 00 00'));
        async.flushMicrotasks();
        expect(e1.onOff, isTrue);
        expect(e1.level, isNull);
        expect(e2.onOff, isFalse);
        expect(e2.level, -1);
        expect(e3.onOff, isNull, reason: 'unknown on the node = unknown here');
        expect(b.changes, containsAll([0x0011, 0x0012, 0x0013]));
      });
    });

    test('DP STATUS 01 52 02 00 00 00 01 (fan 1 speed 2) sets the fan tile level; switch DP sets OnOff', () {
      fakeAsync((async) {
        final b = Bench(async);
        final fan = b.fan(kNodeA, 2);
        final lamp = b.lamp(kNodeA, 1);
        b.engine.setTiles([fan, lamp]);
        b.fake.emitVendor(kNodeA, kOpDpStatus, hexBytes('01 52 02 00 00 00 01'));
        b.fake.emitVendor(kNodeA, kOpDpStatus, hexBytes('01 00 01 00 00 00 01')); // switch 1 on
        b.fake.emitVendor(kNodeB, kOpDpStatus, hexBytes('01 00 00 00 00 00 01')); // another node
        async.flushMicrotasks();
        expect(fan.level, levelOfValue(0, 4, 2));
        expect(lamp.onOff, isTrue);
      });
    });

    test('DP STATUS of a lone-value device sets its level and OnOff = value > 0; a curtain keeps its last '
        'direction through a stop', () {
      fakeAsync((async) {
        final b = Bench(async);
        // Fan 1 whose speed DP is exposed but not its on/off DP (MAP b2 = 0)
        final lone = BasicCommandTile(
          nodeUnicastAddress: kNodeA,
          elementAddress: 0x0011,
          deviceType: kDevFan,
          onOffOnOk: false,
          hasLevel: true,
          levelSetOk: true,
          levelDp: 0x5201,
          levelMin: 0,
          levelMax: 4,
        );
        final curtain = BasicCommandTile(
          nodeUnicastAddress: kNodeA,
          elementAddress: 0x0012,
          deviceType: kDevCurtain,
          hasLevel: true,
          levelSetOk: true,
          levelDp: 0x4101,
          levelMin: 0,
          levelMax: 2,
        );
        b.engine.setTiles([lone, curtain]);
        b.fake.emitVendor(kNodeA, kOpDpStatus, hexBytes('01 52 03 00 00 00 01')); // speed 3
        async.flushMicrotasks();
        expect(lone.onOff, isTrue);
        expect(valueOfLevel(0, 4, lone.level!), 3);
        b.fake.emitVendor(kNodeA, kOpDpStatus, hexBytes('01 52 00 00 00 00 01')); // speed 0
        async.flushMicrotasks();
        expect(lone.onOff, isFalse);

        b.fake.emitVendor(kNodeA, kOpDpStatus, hexBytes('01 41 01 00 00 00 01')); // opening
        async.flushMicrotasks();
        expect(curtain.onOff, isTrue);
        expect(curtain.level, kLevelMax);
        b.fake.emitVendor(kNodeA, kOpDpStatus, hexBytes('01 41 00 00 00 00 01')); // stopped
        async.flushMicrotasks();
        expect(curtain.onOff, isTrue, reason: 'last direction kept through stop (C-7)');
        expect(curtain.level, 0);
        b.fake.emitVendor(kNodeA, kOpDpStatus, hexBytes('01 41 02 00 00 00 00')); // value not known
        async.flushMicrotasks();
        expect(curtain.level, 0, reason: 'an unknown DP value changes nothing');
      });
    });

    test('a status of an element without a tile changes nothing and does not throw', () {
      fakeAsync((async) {
        final b = Bench(async);
        b.engine.setTiles([b.lamp(kNodeA, 1)]);
        b.fake.emitOnOff(0x0099, true);
        async.flushMicrotasks();
        expect(b.changes, isEmpty);
      });
    });
  });

  test('dispose ends waiting commands as noLink and stops listening', () {
    fakeAsync((async) {
      final b = Bench(async, tapDebounce: kTapDebounce);
      final tile = b.lamp(kNodeA, 1, on: false);
      b.engine.setTiles([tile]);
      CommandResult? result;
      b.engine.setOnOff(tile, true).then((r) => result = r);
      b.engine.dispose();
      async.elapse(ms(100));
      expect(result!.outcome, CommandOutcome.noLink);
      b.fake.emitOnOff(0x0011, true);
      async.flushMicrotasks();
      expect(tile.onOff, isFalse);
    });
  });
}
