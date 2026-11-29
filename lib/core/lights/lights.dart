import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'light_sync.dart';

// Lights in time with the music, made in bootstrap().

/// Set in bootstrap(); null in tests and tools.
final lightSyncProvider = Provider<LightSync?>((ref) => null);
