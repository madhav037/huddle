import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/app_shell.dart';

void main() {
  testWidgets('dock labels only the open tab and switches on tap', (tester) async {
    var selected = 0;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) => Scaffold(
          bottomNavigationBar: Dock(selected: selected, onSelect: (i) => setState(() => selected = i)),
        ),
      ),
    ));
    expect(find.text('Calendar'), findsOneWidget);
    expect(find.text('Plans'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Plans'));
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(find.text('Plans'), findsOneWidget);
    expect(find.text('Calendar'), findsNothing);
  });
}
