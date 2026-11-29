import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_visibility.dart';
import 'package:segue_core/l10n.dart';
import '../core/settings/settings.dart';
import '../ui/screens/shell.dart';
import '../ui/theme/theme.dart';

class SegueApp extends ConsumerWidget {
  const SegueApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    L10n.use(
      settings.language,
      WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    );
    return MaterialApp(
      // A new language rebuilds everything from the top.
      key: ValueKey(L10n.code),
      title: 'Segue',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(font: settings.font),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(settings.textScale),
            disableAnimations: settings.reduceMotion || mq.disableAnimations,
          ),
          // Full screen on macOS: room for the menu bar and title strip
          // while they're slid down over the top.
          child: ValueListenableBuilder<double>(
            valueListenable: AppVisibility.topCover,
            builder: (_, top, child) => ColoredBox(
              color: const Color(0xFF000000),
              child: Padding(
                padding: EdgeInsets.only(top: top),
                child: child,
              ),
            ),
            child: child!,
          ),
        );
      },
      home: const Shell(),
    );
  }
}
