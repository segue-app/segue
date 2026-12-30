part of 'library_store.dart';

/// What you listened to over a stretch of time: the stats page and the
/// year in review. Counted from the play history every device keeps (and
/// syncs), so a phone and a computer add up.
class ListeningStats {
  const ListeningStats({
    required this.plays,
    required this.tracks,
    required this.artists,
    required this.minutes,
    required this.newLikes,
    required this.topTracks,
    required this.topArtists,
    required this.byHour,
    required this.byWeekday,
  });

  /// Songs started (a skipped one counts too).
  final int plays;

  /// Different songs and artists among them.
  final int tracks;
  final int artists;

  /// The songs' lengths added up, play by play: about how long it was,
  /// not to the minute (a skipped song counts whole; one with no known
  /// length counts nothing).
  final int minutes;

  /// Songs liked in that time.
  final int newLikes;

  final List<({Track track, int plays})> topTracks;

  /// [cover]: their most played song, whose cover stands for them.
  final List<({String artist, int plays, Track cover})> topArtists;

  /// Plays by hour of the day (0–23) and day of the week (Monday first).
  final List<int> byHour;
  final List<int> byWeekday;

  bool get isEmpty => plays == 0;
}

/// The first of "A, B", "A & B", "A feat. B", "A x B": who the song is
/// counted for.
String mainArtist(String artist) => artist
    .split(
      RegExp(
        r'\s*(?:,|&|\+|;|\s(?:feat\.?|ft\.?|x|и|и\.|with)\s)\s*',
        caseSensitive: false,
      ),
    )
    .first
    .trim();

extension LibraryStats on LibraryStore {
  /// How many plays fall in [from]..[to]: one indexed count, for places
  /// that only need to know whether there's enough to show.
  int playCount(DateTime from, DateTime to) =>
      _db.select(
            'SELECT COUNT(*) AS n FROM history '
            'WHERE played_at >= ? AND played_at < ?',
            [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
          ).first['n']
          as int;

  ListeningStats stats(DateTime from, DateTime to, {int top = 10}) {
    final a = from.millisecondsSinceEpoch, b = to.millisecondsSinceEpoch;
    // Counted by SQLite, one row per song (not per play): each song's
    // JSON is read and decoded once however often it was played.
    final rows = _db.select(
      'SELECT h.track_key AS k, COUNT(*) AS n, t.json AS json '
      'FROM history h JOIN tracks t ON t.key = h.track_key '
      'WHERE h.played_at >= ? AND h.played_at < ? '
      'GROUP BY h.track_key',
      [a, b],
    );
    final tracks = <String, Track>{};
    final perTrack = <String, int>{};
    final perArtist = <String, int>{};
    final artistName = <String, String>{};
    final artistTop = <String, String>{}; // artist → its most played key
    var plays = 0;
    var ms = 0;
    for (final r in rows) {
      final k = r['k'] as String;
      final n = r['n'] as int;
      final t = Track.fromJson(
        jsonDecode(r['json'] as String) as Map<String, dynamic>,
      );
      tracks[k] = t;
      perTrack[k] = n;
      plays += n;
      ms += (t.duration?.inMilliseconds ?? 0) * n;
      final name = mainArtist(t.artist);
      if (name.isEmpty) continue;
      final ak = name.toLowerCase();
      artistName[ak] ??= name;
      perArtist[ak] = (perArtist[ak] ?? 0) + n;
      final best = artistTop[ak];
      if (best == null || n > perTrack[best]!) artistTop[ak] = k;
    }
    // When: only the times, a plain list of numbers.
    final byHour = List.filled(24, 0);
    final byWeekday = List.filled(7, 0);
    for (final r in _db.select(
      'SELECT played_at FROM history WHERE played_at >= ? AND played_at < ?',
      [a, b],
    )) {
      final at = DateTime.fromMillisecondsSinceEpoch(r.columnAt(0) as int);
      byHour[at.hour]++;
      byWeekday[at.weekday - 1]++;
    }
    int byCount(MapEntry<String, int> x, MapEntry<String, int> y) =>
        y.value.compareTo(x.value);
    final likes = _db.select(
      'SELECT COUNT(*) AS n FROM likes '
      'WHERE deleted = 0 AND liked_at >= ? AND liked_at < ?',
      [a, b],
    );
    return ListeningStats(
      plays: plays,
      tracks: perTrack.length,
      artists: perArtist.length,
      minutes: ms ~/ 60000,
      newLikes: likes.first['n'] as int,
      topTracks: [
        for (final e in (perTrack.entries.toList()..sort(byCount)).take(top))
          (track: tracks[e.key]!, plays: e.value),
      ],
      topArtists: [
        for (final e in (perArtist.entries.toList()..sort(byCount)).take(top))
          (
            artist: artistName[e.key]!,
            plays: e.value,
            cover: tracks[artistTop[e.key]]!,
          ),
      ],
      byHour: byHour,
      byWeekday: byWeekday,
    );
  }
}
