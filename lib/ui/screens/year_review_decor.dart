import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The moving pattern behind a slide of the year in review: each slide has
/// its own, so the story never looks the same twice in a row.
enum StoryMotif { rings, bubbles, confetti, orbit, rays, stripes, eq, burst }

/// Takes the shout out of a colour: a little grey, a little less light,
/// so cover colours and accents sit calmly under white type.
Color tameColor(Color c, [double by = 0.3]) {
  final h = HSLColor.fromColor(c);
  return h
      .withSaturation(h.saturation * (1 - by))
      .withLightness((h.lightness * (1 - by * 0.4)).clamp(0.0, 1.0))
      .toColor();
}

/// Paints [motif] (and, if given, a huge outlined [ticker] text running
/// across the slide), over a fine film grain. [flow] loops every 12 s and
/// drives the endless motion; [enter] (0 → 1 as the slide comes in) brings
/// the pattern in. Everything is thin, soft and layered by depth: far
/// things small, dim and slow, near ones larger and quicker.
class StoryDecor extends CustomPainter {
  StoryDecor({
    required this.motif,
    required this.flow,
    required this.enter,
    required List<Color> colors,
    this.ticker,
    this.value = 0.5,
    this.still = false,
  }) : colors = [for (final c in colors) tameColor(c, 0.35)],
       super(repaint: Listenable.merge([flow, enter]));

  final StoryMotif motif;
  final Animation<double> flow, enter;
  final List<Color> colors;
  final String? ticker;

  /// Motif-specific: where the sun stands on the orbit (0 = midnight).
  final double value;
  final bool still;

  static const _tau = 2 * math.pi;

  TextPainter? _text;

  /// A soft tint of palette colour [i]: pale, never neon.
  Color _c(int i, [double a = 1]) => Color.lerp(
    colors[i % colors.length],
    Colors.white,
    0.45,
  )!.withValues(alpha: a);

  @override
  void paint(Canvas canvas, Size size) {
    final f = still ? 0.15 : flow.value;
    final e = Curves.easeOutCubic.transform(enter.value.clamp(0.0, 1.0));
    if (ticker != null) _ticker(canvas, size, f, e);
    switch (motif) {
      case StoryMotif.rings:
        _rings(canvas, size, f, e);
      case StoryMotif.bubbles:
        _bubbles(canvas, size, f, e);
      case StoryMotif.confetti:
        _confetti(canvas, size, f, e);
      case StoryMotif.orbit:
        _orbit(canvas, size, f, e);
      case StoryMotif.rays:
        // Drawn by [CoverRays], centred on the cover itself.
        break;
      case StoryMotif.stripes:
        _lines(canvas, size, f, e);
      case StoryMotif.eq:
        _eq(canvas, size, f, e);
      case StoryMotif.burst:
        _burst(canvas, size);
        _confetti(canvas, size, f, e * 0.6);
    }
    _sparkles(canvas, size, f, e);
    _grain(canvas, size, f);
  }

  // --- Texture --------------------------------------------------------

  /// Grain frames placed for one screen size: made once per size, then
  /// only drawn (no list built per frame).
  static Size? _grainSize;
  static List<Float32List> _grainFrames = const [];

  /// Fine film grain: a few frames of static noise that flicker.
  void _grain(Canvas canvas, Size size, double f) {
    if (_grainSize != size) {
      _grainSize = size;
      _grainFrames = [
        for (var k = 0; k < 4; k++)
          () {
            final r = math.Random(100 + k);
            final pts = Float32List(2600 * 2);
            for (var i = 0; i < pts.length; i += 2) {
              pts[i] = r.nextDouble() * size.width;
              pts[i + 1] = r.nextDouble() * size.height;
            }
            return pts;
          }(),
      ];
    }
    canvas.drawRawPoints(
      ui.PointMode.points,
      _grainFrames[(f * 12 * 8).floor() % _grainFrames.length],
      _grainPaint,
    );
  }

