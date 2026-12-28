import 'package:segue_core/track.dart';

/// A place music can be searched and streamed from.
///
/// Everything runs on the user's device: Segue never hosts or proxies audio
/// through a server of its own.
abstract class MusicSource {
  SourceKind get kind;

  /// Human-readable name shown in the UI.
  String get label;

  Future<List<Track>> search(String query, {int limit = 20});

  /// Resolves a playable stream for [track]. URLs expire, so resolve right
  /// before playback instead of storing them.
  Future<StreamInfo> resolveStream(Track track);
}

/// Where and how to fetch a track's audio.
class StreamInfo {
  const StreamInfo(
    this.url, {
    this.contentLength,
    this.mimeType,
    this.chunked = false,
    this.hls = false,
    this.duration,
    this.loudnessDb,
  });

  final Uri url;
  final int? contentLength;
  final String? mimeType;

  /// The server only answers small byte ranges (YouTube), so the player must
  /// fetch the file piece by piece instead of in one request.
  final bool chunked;

  /// [url] is an HLS playlist (.m3u8) even if the path does not say so.
  final bool hls;

  /// Exact duration when the source knows it; some containers make the
  /// platform player misjudge it.
  final Duration? duration;

  /// How much louder than YouTube's reference level the track is (dB),
  /// when the source says: used to even out volume between tracks.
  final double? loudnessDb;
}

/// A source that can also hand out one complete audio file (for offline),
/// not just a stream.
abstract interface class FileSource {
  Future<StreamInfo> resolveFile(Track track);
}

/// Why a song couldn't be played, to say so in plain words.
enum Why {
  /// YouTube didn't answer from this network (blocked, throttled, offline).
  unreachable,

  /// Not available in this country.
  region,

  /// Removed, private, or age-locked.
  removed,

  /// No version of it was found at all.
  notFound,

  /// Something else went wrong (links that stop part way, odd answers).
  failed,
}

/// A song no source could play, and why.
class Unplayable implements Exception {
  const Unplayable(this.why, [this.detail = '']);

  final Why why;

  /// What the sources said, for the log.
  final String detail;

  /// The reason in what the sources answered: a country lock beats a
  /// removed video beats a network that didn't answer.
  static Why classify(Iterable<String> errors, {bool network = false}) {
    final all = errors.join(' ').toLowerCase();
    // YouTube's own words for a lock; whole phrases, so that "region" in
    // a URL or "page" in a message don't count.
    if (RegExp(
      r'available in your country|not available in your|blocked it in your country|\bgeo-?(blocked|restricted)\b|in your region',
    ).hasMatch(all)) {
      return Why.region;
    }
    // YouTube refusing this network: its bot check, its rate limit.
    if (RegExp(r'not a bot|requestlimit|too many requests|\b429\b')
        .hasMatch(all)) {
      return Why.unreachable;
    }
    if (RegExp(
      r'video (is )?unavailable|this video has been removed|\bvideo (is )?private\b|this video is private|account .*terminated|has been terminated|confirm your age|age-restricted|\bage restricted\b',
    ).hasMatch(all)) {
      return Why.removed;
    }
    if (network) return Why.unreachable;
    return Why.failed;
  }

  @override
  String toString() => 'Unplayable(${why.name}): $detail';
}

/// "Artist - Song (Official Video)" → Song by Artist: uploads by fans and
/// YouTube channels put both in the title.
Track splitDashTitle(Track t) {
  final dash = RegExp(r'\s[-–—]\s').firstMatch(t.title);
  if (dash == null) return t;
  return Track(
    id: t.id,
    source: t.source,
    title: t.title.substring(dash.end).trim(),
    artist: t.title.substring(0, dash.start).trim(),
    duration: t.duration,
  );
}
