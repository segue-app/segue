part of 'player_handler.dart';

/// Opening a track: resolving its stream, loading it into mpv, fetching the next ahead.
extension HandlerLoading on SegueAudioHandler {
  Future<void> _playIndex(
    int i, {
    Duration? startAt,
    bool mixing = false,
    bool hold = false,
  }) async {
    if (i < 0 || i >= _tracks.length) return;
    // A skip in the middle of a mix ends it at once.
    if (!mixing) _stopMix();
    // Opening replaces mpv's playlist, queued next song included.
    _gapless = null;
    _leaving(skipped: !mixing);
    _index = i;
    _extendQueue();
    queueVersion.value++;
    unawaited(_maybeRefill());
    final track = _tracks[i];
    final trim = trimFor?.call(track);
    _trimStart = trim?.start;
    _trimEnd = trim?.end;
    _endedByTrim = false;
    startAt ??= _trimStart;
    final token = ++_loadToken;
    final sw = Stopwatch()..start();
    _loading = true;
    mediaItem.add(_toMediaItem(track));
    if (!mixing) {
      // Silence the old song at once (it would play on while the new one
      // resolves) and free the connection for the new one.
      unawaited(_player.stop());
      _positionCtl.add(startAt ?? Duration.zero);
    }
    _broadcastState();
    try {
      final local = localPathFor?.call(track);
      final isLocal = local != null && File(local).existsSync();
      StreamInfo info;
      String uri;
      for (var attempt = 0; ; attempt++) {
        try {
          info = isLocal
              ? StreamInfo(Uri.file(local), duration: track.duration)
              : attempt == 0
              ? await _resolve(track)
              : await _sources[track.source]!.resolveStream(track);
          if (token != _loadToken) return;
          uri = await SegueAudioHandler._playableUri(
            info,
            proxy: attempt == 0,
            fresh: _freshFile(track),
          );
          break;
        } catch (e) {
          // A prefetched link may have gone stale or the proxy may have
          // tripped: once more with a fresh link, played directly.
          if (isLocal || attempt > 0 || token != _loadToken) rethrow;
          debugPrint('play ${track.title}: $e — retrying fresh');
        }
      }
      // A newer request started while this one was resolving.
      if (token != _loadToken) return;
      // Where the music itself is (no spoken intro or skit at the end).
      final auto = skipIntros && autoBounds != null
          ? await autoBounds!(track)
                .timeout(const Duration(milliseconds: 700))
                .catchError((Object _) => null)
          : null;
      if (token != _loadToken) return;
      if (startAt == null && auto?.start != null) startAt = auto!.start;
      if (_trimEnd == null && auto?.end != null) _trimEnd = auto!.end;
      _currentUri = uri;
      _currentHls = info.hls;
      _normGain = _gainFor(track, info.loudnessDb);
      if (info.loudnessDb == null) _measureLoudness(track, info.duration);
      if (!mixing) await _applyVolume();
      // In a mix the new song starts silent; the mix fades it in.
      if (mixing) {
        _edgeGain = 0;
        await _applyVolume();
      }
      await _setTempo(mixing ? _mixTempo : 1);
      debugPrint('load ${track.title}: ready in ${sw.elapsedMilliseconds} ms');
      if (info.duration != null && info.duration! > Duration.zero) {
        mediaItem.add(_toMediaItem(track).copyWith(duration: info.duration));
      }
      _onCopy = false;
      _copy = null;
      // libmpv can't seek in SoundCloud's fMP4 HLS (timestamps don't match
      // the playlist): build a whole-file copy in the background now.
      if (info.hls &&
          track.source != SourceKind.youtube &&
          seekableCopy != null) {
        _copy = seekableCopy!(info, track)..ignore();
      }
      // googlevideo refuses FFmpeg's keep-alive segment requests; fresh
      // connections avoid a failed attempt (and a log line) per segment.
      await _mpv('demuxer-lavf-o', info.hls ? 'http_persistent=0' : '');
      if (hold) _beatHold = true;
      await _player.open(Media(uri, start: startAt), play: !hold);
      if (token == _loadToken) {
        _openedToken = token;
        _failsInRow = 0;
        if (_out == null) _playingCtl.add(hold || _player.state.playing);
      }
      debugPrint('load ${track.title}: opened in ${sw.elapsedMilliseconds} ms');
      if (!hold) unawaited(_watchStart(token, track));
      onTrackStarted?.call(track);
      _changed();
      _prefetchNext();
      if (mixing) _runMix();
    } catch (e) {
      if (token != _loadToken) return;
      _openedToken = token; // nothing is coming: report what really is
      // Moving past it isn't the listener skipping it (see _leaving).
      _leftToken = token;
      _playingCtl.add(false);
      debugPrint('play ${track.title}: $e');
      final why = e is Unplayable ? e.why : null;
      _failsInRow++;
      // Skip a broken song, but not every song of the queue: when several
      // in a row fail (offline, YouTube blocked) it stops there, said once,
      // instead of running through two thousand songs and as many notes.
      final stop =
          _failsInRow >= 3 || (why == Why.unreachable && _failsInRow >= 2);
      if (_failsInRow == 1 || stop) {
        unplayable.add((track: track, why: why, stopped: stop));
      }
      if (stop) {
        _failsInRow = 0;
      } else if (_index < _tracks.length - 1) {
        _loading = false;
        await _playIndex(_index + 1);
      }
    } finally {
      if (token == _loadToken) {
        // Let the "completed: false" from opening pass before listening again.
        Future<void>.delayed(const Duration(milliseconds: 500), () {
          if (token != _loadToken) return;
          _loading = false;
          // Tell the system too: its player (lock screen, notification)
          // otherwise keeps showing "loading" at 0:00 while it plays.
          _broadcastState();
        });
      }
    }
  }

