import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:segue_sources/music_source.dart';
import 'package:segue_sources/yt_mirrors.dart';

/// Mirrors that answer (or don't) as told, and a count of who was asked.
class _Net {
  /// Invidious hosts in the public directory.
  List<String> directory = [
    for (var i = 1; i <= 10; i++) 'https://inv$i.example',
  ];

  /// Hosts that answer a search; every other one fails.
  final working = <String>{};

  /// Hosts that answer only after this long.
  final slow = <String, Duration>{};

  final asked = <String>[];

  http.Client get client => MockClient((req) async {
    final host = '${req.url.scheme}://${req.url.host}';
    if (req.url.host == 'api.invidious.io') {
      return http.Response(
        jsonEncode([
          for (final d in directory)
            [
              Uri.parse(d).host,
              {'type': 'https', 'api': true, 'uri': d},
            ],
        ]),
        200,
      );
    }
    asked.add(host);
    final wait = slow[host];
    if (wait != null) await Future<void>.delayed(wait);
    if (!working.contains(host)) return http.Response('down', 502);
    final piped = req.url.path == '/search';
    return http.Response(
      jsonEncode(
        piped
            ? {
                'items': [
                  {
                    'type': 'stream',
                    'url': '/watch?v=abc',
                    'title': 'Song',
                    'uploaderName': 'Artist',
                    'duration': 200,
                  },
                ],
              }
            : [
                {
                  'type': 'video',
                  'videoId': 'abc',
                  'title': 'Song',
                  'author': 'Artist',
                  'lengthSeconds': 200,
                },
              ],
      ),
      200,
    );
  });
}

void main() {
  late _Net net;
  late YtMirrors m;
  setUp(() {
    net = _Net();
    m = YtMirrors(client: net.client);
  });

  test('your own mirror is asked first, as Invidious and as Piped', () async {
    m.own = ['my-mirror.example/'];
    final order = await m.order();
    expect(order.take(2), [
      'inv https://my-mirror.example',
      'piped https://my-mirror.example',
    ]);
    net.working.add('https://my-mirror.example');
    final found = await m.search('song');
    expect(found.single.id, 'abc');
    // Answered at once: nobody else was bothered.
    expect(net.asked.toSet(), {'https://my-mirror.example'});
  });

  test('a few at a time, not every mirror for every song', () async {
    net.working.add('https://inv1.example');
    await m.search('song');
    expect(net.asked.length, lessThanOrEqualTo(4));
  });

  test('when the first ones fail, the next ones are asked', () async {
    net.working.add('https://inv9.example');
    final found = await m.search('song');
    expect(found, isNotEmpty);
    expect(net.asked, contains('https://inv9.example'));
  });

  test('the next few join if the first are slow, without waiting for them '
      'to time out', () async {
    for (var i = 1; i <= 4; i++) {
      net.slow['https://inv$i.example'] = const Duration(seconds: 6);
      net.working.add('https://inv$i.example');
    }
    net.working.add('https://inv5.example');
    final sw = Stopwatch()..start();
    await m.search('song');
    expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    expect(net.asked, contains('https://inv5.example'));
  });

  test('the one that answered is remembered, first next launch', () async {
    final saved = <List<String>>[];
    m.onGood = saved.add;
    net.working.add('https://inv7.example');
    await m.search('song');
    expect(saved.last.first, 'https://inv7.example');

    // Next launch.
    final net2 = _Net()..working.add('https://inv7.example');
    final again = YtMirrors(client: net2.client)..remembered = saved.last;
    expect((await again.order()).first, 'inv https://inv7.example');
    await again.search('song');
    expect(net2.asked.first, 'https://inv7.example');
  });

  test('a mirror that failed is left alone for a while', () async {
    net.working.add('https://inv8.example');
    await m.search('song'); // 1–7 fail on the way
    final order = await m.order();
    expect(order.first, 'inv https://inv8.example');
    expect(order, isNot(contains('inv https://inv1.example')));
    // Own mirrors are never put aside.
    m.own = ['https://inv1.example'];
    expect((await m.order()).first, 'inv https://inv1.example');
  });

  test('a search with no results doesn\'t count against a mirror', () async {
    net.working.clear();
    final empty = YtMirrors(
      client: MockClient((req) async {
        if (req.url.host == 'api.invidious.io') {
          return http.Response(
            jsonEncode([
              [
                'a.example',
                {'type': 'https', 'api': true, 'uri': 'https://a.example'},
              ],
            ]),
            200,
          );
        }
        return http.Response('[]', 200);
      }),
    );
    await expectLater(empty.search('nothing'), throwsA(anything));
    expect(await empty.order(), contains('inv https://a.example'));
  });

  test('the directory down at launch: asked again a minute later', () async {
    var up = false;
    var dirAsked = 0;
    final m = YtMirrors(
      client: MockClient((req) async {
        if (req.url.host == 'api.invidious.io') {
          dirAsked++;
          if (!up) throw StateError('offline');
          return http.Response(
            jsonEncode([
              [
                'inv.example',
                {'type': 'https', 'api': true, 'uri': 'https://inv.example'},
              ],
            ]),
            200,
          );
        }
        return http.Response('down', 502);
      }),
    );
    var now = DateTime(2026, 12, 28, 12);
    m.clock = () => now;
    m.remembered = ['https://kept.example'];
    var order = await m.order();
    expect(order, isNot(contains('inv https://inv.example')));
    // What answered last time is still asked first.
    expect(order.first, 'inv https://kept.example');
    up = true;
    now = now.add(const Duration(seconds: 70));
    order = await m.order();
    expect(order, contains('inv https://inv.example'));
    expect(dirAsked, 2);
    // Then cached for hours, not asked on every song.
    now = now.add(const Duration(minutes: 30));
    await m.order();
    expect(dirAsked, 2);
  });

  group('why a song didn\'t play', () {
    test('a country lock is said as such', () {
      expect(
        Unplayable.classify([
          'VideoUnplayableException: The uploader has not made this video available in your country',
          'stream rejected',
        ]),
        Why.region,
      );
    });

    test('removed or private', () {
      expect(
        Unplayable.classify(['Video unavailable: This video is private']),
        Why.removed,
      );
    });

    test('nothing answered: the network', () {
      expect(
        Unplayable.classify([
          'TimeoutException',
          'SocketException',
        ], network: true),
        Why.unreachable,
      );
      expect(Unplayable.classify(['stream rejected']), Why.failed);
      // YouTube refusing this network is the network too.
      expect(
        Unplayable.classify([
          'unplayable: Sign in to confirm you’re not a bot',
          'RequestLimitExceededException: Failed to perform an HTTP request',
        ]),
        Why.unreachable,
      );
    });

    test('ordinary failures aren\'t taken for a removed video', () {
      expect(
        Unplayable.classify([
          'StateError: mirror 503',
          'HTTP 503 Service Unavailable',
          'Failed to load page: bad message, storage usage high',
        ], network: true),
        Why.unreachable,
      );
      expect(
        Unplayable.classify(['https://region1.example/x: timeout']),
        Why.failed,
      );
    });

    test('age-restricted counts as closed', () {
      expect(Unplayable.classify(['Sign in to confirm your age']), Why.removed);
    });

    test('a lock wins over the network failing elsewhere', () {
      expect(
        Unplayable.classify([
          'not available in your country',
          'SocketException',
        ], network: true),
        Why.region,
      );
    });
  });
}
