// node_list_guard.dart - Lumflux Swift 1.1.0 (V0.6.0, fix_lumflux R7): the safety guard of the node
// list (design 4.8).
//
// 1.0.0 lost whole networks when the mesh library briefly reported fewer nodes, so the controller
// refuses a node list in which nodes vanished without a user action. The first V0.6.0 guard only
// compared counts, and that froze a stale list in two cases (review R7):
//   a) "Add board" on a board the phone still listed: provision() deletes the old entry, the
//      provisioning then fails, and every later refresh was refused - a ghost board stayed;
//   b) a Node Reset Status that arrives after removeNode() gave up: the library deletes the node by
//      itself, and that drop was refused until the user pressed Retry.
// This guard knows WHICH nodes vanished: a drop is accepted during an explicit user action (remove,
// delete, import), or when every vanished node is one the user asked to remove (Config Node Reset
// sent, re-add started).
//
// Pure Dart: test/node_list_guard_test.dart.

import '../mesh/kipl_contract.dart' show normalizeNodeUuid;

class NodeListGuard {
  /// The node UUIDs (normalised) of the last accepted list.
  Set<String> _known = {};

  /// Nodes the user asked to remove; when the library deletes one of them, that is expected.
  final Set<String> _expected = {};

  /// The number of nodes in the last accepted list.
  int get count => _known.length;

  /// The user asked to remove node [uuid] (a Config Node Reset was sent, or a re-add deletes its old
  /// entry): when it vanishes from the library's list later, that is no loss.
  void expectRemoval(String uuid) => _expected.add(normalizeNodeUuid(uuid));

  /// Node [uuid] is in the network again (provisioned anew): a later drop would be unexpected again.
  void cancelRemoval(String uuid) => _expected.remove(normalizeNodeUuid(uuid));

  /// The nodes of the last accepted list that are missing from [uuids] and that nobody removed.
  /// Empty when [userAction] (an explicit deletion is running).
  Set<String> unexpectedDrops(Iterable<String> uuids, {bool userAction = false}) {
    if (userAction) return const {};
    final now = {for (final u in uuids) normalizeNodeUuid(u)};
    return _known.difference(now).difference(_expected);
  }

  /// Takes [uuids] as the node list, unless nodes vanished that nobody removed: then the list is
  /// refused (false) and the last accepted one stays.
  bool accept(Iterable<String> uuids, {bool userAction = false}) {
    if (unexpectedDrops(uuids, userAction: userAction).isNotEmpty) return false;
    final now = {for (final u in uuids) normalizeNodeUuid(u)};
    _expected.removeAll(_known.difference(now)); // removed as expected: done
    _known = now;
    return true;
  }
}
