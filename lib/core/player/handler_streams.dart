part of 'player_handler.dart';

/// The beat through a song (for lights), warming streams up, mpv settings and effects.
extension HandlerStreams on SegueAudioHandler {
  void _prepareSongBeats() {
    final svc = beats;
    final cur = current;
    if (svc == null || cur == null || !wantBeats) return;
    final key = cur.key;
    if (_songGridKey == key) return;
    _songGridKey = key;
    _songGrid = null;
    _songOutro = null;
    unawaited(() async {
      final start = await _startOf(cur);
      var g = await svc.intro(cur, start);
      // A quiet intro without a beat: a minute in, it has one.
      if (g == null || !g.reliable) {
        g = await svc.middle(cur, start + const Duration(seconds: 60));
      }
      if (current?.key != key) return;
      _songGrid = g;
      final end = _trimEnd ?? mediaItem.value?.duration;
      if (end == null) return;
      final o = await svc.outro(cur, end);
      if (current?.key == key) _songOutro = o;
    }());
  }

  /// Where the music is in its beat [ahead] seconds from now: the phase
  /// (0 on a beat), which beat of the bar (0 = the first), the tempo as
  /// heard. Null when the beat isn't known.
  ({double phase, int beatInBar, double bpm})? beatNow({double ahead = 0}) {
    final plan = _beatPlan;
    final tail = _tail;
    BeatGrid? g;
    double pos;
    double speed;
    if (_mix != null && plan != null && tail != null) {
      // Mixing: the two are lined up; follow the old one's grid.
      g = plan.old;
      speed = plan.oldSpeed;
      pos = tail.state.position.inMicroseconds / 1e6 + ahead * speed;
    } else {
      speed = _tempo;
      pos = _lastPos.inMicroseconds / 1e6;
      if (_player.state.playing) {
        pos += _lastPosAt.elapsedMicroseconds / 1e6 * speed;
      }
      pos += ahead * speed;
      final o = _songOutro;
      g = o != null && o.reliable && pos >= o.from - 5 ? o : _songGrid;
    }
    if (g == null || !g.reliable) return null;
    final x = (pos - g.firstBeat) / g.period;
    final k = x.floor();
    return (phase: x - k, beatInBar: (k - g.downbeat) % 4, bpm: g.bpm * speed);
  }

  bool get isPlayingNow => _player.state.playing;

  /// mpv's own position, unthrottled (tests time starts with it).
  @visibleForTesting
  Duration get rawPosition => _player.state.position;

  /// Whether what plays now has enough sound in hand (or comes from a
  /// file) for another download not to starve it on a slow network.
  bool get wellBuffered {
    final u = _currentUri;
    if (u == null) return false;
    if (u.startsWith('file:') || u.startsWith('/')) return true;
    final s = _player.state;
    final end = _trimEnd ?? mediaItem.value?.duration ?? s.duration;
    final ahead = s.buffer - s.position;
    return ahead >= const Duration(seconds: 30) ||
        (end > Duration.zero && s.buffer >= end - const Duration(seconds: 1));
  }

  /// Where [t] starts playing: its trim, or where its music begins.
  Future<Duration> startOf(Track t) => _startOf(t);

  /// The songs after the current one, replaced by [upcoming] (a new
  /// order of them, say).
  void setUpcoming(List<Track> upcoming) {
    if (_out != null) return;
    _tracks
      ..removeRange(_index + 1, _tracks.length)
      ..addAll(upcoming);
    _queueChanged();
    _prefetchNext();
  }

  Future<Duration> _startOf(Track t) async {
    final trim = trimFor?.call(t)?.start;
    if (trim != null) return trim;
    if (skipIntros && autoBounds != null) {
      final b = await autoBounds!(t)
          .timeout(const Duration(seconds: 3))
          .catchError((Object _) => null);
      if (b?.start != null) return b!.start!;
    }
    return Duration.zero;
  }

  /// A URL to analyse [t] from: its file if it's on the device, the one
  /// playing if it's the current song, otherwise a fresh one.
  Future<Uri> analysisUri(Track t) async {
    final local = localPathFor?.call(t);
    if (local != null && File(local).existsSync()) return Uri.file(local);
    if (t.key == current?.key && _currentUri != null) {
      final u = _currentUri!;
      return u.startsWith('/') ? Uri.file(u) : Uri.parse(u);
    }
    // Looking only: the prepared stream stays for when the song plays.
    return Uri.parse(
      await SegueAudioHandler._playableUri(await _resolve(t, keep: true)),
    );
  }

  Player _tailPlayer() => _tail ??= Player(
    configuration: const PlayerConfiguration(logLevel: MPVLogLevel.error),
    platformPlayer: _engine?.call(),
  );

