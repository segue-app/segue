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
  static Future<void> realCover(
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
    final url = await catalog
        .cover(
          name.artist,
          name.title,
          length: t.duration,
          minScore: video ? 70 : 0,
        )
        .catchError((Object _) => null);
    if (url != null) library.fillArtwork(t, url);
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

  /// Songs imported earlier and songs from YouTube still show video
  /// thumbnails: swap in album covers, a few at a time. Each song is looked up once (Deezer may not
  /// have it at all).
  Future<void> _albumCovers() async {
    final checked = <String>{
      ...(jsonDecode(library.getMeta('covers_checked') ?? '[]') as List)
          .cast<String>(),
    };
    final thumbs = [
      for (final t in library.tracksWithArtworkPrefix(
        'https://i.ytimg.com/',
        videos: true,
      ))
        if (!checked.contains(t.key)) t,
    ];
    for (var i = 0; i < thumbs.length && i < 400; i += 4) {
      final batch = thumbs.skip(i).take(4).toList();
      await Future.wait([
        for (final t in batch) realCover(library, catalog, t),
      ]);
      checked.addAll(batch.map((t) => t.key));
      library.setMeta('covers_checked', jsonEncode(checked.toList()));
    }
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
