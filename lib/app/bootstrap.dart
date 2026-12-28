import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../core/app_visibility.dart';

import 'package:segue_beats/beat_service.dart';

import '../core/catalog/deezer.dart';
import '../core/catalog/taste.dart';
import '../core/catalog/wave.dart';
import '../core/catalog/wave_settings.dart';
import '../core/diag/app_log.dart';
import '../core/dj/auto_dj.dart';
import '../core/downloads/audio_cache.dart';
import '../core/downloads/download_manager.dart';
import '../core/downloads/downloads.dart';
import '../core/downloads/temp_cleanup.dart';
import '../core/import/import.dart';
import '../core/import/playlist_importer.dart';
import '../core/integrations/car_browser.dart';
import '../core/integrations/discord.dart';
import '../core/integrations/home_widgets.dart';
import '../core/integrations/lastfm.dart';
import '../core/integrations/windows_media.dart';
import '../core/library/library.dart';
import '../core/lights/light_sync.dart';
import '../core/local/local_library.dart';
import '../core/net/net_proxy.dart';
import '../core/settings/settings.dart';

import 'package:segue_core/track.dart';

import '../core/player/player.dart';
import '../core/player/resume.dart';
import '../core/player/trims.dart';
import '../core/player/voice_intent.dart';

import 'package:segue_sources/audius_source.dart';
import 'package:segue_sources/match_source.dart';
import 'package:segue_sources/music_source.dart';
import 'package:segue_sources/soundcloud_source.dart';

import '../core/sources/sources.dart';

import 'package:segue_sources/sponsorblock.dart';
import 'package:segue_sources/stand_in.dart';
import 'package:segue_sources/youtube_source.dart';

import '../core/sync/connect.dart';
import '../core/sync/jam.dart';
import '../core/sync/relay.dart';
import '../core/sync/shared_playlists.dart';
import '../core/sync/sync.dart';
import '../core/sync/sync_service.dart';
import 'background_jobs.dart';
import '../core/catalog/catalog.dart';
import '../core/dj/dj.dart';
import '../core/integrations/integrations.dart';
import '../core/lights/lights.dart';

/// The composition root: every service is made here, once, and wired to
/// the others through the hooks they expose. Modules never build each
/// other; what crosses a module goes through this file.
///
/// Each step below owns one concern and returns what the next ones need.
Future<List<Override>> bootstrap() async {
  // Seek copies and installed updates left by earlier runs.
  unawaited(TempCleanup.run());
  AppVisibility.attach();
  unawaited(AppLog.start());
  await WindowsMedia.init();

  // The user's proxy before the first request (YouTube warms up at once).
  NetProxy.install();
  final library = await LibraryStore.open();
  final saved = _savedSettings(library);
  NetProxy.use(NetProxy.parse(saved.netProxy));

  final src = _sources();
  _mirrors(src.youtube, library, saved);
  final handler = await initPlayer(src.all);
  if (NetProxy.current != null) {
    unawaited(handler.useHttpProxy(NetProxy.forMpv));
  }
  final catalog = Catalog();

  final store = _storage(library, handler, src);
  _matching(library, handler, catalog, src.match);
  final taste = Taste(library);
  final listening = _listening(library, handler, catalog, src, taste);
  final net = _network(library, handler);
  final dj = _dj(library, handler, store.audioCache);
  final localLibrary = LocalLibrary(library)
    ..findCover = (artist, title, length, minScore) => catalog.cover(
      artist,
      MatchSource.coreTitle(title),
      length: length,
      minScore: minScore,
    );

  // Player preferences.
  handler.setVolume(double.tryParse(library.getMeta('volume') ?? '') ?? 1);
  final ao = library.getMeta('android_ao');
  if (ao != null) unawaited(handler.useAudioOutput(ao));
  handler.onAudioOutputChanged = (ao) => library.setMeta('android_ao', ao);
  HomeWidgets(handler).attach();
  DiscordPresence().attach(handler);
  WindowsMedia().attach(handler);
  final lastFm = LastFm(library)..attach(handler);
  // Where listening stopped, for "Продолжить" on the home screen.
  final resume = ResumePoint(library, handler)..attach();
  handler.car = CarBrowser(
    library: library,
    playList: handler.playList,
    waveTitle: () => Wave.myWaveTitle,
    startWave: () => listening.wave.myWave(WaveSettingsNotifier.load(library)),
    search: (q) => src.youtube.search(q, limit: 25),
  );
  // Not awaited: a search by voice shouldn't hold up the first frame.
  unawaited(VoiceIntent.listen((q) => handler.playFromSearch(q)));

  BackgroundJobs(
    library: library,
    handler: handler,
    catalog: catalog,
    match: src.match,
    localLibrary: localLibrary,
    wave: listening.wave,
    sync: net.sync,
    relay: net.relay,
    sharedPlaylists: net.sharedPlaylists,
  ).start();

  final importer = PlaylistImporter()
    ..soundcloudClientId = src.soundcloud.clientId;

  return [
    sourcesProvider.overrideWithValue(src.all),
    playerProvider.overrideWithValue(handler),
    libraryProvider.overrideWithValue(library),
    importerProvider.overrideWithValue(importer),
    syncProvider.overrideWithValue(net.sync),
    connectProvider.overrideWithValue(net.connect),
    jamProvider.overrideWithValue(net.jam),
    downloadsProvider.overrideWithValue(store.downloads),
    audioCacheProvider.overrideWithValue(store.audioCache),
    catalogProvider.overrideWithValue(catalog),
    waveProvider.overrideWithValue(listening.wave),
    resumeProvider.overrideWithValue(resume),
    tasteProvider.overrideWithValue(taste),
    autoDjProvider.overrideWithValue(dj.autoDj),
    lightSyncProvider.overrideWithValue(dj.lights),
    sharedPlaylistsProvider.overrideWithValue(net.sharedPlaylists),
    localLibraryProvider.overrideWithValue(localLibrary),
    lastFmProvider.overrideWithValue(lastFm),
    trimStoreProvider.overrideWithValue(listening.trims),
  ];
}

