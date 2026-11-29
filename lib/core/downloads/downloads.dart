import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../local/local_library.dart';
import 'download_manager.dart';
import 'audio_cache.dart';

/// Created in bootstrap() and overridden there.
final downloadsProvider = Provider<DownloadManager>(
  (ref) => throw UnimplementedError(
    'downloadsProvider is overridden in bootstrap()',
  ),
);

final localLibraryProvider = Provider<LocalLibrary>(
  (ref) => throw UnimplementedError(
    'localLibraryProvider is overridden in bootstrap()',
  ),
);

/// Created in bootstrap() and overridden there.
final audioCacheProvider = Provider<AudioCache>(
  (ref) => throw UnimplementedError(
    'audioCacheProvider is overridden in bootstrap()',
  ),
);
