import 'package:flutter/foundation.dart';

import '../app_visibility.dart';

import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audio_session/audio_session.dart';
import 'package:media_kit/media_kit.dart';

import 'package:segue_core/track.dart';
import 'package:segue_sources/music_source.dart';

import 'player_handler.dart';

export 'player_handler.dart';
import 'resume.dart';
import 'trims.dart';
import '../library/library.dart';

/// Set in bootstrap() before runApp, after the handler is created.
final playerProvider = Provider<SegueAudioHandler>(
  (ref) =>
      throw UnimplementedError('playerProvider is overridden in bootstrap()'),
);

/// Creates the audio handler (libmpv via media_kit on every platform).
/// On Android, iOS and macOS it is registered with the OS media controls.
Future<SegueAudioHandler> initPlayer(
  Map<SourceKind, MusicSource> sources,
) async {
  MediaKit.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux) return SegueAudioHandler(sources);
  // Music session: keeps playing in the background on iOS, ducks for calls.
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  } catch (e) {
    debugPrint('audio session: not configured: $e');
  }
  return AudioService.init(
    builder: () => SegueAudioHandler(sources),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'fm.segue.audio',
      androidNotificationChannelName: 'Segue',
      // The service stays in the foreground while paused and between
      // songs. Leaving it at every pause meant coming back to it from the
      // background, which Android 12+ refuses: the music went on in a
      // process the system took for idle, and MIUI killed it ("excessive
      // CPU", lock screen clean-up) mid-song.
      androidStopForegroundOnPause: false,
    ),
  );
}

final currentTrackProvider = StreamProvider<MediaItem?>(
  (ref) => ref.watch(playerProvider).mediaItem,
);

final playingProvider = StreamProvider<bool>(
  (ref) => ref.watch(playerProvider).playingStream,
);

final positionProvider = StreamProvider<Duration>((ref) {
  // Out of sight, the progress needs no more than a refresh every couple
  // of seconds (a jump such as a new track still goes through at once).
  var lastAt = DateTime(0);
  var last = Duration.zero;
  return ref.watch(playerProvider).positionStream.where((p) {
    final now = DateTime.now();
    if (AppVisibility.visible ||
        now.difference(lastAt) >= const Duration(seconds: 2) ||
        (p - last).abs() > const Duration(seconds: 3)) {
      lastAt = now;
      last = p;
      return true;
    }
    return false;
  });
});

final durationProvider = StreamProvider<Duration?>(
  (ref) => ref.watch(playerProvider).durationStream,
);

/// Created in bootstrap() and overridden there.
final resumeProvider = Provider<ResumePoint>(
  (ref) =>
      throw UnimplementedError('resumeProvider is overridden in bootstrap()'),
);

final trimStoreProvider = Provider<TrimStore>(
  (ref) => TrimStore(ref.read(libraryProvider)),
);
