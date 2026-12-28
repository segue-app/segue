import 'package:flutter/material.dart';

/// Segue's short notes above the player: two lines at most, the button on
/// the same line (Material moves a long one below, which made a song that
/// wouldn't play take half a phone screen), and they go by themselves even
/// with a button.
SnackBar segueToast(String msg, {SnackBarAction? action}) => SnackBar(
  // A padding of our own drops Flutter's one above and below the text (it
  // sat on the edges): given back here, not around the button, which has
  // room of its own.
  content: Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(msg, maxLines: 2, overflow: TextOverflow.ellipsis),
  ),
  action: action,
  actionOverflowThreshold: 1,
  // With a button Flutter keeps a note until it's closed by hand: these go
  // by themselves.
  persist: false,
  padding: EdgeInsetsDirectional.only(start: 18, end: action == null ? 18 : 6),
  duration: const Duration(seconds: 3),
);
