part of 'settings_screen.dart';

// What each settings category shows.

/// One category's settings.
class _CatBody extends ConsumerWidget {
  const _CatBody(this.cat, {required this.wide});

  final _Cat cat;
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    void set(AppSettings Function(AppSettings) f) => notifier.update(f);

    final List<Widget> items = switch (cat) {
      _Cat.general => [
        // Moved here from the sidebar: devices and bringing music in.
        _NavTile(
          icon: Icons.devices_rounded,
          title: 'Устройства'.tr,
          subtitle: 'Синхронизация, «Где играть», вход по коду'.tr,
          onTap: () => Navigator.of(context).push(DevicesScreen.route()),
        ),
        const _SharedPrefs(),
        _NavTile(
          icon: Icons.link_rounded,
          title: 'Импорт плейлиста по ссылке'.tr,
          subtitle:
              'Spotify, Яндекс Музыка, Apple Music, Deezer, YouTube, SoundCloud'
                  .tr,
          onTap: () async {
            final id = await showImportDialog(context);
            if (id != null && context.mounted) {
              Navigator.of(context).push(PlaylistScreen.route(id));
            }
          },
        ),
        _NavTile(
          icon: Icons.move_down_rounded,
          title: 'Перенести всю библиотеку'.tr,
          subtitle: 'Все лайки и плейлисты из Яндекс Музыки или Spotify'.tr,
          onTap: () => showLibraryImport(context),
        ),
        _Section('Язык'.tr),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in {
                'system': 'Как в системе'.tr,
                ...L10n.languages,
              }.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: s.language == e.key,
                  onSelected: (_) => set((x) => x.copyWith(language: e.key)),
                ),
            ],
          ),
        ),
      ],
      _Cat.sound => [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
          decoration: surface(
            context,
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(22),
          ),
          child: const SoundPanel(),
        ),
        const SizedBox(height: 8),
        _Slider(
          title: 'Сведение треков'.tr,
          value: s.fadeSeconds,
          min: 0,
          max: 16,
          label: s.fadeSeconds < 0.5
              ? 'выкл'.tr
              : '{0} с'.trArgs([s.fadeSeconds.round()]),
          onChanged: (v) =>
              set((x) => x.copyWith(fadeSeconds: v.roundToDouble())),
        ),
        _Tile(
          title: 'Подстраивать темп'.tr,
          subtitle: 'Как у диджея: следующая песня встаёт в темп и на сильную долю текущей, потом плавно возвращается к своему темпу'
              .tr,
          trailing: Switch(
            value: s.matchTempo,
            onChanged: s.fadeSeconds < 1
                ? null
                : (v) => set((x) => x.copyWith(matchTempo: v)),
          ),
        ),
        _Tile(
          title: 'Пропускать вступления клипов'.tr,
          subtitle: 'Разговоры в начале и сценки в конце музыкальных видео (по данным SponsorBlock)'
              .tr,
          trailing: Switch(
            value: s.skipIntros,
            onChanged: (v) => set((x) => x.copyWith(skipIntros: v)),
          ),
        ),
        _Tile(
          title: 'Выравнивать громкость'.tr,
          subtitle: 'Громкие и тихие треки звучат одинаково'.tr,
          trailing: Switch(
            value: s.normalizeVolume,
            onChanged: (v) => set((x) => x.copyWith(normalizeVolume: v)),
          ),
        ),
        _Tile(
          title: 'Высокое качество звука'.tr,
          subtitle: 'YouTube в Opus: чище верха и детали, трафик почти тот же. Выключи, если треки начинают играть с задержкой'
              .tr,
          trailing: Switch(
            key: const ValueKey('high-quality'),
            value: s.highQuality,
            onChanged: (v) => set((x) => x.copyWith(highQuality: v)),
          ),
        ),
        const _CacheTile(),
      ],
      _Cat.look => [
        const _Preview(),
        const SizedBox(height: 8),
        _Section('Цвет акцента'.tr),
        _Tile(
          title: 'Брать из обложки'.tr,
          subtitle: 'Кнопки и прогресс окрашиваются под играющий трек'.tr,
          trailing: Switch(
            value: s.accentFromCover,
            onChanged: (v) => set((x) => x.copyWith(accentFromCover: v)),
          ),
        ),
        AnimatedOpacity(
          opacity: s.accentFromCover ? 0.35 : 1,
          duration: SegueMotion.medium,
          child: IgnorePointer(
            ignoring: s.accentFromCover,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final c in AppSettings.accents)
                    PressScale(
                      onTap: () => set((x) => x.copyWith(accent: c)),
                      child: AnimatedContainer(
                        duration: SegueMotion.medium,
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: s.accent == c
                                ? Colors.white
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        _Section('Оформление'.tr),
        const _LookShared(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: SegmentedButton<ThemePalette>(
            segments: [
              ButtonSegment(
                value: ThemePalette.graphite,
                label: Text('Графит'.tr),
              ),
              ButtonSegment(
                value: ThemePalette.amoled,
                label: Text('Чёрная'.tr),
              ),
              ButtonSegment(
                value: ThemePalette.midnight,
                label: Text('Полночь'.tr),
              ),
            ],
            selected: {s.palette},
            onSelectionChanged: (v) => set((x) => x.copyWith(palette: v.first)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: SegmentedButton<UiSkin>(
            segments: [
              ButtonSegment(
                value: UiSkin.segue,
                label: Text('Segue'.tr),
                icon: const Icon(Icons.dark_mode_rounded),
              ),
              ButtonSegment(
                value: UiSkin.liquidGlass,
                label: Text('Liquid Glass'.tr),
                icon: const Icon(Icons.water_drop_outlined),
              ),
            ],
            selected: {s.skin},
            onSelectionChanged: (v) => set((x) => x.copyWith(skin: v.first)),
          ),
        ),
        if (s.skin == UiSkin.liquidGlass) ...[
          _Tile(
            title: 'Фон из обложки'.tr,
            subtitle:
                'Размытая обложка трека за всеми экранами, стекло лежит на ней'
                    .tr,
            trailing: Switch(
              value: s.coverWallpaper,
              onChanged: (v) => set((x) => x.copyWith(coverWallpaper: v)),
            ),
          ),
          _Tile(
            title: 'Преломление света'.tr,
            subtitle: s.effectsLevel == EffectsLevel.max
                ? 'Края стекла изгибают то, что под ним'.tr
                : 'Только на уровне эффектов «Максимум»'.tr,
            trailing: Switch(
              value: s.glassRefraction,
              onChanged: s.effectsLevel == EffectsLevel.max
                  ? (v) => set((x) => x.copyWith(glassRefraction: v))
                  : null,
            ),
          ),
          _Tile(
            title: 'Линза на выбранной вкладке'.tr,
            subtitle: 'Выбранная вкладка в своей капле стекла'.tr,
            trailing: Switch(
              value: s.glassLens,
              onChanged: (v) => set((x) => x.copyWith(glassLens: v)),
            ),
          ),
          _Slider(
            title: 'Матовость стекла'.tr,
            value: s.glassFrost,
            min: 0,
            max: 1,
            label: '${(s.glassFrost * 100).round()}%',
            onChanged: (v) => set((x) => x.copyWith(glassFrost: v)),
          ),
        ],
        _Section('Вид плеера'.tr),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: SegmentedButton<PlayerStyle>(
            segments: [
              ButtonSegment(
                value: PlayerStyle.classic,
                label: Text('Segue'.tr),
                icon: const Icon(Icons.crop_square_rounded),
              ),
              ButtonSegment(
                value: PlayerStyle.cover,
                label: Text('Обложка на весь экран'.tr),
                icon: const Icon(Icons.panorama_rounded),
              ),
            ],
            selected: {s.playerStyle},
            onSelectionChanged: (v) =>
                set((x) => x.copyWith(playerStyle: v.first)),
          ),
        ),
        _Section('Фон плеера'.tr),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: SegmentedButton<BackdropStyle>(
            segments: [
              ButtonSegment(
                value: BackdropStyle.living,
                label: Text('Живой'.tr),
                icon: Icon(Icons.blur_on_rounded),
              ),
              ButtonSegment(
                value: BackdropStyle.calm,
                label: Text('Спокойный'.tr),
                icon: Icon(Icons.water_rounded),
              ),
              ButtonSegment(
                value: BackdropStyle.plain,
                label: Text('Однотонный'.tr),
                icon: Icon(Icons.square_rounded),
              ),
            ],
            selected: {s.backdrop},
            onSelectionChanged: (v) =>
                set((x) => x.copyWith(backdrop: v.first)),
          ),
        ),
        _Slider(
          title: 'Скорость движения'.tr,
          value: s.backdropSpeed,
          min: 0.2,
          max: 2.5,
          label: '×${s.backdropSpeed.toStringAsFixed(1)}',
          onChanged: (v) => set((x) => x.copyWith(backdropSpeed: v)),
        ),
        _Slider(
          title: 'Яркость цветов'.tr,
          value: s.backdropIntensity,
          min: 0.4,
          max: 1.4,
          label: '${(s.backdropIntensity * 100).round()}%',
          onChanged: (v) => set((x) => x.copyWith(backdropIntensity: v)),
        ),
        _Section('Шрифт'.tr),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in AppSettings.fonts)
                PressScale(
                  onTap: () => set((x) => x.copyWith(font: f)),
                  child: AnimatedContainer(
                    duration: SegueMotion.medium,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: surface(
                      context,
                      color: s.font == f
                          ? SegueColors.text
                          : SegueColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      f,
                      style: GoogleFonts.getFont(
                        f,
                        fontWeight: FontWeight.w700,
                        color: s.font == f ? SegueColors.ink : SegueColors.text,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _Section('Размеры'.tr),
        _Slider(
          title: 'Масштаб интерфейса'.tr,
          value: s.textScale,
          min: 0.85,
          max: 1.25,
          label: '${(s.textScale * 100).round()}%',
          onChanged: (v) => set((x) => x.copyWith(textScale: v)),
        ),
        _Section('Эффекты'.tr),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: SegmentedButton<EffectsLevel>(
            segments: [
              ButtonSegment(
                value: EffectsLevel.max,
                label: Text('Максимум'.tr),
              ),
              ButtonSegment(
                value: EffectsLevel.balanced,
                label: Text('Баланс'.tr),
              ),
              ButtonSegment(
                value: EffectsLevel.saver,
                label: Text('Экономия'.tr),
              ),
            ],
            selected: {s.effectsLevel},
            onSelectionChanged: (v) => set((x) => x.copyWith(effects: v.first)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
          child: Text(switch (s.effectsLevel) {
            EffectsLevel.max =>
              lightEffects
                  ? 'Живое размытие и преломление стекла. На слабых устройствах может подтормаживать'
                        .tr
                  : 'Живое размытие и преломление стекла'.tr,
            EffectsLevel.balanced =>
              lightEffects
                  ? 'Стекло без живого размытия, фоны движутся'.tr
                  : 'Живое размытие без преломления'.tr,
            EffectsLevel.saver =>
              'Плоские панели, фоны замирают, без волны. Батарея держит дольше'
                  .tr,
          }, style: TextStyle(color: SegueColors.textDim, fontSize: 13)),
        ),
        Text(
          'Уровень эффектов свой у каждого устройства'.tr,
          textAlign: TextAlign.center,
          style: TextStyle(color: SegueColors.textDim, fontSize: 11.5),
        ),
        _Tile(
          title: 'Волна в прогрессе'.tr,
          subtitle: s.effectsLevel == EffectsLevel.saver
              ? 'Выключена в режиме «Экономия»'.tr
              : 'Полоска колышется во время игры'.tr,
          trailing: Switch(
            value: s.wavyProgress && s.effectsLevel != EffectsLevel.saver,
            onChanged: s.effectsLevel == EffectsLevel.saver
                ? null
                : (v) => set((x) => x.copyWith(wavyProgress: v)),
          ),
        ),
        // Without live blurs (the effects level, or Android, Windows and
        // Linux by default) the switch would change nothing.
        if (SkinScope.fxOf(context).blur && s.skin == UiSkin.segue)
          _Tile(
            title: 'Стекло'.tr,
            subtitle: 'Размытие под мини-плеером'.tr,
            trailing: Switch(
              value: s.glass,
              onChanged: (v) => set((x) => x.copyWith(glass: v)),
            ),
          ),
        if (Platform.isMacOS)
          _Tile(
            title: 'Виджет на рабочем столе'.tr,
            subtitle: 'Карточка с обложкой и кнопками под окнами. Её можно перетащить куда угодно'
                .tr,
            trailing: Switch(
              value: s.desktopWidget,
              onChanged: (v) => set((x) => x.copyWith(desktopWidget: v)),
            ),
          ),
        // Only a Mac with a notched screen has a notch to live in.
        if (Platform.isMacOS && (ref.watch(_hasNotchProvider).value ?? false))
          _Tile(
            title: 'Живая чёлка'.tr,
            subtitle: 'На MacBook с вырезом: что играет — вокруг камеры, наведи мышь для кнопок'
                .tr,
            trailing: Switch(
              value: s.notchIsland,
              onChanged: (v) => set((x) => x.copyWith(notchIsland: v)),
            ),
          ),
        if (Platform.isAndroid || Platform.isIOS)
          _Tile(
            title: 'Вибрация при нажатиях'.tr,
            subtitle: 'Лёгкий отклик на play, переключение треков и лайк'.tr,
            trailing: Switch(
              value: s.haptics,
              onChanged: (v) => set((x) => x.copyWith(haptics: v)),
            ),
          ),
        if (Platform.isMacOS)
          _Tile(
            title: 'Поверх всех окон'.tr,
            subtitle: 'Окно Segue не прячется за другими программами'.tr,
            trailing: Switch(
              value: s.alwaysOnTop,
              onChanged: (v) => set((x) => x.copyWith(alwaysOnTop: v)),
            ),
          ),
        _Tile(
          title: 'Меньше анимаций'.tr,
          subtitle: 'Фон замирает, списки появляются сразу. Бережёт батарею'.tr,
          trailing: Switch(
            value: s.reduceMotion,
            onChanged: (v) => set((x) => x.copyWith(reduceMotion: v)),
          ),
        ),
      ],
      _Cat.lyrics => [
        _Slider(
          title: 'Текст песен'.tr,
          value: s.lyricsSize,
          min: 20,
          max: 38,
          label: '${s.lyricsSize.round()}',
          onChanged: (v) => set((x) => x.copyWith(lyricsSize: v)),
        ),
        _Section('Анимация текста'.tr),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
          decoration: surface(
            context,
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(22),
          ),
          child: LyricsPreview(settings: s),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (v, label) in [
                (LyricsStyle.sweep, 'Заливка'),
                (LyricsStyle.wave, 'Волна'),
                (LyricsStyle.pop, 'По словам'),
                (LyricsStyle.focus, 'Фокус'),
                (LyricsStyle.rise, 'Появление'),
                (LyricsStyle.line, 'Строкой'),
              ])
                ChoiceChip(
                  label: Text(label.tr),
                  selected: s.lyricsStyle == v,
                  onSelected: (_) => set((x) => x.copyWith(lyricsStyle: v)),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: SegmentedButton<LyricsAlign>(
            segments: [
              ButtonSegment(
                value: LyricsAlign.left,
                label: Text('Слева'.tr),
                icon: Icon(Icons.format_align_left_rounded),
              ),
              ButtonSegment(
                value: LyricsAlign.center,
                label: Text('По центру'.tr),
                icon: Icon(Icons.format_align_center_rounded),
              ),
            ],
            selected: {s.lyricsAlign},
            onSelectionChanged: (v) =>
                set((x) => x.copyWith(lyricsAlign: v.first)),
          ),
        ),
        _Slider(
          title: 'Сдвиг текста'.tr,
          value: s.lyricsOffsetMs.toDouble(),
          min: -1500,
          max: 1500,
          label: '{0}{1} с'.trArgs([
            s.lyricsOffsetMs > 0 ? '+' : '',
            (s.lyricsOffsetMs / 1000).toStringAsFixed(1),
          ]),
          onChanged: (v) =>
              set((x) => x.copyWith(lyricsOffsetMs: (v / 100).round() * 100)),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(6, 0, 6, 6),
          child: Text(
            'Если текст отстаёт от песни — сдвинь вправо, если спешит — влево.'
                .tr,
            style: TextStyle(color: SegueColors.textDim, fontSize: 12.5),
          ),
        ),
        _Tile(
          title: '3D-перспектива'.tr,
          subtitle:
              'Обложка и текст развёрнуты к центру, строки уходят вглубь'.tr,
          trailing: Switch(
            value: s.depth3d,
            onChanged: (v) => set((x) => x.copyWith(depth3d: v)),
          ),
        ),
        _Tile(
          title: 'Перевод текста'.tr,
          subtitle: 'Под каждой строкой — перевод на язык устройства'.tr,
          trailing: Switch(
            value: s.lyricsTranslate,
            onChanged: (v) => set((x) => x.copyWith(lyricsTranslate: v)),
          ),
        ),
        _Tile(
          title: 'Подъём слова'.tr,
          subtitle: 'Слово, которое поётся, слегка приподнимается'.tr,
          trailing: Switch(
            value: s.lyricsLift,
            onChanged: (v) => set((x) => x.copyWith(lyricsLift: v)),
          ),
        ),
      ],
      _Cat.lights => [const LightsPanel()],
      _Cat.library => [
        _Section('Резервная копия'.tr),
        const _BackupTile(),
        const _Section('Last.fm'),
        const _LastFmTile(),
      ],
      _Cat.keys => [const _Hotkeys()],
      _Cat.about => [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          leading: const Icon(Icons.network_check_rounded),
          title: Text('Проверка связи и сообщить о проблеме'.tr),
          subtitle: Text(
            'Если треки не играют или импорт не работает: покажет, что недоступно из твоей сети, и поможет отправить отчёт'
                .tr,
            style: TextStyle(color: SegueColors.textDim),
          ),
          onTap: () => showNetCheckSheet(context),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          leading: const Icon(Icons.vpn_lock_rounded),
          title: Text('Прокси и зеркала'.tr),
          subtitle: Text(
            ref.watch(settingsProvider.select((s) => s.netProxy)).isNotEmpty
                ? 'Прокси включён на этом устройстве'.tr
                : 'Если YouTube заблокирован в твоей стране или сети'.tr,
            style: TextStyle(color: SegueColors.textDim),
          ),
          onTap: () => showNetworkSheet(context),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          leading: const Icon(Icons.favorite_rounded, color: Color(0xFFFF5E8A)),
          title: Text('Поддержать автора'.tr),
          subtitle: Text(
            'Segue бесплатный и без рекламы: если он нравится, можно помочь делать его дальше'
                .tr,
            style: TextStyle(color: SegueColors.textDim),
          ),
          onTap: () => showSupportSheet(context),
        ),
        const _About(),
      ],
    };
    return WideScroll(
      max: 720,
      builder: (context, side) => ListView(
        padding: EdgeInsets.fromLTRB(
          (wide ? 16 : 16 + side),
          0,
          (wide ? 24 : 16 + side),
          32,
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(6, wide ? 6 : 0, 6, 8),
                  child: Text(
                    cat.title,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                ),
              ),
              // Back to the default look.
              if (cat == _Cat.look)
                TextButton.icon(
                  onPressed: notifier.reset,
                  icon: Icon(
                    Icons.restart_alt_rounded,
                    color: SegueColors.textDim,
                  ),
                  label: Text(
                    'Сбросить'.tr,
                    style: TextStyle(color: SegueColors.textDim),
                  ),
                ),
            ],
          ),
          ...items,
        ],
      ),
    );
  }
}

/// Miniature player: backdrop, a lyric line, the wave and the play button,
/// all reacting to the settings as they change.
class _Preview extends ConsumerWidget {
  const _Preview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final colors = ref.watch(currentColorsProvider);
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        height: 220,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LivingBackdrop(
              palette: colors.palette,
              base: colors.background,
              playing: true,
              speed: s.reduceMotion ? 0 : s.backdropSpeed,
              intensity: s.backdropIntensity,
              style: s.backdrop,
            ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'И музыка продолжится там,'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: s.lyricsSize * 0.8,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      shadows: [
                        Shadow(
                          color: Colors.white.withValues(alpha: 0.3),
                          blurRadius: 14,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'где ты остановился'.tr,
                    style: TextStyle(
                      fontSize: s.lyricsSize * 0.8,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: Colors.white.withValues(alpha: 0.45),
                    ),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: WavyProgress(
                          progress: 0.42,
                          playing: s.wavyProgress,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(width: 16),
                      AnimatedContainer(
                        duration: SegueMotion.medium,
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: colors.accent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          Icons.pause_rounded,
                          color: SegueColors.ink,
                          size: 28,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
