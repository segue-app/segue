import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/lyrics/lyrics_service.dart';

import 'package:segue_core/track.dart';

import '../../core/player/player.dart';
import '../../core/settings/settings.dart';
import '../theme/artwork_colors.dart';
import '../theme/theme.dart';
import 'depth.dart';
import 'slow_ticker.dart';

import 'package:segue_core/l10n.dart';

import 'segue_loader.dart';
import '../../core/lyrics/lyrics.dart';

/// Karaoke lyrics in the style of Spotify / Apple Music / Riff:
/// the sung line fills with light word by word, the word being sung lifts
/// and glows, nearby lines are softly blurred by distance, and the list
/// glides to follow the song. Tap a line to jump there.
class LyricsView extends ConsumerWidget {
  const LyricsView({super.key, required this.track});

  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(lyricsProvider(track));
    final size = ref.watch(settingsProvider.select((s) => s.lyricsSize));
    // Translation loads on its own; lyrics never wait for it.
    final translation =
        ref.watch(settingsProvider.select((s) => s.lyricsTranslate))
        ? ref.watch(lyricsTranslationProvider(track)).value
        : null;
    // Its own layer: the word fill repaints every frame, the rest of the
    // player doesn't have to.
    return RepaintBoundary(
      child: DefaultTextStyle.merge(
        style: TextStyle(fontSize: size),
        child: lyrics.when(
          loading: () =>
              const Center(child: SegueLoader(size: 40, color: Colors.white70)),
          error: (_, _) => _Message('Не получилось загрузить текст'.tr),
          data: (l) => l == null || l.lines.isEmpty
              ? _Message('Текст для этого трека не найден'.tr)
              : _Lines(
                  lyrics: l,
                  translation: translation?.length == l.lines.length
                      ? translation
                      : null,
                ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      text,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.6),
        fontSize: 16,
      ),
    ),
  );
}

/// Size comes from settings via DefaultTextStyle (see [LyricsView]).
const _lineStyle = TextStyle(
  height: 1.22,
  fontWeight: FontWeight.w700,
  letterSpacing: -0.2,
  color: Colors.white,
);

/// Runs on by [dt] and closes a quarter of the gap to [told] every ~40 ms,
/// never going back. A seek (far off) is taken at once.
@visibleForTesting
Duration steadyClock(Duration shown, Duration dt, Duration told) {
  final next = shown + dt;
  final off = (told - next).inMicroseconds;
  if (off.abs() > 250000) return told;
  final k = 1 - math.exp(-dt.inMicroseconds / 150000);
  final us = (next.inMicroseconds + off * k).round();
  // The player a little behind what's shown (a seek lands just before
  // where it was asked): hold still until it catches up. The upper bound
  // below the lower one made clamp throw on every frame, and the lyrics
  // stood still until reopened.
  final hi = math.max(shown.inMicroseconds, told.inMicroseconds + 60000);
  return Duration(microseconds: us.clamp(shown.inMicroseconds, hi));
}

class _Lines extends ConsumerStatefulWidget {
  const _Lines({required this.lyrics, this.translation});

  final Lyrics lyrics;

  /// One translated string per line, when translation is on and ready.
  final List<String>? translation;

  @override
  ConsumerState<_Lines> createState() => _LinesState();
}

class _LinesState extends ConsumerState<_Lines> with TickerProviderStateMixin {
  final _scroll = ScrollController();
  late List<GlobalKey> _keys = _makeKeys();

  /// Position drawn this frame. The light moving over a word is the one
  /// thing here that has to keep step with the display (a 30 fps clock made
  /// it step), so this ticks on every refresh, but only while music plays.
  final _smooth = ValueNotifier(Duration.zero);
  late final Ticker _ticker;
  Duration _basePos = Duration.zero;
  final _sinceBase = Stopwatch();
  bool _playing = false;

  /// The song's time as drawn. The player's reports arrive late and
  /// uneven; jumping to each one made the light twitch back and forth.
  /// This runs on by the frame and eases towards what was told.
  Duration _shown = Duration.zero;
  Duration _lastTick = Duration.zero;

  /// Scrolling that follows the song: a spring that keeps its speed when
  /// the next line comes before it has settled (an ease restarted from
  /// standstill at every line).
  late final Ticker _scroller;
  double? _scrollTarget;
  double _scrollVelocity = 0;
  Duration _lastScroll = Duration.zero;

