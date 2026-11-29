/// The device this player is the remote for ("Spotify Connect" mode): how
/// to send it commands and where its playback is by our clock.
///
/// The other device reports its state every few seconds; between reports
/// the position moves on here, so the progress bar doesn't jump.
class RemoteOutput {
  RemoteOutput(this.id, this.send);

  final String id;
  final Future<void> Function(String op, [Map<String, dynamic>? args]) send;

  bool _playing = false;
  int _posMs = 0;
  DateTime _at = DateTime(0);

  /// How far into its queue the other device's list starts (it may send
  /// only a window of a long queue).
  int offset = 0;

  bool get playing => _playing;

  /// Carries on from the device controlled before, so switching from one
  /// to another doesn't flash "paused at 0:00" until the new one reports.
  void continueFrom(RemoteOutput? previous) {
    if (previous == null) return;
    _playing = previous._playing;
    _posMs = previous._posMs;
    _at = previous._at;
    offset = previous.offset;
  }

  /// Where it plays now; never past the song's [length].
  Duration position(Duration? length, {DateTime? now}) {
    final moving = _playing
        ? (now ?? DateTime.now()).difference(_at).inMilliseconds
        : 0;
    final d = length?.inMilliseconds;
    final p = _posMs + moving;
    return Duration(milliseconds: d != null && p > d ? d : p);
  }

  /// A state message: it was at [positionMs] at [at] (our clock).
  void report({
    required bool playing,
    required int positionMs,
    required DateTime at,
  }) {
    _playing = playing;
    _posMs = positionMs;
    _at = at;
  }

  /// Shown right away, before the device confirms: a seek to [to].
  void moveTo(Duration to, {DateTime? now}) {
    _posMs = to.inMilliseconds;
    _at = now ?? DateTime.now();
  }

  /// Shown right away, before the device confirms: play or pause.
  void setPlaying(bool playing, Duration? length, {DateTime? now}) {
    final t = now ?? DateTime.now();
    _posMs = position(length, now: t).inMilliseconds;
    _at = t;
    _playing = playing;
  }
}
