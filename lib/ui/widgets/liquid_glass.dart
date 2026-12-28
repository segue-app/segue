import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/settings/settings.dart';
import '../theme/theme.dart';

/// A pane of Liquid Glass. What lies behind it shows through softly
/// blurred and a little richer in colour; near the rounded rim the glass
/// bends the light, pulling the picture in from further inside with a
/// trace of colour fringing (a shader, where the engine can run one on
/// what's behind); a thin rim catches the light on the upper left and,
/// fainter, on the lower right.
///
/// Where blurring what's behind costs too much ([Fx.blur] off: the
/// effects level, or phones and PCs without strong graphics by default)
/// it is a tinted pane with the same rim.
class LiquidGlass extends StatefulWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.radius = 24,
    this.tint,
    this.shadow = true,
    this.clear = 1,
  });

  final Widget child;
  final double radius;

  /// A trace of colour in the glass, such as the cover's.
  final Color? tint;

  /// A soft shadow under the pane, which lifts it off the page.
  final bool shadow;

  /// How much the pane is there at all, 0 to 1: a pane inside a pane (a
  /// selected item) is fainter.
  final double clear;

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

/// The shader, loaded once for all panes.
class _Program {
  static ui.FragmentProgram? program;
  static Future<void>? _loading;

  static void load(VoidCallback done) {
    if (program != null || !ui.ImageFilter.isShaderFilterSupported) return;
    _loading ??= () async {
      try {
        program = await ui.FragmentProgram.fromAsset(
          'shaders/liquid_glass.frag',
        );
      } catch (e) {
        debugPrint('liquid glass: $e');
      }
    }();
    _loading!.then((_) => done());
  }
}

class _LiquidGlassState extends State<LiquidGlass> {
  final _box = GlobalKey();

  /// Where the pane is on the screen, in physical pixels.
  Rect? _rect;
  ui.FragmentShader? _shader;

  static final _saturate = ui.ColorFilter.matrix(_saturation(1.45));

