part of 'devices_screen.dart';

// Joining another device: code, QR scan, and where to play.

Future<void> showJoinDialog(BuildContext context) => showDialog<void>(
  context: context,
  useRootNavigator: true,
  builder: (_) => const _JoinDialog(),
);

class _JoinDialog extends ConsumerStatefulWidget {
  const _JoinDialog();

  @override
  ConsumerState<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends ConsumerState<_JoinDialog> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final name = await ref.read(connectProvider).join(_code.text);
      if (!mounted) return;
      Navigator.pop(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Готово: связано с «{0}». Музыка уже едет'.trArgs([name]),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: SegueColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text('Войти по коду'.tr),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'На устройстве, где уже есть твоя музыка: «Устройства» → «Добавить устройство». Введи код оттуда.'
                  .tr,
              style: TextStyle(color: SegueColors.textDim),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _code,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: 4,
              ),
              decoration: const InputDecoration(hintText: 'ABCD-EFGH'),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9-]')),
                LengthLimitingTextInputFormatter(9),
              ],
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Color(0xFFFF6B81))),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Отмена'.tr),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Связываем…'.tr : 'Войти'.tr),
        ),
      ],
    );
  }
}

class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});

  static bool get supported =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const ScanScreen());

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null || !raw.startsWith('segue://')) {
      if (raw != null) setState(() => _error = 'Это не QR-код Segue'.tr);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final name = await ref.read(connectProvider).join(raw);
      if (!mounted) return;
      Navigator.pop(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Готово: связано с «{0}». Музыка уже едет'.trArgs([name]),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text('Сканировать QR'.tr),
      ),
      body: Stack(
        children: [
          MobileScanner(onDetect: _onDetect),
          // Frame to aim with.
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(28),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                _busy
                    ? 'Связываем…'.tr
                    : (_error ??
                          'Наведи камеру на QR-код в «Устройства» → «Добавить устройство» на другом устройстве'
                              .tr),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Spotify-style device picker: pick where the music plays. Picking another
/// device moves it there and this player becomes its remote.
Future<void> showHandoffSheet(BuildContext context, WidgetRef ref) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: SegueColors.surface,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => const _WhereToPlay(),
    );

class _WhereToPlay extends ConsumerWidget {
  const _WhereToPlay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connect = ref.read(connectProvider);
    final player = ref.read(playerProvider);
    final accent = ref.watch(currentColorsProvider).accent;
    return ListenableBuilder(
      listenable: Listenable.merge([connect.changes, player.output]),
      builder: (context, _) {
        final devices = connect.devices().where((d) => d.online).toList();
        final out = player.outputId;
        final messenger = ScaffoldMessenger.maybeOf(context);

        Future<void> pick(Future<void> Function() f, String done) async {
          Navigator.pop(context);
          try {
            await f();
            messenger?.showSnackBar(SnackBar(content: Text(done)));
          } catch (e) {
            messenger?.showSnackBar(
              SnackBar(content: Text('Не получилось: {0}'.trArgs([e]))),
            );
          }
        }

        Widget tile({
          required IconData icon,
          required String title,
          required String subtitle,
          required bool active,
          required VoidCallback? onTap,
        }) => ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          leading: Icon(icon, color: active ? accent : Colors.white),
          title: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: active ? accent : SegueColors.text,
            ),
          ),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: SegueColors.textDim),
          ),
          trailing: active
              ? Icon(Icons.graphic_eq_rounded, color: accent)
              : null,
          onTap: active ? null : onTap,
        );

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Text(
                    'Где играть'.tr,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                ),
                tile(
                  icon: platformIcon(Platform.operatingSystem),
                  title: 'Это устройство'.tr,
                  subtitle: out == null
                      ? 'Музыка играет здесь'.tr
                      : 'Нажми, чтобы музыка играла здесь'.tr,
                  active: out == null,
                  onTap: () => pick(
                    connect.playHere,
                    'Музыка играет на этом устройстве'.tr,
                  ),
                ),
                for (final d in devices)
                  tile(
                    icon: platformIcon(d.platform),
                    title: d.name,
                    subtitle: out == d.id
                        ? 'Играет там · этот плеер — пульт'.tr
                        : d.playing
                        ? 'Играет: {0}'.trArgs([
                            remoteTrack(d.remote)?.title ?? '',
                          ])
                        : 'В сети'.tr,
                    active: out == d.id,
                    onTap: () => pick(
                      () => connect.playOn(d.id),
                      'Играет на {0}. Этот плеер — пульт'.trArgs([d.name]),
                    ),
                  ),
                if (devices.isEmpty)
                  Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'Других устройств в сети нет. Добавь их в «Устройства».'
                          .tr,
                      style: TextStyle(color: SegueColors.textDim),
                    ),
                  ),
                const Divider(color: SegueColors.line, height: 20),
                tile(
                  icon: Icons.groups_rounded,
                  title: 'Слушать вместе с друзьями'.tr,
                  subtitle: 'Одна музыка у всех, в любой сети'.tr,
                  active: false,
                  onTap: () {
                    Navigator.pop(context);
                    showJamSheet(context);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
