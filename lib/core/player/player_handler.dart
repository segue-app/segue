import 'dart:async';
import 'dart:math' as math;
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide Track;

import '../app_visibility.dart';

import 'package:segue_core/track.dart';
import 'package:segue_sources/music_source.dart';
import 'package:segue_beats/beat_grid.dart';
import 'package:segue_beats/beat_service.dart';

import 'audio_fx.dart';
import 'gain.dart';
import 'media_browser.dart';
import 'mix_plan.dart';

export 'mix_plan.dart' show DjState;
import 'remote_output.dart';
import 'sleep_timer.dart';
import 'chunked_source.dart';
import 'hls_proxy.dart';

import 'package:segue_core/l10n.dart';

part 'handler_dj.dart';
part 'handler_gapless.dart';
part 'handler_handoff.dart';
part 'handler_loading.dart';
part 'handler_mix.dart';
part 'handler_queue.dart';
part 'handler_remote.dart';
part 'handler_streams.dart';
part 'handler_volume.dart';

/// What other devices need from a player: hand playback over, and control
/// it remotely ("Spotify Connect").
abstract interface class PlaybackControl {
  Map<String, dynamic> snapshot();

  /// Music is playing (cheap: no snapshot of the queue).
  bool get isPlaying;
  Future<void> restore(Map<String, dynamic> snapshot);
  Future<void> pause();
  Future<void> play();
  Future<void> seek(Duration position);
  Future<void> skipToNext();
  Future<void> skipToPrevious();
  Future<void> skipToQueueItem(int index);
  Future<void> setVolume(double volume);
  Future<void> addNext(Track track);

  /// Fires when what others see changes: track, play/pause, seek, volume,
  /// queue.
  Stream<void> get stateChanges;
}

