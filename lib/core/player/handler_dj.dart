part of 'player_handler.dart';

/// What the DJ screen shows and does, and debug access to mpv.
extension HandlerDj on SegueAudioHandler {
  /// What the DJ screen shows, read every frame.
  DjState get dj {
    final cur = current;
    final i = _index + 1;
    final next = i < _tracks.length ? _tracks[i] : null;
    final svc = beats;
    final end = _trimEnd ?? mediaItem.value?.duration;
    final ns = _nextStart;
    final tail = _tail;
    final mixing = _mix != null || _mixStarting || _handedOver;
    final on = _handedOver;
    final plan = _beatPlan;
    // While mixing, the old song plays on the second player and this one
    // already carries the new song.
    final oldGrid =
        plan?.old ??
        (cur == null || end == null ? null : svc?.knownOutro(cur, end));
    final newGrid =
        plan?.incoming ??
        (next == null || ns == null || ns.$1 != next.key
            ? null
            : svc?.knownIntro(next, ns.$2));
    Duration? until;
    if (!mixing && fadeSeconds >= 1 && next != null && end != null) {
      final left = end - _player.state.position;
      final lead = Duration(milliseconds: (fadeSeconds * 1000).round() + 6000);
      until = left - lead;
      if (until.isNegative) until = Duration.zero;
    }
    return DjState(
      outgoing: on && tail != null ? _previous : cur,
      incoming: on ? cur : next,
      outgoingGrid: on
          ? oldGrid
          : (cur == null || end == null ? null : svc?.knownOutro(cur, end)),
      incomingGrid: newGrid,
      outgoingPosition: on && tail != null
          ? tail.state.position
          : _player.state.position,
      incomingPosition: on ? _player.state.position : null,
      outgoingSpeed: on ? (plan?.oldSpeed ?? 1) : _tempo,
      incomingSpeed: on ? _tempo : (plan?.speed ?? _mixTempo),
      progress: _mixProgress,
      mixing: mixing,
      waitingForBar: _beatHold,
      beatMatched: plan != null,
      untilMix: until,
      playing: _player.state.playing,
    );
  }

  /// Just the moving parts of [dj], cheap enough to read every frame.
  ({Duration outgoing, Duration? incoming, double progress, bool playing})
  get djClock {
    final tail = _tail;
    final on = _handedOver;
    return (
      outgoing: on && tail != null
          ? tail.state.position
          : _player.state.position,
      incoming: on ? _player.state.position : null,
      progress: _mix != null || _mixStarting ? _mixProgress : 0,
      playing: _player.state.playing,
    );
  }

  /// The song that was mixed out (the second player plays it).
  Track? get _previous => _index > 0 ? _tracks[_index - 1] : null;

  /// Starts the mix into the next song now, wherever this one is.
  Future<void> mixNow() async {
    if (_mix != null || _mixStarting || _out != null) return;
    if (_index >= _tracks.length - 1 || !_player.state.playing) return;
    if (fadeSeconds < 1) fadeSeconds = 6;
    _mixFailedToken = -1;
    await _startMix(_player.state.position);
  }

  /// After a tempo-matched mix, drift back to the song's own tempo.
  void _easeTempo() {
    _tempoEase?.cancel();
    if ((_tempo - 1).abs() < 0.002) return;
    final from = _tempo;
    var step = 0;
    _tempoEase = Timer.periodic(const Duration(milliseconds: 250), (t) {
      step++;
      final x = (step / 60).clamp(0.0, 1.0); // ~15 s
      _setTempo(from + (1 - from) * Curves.easeInOut.transform(x));
      if (x >= 1) t.cancel();
    });
  }

  void _stopMix() {
    _mixProgress = 0;
    _mix?.cancel();
    _mix = null;
    _handedOver = false;
    _beatPlan = null;
    _beatHold = false;
    _tempoEase?.cancel();
    _tail?.stop();
    if (_edgeGain != 1) {
      _edgeGain = 1;
      _applyVolume();
    }
  }

  AudioFx get fx => _fx;

  /// Sets an mpv property (diagnostics and tests).
  Future<void> debugSetProperty(String name, String value) => _mpv(name, value);

  /// Reads an mpv property (diagnostics and tests).
  Future<String> debugProperty(String name) async {
    final native = _player.platform;
    return native is NativePlayer ? native.getProperty(name) : '';
  }
}
