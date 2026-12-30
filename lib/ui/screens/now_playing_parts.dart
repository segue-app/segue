part of 'now_playing_screen.dart';

// Pieces of the now playing screen.

/// The big cover: fills the space it gets, breathes with play/pause and
/// crossfades between tracks. Hides on tiny windows.
class _CoverArea extends StatelessWidget {
  const _CoverArea({
    super.key,
    required this.art,
    required this.playing,
    this.onNext,
    this.onPrevious,
  });

  final String? art;
  final bool playing;

  /// Swiping the cover sideways skips, like in Yandex Music.
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  @override
  Widget build(BuildContext context) {
    return _Swipe(
      onNext: onNext,
      onPrevious: onPrevious,
      child: _cover(context),
    );
  }

  Widget _cover(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = math.min(c.maxWidth, c.maxHeight - 32);
        if (size < 96) return const SizedBox();
        return Center(
          // Double tap: the cover up close.
          child: GestureDetector(
            onDoubleTap: art == null
                ? null
                : () => unawaited(showCoverViewer(context, art)),
            child: AnimatedScale(
              scale: playing ? 1 : 0.86,
              duration: SegueMotion.slow,
              curve: SegueMotion.spring,
              child: AnimatedContainer(
                duration: SegueMotion.slow,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: playing ? 0.5 : 0.3,
                      ),
                      blurRadius: playing ? 48 : 24,
                      offset: const Offset(0, 24),
                    ),
                  ],
                ),
                // One Hero outside the switcher: two heroes with the same tag
                // must never coexist.
                child: Hero(
                  tag: 'artwork',
                  child: AnimatedSwitcher(
                    duration: SegueMotion.slow,
                    switchInCurve: SegueMotion.ease,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: ScaleTransition(
                        scale: Tween(begin: 0.92, end: 1.0).animate(anim),
                        child: child,
                      ),
                    ),
                    child: Artwork(
                      key: ValueKey(art),
                      url: art,
                      size: size,
                      radius: 28,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TitleRow extends StatelessWidget {
  const _TitleRow({
    required this.title,
    required this.artist,
    required this.itemKey,
    required this.like,
    this.onArtist,
  });

  final String title;
  final String artist;
  final String? itemKey;
  final Widget? like;

  /// Tapping the artist opens their page.
  final VoidCallback? onArtist;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SoftSwitcher(
            child: Column(
              key: ValueKey(itemKey),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 24,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 6),
                MouseRegion(
                  cursor: onArtist == null
                      ? MouseCursor.defer
                      : SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: onArtist,
                    child: Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                // "Играет на Xiaomi" while this player is a remote.
                const OutputBadge(size: 14),
              ],
            ),
          ),
        ),
        ?like,
      ],
    );
  }
}

/// Phone + lyrics: small cover, title and artist under the lyrics.
class _MiniHeader extends StatelessWidget {
  const _MiniHeader({
    required this.art,
    required this.title,
    required this.artist,
    required this.like,
  });

  final String? art;
  final String title;
  final String artist;
  final Widget? like;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Artwork(url: art, size: 64, radius: 14),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.65)),
              ),
            ],
          ),
        ),
        ?like,
      ],
    );
  }
}

/// Only this part follows the position: the rest of the screen doesn't
/// rebuild several times a second.
class _Controls extends ConsumerWidget {
  const _Controls({
    required this.duration,
    required this.playing,
    required this.wavy,
    required this.accent,
  });