/// The settings as stored, before the app's own state is up.
AppSettings _savedSettings(LibraryStore library) {
  try {
    final raw = library.getMeta('appearance');
    if (raw != null) {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    }
  } catch (_) {}
  return const AppSettings();
}

/// The user's own mirrors first, and the public ones that answered last
/// time, remembered between launches.
void _mirrors(YouTubeSource youtube, LibraryStore library, AppSettings s) {
  final m = youtube.mirrors..own = s.ownMirrors;
  try {
    m.remembered = (jsonDecode(library.getMeta('mirrors_good') ?? '[]') as List)
        .cast<String>();
  } catch (_) {}
  m.onGood = (good) => library.setMeta('mirrors_good', jsonEncode(good));
}

typedef _Sources = ({
  Map<SourceKind, MusicSource> all,
  YouTubeSource youtube,
  SoundCloudSource soundcloud,
  MatchSource match,
});

/// Where songs come from.
_Sources _sources() {
  final soundcloud = SoundCloudSource();
  final audius = AudiusSource();
  final youtube = YouTubeSource();
  unawaited(youtube.warmUp());
  final match = MatchSource(youtube);
  // Songs YouTube won't play here come from SoundCloud or Audius instead.
  final standIn = StandIn([soundcloud, audius]);
  youtube.standIn = standIn.resolve;
  return (
    all: {
      SourceKind.soundcloud: soundcloud,
      SourceKind.youtube: youtube,
      SourceKind.audius: audius,
      SourceKind.match: match,
      SourceKind.local: LocalSource(),
    },
    youtube: youtube,
    soundcloud: soundcloud,
    match: match,
  );
}

/// What the player reads from and keeps on the device: plays, downloads,
/// the audio cache, loudness.
({DownloadManager downloads, AudioCache audioCache}) _storage(
  LibraryStore library,
  SegueAudioHandler handler,
  _Sources src,
) {
  handler.onTrackStarted = library.recordPlay;
  // The heart in the media notification.
  handler.isLiked = library.isLiked;
  handler.toggleLike = (t) => library.setLiked(t, !library.isLiked(t));
  library.changes.listen((_) => handler.likesChanged());
  if (Platform.isAndroid) {
    unawaited(
      DeviceInfoPlugin().androidInfo
          .then((i) {
            handler.heartAsFastForward = i.version.sdkInt < 33;
            handler.likesChanged();
          })
          .catchError((Object _) {}),
    );
  }
  final downloads = DownloadManager(library: library, sources: src.all);
  // Recently played songs kept on the device: instant start, offline.
  final audioCache = AudioCache(
    library: library,
    downloads: downloads,
    sources: src.all,
  )..attach(handler);
  handler.localPathFor = (t) =>
      library.downloadedPath(t) ?? audioCache.pathFor(t);
  // Loudness of tracks played before, for files that don't carry it
  // (one row per song: nothing big is read at launch or rewritten).
  handler.storedLoudness = (t) =>
      (library.kvGet(Kv.loud, t.key) as num?)?.toDouble();
  handler.saveLoudness = (t, db) {
    if (library.kvGet(Kv.loud, t.key) == db) return;
    library.kvPut(Kv.loud, t.key, db);
  };
  handler.seekableCopy = downloads.seekableCopy;
  return (downloads: downloads, audioCache: audioCache);
}

