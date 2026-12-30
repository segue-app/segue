import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:segue/core/catalog/deezer.dart';

void main() {
  // Deezer's track search: title, artist and the album it's on.
  Catalog deezer(List<(String, String, int)> found) => Catalog(
    client: MockClient(
      (_) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'data': [
              for (final (title, artist, album) in found)
                {
                  'title': title,
                  'artist': {'name': artist},
                  'duration': 200,
                  'album': {'id': album, 'cover_xl': 'https://x/$album.jpg'},
                },
            ],
          }),
        ),
        200,
      ),
    ),
  );

  test('finds the album of the same song by the same artist', () async {
    final c = deezer([
      ('Numb (Remix)', 'Someone Else', 1),
      ('Numb', 'Linkin Park', 42),
    ]);
    expect(await c.albumOf('Linkin Park', 'Numb'), 42);
  });

  test('no sure match, no album: not a guess', () async {
    final c = deezer([('Another Song', 'Linkin Park', 7)]);
    expect(await c.albumOf('Linkin Park', 'Numb'), isNull);
  });
}
