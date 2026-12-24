import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/core/wake_gate.dart';

void main() {
  testWidgets('wake screen cycles its messages', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WakeScreen()));
    expect(find.text('Waking the server…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 3300));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('It was napping. Classic timepass.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox()); // disposes timers
  });
}