  static final _grainPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.05)
    ..strokeWidth = 1.1;

  /// A few tiny four-point stars catching the light.
  void _sparkles(Canvas canvas, Size size, double f, double e) {
    final r = math.Random(21);
    for (var i = 0; i < 9; i++) {
      final p = Offset(
        r.nextDouble() * size.width,
        r.nextDouble() * size.height,
      );
      final speed = 2 + r.nextInt(3);
      final phase = r.nextDouble();
      final tw = math
          .pow(math.max(0, math.sin((f * speed + phase) * _tau)), 6)
          .toDouble();
      if (tw < 0.02) continue;
      final s = 5 + 6 * tw;
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: 0.7 * tw * e)
        ..strokeWidth = 0.9
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(p - Offset(s, 0), p + Offset(s, 0), paint);
      canvas.drawLine(p - Offset(0, s), p + Offset(0, s), paint);
      canvas.drawCircle(p, 1.4, paint);
    }
  }

  /// Two rows of giant outlined words drifting opposite ways.
  void _ticker(Canvas canvas, Size size, double f, double e) {
    final fontSize = size.width * 0.3;
    final tp = _text ??= TextPainter(
      text: TextSpan(
        text: '${ticker!}  ·  ',
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          letterSpacing: -fontSize * 0.03,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = Colors.white.withValues(alpha: 0.11),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final w = tp.width;
    if (w <= 0) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final (y, dir, speed) in [
      (size.height * 0.03, 1.0, 1),
      (size.height * 0.80, -1.0, 2),
    ]) {
      final shift = (f * speed % 1) * w;
      final arrive = (1 - e) * size.width * dir;
      // Wrapped into [-w, 0) so the row always starts off the left edge.
      var x = ((dir > 0 ? -shift : shift) + arrive) % w - w;
      for (; x < size.width; x += w) {
        tp.paint(canvas, Offset(x, y));
      }
    }
    canvas.restore();
  }

  // --- Motifs ---------------------------------------------------------

  /// Sound waves: hairline rings pulsing out, every third one dotted.
  void _rings(Canvas canvas, Size size, double f, double e) {
    final c = Offset(size.width * 0.5, size.height * 0.42);
    final max = size.longestSide * 0.8;
    for (var k = 0; k < 14; k++) {
      final p = (f * 4 + k / 14) % 1;
      final a = 0.32 * math.pow(1 - p, 1.6) * e;
      final r = max * p * (0.4 + 0.6 * e);
      if (k % 3 == 0) {
        // All the ring's dots in one draw call.
        final dots = (r * _tau / 9).floor().clamp(8, 400);
        final pts = Float32List(dots * 2);
        for (var i = 0; i < dots; i++) {
          final t = i / dots * _tau + f * _tau;
          pts[i * 2] = c.dx + math.cos(t) * r;
          pts[i * 2 + 1] = c.dy + math.sin(t) * r;
        }
        canvas.drawRawPoints(
          ui.PointMode.points,
          pts,
          Paint()
            ..color = _c(k, a)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round,
        );
      } else {
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8
            ..color = _c(k, a),
        );
      }
    }
  }

  /// Glass bubbles rising at three depths, wobbling.
  void _bubbles(Canvas canvas, Size size, double f, double e) {
    final r = math.Random(11);
    for (var layer = 0; layer < 3; layer++) {
      final near = (layer + 1) / 3;
      for (var i = 0; i < 12; i++) {
        final x0 = r.nextDouble() * size.width;
        final speed = layer + 1 + r.nextInt(2);
        final phase = r.nextDouble();
        final radius = (3 + r.nextDouble() * 12) * (0.6 + near * 1.4);
        final p = (f * speed + phase) % 1;
        final y = size.height + radius - p * (size.height + radius * 2);
        final x = x0 + math.sin((f * speed * 3 + phase) * _tau) * 10 * near;
        final o = Offset(x, y);
        final rr = radius * e;
        if (rr <= 0.5) continue;
        final a = (0.25 + 0.45 * near) * e;
        // Body: almost clear, a touch of colour.
        canvas.drawCircle(o, rr, Paint()..color = _c(i, 0.07 * a));
        canvas.drawCircle(
          o,
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.7
            ..color = Colors.white.withValues(alpha: 0.35 * a),
        );
        // The window reflection, a short arc up-left.
        canvas.drawArc(
          Rect.fromCircle(center: o, radius: rr * 0.7),
          math.pi * 1.1,
          math.pi * 0.35,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, rr * 0.12)
            ..strokeCap = StrokeCap.round
            ..color = Colors.white.withValues(alpha: 0.5 * a),
        );
      }
    }
  }

  /// Paper confetti at three depths, falling, tumbling, catching light.
  void _confetti(Canvas canvas, Size size, double f, double e) {
    if (e <= 0) return;
    final r = math.Random(5);
    for (var layer = 0; layer < 3; layer++) {
      final near = (layer + 1) / 3;
      for (var i = 0; i < 18; i++) {
        final x0 = r.nextDouble() * size.width;
        final speed = layer + 1 + r.nextInt(2);
        final phase = r.nextDouble();
        final spin = (1 + r.nextInt(3)) * (r.nextBool() ? 1 : -1);
        final p = (f * speed + phase) % 1;
        final y = -20 + p * (size.height + 40);
        final x = x0 + math.sin((f * speed * 2 + phase) * _tau) * 18 * near;
        final flip = math.cos((f * spin * 2 + phase) * _tau);
        final w = 3 + 4 * near, h = 6 + 7 * near;
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(f * spin * _tau + phase * 6);
        canvas.scale(flip, 1);
        // The face lightens as it turns toward the light.
        final lit = 0.5 + 0.5 * flip.abs();
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: w, height: h),
            const Radius.circular(1.5),
          ),
          Paint()
            ..color = Color.lerp(
              _c(i),
              Colors.white,
              0.25 * lit,
            )!.withValues(alpha: (0.25 + 0.4 * near) * e),
        );
        canvas.restore();
      }
    }
  }

  /// The day as an arc with hour ticks, the sun climbing to your hour.
  void _orbit(Canvas canvas, Size size, double f, double e) {
    final c = Offset(size.width * 0.5, size.height * 0.27);
    final r = size.width * 0.36;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      math.pi,
      math.pi * e,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: 0.22 * e),
    );
    // An hour mark every 1/24 of the arc, longer every six.
    for (var h = 0; h <= 24; h++) {
      if (h / 24 > e) break;
      final a = math.pi + h / 24 * math.pi;
      final dir = Offset(math.cos(a), math.sin(a));
      final major = h % 6 == 0;
      final len = major ? 9.0 : 4.0;
      canvas.drawLine(
        c + dir * (r - len / 2),
        c + dir * (r + len / 2),
        Paint()
          ..strokeWidth = major ? 1.2 : 0.8
          ..color = Colors.white.withValues(alpha: (major ? 0.45 : 0.25) * e),
      );
    }
    final angle = math.pi + value * math.pi * e;
    final sun =
        c +
        Offset(math.cos(angle), math.sin(angle)) * r +
        Offset(0, math.sin(f * _tau * 4) * 2);
    final glow = 34 + 4 * math.sin(f * _tau * 6);
    canvas.drawCircle(
      sun,
      glow * 2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.22 * e),
            _c(0, 0),
          ],
        ).createShader(Rect.fromCircle(center: sun, radius: glow * 2)),
    );
    canvas.drawCircle(
      sun,
      9 * e,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
    canvas.drawCircle(
      sun,
      15 * e,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: 0.4),
    );
    // Stars of different sizes twinkling at their own pace.
    final rnd = math.Random(3);
    for (var i = 0; i < 40; i++) {
      final p = Offset(
        rnd.nextDouble() * size.width,
        rnd.nextDouble() * size.height * 0.7,
      );
      final big = rnd.nextDouble();
      final tw = 0.5 + 0.5 * math.sin((f * (3 + i % 5) + i / 7) * _tau);
      canvas.drawCircle(
        p,
        0.5 + big * 1.1 * (0.6 + 0.4 * tw),
        Paint()..color = Colors.white.withValues(alpha: 0.45 * tw * e),
      );
    }
  }

  /// Sets of hairlines sweeping in on a slant, then drifting slowly.
  void _lines(Canvas canvas, Size size, double f, double e) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-0.5);
    final span = size.longestSide * 1.6;
    for (var g = 0; g < 5; g++) {
      final arrive = Curves.easeOutCubic.transform(
        ((enter.value - g * 0.07) / 0.6).clamp(0.0, 1.0),
      );
      if (arrive <= 0) continue;
      final y0 =
          -span / 2 + g * span / 5 + math.sin((f * 2 + g / 5) * _tau) * 10;
      final x = -span * (1 - arrive) * (g.isEven ? 1 : -1);
      for (var k = 0; k < 6; k++) {
        canvas.drawLine(
          Offset(x - span / 2, y0 + k * 7),
          Offset(x + span / 2, y0 + k * 7),
          Paint()
            ..strokeWidth = k == 0 ? 1.4 : 0.6
            ..color = _c(g, (k == 0 ? 0.3 : 0.14) * arrive),
        );
      }
    }
    canvas.restore();
  }

  /// A slim equaliser along the bottom: slow, smooth swells (neighbours
  /// move together), small peak dots and a faint reflection.
  void _eq(Canvas canvas, Size size, double f, double e) {
    const n = 32;
    final w = size.width / n;
    final base = size.height * 0.9;
    for (var i = 0; i < n; i++) {
      // Whole cycles per 12 s loop, so it never jumps: about one swell
      // every two seconds, not a flicker.
      final a = 0.5 + 0.5 * math.sin((f * 6 + i * 0.045) * _tau);
      final b = 0.5 + 0.5 * math.sin((f * 4 - i * 0.07 + 0.3) * _tau);
      final h = math.max(1.0, size.height * 0.1 * (0.15 + 0.85 * a * b) * e);
      final x = i * w + w * 0.32;
      final bar = Rect.fromLTWH(x, base - h, w * 0.36, h);
      canvas.drawRRect(
        RRect.fromRectAndRadius(bar, Radius.circular(w * 0.18)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [_c(i, 0.08), _c(i, 0.28)],
          ).createShader(bar),
      );
      canvas.drawCircle(
        Offset(x + w * 0.18, base - h - 4),
        0.9,
        Paint()..color = Colors.white.withValues(alpha: 0.35 * e),
      );
      canvas.drawRect(
        Rect.fromLTWH(x, base + 3, w * 0.36, h * 0.3),
        Paint()..color = _c(i, 0.04),
      );
    }
  }

  /// Confetti bursting softly out of the middle as the summary lands.
  void _burst(Canvas canvas, Size size) {
    final t = enter.value;
    if (t >= 1) return;
    final c = Offset(size.width / 2, size.height * 0.42);
    final r = math.Random(9);
    for (var i = 0; i < 60; i++) {
      final a = r.nextDouble() * _tau;
      final v = size.shortestSide * (0.3 + r.nextDouble() * 0.5);
      final p = Curves.easeOutCubic.transform(t);
      final pos =
          c +
          Offset(math.cos(a), math.sin(a)) * v * p +
          Offset(0, size.height * 0.25 * t * t);
      final fade = (1 - t).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(a + t * 6);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-2.5, -4.5, 5, 9),
          const Radius.circular(1.2),
        ),
        Paint()..color = _c(i, 0.6 * fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(StoryDecor old) =>
      old.motif != motif ||
      old.ticker != ticker ||
      old.value != value ||
      old.still != still;
}

