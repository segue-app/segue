import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/settings/settings.dart';

/// Segue palette: soft graphite with a warm peach accent (or true black,
/// or night blue: [ThemePalette]). The accent is only the fallback; while
/// music plays the UI takes its colours from the artwork.
abstract final class SegueColors {
  static ThemePalette _palette = ThemePalette.graphite;
  static ThemePalette get palette => _palette;

  /// Set before the app is built (a change rebuilds it all).
  static void use(ThemePalette p) => _palette = p;

  static Color get ink => switch (_palette) {
    ThemePalette.graphite => const Color(0xFF111114),
    ThemePalette.amoled => const Color(0xFF000000),
    ThemePalette.midnight => const Color(0xFF0E1630),
  };
  static Color get surface => switch (_palette) {
    ThemePalette.graphite => const Color(0xFF1A1A1F),
    ThemePalette.amoled => const Color(0xFF0D0D0F),
    ThemePalette.midnight => const Color(0xFF17223F),
  };
  static Color get surfaceHigh => switch (_palette) {
    ThemePalette.graphite => const Color(0xFF232329),
    ThemePalette.amoled => const Color(0xFF17171A),
    ThemePalette.midnight => const Color(0xFF212D50),
  };
  static const line = Color(0x1FFFFFFF);
  static const text = Color(0xFFF4F1EC);
  static Color get textDim => switch (_palette) {
    ThemePalette.midnight => const Color(0xFF8E97B0),
    _ => const Color(0xFF9A979F),
  };
  static const accent = Color(0xFFFF9A76);

  /// Something went wrong / it worked: one red and one green everywhere.
  static const danger = Color(0xFFFF6B81);
  static const success = Color(0xFF5BD68A);

  /// Fills on the dark page: a hint, a control, a pressed or chosen one.
  static const fillLow = Color(0x0FFFFFFF);
  static const fill = Color(0x1AFFFFFF);
  static const fillHigh = Color(0x29FFFFFF);
}

/// The type scale: every text in the app is one of these (colour comes
/// from where it's used).
abstract final class SegueText {
  static const caption = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);
  static const small = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600);
  static const body = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
  static const bodyLarge = TextStyle(fontSize: 15, fontWeight: FontWeight.w700);
  static const title = TextStyle(fontSize: 17, fontWeight: FontWeight.w800);
  static const section = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.4,
  );

  /// The heading of a bottom sheet or dialog.
  static const sheet = TextStyle(fontSize: 22, fontWeight: FontWeight.w800);

  /// The big title at the top of a screen.
  static const screen = TextStyle(
    fontSize: 32,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.2,
  );
  static const hero = TextStyle(
    fontSize: 38,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.4,
  );
}

/// Corner radii: small parts, covers by size, cards, sheets.
abstract final class SegueRadius {
  static const xs = 6.0;
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 18.0;
  static const xl = 22.0;
  static const sheet = 28.0;

  /// A cover's corners grow with it (a 40 px thumbnail to a 300 px one).
  static double cover(double size) => (size * 0.2).clamp(sm, xl);
}

/// Where layouts change: a phone, a tablet or small window, a desktop.
abstract final class Breakpoints {
  static const compact = 600.0;
  static const wide = 900.0;
}

/// Shared motion values so every animation feels like the same app.
/// Android phones and Windows / Linux PCs vary a lot in GPU power (and
/// often render through slower GPU paths): there, live blurs
/// (frosted glass, blurred lyric lines) are swapped for flat tints and
/// the animated backgrounds run at 30 fps. Everything else is the same.
final bool lightEffects =
    Platform.isAndroid || Platform.isWindows || Platform.isLinux;

abstract final class SegueMotion {
  // Quick enough to feel instant, long enough to be seen: a press
  // answers in 150 ms, a panel settles in 280, a whole screen in 480.
  static const fast = Duration(milliseconds: 150);
  static const medium = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 480);
  static const ease = Curves.easeOutCubic;

  /// Slight overshoot, reads as a soft spring.
  static const spring = Cubic(0.34, 1.36, 0.64, 1);
}

const _pages = FadeForwardsPageTransitionsBuilder(
  backgroundColor: Colors.transparent,
);

/// Pages are see-through, over one background for the whole app (the
/// blurred cover in Liquid Glass). Left to itself the transition fills the
/// screen with the surface colour while it runs: the background blinked to
/// grey on every page opened and closed.
const seguePageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: _pages,
    TargetPlatform.iOS: _pages,
    TargetPlatform.macOS: _pages,
    TargetPlatform.windows: _pages,
    TargetPlatform.linux: _pages,
  },
);

ThemeData buildTheme({String font = 'Manrope'}) {
  final base = ThemeData(
    useMaterial3: true,
    // Only the family name crosses the package boundary: google_fonts is
    // built on the standalone material_ui package, not flutter/material.
    fontFamily: GoogleFonts.getFont(font).fontFamily,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: SegueColors.ink,
    splashFactory: InkSparkle.splashFactory,
    colorScheme: ColorScheme.dark(
      primary: SegueColors.accent,
      secondary: SegueColors.accent,
      surface: SegueColors.surface,
      onSurface: SegueColors.text,
      onPrimary: SegueColors.ink,
      // Left unset, the inverse colors fall back to onPrimary / onSurface /
      // surface: snack bar actions came out black on the dark bar.
      inversePrimary: SegueColors.accent,
      inverseSurface: SegueColors.surfaceHigh,
      onInverseSurface: SegueColors.text,
    ),
    pageTransitionsTheme: seguePageTransitions,
  );
  final text = base.textTheme.apply(
    bodyColor: SegueColors.text,
    displayColor: SegueColors.text,
  );
  return base.copyWith(
    textTheme: text,
    // Material 3 paints the thumb of an "on" switch in primaryContainer
    // when hovered or pressed, which here is the accent itself: the dark
    // knob vanished into the track under the cursor. It stays dark.
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? (states.contains(WidgetState.disabled)
                  ? SegueColors.ink.withValues(alpha: 0.6)
                  : SegueColors.ink)
            : null,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: SegueColors.surfaceHigh,
      contentTextStyle: text.bodyMedium?.copyWith(fontSize: 14, height: 1.3),
      insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      actionTextColor: SegueColors.accent,
      closeIconColor: SegueColors.textDim,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    // Sheets and dialogs: the same surface and corners everywhere.
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: SegueColors.surface,
      modalBackgroundColor: SegueColors.surface,
      showDragHandle: true,
      dragHandleColor: SegueColors.textDim.withValues(alpha: 0.5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SegueRadius.sheet),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: SegueColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SegueRadius.sheet),
      ),
      titleTextStyle: SegueText.sheet.copyWith(color: SegueColors.text),
    ),
    // The main action: the accent, dark text, a pill.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: SegueColors.accent,
        foregroundColor: SegueColors.ink,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        textStyle: SegueText.bodyLarge,
        shape: const StadiumBorder(),
      ),
    ),
    // Choices in a row (theme, skin, effects level): soft fills instead
    // of Material's outlined boxes.
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? SegueColors.accent
              : SegueColors.fillLow,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? SegueColors.textDim.withValues(alpha: 0.5)
              : s.contains(WidgetState.selected)
              ? SegueColors.ink
              : SegueColors.text,
        ),
        side: const WidgetStatePropertyAll(BorderSide(color: SegueColors.line)),
        textStyle: const WidgetStatePropertyAll(SegueText.body),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
        visualDensity: VisualDensity.comfortable,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SegueColors.surfaceHigh,
      hintStyle: TextStyle(color: SegueColors.textDim),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(color: SegueColors.line),
      ),
    ),
  );
}
