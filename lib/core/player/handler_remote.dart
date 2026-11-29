part of 'player_handler.dart';

/// Remote mode ("Spotify Connect"): this device controls another one.
extension HandlerRemote on SegueAudioHandler {
  String? get outputId => _out?.id;

  /// Where playback is now, here or on the device this one controls.
  Duration get position => _out != null ? _remotePosition() : _localPosition;

  /// Becomes the remote for device [id]: this player stops making sound and
  /// shows what plays there; its buttons control it.
  void playOn(
    String id,
    String name,
    Future<void> Function(String op, [Map<String, dynamic>? args]) send,
  ) {
    if (_out == null) _localVolume = volume.value;
    _stopMix();
    _dropGapless();
    _player.pause();
    _out = RemoteOutput(id, send)..continueFrom(_out);
    output.value = name;
    _remoteTick?.cancel();
    _remoteTick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      // Nobody sees the moving position while the app is hidden.
      if (_remotePlaying && AppVisibility.visible) {
        _positionCtl.add(_remotePosition());
      }
    });
    _broadcastState();
  }

  /// Back to playing here (what was loaded stays paused).
  void leaveRemote() {
    if (_out == null) return;
    _out = null;
    output.value = null;
    _remoteTick?.cancel();
    volume.value = _localVolume;
    _applyVolume();
    _playingCtl.add(_localPlaying);
    _positionCtl.add(_localPosition);
    _broadcastState();
  }

  Duration _remotePosition() =>
      _out?.position(mediaItem.value?.duration) ?? Duration.zero;

  bool get _remotePlaying => _out?.playing ?? false;

  /// What the device this one controls is doing (from its state message,
  /// [at] by our clock).
  void remoteState(Map<String, dynamic> snap, DateTime at) {
    final out = _out;
    if (out == null) return;
    final queue = [
      for (final j in (snap['queue'] as List? ?? const []))
        Track.fromJson((j as Map).cast<String, dynamic>()),
    ];
    final index = snap['index'] as int? ?? -1;
    out.offset = snap['offset'] as int? ?? 0;
    final changedTrack =
        index < 0 ||
        index >= queue.length ||
        _index < 0 ||
        _index >= _tracks.length ||
        _tracks[_index].key != queue[index].key;
    // The system's queue (lock screen, Android Auto) only when it really
    // changed: a state comes every few seconds.
    final sameQueue =
        queue.length == _tracks.length &&
        Iterable<int>.generate(queue.length)
            .every((i) => queue[i].key == _tracks[i].key);
    _tracks
      ..clear()
      ..addAll(queue);
    _index = index;
    if (!sameQueue) {
      if (queue.isNotEmpty) this.queue.add(queue.map(_toMediaItem).toList());
      queueVersion.value++;
    }
    if (index >= 0 && index < queue.length) {
      final ms = snap['durationMs'] as int?;
      final item = _toMediaItem(queue[index]);
      if (changedTrack || mediaItem.value?.id != item.id) {
        mediaItem.add(
          ms == null
              ? item
              : item.copyWith(duration: Duration(milliseconds: ms)),
        );
      }
    }
    out.report(
      playing: snap['playing'] == true,
      positionMs: snap['positionMs'] as int? ?? 0,
      at: at,
    );
    volume.value = (snap['volume'] as num?)?.toDouble() ?? volume.value;
    _playingCtl.add(_remotePlaying);
    _positionCtl.add(_remotePosition());
    _broadcastState();
  }

  /// Sends [op] and shows its effect right away (the device confirms with
  /// its next state).
  Future<void> _remoteSend(
    String op, {
    bool? playing,
    Map<String, dynamic>? args,
    Duration? at,
  }) {
    final out = _out!;
    if (at != null) out.moveTo(at);
    if (playing != null) {
      out.setPlaying(playing, mediaItem.value?.duration);
      _playingCtl.add(playing);
    }
    _positionCtl.add(_remotePosition());
    _broadcastState();
    return out.send(op, args);
  }

  MediaItem _toMediaItem(Track t) => MediaItem(
    id: t.key,
    title: t.displayTitle,
    artist: t.artist,
    duration: t.duration,
    artUri: t.artworkUrl == null
        ? null
        : t.artworkUrl!.startsWith('/')
        ? Uri.file(t.artworkUrl!)
        // A Windows cover file (C:\…) isn't a web address.
        : RegExp(r'^[A-Za-z]:\\').hasMatch(t.artworkUrl!)
        ? Uri.file(t.artworkUrl!, windows: true)
        // Older YouTube videos have no hq720 thumbnail, and the system's
        // player (lock screen, Control Center) can't fall back by itself:
        // mqdefault exists for every video, 16:9 without bars too.
        : Uri.parse(t.artworkUrl!.replaceFirst('/hq720.jpg', '/mqdefault.jpg')),
  );
}
