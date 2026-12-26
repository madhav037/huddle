import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/password_field.dart';

void main() {
  testWidgets('password field is hidden by default and the eye toggles it', (tester) async {
    final c = TextEditingController(text: 'secret12');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PasswordField(controller: c, label: 'Password'))));

    bool obscured() => tester.widget<EditableText>(find.byType(EditableText)).obscureText;

    expect(obscured(), isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(obscured(), isFalse);
    expect(c.text, 'secret12');
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(obscured(), isTrue);
  });
}
