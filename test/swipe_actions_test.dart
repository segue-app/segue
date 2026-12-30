import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segue/ui/widgets/swipe_actions.dart';

void main() {
  setUp(() => SwipeActions.enabled = true);

  Future<({List<String> done})> row(WidgetTester tester) async {
    final done = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              SwipeActions(
                start: SwipeAction(
                  icon: Icons.queue,
                  color: Colors.green,
                  onAction: () => done.add('queue'),
                ),
                end: SwipeAction(
                  icon: Icons.favorite,
                  color: Colors.red,
                  onAction: () => done.add('like'),
                ),
                child: const SizedBox(
                  height: 64,
                  child: Center(child: Text('Song')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return (done: done);
  }

  // The test screen is 800 wide: a third is ~265 px.
  testWidgets('pulled far enough right it queues, left it likes', (
    tester,
  ) async {
    final r = await row(tester);
    await tester.timedDrag(
      find.text('Song'),
      const Offset(320, 0),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    expect(r.done, ['queue']);

    await tester.timedDrag(
      find.text('Song'),
      const Offset(-320, 0),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    expect(r.done, ['queue', 'like']);
  });

  testWidgets('a short pull slides back and does nothing', (tester) async {
    final r = await row(tester);
    await tester.timedDrag(
      find.text('Song'),
      const Offset(120, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(r.done, isEmpty);
    expect(tester.getCenter(find.text('Song')).dx, 400);
  });

  testWidgets('from the very edge it is left to the system', (tester) async {
    final r = await row(tester);
    await tester.timedDragFrom(
      const Offset(8, 32),
      const Offset(320, 0),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    expect(r.done, isEmpty);
  });

  testWidgets('a vertical drag scrolls instead', (tester) async {
    final r = await row(tester);
    await tester.drag(find.text('Song'), const Offset(30, 300));
    await tester.pumpAndSettle();
    expect(r.done, isEmpty);
  });
}
