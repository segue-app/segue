part of 'dj_screen.dart';

// The decks, discs and crossfader of the DJ screen.

class _Deck extends StatelessWidget {
  const _Deck({
    required this.label,
    required this.track,
    required this.grid,
    required this.clock,
    required this.time,
    required this.speed,
    required this.turning,
    required this.level,
    required this.accent,
  });

  final String label;
  final Track? track;
  final BeatGrid? grid;
  final Listenable clock;

  /// Where its song is now (seconds), or null when it isn't playing yet.
  final double? Function() time;
  final double speed;
  final bool turning;

  /// How loud this deck is in the mix (0..1).
  final double Function() level;
  final Color accent;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, c) => _build(c.maxWidth < 330));

  /// [compact]: half a phone's width, so smaller type and the beat
  /// lights under the tempo.
  Widget _build(bool compact) {
    final g = grid;
    final bpm = g == null ? null : g.bpm * speed;
    final pitch = (speed - 1) * 100;
    final tempo = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            bpm == null ? '—' : bpm.toStringAsFixed(1),
            style: TextStyle(
              fontSize: compact ? 24 : 30,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 5),
          Padding(
            padding: EdgeInsets.only(bottom: compact ? 4 : 5),
            child: Text(
              'BPM',
              style: TextStyle(
                color: SegueColors.textDim,
                fontWeight: FontWeight.w700,
                fontSize: compact ? 11.5 : null,
              ),
            ),
          ),
          if (bpm != null && pitch.abs() >= 0.05) ...[
            const SizedBox(width: 8),
            Padding(
              padding: EdgeInsets.only(bottom: compact ? 4 : 5),
              child: Text(
                '${pitch > 0 ? '+' : '−'}${pitch.abs().toStringAsFixed(1)}%',
                style: TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 11.5 : null,
                ),
              ),
            ),
          ],
        ],
      ),
    );
    final lights = Padding(
      padding: EdgeInsets.only(bottom: compact ? 0 : 8),
      child: RepaintBoundary(
        child: CustomPaint(
          size: const Size(4 * 20 - 6, 14),
          painter: _BeatLights(
            clock: clock,
            grid: g,
            time: time,
            on: turning,
            accent: accent,
          ),
        ),
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 10.5 : 12,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w800,
            color: SegueColors.textDim,
          ),
        ),
        SizedBox(height: compact ? 10 : 14),
        Center(
          child: _Disc(
            url: track?.artworkUrl,
            clock: clock,
            // 33⅓ turns a minute, with the song: stops when it does.
            angle: () => (time() ?? 0) * 2 * math.pi * 33.333 / 60,
            glow: () => accent.withValues(alpha: 0.35 * level()),
          ),
        ),
        SizedBox(height: compact ? 10 : 16),
        Text(
          track?.displayTitle ?? '—',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 14.5 : 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          track?.artist ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: SegueColors.textDim,
            fontSize: compact ? 12.5 : null,
          ),
        ),
        SizedBox(height: compact ? 8 : 14),
        if (compact) ...[
          tempo,
          const SizedBox(height: 8),
          lights,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: tempo),
              lights,
            ],
          ),
        if (g != null && !g.reliable)
          Text(
            'Доли нечёткие: сведём без них'.tr,
            style: TextStyle(color: SegueColors.textDim, fontSize: 12),
          ),
      ],
    );
    // The frame brightens as the deck gets louder; what's inside it is
    // drawn once and kept.
    return AnimatedBuilder(
      animation: clock,
      // A new song on this deck slides in as the old one slides away.
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 900),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topLeft,
          children: [...previous, ?current],
        ),
        transitionBuilder: (child, a) {
          final incoming = child.key == ValueKey(track?.key);
          return FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(
                begin: Offset(incoming ? 0.12 : -0.12, 0),
                end: Offset.zero,
              ).animate(a),
              child: child,
            ),
          );
        },
        child: KeyedSubtree(
          key: ValueKey(track?.key),
          child: RepaintBoundary(child: content),
        ),
      ),
      builder: (context, child) => Container(
        padding: EdgeInsets.all(compact ? 12 : 18),
        clipBehavior: Clip.antiAlias, // the song sliding away stays inside
        decoration: surface(
          context,
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(compact ? 20 : 26),
          border: Border.all(
            color: accent.withValues(
              alpha: ((0.15 + 0.45 * level()) * 50).round() / 50,
            ),
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Four lights, one per beat of the bar: the one on the beat flares and
/// fades until the next. The first of the bar in the accent colour.
class _BeatLights extends CustomPainter {
  _BeatLights({
    required Listenable clock,
    required this.grid,
    required this.time,
    required this.on,
    required this.accent,
  }) : super(repaint: clock);

  final BeatGrid? grid;
  final double? Function() time;
  final bool on;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final g = grid, t = time();
    int? beat;
    var flash = 0.0;
    if (on && g != null && t != null && g.reliable) {
      final x = (t - g.firstBeat) / g.period;
      final k = x.floor();
      beat = (k - g.downbeat) % 4;
      flash = math.exp(-(x - k) * 3.5);
    }
    final idle = Colors.white.withValues(alpha: 0.12);
    for (var i = 0; i < 4; i++) {
      final c = Offset(7 + i * 20.0, size.height / 2);
      final lit = beat == i ? flash : 0.0;
      final color = Color.lerp(idle, i == 0 ? accent : Colors.white, lit)!;
      if (lit > 0.05) {
        canvas.drawCircle(
          c,
          7 + 5 * lit,
          Paint()
            ..color = color.withValues(alpha: 0.3 * lit)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
      canvas.drawCircle(c, 7, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_BeatLights old) =>
      old.grid != grid || old.on != on || old.accent != accent;
}

/// A record: grooves, the cover as its label, turning with the song. The
/// record is drawn once; each frame only turns it.
class _Disc extends StatelessWidget {
  const _Disc({
    required this.url,
    required this.clock,
    required this.angle,
    required this.glow,
  });

  final String? url;
  final Listenable clock;
  final double Function() angle;
  final Color Function() glow;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        // Bigger share of a narrow deck (a phone shows two side by side).
        final size = math.min(
          220.0,
          c.maxWidth * (c.maxWidth < 260 ? 0.92 : 0.7),
        );
        final record = RepaintBoundary(
          child: CustomPaint(
            painter: const _GroovesPainter(),
            child: Center(
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFF1A1A1E),
                ),
                child: ClipOval(
                  child: Artwork(url: url, size: size * 0.42, radius: 0),
                ),
              ),
            ),
          ),
        );
        return SizedBox(
          width: size,
          height: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The glow, only redrawn when the mix changes it.
              AnimatedBuilder(
                animation: clock,
                builder: (context, _) {
                  final g = glow();
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: g.a < 0.01
                          ? null
                          : [
                              BoxShadow(
                                color: g.withValues(
                                  alpha: (g.a * 40).round() / 40,
                                ),
                                blurRadius: 40,
                                spreadRadius: 2,
                              ),
                            ],
                    ),
                  );
                },
              ),
              AnimatedBuilder(
                animation: clock,
                child: record,
                builder: (context, child) =>
                    Transform.rotate(angle: angle(), child: child),
              ),
              // Light falls on the record from one side and stays there
              // while it turns, as on a real one.
              const IgnorePointer(child: CustomPaint(painter: _SheenPainter())),
              // The spindle.
              Center(
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFFCFCFD4),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _GroovesPainter extends CustomPainter {
  const _GroovesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0B0B0D));
    // Grooves of slightly different shades.
    final rnd = math.Random(7);
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var k = r * 0.25; k < r * 0.96; k += 2.6) {
      groove.color = Colors.white.withValues(
        alpha: 0.03 + rnd.nextDouble() * 0.04,
      );
      canvas.drawCircle(c, k, groove);
    }
    // The gap between two songs on the record, and its edge.
    canvas.drawCircle(
      c,
      r * 0.62,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.black.withValues(alpha: 0.6),
    );
    canvas.drawCircle(
      c,
      r - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: 0.08),
    );
  }

  @override
  bool shouldRepaint(_GroovesPainter old) => false;
}

