import 'package:flutter_test/flutter_test.dart';
import 'package:segue/ui/widgets/lyrics_view.dart';

Duration ms(int v) => Duration(milliseconds: v);

void main() {
  const frame = Duration(microseconds: 16667);

  test('runs on with the music between reports', () {
    final next = steadyClock(ms(10000), frame, ms(10016));
    expect(next.inMilliseconds, closeTo(10016, 2));
  });

  test('a seek far off is taken at once, forward and back', () {
    expect(steadyClock(ms(10000), frame, ms(60000)), ms(60000));
    expect(steadyClock(ms(60000), frame, ms(10000)), ms(10000));
  });

  test('the player a little behind (a seek landed just before the line): '
      'waits for it, never goes back and never breaks', () {
    // Tapped a line at 0:20.000, the player reports 0:19.880 after it.
    var shown = ms(20000);
    var told = ms(19880);
    for (var i = 0; i < 60; i++) {
      final next = steadyClock(shown, frame, told);
      expect(next, greaterThanOrEqualTo(shown), reason: 'frame $i');
      shown = next;
      told += frame;
    }
    // A second on, it runs with the music again.
    expect((shown - told).inMilliseconds.abs(), lessThan(70));
    expect(shown, greaterThan(ms(20500)));
  });
}
