import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segue_core/l10n.dart';
import 'package:segue_core/track.dart';

import '../../core/library/library.dart';
import '../../core/player/player.dart';
import '../app_nav.dart';
import '../theme/theme.dart';
import '../widgets/artwork.dart';
import '../widgets/content_width.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/motion.dart';
import 'year_review.dart';

/// Which stretch of time the stats cover.
enum StatsRange { month, year, lastYear, all }

/// From and to (end not included) of [r], in local time.
({int from, int to}) statsSpan(StatsRange r, [DateTime? now]) {
  final n = now ?? DateTime.now();
  // Whole days: the same span (and so the same cached result) all day,
  // not a new one, computed afresh, every time a screen rebuilds.
  final tomorrow = DateTime(n.year, n.month, n.day + 1);
  final (from, to) = switch (r) {
    StatsRange.month => (DateTime(n.year, n.month, n.day - 29), tomorrow),
    StatsRange.year => (DateTime(n.year), DateTime(n.year + 1)),
    StatsRange.lastYear => (DateTime(n.year - 1), DateTime(n.year)),
    StatsRange.all => (DateTime(2000), tomorrow),
  };
  return (from: from.millisecondsSinceEpoch, to: to.millisecondsSinceEpoch);
}

/// "Итоги года" is a seasonal block, not part of the app for good: it
/// shows from 1 December to 15 January (the year just gone, in January)
/// and is gone the rest of the year. The stats screen itself stays.
StatsRange? reviewRange([DateTime? now]) {
  final n = now ?? DateTime.now();
  if (n.month == 12) return StatsRange.year;
  if (n.month == 1 && n.day <= 15) return StatsRange.lastYear;
  return null;
}

