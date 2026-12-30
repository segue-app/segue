import 'package:flutter_test/flutter_test.dart';
import 'package:segue/core/library/library_store.dart';
import 'package:segue_core/track.dart';

Track _t(String id, String artist, {int secs = 180}) => Track(
  id: id,
  source: SourceKind.youtube,
  title: 'Song $id',
  artist: artist,
  duration: Duration(seconds: secs),
);

void main() {
  late LibraryStore store;
  setUp(() => store = LibraryStore.memory());
  tearDown(() => store.dispose());

  final now = DateTime.now();
  final today = (
    from: now.subtract(const Duration(days: 1)),
    to: now.add(const Duration(days: 1)),
  );

  test('counts plays, songs, artists, time and the tops', () {
    for (var i = 0; i < 3; i++) {
      store.recordPlay(_t('a', 'Linkin Park'));
    }
    store.recordPlay(_t('b', 'Linkin Park feat. Jay-Z', secs: 240));
    store.recordPlay(_t('c', 'Zivert'));
    store.setLiked(_t('c', 'Zivert'), true);

    final s = store.stats(today.from, today.to);
    expect(s.plays, 5);
    expect(s.tracks, 3);
    expect(s.artists, 2, reason: 'a feat. counts for the main artist');
    expect(s.minutes, (3 * 180 + 240 + 180) ~/ 60);
    expect(s.newLikes, 1);
    expect(s.topTracks.first.track.id, 'a');
    expect(s.topTracks.first.plays, 3);
    expect(s.topArtists.first.artist, 'Linkin Park');
    expect(s.topArtists.first.plays, 4);
    expect(s.topArtists.first.cover.id, 'a');
    expect(s.byHour.reduce((x, y) => x + y), 5);
  });

  test('outside the period nothing counts', () {
    store.recordPlay(_t('a', 'Linkin Park'));
    final s = store.stats(DateTime(2020), DateTime(2021));
    expect(s.isEmpty, isTrue);
    expect(s.topArtists, isEmpty);
  });

  test('main artist of a credit', () {
    expect(mainArtist('A, B'), 'A');
    expect(mainArtist('A & B'), 'A');
    expect(mainArtist('A ft. B'), 'A');
    expect(mainArtist('XXXTENTACION'), 'XXXTENTACION');
    expect(mainArtist('Macan x Jakone'), 'Macan');
  });
}
