import 'dart:async';

import 'package:media_kit/media_kit.dart' hide Track;
import 'package:segue_core/track.dart';

/// The music under the year in review: each slide plays its song from
/// about a third in (where the chorus usually is), crossfading from one to
/// the next. Every song is made ready (found, opened, moved to its start,
/// silent) as soon as the story opens, so a slide's song starts the moment
/// the slide does. Players of its own: the queue and the history stay as
/// they were.
class StoryMusic {
  StoryMusic(this._uriFor);

  /// A playable address for a song without queueing it.
  final Future<Uri> Function(Track track) _uriFor;

  final _ready = <String, Future<_Voice?>>{};

  /// Every player made and not yet let go, so closing frees them all.
  final _alive = <_Voice>{};
  _Voice? _current;
  String? _key;
  int _turn = 0;
  bool _held = false;
  bool _closed = false;

  /// Where [length] of a song is worth hearing: about a third in, where
  /// the chorus usually is. Short songs play from the start.
  static Duration startIn(Duration? length) {
    if (length == null || length <= Duration.zero) {
      return const Duration(seconds: 45);
    }
    if (length < const Duration(seconds: 70)) return Duration.zero;
    return length * 0.35;
  }

  /// How many songs are kept ready ahead: the next one or two, not all.
  /// Each ready song is a player holding a stream open, so the rest wait.
  static const ahead = 2;

  /// Gets the next [ahead] of [upcoming] (story order, from the slide on
  /// screen) ready, one request at a time, and lets go of songs that are
  /// neither playing nor coming up.
  Future<void> prepareAhead(Iterable<Track> upcoming) async {
    final next = <Track>[];
    for (final t in upcoming) {
      if (next.every((x) => x.key != t.key)) next.add(t);
      if (next.length == ahead) break;
    }
    final keep = {for (final t in next) t.key, ?_key};
    for (final key in _ready.keys.toList()) {
      if (keep.contains(key)) continue;
      final f = _ready.remove(key)!;
      // After the crossfade out has had its time.
      Future<void>.delayed(const Duration(milliseconds: 600), () async {
        final v = await f;
        if (v == null || identical(v, _current) || !_alive.remove(v)) return;
        v.fade?.cancel();
        await v.p.dispose();
      });
    }
    for (final t in next) {
      if (_closed) return;
      await _prepare(t);
    }
  }

  Future<_Voice?> _prepare(Track t) =>
      _ready.putIfAbsent(t.key, () => _open(t));

  Future<_Voice?> _open(Track t) async {
    Player? p;
    try {
      final uri = await _uriFor(t);
      if (_closed) return null;
      p = Player(
        configuration: const PlayerConfiguration(
          logLevel: MPVLogLevel.error,
          // A few seconds of each song play: a small buffer, not the
          // 32 MB a full player keeps.
          bufferSize: 3 * 1024 * 1024,
        ),
      );
      await p.setVolume(0);
      await p.open(Media(uri.toString()), play: false);
      final length = await p.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(const Duration(seconds: 6), onTimeout: () => Duration.zero);
      final at = startIn(
        (t.duration ?? Duration.zero) > Duration.zero ? t.duration : length,
      );
      if (at > Duration.zero) await p.seek(at);
      if (_closed) {
        await p.dispose();
        return null;
      }
      final v = _Voice(p);
      _alive.add(v);
      return v;
    } catch (_) {
      // No sound is better than a stuck story.
      await p?.dispose();
      return null;
    }
  }

  /// Plays [track] (keeps it going if it already is); null fades out.
  Future<void> play(Track? track) async {
    if (_closed || track?.key == _key) return;
    final turn = ++_turn;
    _key = track?.key;
    final old = _current;
    _current = null;
    // The old one fades while the new one comes in.
    if (old != null) unawaited(old.fadeTo(0, 450).then((_) => old.p.pause()));
    if (track == null) return;
    final v = await _prepare(track);
    if (v == null || turn != _turn || _closed) return;
    _current = v;
    if (!_held) await v.p.play();
    await v.fadeTo(100, 900);
  }

  /// Holding the story holds the music too.
  void hold(bool on) {
    _held = on;
    final p = _current?.p;
    if (p == null) return;
    on ? p.pause() : p.play();
  }

  /// Silence at once and let everything go.
  Future<void> dispose() async {
    _closed = true;
    _turn++;
    final pending = _ready.values.toList();
    _ready.clear();
    _current = null;
    // Ones still opening land in [_alive] (or bail out on [_closed]).
    await Future.wait(pending);
    final all = _alive.toList();
    _alive.clear();
    for (final v in all) {
      v.fade?.cancel();
      await v.p.setVolume(0);
      await v.p.pause();
      await v.p.dispose();
    }
  }
}

class _Voice {
  _Voice(this.p);
  final Player p;
  double volume = 0;
  Timer? fade;

  Future<void> fadeTo(double target, int ms) {
    fade?.cancel();
    final done = Completer<void>();
    final from = volume;
    final steps = (ms / 30).ceil().clamp(1, 100);
    var i = 0;
    fade = Timer.periodic(const Duration(milliseconds: 30), (t) {
      i++;
      volume = from + (target - from) * (i / steps);
      unawaited(p.setVolume(volume));
      if (i >= steps) {
        t.cancel();
        done.complete();
      }
    });
    return done.future;
  }
}
