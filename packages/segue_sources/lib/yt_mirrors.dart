import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Free public YouTube mirrors (Invidious and Piped): a way around when
/// YouTube itself is blocked or throttled on this network.
///
/// Volunteers run them, so they come and go. The list is fetched fresh,
/// mirrors that answered are tried first, and every request is short.
class YtMirrors {
  YtMirrors({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;

  /// Piped has no machine-readable list, so these are its long-running
  /// public API hosts; Invidious hosts come from its own directory.
  static const _piped = [
    'https://api.piped.private.coffee',
    'https://pipedapi.kavin.rocks',
    'https://pipedapi.adminforge.de',
    'https://pipedapi.leptons.xyz',
    'https://pipedapi.drgns.space',
    'https://pipedapi.ducks.party',
    'https://pipedapi.reallyaweso.me',
    'https://api.piped.yt',
  ];

  static const _timeout = Duration(seconds: 8);

  /// The time (tests move it).
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  List<_Mirror>? _list;
  DateTime _listAt = DateTime(0);

  /// The user's own mirrors (Piped or Invidious), asked before the public
  /// ones. Which kind isn't asked: each is tried as both.
  List<String> own = const [];

  /// Mirrors that answered, best first: kept between launches
  /// ([remembered] at start, [onGood] when it changes).
  final _good = <String>[];
  void Function(List<String> good)? onGood;
  set remembered(List<String> bases) => _good
    ..clear()
    ..addAll(bases.take(8));

  /// Mirrors that failed lately, skipped until then.
  final _downUntil = <String, DateTime>{};
  final _fails = <String, int>{};

  /// Asked at once; the next ones only if these don't answer soon.
  static const _wave = 4;
  static const _waveGap = Duration(milliseconds: 2500);

  Future<List<_Mirror>> _mirrors() async {
    if (_list != null &&
        clock().difference(_listAt) < const Duration(hours: 6)) {
      return _list!;
    }
    var inv = <_Mirror>[];
    var fetched = false;
    try {
      final res = await _http
          .get(
            Uri.parse(
              'https://api.invidious.io/instances.json?sort_by=type,users',
            ),
          )
          .timeout(_timeout);
      for (final e in jsonDecode(res.body) as List) {
        final info = (e as List)[1] as Map;
        if (info['type'] == 'https' && info['api'] == true) {
          // Most used first, as the directory sorts them.
          inv.add(_Mirror('${info['uri']}', piped: false));
        }
      }
      fetched = inv.isNotEmpty;
    } catch (_) {}
    if (fetched) {
      _listAt = clock();
    } else {
      // The directory didn't answer (offline at launch, it's down): keep
      // what was known and ask again in a minute, not in six hours.
      inv = [
        for (final m in _list ?? const <_Mirror>[])
          if (!m.piped) m,
      ];
      _listAt = clock().subtract(
        const Duration(hours: 6) - const Duration(minutes: 1),
      );
    }
    return _list = [...inv, for (final p in _piped) _Mirror(p, piped: true)];
  }

  /// The order to ask in: own mirrors, those that answered before, the
  /// rest; none that failed a moment ago.
  @visibleForTesting
  Future<List<String>> order() async => [
    for (final m in await _ordered()) '${m.piped ? 'piped' : 'inv'} ${m.base}',
  ];

  Future<List<_Mirror>> _ordered() async {
    final now = DateTime.now();
    bool up(_Mirror m) => !(_downUntil[m.base]?.isAfter(now) ?? false);
    final mine = [
      for (final b in own) ...[
        _Mirror(_clean(b), piped: false),
        _Mirror(_clean(b), piped: true),
      ],
    ];
    final all = await _mirrors();
    final known = {for (final m in all) m.base: m};
    // Remembered from earlier, even when today's directory didn't come.
    final good = [for (final b in _good) known[b] ?? _Mirror(b, piped: false)];
    final seen = <_Mirror>{};
    // Own mirrors always: a self-run one is worth waiting for.
    return [
      ...mine.where(seen.add),
      ...good.where(up).where(seen.add),
      ...all.where(up).where(seen.add),
    ];
  }

  static String _clean(String base) {
    var b = base.trim();
    if (!b.contains('://')) b = 'https://$b';
    while (b.endsWith('/')) {
      b = b.substring(0, b.length - 1);
    }
    return b;
  }

  void _answered(_Mirror m) {
    _fails.remove(m.base);
    _downUntil.remove(m.base);
    if (own.map(_clean).contains(m.base)) return;
    if (_good.isNotEmpty && _good.first == m.base) return;
    _good
      ..remove(m.base)
      ..insert(0, m.base);
    if (_good.length > 8) _good.removeLast();
    onGood?.call(List.of(_good));
  }

  void _failed(_Mirror m) {
    // Longer each time it fails in a row: 2, 4, 8… minutes, at most 2 h.
    final n = (_fails[m.base] ?? 0) + 1;
    _fails[m.base] = n;
    _downUntil[m.base] = DateTime.now().add(
      Duration(minutes: (1 << n).clamp(2, 120)),
    );
    if (_good.remove(m.base)) onGood?.call(List.of(_good));
  }

  /// A few mirrors at a time, best first; the first good answer wins.
  /// The next few join only if those haven't answered in [_waveGap].
  /// [emptyIsFine]: a mirror with nothing to say (a search without
  /// results) still works; only errors count against it.
  Future<T> _first<T>(
    Future<T?> Function(_Mirror m) ask, {
    bool emptyIsFine = false,
  }) async {
    final order = await _ordered();
    if (order.isEmpty) throw StateError('no mirror answered');
    final done = Completer<T>();
    var started = 0, left = 0;
    // Own mirrors on their own first: the public ones only if they fail
    // or keep it waiting.
    final mine = {for (final b in own) _clean(b)};
    final ownFirst = order.takeWhile((m) => mine.contains(m.base)).length;
    void next() {
      if (done.isCompleted) return;
      final size = started == 0 && ownFirst > 0 ? ownFirst : _wave;
      final batch = order.skip(started).take(size).toList();
      started += batch.length;
      for (final m in batch) {
        left++;
        ask(m)
            .timeout(_timeout)
            .then((v) {
              if (v == null) {
                if (!emptyIsFine) _failed(m);
              } else {
                _answered(m);
                if (!done.isCompleted) done.complete(v);
              }
            }, onError: (Object _) => _failed(m))
            .whenComplete(() {
              left--;
              if (done.isCompleted) return;
              // All asked so far said no: don't wait for the gap.
              if (left == 0 && started < order.length) next();
              if (left == 0 && started >= order.length) {
                done.completeError(StateError('no mirror answered'));
              }
            });
      }
    }

    next();
    final timer = Timer.periodic(_waveGap, (_) {
      if (started < order.length) next();
    });
    try {
      return await done.future.timeout(const Duration(seconds: 20));
    } finally {
      timer.cancel();
    }
  }

  Future<Object?> _json(Uri uri) async {
    final res = await _http.get(uri).timeout(_timeout);
    // A broken mirror, not an empty answer.
    if (res.statusCode != 200) throw StateError('mirror ${res.statusCode}');
    return jsonDecode(res.body);
  }

  /// Videos for [query]: id, title, channel, length.
  Future<List<MirrorVideo>> search(String query) => _first((m) async {
    if (m.piped) {
      final j = await _json(
        Uri.parse('${m.base}/search')
            .replace(queryParameters: {'q': query, 'filter': 'videos'}),
      );
      final items = (j as Map?)?['items'] as List? ?? const [];
      final out = [
        for (final i in items.cast<Map>())
          if (i['type'] == 'stream' && '${i['url']}'.contains('v='))
            MirrorVideo(
              id: '${i['url']}'.split('v=').last,
              title: '${i['title']}',
              author: '${i['uploaderName'] ?? ''}',
              seconds: (i['duration'] as num?)?.toInt() ?? 0,
              verified: i['uploaderVerified'] == true,
            ),
      ];
      return out.isEmpty ? null : out;
    }
    final j = await _json(
      Uri.parse('${m.base}/api/v1/search')
          .replace(queryParameters: {'q': query, 'type': 'video'}),
    );
    final out = [
      for (final i in (j as List? ?? const []).cast<Map>())
        if (i['type'] == 'video')
          MirrorVideo(
            id: '${i['videoId']}',
            title: '${i['title']}',
            author: '${i['author'] ?? ''}',
            seconds: (i['lengthSeconds'] as num?)?.toInt() ?? 0,
            verified: i['authorVerified'] == true,
          ),
    ];
    return out.isEmpty ? null : out;
  }, emptyIsFine: true);

  /// Audio files of a video, best first, as the mirrors hand them out
  /// (Invidious through itself, so they work where googlevideo doesn't).
  /// [check] says whether a file really plays to the end.
  Future<MirrorAudio> audio(
    String id,
    Future<bool> Function(MirrorAudio a) check,
  ) => _first((m) async {
    final List<MirrorAudio> found;
    if (m.piped) {
      final j = await _json(Uri.parse('${m.base}/streams/$id')) as Map?;
      found = [
        for (final s in (j?['audioStreams'] as List? ?? const []).cast<Map>())
          if (s['url'] != null)
            MirrorAudio(
              Uri.parse('${s['url']}'),
              mimeType: '${s['mimeType'] ?? 'audio/mp4'}',
              bitrate: (s['bitrate'] as num?)?.toInt() ?? 0,
              length: int.tryParse('${s['contentLength'] ?? ''}'),
            ),
      ];
    } else {
      final j = await _json(
        Uri.parse('${m.base}/api/v1/videos/$id?local=true'),
      ) as Map?;
      found = [
        for (final f
            in (j?['adaptiveFormats'] as List? ?? const []).cast<Map>())
          if ('${f['type']}'.startsWith('audio/') && f['url'] != null)
            MirrorAudio(
              _absolute(m.base, '${f['url']}'),
              mimeType: '${f['type']}'.split(';').first,
              bitrate: int.tryParse('${f['bitrate']}') ?? 0,
              length: int.tryParse('${f['clen'] ?? ''}'),
            ),
      ];
    }
    // AAC first: it plays on every platform.
    found.sort((a, b) {
      final am = a.mimeType.contains('mp4') ? 1 : 0;
      final bm = b.mimeType.contains('mp4') ? 1 : 0;
      return am != bm ? bm - am : b.bitrate - a.bitrate;
    });
    for (final a in found.take(2)) {
      if (await check(a)) return a;
    }
    debugPrint('mirror ${m.base}: no playable audio');
    return null;
  });

  static Uri _absolute(String base, String url) =>
      url.startsWith('/') ? Uri.parse('$base$url') : Uri.parse(url);
}

class _Mirror {
  const _Mirror(this.base, {required this.piped});

  final String base;
  final bool piped;

  @override
  bool operator ==(Object other) =>
      other is _Mirror && other.base == base && other.piped == piped;

  @override
  int get hashCode => Object.hash(base, piped);
}

@immutable
class MirrorVideo {
  const MirrorVideo({
    required this.id,
    required this.title,
    required this.author,
    required this.seconds,
    this.verified = false,
  });

  final String id, title, author;
  final int seconds;
  final bool verified;
}

@immutable
class MirrorAudio {
  const MirrorAudio(
    this.url, {
    required this.mimeType,
    required this.bitrate,
    this.length,
  });

  final Uri url;
  final String mimeType;
  final int bitrate;
  final int? length;
}
