import 'dart:convert';
import 'dart:io';

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/library.dart';

enum BackdropStyle { living, calm, plain }

/// How the full player looks: Segue's own (cover in a card over the
/// living backdrop) or the cover filling the top of the screen.
enum PlayerStyle { classic, cover }

/// The look of the app's panels: Segue's own, or Liquid Glass (clear
/// glass with a bright rim that bends the light at its edges; the mini
/// player and the bars float over the page).
enum UiSkin { segue, liquidGlass }

/// How the sung line lights up.
enum LyricsStyle {
  /// Light sweeps through each word as it's sung (karaoke).
  sweep,

  /// Each word pops in when its turn comes.
  pop,

  /// The whole line lights up at once.
  line,

  /// Every word lights letter by letter, each letter rising as the light
  /// reaches it and settling behind it.
  wave,

  /// Words yet to come are out of focus and come into it as they're sung.
  focus,

  /// Words yet to come wait a little lower and faint, and rise into place
  /// as they're sung.
  rise,
}

enum LyricsAlign { left, center }

/// How much the device draws: the costly effects (live blur under the
/// glass, the light bending at its rim, glows) on, some or none.
enum EffectsLevel {
  /// Everything, also on phones and PCs where it's off by default.
  max,

  /// Live blur where the graphics handle it well (Apple devices), no
  /// bending of the light.
  balanced,

  /// Flat panes, still backgrounds, no glows: the battery lasts longest.
  saver,
}

/// The colours of the app's own surfaces (the cover tints them anyway).
enum ThemePalette {
  /// Soft graphite, Segue's own.
  graphite,

  /// True black: on OLED phones the black pixels are off.
  amoled,

  /// Deep night blue.
  midnight,
}

/// Look-and-feel options, stored on this device.
@immutable
class AppSettings {
  const AppSettings({
    this.accentFromCover = true,
    this.accent = const Color(0xFFFF9A76),
    this.backdrop = BackdropStyle.living,
    this.playerStyle = PlayerStyle.classic,
    this.skin = UiSkin.segue,
    this.backdropSpeed = 1,
    this.backdropIntensity = 1,
    this.font = 'Manrope',
    this.language = 'system',
    this.lyricsSize = 28,
    this.wavyProgress = true,
    this.glass = true,
    this.reduceMotion = false,
    this.textScale = 1,
    this.lyricsStyle = LyricsStyle.sweep,
    this.lyricsBlur = true,
    this.lyricsAlign = LyricsAlign.left,
    this.lyricsOffsetMs = 0,
    this.lyricsLift = true,
    this.depth3d = true,
    this.fadeSeconds = 0,
    this.lyricsTranslate = false,
    this.notchIsland = true,
    this.coverWallpaper = true,
    this.skipIntros = true,
    this.normalizeVolume = true,
    this.highQuality = true,
    this.offlineCache = true,
    this.matchTempo = true,
    this.desktopWidget = false,
    this.effects,
    this.palette = ThemePalette.graphite,
    this.glassRefraction = true,
    this.glassLens = true,
    this.glassFrost = 0.5,
    this.haptics = true,
    this.alwaysOnTop = false,
    this.netProxy = '',
    this.ownMirrors = const [],
  });

  /// Take the accent colour from the playing track's cover.
  final bool accentFromCover;
  final Color accent;
  final BackdropStyle backdrop;
  final PlayerStyle playerStyle;
  final UiSkin skin;

  /// 0.2 … 2.5, multiplies the backdrop's motion.
  final double backdropSpeed;

  /// 0.4 … 1.4, how bright the colour clouds are.
  final double backdropIntensity;
  final String font;

  /// Interface language: a code from L10n.languages, or 'system'.
  final String language;
  final double lyricsSize;
  final bool wavyProgress;
  final bool glass;
  final bool reduceMotion;
  final double textScale;

  final LyricsStyle lyricsStyle;

  /// Soft blur on lines away from the current one (depth of field).
  final bool lyricsBlur;

  final LyricsAlign lyricsAlign;