  int _index = -2;
  DateTime _manualUntil = DateTime(0);

  /// User's lyrics shift from settings (+ later, − earlier).
  int _offsetMs = 0;

  List<GlobalKey> _makeKeys() =>
      List.generate(widget.lyrics.lines.length, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
    _basePos = ref.read(positionProvider).value ?? Duration.zero;
    _shown = _basePos;
    _sinceBase.start();
    _ticker = createTicker(_tick);
    _scroller = createTicker(_stepScroll);
  }

  void _tick(Duration elapsed) {
    // A restarted ticker counts from zero again.
    final dt = elapsed >= _lastTick ? elapsed - _lastTick : Duration.zero;
    _lastTick = elapsed;
    final told = _playing ? _basePos + _sinceBase.elapsed : _basePos;
    _shown = _playing ? steadyClock(_shown, dt, told) : told;
    // Reading lags behind hearing: light a word a touch early.
    final shown =
        _shown + Duration(milliseconds: 150 + _offsetMs) - widget.lyrics.shift;
    final i = widget.lyrics.lineAt(shown);
    final moved = i != _index;
    // Redraw only while something on the sung line moves: between words,
    // after the last one has settled, or in a pause, the picture stays
    // the same and the window needn't be drawn again every frame.
    if (moved || !_playing || _moving(i, shown)) _smooth.value = shown;
    if (moved) {
      setState(() => _index = i);
      _follow(i);
    }
  }

  /// Whether the line [i] looks different from one frame to the next at
  /// [t]: a word lit, lifted or settling, or the line just begun.
  bool _moving(int i, Duration t) {
    if (i < 0) return false;
    final lyrics = widget.lyrics;
    if (t - lyrics.lines[i].time < const Duration(milliseconds: 500)) {
      return true;
    }
    for (final w in lyrics.wordsOf(i)) {
      if (t >= w.start - const Duration(milliseconds: 300) &&
          t <= w.end + const Duration(milliseconds: 900)) {
        return true;
      }
    }
    return false;
  }

