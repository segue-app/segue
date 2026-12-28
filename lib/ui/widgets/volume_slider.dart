import 'dart:async';

import 'liquid_glass.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/library/library.dart';
import '../../core/player/player.dart';
import '../theme/artwork_colors.dart';
import 'motion.dart';

/// Mute button and volume slider; in the bar and in the full player.

Timer? _volumeSave;

/// Remembers the volume once the slider rests: dragging sent a disk write
/// (with a flush) for every pixel of movement.
void saveVolumeSoon(LibraryStore library, double v) {
  _volumeSave?.cancel();
  _volumeSave = Timer(
    const Duration(milliseconds: 400),
    () => library.setMeta('volume', '$v'),
  );
}

class VolumeSlider extends ConsumerWidget {
  const VolumeSlider({super.key, this.width = 104});

  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(playerProvider);
    final accent = ref.watch(currentColorsProvider).accent;
    void set(double v) {
      player.setVolume(v);
      saveVolumeSoon(ref.read(libraryProvider), player.volume.value);
    }

    return ValueListenableBuilder<double>(
      valueListenable: player.volume,
      builder: (context, v, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PressScale(
            scale: 0.85,
            onTap: () => set(v > 0 ? 0 : 1),
            child: Icon(
              v == 0
                  ? Icons.volume_off_rounded
                  : v < 0.5
                  ? Icons.volume_down_rounded
                  : Icons.volume_up_rounded,
              size: 20,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
          SizedBox(
            width: width,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                activeTrackColor: accent,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
                thumbColor: Colors.white,
              ),
              child: Slider(value: v, onChanged: set),
            ),
          ),
        ],
      ),
    );
  }
}

/// A speaker button whose volume pops up over it, as in Yandex Music: on
/// hover (or a tap) a slim vertical slider shows, and hides a moment after
/// the pointer leaves. The mouse wheel over it turns the volume too; a
/// click mutes.
class HoverVolume extends ConsumerStatefulWidget {
  const HoverVolume({super.key, this.size = 44});

  final double size;

  @override
  ConsumerState<HoverVolume> createState() => _HoverVolumeState();
}

