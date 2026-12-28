import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:segue/core/player/player_handler.dart';
import 'package:segue_core/track.dart';
import 'package:segue_sources/music_source.dart';

import 'support/fake_engine.dart';

/// A source whose songs are files at made-up addresses.
class _Source implements MusicSource {
  final resolved = <String>[];

  @override
  SourceKind get kind => SourceKind.youtube;

  @override
  String get label => 'test';

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async => [];

  /// Songs that won't play here, and why.
  final locked = <String, Why>{};

  @override
  Future<StreamInfo> resolveStream(Track track) async {
    resolved.add(track.id);
    final why = locked[track.id];
    if (why != null) throw Unplayable(why, 'test');
    return StreamInfo(Uri.parse('https://audio.test/${track.id}.m4a'));
  }
}

Track _t(String id) =>
    Track(id: id, source: SourceKind.youtube, title: 'Song $id', artist: 'A');

/// Lets the handler's own async work (resolve, open) finish.
Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// The handler ignores "the file ended" for half a second after opening
/// one (mpv's own "not ended" from opening comes first): a song is let
/// run past that before it's played to its end.
Future<void> _loaded() async {
  await _settle();
  await Future<void>.delayed(const Duration(milliseconds: 600));
}

void main() {
  late _Source source;
  late SegueAudioHandler player;
  FakeEngine engine() => FakeEngine.made.first;
  String? playing() => engine().now?.split('/').last.replaceAll('.m4a', '');

  setUp(() {
    FakeEngine.made.clear();
    FakeEngine.lengthOf = (_) => const Duration(minutes: 3);
    source = _Source();
    player = SegueAudioHandler({
      SourceKind.youtube: source,
    }, engine: FakeEngine.create);
  });

  test('plays the tapped song of a list, and the queue is that list', () async {
    await player.playList([_t('a'), _t('b'), _t('c')], 1);
    await _settle();
    expect(playing(), 'b');
    expect(engine().state.playing, isTrue);
    expect(player.current!.id, 'b');
    expect(player.tracks.map((t) => t.id), ['a', 'b', 'c']);
    expect(player.mediaItem.value!.title, 'Song b');
  });

  test('next and previous move along the queue', () async {
    await player.playList([_t('a'), _t('b'), _t('c')], 0);
    await _settle();
    await player.skipToNext();
    await _settle();
    expect(playing(), 'b');
    await player.skipToNext();
    await _settle();
    expect(playing(), 'c');
    await player.skipToPrevious();
    await _settle();
    expect(playing(), 'b');
    expect(player.index, 1);
  });

  test('previous a while into a song starts it over', () async {
    await player.playList([_t('a'), _t('b')], 1);
    await _settle();
    await engine().advance(const Duration(seconds: 20));
    await player.skipToPrevious();
    await _settle();
    expect(playing(), 'b', reason: 'same song');
    expect(engine().seeks.last, Duration.zero);
  });

  test('a song that ends goes on to the next by itself', () async {
    FakeEngine.lengthOf = (_) => const Duration(seconds: 5);
    await player.playList([_t('a'), _t('b')], 0);
    await _loaded();
    await engine().advance(const Duration(seconds: 6));
    await _settle();
    expect(playing(), 'b');
    expect(player.index, 1);
  });

  test('add next puts a song right after the one playing', () async {
    await player.playList([_t('a'), _t('b'), _t('c')], 0);
    await _settle();
    await player.addNext(_t('x'));
    expect(player.tracks.map((t) => t.id), ['a', 'x', 'b', 'c']);
    await player.skipToNext();
    await _settle();
    expect(playing(), 'x');
  });

  test('sleep "until the end of this song" stops there, paused', () async {
    FakeEngine.lengthOf = (_) => const Duration(seconds: 5);
    await player.playList([_t('a'), _t('b')], 0);
    await _loaded();
    player.setSleepTimer(null, endOfTrack: true);
    await engine().advance(const Duration(seconds: 6));
    await _settle();
    // Still on the same song, not playing, the timer used up.
    expect(player.current!.id, 'a');
    expect(engine().opened.where((u) => u.contains('/b.')), isEmpty);
    expect(engine().state.playing, isFalse);
    expect(player.sleepAfterTrack.value, isFalse);
  });

  test(
    'a song locked in this country: said so, and the next one plays',
    () async {
      source.locked['b'] = Why.region;
      final told = <({Track track, Why? why, bool stopped})>[];
      final sub = player.unplayable.stream.listen(told.add);
      addTearDown(sub.cancel);
      await player.playList([_t('b'), _t('c')], 0);
      await _settle();
      expect(told.single.track.id, 'b');
      expect(told.single.why, Why.region);
      expect(
        SegueAudioHandler.unplayableText(told.single.track, told.single.why),
        contains('стране'),
      );
      // The queue doesn't stop on it.
      expect(playing(), 'c');
    },
  );

  test('offline: stops after a few, said once, not the whole queue', () async {
    for (final id in ['a', 'b', 'c', 'd', 'e', 'f']) {
      source.locked[id] = Why.unreachable;
    }
    final told = <({Track track, Why? why, bool stopped})>[];
    final sub = player.unplayable.stream.listen(told.add);
    addTearDown(sub.cancel);
    await player.playList([for (final id in 'abcdef'.split('')) _t(id)], 0);
    await _settle();
    // Two tries, not six; one note for the first, one for stopping.
    // (each tried twice: once more with a fresh link)
    expect(source.resolved.toSet(), {'a', 'b'});
    expect(told.map((e) => e.stopped), [false, true]);
    expect(player.current!.id, 'b');
    expect(engine().state.playing, isFalse);
  });

  test('one broken song among good ones is skipped as before', () async {
    source.locked['b'] = Why.removed;
    await player.playList([_t('a'), _t('b'), _t('c')], 1);
    await _settle();
    expect(playing(), 'c');
  });

  test('pause and play reach the engine and what the system shows', () async {
    await player.playList([_t('a')], 0);
    await _settle();
    await player.pause();
    await _settle();
    expect(engine().state.playing, isFalse);
    expect(player.playbackState.value.playing, isFalse);
    await player.play();
    await _settle();
    expect(engine().state.playing, isTrue);
    expect(player.playbackState.value.playing, isTrue);
  });

  group('crossfade', () {
    setUp(() {
      FakeEngine.realtime = true;
      FakeEngine.lengthOf = (_) => const Duration(seconds: 40);
      player.fadeSeconds = 3;
    });
    tearDown(() {
      for (final e in FakeEngine.made) {
        e.halt();
      }
      FakeEngine.realtime = false;
    });

    /// Waits (real time) until [ok], or fails after [limit].
    Future<void> until(
      bool Function() ok, {
      Duration limit = const Duration(seconds: 20),
      String what = '',
    }) async {
      final sw = Stopwatch()..start();
      while (!ok()) {
        if (sw.elapsed > limit) fail('timed out waiting for $what');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    /// The gain an mpv volume stands for (see Gain.mpvVolume).
    double gain(double v) => math.pow(v / 100, 3).toDouble();

    Future<void> mixIntoB() async {
      await player.playList([_t('a'), _t('b'), _t('c')], 0);
      await _loaded();
      // 8 s left: inside the fade + 6 s the mix needs to get ready.
      await player.seek(const Duration(seconds: 32));
      await until(() => FakeEngine.made.length > 1, what: 'the second player');
    }

    test('hands the old song over and fades into the next', () async {
      await mixIntoB();
      final tail = FakeEngine.made[1];
      await until(() => tail.opened.isNotEmpty, what: 'the old song on it');
      // The second player takes over the old song where it is.
      expect(tail.opened.single, endsWith('/a.m4a'));
      await until(
        () => engine().opened.last.endsWith('/b.m4a'),
        what: 'the next song on the main player',
      );
      final bAt = FakeEngine.clock.elapsed;
      expect(player.current!.id, 'b');
      // The fade runs out and the second player stops.
      await until(() => tail.stops > 0, what: 'the old song to stop');
      expect(engine().state.playing, isTrue);
      expect(engine().now, endsWith('/b.m4a'));

      // While both sound, the two songs together stay as loud as one:
      // equal power, no dip and no doubling.
      final events = [
        for (final e in engine().volumeLog)
          if (e.$1 >= bAt) (e.$1, 'main', e.$2),
        for (final e in tail.volumeLog)
          if (e.$1 >= bAt) (e.$1, 'tail', e.$2),
      ]..sort((x, y) => x.$1.compareTo(y.$1));
      double? m, t;
      var checked = 0;
      for (final (_, who, v) in events) {
        who == 'main' ? m = v : t = v;
        if (m == null || t == null) continue;
        final power = math.pow(gain(m), 2) + math.pow(gain(t), 2);
        expect(power, inInclusiveRange(0.8, 1.2), reason: 'main $m tail $t');
        checked++;
      }
      expect(checked, greaterThan(20), reason: 'the fade was seen');

      // After it, the new song plays at full volume, reached gently (the
      // old bug: a jump in loudness at the end of a crossfade).
      final mainVols = [
        for (final e in engine().volumeLog)
          if (e.$1 >= bAt) e.$2,
      ];
      expect(mainVols.last, closeTo(100, 0.5));
      for (var i = 1; i < mainVols.length; i++) {
        expect(
          mainVols[i] - mainVols[i - 1],
          lessThan(35),
          reason: 'step ${i - 1}→$i: ${mainVols[i - 1]} → ${mainVols[i]}',
        );
      }
    }, timeout: const Timeout(Duration(seconds: 45)));

    test(
      'a skip while the volume moves across: the next song is heard',
      () async {
        await mixIntoB();
        final tail = FakeEngine.made[1];
        // The hand-over has begun: the second player is being turned up.
        await until(
          () => tail.volumes.any((v) => v > 0),
          what: 'the hand-over',
        );
        await player.skipToNext();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(engine().volumes.last, closeTo(100, 0.5));
      },
      timeout: const Timeout(Duration(seconds: 45)),
    );

    test('a skip in the middle of a mix ends it at once', () async {
      await mixIntoB();
      final tail = FakeEngine.made[1];
      await until(
        () => engine().opened.last.endsWith('/b.m4a'),
        what: 'the next song on the main player',
      );
      await player.skipToNext();
      await _settle();
      await until(() => engine().opened.last.endsWith('/c.m4a'), what: 'c');
      // The old song doesn't play on under the new one.
      expect(tail.stops, greaterThan(0));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(engine().volumes.last, closeTo(100, 0.5));
    }, timeout: const Timeout(Duration(seconds: 45)));
  });
}
