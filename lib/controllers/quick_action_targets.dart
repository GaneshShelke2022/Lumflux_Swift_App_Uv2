// quick_action_targets.dart - Home Quick Actions global targeting and resolution.
//
// Keetronics 1.7.0+9 copy: the Home Quick Actions (All ON / All OFF) act on the whole network and move the curtains
// too (All ON opens, All OFF closes).
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 merged): built on our rules -
//   - a key-only tile is left out only when its owner is known ([QuickActionTargets.resolve] `ownerOf`, our 1.8.0
//     L-93.3 - MeshController.switchableLamps): an orphan (its board in no room, or the relay on two boards) is still
//     switched at its own element (recheck-lumflux-1). Without `ownerOf` (a pure caller) every key-only tile is left out;
//   - a curtain with Open / Stop / Close (a Level) is a curtain target when its node accepts Level Set; a curtain
//     without a Level is a plain switch (OnOff 1 = open, C-7) - Keetronics' copy dropped it (K-m16);
//   - one entry per element (dedupe by element address, after the eligibility checks).

import 'lamp_tiles.dart';

/// Targets for global Home Quick Actions (All ON / All OFF).
///
/// Resolves and deduplicates eligible devices across the entire network (all rooms,
/// Favorites, and no-room).
class QuickActionTargets {
  const QuickActionTargets({
    required this.switchTargets,
    required this.curtainTargets,
  });

  /// Switchable loads (lamps, fans, dimmers, a curtain without a Level) that accept Generic OnOff.
  final List<LampElement> switchTargets;

  /// Motor loads (curtains with Open / Stop / Close) that accept Generic Level Open (1) / Close (2).
  final List<LampElement> curtainTargets;

  int get totalCount => switchTargets.length + curtainTargets.length;
  bool get isEmpty => totalCount == 0;
  bool get isNotEmpty => totalCount > 0;

  /// Resolves targets globally across [allLamps].
  ///
  /// - Deduplicates by element address so each physical device element receives exactly one command.
  /// - Skips unready devices (bindState != ready).
  /// - Skips non-load devices (scenes and services: DND, MMR, laundry, occupancy).
  /// - Skips a key-only device (remote-linked to an owner relay) whose owner is known ([ownerOf] gives it - the owner
  ///   is switched instead); without [ownerOf] every key-only device is skipped.
  /// - Separates devices into curtain targets (Open / Stop / Close buttons and Level Set accepted) and switch targets
  ///   (hasSwitch - a curtain without a Level included).
  factory QuickActionTargets.resolve(Iterable<LampElement> allLamps, {LampElement? Function(LampElement tile)? ownerOf}) {
    final seen = <int>{};
    final switches = <LampElement>[];
    final curtains = <LampElement>[];

    for (final lamp in allLamps) {
      // Eligibility checks
      if (!lamp.isReady || !lamp.isLoad) continue;
      // 1.10.0: our 1.8.0 L-93.3 rule - a key-only tile whose owner is known is switched at the owner (in the list)
      if (lamp.keyOnly && (ownerOf == null || ownerOf(lamp) != null)) continue;
      if (!seen.add(lamp.elementAddress)) continue;

      if (lamp.hasCurtainButtons) {
        if (lamp.levelSetOk) curtains.add(lamp);
      } else if (lamp.hasSwitch) {
        // 1.10.0 (K-m16): a curtain without a Level switches like any load
        switches.add(lamp);
      }
    }

    // Stable element address order per node
    switches.sort((a, b) {
      final cmp = a.nodeUnicastAddress.compareTo(b.nodeUnicastAddress);
      return cmp != 0 ? cmp : a.elementIndex.compareTo(b.elementIndex);
    });
    curtains.sort((a, b) {
      final cmp = a.nodeUnicastAddress.compareTo(b.nodeUnicastAddress);
      return cmp != 0 ? cmp : a.elementIndex.compareTo(b.elementIndex);
    });

    return QuickActionTargets(
      switchTargets: switches,
      curtainTargets: curtains,
    );
  }
}
