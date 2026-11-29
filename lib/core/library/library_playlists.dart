part of 'library_store.dart';

/// Your playlists and their songs, synced.
extension LibraryPlaylists on LibraryStore {
  String createPlaylist(String name) {
    final id = LibraryStore._uuid.v4();
    _db.execute(
      'INSERT INTO playlists (id, name, created_at, updated_at, seq) VALUES (?, ?, ?, ?, ?)',
      [
        id,
        name.trim().isEmpty ? 'Новый плейлист'.tr : name.trim(),
        _now,
        _now,
        _nextSeq,
      ],
    );
    _changed();
    return id;
  }

  /// Makes playlist [id] exactly [tracks], in that order (a shared
  /// playlist taking a friend's version).
  void replacePlaylistItems(String id, List<Track> tracks) {
    _db.execute(
      'UPDATE playlist_items SET deleted = 1, updated_at = ?, seq = ? '
      'WHERE playlist_id = ? AND deleted = 0',
      [_now, _nextSeq, id],
    );
    addToPlaylist(id, tracks);
  }

  void renamePlaylist(String id, String name) {
    _db.execute(
      'UPDATE playlists SET name = ?, updated_at = ?, seq = ? WHERE id = ?',
      [name.trim(), _now, _nextSeq, id],
    );
    _changed();
  }

  void deletePlaylist(String id) {
    _db.execute(
      'UPDATE playlists SET deleted = 1, updated_at = ?, seq = ? WHERE id = ?',
      [_now, _nextSeq, id],
    );
    _changed();
  }

  List<Playlist> playlists() => [
    for (final r in _db.select('''
      SELECT p.id, p.name,
        (SELECT COUNT(*) FROM playlist_items i WHERE i.playlist_id = p.id AND i.deleted = 0) AS count,
        (SELECT t.json FROM playlist_items i JOIN tracks t ON t.key = i.track_key
           WHERE i.playlist_id = p.id AND i.deleted = 0 ORDER BY i.position LIMIT 1) AS first
      FROM playlists p WHERE p.deleted = 0 ORDER BY p.created_at DESC
    '''))
      Playlist(
        id: r['id'] as String,
        name: r['name'] as String,
        count: r['count'] as int,
        coverUrl: r['first'] == null
            ? null
            : (jsonDecode(r['first'] as String)
                      as Map<String, dynamic>)['artworkUrl']
                  as String?,
      ),
  ];

  Playlist? playlist(String id) {
    for (final p in playlists()) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Adds tracks to the end; returns how many were new to the playlist.
  int addToPlaylist(String playlistId, List<Track> tracks) {
    final maxPos =
        _db.select(
              'SELECT MAX(position) AS m FROM playlist_items WHERE playlist_id = ?',
              [playlistId],
            ).first['m']
            as num? ??
        0;
    var pos = maxPos.toDouble();
    var added = 0;
    for (final t in tracks) {
      _saveTrack(t);
      final existed = _db.select(
        'SELECT deleted FROM playlist_items WHERE playlist_id = ? AND track_key = ?',
        [playlistId, t.key],
      );
      if (existed.isNotEmpty && existed.first['deleted'] == 0) continue;
      pos += 1;
      added++;
      _db.execute(
        'INSERT INTO playlist_items (playlist_id, track_key, position, deleted, updated_at, seq) '
        'VALUES (?, ?, ?, 0, ?, ?) ON CONFLICT(playlist_id, track_key) DO UPDATE SET '
        'deleted = 0, position = excluded.position, updated_at = excluded.updated_at, '
        'seq = excluded.seq',
        [playlistId, t.key, pos, _now, _nextSeq],
      );
    }
    _db.execute('UPDATE playlists SET updated_at = ?, seq = ? WHERE id = ?', [
      _now,
      _nextSeq,
      playlistId,
    ]);
    _changed();
    return added;
  }

  /// Moves [ordered]\[from] to index [to] (after removal) in a playlist
  /// shown as [ordered]. Only the moved item changes: it gets a position
  /// between its new neighbours (synced like any edit).
  void movePlaylistItem(
    String playlistId,
    List<Track> ordered,
    int from,
    int to,
  ) {
    if (from == to || from < 0 || from >= ordered.length) return;
    final list = List.of(ordered);
    final moved = list.removeAt(from);
    to = to.clamp(0, list.length);
    list.insert(to, moved);
    double posOf(Track t) =>
        (_db.select(
                  'SELECT position FROM playlist_items '
                  'WHERE playlist_id = ? AND track_key = ?',
                  [playlistId, t.key],
                ).firstOrNull?['position']
                as num?)
            ?.toDouble() ??
        0;
    final before = to > 0 ? posOf(list[to - 1]) : null;
    final after = to < list.length - 1 ? posOf(list[to + 1]) : null;
    final pos = before != null && after != null
        ? (before + after) / 2
        : before != null
        ? before + 1
        : (after ?? 1) - 1;
    _db.execute(
      'UPDATE playlist_items SET position = ?, updated_at = ?, seq = ? '
      'WHERE playlist_id = ? AND track_key = ?',
      [pos, _now, _nextSeq, playlistId, moved.key],
    );
    _changed();
  }

  void removeFromPlaylist(String playlistId, Track t) {
    _db.execute(
      'UPDATE playlist_items SET deleted = 1, updated_at = ?, seq = ? '
      'WHERE playlist_id = ? AND track_key = ?',
      [_now, _nextSeq, playlistId, t.key],
    );
    _changed();
  }

  List<Track> playlistTracks(String playlistId) => _tracks(
    'SELECT t.json FROM playlist_items i JOIN tracks t ON t.key = i.track_key '
    'WHERE i.playlist_id = ? AND i.deleted = 0 ORDER BY i.position',
    [playlistId],
  );
}
