import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/library.dart';

import 'package:segue_core/track.dart';

import 'taste.dart';
import 'wave.dart';
import 'deezer.dart';

// Wave and taste, made in bootstrap() and overridden there.

/// Created in bootstrap() and overridden there.
final waveProvider = Provider<Wave>(
  (ref) =>
      throw UnimplementedError('waveProvider is overridden in bootstrap()'),
);

/// Created in bootstrap() and overridden there.
final tasteProvider = Provider<Taste>(
  (ref) =>
      throw UnimplementedError('tasteProvider is overridden in bootstrap()'),
);

final catalogProvider = Provider<Catalog>((ref) => Catalog());

final artistByNameProvider = FutureProvider.family<Artist?, String>(
  (ref, name) => ref.read(catalogProvider).findArtist(name),
);

final artistPageProvider = FutureProvider.family<ArtistPage, int>((
  ref,
  id,
) async {
  final c = ref.read(catalogProvider);
  final artist = await c.artist(id);
  final (top, albums, related) = await (
    c.topTracks(id),
    c.albums(id, artist.name),
    c.related(id).catchError((Object _) => <Artist>[]),
  ).wait;
  return (artist: artist, top: top, albums: albums, related: related);
});

/// Every song of an artist: the popular ones first, then the releases from
/// newest to oldest (a song on a single and an album appears once).
final artistAllTracksProvider = FutureProvider.family<List<Track>, int>((
  ref,
  id,
) async {
  final c = ref.read(catalogProvider);
  final artist = await c.artist(id);
  final (top, albums) = await (
    c.topTracks(id, limit: 100),
    c.albums(id, artist.name),
  ).wait;
  final out = <Track>[];
  final seen = <String>{};
  void add(Iterable<Track> ts) {
    for (final t in ts) {
      final key = t.title.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (seen.add(key)) out.add(t);
    }
  }

  add(top);
  // Six releases at a time: quick, and polite to the API.
  for (var i = 0; i < albums.length; i += 6) {
    final batch = await Future.wait([
      for (final a in albums.skip(i).take(6))
        c.album(a.id).then((r) => r.$2).catchError((Object _) => <Track>[]),
    ]);
    for (final ts in batch) {
      add(ts);
    }
  }
  return out;
});

final albumPageProvider = FutureProvider.family<(Album, List<Track>), int>(
  (ref, id) => ref.read(catalogProvider).album(id),
);

final mixesProvider = FutureProvider.family<List<Mix>, String?>(
  (ref, theme) => ref.read(catalogProvider).mixes(theme),
);

final mixPageProvider = FutureProvider.family<(Mix, List<Track>), int>(
  (ref, id) => ref.read(catalogProvider).mix(id),
);

final chartProvider = FutureProvider.family<List<Track>, int>(
  (ref, genre) => ref.read(catalogProvider).chart(genre: genre),
);

final artistSearchProvider = FutureProvider.autoDispose
    .family<List<Artist>, String>(
      (ref, q) => q.trim().length < 2
          ? Future.value(const [])
          : ref.read(catalogProvider).searchArtists(q),
    );

/// Albums added to the library, newest first.
final savedAlbumsProvider = Provider<List<Album>>(
  (ref) => [
    for (final j in ref.watch(savedProvider('album'))) ?Album.fromSaved(j),
  ],
);