  /// One step of the follow spring (critically damped, exact at any frame
  /// rate, so a slow frame can't throw it).
  void _stepScroll(Duration elapsed) {
    final target = _scrollTarget;
    if (target == null || !_scroll.hasClients) {
      _scroller.stop();
      return;
    }
    final dt = ((elapsed - _lastScroll).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastScroll = elapsed;
    const w = 9.0; // settles in about half a second
    final pos = _scroll.position;
    final x0 = pos.pixels - target;
    final v0 = _scrollVelocity;
    final e = math.exp(-w * dt);
    final c = v0 + w * x0;
    final x = (x0 + c * dt) * e;
    _scrollVelocity = (v0 - w * c * dt) * e;
    final to = (target + x).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    _scroll.jumpTo(to);
    if (x.abs() < 0.5 && _scrollVelocity.abs() < 4) {
      _scroll.jumpTo(target.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      _scrollTarget = null;
      _scrollVelocity = 0;
      _scroller.stop();
    }
  }

  @override
  void didUpdateWidget(_Lines old) {
    super.didUpdateWidget(old);
    if (old.lyrics != widget.lyrics) {
      _keys = _makeKeys();
      _index = -2;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroller.dispose();
    _scroll.dispose();
    _smooth.dispose();
    super.dispose();
  }

  void _follow(int index) {
    if (index < 0 || DateTime.now().isBefore(_manualUntil)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ro = _keys[index].currentContext?.findRenderObject();
      if (ro == null || !mounted || !_scroll.hasClients) return;
      final viewport = RenderAbstractViewport.maybeOf(ro);
      if (viewport == null) return;
      _scrollTarget = viewport.getOffsetToReveal(ro, 0.35).offset;
      if (!_scroller.isActive) {
        _lastScroll = Duration.zero;
        _scroller.start();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Re-anchor the interpolation whenever the player reports.
    ref.listen(positionProvider, (_, next) {
      final p = next.value;
      if (p == null) return;
      _basePos = p;
      _sinceBase
        ..reset()
        ..start();
      // Paused (the clock is off): a seek still moves the highlight.
      if (!_playing) _shown = p;
      if (!_ticker.isActive) _tick(Duration.zero);
    });
    _playing = ref.watch(playingProvider).value ?? false;
    // Words only move while the music does.
    if (_playing && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!_playing && _ticker.isActive) {
      _ticker.stop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tick(Duration.zero);
      });
    }
    final settings = ref.watch(settingsProvider);
    _offsetMs = settings.lyricsOffsetMs;

    final lyrics = widget.lyrics;
    final tint = Color.lerp(
      ref.watch(currentColorsProvider).accent,
      Colors.white,
      0.8,
    )!;

    return NotificationListener<UserScrollNotification>(
      onNotification: (_) {
        // A finger on the lyrics: the spring lets go at once.
        _manualUntil = DateTime.now().add(const Duration(seconds: 3));
        _scrollTarget = null;
        _scrollVelocity = 0;
        _scroller.stop();
        return false;
      },
      child: ShaderMask(
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0, 0.14, 0.82, 1],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          // All lines are built (a song is ~100 lines), so any line can be
          // scrolled to.
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(vertical: 140),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, line) in lyrics.lines.indexed)
                  KeyedSubtree(
                    key: _keys[i],
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: lyrics.synced
                          ? () => ref.read(playerProvider).seek(line.time)
                          : null,
                      child: _Line(
                        lyrics: lyrics,
                        index: i,
                        current: _index,
                        position: _smooth,
                        settings: settings,
                        tint: tint,
                        translation: widget.translation?[i],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.lyrics,
    required this.index,
    required this.current,
    required this.position,
    required this.settings,
    required this.tint,
    this.translation,
  });

  final Lyrics lyrics;
  final int index;
  final int current;
  final ValueListenable<Duration> position;
  final AppSettings settings;
  final String? translation;

  /// Colour of lines not being sung: the cover's, nearly white.
  final Color tint;

  /// The line with its translation in small type underneath.
  Widget _withTranslation(BuildContext context, Widget line, bool center) {
    final t = translation;
    if (t == null || t.isEmpty || t == lyrics.lines[index].text) return line;
    return Column(
      crossAxisAlignment: center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        line,
        const SizedBox(height: 4),
        Text(
          t,
          textAlign: center ? TextAlign.center : TextAlign.start,
          style: TextStyle(
            fontSize: _size(context) * 0.56,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: Colors.white.withValues(alpha: 0.72),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = lyrics.lines[index].text;
    final center = settings.lyricsAlign == LyricsAlign.center;
    final align = center ? TextAlign.center : TextAlign.start;
    if (!lyrics.synced) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: _withTranslation(
          context,
          Text(
            text,
            textAlign: align,
            style: _lineStyle.copyWith(
              fontSize: _size(context) * 0.8,
              color: Colors.white70,
            ),
          ),
          center,
        ),
      );
    }

    final isCurrent = index == current;
    final past = index < current;
    // Lines fade with their distance from the one being sung, the same
    // above and below; every line stays sharp, so the song reads as one
    // piece (blurring only the nearest lines tore it in two).
    final far = current < 0 ? 3 : (index - current).abs();
    final shade = (_Word.dimAlpha - 0.055 * far).clamp(0.16, _Word.dimAlpha);
    final opacity = isCurrent ? 1.0 : shade;
    // Brightness of sung and unsung words. Every line is drawn the same
    // way and only these two numbers glide, so a line becoming the current
    // one (or leaving it) changes smoothly: it used to swap plain text for
    // the lit words and jump.
    final (lit, dim) = isCurrent ? (1.0, shade) : (shade, shade);

    final Widget dimmed = text.isEmpty
        ? AnimatedOpacity(
            opacity: opacity,
            duration: const Duration(milliseconds: 450),
            child: _Dots(active: isCurrent, center: center),
          )
        : _withTranslation(
            context,
            TweenAnimationBuilder<Offset>(
              tween: Tween(end: Offset(lit, dim)),
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) {
                Widget sung(Duration? pos) => _SungLine(
                  words: lyrics.wordsOf(index),
                  lineStart: lyrics.lines[index].time,
                  position: pos,
                  done: past,
                  lit: v.dx,
                  dim: v.dy,
                  tint: tint,
                  settings: settings,
                );
                return isCurrent
                    // Its own layer: it repaints every frame, the rest of
                    // the song doesn't have to.
                    ? RepaintBoundary(
                        child: ValueListenableBuilder<Duration>(
                          valueListenable: position,
                          builder: (_, pos, _) => sung(pos),
                        ),
                      )
                    : sung(null);
              },
            ),
            center,
          );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: _Wheel(
        // 3D: lines above and below the current one curve away, like
        // the surface of a turning drum.
        angle: settings.depth3d && current >= 0
            ? (index - current).clamp(-6, 6) * -0.045
            : 0,
        // Pivot on the line's centre: pivoting on the left edge shears
        // the text into a fake italic.
        alignment: Alignment.center,
        child: AnimatedScale(
          scale: isCurrent ? 1.0 : 0.93,
          alignment: center ? Alignment.center : Alignment.centerLeft,
          duration: const Duration(milliseconds: 650),
          curve: SegueMotion.spring,
          child: SizedBox(width: double.infinity, child: dimmed),
        ),
      ),
    );
  }
}

class _Wheel extends StatelessWidget {
  const _Wheel({
    required this.angle,
    required this.alignment,
    required this.child,
  });

  final double angle;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: angle),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (context, a, child) => a.abs() < 0.001
          ? child!
          : Transform(
              alignment: alignment,
              transform: perspective(x: a, depth: 0.0016),
              child: child,
            ),
      child: child,
    );
  }
}

