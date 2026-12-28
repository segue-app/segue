import 'dart:async';

import '../widgets/liquid_glass.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dj/auto_dj.dart';

import 'package:segue_beats/beat_grid.dart';
import 'package:segue_core/l10n.dart';
import 'package:segue_core/track.dart';

import '../../core/player/player.dart';
import '../../core/settings/settings.dart';
import '../theme/artwork_colors.dart';
import '../theme/theme.dart';
import '../widgets/artwork.dart';
import '../../core/dj/dj.dart';

part 'dj_deck.dart';

/// Two decks: the song playing and the next one, their tempo and beats,
/// and the crossfade between them as it happens.
class DjScreen extends ConsumerStatefulWidget {
  const DjScreen({super.key});

  // Opaque once it's in: the screen below stops drawing.
  static Route<void> route() => PageRouteBuilder(
    pageBuilder: (_, _, _) => const DjScreen(),
    transitionsBuilder: (_, a, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: SegueMotion.ease),
      child: child,
    ),
  );

  @override
  ConsumerState<DjScreen> createState() => _DjScreenState();
}

/// Where one deck's song is, smooth from frame to frame. The player tells
/// its position only every so often; between, it runs on by itself and
/// eases onto each new report instead of jumping to it.
class _DeckClock {
  double t = 0;
  double? _raw;
  String? _key;
  final _since = Stopwatch()..start();

  void update(
    Duration? raw,
    String? key,
    double speed,
    bool running,
    double dt,
  ) {
    if (raw == null) return;
    final r = raw.inMicroseconds / 1e6;
    if (r != _raw || !running) {
      _raw = r;
      _since
        ..reset()
        ..start();
    }
    final target = running ? r + _since.elapsedMicroseconds / 1e6 * speed : r;
    if (key != _key || (target - t).abs() > 0.4) {
      _key = key;
      t = target;
      return;
    }
    if (running) t += dt * speed;
    t += (target - t) * math.min(1.0, dt * 5);
  }
}

/// The moving parts of the screen, every display frame: both decks' time
/// and the crossfade. Only what draws them listens; the rest of the screen
/// is rebuilt a few times a second.
class _Clock extends ChangeNotifier {
  final a = _DeckClock(), b = _DeckClock();
  double progress = 0;

  /// How loud each deck shows (its frame and glow), eased: when a mix ends
  /// and the decks change songs, the light moves across instead of
  /// jumping.
  double levelA = 1, levelB = 0;

  void tick(SegueAudioHandler player, DjState s, double dt) {
    final c = player.djClock;
    final before = (a.t, b.t, progress);
    a.update(c.outgoing, s.outgoing?.key, s.outgoingSpeed, c.playing, dt);
    b.update(
      c.incoming,
      s.incoming?.key,
      s.incomingSpeed,
      c.playing && !s.waitingForBar,
      dt,
    );
    final p = s.mixing ? c.progress : 0.0;
    final ta = s.mixing ? math.cos(progress * math.pi / 2) : 1.0;
    final tb = s.mixing ? math.sin(progress * math.pi / 2) : 0.0;
    final k = math.min(1.0, dt * 3);
    levelA += (ta - levelA) * k;
    levelB += (tb - levelB) * k;
    progress = (p - progress).abs() > 0.3
        ? p
        : progress + (p - progress) * math.min(1.0, dt * 12);
    if (before != (a.t, b.t, progress) ||
        (ta - levelA).abs() > 0.002 ||
        (tb - levelB).abs() > 0.002) {
      notifyListeners();
    }
  }
}

