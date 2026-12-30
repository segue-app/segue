import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screens/album_screen.dart';
import 'screens/artist_screen.dart';

import 'package:segue_core/l10n.dart';

import '../core/catalog/catalog.dart';

import 'package:segue_core/track.dart';

import 'widgets/toast.dart';

/// Opens pages inside the current tab from anywhere (track menus, the
/// full-screen player). The shell plugs its navigator in.
abstract final class AppNav {
  static void Function(Route<void> route)? pushInTab;

  static void push(Route<void> route) => pushInTab?.call(route);

  static void album(int id) => push(AlbumScreen.route(id));

  /// Finds the album a song is on (Deezer) and opens it.
  static Future<void> albumOfTrack(
    BuildContext context,
    WidgetRef ref,
    Track t,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final id = await ref
          .read(catalogProvider)
          .albumOf(t.artist, t.displayTitle, length: t.duration);
      if (id == null) {
        messenger?.showSnackBar(segueToast('Не нашёл альбом этого трека'.tr));
        return;
      }
      album(id);
    } catch (_) {
      messenger?.showSnackBar(segueToast('Каталог сейчас недоступен'.tr));
    }
  }

  /// Finds the artist by name (the first one of "A, B" / "A & B") on Deezer.
  static Future<void> artistByName(
    BuildContext context,
    WidgetRef ref,
    String name,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final artist = await ref.read(catalogProvider).findArtist(name);
      if (artist == null) {
        messenger?.showSnackBar(
          SnackBar(content: Text('Не нашёл исполнителя «{0}»'.trArgs([name]))),
        );
        return;
      }
      push(ArtistScreen.route(artist.id));
    } catch (_) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Каталог сейчас недоступен'.tr)),
      );
    }
  }
}
