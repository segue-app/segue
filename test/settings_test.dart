import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segue/core/settings/settings.dart';
import 'package:segue/ui/theme/theme.dart';
import 'package:segue/ui/widgets/liquid_glass.dart';

/// Through JSON and back, as the settings are stored and synced.
AppSettings _again(AppSettings s) => AppSettings.fromJson(
  jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
);

void main() {
  test('every setting survives being stored and read back', () {
    const s = AppSettings(
      accentFromCover: false,
      accent: Color(0xFF6EA8FF),
      backdrop: BackdropStyle.calm,
      playerStyle: PlayerStyle.cover,
      skin: UiSkin.liquidGlass,
      backdropSpeed: 1.7,
      backdropIntensity: 0.6,
      font: 'Inter',
      language: 'en',
      lyricsSize: 33,
      wavyProgress: false,
      glass: false,
      reduceMotion: true,
      textScale: 1.15,
      lyricsStyle: LyricsStyle.rise,
      lyricsBlur: false,
      lyricsAlign: LyricsAlign.center,
      lyricsOffsetMs: -350,
      lyricsLift: false,
      depth3d: false,
      fadeSeconds: 8,
      lyricsTranslate: true,
      notchIsland: false,
      coverWallpaper: false,
      skipIntros: false,
      normalizeVolume: false,
      highQuality: false,
      offlineCache: false,
      matchTempo: false,
      desktopWidget: true,
      effects: EffectsLevel.saver,
      palette: ThemePalette.midnight,
      glassRefraction: false,
      glassLens: false,
      glassFrost: 0.8,
      haptics: false,
      alwaysOnTop: true,
      netProxy: 'me:pw@proxy.example:3128',
      ownMirrors: ['https://m.example'],
    );
    final back = _again(s);
    // Compared field by field through the JSON, so a field missing from
    // toJson or fromJson shows by name.
    expect(back.toJson(), s.toJson());
    expect(back.effects, EffectsLevel.saver);
    expect(back.palette, ThemePalette.midnight);
    expect(back.accent, const Color(0xFF6EA8FF));
    expect(back.ownMirrors, ['https://m.example']);
    expect(back.netProxy, 'me:pw@proxy.example:3128');
    // Every field the constructor knows is written: a new one forgotten
    // in toJson would be lost on the next launch.
    expect(s.toJson().keys.toSet(), containsAll(['effects', 'palette']));
    expect(
      s.toJson().length,
      const AppSettings(effects: EffectsLevel.max).toJson().length,
    );
  });

  test('old or broken stored settings fall back, one by one', () {
    final s = AppSettings.fromJson({
      'skin': 'chrome', // a look that no longer exists
      'font': 'Comic Sans', // not offered
      'palette': 42,
      'effects': 'ultra',
      'glassFrost': 7, // out of range
      'lyricsSize': 'big',
      'wavyProgress': 'yes',
      'reduceMotion': true, // a good one among the bad
    });
    const d = AppSettings();
    expect(s.skin, d.skin);
    expect(s.font, d.font);
    expect(s.palette, ThemePalette.graphite);
    expect(s.effects, isNull);
    expect(s.glassFrost, 1);
    expect(s.lyricsSize, d.lyricsSize);
    expect(s.wavyProgress, d.wavyProgress);
    expect(s.reduceMotion, isTrue);
  });

  test('settings from before the effects level start at the device\'s own', () {
    final s = AppSettings.fromJson({'skin': 'liquidGlass'});
    expect(s.effects, isNull);
    // Not chosen: not written either, so it can't travel to another device
    // as if it had been chosen there.
    expect(s.toJson().containsKey('effects'), isFalse);
    expect(
      s.effectsLevel,
      Platform.isMacOS || Platform.isIOS
          ? EffectsLevel.max
          : EffectsLevel.balanced,
    );
  });

  group('what each effects level draws', () {
    Fx at(EffectsLevel l, {bool refraction = true}) =>
        Fx.of(AppSettings(effects: l, glassRefraction: refraction));

    test('maximum: live blur everywhere, the light bends', () {
      final fx = at(EffectsLevel.max);
      expect(fx.blur, isTrue);
      expect(fx.refraction, isTrue);
      expect(fx.still, isFalse);
      // The switch for the bending is honoured.
      expect(at(EffectsLevel.max, refraction: false).refraction, isFalse);
    });

    test('balanced: blur only where the graphics handle it, no bending', () {
      final fx = at(EffectsLevel.balanced);
      expect(fx.blur, !lightEffects);
      expect(fx.refraction, isFalse);
      expect(fx.still, isFalse);
    });

    test('saver: flat, still, nothing costly even if switched on', () {
      final fx = at(EffectsLevel.saver);
      expect(fx.blur, isFalse);
      expect(fx.refraction, isFalse);
      expect(fx.still, isTrue);
    });

    test('glass frost: clear to milky', () {
      Fx frost(double f) => Fx.of(AppSettings(glassFrost: f));
      expect(frost(0).fill, closeTo(0.4, 1e-9));
      expect(frost(0.5).fill, closeTo(1, 1e-9));
      expect(frost(1).fill, closeTo(1.6, 1e-9));
    });
  });

  test('themes: each one has its own surfaces, text stays readable', () {
    final seen = <Color>{};
    for (final p in ThemePalette.values) {
      SegueColors.use(p);
      seen.add(SegueColors.ink);
      // Text and dim text on the background, at least WCAG AA for body
      // text and for large text respectively.
      expect(_contrast(SegueColors.text, SegueColors.ink), greaterThan(4.5));
      expect(_contrast(SegueColors.textDim, SegueColors.ink), greaterThan(3));
      expect(
        _contrast(SegueColors.textDim, SegueColors.surfaceHigh),
        greaterThan(3),
      );
    }
    SegueColors.use(ThemePalette.graphite);
    expect(seen, hasLength(ThemePalette.values.length));
    SegueColors.use(ThemePalette.amoled);
    expect(SegueColors.ink, const Color(0xFF000000));
    SegueColors.use(ThemePalette.graphite);
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
