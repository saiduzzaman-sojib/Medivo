import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medivo/shared/widgets/keyboard_dismiss.dart';

void main() {
  testWidgets('tapping empty space closes the keyboard', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: KeyboardDismiss(
          child: Scaffold(
            body: Column(
              children: [
                TextField(focusNode: focus),
                const Expanded(child: SizedBox.expand()),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    await tester.tapAt(const Offset(200, 500));
    await tester.pump();
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('dragging the screen closes the keyboard', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: KeyboardDismiss(
          child: Scaffold(
            body: ListView(
              children: [
                TextField(focusNode: focus),
                for (var i = 0; i < 40; i++) ListTile(title: Text('Row $i')),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pump();
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('tapping another field keeps the keyboard open', (tester) async {
    final a = FocusNode();
    final b = FocusNode();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: KeyboardDismiss(
          child: Scaffold(
            body: Column(
              children: [TextField(focusNode: a), TextField(focusNode: b)],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.tap(find.byType(TextField).last);
    await tester.pump();
    expect(b.hasFocus, isTrue);
  });
}