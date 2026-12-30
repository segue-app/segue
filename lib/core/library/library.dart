import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:segue_core/track.dart';

import 'library_store.dart';
import 'search_history.dart';

export 'library_store.dart';

/// Opened in bootstrap() and overridden there.
final libraryProvider = Provider<LibraryStore>(
  (ref) =>
      throw UnimplementedError('libraryProvider is overridden in bootstrap()'),
);

/// Ticks on the library writes of one area; providers below re-read
/// through it. Before, every write (a play recorded, a peer saved after a
/// sync, a cover found) re-ran every query and decoded every liked song.
final _version = StreamProvider.family<int, _Area>((ref, area) {
  var v = 0;
  return ref
      .watch(libraryProvider)
      .changeKinds
      .where(area.kinds.contains)
      .map((_) => ++v);
});

enum _Area {
  /// Likes, playlists, saved albums and the songs' own data.
  music({LibChange.edit, LibChange.synced, LibChange.artwork}),

  /// What was played (and the smart lists made from it and from likes).
  plays({
    LibChange.history,
    LibChange.edit,
    LibChange.synced,
    LibChange.artwork,
  }),
  downloads({LibChange.downloads, LibChange.artwork}),
  local({LibChange.local}),
  peers({LibChange.peers});

  const _Area(this.kinds);
  final Set<LibChange> kinds;
}

T _read<T>(
  Ref ref,
  T Function(LibraryStore s) read, [
  _Area area = _Area.music,
]) {
  ref.watch(_version(area));
  return read(ref.watch(libraryProvider));
}

final likedKeysProvider = Provider<Set<String>>(
  (ref) => _read(ref, (s) => s.likedKeys()),
);

final likedTracksProvider = Provider<List<Track>>(
  (ref) => _read(ref, (s) => s.likedTracks()),
);

/// Things saved to the library of one [kind] ('album', …), newest first,
/// as stored. What they are is up to the module that saved them.
final savedProvider = Provider.family<List<Map<String, dynamic>>, String>(
  (ref, kind) => _read(ref, (s) => s.saved(kind)),
);

final playlistsProvider = Provider<List<Playlist>>(
  (ref) => _read(ref, (s) => s.playlists()),
);

final playlistTracksProvider = Provider.family<List<Track>, String>(
  (ref, id) => _read(ref, (s) => s.playlistTracks(id)),
);

final recentlyPlayedProvider = Provider<List<Track>>(
  (ref) => _read(ref, (s) => s.recentlyPlayed(), _Area.plays),
);

final listeningHistoryProvider = Provider<List<(Track, DateTime)>>(
  (ref) => _read(ref, (s) => s.listeningHistory(), _Area.plays),
);

final peersProvider = Provider<List<Peer>>(
  (ref) => _read(ref, (s) => s.peers(), _Area.peers),
);

final downloadedKeysProvider = Provider<Set<String>>(
  (ref) => _read(ref, (s) => s.downloadedKeys(), _Area.downloads),
);

final downloadedTracksProvider = Provider<List<Track>>(
  (ref) => _read(ref, (s) => s.downloadedTracks(), _Area.downloads),
);

final localTracksProvider = Provider<List<Track>>(
  (ref) => _read(ref, (s) => s.localTracks(), _Area.local),
);

final foldersProvider = Provider<List<String>>(
  (ref) =>
      _read(ref, (s) => [for (final f in s.folders()) f.path], _Area.local),
);

/// Smart playlists, put together from listening (see LibraryStore).
enum SmartList { onRepeat, forgotten, newLikes, discoveries }

final smartTracksProvider = Provider.family<List<Track>, SmartList>(
  (ref, kind) => _read(
    ref,
    (s) => switch (kind) {
      SmartList.onRepeat => s.smartOnRepeat(),
      SmartList.forgotten => s.smartForgotten(),
      SmartList.newLikes => s.smartNewLikes(),
      SmartList.discoveries => s.discoveries(),
    },
    _Area.plays,
  ),
);

final searchHistoryProvider = Provider<SearchHistory>(
  (ref) => SearchHistory(ref.read(libraryProvider)),
);

/// Listening stats for a stretch of time (milliseconds since the epoch,
/// end not included); re-read when something new is played.
final statsProvider = Provider.family<ListeningStats, ({int from, int to})>(
  (ref, p) => _read(
    ref,
    (s) => s.stats(
      DateTime.fromMillisecondsSinceEpoch(p.from),
      DateTime.fromMillisecondsSinceEpoch(p.to),
    ),
    _Area.plays,
  ),
);

/// How many plays fall in a stretch of time: a single count, for the
/// home screen's "year in review" card, which only needs to know if
/// there's enough to show.
final playCountProvider = Provider.family<int, ({int from, int to})>(
  (ref, p) => _read(
    ref,
    (s) => s.playCount(
      DateTime.fromMillisecondsSinceEpoch(p.from),
      DateTime.fromMillisecondsSinceEpoch(p.to),
    ),
    _Area.plays,
  ),
);
