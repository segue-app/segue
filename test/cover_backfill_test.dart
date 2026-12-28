import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:segue/app/background_jobs.dart';
import 'package:segue/core/catalog/deezer.dart';
import 'package:segue/core/library/library_store.dart';
import 'package:segue_core/track.dart';

Track _imported(String title, {String? art, String artist = 'Artist'}) => Track(
  id: title,
  source: SourceKind.match,
  title: title,
  artist: artist,
  artworkUrl: art,
);

String _cover(String title) => 'https://cdn-images.dzcdn.net/$title.jpg';

/// Deezer's search, answering for the songs it [knows] with that song's
/// album; [down]: refuses everything, as when offline.
class _Deezer {
  _Deezer(this.knows);
  final Set<String> knows;
  bool down = false;
  final asked = <String>[];

  Catalog get catalog => Catalog(
    client: MockClient((req) async {
      final q = req.url.queryParameters['q'] ?? '';
      asked.add(q);
      if (down) return http.Response('busy', 503);
      final title = q.split(' ').last;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'data': [
              if (knows.contains(title))
                {
                  'title': title,
                  'duration': 200,
                  'artist': {'name': 'Artist'},
                  'album': {'cover_xl': _cover(title)},
                },
            ],
          }),
        ),
        200,
      );
    }),
  );
}

void main() {
  late LibraryStore store;
  late String playlist;

  setUp(() {
    store = LibraryStore.memory();
    playlist = store.createPlaylist('From Spotify');
  });
  tearDown(() => store.dispose());

  String? artOf(String title) => store
      .playlistTracks(playlist)
      .firstWhere((t) => t.title == title)
      .artworkUrl;

  test('imported songs get their album covers', () async {
    store.addToPlaylist(playlist, [
      _imported('one'),
      _imported('two'),
      _imported('kept', art: 'https://i.scdn.co/image/kept'),
    ]);
    final deezer = _Deezer({'one', 'two', 'kept'});
    await BackgroundJobs.fillCovers(
      store,
      deezer.catalog,
      pause: Duration.zero,
    );
    expect(artOf('one'), _cover('one'));
    expect(artOf('two'), _cover('two'));
    // A cover that came with the import is left alone, not even asked.
    expect(artOf('kept'), 'https://i.scdn.co/image/kept');
    expect(deezer.asked.where((q) => q.contains('kept')), isEmpty);
    expect(store.tracksWithoutArtwork(), isEmpty);
  });

  test(
    'a song Deezer doesn\'t have is asked about once, not every launch',
    () async {
      store.addToPlaylist(playlist, [_imported('rare'), _imported('one')]);
      final deezer = _Deezer({'one'});
      await BackgroundJobs.fillCovers(
        store,
        deezer.catalog,
        pause: Duration.zero,
      );
      expect(artOf('rare'), isNull);
      expect(deezer.asked, hasLength(2));
      // Next launch: nothing left to ask.
      await BackgroundJobs.fillCovers(
        store,
        deezer.catalog,
        pause: Duration.zero,
      );
      expect(deezer.asked, hasLength(2));
    },
  );

  test('offline: nothing is marked done, the next pass tries again', () async {
    store.addToPlaylist(playlist, [
      for (var i = 0; i < 20; i++) _imported('s$i'),
    ]);
    final deezer = _Deezer({for (var i = 0; i < 20; i++) 's$i'})..down = true;
    await BackgroundJobs.fillCovers(
      store,
      deezer.catalog,
      pause: Duration.zero,
    );
    // It gives up after three batches in a row fail, not after all 20.
    expect(deezer.asked, hasLength(12));
    expect(store.tracksWithoutArtwork(), hasLength(20));
    // Back online: every song is found.
    deezer.down = false;
    await BackgroundJobs.fillCovers(
      store,
      deezer.catalog,
      pause: Duration.zero,
    );
    expect(store.tracksWithoutArtwork(), isEmpty);
    expect(artOf('s19'), _cover('s19'));
  });

  test('songs added later are looked up too', () async {
    store.addToPlaylist(playlist, [_imported('one')]);
    final deezer = _Deezer({'one', 'two'});
    await BackgroundJobs.fillCovers(
      store,
      deezer.catalog,
      pause: Duration.zero,
    );
    store.addToPlaylist(playlist, [_imported('two')]);
    await BackgroundJobs.fillCovers(
      store,
      deezer.catalog,
      pause: Duration.zero,
    );
    expect(artOf('two'), _cover('two'));
    expect(deezer.asked.where((q) => q.contains('one')), hasLength(1));
  });
}