class _DjScreenState extends ConsumerState<DjScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final Timer _slow;
  late DjState _state = ref.read(playerProvider).dj;
  final _clock = _Clock();
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    // Decks and lights move on every display frame, and only they redraw.
    _ticker = createTicker((elapsed) {
      final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
      _last = elapsed;
      _clock.tick(ref.read(playerProvider), _state, dt);
    })..start();
    // Names, tempo, status: four times a second is plenty, and only while
    // something moves (paused, the screen used to redraw everything anyway).
    _slow = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      final next = ref.read(playerProvider).dj;
      final moving = next.playing || next.mixing;
      final same =
          !moving &&
          !_state.playing &&
          !_state.mixing &&
          next.outgoing?.key == _state.outgoing?.key &&
          next.incoming?.key == _state.incoming?.key;
      if (!same) setState(() => _state = next);
      // The decks turn on every frame only while there is music.
      if (moving && !_ticker.isActive) {
        _last = Duration.zero;
        _ticker.start();
      } else if (!moving && _ticker.isActive) {
        _ticker.stop();
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _slow.cancel();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    final settings = ref.watch(settingsProvider);
    final accent = ref.watch(currentColorsProvider).accent;
    final player = ref.read(playerProvider);
    final auto = ref.watch(autoDjProvider);
    void set(AppSettings Function(AppSettings) f) =>
        ref.read(settingsProvider.notifier).update(f);

    final deckA = _Deck(
      label: s.mixing ? 'A · уходит'.tr : 'A · играет'.tr,
      track: s.outgoing,
      grid: s.outgoingGrid,
      clock: _clock,
      time: () => _clock.a.t,
      speed: s.outgoingSpeed,
      turning: s.playing,
      level: () => _clock.levelA,
      accent: accent,
    );
    final deckB = _Deck(
      label: s.mixing ? 'B · входит'.tr : 'B · следующий'.tr,
      track: s.incoming,
      grid: s.incomingGrid,
      clock: _clock,
      time: () => s.mixing ? _clock.b.t : null,
      speed: s.incomingSpeed,
      turning: s.mixing && !s.waitingForBar && s.playing,
      level: () => _clock.levelB,
      accent: accent,
    );

    return Scaffold(
      backgroundColor: SegueColors.ink,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -1.1),
            radius: 1.3,
            colors: [accent.withValues(alpha: 0.14), SegueColors.ink],
          ),
        ),
        child: SafeArea(
          child: _PullToClose(
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 760;
                return ListView(
                  // Pulled down past the top, it closes the screen.
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: ClampingScrollPhysics(),
                  ),
                  padding: EdgeInsets.symmetric(
                    horizontal: math.max(16, (box.maxWidth - 1000) / 2),
                    vertical: 12,
                  ),
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Закрыть'.tr,
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'DJ',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                        const Spacer(),
                        if (s.beatMatched && s.mixing)
                          _Badge(text: 'Доли совпадают'.tr, color: accent),
                      ],
                    ),
                    const SizedBox(height: 18),
                    // Side by side on every screen, as on a real mixer.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: deckA),
                        SizedBox(width: wide ? 18 : 10),
                        Expanded(child: deckB),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _Crossfader(clock: _clock, accent: accent),
                    const SizedBox(height: 10),
                    Center(
                      child: Text(
                        _status(s, settings),
                        style: TextStyle(
                          color: SegueColors.textDim,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Center(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: SegueColors.ink,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 26,
                            vertical: 16,
                          ),
                        ),
                        onPressed: s.mixing || s.incoming == null
                            ? null
                            : () {
                                if (settings.fadeSeconds < 1) {
                                  set((x) => x.copyWith(fadeSeconds: 8));
                                }
                                player.mixNow();
                              },
                        icon: const Icon(Icons.swap_horiz_rounded),
                        label: Text('Свести сейчас'.tr),
                      ),
                    ),
                    const SizedBox(height: 22),
                    _Panel(
                      children: [
                        _Row(
                          title: 'Длина перехода'.tr,
                          trailing: Text(
                            settings.fadeSeconds < 1
                                ? 'выкл'.tr
                                : '{0} с'.trArgs([
                                    settings.fadeSeconds.round(),
                                  ]),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Slider(
                          value: settings.fadeSeconds.clamp(0, 16),
                          max: 16,
                          divisions: 16,
                          onChanged: (v) => set(
                            (x) => x.copyWith(fadeSeconds: v.roundToDouble()),
                          ),
                        ),
                        _Row(
                          title: 'Подгонять темп и доли'.tr,
                          subtitle: 'Следующая песня встаёт в темп и на сильную долю текущей'
                              .tr,
                          trailing: Switch(
                            value: settings.matchTempo,
                            onChanged: (v) =>
                                set((x) => x.copyWith(matchTempo: v)),
                          ),
                        ),
                      ],
                    ),
                    if (auto != null) ...[
                      const SizedBox(height: 14),
                      _AutoPanel(
                        auto: auto,
                        accent: accent,
                        onTurnOn: () {
                          // Auto DJ mixes every song, beats lined up.
                          set(
                            (x) => x.copyWith(
                              fadeSeconds: x.fadeSeconds < 1
                                  ? 8
                                  : x.fadeSeconds,
                              matchTempo: true,
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  String _status(DjState s, AppSettings settings) {
    if (s.incoming == null && !s.mixing) return 'Следующего трека нет'.tr;
    if (s.mixing) {
      if (s.waitingForBar) return 'Ждём начало такта…'.tr;
      return 'Сводим · {0}%'.trArgs([(s.progress * 100).round()]);
    }
    if (settings.fadeSeconds < 1) return 'Автоматическое сведение выключено'.tr;
    final u = s.untilMix;
    if (u == null) return '';
    final m = u.inMinutes;
    final sec = (u.inSeconds % 60).toString().padLeft(2, '0');
    return 'Переход через {0}'.trArgs(['$m:$sec']);
  }
}

/// Swipe down from the top (a finger, or two on a trackpad) and the
/// screen follows and closes; let go early and it springs back.
class _PullToClose extends StatefulWidget {
  const _PullToClose({required this.child});

  final Widget child;

  @override
  State<_PullToClose> createState() => _PullToCloseState();
}

class _PullToCloseState extends State<_PullToClose>
    with SingleTickerProviderStateMixin {
  late final AnimationController _back = AnimationController(
    vsync: this,
    duration: SegueMotion.medium,
  )..addListener(() => setState(() => _y = _from * (1 - _curve.value)));
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _back,
    curve: SegueMotion.spring,
  );
  double _y = 0, _from = 0;
  bool _closing = false;

  static const _closeAt = 120.0;

  bool _onScroll(ScrollNotification n) {
    if (_closing || n.depth != 0) return false;
    if (n is OverscrollNotification &&
        n.overscroll < 0 &&
        n.metrics.pixels <= n.metrics.minScrollExtent) {
      _back.stop();
      setState(() => _y = (_y - n.overscroll).clamp(0.0, 400.0));
    } else if (n is ScrollUpdateNotification &&
        _y > 0 &&
        (n.scrollDelta ?? 0) > 0) {
      // Pushed back up: the screen goes up first.
      setState(() => _y = math.max(0, _y - n.scrollDelta!));
    } else if (n is ScrollEndNotification && _y > 0) {
      final v = n.dragDetails?.primaryVelocity ?? 0;
      if (_y > _closeAt || (v > 700 && _y > 24)) {
        _closing = true;
        Navigator.of(context).maybePop();
      } else {
        _from = _y;
        _back.forward(from: 0);
      }
    }
    return false;
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The same tree at rest and while pulled, so the list keeps its drag.
    return Transform.translate(
      offset: Offset(0, _y),
      child: Opacity(
        opacity: (1 - _y / 500).clamp(0.4, 1.0),
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: widget.child,
        ),
      ),
    );
  }
}