  /// Shift lyrics earlier (−) or later (+) when they run off the song.
  final int lyricsOffsetMs;

  /// The word being sung lifts slightly.
  final bool lyricsLift;

  /// Perspective: panels turned toward the centre and lyrics lines
  /// curving away like a wheel.
  final bool depth3d;

  /// Seconds of fade between tracks (0 = off).
  final double fadeSeconds;

  /// Show a translation under each lyrics line.
  final bool lyricsTranslate;

  /// MacBooks: now playing around the camera notch.
  final bool notchIsland;

  /// Liquid Glass: the blurred cover of the song behind every page, the
  /// glass lying on it.
  final bool coverWallpaper;

  /// Skip spoken intros / end skits of music videos (SponsorBlock).
  final bool skipIntros;

  /// Even out loudness between tracks.
  final bool normalizeVolume;

  /// YouTube in Opus (~130–160 kbps, sounds like AAC ~180) instead of
  /// AAC 128. About the same traffic.
  final bool highQuality;

  /// Keep recently played tracks on the device: instant start, offline.
  final bool offlineCache;

  /// Mixes bring the next song to the current tempo, like a DJ.
  final bool matchTempo;

  /// macOS: a now-playing card on the desktop.
  final bool desktopWidget;

  /// Chosen on this device; null until chosen ([effectsLevel] gives the
  /// device's own default).
  final EffectsLevel? effects;

  /// Apple devices draw live blurs well; Android phones and Windows /
  /// Linux PCs vary a lot, so they start in the middle.
  EffectsLevel get effectsLevel =>
      effects ??
      (Platform.isMacOS || Platform.isIOS
          ? EffectsLevel.max
          : EffectsLevel.balanced);

  final ThemePalette palette;

  /// Liquid Glass: the light bends at the rim of the panes.
  final bool glassRefraction;

  /// Liquid Glass: the chosen tab sits in a lens of its own.
  final bool glassLens;

  /// Liquid Glass: 0 clear … 1 frosted (how milky the panes are).
  final double glassFrost;

  /// Phones: a light tap under the finger on play, skip and like.
  final bool haptics;

  /// PCs: the window stays above the others.
  final bool alwaysOnTop;

  /// The user's own HTTP proxy ("host:port", maybe with a login), for
  /// networks where a source is blocked; '' for none. Per device: each
  /// network needs its own.
  final String netProxy;

  /// The user's own YouTube mirrors (Piped or Invidious addresses), asked
  /// before the public ones.
  final List<String> ownMirrors;

  static const fonts = [
    'Manrope',
    'Inter',
    'Golos Text',
    'Montserrat',
    'Unbounded',
    'Nunito',
  ];
  static const accents = [
    Color(0xFFFF9A76),
    Color(0xFFFF6B81),
    Color(0xFFB98CFF),
    Color(0xFF6EA8FF),
    Color(0xFF4FD1C5),
    Color(0xFF7EE081),
    Color(0xFFFFD166),
    Color(0xFFF4F1EC),
  ];

