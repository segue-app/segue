import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'sync_service.dart';
import 'connect.dart';
import 'jam.dart';
import 'shared_playlists.dart';

/// Started in bootstrap() and overridden there.
final syncProvider = Provider<SyncService>(
  (ref) =>
      throw UnimplementedError('syncProvider is overridden in bootstrap()'),
);

/// Created in bootstrap() and overridden there.
final jamProvider = Provider<JamService>(
  (ref) => throw UnimplementedError('jamProvider is overridden in bootstrap()'),
);

/// Created in bootstrap() and overridden there.
final connectProvider = Provider<Connect>(
  (ref) =>
      throw UnimplementedError('connectProvider is overridden in bootstrap()'),
);

/// Created in bootstrap() and overridden there.
final sharedPlaylistsProvider = Provider<SharedPlaylists>(
  (ref) => throw UnimplementedError(
    'sharedPlaylistsProvider is overridden in bootstrap()',
  ),
);

/// Which playlists are shared (rebuilds when that changes).
final sharedCodesProvider = Provider<Map<String, String>>((ref) {
  final s = ref.watch(sharedPlaylistsProvider);
  void changed() => ref.invalidateSelf();
  s.codes.addListener(changed);
  ref.onDispose(() => s.codes.removeListener(changed));
  return s.codes.value;
});
