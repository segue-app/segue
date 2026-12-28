part of 'shell.dart';

// Navigation: the bottom bar on phones, the sidebar on wide screens.

class _BottomBar extends ConsumerWidget {
  const _BottomBar({required this.tab, required this.onSelect});

  final int tab;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liquid =
        ref.watch(settingsProvider.select((s) => s.skin)) == UiSkin.liquidGlass;
    final row = _row(liquid);
    // Liquid Glass: a capsule floating over the page.
    if (liquid) {
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 8),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: LiquidGlass(
                radius: 32,
                child: SizedBox(
                  height: 64,
                  child: Stack(
                    children: [
                      // The lens glides to the chosen tab, overshooting a
                      // touch like a drop of glass settling.
                      TweenAnimationBuilder<double>(
                        tween: Tween(end: tab.toDouble()),
                        duration: const Duration(milliseconds: 520),
                        curve: SegueMotion.spring,
                        builder: (context, x, _) => Align(
                          alignment: Alignment(
                            -1 + 2 * x / (_items.length - 1),
                            0,
                          ),
                          child: FractionallySizedBox(
                            widthFactor: 1 / _items.length,
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: SkinScope.fxOf(context).lens
                                  ? LiquidGlass(
                                      radius: 26,
                                      shadow: false,
                                      clear: 0.85,
                                      child: const SizedBox.expand(),
                                    )
                                  : DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.1,
                                        ),
                                        borderRadius: BorderRadius.circular(26),
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                      row,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: SegueColors.ink,
        border: Border(top: BorderSide(color: SegueColors.line)),
      ),
      child: SafeArea(top: false, child: SizedBox(height: 62, child: row)),
    );
  }

  Widget _row([bool liquid = false]) => Row(
    children: [
      for (final (i, (on, off, label)) in _items.indexed)
        Expanded(
          child: PressScale(
            onTap: () => onSelect(i),
            child: liquid
                ? Padding(
                    padding: const EdgeInsets.all(5),
                    child: _tabFace(i == tab ? on : off, label, i == tab),
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: SegueMotion.medium,
                        curve: SegueMotion.spring,
                        padding: EdgeInsets.symmetric(
                          horizontal: i == tab ? 18 : 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: i == tab
                              ? Colors.white.withValues(alpha: 0.1)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          i == tab ? on : off,
                          color: i == tab
                              ? SegueColors.text
                              : SegueColors.textDim,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: i == tab
                              ? SegueColors.text
                              : SegueColors.textDim,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
    ],
  );

  Widget _tabFace(IconData icon, String label, bool on) => SizedBox.expand(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          icon,
          size: 22,
          color: on ? SegueColors.text : SegueColors.textDim,
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: on ? SegueColors.text : SegueColors.textDim,
          ),
        ),
      ],
    ),
  );
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.tab,
    required this.onSelect,
    required this.onPlaylist,
    required this.onDevices,
    required this.onSettings,
  });

  final int tab;
  final ValueChanged<int> onSelect;
  final ValueChanged<String> onPlaylist;
  final VoidCallback onDevices;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);
    final liquid =
        ref.watch(settingsProvider.select((s) => s.skin)) == UiSkin.liquidGlass;
    final body = SafeArea(
      right: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(22, 24, 24, 20),
            child: _Logo(),
          ),
          // Where to go.
          _SideBlock(
            child: Column(
              children: [
                for (final (i, (on, off, label)) in _items.indexed)
                  _SideItem(
                    icon: i == tab ? on : off,
                    label: label,
                    selected: i == tab,
                    onTap: () => onSelect(i),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Your music.
          Expanded(
            child: _SideBlock(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 4, 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Плейлисты'.tr,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: SegueColors.textDim,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Новый плейлист'.tr,
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            final name = await askPlaylistName(context);
                            if (name == null) return;
                            onPlaylist(
                              ref.read(libraryProvider).createPlaylist(name),
                            );
                          },
                          icon: Icon(
                            Icons.add_rounded,
                            color: SegueColors.textDim,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 8),
                      children: [
                        _PlaylistRow(
                          leading: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              gradient: likedGradient,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Icon(Icons.favorite_rounded, size: 18),
                          ),
                          title: 'Любимые'.tr,
                          onTap: () => onSelect(2),
                        ),
                        for (final p in playlists)
                          _PlaylistRow(
                            leading: CoverCollage(
                              urls: [p.coverUrl],
                              size: 36,
                              radius: 9,
                            ),
                            title: p.name,
                            onTap: () => onPlaylist(p.id),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          _SideBlock(
            child: _SideItem(
              icon: Icons.tune_rounded,
              label: 'Настройки'.tr,
              selected: tab == 4 || tab == 3,
              onTap: onSettings,
            ),
          ),
          const SizedBox(height: 10),
          const SizedBox(height: 10),
        ],
      ),
    );
    // Liquid Glass: one pane floating beside the page, as on macOS 26.
    if (liquid) {
      return SizedBox(
        width: 258,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
          child: LiquidGlass(radius: 26, child: body),
        ),
      );
    }
    return Container(
      width: 248,
      decoration: const BoxDecoration(
        color: Color(0x660B0B0D),
        border: Border(right: BorderSide(color: SegueColors.line)),
      ),
      child: body,
    );
  }
}

/// The Segue mark and wordmark. The mark breathes softly while music plays.
class _Logo extends ConsumerWidget {
  const _Logo();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(playingProvider).value ?? false;
    return Row(
      children: [
        _Breathing(
          active: playing && !MediaQuery.disableAnimationsOf(context),
          child: Image.asset(
            'assets/brand/mark_256.png',
            width: 38,
            height: 38,
            filterQuality: FilterQuality.medium,
          ),
        ),
        const SizedBox(width: 8),
        const Text(
          'segue',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.2,
          ),
        ),
      ],
    );
  }
}