/// The line being sung, lit according to the chosen style.
class _SungLine extends StatelessWidget {
  const _SungLine({
    required this.words,
    required this.lineStart,
    required this.position,
    required this.done,
    required this.lit,
    required this.dim,
    required this.tint,
    required this.settings,
  });

  final List<LyricWord> words;
  final Duration lineStart;

  /// Where the song is, for the line being sung; null for the others,
  /// which are all sung ([done]) or all ahead.
  final Duration? position;
  final bool done;
  final double lit;
  final double dim;
  final Color tint;
  final AppSettings settings;

  /// A word held this long, of 3 letters or more and not rushed through
  /// them, lights letter by letter: each rises as the light reaches it and
  /// settles again behind it. A quicker word bobs as a whole, less the
  /// quicker it is (short words at full height only trembled).
  static const _held = 750;

  static bool _isHeld(LyricWord w) {
    final time = (w.end - w.start).inMilliseconds;
    final letters = w.text.trim().characters.length;
    return time >= _held && letters >= 3 && time >= letters * 90;
  }

  /// How far a quick word is up at [pos], 0 to 1.
  static double _bob(LyricWord w, Duration pos) {
    final time = (w.end - w.start).inMilliseconds;
    final since = (pos - w.start).inMilliseconds.toDouble();
    if (time <= 0 || since <= 0 || since >= time) return 0;
    return math.sin(since / time * math.pi) * math.min(time / 260, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final size = _size(context);
    final pos = position;
    // "Line" style: everything lights together, fading in over 300 ms.
    final lineProgress = pos == null
        ? (done ? 1.0 : 0.0)
        : ((pos - lineStart).inMilliseconds / 300).clamp(0.0, 1.0);
    final style = settings.lyricsStyle;
    final lift =
        settings.lyricsLift &&
        style != LyricsStyle.line &&
        style != LyricsStyle.rise;
    // Letters move one by one: in a held word, or in every word for "wave".
    bool letters(LyricWord w) =>
        pos != null &&
        w.end > w.start &&
        (style == LyricsStyle.wave || (lift && _isHeld(w)));
    return Wrap(
      spacing: size * 0.26,
      alignment: settings.lyricsAlign == LyricsAlign.center
          ? WrapAlignment.center
          : WrapAlignment.start,
      children: [
        for (final w in words)
          _Word(
            text: w.text,
            progress: settings.lyricsStyle == LyricsStyle.line
                ? lineProgress
                : pos == null
                ? (done ? 1.0 : 0.0)
                : w.progressAt(pos),
            up: lift && pos != null && !letters(w) ? _bob(w, pos) : 0,
            held: letters(w)
                ? (
                    since: (pos! - w.start).inMilliseconds.toDouble(),
                    time: (w.end - w.start).inMilliseconds.toDouble(),
                  )
                : null,
            current: pos != null,
            lit: lit,
            dim: dim,
            tint: tint,
            settings: settings,
          ),
      ],
    );
  }
}

/// Where the letters of a word stand, measured once.
class _Layout {
  _Layout(this.width, this.height, this.letters);
  final double width;
  final double height;

