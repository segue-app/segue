import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:macos_secure_bookmarks/macos_secure_bookmarks.dart';
import 'package:path_provider/path_provider.dart';

import '../library/library_store.dart';

import 'package:segue_core/track.dart';
import 'package:segue_sources/music_source.dart';

import 'package:segue_core/l10n.dart';

const audioExtensions = {
  'mp3',
  'flac',
  'm4a',
  'aac',
  'ogg',
  'opus',
  'wav',
  'aiff',
  'aif',
  'alac',
  'wma',
};

/// The user's own music: folders they add, indexed with tags and covers.
class LocalLibrary {
  LocalLibrary(this.library, {Directory? coversDir}) : _covers = coversDir;

  final LibraryStore library;

  /// Folder being scanned and how far along (0..1); null when idle.
  final scanning = ValueNotifier<({String folder, double progress})?>(null);

  Directory? _covers;

  /// Finds an album cover online for a file without one (set in
  /// bootstrap): artist ('' when unknown), title, length, the bar.
  Future<String?> Function(
    String artist,
    String title,
    Duration? length,
    double minScore,
  )?
  findCover;

  /// Re-opens access to saved folders (macOS keeps access only through
  /// security-scoped bookmarks) and rescans them in the background.
  Future<void> start() async {
    _covers = Directory(
      '${(await getApplicationSupportDirectory()).path}/covers',
    )..createSync(recursive: true);
    for (final f in library.folders()) {
      if (Platform.isMacOS && f.bookmark != null) {
        try {
          final dir = await SecureBookmarks().resolveBookmark(
            f.bookmark!,
            isDirectory: true,
          );
          await SecureBookmarks().startAccessingSecurityScopedResource(dir);
        } catch (_) {}
      }
    }
    for (final f in library.folders()) {
      await scan(f.path);
    }
  }

  /// Asks for a folder, remembers it and indexes it. Returns its path.
  Future<String?> addFolder() async {
    // Android shows the folder but won't let the app read the songs in it
    // without this.
    if (Platform.isAndroid && !await audioAccess()) return null;
    final path = await FilePicker.getDirectoryPath(
      dialogTitle: 'Папка с музыкой'.tr,
    );
    if (path == null) return null;
    String? bookmark;
    if (Platform.isMacOS) {
      try {
        bookmark = await SecureBookmarks().bookmark(Directory(path));
      } catch (_) {}
    }
    library.addFolder(path, bookmark: bookmark);
    await scan(path);
    return path;
  }

  /// Whether the app may read music files (Android asks the user once).
  Future<bool> audioAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      return await const MethodChannel('fm.segue/files')
              .invokeMethod<bool>('audioAccess') ??
          false;
    } catch (e) {
      debugPrint('audio access: $e');
      return true;
    }
  }

  void removeFolder(String path) => library.removeFolder(path);

  /// Indexes audio files under [folder]; unchanged files are reused.
  Future<int> scan(String folder) async {
    final covers = _covers ??= Directory(
      '${(await getApplicationSupportDirectory()).path}/covers',
    )..createSync(recursive: true);
    scanning.value = (folder: folder, progress: 0);
    try {
      final known = library.localFileTimes(folder);
      final existing = {for (final t in library.localTracks()) t.id: t};
      final files = await Isolate.run(() => _listAudio(folder));
      final result = <String, (Track, int)>{};
      final toRead = <String>[];
      for (final (path, mtime) in files) {
        final old = existing[path];
        // Entries without a length are read again: an older version
        // couldn't read some files (Opus in .m4a) and kept short sounds.
        if (known[path] == mtime &&
            old != null &&
            (old.duration ?? Duration.zero) >= _shortest) {
          result[path] = (old, mtime);
        } else {
          toRead.add(path);
        }
      }
      // Read tags in batches off the UI thread.
      for (var i = 0; i < toRead.length; i += 40) {
        final batch = toRead.sublist(i, (i + 40).clamp(0, toRead.length));
        final coverDir = covers.path;
        final read = await Isolate.run(
          () => [for (final p in batch) _readTrack(p, folder, coverDir)],
        );
        for (final r in read) {
          if (r == null) continue;
          final track = Track.fromJson(
            jsonDecode(r.$1) as Map<String, dynamic>,
          );
          result[track.id] = (track, r.$2);
        }
        scanning.value = (
          folder: folder,
          progress: (i + batch.length) / toRead.length,
        );
      }
      library.replaceLocalFiles(folder, result);
      unawaited(
        _findCovers(folder, [
          for (final e in result.values)
            if (e.$1.artworkUrl == null) e.$1,
        ]).catchError((Object e) => debugPrint('local covers: $e')),
      );
      return result.length;
    } finally {
      scanning.value = null;
    }
  }
}

