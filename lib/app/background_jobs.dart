import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/catalog/deezer.dart';
import '../core/catalog/wave.dart';
import '../core/import/library_import.dart';
import '../core/library/library_store.dart';
import '../core/local/local_library.dart';
import '../core/lyrics/lyrics_service.dart';

import 'package:segue_core/track.dart';

import '../core/player/player_handler.dart';

import 'package:segue_sources/match_source.dart';

import '../core/sync/relay.dart';
import '../core/sync/shared_playlists.dart';
import '../core/sync/sync_service.dart';

/// Work that runs after launch, in the background. None of it may hold up
/// the first frame or stop the app from opening when it fails: each job
/// catches and logs its own errors.
class BackgroundJobs {
  BackgroundJobs({
    required this.library,
    required this.handler,
    required this.catalog,
    required this.match,
    required this.localLibrary,
    required this.wave,
    required this.sync,
    required this.relay,
    required this.sharedPlaylists,
  });

  final LibraryStore library;
  final SegueAudioHandler handler;
  final Catalog catalog;
  final MatchSource match;
  final LocalLibrary localLibrary;
  final Wave wave;
  final SyncService sync;
  final Relay relay;
  final SharedPlaylists sharedPlaylists;

  void start() {
    // Re-open saved music folders and pick up new files.
    _run('local', localLibrary.start);
    _run('fix artists', _fixSpotifyArtists);
    _run('covers', _albumCovers);
    // Local network first (it also finds out this device's name), then
    // the internet relay.
    _run('sync off', sync.start);
    _run('relay off', _startRelay);
    _run('shared playlists', sharedPlaylists.start);
    // "Открытия недели", put together once a week, after the start.
    Timer(const Duration(seconds: 20), () {
      _run('discoveries', wave.refreshDiscoveries);
    });
  }

  static void _run(String name, Future<void> Function() job) {
    unawaited(
      Future.sync(job).catchError((Object e) => debugPrint('$name: $e')),
    );
  }

  /// Imported songs come without covers, and songs found on YouTube have a
  /// frame from the video: the album's from Deezer (sharp, square), the
  /// video thumbnail meanwhile or if Deezer doesn't have it.
  /// False when Deezer couldn't be asked (offline, refused): worth asking
  /// again later.
  static Future<bool> realCover(
    LibraryStore library,
    Catalog catalog,
    Track t,
  ) async {
    // A YouTube video names the song in its title ("Artist - Song
    // (Official Video)"), the channel isn't always the artist: only a
    // confident match replaces the frame from the video.
    final video = t.source == SourceKind.youtube;
    final name = video
        ? LyricsService.nameOf(t)
        : (artist: t.artist, title: MatchSource.coreTitle(t.title));
    final String? url;
    try {
      url = await catalog.cover(
        name.artist,
        name.title,
        length: t.duration,
        minScore: video ? 70 : 0,
      );
    } catch (_) {
      return false;
    }
    if (url != null) library.fillArtwork(t, url);
    return true;
  }

  /// Old Spotify imports stored artist links instead of names: fix them
  /// and let those songs be found again.
  Future<void> _fixSpotifyArtists() async {
    final fixed = await LibraryImporter.fixSpotifyArtists(library);
    if (fixed.isEmpty) return;
    for (final k in fixed.keys) {
      library.kvRemove(Kv.match, k);
      match.forget(k);
    }
    handler.updateTracks(fixed);
    debugPrint('fixed ${fixed.length} imported artists');
  }

  /// Songs imported without a cover (Spotify export files carry only
  /// names), songs imported earlier and songs from YouTube with a frame
  /// from the video: album covers from Deezer, a few at a time. Each song
  /// is looked up once (Deezer may not have it at all). Runs at launch and
  /// again when songs are added (an import, another device's library).
  Future<void> _albumCovers() async {
    await _coverPass();
    Timer? soon;
    library.changeKinds.listen((kind) {
      if (kind != LibChange.edit && kind != LibChange.synced) return;
      soon?.cancel();
      soon = Timer(
        const Duration(seconds: 3),
        () => _run('covers', _coverPass),
      );
    });
  }

  bool _covering = false;
  bool _again = false;

  Future<void> _coverPass() async {
    if (_covering) {
      _again = true;
      return;
    }
    _covering = true;
    try {
      do {
        _again = false;
        await _coverOnce();
      } while (_again);
    } finally {
      _covering = false;
    }
  }

  Future<void> _coverOnce() => fillCovers(library, catalog);

  /// One pass over the songs still without an album cover (see
  /// [_albumCovers]). [pause]: between batches, for Deezer's limit.
  @visibleForTesting
  static Future<void> fillCovers(
    LibraryStore library,
    Catalog catalog, {
    Duration pause = const Duration(milliseconds: 500),
  }) async {
    final checked = <String>{
      ...(jsonDecode(library.getMeta('covers_checked') ?? '[]') as List)
          .cast<String>(),
    };
    final todo = [
      // Blank squares first: they look broken, a video frame doesn't.
      for (final t in library.tracksWithoutArtwork())
        if (!checked.contains(t.key)) t,
      for (final t in library.tracksWithArtworkPrefix(
        'https://i.ytimg.com/',
        videos: true,
      ))
        if (!checked.contains(t.key)) t,
    ];
    var failures = 0;
    for (var i = 0; i < todo.length; i += 4) {
      final batch = todo.skip(i).take(4).toList();
      final ok = await Future.wait([
        for (final t in batch) realCover(library, catalog, t),
      ]);
      for (var j = 0; j < batch.length; j++) {
        if (ok[j]) checked.add(batch[j].key);
      }
      // Offline or refused: the rest waits for the next launch.
      failures = ok.contains(true) ? 0 : failures + 1;
      if (failures >= 3) break;
      if (i % 40 == 0 || i + 4 >= todo.length) {
        library.setMeta('covers_checked', jsonEncode(checked.toList()));
      }
      // Deezer allows 50 requests in 5 seconds.
      await Future<void>.delayed(pause);
    }
    library.setMeta('covers_checked', jsonEncode(checked.toList()));
  }

  /// The relay doesn't wait for Bonjour (which can hang on some networks),
  /// only for this device's name, and not for long.
  Future<void> _startRelay() async {
    for (var i = 0; i < 30 && !sync.ready.value; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await relay.start();
  }
}
