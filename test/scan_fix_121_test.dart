// scan_fix_121_test.dart - Lumflux Swift 1.2.1 (18-Oct-2026): the fixes of Keetronics' app test (the
// "Add board" radar searched for ever and listed nothing).
//   S1  classifyAdvert: 0x1827 = a new board (any vendor); a KIPL board with 0x1828 = in a mesh already,
//       with the Glide service = configuration window, with neither = not in BLE Mesh mode; others ignored
//   S2  the plugin's scan-start spacing: at most 4 starts in any 30 s, the 5th waits, a cancel before its
//       start starts nothing (RxAndroidBle 1.16.0 refuses an app's 6th start in 30 s with
//       UNDOCUMENTED_SCAN_THROTTLE, code 2147483646 - review_lumflux A3)
//   S3  MeshLink.holdScans: a running proxy scan ends, reconnects and connectTo wait, endScanHold runs the
//       reconnect that was due (one native scan only - a proxy scan replaced the new-board scan's filter)

import 'dart:async';
import 'dart:typed_data';

import 'package:ble_mesh_app/mesh/nearby_board.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/src/ble/ble_scanner.dart';

import 'mesh_link_test.dart' show LinkHarness, advert, ms, sec;

DiscoveredDevice dev(String name, {List<String> services = const [], Map<String, List<int>> data = const {}}) =>
    DiscoveredDevice(
      id: 'AA:BB:CC:DD:EE:${name.length.toRadixString(16).padLeft(2, '0')}',
      name: name,
      serviceData: {for (final e in data.entries) Uuid.parse(e.key): Uint8List.fromList(e.value)},
      manufacturerData: Uint8List(0),
      rssi: -55,
      serviceUuids: [for (final s in services) Uuid.parse(s)],
    );

void main() {
  group('S1 classifyAdvert', () {
    test('0x1827 in the list or the service data is a new board, whatever its name', () {
      expect(classifyAdvert(dev('KIPL-2M-79EB56', services: ['1827'])), BoardAdvertState.unprovisioned);
      expect(classifyAdvert(dev('', data: {'1827': List.filled(18, 1)})), BoardAdvertState.unprovisioned);
      expect(classifyAdvert(dev('Other vendor', services: ['1827'])), BoardAdvertState.unprovisioned);
    });

    test('our boards in other states say why; other devices are ignored', () {
      expect(classifyAdvert(dev('KIPL-2M-79EB56', services: ['1828'])), BoardAdvertState.inMesh);
      expect(classifyAdvert(dev('KIPL-2M-79EB56', services: ['12345678-1234-1234-1234-1234567890ab'])),
          BoardAdvertState.configWindow);
      expect(classifyAdvert(dev('kipl-2m-79eb56')), BoardAdvertState.other);
      expect(classifyAdvert(dev('Galaxy Watch', services: ['1828'])), isNull);
      expect(classifyAdvert(dev('')), isNull);
    });

    test('every state has a hint that tells the user what to do', () {
      for (final s in BoardAdvertState.values) {
        final hint = NearbyBoard(id: 'x', name: 'KIPL-2M-1', rssi: -50, state: s).hint;
        expect(hint, isNotEmpty);
      }
      expect(NearbyBoard(id: 'x', name: 'n', rssi: 0, state: BoardAdvertState.inMesh).hint, contains('SW3 + SW4'));
      expect(NearbyBoard(id: 'x', name: 'n', rssi: 0, state: BoardAdvertState.other).hint, contains('BLE Mesh'));
    });
  });

  group('S2 scan-start spacing (plugin 0.13.0+kipl3)', () {
    test('4 starts in 30 s go at once, the 5th waits for the window', () {
      fakeAsync((async) {
        final clock = async.getClock(DateTime(2026, 10, 18));
        final scanner = ScanStartSpacer(clock: clock.now);
        var started = 0;
        Stream<DiscoveredDevice> source() {
          started++;
          return StreamController<DiscoveredDevice>().stream;
        }

        final subs = <StreamSubscription<DiscoveredDevice>>[];
        for (var i = 0; i < 4; i++) {
          subs.add(scanner.spaced(source).listen((_) {}));
          async.elapse(sec(1));
        }
        expect(started, 4);
        subs.add(scanner.spaced(source).listen((_) {}));
        async.elapse(sec(1));
        expect(started, 4, reason: 'the 5th start within 30 s waits');
        async.elapse(sec(27));
        expect(started, 5, reason: 'it starts once the first start is 30 s old');
        for (final s in subs) {
          unawaited(s.cancel());
        }
      });
    });

    test('a scan cancelled while it waits never starts', () {
      fakeAsync((async) {
        final clock = async.getClock(DateTime(2026, 10, 18));
        final scanner = ScanStartSpacer(clock: clock.now);
        var started = 0;
        Stream<DiscoveredDevice> source() {
          started++;
          return StreamController<DiscoveredDevice>().stream;
        }

        for (var i = 0; i < 4; i++) {
          unawaited(scanner.spaced(source).listen((_) {}).cancel());
        }
        final waiting = scanner.spaced(source).listen((_) {});
        async.elapse(sec(2));
        unawaited(waiting.cancel());
        async.elapse(sec(40));
        expect(started, 4);
      });
    });
  });

  group('S3 MeshLink scan hold (1.2.1)', () {
    test('a running proxy scan ends; connectTo waits; endScanHold runs the due reconnect', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.link.connectTo();
        async.elapse(ms(100));
        expect(h.backend.scanning, isTrue);

        h.link.holdScans();
        async.elapse(ms(100));
        expect(h.backend.scanning, isFalse, reason: 'the proxy scan gives the scanner up');
        async.elapse(sec(60));
        final scansHeld = h.backend.scans;
        expect(h.link.connectTo(), completion(isFalse));
        async.elapse(sec(60));
        expect(h.backend.scans, scansHeld, reason: 'no proxy scan while held');

        h.link.endScanHold();
        async.elapse(sec(8));
        expect(h.backend.scans, greaterThan(scansHeld), reason: 'the reconnect that was due runs');
        h.backend.advertise(advert('AA:00:00:00:00:01'));
        async.elapse(sec(6));
        expect(h.link.isConnected, isTrue);
      });
    });

    test('endScanHold(reconnect: false) leaves the radio to the caller', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.link.holdScans();
        h.link.connectTo();
        async.elapse(sec(1));
        h.link.endScanHold(reconnect: false);
        async.elapse(sec(60));
        expect(h.backend.scans, 0);
      });
    });

    test('a connected link stays up while the app scans', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.connect();
        h.link.holdScans();
        async.elapse(sec(30));
        expect(h.link.isConnected, isTrue);
        h.link.endScanHold();
        expect(h.link.isConnected, isTrue);
      });
    });
  });
}