  /// Each letter with its left edge and its centre.
  final List<(String, double, double)> letters;
}

class _Word extends StatelessWidget {
  const _Word({
    required this.text,
    required this.progress,
    required this.up,
    required this.held,
    required this.current,
    required this.lit,
    required this.dim,
    required this.tint,
    required this.settings,
  });

  final String text;
  final double progress;

  /// How far a quick word is lifted while sung, 0 to 1.
  final double up;

  /// A held word's time: ms since it began and how long it lasts.
  final ({double since, double time})? held;

  /// On the line being sung (only there do "focus" and "rise" hold words
  /// back).
  final bool current;

  /// Alpha of its unsung part, and how far its sung part is from that
  /// towards white (1 on the line being sung).
  final double lit;
  final double dim;

  /// Colour of the unsung words: the cover's, nearly white.
  final Color tint;
  final AppSettings settings;

  /// Word layouts, measured once: the sung line rebuilds every frame.
  static final _layouts = <(String, TextStyle, TextScaler), _Layout>{};

  static _Layout _layout(String text, TextStyle style, TextScaler scaler) {
    final key = (text, style, scaler);
    final known = _layouts[key];
    if (known != null) return known;
    if (_layouts.length > 400) _layouts.clear();
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final letters = <(String, double, double)>[];
    var at = 0;
    for (final c in text.characters) {
      final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: at, extentOffset: at + c.length),
      );
      at += c.length;
      if (boxes.isEmpty) continue;
      final b = boxes.first;
      letters.add((c, b.left, (b.left + b.right) / 2));
    }
    final l = _Layout(painter.width, painter.height, letters);
    painter.dispose();
    return _layouts[key] = l;
  }

  static double _smooth(double x) {
    final t = x.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static const dimAlpha = 0.43;

  @override
  Widget build(BuildContext context) {
    final style = settings.lyricsStyle;
    final singing = progress > 0 && progress < 1;
    final size = _size(context);
    final dimC = tint.withValues(alpha: dim);
    final litC = Color.lerp(
      dimC,
      Colors.white,
      dim >= 1 ? 1 : ((lit - dim) / (1 - dim)).clamp(0.0, 1.0),
    )!;
    final base = DefaultTextStyle.of(context).style.merge(_lineStyle);
    final layout = _layout(text, base, MediaQuery.textScalerOf(context));
    final width = math.max(layout.width, 1.0);

    // Text whose left edge stands [x] into the word: bright where sung,
    // dim after, with a soft edge about a letter wide. Laid out once in
    // two flat colours; while the light crosses it only a mask over the
    // bright copy moves. A gradient in the text's own style made a new
    // style every frame, and the word (each letter, in a held one) was
    // shaped again 60 times a second. The mask's gradient runs sideways
    // and holds its ends, so tails of у, д, р below the box follow it.
    Widget paint(String s, double x) {
      final flat = _lineStyle.copyWith(color: progress >= 1 ? litC : dimC);
      if (progress <= 0 || progress >= 1) return Text(s, style: flat);
      if (style != LyricsStyle.sweep && style != LyricsStyle.wave) {
        // pop / line: the whole word fades from dim to lit.
        final t = style == LyricsStyle.pop
            ? (progress * 3).clamp(0.0, 1.0)
            : progress;
        return Text(
          s,
          style: _lineStyle.copyWith(color: Color.lerp(dimC, litC, t)),
        );
      }
      final soft = (width * 0.1).clamp(size * 0.1, size * 0.45);
      final at = progress * (width + 2 * soft) - soft;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Text(s, style: _lineStyle.copyWith(color: dimC)),
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (_) => LinearGradient(
              colors: const [
                Colors.white,
                Colors.white,
                Colors.transparent,
                Colors.transparent,
              ],
              stops: [
                0,
                ((at - soft) / width).clamp(0.0, 1.0),
                ((at + soft) / width).clamp(0.0, 1.0),
                1,
              ],
            ).createShader(Rect.fromLTWH(-x, 0, width, 1)),
            child: Text(s, style: _lineStyle.copyWith(color: litC)),
          ),
        ],
      );
    }

    final h = held;
    if (h != null) {
      // Letter by letter, each where the word's own layout put it, so the
      // spacing between them stays the font's.
      return SizedBox(
        width: layout.width,
        height: layout.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final (c, left, centre) in layout.letters)
              Positioned(
                left: left,
                top: 0,
                child: Builder(
                  builder: (_) {
                    // When the light reaches this letter.
                    final t = centre / width * h.time;
                    final rise = _smooth(
                      (h.since - math.max(t - 180, 0)) / 260,
                    );
                    final u = rise * (1 - _smooth((h.since - t - 120) / 580));
                    return Transform.translate(
                      offset: Offset(0, -size * 0.12 * u),
                      child: Transform.scale(
                        scale: 1 + 0.03 * u,
                        child: paint(c, left),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      );
    }

    // Focus: out of focus until sung, sharp within the first third of it.
    if (style == LyricsStyle.focus && current) {
      final sharp = _smooth(progress * 3);
      final blur = size * 0.09 * (1 - sharp);
      final word = paint(text, 0);
      return Transform.scale(
        scale: 0.97 + 0.03 * sharp,
        child: blur < 0.2
            ? word
            : ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: word,
              ),
      );
    }

    // Rise: waits lower and faint, springs up into place as it's sung.
    if (style == LyricsStyle.rise && current) {
      final t = (progress * 2.5).clamp(0.0, 1.0);
      final k = Curves.easeOutBack.transform(t);
      return Opacity(
        opacity: 0.35 + 0.65 * t,
        child: Transform.translate(
          offset: Offset(0, size * 0.28 * (1 - k)),
          child: paint(text, 0),
        ),
      );
    }

    // Pop style: a quick scale bump when the word starts.
    final pop = style == LyricsStyle.pop && singing
        ? 1 + 0.08 * math.sin((progress * 3).clamp(0.0, 1.0) * math.pi)
        : 1.0;
    return Transform.translate(
      offset: Offset(0, -size * 0.1 * up),
      child: Transform.scale(
        scale: pop * (1 + 0.018 * up),
        child: paint(text, 0),
      ),
    );
  }
}

/// Instrumental gap: three dots that breathe while it's the current "line".
class _Dots extends StatefulWidget {
  const _Dots({required this.active, this.center = false});

  final bool active;
  final bool center;

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SlowTickerProviderStateMixin {
  // Breathes only while it's the current "line": every instrumental gap
  // of the song animated all the time before.
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat();
  }

  @override
  void didUpdateWidget(_Dots old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.active && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _size(context) * 1.2,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Row(
          mainAxisAlignment: widget.center
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 12,
                height: 12,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(
                    alpha: widget.active
                        ? 0.35 +
                              0.65 *
                                  (0.5 +
                                      0.5 *
                                          math.sin(
                                            (_c.value - i * 0.18) * 2 * math.pi,
                                          ))
                        : 0.35,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

double _size(BuildContext context) =>
    DefaultTextStyle.of(context).style.fontSize ?? 28;

/// A sample line sung on a loop with the given settings (settings screen).
class LyricsPreview extends StatefulWidget {
  const LyricsPreview({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<LyricsPreview> createState() => _LyricsPreviewState();
}

class _LyricsPreviewState extends State<LyricsPreview>
    with SlowTickerProviderStateMixin {
  static final _lyrics = Lyrics.parseLrc(
    '[00:00.00]Я слышу эту песню\n[00:03.20]И она звучит везде\n[00:06.40]Ещё один круг'
        .tr,
  );
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 6400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: TextStyle(fontSize: widget.settings.lyricsSize * 0.8),
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final pos = Duration(milliseconds: (_c.value * 6400).round());
          final current = _lyrics.lineAt(pos);
          final notifier = ValueNotifier(pos);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 2; i++)
                _Line(
                  lyrics: _lyrics,
                  index: i,
                  current: current,
                  position: notifier,
                  settings: widget.settings,
                  tint: const Color(0xFFEDEDF2),
                ),
            ],
          );
        },
      ),
    );
  }
}