  final Duration duration;
  final bool playing;
  final bool wavy;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(playerProvider);
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final progress = duration.inMilliseconds == 0
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    final desktop =
        NowPlayingScreen.debugDesktop ??
        (Platform.isMacOS || Platform.isWindows || Platform.isLinux);
    // Its own layer: it changes several times a second (and the wave
    // moves every frame), the rest of the player doesn't.
    return RepaintBoundary(
      child: Column(
        children: [
          WavyProgress(
            // A new track starts with a fresh bar (no leftover seek).
            key: ValueKey(player.current?.key),
            progress: progress,
            // The wave can be switched off in settings.
            playing: playing && wavy,
            color: accent,
            onSeek: duration == Duration.zero
                ? null
                : (f) => player.seek(duration * f),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _Time(formatDuration(position)),
                _Time(formatDuration(duration)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // A computer has no volume buttons on its side: a speaker on
              // the right, its slider pops up over it (balanced on the left).
              if (desktop) const SizedBox(width: 44),
              _RoundIcon(
                icon: Icons.skip_previous_rounded,
                label: 'Предыдущий'.tr,
                onTap: player.skipToPrevious,
              ),
              PlayButton(
                playing: playing,
                color: accent,
                onPressed: playing ? player.pause : player.play,
              ),
              _RoundIcon(
                icon: Icons.skip_next_rounded,
                label: 'Следующий'.tr,
                onTap: player.skipToNext,
              ),
              if (desktop) const HoverVolume(),
            ],
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.onClose,
    required this.onMore,
    required this.lyricsOn,
    required this.onLyrics,
    required this.onDevices,
  });

  final VoidCallback onClose;
  final VoidCallback? onMore;
  final bool lyricsOn;
  final VoidCallback? onLyrics;
  final VoidCallback? onDevices;

  @override
  Widget build(BuildContext context) {
    // The title is centred on the screen, not between the buttons: there
    // is one button on the left and up to five on the right.
    // Shown only when it fits between the left button and the (up to
    // five) right ones, so the icons never cover it.
    return LayoutBuilder(
      builder: (context, c) => Stack(
        alignment: Alignment.center,
        children: [
          if (c.maxWidth >= 2 * (3 * 52) + 150)
            IgnorePointer(
              child: Text(
                'Сейчас играет'.tr,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                  color: Color(0xB3FFFFFF),
                ),
              ),
            ),
          _buttons(context, c.maxWidth),
        ],
      ),
    );
  }

  Widget _buttons(BuildContext context, double width) {
    final lyrics = AnimatedContainer(
      duration: SegueMotion.medium,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: lyricsOn ? Colors.white : Colors.transparent,
      ),
      child: _RoundIcon(
        icon: Icons.lyrics_rounded,
        label: 'Текст песни'.tr,
        onTap: onLyrics,
        size: 44,
        color: lyricsOn ? SegueColors.ink : Colors.white,
      ),
    );
    final close = _RoundIcon(
      icon: Icons.keyboard_arrow_down_rounded,
      label: 'Свернуть'.tr,
      onTap: onClose,
      size: 44,
    );
    final queue = _RoundIcon(
      icon: Icons.queue_music_rounded,
      label: 'Очередь'.tr,
      onTap: () => showQueueSheet(context),
      size: 44,
    );
    // Only what's used all the time stays on top: the lyrics and the
    // queue. DJ, sound, devices and the song's actions are in "⋯".
    return Row(
      children: [
        close,
        const Spacer(),
        lyrics,
        const SizedBox(width: 8),
        queue,
        const SizedBox(width: 8),
        Builder(
          builder: (button) => _RoundIcon(
            icon: Icons.more_horiz_rounded,
            label: 'Ещё'.tr,
            onTap: () => width < 520 ? _menu(context) : _popup(button),
            size: 44,
          ),
        ),
      ],
    );
  }

  /// The computer's "⋯": a menu right under the button.
  Future<void> _popup(BuildContext button) async {
    final nav = Navigator.of(button);
    final box = button.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(button, rootOverlay: true).context.findRenderObject()!
            as RenderBox;
    final at = box.localToGlobal(
      Offset(0, box.size.height + 6),
      ancestor: overlay,
    );
    PopupMenuItem<VoidCallback> item(
      IconData icon,
      String label,
      VoidCallback? onTap,
    ) => PopupMenuItem(
      value: onTap,
      enabled: onTap != null,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 14),
          Text(label),
        ],
      ),
    );
    final picked = await showMenu<VoidCallback>(
      context: button,
      useRootNavigator: true,
      color: SegueColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      position: RelativeRect.fromLTRB(
        at.dx - 160,
        at.dy,
        overlay.size.width - at.dx - box.size.width,
        0,
      ),
      items: [
        item(
          Icons.album_rounded,
          'Диджей'.tr,
          () => nav.push(DjScreen.route()),
        ),
        item(Icons.equalizer_rounded, 'Звук'.tr, () {
          if (button.mounted) showSoundSheet(button);
        }),
        if (onDevices != null)
          item(Icons.devices_rounded, 'Устройства'.tr, onDevices),
        item(Icons.more_horiz_rounded, 'Трек'.tr, onMore),
      ],
    );
    picked?.call();
  }

  /// The phone's "⋯": DJ, sound, devices and the song's own actions.
  void _menu(BuildContext context) {
    final nav = Navigator.of(context);
    late BuildContext sheet;
    Widget item(IconData icon, String label, VoidCallback? onTap) => ListTile(
      leading: Icon(icon),
      title: Text(label),
      enabled: onTap != null,
      onTap: onTap == null
          ? null
          : () {
              Navigator.pop(sheet);
              onTap();
            },
    );
    showSegueSheet<void>(
      context,
      handle: false,
      scrollControlled: false,
      builder: (c) {
        sheet = c;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                item(
                  Icons.album_rounded,
                  'Диджей'.tr,
                  () => nav.push(DjScreen.route()),
                ),
                item(
                  Icons.equalizer_rounded,
                  'Звук'.tr,
                  () => showSoundSheet(context),
                ),
                if (onDevices != null)
                  item(Icons.devices_rounded, 'Устройства'.tr, onDevices),
                item(Icons.more_horiz_rounded, 'Трек'.tr, onMore),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({
    required this.icon,
    required this.onTap,
    this.size = 60,
    this.color = Colors.white,
    this.label,
  });

  final IconData icon;
  final String? label;

  /// Null shows the button greyed out and ignores taps.
  final VoidCallback? onTap;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: onTap == null ? 0.35 : 1,
      duration: SegueMotion.medium,
      child: PressScale(
        haptic: true,
        onTap: onTap,
        label: label,
        scale: 0.86,
        // A plain translucent disc: blurring what's behind each button
        // cost ten blur passes a frame and, over the soft background,
        // looked the same.
        child: Container(
          width: size,
          height: size,
          decoration: surface(
            context,
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.1),
          ),
          child: Icon(icon, size: size * 0.55, color: color),
        ),
      ),
    );
  }
}

