import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:segue/core/player/chunked_source.dart';

/// A file server like googlevideo: byte ranges only; [cut] links serve the
/// first [limit] bytes and refuse the rest with 403 (what some YouTube
/// clients' links do).
class _Upstream {
  _Upstream(this.file);
  final Uint8List file;
  static const limit = 512 * 1024;
  final cut = <String>{};
  late HttpServer _s;
  var requests = 0;

  Future<void> start() async {
    _s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _s.listen((req) async {
      requests++;
      final m = RegExp(r'bytes=(\d+)-(\d+)')
          .firstMatch(req.headers.value('range') ?? '');
      final res = req.response;
      if (m == null) {
        res.statusCode = 403;
        return res.close();
      }
      final from = int.parse(m[1]!), to = int.parse(m[2]!);
      if (cut.contains(req.uri.path) && to >= limit) {
        res.statusCode = 403;
        return res.close();
      }
      res.statusCode = 206;
      res.add(file.sublist(from, to + 1));
      await res.close();
    });
  }

  Uri link(String name) => Uri.parse('http://127.0.0.1:${_s.port}/$name');
  Future<void> stop() => _s.close(force: true);
}

Future<Uint8List> _readAll(Uri local) async {
  final c = HttpClient();
  try {
    final req = await c.getUrl(local);
    final res = await req.close();
    final out = BytesBuilder();
    await for (final b in res) {
      out.add(b);
    }
    return out.toBytes();
  } finally {
    c.close(force: true);
  }
}

void main() {
  // 1.9 MB: a short song, the size whose links used to pass the check.
  final file = Uint8List.fromList([
    for (var i = 0; i < 1900000; i++) (i * 31 + (i >> 9)) & 0xff,
  ]);
  late _Upstream up;
  setUp(() async {
    up = _Upstream(file);
    await up.start();
  });
  tearDown(() => up.stop());

  test('plays the whole file through, a piece at a time', () async {
    final local = await ChunkProxy.instance.wrap(up.link('ok'), file.length);
    final got = await _readAll(local);
    expect(got.length, file.length);
    expect(got, file);
    // 512 KB pieces: 4 requests for 1.9 MB.
    expect(up.requests, 4);
  });

  test('a link that stops after the first piece: goes on with a fresh one, '
      'from the same byte', () async {
    up.cut.add('/dead');
    var asked = 0;
    final local = await ChunkProxy.instance.wrap(
      up.link('dead'),
      file.length,
      refresh: () async {
        asked++;
        return (up.link('fresh'), file.length);
      },
    );
    final got = await _readAll(local);
    expect(got, file, reason: 'no gap, no repeat where the links changed');
    expect(asked, 1);
  });

  test('a fresh link to a different file isn\'t spliced in', () async {
    up.cut.add('/dead');
    final local = await ChunkProxy.instance.wrap(
      up.link('dead'),
      file.length,
      refresh: () async => (up.link('other'), file.length - 10),
    );
    final c = HttpClient();
    addTearDown(() => c.close(force: true));
    final res = await (await c.getUrl(local)).close();
    final seen = <int>[];
    try {
      await for (final b in res) {
        seen.addAll(b);
      }
    } on HttpException {
      // The connection drops short of the promised length.
    }
    // Only what really is this file: the first piece, then nothing.
    expect(seen.length, 512 * 1024);
    expect(seen, file.sublist(0, 512 * 1024));
  });
}
