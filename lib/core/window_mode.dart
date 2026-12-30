import 'dart:io';

import 'package:flutter/services.dart';

/// Full screen on computers (F in the app, Esc to leave). Windows and
/// Linux: the window covers the screen with no frame, and Alt+Tab still
/// switches away; macOS: its own full screen.
abstract final class WindowMode {
  static const _channel = MethodChannel('fm.segue/window');

  static bool get supported =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  /// As last reported by the window (macOS can also leave it by itself,
  /// with its green button or a swipe: asked again before Esc acts).
  static bool full = false;

  static Future<void> toggle() async {
    if (!supported) return;
    try {
      full = await _channel.invokeMethod<bool>('toggleFullScreen') ?? false;
    } on MissingPluginException {
      // An older build of the app around the Flutter part.
    } on PlatformException {
      // Nothing to do: the window stays as it is.
    }
  }

  /// Leaves full screen; false when it wasn't (Esc is then left alone).
  static Future<bool> exit() async {
    if (!supported) return false;
    try {
      final now = await _channel.invokeMethod<bool>('isFullScreen') ?? false;
      full = now;
      if (!now) return false;
      await _channel.invokeMethod<bool>('exitFullScreen');
      full = false;
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
