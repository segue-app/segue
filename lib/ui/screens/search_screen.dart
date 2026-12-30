import 'dart:async';

import '../widgets/liquid_glass.dart';

import '../widgets/net_check_sheet.dart';
import '../../core/library/search_history.dart';
import '../widgets/content_width.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'artist_screen.dart';
import 'album_screen.dart';
import 'mix_screen.dart';
import 'playlist_screen.dart';
import '../widgets/track_actions.dart';
import '../../core/player/player.dart';

import '../widgets/nav.dart';

import '../widgets/artwork.dart';

import '../../core/catalog/deezer.dart';

import 'package:segue_core/track.dart';

import '../../core/sources/sources.dart';
import '../theme/artwork_colors.dart';
import '../theme/theme.dart';
import '../widgets/motion.dart';
import '../widgets/track_tile.dart';

import 'package:segue_core/l10n.dart';

import '../widgets/h_scroll.dart';
import '../widgets/segue_loader.dart';
import '../widgets/recognize_sheet.dart';
import '../../core/library/library.dart';
import '../../core/catalog/catalog.dart';

part 'search_parts.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  /// Puts the cursor in the search box and brings up the keyboard (the
  /// Search tab tapped again, so a double tap starts typing).
  static void focus() => _focusAsked.value++;
  static final _focusAsked = ValueNotifier<int>(0);

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _field = FocusNode();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    SearchScreen._focusAsked.addListener(_focus);
  }

  void _focus() {
    if (!mounted) return;
    // Back at the top of the tab first: the box is on the search page.
    Navigator.of(context).popUntil((r) => r.isFirst);
    _field.requestFocus();
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  String _query = '';

  /// Which source to show; null shows everything, merged.
  SourceKind? _filter;

  @override
  void dispose() {
    _debounce?.cancel();
    SearchScreen._focusAsked.removeListener(_focus);
    _field.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      setState(() => _query = value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(sourcesProvider);
    final colors = ref.watch(currentColorsProvider);
    // The shell paints the background; tabs stay transparent over it.
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: ContentWidth(
              max: 820,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ContentBox(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(22, 22, 22, 14),
                          child: Text('Поиск'.tr, style: SegueText.screen),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: TextField(
                            controller: _controller,
                            focusNode: _field,
                            onChanged: _onChanged,
                            onSubmitted: (v) {
                              setState(() => _query = v);
                              ref.read(searchHistoryProvider).addQuery(v);
                            },
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              hintText: 'Трек, артист или альбом'.tr,
                              prefixIcon: Padding(
                                padding: EdgeInsets.only(left: 6),
                                child: Icon(
                                  Icons.search_rounded,
                                  color: SegueColors.textDim,
                                ),
                              ),
                              // Clear: back to the history at once.
                              // Empty: "Что играет?" (Shazam) instead.
                              suffixIcon: _query.isEmpty
                                  ? IconButton(
                                      tooltip: 'Что играет?'.tr,
                                      icon: const Icon(Icons.mic_rounded),
                                      onPressed: () =>
                                          showRecognizeSheet(context),
                                    )
                                  : IconButton(
                                      tooltip: 'Очистить'.tr,
                                      icon: const Icon(Icons.close_rounded),
                                      onPressed: () {
                                        _debounce?.cancel();
                                        _controller.clear();
                                        setState(() => _query = '');
                                      },
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        // Filter appears once there is something to filter.
                        AnimatedSize(
                          duration: SegueMotion.medium,
                          curve: SegueMotion.ease,
                          child: _query.trim().isEmpty
                              ? const SizedBox(width: double.infinity)
                              : _FilterBar(
                                  query: _query.trim(),
                                  filter: _filter,
                                  accent: colors.accent,
                                  labels: {
                                    for (final s in sources.values)
                                      if (s.kind.searchable) s.kind: s.label,
                                  },
                                  onSelect: (f) => setState(() => _filter = f),
                                ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: SegueMotion.medium,
                      child: _Results(
                        key: ValueKey('$_filter|$_query'),
                        filter: _filter,
                        query: _query.trim(),
                        onQuery: (q) {
                          _controller.text = q;
                          setState(() => _query = q);
                        },
                        labels: {
                          for (final s in sources.values)
                            if (s.kind.searchable) s.kind: s.label,
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
