import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Local HTTP proxy that serves a remote file in small range requests.
///
/// Players ask for `bytes=0-` (the whole file); YouTube answers such
/// requests with 403 and only serves ranges up to ~1 MB. The player reads
/// from this proxy instead, which fetches 512 KB pieces behind it.
class ChunkProxy {
  ChunkProxy._();
  static final instance = ChunkProxy._();

  HttpServer? _server;
  final _client = http.Client();
  final _files = <String, (Uri, int)>{};

  /// How to get a fresh link to the same file, per local link.
  final _refresh = <String, Future<(Uri, int)?> Function()>{};
  final _refreshing = <String, Future<bool>>{};
  final _tees = <String, _Tee>{};
  var _next = 0;
  static const _chunk = 512 * 1024;

  /// Where the bytes the player reads are also written, so a song that
  /// played through is on disk already (the offline cache takes it
  /// instead of downloading it again). Null: nothing is kept.
  Directory? teeDir;

  /// A local URL for [url] of [length] bytes. [mime] names the kept file.
  /// [refresh]: a new link to the same file, when [url] stops serving it
  /// part way (YouTube links expire, some serve only the first megabyte).
  Future<Uri> wrap(
    Uri url,
    int length, {
    String? mime,
    Future<(Uri, int)?> Function()? refresh,
  }) async {
    final server = _server ??= await _start();
    final id = '${_next++}';
    _files[id] = (url, length);
    if (refresh != null) _refresh[id] = refresh;
    // A long session wrapped hundreds of songs: old links are long dead.
    while (_files.length > 32) {
      _refresh.remove(_files.keys.first);
      _files.remove(_files.keys.first);
    }
    final dir = teeDir;
    if (dir != null) {
      try {
        dir.createSync(recursive: true);
        _tees[id] = _Tee(
          File('${dir.path}${Platform.pathSeparator}tee_$id.${_ext(mime)}'),
          length,
        );
      } catch (_) {}
      // A few recent songs only: the rest are given up and deleted.
      while (_tees.length > 4) {
        _tees.remove(_tees.keys.first)?.discard();
      }
    }
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: '/f/$id',
    );
  }

  Future<HttpServer> _start() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen(_serve, onError: (_) {});
    return s;
  }

  /// Swaps [id]'s link for a fresh one to the same file, once at a time
  /// however many requests need it. False: there's none (or it's another
  /// file, which can't go on from the same byte).
  Future<bool> _renew(String id, Uri dead) {
    final get = _refresh[id];
    if (get == null) return Future.value(false);
    return _refreshing[id] ??= () async {
      try {
        final now = _files[id];
        if (now == null) return false;
        if (now.$1 != dead) return true; // another request renewed it
        final fresh = await get().timeout(const Duration(seconds: 25));
        if (fresh == null || fresh.$2 != now.$2) {
          debugPrint('stream: no fresh link to the same file');
          return false;
        }
        _files[id] = (fresh.$1, now.$2);
        debugPrint('stream: fresh link, going on');
        return true;
      } catch (e) {
        debugPrint('stream: fresh link failed: $e');
        return false;
      } finally {
        // One try per dead link: the next failure may ask again.
        unawaited(
          Future<void>.delayed(Duration.zero, () => _refreshing.remove(id)),
        );
      }
    }();
  }

  Future<void> _serve(HttpRequest req) async {
    final res = req.response;
    final id = req.uri.pathSegments.last;
    final entry = _files[id];
    if (entry == null) {
      res.statusCode = 404;
      return res.close();
    }
    var (url, length) = entry;
    var from = 0, to = length - 1;
    final range = RegExp(r'bytes=(\d*)-(\d*)')
        .firstMatch(req.headers.value('range') ?? '');
    if (range != null) {
      if (range[1]!.isNotEmpty) from = int.parse(range[1]!);
      if (range[2]!.isNotEmpty) {
        to = int.parse(range[2]!).clamp(from, length - 1);
      }
      res.statusCode = HttpStatus.partialContent;
      res.headers.set('Content-Range', 'bytes $from-$to/$length');
    }
    res.headers
      ..set('Accept-Ranges', 'bytes')
      ..contentLength = to - from + 1
      ..contentType = ContentType('audio', 'mp4');
    if (req.method == 'HEAD') return res.close();
    try {
      var pos = from;
      while (pos <= to) {
        final last = (pos + _chunk - 1).clamp(0, to);
        List<int>? bytes;
        Object? why;
        Future<void> fetch() async {
          for (var attempt = 0; attempt < 3 && bytes == null; attempt++) {
            try {
              final r = await _client
                  .get(url, headers: {'Range': 'bytes=$pos-$last'})
                  .timeout(const Duration(seconds: 15));
              if (r.statusCode == 200 || r.statusCode == 206) {
                bytes = r.bodyBytes;
              } else {
                why = 'HTTP ${r.statusCode}';
                // Refused, not busy: asking the same link again won't help.
                if (r.statusCode == 403 || r.statusCode == 404) break;
              }
            } catch (e) {
              why = e;
            }
          }
        }

        await fetch();
        if (bytes == null) {
          debugPrint('stream: bytes $pos-$last of $length refused ($why)');
          if (await _renew(id, url)) {
            url = _files[id]?.$1 ?? url;
            await fetch();
          }
        }
        if (bytes == null || bytes!.isEmpty) break;
        final got = bytes!;
        _tees[id]?.write(pos, got);
        res.add(got);
        await res.flush();
        pos += got.length;
      }
    } catch (_) {
      // Player closed the connection (seek): nothing to do.
    }
    // Nothing came at all (the source timed out): closing short of the
    // promised length throws; the player sees a dropped connection.
    await res.close().catchError((Object _) {});
  }

  /// The whole file behind [local] (a URL from [wrap]) once every byte of
  /// it went through, or null if it won't be (unknown URL, given up).
  Future<File?> kept(Uri local, {Duration wait = const Duration(minutes: 2)}) {
    if (local.host != '127.0.0.1' || local.port != _server?.port) {
      return Future.value(null);
    }
    final tee = _tees[local.pathSegments.last];
    if (tee == null) return Future.value(null);
    return tee.done.future.timeout(wait, onTimeout: () => null);
  }

  static String _ext(String? mime) {
    final m = mime ?? '';
    if (m.contains('webm') || m.contains('opus')) return 'webm';
    if (m.contains('mpeg') || m.contains('mp3')) return 'mp3';
    return 'm4a';
  }
}

