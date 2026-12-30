import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/theme.dart';

/// A light tap under the finger on phones (play, skip, like), unless
/// switched off in the settings.
abstract final class Haptics {
  static bool on = true;
  static final _phone = Platform.isAndroid || Platform.isIOS;

  static void tap() {
    if (on && _phone) HapticFeedback.lightImpact();
  }

  static void selection() {
    if (on && _phone) HapticFeedback.selectionClick();
  }
}

/// Shrinks slightly while pressed and springs back: makes taps feel physical.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.94,
    this.onWarm,
    this.hoverRadius,
    this.haptic = false,
    this.label,
  });

  final Widget child;

  /// What the button does, for screen readers and as a hint under the
  /// mouse (icon-only buttons need it).
  final String? label;

  /// A light tap under the finger (phones): for play, skip and like.
  final bool haptic;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  /// Called when a tap looks likely: the pointer rests on the widget or a
  /// finger touches it. Used to get a track ready before it is tapped.
  final VoidCallback? onWarm;

  /// Set to light the widget up softly under the mouse pointer.
  final double? hoverRadius;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  bool _hover = false;
  Timer? _rest;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  void _hovered(bool v) {
    _rest?.cancel();
    if (v && widget.onWarm != null) {
      // Only when the pointer stays: passing over a list warms nothing.
      _rest = Timer(const Duration(milliseconds: 140), widget.onWarm!);
    }
    if (widget.hoverRadius != null && _hover != v) setState(() => _hover = v);
  }

  @override
  void dispose() {
    _rest?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = widget.child;
    if (widget.hoverRadius != null) {
      child = AnimatedContainer(
        duration: SegueMotion.fast,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: _hover ? 0.055 : 0),
          borderRadius: BorderRadius.circular(widget.hoverRadius!),
        ),
        child: child,
      );
    }
    final label = widget.label;
    final button = MouseRegion(
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      onEnter: (_) => _hovered(true),
      onExit: (_) => _hovered(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          _set(true);
          widget.onWarm?.call();
        },
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) Haptics.tap();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        // Right click on desktop opens the same menu as a long press.
        onSecondaryTap: widget.onLongPress,
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: _down ? SegueMotion.fast : SegueMotion.medium,
          curve: _down ? Curves.easeOut : SegueMotion.spring,
          child: child,
        ),
      ),
    );
    return Semantics(
      button: widget.onTap != null,
      enabled: widget.onTap != null,
      label: label,
      child: label == null
          ? button
          : Tooltip(
              message: label,
              waitDuration: const Duration(milliseconds: 500),
              excludeFromSemantics: true,
              child: button,
            ),
    );
  }
}

/// Fades and slides a list item in, staggered by its [index].
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  /// Rows each list has already shown (by key): those come back without
  /// the entrance; unkeyed rows get it only in the list's first moment.
  static final _seen = Expando<Set<Key>>();
  static final _shownAt = Expando<DateTime>();

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance> {
  /// Decided once, when the row first appears: a rebuild mid-way must
  /// neither restart it nor swap the row's widgets (that would lose its
  /// state).
  bool? _arrive;

  bool _decide() {
    // Only the first screenful arrives with a flourish: rows built while
    // scrolling appear at once (each fade is an offscreen layer, and a
    // fling built dozens of them).
    if (widget.index >= 12 || MediaQuery.disableAnimationsOf(context)) {
      return false;
    }
    // Scrolled away and back, the top rows are built again: they must
    // just be there, not arrive a second time. New rows (a new search)
    // still arrive.
    final list = Scrollable.maybeOf(context);
    if (list == null) return true;
    final k = widget.key;
    if (k != null) {
      return (StaggeredEntrance._seen[list] ??= <Key>{}).add(k);
    }
    final now = DateTime.now();
    final first = StaggeredEntrance._shownAt[list] ??= now;
    return now.difference(first) <= const Duration(milliseconds: 700);
  }

  @override
  Widget build(BuildContext context) {
    final arrive = _arrive ??= _decide();
    final delay = arrive ? (widget.index * 0.035).clamp(0.0, 0.35) : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: arrive ? 0 : 1, end: 1),
      duration: Duration(milliseconds: 380 + (delay * 1000).round()),
      curve: Interval(delay / (delay + 0.38), 1, curve: SegueMotion.ease),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// Swaps text with a soft slide-up crossfade when it changes.
class SoftSwitcher extends StatelessWidget {
  const SoftSwitcher({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: SegueMotion.medium,
      switchInCurve: SegueMotion.ease,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.25),
            end: Offset.zero,
          ).animate(anim),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
