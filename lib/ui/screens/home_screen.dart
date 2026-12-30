import '../widgets/friendly_error.dart';
import '../widgets/segue_sheet.dart';

import 'package:flutter/material.dart';

import '../widgets/liquid_glass.dart';

import '../widgets/content_width.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/track_tile.dart';

import '../theme/artwork_colors.dart';

import '../../core/catalog/wave.dart';
import '../../core/catalog/wave_settings.dart';
import '../widgets/wave_art.dart';

import '../../core/catalog/deezer.dart';

import '../../core/library/library.dart';

import 'package:segue_core/track.dart';

import '../../core/player/player.dart';
import '../theme/theme.dart';
import '../widgets/artwork.dart';
import '../widgets/collection.dart';
import '../widgets/import_dialog.dart';
import 'devices_screen.dart';
import '../widgets/motion.dart';
import '../widgets/nav.dart';
import '../widgets/track_actions.dart';
import 'library_screen.dart';
import 'playlist_screen.dart';
import '../widgets/slow_ticker.dart';

import 'package:segue_core/l10n.dart';

import 'smart_playlist_screen.dart';
import 'stats_screen.dart';
import 'year_review.dart';
import 'mix_screen.dart';
import '../widgets/h_scroll.dart';
import '../widgets/segue_loader.dart';
import '../../core/catalog/home_feed.dart';
import 'album_screen.dart';
import 'artist_screen.dart';
import '../../core/catalog/catalog.dart';

part 'home_sections.dart';
part 'home_wave.dart';
part 'home_shelves.dart';
part 'home_welcome.dart';

/// Start page: quick access to liked songs and playlists, and what you
/// listened to recently.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.onOpenSearch,
    required this.onOpenLibrary,
  });

  final VoidCallback onOpenSearch;
  final VoidCallback onOpenLibrary;

  static String _greeting() {
    final h = DateTime.now().hour;
    if (h < 5) return 'Доброй ночи'.tr;
    if (h < 12) return 'Доброе утро'.tr;
    if (h < 18) return 'Добрый день'.tr;
    return 'Добрый вечер'.tr;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentlyPlayedProvider);
    final liked = ref.watch(likedTracksProvider);
    final playlists = ref.watch(playlistsProvider);
    final empty = recent.isEmpty && liked.isEmpty && playlists.isEmpty;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: WideScroll(
          max: 820,
          builder: (context, side) => ListView(
            padding: EdgeInsets.fromLTRB(side, 0, side, 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                child: Text(_greeting(), style: SegueText.screen),
              ),
              const _WaveCard(),
              const SizedBox(height: 12),
              const _Radios(),
              const SizedBox(height: 18),
              const _Continue(),
              if (empty)
                _Welcome(
                  onSearch: onOpenSearch,
                  onImported: (id) => pushUnique(
                    Navigator.of(context),
                    PlaylistScreen.route(id),
                  ),
                )
              else ...[
                _QuickGrid(
                  likedCount: liked.length,
                  likedCovers: [for (final t in liked.take(4)) t.artworkUrl],
                  playlists: playlists.take(5).toList(),
                  onLiked: () {
                    ref.read(librarySectionProvider.notifier).state =
                        LibrarySection.liked;
                    onOpenLibrary();
                  },
                ),
                const _YearReview(),
                const _ForYou(),
                const _NewReleases(),
                const _YourArtists(),
                if (recent.isNotEmpty) ...[
                  _SectionTitle('Недавно слушали'.tr),
                  _Shelf(
                    tracks: recent.take(20).toList(),
                    // At the end of the row: the whole history.
                    more: (
                      label: 'Вся история'.tr,
                      icon: Icons.history_rounded,
                      onTap: () {
                        ref.read(librarySectionProvider.notifier).state =
                            LibrarySection.history;
                        onOpenLibrary();
                      },
                    ),
                  ),
                ],
                if (liked.isNotEmpty) ...[
                  _SectionTitle('Из любимого'.tr),
                  _Shelf(tracks: liked.take(20).toList()),
                ],
              ],
              _SectionTitle('Подборки'.tr),
              const _Mixes(),
              _SectionTitle('Чарты'.tr),
              const _Charts(),
            ],
          ),
        ),
      ),
    );
  }
}
