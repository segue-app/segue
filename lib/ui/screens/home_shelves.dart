part of 'home_screen.dart';

// Shelves of the home screen: for you, radios, mixes, charts.

/// One-tap radios under My wave: moods, then genres.
class _Radios extends ConsumerStatefulWidget {
  const _Radios();

  @override
  ConsumerState<_Radios> createState() => _RadiosState();
}

class _RadiosState extends ConsumerState<_Radios> {
  String? _starting;

  Future<void> _start(String id, Future<void> Function() run) async {
    if (_starting != null) return;
    setState(() => _starting = id);
    try {
      await run();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Волна не запустилась. Проверь интернет'.tr)),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wave = ref.read(waveProvider);
    final player = ref.read(playerProvider);
    final accent = ref.watch(currentColorsProvider.select((c) => c.accent));
    final items =
        <(String id, String label, IconData icon, Future<void> Function())>[
          for (final m in WaveSettings.moods)
            ('mood:$m', m.tr, Icons.mood_rounded, () => wave.moodWave(m)),
          for (final g in Catalog.genres.entries)
            if (g.key != 0)
              (
                'genre:${g.key}',
                g.value.tr,
                Icons.radio_rounded,
                () => wave.genreWave(g.key, g.value.tr),
              ),
        ];
    return ValueListenableBuilder<String?>(
      valueListenable: player.waveTitle,
      builder: (context, playingWave, _) => SizedBox(
        height: 40,
        child: HScroll(
          builder: (context, c) => ListView.separated(
            scrollDirection: Axis.horizontal,
            controller: c,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final (id, label, icon, run) = items[i];
              final on = playingWave == 'Радио: {0}'.trArgs([label]);
              final busy = _starting == id;
              return PressScale(
                onTap: () => _start(id, run),
                child: AnimatedContainer(
                  duration: SegueMotion.fast,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: surface(
                    context,
                    color: on
                        ? accent.withValues(alpha: 0.22)
                        : Colors.white.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      busy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              icon,
                              size: 16,
                              color: on ? accent : SegueColors.textDim,
                            ),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: on ? accent : null,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// In December (and January, for the year gone): your year in review,
/// once there's enough of it to tell.
class _YearReview extends ConsumerWidget {
  const _YearReview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = reviewRange();
    if (range == null) return const SizedBox.shrink();
    final plays = ref.watch(playCountProvider(statsSpan(range)));
    if (plays < 20) return const SizedBox.shrink();
    final year = DateTime.now().year - (range == StatsRange.lastYear ? 1 : 0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: PressScale(
        scale: 0.98,
        onTap: () => Navigator.of(
          context,
          rootNavigator: true,
        ).push(YearReview.route(range)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(SegueRadius.xl),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFF8A5B), Color(0xFFE0457B), Color(0xFF7B5CFF)],
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, color: Colors.white),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Итоги {0}'.trArgs(['$year']),
                      style: SegueText.title.copyWith(color: Colors.white),
                    ),
                    Text(
                      'Что ты слушал больше всего за год'.tr,
                      style: SegueText.body.copyWith(color: Colors.white70),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Для тебя": smart playlists that fill themselves from your listening.
class _ForYou extends ConsumerWidget {
  const _ForYou();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = [
      for (final k in SmartList.values)
        if (ref.watch(smartTracksProvider(k).select((t) => t.length)) >= 3) k,
    ];
    if (lists.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle('Для тебя'.tr),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth > 560 ? 3 : 2;
              final w = (c.maxWidth - 10 * (cols - 1)) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final k in lists)
                    SizedBox(
                      width: w,
                      child: _QuickTile(
                        cover: CoverCollage(
                          urls: const [],
                          size: 56,
                          radius: 14,
                          icon: smartInfo(k).icon,
                          gradient: LinearGradient(
                            colors: smartInfo(k).gradient,
                          ),
                        ),
                        title: smartInfo(k).title,
                        subtitle: tracksLabel(
                          ref.watch(
                            smartTracksProvider(k).select((t) => t.length),
                          ),
                        ),
                        playContext: 'smart:${k.name}',
                        onTap: () => pushUnique(
                          Navigator.of(context),
                          SmartPlaylistScreen.route(k),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 28, 22, 12),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
      ),
    ),
  );
}

/// Horizontal row of big cover cards; tapping plays the row from there.
class _Shelf extends ConsumerWidget {
  const _Shelf({required this.tracks, this.more});

  final List<Track> tracks;

  /// A last card after the songs, leading to all of them.
  final ({String label, IconData icon, VoidCallback onTap})? more;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: 206,
      child: HScroll(
        builder: (context, c) => ListView.separated(
          scrollDirection: Axis.horizontal,
          controller: c,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: tracks.length + (more == null ? 0 : 1),
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, i) {
            if (i == tracks.length) return _MoreCard(more!);
            final t = tracks[i];
            return StaggeredEntrance(
              index: i % 8,
              child: PressScale(
                onTap: () => ref.read(playerProvider).tapTrack(tracks, i),
                onLongPress: () => showTrackActions(context, ref, t),
                child: SizedBox(
                  width: 148,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Artwork(url: t.artworkUrl, size: 148, radius: 20),
                      const SizedBox(height: 10),
                      Text(
                        t.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        t.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: SegueColors.textDim,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The card at the end of a shelf: a round button where a cover would be.
class _MoreCard extends StatelessWidget {
  const _MoreCard(this.more);

  final ({String label, IconData icon, VoidCallback onTap}) more;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: more.onTap,
      child: SizedBox(
        width: 148,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 148,
              height: 148,
              decoration: surface(
                context,
                color: SegueColors.surfaceHigh,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: SegueColors.line),
              ),
              alignment: Alignment.center,
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: SegueColors.surface,
                  shape: BoxShape.circle,
                ),
                child: Icon(more.icon, size: 28, color: SegueColors.text),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              more.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ready-made playlists by theme: popular now, workout, evening…
class _Mixes extends ConsumerStatefulWidget {
  const _Mixes();

  @override
  ConsumerState<_Mixes> createState() => _MixesState();
}

class _MixesState extends ConsumerState<_Mixes> {
  int _theme = 0;

  @override
  Widget build(BuildContext context) {
    final accent = ref.watch(currentColorsProvider).accent;
    final themes = Catalog.mixThemes;
    final mixes = ref.watch(mixesProvider(_theme == 0 ? null : themes[_theme]));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 36,
          child: HScroll(
            builder: (context, c) => ListView(
              scrollDirection: Axis.horizontal,
              controller: c,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (var i = 0; i < themes.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: PressScale(
                      onTap: () => setState(() => _theme = i),
                      child: AnimatedContainer(
                        duration: SegueMotion.medium,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: surface(
                          context,
                          color: i == _theme
                              ? accent.withValues(alpha: 0.2)
                              : Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          themes[i].tr,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: i == _theme ? accent : SegueColors.textDim,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 206,
          child: mixes.when(
            loading: () => const Center(child: SegueLoader(size: 40)),
            error: (_, _) => Center(
              child: Text(
                'Подборки сейчас недоступны'.tr,
                style: TextStyle(color: SegueColors.textDim),
              ),
            ),
            data: (list) => HScroll(
              builder: (context, c) => ListView.separated(
                key: ValueKey(_theme),
                scrollDirection: Axis.horizontal,
                controller: c,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, i) {
                  final m = list[i];
                  return StaggeredEntrance(
                    index: i % 8,
                    child: PressScale(
                      key: ValueKey('mix-${m.id}'),
                      onTap: () =>
                          Navigator.of(context).push(MixScreen.route(m.id)),
                      child: SizedBox(
                        width: 148,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Artwork(url: m.cover, size: 148, radius: 20),
                            const SizedBox(height: 10),
                            Text(
                              m.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              tracksLabel(m.count),
                              maxLines: 1,
                              style: TextStyle(
                                color: SegueColors.textDim,
                                fontSize: 13,
                              ),
                            ),
                          ],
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
  }
}

/// Top tracks from the Deezer charts, by genre.
class _Charts extends ConsumerStatefulWidget {
  const _Charts();

  @override
  ConsumerState<_Charts> createState() => _ChartsState();
}

class _ChartsState extends ConsumerState<_Charts> {
  int _genre = 0;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final chart = ref.watch(chartProvider(_genre));
    final accent = ref.watch(currentColorsProvider).accent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 36,
          child: HScroll(
            builder: (context, c) => ListView(
              scrollDirection: Axis.horizontal,
              controller: c,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final g in Catalog.genres.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: PressScale(
                      onTap: () => setState(() {
                        _genre = g.key;
                        _all = false;
                      }),
                      child: AnimatedContainer(
                        duration: SegueMotion.medium,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: surface(
                          context,
                          color: g.key == _genre
                              ? accent.withValues(alpha: 0.2)
                              : Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          g.value.tr,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: g.key == _genre
                                ? accent
                                : SegueColors.textDim,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        chart.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: SegueLoader(size: 40)),
          ),
          error: (_, _) => Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Чарты сейчас недоступны'.tr,
              style: TextStyle(color: SegueColors.textDim),
            ),
          ),
          data: (tracks) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              children: [
                for (var i = 0; i < tracks.length && (i < 10 || _all); i++)
                  Row(
                    children: [
                      SizedBox(
                        width: 34,
                        child: Text(
                          '${i + 1}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: SegueColors.textDim,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Expanded(
                        child: TrackTile(tracks: tracks, index: i),
                      ),
                    ],
                  ),
                if (!_all && tracks.length > 10)
                  TextButton(
                    onPressed: () => setState(() => _all = true),
                    child: Text('Показать все {0}'.trArgs([tracks.length])),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
