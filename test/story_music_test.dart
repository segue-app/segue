import 'package:flutter_test/flutter_test.dart';
import 'package:segue/ui/screens/year_review_music.dart';

void main() {
  test('starts about a third in, never at the very start', () {
    expect(
      StoryMusic.startIn(const Duration(minutes: 3)),
      const Duration(seconds: 63),
    );
    expect(
      StoryMusic.startIn(const Duration(seconds: 80)),
      const Duration(seconds: 28),
    );
    expect(StoryMusic.startIn(null), const Duration(seconds: 45));
    expect(
      StoryMusic.startIn(const Duration(seconds: 50)),
      Duration.zero,
      reason: 'too short to skip into',
    );
  });
}
