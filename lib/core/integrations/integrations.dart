import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'lastfm.dart';
import 'updater.dart';
import 'updates.dart';

// Integrations made in bootstrap() and overridden there.

/// Created in bootstrap() and overridden there.
final lastFmProvider = Provider<LastFm>(
  (ref) =>
      throw UnimplementedError('lastFmProvider is overridden in bootstrap()'),
);

final updaterProvider = Provider<Updater>((ref) => Updater());

final updateProvider = FutureProvider<AppUpdate?>(
  (ref) => checkForUpdate().catchError((Object _) => null),
);
