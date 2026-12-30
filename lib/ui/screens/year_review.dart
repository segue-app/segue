import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:segue_core/l10n.dart';
import 'package:segue_core/track.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/library/library.dart';
import '../../core/player/player.dart';
import '../theme/artwork_colors.dart';
import '../theme/theme.dart';
import '../widgets/artwork.dart';
import '../widgets/living_backdrop.dart';
import '../widgets/motion.dart';
import '../widgets/slow_ticker.dart';
import 'stats_screen.dart';
import 'year_review_decor.dart';
import 'year_review_music.dart';

/// "Итоги года" as a story: full-screen slides that play one after the
/// other, each with its own motion: the year rolls in, the minutes count
/// up, the top artist's cover comes into focus, the top song spins on a
/// record. Behind them the cover colours drift and Segue's three ribbons
/// flow. Tap right / left to move, hold to pause, swipe down to close.
class YearReview extends ConsumerStatefulWidget {
  const YearReview({super.key, required this.range});

  final StatsRange range;

  static Route<void> route(StatsRange range) => PageRouteBuilder(
    opaque: true,
    transitionDuration: SegueMotion.slow,
    reverseTransitionDuration: SegueMotion.medium,
    pageBuilder: (_, _, _) => YearReview(range: range),
    transitionsBuilder: (_, a, _, child) {
      final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: c,
        child: ScaleTransition(
          scale: Tween(begin: 1.06, end: 1.0).animate(c),
          child: child,
        ),
      );
    },
  );

  @override
  ConsumerState<YearReview> createState() => _YearReviewState();
}

/// How long a slide stays before the next one.
const _slideTime = Duration(milliseconds: 6500);

