part of 'settings_screen.dart';

// Building blocks and single-purpose tiles of the settings.

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 26, 6, 6),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        letterSpacing: 1.2,
        fontWeight: FontWeight.w800,
        color: SegueColors.textDim,
      ),
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.title, required this.trailing, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: subtitle == null
        ? null
        : Text(subtitle!, style: TextStyle(color: SegueColors.textDim)),
    trailing: trailing,
  );
}

class _Slider extends StatelessWidget {
  const _Slider({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.onChanged,
  });

  final String title;
  final double value;
  final double min;
  final double max;
  final String label;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
    child: Row(
      children: [
        SizedBox(
          width: 170,
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 48,
          child: Text(
            label,
            textAlign: TextAlign.end,
            style: TextStyle(color: SegueColors.textDim),
          ),
        ),
      ],
    ),
  );
}

/// Last.fm account: sign in with your own API key, or sign out.
class _LastFmTile extends ConsumerWidget {
  const _LastFmTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lastFm = ref.read(lastFmProvider);
    return ValueListenableBuilder<String?>(
      valueListenable: lastFm.user,
      builder: (context, user, _) => _Tile(
        title: user == null
            ? 'Скробблинг выключен'.tr
            : 'Вы вошли как {0}'.trArgs([user]),
        subtitle: user == null
            ? 'Отправлять прослушанное в профиль Last.fm'.tr
            : 'Каждый трек, дослушанный до половины, попадает в профиль'.tr,
        trailing: TextButton(
          onPressed: user == null
              ? () => showDialog<void>(
                  context: context,
                  useRootNavigator: true,
                  builder: (_) => _LastFmDialog(lastFm),
                )
              : lastFm.signOut,
          child: Text(user == null ? 'Войти'.tr : 'Выйти'.tr),
        ),
      ),
    );
  }
}

class _LastFmDialog extends StatefulWidget {
  const _LastFmDialog(this.lastFm);
  final LastFm lastFm;

  @override
  State<_LastFmDialog> createState() => _LastFmDialogState();
}

class _LastFmDialogState extends State<_LastFmDialog> {
  final _key = TextEditingController();
  final _secret = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_key, _secret, _user, _pass]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.lastFm.signIn(
        apiKey: _key.text.trim(),
        secret: _secret.text.trim(),
        username: _user.text.trim(),
        password: _pass.text,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Не получилось войти: проверь ключ, логин и пароль'.tr;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String hint, {bool hide = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: c,
            obscureText: hide,
            decoration: InputDecoration(hintText: hint),
          ),
        );
    return AlertDialog(
      title: const Text('Last.fm'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Last.fm выдаёт ключи каждому приложению отдельно. Создай свой бесплатно и вставь сюда — пароль не сохраняется.'
                    .tr,
                style: TextStyle(color: SegueColors.textDim, fontSize: 13),
              ),
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse('https://www.last.fm/api/account/create'),
                ),
                child: Text('Получить ключ на last.fm'.tr),
              ),
              field(_key, 'API key'),
              field(_secret, 'Shared secret'),
              field(_user, 'Логин Last.fm'.tr),
              field(_pass, 'Пароль'.tr, hide: true),
              if (_error != null)
                Text(
                  _error!,
                  style: const TextStyle(color: SegueColors.danger),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Отмена'.tr),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Входим…'.tr : 'Войти'.tr),
        ),
      ],
    );
  }
}

class _Hotkeys extends StatelessWidget {
  const _Hotkeys();

