import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segue_sources/match_source.dart';
import 'package:segue_core/track.dart';

import 'lyrics_service.dart';
import 'translate.dart';
import '../player/player.dart';
import '../sources/sources.dart';

// Lyrics and their translation, for the UI.

final lyricsServiceProvider = Provider<LyricsService>((ref) => LyricsService());

final lyricsProvider = FutureProvider.family<Lyrics?, Track>((
  ref,
  track,
) async {
  final l = await ref.read(lyricsServiceProvider).fetch(track);
  if (l == null || !l.synced) return l;
  // A music video with a spoken intro: the song (and its lyrics) start
  // later than in the recording the timings were made for.
  final bounds = await ref
      .read(playerProvider)
      .autoBounds
      ?.call(track)
      .timeout(const Duration(seconds: 4))
      .catchError((Object _) => null);
  final intro = bounds?.start;
  if (intro == null || intro < const Duration(seconds: 2)) return l;
  final match = ref.read(sourcesProvider)[SourceKind.match];
  final played = track.source == SourceKind.match && match is MatchSource
      ? match.matched(track)?.duration
      : track.duration;
  final recorded = l.length;
  // Only when what plays really is longer by about that much.
  if (played != null && recorded != null && played - recorded < intro * 0.5) {
    return l;
  }
  return l.withShift(intro);
});

final lyricsTranslatorProvider = Provider((ref) => LyricsTranslator());

/// Translation of a track's lyrics into the device language, one string per
/// lyrics line; null when there is nothing to translate.
final lyricsTranslationProvider = FutureProvider.family<List<String>?, Track>((
  ref,
  track,
) async {
  final lyrics = await ref.watch(lyricsProvider(track).future);
  if (lyrics == null) return null;
  final to = PlatformDispatcher.instance.locale.languageCode;
  try {
    return await ref.read(lyricsTranslatorProvider).translate([
      for (final l in lyrics.lines) l.text,
    ], to);
  } catch (_) {
    return null;
  }
});