  static List<double> _saturation(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final i = 1 - s;
    return [
      i * r + s, i * g, i * b, 0, 0, //
      i * r, i * g + s, i * b, 0, 0, //
      i * r, i * g, i * b + s, 0, 0, //
      0, 0, 0, 1, 0,
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (SkinScope.fxOf(context).refraction) {
      _Program.load(() {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  /// Follows the pane on the screen: the shader needs to know where on
  /// what's behind it the pane is.
  void _measure(Duration _) {
    if (!mounted) return;
    final box = _box.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final at = box.localToGlobal(Offset.zero) * dpr;
    final rect = at & (box.size * dpr);
    if (rect != _rect) setState(() => _rect = rect);
  }

  ui.ImageFilter _filter(double dpr, {required bool refraction}) {
    final blur = ui.ImageFilter.blur(
      sigmaX: 12,
      sigmaY: 12,
      tileMode: TileMode.mirror,
    );
    final base = ui.ImageFilter.compose(outer: _saturate, inner: blur);
    final program = refraction ? _Program.program : null;
    final rect = _rect;
    if (program == null || rect == null) return base;
    final s = _shader ??= program.fragmentShader();
    s
      ..setFloat(2, rect.left)
      ..setFloat(3, rect.top)
      ..setFloat(4, rect.width)
      ..setFloat(5, rect.height)
      ..setFloat(6, widget.radius * dpr)
      ..setFloat(7, (widget.radius * 0.9).clamp(10, 26) * dpr)
      ..setFloat(8, 10 * dpr * widget.clear);
    // Bend the sharp picture first, then blur it: blurring first and
    // bending the (downsampled) blur showed its pixels as blocks.
    return ui.ImageFilter.compose(outer: base, inner: ui.ImageFilter.shader(s));
  }

  @override
  Widget build(BuildContext context) {
    final fx = SkinScope.fxOf(context);
    final blur = fx.blur;
    final shape = BorderRadius.circular(widget.radius);
    final tone = widget.tint ?? Colors.white;
    final k = widget.clear;
    // Milky or clear: only the see-through pane (the flat one has to hide
    // what's behind it).
    final f = blur ? fx.fill : 1.0;
    if (fx.refraction && _Program.program != null) {
      WidgetsBinding.instance.addPostFrameCallback(_measure);
    }
    Widget pane = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: blur
              ? [
                  Color.alphaBlend(
                    tone.withValues(alpha: 0.05 * k * f),
                    Colors.white.withValues(alpha: 0.075 * k * f),
                  ),
                  Color.alphaBlend(
                    tone.withValues(alpha: 0.04 * k * f),
                    Colors.white.withValues(alpha: 0.025 * k * f),
                  ),
                ]
              : k < 1
              // A pane on a pane (a selected tab): a lighter film.
              ? [
                  Colors.white.withValues(alpha: 0.13 * k),
                  Colors.white.withValues(alpha: 0.06 * k),
                ]
              : [
                  Color.alphaBlend(
                    tone.withValues(alpha: 0.07),
                    _flat(SegueColors.surfaceHigh, 0.96),
                  ),
                  Color.alphaBlend(
                    tone.withValues(alpha: 0.07),
                    _flat(SegueColors.surface, 0.97),
                  ),
                ],
        ),
      ),
      child: CustomPaint(
        foregroundPainter: _Rim(widget.radius, k),
        child: widget.child,
      ),
    );
    if (blur) {
      pane = BackdropFilter(
        filter: _filter(
          MediaQuery.devicePixelRatioOf(context),
          refraction: fx.refraction,
        ),
        child: pane,
      );
    }
    pane = ClipRRect(key: _box, borderRadius: shape, child: pane);
    if (!widget.shadow) return pane;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: const [
          // A wide soft shadow and a close one: the pane hovers.
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 30,
            offset: Offset(0, 12),
          ),
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: pane,
    );
  }
}

/// A flat pane's colour: the theme's surface, a touch lighter (in the
/// graphite theme exactly the grey it always was).
Color _flat(Color surface, double alpha) =>
    SegueColors.palette == ThemePalette.graphite
    ? (alpha > 0.965
          ? const Color.fromRGBO(24, 24, 28, 0.97)
          : const Color.fromRGBO(44, 44, 50, 0.96))
    : Color.alphaBlend(
        const Color(0x14FFFFFF),
        surface,
      ).withValues(alpha: alpha);

/// The rim and the sheen of [LiquidGlass].
class _Rim extends CustomPainter {
  _Rim(this.radius, this.clear);