/// The change of slide: a soft ring of light spreads from where you
/// tapped, a thin bright edge leading a pale wash, and fades as it goes.
class StoryWipe extends CustomPainter {
  StoryWipe(this.t, {required this.color, required this.origin})
    : super(repaint: t);

  final Animation<double> t;
  final Color color;

  /// Where the tap was, as a fraction of the size.
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;
    if (v <= 0 || v >= 1) return;
    final o = Offset(origin.dx * size.width, origin.dy * size.height);
    final far = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((c) => (c - o).distance).reduce(math.max);
    final grow = Curves.easeOutCubic.transform(v);
    final r = math.max(1.0, far * 1.05 * grow);
    final fade = 1 - Curves.easeIn.transform(v);
    final tint = Color.lerp(tameColor(color, 0.4), Colors.white, 0.35)!;
    // The wash: clear in the middle, gathering toward the edge.
    canvas.drawCircle(
      o,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            tint.withValues(alpha: 0),
            tint.withValues(alpha: 0.10 * fade),
            tint.withValues(alpha: 0.28 * fade),
          ],
          stops: const [0.0, 0.75, 1.0],
        ).createShader(Rect.fromCircle(center: o, radius: r)),
    );
    // The leading edge: a hairline, and a softer glow just behind it.
    canvas.drawCircle(
      o,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8)
        ..color = Colors.white.withValues(alpha: 0.18 * fade),
    );
    canvas.drawCircle(
      o,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.6 * fade),
    );
  }

  @override
  bool shouldRepaint(StoryWipe old) =>
      old.color != color || old.origin != origin;
}