extension on LocalLibrary {
  /// Files with no cover of their own get their album's, once each, when
  /// the match is sure: by artist and title, or with no artist known by
  /// the exact title and length.
  Future<void> _findCovers(String folder, List<Track> tracks) async {
    final find = findCover;
    if (find == null || tracks.isEmpty) return;
    final checked = <String>{
      ...(jsonDecode(library.getMeta('local_covers_checked') ?? '[]') as List)
          .cast<String>(),
    };
    final placeholder = folder.split(Platform.pathSeparator).last;
    for (final t in tracks) {
      final key = '${t.id}|${t.duration?.inSeconds}';
      if (checked.contains(key)) continue;
      final artist = t.artist == placeholder ? '' : t.artist;
      final url = await find(
        artist,
        t.title,
        t.duration,
        artist.isEmpty ? 95 : 70,
      ).catchError((Object _) => null);
      if (url != null) library.setLocalArtwork(t.id, url);
      checked.add(key);
      library.setMeta('local_covers_checked', jsonEncode(checked.toList()));
    }
  }
}

/// Shorter files are interface sounds and the like, not songs.
const _shortest = Duration(seconds: 10);

/// (path, mtime ms) of every audio file under [folder].
List<(String, int)> _listAudio(String folder) {
  final out = <(String, int)>[];
  try {
    for (final e in Directory(
      folder,
    ).listSync(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final ext = e.path.split('.').last.toLowerCase();
      if (!audioExtensions.contains(ext)) continue;
      out.add((e.path, e.statSync().modified.millisecondsSinceEpoch));
    }
  } catch (_) {}
  return out;
}

/// Reads one file's tags; saves the embedded cover next to the app's data.
/// Returns (track json, mtime), or null for a sound too short to be a song
/// (interface sounds in a downloads folder). Runs in an isolate.
(String, int)? _readTrack(String path, String folder, String coverDir) {
  final file = File(path);
  final mtime = file.statSync().modified.millisecondsSinceEpoch;
  final name = path.split(Platform.pathSeparator).last;
  final base = name.contains('.')
      ? name.substring(0, name.lastIndexOf('.'))
      : name;
  String? title, artist, cover;
  Duration? duration;
  try {
    final meta = readMetadata(file, getImage: true);
    title = meta.title;
    artist = meta.artist ?? meta.albumArtist;
    duration = meta.duration;
    if (meta.pictures.isNotEmpty) {
      final pic = meta.pictures.first;
      final ext = pic.mimetype.contains('png') ? 'png' : 'jpg';
      final out = File('$coverDir/${sha1.convert(utf8.encode(path))}.$ext');
      if (!out.existsSync()) out.writeAsBytesSync(pic.bytes);
      cover = out.path;
    }
  } catch (_) {}
  // The tag reader doesn't know every codec in an MP4 file (Opus, as
  // YouTube downloads have it): its header says the length.
  if (duration == null || duration == Duration.zero) {
    duration = _mp4Length(file);
  }
  if (duration != null && duration < _shortest) return null;
  cover ??= _folderCover(file.parent);
  // No tags: "Artist - Title.mp3" is the common naming.
  if (title == null || title.trim().isEmpty) {
    final dash = base.indexOf(' - ');
    if (dash > 0) {
      artist ??= base.substring(0, dash).trim();
      title = base.substring(dash + 3).trim();
    } else {
      title = base;
    }
  }
  final track = Track(
    id: path,
    source: SourceKind.local,
    title: title,
    artist: (artist == null || artist.trim().isEmpty)
        ? folder.split(Platform.pathSeparator).last
        : artist.trim(),
    artworkUrl: cover,
    duration: duration,
  );
  return (jsonEncode(track.toJson()), mtime);
}

/// Length from an MP4 file's headers, or null: the movie header (mvhd),
/// or for a fragmented file (YouTube's) where the last fragment ends.
Duration? _mp4Length(File file) {
  try {
    final bytes = file.readAsBytesSync();
    final d = ByteData.sublistView(bytes);
    String type(int o) => String.fromCharCodes(bytes, o + 4, o + 8);
    // Boxes in [start, end): (offset of content, end, type).
    Iterable<(int, int, String)> boxes(int start, int end) sync* {
      var o = start;
      while (o + 8 <= end) {
        var size = d.getUint32(o);
        var head = 8;
        if (size == 1) {
          size = d.getUint64(o + 8);
          head = 16;
        } else if (size == 0) {
          size = end - o;
        }
        if (size < head || o + size > end) return;
        yield (o + head, o + size, type(o));
        o += size;
      }
    }

    int? movieScale, movieUnits, trackScale;
    var fragmentsEnd = 0;
    for (final (c, e, t) in boxes(0, bytes.length)) {
      if (t == 'moov') {
        for (final (c2, e2, t2) in boxes(c, e)) {
          if (t2 == 'mvhd') {
            final v1 = d.getUint8(c2) == 1;
            movieScale = d.getUint32(c2 + (v1 ? 20 : 12));
            movieUnits = v1 ? d.getUint64(c2 + 24) : d.getUint32(c2 + 16);
          } else if (t2 == 'trak' && trackScale == null) {
            for (final (c3, e3, t3) in boxes(c2, e2)) {
              if (t3 != 'mdia') continue;
              for (final (c4, _, t4) in boxes(c3, e3)) {
                if (t4 != 'mdhd') continue;
                final v1 = d.getUint8(c4) == 1;
                trackScale = d.getUint32(c4 + (v1 ? 20 : 12));
              }
            }
          }
        }
      } else if (t == 'moof') {
        for (final (c2, e2, t2) in boxes(c, e)) {
          if (t2 != 'traf') continue;
          var base = 0, defaultDuration = 0, sum = 0;
          for (final (c3, _, t3) in boxes(c2, e2)) {
            final flags = d.getUint32(c3) & 0xffffff;
            if (t3 == 'tfhd') {
              var o = c3 + 8;
              if (flags & 0x01 != 0) o += 8;
              if (flags & 0x02 != 0) o += 4;
              if (flags & 0x08 != 0) defaultDuration = d.getUint32(o);
            } else if (t3 == 'tfdt') {
              base = d.getUint8(c3) == 1
                  ? d.getUint64(c3 + 4)
                  : d.getUint32(c3 + 4);
            } else if (t3 == 'trun') {
              final count = d.getUint32(c3 + 4);
              var o = c3 + 8;
              if (flags & 0x01 != 0) o += 4;
              if (flags & 0x04 != 0) o += 4;
              for (var k = 0; k < count; k++) {
                if (flags & 0x100 != 0) {
                  sum += d.getUint32(o);
                  o += 4;
                } else {
                  sum += defaultDuration;
                }
                if (flags & 0x200 != 0) o += 4;
                if (flags & 0x400 != 0) o += 4;
                if (flags & 0x800 != 0) o += 4;
              }
            }
          }
          if (base + sum > fragmentsEnd) fragmentsEnd = base + sum;
        }
      }
    }
    if (movieScale != null && movieScale > 0 && (movieUnits ?? 0) > 0) {
      return Duration(microseconds: movieUnits! * 1000000 ~/ movieScale);
    }
    if (trackScale != null && trackScale > 0 && fragmentsEnd > 0) {
      return Duration(microseconds: fragmentsEnd * 1000000 ~/ trackScale);
    }
  } catch (_) {}
  return null;
}

final _folderCovers = <String, String?>{};

/// cover.jpg, folder.jpg and the like next to the files.
String? _folderCover(Directory dir) => _folderCovers.putIfAbsent(dir.path, () {
  try {
    for (final e in dir.listSync()) {
      if (e is! File) continue;
      final name = e.path.split(Platform.pathSeparator).last.toLowerCase();
      if (RegExp(r'^(cover|folder|front|album)\.(jpe?g|png)$').hasMatch(name)) {
        return e.path;
      }
    }
  } catch (_) {}
  return null;
});

/// Plays files from the user's folders.
class LocalSource implements MusicSource {
  @override
  SourceKind get kind => SourceKind.local;

  @override
  String get label => 'На устройстве'.tr;

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async => const [];

  @override
  Future<StreamInfo> resolveStream(Track track) async {
    if (!File(track.id).existsSync()) {
      throw StateError('Файл не найден: {0}'.trArgs([track.id]));
    }
    return StreamInfo(Uri.file(track.id), duration: track.duration);
  }
}
