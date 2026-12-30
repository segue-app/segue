import '../widgets/friendly_error.dart';

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';

import 'now_playing_screen.dart';

import '../../core/settings/settings.dart';

import 'package:segue_sources/music_source.dart';

import '../widgets/match_sheet.dart';
import '../../core/integrations/notch.dart';
import '../../core/integrations/updater.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/library/library.dart';
import '../../core/player/player.dart';
import '../../core/window_mode.dart';
import '../theme/artwork_colors.dart';
import '../theme/theme.dart';
import '../app_nav.dart';
import '../widgets/net_check_sheet.dart';
import '../widgets/network_sheet.dart';
import '../widgets/collection.dart';
import '../widgets/mini_player.dart';
import '../widgets/jam_sheet.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/cover_wallpaper.dart';
import '../widgets/toast.dart';
import '../widgets/motion.dart';
import '../widgets/nav.dart';
import '../widgets/track_actions.dart';
import '../../core/downloads/downloads.dart';
import '../../core/sync/sync.dart';
import 'devices_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'playlist_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import '../widgets/slow_ticker.dart';

import 'package:segue_core/l10n.dart';

import '../../core/share/track_link.dart';

import 'package:segue_sources/stand_in.dart';

import '../widgets/volume_slider.dart';

import 'package:segue_core/track.dart';

import '../../core/integrations/integrations.dart';

part 'shell_nav.dart';

/// Whether a text field has the keyboard (then keys are text, not
/// shortcuts). The focused element is a Focus inside the EditableText, so
/// look up the tree.
bool isTyping() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  return ctx != null &&
      (ctx.widget is EditableText ||
          ctx.findAncestorWidgetOfExactType<EditableText>() != null);
}

