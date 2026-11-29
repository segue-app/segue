import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auto_dj.dart';

// The auto DJ, made in bootstrap() (null where it can't run).

/// Set in bootstrap(); null where there's no player (tests, tools).
final autoDjProvider = Provider<AutoDj?>((ref) => null);
