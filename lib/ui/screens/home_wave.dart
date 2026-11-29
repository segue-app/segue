part of 'home_screen.dart';

// My wave on the home screen: its card, play button and settings.

/// Big "Моя волна" card: an endless personal mix, one tap away.
class _WaveCard extends ConsumerStatefulWidget {
  const _WaveCard();

  @override
  ConsumerState<_WaveCard> createState() => _WaveCardState();
}

class _WaveCardState extends ConsumerState<_WaveCard> {
  bool _busy = false;

  /// Vivid colours of the card when nothing of the wave plays yet.
  static const _brand = [
    Color(0xFF5B3DF5),
    Color(0xFFFF4F8B),
    Color(0xFFFF9A3C),
    Color(0xFF2EC5FF),
  ];

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(waveProvider).myWave(ref.read(waveSettingsProvider));
    } catch (_) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Волна не запустилась. Проверь интернет'.tr)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.read(playerProvider);
    final playing = ref.watch(playingProvider).value ?? false;
    final settings = ref.watch(waveSettingsProvider);
    final accent = ref.watch(currentColorsProvider).accent;
    final still = MediaQuery.disableAnimationsOf(context);
    return ValueListenableBuilder<String?>(
      valueListenable: player.waveTitle,
      builder: (context, wave, _) {
        final mine = wave == Wave.myWaveTitle;
        final live = mine && playing;
        // While the wave plays, the card leans towards the cover's colour.
        final colors = [
          for (var i = 0; i < _brand.length; i++)
            mine && i.isOdd ? Color.lerp(_brand[i], accent, 0.45)! : _brand[i],
        ];
        void onTap() {
          if (!mine) {
            _start();
          } else {
            playing ? player.pause() : player.play();
          }
        }

        final summary = settings.summary;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PressScale(
            scale: 0.985,
            onTap: onTap,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: SizedBox(
                height: 190,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    WaveArt(colors: colors, playing: live, animate: !still),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 22, 22, 18),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Spacer(),
                                Text(
                                  'Моя волна'.tr,
                                  style: TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -1,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  live
                                      ? 'Играет — новые треки добавляются сами'
                                            .tr
                                      : mine
                                      ? 'На паузе'.tr
                                      : 'Бесконечный микс под тебя'.tr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.8),
                                  ),
                                ),
                                const Spacer(),
                                _TuneButton(
                                  label: summary.isEmpty
                                      ? 'Настроить'.tr
                                      : summary,
                                  active: summary.isNotEmpty,
                                  onTap: () => showWaveSettings(context),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          _WavePlayButton(
                            busy: _busy,
                            live: live,
                            onTap: onTap,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TuneButton extends StatelessWidget {
  const _TuneButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: active ? 0.22 : 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.tune_rounded, size: 18),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// White play button; while the wave plays it shows dancing bars inside
/// and soft rings pulsing out of it like sound.
class _WavePlayButton extends StatefulWidget {
  const _WavePlayButton({
    required this.busy,
    required this.live,
    required this.onTap,
  });

  final bool busy;
  final bool live;
  final VoidCallback onTap;

  @override
  State<_WavePlayButton> createState() => _WavePlayButtonState();
}

class _WavePlayButtonState extends State<_WavePlayButton>
    with SlowTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_WavePlayButton old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.live && !_c.isAnimating) _c.repeat();
    if (!widget.live && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const size = 70.0;
    return PressScale(
      scale: 0.9,
      onTap: widget.onTap,
      child: SizedBox(
        width: size + 44,
        height: size + 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.live)
              AnimatedBuilder(
                animation: _c,
                builder: (context, _) => Stack(
                  alignment: Alignment.center,
                  children: [
                    for (var i = 0; i < 2; i++)
                      Builder(
                        builder: (context) {
                          final p = (_c.value + i / 2) % 1;
                          return Container(
                            width: size + 44 * p,
                            height: size + 44 * p,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(
                                  alpha: 0.5 * (1 - p),
                                ),
                                width: 2,
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            AnimatedContainer(
              duration: SegueMotion.medium,
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.white.withValues(
                      alpha: widget.live ? 0.35 : 0.12,
                    ),
                    blurRadius: widget.live ? 28 : 12,
                  ),
                ],
              ),
              child: AnimatedSwitcher(
                duration: SegueMotion.medium,
                transitionBuilder: (child, a) =>
                    ScaleTransition(scale: a, child: child),
                child: widget.busy
                    ? const Padding(
                        key: ValueKey('busy'),
                        padding: EdgeInsets.all(22),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: SegueColors.ink,
                        ),
                      )
                    : widget.live
                    ? const SizedBox(
                        key: ValueKey('live'),
                        width: 26,
                        height: 24,
                        child: EqualizerBars(
                          active: true,
                          color: SegueColors.ink,
                        ),
                      )
                    : const Icon(
                        Icons.play_arrow_rounded,
                        key: ValueKey('play'),
                        size: 40,
                        color: SegueColors.ink,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Настроить волну": activity, character, mood and language, as in
/// Yandex Music. A playing wave picks the new settings up right away.
Future<void> showWaveSettings(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: SegueColors.surface,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 620),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => const _WaveSettingsSheet(),
    );

class _WaveSettingsSheet extends ConsumerStatefulWidget {
  const _WaveSettingsSheet();

  @override
  ConsumerState<_WaveSettingsSheet> createState() => _WaveSettingsSheetState();
}

class _WaveSettingsSheetState extends ConsumerState<_WaveSettingsSheet> {
  // Read up front: ref can't be used any more in dispose().
  late final _initial = ref.read(waveSettingsProvider);
  late final _wave = ref.read(waveProvider);
  late final _player = ref.read(playerProvider);
  late WaveSettings _latest = _initial;

  @override
  void initState() {
    super.initState();
    _wave;
    _player;
  }

  @override
  Widget build(BuildContext context) {
    final s = _latest = ref.watch(waveSettingsProvider);
    final accent = ref.watch(currentColorsProvider).accent;
    void set(WaveSettings v) => ref.read(waveSettingsProvider.notifier).set(v);

    Widget group(
      String title,
      List<String> options,
      String? value,
      WaveSettings Function(WaveSettings, String?) apply,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: SegueColors.textDim,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in options)
                PressScale(
                  // Tap again to clear: every group is optional.
                  // From the latest state: quick taps mustn't undo each other.
                  onTap: () => set(
                    apply(
                      ref.read(waveSettingsProvider),
                      o == value ? null : o,
                    ),
                  ),
                  child: AnimatedContainer(
                    duration: SegueMotion.fast,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: o == value
                          ? accent
                          : Colors.white.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      o.tr,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: o == value ? SegueColors.ink : SegueColors.text,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Настроить волну'.tr,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                ),
                if (!s.isEmpty)
                  TextButton(
                    onPressed: () => set(const WaveSettings()),
                    child: Text('Сбросить'.tr),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            group(
              'Под занятие'.tr,
              WaveSettings.activities,
              s.activity,
              (cur, v) => cur.copyWith(activity: () => v),
            ),
            group(
              'По характеру'.tr,
              WaveSettings.characters,
              s.character,
              (cur, v) => cur.copyWith(character: () => v),
            ),
            group(
              'Под настроение'.tr,
              WaveSettings.moods,
              s.mood,
              (cur, v) => cur.copyWith(mood: () => v),
            ),
            group(
              'По языку'.tr,
              WaveSettings.languages,
              s.language,
              (cur, v) => cur.copyWith(language: () => v),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: SegueColors.ink,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: const Icon(Icons.waves_rounded),
                label: Text(
                  'Слушать'.tr,
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                onPressed: () {
                  Navigator.pop(context);
                  _play(s);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    // Closed without "Слушать": a running wave still switches to the
    // new settings.
    if (!_played &&
        _latest != _initial &&
        _player.waveTitle.value == Wave.myWaveTitle) {
      _play(_latest);
    }
    super.dispose();
  }

  bool _played = false;

  void _play(WaveSettings s) {
    _played = true;
    _wave.myWave(s).catchError((Object _) {});
  }
}
