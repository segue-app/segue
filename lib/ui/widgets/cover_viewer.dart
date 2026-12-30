import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/theme.dart';
import 'artwork.dart';
import 'motion.dart';

/// The cover up close: it grows out of the player over a dark veil. Pinch
/// or double-tap to look closer; a tap, a swipe down or Back puts it back.
Future<void> showCoverViewer(BuildContext context, String? url) {
  Haptics.tap();
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      transitionDuration: SegueMotion.medium,
      reverseTransitionDuration: SegueMotion.medium,
      pageBuilder: (_, _, _) => _CoverViewer(url: url),
      transitionsBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
    ),
  );
}

class _CoverViewer extends StatefulWidget {
  const _CoverViewer({required this.url});

  final String? url;

  @override
  State<_CoverViewer> createState() => _CoverViewerState();
}

class _CoverViewerState extends State<_CoverViewer>
    with SingleTickerProviderStateMixin {
  final _zoom = TransformationController();
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: SegueMotion.medium,
  )..addListener(() => _zoom.value = _tween!.evaluate(_anim));
  Matrix4Tween? _tween;
  Offset _tapAt = Offset.zero;

  /// How far a swipe down has taken it (only while not zoomed in).
  double _pull = 0;

  bool get _zoomed => _zoom.value.getMaxScaleOnAxis() > 1.01;

  @override
  void dispose() {
    _anim.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _animateTo(Matrix4 to) {
    _tween = Matrix4Tween(begin: _zoom.value, end: to);
    _anim.forward(from: 0);
  }

  /// Double tap: in two and a half times where tapped, or back out.
  void _toggleZoom() {
    if (_zoomed) {
      _animateTo(Matrix4.identity());
      return;
    }
    const s = 2.5;
    final p = _tapAt;
    _animateTo(
      Matrix4.identity()
        ..translateByDouble(-p.dx * (s - 1), -p.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final side = math.min(size.width, size.height) - 32;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).maybePop(),
        onVerticalDragUpdate: _zoomed
            ? null
            : (d) => setState(() => _pull = math.max(0, _pull + d.delta.dy)),
        onVerticalDragEnd: _zoomed
            ? null
            : (d) {
                if (_pull > 120 || (d.primaryVelocity ?? 0) > 700) {
                  Navigator.of(context).maybePop();
                } else {
                  setState(() => _pull = 0);
                }
              },
        child: Center(
          child: AnimatedContainer(
            duration: _pull == 0 ? SegueMotion.medium : Duration.zero,
            curve: SegueMotion.spring,
            transform: Matrix4.translationValues(0, _pull, 0),
            child: GestureDetector(
              // Taps on the cover itself don't close it: they zoom.
              onTap: () {},
              onDoubleTapDown: (d) => _tapAt = d.localPosition,
              onDoubleTap: _toggleZoom,
              child: InteractiveViewer(
                transformationController: _zoom,
                minScale: 1,
                maxScale: 5,
                clipBehavior: Clip.none,
                child: Hero(
                  tag: 'artwork',
                  child: Artwork(url: widget.url, size: side, radius: 20),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