/// Fine rays turning slowly around the top artist's cover, and a thin
/// halo hugging it. Sized to the cover and centred on it, the rays reach
/// far past its edges.
class CoverRays extends CustomPainter {
  CoverRays(this.flow, this.enter)
    : super(repaint: Listenable.merge([flow, enter]));

  // The fan of rays at full width, built once per size; only the canvas
  // turns each frame. While it opens (the entrance) it's built live.
  static Path? _fan;
  static Size? _fanSize;

  final Animation<double> flow, enter;

  static const _tau = 2 * math.pi;

  @override
  void paint(Canvas canvas, Size size) {
    final f = flow.value;
    final e = Curves.easeOutCubic.transform(enter.value.clamp(0.0, 1.0));
    final c = size.center(Offset.zero);
    final len = size.longestSide * 3;
    const n = 36;
    final fadeOut = RadialGradient(
      colors: [
        Colors.white.withValues(alpha: 0.16 * e),
        Colors.white.withValues(alpha: 0),
      ],
    ).createShader(Rect.fromCircle(center: Offset.zero, radius: len));
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(f * _tau * 0.25);
    Path fan(double open) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final a = i / n * _tau;
        final half = math.pi / n * (i.isEven ? 0.45 : 0.15) * open;
        path
          ..moveTo(0, 0)
          ..lineTo(math.cos(a - half) * len, math.sin(a - half) * len)
          ..lineTo(math.cos(a + half) * len, math.sin(a + half) * len)
          ..close();
      }
      return path;
    }

    final Path rays;
    if (e < 1) {
      rays = fan(e);
    } else {
      if (_fanSize != size) {
        _fanSize = size;
        _fan = fan(1);
      }
      rays = _fan!;
    }
    canvas.drawPath(rays, Paint()..shader = fadeOut);
    canvas.restore();
    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    final r = size.shortestSide / 2;
    // Two hairlines just outside the cover, breathing a little.
    canvas.drawCircle(
      c,
      r + 10 + 3 * math.sin(f * _tau * 3),
      halo..color = Colors.white.withValues(alpha: 0.35 * e),
    );
    canvas.drawCircle(
      c,
      r + 20 + 4 * math.sin(f * _tau * 3 + 1),
      halo..color = Colors.white.withValues(alpha: 0.15 * e),
    );
  }

  @override
  bool shouldRepaint(CoverRays old) => false;
}
