import 'segue_sheet.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segue_core/l10n.dart';

import '../../core/net/net_proxy.dart';
import '../../core/settings/settings.dart';
import '../theme/theme.dart';

/// The user's own way around a blocked network: an HTTP proxy, and their
/// own YouTube mirrors (Piped or Invidious).
Future<void> showNetworkSheet(BuildContext context) => showSegueSheet(
  context,
  handle: false,
  builder: (_) => const _NetworkSheet(),
);

/// Whether YouTube answers through [proxy] (null: directly), and how
/// long it took; the error otherwise.
Future<({bool ok, String note})> checkProxy(Uri? proxy) async {
  final c = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..findProxy = (_) {
      if (proxy == null) return 'DIRECT';
      final login = proxy.userInfo.isEmpty
          ? ''
          : '${Uri.decodeComponent(proxy.userInfo)}@';
      return 'PROXY $login${proxy.host}:${proxy.port}';
    };
  final sw = Stopwatch()..start();
  try {
    final req = await c
        .getUrl(Uri.parse('https://www.youtube.com/generate_204'))
        .timeout(const Duration(seconds: 10));
    final res = await req.close().timeout(const Duration(seconds: 10));
    await res.drain<void>();
    if (res.statusCode == 204 || res.statusCode == 200) {
      return (
        ok: true,
        note: 'YouTube отвечает за {0} мс'.trArgs([
          '${sw.elapsedMilliseconds}',
        ]),
      );
    }
    if (res.statusCode == 407) {
      return (ok: false, note: 'Прокси просит логин и пароль'.tr);
    }
    return (ok: false, note: 'Ответ ${res.statusCode}');
  } catch (e) {
    return (
      ok: false,
      note: e is TimeoutException
          ? 'Не отвечает'.tr
          : '$e'.split('\n').first.split(' (OS Error').first,
    );
  } finally {
    c.close(force: true);
  }
}

/// Whether [base] is a working Piped or Invidious API.
Future<({bool ok, String note})> checkMirror(String base) async {
  var b = base.trim();
  if (!b.contains('://')) b = 'https://$b';
  while (b.endsWith('/')) {
    b = b.substring(0, b.length - 1);
  }
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Future<bool> ok(String path) async {
    try {
      final req = await c
          .getUrl(Uri.parse('$b$path'))
          .timeout(const Duration(seconds: 10));
      final res = await req.close().timeout(const Duration(seconds: 10));
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  try {
    if (await ok('/api/v1/stats')) return (ok: true, note: 'Invidious');
    if (await ok('/healthcheck')) return (ok: true, note: 'Piped');
    return (ok: false, note: 'Не похоже на Piped или Invidious'.tr);
  } finally {
    c.close(force: true);
  }
}

class _NetworkSheet extends ConsumerStatefulWidget {
  const _NetworkSheet();

  @override
  ConsumerState<_NetworkSheet> createState() => _NetworkSheetState();
}

class _NetworkSheetState extends ConsumerState<_NetworkSheet> {
  late final _proxy = TextEditingController(
    text: ref.read(settingsProvider).netProxy,
  );
  late final _mirrors = TextEditingController(
    text: ref.read(settingsProvider).ownMirrors.join('\n'),
  );
  String? _proxyNote, _mirrorNote;
  bool? _proxyOk, _mirrorOk;
  bool _checking = false;

  @override
  void dispose() {
    _proxy.dispose();
    _mirrors.dispose();
    super.dispose();
  }

  List<String> get _mirrorList => [
    for (final l in _mirrors.text.split(RegExp(r'[\s,]+')))
      if (l.trim().isNotEmpty) l.trim(),
  ];

  Future<void> _saveProxy() async {
    final text = _proxy.text.trim();
    final p = NetProxy.parse(text);
    if (text.isNotEmpty && p == null) {
      setState(() {
        _proxyOk = false;
        _proxyNote =
            'Адрес вида host:port или http://логин:пароль@host:port'.tr;
      });
      return;
    }
    setState(() => _checking = true);
    final r = await checkProxy(p);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _proxyOk = r.ok;
      _proxyNote = r.ok || p == null
          ? r.note
          : '${r.note}. ${'Сохранён, но YouTube через него не открылся'.tr}';
    });
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(netProxy: p == null ? '' : text));
  }

  Future<void> _saveMirrors() async {
    final list = _mirrorList;
    setState(() => _checking = true);
    final notes = <String>[];
    var all = true;
    for (final m in list) {
      final r = await checkMirror(m);
      all &= r.ok;
      notes.add('${r.ok ? '✓' : '✗'} $m — ${r.note}');
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _mirrorOk = list.isEmpty ? null : all;
      _mirrorNote = list.isEmpty ? null : notes.join('\n');
    });
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(ownMirrors: list));
  }

  Widget _note(String? text, bool? ok) => text == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: ok == false
                  ? SegueColors.danger
                  : ok == true
                  ? const Color(0xFF7CD992)
                  : SegueColors.textDim,
            ),
          ),
        );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(22, 18, 22, 18 + bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Прокси и зеркала'.tr, style: SegueText.sheet),
              const SizedBox(height: 6),
              Text(
                'Если в твоей стране или сети YouTube заблокирован, треки можно получать через свой прокси или своё зеркало.'
                    .tr,
                style: TextStyle(color: SegueColors.textDim, height: 1.35),
              ),
              const SizedBox(height: 22),
              Text(
                'HTTP-прокси'.tr,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _proxy,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  hintText: 'host:port или http://логин:пароль@host:port'.tr,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _saveProxy(),
              ),
              _note(
                _proxyNote ??
                    'Только на этом устройстве: у каждой сети свой. Домашняя сеть и синхронизация идут напрямую.'
                        .tr,
                _proxyOk,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  FilledButton(
                    onPressed: _checking ? null : _saveProxy,
                    child: Text('Проверить и сохранить'.tr),
                  ),
                  const SizedBox(width: 10),
                  if (ref
                      .watch(settingsProvider.select((s) => s.netProxy))
                      .isNotEmpty)
                    TextButton(
                      onPressed: _checking
                          ? null
                          : () {
                              _proxy.clear();
                              _saveProxy();
                            },
                      child: Text('Выключить'.tr),
                    ),
                ],
              ),
              const SizedBox(height: 26),
              Text(
                'Свои зеркала YouTube'.tr,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _mirrors,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText:
                      'https://… (Piped или Invidious), по одному в строке'.tr,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              _note(
                _mirrorNote ??
                    'Спрашиваются раньше общих зеркал. Можно поднять своё (Piped или Invidious) на сервере в стране без блокировок.'
                        .tr,
                _mirrorOk,
              ),
              const SizedBox(height: 10),
              FilledButton.tonal(
                onPressed: _checking ? null : _saveMirrors,
                child: Text('Проверить и сохранить'.tr),
              ),
              if (_checking) ...[
                const SizedBox(height: 14),
                const LinearProgressIndicator(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
