part of 'home_screen.dart';

// The top of the home screen: greeting and quick tiles.

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onSearch, required this.onImported});

  final VoidCallback onSearch;
  final ValueChanged<String> onImported;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: LinearGradient(
            colors: [
              SegueColors.accent.withValues(alpha: 0.28),
              const Color(0xFF8E5CFF).withValues(alpha: 0.18),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.graphic_eq_rounded, size: 36),
            const SizedBox(height: 14),
            Text(
              'YouTube и SoundCloud в одном месте'.tr,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Без рекламы и аккаунта. Найди трек или перенеси плейлисты из Spotify и Яндекс Музыки — здесь появятся любимые, плейлисты и история.'
                  .tr,
              style: TextStyle(color: SegueColors.textDim, height: 1.4),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                PressScale(
                  onTap: onSearch,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: SegueColors.text,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.search_rounded, color: SegueColors.ink),
                        SizedBox(width: 8),
                        Text(
                          'Найти музыку'.tr,
                          style: TextStyle(
                            color: SegueColors.ink,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                PressScale(
                  onTap: () => showJoinDialog(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: surface(
                      context,
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.login_rounded),
                        SizedBox(width: 8),
                        Text(
                          'Уже есть Segue? Войти по коду'.tr,
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                ),
                PressScale(
                  onTap: () async {
                    final id = await showImportDialog(context);
                    if (id != null) onImported(id);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: surface(
                      context,
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.download_rounded),
                        SizedBox(width: 8),
                        Text(
                          'Перенести плейлист'.tr,
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Two-column grid of quick tiles: liked songs and a few playlists.
class _QuickGrid extends ConsumerWidget {
  const _QuickGrid({
    required this.likedCount,
    required this.likedCovers,
    required this.playlists,
    required this.onLiked,
  });

  final int likedCount;
  final List<String?> likedCovers;
  final List<Playlist> playlists;
  final VoidCallback onLiked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = <Widget>[
      _QuickTile(
        cover: const CoverCollage(
          urls: [],
          size: 56,
          radius: 14,
          icon: Icons.favorite_rounded,
          gradient: likedGradient,
        ),
        title: 'Любимые'.tr,
        subtitle: tracksLabel(likedCount),
        playContext: 'liked',
        onTap: onLiked,
      ),
      for (final p in playlists)
        _QuickTile(
          cover: CoverCollage(urls: [p.coverUrl], size: 56, radius: 14),
          title: p.name,
          subtitle: tracksLabel(p.count),
          playContext: 'playlist:${p.id}',
          onTap: () =>
              pushUnique(Navigator.of(context), PlaylistScreen.route(p.id)),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth > 560 ? 3 : 2;
          final w = (c.maxWidth - 10 * (cols - 1)) / cols;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [for (final t in tiles) SizedBox(width: w, child: t)],
          );
        },
      ),
    );
  }
}

class _QuickTile extends ConsumerWidget {
  const _QuickTile({
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.playContext,
  });

  final Widget cover;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// The tile lights up while music from this list plays.
  final String? playContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(playerProvider);
    return ValueListenableBuilder<String?>(
      valueListenable: player.playContext,
      builder: (context, ctx, _) {
        final mine = playContext != null && ctx == playContext;
        final playing =
            mine && ref.watch(playingProvider.select((v) => v.value ?? false));
        final accent = mine
            ? ref.watch(currentColorsProvider.select((c) => c.accent))
            : SegueColors.text;
        return _tile(context, mine, playing, accent);
      },
    );
  }

  Widget _tile(BuildContext context, bool mine, bool playing, Color accent) {
    return PressScale(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: surface(
          context,
          color: mine
              ? accent.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            cover,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: mine ? accent : null,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(color: SegueColors.textDim, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (mine)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: SizedBox(
                  width: 24,
                  height: 18,
                  child: EqualizerBars(active: playing, color: accent),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
