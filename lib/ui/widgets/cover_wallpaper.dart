import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'artwork.dart';
import 'disk_image.dart';

/// Liquid Glass: the cover of the song, blurred, behind every page, the
/// glass lying on it. The cover is shrunk, blurred and made more vivid
/// once per song into a tiny picture; each frame only stretches that
/// picture over the window (no blur per frame, which would cost the
/// whole window every time something moves). A new song fades in over
/// the old one.
class CoverWallpaper extends StatefulWidget {
  const CoverWallpaper({super.key, required this.url, required this.base});

  /// Cover of the song playing; null shows only [base].
  final String? url;

  /// Deep tone under it all (the cover's own dark colour).
  final Color base;

  @override
  State<CoverWallpaper> createState() => _CoverWallpaperState();
}

class _CoverWallpaperState extends State<CoverWallpaper>
    with SingleTickerProviderStateMixin {
  /// Side of the baked picture: blurred this small, it stretches to any
  /// window without steps.
  static const _px = 64;

  ui.Image? _now, _was;
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..value = 1;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  String? _loading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load(widget.url);
  }

  @override
  void didUpdateWidget(CoverWallpaper old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _load(widget.url);
  }

  void _load(String? url) {
    if (url == _loading) return;
    _loading = url;
    _unlisten();
    if (url == null) {
      _show(null);
      return;
    }
    final ImageProvider provider = isLocalImage(url)
        ? ResizeImage(FileImage(File(url)), width: _px * 2)
        : ResizeImage(DiskImage(coverUrlFor(url, _px * 2)), width: _px * 2);
    final stream = provider.resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (info, _) {
        if (_loading != url) return;
        final baked = _bake(info.image);
        info.dispose();
        _unlisten();
        _show(baked);
      },
      onError: (_, _) {
        if (_loading == url) _unlisten();
      },
    );
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  void _unlisten() {
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    _stream = null;
    _listener = null;
  }

  /// Blurred and more vivid, as Rustify does: dark covers lifted a little,
  /// their hue kept under the dark veil drawn over it.
  static ui.Image _bake(ui.Image src) {
    const s = 1.62, lift = 1.12;
    const o = (lift - s) / 3;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final px = _px.toDouble();
    // Clamped edges: the blur doesn't fade the picture into black there.
    canvas.drawImageRect(
      src,
      Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
      Rect.fromLTWH(0, 0, px, px),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 4,
          sigmaY: 4,
          tileMode: TileMode.clamp,
        )
        ..colorFilter = const ColorFilter.matrix([
          s + o, o, o, 0, 0, //
          o, s + o, o, 0, 0, //
          o, o, s + o, 0, 0, //
          0, 0, 0, 1, 0, //
        ]),
    );
    return recorder.endRecording().toImageSync(_px, _px);
  }

  void _show(ui.Image? next) {
    if (!mounted) {
      next?.dispose();
      return;
    }
    setState(() {
      // Only the one fading out and the new one are kept.
      _was?.dispose();
      _was = _now;
      _now = next;
    });
    _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _unlisten();
    _fade.dispose();
    _now?.dispose();
    _was?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _Painter(_was, _now, _fade, widget.base),
    ),
  );
}

class _Painter extends CustomPainter {
  _Painter(this.was, this.now, this.fade, this.base) : super(repaint: fade);

  final ui.Image? was, now;
  final Animation<double> fade;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = base);
    final t = Curves.easeInOut.transform(fade.value);
    void cover(ui.Image? img, double alpha) {
      if (img == null || alpha <= 0) return;
      // Fills the window like BoxFit.cover, centred.
      final side = size.longestSide;
      final dst = Rect.fromCenter(
        center: rect.center,
        width: side,
        height: side,
      );
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        dst,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, alpha),
      );
    }

    if (t < 1) cover(was, 1);
    cover(now, t);
    // The veil: text and glass stay readable on a bright cover, darker
    // towards the bottom where the lists are.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [
          const Color(0x73000000),
          const Color(0xA6000000),
        ]),
    );
  }

  @override
  bool shouldRepaint(_Painter old) =>
      old.was != was || old.now != now || old.base != base;
}
