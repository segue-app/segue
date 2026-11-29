import 'dart:async';

import 'package:flutter/foundation.dart';

/// "Таймер сна": stops playback after a while, fading the last ten seconds
/// out instead of cutting off, or at the end of the current track.
///
/// It only decides when and how loud; the player applies [gain] (through
/// [onGain]) and stops ([onStop]).
class SleepTimer {
  SleepTimer({required this.onGain, required this.onStop});

  final void Function() onGain;
  final void Function() onStop;

  /// When playback will stop, or null.
  final at = ValueNotifier<DateTime?>(null);

  /// Stops at the end of the current track instead.
  final afterTrack = ValueNotifier<bool>(false);

  /// Volume multiplier while fading out (1 = as is).
  double get gain => _gain;
  double _gain = 1;

  Timer? _timer;

  static const fade = Duration(seconds: 10);
  static const _steps = 20;

  void set(Duration? after, {bool endOfTrack = false}) {
    _timer?.cancel();
    _setGain(1);
    afterTrack.value = endOfTrack;
    at.value = after == null ? null : DateTime.now().add(after);
    if (after == null) return;
    final wait = after > fade ? after - fade : Duration.zero;
    _timer = Timer(wait, () {
      var step = 0;
      _timer = Timer.periodic(fade ~/ _steps, (t) {
        step++;
        _setGain((1 - step / _steps).clamp(0.0, 1.0));
        if (step >= _steps) {
          t.cancel();
          onStop();
          _setGain(1);
          at.value = null;
        }
      });
    });
  }

  void _setGain(double g) {
    _gain = g;
    onGain();
  }

  void dispose() => _timer?.cancel();
}
