import 'dart:io';

import '../widgets/net_check_sheet.dart';
import '../widgets/support_sheet.dart';
import '../widgets/content_width.dart';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../core/integrations/lastfm.dart';
import '../../core/backup/backup.dart';
import '../../core/library/library.dart';
import '../../core/downloads/audio_cache.dart';
import '../../core/integrations/updater.dart';
import '../../core/integrations/notch.dart';
import '../../core/integrations/updates.dart';
import '../../core/settings/settings.dart';
import '../theme/artwork_colors.dart';
import 'devices_screen.dart';
import 'playlist_screen.dart';
import '../theme/theme.dart';
import '../widgets/import_dialog.dart';
import '../widgets/library_import_sheet.dart';
import '../widgets/lights_panel.dart';
import '../widgets/living_backdrop.dart';
import '../widgets/lyrics_view.dart';
import '../widgets/motion.dart';
import '../widgets/sound_panel.dart';
import '../widgets/wavy_progress.dart';

import 'package:segue_core/l10n.dart';
import '../../core/catalog/catalog.dart';
import '../../core/downloads/downloads.dart';
import '../../core/integrations/integrations.dart';

part 'settings_body.dart';
part 'settings_tiles.dart';

/// Appearance settings with a live preview, in the spirit of Riff's theme
/// editor: accent, backdrop, font, sizes, and motion.
/// Settings, sorted into a few categories: a list of them, and each one
/// on its own page (side by side on a wide window).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  static const routeName = '/settings';

  static Route<void> route() => MaterialPageRoute(
    settings: const RouteSettings(name: routeName),
    builder: (_) => const SettingsScreen(),
  );

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

enum _Cat { general, sound, look, lyrics, lights, library, keys, about }

extension on _Cat {
  IconData get icon => switch (this) {
    _Cat.general => Icons.tune_rounded,
    _Cat.sound => Icons.graphic_eq_rounded,
    _Cat.look => Icons.palette_rounded,
    _Cat.lyrics => Icons.lyrics_rounded,
    _Cat.lights => Icons.light_mode_rounded,
    _Cat.library => Icons.library_music_rounded,
    _Cat.keys => Icons.keyboard_rounded,
    _Cat.about => Icons.info_rounded,
  };

  Color get color => switch (this) {
    _Cat.general => const Color(0xFF7B8CFF),
    _Cat.sound => const Color(0xFFFF9A76),
    _Cat.look => const Color(0xFFE779C1),
    _Cat.lyrics => const Color(0xFF5BD6C0),
    _Cat.lights => const Color(0xFFFFC857),
    _Cat.library => const Color(0xFF7BD389),
    _Cat.keys => const Color(0xFF9AA4B5),
    _Cat.about => const Color(0xFF6EC3FF),
  };

  String get title => switch (this) {
    _Cat.general => 'Основные'.tr,
    _Cat.sound => 'Звук и воспроизведение'.tr,
    _Cat.look => 'Внешний вид'.tr,
    _Cat.lyrics => 'Текст песен'.tr,
    _Cat.lights => 'Свет'.tr,
    _Cat.library => 'Библиотека и аккаунты'.tr,
    _Cat.keys => 'Горячие клавиши'.tr,
    _Cat.about => 'О приложении'.tr,
  };

  String get hint => switch (this) {
    _Cat.general => 'Устройства, импорт музыки, язык'.tr,
    _Cat.sound => 'Качество, эквалайзер, сведение, громкость'.tr,
    _Cat.look => 'Цвет, вид плеера, фон, шрифт, анимации'.tr,
    _Cat.lyrics => 'Анимация, размер, перевод, сдвиг'.tr,
    _Cat.lights => 'Подсветка и лампы в такт музыке'.tr,
    _Cat.library => 'Резервная копия, Last.fm'.tr,
    _Cat.keys => 'Управление с клавиатуры'.tr,
    _Cat.about => 'Версия, обновления, проверка связи'.tr,
  };
}

/// Whether this Mac has a notched screen (see NotchBridge.hasNotch).
final _hasNotchProvider = FutureProvider<bool>((_) => NotchBridge.hasNotch());

/// Categories this device shows (no keyboard shortcuts on a phone).
List<_Cat> get _cats => [
  for (final c in _Cat.values)
    if (c != _Cat.keys || !(Platform.isAndroid || Platform.isIOS)) c,
];

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  _Cat _open = _Cat.general;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          // Wide: the list on the left, the open category on the right.
          if (box.maxWidth >= 900) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 300,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 8, 32),
                    children: [
                      const _Heading(),
                      for (final c in _cats)
                        _CatTile(
                          cat: c,
                          selected: c == _open,
                          onTap: () => setState(() => _open = c),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey(_open),
                    child: _CatBody(_open, wide: true),
                  ),
                ),
              ],
            );
          }
          return WideScroll(
            max: 720,
            builder: (context, side) => ListView(
              padding: EdgeInsets.fromLTRB(16 + side, 0, 16 + side, 32),
              children: [
                const _Heading(),
                for (final c in _cats)
                  _CatTile(
                    cat: c,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          backgroundColor: Colors.transparent,
                          appBar: AppBar(
                            backgroundColor: Colors.transparent,
                            scrolledUnderElevation: 0,
                          ),
                          body: _CatBody(c, wide: false),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 14),
    child: Text(
      'Настройки'.tr,
      style: const TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
      ),
    ),
  );
}

/// A category: coloured icon, name and what's inside.
class _CatTile extends StatelessWidget {
  const _CatTile({
    required this.cat,
    required this.onTap,
    this.selected = false,
  });

  final _Cat cat;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: selected
          ? Colors.white.withValues(alpha: 0.1)
          : Colors.white.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: cat.color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(cat.icon, color: cat.color, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cat.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      cat.hint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SegueColors.textDim,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: SegueColors.textDim,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