/// Owns playback and the queue. Exposed to the OS through audio_service, so
/// lock-screen, notification, headset and media keys all control it.
///
/// Audio is played by libmpv (media_kit) on every platform, so the effects
/// (EQ, pitch, reverb…) are FFmpeg filters that work the same everywhere.
/// Stream URLs expire, so each track is resolved just before it plays.
class SegueAudioHandler extends BaseAudioHandler
    with SeekHandler
    implements PlaybackControl {
  SegueAudioHandler(
    this._sources, {
    @visibleForTesting PlatformPlayer Function()? engine,
  }) : _engine = engine,
       _player = Player(
         configuration: const PlayerConfiguration(
           title: 'Segue',
           logLevel: MPVLogLevel.warn,
         ),
         platformPlayer: engine?.call(),
       ) {
    final s = _player.stream;
    // "Until the end of this track" must not slide into the queued next.
    sleepAfterTrack.addListener(() {
      if (sleepAfterTrack.value) _dropGapless();
    });
    s.playing.listen((p) {
      // Stopping the old song for the next one isn't a pause, nor is the
      // next one waiting, paused, for the bar to start on.
      if (_switching || _beatHold) return;
      if (_out == null) _playingCtl.add(p);
      _broadcastState();
      _changed();
    });
    s.buffering.listen((_) => _broadcastState());
    s.completed.listen((done) {
      // The end of a track, not the reset that comes with opening the next.
      if (done && !_loading) _trackEnded();
    });
    s.position.listen((pos) {
      // While the next track loads, this is still the old one's position:
      // it must not move the new track's progress, fades, mix or trim.
      if (_switching) return;
      _lastPos = pos;
      _lastPosAt
        ..reset()
        ..start();
      // mpv reports dozens of times a second; the UI needs a few (a jump,
      // like a seek or a new track, goes through at once).
      // Hidden (phone screen off, window minimised): once a second is plenty
      // for what still listens (scrobbling, the system's own progress).
      final now = DateTime.now();
      final every = AppVisibility.visible
          ? const Duration(milliseconds: 200)
          : const Duration(seconds: 1);
      if (_out == null &&
          (now.difference(_posSentAt) >= every ||
              (pos - _posSent).abs() > const Duration(seconds: 2))) {
        _posSentAt = now;
        _posSent = pos;
        _positionCtl.add(pos);
      }
      _fadeAt(pos);
      _maybeMix(pos);
      _maybeQueueNext(pos);
      // A trimmed track ends where its trim says.
      final end = _trimEnd;
      if (end != null &&
          pos >= end &&
          !_loading &&
          !_endedByTrim &&
          // A mix being prepared takes over in a moment; the song plays
          // on into its outro meanwhile instead of stopping.
          !_mixStarting) {
        _endedByTrim = true;
        _trackEnded();
      }
    });
    // The next song, queued in mpv itself, has started: no gap at all.
    s.playlist.listen((pl) {
      final g = _gapless;
      if (g != null && pl.index == 1 && pl.medias.length >= 2) {
        _advanceGapless(g);
      }
    });
    mediaItem.listen((m) => unawaited(_checkArtwork(m)));
    s.duration.listen((d) {
      // Sources that don't know the length: take the player's.
      final item = mediaItem.value;
      if (d > Duration.zero &&
          item != null &&
          (item.duration == null || item.duration == Duration.zero)) {
        mediaItem.add(item.copyWith(duration: d));
      }
    });
    unawaited(_configureMpv());
    s.error.listen((e) => debugPrint('mpv error: $e'));
    s.log.listen(
      (l) => debugPrint('mpv ${l.level}: ${l.prefix}: ${l.text.trim()}'),
    );
  }

  void _trackEnded() {
    _leaving(skipped: false);
    // A trimmed end with the next song queued: mpv moves on seamlessly.
    if (_gapless != null && !sleepAfterTrack.value) {
      unawaited(_player.next());
      return;
    }
    if (sleepAfterTrack.value) {
      // Sleep timer "until the end of the track": stay on it, paused.
      sleepAfterTrack.value = false;
      final start = _trimStart ?? Duration.zero;
      _player.pause().then((_) => _player.seek(start));
      return;
    }
    skipToNext();
  }

  /// Re-reads the current track's trim after it was edited.
  void refreshTrim() {
    final t = current;
    if (t == null) return;
    final trim = trimFor?.call(t);
    _trimStart = trim?.start;
    _trimEnd = trim?.end;
    _endedByTrim = false;
    if (_edgeGain != 1) {
      _edgeGain = 1;
      _applyVolume();
    }
  }

  /// Start and end a track is trimmed to (see TrimStore), if any.
  ({Duration? start, Duration? end})? Function(Track track)? trimFor;
  Duration? _trimStart;
  Duration? _trimEnd;
  bool _endedByTrim = false;

  final Map<SourceKind, MusicSource> _sources;
  final Player _player;

  /// Tests play through a stand-in for mpv; the app always through mpv.
  final PlatformPlayer Function()? _engine;

  final List<Track> _tracks = [];
  int _index = -1;
  int _loadToken = 0;

  /// The [_loadToken] whose track is actually open in the player.
  int _openedToken = 0;

  /// Android sound output chosen after OpenSL ES failed (null: default).
  String? _ao;

  /// Remembers [useAudioOutput]'s choice for the next launch.
  void Function(String ao)? onAudioOutputChanged;

  /// The next track is on its way (the old one is already stopped).
  bool get _switching => _openedToken != _loadToken;

  /// Playing as the user sees it: a track that's loading counts.
  bool get _localPlaying => _switching || _player.state.playing;

  Duration get _localPosition =>
      _switching ? (_trimStart ?? Duration.zero) : _player.state.position;
  bool _loading = false;
  AudioFx _fx = const AudioFx();

  List<Track> get tracks => List.unmodifiable(_tracks);
  int get index => _index;
  Track? get current =>
      _index >= 0 && _index < _tracks.length ? _tracks[_index] : null;

  /// Position of what plays: this device's player, or the device this
  /// one is a remote for.
  Stream<Duration> get positionStream => _positionCtl.stream;
  final _positionCtl = StreamController<Duration>.broadcast();
  DateTime _posSentAt = DateTime(0);
  Duration _posSent = Duration.zero;

  /// Duration of the current track as published in [mediaItem], which
  /// prefers the source's exact value over the player's estimate.
  Stream<Duration?> get durationStream => mediaItem.map((m) => m?.duration);
  Stream<bool> get playingStream => _playingCtl.stream;
  final _playingCtl = StreamController<bool>.broadcast();

  /// Songs that couldn't be played, and why (null: not known), for a
  /// notice that offers what helps.
  /// [stopped]: several in a row failed, so the queue stopped there
  /// instead of running through every song (offline, YouTube blocked).
  final unplayable =
      StreamController<({Track track, Why? why, bool stopped})>.broadcast();

  /// Songs in a row that failed to open; a song that opens resets it.
  int _failsInRow = 0;

  /// What to say about [track] not playing, by [why].
  static String unplayableText(Track track, Why? why) => switch (why) {
    Why.region => '«{0}» недоступен в твоей стране'.trArgs([track.title]),
    Why.removed => '«{0}» удалён или закрыт на YouTube'.trArgs([track.title]),
    Why.notFound => 'Не нашёл «{0}» ни на YouTube, ни на SoundCloud'.trArgs([
      track.title,
    ]),
    Why.unreachable =>
      'YouTube не отвечает из этой сети: «{0}» не открылся'.trArgs([
        track.title,
      ]),
    _ => 'Не удалось воспроизвести «{0}»'.trArgs([track.title]),
  };

  /// What to say when the queue stopped after several failures.
  static String stoppedText(Why? why) => switch (why) {
    Why.unreachable =>
      'Остановил воспроизведение: YouTube не отвечает из этой сети'.tr,
    _ => 'Остановил воспроизведение: несколько треков подряд не открылись'.tr,
  };

  /// Called once a track actually starts playing (for listening history).
  void Function(Track track)? onTrackStarted;

  /// Whether a song is in the liked ones, and how to like or unlike it:
  /// the heart in the media notification.
  bool Function(Track track)? isLiked;
  void Function(Track track)? toggleLike;

  /// Likes changed somewhere: the notification's heart follows.
  void likesChanged() => _broadcastState();

  /// Android 12 and older draw the notification's buttons from its own
  /// actions, where audio_service puts no custom ones: there the heart
  /// takes the fast-forward action, which Segue doesn't use otherwise.
  bool heartAsFastForward = false;

  @override
  Future<void> fastForward() async {
    if (heartAsFastForward) await customAction('like');
  }

  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == 'like') {
      final t = current;
      if (t != null) toggleLike?.call(t);
      _broadcastState();
    }
  }

  /// Path of a downloaded copy, if any: played instead of streaming.
  String? Function(Track track)? localPathFor;

  /// Makes a seekable local copy of an HLS stream (see [_seekViaCopy]).
  Future<String> Function(StreamInfo info, Track track)? seekableCopy;

  /// Set while the current track is SoundCloud HLS played as a stream:
  /// seeking then switches to a stitched local copy.
  Future<String>? _copy;
  bool _onCopy = false;

  final _stateChanges = StreamController<void>.broadcast();
  @override
  Stream<void> get stateChanges => _stateChanges.stream;
  void _changed() => _stateChanges.add(null);

  /// Bumps on every queue change (order, length or current position).
  final queueVersion = ValueNotifier<int>(0);

  /// Endless mode ("Волна"): fetches more tracks as the queue runs out.
  Future<List<Track>> Function()? _refill;
  bool _refilling = false;

  /// The queue as the system shows it (lock screen, Android Auto): up to
  /// 200 songs after the current one. Thousands (all liked songs) made
  /// one huge message to Android each time, which it can refuse. Only the
  /// end is cut, so positions in it stay the same as here.
  int _publishedEnd = -1;

  /// Title of the running wave, null for an ordinary queue.
  final waveTitle = ValueNotifier<String?>(null);

  /// Where the queue came from ('liked', 'playlist:ID'…), so the screen
  /// can mark that playlist as the one playing.
  final playContext = ValueNotifier<String?>(null);

  @override
  Future<void> addNext(Track t) async {
    if (_out != null) return _out!.send('add', {'track': t.toJson()});
    _tracks.insert(_index + 1, t);
    _queueChanged();
    _prefetchNext();
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _tracks.length || index == _index) return;
    _tracks.removeAt(index);
    if (index < _index) _index--;
    _queueChanged();
    _prefetchNext();
  }

  /// Resolved streams of upcoming tracks; URLs expire, so not for long.
  final _resolved = <String, (Future<StreamInfo>, DateTime)>{};

  /// Beat grids for beat-matched mixes (set in main()).
  BeatService? beats;

  /// While the next song waits, paused, for the bar to come in on.
  bool _beatHold = false;

  // --- the beat, all through a song (lights) ------------------------------

  /// Something (the lights) follows this song's beat all along, not only
  /// at a mix: its beat is analysed as it starts.
  bool wantBeats = false;

  BeatGrid? _songGrid, _songOutro;
  String? _songGridKey;
  Duration _lastPos = Duration.zero;
  final _lastPosAt = Stopwatch();

  int _warming = 0;
  Timer? _afterNext;

  /// Streams libmpv opens itself go through the user's proxy too
  /// (NetProxy); the local stream proxies stay direct (no_proxy).
  Future<void> useHttpProxy(String proxy) async {
    _httpProxy = proxy;
    await _mpv('http-proxy', proxy);
    final tail = _tail?.platform;
    if (tail is NativePlayer) await tail.setProperty('http-proxy', proxy);
  }

  String _httpProxy = '';

  /// A fresh link to the file of [t] for the chunk proxy (see
  /// ChunkProxy.wrap), when the first one stops part way.
  Future<StreamInfo> Function()? _freshFile(Track t) {
    final src = _sources[t.source];
    if (src is! FileSource) return null;
    final files = src as FileSource;
    return () => files.resolveFile(t);
  }

  /// The address mpv opens for [info] (integration tests).
  @visibleForTesting
  static Future<String> playableUri(StreamInfo info) => _playableUri(info);

  static Future<String> _playableUri(
    StreamInfo info, {
    bool proxy = true,
    Future<StreamInfo> Function()? fresh,
  }) async {
    if (info.url.isScheme('file')) return info.url.toFilePath();
    if (info.hls) {
      return proxy
          ? (await HlsProxy.instance.wrap(info.url)).toString()
          : info.url.toString();
    }
    if (info.chunked && info.contentLength != null && !info.hls) {
      return (await ChunkProxy.instance.wrap(
        info.url,
        info.contentLength!,
        mime: info.mimeType,
        refresh: fresh == null
            ? null
            : () async {
                final f = await fresh();
                final len = f.contentLength;
                return f.hls || len == null ? null : (f.url, len);
              },
      )).toString();
    }
    return info.url.toString();
  }

  // --- DJ mix -----------------------------------------------------------------

  /// Start / end of the music in a track (e.g. SponsorBlock), or null.
  Future<({Duration? start, Duration? end})?> Function(Track track)? autoBounds;

  /// Tempo of a track in BPM, when known.
  Future<double?> Function(Track track)? bpmFor;

  /// Skip spoken intros and end skits of music videos.
  bool skipIntros = true;

  /// Bring the next song to the current one's tempo (±4 %) during a mix.
  bool matchTempo = true;

  String? _currentUri;

  bool _currentHls = false;

  /// Playback rate on top of the effects: 1, or a little off while a
  /// mixed-in song is brought to the previous one's tempo.
  double _tempo = 1;
  double _mixTempo = 1;
  Timer? _tempoEase;

  Player? _tail;
  Timer? _mix;

  /// The old song plays on the second player and the main one already
  /// carries the next: from the hand-over until the crossfade ends (the
  /// DJ screen shows the decks by it, also while waiting for a bar).
  bool _handedOver = false;
  bool _mixStarting = false;

  // --- gapless ---------------------------------------------------------------

  /// The next song, already in mpv's playlist behind the current one.
  ({
    int index,
    String key,
    int token,
    StreamInfo info,
    String uri,
    Duration? start,
    Duration? end,
  })?
  _gapless;
  bool _gaplessPreparing = false;

  /// Told when a song is left, for learning taste: how long it played,
  /// how long it is, and whether it was skipped (not played to its end).
  void Function(Track track, Duration played, Duration? length, bool skipped)?
  onTrackLeft;

  /// The load the last "left" was reported for. A song that failed to
  /// load is marked left at once: going past it says nothing about taste,
  /// and counted as a skip it lowered its artist until the wave dropped
  /// them (a few unplayable songs in a row did that).
  int _leftToken = -1;

  static String _fmt(Duration? d) => d == null
      ? '?'
      : '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}.'
            '${(d.inMilliseconds % 1000 ~/ 100)}';

  /// The mix of this song failed: it hands over gapless instead.
  int _mixFailedToken = -1;

  /// Where the outgoing song's music ends (the fade must finish by then).
  Duration? _mixOldEnd;

  /// How far apart the two players were at the last hand-over (tests).
  @visibleForTesting
  Duration? lastMixSlip;

  /// How long the second player took to really start at the hand-over.
  @visibleForTesting
  Duration? lastMixTailLag;

  /// How far behind the main player the second one was when the hand-over
  /// happened (seconds; tests and the log).
  @visibleForTesting
  double? lastMixAlign;

  /// How long the new song took to really sound after it was opened, at
  /// the last mix (tests and the log).
  @visibleForTesting
  Duration? lastMixNewLag;

  /// The plan of a beat-matched mix, when both songs' beats are known.
  BeatPlan? _beatPlan;

  /// Phase error between the two songs' beats during the last mix (ms,
  /// largest in its second half), for tests.
  @visibleForTesting
  double? lastMixBeatError;

  @visibleForTesting
  bool lastMixWasBeatMatched = false;

  /// How early (s) to start the next song so it lands on the bar.
  double _beatLead = 0.06;

  /// Beat gap (ms) every 50 ms through the last beat-matched mix (tests).
  @visibleForTesting
  final debugMixBeatTrace = <double>[];

  // --- DJ screen ----------------------------------------------------------

  double _mixProgress = 0;
  (String, Duration)? _nextStart;

  /// What is playing, for handing playback over to another device.
  @override
  Map<String, dynamic> snapshot() => {
    'queue': [for (final t in _tracks) t.toJson()],
    'index': _index,
    'positionMs': _localPosition.inMilliseconds,
    'playing': _localPlaying,
    'volume': volume.value,
    'durationMs': mediaItem.value?.duration?.inMilliseconds,
    // Imported songs play a YouTube version found on this device; the
    // other device must play exactly the same one, not search anew.
    'matches': _matchesAround(),
  };

  /// The exact versions imported songs play here (found on YouTube or
  /// chosen by hand), and how to take them from another device.
  Track? Function(Track imported)? matchOf;
  void Function(Track imported, Track version)? adoptMatch;

  /// Continues a [snapshot] taken on another device.
  @override
  Future<void> restore(Map<String, dynamic> snap) async {
    // Music arrives here: this device plays again, it's not a remote.
    leaveRemote();
    adoptMatches(snap);
    final queue = [
      for (final j in (snap['queue'] as List? ?? const []))
        Track.fromJson((j as Map).cast<String, dynamic>()),
    ];
    final index = snap['index'] as int? ?? 0;
    if (queue.isEmpty || index < 0 || index >= queue.length) return;
    unawaited(
      playList(
        queue,
        index,
        startAt: Duration(milliseconds: snap['positionMs'] as int? ?? 0),
      ),
    );
  }

  /// Volume chosen by the user, 0…1 (tests run muted).
  final volume = ValueNotifier<double>(1);

  /// Seconds of fade-out at the end of a track and fade-in at the start
  /// of the next ("плавные переходы"); 0 switches it off.
  double fadeSeconds = 0;

  /// Fade multiplier on top of [volume] at track edges (the sleep timer
  /// has its own, [SleepTimer.gain]).
  double _edgeGain = 1;

  @override
  Future<void> setVolume(double v) {
    if (_out != null) {
      volume.value = v.clamp(0.0, 1.0);
      return _out!.send('volume', {'v': volume.value});
    }
    volume.value = v.clamp(0.0, 1.0);
    _changed();
    return _applyVolume();
  }

  /// Evens out loudness between tracks ("Выравнивать громкость").
  bool normalize = true;

  /// Loudness remembered for tracks played before (cached or downloaded
  /// copies don't come with it), and where to remember new ones.
  double? Function(Track track)? storedLoudness;
  void Function(Track track, double loudnessDb)? saveLoudness;

  /// This track's correction (1 = as is).
  double _normGain = 1;
  double _tailNormGain = 1;

  // --- sleep timer ----------------------------------------------------------

  late final _sleep = SleepTimer(
    onGain: () => unawaited(_applyVolume()),
    onStop: () => unawaited(pause()),
  );

  /// When playback will stop, or null. [sleepAfterTrack] instead stops at
  /// the end of the current track.
  ValueNotifier<DateTime?> get sleepAt => _sleep.at;
  ValueNotifier<bool> get sleepAfterTrack => _sleep.afterTrack;

  void setSleepTimer(Duration? after, {bool endOfTrack = false}) =>
      _sleep.set(after, endOfTrack: endOfTrack);

  /// Android Auto's menu and voice requests (set in main()).
  MediaBrowser? car;

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async => await car?.children(parentMediaId) ?? const [];

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async => car?.play(mediaId);

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async => await car?.find(query) ?? const [];

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async => car?.playSearch(query);

  // The assistant may prepare while it is still speaking, then call play:
  // starting right away is what the listener asked for either way.
  @override
  Future<void> prepareFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) => playFromSearch(query, extras);

  @override
  Future<void> prepareFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) => playFromMediaId(mediaId, extras);

  @override
  Future<void> play() {
    if (_out != null) return _remoteSend('play', playing: true);
    return _player.play();
  }

  @override
  Future<void> pause() {
    if (_out != null) return _remoteSend('pause', playing: false);
    return _player.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_out != null) {
      return _remoteSend(
        'seek',
        args: {'ms': position.inMilliseconds},
        at: position,
      );
    }
    // The old song while the next one loads: a seek would land on the
    // wrong track.
    if (_switching) return;
    Future<void>.delayed(const Duration(milliseconds: 300), _changed);
    final copy = _copy;
    if (copy == null || _onCopy) return _player.seek(position);
    await _seekViaCopy(copy, position);
  }

  Future<void> _seekViaCopy(Future<String> copy, Duration position) async {
    final token = _loadToken;
    final wasPlaying = _player.state.playing;
    _loading = true;
    _broadcastState();
    try {
      final path = await copy.timeout(const Duration(seconds: 30));
      if (token != _loadToken) return; // track changed meanwhile
      _onCopy = true;
      await _player.open(Media(path, start: position), play: wasPlaying);
    } catch (e) {
      debugPrint('seek copy: $e');
      if (token != _loadToken) return; // another track by now
      await _player.seek(position); // best effort
    } finally {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (token == _loadToken) _loading = false;
        _broadcastState();
      });
    }
  }

  @override
  Future<void> skipToNext() {
    if (_out != null) return _out!.send('next');
    return _playIndex(_index + 1);
  }

  @override
  Future<void> skipToPrevious() async {
    if (_out != null) return _out!.send('prev');
    // Like every player: restart the track unless we're near its start.
    final start = _trimStart ?? Duration.zero;
    if (_player.state.position > start + const Duration(seconds: 3)) {
      await _player.seek(start);
    } else {
      await _playIndex(_index - 1);
    }
  }

  @override
  Future<void> skipToQueueItem(int index) {
    if (_out != null) {
      return _out!.send('item', {'i': index + _out!.offset});
    }
    return _playIndex(index);
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  bool get _heartShown => toggleLike != null && current != null;

  MediaControl _heart() {
    final t = current;
    final on = t != null && (isLiked?.call(t) ?? false);
    final icon = on ? 'drawable/notif_heart_on' : 'drawable/notif_heart_off';
    final label = on ? 'Убрать из любимых'.tr : 'В любимые'.tr;
    if (heartAsFastForward) {
      return MediaControl(
        androidIcon: icon,
        label: label,
        action: MediaAction.fastForward,
      );
    }
    return MediaControl.custom(androidIcon: icon, label: label, name: 'like');
  }

  void _broadcastState() {
    final st = _player.state;
    final playing = _out != null ? _remotePlaying : _localPlaying;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          if (_heartShown) _heart(),
        ],
        // Search and media-id actions: without them Google Assistant (and
        // the voice of cars built on it) says Segue can't play by voice.
        systemActions: const {
          MediaAction.seek,
          MediaAction.playFromSearch,
          MediaAction.prepareFromSearch,
          MediaAction.playFromMediaId,
          MediaAction.prepareFromMediaId,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: _loading || st.buffering
            ? AudioProcessingState.buffering
            : (_index < 0
                  ? AudioProcessingState.idle
                  : AudioProcessingState.ready),
        playing: playing,
        updatePosition: _out != null ? _remotePosition() : _localPosition,
        bufferedPosition: st.buffer,
        speed: _fx.speed,
        queueIndex: _index < 0 ? null : _index,
      ),
    );
  }

  // --- remote mode ("Spotify Connect") --------------------------------------

  RemoteOutput? _out;

  /// Name of the device the music plays on while this one is its remote;
  /// null when it plays here.
  final output = ValueNotifier<String?>(null);

  Timer? _remoteTick;
  double _localVolume = 1;

  @override
  bool get isPlaying => _out != null ? _remotePlaying : _localPlaying;
}