class _Time extends StatelessWidget {
  const _Time(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: Colors.white.withValues(alpha: 0.55),
      fontSize: 12,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

/// The cover follows the finger sideways; let go far enough (or fast) and
/// the track changes, otherwise it springs back.
class _Swipe extends StatefulWidget {
  const _Swipe({required this.child, this.onNext, this.onPrevious});

  final Widget child;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  @override
  State<_Swipe> createState() => _SwipeState();
}

class _SwipeState extends State<_Swipe> with SingleTickerProviderStateMixin {
  /// Sideways offset of the cover, in pixels.
  late final _dx = AnimationController.unbounded(vsync: this);

  @override
  void dispose() {
    _dx.dispose();
    super.dispose();
  }

  /// Let go far or fast enough: the cover flies off that way, the song
  /// changes, and the next cover comes in from the other side. Otherwise
  /// it springs back.
  Future<void> _release(double v, double width) async {
    final dx = _dx.value;
    final far = dx.abs() > width * 0.22 || v.abs() > 700;
    final toNext = dx < 0 || (dx == 0 && v < 0);
    final go = !far
        ? null
        : toNext
        ? widget.onNext
        : widget.onPrevious;
    if (go == null) {
      await _spring(0, v);
      return;
    }
    Haptics.selection();
    final out = toNext ? -width : width;
    await _dx.animateTo(
      out,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeInCubic,
    );
    if (!mounted) return;
    go();
    _dx.value = -out * 0.45;
    await _spring(0, 0);
  }

  Future<void> _spring(double to, double velocity) => _dx
      .animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 320, damping: 30),
          _dx.value,
          to,
          velocity,
        ),
      )
      .then((_) => _dx.value = to);

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _dx.stop(),
      onHorizontalDragUpdate: (d) => _dx.value += d.delta.dx,
      onHorizontalDragEnd: (d) =>
          unawaited(_release(d.primaryVelocity ?? 0, width)),
      child: AnimatedBuilder(
        animation: _dx,
        child: widget.child,
        builder: (context, child) {
          final dx = _dx.value;
          return Transform.translate(
            offset: Offset(dx, 0),
            child: Transform.rotate(
              angle: (dx / width) * 0.12,
              child: Opacity(
                opacity: (1 - (dx.abs() / width) * 0.6).clamp(0.4, 1.0),
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// "Не нравится" while My wave plays: the song goes, and the wave learns.
class _DislikeButton extends ConsumerWidget {
  const _DislikeButton({required this.track});
  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(playerProvider);
    return ValueListenableBuilder<String?>(
      valueListenable: player.waveTitle,
      builder: (context, wave, _) => wave == null
          ? const SizedBox.shrink()
          : IconButton(
              tooltip: 'Не нравится'.tr,
              icon: const Icon(Icons.thumb_down_off_alt_rounded, size: 24),
              color: SegueColors.textDim,
              onPressed: () {
                ref.read(tasteProvider).dislike(track);
                player.skipToNext();
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  SnackBar(
                    content: Text('Больше не будет в волне'.tr),
                    duration: Duration(seconds: 2),
                  ),
                );
              },
            ),
    );
  }
}
