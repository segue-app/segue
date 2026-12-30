import 'package:flutter_test/flutter_test.dart';
import 'package:segue/ui/screens/stats_screen.dart';

void main() {
  test('year in review shows 1 December to 15 January only', () {
    expect(reviewRange(DateTime(2026, 11, 30)), isNull);
    expect(reviewRange(DateTime(2026, 12, 1)), StatsRange.year);
    expect(reviewRange(DateTime(2026, 12, 31, 23, 59)), StatsRange.year);
    expect(reviewRange(DateTime(2027, 1, 1)), StatsRange.lastYear);
    expect(reviewRange(DateTime(2027, 1, 15, 23, 59)), StatsRange.lastYear);
    expect(reviewRange(DateTime(2027, 1, 16)), isNull);
    expect(reviewRange(DateTime(2027, 6, 1)), isNull);
  });
}
