import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'package:segue_core/track.dart';

import 'package:segue_core/l10n.dart';

// Each area of the library is an extension in its own file: one store,
// one database, one change stream, read in parts. Extension methods aren't
// virtual: test with a real store (LibraryStore.memory()), never a fake
// that extends or implements this class.
part 'library_likes.dart';
part 'library_playlists.dart';
part 'library_history.dart';
part 'library_files.dart';
part 'library_stats.dart';

const _day = 24 * 60 * 60 * 1000;

/// A user playlist (tracks are loaded separately).
class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    required this.count,
    this.coverUrl,
  });

  final String id;
  final String name;
  final int count;

  /// Artwork of the first track, used as the playlist cover.
  final String? coverUrl;
}

/// A paired device.
class Peer {
  const Peer({
    required this.id,
    required this.name,
    required this.platform,
    required this.token,
    this.sentSeq = 0,
    this.recvSeq = 0,
    this.host,
    this.port,
  });

  final String id;
  final String name;
  final String platform;

  /// Shared secret from pairing; both sides send it with every request.
  final String token;

  /// Our change number the peer has already received.
  final int sentSeq;

  /// The peer's change number we have already applied.
  final int recvSeq;

  /// Last known address on the local network.
  final String? host;
  final int? port;

  Peer copyWith({
    int? sentSeq,
    int? recvSeq,
    String? host,
    int? port,
    String? name,
  }) => Peer(
    id: id,
    name: name ?? this.name,
    platform: platform,
    token: token,
    sentSeq: sentSeq ?? this.sentSeq,
    recvSeq: recvSeq ?? this.recvSeq,
    host: host ?? this.host,
    port: port ?? this.port,
  );
}

/// Local library: likes, playlists and listening history, in SQLite.
///
/// Built to be synced between devices later: rows carry `updated_at`
/// (ms since epoch) and are soft-deleted (`deleted = 1`) instead of
/// removed, so a sync can tell "deleted on the phone" from "never existed".
class LibraryStore {
  LibraryStore._(this._db);

  final Database _db;
  final _changes = StreamController<void>.broadcast();
  static const _uuid = Uuid();

  /// Fires after every write; the UI re-reads what it shows.
  Stream<void> get changes => _changes.stream;

