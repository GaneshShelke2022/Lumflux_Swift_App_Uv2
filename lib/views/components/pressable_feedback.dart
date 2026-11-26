// pressable_feedback.dart - Lumflux Swift 1.3.0 (P1): the press effect of Home's + button, quick actions, room
// tabs and board cards, and of the scene editor's tile rows.
//
// Taken from Keetronics' 17-Oct delivery (inventory D1 / H4: their PressableFeedback lives inside their board
// page) and rebuilt here as a shared component:
//   - the press shows at once (pointer down): scale [PressableFeedback.pressedScale] (0.96) and a 5 % dark
//     overlay; it is held at least [PressableFeedback.minHold] (80 ms) and springs back (easeOutBack);
//   - a drag that leaves the touch slop (a scroll, a swipe between rooms) ends the press at once - theirs stayed
//     pressed until the finger lifted;
//   - Semantics(button, enabled: onTap != null, selected, label) and the tap / long-press actions: TalkBack
//     announces a button (theirs was a bare GestureDetector);
//   - keyboard: focusable, Enter / Space activate it (ActivateIntent), a focus ring shows where the focus is;
//   - nothing to press when there is no callback: no effect, nothing fires, "disabled" for TalkBack;
//   - reduced motion (MediaQuery.disableAnimations): no scale and no overlay, the taps work as before;
//   - the 80 ms hold is a Timer from the touch-down, no wall clock (fake time in tests), cancelled on dispose.
// The widget only reports the tap: [onTap] / [onLongPress] run exactly once per gesture.

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class PressableFeedback extends StatefulWidget {
  const PressableFeedback({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.borderRadius,
    this.button = true,
    this.selected,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.minHold = const Duration(milliseconds: 80),
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// The scale while pressed (1.0 = none).
  final double pressedScale;

  /// The shape of the dark overlay and of the focus ring.
  final BorderRadius? borderRadius;

  /// False where the child brings its own role (a checkbox row: the Checkbox says "checkbox, checked").
  final bool button;

  /// A tab: TalkBack says "selected".
  final bool? selected;

  /// The label for TalkBack when the child has no text (the + button).
  final String? semanticLabel;

  final FocusNode? focusNode;
  final bool autofocus;

  /// The shortest time the press shows, so that a quick tap is seen.
  final Duration minHold;

  @override
  State<PressableFeedback> createState() => _PressableFeedbackState();
}

class _PressableFeedbackState extends State<PressableFeedback> {
  bool _pressed = false;
  bool _focused = false;

  /// The pointer that pressed, and where it went down (a move past the touch slop is a drag, not a press).
  int? _pointer;
  Offset? _downAt;

  /// Runs from the touch-down for [PressableFeedback.minHold]; a release before it ends waits for it.
  Timer? _hold;
  bool _releaseAfterHold = false;

  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  bool get _reducedMotion => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void didUpdateWidget(covariant PressableFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled && _pressed) _endPress(now: true);
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  void _startPress() {
    _hold?.cancel();
    _releaseAfterHold = false;
    _hold = Timer(widget.minHold, () {
      _hold = null;
      if (_releaseAfterHold) _setPressed(false);
    });
    _setPressed(true);
  }

  /// [now]: a drag or a cancel - no minimum hold.
  void _endPress({bool now = false}) {
    _pointer = null;
    _downAt = null;
    if (!_pressed) return;
    if (_hold != null && !now) {
      _releaseAfterHold = true;
      return;
    }
    _hold?.cancel();
    _hold = null;
    _setPressed(false);
  }

  void _onDown(PointerDownEvent event) {
    if (!_enabled || _reducedMotion || _pointer != null) return;
    _pointer = event.pointer;
    _downAt = event.position;
    _startPress();
  }

  void _onMove(PointerMoveEvent event) {
    final downAt = _downAt;
    if (event.pointer != _pointer || downAt == null) return;
    if ((event.position - downAt).distance > kTouchSlop) _endPress(now: true);
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer == _pointer) _endPress();
  }

  void _onCancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) _endPress(now: true);
  }

  /// Enter / Space: the same short press as a tap, then the action.
  void _activate() {
    final onTap = widget.onTap;
    if (onTap == null) return;
    if (!_reducedMotion) {
      _startPress();
      _endPress();
    }
    onTap();
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.borderRadius ?? BorderRadius.zero;
    // the same tree with and without reduced motion (the child keeps its state); under reduced motion
    // _pressed never turns true, so nothing scales or darkens
    final pressed = _pressed && !_reducedMotion;
    final duration = Duration(milliseconds: pressed ? 90 : 180);
    Widget content = AnimatedScale(
      scale: pressed ? widget.pressedScale : 1.0,
      duration: duration,
      curve: pressed ? Curves.easeOut : Curves.easeOutBack,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: pressed ? 1.0 : 0.0,
                duration: duration,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: const Color(0x0D000000), borderRadius: radius),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    content = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: _focused
          ? BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2),
            )
          : const BoxDecoration(),
      child: content,
    );

    content = Listener(
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: content,
      ),
    );

    content = FocusableActionDetector(
      enabled: widget.onTap != null,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      mouseCursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      onShowFocusHighlight: (value) {
        if (_focused != value) setState(() => _focused = value);
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          _activate();
          return null;
        }),
      },
      child: content,
    );

    return Semantics(
      container: true,
      button: widget.button ? true : null,
      enabled: widget.button ? widget.onTap != null : null,
      selected: widget.selected,
      label: widget.semanticLabel,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: content,
    );
  }
}