/// "Статистика": what you listened to most, how much and when. In
/// December, the same page is your year in review.
class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key, this.range = StatsRange.month});

  final StatsRange range;

  static Route<void> route({StatsRange range = StatsRange.month}) =>
      MaterialPageRoute(
        settings: const RouteSettings(name: '/stats'),
        builder: (_) => StatsScreen(range: range),
      );

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  late StatsRange _range = widget.range;

  String _label(StatsRange r) {
    final y = DateTime.now().year;
    return switch (r) {
      StatsRange.month => '30 дней'.tr,
      StatsRange.year => '$y',
      StatsRange.lastYear => '${y - 1}',
      StatsRange.all => 'Всё время'.tr,
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(statsProvider(statsSpan(_range)));
    final year = switch (_range) {
      StatsRange.year => DateTime.now().year,
      StatsRange.lastYear => DateTime.now().year - 1,
      _ => null,
    };
    final ranges = [
      StatsRange.month,
      StatsRange.year,
      // Last year only in January: before that, the current one says it.
      if (reviewRange() == StatsRange.lastYear || _range == StatsRange.lastYear)
        StatsRange.lastYear,
      StatsRange.all,
    ];
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: WideScroll(
        max: 820,
        builder: (context, side) => ListView(
          padding: EdgeInsets.fromLTRB(16 + side, 0, 16 + side, 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 14),
              child: Text(
                year == null ? 'Статистика'.tr : 'Итоги {0}'.trArgs(['$year']),
                style: SegueText.screen,
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final r in ranges)
                  ChoiceChip(
                    label: Text(_label(r)),
                    selected: r == _range,
                    onSelected: (_) => setState(() => _range = r),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            if (s.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 60),
                child: Text(
                  'Здесь пока пусто: послушай что-нибудь, и статистика появится'
                      .tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: SegueColors.textDim),
                ),
              )
            else ...[
              // Only while the seasonal block is on, for that year.
              if (year != null && reviewRange() == _range && s.plays >= 20) ...[
                FilledButton.icon(
                  onPressed: () => Navigator.of(
                    context,
                    rootNavigator: true,
                  ).push(YearReview.route(_range)),
                  icon: const Icon(Icons.auto_awesome_rounded),
                  label: Text('Смотреть итоги {0}'.trArgs(['$year'])),
                ),
                const SizedBox(height: 14),
              ],
              _Numbers(stats: s),
              if (s.topArtists.isNotEmpty) ...[
                const SizedBox(height: 22),
                _TopArtist(entry: s.topArtists.first),
              ],
              if (s.topArtists.length > 1) ...[
                _Heading('Исполнители'.tr),
                for (var i = 0; i < s.topArtists.length && i < 5; i++)
                  _ArtistRow(rank: i + 1, entry: s.topArtists[i]),
              ],
              _Heading('Треки'.tr),
              for (var i = 0; i < s.topTracks.length; i++)
                _TrackRow(rank: i + 1, stats: s, index: i),
              _Heading('Когда ты слушаешь'.tr),
              _Hours(stats: s),
              const SizedBox(height: 18),
              Text(
                'Время примерное: это длина всех включённых треков, а пропущенный трек считается целиком. Жанров здесь нет: YouTube и SoundCloud их не сообщают.'
                    .tr,
                style: SegueText.small.copyWith(color: SegueColors.textDim),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 26, 6, 10),
    child: Text(text, style: SegueText.section),
  );
}

/// The big figures: time, plays, songs, artists, likes.
class _Numbers extends StatelessWidget {
  const _Numbers({required this.stats});
  final ListeningStats stats;

  @override
  Widget build(BuildContext context) {
    final h = stats.minutes ~/ 60, m = stats.minutes % 60;
    final time = h == 0
        ? '$m ${L10n.plural(m, 'минута|минуты|минут')}'
        : '≈ $h ${L10n.plural(h, 'час|часа|часов')}';
    final cells = [
      (
        stats.plays,
        L10n.plural(stats.plays, 'прослушивание|прослушивания|прослушиваний'),
      ),
      (stats.tracks, L10n.plural(stats.tracks, 'трек|трека|треков')),
      (
        stats.artists,
        L10n.plural(stats.artists, 'исполнитель|исполнителя|исполнителей'),
      ),
      (
        stats.newLikes,
        L10n.plural(stats.newLikes, 'новый лайк|новых лайка|новых лайков'),
      ),
    ];
    return Column(
      children: [
        _Card(
          gradient: const [Color(0xFFFF8A5B), Color(0xFFE0457B)],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Музыка играла'.tr,
                style: SegueText.body.copyWith(color: Colors.white70),
              ),
              const SizedBox(height: 4),
              Text(time, style: SegueText.hero.copyWith(color: Colors.white)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth > 560 ? 4 : 2;
            final w = (c.maxWidth - 10 * (cols - 1)) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (n, label) in cells)
                  SizedBox(
                    width: w,
                    child: _Card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$n', style: SegueText.sheet),
                          const SizedBox(height: 2),
                          Text(
                            label,
                            style: SegueText.small.copyWith(
                              color: SegueColors.textDim,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.gradient});
  final Widget child;
  final List<Color>? gradient;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: gradient == null
        ? surface(
            context,
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(SegueRadius.xl),
          )
        : BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradient!,
            ),
            borderRadius: BorderRadius.circular(SegueRadius.xl),
          ),
    child: child,
  );
}

String _times(int n) => '$n ${L10n.plural(n, 'раз|раза|раз')}';

/// Number one: big, with their most played cover.
class _TopArtist extends ConsumerWidget {
  const _TopArtist({required this.entry});
  final ({String artist, int plays, Track cover}) entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PressScale(
      scale: 0.98,
      onTap: () => AppNav.artistByName(context, ref, entry.artist),
      child: _Card(
        child: Row(
          children: [
            Artwork(url: entry.cover.artworkUrl, size: 92, radius: 18),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Твой исполнитель №1'.tr,
                    style: SegueText.small.copyWith(color: SegueColors.textDim),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entry.artist,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: SegueText.sheet,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _times(entry.plays),
                    style: SegueText.body.copyWith(color: SegueColors.textDim),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Rank extends StatelessWidget {
  const _Rank(this.n);
  final int n;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 30,
    child: Text(
      '$n',
      textAlign: TextAlign.center,
      style: SegueText.title.copyWith(color: SegueColors.textDim),
    ),
  );
}

class _ArtistRow extends ConsumerWidget {
  const _ArtistRow({required this.rank, required this.entry});
  final int rank;
  final ({String artist, int plays, Track cover}) entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PressScale(
    scale: 0.98,
    hoverRadius: 18,
    onTap: () => AppNav.artistByName(context, ref, entry.artist),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        children: [
          _Rank(rank),
          const SizedBox(width: 8),
          ClipOval(
            child: Artwork(url: entry.cover.artworkUrl, size: 48, radius: 0),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              entry.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SegueText.bodyLarge,
            ),
          ),
          Text(
            _times(entry.plays),
            style: SegueText.body.copyWith(color: SegueColors.textDim),
          ),
        ],
      ),
    ),
  );
}

class _TrackRow extends ConsumerWidget {
  const _TrackRow({
    required this.rank,
    required this.stats,
    required this.index,
  });
  final int rank;
  final ListeningStats stats;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = stats.topTracks[index];
    return PressScale(
      scale: 0.98,
      hoverRadius: 18,
      onTap: () => ref
          .read(playerProvider)
          .tapTrack(
            [for (final x in stats.topTracks) x.track],
            index,
            context: 'stats',
          ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: [
            _Rank(rank),
            const SizedBox(width: 8),
            Artwork(url: e.track.artworkUrl, size: 48, radius: 12),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.track.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SegueText.bodyLarge,
                  ),
                  Text(
                    e.track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SegueText.body.copyWith(color: SegueColors.textDim),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _times(e.plays),
              style: SegueText.body.copyWith(color: SegueColors.textDim),
            ),
          ],
        ),
      ),
    );
  }
}

/// Plays by hour as 24 bars, and in words: morning, day, evening, night.
class _Hours extends StatelessWidget {
  const _Hours({required this.stats});
  final ListeningStats stats;

  @override
  Widget build(BuildContext context) {
    final h = stats.byHour;
    final most = h.reduce((a, b) => a > b ? a : b);
    int part(int from, int to) =>
        [for (var i = from; i < to; i++) h[i]].fold(0, (a, b) => a + b);
    final parts = [
      ('Утром'.tr, part(6, 12)),
      ('Днём'.tr, part(12, 18)),
      ('Вечером'.tr, part(18, 24)),
      ('Ночью'.tr, part(0, 6)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final days = [
      'по понедельникам'.tr,
      'по вторникам'.tr,
      'по средам'.tr,
      'по четвергам'.tr,
      'по пятницам'.tr,
      'по субботам'.tr,
      'по воскресеньям'.tr,
    ];
    var day = 0;
    for (var i = 1; i < 7; i++) {
      if (stats.byWeekday[i] > stats.byWeekday[day]) day = i;
    }
    final accent = SegueColors.accent;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '{0} и чаще всего {1}'.trArgs([parts.first.$1, days[day]]),
            style: SegueText.title,
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 64,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 24; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: FractionallySizedBox(
                        heightFactor: most == 0 ? 0 : 0.06 + 0.94 * h[i] / most,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: h[i] == most
                                ? accent
                                : accent.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final t in ['0:00', '6:00', '12:00', '18:00', '23:00'])
                Text(
                  t,
                  style: SegueText.caption.copyWith(color: SegueColors.textDim),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