class _Breathing extends StatefulWidget {
  const _Breathing({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_Breathing> createState() => _BreathingState();
}

class _BreathingState extends State<_Breathing>
    with SlowTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_Breathing old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) _c.repeat(reverse: true);
    if (!widget.active && _c.isAnimating) _c.animateTo(0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: Tween(
      begin: 1.0,
      end: 1.08,
    ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
    child: widget.child,
  );
}

/// A soft card that groups sidebar items.
class _SideBlock extends StatelessWidget {
  const _SideBlock({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, child) =>
        ref.watch(settingsProvider.select((s) => s.skin)) == UiSkin.liquidGlass
        // The whole sidebar is one pane: its parts need no box.
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: child,
          )
        : Container(
            margin: const EdgeInsets.symmetric(horizontal: 10),
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.035),
              borderRadius: BorderRadius.circular(18),
            ),
            child: child,
          ),
    child: child,
  );
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({
    required this.leading,
    required this.title,
    required this.onTap,
  });

  final Widget leading;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressScale(
    scale: 0.97,
    hoverRadius: 12,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SideItem extends ConsumerWidget {
  const _SideItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = ref.watch(currentColorsProvider).accent;
    final liquid =
        ref.watch(settingsProvider.select((s) => s.skin)) == UiSkin.liquidGlass;
    final row = Row(
      children: [
        Icon(icon, color: selected ? accent : SegueColors.textDim),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: selected ? SegueColors.text : SegueColors.textDim,
            ),
          ),
        ),
      ],
    );
    if (liquid) {
      const pad = EdgeInsets.symmetric(horizontal: 12, vertical: 11);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: PressScale(
          scale: 0.97,
          hoverRadius: 14,
          onTap: onTap,
          child: !selected
              ? Padding(padding: pad, child: row)
              // The selected place sits in a lens of its own.
              : SkinScope.fxOf(context).lens
              ? LiquidGlass(
                  radius: 15,
                  shadow: false,
                  clear: 0.8,
                  tint: accent,
                  child: Padding(padding: pad, child: row),
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      accent.withValues(alpha: 0.1),
                      Colors.white.withValues(alpha: 0.08),
                    ),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Padding(padding: pad, child: row),
                ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: PressScale(
        scale: 0.97,
        hoverRadius: 14,
        onTap: onTap,
        child: AnimatedContainer(
          duration: SegueMotion.medium,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.13)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(icon, color: selected ? accent : SegueColors.textDim),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: selected ? SegueColors.text : SegueColors.textDim,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
