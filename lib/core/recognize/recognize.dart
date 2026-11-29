import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'song_listener.dart';
import '../library/library.dart';

// "Что играет?": the listener, for the UI.

final songListenerProvider = Provider<SongListener>(
  (ref) => SongListener(ref.watch(libraryProvider)),
);