/// One file being filled in as the player reads it (in any order: seeks
/// jump around), complete when every byte arrived.
class _Tee {
  _Tee(this.file, this.length);

  final File file;
  final int length;
  final done = Completer<File?>();

  RandomAccessFile? _raf;
  final _have = <(int, int)>[]; // merged [from, to) ranges
  var _writing = Future<void>.value();
  var _failed = false;

  void write(int pos, List<int> bytes) {
    if (_failed || done.isCompleted) return;
    _writing = _writing.then((_) async {
      try {
        final raf = _raf ??= await file.open(mode: FileMode.write);
        await raf.setPosition(pos);
        await raf.writeFrom(bytes);
        _add(pos, pos + bytes.length);
        if (_have.length == 1 && _have[0].$1 == 0 && _have[0].$2 >= length) {
          await raf.close();
          _raf = null;
          done.complete(file);
        }
      } catch (_) {
        discard();
      }
    });
  }

  void _add(int from, int to) {
    _have.add((from, to));
    _have.sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(int, int)>[];
    for (final r in _have) {
      if (merged.isNotEmpty && r.$1 <= merged.last.$2) {
        final last = merged.removeLast();
        merged.add((last.$1, r.$2 > last.$2 ? r.$2 : last.$2));
      } else {
        merged.add(r);
      }
    }
    _have
      ..clear()
      ..addAll(merged);
  }

  /// Given up: the file goes, unless someone took it away already (the
  /// cache moves a finished one into its own folder).
  void discard() {
    _failed = true;
    if (!done.isCompleted) done.complete(null);
    unawaited(() async {
      await _writing.catchError((Object _) {});
      try {
        await _raf?.close();
      } catch (_) {}
      try {
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
    }());
  }
}
