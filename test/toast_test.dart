import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segue/ui/widgets/toast.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    String msg, {
    bool button = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => ScaffoldMessenger.of(c).showSnackBar(
                segueToast(
                  msg,
                  action: button
                      ? SnackBarAction(
                          label: 'Проверить связь',
                          onPressed: () {},
                        )
                      : null,
                ),
              ),
              child: const Text('show'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
  }

  // With a button, Flutter keeps a note on screen until it's closed by
  // hand unless told otherwise; Segue's notes (errors too) go by themselves.
  testWidgets('a note with a button goes away by itself', (tester) async {
    await show(tester, 'Не удалось воспроизвести');
    expect(find.text('Не удалось воспроизвести'), findsOneWidget);
    expect(find.text('Проверить связь'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось воспроизвести'), findsNothing);
  });

  testWidgets('a long note keeps to two lines, its button beside it', (
    tester,
  ) async {
    final long = List.filled(40, 'очень длинное сообщение').join(' ');
    await show(tester, long);
    final text = tester.widget<Text>(find.text(long));
    expect(text.maxLines, 2);
    expect(text.overflow, TextOverflow.ellipsis);
    // On the same line: the button is level with the text, not under it.
    final msg = tester.getRect(find.text(long));
    final btn = tester.getRect(find.text('Проверить связь'));
    expect(btn.top, lessThan(msg.bottom));
    expect(btn.left, greaterThan(msg.left));
  });
}
