// staggered_entrance.dart - Lumflux Swift 1.3.0 (P2): one entrance animation for Home's cards, the Scenes list
// (phone scenes and mesh scenes) and the scene editor.
//
// From Keetronics' 17-Oct delivery (inventory H3, S2, E10: each of their three screens had its own copy): a card
// fades in and rises 8 px, 220 ms, the cards 40 ms apart. Improved on the way in:
//   - one component: [EntranceScope] (one per screen) + [Entrance] (one per card);
//   - it plays once per screen open, staggered in the order the cards are built; afterwards only an item whose
//     id is NEW to the screen animates (a scene just created, a board just added, a board added to the scene
//     editor with "+"). Cards that existed already - another room tab's boards, list items scrolled into view, a
//     rebuild - appear without a replay. Theirs replayed nothing new and could not animate a new card at all;
//   - a screen that opens before its data (Home at start-up, boards still loading) staggers the first data
//     instead of animating each item on its own;
//   - off under reduced motion (MediaQuery.disableAnimations);
//   - the card is tappable while it animates (opacity and a translate only, no IgnorePointer), and a card behind
//     another route waits: TickerMode pauses its animation until the screen is visible again;
//   - no Timer: the delay is part of each card's own animation (nothing pending when a screen closes).
// The card keeps its own key; [Entrance] needs its own key in a list whose order can change.

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Time between two cards that enter together.
const Duration kEntranceStagger = Duration(milliseconds: 40);

/// Fade + rise of one card.
const Duration kEntranceDuration = Duration(milliseconds: 220);

/// The rise.
const double kEntranceRise = 8.0;

/// Cards after this many in one frame start together (Keetronics: index clamped to 10, about 650 ms in all).
const int kEntranceMaxStagger = 10;

/// Remembers, for one screen, which items the screen already had, so that an item animates once.
class EntranceScope extends StatefulWidget {
  const EntranceScope({super.key, required this.ids, required this.child});

  /// Every item the screen has now, shown or not (all boards of all rooms, all scenes, all editor cards).
  /// An id that was not here at the previous build is new: its [Entrance] animates when it is first built.
  final Iterable<Object> ids;

  final Widget child;

  @override
  State<EntranceScope> createState() => _EntranceScopeState();
}

class _EntranceScopeState extends State<EntranceScope> {
  /// The ids of the last build.
  Set<Object> _known = {};

  /// Ids that appeared after the screen opened and were not built yet.
  final Set<Object> _fresh = {};

  /// True in the frame the screen opens (or its first data arrives): everything built then animates.
  bool _opening = true;
  bool _hadItems = false;

  /// Items that started an entrance in the current frame (their stagger position).
  int _startedThisFrame = 0;
  bool _resetScheduled = false;

  @override
  void initState() {
    super.initState();
    _known = widget.ids.toSet();
    _hadItems = _known.isNotEmpty;
    _endOpeningAfterFrame();
  }

  @override
  void didUpdateWidget(covariant EntranceScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ids = widget.ids.toSet();
    if (!_hadItems && ids.isNotEmpty) {
      // the screen opened before its data: the first data is the opening
      _hadItems = true;
      _opening = true;
      _endOpeningAfterFrame();
    } else if (!_opening) {
      _fresh.addAll(ids.difference(_known));
    }
    _fresh.retainAll(ids);
    _known = ids;
  }

  void _endOpeningAfterFrame() {
    SchedulerBinding.instance.addPostFrameCallback((_) => _opening = false);
  }

  /// The delay of the entrance of item [id], or null when it appears without one.
  Duration? _claim(Object id) {
    if (!_opening && !_fresh.remove(id)) return null;
    final position = _startedThisFrame < kEntranceMaxStagger ? _startedThisFrame : kEntranceMaxStagger;
    _startedThisFrame++;
    if (!_resetScheduled) {
      _resetScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _resetScheduled = false;
        _startedThisFrame = 0;
      });
    }
    return kEntranceStagger * position;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One card of an [EntranceScope]: fades in and rises [kEntranceRise] px when the scope says it is new.
/// Without a scope (or under reduced motion) it is just [child].
class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.id, required this.child});

  /// The item's id in [EntranceScope.ids].
  final Object id;
  final Widget child;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _progress;
  bool _claimed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_claimed) return;
    _claimed = true;
    final scope = context.findAncestorStateOfType<_EntranceScopeState>();
    final delay = scope?._claim(widget.id);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (delay == null || reduced) return;
    final total = delay + kEntranceDuration;
    final controller = AnimationController(vsync: this, duration: total);
    _controller = controller;
    _progress = CurvedAnimation(
      parent: controller,
      curve: Interval(delay.inMicroseconds / total.inMicroseconds, 1.0, curve: Curves.easeOut),
    );
    controller.forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    if (progress == null) return widget.child;
    return FadeTransition(
      opacity: progress,
      child: AnimatedBuilder(
        animation: progress,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, kEntranceRise * (1 - progress.value)),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
