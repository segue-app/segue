part of 'library_store.dart';

/// Likes and saved albums: what you keep, synced to your other devices.
extension LibraryLikes on LibraryStore {
  bool isLiked(Track t) => _db.select(
    'SELECT 1 FROM likes WHERE track_key = ? AND deleted = 0',
    [t.key],
  ).isNotEmpty;

  // --- Saved albums (and later other things), synced like likes ---------

  /// [key] is e.g. "album:302127"; [json] what's needed to show it
  /// without the network (title, artist, cover…).
  bool isSaved(String key) => _db.select(
    'SELECT 1 FROM saved WHERE key = ? AND deleted = 0',
    [key],
  ).isNotEmpty;

  void setSaved(String key, Map<String, dynamic> json, bool saved) {
    _db.execute(
      'INSERT INTO saved (key, json, saved_at, deleted, updated_at, seq) '
      'VALUES (?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(key) DO UPDATE SET deleted = excluded.deleted, '
      'json = excluded.json, updated_at = excluded.updated_at, '
      'seq = excluded.seq, '
      'saved_at = CASE WHEN excluded.deleted = 0 THEN excluded.saved_at ELSE saved_at END',
      [key, jsonEncode(json), _now, saved ? 0 : 1, _now, _nextSeq],
    );
    _changed();
  }

  /// Saved things whose key starts with "[kind]:", newest first.
  List<Map<String, dynamic>> saved(String kind) => [
    for (final r in _db.select(
      'SELECT json FROM saved WHERE key LIKE ? AND deleted = 0 '
      'ORDER BY saved_at DESC',
      ['$kind:%'],
    ))
      (jsonDecode(r['json'] as String) as Map).cast<String, dynamic>(),
  ];

  void setLiked(Track t, bool liked) {
    onLikeChanged?.call(t, liked);
    _saveTrack(t);
    _db.execute(
      'INSERT INTO likes (track_key, liked_at, deleted, updated_at, seq) VALUES (?, ?, ?, ?, ?) '
      'ON CONFLICT(track_key) DO UPDATE SET deleted = excluded.deleted, '
      'updated_at = excluded.updated_at, seq = excluded.seq, '
      'liked_at = CASE WHEN excluded.deleted = 0 THEN excluded.liked_at ELSE liked_at END',
      [t.key, _now, liked ? 0 : 1, _now, _nextSeq],
    );
    _changed();
  }

  /// Likes many tracks at once (an imported library), keeping their order:
  /// [newestFirst] the way services list them. Already liked ones are left
  /// as they are. Returns how many were added.
  /// [onTop]: liked just now (a whole playlist liked at once) rather than
  /// older than everything (an import).
  int likeMany(List<Track> newestFirst, {bool onTop = false}) {
    final have = likedKeys();
    final fresh = [
      for (final t in newestFirst)
        if (!have.contains(t.key)) t,
    ];
    if (fresh.isEmpty) return 0;
    _db.execute('BEGIN');
    try {
      // Older than anything liked so far, newest of them first.
      final oldest = _db
          .select('SELECT MIN(liked_at) AS m FROM likes')
          .first['m'];
      final base = onTop
          ? DateTime.now().millisecondsSinceEpoch
          : (oldest as int? ?? DateTime.now().millisecondsSinceEpoch) - 1;
      for (final (i, t) in fresh.indexed) {
        _saveTrack(t);
        _db.execute(
          'INSERT INTO likes (track_key, liked_at, deleted, updated_at, seq) '
          'VALUES (?, ?, 0, ?, ?) ON CONFLICT(track_key) DO UPDATE SET '
          'deleted = 0, liked_at = excluded.liked_at, '
          'updated_at = excluded.updated_at, seq = excluded.seq',
          [t.key, base - i, _now, _nextSeq],
        );
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    _changed();
    return fresh.length;
  }

  List<Track> likedTracks() => _tracks(
    'SELECT t.json FROM likes l JOIN tracks t ON t.key = l.track_key '
    'WHERE l.deleted = 0 ORDER BY l.liked_at DESC',
  );

  /// Moves [ordered]\[from] to index [to] (after removal) among liked
  /// songs shown as [ordered] (newest first). The song takes a like time
  /// between its new neighbours; when they're too close (songs liked
  /// together in an import), the list is renumbered with room to spare.
  void moveLiked(List<Track> ordered, int from, int to) {
    if (from == to || from < 0 || from >= ordered.length) return;
    final list = List.of(ordered);
    final moved = list.removeAt(from);
    to = to.clamp(0, list.length);
    list.insert(to, moved);
    int at(Track t) =>
        (_db.select('SELECT liked_at FROM likes WHERE track_key = ?', [
              t.key,
            ]).firstOrNull?['liked_at']
            as int?) ??
        0;
    void set(Track t, int likedAt) => _db.execute(
      'UPDATE likes SET liked_at = ?, updated_at = ?, seq = ? '
      'WHERE track_key = ?',
      [likedAt, _now, _nextSeq, t.key],
    );
    final above = to > 0 ? at(list[to - 1]) : null; // newer
    final below = to < list.length - 1 ? at(list[to + 1]) : null; // older
    _db.execute('BEGIN');
    try {
      if (above == null) {
        set(moved, (below ?? 0) + 1000);
      } else if (below == null) {
        set(moved, above - 1000);
      } else if (above - below >= 2) {
        set(moved, below + (above - below) ~/ 2);
      } else {
        final top = at(list.first) + 1000;
        for (var i = 0; i < list.length; i++) {
          set(list[i], top - i * 1000);
        }
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    _changed();
  }

  Set<String> likedKeys() => {
    for (final r in _db.select('SELECT track_key FROM likes WHERE deleted = 0'))
      r['track_key'] as String,
  };
}