class _SheenPainter extends CustomPainter {
  const _SheenPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.save();
    canvas.clipPath(
      Path()
        ..addOval(rect)
        ..addOval(Rect.fromCircle(center: c, radius: r * 0.24))
        ..fillType = PathFillType.evenOdd,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = SweepGradient(
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.07),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.05),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.08, 0.18, 0.5, 0.58, 0.68, 1],
          transform: const GradientRotation(-1.2),
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SheenPainter old) => false;
}

class _Crossfader extends StatelessWidget {
  const _Crossfader({required this.clock, required this.accent});

  final _Clock clock;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Text('A', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final knob = Container(
                width: 44,
                height: 26,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(8),
                ),
              );
              return SizedBox(
                height: 28,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 6,
                      decoration: surface(
                        context,
                        borderRadius: BorderRadius.circular(3),
                        color: Colors.white.withValues(alpha: 0.1),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: clock,
                      child: knob,
                      builder: (context, child) => Transform.translate(
                        offset: Offset(
                          (c.maxWidth - 44) * clock.progress.clamp(0.0, 1.0),
                          0,
                        ),
                        child: child,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 12),
        const Text('B', style: TextStyle(fontWeight: FontWeight.w800)),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontWeight: FontWeight.w700),
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
    decoration: surface(
      context,
      color: Colors.white.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(children: children),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.title, required this.trailing, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: subtitle == null
        ? null
        : Text(subtitle!, style: TextStyle(color: SegueColors.textDim)),
    trailing: trailing,
  );
}

class _AutoPanel extends StatelessWidget {
  const _AutoPanel({
    required this.auto,
    required this.accent,
    required this.onTurnOn,
  });

  final AutoDj auto;
  final Color accent;
  final VoidCallback onTurnOn;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([auto.on, auto.status]),
      builder: (context, _) => _Panel(
        children: [
          _Row(
            title: 'Авто-DJ'.tr,
            subtitle: 'Сам сводит весь плейлист: выстраивает треки по темпу и энергии и заранее скачивает их, чтобы музыка не прервалась без интернета'
                .tr,
            trailing: Switch(
              value: auto.on.value,
              onChanged: (v) {
                if (v) onTurnOn();
                auto.setOn(v);
              },
            ),
          ),
          if (auto.on.value)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => auto.arrange(),
                    icon: const Icon(Icons.auto_graph_rounded),
                    label: Text('Выстроить сет'.tr),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      auto.status.value ?? '',
                      style: TextStyle(color: SegueColors.textDim),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
