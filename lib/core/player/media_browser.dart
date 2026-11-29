import 'package:audio_service/audio_service.dart';

/// What car screens and voice assistants browse and play (Android Auto,
/// Wear, Assistant). The player only forwards to it; what the menu holds
/// is decided above the player (see integrations/car_browser.dart).
abstract interface class MediaBrowser {
  Future<List<MediaItem>> children(String parent);
  Future<void> play(String mediaId);
  Future<List<MediaItem>> find(String query);
  Future<void> playSearch(String query);
}