  static Future<LibraryStore> open() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return LibraryStore._(
      sqlite3.open('${dir.path}${Platform.pathSeparator}library.db'),
    ).._migrate();
  }

  /// A store in the given file (tools and tests).
  factory LibraryStore.at(String path) =>
      LibraryStore._(sqlite3.open(path)).._migrate();

  /// In-memory store for tests.
  factory LibraryStore.memory() =>
      LibraryStore._(sqlite3.openInMemory()).._migrate();

  void _migrate() {
    _db.execute('PRAGMA journal_mode = WAL;');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS tracks (
        key TEXT PRIMARY KEY,
        json TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS likes (
        track_key TEXT PRIMARY KEY,
        liked_at INTEGER NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS playlists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS playlist_items (
        playlist_id TEXT NOT NULL,
        track_key TEXT NOT NULL,
        position REAL NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (playlist_id, track_key)
      );
      CREATE TABLE IF NOT EXISTS history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        track_key TEXT NOT NULL,
        played_at INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS history_played ON history (played_at DESC);
      CREATE TABLE IF NOT EXISTS downloads (
        track_key TEXT PRIMARY KEY,
        path TEXT NOT NULL,
        size INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS local_files (
        path TEXT PRIMARY KEY,
        folder TEXT NOT NULL,
        json TEXT NOT NULL,
        modified INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS folders (
        path TEXT PRIMARY KEY,
        bookmark TEXT
      );
      CREATE TABLE IF NOT EXISTS saved (
        key TEXT PRIMARY KEY,
        json TEXT NOT NULL,
        saved_at INTEGER NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS kv (
        ns TEXT NOT NULL,
        key TEXT NOT NULL,
        value TEXT NOT NULL,
        at INTEGER NOT NULL,
        PRIMARY KEY (ns, key)
      );
      CREATE TABLE IF NOT EXISTS meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS peers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        platform TEXT NOT NULL DEFAULT '',
        token TEXT NOT NULL,
        sent_seq INTEGER NOT NULL DEFAULT 0,
        recv_seq INTEGER NOT NULL DEFAULT 0,
        host TEXT,
        port INTEGER
      );
    ''');
    // v1: every synced row gets `seq`, a local change counter. Sync sends
    // "everything with seq > what the peer already has". (updated_at alone
    // can't do this: rows arriving from a third device keep old timestamps.)
    for (final table in [
      'tracks',
      'likes',
      'playlists',
      'playlist_items',
      'history',
      'saved',
    ]) {
      final cols = _db
          .select('PRAGMA table_info($table)')
          .map((r) => r['name']);
      if (!cols.contains('seq')) {
        _db.execute(
          'ALTER TABLE $table ADD COLUMN seq INTEGER NOT NULL DEFAULT 0',
        );
      }
      _db.execute('CREATE INDEX IF NOT EXISTS ${table}_seq ON $table (seq)');
    }
    _db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS history_unique ON history (track_key, played_at)',
    );
    _seqCounter = [
      for (final table in [
        'tracks',
        'likes',
        'playlists',
        'playlist_items',
        'history',
        'saved',
      ])
        (_db.select('SELECT MAX(seq) AS m FROM $table').first['m'] as int?) ??
            0,
    ].reduce((a, b) => a > b ? a : b);
    // Rows from before change numbers existed have seq 0, and "changed
    // after N" never included them: likes from the first versions didn't
    // reach other devices. Number them now (once; the order is kept).
    for (final table in [
      'tracks',
      'likes',
      'playlists',
      'playlist_items',
      'history',
      'saved',
    ]) {
      final old = _db
          .select('SELECT rowid AS r FROM $table WHERE seq = 0 ORDER BY rowid')
          .map((r) => r['r'] as int)
          .toList();
      if (old.isEmpty) continue;
      _db.execute('BEGIN');
      for (final r in old) {
        _db.execute('UPDATE $table SET seq = ? WHERE rowid = ?', [_nextSeq, r]);
      }
      _db.execute('COMMIT');
    }
    _migrateBlobs();
  }

  /// Big maps once kept as one JSON value in meta (rewritten whole on
  /// every change) move to kv, one row each.
  void _migrateBlobs() {
    for (final (meta, ns) in [
      ('matches2', 'match'),
      ('loudness', 'loud'),
      ('beats', 'beat'),
    ]) {
      final raw = getMeta(meta);
      if (raw == null) continue;
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        _db.execute('BEGIN');
        var at = 0;
        for (final e in m.entries) {
          _db.execute(
            'INSERT OR REPLACE INTO kv (ns, key, value, at) VALUES (?, ?, ?, ?)',
            [ns, e.key, jsonEncode(e.value), at++],
          );
        }
        // Only once it's all in kv: a failure (a full disk) keeps the
        // old copy for the next launch instead of losing it.
        _db.execute('DELETE FROM meta WHERE key = ?', [meta]);
        _db.execute('COMMIT');
      } catch (_) {
        try {
          _db.execute('ROLLBACK');
        } catch (_) {}
      }
    }
  }

  // --- Small keyed stores (matches, loudness, beats…), one row per key ---

  /// The JSON value under [key] in [space], or null.
  Object? kvGet(Kv space, String key) {
    final r = _db.select('SELECT value FROM kv WHERE ns = ? AND key = ?', [
      space.ns,
      key,
    ]);
    if (r.isEmpty) return null;
    try {
      return jsonDecode(r.first['value'] as String);
    } catch (_) {
      return null;
    }
  }

  final _kvPuts = <String, int>{};

  /// Stores [value] (JSON-able) under [key]; keeps the newest keys of
  /// [space] ([Kv.keep], or [keep] for tests), checked now and then, not
  /// on every write.
  void kvPut(Kv space, String key, Object? value, {int? keep}) {
    final ns = space.ns;
    keep ??= space.keep;
    _db.execute(
      'INSERT OR REPLACE INTO kv (ns, key, value, at) VALUES (?, ?, ?, ?)',
      [ns, key, jsonEncode(value), _now],
    );
    if (keep > 0 && (_kvPuts[ns] = (_kvPuts[ns] ?? 0) + 1) % 100 == 0) {
      _db.execute(
        'DELETE FROM kv WHERE ns = ? AND key NOT IN '
        '(SELECT key FROM kv WHERE ns = ? ORDER BY at DESC LIMIT ?)',
        [ns, ns, keep],
      );
    }
  }

  void kvRemove(Kv space, String key) =>
      _db.execute('DELETE FROM kv WHERE ns = ? AND key = ?', [space.ns, key]);

  @visibleForTesting
  void debugMigrateBlobs() => _migrateBlobs();

  /// Raw SQL for tests.
  @visibleForTesting
  void debugExecute(String sql) => _db.execute(sql);

  int _seqCounter = 0;
  int get _nextSeq => ++_seqCounter;

  /// Highest local change number; peers use it as a sync cursor.
  int get currentSeq => _seqCounter;

  int _lastNow = 0;

  /// Wall-clock ms, but strictly increasing: two writes in the same
  /// millisecond still have an order (matters for sorting and for sync).
  int get _now {
    final now = DateTime.now().millisecondsSinceEpoch;
    _lastNow = now > _lastNow ? now : _lastNow + 1;
    return _lastNow;
  }

  void _saveTrack(Track t) {
    // A stale copy (an old queue, another device on an old version) must
    // not put an artist link back over the name it was fixed to.
    if (t.artist.startsWith('spotify:artist:')) {
      final r = _db.select(
        "SELECT json_extract(json, '\$.artist') AS a FROM tracks WHERE key = ?",
        [t.key],
      );
      final fixed = r.isEmpty ? null : r.first['a'] as String?;
      if (fixed != null && !fixed.startsWith('spotify:artist:')) {
        t = Track.fromJson({...t.toJson(), 'artist': fixed});
      }
    }
    _db.execute(
      'INSERT INTO tracks (key, json, updated_at, seq) VALUES (?, ?, ?, ?) '
      'ON CONFLICT(key) DO UPDATE SET json = excluded.json, '
      'updated_at = excluded.updated_at, seq = excluded.seq',
      [t.key, jsonEncode(t.toJson()), _now, _nextSeq],
    );
  }

  /// The length the player found for a song the source didn't time:
  /// written into the saved copy once, so lists show it from then on.
  void fillDuration(Track t, Duration d) {
    if (d <= Duration.zero || d > const Duration(hours: 6)) return;
    final r = _db.select(
      "SELECT json FROM tracks WHERE key = ? "
      "AND json_extract(json, '\$.durationMs') IS NULL",
      [t.key],
    );
    if (r.isEmpty) return;
    final j = jsonDecode(r.first['json'] as String) as Map<String, dynamic>;
    _saveTrack(Track.fromJson({...j, 'durationMs': d.inMilliseconds}));
    _changed();
  }

  List<Track> _tracks(String sql, [List<Object?> args = const []]) => [
    for (final row in _db.select(sql, args))
      Track.fromJson(jsonDecode(row['json'] as String) as Map<String, dynamic>),
  ];

  void _changed([LibChange kind = LibChange.edit]) {
    _changes.add(null);
    _kinds.add(kind);
  }

  final _kinds = StreamController<LibChange>.broadcast();

  /// What changed, for listeners that care about some writes only (the
  /// relay doesn't re-send the library for a download, a play counts
  /// for later, a cover…).
  Stream<LibChange> get changeKinds => _kinds.stream;

  /// Gives a stored track a cover if it has none (imported Spotify tracks
  /// get one from their YouTube match).
  /// Imported tracks whose cover URL starts with [prefix] (repairs).
  /// Imported songs only, or with [videos] songs found on YouTube too.
  List<Track> tracksWithArtworkPrefix(String prefix, {bool videos = false}) => [
    for (final r in _db.select(
      "SELECT json FROM tracks WHERE (key LIKE 'match:%'"
      "${videos ? " OR key LIKE 'youtube:%'" : ''}) AND "
      "json_extract(json, '\$.artworkUrl') LIKE ?",
      ['$prefix%'],
    ))
      Track.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>),
  ];

  /// Imported songs with no cover at all (Spotify export files carry only
  /// names): until played they'd show a blank square.
  List<Track> tracksWithoutArtwork() => [
    for (final r in _db.select(
      "SELECT json FROM tracks WHERE key LIKE 'match:%' AND "
      "json_extract(json, '\$.artworkUrl') IS NULL",
    ))
      Track.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>),
  ];

  /// Tracks whose artist starts with [prefix] (repairs).
  List<Track> tracksWithArtistPrefix(String prefix) => [
    for (final r in _db.select(
      "SELECT json FROM tracks WHERE json_extract(json, '\$.artist') LIKE ?",
      ['$prefix%'],
    ))
      Track.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>),
  ];

  /// Corrects a track's artist (synced to the other devices).
  void setArtist(Track t, String artist) {
    final rows = _db.select('SELECT json FROM tracks WHERE key = ?', [t.key]);
    if (rows.isEmpty) return;
    final json =
        jsonDecode(rows.first['json'] as String) as Map<String, dynamic>;
    if (json['artist'] == artist) return;
    json['artist'] = artist;
    _db.execute(
      'UPDATE tracks SET json = ?, updated_at = ?, seq = ? WHERE key = ?',
      [jsonEncode(json), _now, _nextSeq, t.key],
    );
    _changed();
  }

  void fillArtwork(Track t, String url) {
    final rows = _db.select('SELECT json FROM tracks WHERE key = ?', [t.key]);
    if (rows.isEmpty) return;
    final json =
        jsonDecode(rows.first['json'] as String) as Map<String, dynamic>;
    final had = json['artworkUrl'] as String?;
    // A YouTube thumbnail came from an earlier (maybe wrong) match: a new
    // match replaces it. Covers from Spotify/Yandex stay.
    if (had != null &&
        (!had.startsWith('https://i.ytimg.com/') || had == url)) {
      return;
    }
    json['artworkUrl'] = url;
    _db.execute(
      'UPDATE tracks SET json = ?, updated_at = ?, seq = ? WHERE key = ?',
      [jsonEncode(json), _now, _nextSeq, t.key],
    );
    _changed(LibChange.artwork);
  }

  /// Told when a song is liked or unliked here (My wave steers by it).
  void Function(Track t, bool liked)? onLikeChanged;

  // --- Sync -------------------------------------------------------------------

  String _meta(String key, String Function() init) {
    final r = _db.select('SELECT value FROM meta WHERE key = ?', [key]);
    if (r.isNotEmpty) return r.first['value'] as String;
    final v = init();
    _db.execute('INSERT INTO meta (key, value) VALUES (?, ?)', [key, v]);
    return v;
  }

  /// Device-local key/value settings (not synced).
  String? getMeta(String key) {
    final r = _db.select('SELECT value FROM meta WHERE key = ?', [key]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  // --- Preferences that follow you to your other devices ------------------

  /// Settings keys kept in sync between devices (each a JSON object).
  static const syncedPrefs = ['appearance', 'audio_fx', 'wave_settings'];

  /// Appearance settings that belong to one device, never synced.
  static const devicePrefs = {
    'textScale',
    'notchIsland',
    'desktopWidget',
    'offlineCache',
    // How much this device's graphics can draw.
    'effects',
    'haptics',
    'alwaysOnTop',
    'netProxy',
  };

  /// The look (panels, colours, backgrounds, motion): shared only while
  /// [lookShared] is on, so a phone can stay plain while the Mac has
  /// glass. Accent, font, lyrics and sound stay shared regardless.
  static const lookPrefs = {
    'skin',
    'palette',
    'coverWallpaper',
    'glassRefraction',
    'glassLens',
    'glassFrost',
    'glass',
    'backdrop',
    'backdropSpeed',
    'backdropIntensity',
    'playerStyle',
    'wavyProgress',
    'reduceMotion',
  };

  /// This device takes the look of the others (and gives them its own).
  bool get lookShared => getMeta('look_shared') != '0';
  set lookShared(bool v) => setMeta('look_shared', v ? '1' : '0');

  /// Appearance keys that stay on this device.
  Set<String> get _ownKeys => {...devicePrefs, if (!lookShared) ...lookPrefs};

  final _prefsChanges = StreamController<void>.broadcast();

  /// The user changed a synced setting here (the relay sends it on).
  Stream<void> get prefsChanges => _prefsChanges.stream;

  /// Settings received from another device were applied here.
  final prefsApplied = StreamController<void>.broadcast();

  /// When the synced settings were last changed (ms since epoch; 0 =
  /// never on this device, so another device's win).
  int get prefsAt => int.tryParse(getMeta('prefs_at') ?? '') ?? 0;

  /// This device shares its settings with the user's other devices (and
  /// takes theirs). Off: it keeps its own, whatever the others change.
  bool get prefsShared => getMeta('prefs_shared') != '0';

  /// Turning it back on changes nothing by itself: the next change made
  /// on any sharing device reaches all of them.
  set prefsShared(bool v) => setMeta('prefs_shared', v ? '1' : '0');

  /// Call after the user changed a synced setting.
  void touchPrefs() {
    setMeta('prefs_at', '${DateTime.now().millisecondsSinceEpoch}');
    _prefsChanges.add(null);
  }

  /// The synced settings, as sent to other devices.
  Map<String, dynamic> exportPrefs() {
    final out = <String, dynamic>{'at': prefsAt};
    for (final k in syncedPrefs) {
      final raw = getMeta(k);
      if (raw == null) continue;
      try {
        final j = Map<String, dynamic>.of(
          (jsonDecode(raw) as Map).cast<String, dynamic>(),
        );
        if (k == 'appearance') {
          final own = _ownKeys;
          j.removeWhere((key, _) => own.contains(key));
        }
        out[k] = j;
      } catch (e) {
        debugPrint('prefs: unreadable: $e');
      }
    }
    return out;
  }

  /// Takes [prefs] from another device if they're newer than ours.
  /// This device's own appearance keys (scale, notch…) stay as they are.
  bool importPrefs(Map<String, dynamic> prefs) {
    final at = prefs['at'] as int? ?? 0;
    if (at <= prefsAt) return false;
    for (final k in syncedPrefs) {
      final v = prefs[k];
      if (v is! Map) continue;
      final merged = Map<String, dynamic>.of(v.cast<String, dynamic>());
      if (k == 'appearance') {
        try {
          final mine = jsonDecode(getMeta(k) ?? '{}') as Map;
          for (final d in _ownKeys) {
            if (mine.containsKey(d)) {
              merged[d] = mine[d];
            } else {
              merged.remove(d);
            }
          }
        } catch (e) {
          debugPrint('prefs: unreadable: $e');
        }
      }
      setMeta(k, jsonEncode(merged));
    }
    setMeta('prefs_at', '$at');
    prefsApplied.add(null);
    return true;
  }

  void setMeta(String key, String value) => _db.execute(
    'INSERT INTO meta (key, value) VALUES (?, ?) '
    'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
    [key, value],
  );

  /// Stable id of this install, shared with paired devices.
  late final String deviceId = _meta('device_id', () => _uuid.v4());

  static const _syncTables = {
    'tracks': ['key', 'json', 'updated_at'],
    'likes': ['track_key', 'liked_at', 'deleted', 'updated_at'],
    'playlists': ['id', 'name', 'created_at', 'deleted', 'updated_at'],
    'saved': ['key', 'json', 'saved_at', 'deleted', 'updated_at'],
    'playlist_items': [
      'playlist_id',
      'track_key',
      'position',
      'deleted',
      'updated_at',
    ],
  };
  static const _keys = {
    'tracks': ['key'],
    'likes': ['track_key'],
    'playlists': ['id'],
    'saved': ['key'],
    'playlist_items': ['playlist_id', 'track_key'],
  };

  /// Everything changed locally after [sinceSeq], as JSON-able maps.
  Map<String, Object> exportChanges(int sinceSeq) => {
    for (final e in _syncTables.entries)
      e.key: [
        for (final r in _db.select(
          'SELECT ${e.value.join(', ')} FROM ${e.key} WHERE seq > ? ORDER BY seq',
          // Everything when starting from scratch, whatever its number.
          [sinceSeq <= 0 ? -1 : sinceSeq],
        ))
          {for (final c in e.value) c: r[c]},
      ],
    'history': [
      for (final r in _db.select(
        'SELECT track_key, played_at FROM history WHERE seq > ? ORDER BY seq',
        [sinceSeq <= 0 ? -1 : sinceSeq],
      ))
        {'track_key': r['track_key'], 'played_at': r['played_at']},
    ],
    'seq': _seqCounter,
  };

  /// Merges a peer's changes: per row, the newest `updated_at` wins;
  /// history is a set of plays, so it just unions. Returns rows applied.
  int applyChanges(Map<String, dynamic> changes) {
    var applied = 0;
    _db.execute('BEGIN');
    try {
      for (final e in _syncTables.entries) {
        final cols = e.value;
        final keys = _keys[e.key]!;
        final where = keys.map((k) => '$k = ?').join(' AND ');
        for (final row in (changes[e.key] as List? ?? const []).cast<Map>()) {
          final existing = _db.select(
            'SELECT updated_at FROM ${e.key} WHERE $where',
            [for (final k in keys) row[k]],
          );
          final incoming = row['updated_at'] as int;
          if (existing.isNotEmpty &&
              (existing.first['updated_at'] as int) >= incoming) {
            continue;
          }
          _db.execute(
            'INSERT OR REPLACE INTO ${e.key} (${cols.join(', ')}, seq) '
            'VALUES (${List.filled(cols.length + 1, '?').join(', ')})',
            [for (final c in cols) row[c], _nextSeq],
          );
          // Keep our clock ahead of anything we've seen, so a later local
          // edit always beats the remote one.
          if (incoming > _lastNow) _lastNow = incoming;
          applied++;
        }
      }
      for (final row in (changes['history'] as List? ?? const []).cast<Map>()) {
        _db.execute(
          'INSERT OR IGNORE INTO history (track_key, played_at, seq) VALUES (?, ?, ?)',
          [row['track_key'], row['played_at'], _nextSeq],
        );
        applied += _db.updatedRows;
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    if (applied > 0) _changed(LibChange.synced);
    return applied;
  }

  // Paired devices.

  List<Peer> peers() => [
    for (final r in _db.select('SELECT * FROM peers ORDER BY name'))
      Peer(
        id: r['id'] as String,
        name: r['name'] as String,
        platform: r['platform'] as String,
        token: r['token'] as String,
        sentSeq: r['sent_seq'] as int,
        recvSeq: r['recv_seq'] as int,
        host: r['host'] as String?,
        port: r['port'] as int?,
      ),
  ];

  Peer? peer(String id) => peers().where((p) => p.id == id).firstOrNull;

  void savePeer(Peer p) {
    _db.execute(
      'INSERT INTO peers (id, name, platform, token, sent_seq, recv_seq, host, port) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET name = excluded.name, '
      'platform = excluded.platform, token = excluded.token, sent_seq = excluded.sent_seq, '
      'recv_seq = excluded.recv_seq, host = excluded.host, port = excluded.port',
      [p.id, p.name, p.platform, p.token, p.sentSeq, p.recvSeq, p.host, p.port],
    );
    _changed(LibChange.peers);
  }

  void removePeer(String id) {
    _db.execute('DELETE FROM peers WHERE id = ?', [id]);
    _changed(LibChange.peers);
  }

  void dispose() {
    _changes.close();
    _db.close();
  }
}

/// The small keyed stores ([LibraryStore.kvGet]): each one row per key,
/// trimmed to its newest [keep] keys. One list, so no module invents a
/// name another already uses, and limits live in one place.
enum Kv {
  /// The YouTube version found for an imported song.
  match('match', keep: 2000),

  /// How loud a song is (dB), for evening out the volume.
  loud('loud', keep: 3000),

  /// Beat grids of songs' starts and ends, for DJ mixes.
  beat('beat', keep: 4000),

  /// What Deezer knows about an artist (picture, id), a week at most.
  artistDeezer('artist_dz', keep: 500),

  /// When My wave last played a song, so it doesn't come back too soon.
  waveSeen('wave_seen', keep: 4000);

  const Kv(this.ns, {required this.keep});

  /// The name in the database (rows are already stored under it).
  final String ns;
  final int keep;
}

/// Kinds of library writes (see [LibraryStore.changeKinds]).
enum LibChange {
  /// Likes, playlists, saved albums, track data: others want it soon.
  edit,

  /// A play recorded or history cleaned: others can wait.
  history,

  /// A cover found for a track: others can wait.
  artwork,

  /// Rows merged from another device: nothing to send back.
  synced,

  /// This device only: downloads, music folders, paired devices.
  downloads,
  local,
  peers,
}
