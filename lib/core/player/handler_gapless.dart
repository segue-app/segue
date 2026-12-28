part of 'player_handler.dart';

/// Gapless: the next song queued in mpv itself, so nothing is heard between.
extension HandlerGapless on SegueAudioHandler {
  /// Without crossfade, songs follow each other with no gap at all: near
  /// the end of one, the next is handed to mpv, which plays it the moment
  /// this one ends (live albums and DJ sets flow on).
  void _maybeQueueNext(Duration pos) {
    if ((fadeSeconds >= 1 && _mixFailedToken != _loadToken) ||
        _gapless != null ||
        _gaplessPreparing ||
        _loading ||
        _mix != null ||
        _out != null ||
        sleepAfterTrack.value ||
        _index >= _tracks.length - 1 ||
        !_player.state.playing) {
      return;
    }
    final end = _trimEnd ?? mediaItem.value?.duration;
    if (end == null) return;
    final left = end - pos;
    if (left > const Duration(seconds: 15) ||
        left < const Duration(seconds: 2)) {
      return;
    }
    unawaited(_queueNext());
  }

  Future<void> _queueNext() async {
    _gaplessPreparing = true;
    final token = _loadToken;
    final i = _index + 1;
    final next = _tracks[i];
    bool stillSame() =>
        token == _loadToken &&
        _index + 1 == i &&
        i < _tracks.length &&
        _tracks[i].key == next.key &&
        _mix == null &&
        _out == null &&
        (fadeSeconds < 1 || _mixFailedToken == token);
    try {
      final local = localPathFor?.call(next);
      final isLocal = local != null && File(local).existsSync();
      final info = isLocal
          ? StreamInfo(Uri.file(local), duration: next.duration)
          : await _resolve(next);
      if (!stillSame()) return;
      final uri = await SegueAudioHandler._playableUri(
        info,
        fresh: _freshFile(next),
      );
      final trim = trimFor?.call(next);
      var start = trim?.start;
      var end = trim?.end;
      if (skipIntros && autoBounds != null) {
        final auto = await autoBounds!(next)
            .timeout(const Duration(milliseconds: 700))
            .catchError((Object _) => null);
        start ??= auto?.start;
        end ??= auto?.end;
      }
      if (!stillSame()) return;
      await _player.add(Media(uri, start: start));
      _gapless = (
        index: i,
        key: next.key,
        token: token,
        info: info,
        uri: uri,
        start: start,
        end: end,
      );
    } catch (e) {
      debugPrint('gapless ${next.title}: $e');
    } finally {
      _gaplessPreparing = false;
    }
  }

  /// The queued song plays now: catch up with it (no reopening).
  void _advanceGapless(
    ({
      int index,
      String key,
      int token,
      StreamInfo info,
      String uri,
      Duration? start,
      Duration? end,
    })
    g,
  ) {
    _gapless = null;
    if (g.index >= _tracks.length || _tracks[g.index].key != g.key) return;
    _leaving(skipped: false);
    final track = _tracks[g.index];
    _index = g.index;
    _extendQueue();
    final token = ++_loadToken;
    _openedToken = token;
    _trimStart = g.start;
    _trimEnd = g.end;
    _endedByTrim = false;
    _currentUri = g.uri;
    _currentHls = g.info.hls;
    _normGain = _gainFor(track, g.info.loudnessDb);
    unawaited(_applyVolume());
    _onCopy = false;
    _copy = null;
    if (g.info.hls &&
        track.source != SourceKind.youtube &&
        seekableCopy != null) {
      _copy = seekableCopy!(g.info, track)..ignore();
    }
    final item = _toMediaItem(track);
    mediaItem.add(
      g.info.duration == null ? item : item.copyWith(duration: g.info.duration),
    );
    queueVersion.value++;
    unawaited(_maybeRefill());
    onTrackStarted?.call(track);
    _changed();
    _broadcastState();
    _prefetchNext();
    // Keep mpv's playlist to the one song that plays.
    unawaited(_player.remove(0));
  }

  /// Takes a queued next song back out of mpv's playlist.
  void _dropGapless() {
    if (_gapless == null) return;
    _gapless = null;
    unawaited(_player.remove(1));
  }

  void _leaving({required bool skipped}) {
    final t = current;
    if (t == null || _out != null || _switching || _leftToken == _loadToken) {
      return;
    }
    _leftToken = _loadToken;
    final start = _trimStart ?? Duration.zero;
    final end = _trimEnd ?? mediaItem.value?.duration;
    onTrackLeft?.call(
      t,
      _player.state.position - start,
      end == null ? null : end - start,
      skipped,
    );
  }

  /// The queue changed under a queued next song: take it back out.
  void _checkGapless() {
    final g = _gapless;
    if (g == null) return;
    if (_index + 1 < _tracks.length && _tracks[_index + 1].key == g.key) {
      return;
    }
    _gapless = null;
    unawaited(_player.remove(1));
  }
}