  static List<(String, String)> get _keys => [
    ('Пробел'.tr, 'Пауза / играть'.tr),
    ('← →', 'Перемотка на 5 секунд'.tr),
    ('⌘/Ctrl + ← →', 'Предыдущий / следующий трек'.tr),
    ('⌘/Ctrl + ↑ ↓', 'Громкость'.tr),
    ('M', 'Выключить звук'.tr),
    ('L', 'В любимые'.tr),
    ('⌘/Ctrl + F', 'Поиск'.tr),
    ('F', 'Во весь экран (Esc — выйти)'.tr),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: surface(
        context,
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          for (final (key, what) in _keys)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(child: Text(what)),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: surface(
                      context,
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      key,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _About extends ConsumerWidget {
  const _About();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(updateProvider);
    final found = update.value;
    final updater = ref.read(updaterProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([
        updater.stage,
        updater.progress,
        updater.message,
      ]),
      builder: (context, _) {
        final stage = updater.stage.value;
        final p = updater.progress.value;
        final String subtitle;
        if (stage == UpdateStage.downloading) {
          subtitle = p == null
              ? updater.message.value
              : 'Скачиваем {0}… {1}%'.trArgs([
                  found?.version ?? '',
                  (p * 100).round(),
                ]);
        } else if (stage == UpdateStage.installing) {
          subtitle = 'Устанавливаем…'.tr;
        } else if (updater.message.value.isNotEmpty &&
            stage != UpdateStage.idle) {
          subtitle = updater.message.value;
        } else if (update.isLoading) {
          subtitle = 'Проверяем обновления…'.tr;
        } else if (found == null) {
          subtitle = 'У тебя последняя версия'.tr;
        } else if (updater.message.value.isNotEmpty) {
          subtitle = updater.message.value;
        } else {
          subtitle = 'Вышла версия {0}'.trArgs([found.version]);
        }
        final Widget trailing;
        if (updater.busy) {
          trailing = SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 3, value: p),
          );
        } else if (found == null) {
          trailing = TextButton(
            onPressed: () => ref.invalidate(updateProvider),
            child: Text('Проверить'.tr),
          );
        } else if (Updater.canInstall(found)) {
          trailing = FilledButton(
            onPressed: () => updater.install(found),
            child: Text('Обновить'.tr),
          );
        } else {
          trailing = FilledButton(
            onPressed: () => launchUrl(Uri.parse(found.url)),
            child: Text('Скачать'.tr),
          );
        }
        return _Tile(
          title: 'Segue $appVersion',
          subtitle: subtitle,
          trailing: trailing,
        );
      },
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.white.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(18),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        leading: Icon(icon),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle, style: TextStyle(color: SegueColors.textDim)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    ),
  );
}

/// "Сохранять недавние треки": switch, size, clear.
class _CacheTile extends ConsumerWidget {
  const _CacheTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final cache = ref.read(audioCacheProvider);
    return ValueListenableBuilder<int>(
      valueListenable: cache.bytes,
      builder: (context, bytes, _) {
        final mb = (bytes / (1024 * 1024)).round();
        return _Tile(
          title: 'Сохранять недавние треки'.tr,
          subtitle: 'До {0} последних треков хранятся на устройстве: запускаются сразу и играют без интернета.{1}{2}'
              .trArgs([
                AudioCache.maxTracks,
                Platform.isAndroid || Platform.isIOS
                    ? ' ${'Только по Wi-Fi.'.tr}'
                    : '',
                bytes > 0 ? ' Сейчас {0} МБ.'.trArgs([mb]) : '',
              ]),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (bytes > 0)
                IconButton(
                  tooltip: 'Очистить'.tr,
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: cache.clear,
                ),
              Switch(
                value: s.offlineCache,
                onChanged: (v) => ref
                    .read(settingsProvider.notifier)
                    .update((x) => x.copyWith(offlineCache: v)),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Saves the whole library to a file, or brings one back.
class _BackupTile extends ConsumerStatefulWidget {
  const _BackupTile();

  @override
  ConsumerState<_BackupTile> createState() => _BackupTileState();
}

class _BackupTileState extends ConsumerState<_BackupTile> {
  bool _busy = false;

  void _say(String text) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Сохранить резервную копию'.tr,
        fileName: Backup.fileName(DateTime.now()),
        bytes: Backup.encode(
          ref.read(libraryProvider),
          taste: ref.read(tasteProvider),
        ),
        mimeType: 'application/json',
      );
      if (saved != null && mounted) _say('Копия сохранена'.tr);
    } catch (e) {
      if (mounted) _say('Не получилось: {0}'.trArgs([e]));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Файл резервной копии'.tr,
      // Phones' file pickers often don't know .json: any file, checked below.
      type: Platform.isAndroid || Platform.isIOS
          ? FileType.any
          : FileType.custom,
      allowedExtensions: Platform.isAndroid || Platform.isIOS
          ? null
          : const ['json'],
    );
    if (picked.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final backup = Backup.decode(await picked.first.readAsBytes());
      final s = Backup.restore(
        ref.read(libraryProvider),
        backup,
        taste: ref.read(tasteProvider),
      );
      if (mounted) {
        _say(
          'Восстановлено: {0}, {1}'.trArgs([
            '${s.liked} ${L10n.plural(s.liked, 'любимый трек|любимых трека|любимых треков')}',
            '${s.playlists} ${L10n.plural(s.playlists, 'плейлист|плейлиста|плейлистов')}',
          ]),
        );
      }
    } on FormatException {
      if (mounted) _say('Это не резервная копия Segue'.tr);
    } catch (e) {
      if (mounted) _say('Не получилось: {0}'.trArgs([e]));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Tile(
    title: 'Библиотека в файле'.tr,
    subtitle: 'Любимые, плейлисты, история и настройки. Восстановление добавляет их к тому, что уже есть'
        .tr,
    trailing: _busy
        ? const SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Сохранить'.tr,
                icon: const Icon(Icons.save_alt_rounded),
                onPressed: _save,
              ),
              IconButton(
                tooltip: 'Восстановить'.tr,
                icon: const Icon(Icons.settings_backup_restore_rounded),
                onPressed: _restore,
              ),
            ],
          ),
  );
}

/// Whether this device's settings change together with the user's other
/// devices, or stay its own (a phone with another look than the computer).
class _SharedPrefs extends ConsumerStatefulWidget {
  const _SharedPrefs();