  AppSettings copyWith({
    bool? accentFromCover,
    Color? accent,
    BackdropStyle? backdrop,
    PlayerStyle? playerStyle,
    UiSkin? skin,
    double? backdropSpeed,
    double? backdropIntensity,
    String? font,
    String? language,
    double? lyricsSize,
    bool? wavyProgress,
    bool? glass,
    bool? reduceMotion,
    double? textScale,
    LyricsStyle? lyricsStyle,
    bool? lyricsBlur,
    LyricsAlign? lyricsAlign,
    int? lyricsOffsetMs,
    bool? lyricsLift,
    bool? depth3d,
    double? fadeSeconds,
    bool? lyricsTranslate,
    bool? notchIsland,
    bool? coverWallpaper,
    bool? skipIntros,
    bool? normalizeVolume,
    bool? highQuality,
    bool? offlineCache,
    bool? matchTempo,
    bool? desktopWidget,
    EffectsLevel? effects,
    ThemePalette? palette,
    bool? glassRefraction,
    bool? glassLens,
    double? glassFrost,
    bool? haptics,
    bool? alwaysOnTop,
    String? netProxy,
    List<String>? ownMirrors,
  }) => AppSettings(
    accentFromCover: accentFromCover ?? this.accentFromCover,
    accent: accent ?? this.accent,
    backdrop: backdrop ?? this.backdrop,
    playerStyle: playerStyle ?? this.playerStyle,
    skin: skin ?? this.skin,
    backdropSpeed: backdropSpeed ?? this.backdropSpeed,
    backdropIntensity: backdropIntensity ?? this.backdropIntensity,
    font: font ?? this.font,
    language: language ?? this.language,
    lyricsSize: lyricsSize ?? this.lyricsSize,
    wavyProgress: wavyProgress ?? this.wavyProgress,
    glass: glass ?? this.glass,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    textScale: textScale ?? this.textScale,
    lyricsStyle: lyricsStyle ?? this.lyricsStyle,
    lyricsBlur: lyricsBlur ?? this.lyricsBlur,
    lyricsAlign: lyricsAlign ?? this.lyricsAlign,
    lyricsOffsetMs: lyricsOffsetMs ?? this.lyricsOffsetMs,
    lyricsLift: lyricsLift ?? this.lyricsLift,
    depth3d: depth3d ?? this.depth3d,
    fadeSeconds: fadeSeconds ?? this.fadeSeconds,
    lyricsTranslate: lyricsTranslate ?? this.lyricsTranslate,
    notchIsland: notchIsland ?? this.notchIsland,
    coverWallpaper: coverWallpaper ?? this.coverWallpaper,
    skipIntros: skipIntros ?? this.skipIntros,
    normalizeVolume: normalizeVolume ?? this.normalizeVolume,
    highQuality: highQuality ?? this.highQuality,
    offlineCache: offlineCache ?? this.offlineCache,
    matchTempo: matchTempo ?? this.matchTempo,
    desktopWidget: desktopWidget ?? this.desktopWidget,
    effects: effects ?? this.effects,
    palette: palette ?? this.palette,
    glassRefraction: glassRefraction ?? this.glassRefraction,
    glassLens: glassLens ?? this.glassLens,
    glassFrost: glassFrost ?? this.glassFrost,
    haptics: haptics ?? this.haptics,
    alwaysOnTop: alwaysOnTop ?? this.alwaysOnTop,
    netProxy: netProxy ?? this.netProxy,
    ownMirrors: ownMirrors ?? this.ownMirrors,
  );

  Map<String, Object> toJson() => {
    'accentFromCover': accentFromCover,
    'accent': accent.toARGB32(),
    'backdrop': backdrop.name,
    'playerStyle': playerStyle.name,
    'skin': skin.name,
    'backdropSpeed': backdropSpeed,
    'backdropIntensity': backdropIntensity,
    'font': font,
    'language': language,
    'lyricsSize': lyricsSize,
    'wavyProgress': wavyProgress,
    'glass': glass,
    'reduceMotion': reduceMotion,
    'textScale': textScale,
    'lyricsStyle': lyricsStyle.name,
    'lyricsBlur': lyricsBlur,
    'lyricsAlign': lyricsAlign.name,
    'lyricsOffsetMs': lyricsOffsetMs,
    'lyricsLift': lyricsLift,
    'depth3d': depth3d,
    'fadeSeconds': fadeSeconds,
    'lyricsTranslate': lyricsTranslate,
    'notchIsland': notchIsland,
    'coverWallpaper': coverWallpaper,
    'skipIntros': skipIntros,
    'normalizeVolume': normalizeVolume,
    'highQuality': highQuality,
    'offlineCache': offlineCache,
    'matchTempo': matchTempo,
    'desktopWidget': desktopWidget,
    'effects': ?effects?.name,
    'palette': palette.name,
    'glassRefraction': glassRefraction,
    'glassLens': glassLens,
    'glassFrost': glassFrost,
    'haptics': haptics,
    'alwaysOnTop': alwaysOnTop,
    'netProxy': netProxy,
    'ownMirrors': ownMirrors,
  };

