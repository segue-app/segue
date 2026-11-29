part of 'player_handler.dart';

/// Handing playback to another device and back: imported songs' versions travel along.
extension HandlerHandoff on SegueAudioHandler {
  Map<String, dynamic> _matchesAround() {
    final out = <String, dynamic>{};
    final f = matchOf;
    if (f == null || _index < 0) return out;
    for (var i = _index; i < _tracks.length && i <= _index + 5; i++) {
      final t = _tracks[i];
      if (t.source != SourceKind.match) continue;
      final m = f(t);
      if (m != null) out[t.key] = m.toJson();
    }
    return out;
  }

  /// Takes the versions a snapshot from another device came with.
  void adoptMatches(Map<String, dynamic> snap) {
    final adopt = adoptMatch;
    final m = snap['matches'];
    if (adopt == null || m is! Map) return;
    final queue = [
      for (final j in (snap['queue'] as List? ?? const []))
        Track.fromJson((j as Map).cast<String, dynamic>()),
    ];
    for (final t in queue) {
      final v = m[t.key];
      if (v is Map) {
        adopt(t, Track.fromJson(v.cast<String, dynamic>()));
        _resolved.remove(t.key); // a stream for another version, if any
      }
    }
  }
}