/// Imported songs (Spotify, Yandex…) and the YouTube versions that play
/// them.
void _matching(
  LibraryStore library,
  SegueAudioHandler handler,
  Catalog catalog,
  MatchSource match,
) {
  // YouTube matches are remembered, so a song found once starts without
  // searching again.
  match.recall = (key) {
    final j = library.kvGet(Kv.match, key);
    return j is Map ? Track.fromJson(j.cast<String, dynamic>()) : null;
  };
  match.onMatched = (imported, found) {
    if (found.artworkUrl != null) {
      library.fillArtwork(imported, found.artworkUrl!);
    }
    unawaited(BackgroundJobs.realCover(library, catalog, imported));
    library.kvPut(Kv.match, imported.key, found.toJson());
  };
  // Handoffs carry the exact YouTube version of imported songs.
  handler.matchOf = match.matched;
  handler.adoptMatch = (imported, version) {
    if (match.matched(imported)?.id != version.id) {
      match.choose(imported, version);
    }
  };
}

/// What you hear next and how it learns: taste, My wave, trims and the
/// music's real start and end.
({Wave wave, TrimStore trims}) _listening(
  LibraryStore library,
  SegueAudioHandler handler,
  Catalog catalog,
  _Sources src,
  Taste taste,
) {
  final wave = Wave(
    catalog,
    library,
    handler,
    taste: taste,
    youtube: src.youtube,
    videoIdOf: (t) =>
        t.source == SourceKind.match ? src.match.matched(t)?.id : null,
  );
  // My wave learns from how you listen.
  handler.onTrackLeft = (t, played, length, skipped) {
    taste.record(t, played, length, skipped);
    wave.heard(t, played, length, skipped);
    // In the wave, an artist you keep skipping leaves the queue at once.
    if (handler.waveTitle.value != null && taste.artist(t.artist) <= -3) {
      final a = Taste.norm(t.artist);
      handler.removeUpcomingWhere((x) => Taste.norm(x.artist) == a);
    }
  };
  library.onLikeChanged = (t, liked) {
    if (!liked) return;
    taste.liked(t);
    unawaited(wave.liked(t).catchError((Object e) => debugPrint('wave: $e')));
  };
  final trims = TrimStore(library);
  handler.trimFor = (t) {
    final trim = trims.of(t);
    return trim == null ? null : (start: trim.start, end: trim.end);
  };
  // DJ mix: where the music is in music videos (SponsorBlock) and tempos.
  final sponsorBlock = SponsorBlock();
  handler.autoBounds = (t) async {
    final id = switch (t.source) {
      SourceKind.youtube => t.id,
      SourceKind.match => src.match.matched(t)?.id,
      _ => null,
    };
    return id == null ? null : sponsorBlock.musicBounds(id);
  };
  handler.bpmFor = (t) => catalog.bpm(t.artist, t.title);
  return (wave: wave, trims: trims);
}

/// Other devices: local network sync, the internet relay, remote control,
/// jams and shared playlists. Nothing here may block the app from opening:
/// they are started later, by [BackgroundJobs].
({
  SyncService sync,
  Relay relay,
  Connect connect,
  JamService jam,
  SharedPlaylists sharedPlaylists,
})
_network(LibraryStore library, SegueAudioHandler handler) {
  final sync = SyncService(library: library, player: handler);
  final relay = Relay(
    library: library,
    player: handler,
    deviceName: () => sync.deviceName,
  );
  // Back in front (a phone unlocked): reconnect at once.
  AppLifecycleListener(onResume: relay.wake);
  return (
    sync: sync,
    relay: relay,
    connect: Connect(
      sync: sync,
      relay: relay,
      library: library,
      player: handler,
    ),
    jam: JamService(
      player: handler,
      deviceId: library.deviceId,
      name: () => sync.deviceName,
    ),
    sharedPlaylists: SharedPlaylists(
      library: library,
      deviceName: () => sync.deviceName,
    ),
  );
}

/// Beats, the auto DJ and lights in time with the music.
({AutoDj autoDj, LightSync lights}) _dj(
  LibraryStore library,
  SegueAudioHandler handler,
  AudioCache audioCache,
) {
  // Beats of the songs' ends and starts, for mixes that line them up.
  final beats = handler.beats = BeatService(
    uriFor: handler.analysisUri,
    get: (key) => library.kvGet(Kv.beat, key),
    put: (key, json) => library.kvPut(Kv.beat, key, json),
  );
  return (
    autoDj: AutoDj(player: handler, beats: beats, cache: audioCache),
    // Device-local, not synced.
    lights: LightSync(
      player: handler,
      load: () => library.getMeta('lights'),
      save: (j) => library.setMeta('lights', j),
    ),
  );
}