  final double radius;
  final double clear;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = Radius.circular(radius);
    // A soft sheen where the light falls, upper left.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, r),
      Paint()
        ..shader = RadialGradient(
          center: Alignment.topLeft,
          radius: 1.2,
          colors: [
            Colors.white.withValues(alpha: 0.07 * clear),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    // The rim: bright only near the two corners where light enters and
    // leaves, almost gone along the sides.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.4), r),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, 0.22, 0.5, 0.78, 1],
          colors: [
            Colors.white.withValues(alpha: 0.42 * clear),
            Colors.white.withValues(alpha: 0.1 * clear),
            Colors.white.withValues(alpha: 0.03 * clear),
            Colors.white.withValues(alpha: 0.06 * clear),
            Colors.white.withValues(alpha: 0.2 * clear),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_Rim old) => old.radius != radius || old.clear != clear;
}

/// What this device draws, from the effects level and the glass options
/// (see [AppSettings.effectsLevel]).
@immutable
class Fx {
  const Fx({
    this.blur = true,
    this.refraction = true,
    this.lens = true,
    this.frost = 0.5,
    this.still = false,
  });

  factory Fx.of(AppSettings s) {
    final level = s.effectsLevel;
    final blur =
        level == EffectsLevel.max ||
        (level == EffectsLevel.balanced && !lightEffects);
    return Fx(
      blur: blur,
      refraction: blur && level == EffectsLevel.max && s.glassRefraction,
      lens: s.glassLens,
      frost: s.glassFrost,
      still: level == EffectsLevel.saver,
    );
  }

  /// Live blur of what's behind the glass (and soft glows).
  final bool blur;

  /// The light bends at the rim of the glass (a shader).
  final bool refraction;

  /// The chosen tab sits in a lens of its own.
  final bool lens;

  /// 0 clear … 1 milky glass.
  final double frost;

  /// Backgrounds stand still and the progress line doesn't wave.
  final bool still;

  /// How much of the pane's own colour there is, ×0.4 … ×1.6.
  double get fill => 0.4 + 1.2 * frost;

  @override
  bool operator ==(Object other) =>
      other is Fx &&
      other.blur == blur &&
      other.refraction == refraction &&
      other.lens == lens &&
      other.frost == frost &&
      other.still == still;

  @override
  int get hashCode => Object.hash(blur, refraction, lens, frost, still);
}

/// Which look the app is in, for everything drawn below it. Cards, chips
/// and buttons read it through [surface], so switching the look in the
/// settings redraws them all.
class SkinScope extends InheritedWidget {
  const SkinScope({
    super.key,
    required this.liquid,
    this.fx = const Fx(),
    required super.child,
  });

  final bool liquid;
  final Fx fx;

  static bool liquidOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SkinScope>()?.liquid ?? false;

  static Fx fxOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SkinScope>()?.fx ??
      Fx(blur: !lightEffects, refraction: !lightEffects);

  @override
  bool updateShouldNotify(SkinScope old) =>
      old.liquid != liquid || old.fx != fx;
}

/// The background of a card, chip or button on the page, given as it is
/// in Segue's own look. In Liquid Glass the same colour becomes a still
/// pane of glass: its colour deepening towards the light, a sheen and a
/// rim. There's no live blur under it, so a whole list of them costs
/// nothing more to scroll.
Decoration surface(
  BuildContext context, {
  Color? color,
  BorderRadiusGeometry? borderRadius,
  BoxShape shape = BoxShape.rectangle,
  BoxBorder? border,
  Gradient? gradient,
  List<BoxShadow>? boxShadow,
}) {
  if (!SkinScope.liquidOf(context)) {
    return BoxDecoration(
      color: color,
      borderRadius: borderRadius,
      shape: shape,
      border: border,
      gradient: gradient,
      boxShadow: boxShadow,
    );
  }
  final r = shape == BoxShape.circle
      ? double.infinity
      : (borderRadius?.resolve(TextDirection.ltr).topLeft.x ?? 0);
  final c = color ?? Colors.transparent;
  return GlassDecoration(
    color: c.withValues(
      alpha: (c.a * SkinScope.fxOf(context).fill).clamp(0.0, 1.0),
    ),
    radius: r,
    gradient: gradient,
  );
}

/// A still pane of Liquid Glass as a [Decoration]; see [surface].
class GlassDecoration extends Decoration {
  const GlassDecoration({required this.color, this.radius = 18, this.gradient});

  final Color color;
  final double radius;
  final Gradient? gradient;

  @override
  GlassDecoration? lerpFrom(Decoration? a, double t) => a is GlassDecoration
      ? GlassDecoration(
          color: Color.lerp(a.color, color, t)!,
          radius: radius,
          gradient: t < 0.5 ? a.gradient : gradient,
        )
      : null;

  @override
  GlassDecoration? lerpTo(Decoration? b, double t) => b is GlassDecoration
      ? GlassDecoration(
          color: Color.lerp(color, b.color, t)!,
          radius: b.radius,
          gradient: t < 0.5 ? gradient : b.gradient,
        )
      : null;

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      (Offset.zero & size).contains(position);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _GlassPainter(this);

  @override
  bool operator ==(Object other) =>
      other is GlassDecoration &&
      other.color == color &&
      other.radius == radius &&
      other.gradient == gradient;

  @override
  int get hashCode => Object.hash(color, radius, gradient);
}

class _GlassPainter extends BoxPainter {
  _GlassPainter(this.d);

  final GlassDecoration d;

  /// Baked panes, most recently used last. The engine keeps nothing
  /// between frames, so three gradients (one of them a stroked outline,
  /// cut into triangles on the CPU) for every card and chip on screen were
  /// redone each frame anything at all moved, however small: on Home that
  /// was most of a frame. A pane only changes with its size or colour, so
  /// it's drawn once into a picture and then just placed.
  static final _baked = <(int, int, double, Color, Gradient?), ui.Image>{};
  static const _keep = 96;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration config) {
    final size = config.size;
    if (size == null || size.isEmpty) return;
    final dpr = config.devicePixelRatio ?? 1;
    final w = (size.width * dpr).ceil();
    final h = (size.height * dpr).ceil();
    final rect = offset & size;
    // Very large panes (a sheet) are rare and would hold a lot of memory.
    if (w * h > 1400 * 1000) {
      _draw(canvas, rect);
      return;
    }
    final key = (w, h, d.radius, d.color, d.gradient);
    var image = _baked.remove(key);
    if (image == null) {
      final recorder = ui.PictureRecorder();
      final c = Canvas(recorder)..scale(w / size.width, h / size.height);
      _draw(c, Offset.zero & size);
      final picture = recorder.endRecording();
      image = picture.toImageSync(w, h);
      picture.dispose();
    }
    _baked[key] = image;
    while (_baked.length > _keep) {
      // Pictures already recorded keep their own reference.
      _baked.remove(_baked.keys.first)!.dispose();
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  void _draw(Canvas canvas, Rect rect) {
    final size = rect.size;
    final radius = Radius.circular(
      d.radius.isFinite ? d.radius : size.shortestSide / 2,
    );
    final rrect = RRect.fromRectAndRadius(rect, radius);
    final a = d.color.a;
    // Faint fills (the usual 6–8 % white) become clear glass a touch
    // lighter towards the light; strong ones (a selected chip in the
    // accent) keep their colour and gain the glass on top.
    final faint = a < 0.3;
    final top = faint
        ? Color.alphaBlend(
            d.color.withValues(alpha: a * 0.5),
            Colors.white.withValues(alpha: 0.085),
          )
        : d.color.withValues(alpha: (a * 1.08).clamp(0.0, 1.0));
    final bottom = faint
        ? Color.alphaBlend(
            d.color.withValues(alpha: a * 0.35),
            Colors.white.withValues(alpha: 0.025),
          )
        : d.color.withValues(alpha: a * 0.82);
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader =
            (d.gradient ??
                    LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [top, bottom],
                    ))
                .createShader(rect),
    );
    // Sheen where the light falls.
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.topLeft,
          radius: 1.1,
          colors: [
            Colors.white.withValues(alpha: 0.06),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    // The rim, bright at the corners where the light enters and leaves.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.4), radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: [0, 0.22, 0.5, 0.78, 1],
          colors: [
            Color(0x5CFFFFFF),
            Color(0x17FFFFFF),
            Color(0x08FFFFFF),
            Color(0x0DFFFFFF),
            Color(0x2BFFFFFF),
          ],
        ).createShader(rect),
    );
  }
}

/// Only the rim and sheen of glass, laid over a picture (a card that is
/// all artwork) in Liquid Glass; nothing in Segue's own look.
class GlassRim extends StatelessWidget {
  const GlassRim({super.key, required this.radius});

  final double radius;

  @override
  Widget build(BuildContext context) => SkinScope.liquidOf(context)
      ? IgnorePointer(child: CustomPaint(painter: _Rim(radius, 1)))
      : const SizedBox.shrink();
}
