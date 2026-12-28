import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The modules under lib/core and what each may use. A module may only
/// import those listed (and itself); a new arrow is a decision, made
/// here on purpose, not by an import slipping in.
///
/// Layers, bottom up:
///   packages    segue_core (Track, translations), segue_sources,
///               segue_beats: separate packages, so they can't import the
///               app at all (the compiler holds that line)
///   foundation  share, net (the user's proxy)
///   data        library
///   engine      player
///   features    everything else
const _allowed = <String, Set<String>>{
  // foundation
  'share': {},
  'net': {},
  // data
  'library': {},
  'diag': {},
  // engine
  'player': {'library'},
  // features
  'local': {'library'},
  'sources': {'library'},
  'downloads': {'library', 'local', 'player', 'sources'},
  'lyrics': {'player', 'sources'},
  'catalog': {'library', 'player', 'lyrics'},
  'dj': {'player', 'downloads'},
  'lights': {'player'},
  'import': {'library'},
  'recognize': {'library'},
  'settings': {'library'},
  'sync': {'library', 'player', 'share'},
  'integrations': {'library', 'player', 'catalog'},
  'backup': {'library', 'catalog', 'integrations'},
};

/// Files under lib/core that may use Riverpod: each module's facade
/// (`<module>/<module>.dart`, its providers) and the few that are UI state
/// themselves (notifiers). Services stay plain classes, made in bootstrap().
const _riverpod = {
  'catalog/catalog.dart',
  'dj/dj.dart',
  'downloads/downloads.dart',
  'import/import.dart',
  'integrations/integrations.dart',
  'library/library.dart',
  'lights/lights.dart',
  'lyrics/lyrics.dart',
  'player/player.dart',
  'recognize/recognize.dart',
  'sources/sources.dart',
  'sync/sync.dart',
  // UI state
  'catalog/home_feed.dart',
  'catalog/wave_settings.dart',
  'library/search_history.dart',
  'player/audio_fx.dart',
  'settings/settings.dart',
};

/// Packages of this workspace: none may depend on the app.
const _packages = ['segue_core', 'segue_beats', 'segue_sources'];

final _import = RegExp(
  r'''^(?:import|export|part)\s+'(?:package:segue/|(?:\.\./)+)(core/|ui/)?([a-z0-9_]+)/''',
  multiLine: true,
);

/// Any import, export or part of a file: its URI.
final _directive = RegExp(
  r"^(?:import|export|part)\s+'([^']+)'",
  multiLine: true,
);

/// Module -> the modules its files import.
Map<String, Set<String>> _graph() {
  final graph = <String, Set<String>>{};
  for (final dir in Directory('lib/core').listSync().whereType<Directory>()) {
    final module = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
    final deps = graph.putIfAbsent(module, () => {});
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      for (final m in _import.allMatches(f.readAsStringSync())) {
        final layer = m.group(1);
        final target = m.group(2)!;
        if (layer == 'ui/' || target == 'ui') {
          deps.add('ui');
        } else if (target != module) {
          deps.add(target);
        }
      }
    }
  }
  return graph;
}

void main() {
  final graph = _graph();

  test('every module under lib/core is known', () {
    expect(graph.keys.toSet().difference(_allowed.keys.toSet()), isEmpty);
  });

  test('core never reaches up into the UI', () {
    for (final e in graph.entries) {
      expect(e.value, isNot(contains('ui')), reason: e.key);
    }
  });

  test('modules import only what they are allowed to', () {
    final wrong = <String>[];
    for (final e in graph.entries) {
      for (final d in e.value.difference(_allowed[e.key] ?? {})) {
        wrong.add('${e.key} -> $d');
      }
    }
    expect(wrong, isEmpty);
  });

  test('services stay free of Riverpod', () {
    final found = <String>{};
    for (final f in Directory('lib/core').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.readAsStringSync().contains('package:flutter_riverpod/')) {
        found.add(f.path.substring('lib/core/'.length));
      }
    }
    expect(found.difference(_riverpod), isEmpty);
  });

  test('workspace packages never import the app', () {
    for (final p in _packages) {
      final root = Directory('packages/$p/lib').absolute.uri;
      for (final f in Directory('packages/$p/lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        for (final m in _directive.allMatches(f.readAsStringSync())) {
          final uri = m.group(1)!;
          expect(uri, isNot(startsWith('package:segue/')), reason: f.path);
          // A relative path must stay inside the package's own lib/.
          if (!uri.contains(':')) {
            final target = f.absolute.uri.resolve(uri).toString();
            expect(
              target,
              startsWith(root.toString()),
              reason: '${f.path}: $uri',
            );
          }
        }
      }
    }
  });

  test('the allowed arrows have no cycle', () {
    final done = <String>{};
    void visit(String m, List<String> path) {
      expect(path, isNot(contains(m)), reason: [...path, m].join(' -> '));
      if (!done.add(m)) return;
      for (final d in _allowed[m] ?? const <String>{}) {
        visit(d, [...path, m]);
      }
    }

    for (final m in _allowed.keys) {
      visit(m, const []);
    }
  });
}
