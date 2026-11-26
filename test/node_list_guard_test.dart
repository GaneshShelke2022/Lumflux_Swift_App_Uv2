// node_list_guard_test.dart - Lumflux Swift 1.1.0 (V0.6.0, fix_lumflux R7): the safety guard of the
// node list (lib/controllers/node_list_guard.dart) and the permission check of an automatic connect
// (fix_lumflux R6, lib/controllers/ble_permissions.dart resolveBlePermissions).

import 'package:ble_mesh_app/controllers/ble_permissions.dart';
import 'package:ble_mesh_app/controllers/node_list_guard.dart';
import 'package:flutter_test/flutter_test.dart';

const String a = '00000000-0000-1000-8000-a1b2c3d4e5f6';
const String b = '00000000-0000-1000-8000-0a0b0c0d0e0f';
const String c = '00000000-0000-1000-8000-111111111111';

void main() {
  group('NodeListGuard (R7)', () {
    test('a list in which a node vanished without a user action is refused (1.0.0 lost networks that way)', () {
      final g = NodeListGuard();
      expect(g.accept([a, b]), isTrue);
      expect(g.count, 2);
      expect(g.accept([a]), isFalse);
      expect(g.count, 2, reason: 'the last accepted list stays');
      expect(g.unexpectedDrops([a]), {b.replaceAll('-', '')});
      // a new node is no loss
      expect(g.accept([a, b, c]), isTrue);
      expect(g.count, 3);
    });

    test('during an explicit user action (remove, delete, import) every drop is accepted', () {
      final g = NodeListGuard()..accept([a, b, c]);
      expect(g.accept([a], userAction: true), isTrue);
      expect(g.count, 1);
    });

    test('R7 (a): "Add board" on a board the phone still lists, then the provisioning fails - the deleted '
        'entry is accepted later, no ghost board (it froze the list before the fix)', () {
      final g = NodeListGuard()..accept([a, b]);
      g.expectRemoval(b); // provision() deletes the old entry of the re-added board
      // the plugin's provisioning fails; the list without b arrives outside the user action
      expect(g.accept([a]), isTrue);
      expect(g.count, 1);
      // b is gone for good: a later drop of a is unexpected again
      expect(g.accept(const []), isFalse);
    });

    test('R7 (b): the Node Reset Status arrives after removeNode() gave up - the library deletes the node by '
        'itself, and that drop is accepted', () {
      final g = NodeListGuard()..accept([a, b, c]);
      g.expectRemoval(c.toUpperCase()); // Config Node Reset sent (any UUID form)
      expect(g.accept([a, b]), isTrue);
      expect(g.count, 2);
    });

    test('only the nodes the user asked to remove may vanish; another missing node still refuses the list', () {
      final g = NodeListGuard()..accept([a, b, c]);
      g.expectRemoval(c);
      expect(g.accept([a]), isFalse, reason: 'b vanished too, and nobody removed it');
      expect(g.unexpectedDrops([a]), {b.replaceAll('-', '')});
      expect(g.accept([a, b]), isTrue);
    });

    test('a node provisioned again cancels its expected removal', () {
      final g = NodeListGuard()..accept([a, b]);
      g.expectRemoval(b);
      g.cancelRemoval(b); // provisioned again: in the network
      expect(g.accept([a]), isFalse);
    });
  });

  group('resolveBlePermissions (R6)', () {
    late List<String> calls;
    Future<String?> Function() answer(String kind, String? result) => () async {
          calls.add(kind);
          return result;
        };

    setUp(() => calls = []);

    test('no problem known yet: ask (the system dialog may show)', () async {
      final r = await resolveBlePermissions(
          lastProblem: null, userAction: false, ask: answer('ask', null), check: answer('check', null));
      expect(r, isNull);
      expect(calls, ['ask']);
    });

    test('an automatic connect after a refusal only reads the state: no dialog loop on resume', () async {
      final r = await resolveBlePermissions(
          lastProblem: kPermissionDenied,
          userAction: false,
          ask: answer('ask', kPermissionDenied),
          check: answer('check', kPermissionDenied));
      expect(r, kPermissionDenied);
      expect(calls, ['check']);
    });

    test('granted meanwhile in the system settings: the read notices it', () async {
      final r = await resolveBlePermissions(
          lastProblem: kPermissionBlocked, userAction: false, ask: answer('ask', null), check: answer('check', null));
      expect(r, isNull);
      expect(calls, ['check']);
    });

    test('blocked stays blocked when the read only says denied (Android cannot tell without asking)', () async {
      final r = await resolveBlePermissions(
          lastProblem: kPermissionBlocked,
          userAction: false,
          ask: answer('ask', kPermissionDenied),
          check: answer('check', kPermissionDenied));
      expect(r, kPermissionBlocked);
    });

    test('a user action (Retry, Connect) asks again', () async {
      final r = await resolveBlePermissions(
          lastProblem: kPermissionDenied, userAction: true, ask: answer('ask', null), check: answer('check', null));
      expect(r, isNull);
      expect(calls, ['ask']);
    });

    test('Location switched off (Android 10/11) is read, not asked', () async {
      final r = await resolveBlePermissions(
          lastProblem: kPermissionLocationOff,
          userAction: false,
          ask: answer('ask', null),
          check: answer('check', kPermissionLocationOff));
      expect(r, kPermissionLocationOff);
      expect(calls, ['check']);
      expect(blePermissionMessage(kPermissionLocationOff), contains('Location'));
    });
  });
}
