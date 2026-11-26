// radar_layout.dart - Lumflux Swift 1.4.0 (19-Oct-2026): where the boards sit on the radar.
//
// 1.2.1 had 10 fixed slots and put board n at slot n % 10: the 11th board covered the 1st. With several masters per
// room an installer may see a dozen boards at once (V080_design.md C-80.7: "several boards can be added in one radar
// session").
//
// 1.4.0 review fix (review_apps_080 L-9): the first 1.4.0 build laid more than 10 boards out in rows of compact
// labels - when the 11th board was heard, every label jumped from its slot to a row, also the one under the user's
// finger. Now the first ten boards (in the order they were heard) keep the 10 slots of 1.2.1 whatever comes after
// them, and every further board is listed in the row under the radar (a tap there adds it, as on the radar). The
// screen gives the radar a size that does not depend on the number of boards either (ble_scan_provision_screen.dart).
//
// Pure geometry: test/lumflux_140_test.dart and test/lumflux_140_review_test.dart.

import 'dart:math' as math;
import 'dart:ui';

/// The label box of one board on the radar, in the radar's own box (0..diameter).
class RadarSlot {
  const RadarSlot(this.box);

  final Rect box;

  @override
  String toString() => 'RadarSlot(${box.left.toStringAsFixed(0)}, ${box.top.toStringAsFixed(0)})';
}

/// The radar has this many slots: the first ten boards; the others are listed under it.
const int kRadarClassicSlots = 10;

/// 1.2.1's label: 140 wide, its icon's centre 20 below the top, about 52 high (icon 36 + 3 + one text line).
const double kRadarSlotWidth = 140;
const double kRadarSlotTop = 20;
const double kRadarSlotHeight = 52;

/// The 10 slots of 1.2.1 (normalised polar: Offset(radius ratio, angle in radians)).
const List<Offset> kRadarPolarSlots = [
  Offset(0.75, 0.0), // Slot 0: Outer East (0 deg)
  Offset(0.40, 2.356), // Slot 1: Inner Northwest (135 deg)
  Offset(0.74, 1.920), // Slot 2: Outer South-Southeast (110 deg)
  Offset(0.40, 5.498), // Slot 3: Inner Southeast (315 deg)
  Offset(0.75, 3.750), // Slot 4: Outer West-Southwest (215 deg)
  Offset(0.40, 0.785), // Slot 5: Inner Northeast (45 deg)
  Offset(0.74, 4.712), // Slot 6: Outer North (270 deg)
  Offset(0.40, 3.927), // Slot 7: Inner Southwest (225 deg)
  Offset(0.76, 0.870), // Slot 8: Outer East-Northeast (50 deg)
  Offset(0.75, 2.790), // Slot 9: Outer West-Northwest (160 deg)
];

/// The slot of each of [count] boards, in list order, on a radar [diameter] wide: the first ten get the slots of
/// 1.2.1 (board n always slot n - review L-9), every further board null (it is listed under the radar).
List<RadarSlot?> radarSlots(int count, double diameter) {
  if (count <= 0) return const [];
  final r = diameter / 2;
  return [
    for (var i = 0; i < count; i++)
      if (i < kRadarClassicSlots)
        RadarSlot(Rect.fromLTWH(
          r + r * kRadarPolarSlots[i].dx * math.cos(kRadarPolarSlots[i].dy) - kRadarSlotWidth / 2,
          r + r * kRadarPolarSlots[i].dx * math.sin(kRadarPolarSlots[i].dy) - kRadarSlotTop,
          kRadarSlotWidth,
          kRadarSlotHeight,
        ))
      else
        null,
  ];
}