/// App frame: tabs (Home, Search, Library) each with their own navigation
/// stack, the mini player, and a sidebar on wide screens or a bottom bar
/// on phones.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int _tab = 0;

  /// 0 Home, 1 Search, 2 Library, 3 Devices, 4 Settings.
  final _navigators = List.generate(5, (_) => GlobalKey<NavigatorState>());
  StreamSubscription<({Track track, Why? why, bool stopped})>? _errors;
  StreamSubscription<String>? _handoffs;
  StreamSubscription<String>? _relayHandoffs;
  StreamSubscription<String>? _jamEvents;
  StreamSubscription<String>? _downloadErrors;
  StreamSubscription<String>? _standIns;

  @override
  void initState() {
    super.initState();
    AppNav.pushInTab = (route) {
      // From a dialog/sheet or the full-screen player: back to the shell.
      Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
      pushUnique(_navigators[_tab].currentState, route);
    };
    HardwareKeyboard.instance.addHandler(_onKey);
    // MacBook notch: now playing in the colours of the cover.
    if (NotchBridge.supported) {
      final library = ref.read(libraryProvider);
      final notch = NotchBridge(
        ref.read(playerProvider),
        isLiked: library.isLiked,
        toggleLike: (t) => library.setLiked(t, !library.isLiked(t)),
        onOpen: () {
          final nav = Navigator.of(context, rootNavigator: true);
          if (topRouteName(nav) != NowPlayingScreen.routeName) {
            nav.push(NowPlayingScreen.route());
          }
        },
        setVolume: _volume,
      )..attach();
      _notch = notch;
      // Likes change what it shows.
      _notchLikes = library.changes.listen((_) => notch.refresh());
      ref.listenManual(
        currentColorsProvider,
        (_, c) => notch.accent = c.accent,
        fireImmediately: true,
      );
      ref.listenManual(
        settingsProvider.select((s) => s.notchIsland),
        (_, on) => notch.setEnabled(on),
        fireImmediately: true,
      );
      ref.listenManual(
        settingsProvider.select((s) => s.desktopWidget),
        (_, on) => notch.setDesktopWidget(on),
        fireImmediately: true,
      );
      ref.listenManual(settingsProvider.select((s) => s.alwaysOnTop), (
        was,
        on,
      ) {
        // Nothing to undo at launch when it was never on.
        if (on || was != null) notch.setAlwaysOnTop(on);
      }, fireImmediately: true);
    }
    // segue://pair links: a QR scanned with the phone's camera app.
    final links = AppLinks();
    _links = links.uriLinkStream.listen(_onLink);
    links.getInitialLink().then((u) {
      if (u != null) _onLink(u);
    }).ignore();
    // (Settings reach the player, sources and lights in app/wiring.dart.)
    // A newer release on GitHub: say so once, quietly.
    ref.listenManual(updateProvider, (_, next) {
      final u = next.value;
      if (u == null) return;
      final updater = ref.read(updaterProvider);
      if (!Updater.canInstall(u)) {
        _toast('Вышла версия {0} — см. Настройки'.trArgs([u.version]));
        return;
      }
      _messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Вышла версия {0}'.trArgs([u.version])),
            duration: const Duration(seconds: 10),
            persist: false,
            action: SnackBarAction(
              label: 'Обновить'.tr,
              onPressed: () {
                updater.install(u);
                _toast('Скачиваем обновление — прогресс в Настройках'.tr);
              },
            ),
          ),
        );
    }, fireImmediately: true);
    final updater = ref.read(updaterProvider);
    _updater = updater;
    updater.stage.addListener(_onUpdateStage);
    _errors = ref.read(playerProvider).unplayable.stream.listen((e) {
      if (!mounted) return;
      BuildContext? c() => _navigators[_tab].currentContext;
      // What helps: another upload of the song when this one is locked or
      // gone, the network check when YouTube itself doesn't answer.
      final other =
          !e.stopped &&
          e.track.source == SourceKind.match &&
          e.why != null &&
          e.why != Why.unreachable;
      _toast(
        e.stopped
            ? SegueAudioHandler.stoppedText(e.why)
            : SegueAudioHandler.unplayableText(e.track, e.why),
        action: other
            ? SnackBarAction(
                label: 'Другая версия'.tr,
                onPressed: () {
                  final ctx = c();
                  if (ctx != null) showMatchSheet(ctx, e.track);
                },
              )
            : _helpAction(),
      );
    });
    // A song played from SoundCloud because YouTube wouldn't: said once
    // in a while, not for every song of a blocked network.
    DateTime? toldStandIn;
    _standIns = StandIn.used.stream.listen((title) {
      if (!mounted) return;
      final now = DateTime.now();
      if (toldStandIn != null &&
          now.difference(toldStandIn!) < const Duration(minutes: 10)) {
        return;
      }
      toldStandIn = now;
      _toast(
        'YouTube не открылся: «{0}» играет с SoundCloud'.trArgs([title]),
        action: _helpAction(),
      );
    });
    _downloadErrors = ref.read(downloadsProvider).errors.stream.listen((msg) {
      if (!mounted) return;
      _toast(msg);
    });
    _jamEvents = ref.read(jamProvider).events.stream.listen((e) {
      if (mounted) _toast(e);
    });
    _relayHandoffs = ref.read(connectProvider).relay.incoming.stream.listen((
      from,
    ) {
      if (mounted) _toast('Продолжаем музыку с «{0}»'.trArgs([from]));
    });
    _handoffs = ref.read(syncProvider).incomingHandoff.stream.listen((from) {
      if (!mounted) return;
      _toast('Продолжаем музыку с «{0}»'.trArgs([from]));
    });
  }

  /// Messages pop up above the mini player and beside the sidebar, not
  /// over them: the content area has its own messenger and scaffold with
  /// the player as its bottom bar.
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  Widget _framed(Widget content, Widget bottom) => ScaffoldMessenger(
    key: _messenger,
    child: Scaffold(
      backgroundColor: Colors.transparent,
      // Liquid Glass: the page goes on under the floating player and bar.
      // Only where the glass is see-through: without the blur (phones) the
      // page under it would only be hidden, or show through unreadable.
      extendBody:
          SkinScope.fxOf(context).blur &&
          ref.watch(settingsProvider.select((s) => s.skin)) ==
              UiSkin.liquidGlass,
      body: content,
      // In a Column so the player keeps its natural height (a bottom bar
      // is otherwise allowed to grow as tall as the screen).
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [const JamBar(), bottom],
      ),
    ),
  );

  /// What to offer when YouTube didn't play: with no proxy set, setting
  /// one up (the usual fix for a blocked network, straight to the form);
  /// with one, the connection check that shows what still fails.
  SnackBarAction _helpAction() {
    final proxy = ref.read(settingsProvider).netProxy.isNotEmpty;
    return SnackBarAction(
      label: proxy ? 'Проверить связь'.tr : 'Включить прокси'.tr,
      onPressed: () {
        final c = _navigators[_tab].currentContext;
        if (c == null) return;
        proxy ? showNetCheckSheet(c) : showNetworkSheet(c);
      },
    );
  }

  /// A short note above the player: two lines at most, its button on the
  /// same line (Material moves a long one below, which made a song that
  /// wouldn't play take half a phone screen).
  void _toast(String msg, {SnackBarAction? action}) => _messenger.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(segueToast(msg, action: action));

  StreamSubscription<Uri>? _links;
  NotchBridge? _notch;
  StreamSubscription<Object?>? _notchLikes;
  Updater? _updater;

  void _onUpdateStage() {
    final u = _updater;
    if (u == null || !mounted) return;
    final st = u.stage.value;
    if (st == UpdateStage.failed || st == UpdateStage.done) {
      _toast(u.message.value);
    }
  }

  Future<void> _onLink(Uri uri) async {
    // A friend's shared playlist (segue://playlist?c=…): join it.
    if (uri.scheme == 'segue' && uri.host == 'playlist') {
      try {
        final id = await ref.read(sharedPlaylistsProvider).join(uri.toString());
        final nav = _navigators[_tab].currentState;
        if (nav != null) unawaited(nav.push(PlaylistScreen.route(id)));
      } catch (e) {
        _toast(friendlyError(e));
      }
      return;
    }
    // A shared song (segue://track?d=…): play it.
    if (uri.scheme == 'segue' && uri.host == 'track') {
      final shared = TrackLink.decode(uri);
      if (shared == null) return;
      final player = ref.read(playerProvider);
      final y = shared.youtubeId;
      if (y != null && shared.track.source == SourceKind.match) {
        player.adoptMatch?.call(
          shared.track,
          Track(
            id: y,
            source: SourceKind.youtube,
            title: shared.track.title,
            artist: shared.track.artist,
            artworkUrl: 'https://i.ytimg.com/vi/$y/hq720.jpg',
            duration: shared.track.duration,
          ),
        );
      }
      await player.playList([shared.track], 0);
      _toast('Играет: {0}'.trArgs([shared.track.displayTitle]));
      return;
    }
    if (uri.scheme == 'segue' && uri.host == 'jam') {
      _toast('Подключаемся к совместному прослушиванию…'.tr);
      try {
        final host = await ref.read(jamProvider).join(uri.toString());
        _toast('Слушаешь вместе с {0}'.trArgs([host]));
      } catch (e) {
        _toast(friendlyError(e));
      }
      return;
    }
    if (uri.scheme != 'segue' || uri.host != 'pair') return;
    final connect = ref.read(connectProvider);
    _toast('Связываем устройства…'.tr);
    // Right after launch the relay may still be connecting.
    for (var i = 0; i < 20 && !connect.relay.connected.value; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    try {
      final name = await connect.join(uri.toString());
      _toast('Готово: связано с «{0}». Музыка уже едет'.trArgs([name]));
    } catch (e) {
      _toast(friendlyError(e));
    }
  }

  /// Keyboard shortcuts (see the list in Settings). Typing in a text
  /// field is never intercepted.
  bool _onKey(KeyEvent e) {
    if (e is KeyUpEvent) return false;
    // Typing in any text field: keys are text, not shortcuts.
    if (isTyping()) return false;
    final player = ref.read(playerProvider);
    final keys = HardwareKeyboard.instance;
    final mod = keys.isMetaPressed || keys.isControlPressed;
    final k = e.logicalKey;
    final repeat = e is KeyRepeatEvent;
    if (k == LogicalKeyboardKey.keyF && mod) {
      _select(1);
      return true;
    }
    // F: full screen without the window's frame; Esc leaves it.
    if (WindowMode.supported && !repeat) {
      if (k == LogicalKeyboardKey.keyF && !mod && !keys.isAltPressed) {
        unawaited(WindowMode.toggle());
        return true;
      }
      if (k == LogicalKeyboardKey.escape && WindowMode.full) {
        unawaited(WindowMode.exit());
        return true;
      }
    }
    if (player.current == null) return false;
    void seekBy(int seconds) {
      final pos = ref.read(positionProvider).value ?? Duration.zero;
      final to = pos + Duration(seconds: seconds);
      player.seek(to.isNegative ? Duration.zero : to);
    }

    if (k == LogicalKeyboardKey.space && !repeat) {
      (ref.read(playingProvider).value ?? false)
          ? player.pause()
          : player.play();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      mod ? (repeat ? null : player.skipToNext()) : seekBy(5);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      mod ? (repeat ? null : player.skipToPrevious()) : seekBy(-5);
    } else if (k == LogicalKeyboardKey.arrowUp && mod) {
      _volume(player.volume.value + 0.05);
    } else if (k == LogicalKeyboardKey.arrowDown && mod) {
      _volume(player.volume.value - 0.05);
    } else if (k == LogicalKeyboardKey.keyM && !mod && !repeat) {
      if (player.volume.value > 0) {
        _beforeMute = player.volume.value;
        _volume(0);
      } else {
        _volume(_beforeMute);
      }
    } else if (k == LogicalKeyboardKey.keyL && !mod && !repeat) {
      final t = player.current!;
      final library = ref.read(libraryProvider);
      library.setLiked(t, !library.isLiked(t));
    } else {
      return false;
    }
    return true;
  }

  double _beforeMute = 1;

  void _volume(double v) {
    final player = ref.read(playerProvider);
    player.setVolume(v);
    saveVolumeSoon(ref.read(libraryProvider), player.volume.value);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _errors?.cancel();
    _handoffs?.cancel();
    _relayHandoffs?.cancel();
    _jamEvents?.cancel();
    _links?.cancel();
    _notch?.dispose();
    _notchLikes?.cancel();
    _updater?.stage.removeListener(_onUpdateStage);
    _downloadErrors?.cancel();
    _standIns?.cancel();
    super.dispose();
  }

  /// Every section opens at its own start page: a menu item always shows
  /// that section, never a page left open inside it earlier.
  void _select(int tab) {
    // Search tapped while already on it: straight to typing.
    if (tab == 1 && _tab == 1) SearchScreen.focus();
    _navigators[tab].currentState?.popUntil((r) => r.isFirst);
    setState(() => _tab = tab);
  }

  void _openDevices() => _select(3);
  void _openSettings() => _select(4);

  void _openPlaylist(String id) {
    setState(() => _tab = 2);
    final nav = _navigators[2].currentState;
    if (nav == null) return;
    final route = PlaylistScreen.route(id);
    if (topRouteName(nav) == route.settings.name) return; // already open
    nav.popUntil((r) => r.isFirst);
    nav.push(route);
  }

  /// Tabs opened so far: a tab is only built when first visited (a
  /// faster start), then kept so it's back at once.
  final _opened = <int>{0};

  Widget _tabNavigator(int i, Widget root) {
    if (i == _tab) _opened.add(i);
    if (!_opened.contains(i)) return const SizedBox.shrink();
    // Hidden tabs stay in memory but must not animate.
    return TickerMode(
      enabled: i == _tab,
      child: Navigator(
        key: _navigators[i],
        onGenerateRoute: (_) => PageRouteBuilder(
          pageBuilder: (_, _, _) => root,
          transitionDuration: Duration.zero,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(currentColorsProvider);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    // Only what's used here: other settings don't rebuild it.
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (coverWallpaper: s.coverWallpaper, skin: s.skin),
      ),
    );
    final wallpaper =
        settings.skin == UiSkin.liquidGlass && settings.coverWallpaper;
    final artUrl = wallpaper
        ? ref.watch(currentTrackProvider).value?.artUri?.toString()
        : null;

    final content = IndexedStack(
      index: _tab,
      children: [
        _tabNavigator(
          0,
          HomeScreen(
            onOpenSearch: () => _select(1),
            onOpenLibrary: () => _select(2),
          ),
        ),
        _tabNavigator(1, const SearchScreen()),
        _tabNavigator(2, const LibraryScreen()),
        _tabNavigator(3, const DevicesScreen()),
        _tabNavigator(4, const SettingsScreen()),
      ],
    );

    return PopScope(
      // Android back: pop inside the current tab first.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        final nav = _navigators[_tab].currentState;
        if (nav != null && await nav.maybePop()) return;
        if (_tab != 0) setState(() => _tab = 0);
      },
      child: Scaffold(
        body: Stack(
          children: [
            if (wallpaper)
              Positioned.fill(
                child: CoverWallpaper(
                  url: artUrl,
                  // Nothing playing: the theme's own colour shows.
                  base: artUrl == null ? SegueColors.ink : colors.background,
                ),
              )
            else
              // Ambient glow in the colour of what's playing.
              Positioned(
                top: -220,
                left: -120,
                right: -120,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 1200),
                  height: 480,
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        colors.accent.withValues(alpha: 0.16),
                        colors.accent.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            if (wide)
              Row(
                children: [
                  _Sidebar(
                    tab: _tab,
                    onSelect: _select,
                    onPlaylist: _openPlaylist,
                    onDevices: _openDevices,
                    onSettings: _openSettings,
                  ),
                  Expanded(
                    child: _framed(
                      content,
                      const SafeArea(top: false, child: MiniPlayer()),
                    ),
                  ),
                ],
              )
            else
              _framed(
                content,
                // While typing, the keyboard takes the bottom of the screen:
                // the player and the tabs step aside instead of riding up
                // on it over the list.
                MediaQuery.viewInsetsOf(context).bottom > 0
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const MiniPlayer(),
                          _BottomBar(tab: _tab, onSelect: _select),
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

List<(IconData, IconData, String)> get _items => [
  (Icons.home_rounded, Icons.home_outlined, 'Главная'.tr),
  (Icons.search_rounded, Icons.search_rounded, 'Поиск'.tr),
  (Icons.library_music_rounded, Icons.library_music_outlined, 'Библиотека'.tr),
];
