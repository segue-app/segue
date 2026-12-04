part of 'library_store.dart';

/// Songs on this device: downloads and music folders (not synced).
extension LibraryFiles on LibraryStore {
  String? downloadedPath(Track t) {
    final r = _db.select('SELECT path FROM downloads WHERE track_key = ?', [
      t.key,
    ]);
    return r.isEmpty ? null : r.first['path'] as String;
  }

  Set<String> downloadedKeys() => {
    for (final r in _db.select('SELECT track_key FROM downloads'))
      r['track_key'] as String,
  };

  void saveDownload(Track t, String path, int size) {
    _saveTrack(t);
    _db.execute(
      'INSERT OR REPLACE INTO downloads (track_key, path, size, created_at) VALUES (?, ?, ?, ?)',
      [t.key, path, size, _now],
    );
    _changed(LibChange.downloads);
  }

  void removeDownload(Track t) {
    _db.execute('DELETE FROM downloads WHERE track_key = ?', [t.key]);
    _changed(LibChange.downloads);
  }

  List<Track> downloadedTracks() => _tracks(
    'SELECT t.json FROM downloads d JOIN tracks t ON t.key = d.track_key '
    'ORDER BY d.created_at DESC',
  );

  int downloadsSize() =>
      (_db
              .select('SELECT COALESCE(SUM(size), 0) AS s FROM downloads')
              .first['s']
          as int?) ??
      0;

  // --- Local music folders ----------------------------------------------------

  List<({String path, String? bookmark})> folders() => [
    for (final r in _db.select(
      'SELECT path, bookmark FROM folders ORDER BY path',
    ))
      (path: r['path'] as String, bookmark: r['bookmark'] as String?),
  ];

  void addFolder(String path, {String? bookmark}) {
    _db.execute(
      'INSERT OR REPLACE INTO folders (path, bookmark) VALUES (?, ?)',
      [path, bookmark],
    );
    _changed(LibChange.local);
  }

  void removeFolder(String path) {
    _db.execute('DELETE FROM folders WHERE path = ?', [path]);
    _db.execute('DELETE FROM local_files WHERE folder = ?', [path]);
    _changed(LibChange.local);
  }

  /// Modification times of indexed files in [folder], to skip unchanged ones.
  Map<String, int> localFileTimes(String folder) => {
    for (final r in _db.select(
      'SELECT path, modified FROM local_files WHERE folder = ?',
      [folder],
    ))
      r['path'] as String: r['modified'] as int,
  };

  /// Replaces the index of [folder] with [files] (path → track, mtime).
  void replaceLocalFiles(String folder, Map<String, (Track, int)> files) {
    _db.execute('BEGIN');
    try {
      _db.execute('DELETE FROM local_files WHERE folder = ?', [folder]);
      for (final e in files.entries) {
        _db.execute(
          'INSERT OR REPLACE INTO local_files (path, folder, json, modified) VALUES (?, ?, ?, ?)',
          [e.key, folder, jsonEncode(e.value.$1.toJson()), e.value.$2],
        );
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    _changed(LibChange.local);
  }

  /// Saves a cover found online for one of the user's files.
  void setLocalArtwork(String path, String url) {
    final rows = _db.select('SELECT json FROM local_files WHERE path = ?', [
      path,
    ]);
    if (rows.isEmpty) return;
    final json =
        jsonDecode(rows.first['json'] as String) as Map<String, dynamic>;
    if (json['artworkUrl'] != null) return;
    json['artworkUrl'] = url;
    _db.execute('UPDATE local_files SET json = ? WHERE path = ?', [
      jsonEncode(json),
      path,
    ]);
    _changed(LibChange.local);
  }

  List<Track> localTracks() =>
      [
        for (final r in _db.select(
          'SELECT json FROM local_files ORDER BY json',
        ))
          Track.fromJson(
            jsonDecode(r['json'] as String) as Map<String, dynamic>,
          ),
      ]..sort(
        (a, b) => '${a.artist} ${a.title}'.toLowerCase().compareTo(
          '${b.artist} ${b.title}'.toLowerCase(),
        ),
      );

  Track? localTrack(String path) {
    final r = _db.select('SELECT json FROM local_files WHERE path = ?', [path]);
    return r.isEmpty
        ? null
        : Track.fromJson(
            jsonDecode(r.first['json'] as String) as Map<String, dynamic>,
          );
  }
}
