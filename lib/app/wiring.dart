import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segue_core/track.dart';
import 'package:segue_sources/youtube_source.dart';

import '../core/catalog/wave_settings.dart';
import '../core/downloads/downloads.dart';
import '../core/integrations/integrations.dart';
import '../core/integrations/thumb_bar.dart';
import '../core/library/library.dart';
import '../core/lights/light_devices.dart';
import '../core/lights/lights.dart';
import '../core/net/net_proxy.dart';
import '../core/player/audio_fx.dart';
import '../core/player/player.dart';
import '../core/settings/settings.dart';
import '../core/sources/sources.dart';
import '../ui/theme/artwork_colors.dart';

/// Settings carried over to the services that use them: the player, the
/// sources, the lights. Lives once for the whole app (watched by the app
/// itself), not in a screen that's built again on a new language.
final wiringProvider = Provider<void>((ref) {
  // Sound settings follow the player (and are restored on launch).
  ref.listen(
    audioFxProvider,
    (_, fx) => ref.read(playerProvider).applyFx(fx),
    fireImmediately: true,
  );
  ref.listen(
    settingsProvider.select((s) => s.fadeSeconds),
    (_, v) => ref.read(playerProvider).fadeSeconds = v,
    fireImmediately: true,
  );
  // The lights take the colours of the cover playing.
  ref.listen(currentColorsProvider, (_, c) {
    final lights = ref.read(lightSyncProvider);
    if (lights == null) return;
    Rgb rgb(Color x) => (
      r: (x.r * 255).round(),
      g: (x.g * 255).round(),
      b: (x.b * 255).round(),
    );
    lights.palette = [rgb(c.accent), for (final p in c.palette) rgb(p)];
  }, fireImmediately: true);
  ref.listen(settingsProvider, (_, s) {
    ref.read(playerProvider)
      ..skipIntros = s.skipIntros
      ..matchTempo = s.matchTempo
      ..setNormalize(s.normalizeVolume);
    final yt = ref.read(sourcesProvider)[SourceKind.youtube];
    if (yt is YouTubeSource) {
      yt.highQuality = s.highQuality;
      yt.mirrors.own = s.ownMirrors;
    }
    ref.read(audioCacheProvider).enabled = s.offlineCache;
  }, fireImmediately: true);
  // The user's proxy, switched without a restart.
  ref.listen(settingsProvider.select((s) => s.netProxy), (was, now) {
    if (was == null) return; // applied at launch already
    NetProxy.use(NetProxy.parse(now));
    unawaited(ref.read(playerProvider).useHttpProxy(NetProxy.forMpv));
    final yt = ref.read(sourcesProvider)[SourceKind.youtube];
    if (yt is YouTubeSource) yt.networkChanged();
  });
  // Settings that came from another device: show them at once.
  final applied = ref.read(libraryProvider).prefsApplied.stream.listen((_) {
    ref
      ..invalidate(settingsProvider)
      ..invalidate(audioFxProvider)
      ..invalidate(waveSettingsProvider);
  });
  // Songs saved without a length (some imports, some sources) get the
  // one the player found, so the library lists show it.
  final timed = ref.read(playerProvider).mediaItem.listen((m) {
    final d = m?.duration;
    final t = ref.read(playerProvider).current;
    if (d == null || t == null || t.duration != null || m!.id != t.key) return;
    if (ref.read(trimStoreProvider).of(t) != null) return;
    ref.read(libraryProvider).fillDuration(t, d);
  });
  // Windows: the buttons under the taskbar preview.
  ThumbBar.attach((button) {
    final player = ref.read(playerProvider);
    switch (button) {
      case 'previous':
        unawaited(player.skipToPrevious());
      case 'next':
        unawaited(player.skipToNext());
      case 'playPause':
        unawaited(
          (ref.read(playingProvider).value ?? false)
              ? player.pause()
              : player.play(),
        );
    }
  });
  ref.listen(
    playingProvider.select((p) => p.value ?? false),
    (_, on) => unawaited(ThumbBar.playing(on)),
    fireImmediately: true,
  );
  // Left open for days, it still notices new releases.
  final updates = Timer.periodic(
    const Duration(hours: 6),
    (_) => ref.invalidate(updateProvider),
  );
  ref.onDispose(() {
    applied.cancel();
    timed.cancel();
    updates.cancel();
  });
});