// The endless motion (patterns, ribbons, the record, the progress bar)
// ticks at the app's 30 fps decorative beat: at 120 Hz it redrew the whole
// screen four times as often for no visible gain. Entrances and the wave
// between slides are short and run at the full rate, to stay smooth.
class _YearReviewState extends ConsumerState<YearReview>
    with SlowTickerProviderStateMixin {
  final _fullRate = _FullRate();

  late final _progress = AnimationController(vsync: this, duration: _slideTime)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && _index < _slideCount - 1) {
        _wipeFrom = const Offset(1, 0.5);
        _go(1);
      }
    });

  /// Each slide's entrance, 0 → 1: the slides time their motion on it.
  late final _enter = AnimationController(
    vsync: _fullRate,
    duration: const Duration(milliseconds: 1600),
  );

  /// The ribbons and the record keep moving the whole time.
  late final _flow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  /// The colour wave between slides.
  late final _wipe = AnimationController(
    vsync: _fullRate,
    duration: const Duration(milliseconds: 900),
  );
  Offset _wipeFrom = const Offset(0.8, 0.5);

  int _index = 0;
  double _pull = 0;

  /// A finger resting on the story: everything stands still, like
  /// Instagram. [_downAt] tells a quick tap (flip the slide) from a hold.
  bool _holding = false;
  bool _barsHidden = false;
  DateTime? _downAt;

  void _hold() {
    if (_holding) return;
    _downAt = DateTime.now();
    _holding = true;
    _progress.stop();
    _enter.stop();
    _flow.stop();
    _music.hold(true);
    // The bars hide only once it's clearly a hold, not on every tap.
    Future<void>.delayed(const Duration(milliseconds: 220), () {
      if (mounted && _holding) setState(() => _barsHidden = true);
    });
  }

  /// Lets go; true if it was a quick tap rather than a hold.
  bool _release() {
    if (!_holding) return true;
    _holding = false;
    final quick =
        DateTime.now().difference(_downAt ?? DateTime.now()) <
        const Duration(milliseconds: 220);
    _music.hold(false);
    if (!_enter.isCompleted) _enter.forward();
    _flow.repeat();
    if (_index < _slideCount - 1) _progress.forward();
    setState(() => _barsHidden = false);
    return quick;
  }

  /// Each slide's song: a track, null for quiet, [_keep] to let the one
  /// before go on.
  List<Object?> _songs = const [];
  late final _music = StoryMusic(ref.read(playerProvider).analysisUri);

  final _summary = GlobalKey();

  int get _year =>
      DateTime.now().year - (widget.range == StatsRange.lastYear ? 1 : 0);

  @override
  void initState() {
    super.initState();
    // The story has its own music: what was playing stops for it.
    if (ref.read(playingProvider).value ?? false) {
      unawaited(ref.read(playerProvider).pause());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  void _playSong() {
    if (_index >= _songs.length) return;
    // Ready the songs of this slide and the next ones (only a couple).
    unawaited(_music.prepareAhead(_songs.skip(_index).whereType<Track>()));
    final song = _songs[_index];
    if (identical(song, _keep)) return;
    unawaited(_music.play(song as Track?));
  }

  /// The year in review is the one place that always moves: the owner's
  /// call, so "less motion" (Segue's or the system's) doesn't freeze it.
  bool get _still => false;

  void _start() {
    if (!mounted) return;
    if (_still) {
      _enter.value = 1;
    } else {
      _enter.forward(from: 0);
      if (!_flow.isAnimating) _flow.repeat();
    }
    _progress.forward(from: 0);
    _playSong();
  }

  void _go(int by) {
    final count = _slideCount;
    final next = _index + by;
    if (next < 0) {
      _progress.forward(from: 0);
      return;
    }
    if (next >= count) {
      // The last one waits: the summary card is there to look at.
      _progress.value = 1;
      return;
    }
    Haptics.selection();
    setState(() => _index = next);
    if (!_still) _wipe.forward(from: 0);
    _start();
    // No timer on the summary: its bar just stands full.
    if (next == count - 1) {
      _progress.stop();
      _progress.value = 1;
    }
  }

  int _slideCount = 9;

  @override
  void dispose() {
    // Closing ends the music: nothing goes on playing after the story.
    unawaited(_music.dispose());
    _progress.dispose();
    _enter.dispose();
    _flow.dispose();
    _wipe.dispose();
    super.dispose();
  }

  Future<void> _share() async {
    final ro = _summary.currentContext?.findRenderObject();
    if (ro is! RenderRepaintBoundary) return;
    final image = await ro.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/stories/Segue $_year.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data.buffer.asUint8List());
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path, mimeType: 'image/png')]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(statsProvider(statsSpan(widget.range)));
    final artist = s.topArtists.firstOrNull;
    final track = s.topTracks.firstOrNull;
    final artistColors = artist?.cover.artworkUrl == null
        ? null
        : ref.watch(colorsForUrlProvider(artist!.cover.artworkUrl!)).value;
    final trackColors = track?.track.artworkUrl == null
        ? null
        : ref.watch(colorsForUrlProvider(track!.track.artworkUrl!)).value;

    // A different song on each slide: #1's favourite, then the next
    // artist's, the song of the year, then the next song in the top.
    final used = <String>{
      if (artist != null) artist.cover.key,
      if (track != null) track.track.key,
    };
    Track? fresh(Iterable<Track> from) {
      for (final t in from) {
        if (used.add(t.key)) return t;
      }
      return null;
    }

    final artistsSong = fresh([for (final a in s.topArtists.skip(1)) a.cover]);
    final tracksSong = fresh([for (final e in s.topTracks.skip(1)) e.track]);
    final slides =
        <
          ({
            List<Color> palette,
            Widget Function() build,
            Object? song,
            StoryMotif motif,
            String? ticker,
          })
        >[
          (
            palette: _brand,
            build: () => _Intro(year: _year, t: _enter),
            song: null,
            motif: StoryMotif.rings,
            ticker: '$_year',
          ),
          (
            palette: const [
              Color(0xFFC98A6E),
              Color(0xFFA9637A),
              Color(0xFFD2B07E),
              Color(0xFF3E2633),
            ],
            build: () => _Minutes(minutes: s.minutes, t: _enter),
            song: null,
            motif: StoryMotif.bubbles,
            ticker: null,
          ),
          (
            palette: const [
              Color(0xFF5E9E92),
              Color(0xFF557FA3),
              Color(0xFF7C70AE),
              Color(0xFF1C3634),
            ],
            build: () => _Counts(stats: s, t: _enter),
            song: null,
            motif: StoryMotif.confetti,
            ticker: null,
          ),
          (
            palette: const [
              Color(0xFF6E84BE),
              Color(0xFF8475B2),
              Color(0xFFB98098),
              Color(0xFF1C2544),
            ],
            build: () => _Hours(stats: s, t: _enter),
            song: null,
            motif: StoryMotif.orbit,
            ticker: null,
          ),
          if (artist != null)
            (
              palette: artistColors?.palette ?? _brand,
              build: () => _TopArtist(entry: artist, t: _enter, flow: _flow),
              song: artist.cover,
              motif: StoryMotif.rays,
              ticker: artist.artist.toUpperCase(),
            ),
          if (s.topArtists.length > 1)
            (
              palette: artistColors?.palette.reversed.toList() ?? _brand,
              build: () => _TopFive(
                title: 'Твои исполнители'.tr,
                rows: [
                  for (final a in s.topArtists.take(5))
                    (
                      cover: a.cover.artworkUrl,
                      title: a.artist,
                      sub: null,
                      n: a.plays,
                    ),
                ],
                round: true,
                t: _enter,
              ),
              song: artistsSong ?? _keep,
              motif: StoryMotif.stripes,
              ticker: null,
            ),
          if (track != null)
            (
              palette: trackColors?.palette ?? _brand,
              build: () => _TopTrack(entry: track, t: _enter, spin: _flow),
              song: track.track,
              motif: StoryMotif.eq,
              ticker: track.track.displayTitle,
            ),
          if (s.topTracks.length > 1)
            (
              palette: trackColors?.palette.reversed.toList() ?? _brand,
              build: () => _TopFive(
                title: 'Твои треки'.tr,
                rows: [
                  for (final e in s.topTracks.take(5))
                    (
                      cover: e.track.artworkUrl,
                      title: e.track.displayTitle,
                      sub: e.track.artist,
                      n: e.plays,
                    ),
                ],
                round: false,
                t: _enter,
              ),
              song: tracksSong ?? _keep,
              motif: StoryMotif.stripes,
              ticker: null,
            ),
          (
            palette: _brand,
            build: () => _Summary(
              year: _year,
              stats: s,
              t: _enter,
              card: _summary,
              shine: _flow,
              onShare: Platform.isAndroid || Platform.isIOS || Platform.isMacOS
                  ? _share
                  : null,
              onPlay: s.topTracks.isEmpty
                  ? null
                  : () {
                      ref
                          .read(playerProvider)
                          .tapTrack(
                            [for (final e in s.topTracks) e.track],
                            0,
                            context: 'stats',
                          );
                      Navigator.of(context).maybePop();
                    },
            ),
            song: _keep,
            motif: StoryMotif.burst,
            ticker: 'SEGUE $_year',
          ),
        ];
    _slideCount = slides.length;
    _songs = [for (final x in slides) x.song];
    if (_index >= slides.length) _index = slides.length - 1;
    final slide = slides[_index];
    final still = _still;

    final story = Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: LivingBackdrop(
            palette: [for (final c in slide.palette) tameColor(c, 0.45)],
            base: Color.lerp(slide.palette.last, Colors.black, 0.8)!,
            playing: !still && !_holding,
            speed: still ? 0 : 1.1,
            intensity: 0.85,
          ),
        ),
        // A soft veil so white type reads over any colour.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x66000000), Color(0x22000000), Color(0x99000000)],
            ),
          ),
        ),
        RepaintBoundary(
          child: CustomPaint(painter: _Ribbons(_flow, still: still)),
        ),
        RepaintBoundary(
          child: CustomPaint(
            key: ValueKey('decor$_index'),
            painter: StoryDecor(
              motif: slide.motif,
              flow: _flow,
              enter: _enter,
              colors: slide.palette,
              ticker: slide.ticker,
              value: _peakHour(s) / 24,
              still: still,
            ),
          ),
        ),
        IgnorePointer(
          child: CustomPaint(
            painter: StoryWipe(
              _wipe,
              color: Color.lerp(slide.palette.first, Colors.black, 0.15)!,
              origin: _wipeFrom,
            ),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              AnimatedOpacity(
                opacity: _barsHidden ? 0 : 1,
                duration: SegueMotion.fast,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 4, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: _Bars(
                          count: slides.length,
                          index: _index,
                          progress: _progress,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Закрыть'.tr,
                        color: Colors.white,
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: SegueMotion.medium,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.92, end: 1.0).animate(
                        CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                      ),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(_index),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(26, 8, 26, 26),
                      child: slide.build(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _hold(),
        onTapCancel: _release,
        onTapUp: (d) {
          if (!_release()) return;
          final size = context.size ?? const Size(1, 1);
          _wipeFrom = Offset(
            d.localPosition.dx / size.width,
            d.localPosition.dy / size.height,
          );
          _go(d.localPosition.dx < size.width / 3 ? -1 : 1);
        },
        onVerticalDragUpdate: (d) =>
            setState(() => _pull = math.max(0, _pull + d.delta.dy)),
        onVerticalDragEnd: (d) {
          if (_pull > 140 || (d.primaryVelocity ?? 0) > 800) {
            Navigator.of(context).maybePop();
          } else {
            setState(() => _pull = 0);
          }
        },
        child: Center(
          // A story is tall: on a wide window it stands in the middle.
          child: AspectRatio(
            aspectRatio: MediaQuery.sizeOf(context).aspectRatio < 0.7
                ? MediaQuery.sizeOf(context).aspectRatio
                : 9 / 16,
            child: AnimatedContainer(
              duration: _pull == 0 ? SegueMotion.medium : Duration.zero,
              curve: SegueMotion.spring,
              transform: Matrix4.translationValues(0, _pull, 0)
                ..scaleByDouble(1 - _pull / 3000, 1 - _pull / 3000, 1, 1),
              transformAlignment: Alignment.center,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_pull > 0 ? 28 : 0),
                child: story,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

int _peakHour(ListeningStats s) {
  var peak = 0;
  for (var i = 1; i < 24; i++) {
    if (s.byHour[i] > s.byHour[peak]) peak = i;
  }
  return peak;
}

/// Tickers at the display's own rate, for the short entrances.
class _FullRate implements TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

/// "Let the song before go on".
const _keep = Object();

const _brand = [
  Color(0xFFD9A08A),
  Color(0xFF8576C0),
  Color(0xFFB87089),
  Color(0xFF261B3A),
];

// --- Shared bits -------------------------------------------------------

/// [t] from 0 to 1 between [from] and [to] of the entrance, eased.
double _part(
  double t,
  double from,
  double to, [
  Curve c = Curves.easeOutCubic,
]) => c.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

/// Comes up from below and fades in, in its share of the entrance.
class _Rise extends StatelessWidget {
  const _Rise({
    required this.t,
    required this.child,
    this.from = 0,
    this.to = 0.5,
  });

  final Animation<double> t;
  final Widget child;
  final double from, to;
  static const by = 36.0;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: t,
    child: child,
    builder: (_, child) {
      final p = _part(t.value, from, to);
      return Opacity(
        opacity: p,
        child: Transform.translate(
          offset: Offset(0, by * (1 - p)),
          child: child,
        ),
      );
    },
  );
}

/// A number that counts up to [value] as the slide comes in.
class _CountUp extends StatelessWidget {
  const _CountUp({
    required this.value,
    required this.t,
    required this.style,
    this.from = 0.1,
    this.to = 0.85,
  });

  final int value;
  final Animation<double> t;
  final TextStyle style;
  final double from, to;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: t,
    builder: (_, _) => Text(
      _grouped((value * _part(t.value, from, to, Curves.easeOutExpo)).round()),
      style: style.copyWith(
        fontFeatures: const [ui.FontFeature.tabularFigures()],
      ),
    ),
  );
}

/// 29520 → "29 520".
String _grouped(int n) {
  final s = '$n';
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write('\u00A0');
    out.write(s[i]);
  }
  return out.toString();
}

const _white = Colors.white;
TextStyle get _kicker => SegueText.bodyLarge.copyWith(
  color: _white.withValues(alpha: 0.8),
  letterSpacing: 0.2,
);
TextStyle _huge(double size) => TextStyle(
  fontSize: size,
  height: 0.95,
  fontWeight: FontWeight.w900,
  letterSpacing: -size * 0.04,
  color: _white,
);

/// Story progress: one bar per slide, the current one filling up.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.count,
    required this.index,
    required this.progress,
  });

  final int count, index;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: progress,
    builder: (_, _) => Row(
      children: [
        for (var i = 0; i < count; i++)
          Expanded(
            child: Container(
              height: 3,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: _white.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(2),
              ),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: i < index
                    ? 1
                    : i == index
                    ? progress.value
                    : 0,
                child: Container(
                  decoration: BoxDecoration(
                    color: _white,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Segue's three ribbons (the logo's S coming apart into three lines),
/// flowing slowly across the story.
class _Ribbons extends CustomPainter {
  _Ribbons(this.t, {required this.still}) : super(repaint: t);

  final Animation<double> t;
  final bool still;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = still ? 0.3 : t.value * 2 * math.pi;
    for (var k = 0; k < 3; k++) {
      final path = Path();
      final y0 = size.height * (0.62 + k * 0.045);
      final amp = size.height * (0.05 + k * 0.012);
      for (var i = 0; i <= 48; i++) {
        final x = size.width * i / 48;
        final y =
            y0 +
            amp * math.sin(i / 48 * 2 * math.pi * 1.2 + phase + k * 0.9) +
            amp * 0.4 * math.sin(i / 48 * 2 * math.pi * 2.7 - phase * 1.5);
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 - k * 0.5
          ..strokeCap = StrokeCap.round
          ..color = _white.withValues(alpha: 0.22 - k * 0.05),
      );
    }
  }

  @override
  bool shouldRepaint(_Ribbons old) => old.still != still;
}

// --- Slides ------------------------------------------------------------

/// The year rolls in digit by digit, like a counter on a mixing desk.
class _Intro extends StatelessWidget {
  const _Intro({required this.year, required this.t});
  final int year;
  final Animation<double> t;

  @override
  Widget build(BuildContext context) {
    final digits = '$year'.split('');
    final size = math.min(MediaQuery.sizeOf(context).width * 0.28, 150.0);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Rise(
          t: t,
          to: 0.35,
          child: Text('Твой год в Segue'.tr, style: _kicker),
        ),
        const SizedBox(height: 8),
        AnimatedBuilder(
          animation: t,
          builder: (_, _) => Row(
            children: [
              for (var i = 0; i < digits.length; i++)
                ClipRect(
                  child: Transform.translate(
                    offset: Offset(
                      0,
                      size *
                          1.1 *
                          (1 -
                              _part(
                                t.value,
                                0.08 + i * 0.1,
                                0.55 + i * 0.1,
                                SegueMotion.spring,
                              )),
                    ),
                    child: Text(digits[i], style: _huge(size)),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _Rise(
          t: t,
          from: 0.55,
          to: 0.95,
          child: Text(
            'Посмотрим, что звучало у тебя весь год'.tr,
            style: SegueText.sheet.copyWith(color: _white),
          ),
        ),
      ],
    );
  }
}

class _Minutes extends StatelessWidget {
  const _Minutes({required this.minutes, required this.t});
  final int minutes;
  final Animation<double> t;

  @override
  Widget build(BuildContext context) {
    final days = minutes / 1440;
    final size = math.min(MediaQuery.sizeOf(context).width * 0.2, 110.0);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Rise(
          t: t,
          to: 0.3,
          child: Text('Музыка играла'.tr, style: _kicker),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: _CountUp(value: minutes, t: t, style: _huge(size)),
        ),
        _Rise(
          t: t,
          from: 0.2,
          to: 0.5,
          child: Text(
            L10n.plural(minutes, 'минуту|минуты|минут'),
            style: SegueText.screen.copyWith(color: _white),
          ),
        ),
        const SizedBox(height: 26),
        if (days >= 1)
          _Rise(
            t: t,
            from: 0.7,
            to: 1,
            child: Text(
              'Это почти {0} без перерыва'.trArgs([
                '${days.round()} ${L10n.plural(days.round(), 'день|дня|дней')}',
              ]),
              style: SegueText.title.copyWith(color: _white),
            ),
          ),
      ],
    );
  }
}

class _Counts extends StatelessWidget {
  const _Counts({required this.stats, required this.t});
  final ListeningStats stats;
  final Animation<double> t;

  @override
  Widget build(BuildContext context) {
    final size = math.min(MediaQuery.sizeOf(context).width * 0.16, 84.0);
    Widget line(int n, String forms, double at) => _Rise(
      t: t,
      from: at,
      to: at + 0.35,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CountUp(
              value: n,
              t: t,
              from: at,
              to: at + 0.5,
              style: _huge(size),
            ),
            Text(
              L10n.plural(n, forms),
              style: SegueText.title.copyWith(
                color: _white.withValues(alpha: 0.85),
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Rise(
          t: t,
          to: 0.25,
          child: Text('За год ты включил'.tr, style: _kicker),
        ),
        const SizedBox(height: 14),
        line(stats.tracks, 'разный трек|разных трека|разных треков', 0.05),
        line(stats.artists, 'исполнителя|исполнителей|исполнителей', 0.25),
        line(stats.newLikes, 'новый лайк|новых лайка|новых лайков', 0.45),
      ],
    );
  }
}

/// Morning, day, evening or night: the 24 hours rise as bars.
class _Hours extends StatelessWidget {
  const _Hours({required this.stats, required this.t});
  final ListeningStats stats;
  final Animation<double> t;

  @override
  Widget build(BuildContext context) {
    final h = stats.byHour;
    final most = h.reduce(math.max);
    int part(int a, int b) =>
        [for (var i = a; i < b; i++) h[i]].fold(0, (x, y) => x + y);
    final parts = [
      ('Утренний'.tr, part(6, 12), Icons.wb_twilight_rounded),
      ('Дневной'.tr, part(12, 18), Icons.wb_sunny_rounded),
      ('Вечерний'.tr, part(18, 24), Icons.nights_stay_rounded),
      ('Ночной'.tr, part(0, 6), Icons.dark_mode_rounded),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    var peak = 0;
    for (var i = 1; i < 24; i++) {
      if (h[i] > h[peak]) peak = i;
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Rise(
          t: t,
          to: 0.3,
          child: Text('Ты —'.tr, style: _kicker),
        ),
        const SizedBox(height: 6),
        _Rise(
          t: t,
          from: 0.05,
          to: 0.4,
          child: Row(
            children: [
              Icon(parts.first.$3, color: _white, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '{0} слушатель'.trArgs([parts.first.$1]),
                  style: _huge(40),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        SizedBox(
          height: 150,
          child: AnimatedBuilder(
            animation: t,
            builder: (_, _) => Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 24; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: FractionallySizedBox(
                        heightFactor: most == 0
                            ? 0
                            : (0.04 + 0.96 * h[i] / most) *
                                  _part(
                                    t.value,
                                    0.25 + i * 0.018,
                                    0.6 + i * 0.018,
                                    SegueMotion.spring,
                                  ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: _white.withValues(
                              alpha: i == peak ? 1 : 0.4,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        _Rise(
          t: t,
          from: 0.75,
          to: 1,
          child: Text(
            'Чаще всего музыка играла около {0}:00'.trArgs(['$peak']),
            style: SegueText.title.copyWith(color: _white),
          ),
        ),
      ],
    );
  }
}

/// Number one: the cover comes into focus, the name letter by letter.
class _TopArtist extends StatelessWidget {
  const _TopArtist({required this.entry, required this.t, required this.flow});
  final ({String artist, int plays, Track cover}) entry;
  final Animation<double> t;
  final Animation<double> flow;

  /// The cover coming into focus: from big, tilted and blurred to sharp.
  Widget _cover(double side) => AnimatedBuilder(
    animation: t,
    child: ClipOval(
      child: Artwork(url: entry.cover.artworkUrl, size: side, radius: 0),
    ),
    builder: (_, child) {
      final p = _part(t.value, 0.05, 0.7);
      final blur = 18 * (1 - p);
      return Transform.scale(
        scale: 1.25 - 0.25 * p,
        child: Transform.rotate(
          angle: -0.12 * (1 - p),
          child: Opacity(
            opacity: _part(t.value, 0, 0.3),
            child: blur < 0.3
                ? child
                : ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: blur,
                      sigmaY: blur,
                    ),
                    child: child,
                  ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final side = math.min(MediaQuery.sizeOf(context).width * 0.62, 300.0);
    final letters = entry.artist.characters.toList();
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _Rise(
          t: t,
          to: 0.3,
          child: Text('Твой исполнитель №1'.tr, style: _kicker),
        ),
        const SizedBox(height: 22),
        Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            // The rays and halo sit on the cover's own centre.
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: CoverRays(flow, t)),
              ),
            ),
            _cover(side),
          ],
        ),
        const SizedBox(height: 26),
        AnimatedBuilder(
          animation: t,
          builder: (_, _) => Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (var i = 0; i < letters.length; i++)
                Builder(
                  builder: (_) {
                    final at = 0.4 + 0.4 * i / math.max(1, letters.length);
                    final p = _part(t.value, at, at + 0.2, SegueMotion.spring);
                    return Opacity(
                      opacity: p.clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: Offset(0, 24 * (1 - p)),
                        child: Text(letters[i], style: _huge(40)),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _Rise(
          t: t,
          from: 0.75,
          to: 1,
          child: Text(
            '{0} прослушиваний за год'.trArgs([_grouped(entry.plays)]),
            style: SegueText.title.copyWith(
              color: _white.withValues(alpha: 0.85),
            ),
          ),
        ),
      ],
    );
  }
}

/// The top song on a record that spins, the cover as its label.
class _TopTrack extends StatelessWidget {
  const _TopTrack({required this.entry, required this.t, required this.spin});
  final ({Track track, int plays}) entry;
  final Animation<double> t;
  final Animation<double> spin;

  @override
  Widget build(BuildContext context) {
    final side = math.min(MediaQuery.sizeOf(context).width * 0.7, 320.0);
    final record = SizedBox(
      width: side,
      height: side,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(size: Size.square(side), painter: _Grooves()),
          ClipOval(
            child: Artwork(
              url: entry.track.artworkUrl,
              size: side * 0.42,
              radius: 0,
            ),
          ),
          Container(
            width: side * 0.04,
            height: side * 0.04,
            decoration: const BoxDecoration(
              color: Colors.black,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _Rise(
          t: t,
          to: 0.3,
          child: Text('Твой трек года'.tr, style: _kicker),
        ),
        const SizedBox(height: 22),
        AnimatedBuilder(
          animation: Listenable.merge([t, spin]),
          child: record,
          builder: (_, child) {
            final p = _part(t.value, 0.05, 0.6, SegueMotion.spring);
            return Transform.translate(
              // Slides out of its sleeve from the side.
              offset: Offset(side * 0.9 * (1 - p), 0),
              child: Transform.rotate(
                angle: spin.value * 2 * math.pi * 4 + (1 - p) * 2,
                child: child,
              ),
            );
          },
        ),
        const SizedBox(height: 26),
        _Rise(
          t: t,
          from: 0.45,
          to: 0.8,
          child: Text(
            entry.track.displayTitle,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _huge(34),
          ),
        ),
        const SizedBox(height: 6),
        _Rise(
          t: t,
          from: 0.55,
          to: 0.9,
          child: Text(
            entry.track.artist,
            style: SegueText.title.copyWith(
              color: _white.withValues(alpha: 0.85),
            ),
          ),
        ),
        const SizedBox(height: 14),
        _Rise(
          t: t,
          from: 0.75,
          to: 1,
          child: Text(
            'Звучал {0}'.trArgs([
              '${_grouped(entry.plays)} ${L10n.plural(entry.plays, 'раз|раза|раз')}',
            ]),
            style: SegueText.title.copyWith(color: _white),
          ),
        ),
      ],
    );
  }
}

class _Grooves extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0E0E10));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0x22FFFFFF);
    for (var g = r * 0.25; g < r * 0.97; g += r * 0.035) {
      canvas.drawCircle(c, g, groove);
    }
    // A shine across the vinyl.
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.8),
      -2.4,
      0.9,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.3
        ..color = const Color(0x10FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_Grooves old) => false;
}

/// Five rows sliding in one after another, the big rank first.
class _TopFive extends StatelessWidget {
  const _TopFive({
    required this.title,
    required this.rows,
    required this.round,
    required this.t,
  });

  final String title;
  final List<({String? cover, String title, String? sub, int n})> rows;
  final bool round;
  final Animation<double> t;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Rise(
        t: t,
        to: 0.3,
        child: Text(title, style: SegueText.screen.copyWith(color: _white)),
      ),
      const SizedBox(height: 22),
      for (var i = 0; i < rows.length; i++)
        AnimatedBuilder(
          animation: t,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text('${i + 1}', style: _huge(i == 0 ? 40 : 30)),
                ),
                round
                    ? ClipOval(
                        child: Artwork(url: rows[i].cover, size: 58, radius: 0),
                      )
                    : Artwork(url: rows[i].cover, size: 58, radius: 12),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rows[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SegueText.title.copyWith(color: _white),
                      ),
                      if (rows[i].sub != null)
                        Text(
                          rows[i].sub!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SegueText.body.copyWith(
                            color: _white.withValues(alpha: 0.75),
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  _grouped(rows[i].n),
                  style: SegueText.bodyLarge.copyWith(
                    color: _white.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          builder: (_, child) {
            final at = 0.15 + i * 0.1;
            final p = _part(t.value, at, at + 0.35, SegueMotion.spring);
            return Opacity(
              opacity: _part(t.value, at, at + 0.2),
              child: Transform.translate(
                offset: Offset(80 * (1 - p), 0),
                child: child,
              ),
            );
          },
        ),
    ],
  );
}

/// The whole year on one card, to keep or send: the top artist's cover
/// as its poster, the tops and the figures under it.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.year,
    required this.stats,
    required this.t,
    required this.card,
    required this.shine,
    this.onShare,
    this.onPlay,
  });

  final int year;
  final ListeningStats stats;
  final Animation<double> t;
  final GlobalKey card;

  /// A streak of light that crosses the card now and then.
  final Animation<double> shine;
  final Future<void> Function()? onShare;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final artist = stats.topArtists.firstOrNull;
    Widget list(String title, List<String> items, double at) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: SegueText.small.copyWith(
              color: _white.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < items.length; i++)
            _Rise(
              t: t,
              from: at + i * 0.05,
              to: at + i * 0.05 + 0.3,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${i + 1}  ${items[i]}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SegueText.body.copyWith(
                    color: _white,
                    fontWeight: i == 0 ? FontWeight.w800 : null,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    final poster = LayoutBuilder(
      builder: (context, c) => SizedBox(
        height: c.maxWidth * 0.62,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (artist != null)
              Artwork(
                url: artist.cover.artworkUrl,
                size: c.maxWidth,
                radius: 0,
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xDD221B30)],
                ),
              ),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Segue · $year',
                    style: SegueText.small.copyWith(
                      color: _white.withValues(alpha: 0.85),
                    ),
                  ),
                  Text('Мой год в музыке'.tr, style: _huge(32)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final summary = RepaintBoundary(
      key: card,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF221B30), Color(0xFF5C3550), Color(0xFF9E6A5C)],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              poster,
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        list('Исполнители'.tr, [
                          for (final a in stats.topArtists.take(5)) a.artist,
                        ], 0.3),
                        const SizedBox(width: 12),
                        list('Треки'.tr, [
                          for (final e in stats.topTracks.take(5))
                            e.track.displayTitle,
                        ], 0.4),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _Fig(
                          _grouped(stats.minutes),
                          L10n.plural(stats.minutes, 'минута|минуты|минут'),
                        ),
                        _Fig(
                          _grouped(stats.tracks),
                          L10n.plural(stats.tracks, 'трек|трека|треков'),
                        ),
                        _Fig(
                          _grouped(stats.artists),
                          L10n.plural(
                            stats.artists,
                            'исполнитель|исполнителя|исполнителей',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // The light sweeps over the card on screen only, not into the picture.
    final shiny = Stack(
      children: [
        summary,
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: AnimatedBuilder(
                animation: shine,
                builder: (context, _) {
                  // Crosses in the first fifth of every loop (about 2.4 s
                  // of each 12), then rests.
                  final p = (shine.value * 2 % 1) / 0.25;
                  if (p > 1) return const SizedBox.shrink();
                  return FractionalTranslation(
                    translation: Offset(-1.2 + 2.4 * p, 0),
                    child: Transform.rotate(
                      angle: 0.35,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0x00FFFFFF),
                              Color(0x33FFFFFF),
                              Color(0x00FFFFFF),
                            ],
                            stops: [0.35, 0.5, 0.65],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedBuilder(
          animation: t,
          child: shiny,
          builder: (_, child) {
            final p = _part(t.value, 0, 0.6, SegueMotion.spring);
            return Opacity(
              opacity: _part(t.value, 0, 0.3),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateX(0.6 * (1 - p))
                  ..rotateZ(-0.06 * (1 - p))
                  ..scaleByDouble(0.85 + 0.15 * p, 0.85 + 0.15 * p, 1, 1),
                child: child,
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        _Rise(
          t: t,
          from: 0.55,
          to: 0.95,
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              if (onShare != null)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _white,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: onShare,
                  icon: const Icon(Icons.ios_share_rounded),
                  label: Text('Поделиться'.tr),
                ),
              if (onPlay != null)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  onPressed: onPlay,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text('Включить мой топ'.tr),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Fig extends StatelessWidget {
  const _Fig(this.value, this.label);
  final String value, label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: SegueText.title.copyWith(color: _white)),
        Text(
          label,
          style: SegueText.caption.copyWith(
            color: _white.withValues(alpha: 0.75),
          ),
        ),
      ],
    ),
  );
}
