// content_width.dart - Lumflux Swift 1.3.0 (P11, Keetronics' 17-Oct delivery E12 / S9): the Scenes page, the
// scene editor and the mesh-scene editor keep their content at most 700 px wide, centred, on a tablet. The cap
// is a side padding (the list still scrolls from the margins); the scene editor's Save bar uses the same padding,
// so its button is exactly as wide as the content.

import 'dart:math' as math;

/// The widest the content of the scene screens gets.
const double kContentMaxWidth = 700;

/// The side padding that keeps the content of a [width]-wide screen at most [kContentMaxWidth] wide and centred,
/// never less than [side].
double contentSidePadding(double width, {double side = 16}) => math.max(side, (width - kContentMaxWidth) / 2);
