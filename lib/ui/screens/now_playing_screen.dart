import '../widgets/segue_sheet.dart';

import 'dart:async';

import '../widgets/liquid_glass.dart';

import 'dart:io';
import 'dart:math' as math;

import 'dj_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/library/library.dart';

import 'package:segue_core/track.dart';

import '../../core/settings/settings.dart';
import '../../core/player/player.dart';
import '../theme/artwork_colors.dart';
import '../theme/theme.dart';
import '../app_nav.dart';
import '../widgets/artwork.dart';
import '../widgets/cover_viewer.dart';
import '../widgets/depth.dart';
import 'devices_screen.dart';
import 'cover_player.dart';
import '../widgets/living_backdrop.dart';
import '../widgets/lyrics_view.dart';
import '../widgets/motion.dart';
import '../widgets/output_badge.dart';
import '../widgets/play_button.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/sound_panel.dart';
import '../widgets/track_actions.dart';
import '../widgets/volume_slider.dart';
import '../widgets/wavy_progress.dart';

import 'package:segue_core/l10n.dart';

import '../../core/catalog/catalog.dart';
import '../../core/lyrics/lyrics.dart';

part 'now_playing_parts.dart';

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key, this.lyrics = false});

  /// Open with the lyrics already showing.
  final bool lyrics;

  static const routeName = '/now-playing';

  /// Shows the phone's controls on a computer (recording a phone video).
  @visibleForTesting
  static bool? debugDesktop;

  static Route<void> route({bool lyrics = false}) => PageRouteBuilder(
    settings: const RouteSettings(name: routeName),
    // Opaque once it's open: the app behind stops painting and animating
    // (it used to draw every frame under the full player). It shows again
    // while the player opens, closes or is dragged down.
    opaque: true,
    transitionDuration: SegueMotion.slow,
    reverseTransitionDuration: SegueMotion.medium,
    pageBuilder: (_, _, _) => NowPlayingScreen(lyrics: lyrics),
    transitionsBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutQuart,
        reverseCurve: Curves.easeInCubic,
      );
      // A phone: the player rises from the mini player at the bottom like
      // a sheet, and goes back down the same way (also where a pull-down
      // let go of it). A computer: it fades in over the app.
      if (Platform.isAndroid || Platform.isIOS) {
        return SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      }
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.12),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  /// Vertical drag offset for swipe-down-to-close.
  /// How far the sheet is pulled down: moves only the picture, the
  /// screen isn't rebuilt for every pixel of a swipe.
  final _drag = ValueNotifier<double>(0);

  /// Lets the app behind be seen (and painted) while dragging down.
  void _showBehind(bool show) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    // Opening or closing: the route sees to it itself.
    if (route.animation?.status != AnimationStatus.completed) return;
    route.overlayEntries.firstOrNull?.opaque = !show;
  }

  /// Lyrics replace the cover while on.
  late bool _lyrics = widget.lyrics;

  /// Nobody touched the player for a while: while music plays, the buttons
  /// at the top fade back so the cover and lyrics have the screen.
  bool _idle = false;
  Timer? _idleTimer;

  /// A move, a touch, a click: the buttons come back, then fade again.
  void _wake() {
    _idleTimer?.cancel();
    if (_idle) setState(() => _idle = false);
    _idleTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _idle = true);
    });
  }

  @override
  void initState() {
    super.initState();
    _wake();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(currentTrackProvider).value;
    final playing = ref.watch(playingProvider).value ?? false;
    final duration =
        ref.watch(durationProvider).value ?? item?.duration ?? Duration.zero;
    final colors = ref.watch(currentColorsProvider);
    final player = ref.read(playerProvider);
    final art = item?.artUri?.toString();
    // Watch the item so the track updates with it.
    final track = item == null ? null : player.current;
    final likedKeys = ref.watch(likedKeysProvider);
    // Only what this screen shows: another setting changing doesn't
    // rebuild the whole player.
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (
          playerStyle: s.playerStyle,
          reduceMotion: s.reduceMotion,
          backdropSpeed: s.backdropSpeed,
          backdropIntensity: s.backdropIntensity,
          backdrop: s.backdrop,
          wavyProgress: s.wavyProgress,
          depth3d: s.depth3d,
        ),
      ),
    );
    // Fetching here also preloads lyrics before they're opened.
    final lyricsState = track == null ? null : ref.watch(lyricsProvider(track));
    final hasLyrics = lyricsState?.value?.lines.isNotEmpty ?? false;
    // Only once there are lyrics: while the next song's are still loading
    // the cover stays, so a song without any doesn't flash the lyrics view
    // and turn back. The choice to see lyrics stays on for the next one.
    final showLyrics = _lyrics && hasLyrics;

    return Listener(
      onPointerDown: (_) => _wake(),
      onPointerHover: (_) => _wake(),
      onPointerSignal: (_) => _wake(),
      child: GestureDetector(
        onVerticalDragStart: (_) => _showBehind(true),
        onVerticalDragUpdate: (d) =>
            // Follows the finger all the way: it used to stop dead
            // 400 px down.
            _drag.value = (_drag.value + d.delta.dy).clamp(
              0,
              MediaQuery.sizeOf(context).height,
            ),
        onVerticalDragEnd: (d) {
          if (_drag.value > 120 || d.primaryVelocity! > 700) {
            Navigator.of(context).pop();
          } else {
            _drag.value = 0;
            // Hidden again once it has sprung back.
            Future<void>.delayed(SegueMotion.medium, () {
              if (mounted && _drag.value == 0) _showBehind(false);
            });
          }
        },
        child: ValueListenableBuilder<double>(
          valueListenable: _drag,
          builder: (_, y, screen) => AnimatedContainer(
            duration: y == 0 ? SegueMotion.medium : Duration.zero,
            curve: SegueMotion.spring,
            transform: Matrix4.translationValues(0, y, 0),
            child: screen,
          ),
          child: Scaffold(
            backgroundColor: SegueColors.ink,
            body: Stack(
              fit: StackFit.expand,
              children: [
                // Living backdrop built from the cover's colours (not under
                // the cover look: it covers it all, and the backdrop kept
                // animating there unseen).
                if (settings.playerStyle != PlayerStyle.cover)
                  RepaintBoundary(
                    child: LivingBackdrop(
                      palette: colors.palette,
                      base: colors.background,
                      playing: playing,
                      speed:
                          settings.reduceMotion || SkinScope.fxOf(context).still
                          ? 0
                          : settings.backdropSpeed,
                      intensity: settings.backdropIntensity,
                      style: settings.backdrop,
                    ),
                  ),
                // The other look: the cover over the whole top (the lyrics
                // open inside it too).
                if (settings.playerStyle == PlayerStyle.cover)
                  CoverPlayer(
                    onClose: () => Navigator.of(context).pop(),
                    lyricsOn: showLyrics && track != null,
                    onLyrics: hasLyrics
                        ? () => setState(() => _lyrics = !_lyrics)
                        : null,
                  )
                else
                  SafeArea(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final lyricsOn = showLyrics && track != null;
                        final wide = box.maxWidth >= 900;
                        final dim = playing && _idle;
                        final topBar = AnimatedOpacity(
                          opacity: dim ? 0.3 : 1,
                          // Fades slowly, comes back at once.
                          duration: Duration(milliseconds: dim ? 900 : 180),
                          curve: Curves.easeOut,
                          child: _TopBar(
                            onClose: () => Navigator.of(context).pop(),
                            onMore: track == null
                                ? null
                                : () => showTrackActions(context, ref, track),
                            // Only with somewhere to send the music to.
                            onDevices: () => showHandoffSheet(context, ref),
                            lyricsOn: showLyrics,
                            // Grey and inert when the track has no lyrics.
                            onLyrics: hasLyrics
                                ? () => setState(() => _lyrics = !_lyrics)
                                : null,
                          ),
                        );
                        final info = _TitleRow(
                          title: item?.title ?? '',
                          artist: item?.artist ?? '',
                          itemKey: item?.id,
                          onArtist:
                              track == null || track.source == SourceKind.local
                              ? null
                              : () => AppNav.artistByName(
                                  context,
                                  ref,
                                  track.artist,
                                ),
                          like: track == null
                              ? null
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _DislikeButton(track: track),
                                    LikeButton(
                                      track: track,
                                      liked: likedKeys.contains(track.key),
                                      size: 28,
                                    ),
                                  ],
                                ),
                        );
                        final controls = _Controls(
                          duration: duration,
                          playing: playing,
                          wavy:
                              settings.wavyProgress &&
                              !SkinScope.fxOf(context).still,
                          accent: colors.accent,
                        );
                        final lyrics = lyricsOn
                            ? LyricsView(
                                key: ValueKey('lyrics-${track.key}'),
                                track: track,
                              )
                            : null;

                        // Wide screens: one layout for both states, animated.
                        // Lyrics off: the cover panel sits in the middle.
                        // Lyrics on: it slides left and turns in 3D while the
                        // lyrics slide in from the right; closing reverses it.
                        if (wide) {
                          final d3 = settings.depth3d;
                          final side = math.max(40.0, box.maxWidth * 0.04);
                          final contentW = math.min(
                            box.maxWidth - side * 2,
                            1360.0,
                          );
                          final leftW = math.min(420.0, contentW * 0.34);
                          const gap = 80.0;
                          final rightW = contentW - leftW - gap;
                          return Column(
                            children: [
                              const SizedBox(height: 8),
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: side),
                                child: topBar,
                              ),
                              Expanded(
                                child: Center(
                                  child: SizedBox(
                                    width: contentW,
                                    child: TweenAnimationBuilder<double>(
                                      tween: Tween(end: lyricsOn ? 1 : 0),
                                      duration: const Duration(
                                        milliseconds: 750,
                                      ),
                                      curve: Curves.easeInOutCubic,
                                      builder: (context, t, _) {
                                        final coverX =
                                            (contentW - leftW) / 2 * (1 - t);
                                        // Keep lyrics mounted while they fade out.
                                        final showLyricsPanel =
                                            t > 0.01 &&
                                            hasLyrics &&
                                            track != null;
                                        return Stack(
                                          children: [
                                            Positioned(
                                              left: coverX,
                                              top: 0,
                                              bottom: 0,
                                              width: leftW,
                                              child: Transform(
                                                alignment: Alignment.centerLeft,
                                                transform: d3
                                                    ? perspective(y: -0.13 * t)
                                                    : Matrix4.identity(),
                                                child: Column(
                                                  children: [
                                                    Expanded(
                                                      child: _CoverArea(
                                                        art: art,
                                                        playing: playing,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 20),
                                                    info,
                                                    const SizedBox(height: 18),
                                                    controls,
                                                    const SizedBox(height: 28),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            if (showLyricsPanel)
                                              Positioned(
                                                left:
                                                    leftW + gap + 120 * (1 - t),
                                                top: 0,
                                                bottom: 0,
                                                width: rightW,
                                                child: Opacity(
                                                  opacity: t,
                                                  child: Transform(
                                                    alignment:
                                                        Alignment.centerRight,
                                                    transform: d3
                                                        ? perspective(
                                                            y:
                                                                0.13 * t +
                                                                0.25 * (1 - t),
                                                          )
                                                        : Matrix4.identity(),
                                                    child: LyricsView(
                                                      key: ValueKey(
                                                        'lyrics-${track.key}',
                                                      ),
                                                      track: track,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        }

                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 28,
                              ),
                              child: Column(
                                children: [
                                  const SizedBox(height: 8),
                                  topBar,
                                  Expanded(
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 550,
                                      ),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder: (child, anim) =>
                                          FadeTransition(
                                            opacity: anim,
                                            child: ScaleTransition(
                                              scale: Tween(
                                                begin: 0.94,
                                                end: 1.0,
                                              ).animate(anim),
                                              child: child,
                                            ),
                                          ),
                                      child: lyrics != null
                                          // Phone + lyrics: lyrics on top, a small
                                          // cover with the title under them, next
                                          // to the controls.
                                          ? Column(
                                              key: const ValueKey('lyrics'),
                                              children: [
                                                Expanded(child: lyrics),
                                                const SizedBox(height: 10),
                                                _MiniHeader(
                                                  art: art,
                                                  title: item?.title ?? '',
                                                  artist: item?.artist ?? '',
                                                  like: info.like,
                                                ),
                                              ],
                                            )
                                          : _CoverArea(
                                              key: const ValueKey('cover'),
                                              art: art,
                                              playing: playing,
                                              onNext: ref
                                                  .read(playerProvider)
                                                  .skipToNext,
                                              onPrevious: ref
                                                  .read(playerProvider)
                                                  .skipToPrevious,
                                            ),
                                    ),
                                  ),
                                  // The title folds away smoothly when lyrics
                                  // open (the mini header shows it instead).
                                  AnimatedSize(
                                    duration: const Duration(milliseconds: 450),
                                    curve: Curves.easeInOutCubic,
                                    child: lyrics == null
                                        ? Padding(
                                            padding: const EdgeInsets.only(
                                              top: 8,
                                            ),
                                            child: info,
                                          )
                                        : const SizedBox(
                                            width: double.infinity,
                                          ),
                                  ),
                                  const SizedBox(height: 18),
                                  controls,
                                  const SizedBox(height: 28),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