  @override
  ConsumerState<_SharedPrefs> createState() => _SharedPrefsState();
}

class _SharedPrefsState extends ConsumerState<_SharedPrefs> {
  @override
  Widget build(BuildContext context) {
    final library = ref.read(libraryProvider);
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      secondary: const Icon(Icons.sync_rounded),
      title: Text('Общие настройки с другими устройствами'.tr),
      subtitle: Text(
        library.prefsShared
            ? 'Настройки, изменённые здесь, меняются на всех устройствах, где это включено'
                  .tr
            : 'У этого устройства свои настройки: изменения на других его не трогают'
                  .tr,
        style: TextStyle(color: SegueColors.textDim),
      ),
      value: library.prefsShared,
      onChanged: (v) => setState(() => library.prefsShared = v),
    );
  }
}

/// Whether this device's look (theme, glass, backgrounds, motion) is the
/// same as on the others. Only while settings are shared at all.
class _LookShared extends ConsumerStatefulWidget {
  const _LookShared();

  @override
  ConsumerState<_LookShared> createState() => _LookSharedState();
}

class _LookSharedState extends ConsumerState<_LookShared> {
  @override
  Widget build(BuildContext context) {
    final library = ref.read(libraryProvider);
    if (!library.prefsShared) return const SizedBox.shrink();
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      title: Text(
        'Одинаковое оформление на всех устройствах'.tr,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        library.lookShared
            ? 'Тема, стекло, фоны и анимации меняются везде сразу'.tr
            : 'Тема, стекло, фоны и анимации свои на этом устройстве. Акцент, шрифт и текст песен общие'
                  .tr,
        style: TextStyle(color: SegueColors.textDim),
      ),
      value: library.lookShared,
      onChanged: (v) => setState(() => library.lookShared = v),
    );
  }
}