  factory AppSettings.fromJson(Map<String, dynamic> j) {
    const d = AppSettings();
    T pick<T>(String k, T fallback) => j[k] is T ? j[k] as T : fallback;
    // A value of the wrong kind (another version's, or hand-edited)
    // falls back on its own instead of losing every setting.
    double num_(String k, double fallback) =>
        j[k] is num ? (j[k] as num).toDouble() : fallback;
    return AppSettings(
      accentFromCover: pick('accentFromCover', d.accentFromCover),
      accent: j['accent'] is int ? Color(j['accent'] as int) : d.accent,
      backdrop: BackdropStyle.values.asNameMap()[j['backdrop']] ?? d.backdrop,
      playerStyle:
          PlayerStyle.values.asNameMap()[j['playerStyle']] ?? d.playerStyle,
      skin: UiSkin.values.asNameMap()[j['skin']] ?? d.skin,
      backdropSpeed: num_('backdropSpeed', d.backdropSpeed),
      backdropIntensity: num_('backdropIntensity', d.backdropIntensity),
      font: fonts.contains(j['font']) ? j['font'] as String : d.font,
      language: j['language'] is String ? j['language'] as String : d.language,
      lyricsSize: num_('lyricsSize', d.lyricsSize),
      wavyProgress: pick('wavyProgress', d.wavyProgress),
      glass: pick('glass', d.glass),
      reduceMotion: pick('reduceMotion', d.reduceMotion),
      textScale: num_('textScale', d.textScale),
      lyricsStyle:
          LyricsStyle.values.asNameMap()[j['lyricsStyle']] ?? d.lyricsStyle,
      lyricsBlur: pick('lyricsBlur', d.lyricsBlur),
      lyricsAlign:
          LyricsAlign.values.asNameMap()[j['lyricsAlign']] ?? d.lyricsAlign,
      lyricsOffsetMs: j['lyricsOffsetMs'] is num
          ? (j['lyricsOffsetMs'] as num).round()
          : d.lyricsOffsetMs,
      lyricsLift: pick('lyricsLift', d.lyricsLift),
      depth3d: pick('depth3d', d.depth3d),
      fadeSeconds: num_('fadeSeconds', d.fadeSeconds),
      lyricsTranslate: pick('lyricsTranslate', d.lyricsTranslate),
      notchIsland: pick('notchIsland', d.notchIsland),
      coverWallpaper: pick('coverWallpaper', d.coverWallpaper),
      skipIntros: pick('skipIntros', d.skipIntros),
      normalizeVolume: pick('normalizeVolume', d.normalizeVolume),
      highQuality: pick('highQuality', d.highQuality),
      offlineCache: pick('offlineCache', d.offlineCache),
      matchTempo: pick('matchTempo', d.matchTempo),
      desktopWidget: pick('desktopWidget', d.desktopWidget),
      effects: EffectsLevel.values.asNameMap()[j['effects']],
      palette: ThemePalette.values.asNameMap()[j['palette']] ?? d.palette,
      glassRefraction: pick('glassRefraction', d.glassRefraction),
      glassLens: pick('glassLens', d.glassLens),
      glassFrost: num_('glassFrost', d.glassFrost).clamp(0.0, 1.0),
      haptics: pick('haptics', d.haptics),
      alwaysOnTop: pick('alwaysOnTop', d.alwaysOnTop),
      netProxy: pick('netProxy', d.netProxy),
      ownMirrors: j['ownMirrors'] is List
          ? [
              for (final m in j['ownMirrors'] as List)
                if (m is String && m.isNotEmpty) m,
            ]
          : d.ownMirrors,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  static const _key = 'appearance';

  @override
  AppSettings build() {
    final raw = ref.read(libraryProvider).getMeta(_key);
    if (raw == null) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppSettings();
    }
  }

  void update(AppSettings Function(AppSettings s) change) {
    state = change(state);
    ref.read(libraryProvider)
      ..setMeta(_key, jsonEncode(state.toJson()))
      ..touchPrefs();
  }

  void reset() => update((_) => const AppSettings());
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
