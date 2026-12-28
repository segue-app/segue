import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:segue_core/l10n.dart';

/// What to tell the listener about [e]: our own messages (thrown as a
/// StateError with Russian text) as they are, a network failure as one,
/// and anything else as [fallback] instead of a Dart exception dump.
String friendlyError(Object e, {String? fallback}) {
  if (e is StateError) return e.message;
  // Ours too: "the code is wrong" and the like, in words for people.
  if (e is FormatException && RegExp('[А-Яа-яЁё]').hasMatch(e.message)) {
    return e.message;
  }
  if (e is SocketException ||
      e is TimeoutException ||
      e is HttpException ||
      e is http.ClientException ||
      e is HandshakeException) {
    return 'Нет связи. Проверьте интернет и попробуйте ещё раз'.tr;
  }
  debugPrint('error shown as a general message: $e');
  return fallback ?? 'Что-то пошло не так. Попробуйте ещё раз'.tr;
}