  /// [keep]: leave the prepared stream for later use (analysis looks at a
  /// song that will play soon; taking it meant resolving it again).
  Future<StreamInfo> _resolve(Track track, {bool keep = false}) {
    final hit = keep ? _resolved[track.key] : _resolved.remove(track.key);
    if (hit != null &&
        DateTime.now().difference(hit.$2) < const Duration(minutes: 20)) {
      return hit.$1;
    }
    final f = _sources[track.source]!.resolveStream(track);
    if (keep) {
      _resolved[track.key] = (f, DateTime.now());
      f
          .then(
            (_) {},
            onError: (Object _) {
              _resolved.remove(track.key);
            },
          )
          .ignore();
    }
    return f;
  }

  /// Drops [track]'s prepared stream, e.g. after another version of it
  /// was chosen; plays it again from the start if it's the current one.
  Future<void> reloadTrack(Track track) async {
    _resolved.remove(track.key);
    if (_out == null && current?.key == track.key) await _playIndex(_index);
  }

  /// Gets the next track ready while this one plays: finds its stream
  /// (for imported/wave tracks that includes the YouTube search) and loads
  /// the first seconds of audio, so skipping starts almost at once.
  void _prefetchNext() {
    _prepareSongBeats();
    final i = _index + 1;
    if (i < _tracks.length) warm(_tracks[i], next: true);
    // The one after it too, once this song has settled (a few seconds
    // without a skip): two quick skips then still land on a ready song.
    _afterNext?.cancel();
    final key = current?.key;
    _afterNext = Timer(const Duration(seconds: 3), () {
      final j = _index + 2;
      if (current?.key == key && j < _tracks.length) {
        warm(_tracks[j], next: true);
      }
    });
    if (fadeSeconds >= 1 && i < _tracks.length) {
      // A mix comes at the end of this song: know its tempo, and have the
      // second player made (starting libmpv takes a moment) well before.
      final cur = current;
      if (matchTempo && cur != null) bpmFor?.call(cur).ignore();
      _tailPlayer();
      _prepareBeats();
    }
  }

  /// Analyses, in the background, the end of this song and the start of
  /// the next: the mix lines their beats up.
  void _prepareBeats() {
    final svc = beats;
    final cur = current;
    final i = _index + 1;
    if (svc == null || cur == null || !matchTempo || i >= _tracks.length) {
      return;
    }
    final end = _trimEnd ?? mediaItem.value?.duration;
    if (end != null) svc.outro(cur, end).ignore();
    final next = _tracks[i];
    unawaited(() async {
      final start = await _startOf(next);
      _nextStart = (next.key, start);
      svc.intro(next, start).ignore();
    }());
  }
}
