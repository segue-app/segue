import 'dart:async';

import 'package:media_kit/media_kit.dart' show Player;

import 'package:segue_beats/beat_grid.dart';
import 'package:segue_core/track.dart';

/// How a beat-matched mix goes: the two songs' grids, the speed that
/// brings the next song to the old one's tempo, and the bar it starts on.
class BeatPlan {
  BeatPlan({
    required this.old,
    required this.incoming,
    required this.oldSpeed,
    required this.speed,
    required this.newPeriod,
    required this.newStart,
  });

  final BeatGrid old, incoming;
  final double oldSpeed;

  /// Speed of the new song (about 1).
  final double speed;

  /// The new song's beat as matched to the old one's (its own, or half
  /// or double it: 87 meets 174 on every other beat).
  final double newPeriod;

  /// Song time (s) the new song starts from: the first beat of a bar.
  final double newStart;

  static BeatPlan? make({
    required BeatGrid old,
    required BeatGrid incoming,
    required double oldSpeed,
    required double from,
  }) {
    final po = old.period;
    var pn = incoming.period;
    if (pn / po > 1.4) pn /= 2;
    if (pn / po < 0.71) pn *= 2;
    final speed = oldSpeed * pn / po;
    // More than 6 % off sounds stretched: those just crossfade.
    if ((speed - 1).abs() > 0.06) return null;
    final start = incoming.barAtOrAfter(from);
    if (start > incoming.to - 4) return null;
    return BeatPlan(
      old: old,
      incoming: incoming,
      oldSpeed: oldSpeed,
      speed: speed,
      newPeriod: pn,
      newStart: start,
    );
  }
}

/// A player's position between its reports: the last one carried forward
/// by the clock at the player's speed.
class TrackedPosition {
  TrackedPosition(Player p, this.speed) {
    _pos = p.state.position.inMicroseconds / 1e6;
    _at.start();
    _sub = p.stream.position.listen((d) {
      _pos = d.inMicroseconds / 1e6;
      _at
        ..reset()
        ..start();
    });
  }

  final double Function() speed;
  late final StreamSubscription<Duration> _sub;
  double _pos = 0;
  final _at = Stopwatch();

  double get now => _pos + _at.elapsedMicroseconds / 1e6 * speed();

  void cancel() => _sub.cancel();
}

/// A moment of the DJ screen: the two decks and the crossfade between.
class DjState {
  const DjState({
    required this.outgoing,
    required this.incoming,
    required this.outgoingGrid,
    required this.incomingGrid,
    required this.outgoingPosition,
    required this.incomingPosition,
    required this.outgoingSpeed,
    required this.incomingSpeed,
    required this.progress,
    required this.mixing,
    required this.waitingForBar,
    required this.beatMatched,
    required this.untilMix,
    required this.playing,
  });

  /// Deck A (playing, or being mixed out) and deck B (next, or coming in).
  final Track? outgoing, incoming;
  final BeatGrid? outgoingGrid, incomingGrid;
  final Duration outgoingPosition;
  final Duration? incomingPosition;
  final double outgoingSpeed, incomingSpeed;

  /// 0..1 through the crossfade.
  final double progress;
  final bool mixing, waitingForBar, beatMatched, playing;

  /// Time until the mix begins by itself (null: it won't).
  final Duration? untilMix;
}
