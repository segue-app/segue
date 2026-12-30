import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/theme.dart';
import 'liquid_glass.dart';

/// Every bottom sheet of the app: the same surface, corners and handle,
/// above the mini player and tab bar. In Liquid Glass it's a pane of
/// frosted glass over the page, like the bars, not a flat grey card.
Future<T?> showSegueSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double maxWidth = 620,
  bool scrollControlled = true,
  bool handle = true,
}) {
  final liquid = SkinScope.liquidOf(context);
  final blur = SkinScope.fxOf(context).blur;
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: scrollControlled,
    showDragHandle: handle,
    constraints: BoxConstraints(maxWidth: maxWidth),
    backgroundColor: liquid ? Colors.transparent : null,
    elevation: liquid ? 0 : null,
    builder: liquid
        ? (context) => _GlassSheet(blur: blur, child: builder(context))
        : builder,
  );
}

class _GlassSheet extends StatelessWidget {
  const _GlassSheet({required this.blur, required this.child});

  final bool blur;
  final Widget child;

  static const _top = BorderRadius.vertical(
    top: Radius.circular(SegueRadius.sheet),
  );

  @override
  Widget build(BuildContext context) {
    // The tint and the sheen are two layers: in one BoxDecoration the
    // gradient replaces the colour, and the sheet came out see-through
    // (its rows over the player's buttons).
    final pane = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: _top,
        // Deeper where there's no blur: text must stay readable over
        // whatever is under it.
        color: SegueColors.surface.withValues(alpha: blur ? 0.72 : 0.94),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: _top,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.07),
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0, 0.35],
          ),
          border: const Border(
            top: BorderSide(color: Color(0x33FFFFFF), width: 0.8),
          ),
        ),
        child: child,
      ),
    );
    return ClipRRect(
      borderRadius: _top,
      child: blur
          ? BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: pane,
            )
          : pane,
    );
  }
}

/// The heading of a sheet or dialog, one size everywhere.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.trailing, this.subtitle});

  final String text;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: SegueText.sheet.copyWith(color: SegueColors.text),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                style: SegueText.body.copyWith(
                  color: SegueColors.textDim,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
      ?trailing,
    ],
  );
}