class _HoverVolumeState extends ConsumerState<HoverVolume> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  Timer? _hide;
  double _before = 1;

  /// The slider is being dragged: stays open even off the popup.
  bool _dragging = false;

  /// Where the mouse is: over the speaker, over the popup.
  bool _onIcon = false, _onPopup = false;

  /// The last press was a finger (no hover to open the popup).
  bool _touch = false;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _show() {
    _hide?.cancel();
    if (!_portal.isShowing) setState(_portal.show);
  }

  /// The pointer left: gone at once, as in Yandex Music (a moment's
  /// grace only to cross from the speaker to the popup).
  void _leave() {
    _hide?.cancel();
    // Still over one of them (or dragging): stays.
    if (_dragging || _onIcon || _onPopup) return;
    _hide = Timer(const Duration(milliseconds: 100), _close);
  }

  void _close() {
    _hide?.cancel();
    _onPopup = false; // it goes away under the pointer: no exit comes
    if (mounted && _portal.isShowing) setState(_portal.hide);
  }

  void _set(double v) {
    final player = ref.read(playerProvider);
    player.setVolume(v.clamp(0.0, 1.0));
    saveVolumeSoon(ref.read(libraryProvider), player.volume.value);
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.read(playerProvider);
    final accent = ref.watch(currentColorsProvider).accent;
    final popup = ValueListenableBuilder<double>(
      valueListenable: player.volume,
      builder: (context, v, _) => Container(
        width: 44,
        height: 168,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: surface(
          context,
          color: const Color(0xF0222226),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          boxShadow: const [
            BoxShadow(
              color: Colors.black45,
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          children: [
            Text(
              '${(v * 100).round()}',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: _VerticalLevel(
                value: v,
                color: accent,
                onChanged: _set,
                onStart: () => _dragging = true,
                onEnd: () {
                  _dragging = false;
                  if (!_touch) _leave();
                },
              ),
            ),
          ],
        ),
      ),
    );
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        // Positioned at the corner so the follower is only as big as the
        // popup: its bottom centre then sits just above the speaker.
        overlayChildBuilder: (_) => Positioned(
          left: 0,
          top: 0,
          child: CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.topCenter,
            followerAnchor: Alignment.bottomCenter,
            child: TapRegion(
              groupId: _link,
              onTapOutside: (_) {
                if (_touch) _close();
              },
              child: MouseRegion(
                onEnter: (_) {
                  _onPopup = true;
                  _show();
                },
                onExit: (_) {
                  _onPopup = false;
                  _leave();
                },
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, 8 * (1 - t)),
                      child: child,
                    ),
                  ),
                  // The bottom margin is part of the popup's hover area,
                  // so moving up from the speaker never "leaves" it.
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      type: MaterialType.transparency,
                      child: popup,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        child: TapRegion(
          groupId: _link,
          child: MouseRegion(
            onEnter: (_) {
              _onIcon = true;
              _show();
            },
            onExit: (_) {
              _onIcon = false;
              _leave();
            },
            child: Listener(
              onPointerDown: (e) => _touch = e.kind == PointerDeviceKind.touch,
              // The wheel turns the volume.
              onPointerSignal: (e) {
                if (e is PointerScrollEvent) {
                  _show();
                  _set(player.volume.value - e.scrollDelta.dy / 800);
                }
              },
              child: ValueListenableBuilder<double>(
                valueListenable: player.volume,
                builder: (context, v, _) => PressScale(
                  scale: 0.86,
                  onTap: () {
                    // A finger has no hover: the tap opens (or closes) it.
                    if (_touch) {
                      _portal.isShowing ? _close() : _show();
                      return;
                    }
                    // Mute, and back to where it was.
                    if (v > 0) {
                      _before = v;
                      _set(0);
                    } else {
                      _set(_before > 0 ? _before : 1);
                    }
                    _show();
                  },
                  child: Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: surface(
                      context,
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.1),
                    ),
                    child: Icon(
                      v == 0
                          ? Icons.volume_off_rounded
                          : v < 0.5
                          ? Icons.volume_down_rounded
                          : Icons.volume_up_rounded,
                      size: widget.size * 0.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The popup's slider, drawn by hand: a Material slider turned on its side
/// kept its own gaps and padding, so its knob stood off the coloured part
/// and a tap landed beside where it pointed. Here the knob sits exactly on
/// the top of the fill, a tap sets the level where it lands, and a drag
/// moves it by as much as the finger moves.
class _VerticalLevel extends StatelessWidget {
  const _VerticalLevel({
    required this.value,
    required this.color,
    required this.onChanged,
    required this.onStart,
    required this.onEnd,
  });

  final double value;
  final Color color;
  final ValueChanged<double> onChanged;
  final VoidCallback onStart;
  final VoidCallback onEnd;

  /// Room above and below the track for the knob.
  static const _knob = 7.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final track = (box.maxHeight - 2 * _knob).clamp(1.0, double.infinity);
      double at(double y) => (1 - (y - _knob) / track).clamp(0.0, 1.0);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => onChanged(at(d.localPosition.dy)),
        onVerticalDragStart: (d) {
          onStart();
          onChanged(at(d.localPosition.dy));
        },
        onVerticalDragUpdate: (d) => onChanged(at(d.localPosition.dy)),
        onVerticalDragEnd: (_) => onEnd(),
        onVerticalDragCancel: onEnd,
        child: CustomPaint(
          size: Size(box.maxWidth, box.maxHeight),
          painter: _LevelPainter(value, color, _knob),
        ),
      );
    },
  );
}

class _LevelPainter extends CustomPainter {
  _LevelPainter(this.value, this.color, this.knob);

  final double value;
  final Color color;
  final double knob;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final top = knob, bottom = size.height - knob;
    final y = bottom - (bottom - top) * value;
    const w = 5.0;
    final r = const Radius.circular(w / 2);
    canvas.drawRRect(
      RRect.fromLTRBR(x - w / 2, top, x + w / 2, bottom, r),
      Paint()..color = Colors.white.withValues(alpha: 0.14),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(x - w / 2, y, x + w / 2, bottom, r),
      Paint()..color = color,
    );
    canvas.drawCircle(
      Offset(x, y + 1),
      knob,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawCircle(Offset(x, y), knob, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_LevelPainter old) =>
      old.value != value || old.color != color;
}