  /// Gets [track] ready to start instantly. Cheap to call often: the UI
  /// calls it when the pointer rests on a track or a finger touches it.
  /// [next]: the song that plays after this one, always prepared.
  void warm(Track track, {bool next = false}) {
    if (_resolved.containsKey(track.key) || track.key == current?.key) return;
    // Running the pointer down a list must not fire a request per row
    // (with YouTube blocked each one fans out to mirrors): two at a time.
    if (!next && _warming >= 2) return;
    final local = localPathFor?.call(track);
    if (local != null && File(local).existsSync()) return;
    final source = _sources[track.source];
    if (source == null) return;
    final f = source.resolveStream(track);
    _resolved.removeWhere(
      (_, v) => DateTime.now().difference(v.$2) > const Duration(minutes: 20),
    );
    // Keep a handful: hovering down a list must not pile up requests.
    // The songs that play next are never the ones pushed out.
    final upcoming = {
      for (var k = _index + 1; k <= _index + 2 && k < _tracks.length; k++)
        _tracks[k].key,
    };
    while (_resolved.length >= 6) {
      final drop = _resolved.keys.firstWhere(
        (k) => !upcoming.contains(k),
        orElse: () => _resolved.keys.first,
      );
      _resolved.remove(drop);
    }
    _resolved[track.key] = (f, DateTime.now());
    _warming++;
    f
        .whenComplete(() => _warming--)
        .then(
          (info) {
            if (info.hls && _resolved.containsKey(track.key)) {
              HlsProxy.instance.prefetch(info.url);
            }
            // Intro/outro bounds and tempo ready for a smooth mix.
            if (skipIntros) autoBounds?.call(track).ignore();
            if (matchTempo && fadeSeconds >= 1) bpmFor?.call(track).ignore();
          },
          onError: (Object _) {
            _resolved.remove(track.key);
          },
        )
        .ignore();
  }

  Future<void> _mpv(String name, String value) async {
    final native = _player.platform;
    if (native is NativePlayer) await native.setProperty(name, value);
  }

  /// Android: how mpv puts out sound. media_kit uses OpenSL ES only, and
  /// some phones (Honor, issue #2) open songs through it without a sound
  /// or a moving clock; AudioTrack is what mpv-android itself uses.
  Future<void> useAudioOutput(String ao) async {
    if (!Platform.isAndroid) return;
    _ao = ao;
    try {
      await _mpv('ao', ao);
    } catch (e) {
      debugPrint('audio output $ao: $e');
    }
  }

  /// A song that should be playing but whose clock stands still while its
  /// data is there: the sound output doesn't work. Logged everywhere; on
  /// Android the other output is tried and kept.
  Future<void> _watchStart(int token, Track track) async {
    await Future<void>.delayed(const Duration(seconds: 3));
    final before = _player.state.position;
    await Future<void>.delayed(const Duration(seconds: 4));
    final s = _player.state;
    if (token != _loadToken || _out != null || !s.playing || s.buffering) {
      return;
    }
    if (s.position - before > const Duration(milliseconds: 300)) return;
    String ao = '?';
    final native = _player.platform;
    if (native is NativePlayer) {
      ao = await native.getProperty('current-ao').catchError((Object _) => '?');
    }
    debugPrint(
      'play stalled: ${track.title} at ${s.position.inMilliseconds} ms, '
      'buffer ${s.buffer.inMilliseconds} ms, ao "$ao"',
    );
    if (!Platform.isAndroid || _ao == 'audiotrack') return;
    await useAudioOutput('audiotrack');
    onAudioOutputChanged?.call('audiotrack');
    debugPrint('play: audio output switched to audiotrack');
    final uri = _currentUri;
    if (uri == null || token != _loadToken) return;
    await _player.open(Media(uri, start: s.position), play: true);
  }

  /// In-memory cache only: the macOS sandbox refuses mpv's disk cache.
  Future<void> _configureMpv() async {
    try {
      await _mpv('cache-on-disk', 'no');
      // Music videos carry a picture: never decode it.
      await _mpv('vid', 'no');
      await _mpv('cache', 'yes');
      await _mpv('demuxer-max-bytes', '${32 * 1024 * 1024}');
    } catch (e) {
      debugPrint('mpv config: $e');
    }
  }

  /// Applies sound settings: pitch via mpv `speed` (tempo corrected by the
  /// scaletempo filter), everything else as one FFmpeg filter graph.
  Future<void> applyFx(AudioFx fx) async {
    _fx = fx;
    final native = _player.platform;
    if (native is! NativePlayer) return;
    try {
      // Pitch kept by mpv itself unless a pitch shift is wanted (then the
      // speed carries the shift and our scaletempo restores the tempo).
      await native.setProperty(
        'audio-pitch-correction',
        fx.plainPitch ? 'yes' : 'no',
      );
      await native.setProperty(
        'speed',
        fx.mpvSpeedAt(_tempo).toStringAsFixed(6),
      );
      await native.setProperty('af', fx.mpvAf);
    } catch (e) {
      debugPrint('fx: $e');
    }
  }
}
