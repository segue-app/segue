import 'package:flutter/material.dart';

import 'toast.dart';

import 'confirm.dart';

import 'package:flutter/rendering.dart' show RendererBinding;

import 'liquid_glass.dart';

import 'content_width.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/downloads/downloads.dart';
import '../../core/library/library.dart';

import 'package:segue_core/track.dart';

import '../../core/player/player.dart';
import '../theme/artwork_colors.dart';
import '../theme/theme.dart';
import 'artwork.dart';
import 'motion.dart';
import 'track_actions.dart';
import 'track_tile.dart';

import 'package:segue_core/l10n.dart';

/// 2×2 collage of the first covers, or a gradient tile with an icon.
class CoverCollage extends StatelessWidget {
  const CoverCollage({
    super.key,
    required this.urls,
    required this.size,
    this.radius = 20,
    this.icon = Icons.queue_music_rounded,
    this.gradient,
  });

  final List<String?> urls;
  final double size;
  final double radius;
  final IconData icon;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final covers = urls.whereType<String>().toSet().take(4).toList();
    if (gradient != null || covers.isEmpty) {
      return Container(
        width: size,
        height: size,
        decoration: surface(
          context,
          borderRadius: BorderRadius.circular(radius),
          color: SegueColors.surfaceHigh,
          gradient: gradient,
        ),
        child: Icon(
          icon,
          size: size * 0.4,
          color: Colors.white.withValues(alpha: 0.9),
        ),
      );
    }
    if (covers.length < 4) {
      return Artwork(url: covers.first, size: size, radius: radius);
    }
    final half = size / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: Wrap(
          children: [
            for (final u in covers) Artwork(url: u, size: half, radius: 0),
          ],
        ),
      ),
    );
  }
}

/// Header + play/shuffle + track list. Used for playlists and liked songs.
class TrackCollectionView extends ConsumerStatefulWidget {
  const TrackCollectionView({
    super.key,
    required this.title,
    required this.tracks,
    required this.cover,
    this.subtitle,
    this.actions = const [],
    this.onRemove,
    this.onReorder,
    this.emptyText,
    this.playContext,
  });

  /// Where these songs are ('liked', 'playlist:ID'): playing from here
  /// marks this list as the one playing.
  final String? playContext;

  final String title;
  final String? subtitle;
  final List<Track> tracks;
  final Widget cover;
  final List<Widget> actions;
  final void Function(Track track)? onRemove;

  /// Your own playlists: tracks can be dragged into another order
  /// (from, to as the final index).
  final void Function(int from, int to)? onReorder;
  final String? emptyText;

  @override
  ConsumerState<TrackCollectionView> createState() =>
      _TrackCollectionViewState();
}

