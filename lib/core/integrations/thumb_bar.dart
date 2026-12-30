import 'dart:io';

import 'package:flutter/services.dart';

/// Windows: previous, play/pause and next under the window's preview in
/// the taskbar (the buttons themselves are drawn by the runner).
abstract final class ThumbBar {
  static const _channel = MethodChannel('fm.segue/window');

  /// [onButton] gets "previous", "playPause" or "next".
  static void attach(void Function(String button) onButton) {
    if (!Platform.isWindows) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'thumbButton' && call.arguments is String) {
        onButton(call.arguments as String);
      }
    });
  }

  /// Shows pause while playing, play otherwise.
  static Future<void> playing(bool on) async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('thumbPlaying', on);
    } on MissingPluginException {
      // An older runner: no buttons there.
    }
  }
}
