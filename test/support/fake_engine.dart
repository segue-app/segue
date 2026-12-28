import 'dart:async';

import 'package:media_kit/media_kit.dart';

/// Stands in for mpv under the real [SegueAudioHandler]: remembers what it
/// was told (opened files, volume, seeks), and plays time forward only
/// when the test says so, reporting positions and the end of a file the
/// way mpv does.
class FakeEngine extends PlatformPlayer {
  FakeEngine() : super(configuration: const PlayerConfiguration());

  /// Every engine made, in order: [0] is the main player, then the mix's
  /// second one if it was made.
  static final made = <FakeEngine>[];

  static FakeEngine create() {
    final e = FakeEngine();
    made.add(e);
    return e;
  }

  /// URIs opened, in order (a playlist counts its first entry).
  final opened = <String>[];

  /// Length each opened file reports (default 3 minutes).
  static Duration Function(String uri) lengthOf = (_) =>
      const Duration(minutes: 3);

  final volumes = <double>[];

  /// Every volume set, with when (since [clock] started): mixes are
  /// judged by how the two players' volumes move together.
  final volumeLog = <(Duration, double)>[];
  static final clock = Stopwatch()..start();

  /// Plays in real time while playing (for mixes, which wait on the
  /// positions of two players at once); otherwise only [advance] moves.
  static bool realtime = false;
  Timer? _ticker;
  final seeks = <Duration>[];
  int stops = 0;

  String? get now => state.playlist.medias.isEmpty
      ? null
      : state.playlist.medias[state.playlist.index].uri;

  void _set(PlayerState s) => state = s;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final medias = playable is Playlist ? playable.medias : [playable as Media];
    final first = medias.first;
    opened.add(first.uri);
    final pl = Playlist(medias);
    final len = lengthOf(first.uri);
    _set(
      state.copyWith(
        playlist: pl,
        playing: play,
        completed: false,
        position: first.start ?? Duration.zero,
        duration: len,
      ),
    );
    playlistController.add(pl);
    completedController.add(false);
    positionController.add(state.position);
    playingController.add(play);
    // mpv learns the length a moment after opening, not during open.
    Timer(const Duration(milliseconds: 15), () => durationController.add(len));
    _tick();
  }

  void _tick() {
    if (!realtime || _ticker != null) return;
    const step = Duration(milliseconds: 20);
    _ticker = Timer.periodic(step, (_) {
      if (!state.playing) return;
      final len = state.duration;
      var pos = state.position + step * state.rate;
      final ended = len > Duration.zero && pos >= len;
      if (ended) pos = len;
      _set(state.copyWith(position: pos));
      positionController.add(pos);
      if (ended) finish();
    });
  }

  @override
  Future<void> play() async {
    _set(state.copyWith(playing: true));
    playingController.add(true);
    _tick();
  }

  @override
  Future<void> pause() async {
    _set(state.copyWith(playing: false));
    playingController.add(false);
  }

  @override
  Future<void> playOrPause() => state.playing ? pause() : play();

  @override
  Future<void> stop() async {
    stops++;
    _set(
      state.copyWith(
        playing: false,
        playlist: const Playlist([]),
        position: Duration.zero,
      ),
    );
    playingController.add(false);
  }

  @override
  Future<void> seek(Duration duration) async {
    seeks.add(duration);
    _set(state.copyWith(position: duration));
    positionController.add(duration);
  }

  @override
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
    volumeLog.add((clock.elapsed, volume));
    _set(state.copyWith(volume: volume));
    volumeController.add(volume);
  }

  @override
  Future<void> setRate(double rate) async {
    _set(state.copyWith(rate: rate));
    rateController.add(rate);
  }

  @override
  Future<void> setPitch(double pitch) async {
    _set(state.copyWith(pitch: pitch));
    pitchController.add(pitch);
  }

  @override
  Future<void> setAudioDevice(AudioDevice audioDevice) async {}

  /// The next song queued in mpv for a gapless start.
  @override
  Future<void> add(Media media) async {
    final pl = Playlist([
      ...state.playlist.medias,
      media,
    ], index: state.playlist.index);
    _set(state.copyWith(playlist: pl));
    playlistController.add(pl);
  }

  @override
  Future<void> remove(int index) async {
    final m = [...state.playlist.medias]..removeAt(index);
    var at = state.playlist.index;
    // An entry before the one playing goes: it moves up one, as in mpv.
    if (index < at) at--;
    final pl = Playlist(m, index: m.isEmpty ? 0 : at.clamp(0, m.length - 1));
    _set(state.copyWith(playlist: pl));
    playlistController.add(pl);
  }

  @override
  Future<void> next() async {
    final pl = state.playlist;
    if (pl.index + 1 >= pl.medias.length) return;
    final np = Playlist(pl.medias, index: pl.index + 1);
    opened.add(np.medias[np.index].uri);
    _set(state.copyWith(playlist: np, position: Duration.zero));
    playlistController.add(np);
    positionController.add(Duration.zero);
  }

  @override
  Future<void> dispose() async {
    _ticker?.cancel();
    await super.dispose();
  }

  /// Stops the real-time clock (end of a test).
  void halt() => _ticker?.cancel();

  /// Plays [by] forward in steps, as mpv reports: positions, then the end
  /// of the file once its length is reached.
  Future<void> advance(
    Duration by, {
    Duration step = const Duration(milliseconds: 250),
  }) async {
    var left = by;
    while (left > Duration.zero && state.playing) {
      final d = left < step ? left : step;
      left -= d;
      var pos = state.position + d;
      final len = state.duration;
      final ended = len > Duration.zero && pos >= len;
      if (ended) pos = len;
      _set(state.copyWith(position: pos));
      positionController.add(pos);
      await Future<void>.delayed(Duration.zero);
      if (ended) {
        finish();
        await Future<void>.delayed(Duration.zero);
        return;
      }
    }
  }

  /// The file played to its end. With the next song queued (gapless),
  /// mpv goes straight on to it, as here.
  void finish() {
    final pl = state.playlist;
    if (pl.index + 1 < pl.medias.length) {
      final np = Playlist(pl.medias, index: pl.index + 1);
      opened.add(np.medias[np.index].uri);
      final len = lengthOf(np.medias[np.index].uri);
      _set(
        state.copyWith(playlist: np, position: Duration.zero, duration: len),
      );
      playlistController.add(np);
      durationController.add(len);
      positionController.add(Duration.zero);
      return;
    }
    _set(state.copyWith(completed: true, playing: false));
    completedController.add(true);
    playingController.add(false);
  }
}