class _TrackCollectionViewState extends ConsumerState<TrackCollectionView> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Positions in the full list of the songs that match the search.
  List<int> _matches(List<Track> tracks) {
    final words = _query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    return [
      for (var i = 0; i < tracks.length; i++)
        if (words.every(
          '${tracks[i].title} ${tracks[i].artist}'.toLowerCase().contains,
        ))
          i,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final subtitle = widget.subtitle;
    final tracks = widget.tracks;
    final cover = widget.cover;
    final actions = widget.actions;
    final onRemove = widget.onRemove;
    final emptyText = widget.emptyText;
    final playContext = widget.playContext;
    // Dragging songs makes no sense in a filtered list.
    final searching = _query.trim().isNotEmpty;
    final onReorder = searching ? null : widget.onReorder;
    final shown = searching
        ? _matches(tracks)
        : List<int>.generate(tracks.length, (i) => i);
    final accent = ref.watch(currentColorsProvider).accent;
    final player = ref.read(playerProvider);
    final wide = MediaQuery.sizeOf(context).width > 600;

    final buttons = Wrap(
      spacing: 10,
      runSpacing: 10,
      alignment: wide ? WrapAlignment.start : WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _PillButton(
          icon: Icons.play_arrow_rounded,
          label: 'Слушать'.tr,
          color: accent,
          filled: true,
          onTap: tracks.isEmpty
              ? null
              : () => player.playList(tracks, 0, context: playContext),
        ),
        _PillButton(
          icon: Icons.shuffle_rounded,
          label: 'Вперемешку'.tr,
          color: accent,
          onTap: tracks.isEmpty
              ? null
              : () => player.playList(
                  [...tracks]..shuffle(),
                  0,
                  context: playContext,
                ),
        ),
        ...actions,
      ],
    );

    final info = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle ?? tracksLabel(tracks.length),
          style: TextStyle(
            color: SegueColors.textDim,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        buttons,
      ],
    );

    // Wide: cover left, info right. Phone: stacked and centred. (No flex
    // children in the stacked case: the list gives unbounded height.)
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                cover,
                const SizedBox(width: 24),
                Expanded(child: info),
              ],
            )
          : Column(children: [cover, const SizedBox(height: 18), info]),
    );

    return WideScroll(
      builder: (context, side) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: ContentBox(child: header)),
          if (tracks.length > 1)
            SliverToBoxAdapter(
              child: ContentBox(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _search,
                    onChanged: (v) => setState(() => _query = v),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Поиск в списке'.tr,
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: searching
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.06),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (searching && shown.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Text(
                    'Ничего не нашлось'.tr,
                    style: TextStyle(color: SegueColors.textDim),
                  ),
                ),
              ),
            )
          else if (tracks.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  emptyText ?? 'Здесь пока пусто'.tr,
                  style: TextStyle(color: SegueColors.textDim),
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(8 + side, 0, 8 + side, 16),
              sliver: onReorder != null
                  ? SliverReorderableList(
                      itemCount: tracks.length,
                      onReorderItem: (from, to) => onReorder(from, to),
                      proxyDecorator: (child, _, _) => Material(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        child: child,
                      ),
                      itemBuilder: (context, i) => _ReorderRow(
                        key: ValueKey(tracks[i].key),
                        index: i,
                        builder: (grip) => TrackTile(
                          tracks: tracks,
                          index: i,
                          playContext: playContext,
                          trailing: grip,
                          onRemove: onRemove == null
                              ? null
                              : () => onRemove(tracks[i]),
                        ),
                      ),
                    )
                  : SliverList.builder(
                      itemCount: shown.length,
                      // A found song plays the whole list from it.
                      itemBuilder: (context, i) => StaggeredEntrance(
                        key: ValueKey(tracks[shown[i]].key),
                        index: i % 12,
                        child: TrackTile(
                          tracks: tracks,
                          index: shown[i],
                          playContext: playContext,
                          onRemove: onRemove == null
                              ? null
                              : () => onRemove(tracks[shown[i]]),
                        ),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? SegueColors.ink : SegueColors.text;
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: PressScale(
        onTap: onTap,
        child: AnimatedContainer(
          duration: SegueMotion.slow,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: surface(
            context,
            color: filled ? color : Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(color: fg, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small round icon button used in collection headers.
class HeaderIconButton extends StatelessWidget {
  const HeaderIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Padding(
      padding: EdgeInsets.zero,
      child: PressScale(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: surface(
            context,
            color: Colors.white.withValues(alpha: 0.08),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 22),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

const likedGradient = LinearGradient(
  colors: [Color(0xFFFF6B81), Color(0xFF8E5CFF)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

/// Header button: download every track of a list that isn't saved yet;
/// once all are, the same button takes them off the device again (asked
/// first), so an album downloaded in one tap goes in one tap too.
class DownloadAllButton extends ConsumerWidget {
  const DownloadAllButton({super.key, required this.tracks});

  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(downloadedKeysProvider);
    final missing = [
      for (final t in tracks)
        if (t.source != SourceKind.local && !saved.contains(t.key)) t,
    ];
    final here = [
      for (final t in tracks)
        if (saved.contains(t.key)) t,
    ];
    final all = missing.isEmpty && here.isNotEmpty;
    return HeaderIconButton(
      icon: all ? Icons.download_done_rounded : Icons.download_rounded,
      tooltip: all ? 'Удалить с устройства'.tr : 'Скачать все'.tr,
      onTap: () async {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (all) {
          final ok = await confirmDialog(
            context,
            title: 'Удалить скачанные треки?'.tr,
            message: '{0} удалятся с устройства. В библиотеке и плейлисте они останутся.'
                .trArgs([tracksLabel(here.length)]),
          );
          if (!ok) return;
          final downloads = ref.read(downloadsProvider);
          for (final t in here) {
            await downloads.delete(t);
          }
          messenger?.showSnackBar(
            segueToast(
              'Удалено с устройства: {0}'.trArgs([tracksLabel(here.length)]),
            ),
          );
          return;
        }
        if (missing.isEmpty) return;
        ref.read(downloadsProvider).download(missing);
        messenger?.showSnackBar(
          segueToast('Скачиваем {0}'.trArgs([tracksLabel(missing.length)])),
        );
      },
    );
  }
}

/// A song in a list that can be reordered. With a mouse the grip shows on
/// hover, so the list isn't a column of grips; on touch it stays, faint.
class _ReorderRow extends StatefulWidget {
  const _ReorderRow({super.key, required this.index, required this.builder});

  final int index;

  /// The row, given the grip to put at its end: inside the row, so a
  /// swipe moves it along with the song.
  final Widget Function(Widget grip) builder;

  @override
  State<_ReorderRow> createState() => _ReorderRowState();
}

class _ReorderRowState extends State<_ReorderRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final mouse = RendererBinding.instance.mouseTracker.mouseIsConnected;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: widget.builder(
        // Grab here to move the song (a long press on the song itself
        // opens its menu).
        ReorderableDragStartListener(
          index: widget.index,
          child: MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: AnimatedOpacity(
              duration: SegueMotion.fast,
              opacity: !mouse ? 0.6 : (_hover ? 1 : 0),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 14,
                ),
                child: Icon(
                  Icons.drag_handle_rounded,
                  color: SegueColors.textDim,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
