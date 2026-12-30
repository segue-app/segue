import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segue/ui/widgets/motion.dart';

double _opacityOf(WidgetTester tester, String text) => tester
    .widget<Opacity>(
      find.ancestor(of: find.text(text), matching: find.byType(Opacity)).first,
    )
    .opacity;

void main() {
  testWidgets('top rows arrive once, not again after scrolling back', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ListView.builder(
          itemCount: 60,
          itemBuilder: (_, i) => StaggeredEntrance(
            key: ValueKey(i),
            index: i % 12,
            child: SizedBox(height: 80, child: Text('row $i')),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 20));
    expect(_opacityOf(tester, 'row 0'), lessThan(1)); // arriving
    await tester.pumpAndSettle();
    expect(_opacityOf(tester, 'row 0'), 1);

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pump();
    expect(find.text('row 0'), findsOneWidget);
    expect(_opacityOf(tester, 'row 0'), 1); // just there
  });
}
