import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/theme.dart';
import 'motion.dart';

/// One side of a row's swipe: what shows under it and what it does.
class SwipeAction {
  const SwipeAction({
    required this.icon,
    required this.color,
    required this.onAction,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onAction;
}

/// A row that can be pulled sideways on a phone for a quick action
/// (right: [start], left: [end]), like in Spotify and Apple Music. It
/// acts only when pulled about a third of the way, with a tick under the
/// finger when it catches; let go sooner and it slides back. On computers
/// it's just the row: there are the menu and the hover buttons.
class SwipeActions extends StatefulWidget {
  const SwipeActions({super.key, required this.child, this.start, this.end});

  final Widget child;
  final SwipeAction? start;
  final SwipeAction? end;

  /// Phones only; tests turn it on elsewhere.
  static bool enabled = Platform.isAndroid || Platform.isIOS;

  /// Share of the row's width past which the action is done.
  static const threshold = 0.33;

  @override
  State<SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<SwipeActions>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController.unbounded(vsync: this);
  double _width = 1;
  bool _armed = false;

  /// iOS keeps the edge of the screen for "back".
  bool _fromEdge = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// The side being uncovered; none while the row is (nearly) home, so a
  /// spring settling or overshooting by a pixel shows nothing under it.
  SwipeAction? get _side => _c.value > 4
      ? widget.start
      : _c.value < -4
      ? widget.end
      : null;

  /// Where the finger is, before the pull gets heavy.
  double _raw = 0;

  void _start(DragStartDetails d) {
    _fromEdge = d.globalPosition.dx < 24;
    _c.stop();
    _raw = _unheavy(_c.value);
  }

  /// Past the point where it acts, the row follows ever less: it gets
  /// heavy instead of stopping dead, and never leaves the screen.
  double _heavy(double raw) {
    final at = _width * SwipeActions.threshold;
    final a = raw.abs();
    if (a <= at) return raw;
    final room = _width * 0.22;
    final over = room * (1 - math.exp(-(a - at) / room));
    return raw.sign * (at + over);
  }

  double _unheavy(double shown) {
    final at = _width * SwipeActions.threshold;
    final a = shown.abs();
    if (a <= at) return shown;
    final room = _width * 0.22;
    final f = ((a - at) / room).clamp(0.0, 0.999);
    return shown.sign * (at - room * math.log(1 - f));
  }

  void _update(DragUpdateDetails d) {
    if (_fromEdge) return;
    _raw += d.primaryDelta!;
    if (_raw > 0 && widget.start == null) _raw = 0;
    if (_raw < 0 && widget.end == null) _raw = 0;
    final v = _heavy(_raw);
    _c.value = v;
    final armed = v.abs() >= _width * SwipeActions.threshold;
    if (armed != _armed) {
      _armed = armed;
      if (armed) Haptics.selection();
      setState(() {});
    }
  }

  void _end(DragEndDetails d) {
    if (_fromEdge) return;
    final side = _c.value > 0 ? widget.start : widget.end;
    if (_armed && side != null) {
      Haptics.tap();
      side.onAction();
    }
    _armed = false;
    // Springs home, keeping the speed the finger let go with.
    _c
        .animateWith(
          SpringSimulation(
            const SpringDescription(mass: 1, stiffness: 420, damping: 34),
            _c.value,
            0,
            d.primaryVelocity ?? 0,
          ),
        )
        // A spring stops a hair short: put it exactly home.
        .then((_) => _c.value = 0);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!SwipeActions.enabled || (widget.start == null && widget.end == null)) {
      return widget.child;
    }
    return LayoutBuilder(
      builder: (context, c) {
        _width = c.maxWidth.isFinite && c.maxWidth > 0 ? c.maxWidth : 1;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          // Where the finger came down, not where the drag was noticed:
          // that's what tells the edge of the screen apart.
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: _start,
          onHorizontalDragUpdate: _update,
          onHorizontalDragEnd: _end,
          onHorizontalDragCancel: () => _end(DragEndDetails()),
          child: AnimatedBuilder(
            animation: _c,
            child: widget.child,
            builder: (context, child) {
              final v = _c.value;
              final side = _side;
              final pull = (v.abs() / (_width * SwipeActions.threshold)).clamp(
                0.0,
                1.0,
              );
              return Stack(
                children: [
                  if (side != null)
                    Positioned.fill(
                      child: _Under(
                        action: side,
                        start: v > 0,
                        pull: pull,
                        armed: _armed,
                      ),
                    ),
                  Transform.translate(offset: Offset(v, 0), child: child),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// What the row uncovers: the action's icon, filling with colour as it
/// gets closer to happening.
class _Under extends StatelessWidget {
  const _Under({
    required this.action,
    required this.start,
    required this.pull,
    required this.armed,
  });

  final SwipeAction action;
  final bool start;
  final double pull;
  final bool armed;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: start ? Alignment.centerLeft : Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: action.color.withValues(alpha: armed ? 0.22 : 0.08 * pull),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Transform.scale(
        scale: armed ? 1.15 : 0.7 + 0.3 * pull,
        child: Icon(
          action.icon,
          size: 26,
          color: armed
              ? action.color
              : Color.lerp(
                  SegueColors.textDim,
                  action.color,
                  math.min(1, pull),
                ),
        ),
      ),
    );
  }
}
