import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segue/ui/theme/theme.dart';

void main() {
  testWidgets('opening a page never paints over the app background', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        // Only the transitions: the full theme fetches its font, which a
        // test machine without the internet can't do.
        theme: ThemeData(
          colorScheme: ColorScheme.dark(surface: SegueColors.surface),
          pageTransitionsTheme: seguePageTransitions,
        ),
        navigatorKey: nav,
        home: const Scaffold(
          backgroundColor: Colors.transparent,
          body: Text('home'),
        ),
      ),
    );
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          backgroundColor: Colors.transparent,
          body: Text('artist'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120)); // mid-way
    final fills = tester
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .map((b) => b.color)
        .where((c) => c.a > 0);
    expect(fills, isNot(contains(SegueColors.surface)));
  });
}
